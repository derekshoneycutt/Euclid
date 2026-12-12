package main

import "core:os"
import "core:fmt"
import "core:time"
import endpoint "../../src/debug_mcp/endpoint"
import protocol "../../src/debug_mcp/protocol"

ADAPTER_LINE_MAX_BYTES :: 64 * 1024

// Parse adapter-only flags before opening the stdio loop.
parse_adapter_args :: proc(workspace: ^Adapter_Workspace) {
    for arg in os.args[1:] {
        if arg == "--help" {
            fmt.println("euclid_mcp [--endpoint=PATH]")
            os.exit(0)
        }
        prefix := "--endpoint="
        if len(arg) > len(prefix) && arg[:len(prefix)] == prefix {
            workspace.endpoint_path_length = copy(
                workspace.endpoint_path[:], transmute([]u8)arg[len(prefix):])
        }
    }
}

// Allocate the one fixed adapter workspace at process startup.
main :: proc() {
    workspace: ^Adapter_Workspace = new(
        Adapter_Workspace, context.allocator)
    if workspace == nil {
        fmt.eprintln("euclid_mcp: workspace allocation failed")
        os.exit(1)
    }
    parse_adapter_args(workspace)
    code := run_stdio_loop(workspace)
    client_close(workspace)
    free(workspace)
    os.exit(code)
}

// Find the first newline in a bounded stdin workspace.
bounded_stdin_line :: proc(input: []u8) -> int {
    for index in 0..<len(input) {
        if input[index] == '\n' {
            return index
        }
    }
    return -1
}

// Append bounded raw bytes to the fixed stdout response buffer.
append_response_bytes :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    bytes: []u8) -> bool {
    if written^ + len(bytes) > len(workspace.stdout_json) {
        return false
    }
    copy(workspace.stdout_json[written^:], bytes)
    written^ += len(bytes)
    return true
}

// Append bounded text to the fixed stdout response buffer.
append_response_text :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    text: string) -> bool {
    return append_response_bytes(workspace, written, transmute([]u8)text)
}

// Preserve the request ID shape in a formatted JSON-RPC response.
append_response_id :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    request: ^Json_Rpc_Request) -> bool {
    if !request.id_present {
        return append_response_text(workspace, written, "null")
    }
    if request.id_is_string {
        return format_append_reply_text(
            workspace, written, request.id[:request.id_length])
    }
    return append_response_bytes(workspace, written, request.id[:request.id_length])
}

// Format one local 4A result payload for initialize, ping, or tools/list.
append_local_result :: proc(
    workspace: ^Adapter_Workspace,
    written: ^int,
    method: string,
    request: ^Json_Rpc_Request) -> bool {
    if method == "initialize" {
        protocol := "2025-11-25"
        if request.protocol_length > 0 &&
            string(request.protocol[:request.protocol_length]) == "2024-11-05" {
            protocol = "2024-11-05"
        }
        if !append_response_text(workspace, written, "{\"protocolVersion\":\"") ||
            !append_response_text(workspace, written, protocol) ||
            !append_response_text(workspace, written,
                "\",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"euclid_mcp\",\"version\":\"1\"}}") {
            return false
        }
        return true
    }
    if method == "ping" {
        return append_response_text(workspace, written, "{}")
    }
    if method == "tools/list" {
        return append_tools_list(workspace, written)
    }
    return false
}

// Format one complete newline-delimited local JSON-RPC response.
format_local_response :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request,
    method: string) -> bool {
    written := 0
    if method == "notifications/initialized" {
        return true
    }
    if !append_response_text(workspace, &written, "{\"jsonrpc\":\"2.0\",\"id\":") ||
        !append_response_id(workspace, &written, request) {
        return false
    }
    if method != "initialize" &&
        method != "ping" &&
        method != "tools/list" {
        if !append_response_text(workspace, &written,
            ",\"error\":{\"code\":-32601,\"message\":\"Method not found\"}}") {
            return false
        }
    } else if !append_response_text(workspace, &written, ",\"result\":") ||
        !append_local_result(workspace, &written, method, request) ||
        !append_response_text(workspace, &written, "}") {
        return false
    }
    newline: []u8 = {'\n'}
    if !append_response_bytes(workspace, &written, newline) {
        return false
    }
    workspace.response_length = written
    return true
}

