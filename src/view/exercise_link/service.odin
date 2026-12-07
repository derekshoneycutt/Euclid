package exercise_link

import bridge_exercise "../../bridge/exercise"

import bridge "../../bridge/host"
import bridgemodel "../../bridge/model"
import core "../../core"
import contentdata "../../core/content"
import exerciseheader "../../core/exercise_header"
import viewmodel "../ui/model"
import userdata "../../persistence/userdata"
import termhyperlink "../../terminal/hyperlink"
import terminalview "../terminal"

import "core:encoding/uuid"
import "core:log"
import "core:sync"

// Resolve an internal link through its owning database before changing the attempt.
exercise_link_activate :: proc(
    state: ^core.Euclid_General_State, uri: string,
    destination := exerciseheader.Link_Destination.Terminal,
    dynview_origin := false) -> bool {
    target, valid := termhyperlink.hyperlink_exercise_target_parse(uri)
    if !valid ||
        (destination != .Terminal && destination != .Builder) ||
        !exercise_link_source_is_current(state) {
        if dynview_origin {
            terminal_exercise_link_report(state, "Exercise link is not current.", true)
        }
        return false
    }
    source_animation := state^.julia_interface^.selected_animation
    exercise_link_cancel(state, "")
    state^.ui_runtime.exercise_link_failure_generation = 0
    request_id := bridgemodel.exercise_header_request_next(
        &state^.julia_runtime_service.exercise_header_request_sequence)
    bridgemodel.exercise_header_invalidate_requests(
        &state^.julia_runtime_service.exercise_header_request_sequence,
        &state^.exercise_header.last_request_id)
    generation := state^.julia_runtime_service.animation_generation if
        dynview_origin else u64(0)
    token, queued := terminal_exercise_link_queue_resolution(state, target, generation)
    if !queued {
        terminal_exercise_link_report(
            state, "Exercise link could not be resolved.", dynview_origin)
        return false
    }
    source_id: [36]u8
    _ = uuid.to_string(source_animation^.stable_id, source_id[:])
    state^.exercise_link = {
        phase = .Resolving,
        destination = destination,
        dynview_origin = dynview_origin,
        user_namespace = target.user_namespace,
        token = token,
        source_runtime_generation = state^.julia_runtime_service.runtime_generation,
        source_animation_generation = state^.julia_runtime_service.animation_generation,
        source_animation_id = source_id,
        header_request_id = request_id,
    }
    return true
}

// Require a live runtime whose loaded animation matches the current selection.
exercise_link_source_is_current :: proc(state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.julia_runtime_service == nil ||
        state^.julia_interface == nil {
        return false
    }
    interface := state^.julia_interface
    return interface^.selected_animation != nil &&
        interface^.current_animation == interface^.selected_animation
}

// Queue one alias or UUID resolution using the selected namespace's existing owner.
terminal_exercise_link_queue_resolution :: proc(
    state: ^core.Euclid_General_State,
    target: termhyperlink.Exercise_Link_Target, generation: u64) -> (u64, bool) {
    target_identity := target.identity
    identity := string(target_identity[:target.identity_byte_count])
    if target.user_namespace {
        return terminal_exercise_link_queue_user(
            state, target, userdata.User_Exercise_Operation.Read_Reference,
            userdata.User_Exercise_Operation.Read_Identity, generation)
    }
    kind := contentdata.Exercise_Query_Kind.Resolve_Alias
    if target.uuid_identity {
        kind = .Resolve_Uuid
    }
    query, valid := contentdata.exercise_query_request_make(
        0, kind, "", identity, {})
    if !valid {
        return 0, false
    }
    token: u64
    accepted := bridge_exercise.enqueue_exercise_query(
        state, query, false, &token, generation) == bridgemodel.BRIDGE_STATUS_OK
    return token, accepted
}

