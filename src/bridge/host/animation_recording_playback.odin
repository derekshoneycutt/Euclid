package julia_host

import appcore "../../core"
import recording "../../animation/recording"
import modifier "../../animation"
import operations "../../animation/operations"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import bridgemodel "../model"
import bridge_scene "../scene"
import geometry "../../core/geometry"
import color "../../core/color"
import linalg "core:math/linalg"
import evidence_session "../../evidence/session"
import evidence_trace "../../evidence/trace"
import math "core:math"
import log "core:log"
import sync "core:sync"
import utf8 "core:unicode/utf8"
import uuid "core:encoding/uuid"

RECORDING_PLAYBACK_OPERATION_PREFIX :: u64(1) << 62
RECORDING_PLAYBACK_SEQUENCE_BITS :: 13
RECORDING_PLAYBACK_REQUEST_ID_LIMIT :: u64(1) << 49
RECORDING_PLAYBACK_POINT_RADIUS :: f32(0.35)
RECORDING_PLAYBACK_CURVE_TOOL_TOP_Z :: f32(1.4)
PERSISTENT_TOOL_OFF_BOARD_Z :: f32(100)
RECORDING_PLAYBACK_TRANSFORM_EPS :: f32(1e-6)
RECORDING_PLAYBACK_CYCLE_HOLD :: f32(1.0)


Playback_Start_Result :: enum u8 {
    Started,
    Waiting,
    Failed,
}

Playback_Recipe_Plan :: struct {
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation,
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
    identity_count: int,
    host: u64,
}

Playback_Transform_Snapshot :: struct {
    group: operations.Active_Operation_Group_Transform,
    request: modifier.Modifier_Request,
    valid: bool,
}

// Resolve the display and native completion flags into one native evaluation request.
animation_recording_playback_tick_completion_request :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    if !playback^.completion_requested &&
       state^.ui_runtime.playback.completion_requested {
        return recording.playback_request_completion_locked(playback)
    }
    return playback^.completion_requested
}

// Admit a staged Library recording only after the null lifecycle owner commits.
animation_recording_playback_admit_staged :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    if state == nil || playback == nil ||
       state^.julia_interface == nil ||
       state^.julia_runtime_service == nil {
        return
    }
    ji := state^.julia_interface
    if ji^.selected_animation != &ji^.null_animation ||
       ji^.current_animation != &ji^.null_animation ||
       animation_lifecycle_work_pending(state) {
        return
    }
    request_id := recording.playback_next_request_id(playback)
    if request_id == 0 {
        return
    }
    runtime_generation := state^.julia_runtime_service^.runtime_generation
    if runtime_generation == 0 {
        runtime_generation = state^.julia_runtime_service^.animation_generation
    }
    identity: recording.Playback_Request_Identity = {
        request_id = request_id,
        session_generation = 1,
        runtime_generation = runtime_generation,
        animation_generation = state^.julia_runtime_service^.animation_generation,
    }
    _ = recording.playback_admit_staged_recording_load(
        playback, identity, state^.ui_runtime.playback.recording_placement_id)
}

// Keep native Library work attached to its selected placement and committed generation.
animation_recording_playback_selection_current :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    service := state^.julia_runtime_service
    return state^.ui_runtime.playback.recording_placement_id ==
        playback^.request.recording_selection_id &&
        (service == nil || service^.animation_generation ==
            playback^.request.animation_generation)
}

// Advance one native playback segment at an owner-controlled fixed-step boundary.
animation_recording_playback_fixed_step :: proc(
    state: ^appcore.Euclid_General_State, dt: f32, allow_start: bool) {
    if state == nil || dt <= 0 || math.is_nan(dt) || math.is_inf(dt) {
        return
    }
    context = state^.saved_context
    playback := &state^.animation_recording_playback
    animation_recording_playback_admit_staged(state, playback)
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.staged_recording_id != {} && playback^.cancel_requested &&
       playback^.status != .Idle && playback^.status != .Cancelled {
        animation_recording_playback_cancel_on_display(state, playback)
        return
    }
    if playback^.request.recording_id != {} &&
       !animation_recording_playback_prepare_library_step(
           state, playback, dt, allow_start) {
        return
    }
    animation_recording_playback_tick_execute(state, playback, dt, allow_start)
}

// Resolve Library transport before starting or resuming a timed action.
animation_recording_playback_prepare_library_step :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback, dt: f32, allow_start: bool) -> bool {
    if playback^.status == .Cancelled {
        return false
    }
    if playback^.cancel_requested ||
       !animation_recording_playback_selection_current(state, playback) {
        animation_recording_playback_cancel_on_display(state, playback)
        return false
    }
    if playback^.restart_requested {
        return animation_recording_playback_restart(state, playback)
    }
    if animation_recording_playback_tick_completion_request(state, playback) {
        animation_recording_playback_evaluate_completed(state, playback)
        return false
    }
    if playback^.status == .Ready {
        playback^.status = .Playing
    }
    if playback^.status == .Completed && !playback^.completed && allow_start {
        playback^.cycle_hold_elapsed += dt
        if playback^.cycle_hold_elapsed >= RECORDING_PLAYBACK_CYCLE_HOLD {
            return animation_recording_playback_restart(state, playback)
        }
    }
    return playback^.status == .Playing
}

// Retire a deleted selection on the display owner even with simulation paused.
animation_recording_playback_retire_selection :: proc(
    state: ^appcore.Euclid_General_State, placement_id: uuid.Identifier) {
    playback := &state^.animation_recording_playback
    recording.playback_rebind_recording_placement(playback, placement_id, {})
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.request.recording_selection_id == placement_id &&
        playback^.status != .Idle && playback^.status != .Cancelled {
        animation_recording_playback_cancel_on_display(state, playback)
    }
}

// Retire the old action before starting over from the same immutable recording.
animation_recording_playback_restart :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    if !animation_recording_playback_discard_operation(state, playback) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    if !animation_retire_persistent_tools(state) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    recording.playback_reset_run_locked(playback)
    playback^.status = .Playing
    return true
}

// Execute ordinary playback after completion, readiness, and cancellation checks.
animation_recording_playback_tick_execute :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    dt: f32,
    allow_start: bool) {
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

// Evaluate loaded actions once, skipping time, motion, and transient effects.
animation_recording_playback_evaluate_completed :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) {
    ui := &state^.ui_runtime.playback
    defer {
        ui^.completion_requested = false
        ui^.completion_initial = false
        ui^.completion_failed = playback^.status == .Failed
        ui^.completed = playback^.completed
    }
    if !animation_recording_playback_discard_operation(state, playback) ||
       shapemodel.shape_world_rewind_animation(&state^.shape_world) != .Ok ||
       !animation_recording_playback_hide_completed_tools(state) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.local_identity_count = 0
    playback^.host_identity_count = 0
    for playback^.cursor < playback^.action_count {
        action := playback^.actions[playback^.cursor]
        playback^.cursor += 1
        if !animation_recording_playback_apply_completed_action(
            state, playback, action) {
            animation_recording_playback_fail(playback, .Invalid_Actions)
            return
        }
        if playback^.status == .Failed {
            return
        }
    }
    recording.playback_complete_completion_locked(playback)
}

// Hide persistent construction tools; rewinding only removes animation-owned shapes.
animation_recording_playback_hide_completed_tools :: proc(
    state: ^appcore.Euclid_General_State) -> bool {
    return animation_retire_persistent_tools(state)
}

// Retire every permanent construction tool to a hidden, high-Z off-board pose.
animation_retire_persistent_tools :: proc(
    state: ^appcore.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    return animation_retire_persistent_tool_hosts(state) &&
        animation_retire_persistent_tool_parts(state)
}

// Retire the visible hosts of every permanent construction tool.
animation_retire_persistent_tool_hosts :: proc(
    state: ^appcore.Euclid_General_State) -> bool {
    tools := [?]shapemodel.Shape_Entity{
        state^.world_compass.shape, state^.world_pen.shape,
        state^.world_cycloid_tool.shape, state^.world_cycloid_tool.first,
        state^.world_cycloid_tool.second, state^.world_trochoid_tool.shape,
        state^.world_parabola_tool, state^.world_hyperbola_tool,
    }
    for tool in tools {
        if tool != {} && !animation_retire_persistent_tool_entity(state, tool) {
            return false
        }
    }
    return true
}

// Retire Pen, Compass, and Cycloid joint entities without requiring render styles.
animation_retire_persistent_tool_parts :: proc(
    state: ^appcore.Euclid_General_State) -> bool {
    compass_entities := [?]shapemodel.Shape_Entity{
        state^.world_compass.joint1, state^.world_compass.pivot,
        state^.world_compass.joint2,
    }
    pen_entities := [?]shapemodel.Shape_Entity{
        state^.world_pen.joint1, state^.world_pen.joint2,
    }
    for entity in compass_entities {
        if entity != {} && !animation_retire_persistent_tool_entity(state, entity) {
            return false
        }
    }
    for entity in pen_entities {
        if entity != {} && !animation_retire_persistent_tool_entity(state, entity) {
            return false
        }
    }
    return true
}

