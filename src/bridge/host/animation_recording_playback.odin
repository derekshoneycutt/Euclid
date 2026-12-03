package julia_host

import appcore "../../core"
import recording "../../animation/recording"
import modifier "../../animation"
import operations "../../animation/operations"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import geometry "../../core/geometry"
import color "../../core/color"
import evidence_session "../../evidence/session"
import evidence_trace "../../evidence/trace"
import math "core:math"
import log "core:log"
import sync "core:sync"

RECORDING_PLAYBACK_OPERATION_PREFIX :: u64(1) << 62
RECORDING_PLAYBACK_SEQUENCE_BITS :: 13
RECORDING_PLAYBACK_REQUEST_ID_LIMIT :: u64(1) << 49
RECORDING_PLAYBACK_POINT_RADIUS :: f32(0.35)

Playback_Start_Result :: enum u8 {
    Started,
    Waiting,
    Failed,
}

Playback_Recipe_Plan :: struct {
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation,
    identities: [3]u64,
    identity_count: int,
    host: u64,
}

// Advance one native playback segment at an owner-controlled fixed-step boundary.
animation_recording_playback_fixed_step :: proc(
    state: ^appcore.Euclid_General_State, dt: f32, allow_start: bool) {
    if state == nil || dt <= 0 || math.is_nan(dt) || math.is_inf(dt) {
        return
    }
    context = state^.saved_context
    playback := &state^.animation_recording_playback
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Playing {
        return
    }
    if playback^.cancel_requested {
        animation_recording_playback_cancel_on_display(state, playback)
        return
    }
    if playback^.active_execution_generation != 0 {
        animation_recording_playback_collect_operation(state, playback)
        return
    }
    if !allow_start {
        return
    }
    if !playback^.initial_clear_done {
        if !animation_recording_playback_clear_initial(state, playback) {
            animation_recording_playback_fail(playback, .Operation_Failed)
            return
        }
        playback^.initial_clear_done = true
    }
    animation_recording_playback_advance_action(state, playback, dt)
}

// Complete one action or publish the terminal event for a fully drained take.
animation_recording_playback_advance_action :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    dt: f32) {
    if !animation_recording_playback_claim_action(playback) {
        if playback^.status == .Completed {
            animation_recording_playback_record_complete(state, playback)
        }
        return
    }
    action := playback^.current_action
    animation_recording_playback_execute_action(state, playback, dt)
    if playback^.status == .Playing && !playback^.action_active {
        animation_recording_playback_record_action(state, playback, action)
    }
}

// Record one completed action with its request identity, kind, and cursor position.
animation_recording_playback_record_action :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, evidence_trace.Event{
            lane = .Domain,
            kind = .Recording_Playback_Action_Completed,
            correlation_kind = .Runtime_Request,
            correlation = playback^.request.request_id,
            generation = playback^.request.session_generation,
            tick = state^.fixed_step,
            revision = action.sequence,
            flags = {.Required},
            payload = {
                counts = {
                    first = u32(action.kind),
                    second = u32(playback^.cursor),
                },
            },
        })
}

// Record one terminal event after every copied action has completed in order.
animation_recording_playback_record_complete :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    count := u32(playback^.action_count)
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, evidence_trace.Event{
            lane = .Domain,
            kind = .Recording_Playback_Completed,
            correlation_kind = .Runtime_Request,
            correlation = playback^.request.request_id,
            generation = playback^.request.session_generation,
            tick = state^.fixed_step,
            revision = u64(count),
            flags = {.Required},
            payload = {
                counts = {
                    first = count,
                    second = u32(playback^.cursor),
                },
            },
        })
}

// Claim the next validated action or complete a fully drained playback.
animation_recording_playback_claim_action :: proc(
    playback: ^recording.Playback) -> bool {
    if playback^.action_active {
        return true
    }
    if playback^.cursor >= playback^.action_count {
        playback^.status = .Completed
        return false
    }
    playback^.current_action = playback^.actions[playback^.cursor]
    playback^.cursor += 1
    playback^.action_active = true
    playback^.wait_elapsed = 0
    return true
}

