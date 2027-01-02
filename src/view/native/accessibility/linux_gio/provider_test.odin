#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import gobject "../../../../../libs/gobject"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

Provider_Test_Call :: struct {
    interface: cstring,
    method: cstring,
    parameters: ^glib.Variant,
}

// provider_test_call invokes one AT-SPI method through an independent GIO connection.
provider_test_call :: proc(
    client: ^gio.Dbus_Connection, name, path: cstring,
    call: Provider_Test_Call) -> ^glib.Variant {
    error: ^glib.Error
    value := gio.g_dbus_connection_call_sync(
        client, name, path, call.interface, call.method,
        call.parameters, nil, {}, 1000, nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
    return value
}

// provider_test_controls supplies fixed ordinary controls with stable native IDs.
provider_test_controls :: proc() -> [2]portable.Control_Publication_Input {
    return {
        {
            native_id = 2,
            role = .Button,
            label = "Restart",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
            bounds = {
                x0 = 10,
                y0 = 10,
                x1 = 30,
                y1 = 30,
            },
        },
        {
            native_id = 3,
            role = .Slider,
            label = "Scale",
            actions = {.Focus, .Set_Value},
            enabled = true,
            focusable = true,
            bounds = {
                x0 = 40,
                y0 = 40,
                x1 = 60,
                y1 = 60,
            },
            range = {
                minimum = 1,
                maximum = 9,
                current = 4,
                step = 1,
                present = true,
            },
        },
    }
}

// provider_test_start connects a real worker to a private registry and publication.
provider_test_start :: proc(
    t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus,
    publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue) {
    testing.expect(t, worker_start(worker, {
        address = string(bus^.address[:bus^.length]),
        provider = true,
        publication = publication,
        actions = actions,
        window_name = "Euclid GIO fixture",
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Ready)
}

// provider_test_role checks one native role through an independent D-Bus connection.
provider_test_role :: proc(
    t: ^testing.T, client: ^gio.Dbus_Connection,
    name, path: cstring, expected: u32) {
    empty := glib.g_variant_new_tuple(nil, 0)
    reply := provider_test_call(client, name, path, {
        interface = "org.a11y.atspi.Accessible",
        method = "GetRole",
        parameters = empty,
    })
    testing.expect(t, reply != nil)
    if reply == nil {
        return
    }
    defer glib.g_variant_unref(reply)
    child := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(child)
    testing.expect_value(t, glib.g_variant_get_uint32(child), expected)
}

// Verify registry, root/frame, cache, roles, range, and retired paths on a private bus.
@(test)
provider_private_bus_exports_root_cache_and_lifetime :: proc(t: ^testing.T) {
    bus: Worker_Test_Bus
    defer worker_test_bus_stop(&bus)
    testing.expect(t, worker_test_bus(t, &bus))
    testing.expect(t, worker_test_registry(&bus))
    memory: storage.Tlsf_Owner
    testing.expect_value(t, storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    publication: portable.Protected_Control_Publication = {
        memory = &memory,
    }
    actions: portable.Action_Queue
    controls := provider_test_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        root_bounds = {
            x1 = 100,
            y1 = 100,
        },
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &actions)
    client := worker_test_client(t, &bus)
    testing.expect(t, client != nil)
    if client == nil {
        return
    }
    defer gobject.g_object_unref(rawptr(client))
    diagnostics := worker_diagnostics(worker)
    name := cstring(&diagnostics.unique_name[0])
    provider_test_root_roles(t, client, name)
    provider_test_unavailable_geometry(t, client, name)
    provider_test_cache(t, client, name)
    provider_test_value(t, client, name)
    provider_test_point(t, client, name)
    provider_test_python(t, &bus, diagnostics, &actions)
    provider_test_retire(t, client, name, &publication, controls[:1])
}

// Verify both synthetic roles and the ordinary button role through one client.
provider_test_root_roles :: proc(
    t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring) {
    provider_test_role(t, client, name, ROOT_PATH, 75)
    provider_test_role(t, client, name, WINDOW_PATH, 23)
    provider_test_role(t, client, name, "/org/a11y/atspi/accessible/n2", 43)
}

// Verify Wayland screen geometry is explicit and leaves window geometry and actions usable.
provider_test_unavailable_geometry :: proc(
    t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring) {
    path: cstring = "/org/a11y/atspi/accessible/n2"
    for coord in 0..=1 {
        parameter := glib.g_variant_new_uint32(u32(coord))
        values := [?]^glib.Variant{parameter}
        reply := provider_test_call(client, name, path, {
            interface = "org.a11y.atspi.Component",
            method = "GetExtents",
            parameters = variant_tuple(values[:]),
        })
        testing.expect(t, reply != nil)
        if reply == nil {
            continue
        }
        tuple := glib.g_variant_get_child_value(reply, 0)
        x := glib.g_variant_get_child_value(tuple, 0)
        width := glib.g_variant_get_child_value(tuple, 2)
        expected := 10 if coord == 1 else min(i32)
        testing.expect_value(t, glib.g_variant_get_int32(x), i32(expected))
        testing.expect_value(t,
            glib.g_variant_get_int32(width), i32(20 if coord == 1 else 0))
        glib.g_variant_unref(width)
        glib.g_variant_unref(x)
        glib.g_variant_unref(tuple)
        glib.g_variant_unref(reply)
    }
}

// provider_test_retire verifies removal is observable and publication remains owned.
provider_test_retire :: proc(
    t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring,
    publication: ^portable.Protected_Control_Publication,
    controls: []portable.Control_Publication_Input) {
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        root_bounds = {
            x1 = 100,
            y1 = 100,
        },
        controls = controls,
    }), portable.Publication_Status.Ok)
    time.sleep(30 * time.Millisecond)
    empty := glib.g_variant_new_tuple(nil, 0)
    retired := provider_test_call(client, name, "/org/a11y/atspi/accessible/n3", {
        interface = "org.a11y.atspi.Accessible",
        method = "GetRole",
        parameters = empty,
    })
    testing.expect(t, retired == nil)
    if retired != nil {
        glib.g_variant_unref(retired)
    }
    controls := provider_test_controls()
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        root_bounds = {
            x1 = 100,
            y1 = 100,
        },
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    time.sleep(30 * time.Millisecond)
    empty = glib.g_variant_new_tuple(nil, 0)
    retired = provider_test_call(client, name, "/org/a11y/atspi/accessible/n3", {
        interface = "org.a11y.atspi.Accessible",
        method = "GetRole",
        parameters = empty,
    })
    testing.expect(t, retired == nil)
    if retired != nil {
        glib.g_variant_unref(retired)
    }
    portable.protected_control_close(publication)
    testing.expect(t, portable.protected_control_collect(publication))
}

