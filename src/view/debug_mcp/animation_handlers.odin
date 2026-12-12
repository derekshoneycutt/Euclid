package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import bridgemodel "../../bridge/model"
import julia_host "../../bridge/host"
import uianimation "../ui/animation"
import viewmodel "../ui/model"
import uuid "core:encoding/uuid"

Animation_Resolution :: struct {
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface,
    ambiguous: bool,
    candidates: [8][128]u8,
    candidate_lengths: [8]int,
    candidate_count: int,
}

// Resolve stable UUID, PARENT/NAME, or an unambiguous bare leaf name.
handle_resolve_animation :: proc(
    state: ^core.Euclid_General_State,
    stable_id: ^uuid.Identifier,
    name: []u8,
    name_length: int) -> Animation_Resolution {
    result: Animation_Resolution
    if state == nil || state.julia_interface == nil {
        return result
    }
    if stable_id != nil {
        result.animation = julia_host.find_animation_by_stable_id(state, stable_id^)
        return result
    }
    if name_length <= 0 {
        return result
    }
    text := string(name[:name_length])
    return resolve_animation_text(state, text)
}

// Resolve exact PARENT/NAME or collect unambiguous bare-leaf matches.
resolve_animation_text :: proc(
    state: ^core.Euclid_General_State,
    text: string) -> Animation_Resolution {
    result: Animation_Resolution
    if state == nil || state.julia_interface == nil {
        return result
    }
    slash := inspect_text_find(text, '/')
    if slash >= 0 {
        return resolve_animation_parent_name(state, text[:slash], text[slash + 1:])
    }
    return resolve_animation_leaf(state, text)
}

// Resolve exact PARENT/NAME text.
resolve_animation_parent_name :: proc(
    state: ^core.Euclid_General_State,
    parent_text: string,
    leaf_text: string) -> Animation_Resolution {
    result: Animation_Resolution
    for node := state.julia_interface.animation_head;
        node != nil; node = node.next_in_registry {
        if node.node_kind == .Animation &&
            node.name == leaf_text && node.parent != nil &&
            node.parent.name == parent_text {
            result.animation = node
            return result
        }
    }
    return result
}

// Resolve a bare leaf name or build ambiguity candidates.
resolve_animation_leaf :: proc(
    state: ^core.Euclid_General_State,
    text: string) -> Animation_Resolution {
    result: Animation_Resolution
    for node := state.julia_interface.animation_head;
        node != nil; node = node.next_in_registry {
        if node.node_kind != .Animation || node.name != text {
            continue
        }
        if result.animation == nil {
            result.animation = node
        } else {
            result.ambiguous = true
            inspect_record_candidate(&result, node)
        }
        if result.candidate_count == 0 {
            inspect_record_candidate(&result, node)
        }
    }
    if result.ambiguous {
        result.animation = nil
    }
    return result
}

// Find one slash delimiter without allocating.
inspect_text_find :: proc(text: string, target: u8) -> int {
    for index in 0..<len(text) {
        if text[index] == target {
            return index
        }
    }
    return -1
}

// Retain up to eight PARENT/NAME ambiguous candidates.
inspect_record_candidate :: proc(
    result: ^Animation_Resolution,
    node: ^bridgemodel.Euclid_Julia_Animation_Interface) {
    if result.candidate_count >= len(result.candidates) {
        return
    }
    index := result.candidate_count
    length := inspect_animation_candidate_name(result.candidates[index][:], node)
    result.candidate_lengths[index] = length
    result.candidate_count += 1
}

// Copy PARENT/NAME into one fixed candidate buffer.
inspect_animation_candidate_name :: proc(
    destination: []u8,
    node: ^bridgemodel.Euclid_Julia_Animation_Interface) -> int {
    written := 0
    if node.parent != nil {
        written = inspect_copy_limited(destination, transmute([]u8)node.parent.name)
        if written < len(destination) {
            destination[written] = '/'
            written += 1
        }
    }
    remaining := len(destination) - written
    name := transmute([]u8)node.name
    if len(name) > remaining {
        name = name[:remaining]
    }
    copy(destination[written:], name)
    return written + len(name)
}

// Copy as much fixed text as one destination permits.
inspect_copy_limited :: proc(destination: []u8, source: []u8) -> int {
    length := len(source)
    if length > len(destination) {
        length = len(destination)
    }
    copy(destination[:length], source[:length])
    return length
}

// Admit one animation selection and return exact generation-qualified identity.
handle_select_animation :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Select_Animation,
    }
    resolution: Animation_Resolution
    stable_id_present := false
    for byte in request.stable_id {
        if byte != 0 {
            stable_id_present = true
            break
        }
    }
    if stable_id_present {
        stable_id := uuid.Identifier(request.stable_id)
        resolution = handle_resolve_animation(state, &stable_id, nil, 0)
    } else {
        name_length := int(request.query_length)
        if name_length > protocol.MAX_QUERY_BYTES {
            name_length = protocol.MAX_QUERY_BYTES
        }
        name_bytes: [protocol.MAX_QUERY_BYTES]u8
        for index in 0..<name_length {
            name_bytes[index] = request.query[index]
        }
        resolution = handle_resolve_animation(
            state, nil, name_bytes[:], name_length)
    }
    return animation_apply_selection(state, resolution, reply)
}