// Hide and off-board one permanent tool entity while clearing its active feature.
animation_retire_persistent_tool_entity :: proc(
    state: ^appcore.Euclid_General_State,
    entity: shapemodel.Shape_Entity) -> bool {
    style, found_style := shapemodel.shape_component_get_mut(
        &state^.shape_world.render_styles, &state^.shape_world.registry, entity)
    if found_style {
        style^.visible = false
    }
    transform, found_transform := shapemodel.shape_component_get_mut(
        &state^.shape_world.transforms, &state^.shape_world.registry, entity)
    if found_transform {
        if entity == state^.world_cycloid_tool.first {
            transform^.position = {0.04, 0.38, PERSISTENT_TOOL_OFF_BOARD_Z}
        } else if entity == state^.world_cycloid_tool.second {
            transform^.position = {0.96, 0.38, PERSISTENT_TOOL_OFF_BOARD_Z}
        } else {
            transform^.position = {0.5, 0.5, PERSISTENT_TOOL_OFF_BOARD_Z}
        }
        transform^.previous_position = transform^.position
    }
    active, found_active := shapemodel.shape_component_get_mut(
        &state^.shape_world.active_features, &state^.shape_world.registry, entity)
    if found_active {
        active^.index = 0
    }
    return true
}

// Reveal a constructed figure host before subsequent saved visibility actions.
animation_recording_playback_publish_completed_host :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
    identity_count: int) -> bool {
    host := identities[0]
    if !animation_recording_playback_set_visibility(state, host, true) {
        return false
    }
    animation_recording_playback_register_identities(
        playback, action, identities, identity_count, host)
    return true
}

// Apply one permanent recording action directly to the final world figure.
animation_recording_playback_apply_completed_action :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    #partial switch action.kind {
    case .Wait, .Pen_Highlight, .Compass_Highlight:
        return true
    case .Clear:
        return animation_recording_playback_complete_clear(state, playback)
    case .Hide:
        return animation_recording_playback_complete_visibility(
            state, playback, action, false)
    case .Show:
        return animation_recording_playback_complete_visibility(
            state, playback, action, true)
    case .Point:
        return animation_recording_playback_complete_point(state, playback, action)
    case .Line:
        return animation_recording_playback_complete_line(state, playback, action)
    case .Circle:
        return animation_recording_playback_complete_circle(state, playback, action)
    case .Transform:
        return animation_recording_playback_complete_transform(
            state, playback, action)
    case .Label:
        return animation_recording_playback_complete_label(state, playback, action)
    case .Polygon:
        return animation_recording_playback_complete_polygon(state, playback, action)
    case .Cycloid, .Trochoid, .Circle_Region, .Parabola, .Hyperbola:
        return animation_recording_playback_complete_curve(state, playback, action)
    }
    return false
}

// Apply direct translation to one completed transform position.
animation_recording_playback_translate_transform :: proc(
    transform: ^shapemodel.Shape_Transform,
    payload: recording.Recording_Transform_Payload) -> bool {
    transform^.position += payload.displacement
    return true
}

// Apply direct arbitrary-axis rotation to one completed transform position.
animation_recording_playback_rotate_transform :: proc(
    transform: ^shapemodel.Shape_Transform,
    payload: recording.Recording_Transform_Payload) -> bool {
    axis := payload.axis_b - payload.axis_a
    axis_length := linalg.length(axis)
    if axis_length <= 0.000001 {
        return false
    }
    unit_axis := axis / axis_length
    relative := transform^.position - payload.axis_a
    c := math.cos(payload.angle)
    s := math.sin(payload.angle)
    rotated_relative :=
        relative * c +
        linalg.cross(unit_axis, relative) * s +
        unit_axis * linalg.dot(unit_axis, relative) * (1 - c)
    transform^.position = payload.axis_a + rotated_relative
    return true
}

// Reflect one completed transform position across the directed XY axis.
animation_recording_playback_reflect_transform :: proc(
    transform: ^shapemodel.Shape_Transform,
    payload: recording.Recording_Transform_Payload) -> bool {
    axis := payload.axis_b - payload.axis_a
    axis_length := linalg.length(axis)
    if axis_length <= 0.000001 {
        return false
    }
    unit_axis: geometry.Vector3 = {
        axis.x / axis_length,
        axis.y / axis_length,
        0,
    }
    relative := transform^.position - payload.axis_a
    relative.z = 0
    c := f32(-1)
    rotated_relative :=
        relative * c +
        unit_axis * linalg.dot(unit_axis, relative) * (1 - c)
    transform^.position = payload.axis_a + rotated_relative
    transform^.position.z = math.abs(transform^.position.z)
    return true
}

// Clear completed-created geometry without replaying a Clear action's tools.
animation_recording_playback_complete_clear :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    animation_recording_playback_clear_created(state, playback)
    return true
}

// Apply completed Hide or Show state to one resolved native host.
animation_recording_playback_complete_visibility :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    visible: bool) -> bool {
    if action.identity_count < 1 {
        return false
    }
    host, found := animation_recording_playback_resolve(
        playback, action.identities[0])
    return found && animation_recording_playback_set_visibility(
        state, host, visible)
}

// Create a completed cycloid and register its rail identities.
animation_recording_playback_complete_cycloid :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Cycloid_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        return false
    }
    curve, status := shapes.world_create_cycloid(&state^.shape_world, {
        first = payload.first_position,
        second = payload.second_position,
        rolling_radius = payload.rolling_radius,
        tracer_distance = payload.tracer_distance,
        tracer_phase = payload.tracer_phase,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.draw_parameter,
        style = style,
    })
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(curve.shape)
    identities[1] = shapemodel.shape_entity_pack(curve.first)
    identities[2] = shapemodel.shape_entity_pack(curve.second)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 3)
}

// Create a completed trochoid and register its host identity.
animation_recording_playback_complete_trochoid :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Trochoid_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        return false
    }
    curve, status := shapes.world_create_trochoid(&state^.shape_world, {
        center = payload.center,
        mode = shapemodel.Shape_Trochoid_Mode(payload.mode),
        fixed_radius = payload.fixed_radius,
        rolling_radius = payload.rolling_radius,
        tracer_distance = payload.tracer_distance,
        tracer_phase = payload.tracer_phase,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.draw_parameter,
        style = style,
    })
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(curve.shape)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create a completed circle region and register all its identities.
animation_recording_playback_complete_region :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Circle_Region_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        return false
    }
    input := animation_recording_playback_region_input(payload, style)
    region, status := animation_recording_playback_construct_region(
        state, payload.kind, input)
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(region.shape)
    identities[1] = shapemodel.shape_entity_pack(region.first_center)
    identities[2] = shapemodel.shape_entity_pack(region.second_center)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 3)
}

// Create a completed parabola and register its host identity.
animation_recording_playback_complete_parabola :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Parabola_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        return false
    }
    host, status := shapes.world_create_parabola(&state^.shape_world, {
        vertex = payload.vertex,
        focal_distance = payload.focal_distance,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.draw_parameter,
        style = style,
    })
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(host)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create a completed hyperbola and register its host identity.
animation_recording_playback_complete_hyperbola :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Hyperbola_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        return false
    }
    host, status := shapes.world_create_hyperbola(&state^.shape_world, {
        branches = shapemodel.Hyperbola_Branches(payload.branches),
        center = payload.center,
        semimajor = payload.semimajor,
        semiminor = payload.semiminor,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.draw_parameter,
        style = style,
    })
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(host)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create one completed point and retain its recording-local identity.
animation_recording_playback_complete_point :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Point_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid || action.identity_count < 1 {
        return false
    }
    point, status := shapes.world_create_point(
        &state^.shape_world, payload.position, style)
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(point.entity)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create one completed line and retain both endpoint identities.
animation_recording_playback_complete_line :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Line_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid || action.identity_count < 3 {
        return false
    }
    line, status := shapes.world_create_line(
        &state^.shape_world, payload.first_position, payload.second_position, style)
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(line.shape)
    identities[1] = shapemodel.shape_entity_pack(line.first)
    identities[2] = shapemodel.shape_entity_pack(line.second)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 3)
}

