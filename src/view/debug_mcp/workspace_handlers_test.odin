#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"

import "core:testing"

// Verify pending splitters are rejected while GIF capture is active.
@(test)
workspace_set_viewport_rejects_splitters_during_gif :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state.gif_capture_status.save_gif_requested = true
    reply := handle_set_viewport(state, owner, {
        viewport_fields = {.Vertical_Split, .Horizontal_Split},
        vertical_split_x = 500,
        horizontal_split_y = 300,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.Busy)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Splitters_Locked)
    testing.expect(t, owner.pending_viewport.fields == {})
}

// Verify one rejected field queues nothing and a combined request keeps zero values.
@(test)
workspace_set_viewport_is_transactional :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    empty := handle_set_viewport(state, owner, {})
    testing.expect_value(t, empty.detail, protocol.Error_Detail.Viewport_Empty)
    rejected := handle_set_viewport(state, owner, {
        viewport_fields = {.View_Scroll, .Vertical_Split},
        view_scroll_y = 24,
        vertical_split_x = 400,
    })
    testing.expect_value(t, rejected.detail, protocol.Error_Detail.Scroll_Unavailable)
    testing.expect(t, owner.pending_viewport.fields == {})
    accepted := handle_set_viewport(state, owner, {
        viewport_fields = {.Vertical_Split, .Horizontal_Split},
        vertical_split_x = 0,
        horizontal_split_y = 320,
    })
    testing.expect_value(t, accepted.error, protocol.Error_Code.None)
    testing.expect(t,
        owner.pending_viewport.fields == {.Vertical_Split, .Horizontal_Split})
    testing.expect_value(t, owner.pending_viewport.vertical_split_x, f32(0))
    testing.expect_value(t, owner.pending_viewport.horizontal_split_y, f32(320))
    pending := handle_set_viewport(state, owner, {
        viewport_fields = {.Vertical_Split},
    })
    testing.expect_value(t, pending.detail, protocol.Error_Detail.Viewport_Pending)
}

// Verify valid source needs a live runtime and oversized source is rejected first.
@(test)
workspace_set_view_content_rejects_invalid :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    reply := handle_set_view_content(state, owner, {
        mime = .Text_Plain,
        text_length = 1,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.Unavailable)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.State_Not_Ready)
    oversized := handle_set_view_content(state, owner, {
        mime = .Text_Latex,
        text_length = u16(protocol.MAX_VIEW_SOURCE_BYTES + 1),
    })
    testing.expect_value(t, oversized.error, protocol.Error_Code.Invalid_Argument)
    testing.expect_value(t, oversized.detail, protocol.Error_Detail.Source_Invalid)
    testing.expect_value(t, owner.text_submission_count, u64(0))
}

// Verify Library search search, suggestion, and clear transitions.
@(test)
workspace_search_library_transitions :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    search := &state.ui_runtime.library.search
    reply := handle_search_library(state, {
        search_action = .Clear,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, search.query_length, 0)

    query: [protocol.MAX_QUERY_BYTES]u8
    copy(query[:4], []u8{'b', 'o', 'o', 'k'})
    reply = handle_search_library(state, {
        search_action = .Search,
        query = query,
        query_length = 4,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, search.query_length, 4)
}