// Apply a resolved non-ambiguous animation selection.
animation_apply_selection :: proc(
    state: ^core.Euclid_General_State,
    resolution: Animation_Resolution,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    result := reply
    if resolution.ambiguous {
        result.error = .Ambiguous_Animation
        inspect_write_candidates(&result, resolution)
        return result
    }
    if resolution.animation == nil {
        result.error = .Not_Found
        result.detail = .Animation_Not_Found
        return result
    }
    if state == nil || state.julia_interface == nil ||
        state.julia_runtime_service == nil {
        result.error = .Unavailable
        result.detail = .State_Not_Ready
        return result
    }
    admission := julia_host.request_animation_selection(state, resolution.animation)
    if admission == .Deferred {
        result.error = .Busy
        result.detail = .Selection_Deferred
        return result
    }
    if admission != .Apply {
        result.error = .Unavailable
        result.detail = .Selection_Rejected
        return result
    }
    identity_id := state.julia_runtime_service.animation_generation + 1
    result.correlation = {
        kind = .Animation,
        id = identity_id,
        generation = identity_id,
    }
    return result
}

// Write up to eight PARENT/NAME candidates into fixed reply text.
inspect_write_candidates :: proc(
    reply: ^protocol.Local_Reply,
    resolution: Animation_Resolution) {
    inspect_text_append(reply, "candidates=")
    for index in 0..<resolution.candidate_count {
        if index > 0 {
            inspect_text_append(reply, ",")
        }
        length := resolution.candidate_lengths[index]
        candidate: [128]u8
        for byte_index in 0..<length {
            candidate[byte_index] = resolution.candidates[index][byte_index]
        }
        inspect_bytes_append(reply, "", candidate[:length])
    }
}

// Apply one display-owned playback/transport action.
handle_control_playback :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Control_Playback,
    }
    if state == nil || state.julia_runtime_service == nil {
        reply.error = .Unavailable
        reply.detail = .State_Not_Ready
        return reply
    }
    playback := &state.ui_runtime.playback
    reply.error, reply.detail = playback_apply_action(
        state, playback, request.playback_action)
    if reply.error != .None {
        return reply
    }
    service := state.julia_runtime_service
    reply.correlation = {
        kind = .Animation_Tick,
        id = service.animation_tick_sequence + 1,
        generation = service.animation_generation,
    }
    return reply
}

// Apply one bounded playback action and return its owner rejection.
// Pause and resume set construction state; requesting the current state is a no-op.
playback_apply_action :: proc(
    state: ^core.Euclid_General_State,
    playback: ^viewmodel.Ui_Playback_Control_State,
    action: protocol.Playback_Action) -> (protocol.Error_Code, protocol.Error_Detail) {
    switch action {
    case .Pause_Simulation:
        playback.simulation_paused = true
    case .Resume_Simulation:
        playback.simulation_paused = false
    case .Pause_Construction:
        return playback_set_construction_paused(state, playback, true)
    case .Resume_Construction:
        return playback_set_construction_paused(state, playback, false)
    case .Reset_Animation:
        playback.completion_failed = false
        uianimation.apply_animation_control_hit(state, {
            refresh_requested = true,
        })
    case .Show_Completed:
        return playback_show_completed(state, playback)
    }
    return .None, .None
}

// Toggle construction playback only when it differs from the requested state,
// through the same admission path as pointer, keyboard and scenario transport.
playback_set_construction_paused :: proc(
    state: ^core.Euclid_General_State,
    playback: ^viewmodel.Ui_Playback_Control_State,
    paused: bool) -> (protocol.Error_Code, protocol.Error_Detail) {
    playback.completion_failed = false
    if playback.construction_paused != paused {
        uianimation.apply_animation_control_hit(state, {
            toggle_pause_requested = true,
        })
    }
    if playback.completion_failed {
        return .Unavailable, .Transport_Rejected
    }
    return .None, .None
}

// Request the completed figure for paused, incomplete construction.
playback_show_completed :: proc(
    state: ^core.Euclid_General_State,
    playback: ^viewmodel.Ui_Playback_Control_State) -> (
        protocol.Error_Code, protocol.Error_Detail) {
    if !playback.construction_paused || playback.completed ||
        playback.completion_requested {
        return .Invalid_Argument, .Show_Completed_Not_Admissible
    }
    uianimation.apply_animation_control_hit(state, {
        cycle_speed_requested = true,
    })
    if !playback.completion_requested {
        return .Unavailable, .Show_Completed_Rejected
    }
    return .None, .None
}