// Create one completed circle with its original signed sweep.
animation_recording_playback_complete_circle :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Circle_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid || action.identity_count < 1 {
        return false
    }
    input: shapes.Arc_Input = {
        center = payload.center,
        radius = payload.radius,
        start_theta = payload.start_theta,
        sweep_theta = payload.sweep_theta,
        style = style,
    }
    kind: shapemodel.Shape_Geometry_Kind = .Filled_Arc if payload.filled else .Arc
    circle, status := shapes.world_create_arc_kind(&state^.shape_world, input, kind)
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(circle.shape)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create a label from exact saved source and register its native host.
animation_recording_playback_complete_label :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Label_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid || payload.source_length > 256 ||
       action.identity_count < 1 {
        return false
    }
    source := string(payload.source[:payload.source_length])
    if !utf8.valid_string(source) {
        return false
    }
    label, status := shapes.world_create_label(&state^.shape_world, {
        source = source,
        mime = .Text_Plain,
        position = payload.position,
        style = style,
    })
    if status != .Ok {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = shapemodel.shape_entity_pack(label.entity)
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, 1)
}

// Create the completed ordered polygon and register all host identities.
animation_recording_playback_complete_polygon :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Polygon_Payload)
    style, style_valid := animation_recording_playback_style(action)
    count := int(action.identity_count) - 1
    if !valid || !style_valid || count < 3 || count > 5 {
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    vertex_entities: [5]shapemodel.Shape_Entity
    polygon, status := shapes.world_create_polygon_into(
        &state^.shape_world, payload.vertices[:count], style, vertex_entities[:count])
    if status != .Ok {
        return false
    }
    identities[0] = shapemodel.shape_entity_pack(polygon.shape)
    for index in 0..<count {
        identities[index + 1] =
            shapemodel.shape_entity_pack(vertex_entities[index])
    }
    return animation_recording_playback_publish_completed_host(
        state, playback, action, identities, count + 1)
}

// Apply one saved transform directly to fresh native target positions.
animation_recording_playback_complete_transform :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    payload, valid := action.payload.(recording.Recording_Transform_Payload)
    if !valid || action.identity_count < 1 {
        return false
    }
    for index in 0..<int(action.identity_count) {
        runtime_identity, found := animation_recording_playback_resolve(
            playback, action.identities[index])
        if !found {
            return false
        }
        entity := shapemodel.shape_entity_unpack(runtime_identity)
        transform, found_transform := shapemodel.shape_component_get(
            &state^.shape_world.transforms, &state^.shape_world.registry, entity)
        if !found_transform {
            return false
        }
        if !animation_recording_playback_complete_transform_kind(
            transform, payload) {
            return false
        }
    }
    return true
}

// Apply one transform kind to one resolved target position.
animation_recording_playback_complete_transform_kind :: proc(
    transform: ^shapemodel.Shape_Transform,
    payload: recording.Recording_Transform_Payload) -> bool {
    switch payload.kind {
    case .Translate:
        return animation_recording_playback_translate_transform(transform, payload)
    case .Rotate:
        return animation_recording_playback_rotate_transform(transform, payload)
    case .Reflect:
        return animation_recording_playback_reflect_transform(transform, payload)
    }
    return false
}

// Create each permanent curve/conic directly for the completed figure.
animation_recording_playback_complete_curve :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) -> bool {
    #partial switch action.kind {
    case .Cycloid:
        return animation_recording_playback_complete_cycloid(state, playback, action)
    case .Trochoid:
        return animation_recording_playback_complete_trochoid(state, playback, action)
    case .Circle_Region:
        return animation_recording_playback_complete_region(state, playback, action)
    case .Parabola:
        return animation_recording_playback_complete_parabola(state, playback, action)
    case .Hyperbola:
        return animation_recording_playback_complete_hyperbola(state, playback, action)
    }
    return false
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
    playback^.current_action_started = false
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
    case .Cycloid:
        animation_recording_playback_start_cycloid(state, playback, action)
    case .Trochoid:
        animation_recording_playback_start_trochoid(state, playback, action)
    case .Polygon:
        animation_recording_playback_start_polygon(state, playback, action)
    case .Circle_Region:
        animation_recording_playback_start_circle_region(state, playback, action, dt)
    case .Label:
        animation_recording_playback_start_label(state, playback, action, dt)
    case .Parabola:
        animation_recording_playback_start_parabola(state, playback, action)
    case .Hyperbola:
        animation_recording_playback_start_hyperbola(state, playback, action)
    case .Pen_Highlight, .Compass_Highlight:
        animation_recording_playback_start_highlight(state, playback, action)
    case .Transform:
        animation_recording_playback_start_transform(state, playback, action)
    case .Hide:
        animation_recording_playback_set_local_visibility(
            state, playback, action.identities[0], false)
    case .Show:
        animation_recording_playback_set_local_visibility(
            state, playback, action.identities[0], true)
    case .Clear:
        animation_recording_playback_clear_created(state, playback)
    case .Wait:
        animation_recording_playback_advance_wait(playback, action, dt)
    }
}

// Advance one explicit wait action or fail an invalid copied payload.
animation_recording_playback_advance_wait :: proc(
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    dt: f32) {
    playback^.wait_elapsed += f64(dt)
    values := recording.recording_action_values(action)
    if !values.valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    if playback^.wait_elapsed >= f64(values.duration) {
        playback^.action_active = false
    }
}

// Clear the caller-provided Terminal-managed hosts before the first saved action.
animation_recording_playback_clear_initial :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    if !animation_retire_persistent_tools(state) {
        return false
    }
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
    if playback^.request.recording_id != {} {
        _ = bridge_scene.emit_shape_world_clear_departures(state)
        if shapemodel.shape_world_rewind_animation(&state^.shape_world) != .Ok {
            return false
        }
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
    if consume_status == .Ok {
        animation_recording_playback_clear_active_operation(playback)
    }
    if consume_status != .Ok || consumed.state != .Committed {
        log.errorf("recording_playback_operation_failed request_id=%d outcome=%d status=%d",
            playback^.request.request_id, int(consumed.state), int(consume_status))
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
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
    payload, payload_valid := action.payload.(recording.Recording_Point_Payload)
    if !payload_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    entity := shapemodel.shape_entity_pack(predicted)
    request, request_valid := animation_recording_playback_modifier_request(
        action, .Construct_Point, entity, 0, 0)
    if !request_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    request.start_position = payload.position
    request.radius = RECORDING_PLAYBACK_POINT_RADIUS
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome != .Started {
        return
    }
    animation_recording_playback_create_point_and_admit(
        state, playback, action, predicted, plan)
}

// Commit a point only after its native recipe reservation is available.
animation_recording_playback_create_point_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity,
    plan: Playback_Recipe_Plan) {
    payload, payload_valid := action.payload.(recording.Recording_Point_Payload)
    if !payload_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    style, style_valid := animation_recording_playback_style(action)
    if !style_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    point, create_status := shapes.world_create_point(
        &state^.shape_world, payload.position, style)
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
    payload, payload_valid := action.payload.(recording.Recording_Line_Payload)
    if !payload_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := builder_next_line_handle(&state^.shape_world)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    host := shapemodel.shape_entity_pack(predicted.shape)
    first := shapemodel.shape_entity_pack(predicted.first)
    second := shapemodel.shape_entity_pack(predicted.second)
    request, request_valid := animation_recording_playback_modifier_request(
        action, .Construct_Line, host, first, second)
    if !request_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    request.start_position = payload.first_position
    request.second_position = payload.second_position
    request.radius = RECORDING_PLAYBACK_POINT_RADIUS
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome != .Started {
        return
    }
    animation_recording_playback_create_line_and_admit(
        state, playback, action, predicted, plan)
}

// Seed a collapsed line so the first visible sample interpolates from the start.
animation_recording_playback_create_line_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Line_Handle,
    plan: Playback_Recipe_Plan) {
    payload, payload_valid := action.payload.(recording.Recording_Line_Payload)
    if !payload_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    style, style_valid := animation_recording_playback_style(action)
    if !style_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    line, create_status := shapes.world_create_line(
        &state^.shape_world, payload.first_position, payload.first_position,
        style)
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
    request, request_valid := animation_recording_playback_circle_request(
        state, action, entity)
    if !request_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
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

// Submit a literal-rail cycloid through the existing rolling sequence owner.
animation_recording_playback_start_cycloid :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    _, valid := action.payload.(recording.Recording_Cycloid_Payload)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := builder_next_line_handle(&state^.shape_world)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    request := animation_recording_playback_cycloid_request(action, predicted)
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome == .Started {
        animation_recording_playback_create_cycloid_and_admit(
            state, playback, action, predicted, plan)
    }
}

// Build the shared native rolling sequence from the complete saved cycloid.
animation_recording_playback_cycloid_request :: proc(
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Line_Handle) -> modifier.Modifier_Request {
    payload, _ := action.payload.(recording.Recording_Cycloid_Payload)
    values := recording.recording_action_values(action)
    return {
        kind = .Cycloid_Sequence,
        entity = shapemodel.shape_entity_pack(predicted.shape),
        second_entity = shapemodel.shape_entity_pack(predicted.first),
        third_entity = shapemodel.shape_entity_pack(predicted.second),
        duration = values.duration,
        start_position = payload.first_position,
        second_position = payload.second_position,
        third_position = {
            payload.parameter_start,
            payload.parameter_finish,
            payload.draw_parameter,
        },
        displacement = {payload.tracer_distance, payload.tracer_phase, 0},
        radius = payload.rolling_radius,
        brush = values.brush,
        color_packed = values.color_packed,
        scalar = RECORDING_PLAYBACK_CURVE_TOOL_TOP_Z,
    }
}

