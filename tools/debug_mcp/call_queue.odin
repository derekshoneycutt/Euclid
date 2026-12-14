package main

import protocol "../../src/debug_mcp/protocol"

// Admit one MCP tools/call: reject invalid params as JSON-RPC errors, otherwise
// start it on the idle IPC slot or queue it behind the in-flight call.
handle_tools_call :: proc(
    workspace: ^Adapter_Workspace,
    request: ^Json_Rpc_Request) -> bool {
    workspace.response_length = 0
    wire: protocol.Local_Request
    built := build_tool_request(request.params, &wire)
    switch built.status {
    case .Unknown_Tool:
        return format_rpc_error(workspace, request, "Unknown tool: ",
            built.name[:built.name_length])
    case .Invalid_Params:
        return format_rpc_error(workspace, request, "Invalid arguments: ",
            transmute([]u8)built.message)
    case .Built:
    }
    call: Queued_Call = {
        rpc = request^,
        wire = wire,
    }
    call.rpc.params = nil
    if workspace.active_request_id == 0 {
        return adapter_start_call(workspace, &call)
    }
    if workspace.queue_count == ADAPTER_QUEUE_CAPACITY {
        return format_tool_reply(workspace, &call.rpc, {
            tool = wire.kind,
            error = .Busy,
            detail = .Request_In_Flight,
        })
    }
    tail := (workspace.queue_head + workspace.queue_count) % ADAPTER_QUEUE_CAPACITY
    workspace.call_queue[tail] = call
    workspace.queue_count += 1
    return true
}

// Send one call on the idle IPC slot, or format its unavailable reply.
adapter_start_call :: proc(workspace: ^Adapter_Workspace, call: ^Queued_Call) -> bool {
    if !client_begin_request(workspace, &call.wire) {
        return format_tool_reply(workspace, &call.rpc, {
            tool = call.wire.kind,
            error = .Unavailable,
        })
    }
    workspace.pending_rpc = call.rpc
    workspace.pending_tool = call.wire.kind
    workspace.active_cancelled = false
    workspace.response_length = 0
    return true
}

// Start queued calls in order until one is in flight; write each immediate failure.
adapter_start_queued :: proc(workspace: ^Adapter_Workspace) -> bool {
    for workspace.active_request_id == 0 && workspace.queue_count > 0 {
        call := workspace.call_queue[workspace.queue_head]
        workspace.queue_head = (workspace.queue_head + 1) % ADAPTER_QUEUE_CAPACITY
        workspace.queue_count -= 1
        if !adapter_start_call(workspace, &call) {
            return false
        }
        if workspace.response_length > 0 && !write_stdout_response(workspace) {
            return false
        }
    }
    return true
}

// Cancel the in-flight or queued call with one JSON-RPC ID. Per MCP, a cancelled
// request receives no response; the in-flight IPC reply is drained and discarded.
handle_cancel_notification :: proc(
    workspace: ^Adapter_Workspace,
    input: []u8) -> bool {
    token := jsonrpc_member(input, "requestId")
    id: [128]u8
    length, valid := jsonrpc_decode_id(token, id[:])
    if !valid {
        return true
    }
    is_string := token.kind == .String
    if workspace.active_request_id != 0 && !workspace.active_cancelled &&
        rpc_id_matches(&workspace.pending_rpc, id[:length], is_string) {
        workspace.active_cancelled = true
        return client_cancel(workspace, workspace.active_request_id)
    }
    for offset in 0..<workspace.queue_count {
        index := (workspace.queue_head + offset) % ADAPTER_QUEUE_CAPACITY
        if rpc_id_matches(&workspace.call_queue[index].rpc, id[:length], is_string) {
            queue_remove(workspace, offset)
            return true
        }
    }
    return true
}

// Return whether one retained JSON-RPC request has exactly this ID.
rpc_id_matches :: proc(rpc: ^Json_Rpc_Request, id: []u8, is_string: bool) -> bool {
    return rpc.id_present && rpc.id_is_string == is_string &&
        string(rpc.id[:rpc.id_length]) == string(id)
}

// Remove one queued call by its offset from the head, preserving order.
queue_remove :: proc(workspace: ^Adapter_Workspace, offset: int) {
    for index in offset..<workspace.queue_count - 1 {
        to := (workspace.queue_head + index) % ADAPTER_QUEUE_CAPACITY
        from := (workspace.queue_head + index + 1) % ADAPTER_QUEUE_CAPACITY
        workspace.call_queue[to] = workspace.call_queue[from]
    }
    workspace.queue_count -= 1
}
