#+build linux
package linux_gio

import "base:runtime"
import "core:os"
import "core:fmt"
import "core:sync"
import "core:strings"
import "core:testing"
import "core:time"
import glib "../../../../../libs/glib"
import gobject "../../../../../libs/gobject"
import gio "../../../../../libs/gio"

WORKER_TEST_XML :: `<node><interface name="org.euclid.GioWorker"><method name="Ping"/><property name="Ready" type="b" access="read"/></interface></node>`

Worker_Test_Bus :: struct {
    process: os.Process,
    registry: os.Process,
    read: ^os.File,
    address: [WORKER_ADDRESS_CAPACITY]u8,
    length: int,
}

Worker_Test_Discovery :: struct {
    address: [WORKER_ADDRESS_CAPACITY]u8,
    length: int,
}

// Serve a private launcher and return its configured accessibility address.
worker_test_discovery_dispatch :: proc(
    connection: ^gio.Dbus_Connection, method: cstring,
    invocation: ^gio.Dbus_Method_Invocation, fixture: ^Worker_Test_Discovery) {
    if string(method) == "Ping" {
        values := [?]^glib.Variant{
            glib.g_variant_new_string("org.a11y.Bus"),
            glib.g_variant_new_uint32(0),
        }
        error: ^glib.Error
        reply := gio.g_dbus_connection_call_sync(connection, "org.freedesktop.DBus",
            "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
            variant_tuple(values[:]), nil, {}, 1000, nil, &error)
        if reply != nil {
            glib.g_variant_unref(reply)
        }
        if error != nil {
            glib.g_error_free(error)
        }
        gio.g_dbus_method_invocation_return_value(
            invocation, glib.g_variant_new_tuple(nil, 0))
        return
    }
    if fixture^.length == 0 {
        gio.g_dbus_method_invocation_return_dbus_error(invocation,
            "org.euclid.Accessibility.Unavailable", "No accessibility bus")
        return
    }
    values := [?]^glib.Variant{
        glib.g_variant_new_string(cstring(&fixture^.address[0])),
    }
    gio.g_dbus_method_invocation_return_value(invocation, variant_tuple(values[:]))
}

// Wait until the private service claims its well-known name without touching desktop services.
worker_test_discovery_ready :: proc(
    t: ^testing.T, bus: ^Worker_Test_Bus, expected: string) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 3 * time.Second {
        client := worker_test_client(t, bus)
        if client != nil {
            values := [?]^glib.Variant{glib.g_variant_new_string("org.a11y.Bus")}
            reply := gio.g_dbus_connection_call_sync(client, "org.freedesktop.DBus",
                "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetNameOwner",
                variant_tuple(values[:]), nil, {}, 1000, nil, nil)
            if reply != nil {
                child := glib.g_variant_get_child_value(reply, 0)
                found := string(glib.g_variant_get_string(child, nil)) == expected
                glib.g_variant_unref(child)
                glib.g_variant_unref(reply)
                gobject.g_object_unref(rawptr(client))
                if found {
                    return true
                }
            } else {
                gobject.g_object_unref(rawptr(client))
            }
        }
        time.sleep(10 * time.Millisecond)
    }
    return false
}

