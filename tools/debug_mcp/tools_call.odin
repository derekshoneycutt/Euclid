package main

import protocol "../../src/debug_mcp/protocol"
import trace "../../src/evidence/trace"
import live_events "../../src/debug_mcp/live_events"
import "core:math"

Tool_Build_Status :: enum u8 {
    Built,
    Unknown_Tool,
    Invalid_Params,
}

// Outcome of translating one tools/call into a fixed wire request.
// message is static text naming the offending argument and its valid values.
Tool_Build_Result :: struct {
    status: Tool_Build_Status,
    message: string,
    name: [128]u8,
    name_length: int,
}

Member_State :: enum u8 {
    Absent,
    Valid,
    Invalid,
}

QUERY_MESSAGE :: "query must be a string of at most 256 UTF-8 bytes"
CURSOR_MESSAGE :: "must be an object {instance_id, sequence} of non-negative integers"
TIMEOUT_MESSAGE :: "timeout_ms must be an integer in [1, 60000]"

// Extract the tool name and build its fixed binary request.
build_tool_request :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> Tool_Build_Result {
    result: Tool_Build_Result
    request^ = {}
    length, valid := jsonrpc_extract_string(input, "name", result.name[:])
    if !valid || length == 0 {
        result.status = .Invalid_Params
        result.message = "params.name must be a tool name string"
        return result
    }
    result.name_length = length
    arguments := jsonrpc_object(input, "arguments")
    if arguments == nil && jsonrpc_present(input, "arguments") {
        result.status = .Invalid_Params
        result.message = "params.arguments must be an object"
        return result
    }
    message, known := dispatch_tool_name(arguments, string(result.name[:length]), request)
    if !known {
        result.status = .Unknown_Tool
    } else if len(message) > 0 {
        result.status = .Invalid_Params
        result.message = message
    }
    return result
}

// Dispatch one tool name to its fixed request builder; false for an unknown tool.
dispatch_tool_name :: proc(
    input: []u8,
    tool_name: string,
    request: ^protocol.Local_Request) -> (string, bool) {
    switch tool_name {
    case "get_state":
        return build_get_state(input, request), true
    case "list_animations":
        return build_list_animations(input, request), true
    case "read_events":
        return build_read_events(input, request), true
    case "read_diagnostics":
        return build_read_diagnostics(input, request), true
    case "wait_event":
        return build_wait_event(input, request), true
    case "wait_state":
        return build_wait_state(input, request), true
    case "select_animation":
        return build_select_animation(input, request), true
    case "control_playback":
        return build_control_playback(input, request), true
    case "set_viewport":
        return build_set_viewport(input, request), true
    case "set_view_content":
        return build_set_view_content(input, request), true
    case "search_library":
        return build_search_library(input, request), true
    case "capture_screenshot":
        return build_capture_screenshot(input, request), true
    case:
        return "", false
    }
}

// Resolve one optional string member against fixed spellings by index.
build_choice :: proc(input: []u8, key: string, choices: []string) -> (int, Member_State) {
    if !jsonrpc_present(input, key) {
        return -1, .Absent
    }
    value: [64]u8
    length, valid := jsonrpc_extract_string(input, key, value[:])
    if !valid {
        return -1, .Invalid
    }
    for choice, index in choices {
        if choice == string(value[:length]) {
            return index, .Valid
        }
    }
    return -1, .Invalid
}

// Parse one optional unsigned integer member within an inclusive range.
build_u32 :: proc(
    input: []u8, key: string, minimum, maximum: u32) -> (u32, Member_State) {
    if !jsonrpc_present(input, key) {
        return 0, .Absent
    }
    value, valid := jsonrpc_extract_u32(input, key)
    if !valid || value < minimum || value > maximum {
        return 0, .Invalid
    }
    return value, .Valid
}

// Parse one optional non-negative 64-bit integer member.
build_u64 :: proc(input: []u8, key: string) -> (u64, Member_State) {
    if !jsonrpc_present(input, key) {
        return 0, .Absent
    }
    value, valid := jsonrpc_extract_u64(input, key)
    if !valid {
        return 0, .Invalid
    }
    return value, .Valid
}

// Parse one optional finite, non-negative number member.
build_f32 :: proc(input: []u8, key: string) -> (f32, Member_State) {
    if !jsonrpc_present(input, key) {
        return 0, .Absent
    }
    value, valid := jsonrpc_extract_f32(input, key)
    if !valid || math.is_nan(value) || math.is_inf(value) || value < 0 {
        return 0, .Invalid
    }
    return value, .Valid
}

