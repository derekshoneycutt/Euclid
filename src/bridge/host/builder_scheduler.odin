package julia_host

import buildermodel "../../animation/builder"
import core "../../core"
import bridge_scene "../scene"
import bridgemodel "../model"
import color "../../core/color"
import geometry "../../core/geometry"
import operations "../../animation/operations"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import particles "../../particles"
import collections "../../collections"
import storage "../../core/storage"
import projection "../../view/world/projection"
import math "core:math"
import crypto "core:crypto"
import uuid "core:encoding/uuid"
import "core:log"

BUILDER_POINT_DURATION :: f32(5.5)
BUILDER_LINE_DURATION :: f32(7.5)
BUILDER_CIRCLE_DURATION :: f32(8.0)
BUILDER_REQUEST_ID_PREFIX :: u64(1) << 63
BUILDER_OWNED_ENTITY_CAPACITY :: buildermodel.BUILDER_POINT_CAPACITY +
    buildermodel.BUILDER_LINE_CAPACITY * 3 +
    buildermodel.BUILDER_CIRCLE_CAPACITY

Builder_Owned_Entity_Map :: struct {
    base_slot: u32,
    max_slot: u32,
    occupied: [BUILDER_OWNED_ENTITY_CAPACITY]bool,
}

Builder_Status :: enum u8 {
    Ok,
    Idle,
    Waiting,
    Retry,
    Invalid_Argument,
    Invalid_State,
    Queue_Full,
    Point_Capacity_Full,
    Line_Capacity_Full,
    Circle_Capacity_Full,
    Stale_Identity,
    Point_Not_Found,
    Line_Not_Found,
    Circle_Not_Found,
    Native_Failure,
    Failed,
    Retirement_Unsafe,
}

// Return the logical point, construction command, and admission outcome together.
Builder_Point_Enqueue_Result :: struct {
    point: buildermodel.Point_Identity,
    command: buildermodel.Command_Identity,
    status: Builder_Status,
}

// Return the logical line, construction command, and admission outcome together.
Builder_Line_Enqueue_Result :: struct {
    line: buildermodel.Line_Identity,
    command: buildermodel.Command_Identity,
    status: Builder_Status,
}

// Return the resolved geometry and admission outcome for one circle construction.
Builder_Circle_Enqueue_Result :: struct {
    circle: buildermodel.Circle_Identity,
    command: buildermodel.Command_Identity,
    circle_geometry: buildermodel.Circle_Geometry,
    status: Builder_Status,
}

// Return the resolved geometry and admission outcome for one line move.
Builder_Line_Move_Enqueue_Result :: struct {
    command: buildermodel.Command_Identity,
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    status: Builder_Status,
}

// Return the complete admitted circle geometry and its FIFO command identity.
Builder_Circle_Move_Enqueue_Result :: struct {
    command: buildermodel.Command_Identity,
    circle_geometry: buildermodel.Circle_Geometry,
    status: Builder_Status,
}

// Begin one native Builder generation over the current shape-world prefix.
builder_begin :: proc(state: ^core.Euclid_General_State) -> Builder_Status {
    if state == nil || state^.builder.generation != 0 ||
        state^.scene_command_batch_target != nil {
        return .Invalid_State
    }
    if !shapemodel.shape_world_baseline_is_frozen(&state^.shape_world) &&
        (shapemodel.shape_world_has_frozen_baseline_storage(&state^.shape_world) ||
            shapemodel.shape_world_freeze_baseline(&state^.shape_world) != .Ok) {
        return .Invalid_State
    }
    state^.builder = {
        generation = 1,
        next_command_id = 1,
        next_point_id = 1,
        next_line_id = 1,
        next_circle_id = 1,
        base_entity_count = state^.shape_world.registry.entity_count,
        color = buildermodel.BUILDER_DEFAULT_COLOR,
        brush_size = buildermodel.BUILDER_DEFAULT_BRUSH_SIZE,
        placement_status = .Ready,
    }
    return .Ok
}

// Start a clean-slate Builder take and record only successfully admitted shapes.
builder_start_recording :: proc(state: ^core.Euclid_General_State) -> Builder_Status {
    if state == nil {
        return .Invalid_Argument
    }
    restart_status := builder_restart(state)
    if restart_status != .Ok {
        return restart_status
    }
    runtime := &state^.builder
    runtime.stopped_take = {}
    begin_status := buildermodel.builder_take_begin(runtime, &state^.animation_memory)
    if begin_status != .Ok {
        return .Native_Failure
    }
    if runtime.next_take_serial == max(u64) {
        buildermodel.builder_take_detach_memory(runtime)
        return .Invalid_State
    }
    runtime.next_take_serial += 1
    return .Ok
}

// Seal the live Builder take or report that it cannot be stopped or sealed.
builder_stop_recording :: proc(state: ^core.Euclid_General_State) -> Builder_Status {
    if state == nil {
        return .Invalid_Argument
    }
    runtime := &state^.builder
    if runtime.recording_phase != .Recording {
        return .Invalid_State
    }
    final_phase := buildermodel.builder_take_finalize(runtime, &state^.animation_memory)
    if final_phase == .Idle {
        runtime.stopped_take = {}
        runtime.recording_phase = .Idle
        return .Ok
    }
    if final_phase != .Stopped {
        log.error("builder_recording_budget_or_allocation_failed")
        return .Failed
    }
    recording_id, generated := builder_recording_new_id(state)
    if !generated {
        runtime.recording_phase = .Recording
        runtime.stopped_take = {}
        log.error("builder_recording_id_generation_failed")
        return .Failed
    }
    runtime.stopped_take.recording_id = recording_id
    runtime.recording_phase = .Stopped
    return .Ok
}

// Reset Builder entities and history while preserving the active memory generation.
builder_reset_all_and_recording :: proc(
    state: ^core.Euclid_General_State) -> Builder_Status {
    if state == nil {
        return .Invalid_Argument
    }
    restart_status := builder_restart(state)
    if restart_status != .Ok {
        return restart_status
    }
    runtime := &state^.builder
    runtime.stopped_take = {}
    _ = storage.bounded_element_builder_clear(&runtime.take_steps)
    runtime.recording_phase = .Idle
    return .Ok
}

// Generate a collision-checked v4 recording ID or deterministic v4 fallback.
builder_recording_new_id :: proc(
    state: ^core.Euclid_General_State) -> (uuid.Identifier, bool) {
    if state == nil {
        return {}, false
    }
    set := &state^.preferences_runtime.collections_state
    if crypto.HAS_RAND_BYTES {
        for _ in 0..<4 {
            candidate: uuid.Identifier
            {
                context.random_generator = crypto.random_generator()
                candidate = uuid.generate_v4()
            }
            if candidate != (uuid.Identifier{}) &&
                !builder_recording_id_exists(set, candidate) {
                return candidate, true
            }
        }
    }
    return builder_recording_fallback_id(set, state^.builder.next_take_serial)
}

// Report whether one recording ID is already placed in the Collection set.
builder_recording_id_exists :: proc(
    set: ^collections.Set,
    candidate: uuid.Identifier) -> bool {
    if set == nil || !set.initialized {
        return false
    }
    for entry in set.entries[:set.entry_count] {
        if entry.kind == .Recording && entry.recording_id == candidate {
            return true
        }
    }
    return false
}

// Build a deterministic nonzero v4-shaped fallback from take identity.
builder_recording_fallback_id :: proc(
    set: ^collections.Set,
    serial: u64) -> (uuid.Identifier, bool) {
    for attempt in u64(0)..<4 {
        candidate: uuid.Identifier
        hash: u64 = 1469598103934665603 ~ (serial + attempt + 1)
        for shift in u64(0)..<8 {
            byte := u8((hash >> (shift * 8)) & 0xff)
            candidate[int(shift)] = byte
            hash = hash * u64(1099511628211) + u64(byte) + 0x9e3779
        }
        candidate[6] = (candidate[6] & 0x0f) | 0x40
        candidate[8] = (candidate[8] & 0x3f) | 0x80
        if candidate != {} &&
            !builder_recording_id_exists(set, candidate) {
            return candidate, true
        }
    }
    return {}, false
}

// Append one admitted construction or visibility step to the live take.
builder_take_record_step :: proc(
    state: ^core.Euclid_General_State,
    step: buildermodel.Take_Step) {
    if state == nil ||
        state^.builder.recording_phase != .Recording {
        return
    }
    _ = buildermodel.builder_take_append(&state^.builder, &state^.animation_memory, step)
}

// Apply one admitted circle style or visibility edit transactionally.
builder_commit_circle_edit :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    record, circle_status := builder_find_circle(&state^.builder, job.circle)
    if circle_status != .Ok || record^.state != .Ready || record^.entity == 0 {
        return builder_fail_head(state, .Circle_Not_Found)
    }
    if (job.kind == .Move_Circle || job.kind == .Resize_Circle) &&
        !buildermodel.circle_geometry_is_valid(job.circle_geometry) {
        return builder_fail_head(state, .Invalid_Argument)
    }
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(
        state, batch, builder_job_request_id(job.identity))
    edits_ok := builder_capture_circle_job(state, job, record)
    bridge_scene.end_scene_command_batch(state)
    if !edits_ok || !bridge_scene.commit_scene_command_batch(state, batch) {
        return builder_fail_head(state, .Native_Failure)
    }
    builder_apply_circle_record_edit(record, job)
    if job.kind == .Move_Circle || job.kind == .Resize_Circle {
        builder_circle_previous_geometry(state, record, job.circle_geometry)
        if record^.preview_command == job.identity {
            record^.preview_active = false
            record^.preview_command = {}
        }
    }
    builder_pop_head(&state^.builder)
    return .Ok
}

// Keep interpolation aligned with a committed circle geometry edit.
builder_circle_previous_geometry :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Circle_Record,
    circle: buildermodel.Circle_Geometry) {
    entity := shapemodel.shape_entity_unpack(record^.entity)
    transform, has_transform := shapemodel.shape_component_get_mut(
        &state^.shape_world.transforms, &state^.shape_world.registry, entity)
    arc, has_arc := shapemodel.shape_component_get_mut(
        &state^.shape_world.arcs, &state^.shape_world.registry, entity)
    assert(has_transform && has_arc)
    transform^.previous_position = circle.center
    arc^.previous_radius = circle.radius
}

