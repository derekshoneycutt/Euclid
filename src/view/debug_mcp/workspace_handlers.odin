package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import juliabridge "../../bridge/host"
import uipresentation "../ui/presentation"
import uisplitter "../ui/layout/splitter"
import inspectionview "../inspection"
import uilibrary "../ui/library"
import viewmodel "../ui/model"
import capturemodel "../capture/model"
import presentationmodel "../../bridge/presentation"
import utf8 "core:unicode/utf8"

Pending_Viewport_Mutation :: struct {
    fields: protocol.Viewport_Fields,
    top: bool,
    view_scroll_y: f32,
    vertical_split_x: f32,
    horizontal_split_y: f32,
}

// Validate every requested viewport field without side effects, then queue them
// together for the next pre-geometry frame so a partial request never applies.
handle_set_viewport :: proc(
    state: ^core.Euclid_General_State,
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Set_Viewport,
    }
    reply.error, reply.detail = workspace_validate_viewport(state, owner, request)
    if reply.error != .None {
        return reply
    }
    owner.pending_viewport = {
        fields = request.viewport_fields,
        top = request.viewport == .Top,
        view_scroll_y = request.view_scroll_y,
        vertical_split_x = request.vertical_split_x,
        horizontal_split_y = request.horizontal_split_y,
    }
    return reply
}

// Return the first rejection for a viewport request, or none when all fields admit.
workspace_validate_viewport :: proc(
    state: ^core.Euclid_General_State,
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> (protocol.Error_Code, protocol.Error_Detail) {
    fields := request.viewport_fields
    switch {
    case state == nil:
        return .Unavailable, .State_Not_Ready
    case fields == {}:
        return .Invalid_Argument, .Viewport_Empty
    case owner.pending_viewport.fields != {}:
        return .Busy, .Viewport_Pending
    case .Inspection_View in fields &&
        (request.viewport == .None ||
            !inspectionview.inspection_view_request_admissible(state)):
        return .Unavailable, .Inspection_View_Not_Admissible
    case .View_Scroll in fields &&
        (request.view_scroll_y < 0 ||
            !uipresentation.presentation_scroll_is_available(state)):
        return .Unavailable, .Scroll_Unavailable
    case (fields & {.Vertical_Split, .Horizontal_Split}) != {} &&
        !uisplitter.splitter_positions_are_mutable(
            capturemodel.gif_capture_view(&state.gif_capture_status)):
        return .Busy, .Splitters_Locked
    }
    return .None, .None
}

// Queue bounded canonical presentation source through the Julia owner.
handle_set_view_content :: proc(
    state: ^core.Euclid_General_State,
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Set_View_Content,
    }
    source_length := int(request.text_length)
    source: [protocol.MAX_VIEW_SOURCE_BYTES]u8
    mime, valid := workspace_prepare_view_content(source[:], request)
    if source_length <= 0 || source_length > protocol.MAX_VIEW_SOURCE_BYTES || !valid {
        reply.error = .Invalid_Argument
        reply.detail = .Source_Invalid
        return reply
    }
    if state == nil || state.julia_runtime_service == nil {
        reply.error = .Unavailable
        reply.detail = .State_Not_Ready
        return reply
    }
    owner.text_submission_count += 1
    return workspace_send_view_content(
        state, owner.text_submission_count, source[:source_length], mime)
}

// Validate MIME and copy exact bounded source bytes.
workspace_prepare_view_content :: proc(
    destination: []u8,
    request: protocol.Local_Request) -> (presentationmodel.Presentation_Mime, bool) {
    source_length := min(int(request.text_length), len(destination))
    for index in 0..<source_length {
        destination[index] = request.text[index]
    }
    if !utf8.valid_string(string(destination[:source_length])) {
        return .Text_Plain, false
    }
    if request.mime == .Text_Plain {
        return .Text_Plain, true
    }
    if request.mime == .Text_Latex {
        return .Text_Latex, true
    }
    return .Text_Plain, false
}

