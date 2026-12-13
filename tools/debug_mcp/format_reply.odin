package main

import protocol "../../src/debug_mcp/protocol"
import trace "../../src/evidence/trace"
import "core:fmt"

// Append one unsigned integer into the fixed MCP stdout buffer.
format_append_u64 :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    value: u64) -> bool {
    if value == 0 {
        return append_response_text(workspace, written, "0")
    }
    digits: [20]u8
    count := 0
    remaining := value
    for remaining > 0 {
        digits[count] = u8('0' + remaining % 10)
        remaining /= 10
        count += 1
    }
    output: [20]u8
    for index in 0..<count {
        output[index] = digits[count - index - 1]
    }
    return append_response_bytes(workspace, written, output[:count])
}

// Append a JSON-escaped fixed reply text field.
format_append_reply_text :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    text: []u8) -> bool {
    if !append_response_text(workspace, written, "\"") {
        return false
    }
    for byte in text {
        if !format_append_reply_byte(workspace, written, byte) {
            return false
        }
    }
    return append_response_text(workspace, written, "\"")
}

// Append one JSON-escaped reply byte.
format_append_reply_byte :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    byte: u8) -> bool {
    switch byte {
    case '"':
        return append_response_text(workspace, written, "\\\"")
    case '\\':
        return append_response_text(workspace, written, "\\\\")
    case '\n':
        return append_response_text(workspace, written, "\\n")
    case '\r':
        return append_response_text(workspace, written, "\\r")
    case '\t':
        return append_response_text(workspace, written, "\\t")
    case:
        return format_append_unquoted_byte(workspace, written, byte)
    }
}

// Escape any remaining control code rather than emitting invalid JSON.
format_append_unquoted_byte :: proc(
    workspace: ^Adapter_Workspace, written: ^int, byte: u8) -> bool {
    if byte >= 0x20 {
        bytes: [1]u8 = {byte}
        return append_response_bytes(workspace, written, bytes[:])
    }
    hex := "0123456789abcdef"
    escape: [6]u8 = {'\\', 'u', '0', '0', hex[byte >> 4], hex[byte & 15]}
    return append_response_bytes(workspace, written, escape[:])
}

// Return the wire error name for structured MCP metadata.
format_error_name :: proc(error: protocol.Error_Code) -> string {
    switch error {
    case .None:
        return "none"
    case .Not_Ready:
        return "not_ready"
    case .Busy:
        return "busy"
    case .Cancelled:
        return "cancelled"
    case .Invalid_Argument:
        return "invalid_argument"
    case .Ambiguous_Animation:
        return "ambiguous_animation"
    case .Not_Found:
        return "not_found"
    case .Unavailable:
        return "unavailable"
    case .Presentation_Unavailable:
        return "presentation_unavailable"
    case .Stale_Instance_Cursor:
        return "stale_instance_cursor"
    case .Oversize_Capture:
        return "oversize_capture"
    case .Internal_Failure:
        return "internal_failure"
    case:
        return "unknown"
    }
}

// Return the wire wait status name for structured MCP metadata.
format_status_name :: proc(status: protocol.Reply_Status) -> string {
    switch status {
    case .None:
        return "none"
    case .Matched:
        return "matched"
    case .Timed_Out:
        return "timed_out"
    case .Superseded:
        return "superseded"
    case .Evidence_Gap:
        return "evidence_gap"
    case:
        return "unknown"
    }
}

// Append structured reply metadata and the MCP isError flag.
format_append_structured_reply :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    reply: protocol.Local_Reply) -> bool {
    if !append_response_text(
            workspace, written, "}],\"structuredContent\":{\"error\":\"") ||
        !append_response_text(workspace, written, format_error_name(reply.error)) ||
        !append_response_text(workspace, written, "\",\"status\":\"") ||
        !append_response_text(workspace, written, format_status_name(reply.status)) ||
        !append_response_text(workspace, written, "\",\"fixed_step\":") ||
        !format_append_u64(workspace, written, reply.fixed_step) ||
        !append_response_text(workspace, written, ",\"observation_sequence\":") ||
        !format_append_u64(workspace, written, reply.observation_sequence) ||
        !append_response_text(workspace, written, ",\"presented_frame\":") ||
        !format_append_u64(workspace, written, reply.presented_frame) ||
        !format_append_correlation(workspace, written, reply.correlation) ||
        !format_append_cursor(workspace, written, reply.cursor) ||
        !append_response_text(workspace, written, "},\"isError\":") {
        return false
    }
    if reply.error == .None {
        return append_response_text(workspace, written, "false}")
    }
    return append_response_text(workspace, written, "true}")
}

