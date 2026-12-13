package main

import protocol "../../src/debug_mcp/protocol"
import trace "../../src/evidence/trace"
import live_events "../../src/debug_mcp/live_events"
import "core:math"

Board_Point :: struct {
    x: f32,
    y: f32,
}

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
    case "inspect_builder":
        return build_inspect_builder(input, request), true
    case "control_builder":
        return build_control_builder(input, request), true
    case "builder_pointer":
        return build_builder_pointer(input, request), true
    case "control_dust":
        return build_control_dust(input, request), true
    case "inspect_scene":
        return build_inspect_scene(input, request), true
    case "reload_runtime":
        return build_reload_runtime(input, request), true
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

// Parse one optional finite signed number member.
build_signed_f32 :: proc(input: []u8, key: string) -> (f32, Member_State) {
    if !jsonrpc_present(input, key) {
        return 0, .Absent
    }
    value, valid := jsonrpc_extract_f32(input, key)
    if !valid || math.is_nan(value) || math.is_inf(value) {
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
    event_name := string(request.state_text[:length])
    event_known := false
    for name in protocol.WAIT_EVENT_NAMES {
        if name == event_name {
            event_known = true
            break
        }
    }
    if !event_known {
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
    state_name := string(request.state_text[:length])
    state_known := false
    for name in protocol.WAIT_STATE_NAMES {
        if name == state_name {
            state_known = true
            break
        }
    }
    if !state_known {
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

// Build a selected Builder inspection page.
build_inspect_builder :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Inspect_Builder
    if jsonrpc_present(input, "sections") &&
        !jsonrpc_array_strings(input, "sections", request, build_visit_builder_section) {
        return "sections must be an array of: summary, style, selection, fifo, " +
            "points, lines, circles"
    }
    return build_page_bounds(input, request)
}

// Add one Builder section to the request mask.
build_visit_builder_section :: proc(data: rawptr, value: string) -> bool {
    request := cast(^protocol.Local_Request)data
    for name, index in protocol.BUILDER_SECTION_NAMES {
        if name == value {
            request.builder_sections |= u32(1) << u32(index)
            return true
        }
    }
    return false
}

// Build a bounded offset/limit page for one inspection request.
build_page_bounds :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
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

// Route one typed Builder control action through the fixed request fields.
build_control_builder :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Control_Builder
    action_names := protocol.BUILDER_CONTROL_ACTION_NAMES
    action, action_state := build_choice(input, "action", action_names[:])
    if action_state != .Valid {
        return "action is required and must be one of: select_mode, arm_tool, " +
            "set_palette, set_brush_size, set_visibility, cancel_gesture"
    }
    request.builder_control_action = protocol.Builder_Control_Action(action)
    #partial switch request.builder_control_action {
    case .Select_Mode:
        return build_builder_select_mode(input, request)
    case .Arm_Tool:
        return build_builder_arm_tool(input, request)
    case .Set_Palette:
        return build_builder_palette(input, request)
    case .Set_Brush_Size:
        return build_builder_brush_size(input, request)
    case .Set_Visibility:
        return build_builder_visibility(input, request)
    case .Cancel_Gesture:
        if jsonrpc_present(input, "mode") ||
            jsonrpc_present(input, "tool") ||
            jsonrpc_present(input, "palette") ||
            jsonrpc_present(input, "brush_size") ||
            jsonrpc_present(input, "visibility") {
            return "cancel_gesture forbids mode, tool, palette, brush_size and visibility"
        }
    }
    return ""
}

// Build select-mode fields and reject unrelated Builder controls.
build_builder_select_mode :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    mode_names := protocol.BUILDER_MODE_NAMES
    mode, state := build_choice(input, "mode", mode_names[:])
    if state != .Valid {
        return "mode is required and must be one of: none, point, line, circle"
    }
    request.builder_mode = protocol.Builder_Mode(mode)
    request.builder_control_fields += {.Mode}
    if jsonrpc_present(input, "tool") || jsonrpc_present(input, "palette") ||
        jsonrpc_present(input, "brush_size") || jsonrpc_present(input, "visibility") {
        return "select_mode forbids tool, palette, brush_size and visibility"
    }
    return ""
}

