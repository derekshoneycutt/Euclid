#+build linux
package linux_gio

import "base:runtime"
import "core:c"
import "core:sync"
import "core:mem/tlsf"
import "core:time"
import vmem "core:mem/virtual"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import gobject "../../../../../libs/gobject"
import portable "../../../../accessibility"

PROVIDER_INTERFACE_COUNT :: 9
PROVIDER_PENDING_CAPACITY :: 64
PROVIDER_PATH_CAPACITY :: 96
PROVIDER_NAME_CAPACITY :: 128

Provider_Interface :: enum u8 {
    Accessible,
    Application,
    Component,
    Action,
    Value,
    Cache,
    Text,
    Editable_Text,
    Selection,
}

Provider_Object :: struct {
    id: u64,
    path: [PROVIDER_PATH_CAPACITY]u8,
    path_length: int,
    registrations: [PROVIDER_INTERFACE_COUNT]u32,
    interfaces: u16,
    retired: bool,
    states: [2]u32,
    prior_states: [2]u32,
}

Provider_Pending :: struct {
    invocation: ^gio.Dbus_Method_Invocation,
    token: portable.Action_Token,
    target: portable.Action_Target,
    deadline: u64,
    occupied: bool,
}

// Provider owns only worker-local cache paths, native registrations, and pending refs.
Provider :: struct {
    publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue,
    events: proc "c" (rawptr, ^portable.Event_Intent) -> bool,
    event_data: rawptr,
    arena: vmem.Arena,
    allocator: tlsf.Allocator,
    allocator_ready: bool,
    objects: map[u64]Provider_Object,
    nodes: [PROVIDER_INTERFACE_COUNT]^gio.Dbus_Node_Info,
    infos: [PROVIDER_INTERFACE_COUNT]^gio.Dbus_Interface_Info,
    cache_registration: u32,
    pending: [PROVIDER_PENDING_CAPACITY]Provider_Pending,
    parent_name: [PROVIDER_NAME_CAPACITY]u8,
    parent_path: [PROVIDER_PATH_CAPACITY]u8,
    parent_name_length: int,
    parent_path_length: int,
    window_name: [PROVIDER_NAME_CAPACITY]u8,
    window_name_length: int,
    bus_name: [PROVIDER_NAME_CAPACITY]u8,
    bus_name_length: int,
    generation: u64,
    session: u64,
    next_token: u64,
    application_id: c.int,
    global_known: bool,
    global_x: i32,
    global_y: i32,
    registry_error: bool,
    embedding: bool,
    embed_type: ^glib.Variant_Type,
    embedded: bool,
    watching: bool,
    watch_at: u64,
    registry_owner: [PROVIDER_NAME_CAPACITY]u8,
    registry_owner_length: int,
    focused_id: u64,
    ready_signaled: bool,
}

// provider_start allocates worker-owned variable cache storage without display TLSF.
provider_start :: proc(worker: ^Worker) -> bool {
    provider := &worker^.provider
    if provider^.allocator_ready {
        provider^.session += 1
        provider^.next_token = 0
        return true
    }
    if vmem.arena_init_growing(&provider^.arena) != nil {
        return false
    }
    if tlsf.init_from_allocator(&provider^.allocator,
        vmem.arena_allocator(&provider^.arena), 64 * 1024, 64 * 1024) != .None {
        vmem.arena_destroy(&provider^.arena)
        return false
    }
    provider^.allocator_ready = true
    provider^.session += 1
    provider^.next_token = 0
    allocator := tlsf.allocator(&provider^.allocator)
    objects, error := make(map[u64]Provider_Object, 64, allocator)
    if error != nil {
        tlsf.destroy(&provider^.allocator)
        vmem.arena_destroy(&provider^.arena)
        provider^.allocator_ready = false
        return false
    }
    provider^.objects = objects
    return true
}

