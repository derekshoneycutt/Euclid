#+build linux
package linux_gio

import "base:runtime"
import "core:c"
import "core:mem/tlsf"
import "core:sync"
import "core:thread"
import "core:time"
import glib "../../../../../libs/glib"
import gobject "../../../../../libs/gobject"
import gio "../../../../../libs/gio"
import portable "../../../../accessibility"

WORKER_BACKING_CAPACITY :: 64 * 1024
WORKER_ADDRESS_CAPACITY :: 512
WORKER_XML_CAPACITY :: 4096
WORKER_NAME_CAPACITY :: 128
WORKER_ERROR_CAPACITY :: 256

// Worker_Status is synchronized owner-visible lifecycle, never native pointer state.
Worker_Status :: enum u8 {
    Unstarted,
    Starting,
    Ready,
    Failed,
    Stopped,
}

// Worker_Failure identifies one explicit native or Odin startup/teardown boundary.
Worker_Failure :: enum u8 {
    None,
    Thread,
    Context,
    Connection,
    Xml,
    Interface,
    Registration,
    Timer,
}

// Worker_Callbacks are invoked only on the GIO worker; data must be worker-owned.
Worker_Callbacks :: struct {
    method: gio.Method_Call,
    get_property: gio.Get_Property,
    set_property: gio.Set_Property,
    data: rawptr,
}

// Worker_Config copies bounded native setup facts before the worker starts.
Worker_Config :: struct {
    address: string,
    discover: bool,
    xml: string,
    interface: string,
    path: string,
    timer_ms: u32,
    callbacks: Worker_Callbacks,
    provider: bool,
    publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue,
    events: proc "c" (rawptr, ^portable.Event_Intent) -> bool,
    event_data: rawptr,
    window_name: string,
}

// Worker_Diagnostics copies only scalar observations and bounded native error text.
Worker_Diagnostics :: struct {
    status: Worker_Status,
    failure: Worker_Failure,
    error_code: c.int,
    error_text: [WORKER_ERROR_CAPACITY]u8,
    error_length: int,
    unique_name: [WORKER_NAME_CAPACITY]u8,
    unique_length: int,
    ticks: u64,
    callbacks: u64,
    thread_id: int,
    callback_thread_id: int,
    reconnects: u64,
    registry_reconnects: u64,
    registry_embeds: u64,
}

// Worker owns native GIO handles and fixed transport tables; callbacks never own UI.
Worker :: struct #align(64) {
    backing: [WORKER_BACKING_CAPACITY]u8,
    mutex: sync.Mutex,
    changed: sync.Cond,
    thread: ^thread.Thread,
    allocator: tlsf.Allocator,
    allocator_ready: bool,
    stop: bool,
    status: Worker_Status,
    failure: Worker_Failure,
    diagnostics: Worker_Diagnostics,
    actions: portable.Action_Queue,
    address: [WORKER_ADDRESS_CAPACITY]u8,
    discover: bool,
    xml: [WORKER_XML_CAPACITY]u8,
    interface: [WORKER_NAME_CAPACITY]u8,
    path: [WORKER_NAME_CAPACITY]u8,
    timer_ms: u32,
    callbacks: Worker_Callbacks,
    main_context: ^glib.Main_Context,
    connection: ^gio.Dbus_Connection,
    cancellable: ^gio.Cancellable,
    connecting: bool,
    connected_once: bool,
    reconnect_at: u64,
    node: ^gio.Dbus_Node_Info,
    interface_info: ^gio.Dbus_Interface_Info,
    registration: u32,
    timer: ^glib.Source,
    timer_id: u32,
    vtable: gio.Dbus_Interface_Vtable,
    provider: Provider,
    provider_enabled: bool,
}

// worker_copy copies bounded C strings with one terminator and no heap allocation.
worker_copy :: proc(destination: []u8, source: string) -> bool {
    if len(source) >= len(destination) {
        return false
    }
    for byte in transmute([]u8)source {
        if byte == 0 {
            return false
        }
    }
    copy(destination, transmute([]u8)source)
    destination[len(source)] = 0
    return true
}

