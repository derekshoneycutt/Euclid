#+build linux
package linux_gio

import "core:testing"
import "core:time"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import gobject "../../../../../libs/gobject"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// reconnect_test_wait observes synchronized diagnostics without touching worker state.
reconnect_test_wait :: proc(worker: ^Worker, reconnects, embeds: u64) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 5 * time.Second {
        diagnostics := worker_diagnostics(worker)
        if diagnostics.status == .Ready && diagnostics.reconnects >= reconnects &&
           diagnostics.registry_embeds >= embeds {
            return true
        }
        time.sleep(10 * time.Millisecond)
    }
    return false
}

// reconnect_test_role checks one object through an independent native client.
reconnect_test_role :: proc(
    bus: ^Worker_Test_Bus, worker: ^Worker, path: cstring) -> bool {
    error: ^glib.Error
    client := gio.g_dbus_connection_new_for_address_sync(
        cstring(&bus^.address[0]), {.Authentication_Client, .Message_Bus_Connection},
        nil, nil, &error)
    if client == nil {
        if error != nil {
            glib.g_error_free(error)
        }
        return false
    }
    defer gobject.g_object_unref(rawptr(client))
    diagnostics := worker_diagnostics(worker)
    empty := glib.g_variant_new_tuple(nil, 0)
    reply := gio.g_dbus_connection_call_sync(client, cstring(&diagnostics.unique_name[0]),
        path, "org.a11y.atspi.Accessible", "GetRole", empty, nil, {}, 1000, nil, &error)
    if error != nil {
        glib.g_error_free(error)
    }
    if reply == nil {
        return false
    }
    glib.g_variant_unref(reply)
    return true
}

// reconnect_test_removed waits for a tombstone without exposing worker-owned maps.
reconnect_test_removed :: proc(
    bus: ^Worker_Test_Bus, worker: ^Worker, path: cstring) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 3 * time.Second {
        if !reconnect_test_role(bus, worker, path) {
            return true
        }
        time.sleep(10 * time.Millisecond)
    }
    return false
}

// Verify registry restart, whole-bus reconnect, and retired paths across one worker.
@(test)
provider_reconnect_preserves_tombstones_and_explicit_sessions :: proc(t: ^testing.T) {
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
    controls := provider_test_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &worker^.actions)
    testing.expect(t, reconnect_test_wait(worker, 0, 1))
    testing.expect(t, reconnect_test_role(&bus, worker, ROOT_PATH))
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:1],
    }), portable.Publication_Status.Ok)
    testing.expect(t,
        reconnect_test_removed(&bus, worker, "/org/a11y/atspi/accessible/n3"))
    reconnect_test_registry(t, worker, &bus)
    reconnect_test_bus(t, worker, &bus)
    reconnect_test_tombstone(t, worker, &bus, &publication, controls[:])
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// reconnect_test_tombstone verifies a removed ID cannot revive after whole-bus reconnect.
reconnect_test_tombstone :: proc(
    t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus,
    publication: ^portable.Protected_Control_Publication,
    controls: []portable.Control_Publication_Input) {
    testing.expect_value(t, portable.protected_publish_controls(publication, {
        controls = controls,
    }), portable.Publication_Status.Ok)
    time.sleep(50 * time.Millisecond)
    testing.expect(t,
        !reconnect_test_role(bus, worker, "/org/a11y/atspi/accessible/n3"))
    testing.expect(t,
        reconnect_test_role(bus, worker, "/org/a11y/atspi/accessible/n2"))
}

// reconnect_test_registry verifies a registry-only restart re-embeds the same connection.
reconnect_test_registry :: proc(t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus) {
    before := worker_diagnostics(worker)
    testing.expect(t, worker_test_registry_restart(bus))
    testing.expect(t, reconnect_test_wait(worker, 0, before.registry_embeds + 1))
    after := worker_diagnostics(worker)
    testing.expect_value(t, after.reconnects, before.reconnects)
    testing.expect(t, after.registry_reconnects > before.registry_reconnects)
    testing.expect(t, reconnect_test_role(bus, worker, ROOT_PATH))
}

// reconnect_test_bus verifies a whole-bus loss reconnects and re-embeds once.
reconnect_test_bus :: proc(t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus) {
    before := worker_diagnostics(worker)
    testing.expect(t, worker_test_bus_restart(t, bus))
    testing.expect(t, worker_test_registry_restart(bus))
    testing.expect(t, reconnect_test_wait(worker, before.reconnects + 1,
        before.registry_embeds + 1))
    after := worker_diagnostics(worker)
    testing.expect(t, after.reconnects > before.reconnects)
    testing.expect(t, after.registry_embeds > before.registry_embeds)
    testing.expect(t, reconnect_test_role(bus, worker, ROOT_PATH))
}

// Verify repeated worker sessions re-export controls and retain monotonic token sessions.
@(test)
provider_repeated_worker_sessions_reexport_without_reviving_tokens :: proc(
    t: ^testing.T) {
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
    controls := provider_test_controls()
    testing.expect_value(t, portable.protected_publish_controls(&publication, {
        controls = controls[:],
    }), portable.Publication_Status.Ok)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &worker^.actions)
    testing.expect(t, reconnect_test_wait(worker, 0, 1))
    session := worker^.provider.session
    worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &worker^.actions)
    testing.expect(t, reconnect_test_wait(worker, 0, 1))
    testing.expect(t, worker^.provider.session > session)
    testing.expect(t, reconnect_test_role(&bus, worker, "/org/a11y/atspi/accessible/n2"))
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// Verify disconnect and orderly shutdown reject queued work with distinct outcomes.
@(test)
provider_reconnect_rejects_pending_exact_tokens :: proc(t: ^testing.T) {
    queue: portable.Action_Queue
    worker: Worker
    worker.provider.actions = &queue
    for outcome in ([?]portable.Action_Outcome{.Stale, .Closing}) {
        token: portable.Action_Token = {
            session_generation = 1,
            value = 1 if outcome == .Stale else 2,
        }
        target: portable.Action_Target = {
            native_id = 2,
            publication_generation = 1,
        }
        request: portable.Queued_Action = {
            qualified = true,
            target_native_id = target.native_id,
            publication_generation = target.publication_generation,
            request = {
                token = token,
                target = target,
                kind = .Focus,
                completion = .Commit,
                deadline_ns = 100,
            },
        }
        testing.expect_value(t, portable.action_queue_push(&queue, &request),
            portable.Action_Queue_Status.Ok)
        worker.provider.pending[0] = {
            token = token,
            target = target,
            occupied = true,
        }
        message: cstring = "Provider disconnected" if
            outcome == .Stale else "Provider shutdown"
        provider_teardown_pending(&worker, message, outcome)
        receipt: portable.Action_Receipt
        testing.expect(t, portable.action_queue_pop_receipt(&queue, &receipt))
        testing.expect_value(t, receipt.outcome, outcome)
        testing.expect_value(t, receipt.token, token)
        request = {}
        testing.expect(t, !portable.action_queue_pop(&queue, &request))
    }
}