// provider_test_point checks native hit testing and null results on the private bus.
provider_test_point :: proc(t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring) {
    for point in ([?][2]i32{{20, 20}, {50, 50}, {90, 90}}) {
        children := [?]^glib.Variant{
            glib.g_variant_new_int32(point[0]),
            glib.g_variant_new_int32(point[1]),
            glib.g_variant_new_uint32(1),
        }
        reply := provider_test_call(client, name, WINDOW_PATH, {
            interface = "org.a11y.atspi.Component",
            method = "GetAccessibleAtPoint",
            parameters = variant_tuple(children[:]),
        })
        testing.expect(t, reply != nil)
        if reply == nil {
            continue
        }
        reference := glib.g_variant_get_child_value(reply, 0)
        path := glib.g_variant_get_child_value(reference, 1)
        expected := "/org/a11y/atspi/accessible/n2"
        if point[0] == 50 {
            expected = "/org/a11y/atspi/accessible/n3"
        } else if point[0] == 90 {
            expected = WINDOW_PATH
        }
        testing.expect_value(t, string(glib.g_variant_get_string(path, nil)), expected)
        glib.g_variant_unref(path)
        glib.g_variant_unref(reference)
        glib.g_variant_unref(reply)
    }
}

// provider_test_python optionally runs an independent pyatspi process on this private bus.
provider_test_python :: proc(
    t: ^testing.T, bus: ^Worker_Test_Bus, diagnostics: Worker_Diagnostics,
    actions: ^portable.Action_Queue) {
    diagnostics := diagnostics
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error != nil || flag != "1" {
        return
    }
    process, process_error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(bus^.address[:bus^.length]),
            string(diagnostics.unique_name[:diagnostics.unique_length]),
        },
        stderr = os.stderr,
        stdout = os.stdout,
    })
    testing.expect(t, process_error == nil)
    if process_error == nil {
        provider_test_action_receipt(t, actions)
        result, wait_error := os.process_wait(process)
        testing.expect(t, wait_error == nil)
        testing.expect(t, result.success)
    }
}

// Complete the fixture's advertised activation through exact owner receipt delivery.
provider_test_action_receipt :: proc(t: ^testing.T, actions: ^portable.Action_Queue) {
    start := time.tick_now()
    for time.tick_since(start) < 5 * time.Second {
        request: portable.Queued_Action
        if !portable.action_queue_pop(actions, &request) {
            time.sleep(time.Millisecond)
            continue
        }
        testing.expect_value(t, request.target_native_id, u64(2))
        testing.expect_value(t, request.request.kind, portable.Action_Kind.Activate)
        testing.expect(t, portable.action_queue_complete(actions, {
            token = request.request.token,
            target = request.request.target,
            outcome = .Applied,
        }))
        return
    }
    testing.expect(t, false)
}

// provider_test_cache checks the exact AT-SPI cache record shape and named Frame.
provider_test_cache :: proc(t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring) {
    empty := glib.g_variant_new_tuple(nil, 0)
    reply := provider_test_call(client, name, CACHE_PATH, {
        interface = "org.a11y.atspi.Cache",
        method = "GetItems",
        parameters = empty,
    })
    testing.expect(t, reply != nil)
    if reply == nil {
        return
    }
    defer glib.g_variant_unref(reply)
    array := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(array)
    testing.expect_value(t, glib.g_variant_n_children(array), uintptr(4))
    frame := glib.g_variant_get_child_value(array, 1)
    defer glib.g_variant_unref(frame)
    label := glib.g_variant_get_child_value(frame, 6)
    defer glib.g_variant_unref(label)
    testing.expect_value(t,
        string(glib.g_variant_get_string(label, nil)), "Euclid GIO fixture")
}

// provider_test_value checks real slider range facts through the native Value interface.
provider_test_value :: proc(t: ^testing.T, client: ^gio.Dbus_Connection, name: cstring) {
    children := [?]^glib.Variant{
        glib.g_variant_new_string("org.a11y.atspi.Value"),
        glib.g_variant_new_string("CurrentValue"),
    }
    parameters := variant_tuple(children[:])
    reply := provider_test_call(client, name, "/org/a11y/atspi/accessible/n3", {
        interface = "org.freedesktop.DBus.Properties",
        method = "Get",
        parameters = parameters,
    })
    testing.expect(t, reply != nil)
    if reply == nil {
        return
    }
    defer glib.g_variant_unref(reply)
    wrapped := glib.g_variant_get_child_value(reply, 0)
    defer glib.g_variant_unref(wrapped)
    value := glib.g_variant_get_variant(wrapped)
    defer glib.g_variant_unref(value)
    testing.expect_value(t, glib.g_variant_get_double(value), f64(4))
}