// Dispatch one native recording action without redispatching its kind elsewhere.
animation_recording_playback_execute_action :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    dt: f32) {
    action := playback^.current_action
    switch action.kind {
    case .Point:
        animation_recording_playback_start_point(state, playback, action)
    case .Line:
        animation_recording_playback_start_line(state, playback, action)
    case .Circle:
        animation_recording_playback_start_circle(state, playback, action)
    case .Hide:
        animation_recording_playback_set_local_visibility(
            state, playback, action.identity, false)
    case .Show:
        animation_recording_playback_set_local_visibility(
            state, playback, action.identity, true)
    case .Clear:
        animation_recording_playback_clear_created(state, playback)
    case .Wait:
        playback^.wait_elapsed += f64(dt)
        if playback^.wait_elapsed >= f64(action.duration) {
            playback^.action_active = false
        }
    }
}

// Clear the caller-provided Terminal-managed hosts before the first saved action.
animation_recording_playback_clear_initial :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    count := int(playback^.request.clear_host_count)
    identities := playback^.request.clear_host_ids[:count]
    for identity in identities {
        if !animation_recording_playback_host_exists(state, identity) {
            return false
        }
    }
    for identity in identities {
        _ = animation_recording_playback_set_visibility(state, identity, false)
    }
    return true
}

// Hide all hosts introduced earlier by this take's clear action.
animation_recording_playback_clear_created :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    for identity in playback^.host_identities[:playback^.host_identity_count] {
        if !animation_recording_playback_set_visibility(state, identity, false) {
            animation_recording_playback_fail(playback, .Operation_Failed)
            return
        }
    }
    playback^.action_active = false
}

// Resolve a recording-local host and commit its visibility at the action boundary.
animation_recording_playback_set_local_visibility :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    local_identity: u64,
    visible: bool) {
    runtime_identity, found := animation_recording_playback_resolve(
        playback, local_identity)
    if !found || !animation_recording_playback_set_visibility(
        state, runtime_identity, visible) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.action_active = false
}

// Confirm one active native operation before advancing the recording cursor.
animation_recording_playback_collect_operation :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    outcome_handle: operations.Active_Operation_Outcome_Handle = {
        index = playback^.active_outcome_index,
        generation = playback^.active_outcome_generation,
    }
    outcome, status := operations.active_operation_read_outcome(
        &state^.active_operations, outcome_handle)
    if status == .Invalid_Argument {
        return
    }
    if status != .Ok {
        log.errorf(
            "recording_playback_outcome_unavailable request_id=%d index=%d generation=%d status=%d",
            playback^.request.request_id, int(outcome_handle.index),
            outcome_handle.generation, int(status))
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    if outcome.state == .None {
        return
    }
    consumed, consume_status := active_operation_consume_native_outcome(
        state, outcome_handle)
    if consume_status != .Ok || consumed.state != .Committed {
        log.errorf("recording_playback_operation_failed request_id=%d outcome=%d status=%d",
            playback^.request.request_id, int(consumed.state), int(consume_status))
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    animation_recording_playback_clear_active_operation(playback)
    playback^.action_active = false
    animation_recording_playback_record_action(
        state, playback, playback^.current_action)
}

// Release the in-flight reservation identity after consuming its terminal result.
animation_recording_playback_clear_active_operation :: proc(
    playback: ^recording.Playback) {
    playback^.active_execution_index = 0
    playback^.active_execution_generation = 0
    playback^.active_outcome_index = 0
    playback^.active_outcome_generation = 0
}

// Submit a point construction through the same recipe, claims, and commit path as live work.
animation_recording_playback_start_point :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    entity := shapemodel.shape_entity_pack(predicted)
    request := animation_recording_playback_modifier_request(
        action, .Construct_Point, entity, 0, 0)
    request.start_position = action.position
    request.radius = RECORDING_PLAYBACK_POINT_RADIUS
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome != .Started {
        return
    }
    style := animation_recording_playback_style(action)
    point, create_status := shapes.world_create_point(
        &state^.shape_world, action.position, style)
    if create_status != .Ok || point.entity != predicted {
        if create_status == .Ok {
            _ = shapemodel.shape_world_remove_last_point(
                &state^.shape_world, point.entity)
        }
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    animation_recording_playback_admit_recipe(state, playback, action, plan)
}

// Submit a line construction with fresh host and endpoint entities.
animation_recording_playback_start_line :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    predicted, available := builder_next_line_handle(&state^.shape_world)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    host := shapemodel.shape_entity_pack(predicted.shape)
    first := shapemodel.shape_entity_pack(predicted.first)
    second := shapemodel.shape_entity_pack(predicted.second)
    request := animation_recording_playback_modifier_request(
        action, .Construct_Line, host, first, second)
    request.start_position = action.position
    request.second_position = action.second_position
    request.radius = RECORDING_PLAYBACK_POINT_RADIUS
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome != .Started {
        return
    }
    line, create_status := shapes.world_create_line(
        &state^.shape_world, action.position, action.second_position,
        animation_recording_playback_style(action))
    if create_status != .Ok || line != predicted {
        if create_status == .Ok {
            _ = shapemodel.shape_world_remove_last_line(
                &state^.shape_world, line)
        }
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    animation_recording_playback_admit_recipe(state, playback, action, plan)
}

// Submit an outlined or filled arc with its exact signed sweep and style.
animation_recording_playback_start_circle :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    entity := shapemodel.shape_entity_pack(predicted)
    request := animation_recording_playback_circle_request(
        state, action, entity)
    request.start_position = action.position
    request.second_position = animation_recording_playback_circle_start(action)
    request.radius = action.radius
    request.angle = action.sweep_theta
    request.flag = action.filled
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome != .Started {
        return
    }
    animation_recording_playback_create_arc_and_admit(
        state, playback, action, predicted, plan)
}