// Queue one point with captured position and initial style.
builder_enqueue_point :: proc(
    state: ^core.Euclid_General_State, position: geometry.Vector3,
    initial_color: color.Color_RGBA8, brush_size: f32) -> Builder_Point_Enqueue_Result {
    if state == nil || !builder_vector_is_finite(position) ||
        !shapemodel.shape_scalar_is_finite(brush_size) || brush_size < 0 {
        return {
            point = {},
            command = {},
            status = .Invalid_Argument,
        }
    }
    status := builder_point_enqueue_status(&state^.builder)
    if status != .Ok {
        return {
            point = {},
            command = {},
            status = status,
        }
    }
    return builder_enqueue_point_job(state, position, initial_color, brush_size)
}

// Queue one resolved circle with captured center, radius, and initial style.
builder_enqueue_circle :: proc(
    state: ^core.Euclid_General_State,
    center, requested_point: geometry.Vector3,
    initial_color: color.Color_RGBA8,
    brush_size: f32) -> Builder_Circle_Enqueue_Result {
    if state == nil || !shapemodel.shape_scalar_is_finite(brush_size) ||
        brush_size < 0 {
        return {
            status = .Invalid_Argument,
        }
    }
    resolved, geometry_ok := buildermodel.circle_resolve_creation(
        center, requested_point)
    if !geometry_ok {
        return {
            status = .Invalid_Argument,
        }
    }
    status := builder_circle_enqueue_status(&state^.builder)
    if status != .Ok {
        return {
            circle_geometry = resolved,
            status = status,
        }
    }
    return builder_enqueue_circle_job(
        state, resolved, initial_color, brush_size)
}

// Publish one preflighted logical circle and its construction command atomically.
builder_enqueue_circle_job :: proc(
    state: ^core.Euclid_General_State,
    circle: buildermodel.Circle_Geometry,
    initial_color: color.Color_RGBA8,
    brush_size: f32) -> Builder_Circle_Enqueue_Result {
    identity: buildermodel.Circle_Identity = {
        generation = state^.builder.generation,
        id = state^.builder.next_circle_id,
    }
    record := &state^.builder.circles[state^.builder.circle_count]
    record^ = {
        identity = identity,
        creation_order = state^.builder.next_command_id,
        circle_geometry = circle,
        color = initial_color,
        brush_size = brush_size,
        state = .Pending,
    }
    state^.builder.circle_count += 1
    state^.builder.next_circle_id += 1
    command, enqueue_status := builder_enqueue_job(state, {
        kind = .Construct_Circle,
        circle = identity,
        circle_geometry = circle,
        style = {
            color_set = true,
            color = initial_color,
            brush_set = true,
            brush_size = brush_size,
        },
    })
    if enqueue_status != .Ok {
        state^.builder.circles[state^.builder.circle_count - 1] = {}
        state^.builder.circle_count -= 1
        state^.builder.next_circle_id -= 1
        return {
            circle_geometry = circle,
            status = enqueue_status,
        }
    }
    record^.creation_order = command.id
    builder_take_record_step(state, {
        kind = .Construct_Circle,
        object_id = identity.id,
    })
    return {
        circle = identity,
        command = command,
        circle_geometry = circle,
        status = .Ok,
    }
}

// Preflight every bounded resource needed to admit a logical circle.
builder_circle_enqueue_status :: proc(
    runtime: ^buildermodel.Runtime) -> Builder_Status {
    if !builder_is_ready(runtime) {
        return .Invalid_State
    }
    if runtime^.failed {
        return .Failed
    }
    if runtime^.job_count >= buildermodel.BUILDER_JOB_CAPACITY {
        return .Queue_Full
    }
    if runtime^.circle_count >= buildermodel.BUILDER_CIRCLE_CAPACITY {
        return .Circle_Capacity_Full
    }
    if runtime^.next_circle_id >= BUILDER_REQUEST_ID_PREFIX ||
        runtime^.next_command_id >= BUILDER_REQUEST_ID_PREFIX {
        return .Invalid_State
    }
    return .Ok
}

// Queue one line with resolved endpoints and captured initial style.
builder_enqueue_line :: proc(
    state: ^core.Euclid_General_State, first, requested_second: geometry.Vector3,
    initial_color: color.Color_RGBA8, brush_size: f32) -> Builder_Line_Enqueue_Result {
    if state == nil || !shapemodel.shape_scalar_is_finite(brush_size) ||
        brush_size < 0 {
        return {
            line = {},
            command = {},
            status = .Invalid_Argument,
        }
    }
    resolved, geometry_ok := buildermodel.line_resolve_creation(first, requested_second)
    if !geometry_ok {
        return {
            line = {},
            command = {},
            status = .Invalid_Argument,
        }
    }
    status := builder_line_enqueue_status(&state^.builder)
    if status != .Ok {
        return {
            line = {},
            command = {},
            status = status,
        }
    }
    return builder_enqueue_line_job(state, resolved, initial_color, brush_size)
}

// Publish one preflighted logical line and its construction command atomically.
builder_enqueue_line_job :: proc(
    state: ^core.Euclid_General_State, line: buildermodel.Line_Geometry,
    initial_color: color.Color_RGBA8, brush_size: f32) -> Builder_Line_Enqueue_Result {
    identity: buildermodel.Line_Identity = {
        generation = state^.builder.generation,
        id = state^.builder.next_line_id,
    }
    record := &state^.builder.lines[state^.builder.line_count]
    record^ = {
        identity = identity,
        creation_order = state^.builder.next_command_id,
        first_endpoint = {
            line = identity,
            endpoint = .First,
        },
        second_endpoint = {
            line = identity,
            endpoint = .Second,
        },
        first_position = line.first,
        second_position = line.second,
        color = initial_color,
        brush_size = brush_size,
        state = .Pending,
    }
    state^.builder.line_count += 1
    state^.builder.next_line_id += 1
    command, enqueue_status := builder_enqueue_job(state, {
        kind = .Construct_Line,
        line = identity,
        first_position = line.first,
        second_position = line.second,
        style = {
            color_set = true,
            color = initial_color,
            brush_set = true,
            brush_size = brush_size,
        },
    })
    if enqueue_status != .Ok {
        state^.builder.lines[state^.builder.line_count - 1] = {}
        state^.builder.line_count -= 1
        state^.builder.next_line_id -= 1
        return {
            line = {},
            command = {},
            status = enqueue_status,
        }
    }
    record^.creation_order = command.id
    builder_take_record_step(state, {
        kind = .Construct_Line,
        object_id = identity.id,
    })
    return {
        line = identity,
        command = command,
        status = .Ok,
    }
}

// Preflight every bounded resource needed to admit a logical line.
builder_line_enqueue_status :: proc(
    runtime: ^buildermodel.Runtime) -> Builder_Status {
    if !builder_is_ready(runtime) {
        return .Invalid_State
    }
    if runtime^.failed {
        return .Failed
    }
    if runtime^.job_count >= buildermodel.BUILDER_JOB_CAPACITY {
        return .Queue_Full
    }
    if runtime^.line_count >= buildermodel.BUILDER_LINE_CAPACITY {
        return .Line_Capacity_Full
    }
    if runtime^.next_line_id >= BUILDER_REQUEST_ID_PREFIX ||
        runtime^.next_command_id >= BUILDER_REQUEST_ID_PREFIX {
        return .Invalid_State
    }
    return .Ok
}

// Publish one preflighted logical point and its construction command atomically.
builder_enqueue_point_job :: proc(
    state: ^core.Euclid_General_State, position: geometry.Vector3,
    initial_color: color.Color_RGBA8, brush_size: f32) -> Builder_Point_Enqueue_Result {
    point_id: buildermodel.Point_Identity = {
        generation = state^.builder.generation,
        id = state^.builder.next_point_id,
    }
    record := &state^.builder.points[state^.builder.point_count]
    record^ = {
        identity = point_id,
        creation_order = state^.builder.next_command_id,
        position = position,
        color = initial_color,
        brush_size = brush_size,
        state = .Pending,
    }
    state^.builder.point_count += 1
    state^.builder.next_point_id += 1
    job: buildermodel.Job = {
        kind = .Construct_Point,
        point = point_id,
        position = position,
        style = {
            color_set = true,
            color = initial_color,
            brush_set = true,
            brush_size = brush_size,
        },
    }
    command, enqueue_status := builder_enqueue_job(state, job)
    if enqueue_status != .Ok {
        state^.builder.points[state^.builder.point_count - 1] = {}
        state^.builder.point_count -= 1
        state^.builder.next_point_id -= 1
        return {
            point = {},
            command = {},
            status = enqueue_status,
        }
    }
    record^.creation_order = command.id
    builder_take_record_step(state, {
        kind = .Construct_Point,
        object_id = point_id.id,
    })
    return {
        point = point_id,
        command = command,
        status = .Ok,
    }
}

// Preflight every bounded resource needed to admit a logical point.
builder_point_enqueue_status :: proc(
    runtime: ^buildermodel.Runtime) -> Builder_Status {
    if !builder_is_ready(runtime) {
        return .Invalid_State
    }
    if runtime^.failed {
        return .Failed
    }
    if runtime^.job_count >= buildermodel.BUILDER_JOB_CAPACITY {
        return .Queue_Full
    }
    if runtime^.point_count >= buildermodel.BUILDER_POINT_CAPACITY {
        return .Point_Capacity_Full
    }
    if runtime^.next_point_id >= BUILDER_REQUEST_ID_PREFIX ||
        runtime^.next_command_id >= BUILDER_REQUEST_ID_PREFIX {
        return .Invalid_State
    }
    return .Ok
}