// worker_config_valid rejects invalid setup before starting any native resource.
worker_config_valid :: proc(config: Worker_Config) -> bool {
    if len(config.address) >= WORKER_ADDRESS_CAPACITY ||
       len(config.address) == 0 && !config.discover {
        return false
    }
    if len(config.xml) == 0 && len(config.interface) == 0 && len(config.path) == 0 {
        return true
    }
    return len(config.xml) > 0 && len(config.xml) < WORKER_XML_CAPACITY &&
        len(config.interface) > 0 && len(config.interface) < WORKER_NAME_CAPACITY &&
        len(config.path) > 0 && len(config.path) < WORKER_NAME_CAPACITY
}

// worker_start starts a dedicated owner thread without blocking on native startup.
worker_start :: proc(worker: ^Worker, config: Worker_Config) -> bool {
    if worker == nil || worker^.thread != nil || !worker_config_valid(config) {
        return false
    }
    if !worker_configure(worker, config) {
        return false
    }
    if tlsf.init_from_buffer(&worker^.allocator, worker^.backing[:]) != .None {
        return false
    }
    worker^.allocator_ready = true
    worker^.stop = false
    worker^.connecting = false
    worker^.connected_once = false
    worker^.reconnect_at = 0
    worker^.status = .Starting
    worker^.failure = .None
    worker^.diagnostics = {}
    worker^.actions = {}
    saved := context.allocator
    context.allocator = tlsf.allocator(&worker^.allocator)
    worker^.thread = thread.create_and_start_with_data(rawptr(worker), worker_entry)
    context.allocator = saved
    if worker^.thread == nil {
        tlsf.destroy(&worker^.allocator)
        worker^.allocator_ready = false
        worker^.failure = .Thread
        worker^.status = .Failed
        return false
    }
    return true
}

// worker_configure copies bounded setup and provider ownership before thread start.
worker_configure :: proc(worker: ^Worker, config: Worker_Config) -> bool {
    if !worker_copy(worker^.address[:], config.address) ||
       !worker_copy(worker^.xml[:], config.xml) ||
       !worker_copy(worker^.interface[:], config.interface) ||
       !worker_copy(worker^.path[:], config.path) {
        return false
    }
    worker^.callbacks = config.callbacks
    worker^.discover = config.discover
    worker^.provider_enabled = config.provider
    worker^.provider.publication = config.publication
    worker^.provider.actions = config.actions
    worker^.provider.events = config.events
    worker^.provider.event_data = config.event_data
    if len(config.window_name) < len(worker^.provider.window_name) {
        copy(worker^.provider.window_name[:], transmute([]u8)config.window_name)
        worker^.provider.window_name_length = len(config.window_name)
    }
    worker^.timer_ms = config.timer_ms if config.timer_ms != 0 else 10
    return true
}

// Resolve the ordinary session bus on the GIO worker, before asking the AT-SPI launcher.
worker_session_address :: proc(destination: []u8) -> int {
    error: ^glib.Error
    address := gio.g_dbus_address_get_for_bus_sync(.Session, nil, &error)
    if address == nil {
        if error != nil {
            glib.g_error_free(error)
        }
        return 0
    }
    defer glib.g_free(rawptr(address))
    text := string(address)
    if len(text) == 0 || len(text) >= len(destination) {
        return 0
    }
    return len(text) if worker_copy(destination, text) else 0
}

// worker_wait_ready waits for explicit startup readiness or failure without SDL work.
worker_wait_ready :: proc(worker: ^Worker, timeout: time.Duration) -> Worker_Status {
    if worker == nil {
        return .Failed
    }
    sync.mutex_lock(&worker^.mutex)
    defer sync.mutex_unlock(&worker^.mutex)
    start := time.tick_now()
    for worker^.status == .Starting && time.tick_since(start) < timeout {
        remaining := timeout - time.tick_since(start)
        if !sync.cond_wait_with_timeout(&worker^.changed, &worker^.mutex, remaining) {
            break
        }
    }
    return worker^.status
}

