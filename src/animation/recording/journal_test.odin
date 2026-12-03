#+test
package recording

import "core:testing"

// Keep Julia's isbits mirrors aligned with the native value-copy ABI.
@(test)
recording_journal_abi_values_have_stable_layout :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(Recording_Action), 96)
    testing.expect_value(t, size_of(Journal_Admission_Reservation), 24)
    testing.expect_value(t, size_of(Journal_Status), 32)
    testing.expect_value(t, size_of(Journal_Result), 32)
}

// Ensure a pending identity reservation prevents close and is safely cancellable.
@(test)
recording_journal_reservations_prevent_conflicting_close :: proc(t: ^testing.T) {
    journal: Journal
    clear: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Clear,
        sequence = 1,
    }
    status := journal_begin_with_clear(&journal, 24, clear)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    testing.expect_value(t, journal.request_count, 2)
    testing.expect_value(t, journal.next_sequence, 2)

    stale_target := journal_prepare_append(&journal, 24, .Hide, 0, 900)
    testing.expect_value(t, stale_target.status, Journal_Admission_Result.Not_Recording)
    reservation := journal_prepare_append(&journal, 24, .Point, 1)
    testing.expect_value(t, reservation.status, Journal_Admission_Result.Accepted)
    testing.expect_value(t, reservation.sequence, 2)
    close_status, _ := journal_close(&journal, 24)
    testing.expect_value(t, close_status, Journal_Admission_Result.Queue_Full)
    testing.expect(t, journal_cancel_append(&journal, reservation.token))
    testing.expect_value(t, journal.next_sequence, 2)
}

// Keep start clear, typed identity admission, visibility, and close ordered.
@(test)
recording_journal_commits_local_identity_before_visibility :: proc(t: ^testing.T) {
    journal: Journal
    clear: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Clear,
        sequence = 1,
    }
    testing.expect_value(t, journal_begin_with_clear(
        &journal, 24, clear), Journal_Admission_Result.Accepted)
    reservation := journal_prepare_append(&journal, 24, .Point, 1)
    point := recording_journal_test_point(2, 901)
    testing.expect_value(t, journal_commit_append(
        &journal, reservation.token, point), Journal_Admission_Result.Accepted)
    hide_reservation := journal_prepare_append(&journal, 24, .Hide, 0, 901)
    testing.expect_value(
        t, hide_reservation.status, Journal_Admission_Result.Accepted)
    hide: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Hide,
        sequence = hide_reservation.sequence,
        identity = 901,
    }
    testing.expect_value(t, journal_commit_append(
        &journal, hide_reservation.token, hide), Journal_Admission_Result.Accepted)
    close_status, _ := journal_close(&journal, 24)
    testing.expect_value(t, close_status, Journal_Admission_Result.Accepted)

    expected: [5]Journal_Request_Kind = {
        .Begin, .Append, .Append, .Append, .Close,
    }
    journal_test_drain_expected(t, &journal, expected[:])
}

// Complete a typed expected FIFO prefix and consume each joined result.
journal_test_drain_expected :: proc(
    t: ^testing.T,
    journal: ^Journal,
    expected: []Journal_Request_Kind) {
    for kind in expected {
        request, available := journal_peek_request(journal)
        testing.expect(t, available)
        testing.expect_value(t, request.kind, kind)
        testing.expect(t, journal_mark_submitted(
            journal, request.request_id, request.take_generation))
        testing.expect(t, journal_complete(
            journal, request.request_id, request.take_generation, true))
        _, _ = journal_take_result(journal)
    }
}

// Close membership using the capacity reserved beyond ordinary action admission.
@(test)
recording_journal_closes_when_action_queue_is_backlogged :: proc(t: ^testing.T) {
    journal: Journal
    clear: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Clear,
        sequence = 1,
    }
    testing.expect_value(t, journal_begin_with_clear(
        &journal, 25, clear), Journal_Admission_Result.Accepted)
    sequences: [5]u64 = {2, 3, 4, 5, 6}
    for sequence in sequences {
        action: Recording_Action = {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Wait,
            sequence = sequence,
            duration = 1,
        }
        status, _ := journal_append(&journal, 25, action)
        testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    }
    testing.expect_value(t, journal.request_count, RECORDING_JOURNAL_REQUEST_CAPACITY - 1)
    close_status, _ := journal_close(&journal, 25)
    testing.expect_value(t, close_status, Journal_Admission_Result.Accepted)
    testing.expect(t, journal_status(&journal).closed)
}

