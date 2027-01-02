package accessibility

import "core:testing"
import storage "../core/storage"

// Verify native IDs are monotonic, reversible, retired, and never reused.
@(test)
native_id_registry_preserves_session_identity :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    registry: Native_Id_Registry
    testing.expect(t, native_id_registry_init(&registry, &memory))
    root, root_ok := native_id_lookup(&registry, SYNTHETIC_NATIVE_ID)
    testing.expect(t, root_ok)
    testing.expect_value(t, root.domain, Identity_Domain.Synthetic)
    child: Qualified_Identity = {
        domain = .Ui,
        local_id = 42,
        generation = 3,
    }
    child_id, child_ok := native_id_resolve(&registry, child)
    testing.expect(t, child_ok)
    testing.expect_value(t, child_id, u64(2))
    duplicate_id, duplicate_ok := native_id_resolve(&registry, child)
    testing.expect(t, duplicate_ok)
    testing.expect_value(t, duplicate_id, child_id)
    testing.expect(t, native_id_retire(&registry, child_id))
    _, retired_ok := native_id_lookup(&registry, child_id)
    testing.expect(t, !retired_ok)
    replacement := child
    replacement.generation += 1
    replacement_id, replacement_ok := native_id_resolve(&registry, replacement)
    testing.expect(t, replacement_ok)
    testing.expect_value(t, replacement_id, child_id + 1)
    testing.expect_value(t, registry.diagnostics.retired, 1)
}

// Verify UUID-backed semantic identities do not require an unrelated local ID.
@(test)
native_id_registry_accepts_stable_uuid_identity :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    registry: Native_Id_Registry
    testing.expect(t, native_id_registry_init(&registry, &memory))
    identity: Qualified_Identity = {
        domain = .Ui,
        owner_domain = 8,
    }
    identity.stable_uuid[0] = 1
    native_id, ok := native_id_resolve(&registry, identity)
    testing.expect(t, ok)
    testing.expect_value(t, native_id, u64(2))
    resolved, found := native_id_lookup(&registry, native_id)
    testing.expect(t, found)
    testing.expect_value(t, resolved, identity)
}

// Verify zero local IDs are valid only when qualified by a UI owner domain.
@(test)
native_id_registry_accepts_owner_qualified_zero :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    registry: Native_Id_Registry
    testing.expect(t, native_id_registry_init(&registry, &memory))
    identity: Qualified_Identity = {
        domain = .Ui,
        owner_domain = 9,
        generation = 1,
    }
    native_id, ok := native_id_resolve(&registry, identity)
    testing.expect(t, ok)
    resolved, found := native_id_lookup(&registry, native_id)
    testing.expect(t, found)
    testing.expect_value(t, resolved, identity)
    _, invalid := native_id_resolve(&registry, {
        domain = .Ui,
    })
    testing.expect(t, !invalid)
}

// Verify the registry rejects exhaustion without wrapping or retargeting IDs.
@(test)
native_id_registry_rejects_capacity_exhaustion :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    registry: Native_Id_Registry
    testing.expect(t, native_id_registry_init(&registry, &memory))
    for local_id in 2..=NATIVE_ID_CAPACITY {
        _, ok := native_id_resolve(&registry, {
            domain = .Ui,
            local_id = u64(local_id),
        })
        testing.expect(t, ok)
    }
    _, beyond_old_limit := native_id_resolve(&registry, {
        domain = .Ui,
        local_id = u64(NATIVE_ID_CAPACITY + 1),
    })
    testing.expect(t, beyond_old_limit)
    registry.next_id = 0
    native_id, ok := native_id_resolve(&registry, {
        domain = .Ui,
        local_id = u64(NATIVE_ID_CAPACITY + 2),
    })
    testing.expect(t, !ok)
    testing.expect_value(t, native_id, u64(0))
    testing.expect_value(t, registry.diagnostics.exhaustion, 1)
}

// Verify repeated popup retirement reuses slots without reusing native IDs.
@(test)
native_id_registry_bounds_popup_retirement :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    registry: Native_Id_Registry
    testing.expect(t, native_id_registry_init(&registry, &memory))
    previous := SYNTHETIC_NATIVE_ID
    for generation in 1..=NATIVE_ID_CAPACITY * 2 {
        for local_id in 0..<3 {
            identity: Qualified_Identity = {
                domain = .Ui,
                owner_domain = 11,
                local_id = u64(local_id),
                generation = u64(generation),
            }
            native_id, ok := native_id_resolve(&registry, identity)
            testing.expect(t, ok)
            testing.expect_value(t, native_id, previous+1)
            testing.expect(t, native_id_retire(&registry, native_id))
            _, found := native_id_lookup(&registry, native_id)
            testing.expect(t, !found)
            previous = native_id
        }
    }
    _, admitted := native_id_resolve(&registry, {
        domain = .Ui,
        owner_domain = 11,
        generation = u64(NATIVE_ID_CAPACITY),
    })
    testing.expect(t, admitted)
    testing.expect_value(t, registry.diagnostics.exhaustion, 0)
    testing.expect_value(t, registry.count, 2)
}

