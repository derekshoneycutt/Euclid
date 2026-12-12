package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import live_events "../../debug_mcp/live_events"
import scenario "../../evidence/scenario"
import "core:sync"
import "core:time"
import viewevidence "../evidence"

// Validate and admit one wait request at the display frame boundary.
handle_wait_request :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = request.kind,
    }
    if request.timeout_ms < 1 || request.timeout_ms > 60000 {
        reply.error = .Invalid_Argument
        reply.detail = .Timeout_Out_Of_Range
        return reply
    }
    if owner.slot_state != .Pending_Display {
        reply.error = .Busy
        reply.detail = .Request_In_Flight
        return reply
    }
    if request.kind == .Wait_State {
        return handle_wait_state(owner, request)
    }
    if request.kind == .Wait_Event {
        return handle_wait_event(owner, request)
    }
    reply.error = .Invalid_Argument
    return reply
}

// Arm or immediately complete one state wait.
handle_wait_state :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Wait_State,
    }
    state_length := int(request.state_text_length)
    if state_length <= 0 || state_length > 64 {
        reply.error = .Invalid_Argument
        return reply
    }
    state_bytes: [64]u8
    for index in 0..<state_length {
        state_bytes[index] = request.state_text[index]
    }
    state_name := string(state_bytes[:state_length])
    if !scenario.is_known_state_name(state_name) {
        reply.error = .Invalid_Argument
        reply.detail = .Unknown_State
        return reply
    }
    if owner.state != nil {
        display := viewevidence.observe_display_state(owner.state)
        if scenario.state_matches(state_name, display) {
            reply.status = .Matched
            reply.fixed_step = display.fixed_step
            return reply
        }
    }
    owner.active_wait = {
        kind = .Wait_State,
        state_name_length = state_length,
        started = time.tick_now(),
        timeout = time.Duration(request.timeout_ms) * time.Millisecond,
        connection_id = owner.connection_id,
        request_id = request.request_id,
        active = true,
    }
    copy(owner.active_wait.state_name[:state_length], transmute([]u8)state_name)
    owner.slot_state = .Waiting_Async
    return {}
}

// Arm or immediately reject one event wait.
handle_wait_event :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Wait_Event,
    }
    event_length := int(request.state_text_length)
    if event_length <= 0 || event_length > 64 {
        reply.error = .Invalid_Argument
        return reply
    }
    event_bytes: [64]u8
    for index in 0..<event_length {
        event_bytes[index] = request.state_text[index]
    }
    event_name := string(event_bytes[:event_length])
    kind, known := scenario.event_kind_from_name(event_name)
    if !known {
        reply.error = .Invalid_Argument
        reply.detail = .Unknown_Event
        return reply
    }
    after_cursor, report_gap := wait_start_cursor(owner, request)
    owner.active_wait = {
        kind = .Wait_Event,
        event_kind = kind,
        event_name_length = event_length,
        correlation = request.correlation,
        after_cursor = after_cursor,
        report_gap = report_gap,
        started = time.tick_now(),
        timeout = time.Duration(request.timeout_ms) * time.Millisecond,
        connection_id = owner.connection_id,
        request_id = request.request_id,
        start_frame_count = owner.live_window.presented_frame_count,
        active = true,
    }
    copy(owner.active_wait.event_name[:event_length], transmute([]u8)event_name)
    owner.slot_state = .Waiting_Async
    return {}
}

// Resolve where an event wait begins scanning and whether an evicted start is a gap.
// Explicit cursors are exact. A correlated wait without one starts at the cursor
// captured before the most recent admitted mutation, so its events are not missed;
// with no such mutation it scans every retained event and tolerates prior eviction.
// An uncorrelated wait observes only events produced after it is armed.
wait_start_cursor :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> (protocol.Cursor, bool) {
    if request.after_cursor != {} {
        return request.after_cursor, true
    }
    current: protocol.Cursor = {
        instance_id = owner.live_window.instance_id,
        sequence = owner.live_window.next_sequence,
    }
    if request.correlation == {} {
        return current, true
    }
    if owner.last_mutation_cursor.sequence != 0 &&
        owner.last_mutation_cursor.instance_id == current.instance_id {
        return owner.last_mutation_cursor, true
    }
    current.sequence = max(1, owner.live_window.oldest_sequence)
    return current, false
}

