package main

import protocol "../../src/debug_mcp/protocol"
import endpoint "../../src/debug_mcp/endpoint"

PNG_SIGNATURE :: [8]u8{0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'}

// Read the private capture reply path and encode a bounded PNG response.
format_capture_reply :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    reply: ^protocol.Local_Reply) -> bool {
    path: [512]u8
    client := &workspace.endpoint_client
    path_length := endpoint.capture_path(path[:],
        client.path[:int(client.path_length)], reply.request_id)
    if path_length == 0 || !capture_reply_matches_path(reply, path[:path_length]) {
        return format_capture_error(
            workspace, request, reply^, "owner-mismatched private capture path")
    }
    size, err := endpoint.capture_read_owned(
        cast(cstring)raw_data(path[:]), workspace.png_bytes[:])
    if err == .Frame_Oversize {
        return format_capture_error(
            workspace, request, reply^, "capture file exceeds the PNG size limit")
    }
    if err != .None {
        return format_capture_error(
            workspace, request, reply^, "capture file is missing, unreadable or not owned")
    }
    if size < len(PNG_SIGNATURE) || size != int(reply.capture_byte_count) {
        return format_capture_error(
            workspace, request, reply^, "capture file is truncated")
    }
    if !capture_png_signature_valid(workspace, size) {
        return format_capture_error(
            workspace, request, reply^, "capture file has a bad PNG header")
    }
    return format_capture_content(workspace, request, reply^, size)
}

// Verify the fixed PNG signature at the start of the bounded capture buffer.
capture_png_signature_valid :: proc(
    workspace: ^Adapter_Workspace,
    size: int) -> bool {
    if size < len(PNG_SIGNATURE) {
        return false
    }
    signature: [8]u8 = PNG_SIGNATURE
    for index in 0..<len(signature) {
        if workspace.png_bytes[index] != signature[index] {
            return false
        }
    }
    return true
}

// Accept exactly the capture path derived from the connected endpoint and wire ID.
capture_reply_matches_path :: proc(reply: ^protocol.Local_Reply, path: []u8) -> bool {
    length := int(reply.text_length)
    return length <= len(reply.text) && length == len(path) &&
        string(reply.text[:length]) == string(path)
}

// Encode one PNG and append image/text MCP content blocks.
format_capture_content :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    reply: protocol.Local_Reply,
    size: int) -> bool {
    written := 0
    if !append_response_text(workspace, &written, "{\"jsonrpc\":\"2.0\",\"id\":") ||
        !append_response_id(workspace, &written, request) ||
        !append_response_text(workspace, &written,
            ",\"result\":{\"content\":[{\"type\":\"image\",\"mimeType\":\"image/png\",\"data\":\"") ||
        !base64_append(workspace, &written, workspace.png_bytes[:size]) ||
        !append_response_text(workspace, &written,
            "\"},{\"type\":\"text\",\"text\":\"presented_frame=") ||
        !format_append_u64(workspace, &written, reply.presented_frame) ||
        !append_response_text(workspace, &written, " fixed_step=") ||
        !format_append_u64(workspace, &written, reply.fixed_step) ||
        !append_response_text(workspace, &written, " width=") ||
        !format_append_u64(workspace, &written, u64(reply.width)) ||
        !append_response_text(workspace, &written, " height=") ||
        !format_append_u64(workspace, &written, u64(reply.height)) ||
        !format_capture_structured(workspace, &written, reply) {
        return false
    }
    workspace.response_length = written
    return true
}