// Commit a newly created arc only after its reserved native operation admits.
animation_recording_playback_create_arc_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity,
    plan: Playback_Recipe_Plan) {
    arc, create_status := animation_recording_playback_create_arc(
        &state^.shape_world, action)
    if create_status != .Ok || arc.shape != predicted {
        log.errorf(
            "recording_playback_circle_create_failed request_id=%d status=%d predicted=%d actual=%d",
            playback^.request.request_id, int(create_status),
            shapemodel.shape_entity_pack(predicted),
            shapemodel.shape_entity_pack(arc.shape))
        if create_status == .Ok {
            _ = shapemodel.shape_world_remove_last_arc(
                &state^.shape_world, arc.shape)
        }
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    _ = animation_recording_playback_admit_recipe(
        state, playback, action, plan)
}

// Build circle input with the live compass joints required by its native recipe.
animation_recording_playback_circle_request :: proc(
    state: ^appcore.Euclid_General_State,
    action: recording.Recording_Action,
    entity: u64) -> modifier.Modifier_Request {
    kind := modifier.Modifier_Kind.Construct_Circle
    if action.filled {
        kind = .Construct_Filled_Circle
    }
    compass_joint1 := shapemodel.shape_entity_pack(state^.world_compass.joint1)
    compass_joint2 := shapemodel.shape_entity_pack(state^.world_compass.joint2)
    return animation_recording_playback_modifier_request(
        action, kind, entity, compass_joint1, compass_joint2)
}

// Build one immutable native modifier submission and append its entity/tool claims.
animation_recording_playback_submission :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    request: modifier.Modifier_Request) ->
        operations.Active_Operation_Submission_Request {
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_MODIFIER,
        request_id = animation_recording_playback_operation_id(
            playback^.request.request_id, action.sequence),
        session_generation = playback^.request.session_generation,
        runtime_generation = playback^.request.runtime_generation,
        animation_generation = playback^.request.animation_generation,
        consumer = .Native,
        modifier_request = request,
    }
    _ = animation_recording_playback_add_claim(
        &submission, request.entity)
    if action.kind == .Line {
        _ = animation_recording_playback_add_claim(
            &submission, request.second_entity)
        _ = animation_recording_playback_add_claim(
            &submission, request.third_entity)
    }
    _ = active_operation_add_construction_tool_claims(
        &submission, state, request.kind)
    return submission
}

// Reserve operation resources and resolve identity slots before native construction.
animation_recording_playback_prepare_recipe :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    request: modifier.Modifier_Request) -> (Playback_Recipe_Plan, Playback_Start_Result) {
    submission := animation_recording_playback_submission(
        state, playback, action, request)
    reservation, result := animation_recording_playback_reserve(
        state, playback, submission)
    if result != .Started {
        return {}, result
    }
    plan: Playback_Recipe_Plan = {
        submission = submission,
        reservation = reservation,
        identities = {request.entity, 0, 0},
        identity_count = 1,
        host = request.entity,
    }
    if action.kind == .Line {
        plan.identities = {
            request.entity,
            request.second_entity,
            request.third_entity,
        }
        plan.identity_count = 3
    }
    return plan, .Started
}

