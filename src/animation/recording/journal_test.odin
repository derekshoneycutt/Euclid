#+test
package recording

import "core:testing"

@(test)
// Verify every Builder identity mix remains valid at the 384-local-identity ceiling.
recording_journal_accepts_builder_384_identity_ceiling :: proc(t: ^testing.T) {
    journal := new(Journal, context.allocator)
    defer free(journal, context.allocator)
    clear := recording_action_clear(1)
    testing.expect_value(t,
        journal_begin_with_clear(journal, 384, clear), Journal_Admission_Result.Accepted)

    identity: u64 = 1
    for _ in 0..<128 {
        action := recording_action_point(identity, identity, {
            position = {0.25, 0.25, 0},
            duration = 5.5,
            brush = 5,
            color_packed = 0xff123456,
        })
        testing.expect_value(t, recording_action_valid(action), Validation_Error.None)
        identity += 1
    }
    for _ in 0..<64 {
        action := recording_action_line(identity, identity, identity + 1, identity + 2, {
            first_position = {0.2, 0.3, 0},
            second_position = {0.7, 0.8, 0},
            duration = 7.5,
            brush = 5,
            color_packed = 0xff123456,
        })
        testing.expect_value(t, recording_action_valid(action), Validation_Error.None)
        identity += 3
    }
    for _ in 0..<64 {
        action := recording_action_circle(identity, identity, {
            center = {0.5, 0.5, 0},
            radius = 0.2,
            start_theta = 0,
            sweep_theta = 2 * 3.1415926535,
            duration = 8,
            brush = 5,
            color_packed = 0xff123456,
        })
        testing.expect_value(t, recording_action_valid(action), Validation_Error.None)
        identity += 1
    }
    journal.local_identity_count = 384
    journal.host_identity_count = 256
    testing.expect_value(t, journal.local_identity_count, 384)
    close_status, _ := journal_close(journal, 384)
    testing.expect_value(t, close_status, Journal_Admission_Result.Accepted)
}

// Keep Julia's isbits mirrors aligned with the native value-copy ABI.
@(test)
recording_journal_abi_values_have_stable_layout :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(Recording_Action_Bridge), 536)
    testing.expect_value(t, size_of(Journal_Admission_Reservation), 24)
    testing.expect_value(t, size_of(Journal_Status), 32)
    testing.expect_value(t, size_of(Journal_Result), 72)
}

// Ensure a pending identity reservation prevents close and is safely cancellable.
@(test)
recording_journal_reservations_prevent_conflicting_close :: proc(t: ^testing.T) {
    journal: Journal
    clear := recording_action_clear(1)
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
    clear := recording_action_clear(1)
    testing.expect_value(t, journal_begin_with_clear(
        &journal, 24, clear), Journal_Admission_Result.Accepted)
    reservation := journal_prepare_append(&journal, 24, .Point, 1)
    point := recording_journal_test_point(2, 901)
    testing.expect_value(t, journal_commit_append(
        &journal, reservation.token, point), Journal_Admission_Result.Accepted)
    hide_reservation := journal_prepare_append(&journal, 24, .Hide, 0, 901)
    testing.expect_value(
        t, hide_reservation.status, Journal_Admission_Result.Accepted)
    hide := recording_action_visibility(.Hide, hide_reservation.sequence, 901)
    testing.expect_value(t, journal_commit_append(
        &journal, hide_reservation.token, hide), Journal_Admission_Result.Accepted)
    close_status, _ := journal_close(&journal, 24)
    testing.expect_value(t, close_status, Journal_Admission_Result.Accepted)

    expected: [5]Journal_Request_Kind = {
        .Begin, .Append, .Append, .Append, .Close,
    }
    journal_test_drain_expected(t, &journal, expected[:])
}

