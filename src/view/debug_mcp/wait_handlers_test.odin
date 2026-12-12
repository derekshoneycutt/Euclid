#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import live_events "../../debug_mcp/live_events"
import scenario "../../evidence/scenario"

import "core:testing"
import "core:time"

// Verify unknown wait event/state names fail immediately.
@(test)
wait_handlers_reject_unknown_names :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    event_text: [64]u8
    unknown_event: []u8 = {
        'n', 'o', 't', '_', 'a', 'n', '_',
        'e', 'v', 'e', 'n', 't',
    }
    copy(event_text[:12], unknown_event)
    event_reply := handle_wait_event(owner, {
        timeout_ms = 100,
        state_text_length = 11,
        state_text = event_text,
    })
    testing.expect_value(t, event_reply.error, protocol.Error_Code.Invalid_Argument)
    testing.expect_value(t, event_reply.detail, protocol.Error_Detail.Unknown_Event)

    state_text: [64]u8
    copy(state_text[:11], []u8{'n', 'o', 't', '_', 'a', '_', 's', 't', 'a', 't', 'e'})
    state_reply := handle_wait_state(owner, {
        timeout_ms = 100,
        state_text_length = 11,
        state_text = state_text,
    })
    testing.expect_value(t, state_reply.error, protocol.Error_Code.Invalid_Argument)
}

// Verify frame-presented waits match the next live frame count.
@(test)
wait_handlers_frame_presented_match :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.published.fixed_step = 10
    owner.live_window.presented_frame_count = 3
    owner.slot_state = .Waiting_Async
    owner.active_wait = {
        kind = .Wait_Event,
        event_kind = .Frame_Presented,
        start_frame_count = 3,
        started = time.tick_now(),
        timeout = time.Second,
        active = true,
    }
    owner.live_window.presented_frame_count = 4
    owner_evaluate_waits(owner)
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
    testing.expect_value(t, owner.reply_slot.status, protocol.Reply_Status.Matched)
}

// Verify event wait timeout and cancellation produce exact terminal statuses.
@(test)
wait_handlers_timeout_and_cancel :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.slot_state = .Waiting_Async
    owner.active_request_id = 3
    owner.active_wait = {
        kind = .Wait_Event,
        event_kind = .Runtime_Ready,
        started = time.tick_now(),
        request_id = 3,
        active = true,
    }
    owner_evaluate_waits(owner)
    testing.expect_value(t, owner.reply_slot.status, protocol.Reply_Status.Timed_Out)

    owner.slot_state = .Waiting_Async
    owner.active_wait = {
        kind = .Wait_State,
        started = time.tick_now(),
        timeout = time.Second,
        request_id = 3,
        active = true,
    }
    owner.cancel_requested = true
    owner_evaluate_waits(owner)
    testing.expect(t, !owner.active_wait.active)
}

// Verify a correlated wait admitted after the window wrapped matches from the
// mutation cursor instead of reporting an evidence gap, and later frames resume.
@(test)
wait_handlers_correlated_wait_after_wrap :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    live_events.window_init(&owner.live_window, 9)
    for index in 0..<live_events.LIVE_EVENT_CAPACITY + 64 {
        live_events.window_accept_event(&owner.live_window, {
            kind = .Constraint_Solve_Completed,
            lane = .Domain,
        })
    }
    owner.last_mutation_cursor = {
        instance_id = 9,
        sequence = owner.live_window.next_sequence,
    }
    event_text: [64]u8
    name := "animation_selected"
    copy(event_text[:], name)
    owner.slot_state = .Pending_Display
    owner.active_request_id = 11
    armed := handle_wait_event(owner, {
        request_id = 11,
        timeout_ms = 1000,
        state_text = event_text,
        state_text_length = u16(len(name)),
        correlation = {
            kind = .Animation,
            id = 3,
            generation = 3,
        },
    })
    testing.expect_value(t, armed.error, protocol.Error_Code.None)
    owner_evaluate_waits(owner)
    testing.expect_value(t, owner.slot_state, Slot_State.Waiting_Async)
    for index in 0..<live_events.LIVE_EVENT_CAPACITY - 1 {
        live_events.window_accept_event(&owner.live_window, {
            kind = .Constraint_Solve_Completed,
            lane = .Domain,
        })
    }
    owner_evaluate_waits(owner)
    live_events.window_accept_event(&owner.live_window, {
        kind = .Animation_Selected,
        lane = .Domain,
        correlation_kind = .Animation,
        correlation = 3,
        generation = 3,
    })
    owner_evaluate_waits(owner)
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
    testing.expect_value(t, owner.reply_slot.status, protocol.Reply_Status.Matched)
    testing.expect_value(t,
        owner.reply_slot.cursor.sequence, owner.live_window.next_sequence)
}

// Verify the public MCP wait vocabulary matches the scenario owner exactly.
@(test)
wait_handlers_vocabulary_matches_scenario :: proc(t: ^testing.T) {
    testing.expect_value(t, len(protocol.WAIT_EVENT_NAMES), len(scenario.EVENT_KINDS))
    for name in protocol.WAIT_EVENT_NAMES {
        _, known := scenario.event_kind_from_name(name)
        testing.expectf(t, known, "unknown wait_event name %s", name)
    }
    for name in protocol.WAIT_STATE_NAMES {
        testing.expectf(t, scenario.is_known_state_name(name), "unknown state %s", name)
    }
}