// Preserve ordered begin, append, and close requests with immediate membership close.
@(test)
recording_journal_admits_ordered_requests_and_closes_membership :: proc(
    t: ^testing.T) {
    journal: Journal
    begin_status, begin_id := journal_begin(&journal, 17)
    testing.expect_value(t, begin_status, Journal_Admission_Result.Accepted)
    action := recording_journal_test_point(1, 21)
    append_status, append_id := journal_append(&journal, 17, action)
    testing.expect_value(t, append_status, Journal_Admission_Result.Accepted)
    close_status, close_id := journal_close(&journal, 17)
    testing.expect_value(t, close_status, Journal_Admission_Result.Accepted)
    testing.expect(t, journal.closed)
    closed_status, _ := journal_append(
        &journal, 17, recording_journal_test_point(2, 22))
    testing.expect_value(t, closed_status, Journal_Admission_Result.Closed)

    expected_kinds: [3]Journal_Request_Kind = {.Begin, .Append, .Close}
    expected_ids: [3]u64 = {begin_id, append_id, close_id}
    for kind, index in expected_kinds {
        request, available := journal_peek_request(&journal)
        testing.expect(t, available)
        testing.expect_value(t, request.kind, kind)
        testing.expect_value(t, request.request_id, expected_ids[index])
        testing.expect(t, journal_mark_submitted(
            &journal, request.request_id, request.take_generation))
        testing.expect(t, journal_complete(
            &journal, request.request_id, request.take_generation, true))
        result, has_result := journal_take_result(&journal)
        testing.expect(t, has_result)
        testing.expect_value(t, result.request_id, request.request_id)
        testing.expect_value(t, result.take_generation, 17)
        testing.expect(t, result.succeeded)
    }
}

// Apply backpressure across queued requests and unconsumed joined results.
@(test)
recording_journal_bounds_outstanding_storage :: proc(t: ^testing.T) {
    journal: Journal
    status, begin_id := journal_begin(&journal, 18)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    request, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect(t, journal_mark_submitted(
        &journal, begin_id, request.take_generation))
    testing.expect(t, journal_complete(&journal, begin_id, 18, true))

    for sequence in 1..=RECORDING_JOURNAL_REQUEST_CAPACITY - 2 {
        action := recording_journal_test_point(
            u64(sequence), u64(30 + sequence))
        status, _ = journal_append(&journal, 18, action)
        testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    }
    status, _ = journal_append(&journal, 18,
        recording_journal_test_point(
            u64(RECORDING_JOURNAL_REQUEST_CAPACITY - 1), 99))
    testing.expect_value(t, status, Journal_Admission_Result.Queue_Full)

    _, has_result := journal_take_result(&journal)
    testing.expect(t, has_result)
    status, _ = journal_append(&journal, 18,
        recording_journal_test_point(
            u64(RECORDING_JOURNAL_REQUEST_CAPACITY - 1), 99))
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
}

// Discard queued writes and ignore an active worker result from the retired take.
@(test)
recording_journal_retirement_discards_late_generation_results :: proc(
    t: ^testing.T) {
    journal: Journal
    status, begin_id := journal_begin(&journal, 19)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    begin_request, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect(t, journal_mark_submitted(
        &journal, begin_id, begin_request.take_generation))
    status, _ = journal_append(
        &journal, 19, recording_journal_test_point(1, 41))
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    status, _ = journal_discard(&journal, 19)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    testing.expect(t, journal.retiring)
    testing.expect(t, !journal_complete(&journal, begin_id, 19, true))
    testing.expect_value(t, journal.result_count, 0)

    discard, has_discard := journal_peek_request(&journal)
    testing.expect(t, has_discard)
    testing.expect_value(t, discard.kind, Journal_Request_Kind.Discard)
    testing.expect(t, journal_mark_submitted(
        &journal, discard.request_id, discard.take_generation))
    testing.expect(t, journal_complete(
        &journal, discard.request_id, discard.take_generation, true))
    testing.expect_value(t, journal.take_generation, 0)
    _, has_result := journal_take_result(&journal)
    testing.expect(t, !has_result)
}