// Verify callback ingress is FIFO, bounded, and denied after close.
@(test)
action_queue_is_bounded_and_closeable :: proc(t: ^testing.T) {
    queue: Action_Queue
    first: Queued_Action = {
        kind = 1,
        target_native_id = 2,
        publication_generation = 7,
    }
    second: Queued_Action = {
        kind = 2,
        target_native_id = 3,
        publication_generation = 7,
    }
    testing.expect_value(t, action_queue_push(&queue, &first),
        Action_Queue_Status.Ok)
    testing.expect_value(t, action_queue_push(&queue, &second),
        Action_Queue_Status.Ok)
    drained: Queued_Action
    testing.expect(t, action_queue_pop(&queue, &drained))
    testing.expect_value(t, drained.kind, u16(1))
    action_queue_close(&queue)
    testing.expect_value(t, action_queue_push(&queue, &first),
        Action_Queue_Status.Closing)
    testing.expect(t, action_queue_pop(&queue, &drained))
    testing.expect_value(t, drained.kind, u16(2))
    diagnostics := action_queue_diagnostics_snapshot(&queue)
    testing.expect_value(t, diagnostics.accepted, 2)
    testing.expect_value(t, diagnostics.drained, 2)
    testing.expect_value(t, diagnostics.closing_rejections, 1)
}

// Verify malformed payloads and full queues are rejected without overwrite.
@(test)
action_queue_rejects_invalid_and_overflowing_requests :: proc(t: ^testing.T) {
    queue: Action_Queue
    invalid: Queued_Action = {
        target_native_id = 2,
        payload_length = ACTION_PAYLOAD_CAPACITY + 1,
    }
    testing.expect_value(t, action_queue_push(&queue, &invalid),
        Action_Queue_Status.Payload_Overflow)
    request: Queued_Action = {
        target_native_id = 2,
    }
    for _ in 0..<ACTION_QUEUE_CAPACITY {
        testing.expect_value(t, action_queue_push(&queue, &request),
            Action_Queue_Status.Ok)
    }
    testing.expect_value(t, action_queue_push(&queue, &request),
        Action_Queue_Status.Full)
    diagnostics := action_queue_diagnostics_snapshot(&queue)
    testing.expect_value(t, diagnostics.invalid_requests, 1)
    testing.expect_value(t, diagnostics.overflows, 1)
    testing.expect_value(t, diagnostics.peak_count, ACTION_QUEUE_CAPACITY)
}

// Build a qualified action with explicit native publication and monotonic deadline.
native_storage_test_request :: proc(token: u64, completion: Action_Completion) ->
    Queued_Action {
    return {
        qualified = true,
        target_native_id = 2,
        publication_generation = 7,
        request = {
            token = {
                session_generation = 1,
                value = token,
            },
            target = {
                native_id = 2,
                publication_generation = 7,
            },
            kind = .Activate,
            completion = completion,
            deadline_ns = 100,
        },
    }
}

// Verify commit requests retain admission and reject stale exact-token receipts.
@(test)
action_queue_tracks_qualified_completion :: proc(t: ^testing.T) {
    queue: Action_Queue
    request := native_storage_test_request(1, .Commit)
    testing.expect_value(t, action_queue_push(&queue, &request), Action_Queue_Status.Ok)
    testing.expect_value(t,
        action_queue_push(&queue, &request), Action_Queue_Status.Invalid_Target)
    drained: Queued_Action
    testing.expect(t, action_queue_pop(&queue, &drained))
    receipt: Action_Receipt = {
        token = request.request.token,
        target = request.request.target,
        outcome = .Accepted,
    }
    testing.expect(t, action_queue_complete(&queue, receipt))
    testing.expect(t, !action_queue_pop_receipt(&queue, &receipt))
    receipt.outcome = .Applied
    receipt.target.publication_generation += 1
    testing.expect(t, !action_queue_complete(&queue, receipt))
    receipt.target = request.request.target
    testing.expect(t, action_queue_complete(&queue, receipt))
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.outcome, Action_Outcome.Applied)
    testing.expect(t, !action_queue_complete(&queue, receipt))
    diagnostics := action_queue_diagnostics_snapshot(&queue)
    testing.expect_value(t, diagnostics.pending_count, 0)
    testing.expect_value(t, diagnostics.stale_receipts, u64(2))
}

