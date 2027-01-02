#+build linux
package linux_gio

import "base:runtime"
import "core:os"
import "core:sync"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

Provider_Test_Events :: struct {
    mutex: sync.Mutex,
    values: [32]portable.Event_Intent,
    count: int,
}

// provider_test_event_pop copies one fixture owner intent without retaining native data.
provider_test_event_pop :: proc "c" (
    data: rawptr, event: ^portable.Event_Intent) -> bool {
    context = runtime.default_context()
    queue := cast(^Provider_Test_Events)data
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    if queue^.count == 0 {
        return false
    }
    event^ = queue^.values[0]
    for index in 1..<queue^.count {
        queue^.values[index - 1] = queue^.values[index]
    }
    queue^.count -= 1
    return true
}

// provider_test_event_push copies one exact owner intent into the fixture queue.
provider_test_event_push :: proc(
    queue: ^Provider_Test_Events, kind: portable.Event_Kind,
    id, generation: u64, status := "Recording") {
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    queue^.values[queue^.count] = {
        kind = kind,
        change = .Added if kind == .Hierarchy else .Changed,
        target = {
            native_id = id,
            publication_generation = generation,
        },
        related_native_id = 6 if kind == .Hierarchy else 0,
    }
    if kind == .Live_Status {
        queue^.values[queue^.count].live = .Polite
        _ = portable.action_text_set(&queue^.values[queue^.count].live_text, status)
    }
    queue^.count += 1
}

// provider_test_shell_controls supplies shell controls without display-owned pointers.
provider_test_shell_controls :: proc() -> [8]portable.Control_Publication_Input {
    return {
        {
            native_id = 2,
            role = .Accordion_Header,
            label = "Library",
            actions = {.Focus, .Activate, .Expand},
            enabled = true,
            focusable = true,
        },
        {
            native_id = 3,
            role = .Slider,
            label = "Vertical splitter",
            actions = {.Focus, .Set_Value},
            range = {
                minimum = 10,
                maximum = 100,
                current = 35,
                step = 5,
                vertical = true,
                present = true,
            },
            bounds = {
                x0 = 20,
                y0 = 10,
                x1 = 28,
                y1 = 90,
            },
        },
        {
            native_id = 4,
            role = .Checkbox,
            label = "Reduce motion",
            actions = {.Focus, .Toggle},
            enabled = true,
            checked = true,
        },
        {
            native_id = 5,
            role = .Status,
            label = "Idle",
            facts = {
                live = .Polite,
            },
        },
        {
            native_id = 6,
            role = .Panel,
            label = "Presentation",
        },
        {
            native_id = 7,
            role = .Panel,
            label = "Terminal",
        },
        {
            native_id = 8,
            role = .Search_Input,
            label = "Search",
            value = "abc",
            text_present = true,
        },
        {
            native_id = 9,
            role = .Button,
            label = "Revealed",
            parent_native_id = 6,
        },
    }
}

// Verify shell facts and owner-event order independently on a private AT-SPI bus.
@(test)
provider_private_bus_shell_events_follow_owner_intent :: proc(t: ^testing.T) {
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
    controls := provider_test_shell_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:7],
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
    provider_test_shell_probe(t, worker, &publication, &events, &controls)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// provider_test_shell_probe coordinates Python readiness before changing owner facts.
provider_test_shell_probe :: proc(
    t: ^testing.T, worker: ^Worker,
    publication: ^portable.Protected_Control_Publication,
    events: ^Provider_Test_Events, controls: ^[8]portable.Control_Publication_Input) {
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
            string(diagnostics.unique_name[:diagnostics.unique_length]), "shell",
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
    provider_test_shell_change(t, publication, events, controls)
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil)
    testing.expect(t, result.success)
}

// provider_test_shell_change publishes distinct owner facts, then a redundant redraw.
provider_test_shell_change :: proc(
    t: ^testing.T, publication: ^portable.Protected_Control_Publication,
    events: ^Provider_Test_Events, controls: ^[8]portable.Control_Publication_Input) {
    controls[0].label = "Library changed"
    controls[0].expanded = true
    controls[0].selected = true
    controls[0].focused = true
    controls[3].label = "Recording"
    controls[6].text_cursor_byte = 2
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    generation := publication^.current.generation
    provider_test_event_push(events, .Hierarchy, 9, generation)
    provider_test_event_push(events, .Name, 2, generation)
    provider_test_event_push(events, .State, 2, generation)
    provider_test_event_push(events, .Selection, 2, generation)
    provider_test_event_push(events, .Focus, 2, generation)
    provider_test_event_push(events, .Caret, 8, generation)
    provider_test_event_push(events, .Live_Status, 5, generation)
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
}