// Admit Phase 4 host identities so later visibility actions can target them.
@(test)
recording_journal_tracks_phase_four_host_constructions :: proc(t: ^testing.T) {
    journal: Journal
    clear := recording_action_clear(1)
    testing.expect_value(t, journal_begin_with_clear(
        &journal, 26, clear), Journal_Admission_Result.Accepted)

    label_source: [RECORDING_LABEL_SOURCE_MAX_BYTES]u8
    copy(label_source[:], "A")
    actions: [3]Recording_Action = {
        recording_action_label(2, 901, Recording_Label_Payload{
            position = {0.25, 0.4, 0},
            source = label_source,
            source_length = 1,
            duration = 1,
            brush = 2,
            color_packed = 0xffabcdef,
        }),
        recording_action_parabola(3, 902, Recording_Parabola_Payload{
            vertex = {0.4, 0.5, 0},
            focal_distance = 0.1,
            rotation = 0.3,
            parameter_start = 1,
            parameter_finish = -1,
            draw_parameter = -0.5,
            link_length = 0.2,
            duration = 2,
            brush = 2,
            color_packed = 0xff123456,
        }),
        recording_action_hyperbola(4, 903, Recording_Hyperbola_Payload{
            branches = .Negative,
            center = {0.4, 0.5, 0},
            semimajor = 0.12,
            semiminor = 0.08,
            rotation = 0.6,
            parameter_start = 1,
            parameter_finish = -1,
            draw_parameter = 0.5,
            rail_half_length = 0.3,
            duration = 2,
            brush = 2,
            color_packed = 0xff123456,
        }),
    }
    for action in actions {
        reservation := journal_prepare_append(
            &journal, 26, action.kind, int(action.identity_count))
        testing.expect_value(t, reservation.status, Journal_Admission_Result.Accepted)
        testing.expect_value(t, journal_commit_append(
            &journal, reservation.token, action), Journal_Admission_Result.Accepted)
    }
    hide := journal_prepare_append(&journal, 26, .Hide, 0, 901)
    testing.expect_value(t, hide.status, Journal_Admission_Result.Accepted)
    testing.expect_value(t, journal.local_identity_count, 3)
    testing.expect_value(t, journal.host_identity_count, 3)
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
    clear := recording_action_clear(1)
    testing.expect_value(t, journal_begin_with_clear(
        &journal, 25, clear), Journal_Admission_Result.Accepted)
    sequences: [5]u64 = {2, 3, 4, 5, 6}
    for sequence in sequences {
        action := recording_action_wait(sequence, 1)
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

// Retiring a closed, unread take frees the result slots needed by the next session.
@(test)
recording_journal_retirement_frees_unread_take_results :: proc(t: ^testing.T) {
    journal: Journal
    clear := recording_action_clear(1)
    testing.expect_value(t, journal_begin_with_clear(&journal, 19, clear), .Accepted)
    for sequence in 2..=3 {
        status, _ := journal_append(
            &journal, 19, recording_journal_test_point(u64(sequence), u64(sequence)))
        testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    }
    status, _ := journal_close(&journal, 19)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    for _ in 0..<5 {
        request, available := journal_peek_request(&journal)
        testing.expect(t, available)
        testing.expect(t, journal_mark_submitted(&journal, request.request_id, 19))
        testing.expect(t, journal_complete(&journal, request.request_id, 19, true))
    }
    testing.expect_value(t, journal.result_count, 5)
    retired, discard := journal_retire_current(&journal)
    testing.expect_value(t, retired, Journal_Admission_Result.Accepted)
    testing.expect(t, journal_mark_submitted(&journal, discard, 19))
    testing.expect(t, journal_complete(&journal, discard, 19, true))

    testing.expect_value(t, journal_begin_with_clear(&journal, 20, clear), .Accepted)
    testing.expect_value(t, journal.result_count, 0)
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
    line := recording_action_line(1, 61, 62, 63, Recording_Line_Payload{
        first_position = {0, 0, 0},
        second_position = {1, 0, 0},
        duration = 1,
        brush = 2,
        color_packed = 0,
    })
    status, _ = journal_append(&journal, 21, line)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    hide_point := recording_action_visibility(.Hide, 2, 62)
    status, _ = journal_append(&journal, 21, hide_point)
    testing.expect_value(t, status, Journal_Admission_Result.Invalid_Action)
    hide_host := hide_point
    hide_host.identities[0] = 61
    status, _ = journal_append(&journal, 21, hide_host)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
}

// Admit both curve identity sets and allow transforms to reference their points.
@(test)
recording_journal_admits_curve_identities_for_ordered_transforms :: proc(
    t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 26)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    cycloid := recording_action_cycloid(1, 101, 102, 103, Recording_Cycloid_Payload{
        first_position = {0, 0, 0},
        second_position = {8, 0, 0},
        rolling_radius = 0.1,
        tracer_distance = 0.08,
        tracer_phase = 0.2,
        parameter_start = 12.566371,
        parameter_finish = 0,
        draw_parameter = 6.2831855,
        duration = 1,
        brush = 2,
        color_packed = 0xffabcdef,
    })
    trochoid := recording_action_trochoid(2, 201, Recording_Trochoid_Payload{
        center = {0.5, 0.5, 0},
        mode = .External,
        fixed_radius = 2,
        rolling_radius = 0.5,
        tracer_distance = 0.3,
        tracer_phase = 0.25,
        rotation = 0.4,
        parameter_start = 0,
        parameter_finish = 12.566371,
        draw_parameter = 6.2831855,
        duration = 1,
        brush = 2,
        color_packed = 0xffabcdef,
    })
    status, _ = journal_append(&journal, 26, cycloid)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    status, _ = journal_append(&journal, 26, trochoid)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    transform := recording_action_transform(3, {103, 201}, {
        host_identity = 101,
        kind = .Translate,
        displacement = {0.1, 0.2, 0},
        duration = 1,
    })
    status, _ = journal_append(&journal, 26, transform)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    missing := recording_action_transform(4, {999}, {
        kind = .Translate,
        displacement = {0.1, 0, 0},
        duration = 1,
    })
    status, _ = journal_append(&journal, 26, missing)
    testing.expect_value(t, status, Journal_Admission_Result.Invalid_Action)
}

// Reserve variable polygon identities and retain ordered circle-region references.
@(test)
recording_journal_admits_polygon_and_circle_region_identity_sets :: proc(
    t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 27)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    polygon_ids: [5]u64 = {302, 303, 304, 305, 306}
    polygon := recording_action_polygon(1, 301, polygon_ids[:],
        Recording_Polygon_Payload{
            vertices = {
                {0, 0, 0}, {2, 0, 0}, {3, 1, 0}, {1.5, 2, 0}, {0, 1, 0},
            },
            duration = 1,
            color_packed = 0xffabcdef,
        })
    reservation := journal_prepare_append(&journal, 27, .Polygon, 6)
    testing.expect_value(t, reservation.status, Journal_Admission_Result.Accepted)
    status = journal_commit_append(&journal, reservation.token, polygon)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)

    region := recording_action_circle_region(2, 401, 402, 403,
        Recording_Circle_Region_Payload{
            first_center = {0, 0, 0},
            second_center = {1.5, 0, 0},
            first_radius = 1,
            second_radius = 1,
            kind = .Lune,
            duration = 1,
            color_packed = 0xff123456,
        })
    status, _ = journal_append(&journal, 27, region)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    hide_region := recording_action_visibility(.Hide, 3, 401)
    status, _ = journal_append(&journal, 27, hide_region)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    transform := recording_action_transform(4, {306, 402}, {
        host_identity = 401,
        kind = .Translate,
        displacement = {0, 0.1, 0},
        duration = 1,
    })
    status, _ = journal_append(&journal, 27, transform)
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

