#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import endpoint "../../debug_mcp/endpoint"
import core "../../core"
import evidence_session "../../evidence/session"
import trace "../../evidence/trace"
import bridgemodel "../../bridge/model"
import juliabridge "../../bridge/host"
import particlemodel "../../particles/model"
import julialib "../../../libs/julia/bindings"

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

// Verify runtime reload admission distinguishes unavailable, busy, in-progress, and success.
@(test)
debug_mcp_owner_reload_admission :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(interface)
    state.julia_interface = interface
    service := new(juliabridge.Julia_Runtime_Service, context.allocator)
    defer free(service)
    runtime_host_marker: u8 = 1
    state.julia_runtime_service = service
    service.runtime_host = cast(^julialib.jl_value_t) &runtime_host_marker
    service.runtime_generation = 8
    service.lifecycle = .Ready
    service.reload_state = .Idle

    reply := handle_reload_runtime(state)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect(t, service.reload_requested)
    testing.expect_value(t, reply.correlation.kind,
        trace.Correlation_Kind.Runtime_Request)
    testing.expect_value(t, reply.correlation.id, u64(9))
    testing.expect_value(t, reply.correlation.generation, u64(9))

    service.reload_requested = false
    service.reload_state = .Including
    reply = handle_reload_runtime(state)
    testing.expect_value(t, reply.error, protocol.Error_Code.Busy)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Reload_In_Progress)

    service.reload_state = .Idle
    service.lifecycle = .Starting
    reply = handle_reload_runtime(state)
    testing.expect_value(t, reply.error, protocol.Error_Code.Busy)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Reload_Busy)

    state.julia_runtime_service = nil
    reply = handle_reload_runtime(state)
    testing.expect_value(t, reply.error, protocol.Error_Code.Unavailable)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Reload_Unavailable)
}

// Verify Builder pointer samples are bounded by connection and Builder generation.
@(test)
debug_mcp_owner_builder_pointer_is_generation_bound :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(interface)
    builder_node := new(
        bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(builder_node)
    builder_node.name = "Builder"
    builder_node.node_kind = .Builder
    interface.selected_animation = builder_node
    state.julia_interface = interface
    state.builder.generation = 5
    state.ui_runtime.presentation.visible = true

    owner.state = state
    owner.connection_id = 3
    owner.display_connection_id = 3
    owner.active_request_id = 21
    owner.slot_state = .Pending_Display
    request: protocol.Local_Request = {
        request_id = 21,
        kind = .Builder_Pointer,
        builder_pointer_action = .Press,
        builder_pointer_fields = {.From},
        pointer_from_x = 0.25,
        pointer_from_y = 0.35,
    }
    testing.expect(t, owner_admit_builder_pointer(owner, request, state))
    testing.expect_value(t, owner.slot_state, Slot_State.Waiting_Async)

    state.builder.generation = 6
    sample, taken := owner_take_builder_pointer(owner, state)
    testing.expect(t, !taken)
    testing.expect_value(t, sample.request_id, u64(21))
    owner_finish_builder_pointer(owner, sample, false)
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
    testing.expect_value(t, owner.reply_slot.detail,
        protocol.Error_Detail.Builder_Gesture_Invalid)
}

// Compound clicks and drags remain asynchronous through their complete frame sequence.
@(test)
debug_mcp_owner_builder_click_and_drag_sequences :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)
    state := debug_mcp_owner_builder_pointer_fixture(owner)
    defer free(state)
    defer free(state.julia_interface.selected_animation)
    defer free(state.julia_interface)
    debug_mcp_owner_test_click(t, owner, state)
    debug_mcp_owner_test_drag(t, owner, state)
}

// Create one selected Builder state and attach it to the MCP owner.
debug_mcp_owner_builder_pointer_fixture :: proc(
    owner: ^Session_Owner) -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    builder_node := new(
        bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    builder_node.name = "Builder"
    builder_node.node_kind = .Builder
    interface.selected_animation = builder_node
    state.julia_interface = interface
    state.builder.generation = 8
    state.ui_runtime.presentation.visible = true
    owner.state = state
    owner.connection_id = 4
    owner.display_connection_id = 4
    return state
}

// Exercise one two-frame click through the owner state machine.
debug_mcp_owner_test_click :: proc(
    t: ^testing.T,
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State) {

    click: protocol.Local_Request = {
        request_id = 31,
        kind = .Builder_Pointer,
        builder_pointer_action = .Click,
        builder_pointer_fields = {.From},
        pointer_from_x = 0.25,
        pointer_from_y = 0.35,
    }
    owner.active_request_id = 31
    owner.slot_state = .Pending_Display
    testing.expect(t, owner_admit_builder_pointer(owner, click, state))
    first, taken := owner_take_builder_pointer(owner, state)
    testing.expect(t, taken)
    testing.expect_value(t, first.action, protocol.Builder_Pointer_Action.Press)
    owner_finish_builder_pointer(owner, first, true)
    testing.expect_value(t, owner.slot_state, Slot_State.Waiting_Async)
    second: Builder_Pointer_Sample
    second, taken = owner_take_builder_pointer(owner, state)
    testing.expect(t, taken)
    testing.expect_value(t, second.action, protocol.Builder_Pointer_Action.Release)
    owner_finish_builder_pointer(owner, second, true)
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
}