// Parse one optional live-event cursor object.
build_cursor :: proc(input: []u8, key: string) -> (protocol.Cursor, Member_State) {
    cursor: protocol.Cursor
    if !jsonrpc_present(input, key) {
        return cursor, .Absent
    }
    object := jsonrpc_object(input, key)
    instance, instance_state := build_u64(object, "instance_id")
    sequence, sequence_state := build_u64(object, "sequence")
    if object == nil || instance_state == .Invalid || sequence_state == .Invalid {
        return cursor, .Invalid
    }
    cursor.instance_id = instance
    cursor.sequence = sequence
    return cursor, .Valid
}

// Parse one optional bounded string member into fixed request storage.
build_text :: proc(
    input: []u8, key: string, destination: []u8) -> (int, Member_State) {
    if !jsonrpc_present(input, key) {
        return 0, .Absent
    }
    length, valid := jsonrpc_extract_string(input, key, destination)
    if !valid {
        return 0, .Invalid
    }
    return length, .Valid
}

// Build a get-state request and its validated section mask.
build_get_state :: proc(input: []u8, request: ^protocol.Local_Request) -> string {
    request.kind = .Get_State
    if !jsonrpc_present(input, "sections") {
        return ""
    }
    if !jsonrpc_array_strings(input, "sections", request, build_visit_section) {
        return "sections must be an array of: summary, runtime, animation, " +
            "presentation, ui, particles, memory"
    }
    return ""
}

// Add one named get_state section to the request mask.
build_visit_section :: proc(data: rawptr, value: string) -> bool {
    request := cast(^protocol.Local_Request)data
    for name, index in protocol.STATE_SECTION_NAMES {
        if name == value {
            request.sections |= u32(1) << u32(index)
            return true
        }
    }
    return false
}

// Build a bounded animation-catalogue request.
build_list_animations :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .List_Animations
    length, query_state := build_text(input, "query", request.query[:])
    if query_state == .Invalid {
        return QUERY_MESSAGE
    }
    request.query_length = u16(length)
    offset, offset_state := build_u32(input, "offset", 0, max(u32))
    if offset_state == .Invalid {
        return "offset must be a non-negative integer"
    }
    request.offset = offset
    limit, limit_state := build_u32(input, "limit", 1, protocol.MAX_ANIMATION_PAGE)
    if limit_state == .Invalid {
        return "limit must be an integer in [1, 128]"
    }
    request.limit = limit_state == .Valid ? limit : protocol.MAX_ANIMATION_PAGE
    return ""
}

// Build a bounded live-event page request with lane and kind name filters.
build_read_events :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Read_Events
    cursor, cursor_state := build_cursor(input, "cursor")
    if cursor_state == .Invalid {
        return "cursor " + CURSOR_MESSAGE
    }
    request.cursor = cursor
    limit, limit_state := build_u32(input, "limit", 1, protocol.MAX_EVENT_PAGE)
    if limit_state == .Invalid {
        return "limit must be an integer in [1, 128]"
    }
    request.limit = limit_state == .Valid ? limit : protocol.MAX_EVENT_PAGE
    if jsonrpc_present(input, "lanes") &&
        !jsonrpc_array_strings(input, "lanes", request, build_visit_lane) {
        return "lanes must be an array of: lifecycle, domain, transport, " +
            "presentation, scenario, diagnostic"
    }
    if jsonrpc_present(input, "kinds") &&
        !jsonrpc_array_strings(input, "kinds", request, build_visit_kind) {
        return "kinds must be an array of at most 128 event kind names as " +
            "reported by read_events (for example animation.selected)"
    }
    return ""
}

// Add one named lane to the request lane mask.
build_visit_lane :: proc(data: rawptr, value: string) -> bool {
    request := cast(^protocol.Local_Request)data
    lane, known := trace.lane_from_name(value)
    if !known {
        return false
    }
    request.lane_mask |= u8(1) << (u8(lane) - 1)
    return true
}

// Append one named event kind to the bounded request kind filter.
build_visit_kind :: proc(data: rawptr, value: string) -> bool {
    request := cast(^protocol.Local_Request)data
    kind, known := trace.kind_from_name(value)
    if !known || !live_events.kind_is_retained(kind) ||
        int(request.kind_count) >= protocol.MAX_EVENT_PAGE {
        return false
    }
    request.kinds[request.kind_count] = u16(kind)
    request.kind_count += 1
    return true
}

// Build a bounded diagnostic-ring request.
build_read_diagnostics :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Read_Diagnostics
    since, since_state := build_u64(input, "since_sequence")
    if since_state == .Invalid {
        return "since_sequence must be a non-negative integer"
    }
    request.since_sequence = since
    limit, limit_state := build_u32(input, "limit", 1, protocol.MAX_DIAGNOSTIC_PAGE)
    if limit_state == .Invalid {
        return "limit must be an integer in [1, 64]"
    }
    request.limit = limit_state == .Valid ? limit : protocol.MAX_DIAGNOSTIC_PAGE
    names := protocol.DIAGNOSTIC_LEVEL_NAMES
    level, level_state := build_choice(
        input, "min_level", names[:])
    if level_state == .Invalid {
        return "min_level must be one of: warn, error, fatal " +
            "(the diagnostic ring retains warnings and above)"
    }
    if level_state == .Valid {
        request.min_level = protocol.Diagnostic_Level(level)
    }
    return ""
}