// Verify a full receipt ring retains terminal work and retries without losing it.
@(test)
action_queue_retains_full_receipts :: proc(t: ^testing.T) {
    queue: Action_Queue
    for token in 1..=ACTION_RECEIPT_CAPACITY {
        request := native_storage_test_request(u64(token), .Admission)
        testing.expect_value(t,
            action_queue_push(&queue, &request), Action_Queue_Status.Ok)
        drained: Queued_Action
        testing.expect(t, action_queue_pop(&queue, &drained))
        testing.expect(t, action_queue_complete(&queue, {
            token = request.request.token,
            target = request.request.target,
            outcome = .Applied,
        }))
    }
    request := native_storage_test_request(u64(ACTION_RECEIPT_CAPACITY + 1), .Admission)
    testing.expect_value(t, action_queue_push(&queue, &request), Action_Queue_Status.Ok)
    drained: Queued_Action
    testing.expect(t, action_queue_pop(&queue, &drained))
    testing.expect(t, action_queue_complete(&queue, {
        token = request.request.token,
        target = request.request.target,
        outcome = .Applied,
    }))
    diagnostics := action_queue_diagnostics_snapshot(&queue)
    testing.expect_value(t, diagnostics.pending_count, 1)
    testing.expect_value(t, diagnostics.receipt_count, ACTION_RECEIPT_CAPACITY)
    receipt: Action_Receipt
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    action_queue_flush_receipts(&queue)
    for _ in 1..<ACTION_RECEIPT_CAPACITY {
        testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    }
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.token.value, request.request.token.value)
    testing.expect_value(t, action_queue_diagnostics_snapshot(&queue).pending_count, 0)
}

// Verify deadline and shutdown skip queued work and preserve explicit terminal outcomes.
@(test)
action_queue_expiry_and_shutdown_reject_pending :: proc(t: ^testing.T) {
    queue: Action_Queue
    request := native_storage_test_request(1, .Commit)
    testing.expect_value(t, action_queue_push(&queue, &request), Action_Queue_Status.Ok)
    action_queue_expire(&queue, 100)
    drained: Queued_Action
    testing.expect(t, !action_queue_pop(&queue, &drained))
    receipt: Action_Receipt
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.outcome, Action_Outcome.Expired)
    request = native_storage_test_request(2, .Commit)
    testing.expect_value(t, action_queue_push(&queue, &request), Action_Queue_Status.Ok)
    testing.expect(t, action_queue_complete(&queue, {
        token = request.request.token,
        target = request.request.target,
        outcome = .Accepted,
    }))
    action_queue_close(&queue)
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.outcome, Action_Outcome.Closing)
    testing.expect_value(t, receipt.token.value, u64(2))
    testing.expect(t, !action_queue_pop(&queue, &drained))
}

// Verify the first terminal outcome wins deadline races without reviving a newer token.
@(test)
action_queue_terminal_races_preserve_exact_tokens :: proc(t: ^testing.T) {
    queue: Action_Queue
    first := native_storage_test_request(1, .Commit)
    testing.expect_value(t, action_queue_push(&queue, &first), Action_Queue_Status.Ok)
    drained: Queued_Action
    testing.expect(t, action_queue_pop(&queue, &drained))
    receipt: Action_Receipt = {
        token = first.request.token,
        target = first.request.target,
        outcome = .Accepted,
    }
    testing.expect(t, action_queue_complete(&queue, receipt))
    action_queue_expire(&queue, 100)
    receipt.outcome = .Applied
    testing.expect(t, !action_queue_complete(&queue, receipt))
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.outcome, Action_Outcome.Expired)
    second := native_storage_test_request(2, .Commit)
    second.request.token.session_generation = 2
    testing.expect_value(t, action_queue_push(&queue, &second), Action_Queue_Status.Ok)
    testing.expect(t, action_queue_pop(&queue, &drained))
    receipt.token = first.request.token
    receipt.target = second.request.target
    receipt.outcome = .Applied
    testing.expect(t, !action_queue_complete(&queue, receipt))
    receipt.token = second.request.token
    testing.expect(t, action_queue_complete(&queue, receipt))
    action_queue_expire(&queue, 101)
    testing.expect(t, action_queue_pop_receipt(&queue, &receipt))
    testing.expect_value(t, receipt.outcome, Action_Outcome.Applied)
    testing.expect_value(t, receipt.token, second.request.token)
}