// Exercise one bounded four-hold drag through the owner state machine.
debug_mcp_owner_test_drag :: proc(
    t: ^testing.T,
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State) {
    drag: protocol.Local_Request = {
        request_id = 32,
        kind = .Builder_Pointer,
        builder_pointer_action = .Drag,
        builder_pointer_fields = {.From, .To, .Steps},
        pointer_from_x = 0.25,
        pointer_from_y = 0.35,
        pointer_to_x = 0.75,
        pointer_to_y = 0.35,
        pointer_steps = 4,
    }
    owner.active_request_id = 32
    owner.slot_state = .Pending_Display
    testing.expect(t, owner_admit_builder_pointer(owner, drag, state))
    press: Builder_Pointer_Sample
    taken: bool
    press, taken = owner_take_builder_pointer(owner, state)
    testing.expect(t, taken)
    testing.expect_value(t, press.action, protocol.Builder_Pointer_Action.Press)
    owner_finish_builder_pointer(owner, press, true)
    for hold_index in 1..=4 {
        hold, hold_taken := owner_take_builder_pointer(owner, state)
        testing.expect(t, hold_taken)
        testing.expect_value(t, hold.action, protocol.Builder_Pointer_Action.Hold)
        owner_finish_builder_pointer(owner, hold, true)
    }
    release: Builder_Pointer_Sample
    release, taken = owner_take_builder_pointer(owner, state)
    testing.expect(t, taken)
    testing.expect_value(t, release.action, protocol.Builder_Pointer_Action.Release)
    testing.expect_value(t, release.board_x, f32(0.75))
    owner_finish_builder_pointer(owner, release, true)
    testing.expect_value(t, owner.slot_state, Slot_State.Reply_Ready)
}

// Verify MCP dust emits, contacts and kicks use existing bounded particle queues.
@(test)
debug_mcp_owner_control_dust_admission :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    executor := new(core.Simulation_Executor, context.allocator)
    defer free(executor)
    state.simulation_executor = executor
    owner.state = state
    state.particle_system.use_max_dust_particles = 20000
    debug_mcp_owner_test_dust_emit(t, owner, executor)
    debug_mcp_owner_test_dust_contact(t, owner)
    debug_mcp_owner_test_dust_kick(t, owner, executor)
}

// Verify exact correlated emission queue contents.
debug_mcp_owner_test_dust_emit :: proc(
    t: ^testing.T,
    owner: ^Session_Owner,
    executor: ^core.Simulation_Executor) {

    emit: protocol.Local_Request = {
        dust_action = .Emit,
        dust_distribution = .Disc,
        dust_count = 20000,
        dust_x = 0.5,
        dust_y = 0.5,
        dust_radius = 0.04,
        dust_seed = 1,
    }
    reply := handle_control_dust(owner, emit)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, reply.correlation.kind,
        trace.Correlation_Kind.Scenario_Action)
    testing.expect_value(t, reply.correlation.id, u64(1))
    testing.expect_value(t, reply.correlation.generation, u64(1))
    testing.expect_value(t,
        executor.particle_task.dust_emission_queue.count, 1)
    request := executor.particle_task.dust_emission_queue.items[0]
    testing.expect_value(t, request.count, u32(20000))
    testing.expect_value(t, request.correlation, u64(1))
    testing.expect_value(t, request.generation, u64(1))

    second := emit
    reply = handle_control_dust(owner, second)
    testing.expect_value(t, reply.correlation.id, u64(2))
    testing.expect_value(t,
        executor.particle_task.dust_emission_queue.count, 2)
}

// Verify ordinary bounded dust contact admission.
debug_mcp_owner_test_dust_contact :: proc(
    t: ^testing.T,
    owner: ^Session_Owner) {

    contact: protocol.Local_Request = {
        dust_action = .Contact,
        dust_x = 0.25,
        dust_y = 0.75,
    }
    reply := handle_control_dust(owner, contact)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
}

// Verify kick admission and duplicate rejection.
debug_mcp_owner_test_dust_kick :: proc(
    t: ^testing.T,
    owner: ^Session_Owner,
    executor: ^core.Simulation_Executor) {

    kick: protocol.Local_Request = {
        dust_action = .Kick,
    }
    reply := handle_control_dust(owner, kick)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect(t, executor.particle_task.scenario_dust_kick_requested)
    reply = handle_control_dust(owner, kick)
    testing.expect_value(t, reply.error, protocol.Error_Code.Busy)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Dust_Queue_Full)
}

// Verify emit rejection at capacity and count bounds.
@(test)
debug_mcp_owner_control_dust_pressure :: proc(t: ^testing.T) {
    owner := owner_create()
    testing.expect(t, owner != nil)
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    executor := new(core.Simulation_Executor, context.allocator)
    defer free(executor)
    state.simulation_executor = executor
    state.particle_system.use_max_dust_particles = 20000
    owner.state = state
    queue := &executor.particle_task.dust_emission_queue
    queue.count = particlemodel.SCENARIO_DUST_EMISSION_REQUEST_CAP

    emit: protocol.Local_Request = {
        dust_action = .Emit,
        dust_distribution = .Grid,
        dust_count = 20000,
        dust_x = 0.5,
        dust_y = 0.5,
        dust_radius = 0.04,
    }
    reply := handle_control_dust(owner, emit)
    testing.expect_value(t, reply.error, protocol.Error_Code.Busy)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Dust_Queue_Full)

    emit.dust_count = 20001
    reply = handle_control_dust(owner, emit)
    testing.expect_value(t, reply.error, protocol.Error_Code.Invalid_Argument)
    testing.expect_value(t, reply.detail, protocol.Error_Detail.Dust_Count_Invalid)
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
