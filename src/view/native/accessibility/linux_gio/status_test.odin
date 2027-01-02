#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// Verify copied completion and error announcements despite a later redraw or supersession.
@(test)
provider_private_bus_status_completion_error_and_redraw :: proc(t: ^testing.T) {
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
    controls: [1]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Status,
            label = "Idle",
            facts = {
                live = .Polite,
            },
        },
    }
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
    provider_status_fixture_probe(t, worker, &publication, &events, &controls)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// Coordinate Python subscription before publishing completion, error and a redundant redraw.
provider_status_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker, publication: ^portable.Protected_Control_Publication,
    events: ^Provider_Test_Events, controls: ^[1]portable.Control_Publication_Input) {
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
    process, process_error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(cstring(&worker^.address[0])),
            string(diagnostics.unique_name[:diagnostics.unique_length]), "status",
        },
        stderr = os.stderr,
        stdout = write,
    })
    os.close(write)
    testing.expect(t, process_error == nil)
    if process_error != nil {
        return
    }
    byte: [1]u8
    count, read_error := os.read(read, byte[:])
    testing.expect(t, read_error == nil && count == 1 && byte[0] == 'R')
    provider_status_fixture_change(t, publication, events, controls)
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil && result.success)
}

// Publish distinct status labels and queue their copied text before a redundant redraw.
provider_status_fixture_change :: proc(
    t: ^testing.T, publication: ^portable.Protected_Control_Publication,
    events: ^Provider_Test_Events, controls: ^[1]portable.Control_Publication_Input) {
    labels := [?]string{"Recording", "Saved", "Error"}
    for label, index in labels {
        controls[0].label = label
        controls[0].busy = index == 0
        controls[0].value = "Error detail" if index == 2 else ""
        testing.expect_value(t, portable.protected_publish_controls(publication, {
            controls = controls[:],
        }), portable.Publication_Status.Ok)
        provider_test_event_push(events, .Live_Status, 2,
            publication^.current.generation, label)
    }
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
}