// Publish cycloid entities only after its complete sequence reservation succeeds.
animation_recording_playback_create_cycloid_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Line_Handle,
    plan: Playback_Recipe_Plan) {
    payload, valid := action.payload.(recording.Recording_Cycloid_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    curve, status := shapes.world_create_cycloid(&state^.shape_world, {
        first = payload.first_position,
        second = payload.second_position,
        rolling_radius = payload.rolling_radius,
        tracer_distance = payload.tracer_distance,
        tracer_phase = payload.tracer_phase,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.parameter_start,
        style = style,
    })
    if status != .Ok || curve.shape != predicted.shape ||
       curve.first != predicted.first || curve.second != predicted.second {
        if status == .Ok {
            _ = shapemodel.shape_world_remove_last_cycloid(
                &state^.shape_world, curve)
        }
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    _ = animation_recording_playback_admit_recipe(
        state, playback, action, plan)
}

// Submit an analytic trochoid through the existing rolling sequence owner.
animation_recording_playback_start_trochoid :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    _, valid := action.payload.(recording.Recording_Trochoid_Payload)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    request := animation_recording_playback_trochoid_request(action, predicted)
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome == .Started {
        animation_recording_playback_create_trochoid_and_admit(
            state, playback, action, predicted, plan)
    }
}

// Build the shared native rolling sequence from the complete saved trochoid.
animation_recording_playback_trochoid_request :: proc(
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity) -> modifier.Modifier_Request {
    payload, _ := action.payload.(recording.Recording_Trochoid_Payload)
    values := recording.recording_action_values(action)
    return {
        kind = .Trochoid_Sequence,
        entity = shapemodel.shape_entity_pack(predicted),
        duration = values.duration,
        start_position = payload.center,
        third_position = {
            payload.parameter_start,
            payload.parameter_finish,
            payload.draw_parameter,
        },
        displacement = {
            payload.fixed_radius,
            payload.tracer_distance,
            payload.tracer_phase,
        },
        radius = payload.rolling_radius,
        angle = payload.rotation,
        brush = values.brush,
        color_packed = values.color_packed,
        scalar = RECORDING_PLAYBACK_CURVE_TOOL_TOP_Z,
        integer = int(payload.mode),
    }
}

// Publish a trochoid host only after its sequence reservation succeeds.
animation_recording_playback_create_trochoid_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity,
    plan: Playback_Recipe_Plan) {
    payload, valid := action.payload.(recording.Recording_Trochoid_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    curve, status := shapes.world_create_trochoid(&state^.shape_world, {
        center = payload.center,
        mode = shapemodel.Shape_Trochoid_Mode(payload.mode),
        fixed_radius = payload.fixed_radius,
        rolling_radius = payload.rolling_radius,
        tracer_distance = payload.tracer_distance,
        tracer_phase = payload.tracer_phase,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.parameter_start,
        style = style,
    })
    if status != .Ok || curve.shape != predicted {
        if status == .Ok {
            _ = shapemodel.shape_world_remove_last_trochoid(
                &state^.shape_world, curve.shape)
        }
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    _ = animation_recording_playback_admit_recipe(
        state, playback, action, plan)
}

// Start an analytic parabola with its saved rail geometry and native tool sequence.
animation_recording_playback_start_parabola :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    _, valid := action.payload.(recording.Recording_Parabola_Payload)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    request := animation_recording_playback_parabola_request(action, predicted)
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome == .Started {
        animation_recording_playback_create_parabola_and_admit(
            state, playback, action, predicted, plan)
    }
}

// Build the same full-duration conic sequence used by the live Terminal path.
animation_recording_playback_parabola_request :: proc(
    action: recording.Recording_Action,
    entity: shapemodel.Shape_Entity) -> modifier.Modifier_Request {
    payload, _ := action.payload.(recording.Recording_Parabola_Payload)
    values := recording.recording_action_values(action)
    return {
        kind = .Parabola_Sequence,
        entity = shapemodel.shape_entity_pack(entity),
        duration = values.duration,
        start_position = payload.vertex,
        third_position = {
            payload.parameter_start,
            payload.parameter_finish,
            payload.draw_parameter,
        },
        angle = payload.rotation,
        radius = payload.focal_distance,
        brush = values.brush,
        color_packed = values.color_packed,
        scalar = RECORDING_PLAYBACK_CURVE_TOOL_TOP_Z,
    }
}

// Configure and publish the parabola only after its complete sequence is reserved.
animation_recording_playback_create_parabola_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity,
    plan: Playback_Recipe_Plan) {
    payload, _ := action.payload.(recording.Recording_Parabola_Payload)
    style, style_valid := animation_recording_playback_style(action)
    old_tool, tool_found := shapemodel.shape_component_get(
        &state^.shape_world.parabola_tools, &state^.shape_world.registry,
        state^.world_parabola_tool)
    previous_tool: shapemodel.Shape_Parabola_Tool
    if tool_found {
        previous_tool = old_tool^
    }
    if !style_valid || !tool_found ||
       !animation_recording_playback_set_parabola_tool(state, payload) {
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    if !animation_recording_playback_publish_parabola(
        state, payload, predicted, style) {
        animation_recording_playback_abort_parabola_creation(
            state, playback, plan.reservation, previous_tool)
        return
    }
    result := animation_recording_playback_admit_recipe(
        state, playback, action, plan)
    if result != .Started {
        if animation_recording_playback_restore_parabola_tool(
            state, previous_tool) != bridgemodel.BRIDGE_STATUS_OK {
            log.error("recording_playback_parabola_tool_restore_failed")
            animation_recording_playback_fail(playback, .Operation_Failed)
        }
    }
}

// Publish the saved parabola and remove it if the predicted identity changed.
animation_recording_playback_publish_parabola :: proc(
    state: ^appcore.Euclid_General_State,
    payload: recording.Recording_Parabola_Payload,
    predicted: shapemodel.Shape_Entity,
    style: shapes.Shape_Style) -> bool {
    curve, status := shapes.world_create_parabola(&state^.shape_world, {
        vertex = payload.vertex,
        focal_distance = payload.focal_distance,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.parameter_start,
        style = style,
    })
    if status == .Ok && curve == predicted {
        return true
    }
    if status == .Ok {
        _ = shapemodel.shape_world_remove_last_parabola(&state^.shape_world, curve)
    }
    return false
}

// Restore the shared tool and reject a failed parabola publication.
animation_recording_playback_abort_parabola_creation :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    reservation: operations.Active_Operation_Reservation,
    previous_tool: shapemodel.Shape_Parabola_Tool) {
    if animation_recording_playback_restore_parabola_tool(
        state, previous_tool) != bridgemodel.BRIDGE_STATUS_OK {
        log.error("recording_playback_parabola_tool_restore_failed")
    }
    animation_recording_playback_reject(state, reservation)
    animation_recording_playback_fail(playback, .Operation_Failed)
}

// Apply a saved parabola's instrument geometry before its initial native sample.
animation_recording_playback_set_parabola_tool :: proc(
    state: ^appcore.Euclid_General_State,
    payload: recording.Recording_Parabola_Payload) -> bool {
    return bridge_scene.set_parabola_tool_geometry(state, {
        focal_distance = payload.focal_distance,
        link_length = payload.link_length,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        parameter = payload.parameter_start,
    }) == bridgemodel.BRIDGE_STATUS_OK
}

// Restore the shared parabola tool after a failed playback admission.
animation_recording_playback_restore_parabola_tool :: proc(
    state: ^appcore.Euclid_General_State,
    previous: shapemodel.Shape_Parabola_Tool) -> i32 {
    return bridge_scene.set_parabola_tool_geometry(state, {
        focal_distance = previous.focal_distance,
        link_length = previous.link_length,
        rotation = previous.rotation,
        parameter_start = previous.parameter_start,
        parameter_finish = previous.parameter_finish,
        parameter = previous.parameter,
    })
}

// Start an analytic hyperbola with its branch selection and native tool sequence.
animation_recording_playback_start_hyperbola :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    _, valid := action.payload.(recording.Recording_Hyperbola_Payload)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    request := animation_recording_playback_hyperbola_request(action, predicted)
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome == .Started {
        animation_recording_playback_create_hyperbola_and_admit(
            state, playback, action, predicted, plan)
    }
}