// Evaluate all armed waits once at each display frame boundary.
owner_evaluate_waits :: proc(owner: ^Session_Owner) {
    if owner == nil || !owner.active_wait.active {
        return
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if owner.cancel_requested || owner.slot_state != .Waiting_Async ||
        owner.active_request_id != owner.active_wait.request_id ||
        owner.connection_id != owner.active_wait.connection_id {
        owner.active_wait = {}
        return
    }
    if owner.active_wait.kind == .Wait_State {
        owner_evaluate_state_wait(owner)
    } else {
        owner_evaluate_event_wait(owner)
    }
    if owner.active_wait.active &&
        time.tick_since(owner.active_wait.started) >= owner.active_wait.timeout {
        owner_complete_wait(owner, .Timed_Out, {})
    }
}

// Evaluate one armed state predicate against the latest display snapshot.
owner_evaluate_state_wait :: proc(owner: ^Session_Owner) {
    if owner.state == nil {
        return
    }
    state_name := string(
        owner.active_wait.state_name[:owner.active_wait.state_name_length])
    display := viewevidence.observe_display_state(owner.state)
    if scenario.state_matches(state_name, display) {
        reply: protocol.Local_Reply = {
            tool = .Wait_State,
            status = .Matched,
            fixed_step = display.fixed_step,
        }
        owner_complete_wait(owner, .None, reply)
    }
}

// Scan live events for one armed event wait and correlation.
owner_evaluate_event_wait :: proc(owner: ^Session_Owner) {
    kind := owner.active_wait.event_kind
    if kind == .Frame_Presented {
        if owner.live_window.presented_frame_count > owner.active_wait.start_frame_count {
            owner_complete_wait(owner, .None, {
                tool = .Wait_Event,
                status = .Matched,
                cursor = {
                    instance_id = owner.live_window.instance_id,
                    sequence = owner.live_window.next_sequence,
                },
            })
        }
        return
    }
    wait := &owner.active_wait
    found := live_events.window_find_first(&owner.live_window, {
        instance_id = wait.after_cursor.instance_id,
        sequence = wait.after_cursor.sequence,
    }, {
        kind = kind,
        correlation_kind = wait.correlation.kind,
        correlation = wait.correlation.id,
        generation = wait.correlation.generation,
    })
    if found.stale_instance_cursor {
        owner_complete_wait(owner, .None, {
            tool = .Wait_Event,
            error = .Stale_Instance_Cursor,
            detail = .Stale_Cursor,
        })
        return
    }
    if found.found {
        owner_complete_event_match(owner, found.event_sequence)
        return
    }
    if found.missed_live_events > 0 && wait.report_gap {
        owner_complete_wait(owner, .Evidence_Gap, protocol.Local_Reply{})
        return
    }
    wait.after_cursor.instance_id = owner.live_window.instance_id
    wait.after_cursor.sequence = found.scanned_through
    wait.report_gap = true
}

// Complete an event wait whose returned cursor resumes after the matched event.
owner_complete_event_match :: proc(owner: ^Session_Owner, sequence: u64) {
    reply: protocol.Local_Reply = {
        tool = .Wait_Event,
        status = .Matched,
        cursor = {
            instance_id = owner.live_window.instance_id,
            sequence = sequence + 1,
        },
    }
    inspect_u64_append(&reply, "matched_sequence=", sequence)
    owner_complete_wait(owner, .None, reply)
}

// Complete an armed wait with one exact reply/status and release its slot.
owner_complete_wait :: proc(
    owner: ^Session_Owner,
    status: protocol.Reply_Status,
    reply: protocol.Local_Reply) {
    completed := reply
    if completed.tool != .Wait_Event &&
        completed.tool != .Wait_State {
        completed.tool = owner.active_wait.kind
    }
    if status != .None {
        completed.status = status
    }
    owner.active_wait = {}
    owner.slot_state = .Reply_Ready
    owner_stamp_reply(owner, &completed)
    owner.reply_slot = completed
    owner.reply_slot.request_id = owner.active_request_id
    owner.cancel_requested = false
    sync.cond_broadcast(&owner.changed)
}
