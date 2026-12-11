#+test
package recording

import "core:testing"
import uuid "core:encoding/uuid"

// Keep loaded recordings immutable and advance their native cursor in order.
@(test)
recording_playback_loads_validated_actions_and_completes_in_order :: proc(
    t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    clear_hosts: [2]u64 = {801, 802}
    status := playback_request_load(playback, {
        request_id = 10,
        session_generation = 11,
        runtime_generation = 12,
        animation_generation = 13,
    }, "Native take", clear_hosts[:])
    testing.expect_value(t, status, Playback_Admission_Result.Accepted)
    request, request_available := playback_pending_load(playback)
    testing.expect(t, request_available)
    testing.expect_value(t, request.request_id, u64(10))
    testing.expect_value(t, request.clear_host_count, u16(2))
    testing.expect_value(t, request.clear_host_ids[1], u64(802))
    testing.expect_value(t,
        string(request.name[:request.name_length]), "Native take")
    testing.expect(t, playback_mark_loading(playback, 10))
    actions := recording_playback_test_actions()
    testing.expect(t, playback_complete_load(playback, 10, actions[:], true))
    snapshot := playback_status(playback)
    testing.expect_value(t, snapshot.status, Playback_Status.Ready)
    testing.expect_value(t, snapshot.action_count, u32(2))
    testing.expect(t, playback_activate(playback, 10))

    action, action_available := playback_take_action(playback)
    testing.expect(t, action_available)
    testing.expect_value(t, action.kind, Action_Kind.Clear)
    testing.expect(t, playback_complete_action(playback))
    point_action, point_available := playback_take_action(playback)
    testing.expect(t, point_available)
    testing.expect_value(t, point_action.kind, Action_Kind.Point)
    testing.expect_value(t, point_action.identities[0], u64(91))
    testing.expect(t, playback_complete_action(playback))
    _, final_available := playback_take_action(playback)
    testing.expect(t, !final_available)
    testing.expect_value(t,
        playback_status(playback).status, Playback_Status.Completed)
}

// Reject invalid saved rows and discard a read that was cancelled while loading.
@(test)
recording_playback_rejects_corruption_and_cancels_stale_loads :: proc(
    t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    testing.expect_value(t, playback_request_load(playback, {
        request_id = 20,
        session_generation = 21,
        runtime_generation = 22,
        animation_generation = 23,
    }, "Bad", nil), Playback_Admission_Result.Accepted)
    testing.expect(t, playback_mark_loading(playback, 20))
    invalid := recording_playback_test_actions()
    invalid[1].sequence = 3
    testing.expect(t, playback_complete_load(playback, 20, invalid[:], true))
    testing.expect_value(t,
        playback_status(playback).status, Playback_Status.Failed)
    testing.expect_value(t,
        playback_status(playback).failure, Playback_Failure.Invalid_Actions)

    testing.expect_value(t, playback_request_load(playback, {
        request_id = 24,
        session_generation = 25,
        runtime_generation = 26,
        animation_generation = 27,
    }, "Cancelled", nil), Playback_Admission_Result.Accepted)
    testing.expect(t, playback_mark_loading(playback, 24))
    testing.expect(t, playback_cancel(playback, 24))
    actions := recording_playback_test_actions()
    testing.expect(t, playback_complete_load(playback, 24, actions[:], true))
    testing.expect_value(t,
        playback_status(playback).status, Playback_Status.Cancelled)

    testing.expect_value(t, playback_request_load(playback, {
        request_id = 28,
        session_generation = 29,
        runtime_generation = 30,
        animation_generation = 31,
    }, "Missing", nil), Playback_Admission_Result.Accepted)
    testing.expect(t, playback_mark_loading(playback, 28))
    testing.expect(t, playback_complete_load(playback, 28, nil, false))
    testing.expect_value(t,
        playback_status(playback).status, Playback_Status.Failed)
    testing.expect_value(t,
        playback_status(playback).failure, Playback_Failure.Load_Failed)
}

// Request direct completion and restart one loaded take at its first action.
@(test)
recording_playback_completion_request_and_restart :: proc(t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    recording_id, recording_error := uuid.read(
        "33333333-3333-4333-8333-333333333333")
    selection_id, selection_error := uuid.read(
        "44444444-4444-4444-8444-444444444444")
    testing.expect(t, recording_error == nil && selection_error == nil)
    testing.expect_value(t, playback_request_recording_load(playback, {
        request_id = 50,
        session_generation = 51,
        runtime_generation = 52,
        animation_generation = 53,
    }, recording_id, selection_id, nil), Playback_Admission_Result.Accepted)
    testing.expect(t, playback_mark_loading(playback, 50))
    actions := recording_playback_test_actions()
    testing.expect(t, playback_complete_load(playback, 50, actions[:], true))
    testing.expect(t, playback_request_completion_locked(playback))
    testing.expect(t, playback^.completion_requested)
    playback_complete_completion_locked(playback)
    testing.expect(t, playback^.completed)
    testing.expect(t, !playback^.completion_requested)
    testing.expect(t, playback_request_recording_restart(playback, selection_id))
    testing.expect(t, playback^.restart_requested)
    playback_reset_run_locked(playback)
    testing.expect(t, !playback^.completed)
    testing.expect_value(t, playback^.cursor, 0)
    testing.expect_value(t, playback^.action_count, len(actions))
}