// Queue a validated partial style update for a pending or ready logical point.
builder_enqueue_style :: proc(
    state: ^core.Euclid_General_State, point: buildermodel.Point_Identity,
    edit: buildermodel.Point_Style_Edit) -> (
        buildermodel.Command_Identity, Builder_Status) {
    if state == nil || (!edit.color_set && !edit.brush_set) ||
        (edit.brush_set && (!shapemodel.shape_scalar_is_finite(edit.brush_size) ||
            edit.brush_size < 0)) {
        return {}, .Invalid_Argument
    }
    record, status := builder_find_point(&state^.builder, point)
    if status != .Ok {
        return {}, status
    }
    if record^.state == .Failed {
        return {}, .Failed
    }
    job: buildermodel.Job = {
        kind = .Edit_Point_Style,
        point = point,
        style = edit,
    }
    identity, enqueue_status := builder_enqueue_job(state, job)
    return identity, enqueue_status
}

// Queue a visibility change without resolving a pending point to a native entity.
builder_enqueue_visibility :: proc(
    state: ^core.Euclid_General_State, point: buildermodel.Point_Identity,
    visible: bool) -> (buildermodel.Command_Identity, Builder_Status) {
    if state == nil {
        return {}, .Invalid_Argument
    }
    _, point_status := builder_find_point(&state^.builder, point)
    if point_status != .Ok {
        return {}, point_status
    }
    kind := buildermodel.Job_Kind.Hide_Point
    if visible {
        kind = .Show_Point
    }
    job: buildermodel.Job = {
        kind = kind,
        point = point,
    }
    identity, enqueue_status := builder_enqueue_job(state, job)
    if enqueue_status == .Ok {
        step_kind := buildermodel.Take_Step_Kind.Show_Point
        if kind == .Hide_Point {
            step_kind = .Hide_Point
        }
        builder_take_record_step(state, {
            kind = step_kind,
            object_id = point.id,
        })
    }
    return identity, enqueue_status
}

// Queue a hide command for one generation-qualified logical point.
builder_enqueue_hide :: proc(
    state: ^core.Euclid_General_State,
    point: buildermodel.Point_Identity) -> (
        buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_visibility(state, point, false)
}

// Queue a show command for one generation-qualified logical point.
builder_enqueue_show :: proc(
    state: ^core.Euclid_General_State,
    point: buildermodel.Point_Identity) -> (
        buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_visibility(state, point, true)
}

// Queue a validated partial style update for a pending or ready logical line.
builder_enqueue_line_style :: proc(
    state: ^core.Euclid_General_State, line: buildermodel.Line_Identity,
    edit: buildermodel.Point_Style_Edit) -> (
        buildermodel.Command_Identity, Builder_Status) {
    if state == nil || (!edit.color_set && !edit.brush_set) ||
        (edit.brush_set && (!shapemodel.shape_scalar_is_finite(edit.brush_size) ||
            edit.brush_size < 0)) {
        return {}, .Invalid_Argument
    }
    record, status := builder_find_line(&state^.builder, line)
    if status != .Ok {
        return {}, status
    }
    if record^.state == .Failed {
        return {}, .Failed
    }
    return builder_enqueue_job(state, {
        kind = .Edit_Line_Style,
        line = line,
        style = edit,
    })
}

// Queue a visibility change without resolving a pending line to native state.
builder_enqueue_line_visibility :: proc(
    state: ^core.Euclid_General_State, line: buildermodel.Line_Identity,
    visible: bool) -> (buildermodel.Command_Identity, Builder_Status) {
    if state == nil {
        return {}, .Invalid_Argument
    }
    _, status := builder_find_line(&state^.builder, line)
    if status != .Ok {
        return {}, status
    }
    kind := buildermodel.Job_Kind.Hide_Line
    if visible {
        kind = .Show_Line
    }
    identity, enqueue_status := builder_enqueue_job(state, {
        kind = kind,
        line = line,
    })
    if enqueue_status == .Ok {
        step_kind := buildermodel.Take_Step_Kind.Show_Line
        if kind == .Hide_Line {
            step_kind = .Hide_Line
        }
        builder_take_record_step(state, {
            kind = step_kind,
            object_id = line.id,
        })
    }
    return identity, enqueue_status
}

// Queue a hide command for one generation-qualified logical line.
builder_enqueue_line_hide :: proc(
    state: ^core.Euclid_General_State,
    line: buildermodel.Line_Identity) -> (buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_line_visibility(state, line, false)
}

// Queue a show command for one generation-qualified logical line.
builder_enqueue_line_show :: proc(
    state: ^core.Euclid_General_State,
    line: buildermodel.Line_Identity) -> (buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_line_visibility(state, line, true)
}

// Queue a validated partial style update for a pending or ready logical circle.
builder_enqueue_circle_style :: proc(
    state: ^core.Euclid_General_State, circle: buildermodel.Circle_Identity,
    edit: buildermodel.Point_Style_Edit) -> (
        buildermodel.Command_Identity, Builder_Status) {
    if state == nil || (!edit.color_set && !edit.brush_set) ||
        (edit.brush_set && (!shapemodel.shape_scalar_is_finite(edit.brush_size) ||
            edit.brush_size < 0)) {
        return {}, .Invalid_Argument
    }
    record, status := builder_find_circle(&state^.builder, circle)
    if status != .Ok {
        return {}, status
    }
    if record^.state == .Failed {
        return {}, .Failed
    }
    return builder_enqueue_job(state, {
        kind = .Edit_Circle_Style,
        circle = circle,
        style = edit,
    })
}

// Queue a visibility change without resolving a pending circle to native state.
builder_enqueue_circle_visibility :: proc(
    state: ^core.Euclid_General_State, circle: buildermodel.Circle_Identity,
    visible: bool) -> (buildermodel.Command_Identity, Builder_Status) {
    if state == nil {
        return {}, .Invalid_Argument
    }
    _, status := builder_find_circle(&state^.builder, circle)
    if status != .Ok {
        return {}, status
    }
    kind := buildermodel.Job_Kind.Hide_Circle
    if visible {
        kind = .Show_Circle
    }
    identity, enqueue_status := builder_enqueue_job(state, {
        kind = kind,
        circle = circle,
    })
    if enqueue_status == .Ok {
        step_kind := buildermodel.Take_Step_Kind.Show_Circle
        if kind == .Hide_Circle {
            step_kind = .Hide_Circle
        }
        builder_take_record_step(state, {
            kind = step_kind,
            object_id = circle.id,
        })
    }
    return identity, enqueue_status
}

// Queue a hide command for one generation-qualified logical circle.
builder_enqueue_circle_hide :: proc(
    state: ^core.Euclid_General_State,
    circle: buildermodel.Circle_Identity) -> (
        buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_circle_visibility(state, circle, false)
}

// Queue a show command for one generation-qualified logical circle.
builder_enqueue_circle_show :: proc(
    state: ^core.Euclid_General_State,
    circle: buildermodel.Circle_Identity) -> (
        buildermodel.Command_Identity, Builder_Status) {
    return builder_enqueue_circle_visibility(state, circle, true)
}

// Resolve and admit a center or radius edit against the latest accepted geometry.
builder_enqueue_circle_move :: proc(
    state: ^core.Euclid_General_State, circle: buildermodel.Circle_Identity,
    kind: buildermodel.Circle_Drag_Kind, center: geometry.Vector3,
    radius: f32) -> Builder_Circle_Move_Enqueue_Result {
    if state == nil {
        return {
            status = .Invalid_Argument,
        }
    }
    record, status := builder_find_circle(&state^.builder, circle)
    if status != .Ok {
        return {
            status = status,
        }
    }
    if record^.state != .Ready || record^.entity == 0 {
        return {
            status = .Invalid_State,
        }
    }
    job, valid := builder_resolve_circle_move(record, kind, center, radius)
    if !valid {
        return {
            status = .Invalid_Argument,
        }
    }
    identity, enqueue_status := builder_enqueue_job(state, job)
    if enqueue_status != .Ok {
        return {
            status = enqueue_status,
        }
    }
    record^.preview_active = true
    record^.preview_geometry = job.circle_geometry
    record^.preview_command = identity
    return {
        command = identity,
        circle_geometry = job.circle_geometry,
        status = .Ok,
    }
}

// Build a complete FIFO job from the current effective circle and handle intent.
builder_resolve_circle_move :: proc(
    record: ^buildermodel.Circle_Record, kind: buildermodel.Circle_Drag_Kind,
    center: geometry.Vector3, radius: f32) -> (buildermodel.Job, bool) {
    effective := builder_circle_effective_geometry(record)
    resolved: buildermodel.Circle_Geometry
    valid := false
    job_kind := buildermodel.Job_Kind.Move_Circle
    if kind == .Center {
        resolved, valid = buildermodel.circle_resolve_translation(effective, center)
    } else if kind == .Radius {
        job_kind = .Resize_Circle
        resolved, valid = buildermodel.circle_resolve_radius(effective, radius)
    }
    return {
        kind = job_kind,
        circle = record^.identity,
        circle_geometry = resolved,
    }, valid
}

// Read the latest admitted circle geometry without mutating its committed record.
builder_circle_effective_geometry :: #force_inline proc(
    record: ^buildermodel.Circle_Record) -> buildermodel.Circle_Geometry {
    if record^.preview_active {
        return record^.preview_geometry
    }
    return record^.circle_geometry
}

// Resolve an endpoint move against the latest accepted effective line geometry.
builder_enqueue_line_endpoint_move :: proc(
    state: ^core.Euclid_General_State, line: buildermodel.Line_Identity,
    endpoint: buildermodel.Line_Endpoint_Kind,
    requested: geometry.Vector3) -> Builder_Line_Move_Enqueue_Result {
    if state == nil || !buildermodel.line_point_is_in_board(requested) {
        return {
            status = .Invalid_Argument,
        }
    }
    record, status := builder_find_line(&state^.builder, line)
    if status != .Ok {
        return {
            status = status,
        }
    }
    if record^.state != .Ready || record^.shape_entity == 0 {
        return {
            status = .Invalid_State,
        }
    }
    effective := builder_line_effective_geometry(record)
    resolved, valid := buildermodel.line_resolve_endpoint_move(
        effective, endpoint, requested)
    if !valid {
        return {
            status = .Invalid_Argument,
        }
    }
    return builder_enqueue_resolved_line_move(state, record, {
        kind = .Move_Line_Endpoint,
        line = line,
        endpoint = endpoint,
        first_position = resolved.first,
        second_position = resolved.second,
    })
}