// Fail a write visibly and replace later writes with one cleanup request.
@(test)
recording_journal_write_failure_blocks_following_actions :: proc(t: ^testing.T) {
    journal: Journal
    status, begin_id := journal_begin(&journal, 20)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    begin, _ := journal_peek_request(&journal)
    testing.expect(t, journal_mark_submitted(
        &journal, begin_id, begin.take_generation))
    testing.expect(t, journal_complete(&journal, begin_id, 20, true))
    _, has_begin_result := journal_take_result(&journal)
    testing.expect(t, has_begin_result)
    _, _ = journal_append(&journal, 20, recording_journal_test_point(1, 51))
    _, _ = journal_append(&journal, 20, recording_journal_test_point(2, 52))
    action_request, _ := journal_peek_request(&journal)
    testing.expect(t, journal_mark_submitted(
        &journal, action_request.request_id, action_request.take_generation))
    testing.expect(t, journal_complete(
        &journal, action_request.request_id, 20, false))
    testing.expect(t, journal.failed)
    testing.expect(t, journal.retiring)
    cleanup, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect_value(t, cleanup.kind, Journal_Request_Kind.Discard)
    failed_result, has_result := journal_take_result(&journal)
    testing.expect(t, has_result)
    testing.expect(t, !failed_result.succeeded)
}

// Restrict visibility actions to introduced host identities, not line points.
@(test)
recording_journal_visibility_references_only_hosts :: proc(t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 21)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    line: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Line,
        sequence = 1,
        identity = 61,
        first_identity = 62,
        second_identity = 63,
        position = {0, 0, 0},
        second_position = {1, 0, 0},
        duration = 1,
        brush = 2,
    }
    status, _ = journal_append(&journal, 21, line)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    hide_point: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Hide,
        sequence = 2,
        identity = 62,
    }
    status, _ = journal_append(&journal, 21, hide_point)
    testing.expect_value(t, status, Journal_Admission_Result.Invalid_Action)
    hide_host := hide_point
    hide_host.identity = 61
    status, _ = journal_append(&journal, 21, hide_host)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
}

// Keep save admission distinct from completion and permit retry after failure.
@(test)
recording_journal_save_completion_is_retryable :: proc(t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 22)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    _, _ = journal_append(&journal, 22, recording_journal_test_point(1, 71))
    _, _ = journal_close(&journal, 22)
    save_status, save_id := journal_save(&journal, 22, "Example")
    testing.expect_value(t, save_status, Journal_Admission_Result.Accepted)
    testing.expect(t, journal.save_requested)

    prefix_kinds: [3]Journal_Request_Kind = {.Begin, .Append, .Close}
    for kind in prefix_kinds {
        request, available := journal_peek_request(&journal)
        testing.expect(t, available)
        testing.expect_value(t, request.kind, kind)
        testing.expect(t, journal_mark_submitted(
            &journal, request.request_id, request.take_generation))
        testing.expect(t, journal_complete(
            &journal, request.request_id, request.take_generation, true))
        _, _ = journal_take_result(&journal)
    }
    request, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect_value(t, request.kind, Journal_Request_Kind.Save)
    testing.expect_value(t, string(request.name[:request.name_length]), "Example")
    testing.expect(t, journal_mark_submitted(
        &journal, save_id, request.take_generation))
    testing.expect(t, journal_complete(&journal, save_id, 22, false))
    result, has_result := journal_take_result(&journal)
    testing.expect(t, has_result)
    testing.expect_value(t, result.kind, Journal_Request_Kind.Save)
    testing.expect(t, !result.succeeded)
    testing.expect(t, !journal.failed && !journal.retiring)

    save_status, _ = journal_save(&journal, 22, "Example")
    testing.expect_value(t, save_status, Journal_Admission_Result.Accepted)
}

// Preserve all earlier writes and the save before retirement deletes its source.
@(test)
recording_journal_retirement_preserves_admitted_save :: proc(t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 23)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    _, _ = journal_append(&journal, 23, recording_journal_test_point(1, 81))
    _, _ = journal_close(&journal, 23)
    _, _ = journal_save(&journal, 23, "Retained")
    status, _ = journal_discard(&journal, 23)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    testing.expect(t, journal.retiring_after_save)

    expected_kinds: [5]Journal_Request_Kind = {
        .Begin,
        .Append,
        .Close,
        .Save,
        .Discard,
    }
    for kind in expected_kinds {
        request, available := journal_peek_request(&journal)
        testing.expect(t, available)
        testing.expect_value(t, request.kind, kind)
        testing.expect(t, journal_mark_submitted(
            &journal, request.request_id, request.take_generation))
        testing.expect(t, journal_complete(
            &journal, request.request_id, request.take_generation, true))
        if kind != .Discard {
            _, _ = journal_take_result(&journal)
        }
    }
    testing.expect_value(t, journal.take_generation, 0)
    testing.expect(t, !journal.save_requested)
}

// Build one action with stable primitive fields for queue admission tests.
recording_journal_test_point :: proc(
    sequence, identity: u64) -> Recording_Action {
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = sequence,
        identity = identity,
        position = {0.25, 0.5, 0},
        duration = 1,
        brush = 5,
    }
}