// Verify discovery switches buses and reports a launcher failure without using SDL.
@(test)
worker_discovers_separate_accessibility_bus :: proc(t: ^testing.T) {
    session, accessibility: Worker_Test_Bus
    defer worker_test_bus_stop(&session)
    defer worker_test_bus_stop(&accessibility)
    testing.expect(t, worker_test_bus(t, &session))
    testing.expect(t, worker_test_bus(t, &accessibility))
    fixture: Worker_Test_Discovery
    fixture.length = accessibility.length
    copy(fixture.address[:], accessibility.address[:accessibility.length])
    launcher := new(Worker, context.allocator)
    defer free(launcher, context.allocator)
    defer worker_stop(launcher)
    testing.expect(t, worker_start(launcher, {
        address = string(session.address[:session.length]),
        xml = `<node><interface name="org.a11y.Bus"><method name="Ping"/><method name="GetAddress"><arg direction="out" type="s"/></method></interface></node>`,
        interface = "org.a11y.Bus",
        path = "/org/a11y/bus",
        callbacks = {
            method = worker_test_method,
            data = rawptr(&fixture),
        },
    }))
    testing.expect_value(t,
        worker_wait_ready(launcher, 3 * time.Second), Worker_Status.Ready)
    client := worker_test_client(t, &session)
    testing.expect(t, client != nil)
    if client == nil {
        return
    }
    defer gobject.g_object_unref(rawptr(client))
    diagnostics := worker_diagnostics(launcher)
    reply := gio.g_dbus_connection_call_sync(client, cstring(&diagnostics.unique_name[0]),
        "/org/a11y/bus", "org.a11y.Bus", "Ping", glib.g_variant_new_tuple(nil, 0),
        nil, {}, 1000, nil, nil)
    testing.expect(t, reply != nil)
    if reply != nil {
        glib.g_variant_unref(reply)
    }
    testing.expect(t, worker_test_discovery_ready(t, &session,
        string(diagnostics.unique_name[:diagnostics.unique_length])))
    worker_test_discovery_verify(t, &session, &accessibility, &fixture)
}