// Build an event wait with correlation, start cursor and bounded timeout.
build_wait_event :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Wait_Event
    length, event_state := build_text(input, "event", request.state_text[:])
    if event_state != .Valid || length == 0 {
        return "event is required and must be one of the wait_event schema names"
    }
    request.state_text_length = u16(length)
    if message := build_correlation(input, request); len(message) > 0 {
        return message
    }
    cursor, cursor_state := build_cursor(input, "after_cursor")
    if cursor_state == .Invalid {
        return "after_cursor " + CURSOR_MESSAGE
    }
    request.after_cursor = cursor
    return build_timeout(input, request)
}

// Parse the optional correlation identity of an event wait, given either as the
// correlation object a mutating tool returned or as flat fields.
build_correlation :: proc(input: []u8, request: ^protocol.Local_Request) -> string {
    kind_key, id_key, generation_key := "correlation_kind", "correlation_id", "generation"
    source := input
    if jsonrpc_present(input, "correlation") {
        source = jsonrpc_object(input, "correlation")
        kind_key, id_key = "kind", "id"
        if source == nil || jsonrpc_present(input, "correlation_kind") ||
            jsonrpc_present(input, "correlation_id") ||
            jsonrpc_present(input, "generation") {
            return "provide either correlation {kind, id, generation} or the flat " +
                "correlation_kind, correlation_id and generation fields, not both"
        }
    }
    kind, kind_state := build_correlation_kind(source, kind_key)
    id, id_state := build_u64(source, id_key)
    generation, generation_state := build_u64(source, generation_key)
    if kind_state == .Invalid {
        return "correlation_kind must be a correlation kind returned by a mutating tool"
    }
    if id_state == .Invalid || generation_state == .Invalid {
        return "correlation_id and generation must be non-negative integers"
    }
    request.correlation.kind = kind
    request.correlation.id = id
    request.correlation.generation = generation
    return ""
}

// Resolve the optional correlation kind name; "none" is not selectable.
build_correlation_kind :: proc(
    input: []u8, key: string) -> (trace.Correlation_Kind, Member_State) {
    if !jsonrpc_present(input, key) {
        return .None, .Absent
    }
    value: [32]u8
    length, valid := jsonrpc_extract_string(input, key, value[:])
    if !valid {
        return .None, .Invalid
    }
    for spelling, kind in trace.CORRELATION_KIND_NAMES {
        if kind != .None && spelling == string(value[:length]) {
            return kind, .Valid
        }
    }
    return .None, .Invalid
}

// Parse the optional wait timeout, defaulting to five seconds.
build_timeout :: proc(input: []u8, request: ^protocol.Local_Request) -> string {
    timeout, timeout_state := build_u32(input, "timeout_ms", 1, 60000)
    if timeout_state == .Invalid {
        return TIMEOUT_MESSAGE
    }
    request.timeout_ms = timeout_state == .Valid ? timeout : 5000
    return ""
}

// Build a scalar state wait request.
build_wait_state :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Wait_State
    length, state_state := build_text(input, "state", request.state_text[:])
    if state_state != .Valid || length == 0 {
        return "state is required and must be one of the wait_state schema names"
    }
    request.state_text_length = u16(length)
    return build_timeout(input, request)
}

// Build an exact PARENT/NAME, leaf-name or stable-ID animation selection.
build_select_animation :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Select_Animation
    length, name_state := build_text(input, "name", request.query[:])
    stable: [64]u8
    stable_length, stable_state := build_text(input, "stable_id", stable[:])
    if name_state == .Invalid || stable_state == .Invalid ||
        (name_state == .Valid) == (stable_state == .Valid) ||
        (name_state == .Valid && length == 0) {
        return "provide exactly one of name (PARENT/NAME or a unique leaf name) " +
            "or stable_id (UUID), as reported by list_animations"
    }
    request.query_length = u16(length)
    if stable_state == .Valid &&
        !parse_stable_uuid(stable[:stable_length], request.stable_id[:]) {
        return "stable_id must be a 36-character hyphenated UUID"
    }
    return ""
}

