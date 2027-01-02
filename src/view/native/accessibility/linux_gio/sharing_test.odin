#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// provider_sharing_fixture_controls publishes checklist, lock and modal facts.
provider_sharing_fixture_controls :: proc() -> [6]portable.Control_Publication_Input {
    controls: [6]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Panel,
            label = "Collections",
            actions = {.Focus, .Scroll},
            enabled = true,
            focusable = true,
        },
        {
            native_id = 3,
            parent_native_id = 2,
            role = .Checkbox,
            label = "Destination",
            actions = {.Focus, .Toggle, .Scroll},
            enabled = true,
            focusable = true,
            checked = true,
        },
        {
            native_id = 4,
            role = .Button,
            label = "Import",
            actions = {.Focus, .Activate},
            focusable = true,
            facts = {
                read_only = true,
            },
        },
        {
            native_id = 5,
            role = .Status,
            label = "Could not read file",
            facts = {
                live = .Polite,
            },
        },
        {
            native_id = 6,
            role = .Panel,
            label = "Add to collections",
            facts = {
                modal = true,
            },
            enabled = true,
        },
        {
            native_id = 7,
            parent_native_id = 6,
            role = .Checkbox,
            label = "Destination",
            actions = {.Focus, .Toggle},
            enabled = true,
            focusable = true,
            focused = true,
        },
    }
    return controls
}

// Verify Sharing lists and membership modal facts on an independent private bus.
@(test)
provider_private_bus_sharing_and_membership_facts :: proc(t: ^testing.T) {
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
    controls := provider_sharing_fixture_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &actions)
    provider_sharing_fixture_probe(t, worker, &actions)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// Run the independent Sharing probe and complete its exact owner-backed reveal.
provider_sharing_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker, actions: ^portable.Action_Queue) {
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error == nil && flag == "1" {
        diagnostics := worker_diagnostics(worker)
        process, error := os.process_start({
            command = {
                "python3", "tools/accessibility/gio_provider_probe.py",
                string(cstring(&worker^.address[0])),
                string(diagnostics.unique_name[:diagnostics.unique_length]), "sharing",
            },
            stderr = os.stderr,
            stdout = os.stdout,
        })
        testing.expect(t, error == nil)
        if error == nil {
            start := time.tick_now()
            for time.tick_since(start) < 5 * time.Second {
                request: portable.Queued_Action
                if portable.action_queue_pop(actions, &request) {
                    testing.expect_value(t, request.target_native_id, u64(3))
                    testing.expect_value(t, request.request.kind,
                        portable.Action_Kind.Scroll_Into_View)
                    testing.expect(t, portable.action_queue_complete(actions, {
                        token = request.request.token,
                        target = request.request.target,
                        outcome = .Applied,
                    }))
                    break
                }
                time.sleep(time.Millisecond)
            }
            result, wait_error := os.process_wait(process)
            testing.expect(t, wait_error == nil && result.success)
        }
    }
}
