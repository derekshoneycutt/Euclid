#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// provider_board_fixture_controls scopes Notes text separately from the Board Name.
provider_board_fixture_controls :: proc() -> [3]portable.Control_Publication_Input {
    controls: [3]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Search_Input,
            label = "Name",
            value = "Board",
            text_present = true,
            actions = {.Focus, .Replace_Selected_Text, .Set_Text_Selection},
            enabled = true,
            focusable = true,
            focused = true,
        },
        {
            native_id = 3,
            role = .Multiline_Input,
            label = "Notes",
            text_present = true,
            actions = {.Focus, .Replace_Selected_Text, .Set_Text_Selection},
            enabled = true,
            focusable = true,
        },
        {
            native_id = 4,
            role = .Button,
            label = "Save",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
        },
    }
    _ = portable.action_text_set(&controls[2].facts.help,
        "Save applies to both Name and Notes.")
    return controls
}

// Verify scoped Notes text and Save facts independently on a private bus.
@(test)
provider_private_bus_board_notes_handoff_and_save_facts :: proc(t: ^testing.T) {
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
    controls := provider_board_fixture_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &actions)
    provider_board_fixture_probe(t, worker, &publication, &actions, &controls)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// provider_board_fixture_probe services exact owner focus and multiline text requests.
provider_board_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker, publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue, controls: ^[3]portable.Control_Publication_Input) {
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error != nil || flag != "1" {
        return
    }
    diagnostics := worker_diagnostics(worker)
    process, error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(cstring(&worker^.address[0])),
            string(diagnostics.unique_name[:diagnostics.unique_length]), "board",
        },
        stderr = os.stderr,
        stdout = os.stdout,
    })
    testing.expect(t, error == nil)
    if error != nil {
        return
    }
    for index := 0; index < 2; index += 1 {
        if !provider_board_fixture_request(t, publication, actions, controls) {
            break
        }
    }
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil && result.success)
}

// provider_board_fixture_request commits one exact request and republishes owner facts.
provider_board_fixture_request :: proc(
    t: ^testing.T, publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue,
    controls: ^[3]portable.Control_Publication_Input) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 5 * time.Second {
        request: portable.Queued_Action
        if !portable.action_queue_pop(actions, &request) {
            time.sleep(time.Millisecond)
            continue
        }
        if request.request.kind == .Focus {
            testing.expect_value(t, request.target_native_id, u64(3))
            controls[0].focused = false
            controls[1].focused = true
        } else {
            testing.expect_value(t,
                request.request.kind, portable.Action_Kind.Replace_Text)
            testing.expect_value(t, string(request.payload[:request.payload_length]),
                "first\nsecond")
            controls[1].value = "first\nsecond"
            controls[1].text_cursor_byte = len("first\nsecond")
            controls[1].text_anchor_byte = len("first\nsecond")
        }
        testing.expect_value(t, portable.protected_publish_controls(publication, {
            controls = controls[:],
        }), portable.Publication_Status.Ok)
        testing.expect(t, portable.action_queue_complete(actions, {
            token = request.request.token,
            target = request.request.target,
            outcome = .Applied,
        }))
        return true
    }
    testing.expect(t, false)
    return false
}