// Resolve a rigid move against the latest accepted line geometry.
builder_enqueue_line_move :: proc(
    state: ^core.Euclid_General_State, line: buildermodel.Line_Identity,
    delta: geometry.Vector3) -> Builder_Line_Move_Enqueue_Result {
    if state == nil {
        return {
            status = .Invalid_Argument,
        }
    }
    record, status := builder_find_line(&state^.builder, line)
    if status != .Ok {
        return {
            status = status,
        }
    }
    if record^.state != .Ready || record^.shape_entity == 0 {
        return {
            status = .Invalid_State,
        }
    }
    resolved, valid := buildermodel.line_resolve_translation(
        builder_line_effective_geometry(record), delta)
    if !valid {
        return {
            status = .Invalid_Argument,
        }
    }
    return builder_enqueue_resolved_line_move(state, record, {
        kind = .Move_Line,
        line = line,
        first_position = resolved.first,
        second_position = resolved.second,
    })
}

// Publish a line preview only after its complete geometry enters the FIFO.
builder_enqueue_resolved_line_move :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Line_Record,
    job: buildermodel.Job) -> Builder_Line_Move_Enqueue_Result {
    identity, enqueue_status := builder_enqueue_job(state, job)
    if enqueue_status != .Ok {
        return {
            status = enqueue_status,
        }
    }
    record^.preview_active = true
    record^.preview_first = job.first_position
    record^.preview_second = job.second_position
    record^.preview_command = identity
    return {
        command = identity,
        first_position = job.first_position,
        second_position = job.second_position,
        status = .Ok,
    }
}

// Capture the circle's style or visibility without publishing record state early.
builder_capture_circle_job :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    record: ^buildermodel.Circle_Record) -> bool {
    #partial switch job.kind {
    case .Edit_Circle_Style:
        return builder_capture_style(state, record^.entity, job.style)
    case .Hide_Circle:
        return bridge_scene.shape_set_visible(
            state, record^.entity, 0) == bridgemodel.BRIDGE_STATUS_OK
    case .Show_Circle:
        return bridge_scene.shape_set_visible(
            state, record^.entity, 1) == bridgemodel.BRIDGE_STATUS_OK
    case .Move_Circle, .Resize_Circle:
        return builder_capture_circle_geometry(state, record, job.circle_geometry)
    }
    return false
}

// Capture center and full arc geometry into the same validated scene transaction.
builder_capture_circle_geometry :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Circle_Record,
    circle: buildermodel.Circle_Geometry) -> bool {
    if !buildermodel.circle_geometry_is_valid(circle) {
        return false
    }
    position_ok := bridge_scene.shape_set_position(
        state, record^.entity, circle.center) == bridgemodel.BRIDGE_STATUS_OK
    arc_ok := bridge_scene.shape_set_arc(state, record^.entity, {
        radius = circle.radius,
        start_theta = 0,
        sweep_theta = f32(2 * math.PI),
    }) == bridgemodel.BRIDGE_STATUS_OK
    return position_ok && arc_ok
}

// Publish one committed style or visibility projection to its circle record.
builder_apply_circle_record_edit :: proc(
    record: ^buildermodel.Circle_Record, job: buildermodel.Job) {
    #partial switch job.kind {
    case .Edit_Circle_Style:
        if job.style.color_set {
            record^.color = job.style.color
        }
        if job.style.brush_set {
            record^.brush_size = job.style.brush_size
        }
    case .Hide_Circle:
        record^.visible = false
    case .Show_Circle:
        record^.visible = true
    case .Move_Circle, .Resize_Circle:
        record^.circle_geometry = job.circle_geometry
    }
}

// Read the latest queued endpoints without changing authoritative geometry.
builder_line_effective_geometry :: #force_inline proc(
    record: ^buildermodel.Line_Record) -> buildermodel.Line_Geometry {
    if record^.preview_active {
        return {
            first = record^.preview_first,
            second = record^.preview_second,
        }
    }
    return {
        first = record^.first_position,
        second = record^.second_position,
    }
}

// Queue one point position for transactional publication in FIFO order.
builder_enqueue_move :: proc(
    state: ^core.Euclid_General_State, point: buildermodel.Point_Identity,
    position: geometry.Vector3) -> (buildermodel.Command_Identity, Builder_Status) {
    if state == nil || !builder_vector_is_finite(position) ||
        position.x < 0 || position.x > 1 || position.y < 0 || position.y > 1 {
        return {}, .Invalid_Argument
    }
    record, status := builder_find_point(&state^.builder, point)
    if status != .Ok {
        return {}, status
    }
    if record^.state != .Ready {
        return {}, .Invalid_State
    }
    return builder_enqueue_job(state, {
        kind = .Move_Point,
        point = point,
        position = position,
    })
}

// Admit one command unless its generation has failed or bounded FIFO is full.
builder_enqueue_job :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> (
        buildermodel.Command_Identity, Builder_Status) {
    runtime := &state^.builder
    if !builder_is_ready(runtime) || runtime^.failed {
        return {}, .Failed
    }
    if runtime^.job_count >= buildermodel.BUILDER_JOB_CAPACITY {
        return {}, .Queue_Full
    }
    if runtime^.next_command_id == 0 ||
        runtime^.next_command_id >= BUILDER_REQUEST_ID_PREFIX {
        return {}, .Invalid_State
    }
    identity: buildermodel.Command_Identity = {
        generation = runtime^.generation,
        id = runtime^.next_command_id,
    }
    accepted_job := job
    accepted_job.identity = identity
    tail := (runtime^.job_head + runtime^.job_count) % buildermodel.BUILDER_JOB_CAPACITY
    runtime^.jobs[tail] = accepted_job
    runtime^.job_count += 1
    runtime^.next_command_id += 1
    return identity, .Ok
}

// Start or observe one FIFO head at a deterministic display fixed-step boundary.
builder_fixed_step :: proc(
    state: ^core.Euclid_General_State,
    allow_construction_start: bool) -> Builder_Status {
    if state == nil || state^.builder.generation == 0 {
        return .Idle
    }
    runtime := &state^.builder
    if runtime^.active_operation {
        return builder_collect_operation(state)
    }
    if runtime^.failed || runtime^.job_count == 0 {
        return .Idle
    }
    job := runtime^.jobs[runtime^.job_head]
    if job.kind == .Construct_Point {
        if !allow_construction_start {
            return .Waiting
        }
        return builder_start_point(state, job)
    }
    if job.kind == .Construct_Line {
        if !allow_construction_start {
            return .Waiting
        }
        return builder_start_line(state, job)
    }
    if job.kind == .Construct_Circle {
        if !allow_construction_start {
            return .Waiting
        }
        return builder_start_circle(state, job)
    }
    return builder_commit_edit(state, job)
}

// Reserve native operation storage before publishing the point entity.
builder_start_point :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    record, point_status := builder_find_point(&state^.builder, job.point)
    if point_status != .Ok || record^.state != .Pending {
        return builder_fail_head(state, .Point_Not_Found)
    }
    predicted, can_append := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !can_append || !builder_point_world_capacity_available(state) {
        return builder_fail_head(state, .Point_Capacity_Full)
    }
    submission := builder_point_submission(state, job, predicted)
    if submission.claim_count != 3 {
        return builder_fail_head(state, .Native_Failure)
    }
    reservation, reserve_status := operations.active_operation_reserve_modifier(
        &state^.active_operations, submission)
    if reserve_status != .Ok {
        return builder_handle_reservation_status(state, reserve_status)
    }
    return builder_publish_reserved_point(
        state, record, predicted, submission, reservation)
}

// Reserve native operation storage before publishing the line host and endpoints.
builder_start_line :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    record, line_status := builder_find_line(&state^.builder, job.line)
    if line_status != .Ok || record^.state != .Pending ||
        !buildermodel.line_geometry_is_valid({
            first = job.first_position,
            second = job.second_position,
        }) {
        return builder_fail_head(state, .Line_Not_Found)
    }
    predicted, can_append := builder_next_line_handle(&state^.shape_world)
    if !can_append || !builder_line_world_capacity_available(state) {
        return builder_fail_head(state, .Line_Capacity_Full)
    }
    submission := builder_line_submission(state, job, predicted)
    if submission.claim_count != 5 {
        return builder_fail_head(state, .Native_Failure)
    }
    reservation, reserve_status := operations.active_operation_reserve_modifier(
        &state^.active_operations, submission)
    if reserve_status != .Ok {
        return builder_handle_reservation_status(state, reserve_status)
    }
    return builder_publish_reserved_line(
        state, record, predicted, submission, reservation)
}

// Reserve native operation storage before publishing the circle arc host.
builder_start_circle :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    record, circle_status := builder_find_circle(&state^.builder, job.circle)
    if circle_status != .Ok || record^.state != .Pending ||
        !buildermodel.circle_geometry_is_valid(job.circle_geometry) {
        return builder_fail_head(state, .Circle_Not_Found)
    }
    predicted, can_append := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    if !can_append || !builder_circle_world_capacity_available(state) {
        return builder_fail_head(state, .Circle_Capacity_Full)
    }
    submission := builder_circle_submission(state, job, predicted)
    if submission.claim_count != 3 {
        return builder_fail_head(state, .Native_Failure)
    }
    reservation, reserve_status := operations.active_operation_reserve_modifier(
        &state^.active_operations, submission)
    if reserve_status != .Ok {
        return builder_handle_reservation_status(state, reserve_status)
    }
    return builder_publish_reserved_circle(
        state, record, predicted, submission, reservation)
}

// Publish one point and activate its already-reserved native recipe.
builder_publish_reserved_point :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Point_Record,
    predicted: shapemodel.Shape_Entity,
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    point, create_status := shapes.world_create_point(
        &state^.shape_world, record^.position, {
            color = record^.color,
            brush_size = record^.brush_size,
        })
    if create_status != .Ok || point.entity != predicted {
        active_operation_reject_reservation(state, reservation)
        if !builder_consume_native_outcome(state, reservation.outcome) {
            return builder_fail_head(state, .Native_Failure)
        }
        return builder_fail_head(state, .Native_Failure)
    }
    record^.entity = shapemodel.shape_entity_pack(point.entity)
    _, admission_status := active_operation_start_reserved_modifier(
        state, reservation, submission)
    if admission_status != .Ok {
        if !builder_remove_point_record_entity(state, record) {
            return builder_fail_head(state, .Native_Failure)
        }
        if !builder_consume_native_outcome(state, reservation.outcome) {
            return builder_fail_head(state, .Native_Failure)
        }
        return builder_fail_head(state, .Native_Failure)
    }
    record^.state = .Constructing
    record^.visible = true
    state^.builder.active_operation = true
    state^.builder.active_reservation = reservation
    return .Ok
}