// Queue one bounded user-store identity or reference read.
terminal_exercise_link_queue_user :: proc(
    state: ^core.Euclid_General_State, target: termhyperlink.Exercise_Link_Target,
    reference_operation: userdata.User_Exercise_Operation,
    identity_operation: userdata.User_Exercise_Operation,
    generation: u64) -> (u64, bool) {
    target_identity := target.identity
    task: userdata.User_Exercise_Task = {}
    if target.uuid_identity {
        identity, failure := uuid.read(
            string(target_identity[:target.identity_byte_count]))
        if failure != .None {
            return 0, false
        }
        task.operation = identity_operation
        task.identity = identity
    } else {
        task.operation = reference_operation
        task.reference_length = u8(target.identity_byte_count)
        copy(task.reference[:], target_identity[:target.identity_byte_count])
    }
    token: u64
    accepted := bridge_exercise.enqueue_user_exercise_operation(
        state, task, false, &token, generation) == bridgemodel.BRIDGE_STATUS_OK
    return token, accepted
}

// Advance resolution and fresh-session loading without borrowing destination storage.
exercise_link_service :: proc(state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    if link^.phase == .Idle {
        return
    }
    if link^.phase == .Awaiting_Inspection_Return {
        terminal_exercise_link_observe_inspection_return(state)
        if link^.phase == .Awaiting_Inspection_Return {
            return
        }
    }
    if !terminal_exercise_link_intent_is_current(state) {
        exercise_link_cancel(state, "Exercise link cancelled.")
        return
    }
    if link^.phase == .Resolving {
        terminal_exercise_link_service_resolution(state)
    }
    if link^.phase == .Awaiting_Reset {
        terminal_exercise_link_observe_reset(state)
    }
    if link^.phase == .Awaiting_Ready {
        terminal_exercise_link_observe_ready(state)
    }
    if link^.phase == .Reading {
        terminal_exercise_link_service_read(state)
    }
}

// Reject pending link work after navigation or a newer header request.
terminal_exercise_link_intent_is_current :: proc(
    state: ^core.Euclid_General_State) -> bool {
    link := &state^.exercise_link
    service := state^.julia_runtime_service
    if service == nil || state^.julia_interface == nil ||
        service^.runtime_generation != link^.source_runtime_generation ||
        bridgemodel.exercise_header_request_latest(
        &service^.exercise_header_request_sequence) != link^.header_request_id {
        return false
    }
    selected := state^.julia_interface^.selected_animation
    if link^.phase == .Resolving {
        if selected == nil || state^.julia_interface^.current_animation != selected {
            return false
        }
        source_id: [36]u8
        _ = uuid.to_string(selected^.stable_id, source_id[:])
        return source_id == link^.source_animation_id &&
            service^.animation_generation == link^.source_animation_generation
    }
    if selected == nil {
        return false
    }
    if link^.destination == .Builder {
        return selected^.node_kind == .Builder &&
            (link^.phase == .Awaiting_Reset ||
             service^.animation_generation == link^.destination_generation)
    }
    return selected^.name == bridge.TERMINAL_ANIMATION_NAME
}

// Consume the completed namespace resolution and request the chosen destination.
terminal_exercise_link_service_resolution :: proc(
    state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    identity, ready := terminal_exercise_link_take_resolution(state)
    if !ready {
        return
    }
    if !contentdata.exercise_uuid_is_valid(string(identity[:])) {
        exercise_link_cancel(state, "Exercise link target is unavailable.")
        return
    }
    link^.identity = identity
    destination := terminal_exercise_link_find_destination(state, link^.destination)
    if destination == nil {
        exercise_link_cancel(state, "Exercise destination is unavailable.")
        return
    }
    admission := bridge.request_animation_selection(state, destination)
    if admission == .Rejected {
        exercise_link_cancel(state, "Exercise destination is unavailable.")
        return
    }
    link^.destination_animation_id = destination^.stable_id
    if admission == .Deferred {
        link^.phase = .Awaiting_Inspection_Return
        return
    }
    link^.phase = .Awaiting_Reset
    if destination == state^.julia_interface^.current_animation {
        state^.julia_interface^.pending_animation_reset = true
    }
}

