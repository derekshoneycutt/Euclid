#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// Provider_Text_Fixture emulates display-owned edits and clipboard on the test owner.
Provider_Text_Fixture :: struct {
    text: [portable.ACTION_PAYLOAD_CAPACITY]u8,
    length: int,
    clipboard: [portable.ACTION_PAYLOAD_CAPACITY]u8,
    clipboard_length: int,
    publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue,
}

// provider_text_fixture_controls publishes Search and Tree with an explicit relation.
provider_text_fixture_controls :: proc(
    fixture: ^Provider_Text_Fixture) -> [2]portable.Control_Publication_Input {
    return {
        {
            native_id = 2,
            role = .Search_Input,
            label = "Search",
            value = string(fixture^.text[:fixture^.length]),
            text_present = true,
            actions = {.Focus, .Replace_Selected_Text, .Set_Text_Selection},
            enabled = true,
            focusable = true,
            focused = true,
            controls_native_id = 3,
            bounds = {
                x0 = 10,
                y0 = 20,
                x1 = 100,
                y1 = 40,
            },
            facts = {
                relation_count = 1,
                relations = {{
                    kind = .Controller_For,
                    target_native_id = 3,
                }, {}, {}, {}},
            },
        },
        {
            native_id = 3,
            role = .Tree,
            label = "Library",
            enabled = true,
            focusable = true,
            facts = {
                relation_count = 1,
                relations = {{
                    kind = .Controlled_By,
                    target_native_id = 2,
                }, {}, {}, {}},
            },
        },
    }
}

// provider_text_fixture_apply applies one exact queued command at the display-owner fixture.
provider_text_fixture_apply :: proc(
    fixture: ^Provider_Text_Fixture, request: ^portable.Queued_Action) -> bool {
    text := string(fixture^.text[:fixture^.length])
    first, first_valid := portable.control_text_offset(
        text, int(request^.selection_anchor))
    last, last_valid := portable.control_text_offset(text, int(request^.selection_focus))
    if !first_valid || !last_valid {
        return false
    }
    if request^.request.kind == .Copy || request^.request.kind == .Cut {
        copy(fixture^.clipboard[:], fixture^.text[first:last])
        fixture^.clipboard_length = last - first
    }
    if request^.request.kind == .Copy || request^.request.kind == .Set_Text_Selection {
        return true
    }
    replacement := string(request^.payload[:request^.payload_length])
    if request^.request.kind == .Delete_Text || request^.request.kind == .Cut {
        replacement = ""
    } else if request^.request.kind == .Paste {
        replacement = string(fixture^.clipboard[:fixture^.clipboard_length])
    } else if request^.request.kind == .Replace_Text {
        first, last = 0, len(text)
    }
    if len(text) - (last - first) + len(replacement) > len(fixture^.text) {
        return false
    }
    copy(
        fixture^.text[
            first + len(replacement):first + len(replacement) + len(text) - last],
        fixture^.text[last:len(text)])
    copy(fixture^.text[first:first + len(replacement)], transmute([]u8)replacement)
    fixture^.length = len(text) - (last - first) + len(replacement)
    return true
}

// Verify Unicode, empty text, selection and granular edits independently on a private bus.
@(test)
provider_private_bus_search_text_editing :: proc(t: ^testing.T) {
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
    fixture: Provider_Text_Fixture = {
        publication = &publication,
        actions = &actions,
    }
    copy(fixture.clipboard[:], "粘")
    fixture.clipboard_length = len("粘")
    controls := provider_text_fixture_controls(&fixture)
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &actions)
    provider_text_fixture_probe(t, worker, &bus, &fixture)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// provider_text_fixture_probe runs Python protocol checks and services exact owner receipts.
provider_text_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus,
    fixture: ^Provider_Text_Fixture) {
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error != nil || flag != "1" {
        return
    }
    diagnostics := worker_diagnostics(worker)
    process, error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(bus^.address[:bus^.length]),
            string(diagnostics.unique_name[:diagnostics.unique_length]), "text",
        },
        stderr = os.stderr,
        stdout = os.stdout,
    })
    testing.expect(t, error == nil)
    if error != nil {
        return
    }
    for count := 0; count < 9; count += 1 {
        if !provider_text_fixture_request(t, fixture) {
            break
        }
    }
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil && result.success)
}

// provider_text_fixture_request commits a queued command and republishes owner facts.
provider_text_fixture_request :: proc(
    t: ^testing.T, fixture: ^Provider_Text_Fixture) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 5 * time.Second {
        request: portable.Queued_Action
        if !portable.action_queue_pop(fixture^.actions, &request) {
            time.sleep(time.Millisecond)
            continue
        }
        testing.expect(t, provider_text_fixture_apply(fixture, &request))
        controls := provider_text_fixture_controls(fixture)
        if request.request.kind == .Set_Text_Selection {
            controls[0].text_anchor_byte = int(request.selection_anchor)
            controls[0].text_cursor_byte = int(request.selection_focus)
            text := string(fixture^.text[:fixture^.length])
            controls[0].text_anchor_byte, _ =
                portable.control_text_offset(text, int(request.selection_anchor))
            controls[0].text_cursor_byte, _ =
                portable.control_text_offset(text, int(request.selection_focus))
        } else {
            controls[0].text_anchor_byte = fixture^.length
            controls[0].text_cursor_byte = fixture^.length
        }
        testing.expect_value(t,
            portable.protected_publish_controls(fixture^.publication, {
                controls = controls[:],
            }), portable.Publication_Status.Ok)
        testing.expect(t, portable.action_queue_complete(fixture^.actions, {
            token = request.request.token,
            target = request.request.target,
            outcome = .Applied,
        }))
        return true
    }
    testing.expect(t, false)
    return false
}