// Publish one line and activate its already-reserved native recipe.
builder_publish_reserved_line :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Line_Record,
    predicted: shapemodel.Shape_Line_Handle,
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    if !builder_create_reserved_line_entities(state, record, predicted) {
        return builder_reject_line_reservation(state, reservation)
    }
    return builder_activate_reserved_line(state, record, submission, reservation)
}

// Publish a line only when its actual suffix identities match preflight.
builder_create_reserved_line_entities :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Line_Record,
    predicted: shapemodel.Shape_Line_Handle) -> bool {
    line, create_status := shapes.world_create_line(
        &state^.shape_world, record^.first_position, record^.first_position, {
            color = record^.color,
            brush_size = record^.brush_size,
        })
    if create_status != .Ok {
        return false
    }
    builder_store_line_entities(record, line)
    if line != predicted {
        _ = builder_remove_line_record_entities(state, record)
        return false
    }
    return true
}

// Reject a reserved line recipe and release its exact native-owned outcome.
builder_reject_line_reservation :: proc(
    state: ^core.Euclid_General_State,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    active_operation_reject_reservation(state, reservation)
    if !builder_consume_native_outcome(state, reservation.outcome) {
        return builder_fail_head(state, .Native_Failure)
    }
    return builder_fail_head(state, .Native_Failure)
}

// Activate a fully published line or retire its exact partial construction.
builder_activate_reserved_line :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Line_Record,
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    _, admission_status := active_operation_start_reserved_modifier(
        state, reservation, submission)
    if admission_status != .Ok {
        _ = builder_remove_line_record_entities(state, record)
        _ = builder_consume_native_outcome(state, reservation.outcome)
        return builder_fail_head(state, .Native_Failure)
    }
    record^.state = .Constructing
    record^.visible = true
    state^.builder.active_operation = true
    state^.builder.active_reservation = reservation
    return .Ok
}

// Publish one outlined circle and activate its reserved compass recipe.
builder_publish_reserved_circle :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Circle_Record,
    predicted: shapemodel.Shape_Entity,
    submission: operations.Active_Operation_Submission_Request,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    circle := record^.circle_geometry
    arc, create_status := shapes.world_create_arc(&state^.shape_world, {
        center = circle.center,
        radius = circle.radius,
        start_theta = 0,
        sweep_theta = 0,
        style = {
            color = record^.color,
            brush_size = record^.brush_size,
        },
    })
    if create_status != .Ok || arc.shape != predicted {
        return builder_reject_circle_reservation(
            state, record, arc.shape, reservation)
    }
    record^.entity = shapemodel.shape_entity_pack(arc.shape)
    _, admission_status := active_operation_start_reserved_modifier(
        state, reservation, submission)
    if admission_status != .Ok {
        _ = builder_remove_circle_record_entity(state, record)
        _ = builder_consume_native_outcome(state, reservation.outcome)
        return builder_fail_head(state, .Native_Failure)
    }
    record^.state = .Constructing
    record^.visible = true
    state^.builder.active_operation = true
    state^.builder.active_reservation = reservation
    return .Ok
}

// Reject a reserved circle recipe and retire its exact partial arc host.
builder_reject_circle_reservation :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Circle_Record,
    created: shapemodel.Shape_Entity,
    reservation: operations.Active_Operation_Reservation) -> Builder_Status {
    active_operation_reject_reservation(state, reservation)
    if created.slot != 0 &&
        shapemodel.shape_world_remove_last_arc(&state^.shape_world, created) != .Ok {
        log.errorf("builder_circle_rollback_failed entity=%d generation=%d",
            shapemodel.shape_entity_pack(created), state^.builder.generation)
    }
    if record != nil {
        record^.entity = 0
    }
    if !builder_consume_native_outcome(state, reservation.outcome) {
        return builder_fail_head(state, .Native_Failure)
    }
    return builder_fail_head(state, .Native_Failure)
}

// Build one native point recipe with unique Builder correlation and physical claims.
builder_point_submission :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    entity: shapemodel.Shape_Entity) -> operations.Active_Operation_Submission_Request {
    request_id := BUILDER_REQUEST_ID_PREFIX | job.identity.id
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_MODIFIER,
        request_id = request_id,
        session_generation = state^.builder.generation,
        runtime_generation = state^.builder.generation,
        animation_generation = state^.particle_system.formation.animation_generation,
        consumer = .Native,
        modifier_request = {
            kind = .Construct_Point,
            entity = shapemodel.shape_entity_pack(entity),
            duration = BUILDER_POINT_DURATION,
            start_position = job.position,
            radius = f32(0.35),
            brush = job.style.brush_size,
            color_packed = builder_pack_color(job.style.color),
        },
    }
    submission.claim_count = 1
    submission.claims[0] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = shapemodel.shape_entity_pack(entity),
    }
    _ = active_operation_add_construction_tool_claims(
        &submission, state, .Construct_Point)
    return submission
}

// Build one native line recipe with host, endpoint, and pen claims.
builder_line_submission :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    line: shapemodel.Shape_Line_Handle) ->
        operations.Active_Operation_Submission_Request {
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_MODIFIER,
        request_id = builder_job_request_id(job.identity),
        session_generation = state^.builder.generation,
        runtime_generation = state^.builder.generation,
        animation_generation = state^.particle_system.formation.animation_generation,
        consumer = .Native,
        modifier_request = {
            kind = .Construct_Line,
            entity = shapemodel.shape_entity_pack(line.shape),
            second_entity = shapemodel.shape_entity_pack(line.first),
            third_entity = shapemodel.shape_entity_pack(line.second),
            duration = BUILDER_LINE_DURATION,
            start_position = job.first_position,
            second_position = job.second_position,
            radius = f32(0.35),
            brush = job.style.brush_size,
            color_packed = builder_pack_color(job.style.color),
        },
    }
    submission.claim_count = 3
    submission.claims[0] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = shapemodel.shape_entity_pack(line.shape),
    }
    submission.claims[1] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = shapemodel.shape_entity_pack(line.first),
    }
    submission.claims[2] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = shapemodel.shape_entity_pack(line.second),
    }
    _ = active_operation_add_construction_tool_claims(
        &submission, state, .Construct_Line)
    return submission
}

// Build one native full-circle recipe with captured style and compass claims.
builder_circle_submission :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    entity: shapemodel.Shape_Entity) -> operations.Active_Operation_Submission_Request {
    circle := job.circle_geometry
    submission: operations.Active_Operation_Submission_Request = {
        kind = operations.ACTIVE_OPERATION_KIND_MODIFIER,
        request_id = builder_job_request_id(job.identity),
        session_generation = state^.builder.generation,
        runtime_generation = state^.builder.generation,
        animation_generation = state^.particle_system.formation.animation_generation,
        consumer = .Native,
        modifier_request = {
            kind = .Construct_Circle,
            entity = shapemodel.shape_entity_pack(entity),
            second_entity = 2,
            third_entity = 3,
            duration = BUILDER_CIRCLE_DURATION,
            start_position = circle.center,
            second_position = {
                circle.center.x + circle.radius,
                circle.center.y,
                0,
            },
            radius = circle.radius,
            angle = f32(2 * math.PI),
            brush = job.style.brush_size,
            color_packed = builder_pack_color(job.style.color),
        },
    }
    submission.claim_count = 1
    submission.claims[0] = {
        kind = operations.ACTIVE_OPERATION_CLAIM_ENTITY,
        identity = shapemodel.shape_entity_pack(entity),
    }
    _ = active_operation_add_construction_tool_claims(
        &submission, state, .Construct_Circle)
    return submission
}

// Identify line inspector commands supported by the construction FIFO.
builder_job_is_line_edit :: #force_inline proc(
    kind: buildermodel.Job_Kind) -> bool {
    return kind == .Edit_Line_Style ||
        kind == .Hide_Line || kind == .Show_Line ||
        kind == .Move_Line_Endpoint || kind == .Move_Line
}

// Identify circle inspector commands handled by the construction FIFO.
builder_job_is_circle_edit :: #force_inline proc(
    kind: buildermodel.Job_Kind) -> bool {
    return kind == .Edit_Circle_Style ||
        kind == .Hide_Circle || kind == .Show_Circle ||
        kind == .Move_Circle || kind == .Resize_Circle
}

// Capture the line's style or visibility without publishing record state early.
builder_capture_line_job :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    record: ^buildermodel.Line_Record) -> bool {
    #partial switch job.kind {
    case .Edit_Line_Style:
        return builder_capture_style(state, record^.shape_entity, job.style)
    case .Hide_Line:
        return bridge_scene.shape_set_visible(
            state, record^.shape_entity, 0) == bridgemodel.BRIDGE_STATUS_OK
    case .Show_Line:
        return bridge_scene.shape_set_visible(
            state, record^.shape_entity, 1) == bridgemodel.BRIDGE_STATUS_OK
    case .Move_Line_Endpoint, .Move_Line:
        return builder_capture_line_positions(state, record, job)
    }
    return false
}

// Publish one committed style or visibility projection to its line record.
builder_apply_line_record_edit :: proc(
    record: ^buildermodel.Line_Record, job: buildermodel.Job) {
    #partial switch job.kind {
    case .Edit_Line_Style:
        if job.style.color_set {
            record^.color = job.style.color
        }
        if job.style.brush_set {
            record^.brush_size = job.style.brush_size
        }
    case .Hide_Line:
        record^.visible = false
    case .Show_Line:
        record^.visible = true
    case .Move_Line_Endpoint, .Move_Line:
        record^.first_position = job.first_position
        record^.second_position = job.second_position
    }
}