// Admit UUID-qualified Library loads and retain placement correlation.
@(test)
recording_playback_library_uuid_load_is_selection_qualified :: proc(t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    recording_id, recording_error := uuid.read(
        "11111111-1111-4111-8111-111111111111")
    selection_id, selection_error := uuid.read(
        "22222222-2222-4222-8222-222222222222")
    testing.expect(t, recording_error == nil && selection_error == nil)
    status := playback_request_recording_load(playback, {
        request_id = 40,
        session_generation = 41,
        runtime_generation = 42,
        animation_generation = 43,
    }, recording_id, selection_id, nil)
    testing.expect_value(t, status, Playback_Admission_Result.Accepted)
    request, available := playback_pending_load(playback)
    testing.expect(t, available)
    testing.expect_value(t, request.recording_id, recording_id)
    testing.expect_value(t, request.recording_selection_id, selection_id)
    testing.expect(t, playback_mark_loading(playback, 40))
    actions := recording_playback_test_actions()
    testing.expect(t, playback_complete_load(playback, 40, actions[:], true))
    testing.expect_value(t,
        playback_status(playback).status, Playback_Status.Ready)
}

// A newer Library selection supersedes a pending load without crossing the executor.
@(test)
recording_playback_library_uuid_supersedes_pending_load :: proc(t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    first_recording, first_error := uuid.read(
        "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")
    second_recording, second_error := uuid.read(
        "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")
    first_selection, first_selection_error := uuid.read(
        "cccccccc-cccc-4ccc-8ccc-cccccccccccc")
    second_selection, second_selection_error := uuid.read(
        "dddddddd-dddd-4ddd-8ddd-dddddddddddd")
    testing.expect(t, first_error == nil && second_error == nil &&
        first_selection_error == nil && second_selection_error == nil)
    testing.expect_value(t, playback_request_recording_load(playback, {
        request_id = 70,
        session_generation = 71,
        runtime_generation = 72,
        animation_generation = 73,
    }, first_recording, first_selection, nil),
        Playback_Admission_Result.Accepted)
    testing.expect(t, playback_mark_loading(playback, 70))
    testing.expect(t, playback_cancel(playback, 70))
    testing.expect_value(t, playback_request_recording_load(playback, {
        request_id = 74,
        session_generation = 75,
        runtime_generation = 76,
        animation_generation = 77,
    }, second_recording, second_selection, nil),
        Playback_Admission_Result.Accepted)
    request, available := playback_pending_load(playback)
    testing.expect(t, available)
    testing.expect_value(t, request.request_id, u64(74))
    testing.expect_value(t, request.recording_id, second_recording)
    testing.expect_value(t, request.recording_selection_id, second_selection)
    actions := recording_playback_test_actions()
    testing.expect(t, !playback_complete_load(playback, 70, actions[:], true))
    testing.expect(t, playback_mark_loading(playback, 74))
}

// A staged UUID load remains idle until post-lifecycle admission supplies generations.
@(test)
recording_playback_staged_load_admits_after_lifecycle :: proc(t: ^testing.T) {
    playback := new(Playback, context.allocator)
    defer free(playback, context.allocator)
    recording_id, recording_error := uuid.read("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee")
    selection_id, selection_error := uuid.read("ffffffff-ffff-4fff-8fff-ffffffffffff")
    testing.expect(t, recording_error == nil && selection_error == nil)
    testing.expect(t, playback_stage_recording_load(
        playback, recording_id, selection_id))
    testing.expect_value(t, playback_status(playback).status, Playback_Status.Idle)
    outcome := playback_admit_staged_recording_load(playback, {
        request_id = 80,
        session_generation = 81,
        runtime_generation = 82,
        animation_generation = 83,
    }, selection_id)
    testing.expect_value(t, outcome, Playback_Admission_Result.Accepted)
    snapshot := playback_status(playback)
    testing.expect_value(t, snapshot.status, Playback_Status.Requested)
    request, available := playback_pending_load(playback)
    testing.expect(t, available)
    testing.expect_value(t, request.recording_id, recording_id)
    testing.expect_value(t, request.recording_selection_id, selection_id)
}

// Provide the initial clear and one valid point for playback state tests.
recording_playback_test_actions :: proc() -> [2]Recording_Action {
    return {
        recording_action_clear(1),
        recording_action_point(2, 91, Recording_Point_Payload{
            position = {0.25, 0.5, 0},
            duration = 0.5,
            brush = 2,
            color_packed = 0xffffffff,
        }),
    }
}
