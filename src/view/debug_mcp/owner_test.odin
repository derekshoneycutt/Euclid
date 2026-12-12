#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import endpoint "../../debug_mcp/endpoint"
import core "../../core"
import evidence_session "../../evidence/session"
import trace "../../evidence/trace"

import "core:testing"
import "core:time"

// Verify evidence can be committed after quiescing IPC during runtime shutdown.
@(test)
debug_mcp_owner_retains_shutdown_evidence :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    evidence_session.session_attach_all_live_window(
        &state.evidence_session, &owner.live_window)
    owner_stop_worker(owner)
    ring: trace.Ring
    trace.ring_init(&ring, .Display)
    testing.expect(t, evidence_session.session_record(
        &state.evidence_session, &ring, {
            lane = .Lifecycle,
            kind = .Runtime_Shutdown_Complete,
        }))
    _ = evidence_session.session_accept_ring(&state.evidence_session, &ring)
    testing.expect_value(t, owner.live_window.count, 1)
}

// Verify one request moves through idle, pending, and reply-ready states.
@(test)
debug_mcp_owner_slot_handoff :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)

    request: protocol.Local_Request = {
        request_id = 7,
        kind = .Get_State,
    }
    testing.expect(t, owner_admit_request(owner, 1, request))
    testing.expect_value(t, owner.slot_state, Slot_State.Pending_Display)
    pending, taken := owner_take_pending(owner)
    testing.expect(t, taken)
    testing.expect_value(t, pending.request_id, u64(7))

    reply: protocol.Local_Reply = {
        tool = .Get_State,
        error = .Not_Ready,
    }
    testing.expect(t, owner_reply_immediate(owner, 7, reply))
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
    testing.expect_value(t, owner.reply_slot.request_id, u64(7))
}

// Verify cancellation and disconnect fence stale replies from the slot.
@(test)
debug_mcp_owner_cancel_and_disconnect :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)

    request: protocol.Local_Request = {
        request_id = 9,
        kind = .Wait_Event,
    }
    testing.expect(t, owner_admit_request(owner, 2, request))
    owner_cancel_request(owner, 9)
    testing.expect(t, owner.cancel_requested)

    owner_disconnect(owner)
    testing.expect_value(t, owner.slot_state, Slot_State.Idle)
    testing.expect_value(t, owner.connection_id, u64(3))
    testing.expect(t, !owner.cancel_requested)
}

// Verify server bind, wire request, display admission, and reply send.
@(test)
debug_mcp_owner_connect_request_reply :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)
    testing.expect(t, owner_start_worker(owner))

    client: endpoint.Client
    path := string(owner.server.path[:int(owner.server.path_length)])
    testing.expect_value(t,
        endpoint.client_connect(&client, path), endpoint.Endpoint_Error.None)
    defer endpoint.client_close(&client)

    request: protocol.Local_Request = {
        request_id = 11,
        kind = .Get_State,
    }
    buffer: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REQUEST_BYTES]u8
    sent, encoded := protocol.encode_request(buffer[:], request)
    testing.expect(t, encoded)
    testing.expect_value(t,
        endpoint.send_frame(client.fd, buffer[:sent]), endpoint.Endpoint_Error.None)

    pending_request: protocol.Local_Request
    taken := false
    for _ in 0..<100 {
        pending_request, taken = owner_take_pending(owner)
        if taken {
            break
        }
        time.sleep(time.Millisecond)
    }
    testing.expect(t, taken)
    testing.expect_value(t, pending_request.request_id, u64(11))
    testing.expect(t, owner_reply_immediate(owner, 11, {
        tool = .Get_State,
        error = .Not_Ready,
    }))

    reply_buffer: [protocol.MAX_WIRE_REPLY_BYTES]u8
    received, receive_error := endpoint.recv_frame(client.fd, reply_buffer[:])
    testing.expect_value(t, receive_error, endpoint.Endpoint_Error.None)
    reply, decoded := protocol.decode_reply(reply_buffer[:received])
    testing.expect(t, decoded)
    testing.expect_value(t, reply.request_id, u64(11))
    testing.expect_value(t, reply.error, protocol.Error_Code.Not_Ready)
}