// Build arm-tool fields and reject unrelated Builder controls.
build_builder_arm_tool :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    tool_names := protocol.BUILDER_MODE_NAMES
    tool, state := build_choice(input, "tool", tool_names[:])
    if state != .Valid || protocol.Builder_Mode(tool) == .None {
        return "tool is required and must be one of: point, line, circle"
    }
    request.builder_tool = protocol.Builder_Mode(tool)
    request.builder_control_fields += {.Tool}
    if jsonrpc_present(input, "mode") || jsonrpc_present(input, "palette") ||
        jsonrpc_present(input, "brush_size") || jsonrpc_present(input, "visibility") {
        return "arm_tool forbids mode, palette, brush_size and visibility"
    }
    return ""
}

// Build one palette field and reject unrelated Builder controls.
build_builder_palette :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    palette, state := build_u32(input, "palette", 0, 3)
    if state != .Valid {
        return "palette is required and must be an integer in [0, 3]"
    }
    request.builder_palette = palette
    request.builder_control_fields += {.Palette}
    if jsonrpc_present(input, "mode") || jsonrpc_present(input, "tool") ||
        jsonrpc_present(input, "brush_size") || jsonrpc_present(input, "visibility") {
        return "set_palette forbids mode, tool, brush_size and visibility"
    }
    return ""
}

// Build one brush-size field and reject unrelated Builder controls.
build_builder_brush_size :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    size, state := build_u32(input, "brush_size", 1, 20)
    if state != .Valid {
        return "brush_size is required and must be an integer in [1, 20]"
    }
    request.builder_brush_size = size
    request.builder_control_fields += {.Brush_Size}
    if jsonrpc_present(input, "mode") || jsonrpc_present(input, "tool") ||
        jsonrpc_present(input, "palette") || jsonrpc_present(input, "visibility") {
        return "set_brush_size forbids mode, tool, palette and visibility"
    }
    return ""
}

// Build one exact Boolean visibility field and reject unrelated controls.
build_builder_visibility :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    if !jsonrpc_present(input, "visibility") {
        return "visibility is required and must be a boolean"
    }
    visibility, valid := jsonrpc_extract_bool(input, "visibility")
    if !valid {
        return "visibility is required and must be a boolean"
    }
    request.builder_visibility = visibility
    request.builder_control_fields += {.Visibility}
    if jsonrpc_present(input, "mode") || jsonrpc_present(input, "tool") ||
        jsonrpc_present(input, "palette") || jsonrpc_present(input, "brush_size") {
        return "set_visibility forbids mode, tool, palette and brush_size"
    }
    return ""
}

// Build one Builder board-pointer sample or compound gesture.
build_builder_pointer :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Builder_Pointer
    pointer_names := protocol.BUILDER_POINTER_ACTION_NAMES
    action, action_state := build_choice(input, "action", pointer_names[:])
    if action_state != .Valid {
        return "action is required and must be one of: hover, press, hold, " +
            "release, cancel, click, drag"
    }
    request.builder_pointer_action =
        protocol.Builder_Pointer_Action(action)
    #partial switch request.builder_pointer_action {
    case .Cancel:
        return build_builder_pointer_cancel(input)
    case .Drag:
        return build_builder_pointer_drag(input, request)
    case .Hover, .Press, .Hold, .Release, .Click:
        return build_builder_pointer_sample(input, request)
    }
    return ""
}

// Build one cancelled gesture with no point payload.
build_builder_pointer_cancel :: proc(input: []u8) -> string {
    if jsonrpc_present(input, "point") || jsonrpc_present(input, "from") ||
        jsonrpc_present(input, "to") || jsonrpc_present(input, "steps") {
        return "cancel forbids point coordinates and steps"
    }
    return ""
}

