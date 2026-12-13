package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import juliabridge "../../bridge/host"
import trace "../../evidence/trace"

// Admit one ordinary runtime reload and return its host-generation correlation.
handle_reload_runtime :: proc(
    state: ^core.Euclid_General_State) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Reload_Runtime,
    }
    if state == nil || state.julia_runtime_service == nil ||
        state.julia_runtime_service.runtime_host == nil {
        reply.error = .Unavailable
        reply.detail = .Reload_Unavailable
        return reply
    }
    service := state.julia_runtime_service
    if service.lifecycle == .Starting ||
        service.lifecycle == .Shutdown_Requested ||
        service.lifecycle == .Stopped {
        reply.error = .Busy
        reply.detail = .Reload_Busy
        return reply
    }
    if service.lifecycle != .Ready {
        reply.error = .Unavailable
        reply.detail = .Reload_Unavailable
        return reply
    }
    if service.reload_state != .Idle ||
        service.reload_requested ||
        juliabridge.animation_lifecycle_work_pending(state) {
        reply.error = .Busy
        reply.detail = .Reload_In_Progress
        return reply
    }
    service.reload_requested = true
    target_generation := service.runtime_generation + 1
    reply.correlation = {
        kind = trace.Correlation_Kind.Runtime_Request,
        id = target_generation,
        generation = target_generation,
    }
    return reply
}