// Continue a link only when its copied destination was the selection that returned.
terminal_exercise_link_observe_inspection_return :: proc(
    state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    service := state^.julia_runtime_service
    if service == nil || state^.julia_interface == nil ||
       service^.runtime_generation != link^.source_runtime_generation ||
       bridgemodel.exercise_header_request_latest(
            &service^.exercise_header_request_sequence) != link^.header_request_id {
        exercise_link_cancel(state, "Exercise link cancelled.")
        return
    }
    selected := state^.julia_interface^.selected_animation
    if terminal_exercise_link_destination_is_selected(selected, link) {
        link^.phase = .Awaiting_Reset
        if selected == state^.julia_interface^.current_animation {
            state^.julia_interface^.pending_animation_reset = true
        }
        return
    }
    if !terminal_exercise_link_inspection_source_is_current(
        state, link, service, selected) {
        exercise_link_cancel(state, "Exercise link cancelled.")
        return
    }
    if terminal_exercise_link_return_continuation_matches(state, link) {
        return
    }
    if terminal_exercise_link_cancel_superseded_return(state) {
        return
    }
    if !viewmodel.inspection_view_return_ready(
        &state^.ui_runtime.inspection_view, &state^.iso_scale) {
        return
    }
    exercise_link_cancel(state, "Exercise destination was not selected.")
}

// Cancel a link whose pending return now belongs to another action.
terminal_exercise_link_cancel_superseded_return :: proc(
    state: ^core.Euclid_General_State) -> bool {
    inspection_view := &state^.ui_runtime.inspection_view
    if !inspection_view^.return_active && !inspection_view^.return_requested {
        return false
    }
    exercise_link_cancel(state, "Exercise destination was superseded.")
    return true
}

// Compare the selected animation with the link's copied destination identity.
terminal_exercise_link_destination_is_selected :: #force_inline proc(
    selected: ^bridgemodel.Euclid_Julia_Animation_Interface,
    link: ^exerciseheader.Link_State) -> bool {
    return selected != nil &&
        selected^.stable_id == link^.destination_animation_id
}

// Revalidate the source animation generation while a link awaits return.
terminal_exercise_link_inspection_source_is_current :: proc(
    state: ^core.Euclid_General_State,
    link: ^exerciseheader.Link_State,
    service: ^bridgemodel.Julia_Runtime_Service,
    selected: ^bridgemodel.Euclid_Julia_Animation_Interface) -> bool {
    if selected == nil || selected != state^.julia_interface^.current_animation ||
       service^.animation_generation != link^.source_animation_generation {
        return false
    }
    source_id: [36]u8
    _ = uuid.to_string(selected^.stable_id, source_id[:])
    return source_id == link^.source_animation_id
}

// Keep waiting only while the link owns the latest deferred destination.
terminal_exercise_link_return_continuation_matches :: proc(
    state: ^core.Euclid_General_State,
    link: ^exerciseheader.Link_State) -> bool {
    continuation := state^.ui_runtime.inspection_view.continuation
    return continuation.kind == .Select_Animation &&
        continuation.animation_id == link^.destination_animation_id
}

// Find a registered destination using its internal identity.
terminal_exercise_link_find_destination :: proc(
    state: ^core.Euclid_General_State,
    destination: exerciseheader.Link_Destination) ->
        ^bridgemodel.Euclid_Julia_Animation_Interface {
    if state == nil || state^.julia_interface == nil {
        return nil
    }
    for animation := state^.julia_interface^.animation_head; animation != nil;
        animation = animation^.next_in_registry {
        if destination == .Terminal &&
           animation^.name == bridge.TERMINAL_ANIMATION_NAME ||
           destination == .Builder && animation^.node_kind == .Builder {
            return animation
        }
    }
    return nil
}

// Observe the committed generation change before waiting for a ready session.
terminal_exercise_link_observe_reset :: proc(
    state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    if link^.destination == .Builder {
        terminal_exercise_link_observe_builder(state)
        return
    }
    if !state^.terminal.initialized ||
        state^.terminal.animation_generation == link^.source_animation_generation {
        return
    }
    link^.destination_generation = state^.terminal.animation_generation
    link^.phase = .Awaiting_Ready
}

