#+test
package debugmcpliveevents

import trace "../../evidence/trace"

import "core:testing"

// Verify live-only windows keep scalar frame evidence and filter presentation noise.
@(test)
live_events_filter_frame_noise :: proc(t: ^testing.T) {
    window: Window
    window_init(&window, 42)
    window_accept_event(&window, {
        kind = .Frame_Presented,
        lane = .Presentation,
        tick = 123,
    })
    window_accept_event(&window, {
        kind = .Shape_Cache_Prepared,
        lane = .Presentation,
    })
    window_accept_event(&window, {
        kind = .Dynview_Compiled,
        lane = .Presentation,
    })
    window_accept_event(&window, {
        kind = .Runtime_Ready,
        lane = .Lifecycle,
    })

    testing.expect_value(t, window.count, 1)
    testing.expect_value(t, window.presented_frame_count, u64(1))
    testing.expect_value(t, window.last_fixed_step, u64(123))
}

// Verify paging returns rollover gaps and foreign-instance rejection.
@(test)
live_events_paging_rollover_and_cursor :: proc(t: ^testing.T) {
    window: Window
    window_init(&window, 7)
    for index in 0..<LIVE_EVENT_CAPACITY + 32 {
        window_accept_event(&window, {
            kind = .Runtime_Ready,
            lane = .Lifecycle,
        })
    }
    testing.expect_value(t, window.count, LIVE_EVENT_CAPACITY)
    destination: [128]trace.Event
    page := window_read_page(&window, {
        instance_id = 7,
        sequence = 1,
    }, ALL_LANES, nil, destination[:])
    testing.expect(t, !page.stale_instance_cursor)
    testing.expect(t, page.missed_live_events > 0)
    testing.expect_value(t, page.count, 128)
    testing.expect_value(t, page.next_cursor.sequence, destination[127].sequence + 1)
    following := window_read_page(
        &window, page.next_cursor, ALL_LANES, nil, destination[:])
    testing.expect_value(t, following.missed_live_events, u64(0))
    testing.expect_value(t, destination[0].sequence, page.next_cursor.sequence)

    stale := window_read_page(&window, {
        instance_id = 99,
        sequence = 1,
    }, ALL_LANES, nil, destination[:])
    testing.expect(t, stale.stale_instance_cursor)
}

// Verify lane and kind filters and producer-drop accounting.
@(test)
live_events_filters_and_producer_drops :: proc(t: ^testing.T) {
    window: Window
    window_init(&window, 3)
    window_accept_event(&window, {
        kind = .Runtime_Ready,
        lane = .Lifecycle,
    })
    window_accept_event(&window, {
        kind = .Animation_Selected,
        lane = .Domain,
    })
    window_add_producer_drops(&window, 4)
    destination: [8]trace.Event
    page := window_read_page(&window, {
        instance_id = 3,
        sequence = 0,
    }, {.Lifecycle}, []trace.Kind{.Runtime_Ready}, destination[:])
    testing.expect_value(t, page.count, 1)
    testing.expect_value(t, page.producer_drops, u64(4))
}

// Verify in-place correlated finds survive eviction and report the scanned cursor.
@(test)
live_events_find_first_correlated :: proc(t: ^testing.T) {
    window: Window
    window_init(&window, 5)
    for index in 0..<LIVE_EVENT_CAPACITY + 10 {
        window_accept_event(&window, {
            kind = .Constraint_Solve_Completed,
            lane = .Domain,
        })
    }
    window_accept_event(&window, {
        kind = .Animation_Selected,
        lane = .Domain,
        correlation_kind = .Animation,
        correlation = 4,
        generation = 4,
    })
    match: Event_Match = {
        kind = .Animation_Selected,
        correlation_kind = .Animation,
        correlation = 4,
        generation = 4,
    }
    found := window_find_first(&window, {
        instance_id = 5,
        sequence = 1,
    }, match)
    testing.expect(t, found.found)
    testing.expect(t, found.missed_live_events > 0)
    testing.expect_value(t, found.event_sequence, window.next_sequence - 1)

    match.generation = 5
    missing := window_find_first(&window, {
        instance_id = 5,
        sequence = window.oldest_sequence,
    }, match)
    testing.expect(t, !missing.found)
    testing.expect_value(t, missing.missed_live_events, u64(0))
    testing.expect_value(t, missing.scanned_through, window.next_sequence)
}