// Build the same full-duration hyperbola sequence used by live Terminal playback.
animation_recording_playback_hyperbola_request :: proc(
    action: recording.Recording_Action,
    entity: shapemodel.Shape_Entity) -> modifier.Modifier_Request {
    payload, _ := action.payload.(recording.Recording_Hyperbola_Payload)
    values := recording.recording_action_values(action)
    return {
        kind = .Hyperbola_Sequence,
        entity = shapemodel.shape_entity_pack(entity),
        duration = values.duration,
        start_position = payload.center,
        third_position = {
            payload.parameter_start,
            payload.parameter_finish,
            payload.draw_parameter,
        },
        displacement = {payload.semiminor, 0, 0},
        angle = payload.rotation,
        radius = payload.semimajor,
        brush = values.brush,
        color_packed = values.color_packed,
        scalar = RECORDING_PLAYBACK_CURVE_TOOL_TOP_Z,
        integer = int(payload.branches),
    }
}

// Configure and publish the hyperbola after its branch-aware sequence is reserved.
animation_recording_playback_create_hyperbola_and_admit :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    predicted: shapemodel.Shape_Entity,
    plan: Playback_Recipe_Plan) {
    payload, _ := action.payload.(recording.Recording_Hyperbola_Payload)
    style, style_valid := animation_recording_playback_style(action)
    old_tool, tool_found := shapemodel.shape_component_get(
        &state^.shape_world.hyperbola_tools, &state^.shape_world.registry,
        state^.world_hyperbola_tool)
    previous_tool: shapemodel.Shape_Hyperbola_Tool
    if tool_found {
        previous_tool = old_tool^
    }
    if !style_valid || !tool_found ||
       !animation_recording_playback_set_hyperbola_tool(state, payload) {
        animation_recording_playback_reject(state, plan.reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    if !animation_recording_playback_publish_hyperbola(
        state, payload, predicted, style) {
        animation_recording_playback_abort_hyperbola_creation(
            state, playback, plan.reservation, previous_tool)
        return
    }
    result := animation_recording_playback_admit_recipe(
        state, playback, action, plan)
    if result != .Started {
        if animation_recording_playback_restore_hyperbola_tool(
            state, previous_tool) != bridgemodel.BRIDGE_STATUS_OK {
            log.error("recording_playback_hyperbola_tool_restore_failed")
            animation_recording_playback_fail(playback, .Operation_Failed)
        }
    }
}

// Publish the saved hyperbola and remove it if the predicted identity changed.
animation_recording_playback_publish_hyperbola :: proc(
    state: ^appcore.Euclid_General_State,
    payload: recording.Recording_Hyperbola_Payload,
    predicted: shapemodel.Shape_Entity,
    style: shapes.Shape_Style) -> bool {
    curve, status := shapes.world_create_hyperbola(&state^.shape_world, {
        branches = shapemodel.Hyperbola_Branches(payload.branches),
        center = payload.center,
        semimajor = payload.semimajor,
        semiminor = payload.semiminor,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        draw_parameter = payload.parameter_start,
        style = style,
    })
    if status == .Ok && curve == predicted {
        return true
    }
    if status == .Ok {
        _ = shapemodel.shape_world_remove_last_hyperbola(&state^.shape_world, curve)
    }
    return false
}

// Restore the shared tool and reject a failed hyperbola publication.
animation_recording_playback_abort_hyperbola_creation :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    reservation: operations.Active_Operation_Reservation,
    previous_tool: shapemodel.Shape_Hyperbola_Tool) {
    if animation_recording_playback_restore_hyperbola_tool(
        state, previous_tool) != bridgemodel.BRIDGE_STATUS_OK {
        log.error("recording_playback_hyperbola_tool_restore_failed")
    }
    animation_recording_playback_reject(state, reservation)
    animation_recording_playback_fail(playback, .Operation_Failed)
}

// Apply a saved hyperbola's rail geometry before its initial native sample.
animation_recording_playback_set_hyperbola_tool :: proc(
    state: ^appcore.Euclid_General_State,
    payload: recording.Recording_Hyperbola_Payload) -> bool {
    return bridge_scene.set_hyperbola_tool_geometry(state, {
        semimajor = payload.semimajor,
        semiminor = payload.semiminor,
        rotation = payload.rotation,
        parameter_start = payload.parameter_start,
        parameter_finish = payload.parameter_finish,
        parameter = payload.parameter_start,
        rail_half_length = payload.rail_half_length,
    }) == bridgemodel.BRIDGE_STATUS_OK
}

// Restore the shared hyperbola tool after a failed playback admission.
animation_recording_playback_restore_hyperbola_tool :: proc(
    state: ^appcore.Euclid_General_State,
    previous: shapemodel.Shape_Hyperbola_Tool) -> i32 {
    return bridge_scene.set_hyperbola_tool_geometry(state, {
        semimajor = previous.semimajor,
        semiminor = previous.semiminor,
        rotation = previous.rotation,
        parameter_start = previous.parameter_start,
        parameter_finish = previous.parameter_finish,
        parameter = previous.parameter,
        rail_half_length = previous.rail_half_length,
    })
}

// Replay one temporary highlight through the native tool sequence operation.
animation_recording_playback_start_highlight :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    request, valid := animation_recording_playback_highlight_request(action)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    plan, outcome := animation_recording_playback_prepare_recipe(
        state, playback, action, request)
    if outcome == .Started {
        _ = animation_recording_playback_admit_recipe(
            state, playback, action, plan)
    }
}

// Resolve persistent tool sentinels and copied style into the native request.
animation_recording_playback_highlight_request :: proc(
    action: recording.Recording_Action) -> (modifier.Modifier_Request, bool) {
    values := recording.recording_action_values(action)
    if !values.valid {
        return {}, false
    }
    #partial switch payload in action.payload {
    case recording.Recording_Pen_Highlight_Payload:
        return {
            kind = .Pen_Highlight,
            entity = 0,
            second_entity = 1,
            duration = payload.duration,
            start_position = payload.start_position,
            second_position = payload.end_position,
            radius = payload.tool_length,
            angle = payload.tool_angle,
            brush = payload.tool_length,
            color_packed = payload.color_packed,
        }, action.kind == .Pen_Highlight
    case recording.Recording_Compass_Highlight_Payload:
        return {
            kind = .Compass_Highlight_Sequence,
            entity = 2,
            second_entity = 3,
            duration = payload.duration,
            start_position = payload.center,
            second_position = payload.start_position,
            angle = payload.angle,
            radius = payload.radius,
            color_packed = payload.color_packed,
            flag = payload.filled,
        }, action.kind == .Compass_Highlight
    }
    return {}, false
}

// Start an ordered polygon trace after reserving every fresh identity and claim.
animation_recording_playback_start_polygon :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    payload, valid := action.payload.(recording.Recording_Polygon_Payload)
    style, style_valid := animation_recording_playback_style(action)
    count := int(action.identity_count) - 1
    predicted, available := animation_recording_playback_predict_entities(
        state, count + 1)
    if !valid || !style_valid || count < 3 || count > 5 || !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    submission, claims_valid :=
        animation_recording_playback_polygon_submission(
            playback, action, payload, predicted, count)
    if !claims_valid {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    reservation, outcome := animation_recording_playback_reserve(
        state, playback, submission)
    if outcome != .Started {
        return
    }
    positions := payload.vertices
    if !animation_recording_playback_create_polygon(
        state, positions[:count], style, predicted) {
        animation_recording_playback_reject(state, reservation)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    plan := animation_recording_playback_polygon_plan(
        submission, reservation, predicted, count + 1)
    _ = animation_recording_playback_admit_recipe(state, playback, action, plan)
}

// Assemble the committed polygon identities for the active recipe.
animation_recording_playback_polygon_plan :: proc(
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation,
    predicted: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity,
    count: int) -> Playback_Recipe_Plan {
    plan: Playback_Recipe_Plan = {
        submission = submission,
        reservation = reservation,
        identity_count = count,
        host = submission.modifier_request.entity,
    }
    for index in 0..<count {
        plan.identities[index] = shapemodel.shape_entity_pack(predicted[index])
    }
    return plan
}

// Construct and verify the polygon identity suffix after native reservation.
animation_recording_playback_create_polygon :: proc(
    state: ^appcore.Euclid_General_State,
    positions: []geometry.Vector3,
    style: shapes.Shape_Style,
    predicted: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity) ->
        bool {
    count := len(positions)
    vertices: [modifier.POLYGON_TRACE_VERTEX_CAPACITY]shapemodel.Shape_Entity
    polygon, status := shapes.world_create_polygon_into(
        &state^.shape_world, positions, style, vertices[:count])
    if status == .Ok && polygon.shape == predicted[0] &&
       animation_recording_playback_polygon_entities_match(
           vertices[:count], predicted, count) {
        return true
    }
    if status == .Ok {
        _ = shapemodel.shape_world_remove_last_polygon(
            &state^.shape_world, polygon.shape, vertices[0], vertices[1])
    }
    return false
}

// Build the polygon trace request and claim its predicted identity suffix.
animation_recording_playback_polygon_submission :: proc(
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    payload: recording.Recording_Polygon_Payload,
    predicted: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity,
    count: int) -> (operations.Active_Operation_Submission_Request, bool) {
    trace: modifier.Polygon_Trace = {
        count = count,
    }
    for index in 0..<count {
        trace.vertices[index] = {
            entity = shapemodel.shape_entity_pack(predicted[index + 1]),
            position = payload.vertices[index],
        }
    }
    request: modifier.Modifier_Request = {
        kind = .Identity,
        entity = shapemodel.shape_entity_pack(predicted[0]),
        duration = payload.duration,
        radius = RECORDING_PLAYBACK_POINT_RADIUS,
        color_packed = payload.color_packed,
    }
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_POLYGON_TRACE,
        request_id = animation_recording_playback_operation_id(
            playback^.request.request_id, action.sequence),
        session_generation = playback^.request.session_generation,
        runtime_generation = playback^.request.runtime_generation,
        animation_generation = playback^.request.animation_generation,
        consumer = .Native,
        modifier_request = request,
        polygon_trace = trace,
    }
    claims_valid := animation_recording_playback_polygon_claims(
        &submission, predicted, count + 1)
    return submission, claims_valid
}