// worker_diagnostics copies synchronized scalar lifecycle and bounded native errors.
worker_diagnostics :: proc(worker: ^Worker) -> Worker_Diagnostics {
    if worker == nil {
        return {}
    }
    sync.mutex_lock(&worker^.mutex)
    defer sync.mutex_unlock(&worker^.mutex)
    result := worker^.diagnostics
    result.status = worker^.status
    result.failure = worker^.failure
    return result
}

// worker_stop requests shutdown, joins the GIO owner, and releases its fixed allocator.
worker_stop :: proc(worker: ^Worker) {
    if worker == nil || worker^.thread == nil {
        return
    }
    sync.mutex_lock(&worker^.mutex)
    worker^.stop = true
    sync.mutex_unlock(&worker^.mutex)
    thread.destroy(worker^.thread)
    worker^.thread = nil
    if worker^.allocator_ready {
        tlsf.destroy(&worker^.allocator)
        worker^.allocator_ready = false
    }
}

// worker_set_status publishes only synchronized scalar startup state.
worker_set_status :: proc(
    worker: ^Worker, status: Worker_Status, failure: Worker_Failure) {
    sync.mutex_lock(&worker^.mutex)
    worker^.status = status
    worker^.failure = failure
    sync.cond_broadcast(&worker^.changed)
    sync.mutex_unlock(&worker^.mutex)
}

// worker_record_error copies bounded native error text before freeing its GError.
worker_record_error :: proc(worker: ^Worker, error: ^glib.Error) {
    if error == nil {
        return
    }
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.error_code = error^.code
    message := string(error^.message)
    count := min(len(message), len(worker^.diagnostics.error_text))
    copy(worker^.diagnostics.error_text[:], transmute([]u8)message[:count])
    worker^.diagnostics.error_length = count
    sync.mutex_unlock(&worker^.mutex)
}

// worker_entry owns GLib setup, dispatch, callback scratch, and native teardown.
worker_entry :: proc(data: rawptr) {
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.thread_id = sync.current_thread_id()
    sync.mutex_unlock(&worker^.mutex)
    if worker_setup(worker) {
        worker_run(worker)
    }
    worker_teardown(worker)
    worker_set_status(worker, .Stopped, worker^.failure)
}

// worker_setup creates and registers all native resources on the GIO worker.
worker_setup :: proc(worker: ^Worker) -> bool {
    worker^.main_context = glib.g_main_context_new()
    if worker^.main_context == nil {
        worker_set_status(worker, .Failed, .Context)
        return false
    }
    glib.g_main_context_push_thread_default(worker^.main_context)
    if !worker_timer(worker) {
        return false
    }
    if worker^.discover && worker^.address[0] == 0 &&
       worker_session_address(worker^.address[:]) == 0 {
        worker_set_status(worker, .Failed, .Connection)
        return false
    }
    worker_connect(worker)
    return true
}

// worker_connect starts asynchronous GIO connection on the private GLib context.
worker_connect :: proc(worker: ^Worker) {
    if worker^.cancellable != nil {
        gobject.g_object_unref(rawptr(worker^.cancellable))
    }
    worker^.cancellable = gio.g_cancellable_new()
    worker^.connecting = true
    gio.g_dbus_connection_new_for_address(
        cast(cstring)&worker^.address[0],
        {.Authentication_Client, .Message_Bus_Connection}, nil, worker^.cancellable,
        worker_connection_ready, rawptr(worker))
}

// worker_connection_ready completes connection and registration on the GIO worker.
worker_connection_ready :: proc "c" (
    source: rawptr, result: ^gio.Async_Result, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker^.connecting = false
    error: ^glib.Error
    worker^.connection = gio.g_dbus_connection_new_for_address_finish(result, &error)
    if worker^.connection == nil {
        worker_connection_failed(worker, error)
        return
    }
    gio.g_dbus_connection_set_exit_on_close(worker^.connection, 0)
    if worker^.discover && !worker^.connected_once {
        worker_discover_address(worker)
        return
    }
    if worker^.connected_once {
        sync.mutex_lock(&worker^.mutex)
        worker^.diagnostics.reconnects += 1
        sync.mutex_unlock(&worker^.mutex)
    }
    worker^.connected_once = true
    worker_connection_name(worker)
    worker_connection_registered(worker)
}