// Append successful capture metadata, including the live cursor at capture time.
format_capture_structured :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    reply: protocol.Local_Reply) -> bool {
    return append_response_text(workspace, written,
            "\"}],\"structuredContent\":{\"error\":\"none\",\"status\":\"matched\"," +
            "\"observation_sequence\":") &&
        format_append_u64(workspace, written, reply.observation_sequence) &&
        format_append_cursor(workspace, written, reply.cursor) &&
        append_response_text(workspace, written, ",\"presented_frame\":") &&
        format_append_u64(workspace, written, reply.presented_frame) &&
        append_response_text(workspace, written, ",\"fixed_step\":") &&
        format_append_u64(workspace, written, reply.fixed_step) &&
        append_response_text(workspace, written, ",\"width\":") &&
        format_append_u64(workspace, written, u64(reply.width)) &&
        append_response_text(workspace, written, ",\"height\":") &&
        format_append_u64(workspace, written, u64(reply.height)) &&
        append_response_text(workspace, written, "},\"isError\":false}}\n")
}

// Append RFC 4648 Base64 data directly into the fixed stdout buffer.
base64_append :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    source: []u8) -> bool {
    alphabet: [65]u8
    text: string = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    copy(alphabet[:], transmute([]u8)text)
    alphabet[64] = '='
    index := 0
    for index + 2 < len(source) {
        if !base64_append_triplet(
            workspace, written, alphabet[:], source[index:index + 3]) {
            return false
        }
        index += 3
    }
    return base64_append_remainder(workspace, written, alphabet[:], source[index:])
}

// Append one complete three-byte Base64 quantum.
base64_append_triplet :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    alphabet: []u8,
    source: []u8) -> bool {
    value := u32(source[0]) << 16 | u32(source[1]) << 8 | u32(source[2])
    output: [4]u8
    output[0] = alphabet[int((value >> 18) & 63)]
    output[1] = alphabet[int((value >> 12) & 63)]
    output[2] = alphabet[int((value >> 6) & 63)]
    output[3] = alphabet[int(value & 63)]
    return append_response_bytes(workspace, written, output[:])
}

// Append a one- or two-byte Base64 remainder with padding.
base64_append_remainder :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    alphabet: []u8,
    source: []u8) -> bool {
    if len(source) == 0 {
        return true
    }
    if len(source) == 1 {
        value := u32(source[0]) << 16
        output: [4]u8
        output[0] = alphabet[int((value >> 18) & 63)]
        output[1] = alphabet[int((value >> 12) & 63)]
        output[2] = alphabet[64]
        output[3] = alphabet[64]
        return append_response_bytes(workspace, written, output[:])
    }
    value := u32(source[0]) << 16 | u32(source[1]) << 8
    output: [4]u8
    output[0] = alphabet[int((value >> 18) & 63)]
    output[1] = alphabet[int((value >> 12) & 63)]
    output[2] = alphabet[int((value >> 6) & 63)]
    output[3] = alphabet[64]
    return append_response_bytes(workspace, written, output[:])
}

// Format a clean MCP capture error with isError set.
format_capture_error :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    reply: protocol.Local_Reply,
    message: string) -> bool {
    written := 0
    if !append_response_text(workspace, &written, "{\"jsonrpc\":\"2.0\",\"id\":") ||
        !append_response_id(workspace, &written, request) ||
        !append_response_text(workspace, &written,
            ",\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"") ||
        !append_response_text(workspace, &written, message) ||
        !append_response_text(workspace, &written,
            "\"}],\"structuredContent\":{\"error\":\"capture_file_unavailable\",\"presented_frame\":") ||
        !format_append_u64(workspace, &written, reply.presented_frame) ||
        !append_response_text(workspace, &written,
            ",\"fixed_step\":") ||
        !format_append_u64(workspace, &written, reply.fixed_step) ||
        !append_response_text(workspace, &written,
            ",\"width\":") ||
        !format_append_u64(workspace, &written, u64(reply.width)) ||
        !append_response_text(workspace, &written,
            ",\"height\":") ||
        !format_append_u64(workspace, &written, u64(reply.height)) ||
        !append_response_text(workspace, &written,
            "},\"isError\":true}}\n") {
        return false
    }
    workspace.response_length = written
    return true
}