// Build one bounded interpolated Builder drag.
build_builder_pointer_drag :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    from, from_valid := build_board_point(input, "from")
    to, to_valid := build_board_point(input, "to")
    if !from_valid || !to_valid {
        return "drag requires finite board from and to points in [-0.25, 1.25]"
    }
    request.pointer_from_x = from.x
    request.pointer_from_y = from.y
    request.pointer_to_x = to.x
    request.pointer_to_y = to.y
    request.builder_pointer_fields += {.From, .To}
    steps, state := build_u32(input, "steps", 1, 32)
    if state == .Invalid {
        return "steps must be an integer in [1, 32]"
    }
    request.pointer_steps = state == .Valid ? steps : 4
    request.builder_pointer_fields += {.Steps}
    if jsonrpc_present(input, "point") {
        return "drag requires from and to, not point"
    }
    return ""
}

// Build one exact Builder board-pointer sample.
build_builder_pointer_sample :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    point, point_valid := build_board_point(input, "point")
    if !point_valid &&
        jsonrpc_present(input, "point") {
        return "point must be a finite board object {x, y} in [-0.25, 1.25]"
    }
    if !point_valid {
        return "this pointer action requires a point object {x, y}"
    }
    request.pointer_from_x = point.x
    request.pointer_from_y = point.y
    request.builder_pointer_fields += {.From}
    if jsonrpc_present(input, "steps") {
        return "single-sample pointer actions forbid steps"
    }
    if jsonrpc_present(input, "from") || jsonrpc_present(input, "to") {
        return "single-sample pointer actions require point, not from or to"
    }
    return ""
}

// Parse one exact finite board-coordinate point object.
build_board_point :: proc(input: []u8, key: string) -> (Board_Point, bool) {
    point: Board_Point
    object := jsonrpc_object(input, key)
    if object == nil {
        return point, false
    }
    x, x_state := build_signed_f32(object, "x")
    y, y_state := build_signed_f32(object, "y")
    if x_state != .Valid || y_state != .Valid ||
        math.is_nan(x) || math.is_inf(x) ||
        math.is_nan(y) || math.is_inf(y) ||
        x < -0.25 || x > 1.25 || y < -0.25 || y > 1.25 {
        return point, false
    }
    point.x = x
    point.y = y
    return point, true
}

// Submit emit, contact or kick dust work through the particle owner.
build_control_dust :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Control_Dust
    action_names := protocol.DUST_ACTION_NAMES
    action, action_state := build_choice(input, "action", action_names[:])
    if action_state != .Valid {
        return "action is required and must be one of: emit, contact, kick"
    }
    request.dust_action = protocol.Dust_Action(action)
    #partial switch request.dust_action {
    case .Emit:
        return build_dust_emit(input, request)
    case .Contact:
        return build_dust_contact(input, request)
    case .Kick:
        return build_dust_kick(input)
    }
    return ""
}

// Build one deterministic emit request.
build_dust_emit :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    message := build_dust_emit_shape(input, request)
    if len(message) > 0 {
        return message
    }
    return build_dust_emit_position_radius_seed(input, request)
}

// Build dust distribution and count fields.
build_dust_emit_shape :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    distribution_names := protocol.DUST_DISTRIBUTION_NAMES
    distribution, state := build_choice(
        input, "distribution", distribution_names[:])
    if state != .Valid {
        return "distribution is required and must be one of: point, disc, grid"
    }
    request.dust_distribution = protocol.Dust_Distribution(distribution)
    request.dust_fields += {.Distribution}
    count, count_state := build_u32(input, "count", 1, 1024 * 1024)
    if count_state != .Valid {
        return "count is required and must be an integer in [1, 1048576]"
    }
    request.dust_count = count
    request.dust_fields += {.Count}
    return ""
}