// Verify both successful bus switching and a launcher failure through the same worker.
worker_test_discovery_verify :: proc(
    t: ^testing.T, session, accessibility: ^Worker_Test_Bus,
    fixture: ^Worker_Test_Discovery) {
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    testing.expect(t, worker_start(worker, {
        address = string(session^.address[:session^.length]),
        discover = true,
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Ready)
    testing.expect_value(t, string(cstring(&worker^.address[0])),
        string(accessibility^.address[:accessibility^.length]))
    worker_stop(worker)
    fixture^.length = 0
    testing.expect(t, worker_start(worker, {
        address = string(session^.address[:session^.length]),
        discover = true,
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Failed)
    testing.expect_value(t,
        worker_diagnostics(worker).failure, Worker_Failure.Connection)
}

// Verify stale property callbacks return a GError rather than aborting GIO.
@(test)
worker_stale_property_returns_explicit_error :: proc(t: ^testing.T) {
    worker: Worker = {
        provider_enabled = true,
    }
    error: ^glib.Error
    value := worker_get_property(nil, nil, "/org/a11y/atspi/accessible/n2",
        "org.a11y.atspi.Accessible", "Name", &error, rawptr(&worker))
    testing.expect(t, value == nil && error != nil)
    if error != nil {
        testing.expect_value(t, error^.domain, gio.g_dbus_error_quark())
        testing.expect_value(t, error^.code, 16)
        glib.g_error_free(error)
    }
}

// worker_test_bus starts a private daemon and reads its bounded address without a shell.
worker_test_bus :: proc(t: ^testing.T, bus: ^Worker_Test_Bus) -> bool {
    read, write, pipe_error := os.pipe()
    if pipe_error != nil {
        return false
    }
    process, error := os.process_start({
        command = {"dbus-daemon", "--session", "--nofork", "--print-address=1"},
        stdout = write,
    })
    _ = os.close(write)
    if error != nil {
        _ = os.close(read)
        return false
    }
    bus^.process = process
    bus^.read = read
    return worker_test_bus_address(bus, read)
}

// worker_test_bus_address reads a bounded daemon address and drops restart-specific GUIDs.
worker_test_bus_address :: proc(bus: ^Worker_Test_Bus, read: ^os.File) -> bool {
    start := time.tick_now()
    for bus^.length < len(bus^.address) - 1 && time.tick_since(start) < 3 * time.Second {
        available, pipe_status := os.pipe_has_data(read)
        if pipe_status != nil {
            return false
        }
        if !available {
            time.sleep(time.Millisecond)
            continue
        }
        byte: [1]u8
        count, read_error := os.read(read, byte[:])
        if read_error != nil || count != 1 {
            return false
        }
        if byte[0] == '\n' {
            address := string(bus^.address[:bus^.length])
            if index := strings.index(address, ",guid="); index >= 0 {
                bus^.length = index
                bus^.address[index] = 0
            }
            return bus^.length > 0
        }
        bus^.address[bus^.length] = byte[0]
        bus^.length += 1
    }
    return false
}

// worker_test_bus_stop terminates only the daemon started by this test.
worker_test_bus_stop :: proc(bus: ^Worker_Test_Bus) {
    if bus^.registry.pid != 0 {
        _ = os.process_kill(bus^.registry)
        _, _ = os.process_wait(bus^.registry)
    }
    if bus^.read != nil {
        _ = os.close(bus^.read)
    }
    if bus^.process.pid != 0 {
        _ = os.process_kill(bus^.process)
        _, _ = os.process_wait(bus^.process)
    }
}

// worker_test_registry starts a private registry daemon, never a running desktop service.
worker_test_registry :: proc(bus: ^Worker_Test_Bus) -> bool {
        path := "/usr/libexec/at-spi2-registryd"
        if !os.exists(path) {
            path = "/usr/lib/at-spi2-core/at-spi2-registryd"
        }
        if !os.exists(path) {
            return false
        }
        address := string(bus^.address[:bus^.length])
        environment := [?]string{
            fmt.tprintf("DBUS_SESSION_BUS_ADDRESS=%s", address),
            fmt.tprintf("AT_SPI_BUS_ADDRESS=%s", address),
        }
        process, error := os.process_start({
            command = {path},
            env = environment[:],
        })
        if error != nil {
            return false
        }
        bus^.registry = process
        return worker_test_registry_ready(bus)
}

// worker_test_registry_ready waits for a private registry name without desktop services.
worker_test_registry_ready :: proc(bus: ^Worker_Test_Bus) -> bool {
        start := time.tick_now()
        for time.tick_since(start) < 3 * time.Second {
            error: ^glib.Error
            client := gio.g_dbus_connection_new_for_address_sync(
                cast(cstring)&bus^.address[0], {
                    .Authentication_Client, .Message_Bus_Connection,
                }, nil, nil, &error)
            if client != nil {
                name := glib.g_variant_new_string("org.a11y.atspi.Registry")
                children: [1]^glib.Variant = {name}
                parameters := glib.g_variant_new_tuple(&children[0], 1)
                reply := gio.g_dbus_connection_call_sync(client, "org.freedesktop.DBus",
                    "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                    parameters, nil, {}, 1000, nil, &error)
                if reply != nil {
                    child := glib.g_variant_get_child_value(reply, 0)
                    ready := glib.g_variant_get_boolean(child) != 0
                    glib.g_variant_unref(child)
                    glib.g_variant_unref(reply)
                    gobject.g_object_unref(rawptr(client))
                    if ready {
                        return true
                    }
                } else {
                    gobject.g_object_unref(rawptr(client))
                }
            }
            if error != nil {
                glib.g_error_free(error)
            }
            time.sleep(10 * time.Millisecond)
        }
        return false
}

// worker_test_bus_restart restarts only the private daemon at its existing socket path.
worker_test_bus_restart :: proc(t: ^testing.T, bus: ^Worker_Test_Bus) -> bool {
    if bus^.process.pid != 0 {
        _ = os.process_kill(bus^.process)
        _, _ = os.process_wait(bus^.process)
        bus^.process = {}
    }
    address := string(bus^.address[:bus^.length])
    if index := strings.index(address, ",guid="); index >= 0 {
        address = address[:index]
    }
    process, error := os.process_start({
        command = {
            "dbus-daemon", "--session", "--nofork", fmt.tprintf("--address=%s", address),
        },
    })
    if error != nil {
        return false
    }
    bus^.process = process
    start := time.tick_now()
    for time.tick_since(start) < 3 * time.Second {
        native_error: ^glib.Error
        client := gio.g_dbus_connection_new_for_address_sync(
            cstring(&bus^.address[0]), {.Authentication_Client, .Message_Bus_Connection},
            nil, nil, &native_error)
        if client != nil {
            gobject.g_object_unref(rawptr(client))
            return true
        }
        if native_error != nil {
            glib.g_error_free(native_error)
        }
        time.sleep(10 * time.Millisecond)
    }
    return false
}

// worker_test_registry_restart stops only the registry child owned by this fixture.
worker_test_registry_restart :: proc(bus: ^Worker_Test_Bus) -> bool {
    if bus^.registry.pid != 0 {
        _ = os.process_kill(bus^.registry)
        _, _ = os.process_wait(bus^.registry)
        bus^.registry = {}
    }
    return worker_test_registry(bus)
}

// worker_test_method returns an owned empty tuple through the GIO worker callback.
worker_test_method :: proc "c" (
    connection: ^gio.Dbus_Connection, sender, path, interface, method: cstring,
    parameters: ^glib.Variant, invocation: ^gio.Dbus_Method_Invocation, data: rawptr) {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    if data != nil {
        worker_test_discovery_dispatch(connection, method, invocation,
            cast(^Worker_Test_Discovery)data)
        return
    }
    value := glib.g_variant_new_tuple(nil, 0)
    gio.g_dbus_method_invocation_return_value(invocation, value)
}

// worker_test_property returns a floating boolean consumed by GIO.
worker_test_property :: proc "c" (
    connection: ^gio.Dbus_Connection, sender, path, interface, property: cstring,
    error: ^^glib.Error, data: rawptr) -> ^glib.Variant {
    context = runtime.default_context()
    defer free_all(context.temp_allocator)
    return glib.g_variant_new_boolean(1)
}

// worker_test_call invokes a registered object from an independent native client.
worker_test_call :: proc(
    client: ^gio.Dbus_Connection, destination: cstring, method: cstring,
    parameters: ^glib.Variant) -> ^glib.Variant {
    error: ^glib.Error
    value := gio.g_dbus_connection_call_sync(client, destination, "/org/euclid/GioWorker",
        "org.euclid.GioWorker", method, parameters, nil, {}, 1000, nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
    return value
}

// worker_test_client connects an independent native client to the private bus.
worker_test_client :: proc(t: ^testing.T, bus: ^Worker_Test_Bus) -> ^gio.Dbus_Connection {
    error: ^glib.Error
    client := gio.g_dbus_connection_new_for_address_sync(
        cast(cstring)&bus^.address[0], {.Authentication_Client, .Message_Bus_Connection},
        nil, nil, &error)
    testing.expect(t, client != nil)
    if error != nil {
        glib.g_error_free(error)
    }
    return client
}

// worker_test_property_call validates the property vtable through a native client.
worker_test_property_call :: proc(
    t: ^testing.T, client: ^gio.Dbus_Connection, destination: cstring) {
    children: [2]^glib.Variant = {
        glib.g_variant_new_string("org.euclid.GioWorker"),
        glib.g_variant_new_string("Ready"),
    }
    parameters := glib.g_variant_new_tuple(&children[0], 2)
    error: ^glib.Error
    reply := gio.g_dbus_connection_call_sync(client, destination, "/org/euclid/GioWorker",
        "org.freedesktop.DBus.Properties", "Get", parameters, nil, {}, 1000, nil, &error)
    testing.expect(t, reply != nil)
    if reply == nil {
        if error != nil {
            glib.g_error_free(error)
        }
        return
    }
    child := glib.g_variant_get_child_value(reply, 0)
    value := glib.g_variant_get_variant(child)
    testing.expect(t, glib.g_variant_get_boolean(value) != 0)
    glib.g_variant_unref(value)
    glib.g_variant_unref(child)
    glib.g_variant_unref(reply)
}

// Verify ABI layouts, floating variants, and private GIO callback thread ownership.
@(test)
worker_private_bus_owns_registration_and_callbacks :: proc(t: ^testing.T) {
    bus: Worker_Test_Bus
    defer worker_test_bus_stop(&bus)
    testing.expect(t, worker_test_bus(t, &bus))
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    testing.expect(t, worker_start(worker, {
        address = string(bus.address[:bus.length]),
        xml = WORKER_TEST_XML,
        interface = "org.euclid.GioWorker",
        path = "/org/euclid/GioWorker",
        timer_ms = 5,
        callbacks = {
            method = worker_test_method,
            get_property = worker_test_property,
        },
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Ready)
    diagnostics := worker_diagnostics(worker)
    testing.expect(t, diagnostics.thread_id != 0)
    testing.expect(t, diagnostics.thread_id != sync.current_thread_id())
    testing.expect(t, diagnostics.unique_length > 0)
    client := worker_test_client(t, &bus)
    if client == nil {
        return
    }
    defer gobject.g_object_unref(rawptr(client))
    empty := glib.g_variant_new_tuple(nil, 0)
    reply := worker_test_call(
        client, cast(cstring)&diagnostics.unique_name[0], "Ping", empty)
    testing.expect(t, reply != nil)
    if reply != nil {
        glib.g_variant_unref(reply)
    }
    worker_test_property_call(t, client, cast(cstring)&diagnostics.unique_name[0])
    diagnostics = worker_diagnostics(worker)
    testing.expect(t, diagnostics.callbacks > 0)
    testing.expect_value(t, diagnostics.callback_thread_id, diagnostics.thread_id)
    testing.expect(t, diagnostics.ticks >= 0)
}

// Verify failed startup and timeout remain explicit and join without native leaks.
@(test)
worker_failure_and_timeout_join_explicitly :: proc(t: ^testing.T) {
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    testing.expect(t, worker_start(worker, {
        address = "unix:path=/nonexistent/euclid-gio-worker-bus",
        xml = WORKER_TEST_XML,
        interface = "org.euclid.GioWorker",
        path = "/org/euclid/GioWorker",
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Failed)
    diagnostics := worker_diagnostics(worker)
    testing.expect_value(t, diagnostics.failure, Worker_Failure.Connection)
    worker_stop(worker)
    testing.expect_value(t, worker_diagnostics(worker).status, Worker_Status.Stopped)
    testing.expect(t, !worker^.allocator_ready)
    testing.expect(t, worker^.thread == nil)
    testing.expect(t, worker^.main_context == nil)
    testing.expect(t, worker^.connection == nil)
    testing.expect_value(t, worker_wait_ready(nil, 0), Worker_Status.Failed)
    waiting: Worker = {
        status = .Starting,
    }
    testing.expect_value(t, worker_wait_ready(&waiting, 0), Worker_Status.Starting)
}

// Verify narrow GLib/GObject ABI ownership and fixed worker storage.
@(test)
worker_abi_and_fixed_storage :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(glib.Error), 2 * size_of(rawptr))
    testing.expect_value(t, size_of(gio.Dbus_Interface_Vtable), 11 * size_of(rawptr))
    testing.expect_value(t, size_of(gio.Dbus_Node_Info), 5 * size_of(rawptr))
    value := glib.g_variant_new_string("Euclid")
    testing.expect(t, value != nil)
    testing.expect(t, glib.g_variant_is_floating(value) != 0)
    _ = glib.g_variant_ref_sink(value)
    testing.expect(t, glib.g_variant_is_floating(value) == 0)
    testing.expect_value(t, string(glib.g_variant_get_type_string(value)), "s")
    length: uintptr
    testing.expect_value(t, string(glib.g_variant_get_string(value, &length)), "Euclid")
    glib.g_variant_unref(value)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    testing.expect_value(t, len(worker^.actions.entries), 64)
    testing.expect_value(t, len(worker^.actions.receipts), 64)
    testing.expect_value(t, len(worker^.actions.pending), 64)
    testing.expect(t, !worker_start(worker, {}))
}