// Send one prepared canonical source correlated by its owner-unique submission ID.
workspace_send_view_content :: proc(
    state: ^core.Euclid_General_State,
    identity_id: u64,
    source: []u8,
    mime: presentationmodel.Presentation_Mime) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Set_View_Content,
    }
    service := state.julia_runtime_service
    outcome := juliabridge.send_scenario_view_content(service, {
        origin = {
            kind = .Text,
            id = identity_id,
            generation = identity_id,
        },
        request_id = service.active_request_id,
        runtime_generation = service.runtime_generation,
        animation_generation = service.animation_generation,
        animation = state.julia_interface.current_animation,
        mime = mime,
        source = source,
    })
    if outcome != .Sent {
        reply.error = .Busy
        reply.detail = .Julia_Ingress_Full
        return reply
    }
    reply.correlation = {
        kind = .Text,
        id = identity_id,
        generation = identity_id,
    }
    return reply
}

// Apply one display-owned Library search transition.
handle_search_library :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Search_Library,
    }
    if state == nil {
        reply.error = .Unavailable
        reply.detail = .State_Not_Ready
        return reply
    }
    search := &state.ui_runtime.library.search
    switch request.search_action {
    case .Search:
        if !workspace_apply_search_query(search, request) {
            reply.error = .Invalid_Argument
            reply.detail = .Query_Invalid
            return reply
        }
    case .Apply_Suggestion:
        if search.suggestion_length == 0 {
            reply.error = .Not_Found
            reply.detail = .No_Suggestion
            return reply
        }
        uilibrary.library_search_apply_suggestion(search)
    case .Clear:
        uilibrary.library_search_clear_query(search)
    }
    identity_id := search.generation
    reply.correlation = {
        kind = .Scenario_Action,
        id = identity_id,
        generation = identity_id,
    }
    return reply
}

// Validate and apply one fixed Library search query.
workspace_apply_search_query :: proc(
    search: ^viewmodel.Library_Search_State,
    request: protocol.Local_Request) -> bool {
    query_length := int(request.query_length)
    if query_length <= 0 ||
        query_length > protocol.MAX_QUERY_BYTES ||
        query_length > len(search.query) {
        return false
    }
    query: [protocol.MAX_QUERY_BYTES]u8
    for index in 0..<query_length {
        query[index] = request.query[index]
    }
    query_text := string(query[:query_length])
    if !utf8.valid_string(query_text) {
        return false
    }
    copy(search.query[:query_length], query[:query_length])
    search.query_length = query_length
    viewmodel.library_search_query_changed(search, 0, true)
    search.input.cursor_byte = query_length
    search.input.anchor_byte = query_length
    search.submit_requested = true
    return true
}

// Apply one accepted pending viewport mutation immediately before UI geometry.
// Omitted splitter axes keep their current layout value.
apply_pending_viewport :: proc(
    state: ^core.Euclid_General_State,
    owner: ^Session_Owner) {
    mutation := owner.pending_viewport
    owner.pending_viewport = {}
    if state == nil || mutation.fields == {} {
        return
    }
    if .Inspection_View in mutation.fields {
        _ = inspectionview.inspection_view_request(state, mutation.top)
    }
    if .View_Scroll in mutation.fields {
        _ = uipresentation.set_presentation_scroll_position(
            state, mutation.view_scroll_y)
    }
    if (mutation.fields & {.Vertical_Split, .Horizontal_Split}) == {} {
        return
    }
    layout := &state.ui_runtime.layout
    vertical := layout.vertical_split_x
    horizontal := layout.horizontal_split_y
    if .Vertical_Split in mutation.fields {
        vertical = mutation.vertical_split_x
    }
    if .Horizontal_Split in mutation.fields {
        horizontal = mutation.horizontal_split_y
    }
    _ = uisplitter.set_splitter_positions(
        layout, &state.ui_runtime.input.press_owner, vertical, horizontal,
        capturemodel.gif_capture_view(&state.gif_capture_status))
}