// Add one nonzero playback target to the fixed construction claim set.
animation_recording_playback_add_claim :: proc(
    submission: ^operations.Active_Operation_Submission_Request,
    identity: u64) -> bool {
    if identity == 0 ||
       submission^.claim_count >= operations.ACTIVE_OPERATION_CLAIMS_PER_SLOT {
        return false
    }
    submission^.claims[submission^.claim_count] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = identity,
    }
    submission^.claim_count += 1
    return true
}

// Reserve all native operation resources before publishing fresh shape entities.
animation_recording_playback_reserve :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    submission: operations.Active_Operation_Submission_Request) -> (
        operations.Active_Operation_Reservation, Playback_Start_Result) {
    reservation, status := operations.active_operation_reserve_modifier(
        &state^.active_operations, submission)
    if status == .Conflict || status == .Execution_Full ||
       status == .Payload_Full || status == .Target_Full ||
       status == .Claim_Full || status == .Control_Full ||
       status == .Outcome_Full {
        return {}, .Waiting
    }
    if status != .Ok {
        log.errorf("recording_playback_reservation_failed request_id=%d status=%d",
            submission.request_id, int(status))
        animation_recording_playback_fail(playback, .Operation_Failed)
        return {}, .Failed
    }
    return reservation, .Started
}

// Admit the recipe's initial sample before recording fresh local identities.
animation_recording_playback_admit_recipe :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    plan: Playback_Recipe_Plan) -> Playback_Start_Result {
    _, status := active_operation_start_reserved_modifier(
        state, plan.reservation, plan.submission)
    if status != .Ok {
        rollback_ok := animation_recording_playback_remove_entities(
            state, action, plan.identities)
        _, consume_status := active_operation_consume_native_outcome(
            state, plan.reservation.outcome)
        if !rollback_ok || consume_status != .Ok {
            log.error("recording_playback_admission_rollback_failed")
            animation_recording_playback_fail(playback, .Operation_Failed)
            return .Failed
        }
        if status == .Conflict {
            return .Waiting
        }
        log.errorf("recording_playback_admission_failed request_id=%d sequence=%d kind=%d status=%d",
            plan.submission.request_id, action.sequence, int(action.kind), int(status))
        animation_recording_playback_fail(playback, .Operation_Failed)
        return .Failed
    }
    animation_recording_playback_register_identities(
        playback, action, plan.identities, plan.identity_count, plan.host)
    playback^.active_execution_index = plan.reservation.execution.index
    playback^.active_execution_generation = plan.reservation.execution.generation
    playback^.active_outcome_index = plan.reservation.outcome.index
    playback^.active_outcome_generation = plan.reservation.outcome.generation
    return .Started
}

// Remove the last uncommitted shape suffix after native admission rejects a recipe.
animation_recording_playback_remove_entities :: proc(
    state: ^appcore.Euclid_General_State,
    action: recording.Recording_Action,
    identities: [3]u64) -> bool {
    switch action.kind {
    case .Point:
        return shapemodel.shape_world_remove_last_point(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Line:
        return shapemodel.shape_world_remove_last_line(&state^.shape_world, {
            shape = shapemodel.shape_entity_unpack(identities[0]),
            first = shapemodel.shape_entity_unpack(identities[1]),
            second = shapemodel.shape_entity_unpack(identities[2]),
        }) == .Ok
    case .Circle:
        return shapemodel.shape_world_remove_last_arc(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Hide, .Show, .Clear, .Wait:
        return false
    }
    return false
}

// Record local-to-runtime identities only after construction admission succeeds.
animation_recording_playback_register_identities :: proc(
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    identities: [3]u64,
    identity_count: int,
    host: u64) {
    locals: [3]u64 = {
        action.identity,
        action.first_identity,
        action.second_identity,
    }
    for index in 0..<identity_count {
        slot := playback^.local_identity_count
        playback^.local_identities[slot] = locals[index]
        playback^.runtime_identities[slot] = identities[index]
        playback^.local_identity_count += 1
    }
    slot := playback^.host_identity_count
    playback^.host_identities[slot] = host
    playback^.host_identity_count += 1
}

// Build the exact modifier fields shared by the three supported construction kinds.
animation_recording_playback_modifier_request :: proc(
    action: recording.Recording_Action,
    kind: modifier.Modifier_Kind,
    host, first, second: u64) -> modifier.Modifier_Request {
    return {
        kind = kind,
        entity = host,
        second_entity = first,
        third_entity = second,
        duration = action.duration,
        brush = action.brush,
        color_packed = action.color_packed,
    }
}

// Return the fresh native host for one earlier recording-local identity.
animation_recording_playback_resolve :: proc(
    playback: ^recording.Playback, local_identity: u64) -> (u64, bool) {
    for index in 0..<playback^.local_identity_count {
        if playback^.local_identities[index] == local_identity {
            return playback^.runtime_identities[index], true
        }
    }
    return 0, false
}

// Validate one packed host before changing its display-owned visibility.
animation_recording_playback_host_exists :: proc(
    state: ^appcore.Euclid_General_State, identity: u64) -> bool {
    entity := shapemodel.shape_entity_unpack(identity)
    _, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, entity)
    return found
}

// Apply visibility directly on the display owner after validating the native host.
animation_recording_playback_set_visibility :: proc(
    state: ^appcore.Euclid_General_State,
    identity: u64,
    visible: bool) -> bool {
    entity := shapemodel.shape_entity_unpack(identity)
    style, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, entity)
    if !found {
        return false
    }
    style^.visible = visible
    return true
}