// Capture both validated endpoints within the surrounding native transaction.
builder_capture_line_positions :: proc(
    state: ^core.Euclid_General_State,
    record: ^buildermodel.Line_Record,
    job: buildermodel.Job) -> bool {
    if !buildermodel.line_geometry_is_valid({
        first = job.first_position,
        second = job.second_position,
    }) {
        return false
    }
    first_ok := bridge_scene.shape_set_position(
        state, record^.first_entity, job.first_position) ==
        bridgemodel.BRIDGE_STATUS_OK
    second_ok := bridge_scene.shape_set_position(
        state, record^.second_entity, job.second_position) ==
        bridgemodel.BRIDGE_STATUS_OK
    return first_ok && second_ok
}

// Apply one admitted line style or visibility edit through native scene capture.
builder_commit_line_edit :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    record, line_status := builder_find_line(&state^.builder, job.line)
    if line_status != .Ok || record^.state != .Ready ||
        record^.shape_entity == 0 {
        return builder_fail_head(state, .Line_Not_Found)
    }
    if (job.kind == .Move_Line_Endpoint || job.kind == .Move_Line) &&
        !buildermodel.line_geometry_is_valid({
            first = job.first_position,
            second = job.second_position,
        }) {
        return builder_fail_head(state, .Invalid_Argument)
    }
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(
        state, batch, builder_job_request_id(job.identity))
    edits_ok := builder_capture_line_job(state, job, record)
    bridge_scene.end_scene_command_batch(state)
    if !edits_ok || !bridge_scene.commit_scene_command_batch(state, batch) {
        return builder_fail_head(state, .Native_Failure)
    }
    builder_apply_line_record_edit(record, job)
    if job.kind == .Move_Line_Endpoint || job.kind == .Move_Line {
        builder_line_previous_positions(state, record, job)
        if record^.preview_command == job.identity {
            record^.preview_active = false
            record^.preview_command = {}
        }
    }
    builder_pop_head(&state^.builder)
    return .Ok
}

// Prevent interpolation from stale endpoint positions after a line move commits.
builder_line_previous_positions :: proc(
    state: ^core.Euclid_General_State,
    record: ^buildermodel.Line_Record, job: buildermodel.Job) {
    first, first_found := shapemodel.shape_component_get_mut(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.first_entity))
    second, second_found := shapemodel.shape_component_get_mut(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.second_entity))
    assert(first_found && second_found)
    first^.previous_position = job.first_position
    second^.previous_position = job.second_position
}
// Apply one admitted point or line edit through the native scene transaction boundary.
builder_commit_edit :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) -> Builder_Status {
    if builder_job_is_line_edit(job.kind) {
        return builder_commit_line_edit(state, job)
    }
    if builder_job_is_circle_edit(job.kind) {
        return builder_commit_circle_edit(state, job)
    }
    record, point_status := builder_find_point(&state^.builder, job.point)
    if point_status != .Ok || record^.state != .Ready || record^.entity == 0 {
        return builder_fail_head(state, .Point_Not_Found)
    }
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(
        state, batch, builder_job_request_id(job.identity))
    edits_ok := builder_capture_job(state, job, record^.entity)
    bridge_scene.end_scene_command_batch(state)
    if !edits_ok || !bridge_scene.commit_scene_command_batch(state, batch) {
        return builder_fail_head(state, .Native_Failure)
    }
    builder_apply_record_edit(record, job)
    if job.kind == .Move_Point {
        builder_commit_point_move(state, record, job)
    }
    builder_pop_head(&state^.builder)
    return .Ok
}

// Synchronize interpolation and retire the committed point-move preview.
builder_commit_point_move :: proc(
    state: ^core.Euclid_General_State,
    record: ^buildermodel.Point_Record, job: buildermodel.Job) {
    transform, found := shapemodel.shape_component_get_mut(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.entity))
    assert(found)
    transform^.previous_position = job.position
    if record^.preview_command == job.identity {
        record^.preview_command = {}
        if !state^.builder.drag_active || state^.builder.drag_point != job.point {
            record^.preview_active = false
        }
    }
}

// Capture style or visibility changes without mutating canonical state early.
builder_capture_job :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job,
    entity: u64) -> bool {
    #partial switch job.kind {
    case .Edit_Point_Style:
        return builder_capture_style(state, entity, job.style)
    case .Hide_Point:
        return bridge_scene.shape_set_visible(
            state, entity, 0) == bridgemodel.BRIDGE_STATUS_OK
    case .Show_Point:
        return bridge_scene.shape_set_visible(
            state, entity, 1) == bridgemodel.BRIDGE_STATUS_OK
    case .Move_Point:
        return bridge_scene.shape_set_position(
            state, entity, job.position) == bridgemodel.BRIDGE_STATUS_OK
    case .Construct_Point:
        return false
    }
    return false
}

// Capture only the requested fields of one point style edit.
builder_capture_style :: proc(
    state: ^core.Euclid_General_State, entity: u64,
    edit: buildermodel.Point_Style_Edit) -> bool {
    if edit.color_set && bridge_scene.shape_set_color(
        state, entity, edit.color) != bridgemodel.BRIDGE_STATUS_OK {
        return false
    }
    if edit.brush_set && bridge_scene.shape_set_brush_size(
        state, entity, edit.brush_size) != bridgemodel.BRIDGE_STATUS_OK {
        return false
    }
    return true
}

// Publish one committed style or visibility projection to its point record.
builder_apply_record_edit :: proc(
    record: ^buildermodel.Point_Record, job: buildermodel.Job) {
    #partial switch job.kind {
    case .Edit_Point_Style:
        if job.style.color_set {
            record^.color = job.style.color
        }
        if job.style.brush_set {
            record^.brush_size = job.style.brush_size
        }
    case .Hide_Point:
        record^.visible = false
    case .Show_Point:
        record^.visible = true
    case .Move_Point:
        record^.position = job.position
    case .Construct_Point:
    }
}

// Consume one direct result before allowing the queue head to advance.
builder_collect_operation :: proc(
    state: ^core.Euclid_General_State) -> Builder_Status {
    runtime := &state^.builder
    outcome, status := active_operation_consume_native_outcome(
        state, runtime^.active_reservation.outcome)
    if status == .Invalid_Argument {
        return .Waiting
    }
    if status != .Ok {
        return builder_fail_head(state, .Native_Failure)
    }
    runtime^.active_operation = false
    job := runtime^.jobs[runtime^.job_head]
    if outcome.state != .Committed {
        _ = builder_reset_construction_tool(state, job.kind)
        return builder_fail_head(state, .Native_Failure)
    }
    if !builder_mark_head_constructed(runtime, job) {
        return builder_fail_head(state, .Native_Failure)
    }
    builder_pop_head(runtime)
    return .Ok
}

// Mark the successfully committed construction record as ready.
builder_mark_head_constructed :: proc(
    runtime: ^buildermodel.Runtime, job: buildermodel.Job) -> bool {
    if job.kind == .Construct_Point {
        record, status := builder_find_point(runtime, job.point)
        if status != .Ok {
            return false
        }
        record^.state = .Ready
    } else if job.kind == .Construct_Line {
        record, status := builder_find_line(runtime, job.line)
        if status != .Ok {
            return false
        }
        record^.state = .Ready
    } else if job.kind == .Construct_Circle {
        record, status := builder_find_circle(runtime, job.circle)
        if status != .Ok {
            return false
        }
        record^.state = .Ready
    } else {
        return false
    }
    return true
}

// Keep later accepted commands but stop after one failed head and surface the error.
builder_fail_head :: proc(
    state: ^core.Euclid_General_State, failure: Builder_Status) -> Builder_Status {
    runtime := &state^.builder
    if runtime^.job_count > 0 {
        job := runtime^.jobs[runtime^.job_head]
        builder_fail_head_record(state, job)
        log.errorf("builder_command_failed generation=%d command=%d status=%d",
            job.identity.generation, job.identity.id, failure)
        builder_pop_head(runtime)
    }
    runtime^.failed = true
    runtime^.placement_status = .Failed
    for index in 0..<runtime^.point_count {
        runtime^.points[index].preview_active = false
        runtime^.points[index].preview_command = {}
    }
    for index in 0..<runtime^.line_count {
        runtime^.lines[index].preview_active = false
        runtime^.lines[index].preview_command = {}
    }
    for index in 0..<runtime^.circle_count {
        runtime^.circles[index].preview_active = false
        runtime^.circles[index].preview_command = {}
    }
    return failure
}

// Mark the failed head record and remove any partially published native entities.
builder_fail_head_record :: proc(
    state: ^core.Euclid_General_State, job: buildermodel.Job) {
    runtime := &state^.builder
    if job.kind == .Construct_Point {
        record, _ := builder_find_point(runtime, job.point)
        if record != nil {
            record^.state = .Failed
            _ = builder_remove_point_record_entity(state, record)
        }
    } else if job.kind == .Construct_Line {
        record, _ := builder_find_line(runtime, job.line)
        if record != nil {
            record^.state = .Failed
            _ = builder_remove_line_record_entities(state, record)
        }
    } else if job.kind == .Construct_Circle {
        record, _ := builder_find_circle(runtime, job.circle)
        if record != nil {
            record^.state = .Failed
            _ = builder_remove_circle_record_entity(state, record)
        }
    }
}

// Remove a partially constructed circle only while it remains the latest arc.
builder_remove_circle_record_entity :: proc(
    state: ^core.Euclid_General_State,
    record: ^buildermodel.Circle_Record) -> bool {
    if record == nil || record^.entity == 0 {
        return true
    }
    entity := shapemodel.shape_entity_unpack(record^.entity)
    if shapemodel.shape_world_remove_last_arc(&state^.shape_world, entity) != .Ok {
        log.errorf("builder_circle_rollback_failed entity=%d generation=%d",
            record^.entity, state^.builder.generation)
        return false
    }
    record^.entity = 0
    return true
}

// Remove a partially constructed point only while it remains the latest entity.
builder_remove_point_record_entity :: proc(
    state: ^core.Euclid_General_State, record: ^buildermodel.Point_Record) -> bool {
    if record == nil || record^.entity == 0 {
        return true
    }
    entity := shapemodel.shape_entity_unpack(record^.entity)
    if shapemodel.shape_world_remove_last_point(&state^.shape_world, entity) != .Ok {
        log.errorf("builder_point_rollback_failed entity=%d generation=%d",
            record^.entity, state^.builder.generation)
        return false
    }
    record^.entity = 0
    return true
}

