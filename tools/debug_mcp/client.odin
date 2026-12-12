package main

import protocol "../../src/debug_mcp/protocol"
import endpoint "../../src/debug_mcp/endpoint"
import "core:time"

// Connect lazily using an explicit endpoint or single live discovery result.
client_connect :: proc(workspace: ^Adapter_Workspace) -> bool {
    if workspace == nil {
        return false
    }
    if workspace.connected {
        return true
    }
    explicit := ""
    if workspace.endpoint_path_length > 0 {
        explicit = string(workspace.endpoint_path[:workspace.endpoint_path_length])
    }
    result: endpoint.Discovery_Result
    discover_error: endpoint.Endpoint_Error
    if len(explicit) > 0 {
        result, discover_error = endpoint.discover_single(explicit)
    } else {
        result, discover_error = endpoint.discover_single()
    }
    if discover_error != .None || result.kind != .Single || result.count != 1 {
        return false
    }
    path := string(result.paths[0][:int(result.path_lengths[0])])
    if endpoint.client_connect(&workspace.endpoint_client, path) != .None {
        return false
    }
    workspace.connected = true
    return true
}

// Reconnect once after Euclid closes or replaces the active endpoint.
client_reconnect :: proc(workspace: ^Adapter_Workspace) -> bool {
    if workspace == nil {
        return false
    }
    endpoint.client_close(&workspace.endpoint_client)
    workspace.connected = false
    return client_connect(workspace)
}

// Send one fixed binary request without blocking on display work.
client_begin_request :: proc(
    workspace: ^Adapter_Workspace,
    request: ^protocol.Local_Request) -> bool {
    if !workspace.connected && !client_connect(workspace) {
        return false
    }
    if endpoint.read_ready(workspace.endpoint_client.fd) && !client_reconnect(workspace) {
        return false
    }
    workspace.next_request_id += 1
    if workspace.next_request_id == 0 {
        workspace.next_request_id = 1
    }
    request.request_id = workspace.next_request_id
    frame_size, encode_ok := protocol.encode_request(workspace.ipc_tx[:], request^)
    if !encode_ok {
        return false
    }
    if endpoint.send_frame(workspace.endpoint_client.fd,
        workspace.ipc_tx[:frame_size]) != .None {
        client_close(workspace)
        return false
    }
    workspace.active_request_id = request.request_id
    workspace.request_started = time.tick_now()
    return true
}

// Discard a broken or idle IPC stream without replaying a mutation.
client_close :: proc(workspace: ^Adapter_Workspace) {
    endpoint.client_close(&workspace.endpoint_client)
    workspace.connected = false
}

// Receive and validate one reply for the exact in-flight wire identity.
client_receive_reply :: proc(
    workspace: ^Adapter_Workspace,
    request_id: u64) -> (protocol.Local_Reply, bool) {
    receive_size, receive_error := endpoint.recv_frame(
        workspace.endpoint_client.fd, workspace.ipc_rx[:])
    if receive_error != .None {
        client_close(workspace)
        return protocol.Local_Reply{}, false
    }
    decoded_reply, decode_ok := protocol.decode_reply(workspace.ipc_rx[:receive_size])
    if !decode_ok || decoded_reply.request_id != request_id {
        client_close(workspace)
        return protocol.Local_Reply{}, false
    }
    return decoded_reply, true
}

// Send a 20-byte cancellation frame for one in-flight adapter request.
client_cancel :: proc(
    workspace: ^Adapter_Workspace,
    request_id: u64) -> bool {
    if workspace == nil || !workspace.connected {
        return false
    }
    header: protocol.Wire_Header = {
        magic = protocol.WIRE_MAGIC,
        version = protocol.WIRE_VERSION,
        kind = .Cancel_Request,
        flags = 0,
        payload_bytes = 0,
        request_id = request_id,
    }
    written, encoded := protocol.encode_header(
        workspace.ipc_tx[:protocol.WIRE_HEADER_BYTES], header)
    if !encoded {
        return false
    }
    return endpoint.send_frame(
        workspace.endpoint_client.fd, workspace.ipc_tx[:written]) == .None
}
