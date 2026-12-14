package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import particlemodel "../../particles/model"
import particles "../../particles"
import trace "../../evidence/trace"

// Admit emit, contact or kick through the bounded particle owners.
handle_control_dust :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Control_Dust,
    }
    state := owner.state
    if state == nil || state.simulation_executor == nil {
        reply.error = .Unavailable
        reply.detail = .Dust_Queue_Full
        return reply
    }
    switch request.dust_action {
    case .Emit:
        return handle_dust_emit(owner, request, reply)
    case .Contact:
        return handle_dust_contact(owner, request, reply)
    case .Kick:
        return handle_dust_kick(owner, reply)
    }
    reply.error = .Invalid_Argument
    reply.detail = .Dust_Action_Invalid
    return reply
}

// Admit one deterministic dust emission on the fixed particle queue.
handle_dust_emit :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    state := owner.state
    particle_system := &state.particle_system
    if request.dust_count == 0 ||
        request.dust_count > u32(particle_system.use_max_dust_particles) ||
        request.dust_x < 0 || request.dust_x > 1 ||
        request.dust_y < 0 || request.dust_y > 1 ||
        request.dust_radius < 0 || request.dust_radius > 1 {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Dust_Count_Invalid
        return result
    }
    executor := state.simulation_executor
    queue := &executor.particle_task.dust_emission_queue
    if queue.count >= particlemodel.SCENARIO_DUST_EMISSION_REQUEST_CAP {
        result := reply
        result.error = .Busy
        result.detail = .Dust_Queue_Full
        return result
    }
    owner.dust_identity_sequence += 1
    identity_id := owner.dust_identity_sequence
    queue.items[queue.count] = {
        distribution = particlemodel.Dust_Emission_Distribution(
            request.dust_distribution),
        count = request.dust_count,
        x = request.dust_x,
        y = request.dust_y,
        radius = request.dust_radius,
        seed = request.dust_seed,
        correlation = identity_id,
        generation = 1,
    }
    queue.count += 1
    result := reply
    result.correlation = {
        kind = trace.Correlation_Kind.Scenario_Action,
        id = identity_id,
        generation = 1,
    }
    return result
}

// Admit one ordinary bounded tool contact.
handle_dust_contact :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    state := owner.state
    if request.dust_x < 0 || request.dust_x > 1 ||
        request.dust_y < 0 || request.dust_y > 1 {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Dust_Coordinates_Invalid
        return result
    }
    accepted := particles.queue_dust_tool_contact(
        &state.particle_system, {
            endpoint = {request.dust_x, request.dust_y, 0},
            source = .Point,
        })
    if !accepted {
        result := reply
        result.error = .Busy
        result.detail = .Dust_Queue_Full
        return result
    }
    return reply
}

// Admit one bounded existing-dust kick.
handle_dust_kick :: proc(
    owner: ^Session_Owner,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    executor := owner.state.simulation_executor
    if executor.particle_task.scenario_dust_kick_requested {
        result := reply
        result.error = .Busy
        result.detail = .Dust_Queue_Full
        return result
    }
    executor.particle_task.scenario_dust_kick_requested = true
    return reply
}