// Preserve exact Collection name and UUID destinations through journal admission.
@(test)
recording_journal_collection_destination_admission :: proc(t: ^testing.T) {
    journal: Journal
    status, _ := journal_begin(&journal, 23)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    _, _ = journal_append(&journal, 23, recording_journal_test_point(1, 72))
    _, _ = journal_close(&journal, 23)
    prefix_kinds: [3]Journal_Request_Kind = {.Begin, .Append, .Close}
    journal_test_drain_expected(t, &journal, prefix_kinds[:])

    name_status, name_id := journal_save_collection_name(
        &journal, 23, "Construction", "New Collection")
    testing.expect_value(t, name_status, Journal_Admission_Result.Accepted)
    name_request, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect_value(t, name_request.kind, Journal_Request_Kind.Save)
    testing.expect_value(t, name_request.destination_kind,
        Journal_Destination_Kind.Collection_Name)
    testing.expect_value(t,
        string(name_request.collection_name[:name_request.collection_name_length]),
        "New Collection")
    testing.expect(t, journal_mark_submitted(
        &journal, name_request.request_id, name_request.take_generation))
    destination: [37]u8
    destination_text := "11111111-1111-4111-8111-111111111111"
    copy(destination[:], transmute([]u8)destination_text)
    destination_result: Journal_Destination_Result = {
        uuid_text = destination,
        uuid_length = u16(len(destination_text)),
    }
    testing.expect(t, journal_complete_destination(
        &journal, name_id, 23, true, &destination_result))
    result, has_result := journal_take_result(&journal)
    testing.expect(t, has_result)
    testing.expect_value(t, result.destination_uuid_length,
        u16(len(destination_text)))

}

// Admit exact-name occurrence lookup in the same bounded journal worker lane.
@(test)
recording_journal_collection_lookup_admission :: proc(t: ^testing.T) {
    journal: Journal
    status, lookup_id := journal_collection_lookup(
        &journal, "Duplicate", 2)
    testing.expect_value(t, status, Journal_Admission_Result.Accepted)
    request, available := journal_peek_request(&journal)
    testing.expect(t, available)
    testing.expect_value(t, request.kind,
        Journal_Request_Kind.Collection_Lookup)
    testing.expect_value(t, request.occurrence, u32(2))
    testing.expect(t, journal_mark_submitted(
        &journal, lookup_id, request.take_generation))
    destination_text := "22222222-2222-4222-8222-222222222222"
    destination: [37]u8
    copy(destination[:], transmute([]u8)destination_text)
    destination_result: Journal_Destination_Result = {
        uuid_text = destination,
        uuid_length = u16(len(destination_text)),
    }
    testing.expect(t, journal_complete_destination(
        &journal, lookup_id, 0, true, &destination_result))
    result, has_result := journal_take_result(&journal)
    testing.expect(t, has_result)
    testing.expect_value(t, result.kind,
        Journal_Request_Kind.Collection_Lookup)
    testing.expect(t, result.succeeded)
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
    }
    testing.expect_value(t, journal.take_generation, 0)
    testing.expect_value(t, journal.result_count, 0)
    testing.expect(t, !journal.save_requested)
}

// Build one action with stable primitive fields for queue admission tests.
recording_journal_test_point :: proc(
    sequence, identity: u64) -> Recording_Action {
    return recording_action_point(sequence, identity, Recording_Point_Payload{
        position = {0.25, 0.5, 0},
        duration = 1,
        brush = 5,
        color_packed = 0,
    })
}