// Predict a contiguous entity suffix without changing shape registry state.
animation_recording_playback_predict_entities :: proc(
    state: ^appcore.Euclid_General_State, count: int) -> (
    [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity, bool) {
    entities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity
    registry := &state^.shape_world.registry
    if count <= 0 || count > len(entities) ||
       int(registry.entity_count) + count > shapemodel.MAX_SHAPE_ENTITIES {
        return entities, false
    }
    for offset in 0..<count {
        index := int(registry.entity_count) + offset
        generation := registry.generations[index]
        if generation == shapemodel.SHAPE_ENTITY_INVALID_GENERATION {
            generation = 1
        }
        entities[offset] = {
            slot = u32(index + 1),
            generation = generation,
        }
    }
    return entities, true
}

// Add one native claim for each predicted polygon identity.
animation_recording_playback_polygon_claims :: proc(
    submission: ^operations.Active_Operation_Submission_Request,
    entities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity,
    count: int) -> bool {
    for index in 0..<count {
        if !animation_recording_playback_add_claim(
            submission, shapemodel.shape_entity_pack(entities[index])) {
            return false
        }
    }
    return true
}

// Verify the constructor published each predicted polygon vertex in order.
animation_recording_playback_polygon_entities_match :: proc(
    vertices: []shapemodel.Shape_Entity,
    predicted: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity,
    count: int) -> bool {
    for index in 0..<count {
        if vertices[index] != predicted[index + 1] {
            return false
        }
    }
    return true
}

// Construct and reveal a circle region once, then advance its native wait.
animation_recording_playback_start_circle_region :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    dt: f32) {
    payload, valid := action.payload.(recording.Recording_Circle_Region_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    if !playback^.current_action_started &&
       !animation_recording_playback_create_region(
           state, playback, action, payload, style) {
        return
    }
    playback^.wait_elapsed += f64(dt)
    if playback^.wait_elapsed < f64(payload.duration) {
        return
    }
    runtime_host, found := animation_recording_playback_resolve(
        playback, action.identities[0])
    if !found || !animation_recording_playback_set_visibility(
        state, runtime_host, true) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.action_active = false
    playback^.current_action_started = false
}

// Publish fresh region identities only after its reveal command commits.
animation_recording_playback_create_region :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    payload: recording.Recording_Circle_Region_Payload,
    style: shapes.Shape_Style) -> bool {
    predicted, available := animation_recording_playback_predict_entities(state, 3)
    if !available {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    if payload.kind != .Lens && payload.kind != .Lune {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return false
    }
    input := animation_recording_playback_region_input(payload, style)
    region, status := animation_recording_playback_construct_region(
        state, payload.kind, input)
    if status != .Ok ||
       !animation_recording_playback_region_entities_match(region, predicted) {
        if status == .Ok {
            animation_recording_playback_discard_region(state, region)
        }
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    if !animation_recording_playback_reveal_and_register_region(
        state, playback, action, payload, region) {
        return false
    }
    playback^.current_action_started = true
    return true
}

// Assemble constructor inputs from the immutable recorded region geometry.
animation_recording_playback_region_input :: proc(
    payload: recording.Recording_Circle_Region_Payload,
    style: shapes.Shape_Style) -> shapes.Circle_Region_Input {
    return {
        first_center = payload.first_center,
        second_center = payload.second_center,
        first_radius = payload.first_radius,
        second_radius = payload.second_radius,
        style = style,
    }
}

// Commit reveal work before registering the new region identities.
animation_recording_playback_reveal_and_register_region :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    payload: recording.Recording_Circle_Region_Payload,
    region: shapemodel.Shape_Circle_Region_Handle) -> bool {
    host := shapemodel.shape_entity_pack(region.shape)
    if !animation_recording_playback_reveal_region(
        state, playback, action.sequence, host, payload.duration) {
        animation_recording_playback_discard_region(state, region)
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    animation_recording_playback_register_region(playback, action, region, host)
    return true
}

// Register a committed region host and its ordered defining centers.
animation_recording_playback_register_region :: proc(
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    region: shapemodel.Shape_Circle_Region_Handle,
    host: u64) {
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = host
    identities[1] = shapemodel.shape_entity_pack(region.first_center)
    identities[2] = shapemodel.shape_entity_pack(region.second_center)
    animation_recording_playback_register_identities(
        playback, action, identities, 3, host)
}

// Construct a lens or lune through the matching shape-world constructor.
animation_recording_playback_construct_region :: proc(
    state: ^appcore.Euclid_General_State,
    kind: recording.Circle_Region_Kind,
    input: shapes.Circle_Region_Input) -> (
        shapemodel.Shape_Circle_Region_Handle, shapemodel.Shape_World_Status) {
    switch kind {
    case .Lens:
        return shapes.world_create_lens(&state^.shape_world, input)
    case .Lune:
        return shapes.world_create_lune(&state^.shape_world, input)
    }
    return {}, .Invalid_Argument
}

// Verify the constructor appended exactly the predicted region identity suffix.
animation_recording_playback_region_entities_match :: proc(
    region: shapemodel.Shape_Circle_Region_Handle,
    predicted: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]shapemodel.Shape_Entity) ->
        bool {
    return region.shape == predicted[0] &&
        region.first_center == predicted[1] &&
        region.second_center == predicted[2]
}

// Roll back the exact region suffix when native reveal admission fails.
animation_recording_playback_discard_region :: proc(
    state: ^appcore.Euclid_General_State,
    region: shapemodel.Shape_Circle_Region_Handle) {
    _ = shapemodel.shape_world_remove_last_circle_region(
        &state^.shape_world, region.shape,
        region.first_center, region.second_center)
}

// Commit a native owner-controlled reveal request for one playback region.
animation_recording_playback_reveal_region :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    sequence: u64,
    host: u64,
    duration: f32) -> bool {
    producer_id := animation_recording_playback_operation_id(
        playback^.request.request_id, sequence)
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(state, batch, producer_id)
    defer bridge_scene.end_scene_command_batch(state)
    command, captured := bridge_scene.append_scene_command(state, .Reveal_Region)
    if !captured || command == nil {
        return false
    }
    command^.entity = host
    command^.reveal = {
        kind = .Region,
        owner_entity = host,
        duration = duration,
    }
    bridge_scene.end_scene_command_batch(state)
    return bridge_scene.commit_scene_command_batch(state, batch)
}

// Create, reveal, and wait for a saved label at its FIFO action boundary.
animation_recording_playback_start_label :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    dt: f32) {
    payload, valid := action.payload.(recording.Recording_Label_Payload)
    style, style_valid := animation_recording_playback_style(action)
    if !valid || !style_valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    if !playback^.current_action_started &&
       !animation_recording_playback_create_label(
           state, playback, action, payload, style) {
        return
    }
    playback^.wait_elapsed += f64(dt)
    if playback^.wait_elapsed < f64(payload.duration) {
        return
    }
    runtime_host, found := animation_recording_playback_resolve(
        playback, action.identities[0])
    if !found || !animation_recording_playback_set_visibility(
        state, runtime_host, true) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.action_active = false
    playback^.current_action_started = false
}

// Create a label and publish its identity only after reveal admission.
animation_recording_playback_create_label :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    payload: recording.Recording_Label_Payload,
    style: shapes.Shape_Style) -> bool {
    host, revealed := animation_recording_playback_create_revealed_label(
        state, playback, action.sequence, payload, style)
    if !revealed {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return false
    }
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identities[0] = host
    animation_recording_playback_register_identities(
        playback, action, identities, 1, host)
    playback^.current_action_started = true
    return true
}