// Retain a failed connection explicitly, except during orderly shutdown.
worker_connection_failed :: proc(worker: ^Worker, error: ^glib.Error) {
    worker_record_error(worker, error)
    if error != nil {
        glib.g_error_free(error)
    }
    if worker_stopping(worker) {
        return
    }
    if worker^.connected_once {
        worker^.reconnect_at = provider_now_ns() + u64(time.Second)
        worker_set_status(worker, .Starting, .None)
    } else {
        worker_set_status(worker, .Failed, .Connection)
    }
}

// Ask the standard launcher for the separate AT-SPI bus without blocking SDL.
worker_discover_address :: proc(worker: ^Worker) {
    worker^.connecting = true
    gio.g_dbus_connection_call(worker^.connection, "org.a11y.Bus", "/org/a11y/bus",
        "org.a11y.Bus", "GetAddress", glib.g_variant_new_tuple(nil, 0), nil, {},
        4000, worker^.cancellable, worker_discovered_address, rawptr(worker))
}

// Connect to the copied AT-SPI address, never to the ordinary session bus.
worker_discovered_address :: proc "c" (
    source: rawptr, result: ^gio.Async_Result, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker^.connecting = false
    if source != rawptr(worker^.connection) {
        return
    }
    error: ^glib.Error
    reply := gio.g_dbus_connection_call_finish(worker^.connection, result, &error)
    if reply == nil {
        worker_record_error(worker, error)
        if error != nil {
            glib.g_error_free(error)
        }
        if !worker_stopping(worker) {
            worker_set_status(worker, .Failed, .Connection)
        }
        return
    }
    defer glib.g_variant_unref(reply)
    if !worker_accept_discovered_address(worker, reply) {
        worker_set_status(worker, .Failed, .Connection)
        return
    }
    worker^.discover = false
    gobject.g_object_unref(rawptr(worker^.connection))
    worker^.connection = nil
    worker_connect(worker)
}

// Validate the returned D-Bus string and retain it before releasing the lookup connection.
worker_accept_discovered_address :: proc(worker: ^Worker, reply: ^glib.Variant) -> bool {
    if string(glib.g_variant_get_type_string(reply)) != "(s)" {
        return false
    }
    child := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(child)
    address := glib.g_variant_get_string(child, nil)
    if address == nil || len(string(address)) == 0 {
        return false
    }
    return worker_copy(worker^.address[:], string(address))
}

// Observe owner-requested shutdown without racing the synchronized stop flag.
worker_stopping :: proc(worker: ^Worker) -> bool {
    sync.mutex_lock(&worker^.mutex)
    defer sync.mutex_unlock(&worker^.mutex)
    return worker^.stop
}

// worker_connection_registered completes provider or generic registration after connection.
worker_connection_registered :: proc(worker: ^Worker) {
    sync.mutex_lock(&worker^.mutex)
    stop := worker^.stop
    sync.mutex_unlock(&worker^.mutex)
    if stop {
        return
    }
    if worker^.provider_enabled {
        if provider_setup(worker) {
            worker_set_status(worker, .Ready, .None)
        } else {
            worker_set_status(worker, .Failed, .Registration)
        }
    } else if worker^.xml[0] == 0 || worker_register(worker) {
        worker_set_status(worker, .Ready, .None)
    }
}

// worker_reconnect_service retains the worker and retries only after a successful session.
worker_reconnect_service :: proc(worker: ^Worker) {
    if !worker^.provider_enabled {
        return
    }
    if worker^.connection != nil &&
       gio.g_dbus_connection_is_closed(worker^.connection) != 0 {
        if worker^.provider_enabled {
            provider_disconnect(worker)
        }
        gobject.g_object_unref(rawptr(worker^.connection))
        worker^.connection = nil
        worker^.reconnect_at = provider_now_ns() + u64(time.Second)
        worker_set_status(worker, .Starting, .None)
    }
    if worker^.connection == nil && worker^.connected_once && !worker^.connecting &&
       provider_now_ns() >= worker^.reconnect_at {
        worker_connect(worker)
    }
}