// provider_setup exports root/window/cache and starts asynchronous registry embedding.
provider_setup :: proc(worker: ^Worker) -> bool {
    provider := &worker^.provider
    worker^.vtable = {
        method_call = worker_method,
        get_property = worker_get_property,
        set_property = worker_set_property,
    }
    if !provider_start(worker) {
        return false
    }
    provider^.bus_name = {}
    provider_copy_name(
        provider, string(gio.g_dbus_connection_get_unique_name(worker^.connection)))
    if provider^.nodes[0] == nil && !provider_parse_interfaces(worker) {
        return false
    }
    if !provider_register_root(worker) || !provider_register_window(worker) ||
       !provider_register_cache(worker) {
        return false
    }
    provider_sync(worker)
    provider_ready(worker)
    provider_embed(worker)
    return true
}

// provider_disconnect preserves tombstones while rejecting old native invocations.
provider_disconnect :: proc(worker: ^Worker) {
    provider := &worker^.provider
    provider_teardown_pending(worker, "Provider disconnected", .Stale)
    provider^.cache_registration = 0
    for id, object in provider^.objects {
        detached := object
        detached.registrations = {}
        provider^.objects[id] = detached
    }
    provider^.generation = 0
    provider^.ready_signaled = false
    provider^.embedded = false
    provider^.registry_error = false
    provider^.embedding = false
    provider^.watching = false
    provider^.watch_at = 0
    provider^.registry_owner = {}
    provider^.registry_owner_length = 0
    provider^.parent_name = {}
    provider^.parent_name_length = 0
    provider^.parent_path = {}
    provider^.parent_path_length = 0
}

// provider_copy_name retains the connection's unique name in worker-owned fixed storage.
provider_copy_name :: proc(provider: ^Provider, name: string) {
    provider^.bus_name_length = min(len(name), len(provider^.bus_name) - 1)
    copy(provider^.bus_name[:], transmute([]u8)name[:provider^.bus_name_length])
}

// provider_name returns a worker-owned C string for native references.
provider_name :: proc(provider: ^Provider) -> cstring {
    return cstring(&provider^.bus_name[0])
}

// provider_interface_name returns the exact D-Bus interface vocabulary.
provider_interface_name :: proc(interface: Provider_Interface) -> cstring {
    switch interface {
    case .Accessible:
        return "org.a11y.atspi.Accessible"
    case .Application:
        return "org.a11y.atspi.Application"
    case .Component:
        return "org.a11y.atspi.Component"
    case .Action:
        return "org.a11y.atspi.Action"
    case .Value:
        return "org.a11y.atspi.Value"
    case .Cache:
        return "org.a11y.atspi.Cache"
    case .Text:
        return "org.a11y.atspi.Text"
    case .Editable_Text:
        return "org.a11y.atspi.EditableText"
    case .Selection:
        return "org.a11y.atspi.Selection"
    }
    return nil
}

// provider_interface_xml selects authored narrow AT-SPI signatures.
provider_interface_xml :: proc(interface: Provider_Interface) -> cstring {
    switch interface {
    case .Accessible:
        return ACCESSIBLE_XML
    case .Application:
        return APPLICATION_XML
    case .Component:
        return COMPONENT_XML
    case .Action:
        return ACTION_XML
    case .Value:
        return VALUE_XML
    case .Cache:
        return CACHE_XML
    case .Text:
        return TEXT_XML
    case .Editable_Text:
        return EDITABLE_TEXT_XML
    case .Selection:
        return SELECTION_XML
    }
    return nil
}

// provider_parse_interfaces parses and retains each GIO introspection node on the worker.
provider_parse_interfaces :: proc(worker: ^Worker) -> bool {
    provider := &worker^.provider
    for interface in Provider_Interface {
        error: ^glib.Error
        node := gio.g_dbus_node_info_new_for_xml(
            provider_interface_xml(interface), &error)
        if node == nil {
            if error != nil {
                glib.g_error_free(error)
            }
            return false
        }
        provider^.nodes[int(interface)] = node
        provider^.infos[int(interface)] = gio.g_dbus_node_info_lookup_interface(
            node, provider_interface_name(interface))
        if provider^.infos[int(interface)] == nil {
            return false
        }
    }
    return true
}