// Remove a partially constructed line only while its full entity group is the suffix.
builder_remove_line_record_entities :: proc(
    state: ^core.Euclid_General_State,
    record: ^buildermodel.Line_Record) -> bool {
    if record == nil || record^.shape_entity == 0 {
        return true
    }
    handle := builder_line_record_handle(record)
    if shapemodel.shape_world_remove_last_line(&state^.shape_world, handle) != .Ok {
        log.errorf("builder_line_rollback_failed shape=%d generation=%d",
            record^.shape_entity, state^.builder.generation)
        return false
    }
    record^.shape_entity = 0
    record^.first_entity = 0
    record^.second_entity = 0
    return true
}

// Retry only capacity failures; every other reservation error is terminal for the FIFO.
builder_handle_reservation_status :: proc(
    state: ^core.Euclid_General_State,
    status: operations.Active_Operation_Status) -> Builder_Status {
    if status == .Execution_Full || status == .Payload_Full ||
        status == .Target_Full || status == .Claim_Full ||
        status == .Control_Full || status == .Outcome_Full {
        return .Retry
    }
    return builder_fail_head(state, .Native_Failure)
}

// Verify the fixed world stores can accept one standalone point.
builder_point_world_capacity_available :: proc(
    state: ^core.Euclid_General_State) -> bool {
    return shapemodel.shape_world_has_capacity(&state^.shape_world, {
        entities = 1,
        transforms = 1,
        render_styles = 1,
        geometries = 1,
    })
}

// Verify the fixed world stores can accept one standalone line and two endpoints.
builder_line_world_capacity_available :: proc(
    state: ^core.Euclid_General_State) -> bool {
    return shapemodel.shape_world_has_capacity(&state^.shape_world, {
        entities = 3,
        transforms = 2,
        render_styles = 1,
        geometries = 1,
    })
}

// Verify the fixed world stores can accept one standalone outlined circle.
builder_circle_world_capacity_available :: proc(
    state: ^core.Euclid_General_State) -> bool {
    return shapemodel.shape_world_has_capacity(&state^.shape_world, {
        entities = 1,
        transforms = 1,
        arcs = 1,
        render_styles = 1,
        geometries = 1,
    })
}

// Predict all three suffix identities without mutating the shape registry.
builder_next_line_handle :: proc(
    world: ^shapemodel.Shape_World) -> (shapemodel.Shape_Line_Handle, bool) {
    if world == nil ||
        int(world^.registry.entity_count) + 3 > shapemodel.MAX_SHAPE_ENTITIES {
        return {}, false
    }
    shape, available := shapemodel.shape_registry_next_entity(&world^.registry)
    if !available {
        return {}, false
    }
    first_generation := world^.registry.generations[int(shape.slot)]
    second_generation := world^.registry.generations[int(shape.slot) + 1]
    if first_generation == shapemodel.SHAPE_ENTITY_INVALID_GENERATION {
        first_generation = 1
    }
    if second_generation == shapemodel.SHAPE_ENTITY_INVALID_GENERATION {
        second_generation = 1
    }
    return {
        shape = shape,
        first = {
            slot = shape.slot + 1,
            generation = first_generation,
        },
        second = {
            slot = shape.slot + 2,
            generation = second_generation,
        },
    }, true
}

// Store a line handle as generation-qualified native entity identities.
builder_store_line_entities :: proc(
    record: ^buildermodel.Line_Record, line: shapemodel.Shape_Line_Handle) {
    record^.shape_entity = shapemodel.shape_entity_pack(line.shape)
    record^.first_entity = shapemodel.shape_entity_pack(line.first)
    record^.second_entity = shapemodel.shape_entity_pack(line.second)
}

// Recover the native construction handle from a logical line record.
builder_line_record_handle :: proc(
    record: ^buildermodel.Line_Record) -> shapemodel.Shape_Line_Handle {
    return {
        shape = shapemodel.shape_entity_unpack(record^.shape_entity),
        first = shapemodel.shape_entity_unpack(record^.first_entity),
        second = shapemodel.shape_entity_unpack(record^.second_entity),
    }
}

// Remove a committed FIFO head and preserve ring wraparound.
builder_pop_head :: proc(runtime: ^buildermodel.Runtime) {
    runtime^.jobs[runtime^.job_head] = {}
    runtime^.job_head = (runtime^.job_head + 1) % buildermodel.BUILDER_JOB_CAPACITY
    runtime^.job_count -= 1
}

// Resolve a generation-qualified point identity in the bounded record table.
builder_find_point :: proc(
    runtime: ^buildermodel.Runtime,
    identity: buildermodel.Point_Identity) -> (
        ^buildermodel.Point_Record, Builder_Status) {
    if runtime == nil || identity.generation == 0 || identity.id == 0 ||
        identity.generation != runtime^.generation {
        return nil, .Stale_Identity
    }
    for index := 0; index < runtime^.point_count; index += 1 {
        record := &runtime^.points[index]
        if record.identity.id == identity.id {
            return record, .Ok
        }
    }
    return nil, .Point_Not_Found
}

// Resolve a generation-qualified line identity in the bounded record table.
builder_find_line :: proc(
    runtime: ^buildermodel.Runtime,
    identity: buildermodel.Line_Identity) -> (^buildermodel.Line_Record, Builder_Status) {
    if runtime == nil || identity.generation == 0 || identity.id == 0 ||
        identity.generation != runtime^.generation {
        return nil, .Stale_Identity
    }
    for index := 0; index < runtime^.line_count; index += 1 {
        record := &runtime^.lines[index]
        if record.identity.id == identity.id {
            return record, .Ok
        }
    }
    return nil, .Line_Not_Found
}

// Resolve a generation-qualified circle identity in the bounded record table.
builder_find_circle :: proc(
    runtime: ^buildermodel.Runtime,
    identity: buildermodel.Circle_Identity) -> (
        ^buildermodel.Circle_Record, Builder_Status) {
    if runtime == nil || identity.generation == 0 || identity.id == 0 ||
        identity.generation != runtime^.generation {
        return nil, .Stale_Identity
    }
    for index := 0; index < runtime^.circle_count; index += 1 {
        record := &runtime^.circles[index]
        if record.identity.id == identity.id {
            return record, .Ok
        }
    }
    return nil, .Circle_Not_Found
}

// Consume one rejected or rolled-back native result and report ownership failures.
builder_consume_native_outcome :: proc(
    state: ^core.Euclid_General_State,
    handle: operations.Active_Operation_Outcome_Handle) -> bool {
    _, status := active_operation_consume_native_outcome(state, handle)
    if status != .Ok {
        log.errorf("builder_outcome_consume_failed status=%d", status)
        return false
    }
    return true
}

// Preserve and disturb existing dust while clear-departure geometry leaves Builder.
builder_prepare_dust_preserving_clear :: proc(
    state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    particles.discard_dust_tool_contacts(&state^.particle_system)
    if bridge_scene.emit_shape_world_clear_departures(state) {
        projection.screenshake_on_dust_kick(&state^.iso_scale)
    }
}

// Retire one Builder generation only when its entity suffix is exclusively owned.
builder_restart :: proc(state: ^core.Euclid_General_State) -> Builder_Status {
    if state == nil || state^.builder.generation == 0 ||
        state^.scene_command_batch_target != nil ||
        !builder_entities_match_world_suffix(&state^.builder, &state^.shape_world) {
        return .Retirement_Unsafe
    }
    if state^.builder.generation == max(u64) {
        return .Invalid_State
    }
    take_steps := state^.builder.take_steps
    recording_memory_generation := state^.builder.recording_memory_generation
    recording_sealed_bytes := state^.builder.recording_sealed_bytes
    next_take_serial := state^.builder.next_take_serial
    stopped_take := state^.builder.stopped_take
    cleanup_kind := buildermodel.Job_Kind.Construct_Point
    if state^.builder.active_operation && state^.builder.job_count > 0 {
        cleanup_kind = state^.builder.jobs[state^.builder.job_head].kind
    }
    if !builder_cancel_active_operation(state) {
        return .Native_Failure
    }
    if !builder_reset_construction_tool(state, cleanup_kind) {
        return .Native_Failure
    }
    builder_prepare_dust_preserving_clear(state)
    if !builder_retire_owned_entities(state) {
        return .Retirement_Unsafe
    }
    generation := state^.builder.generation + 1
    state^.builder = {
        generation = generation,
        next_command_id = 1,
        next_point_id = 1,
        next_line_id = 1,
        next_circle_id = 1,
        base_entity_count = state^.shape_world.registry.entity_count,
        color = buildermodel.BUILDER_DEFAULT_COLOR,
        brush_size = buildermodel.BUILDER_DEFAULT_BRUSH_SIZE,
        placement_status = .Ready,
        take_steps = take_steps,
        recording_memory_generation = recording_memory_generation,
        recording_sealed_bytes = recording_sealed_bytes,
        next_take_serial = next_take_serial,
        stopped_take = stopped_take,
    }
    return .Ok
}

// Remove owned objects in strict reverse entity append order.
builder_retire_owned_entities :: proc(state: ^core.Euclid_General_State) -> bool {
    for state^.shape_world.registry.entity_count >
        state^.builder.base_entity_count {
        last_slot := state^.shape_world.registry.entity_count
        found, removed := builder_retire_owned_entity_at_slot(state, last_slot)
        if !found || !removed {
            return false
        }
    }
    return true
}

// Find and retire the Builder record whose last entity occupies the world suffix.
builder_retire_owned_entity_at_slot :: proc(
    state: ^core.Euclid_General_State, slot: u32) -> (bool, bool) {
    found, removed := builder_retire_line_at_slot(state, slot)
    if found {
        return found, removed
    }
    found, removed = builder_retire_circle_at_slot(state, slot)
    if found {
        return found, removed
    }
    found, removed = builder_retire_point_at_slot(state, slot)
    if found {
        return found, removed
    }
    return false, true
}