// Wait for Builder's committed native generation before loading its instructions.
terminal_exercise_link_observe_builder :: proc(state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    service := state^.julia_runtime_service
    if state^.julia_interface^.current_animation !=
        state^.julia_interface^.selected_animation ||
        service^.animation_generation == link^.source_animation_generation ||
        state^.builder.generation == 0 {
        return
    }
    link^.destination_generation = service^.animation_generation
    link^.phase = .Awaiting_Ready
}

// Start the second identity read after the destination is ready.
terminal_exercise_link_observe_ready :: proc(
    state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    if link^.destination == .Builder {
        if !terminal_exercise_link_queue_read(state) {
            exercise_link_cancel(state, "Exercise link could not be loaded.")
        }
        return
    }
    term := &state^.terminal
    if !term^.initialized || term^.animation_generation != link^.destination_generation {
        return
    }
    if !term^.julia_session_ready {
        return
    }
    if !terminal_exercise_link_queue_read(state) {
        exercise_link_cancel(state, "Exercise link could not be loaded.")
    }
}

// Queue the post-reset UUID read through the established content or user-store path.
terminal_exercise_link_queue_read :: proc(
    state: ^core.Euclid_General_State) -> bool {
    link := &state^.exercise_link
    if link^.user_namespace {
        return terminal_exercise_link_queue_user_read(state)
    }
    identity := string(link^.identity[:])
    query, valid := contentdata.exercise_query_request_make(
        0, .Read_Uuid, "", identity, {})
    if !valid {
        return false
    }
    token: u64
    if bridge_exercise.enqueue_exercise_query(
        state, query, true, &token, link^.destination_generation) !=
        bridgemodel.BRIDGE_STATUS_OK {
        return false
    }
    link^.token = token
    link^.phase = .Reading
    sync.mutex_lock(&state^.julia_runtime_service.exercise_operation.mutex)
    link^.header_request_id =
        state^.julia_runtime_service.exercise_operation.intent.header_request_id
    sync.mutex_unlock(&state^.julia_runtime_service.exercise_operation.mutex)
    return true
}

// Queue a post-reset user-store identity read through its joined worker lane.
terminal_exercise_link_queue_user_read :: proc(
    state: ^core.Euclid_General_State) -> bool {
    link := &state^.exercise_link
    identity, failure := uuid.read(string(link^.identity[:]))
    if failure != .None {
        return false
    }
    task: userdata.User_Exercise_Task = {
        operation = .Read_Identity,
        identity = identity,
    }
    token: u64
    if bridge_exercise.enqueue_user_exercise_operation(
        state, task, true, &token, link^.destination_generation) !=
        bridgemodel.BRIDGE_STATUS_OK {
        return false
    }
    link^.token = token
    link^.phase = .Reading
    sync.mutex_lock(&state^.julia_runtime_service.user_exercise_operation.mutex)
    link^.header_request_id =
        state^.julia_runtime_service.user_exercise_operation.intent.header_request_id
    sync.mutex_unlock(&state^.julia_runtime_service.user_exercise_operation.mutex)
    return true
}

// Consume the final read completion after its owner has attempted header publication.
terminal_exercise_link_service_read :: proc(
    state: ^core.Euclid_General_State) {
    link := &state^.exercise_link
    ready, succeeded := terminal_exercise_link_take_read(state)
    if !ready {
        return
    }
    if !succeeded {
        terminal_exercise_link_report(
            state, "Exercise link target is no longer available.", link^.dynview_origin)
    }
    link^ = {}
}