// provider_register registers one interface while retaining stable vtable storage.
provider_register :: proc(
    worker: ^Worker, path: cstring, interface: Provider_Interface) -> u32 {
    error: ^glib.Error
    registration := gio.g_dbus_connection_register_object(worker^.connection, path,
        worker^.provider.infos[int(interface)], &worker^.vtable,
        rawptr(worker), nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
    return registration
}

// provider_register_root exports one application root, separate from any GTK tree.
provider_register_root :: proc(worker: ^Worker) -> bool {
    object: Provider_Object = {
        id = portable.SYNTHETIC_ROOT_ID,
        path_length = len(ROOT_PATH),
    }
    copy(object.path[:], transmute([]u8)string(ROOT_PATH))
    return provider_register_object(
        worker, &object, .Accessible, .Component, .Application)
}

// provider_register_window exports a named Frame distinct from the application root.
provider_register_window :: proc(worker: ^Worker) -> bool {
    object: Provider_Object = {
        id = 0,
        path_length = len(WINDOW_PATH),
    }
    copy(object.path[:], transmute([]u8)string(WINDOW_PATH))
    return provider_register_object(worker, &object, .Accessible, .Component)
}

// provider_register_cache exports the AT-SPI bulk cache at its conventional path.
provider_register_cache :: proc(worker: ^Worker) -> bool {
    worker^.provider.cache_registration = provider_register(worker, CACHE_PATH, .Cache)
    return worker^.provider.cache_registration != 0
}

// provider_register_object stores registrations and path backing in the worker allocator.
provider_register_object :: proc(
    worker: ^Worker, object: ^Provider_Object,
    first, second: Provider_Interface, third: Provider_Interface = .Cache) -> bool {
    path := cstring(&object^.path[0])
    interfaces := [?]Provider_Interface{first, second, third}
    for interface, index in interfaces {
        if index == 2 && interface == .Cache {
            break
        }
        id := provider_register(worker, path, interface)
        if id == 0 {
            for prior in object^.registrations {
                if prior != 0 {
                    _ = gio.g_dbus_connection_unregister_object(worker^.connection, prior)
                }
            }
            return false
        }
        object^.registrations[int(interface)] = id
        object^.interfaces |= u16(1 << u8(interface))
    }
    worker^.provider.objects[object^.id] = object^
    return true
}

// provider_teardown unregisters objects and releases worker-owned cache backing.
provider_teardown :: proc(worker: ^Worker) {
    provider := &worker^.provider
    provider_teardown_pending(worker, "Provider shutdown", .Closing)
    provider_release_async(worker)
    provider_teardown_objects(worker)
    for node in provider^.nodes {
        if node != nil {
            gio.g_dbus_node_info_unref(node)
        }
    }
    provider^.nodes = {}
    provider^.infos = {}
    if provider^.allocator_ready {
        tlsf.destroy(&provider^.allocator)
        vmem.arena_destroy(&provider^.arena)
        provider^.allocator_ready = false
    }
    provider^.generation = 0
    provider^.ready_signaled = false
    provider^.embedded = false
    provider^.registry_error = false
    provider^.watching = false
    provider^.watch_at = 0
    provider^.registry_owner = {}
    provider^.registry_owner_length = 0
    provider^.parent_name = {}
    provider^.parent_name_length = 0
    provider^.parent_path = {}
    provider^.parent_path_length = 0
    provider^.application_id = 0
}

// provider_teardown_pending resolves every native invocation before releasing worker data.
provider_teardown_pending :: proc(
    worker: ^Worker, message: cstring, outcome: portable.Action_Outcome) {
    provider := &worker^.provider
    for &pending in provider^.pending {
        if pending.occupied {
            if provider^.actions != nil {
                _ = portable.action_queue_complete(provider^.actions, {
                    token = pending.token,
                    target = pending.target,
                    outcome = outcome,
                })
            }
            if pending.invocation != nil {
                variant_error(pending.invocation, message)
                gobject.g_object_unref(rawptr(pending.invocation))
            }
            pending = {}
        }
    }
}

// provider_teardown_objects unregisters root/window/cache and every current control.
provider_teardown_objects :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if provider^.cache_registration != 0 && worker^.connection != nil {
        _ = gio.g_dbus_connection_unregister_object(worker^.connection,
            provider^.cache_registration)
        provider^.cache_registration = 0
    }
    for _, object in provider^.objects {
        for registration in object.registrations {
            if registration != 0 && worker^.connection != nil {
                _ = gio.g_dbus_connection_unregister_object(
                    worker^.connection, registration)
            }
        }
    }
    delete(provider^.objects)
}