// Build dust position, radius and seed fields.
build_dust_emit_position_radius_seed :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    position, position_valid := build_dust_position(input)
    if !position_valid {
        return "x and y are required finite coordinates in [0, 1]"
    }
    request.dust_x = position.x
    request.dust_y = position.y
    request.dust_fields += {.Position}
    radius, radius_state := build_f32(input, "radius")
    if radius_state == .Invalid ||
        (radius_state == .Valid &&
            (math.is_nan(radius) || math.is_inf(radius) ||
                radius < 0 || radius > 1)) {
        return "radius must be finite and in [0, 1]"
    }
    if radius_state == .Valid {
        request.dust_radius = radius
        request.dust_fields += {.Radius}
    }
    seed, seed_state := build_u64(input, "seed")
    if seed_state == .Invalid {
        return "seed must be a non-negative integer"
    }
    request.dust_seed = seed
    request.dust_fields += {.Seed}
    return ""
}

// Build one bounded board contact.
build_dust_contact :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    position, position_valid := build_dust_position(input)
    if !position_valid {
        return "x and y are required finite coordinates in [0, 1]"
    }
    request.dust_x = position.x
    request.dust_y = position.y
    request.dust_fields += {.Position}
    if jsonrpc_present(input, "distribution") ||
        jsonrpc_present(input, "count") ||
        jsonrpc_present(input, "radius") ||
        jsonrpc_present(input, "seed") {
        return "contact forbids distribution, count, radius and seed"
    }
    return ""
}

// Reject payload fields that are not valid for kick.
build_dust_kick :: proc(input: []u8) -> string {
    if jsonrpc_present(input, "distribution") ||
        jsonrpc_present(input, "count") ||
        jsonrpc_present(input, "x") ||
        jsonrpc_present(input, "y") ||
        jsonrpc_present(input, "radius") ||
        jsonrpc_present(input, "seed") {
        return "kick forbids distribution, count, coordinates, radius and seed"
    }
    return ""
}

// Parse one exact finite dust x/y coordinate pair.
build_dust_position :: proc(input: []u8) -> (Board_Point, bool) {
    position: Board_Point
    if !jsonrpc_present(input, "x") || !jsonrpc_present(input, "y") {
        return position, false
    }
    x, x_state := build_f32(input, "x")
    y, y_state := build_f32(input, "y")
    if x_state != .Valid || y_state != .Valid ||
        math.is_nan(x) || math.is_inf(x) ||
        math.is_nan(y) || math.is_inf(y) ||
        x < 0 || x > 1 || y < 0 || y > 1 {
        return position, false
    }
    position.x = x
    position.y = y
    return position, true
}

// Build a bounded native scene inspection page.
build_inspect_scene :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Inspect_Scene
    if jsonrpc_present(input, "sections") &&
        !jsonrpc_array_strings(input, "sections", request, build_visit_scene_section) {
        return "sections must be an array of: summary, entities, labels, constraints"
    }
    if jsonrpc_present(input, "include_baseline") {
        include_baseline, valid := jsonrpc_extract_bool(input, "include_baseline")
        if !valid {
            return "include_baseline must be a boolean"
        }
        request.include_baseline = include_baseline
    }
    return build_page_bounds(input, request)
}

// Add one native scene section to the request mask.
build_visit_scene_section :: proc(data: rawptr, value: string) -> bool {
    request := cast(^protocol.Local_Request)data
    for name, index in protocol.SCENE_SECTION_NAMES {
        if name == value {
            request.scene_sections |= u32(1) << u32(index)
            return true
        }
    }
    return false
}

// Build an ordinary runtime reload request.
build_reload_runtime :: proc(
    input: []u8,
    request: ^protocol.Local_Request) -> string {
    request.kind = .Reload_Runtime
    if len(input) > 2 {
        return "reload_runtime does not accept arguments"
    }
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
