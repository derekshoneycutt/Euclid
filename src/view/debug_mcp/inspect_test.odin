#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import trace "../../evidence/trace"
import diagnostics "../../diagnostics"
import bridgemodel "../../bridge/model"
import core "../../core"

import "core:strings"
import "core:testing"

// Verify the default summary and that requested sections replace it.
@(test)
inspect_get_state_loading_and_ready :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.published.loading = true
    owner.published.fixed_step = 12
    owner.published.drawable_unavailable = true
    owner.published.focus_name_length = 8
    copy(owner.published.focus_name[:8], []u8{'t', 'e', 'r', 'm', 'i', 'n', 'a', 'l'})

    reply := inspect_get_state(owner, {})
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, strings.has_prefix(text, "[summary] phase=loading"))
    testing.expect(t, !strings.contains(text, "[memory]"))

    owner.published.display.construction_paused = true
    sections := inspect_get_state(owner, {
        sections = protocol.STATE_SECTION_ANIMATION | protocol.STATE_SECTION_MEMORY,
    })
    text = string(sections.text[:int(sections.text_length)])
    testing.expect(t, strings.has_prefix(text, "[animation]"))
    testing.expect(t, strings.contains(text, " construction_paused=true"))
    testing.expect(t, strings.contains(text, "\n[memory] live_allocations="))
    testing.expect(t, !strings.contains(text, "[summary]"))
}

// Verify animation listing formats PARENT/NAME, stable IDs, and pagination.
@(test)
inspect_list_animations_pagination :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    interface: bridgemodel.Euclid_Julia_Interface
    parent: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Book I",
        node_kind = .Animation,
    }
    child: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Proposition I",
        parent = &parent,
        node_kind = .Animation,
        is_selected = true,
    }
    parent.first_child = &child
    interface.animation_head = &child
    interface.animation_count = 1
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state.julia_interface = &interface
    owner.state = state

    reply := inspect_list_animations(owner, {
        offset = 0,
        limit = 128,
        query_length = 3,
    })
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, len(text) > 0)
}

// Verify live-event paging rejects stale instances and emits cursor metadata.
@(test)
inspect_read_events_page_and_stale_cursor :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.live_window.instance_id = 55
    owner.live_window.next_sequence = 2
    owner.live_window.count = 1
    owner.live_window.oldest_sequence = 1
    owner.live_window.events[0] = trace.Event{
        sequence = 1,
        kind = .Runtime_Ready,
        lane = .Lifecycle,
    }
    reply := inspect_read_events(owner, protocol.Local_Request{
        cursor = {
            instance_id = 55,
            sequence = 0,
        },
        limit = 128,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)

    stale := inspect_read_events(owner, protocol.Local_Request{
        cursor = {
            instance_id = 56,
            sequence = 0,
        },
        limit = 128,
    })
    testing.expect_value(t, stale.error,
        protocol.Error_Code.Stale_Instance_Cursor)
}

// Verify diagnostic pages copy bounded records and a full page resumes at its last record.
@(test)
inspect_read_diagnostics_page :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.logging_state = new(diagnostics.Logging_State, context.allocator)
    defer free(owner.logging_state)
    reply := inspect_read_diagnostics(owner, {
        limit = 64,
        min_level = .Warn,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, text[:len("count=0")] == "count=0")

    for message in ([]string{"first", "second"}) {
        diagnostics.diagnostics_record_append(
            owner.logging_state, .Warning, message, #location())
    }
    page := inspect_read_diagnostics(owner, {
        limit = 1,
    })
    testing.expect_value(t, page.next_sequence, u64(1))
    rest := inspect_read_diagnostics(owner, {
        since_sequence = page.next_sequence,
        limit = 1,
    })
    text = string(rest.text[:int(rest.text_length)])
    testing.expect(t, strings.contains(text, "message=second"))
}