// provider_release_async cancels outstanding registry calls before releasing their type.
provider_release_async :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if provider^.embedding || provider^.watching {
        gio.g_cancellable_cancel(worker^.cancellable)
        for provider^.embedding || provider^.watching {
            _ = glib.g_main_context_iteration(worker^.main_context, 1)
        }
    }
    if provider^.embed_type != nil {
        glib.g_variant_type_free(provider^.embed_type)
        provider^.embed_type = nil
    }
}

// provider_embed registers Euclid's own root with the AT-SPI registry asynchronously.
provider_embed :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if provider^.embedding {
        return
    }
    if provider^.embed_type == nil {
        provider^.embed_type = glib.g_variant_type_new("((so))")
    }
    reference := provider_ref(provider, ROOT_PATH)
    children: [1]^glib.Variant = {reference}
    parameters := variant_tuple(children[:])
    provider^.embedding = true
    gio.g_dbus_connection_call(worker^.connection, "org.a11y.atspi.Registry",
        ROOT_PATH, "org.a11y.atspi.Socket", "Embed", parameters, provider^.embed_type,
        {}, 4000, worker^.cancellable, provider_embedded, rawptr(worker))
}

// provider_embedded copies only registry reference bytes and frees native results.
provider_embedded :: proc "c" (
    source: rawptr, result: ^gio.Async_Result, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    provider := &worker^.provider
    if source != rawptr(worker^.connection) {
        return
    }
    provider^.embedding = false
    error: ^glib.Error
    reply := gio.g_dbus_connection_call_finish(worker^.connection, result, &error)
    if reply == nil {
        provider^.registry_error = true
        provider^.embedded = false
        if error != nil {
            glib.g_error_free(error)
        }
        return
    }
    defer glib.g_variant_unref(reply)
    reference := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(reference)
    name := glib.g_variant_get_child_value(reference, 0)
    defer glib.g_variant_unref(name)
    path := glib.g_variant_get_child_value(reference, 1)
    defer glib.g_variant_unref(path)
    provider_copy_parent(provider, name, path)
    provider^.registry_error = false
    provider^.embedded = true
    sync.mutex_lock(&worker^.mutex)
    worker^.diagnostics.registry_embeds += 1
    sync.mutex_unlock(&worker^.mutex)
    provider_ready(worker)
}

// provider_watch_registry checks bus ownership without auto-starting desktop services.
provider_watch_registry :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if worker^.connection == nil || provider^.watching ||
       provider_now_ns() < provider^.watch_at {
        return
    }
    provider^.watch_at = provider_now_ns() + u64(500 * time.Millisecond)
    provider^.watching = true
    children := [?]^glib.Variant{glib.g_variant_new_string("org.a11y.atspi.Registry")}
    parameters := variant_tuple(children[:])
    gio.g_dbus_connection_call(worker^.connection, "org.freedesktop.DBus",
        "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
        parameters, nil, {}, 1000, worker^.cancellable,
        provider_watch_ready, rawptr(worker))
}

// provider_watch_ready re-embeds only when the private registry owner changes.
provider_watch_ready :: proc "c" (
    source: rawptr, result: ^gio.Async_Result, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    worker := cast(^Worker)data
    provider := &worker^.provider
    if source != rawptr(worker^.connection) {
        return
    }
    provider^.watching = false
    error: ^glib.Error
    reply := gio.g_dbus_connection_call_finish(worker^.connection, result, &error)
    if reply == nil {
        if error != nil {
            glib.g_error_free(error)
        }
        provider^.registry_error = true
        provider^.embedded = false
        return
    }
    defer glib.g_variant_unref(reply)
    owner := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(owner)
    provider_registry_owner(worker, string(glib.g_variant_get_string(owner, nil)))
}