// Create and reveal a label, removing it if native publication fails.
animation_recording_playback_create_revealed_label :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    sequence: u64,
    payload: recording.Recording_Label_Payload,
    style: shapes.Shape_Style) -> (u64, bool) {
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !available {
        return 0, false
    }
    source_bytes := payload.source
    source := string(source_bytes[:int(payload.source_length)])
    label, status := shapes.world_create_label(&state^.shape_world, {
        source = source,
        mime = .Text_Plain,
        position = payload.position,
        style = style,
    })
    if status != .Ok || label.entity != predicted {
        if status == .Ok {
            _ = shapemodel.shape_world_remove_last_label(
                &state^.shape_world, label.entity)
        }
        return 0, false
    }
    host := shapemodel.shape_entity_pack(label.entity)
    if !animation_recording_playback_reveal_label(
        state, playback, sequence, host, payload.duration) {
        _ = shapemodel.shape_world_remove_last_label(
            &state^.shape_world, label.entity)
        return 0, false
    }
    return host, true
}

// Commit a native owner-controlled reveal request for one playback label.
animation_recording_playback_reveal_label :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    sequence: u64,
    host: u64,
    duration: f32) -> bool {
    producer_id := animation_recording_playback_operation_id(
        playback^.request.request_id, sequence)
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(state, batch, producer_id)
    defer bridge_scene.end_scene_command_batch(state)
    command, captured := bridge_scene.append_scene_command(state, .Reveal_Label)
    if !captured || command == nil {
        return false
    }
    command^.entity = host
    command^.reveal = {
        kind = .Label,
        owner_entity = host,
        duration = duration,
    }
    bridge_scene.end_scene_command_batch(state)
    return bridge_scene.commit_scene_command_batch(state, batch)
}

// Start an activation-sampled ordered transform through native group storage.
animation_recording_playback_start_transform :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action) {
    payload, valid := action.payload.(recording.Recording_Transform_Payload)
    if !valid {
        animation_recording_playback_fail(playback, .Invalid_Actions)
        return
    }
    snapshot := animation_recording_playback_transform_snapshot(
        state, playback, payload)
    if !snapshot.valid || (payload.kind == .Reflect &&
        !animation_recording_playback_reflection_valid(
            snapshot.group, payload.axis_a, payload.axis_b)) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    animation_recording_playback_submit_transform(
        state, playback, action, snapshot.group, snapshot.request)
}

// Reserve and start one immutable native group-transform operation.
animation_recording_playback_submit_transform :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    group: operations.Active_Operation_Group_Transform,
    request: modifier.Modifier_Request) {
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_GROUP_TRANSFORM,
        request_id = animation_recording_playback_operation_id(
            playback^.request.request_id, action.sequence),
        session_generation = playback^.request.session_generation,
        runtime_generation = playback^.request.runtime_generation,
        animation_generation = playback^.request.animation_generation,
        consumer = .Native,
        modifier_request = request,
        group_transform = group,
    }
    if !active_operation_add_group_transform_claims(&submission) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    reservation, outcome := animation_recording_playback_reserve(
        state, playback, submission)
    if outcome != .Started {
        return
    }
    animation_recording_playback_start_reserved_transform(
        state, playback, reservation, submission)
}

// Start a reserved group transform and retain its native execution handles.
animation_recording_playback_start_reserved_transform :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    reservation: operations.Active_Operation_Reservation,
    submission: operations.Active_Operation_Submission_Request) {
    _, status := active_operation_start_reserved_modifier(
        state, reservation, submission)
    if status != .Ok {
        _, consume_status := active_operation_consume_native_outcome(
            state, reservation.outcome)
        if consume_status != .Ok {
            animation_recording_playback_fail(playback, .Operation_Failed)
            return
        }
        if status == .Conflict {
            return
        }
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.active_execution_index = reservation.execution.index
    playback^.active_execution_generation = reservation.execution.generation
    playback^.active_outcome_index = reservation.outcome.index
    playback^.active_outcome_generation = reservation.outcome.generation
}

// Resolve fresh targets and sample their positions and optional orientation.
animation_recording_playback_transform_snapshot :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    payload: recording.Recording_Transform_Payload) -> Playback_Transform_Snapshot {
    group: operations.Active_Operation_Group_Transform = {
        count = int(playback^.current_action.identity_count),
    }
    for index in 0..<group.count {
        runtime_identity, found := animation_recording_playback_resolve(
            playback, playback^.current_action.identities[index])
        if !found {
            return {}
        }
        entity := shapemodel.shape_entity_unpack(runtime_identity)
        transform, has_transform := shapemodel.shape_component_get(
            &state^.shape_world.transforms, &state^.shape_world.registry, entity)
        if !has_transform {
            return {}
        }
        group.targets[index] = {
            entity = runtime_identity,
            start_position = transform.position,
        }
    }
    if payload.host_identity != 0 {
        _, found := animation_recording_playback_resolve(
            playback, payload.host_identity)
        if !found {
            return {}
        }
    }
    if !animation_recording_playback_transform_orientation(
        state, playback, payload, &group) {
        return {}
    }
    request := animation_recording_playback_transform_request(payload, group)
    return {
        group = group,
        request = request,
        valid = modifier.modifier_request_valid(request),
    }
}

// Sample an oriented host only for the rotation operation that will update it.
animation_recording_playback_transform_orientation :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback,
    payload: recording.Recording_Transform_Payload,
    group: ^operations.Active_Operation_Group_Transform) -> bool {
    if !payload.oriented || payload.kind == .Translate {
        return true
    }
    runtime_host, found := animation_recording_playback_resolve(
        playback, payload.host_identity)
    if !found {
        return false
    }
    entity := shapemodel.shape_entity_unpack(runtime_host)
    orientation, has_orientation := shapemodel.shape_component_get(
        &state^.shape_world.orientations, &state^.shape_world.registry, entity)
    if !has_orientation {
        return false
    }
    q := orientation.orientation
    group^.orientation = {q.x, q.y, q.z, q.w}
    group^.orientation_entity = runtime_host
    group^.oriented = true
    return true
}

// Build one native rigid request from the saved intent and sampled first target.
animation_recording_playback_transform_request :: proc(
    payload: recording.Recording_Transform_Payload,
    group: operations.Active_Operation_Group_Transform) -> modifier.Modifier_Request {
    kind := modifier.Modifier_Kind.Translate_Point
    if payload.kind != .Translate {
        kind = .Rotate_Point
    }
    angle := payload.angle
    if payload.kind == .Reflect {
        angle = f32(math.PI)
    }
    return {
        kind = kind,
        entity = group.targets[0].entity,
        elapsed = 0,
        duration = payload.duration,
        start_position = group.targets[0].start_position,
        displacement = payload.displacement,
        axis_a = payload.axis_a,
        axis_b = payload.axis_b,
        angle = angle,
    }
}

// Reject a directed reflection whose line is not in the sampled target plane.
animation_recording_playback_reflection_valid :: proc(
    group: operations.Active_Operation_Group_Transform,
    axis_a, axis_b: geometry.Vector3) -> bool {
    normal := animation_recording_playback_reflection_normal(
        group, axis_a, axis_b - axis_a)
    normal_length := linalg.length(normal)
    if normal_length <= RECORDING_PLAYBACK_TRANSFORM_EPS {
        return true
    }
    axis := axis_b - axis_a
    axis_length := linalg.length(axis)
    if math.abs(linalg.dot(normal, axis)) >
       1e-5 * normal_length * axis_length {
        return false
    }
    return animation_recording_playback_reflection_targets_in_plane(
        group, axis_a, normal, normal_length)
}

// Derive the target plane normal from the sampled host or point group.
animation_recording_playback_reflection_normal :: proc(
    group: operations.Active_Operation_Group_Transform,
    origin, axis: geometry.Vector3) -> geometry.Vector3 {
    if group.oriented {
        x, y, z, w := group.orientation[0], group.orientation[1],
            group.orientation[2], group.orientation[3]
        normal: geometry.Vector3 = {
            2 * (x * z + w * y),
            2 * (y * z - w * x),
            1 - 2 * (x * x + y * y),
        }
        return normal
    }
    return animation_recording_playback_point_group_normal(group, origin, axis)
}

// Require every activation-sampled target to lie in the reflection plane.
animation_recording_playback_reflection_targets_in_plane :: proc(
    group: operations.Active_Operation_Group_Transform,
    origin, normal: geometry.Vector3, normal_length: f32) -> bool {
    for index in 0..<group.count {
        target := group.targets[index]
        delta := target.start_position - origin
        delta_length := linalg.length(delta)
        if delta_length < 1 {
            delta_length = 1
        }
        if math.abs(linalg.dot(normal, delta)) >
            1e-5 * normal_length * delta_length {
            return false
        }
    }
    return true
}

