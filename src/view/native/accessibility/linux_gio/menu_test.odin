#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// provider_menu_fixture_controls publishes localized labels and independent shortcuts.
provider_menu_fixture_controls :: proc() -> [3]portable.Control_Publication_Input {
    controls: [3]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Menu,
            label = "Menu",
            actions = {.Focus},
            enabled = true,
            focusable = true,
        },
        {
            native_id = 3,
            parent_native_id = 2,
            role = .Menu_Item,
            label = "Delete",
            value = "not the menu label",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
        },
        {
            native_id = 4,
            parent_native_id = 2,
            role = .Menu_Item,
            label = "Rename",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
        },
    }
    _ = portable.action_text_set(&controls[2].facts.menu.shortcut, "F2")
    return controls
}

// Verify localized menu action names, shortcuts and confirmation name events privately.
@(test)
provider_private_bus_menu_name_and_shortcut_events :: proc(t: ^testing.T) {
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
    controls := provider_menu_fixture_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    events: Provider_Test_Events
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    testing.expect(t, worker_start(worker, {
        address = string(bus.address[:bus.length]),
        provider = true,
        publication = &publication,
        events = provider_test_event_pop,
        event_data = rawptr(&events),
    }))
    testing.expect_value(t,
        worker_wait_ready(worker, 3 * time.Second), Worker_Status.Ready)
    provider_menu_fixture_probe(t, worker, &publication, &events, &controls)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// provider_menu_fixture_probe coordinates an independent subscriber and owner publication.
provider_menu_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker,
    publication: ^portable.Protected_Control_Publication, events: ^Provider_Test_Events,
    controls: ^[3]portable.Control_Publication_Input) {
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error != nil || flag != "1" {
        return
    }
    diagnostics := worker_diagnostics(worker)
    read, write, pipe_error := os.pipe()
    testing.expect(t, pipe_error == nil)
    if pipe_error != nil {
        return
    }
    defer os.close(read)
    process, error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(cstring(&worker^.address[0])),
            string(diagnostics.unique_name[:diagnostics.unique_length]), "menu",
        },
        stderr = os.stderr,
        stdout = write,
    })
    os.close(write)
    testing.expect(t, error == nil)
    if error != nil {
        return
    }
    byte: [1]u8
    count, read_error := os.read(read, byte[:])
    testing.expect(t, read_error == nil && count == 1 && byte[0] == 'R')
    controls[1].label = "Confirm Delete?"
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    provider_test_event_push(events, .Name, 3, publication^.current.generation)
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil && result.success)
}