// Return the exact RGBA8 and brush values captured by the saved action.
animation_recording_playback_style :: proc(
    action: recording.Recording_Action) -> shapes.Shape_Style {
    return {
        color = color.Color_RGBA8{
            u8(action.color_packed & 0xff),
            u8((action.color_packed >> 8) & 0xff),
            u8((action.color_packed >> 16) & 0xff),
            u8((action.color_packed >> 24) & 0xff),
        },
        brush_size = action.brush,
    }
}

// Recreate the start point from the signed circle angle without changing its sweep.
animation_recording_playback_circle_start :: proc(
    action: recording.Recording_Action) -> geometry.Vector3 {
    return {
        action.position.x + action.radius * math.cos(action.start_theta),
        action.position.y + action.radius * math.sin(action.start_theta),
        action.position.z,
    }
}

// Create the hidden zero-sweep host used by the native circle recipe.
animation_recording_playback_create_arc :: proc(
    world: ^shapemodel.Shape_World,
    action: recording.Recording_Action) -> (
        shapemodel.Shape_Arc_Handle, shapemodel.Shape_World_Status) {
    input: shapes.Arc_Input = {
        center = action.position,
        radius = action.radius,
        start_theta = action.start_theta,
        sweep_theta = 0,
        style = animation_recording_playback_style(action),
    }
    if action.filled {
        return shapes.world_create_filled_arc(world, input)
    }
    return shapes.world_create_arc(world, input)
}

// Reject and release a reservation whose predicted native entities were not published.
animation_recording_playback_reject :: proc(
    state: ^appcore.Euclid_General_State,
    reservation: operations.Active_Operation_Reservation) {
    active_operation_reject_reservation(state, reservation)
    _, _ = active_operation_consume_native_outcome(state, reservation.outcome)
}

// Cancel a live operation, hide partial playback geometry, and retire the request.
animation_recording_playback_cancel_on_display :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    if playback^.active_execution_generation != 0 {
        handle: operations.Active_Operation_Handle = {
            index = playback^.active_execution_index,
            generation = playback^.active_execution_generation,
        }
        _ = active_operation_cancel_on_display(state, handle)
        outcome: operations.Active_Operation_Outcome_Handle = {
            index = playback^.active_outcome_index,
            generation = playback^.active_outcome_generation,
        }
        _, _ = active_operation_consume_native_outcome(state, outcome)
        animation_recording_playback_clear_active_operation(playback)
    }
    for identity in playback^.host_identities[:playback^.host_identity_count] {
        _ = animation_recording_playback_set_visibility(state, identity, false)
    }
    playback^.action_active = false
    playback^.status = .Cancelled
}

// Publish one terminal execution failure with an explicit diagnostic.
animation_recording_playback_fail :: proc(
    playback: ^recording.Playback,
    failure: recording.Playback_Failure) {
    playback^.failure = failure
    playback^.status = .Failed
    playback^.action_active = false
    log.errorf("recording_playback_failed request_id=%d cursor=%d failure=%d",
        playback^.request.request_id, playback^.cursor, int(failure))
}

// Derive a collision-separated native operation identity from a playback request.
animation_recording_playback_operation_id :: proc(
    request_id, sequence: u64) -> u64 {
    return RECORDING_PLAYBACK_OPERATION_PREFIX |
        (request_id << RECORDING_PLAYBACK_SEQUENCE_BITS) | sequence
}