// worker_connection_name copies the unique bus name into synchronized diagnostics.
worker_connection_name :: proc(worker: ^Worker) {
    name := string(gio.g_dbus_connection_get_unique_name(worker^.connection))
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.unique_length =
        min(len(name), len(worker^.diagnostics.unique_name))
    copy(worker^.diagnostics.unique_name[:],
        transmute([]u8)name[:worker^.diagnostics.unique_length])
    sync.mutex_unlock(&worker^.mutex)
}

// worker_register parses owned XML and installs a stable vtable on the worker.
worker_register :: proc(worker: ^Worker) -> bool {
    error: ^glib.Error
    worker^.node = gio.g_dbus_node_info_new_for_xml(cast(cstring)&worker^.xml[0], &error)
    if worker^.node == nil {
        worker_record_error(worker, error)
        if error != nil {
            glib.g_error_free(error)
        }
        worker_set_status(worker, .Failed, .Xml)
        return false
    }
    worker^.interface_info = gio.g_dbus_node_info_lookup_interface(
        worker^.node, cast(cstring)&worker^.interface[0])
    if worker^.interface_info == nil {
        worker_set_status(worker, .Failed, .Interface)
        return false
    }
    return worker_register_object(worker)
}

// worker_register_object retains vtable storage through registration lifetime.
worker_register_object :: proc(worker: ^Worker) -> bool {
    worker^.vtable = {
        method_call = worker_method,
        get_property = worker_get_property,
        set_property = worker_set_property,
    }
    error: ^glib.Error
    worker^.registration = gio.g_dbus_connection_register_object(
        worker^.connection, cast(cstring)&worker^.path[0], worker^.interface_info,
        &worker^.vtable, rawptr(worker), nil, &error)
    if worker^.registration == 0 {
        worker_record_error(worker, error)
        if error != nil {
            glib.g_error_free(error)
        }
        worker_set_status(worker, .Failed, .Registration)
        return false
    }
    return true
}

// worker_timer attaches the wake source to the private context, never the global one.
worker_timer :: proc(worker: ^Worker) -> bool {
    worker^.timer = glib.g_timeout_source_new(worker^.timer_ms)
    if worker^.timer == nil {
        worker_set_status(worker, .Failed, .Timer)
        return false
    }
    glib.g_source_set_callback(worker^.timer, worker_tick, rawptr(worker), nil)
    worker^.timer_id = glib.g_source_attach(worker^.timer, worker^.main_context)
    if worker^.timer_id == 0 {
        worker_set_status(worker, .Failed, .Timer)
        return false
    }
    return true
}

// worker_run dispatches only private-context events and resets each iteration's scratch.
worker_run :: proc(worker: ^Worker) {
    for {
        defer free_all(context.temp_allocator)
        sync.mutex_lock(&worker^.mutex)
        stop := worker^.stop
        sync.mutex_unlock(&worker^.mutex)
        if stop {
            return
        }
        _ = glib.g_main_context_iteration(worker^.main_context, 1)
    }
}

// worker_teardown releases registrations, source, XML, connection, and context in order.
worker_teardown :: proc(worker: ^Worker) {
    portable.action_queue_close(&worker^.actions)
    if worker^.provider_enabled {
        provider_teardown(worker)
    }
    worker_cancel_connect(worker)
    if worker^.registration != 0 {
        _ = gio.g_dbus_connection_unregister_object(
            worker^.connection, worker^.registration)
        worker^.registration = 0
    }
    if worker^.timer != nil {
        glib.g_source_destroy(worker^.timer)
        glib.g_source_unref(worker^.timer)
        worker^.timer = nil
    }
    if worker^.node != nil {
        gio.g_dbus_node_info_unref(worker^.node)
        worker^.node = nil
    }
    if worker^.connection != nil {
        worker_close_connection(worker)
    }
    if worker^.main_context != nil {
        glib.g_main_context_pop_thread_default(worker^.main_context)
        glib.g_main_context_unref(worker^.main_context)
        worker^.main_context = nil
    }
}