// Serve stdio and the single in-flight IPC request without blocking on display work.
run_stdio_loop :: proc(workspace: ^Adapter_Workspace) -> int {
    count := 0
    input_closed := false
    for count < len(workspace.stdin_buffer) {
        if !service_ipc_reply(workspace) {
            return 1
        }
        pending := workspace.active_request_id != 0
        if input_closed || (pending && !stdin_read_ready()) {
            if !pending {
                return 0
            }
            time.sleep(5 * time.Millisecond)
            continue
        }
        size, error := os.read(os.stdin, workspace.stdin_buffer[count:])
        count = consume_stdin_lines(workspace, count + size)
        if error == .EOF || (size == 0 && error == nil) {
            input_closed = true
        } else if error != nil {
            fmt.eprintln("euclid_mcp: stdin read failed")
            return 1
        }
    }
    fmt.eprintln("euclid_mcp: oversized stdin line")
    return 2
}

// Handle complete lines and preserve the partial line at the start of the buffer.
consume_stdin_lines :: proc(workspace: ^Adapter_Workspace, count: int) -> int {
    remaining := count
    for {
        newline := bounded_stdin_line(workspace.stdin_buffer[:remaining])
        if newline < 0 {
            return remaining
        }
        if !handle_stdin_line(workspace, workspace.stdin_buffer[:newline]) {
            fmt.eprintln("euclid_mcp: invalid JSON-RPC message or stdout write failure")
        }
        copy(workspace.stdin_buffer[:], workspace.stdin_buffer[newline + 1:remaining])
        remaining -= newline + 1
    }
}

// Complete the active MCP call on a reply, transport failure, or hard deadline.
service_ipc_reply :: proc(workspace: ^Adapter_Workspace) -> bool {
    id := workspace.active_request_id
    if id == 0 {
        return true
    }
    reply: protocol.Local_Reply
    if endpoint.read_ready(workspace.endpoint_client.fd) {
        decoded, ok := client_receive_reply(workspace, id)
        if ok {
            reply = decoded
        } else {
            reply.error = .Unavailable
        }
    } else if time.tick_since(workspace.request_started) >= 65 * time.Second {
        client_close(workspace)
        reply.error = .Unavailable
    } else {
        return true
    }
    workspace.active_request_id = 0
    cancelled := workspace.active_cancelled
    workspace.active_cancelled = false
    request := &workspace.pending_rpc
    formatted := false
    // Capture formatting also consumes the private PNG, so it runs even when cancelled.
    if workspace.pending_tool == .Capture_Screenshot && reply.error == .None {
        formatted = format_capture_reply(workspace, request, &reply)
    } else {
        formatted = format_tool_reply(workspace, request, reply)
    }
    if !formatted || (!cancelled && !write_stdout_response(workspace)) {
        return false
    }
    workspace.response_length = 0
    return adapter_start_queued(workspace)
}

// Handle one parsed JSON-RPC 4A metadata request locally.
handle_stdin_line :: proc(
    workspace: ^Adapter_Workspace,
    line: []u8) -> bool {
    trimmed := line
    if len(line) > 0 && line[len(line) - 1] == '\r' {
        trimmed = line[:len(line) - 1]
    }
    if len(trimmed) == 0 || len(trimmed) > ADAPTER_STDIN_CAPACITY {
        return false
    }
    request: Json_Rpc_Request
    if !jsonrpc_parse_request(trimmed, &request) {
        return false
    }
    method := string(request.method[:request.method_length])
    if method == "notifications/initialized" {
        return true
    }
    if method == "notifications/cancelled" {
        return handle_cancel_notification(workspace, request.params)
    }
    if method == "tools/call" {
        return handle_tools_call_line(workspace, &request)
    }
    if !format_local_response(workspace, &request, method) {
        return false
    }
    return write_stdout_response(workspace)
}

// Translate and write one tools/call response.
handle_tools_call_line :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request) -> bool {
    if !handle_tools_call(workspace, request) {
        return false
    }
    return workspace.response_length == 0 || write_stdout_response(workspace)
}

// Write the fixed response buffer once to stdout.
write_stdout_response :: proc(workspace: ^Adapter_Workspace) -> bool {
    written, error := os.write(os.stdout,
        workspace.stdout_json[:workspace.response_length])
    return error == nil && written == workspace.response_length
}