// Retire a line group when its second point is the latest world entity.
builder_retire_line_at_slot :: proc(
    state: ^core.Euclid_General_State, slot: u32) -> (bool, bool) {
    for index := state^.builder.line_count - 1; index >= 0; index -= 1 {
        record := &state^.builder.lines[index]
        if record^.second_entity != 0 &&
            shapemodel.shape_entity_unpack(record^.second_entity).slot == slot {
            return true, builder_remove_line_record_entities(state, record)
        }
    }
    return false, true
}

// Retire a circle arc when it is the latest world entity.
builder_retire_circle_at_slot :: proc(
    state: ^core.Euclid_General_State, slot: u32) -> (bool, bool) {
    for index := state^.builder.circle_count - 1; index >= 0; index -= 1 {
        record := &state^.builder.circles[index]
        if record^.entity != 0 &&
            shapemodel.shape_entity_unpack(record^.entity).slot == slot {
            return true, builder_remove_circle_record_entity(state, record)
        }
    }
    return false, true
}

// Retire a point when it is the latest world entity.
builder_retire_point_at_slot :: proc(
    state: ^core.Euclid_General_State, slot: u32) -> (bool, bool) {
    for index := state^.builder.point_count - 1; index >= 0; index -= 1 {
        record := &state^.builder.points[index]
        if record^.entity != 0 &&
            shapemodel.shape_entity_unpack(record^.entity).slot == slot {
            return true, builder_remove_point_record_entity(state, record)
        }
    }
    return false, true
}

// Forget Builder identities after the animation lifecycle rewinds the shape world.
builder_reset_after_animation_rewind :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.builder.generation == 0 {
        return true
    }
    if state^.builder.active_operation ||
        state^.builder.generation == max(u64) {
        return false
    }
    generation := state^.builder.generation + 1
    state^.builder = {
        generation = generation,
        next_command_id = 1,
        next_point_id = 1,
        next_line_id = 1,
        next_circle_id = 1,
        base_entity_count = state^.shape_world.registry.entity_count,
        color = buildermodel.BUILDER_DEFAULT_COLOR,
        brush_size = buildermodel.BUILDER_DEFAULT_BRUSH_SIZE,
        placement_status = .Ready,
    }
    return true
}

// Reset the shared apparatus owned by a failed or cancelled Builder recipe.
builder_reset_construction_tool :: proc(
    state: ^core.Euclid_General_State, kind: buildermodel.Job_Kind) -> bool {
    if kind == .Construct_Circle {
        return builder_reset_compass_tool(state)
    }
    return builder_reset_pen_tool(state)
}

// Hide the shared construction pen and clear its transient active feature.
builder_reset_pen_tool :: proc(state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    pen := shapemodel.shape_entity_pack(state^.world_pen.shape)
    return builder_reset_tool(state, pen)
}

// Hide the shared construction compass and clear its transient active feature.
builder_reset_compass_tool :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    compass := shapemodel.shape_entity_pack(state^.world_compass.shape)
    return builder_reset_tool(state, compass)
}

// Retire one shared tool's transient feature and visible presentation atomically.
builder_reset_tool :: proc(
    state: ^core.Euclid_General_State, tool: u64) -> bool {
    if state == nil || state^.scene_command_batch_target != nil {
        return false
    }
    if tool == 0 {
        return true
    }
    batch: ^bridge_scene.Scene_Command_Batch =
        new(bridge_scene.Scene_Command_Batch, context.temp_allocator)
    bridge_scene.begin_native_scene_command_batch(
        state, batch, BUILDER_REQUEST_ID_PREFIX)
    feature_status := bridge_scene.shape_set_active_feature(state, tool, 0)
    visible_status := bridge_scene.shape_set_visible(state, tool, 0)
    bridge_scene.end_scene_command_batch(state)
    if feature_status != bridgemodel.BRIDGE_STATUS_OK ||
        visible_status != bridgemodel.BRIDGE_STATUS_OK {
        log.errorf("builder_tool_cleanup_capture_failed entity=%d feature=%d visible=%d",
            tool, feature_status, visible_status)
        return false
    }
    if !bridge_scene.commit_scene_command_batch(state, batch) {
        log.errorf("builder_tool_cleanup_commit_failed entity=%d generation=%d",
            tool, state^.builder.generation)
        return false
    }
    return true
}

// Cancel and consume the active native result before retiring any point owner.
builder_cancel_active_operation :: proc(
    state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.builder
    if !runtime^.active_operation {
        return true
    }
    cancel_status := active_operation_cancel_on_display(
        state, runtime^.active_reservation.execution)
    if cancel_status != .Ok && cancel_status != .Invalid_Handle {
        log.errorf("builder_operation_cancel_failed status=%d", cancel_status)
        return false
    }
    _, status := active_operation_consume_native_outcome(
        state, runtime^.active_reservation.outcome)
    if status != .Ok {
        return false
    }
    runtime^.active_operation = false
    return true
}

// Verify that all Builder shape entities exactly cover the owned world suffix.
builder_entities_match_world_suffix :: proc(
    runtime: ^buildermodel.Runtime, world: ^shapemodel.Shape_World) -> bool {
    if runtime == nil || world == nil {
        return false
    }
    if world.registry.entity_count < runtime^.base_entity_count {
        return false
    }
    expected_count := int(world.registry.entity_count - runtime^.base_entity_count)
    if expected_count > BUILDER_OWNED_ENTITY_CAPACITY {
        return false
    }
    entity_map: Builder_Owned_Entity_Map = {
        base_slot = runtime^.base_entity_count,
        max_slot = world.registry.entity_count,
    }
    return builder_mark_runtime_point_entities(runtime, world, &entity_map) &&
        builder_mark_runtime_line_entities(runtime, world, &entity_map) &&
        builder_mark_runtime_circle_entities(runtime, world, &entity_map) &&
        builder_owned_entity_map_is_complete(&entity_map, expected_count)
}

// Mark every live point identity in the runtime entity map.
builder_mark_runtime_point_entities :: proc(
    runtime: ^buildermodel.Runtime,
    world: ^shapemodel.Shape_World,
    entity_map: ^Builder_Owned_Entity_Map) -> bool {
    for record in runtime^.points[:runtime^.point_count] {
        if record.entity != 0 && !builder_mark_owned_entity(
            world, shapemodel.shape_entity_unpack(record.entity), entity_map) {
            return false
        }
    }
    return true
}

// Mark every line entity group in the runtime entity map.
builder_mark_runtime_line_entities :: proc(
    runtime: ^buildermodel.Runtime,
    world: ^shapemodel.Shape_World,
    entity_map: ^Builder_Owned_Entity_Map) -> bool {
    for &record in runtime^.lines[:runtime^.line_count] {
        if !builder_mark_line_entities(world, &record, entity_map) {
            return false
        }
    }
    return true
}

// Mark every live circle identity in the runtime entity map.
builder_mark_runtime_circle_entities :: proc(
    runtime: ^buildermodel.Runtime,
    world: ^shapemodel.Shape_World,
    entity_map: ^Builder_Owned_Entity_Map) -> bool {
    for record in runtime^.circles[:runtime^.circle_count] {
        if record.entity != 0 && !builder_mark_owned_entity(
            world, shapemodel.shape_entity_unpack(record.entity), entity_map) {
            return false
        }
    }
    return true
}

// Ensure each slot in the owned world suffix has exactly one Builder owner.
builder_owned_entity_map_is_complete :: proc(
    entity_map: ^Builder_Owned_Entity_Map, expected_count: int) -> bool {
    for index in 0..<expected_count {
        if !entity_map^.occupied[index] {
            return false
        }
    }
    return true
}

// Mark one generation-qualified entity in the contiguous owned suffix.
builder_mark_owned_entity :: proc(
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    entity_map: ^Builder_Owned_Entity_Map) -> bool {
    if entity_map == nil || entity.slot <= entity_map^.base_slot ||
        entity.slot > entity_map^.max_slot ||
        !shapemodel.shape_registry_resolves(&world^.registry, entity) {
        return false
    }
    index := int(entity.slot - entity_map^.base_slot - 1)
    if entity_map^.occupied[index] {
        return false
    }
    entity_map^.occupied[index] = true
    return true
}

// Mark all three consecutive native entities owned by one line record.
builder_mark_line_entities :: proc(
    world: ^shapemodel.Shape_World,
    record: ^buildermodel.Line_Record,
    entity_map: ^Builder_Owned_Entity_Map) -> bool {
    if record^.shape_entity == 0 {
        return record^.first_entity == 0 && record^.second_entity == 0
    }
    handle := builder_line_record_handle(record)
    return handle.first.slot == handle.shape.slot + 1 &&
        handle.second.slot == handle.first.slot + 1 &&
        builder_mark_owned_entity(world, handle.shape, entity_map) &&
        builder_mark_owned_entity(world, handle.first, entity_map) &&
        builder_mark_owned_entity(world, handle.second, entity_map)
}

// Validate a finite three-dimensional placement captured at admission.
builder_vector_is_finite :: proc(value: geometry.Vector3) -> bool {
    return !math.is_nan(value.x) && !math.is_inf(value.x) &&
        !math.is_nan(value.y) && !math.is_inf(value.y) &&
        !math.is_nan(value.z) && !math.is_inf(value.z)
}

// Ensure a runtime has a live generation and a still-available monotonic identity range.
builder_is_ready :: proc(runtime: ^buildermodel.Runtime) -> bool {
    return runtime != nil && runtime^.generation != 0 &&
        runtime^.next_command_id != 0 && runtime^.next_point_id != 0 &&
        runtime^.next_line_id != 0 && runtime^.next_circle_id != 0
}

// Reserve the high-bit request namespace for Builder operation identities.
builder_job_request_id :: proc(identity: buildermodel.Command_Identity) -> u64 {
    return BUILDER_REQUEST_ID_PREFIX | identity.id
}

// Pack the captured RGBA bytes using the native modifier color convention.
builder_pack_color :: proc(value: color.Color_RGBA8) -> u32 {
    return u32(value.r) | (u32(value.g) << 8) |
        (u32(value.b) << 16) | (u32(value.a) << 24)
}