// Decode a 16-byte hyphenated UUID string into fixed stable ID bytes.
parse_stable_uuid :: proc(source: []u8, destination: []u8) -> bool {
    if len(destination) != 16 {
        return false
    }
    output := 0
    index := 0
    for index < len(source) {
        if source[index] == '-' {
            index += 1
            continue
        }
        high, high_ok := stable_hex_nibble(source[index])
        if !high_ok {
            return false
        }
        if index + 1 >= len(source) {
            return false
        }
        low, low_ok := stable_hex_nibble(source[index + 1])
        if !low_ok {
            return false
        }
        if output >= 16 {
            return false
        }
        destination[output] = high << 4 | low
        output += 1
        index += 2
    }
    return output == 16
}

// Convert one hexadecimal character to its nibble value.
stable_hex_nibble :: proc(byte: u8) -> (u8, bool) {
    if byte >= '0' && byte <= '9' {
        return byte - '0', true
    }
    if byte >= 'a' && byte <= 'f' {
        return byte - 'a' + 10, true
    }
    if byte >= 'A' && byte <= 'F' {
        return byte - 'A' + 10, true
    }
    return 0, false
}

// Build a named playback-control request.
build_control_playback :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Control_Playback
    names := protocol.PLAYBACK_ACTION_NAMES
    action, state := build_choice(input, "action", names[:])
    if state != .Valid {
        return "action is required and must be one of: pause_simulation, " +
            "resume_simulation, pause_construction, resume_construction, " +
            "reset_animation, show_completed"
    }
    request.playback_action = protocol.Playback_Action(action)
    return ""
}

// Build a viewport mutation whose present fields are applied together.
build_set_viewport :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Set_Viewport
    names := protocol.INSPECTION_VIEW_NAMES
    view, view_state := build_choice(input, "inspection_view", names[:])
    if view_state == .Invalid {
        return "inspection_view must be one of: oblique, top"
    }
    if view_state == .Valid {
        request.viewport_fields += {.Inspection_View}
        request.viewport = protocol.Viewport_Kind(view + 1)
    }
    if !build_viewport_number(input, "view_scroll_y", .View_Scroll,
            &request.view_scroll_y, request) ||
        !build_viewport_number(input, "vertical_split_x", .Vertical_Split,
            &request.vertical_split_x, request) ||
        !build_viewport_number(input, "horizontal_split_y", .Horizontal_Split,
            &request.horizontal_split_y, request) {
        return "view_scroll_y, vertical_split_x and horizontal_split_y must be " +
            "finite non-negative logical pixels"
    }
    if request.viewport_fields == {} {
        return "provide at least one of inspection_view, view_scroll_y, " +
            "vertical_split_x or horizontal_split_y"
    }
    return ""
}

// Record one optional viewport number and its presence; false when invalid.
build_viewport_number :: proc(
    input: []u8, key: string, field: protocol.Viewport_Field,
    destination: ^f32, request: ^protocol.Local_Request) -> bool {
    value, state := build_f32(input, key)
    if state == .Valid {
        destination^ = value
        request.viewport_fields += {field}
    }
    return state != .Invalid
}

// Build canonical presentation-content submission.
build_set_view_content :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Set_View_Content
    names := protocol.VIEW_CONTENT_MIME_NAMES
    mime, mime_state := build_choice(input, "mime", names[:])
    if mime_state != .Valid {
        return "mime is required and must be one of: text/latex, text/plain"
    }
    request.mime = protocol.View_Content_Mime(mime)
    length, source_state := build_text(input, "source", request.text[:])
    if source_state != .Valid || length == 0 {
        return "source is required: nonempty UTF-8 of at most 768 bytes"
    }
    request.text_length = u16(length)
    return ""
}

// Build a display-owned Library search action.
build_search_library :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Search_Library
    names := protocol.SEARCH_ACTION_NAMES
    action, action_state := build_choice(
        input, "action", names[:])
    if action_state != .Valid {
        return "action is required and must be one of: search, apply_suggestion, clear"
    }
    request.search_action = protocol.Search_Action(action)
    length, query_state := build_text(input, "query", request.query[:])
    if query_state == .Invalid {
        return QUERY_MESSAGE
    }
    if request.search_action == .Search && length == 0 {
        return "query is required for action search"
    }
    request.query_length = u16(length)
    return ""
}

// Build a screenshot request for the next presented frame.
build_capture_screenshot :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Capture_Screenshot
    names := protocol.CAPTURE_TARGET_NAMES
    target, target_state := build_choice(
        input, "target", names[:])
    if target_state == .Invalid {
        return "target must be one of: window, world"
    }
    if target_state == .Valid {
        request.capture_target = protocol.Capture_Target(target)
    }
    dimension, dimension_state := build_u32(input, "max_dimension", 64, 4096)
    if dimension_state == .Invalid {
        return "max_dimension must be an integer in [64, 4096]"
    }
    request.max_dimension = dimension
    return ""
}