// Find a plane normal from the directed axis and activation-time point group.
animation_recording_playback_point_group_normal :: proc(
    group: operations.Active_Operation_Group_Transform,
    origin, axis: geometry.Vector3) -> geometry.Vector3 {
    for index in 0..<group.count {
        target := group.targets[index]
        delta := target.start_position - origin
        normal: geometry.Vector3 = {
            axis.y * delta.z - axis.z * delta.y,
            axis.z * delta.x - axis.x * delta.z,
            axis.x * delta.y - axis.y * delta.x,
        }
        if linalg.length(normal) > RECORDING_PLAYBACK_TRANSFORM_EPS {
            return normal
        }
    }
    return {}
}

// Build circle input with the live compass joints required by its native recipe.
animation_recording_playback_circle_request :: proc(
    state: ^appcore.Euclid_General_State,
    action: recording.Recording_Action,
    entity: u64) -> (modifier.Modifier_Request, bool) {
    kind := modifier.Modifier_Kind.Construct_Circle
    payload, valid := action.payload.(recording.Recording_Circle_Payload)
    if !valid {
        return {}, false
    }
    if payload.filled {
        kind = .Construct_Filled_Circle
    }
    compass_joint1 := shapemodel.shape_entity_pack(state^.world_compass.joint1)
    compass_joint2 := shapemodel.shape_entity_pack(state^.world_compass.joint2)
    request, request_valid := animation_recording_playback_modifier_request(
        action, kind, entity, compass_joint1, compass_joint2)
    if !request_valid {
        return {}, false
    }
    start_position, start_valid := animation_recording_playback_circle_start(action)
    if !start_valid {
        return {}, false
    }
    request.start_position = payload.center
    request.second_position = start_position
    request.radius = payload.radius
    request.angle = payload.sweep_theta
    request.flag = payload.filled
    return request, true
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
    if action.kind == .Line || action.kind == .Cycloid {
        _ = animation_recording_playback_add_claim(
            &submission, request.second_entity)
        _ = animation_recording_playback_add_claim(
            &submission, request.third_entity)
    }
    _ = active_operation_add_modifier_tool_claims(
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
        identity_count = 1,
        host = request.entity,
    }
    plan.identities[0] = request.entity
    if action.kind == .Line || action.kind == .Cycloid {
        plan.identities[0] = request.entity
        plan.identities[1] = request.second_entity
        plan.identities[2] = request.third_entity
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
    if action.kind != .Pen_Highlight && action.kind != .Compass_Highlight {
        animation_recording_playback_register_identities(
            playback, action, plan.identities, plan.identity_count, plan.host)
    }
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
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64) -> bool {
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
    case .Cycloid:
        return shapemodel.shape_world_remove_last_cycloid(
            &state^.shape_world, {
                shape = shapemodel.shape_entity_unpack(identities[0]),
                first = shapemodel.shape_entity_unpack(identities[1]),
                second = shapemodel.shape_entity_unpack(identities[2]),
            }) == .Ok
    case .Trochoid:
        return shapemodel.shape_world_remove_last_trochoid(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Polygon:
        return shapemodel.shape_world_remove_last_polygon(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0]),
            shapemodel.shape_entity_unpack(identities[1]),
            shapemodel.shape_entity_unpack(identities[2])) == .Ok
    case .Circle_Region:
        return shapemodel.shape_world_remove_last_circle_region(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0]),
            shapemodel.shape_entity_unpack(identities[1]),
            shapemodel.shape_entity_unpack(identities[2])) == .Ok
    case .Label:
        return shapemodel.shape_world_remove_last_label(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Parabola:
        return shapemodel.shape_world_remove_last_parabola(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Hyperbola:
        return shapemodel.shape_world_remove_last_hyperbola(
            &state^.shape_world,
            shapemodel.shape_entity_unpack(identities[0])) == .Ok
    case .Pen_Highlight, .Compass_Highlight:
        return true
    case .Transform, .Hide, .Show, .Clear, .Wait:
        return false
    }
    return false
}

// Record local-to-runtime identities only after construction admission succeeds.
animation_recording_playback_register_identities :: proc(
    playback: ^recording.Playback,
    action: recording.Recording_Action,
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
    identity_count: int,
    host: u64) {
    for index in 0..<identity_count {
        slot := playback^.local_identity_count
        playback^.local_identities[slot] = action.identities[index]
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
    host, first, second: u64) -> (modifier.Modifier_Request, bool) {
    values := recording.recording_action_values(action)
    if !values.valid {
        return {}, false
    }
    return {
        kind = kind,
        entity = host,
        second_entity = first,
        third_entity = second,
        duration = values.duration,
        brush = values.brush,
        color_packed = values.color_packed,
    }, true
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
    action: recording.Recording_Action) -> (shapes.Shape_Style, bool) {
    values := recording.recording_action_values(action)
    if !values.valid {
        return {}, false
    }
    return {
        color = color.Color_RGBA8{
            u8(values.color_packed & 0xff),
            u8((values.color_packed >> 8) & 0xff),
            u8((values.color_packed >> 16) & 0xff),
            u8((values.color_packed >> 24) & 0xff),
        },
        brush_size = values.brush,
    }, true
}

// Recreate the start point from the signed circle angle without changing its sweep.
animation_recording_playback_circle_start :: proc(
    action: recording.Recording_Action) -> (geometry.Vector3, bool) {
    payload, valid := action.payload.(recording.Recording_Circle_Payload)
    if !valid {
        return {}, false
    }
    return {
        payload.center.x + payload.radius * math.cos(payload.start_theta),
        payload.center.y + payload.radius * math.sin(payload.start_theta),
        payload.center.z,
    }, true
}

// Create the hidden zero-sweep host used by the native circle recipe.
animation_recording_playback_create_arc :: proc(
    world: ^shapemodel.Shape_World,
    action: recording.Recording_Action) -> (
        shapemodel.Shape_Arc_Handle, shapemodel.Shape_World_Status) {
    payload, valid := action.payload.(recording.Recording_Circle_Payload)
    if !valid {
        return {}, .Illegal_State
    }
    style, style_valid := animation_recording_playback_style(action)
    if !style_valid {
        return {}, .Illegal_State
    }
    input: shapes.Arc_Input = {
        center = payload.center,
        radius = payload.radius,
        start_theta = payload.start_theta,
        sweep_theta = 0,
        style = style,
    }
    if payload.filled {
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
    action := playback^.current_action
    if action.kind == .Circle_Region && playback^.current_action_started {
        host, found := animation_recording_playback_resolve(
            playback, action.identities[0])
        if !found || !animation_recording_playback_reveal_region(
            state, playback, action.sequence, host, 0) {
            log.error("recording_playback_region_reveal_cancel_failed")
        }
    }
    if !animation_recording_playback_discard_operation(state, playback) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    for identity in playback^.host_identities[:playback^.host_identity_count] {
        _ = animation_recording_playback_set_visibility(state, identity, false)
    }
    if !animation_retire_persistent_tools(state) {
        animation_recording_playback_fail(playback, .Operation_Failed)
        return
    }
    playback^.action_active = false
    playback^.current_action_started = false
    playback^.status = .Cancelled
}

// Release the native outcome whether the operation is still live or already retired.
animation_recording_playback_discard_operation :: proc(
    state: ^appcore.Euclid_General_State,
    playback: ^recording.Playback) -> bool {
    if playback^.active_execution_generation == 0 {
        return true
    }
    execution: operations.Active_Operation_Handle = {
        index = playback^.active_execution_index,
        generation = playback^.active_execution_generation,
    }
    status := active_operation_cancel_on_display(state, execution)
    if status != .Ok && status != .Invalid_Handle {
        return false
    }
    outcome: operations.Active_Operation_Outcome_Handle = {
        index = playback^.active_outcome_index,
        generation = playback^.active_outcome_generation,
    }
    _, consumed := active_operation_consume_native_outcome(state, outcome)
    if consumed != .Ok {
        return false
    }
    animation_recording_playback_clear_active_operation(playback)
    return true
}

// Publish one terminal execution failure with an explicit diagnostic.
animation_recording_playback_fail :: proc(
    playback: ^recording.Playback,
    failure: recording.Playback_Failure) {
    playback^.failure = failure
    playback^.status = .Failed
    playback^.action_active = false
    playback^.completion_requested = false
    playback^.restart_requested = false
    log.errorf("recording_playback_failed request_id=%d cursor=%d failure=%d",
        playback^.request.request_id, playback^.cursor, int(failure))
}

// Derive a collision-separated native operation identity from a playback request.
animation_recording_playback_operation_id :: proc(
    request_id, sequence: u64) -> u64 {
    return RECORDING_PLAYBACK_OPERATION_PREFIX |
        (request_id << RECORDING_PLAYBACK_SEQUENCE_BITS) | sequence
}
