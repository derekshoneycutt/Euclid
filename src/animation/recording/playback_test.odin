#+test
package recording

import "core:testing"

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
