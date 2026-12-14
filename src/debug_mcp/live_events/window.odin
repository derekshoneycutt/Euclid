package debugmcpliveevents

import trace "../../evidence/trace"

LIVE_EVENT_CAPACITY :: 2048

Lane_Set :: bit_set[trace.Lane; u8]

ALL_LANES :: Lane_Set{
    .Lifecycle,
    .Domain,
    .Transport,
    .Presentation,
    .Scenario,
    .Diagnostic,
}

Cursor :: struct {
    instance_id: u64,
    sequence: u64,
}

Window :: struct {
    events: [LIVE_EVENT_CAPACITY]trace.Event,
    count: int,
    write_index: int,
    oldest_sequence: u64,
    next_sequence: u64,
    instance_id: u64,
    producer_drops: u64,
    presented_frame_count: u64,
    last_fixed_step: u64,
}

Read_Page :: struct {
    count: int,
    next_cursor: Cursor,
    missed_live_events: u64,
    stale_instance_cursor: bool,
    producer_drops: u64,
    presented_frame_count: u64,
}

// Exact event identity a wait is looking for; zero correlation fields match any value.
Event_Match :: struct {
    kind: trace.Kind,
    correlation_kind: trace.Correlation_Kind,
    correlation: u64,
    generation: u64,
}

Find_Result :: struct {
    found: bool,
    stale_instance_cursor: bool,
    event_sequence: u64,
    scanned_through: u64,
    missed_live_events: u64,
}

// Initialize one live-event instance with an owner-provided stable ID.
window_init :: proc(window: ^Window, instance_id: u64) {
    if window == nil {
        return
    }
    window^ = {
        instance_id = instance_id,
        next_sequence = 1,
    }
}

// Return whether a kind is retained as a window event rather than folded into scalars.
kind_is_retained :: proc(kind: trace.Kind) -> bool {
    #partial switch kind {
    case .Frame_Presented, .Shape_Cache_Prepared, .Dynview_Compiled:
        return false
    }
    return true
}

// Add one event while filtering repeated presentation noise into window scalars.
window_accept_event :: proc(window: ^Window, event: trace.Event) {
    if window == nil {
        return
    }
    if event.kind == .Frame_Presented {
        window.presented_frame_count += 1
        window.last_fixed_step = event.tick
    }
    if !kind_is_retained(event.kind) {
        return
    }
    accepted := event
    accepted.sequence = window.next_sequence
    window.next_sequence += 1
    if window.count < LIVE_EVENT_CAPACITY {
        window.events[window.write_index] = accepted
        window.write_index = (window.write_index + 1) % LIVE_EVENT_CAPACITY
        window.count += 1
        if window.count == 1 {
            window.oldest_sequence = accepted.sequence
        }
        return
    }
    window.events[window.write_index] = accepted
    window.oldest_sequence =
        window.events[(window.write_index + 1) % LIVE_EVENT_CAPACITY].sequence
    window.write_index = (window.write_index + 1) % LIVE_EVENT_CAPACITY
}

// Account producer ring drops in the separate live-window loss counter.
window_add_producer_drops :: proc(window: ^Window, count: u64) {
    if window != nil {
        window.producer_drops += count
    }
}

// Read a bounded live-event page and reject cursors from another instance.
// A truncated page resumes at the first matching event it could not return.
window_read_page :: proc(
    window: ^Window,
    cursor: Cursor,
    lanes: Lane_Set,
    kinds: []trace.Kind,
    destination: []trace.Event) -> Read_Page {
    page: Read_Page
    if window == nil {
        return page
    }
    page.next_cursor = {
        instance_id = window.instance_id,
        sequence = window.next_sequence,
    }
    page.producer_drops = window.producer_drops
    page.presented_frame_count = window.presented_frame_count
    if window_cursor_stale(window, cursor) {
        page.stale_instance_cursor = true
        return page
    }
    resume := window_read_resume(window, cursor, &page)
    page.count, page.next_cursor.sequence = window_copy_page(
        window, resume, lanes, kinds, destination)
    return page
}

// Return whether a cursor belongs to a foreign live-window instance.
window_cursor_stale :: proc(window: ^Window, cursor: Cursor) -> bool {
    return cursor.instance_id != 0 &&
        cursor.instance_id != window.instance_id
}

// Resolve the first retained sequence and missed-event gap for a cursor.
window_read_resume :: proc(
    window: ^Window, cursor: Cursor, page: ^Read_Page) -> u64 {
    oldest := window.oldest_sequence
    if window.count > 0 && cursor.sequence < oldest {
        page.missed_live_events = oldest - cursor.sequence
    }
    if cursor.sequence < oldest {
        return oldest
    }
    return cursor.sequence
}

// Return the ring index of the oldest retained event.
window_oldest_index :: proc(window: ^Window) -> int {
    if window.count == LIVE_EVENT_CAPACITY {
        return window.write_index
    }
    return 0
}

// Copy filtered events beginning at one resolved live sequence, returning the
// copied count and the sequence from which a following page must resume.
window_copy_page :: proc(
    window: ^Window,
    resume: u64,
    lanes: Lane_Set,
    kinds: []trace.Kind,
    destination: []trace.Event) -> (int, u64) {
    oldest_index := window_oldest_index(window)
    copied := 0
    for offset in 0..<window.count {
        index := (oldest_index + offset) % LIVE_EVENT_CAPACITY
        event := window.events[index]
        if event.sequence < resume ||
            !(event.lane in lanes) ||
            !live_kind_matches(kinds, event.kind) {
            continue
        }
        if copied >= len(destination) {
            return copied, event.sequence
        }
        destination[copied] = event
        copied += 1
    }
    return copied, window.next_sequence
}

// Scan retained events in place for the first match at or after one cursor.
// scanned_through is where a later scan resumes so no event is examined twice.
window_find_first :: proc(
    window: ^Window, cursor: Cursor, match: Event_Match) -> Find_Result {
    result: Find_Result
    if window == nil {
        return result
    }
    result.scanned_through = window.next_sequence
    if window_cursor_stale(window, cursor) {
        result.stale_instance_cursor = true
        return result
    }
    page: Read_Page
    resume := window_read_resume(window, cursor, &page)
    result.missed_live_events = page.missed_live_events
    oldest_index := window_oldest_index(window)
    for offset in 0..<window.count {
        event := window.events[(oldest_index + offset) % LIVE_EVENT_CAPACITY]
        if event.sequence >= resume && live_event_matches(match, event) {
            result.found = true
            result.event_sequence = event.sequence
            return result
        }
    }
    return result
}

// Return whether one retained event satisfies a wait identity.
live_event_matches :: proc(match: Event_Match, event: trace.Event) -> bool {
    if event.kind != match.kind {
        return false
    }
    if match.correlation_kind != .None &&
        event.correlation_kind != match.correlation_kind {
        return false
    }
    if match.correlation != 0 && event.correlation != match.correlation {
        return false
    }
    return match.generation == 0 || event.generation == match.generation
}

// Return whether one kind filter accepts an event.
live_kind_matches :: proc(kinds: []trace.Kind, kind: trace.Kind) -> bool {
    if len(kinds) == 0 {
        return true
    }
    for candidate in kinds {
        if candidate == kind {
            return true
        }
    }
    return false
}