// Copy and release a resolved record identity from its owning operation slot.
terminal_exercise_link_take_resolution :: proc(
    state: ^core.Euclid_General_State) -> ([36]u8, bool) {
    if state^.exercise_link.user_namespace {
        return terminal_exercise_link_take_user_resolution(state)
    }
    operation := &state^.julia_runtime_service.exercise_operation
    sync.mutex_lock(&operation.mutex)
    defer sync.mutex_unlock(&operation.mutex)
    if operation.state != .Ready || operation.intent.token != state^.exercise_link.token {
        return {}, false
    }
    result := operation.result
    operation.state = .Idle
    if result.status != .Ready ||
        !contentdata.exercise_uuid_is_valid(string(result.exercise.exercise_id[:])) {
        return {}, true
    }
    return result.exercise.exercise_id, true
}

// Copy and release a resolved user identity from its joined operation result.
terminal_exercise_link_take_user_resolution :: proc(
    state: ^core.Euclid_General_State) -> ([36]u8, bool) {
    operation := &state^.julia_runtime_service.user_exercise_operation
    sync.mutex_lock(&operation.mutex)
    defer sync.mutex_unlock(&operation.mutex)
    if operation.state != .Ready ||
       operation.intent.request_id != state^.exercise_link.token {
        return {}, false
    }
    status := operation.status
    identity := operation.result.result.id
    operation.state = .Idle
    if status != .Ready {
        return {}, true
    }
    buffer: [36]u8
    _ = uuid.to_string(identity, buffer[:])
    return buffer, true
}

// Consume a final completion without exposing partial data or retaining its slot.
terminal_exercise_link_take_read :: proc(
    state: ^core.Euclid_General_State) -> (bool, bool) {
    link := &state^.exercise_link
    if link^.user_namespace {
        return terminal_exercise_link_take_user_read(state)
    }
    operation := &state^.julia_runtime_service.exercise_operation
    sync.mutex_lock(&operation.mutex)
    defer sync.mutex_unlock(&operation.mutex)
    if operation.state != .Ready || operation.intent.token != link^.token {
        return false, false
    }
    succeeded := operation.result.status == .Ready
    operation.state = .Idle
    return true, succeeded
}

// Consume a final user-store completion only after joined work has returned.
terminal_exercise_link_take_user_read :: proc(
    state: ^core.Euclid_General_State) -> (bool, bool) {
    operation := &state^.julia_runtime_service.user_exercise_operation
    sync.mutex_lock(&operation.mutex)
    defer sync.mutex_unlock(&operation.mutex)
    if operation.state != .Ready ||
        operation.intent.request_id != state^.exercise_link.token {
        return false, false
    }
    succeeded := operation.status == .Ready
    operation.state = .Idle
    return true, succeeded
}

// Abandon one link operation and invalidate any late header publication.
exercise_link_cancel :: proc(
    state: ^core.Euclid_General_State, message: string) {
    link := &state^.exercise_link
    if link^.phase == .Idle {
        return
    }
    if link^.phase == .Resolving || link^.phase == .Reading {
        if link^.user_namespace {
            bridge_exercise.cancel_user_exercise_operation(state, link^.token)
        } else {
            bridge_exercise.cancel_exercise_query(state, link^.token)
        }
    }
    sequence := &state^.julia_runtime_service.exercise_header_request_sequence
    if bridgemodel.exercise_header_request_latest(sequence) == link^.header_request_id {
        _ = bridgemodel.exercise_header_request_next(sequence)
        bridgemodel.exercise_header_invalidate_requests(
            sequence, &state^.exercise_header.last_request_id)
    }
    dynview_origin := link^.dynview_origin
    link^ = {}
    if len(message) > 0 {
        terminal_exercise_link_report(state, message, dynview_origin)
    }
}

// Report rejected link operations both visibly and in diagnostics.
terminal_exercise_link_report :: proc(
    state: ^core.Euclid_General_State, message: string, dynview_origin: bool) {
    log.warnf("%s", message)
    if state == nil {
        return
    }
    if dynview_origin && state^.julia_runtime_service != nil {
        state^.ui_runtime.exercise_link_failure_generation =
            state^.julia_runtime_service.animation_generation
    } else if !dynview_origin && state^.terminal.initialized {
        terminalview.terminal_append_output_line(&state^.terminal, message)
    }
}
