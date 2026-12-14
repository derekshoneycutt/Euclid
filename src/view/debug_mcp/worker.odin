package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import endpoint "../../debug_mcp/endpoint"

import "core:sync"
import "core:thread"
import "core:time"

Owner_Wait_Action :: enum u8 {
    Continue,
    Shutdown,
    Disconnect,
    Cancelled,
    Ready,
}

Owner_Wait_Result :: struct {
    action: Owner_Wait_Action,
    reply: protocol.Local_Reply,
}

// Run the one bounded MCP I/O worker until shutdown or endpoint close.
owner_io_worker :: proc(worker: ^thread.Thread) {
    owner := (^Session_Owner)(worker.data)
    connection_id: u64
    client_fd: rawptr
    for {
        sync.mutex_lock(&owner.mutex)
        shutdown_requested := owner.shutdown_requested
        sync.mutex_unlock(&owner.mutex)
        if shutdown_requested {
            return
        }
        fd, accept_error := endpoint.server_accept(&owner.server, 100)
        if accept_error == .None {
            client_fd = fd
            connection_id += 1
            owner_io_connection(owner, client_fd, connection_id)
            client_fd = nil
            endpoint.server_release_active(&owner.server)
        }
    }
}

// Exchange frames for one admitted client until EOF or shutdown.
owner_io_connection :: proc(
    owner: ^Session_Owner,
    client_fd: rawptr,
    connection_id: u64) {
    for {
        if owner_io_shutdown(owner) {
            return
        }
        if !endpoint.read_ready(client_fd) {
            time.sleep(5 * time.Millisecond)
        } else if !owner_io_receive_one(owner, client_fd, connection_id) {
            return
        }
    }
}

// Report shutdown while I/O is admitted under the owner mutex.
owner_io_shutdown :: proc(owner: ^Session_Owner) -> bool {
    sync.mutex_lock(&owner.mutex)
    shutdown_requested := owner.shutdown_requested
    sync.mutex_unlock(&owner.mutex)
    return shutdown_requested
}

// Receive and admit one frame, returning false on EOF or disconnect.
owner_io_receive_one :: proc(
    owner: ^Session_Owner,
    client_fd: rawptr,
    connection_id: u64) -> bool {
    frame_size, receive_error := endpoint.recv_frame(client_fd, owner.rx_frame[:])
    if receive_error != .None {
        owner_disconnect(owner)
        return false
    }
    header, header_valid := protocol.decode_header(
        owner.rx_frame[:protocol.WIRE_HEADER_BYTES])
    if !header_valid {
        return true
    }
    if header.kind == .Cancel_Request {
        owner_cancel_request(owner, header.request_id)
        return true
    }
    if header.kind != .Request {
        return true
    }
    request, request_valid := protocol.decode_request(owner.rx_frame[:frame_size])
    if !request_valid {
        return true
    }
    if !owner_admit_request(owner, connection_id, request) {
        return true
    }
    return owner_wait_reply(owner, client_fd, connection_id, request.request_id)
}

// Wait for display reply publication and transmit one fenced reply.
owner_wait_reply :: proc(
    owner: ^Session_Owner,
    client_fd: rawptr,
    connection_id: u64,
    request_id: u64) -> bool {
    sync.mutex_lock(&owner.mutex)
    for {
        result := owner_wait_poll(owner, connection_id, request_id)
        switch result.action {
        case .Shutdown:
            sync.mutex_unlock(&owner.mutex)
            return false
        case .Disconnect:
            sync.mutex_unlock(&owner.mutex)
            owner_disconnect(owner)
            return false
        case .Cancelled, .Ready:
            sync.mutex_unlock(&owner.mutex)
            return owner_send_reply(owner, client_fd, result.reply)
        case .Continue:
            _ = sync.cond_wait_with_timeout(
                &owner.changed, &owner.mutex, time.Millisecond * 5)
            sync.mutex_unlock(&owner.mutex)
            if !owner_receive_cancellation(owner, client_fd) {
                owner_disconnect(owner)
                return false
            }
            sync.mutex_lock(&owner.mutex)
        }
    }
}

// Drain a cancellation frame while the single request is awaiting display work.
owner_receive_cancellation :: proc(owner: ^Session_Owner, client_fd: rawptr) -> bool {
    if !endpoint.read_ready(client_fd) {
        return true
    }
    size, err := endpoint.recv_frame(client_fd, owner.rx_frame[:])
    if err != .None {
        return false
    }
    header, valid := protocol.decode_header(owner.rx_frame[:size])
    if !valid || header.kind != .Cancel_Request || header.payload_bytes != 0 {
        return false
    }
    owner_cancel_request(owner, header.request_id)
    return true
}

// Poll one wait state under the owner mutex and return an owner-controlled action.
owner_wait_poll :: proc(
    owner: ^Session_Owner,
    connection_id: u64,
    request_id: u64) -> Owner_Wait_Result {
    if owner.shutdown_requested {
        return {
            action = .Shutdown,
        }
    }
    if owner.connection_id != connection_id ||
        owner.active_request_id != request_id {
        return {
            action = .Disconnect,
        }
    }
    if owner.cancel_requested {
        reply := owner_wait_cancel_reply(owner, request_id)
        return {
            action = .Cancelled,
            reply = reply,
        }
    }
    if owner.slot_state == .Reply_Ready {
        reply, ready := owner_wait_ready_reply(owner, connection_id, request_id)
        if ready {
            return {
                action = .Ready,
                reply = reply,
            }
        }
    }
    return {
        action = .Continue,
    }
}

// Reset a matching cancelled slot and form the cancelled reply.
owner_wait_cancel_reply :: proc(
    owner: ^Session_Owner,
    request_id: u64) -> protocol.Local_Reply {
    owner.slot_state = .Idle
    owner.cancel_requested = false
    owner.active_request_id = 0
    sync.cond_broadcast(&owner.changed)
    return {
        request_id = request_id,
        error = .Cancelled,
    }
}

// Claim a matching display reply while the owner mutex remains held.
owner_wait_ready_reply :: proc(
    owner: ^Session_Owner,
    connection_id: u64,
    request_id: u64) -> (protocol.Local_Reply, bool) {
    reply := owner.reply_slot
    if owner.connection_id != connection_id ||
        reply.request_id != request_id {
        return {}, false
    }
    owner.slot_state = .Idle
    owner.active_request_id = 0
    sync.cond_broadcast(&owner.changed)
    return reply, true
}

// Encode and send exactly one fenced reply for an active client.
owner_send_reply :: proc(
    owner: ^Session_Owner,
    client_fd: rawptr,
    reply: protocol.Local_Reply) -> bool {
    written, encoded := protocol.encode_reply(owner.tx_frame[:], reply)
    if !encoded {
        return false
    }
    return endpoint.send_frame(
        client_fd, owner.tx_frame[:written]) == .None
}