// provider_registry_owner preserves the prior owner to detect registry-only restarts.
provider_registry_owner :: proc(worker: ^Worker, name: string) {
    provider := &worker^.provider
    previous := string(provider^.registry_owner[:provider^.registry_owner_length])
    if previous == name {
        if !provider^.embedded && !provider^.embedding {
            provider_embed(worker)
        }
        return
    }
    initial := provider^.registry_owner_length == 0
    if provider^.registry_owner_length > 0 {
        sync.mutex_lock(&worker^.mutex)
        worker^.diagnostics.registry_reconnects += 1
        sync.mutex_unlock(&worker^.mutex)
        provider^.ready_signaled = false
    }
    provider^.registry_owner = {}
    provider^.registry_owner_length = min(len(name), len(provider^.registry_owner) - 1)
    copy(provider^.registry_owner[:],
        transmute([]u8)name[:provider^.registry_owner_length])
    if initial && provider^.embedded {
        return
    }
    provider^.embedded = false
    provider^.parent_name = {}
    provider^.parent_name_length = 0
    provider^.parent_path = {}
    provider^.parent_path_length = 0
    if !provider^.embedding {
        provider_embed(worker)
    }
}

// provider_copy_parent retains only bounded registry reference strings.
provider_copy_parent :: proc(provider: ^Provider, name, path: ^glib.Variant) {
    name_text := string(glib.g_variant_get_string(name, nil))
    path_text := string(glib.g_variant_get_string(path, nil))
    provider^.parent_name_length = min(len(name_text), len(provider^.parent_name) - 1)
    provider^.parent_path_length = min(len(path_text), len(provider^.parent_path) - 1)
    copy(provider^.parent_name[:],
        transmute([]u8)name_text[:provider^.parent_name_length])
    copy(provider^.parent_path[:],
        transmute([]u8)path_text[:provider^.parent_path_length])
}

// provider_ready emits one cache readiness signal after registration.
provider_ready :: proc(worker: ^Worker) {
    if worker^.provider.ready_signaled {
        return
    }
    worker^.provider.ready_signaled = true
    error: ^glib.Error
    _ = gio.g_dbus_connection_emit_signal(worker^.connection, nil, CACHE_PATH,
        "org.a11y.atspi.Cache", "Ready", nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
}

// provider_ref builds a floating AT-SPI (so) reference from copied worker strings.
provider_ref :: proc(provider: ^Provider, path: cstring) -> ^glib.Variant {
    children := [?]^glib.Variant{
        glib.g_variant_new_string(provider_name(provider)),
        glib.g_variant_new_object_path(path),
    }
    return glib.g_variant_new_tuple(raw_data(children[:]), uintptr(len(children)))
}

// provider_null_ref returns the standard AT-SPI null reference.
provider_null_ref :: proc() -> ^glib.Variant {
    children := [?]^glib.Variant{
        glib.g_variant_new_string(""),
        glib.g_variant_new_object_path(NULL_PATH),
    }
    return glib.g_variant_new_tuple(raw_data(children[:]), uintptr(len(children)))
}

// variant_tuple consumes floating children into one typed tuple.
variant_tuple :: proc(children: []^glib.Variant) -> ^glib.Variant {
    return glib.g_variant_new_tuple(raw_data(children), uintptr(len(children)))
}

// variant_array builds a typed array and releases its native builder explicitly.
variant_array :: proc(signature: cstring, values: []^glib.Variant) -> ^glib.Variant {
    kind := glib.g_variant_type_new(signature)
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    for value in values {
        glib.g_variant_builder_add_value(builder, value)
    }
    return glib.g_variant_builder_end(builder)
}

// variant_reply sends one floating method result; GIO consumes it exactly once.
variant_reply :: proc(invocation: ^gio.Dbus_Method_Invocation, value: ^glib.Variant) {
    gio.g_dbus_method_invocation_return_value(invocation, value)
}

// variant_error returns an explicit D-Bus failure without a success-shaped fallback.
variant_error :: proc(invocation: ^gio.Dbus_Method_Invocation, message: cstring) {
    gio.g_dbus_method_invocation_return_dbus_error(invocation,
        "org.freedesktop.DBus.Error.InvalidArgs", message)
}