// Serialize the operation identity needed by a subsequent correlated wait.
format_append_correlation :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    identity: protocol.Correlation_Identity) -> bool {
    if identity.kind == .None {
        return true
    }
    names := trace.CORRELATION_KIND_NAMES
    if int(identity.kind) >= len(names) {
        return false
    }
    return append_response_text(workspace, written, ",\"correlation\":{\"kind\":\"") &&
        append_response_text(workspace, written, names[identity.kind]) &&
        append_response_text(workspace, written, "\",\"id\":") &&
        format_append_u64(workspace, written, identity.id) &&
        append_response_text(workspace, written, ",\"generation\":") &&
        format_append_u64(workspace, written, identity.generation) &&
        append_response_text(workspace, written, "}")
}

// Serialize the live-event cursor a client may pass as cursor or after_cursor.
format_append_cursor :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    cursor: protocol.Cursor) -> bool {
    if cursor == {} {
        return true
    }
    return append_response_text(workspace, written, ",\"cursor\":{\"instance_id\":") &&
        format_append_u64(workspace, written, cursor.instance_id) &&
        append_response_text(workspace, written, ",\"sequence\":") &&
        format_append_u64(workspace, written, cursor.sequence) &&
        append_response_text(workspace, written, "}")
}

// Format one JSON-RPC -32602 error whose message is a prefix and escaped detail.
format_rpc_error :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    prefix: string,
    detail: []u8) -> bool {
    written := 0
    message: [512]u8
    length := copy(message[:], transmute([]u8)prefix)
    length += copy(message[length:], detail)
    if !append_response_text(workspace, &written, "{\"jsonrpc\":\"2.0\",\"id\":") ||
        !append_response_id(workspace, &written, request) ||
        !append_response_text(workspace, &written,
            ",\"error\":{\"code\":-32602,\"message\":") ||
        !format_append_reply_text(workspace, &written, message[:length]) ||
        !append_response_text(workspace, &written, "}}\n") {
        return false
    }
    workspace.response_length = written
    return true
}

// Return the static explanation for one owner rejection detail.
format_detail_message :: proc(detail: protocol.Error_Detail) -> string {
    switch detail {
    case .None:
        return ""
    case .State_Not_Ready:
        return "Euclid has not finished starting; wait_state runtime_ready first"
    case .Request_In_Flight:
        return "too many concurrent calls; at most 8 may be queued"
    case .Unknown_Event:
        return "unknown event; use a wait_event schema name"
    case .Unknown_State:
        return "unknown state; use a wait_state schema name"
    case .Timeout_Out_Of_Range:
        return TIMEOUT_MESSAGE
    case .Animation_Not_Found:
        return "no animation matched; use list_animations for PARENT/NAME or stable_id"
    case .Selection_Deferred:
        return "selection deferred while the inspection view returns; retry shortly"
    case .Selection_Rejected:
        return "the Julia runtime rejected the selection"
    case .Show_Completed_Not_Admissible:
        return "show_completed requires paused construction that has not completed"
    case .Show_Completed_Rejected:
        return "show_completed was rejected (for example during GIF capture)"
    case .Transport_Rejected:
        return "construction playback change was rejected during inspection-view return"
    case .Inspection_View_Not_Admissible:
        return "inspection_view requires a paused, completed figure and no active capture"
    case .Scroll_Unavailable:
        return "the presentation has no scrollable content"
    case .Splitters_Locked:
        return "splitters are locked while GIF capture is active"
    case .Viewport_Pending:
        return "a previous viewport change has not applied yet; retry next frame"
    case .Viewport_Empty:
        return "no viewport field was provided"
    case .Source_Invalid:
        return "source must be nonempty UTF-8 of at most 768 bytes"
    case .Query_Invalid:
        return QUERY_MESSAGE
    case .No_Suggestion:
        return "no Library search suggestion is available"
    case .Julia_Ingress_Full:
        return "Julia presentation ingress is saturated or stopping; retry shortly"
    case .Drawable_Unavailable:
        return "the window drawable is unavailable (minimized or hidden)"
    case .World_Capture_Unavailable:
        return "the world-only capture target was not rendered for this frame"
    case .Capture_In_Flight:
        return "another screenshot is still pending"
    case .Capture_Oversize:
        return "the encoded PNG exceeds the capture size limit; lower max_dimension"
    case .Capture_Failed:
        return "the frame could not be read back or encoded"
    case .Stale_Cursor:
        return "cursor belongs to another Euclid instance; omit it or use a current cursor"
    case .Unsupported_Tool:
        return "the Euclid endpoint does not support this tool"
    case .Builder_Unavailable:
        return "Builder is unavailable"
    case .Builder_Not_Selected:
        return "Builder is not the selected animation"
    case .Builder_Modal:
        return "Builder cannot accept the request while a modal control is active"
    case .Builder_Action_Invalid:
        return "unknown Builder control action"
    case .Builder_Mode_Invalid:
        return "unknown Builder mode"
    case .Builder_Tool_Invalid:
        return "unknown Builder tool"
    case .Builder_Palette_Invalid:
        return "Builder palette must be in [0, 3]"
    case .Builder_Brush_Size_Invalid:
        return "Builder brush size must be in [1, 20]"
    case .Builder_Field_Invalid:
        return "missing or forbidden Builder control field"
    case .Builder_Gesture_Invalid:
        return "Builder gesture is not admissible"
    case .Pointer_Action_Invalid:
        return "unknown Builder pointer action"
    case .Pointer_Coordinates_Invalid:
        return "Builder board coordinates must be finite and in [-0.25, 1.25]"
    case .Pointer_Steps_Invalid:
        return "Builder drag steps must be in [1, 32]"
    case .Dust_Action_Invalid:
        return "unknown dust action"
    case .Dust_Distribution_Invalid:
        return "unknown dust distribution"
    case .Dust_Count_Invalid:
        return "dust count must be positive and within the configured capacity"
    case .Dust_Coordinates_Invalid:
        return "dust coordinates must be finite board coordinates in [0, 1]"
    case .Dust_Radius_Invalid:
        return "dust radius must be finite and in [0, 1]"
    case .Dust_Queue_Full:
        return "the dust request queue is full"
    case .Scene_Section_Invalid:
        return "unknown or unsupported scene section"
    case .Scene_Page_Invalid:
        return "scene page offset or limit is invalid"
    case .Reload_Unavailable:
        return "the Julia runtime is unavailable"
    case .Reload_Busy:
        return "the Julia runtime is already loading or stopping"
    case .Reload_In_Progress:
        return "a runtime reload is already in progress"
    }
    return ""
}