// worker_cancel_connect drains cancellation callbacks before releasing worker data.
worker_cancel_connect :: proc(worker: ^Worker) {
    if worker^.connecting {
        gio.g_cancellable_cancel(worker^.cancellable)
        for worker^.connecting {
            _ = glib.g_main_context_iteration(worker^.main_context, 1)
        }
    }
    if worker^.cancellable != nil {
        gobject.g_object_unref(rawptr(worker^.cancellable))
        worker^.cancellable = nil
    }
}

// worker_close_connection releases the GIO connection and any native close error.
worker_close_connection :: proc(worker: ^Worker) {
    error: ^glib.Error
    _ = gio.g_dbus_connection_close_sync(worker^.connection, nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
    gobject.g_object_unref(rawptr(worker^.connection))
    worker^.connection = nil
}

// worker_tick records a private-context heartbeat and resets callback scratch on exit.
worker_tick :: proc "c" (data: rawptr) -> c.int {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker_reconnect_service(worker)
    if worker^.provider_enabled {
        provider_service(worker)
    }
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.ticks += 1
    sync.mutex_unlock(&worker^.mutex)
    return 1
}

// worker_callback records callback-thread identity without mutating display state.
worker_callback :: proc(worker: ^Worker) {
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.callbacks += 1
    worker^.diagnostics.callback_thread_id = sync.current_thread_id()
    sync.mutex_unlock(&worker^.mutex)
}

// worker_method dispatches a GIO method and resets all callback-local scratch.
worker_method :: proc "c" (
    connection: ^gio.Dbus_Connection, sender, path, interface, method: cstring,
    parameters: ^glib.Variant, invocation: ^gio.Dbus_Method_Invocation, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker_callback(worker)
    if worker^.provider_enabled {
        provider_method(worker, path, {
            interface = interface,
            method = method,
            parameters = parameters,
            invocation = invocation,
        })
        return
    }
    if worker^.callbacks.method != nil {
        worker^.callbacks.method(connection, sender, path, interface, method,
            parameters, invocation, worker^.callbacks.data)
    } else {
        gio.g_dbus_method_invocation_return_dbus_error(invocation,
            "org.euclid.Accessibility.Unsupported", "Unsupported method")
    }
}

// worker_get_property dispatches a property and resets all callback-local scratch.
worker_get_property :: proc "c" (
    connection: ^gio.Dbus_Connection, sender, path, interface, property: cstring,
    error: ^^glib.Error, data: rawptr) -> ^glib.Variant {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker_callback(worker)
    if worker^.provider_enabled {
        value := provider_get(worker, path, interface, property)
        if value == nil && error != nil && error^ == nil {
            worker_property_error(error)
        }
        return value
    }
    if worker^.callbacks.get_property != nil {
        return worker^.callbacks.get_property(connection, sender, path, interface,
            property, error, worker^.callbacks.data)
    }
    if error != nil && error^ == nil {
        worker_property_error(error)
    }
    return nil
}

// worker_property_error supplies GIO's required error when a property cannot resolve.
worker_property_error :: proc(error: ^^glib.Error) {
    glib.g_set_error_literal(error, gio.g_dbus_error_quark(), 16,
        "Accessible property is unavailable")
}

// worker_set_property dispatches a property write and resets all callback-local scratch.
worker_set_property :: proc "c" (
    connection: ^gio.Dbus_Connection, sender, path, interface, property: cstring,
    value: ^glib.Variant, error: ^^glib.Error, data: rawptr) -> c.int {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    worker_callback(worker)
    if worker^.provider_enabled {
        accepted := provider_set(worker, path, interface, property, value)
        if accepted == 0 && error != nil && error^ == nil {
            worker_property_error(error)
        }
        return accepted
    }
    if worker^.callbacks.set_property != nil {
        return worker^.callbacks.set_property(connection, sender, path, interface,
            property, value, error, worker^.callbacks.data)
    }
    if error != nil && error^ == nil {
        worker_property_error(error)
    }
    return 0
}