// Return a generic explanation when an error carries no specific detail.
format_error_message :: proc(error: protocol.Error_Code) -> string {
    #partial switch error {
    case .Unavailable:
        return "Euclid debug endpoint unavailable; start Euclid with --debug-mcp " +
            "or pass --endpoint=PATH to euclid_mcp"
    case .Not_Ready:
        return "Euclid has not finished starting; retry shortly"
    case .Ambiguous_Animation:
        return "animation name is ambiguous; use PARENT/NAME"
    case .Cancelled:
        return "request cancelled"
    case .Busy:
        return "the request slot is busy; retry"
    }
    return format_error_name(error)
}

// Format one binary Local_Reply as a bounded MCP tools/call result.
format_tool_reply :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    reply: protocol.Local_Reply) -> bool {
    written := 0
    reply_text: [protocol.MAX_LOCAL_REPLY_PAYLOAD_BYTES]u8
    text_length := format_reply_body(reply_text[:], reply)
    if !append_response_text(workspace, &written, "{\"jsonrpc\":\"2.0\",\"id\":") ||
        !append_response_id(workspace, &written, request) ||
        !append_response_text(workspace, &written,
            ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":") ||
        !format_append_reply_text(workspace, &written, reply_text[:text_length]) ||
        !format_append_structured_reply(workspace, &written, reply) ||
        !append_response_text(workspace, &written, "}\n") {
        return false
    }
    workspace.response_length = written
    return true
}

// Copy reply text, prefixing a rejection with its explanation so errors are never empty.
// A successful reply without text summarizes its status, correlation and cursor so
// text-only clients see the identities a later wait needs.
format_reply_body :: proc(destination: []u8, reply: protocol.Local_Reply) -> int {
    length := 0
    if reply.error == .None && reply.text_length == 0 {
        return format_reply_summary(destination, reply)
    }
    if reply.error != .None {
        message := format_detail_message(reply.detail)
        if len(message) == 0 {
            message = format_error_message(reply.error)
        }
        length = copy(destination, transmute([]u8)message)
        if reply.text_length > 0 {
            length += copy(destination[length:], transmute([]u8)string("; "))
        }
    }
    text_length := min(int(reply.text_length), len(reply.text), len(destination) - length)
    for index in 0..<text_length {
        destination[length + index] = reply.text[index]
    }
    return length + text_length
}

// Format "status=... correlation=KIND:ID:GENERATION cursor=INSTANCE:SEQUENCE".
format_reply_summary :: proc(destination: []u8, reply: protocol.Local_Reply) -> int {
    names := trace.CORRELATION_KIND_NAMES
    text := ""
    switch {
    case reply.correlation.kind != .None:
        text = fmt.bprintf(destination,
            "status=%s correlation=%s:%d:%d cursor=%d:%d",
            format_status_name(reply.status), names[reply.correlation.kind],
            reply.correlation.id, reply.correlation.generation,
            reply.cursor.instance_id, reply.cursor.sequence)
    case:
        text = fmt.bprintf(destination, "status=%s cursor=%d:%d",
            format_status_name(reply.status),
            reply.cursor.instance_id, reply.cursor.sequence)
    }
    return len(text)
}
