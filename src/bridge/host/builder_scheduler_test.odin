package julia_host

import buildermodel "../../animation/builder"
import bridge_scene "../scene"
import core "../../core"
import color "../../core/color"
import geometry "../../core/geometry"
import operations "../../animation/operations"
import particles "../../particles"
import modifier "../../animation"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import animation_model "../../core/animation"
import recording "../../animation/recording"
import math "core:math"
import testing "core:testing"
import log "core:log"

// Keep a real pen and live formation generation in the frozen test baseline.
builder_test_state_create :: proc(t: ^testing.T) -> ^core.Euclid_General_State {
    state := active_operation_test_state()
    testing.expect(t, animation_model.animation_memory_init(&state^.animation_memory))
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(&state^.animation_memory, 1),
        animation_model.Animation_Memory_Status.Ok)
    particles.formation_reset_generation(&state^.particle_system, 4)
    pen, status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    compass, compass_status := shapes.world_create_compass(&state^.shape_world, {
        joint1 = {0.5, 0.5, 1.4},
        joint2 = {0.7, 0.5, 1.4},
        limb_length = 0.2,
    })
    testing.expect_value(t, compass_status, shapemodel.Shape_World_Status.Ok)
    state^.world_compass = compass
    testing.expect_value(t, builder_begin(state), Builder_Status.Ok)
    return state
}

// Cancel a live Builder recipe before releasing the owning test state.
builder_test_state_destroy :: proc(state: ^core.Euclid_General_State) {
    if state^.builder.generation != 0 {
        _ = builder_restart(state)
    }
    animation_model.animation_memory_destroy(&state^.animation_memory)
    active_operation_test_destroy(state)
}

// Verify Builder recording allocates only after an explicit take start.
@(test)
builder_recording_no_allocation_without_start :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    before := animation_model.animation_memory_diagnostics(&state^.animation_memory)
    result := builder_enqueue_point(state, {0.25, 0.3, 0}, {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    after := animation_model.animation_memory_diagnostics(&state^.animation_memory)
    testing.expect_value(t, after.current_used, before.current_used)
}

// Verify Start is clean-slate and begins recording in the active memory generation.
@(test)
builder_start_recording_cancels_existing_shapes :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    testing.expect(t, point.generation != 0)
    state^.particle_system.use_max_dust_particles = 1
    state^.particle_system.low_particles.alive[0] = true
    state^.particle_system.low_particles.age[0] = 0.25
    state^.particle_system.low_particles.life[0] = 1
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(&state^.animation_memory, 41),
        animation_model.Animation_Memory_Status.Ok)
    testing.expect_value(t, builder_start_recording(state), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.recording_phase,
        buildermodel.Recording_Phase.Recording)
    testing.expect_value(t, state^.builder.point_count, 0)
    testing.expect_value(t, state^.builder.job_count, 0)
    testing.expect_value(t, state^.builder.next_take_serial, u64(1))
    testing.expect(t, state^.particle_system.low_particles.alive[0])
    testing.expect(t, state^.particle_system.low_particles.age[0] > 0.25)
}

// Verify Refresh cancels mid-stroke work and resets recording without a memory reset.
@(test)
builder_refresh_mid_stroke_resets_recording :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(&state^.animation_memory, 42),
        animation_model.Animation_Memory_Status.Ok)
    testing.expect_value(t, builder_start_recording(state), Builder_Status.Ok)
    circle := builder_enqueue_circle(state, {0.5, 0.5, 0}, {0.7, 0.5, 0},
        {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, circle.status, Builder_Status.Ok)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, state^.builder.active_operation)
    memory_generation := state^.animation_memory.generation
    sealed_bytes := state^.builder.recording_sealed_bytes
    testing.expect_value(t,
        builder_reset_all_and_recording(state), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.recording_phase,
        buildermodel.Recording_Phase.Idle)
    testing.expect(t, !state^.builder.active_operation)
    testing.expect_value(t, state^.animation_memory.generation, memory_generation)
    testing.expect_value(t,
        state^.builder.recording_sealed_bytes, sealed_bytes)
}

// Verify Stop seals a circle construction that is still native .Constructing.
@(test)
builder_stop_mid_circle_seals_playable_slice :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(&state^.animation_memory, 43),
        animation_model.Animation_Memory_Status.Ok)
    testing.expect_value(t, builder_start_recording(state), Builder_Status.Ok)
    circle := builder_enqueue_circle(state, {0.5, 0.5, 0}, {0.7, 0.5, 0},
        {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, circle.status, Builder_Status.Ok)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, state^.builder.active_operation)
    testing.expect_value(t, builder_stop_recording(state), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.recording_phase,
        buildermodel.Recording_Phase.Stopped)
    testing.expect(t, len(state^.builder.stopped_take.actions) >= 2)
    testing.expect_value(t, state^.builder.stopped_take.actions[1].kind,
        recording.Action_Kind.Circle)
}


// Enqueue one point with stable test style and placement.
builder_test_enqueue_point :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) ->
        buildermodel.Point_Identity {
    result := builder_enqueue_point(
        state, {0.25, 0.3, 0}, {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    return result.point
}

// Advance one construction through the Terminal-default full line duration.
builder_test_complete_line_head :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    identity: buildermodel.Line_Identity) {
    if !state^.builder.active_operation {
        testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    }
    for _ in 0..<450 {
        state^.fixed_step += 1
        advance_active_operations(state, 0.02)
        status := builder_fixed_step(state, true)
        particles.update_particles(&state^.particle_system, 0.02)
        if !state^.builder.active_operation {
            testing.expect_value(t, status, Builder_Status.Ok)
            break
        }
    }
    record, status := builder_find_line(&state^.builder, identity)
    testing.expect_value(t, status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Line_State.Ready)
}

// Advance one circle construction through the Terminal-default compass duration.
builder_test_complete_circle_head :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    identity: buildermodel.Circle_Identity) {
    if !state^.builder.active_operation {
        testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    }
    for _ in 0..<450 {
        state^.fixed_step += 1
        advance_active_operations(state, 0.02)
        status := builder_fixed_step(state, true)
        particles.update_particles(&state^.particle_system, 0.02)
        if !state^.builder.active_operation {
            testing.expect_value(t, status, Builder_Status.Ok)
            break
        }
    }
    record, status := builder_find_circle(&state^.builder, identity)
    testing.expect_value(t, status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Circle_State.Ready)
}

// Keep Builder point construction at Terminal's default full-sequence duration.
@(test)
builder_point_submission_uses_terminal_default_duration :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    job: buildermodel.Job = {
        kind = .Construct_Point,
        identity = {
            generation = 1,
            id = 1,
        },
        point = {
            generation = 1,
            id = 1,
        },
        position = {0.25, 0.3, 0},
        style = {
            color_set = true,
            color = {12, 34, 56, 255},
            brush_set = true,
            brush_size = 5,
        },
    }
    submission := builder_point_submission(state, job, {
        slot = 1,
        generation = 1,
    })
    testing.expect_value(t, submission.modifier_request.duration, f32(5.5))
}

// Capture line style, ordered endpoints, duration, and all native resource claims.
@(test)
builder_line_submission_uses_terminal_default_duration :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    first: geometry.Vector3 = {0.2, 0.3, 0}
    second: geometry.Vector3 = {0.8, 0.7, 0}
    line_color: color.Color_RGBA8 = {12, 34, 56, 255}
    result := builder_enqueue_line(state, first, second, line_color, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    job := state^.builder.jobs[state^.builder.job_head]
    predicted, available := builder_next_line_handle(&state^.shape_world)
    testing.expect(t, available)
    submission := builder_line_submission(state, job, predicted)

    testing.expect_value(
        t, submission.modifier_request.kind, modifier.Modifier_Kind.Construct_Line)
    testing.expect_value(t, submission.modifier_request.duration, f32(7.5))
    testing.expect_value(t, submission.modifier_request.start_position, first)
    testing.expect_value(t, submission.modifier_request.second_position, second)
    testing.expect_value(t, submission.modifier_request.brush, f32(0.08))
    testing.expect_value(t, submission.modifier_request.color_packed, u32(0xff38220c))
    testing.expect_value(t, submission.claim_count, 5)
    testing.expect_value(t, result.line, state^.builder.lines[0].identity)
    testing.expect_value(t, state^.builder.lines[0].first_endpoint.endpoint,
        buildermodel.Line_Endpoint_Kind.First)
    testing.expect_value(t, state^.builder.lines[0].second_endpoint.endpoint,
        buildermodel.Line_Endpoint_Kind.Second)
}

// Capture the circle's complete resolved geometry in its FIFO record and job.
@(test)
builder_circle_admission_captures_geometry_and_style :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    center: geometry.Vector3 = {0.5, 0.5, 0}
    circle_color: color.Color_RGBA8 = {12, 34, 56, 255}
    result := builder_enqueue_circle(
        state, center, center, circle_color, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    testing.expect_value(t, result.circle.generation, state^.builder.generation)
    testing.expect_value(t, result.circle.id, u64(1))
    testing.expect_value(
        t, result.circle_geometry.radius, buildermodel.BUILDER_CIRCLE_MIN_RADIUS)
    testing.expect_value(t, result.circle_geometry.center, center)
    testing.expect_value(t, state^.builder.job_count, 1)

    record, find_status := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Circle_State.Pending)
    testing.expect_value(t, record^.circle_geometry, result.circle_geometry)
    testing.expect_value(t, record^.color, circle_color)
    testing.expect_value(t, record^.brush_size, f32(0.08))
    job := state^.builder.jobs[state^.builder.job_head]
    testing.expect_value(t, job.kind, buildermodel.Job_Kind.Construct_Circle)
    testing.expect_value(t, job.circle, result.circle)
    testing.expect_value(t, job.circle_geometry, result.circle_geometry)
    testing.expect_value(t, job.identity, result.command)
}

// Keep the full native circle request at the Terminal compass timing and style.
@(test)
builder_circle_submission_uses_terminal_default_duration :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    center: geometry.Vector3 = {0.5, 0.5, 0}
    result := builder_enqueue_circle(
        state, center, {0.7, 0.5, 0}, {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    job := state^.builder.jobs[state^.builder.job_head]
    predicted, available := shapemodel.shape_registry_next_entity(
        &state^.shape_world.registry)
    testing.expect(t, available)
    submission := builder_circle_submission(state, job, predicted)

    testing.expect_value(
        t, submission.modifier_request.kind, modifier.Modifier_Kind.Construct_Circle)
    testing.expect_value(t, submission.modifier_request.duration, f32(8))
    testing.expect_value(t, submission.modifier_request.start_position, center)
    testing.expect_value(
        t, submission.modifier_request.second_position, (geometry.Vector3{0.7, 0.5, 0}))
    testing.expect(t, math.abs(submission.modifier_request.radius - 0.2) < 0.000001)
    testing.expect_value(
        t, submission.modifier_request.angle, f32(2 * math.PI))
    testing.expect_value(t, submission.modifier_request.brush, f32(0.08))
    testing.expect_value(t, submission.modifier_request.color_packed, u32(0xff38220c))
    testing.expect_value(t, submission.claim_count, 3)
    testing.expect_value(t, submission.claims[1].identity,
        shapemodel.shape_entity_pack(state^.world_compass.joint1))
    testing.expect_value(t, submission.claims[2].identity,
        shapemodel.shape_entity_pack(state^.world_compass.joint2))
}

// Construct a captured circle through the native FIFO and commit its arc.
@(test)
builder_circle_constructs_with_captured_geometry_and_style :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    center: geometry.Vector3 = {0.4, 0.55, 0}
    circle_color: color.Color_RGBA8 = {12, 34, 56, 255}
    result := builder_enqueue_circle(
        state, center, {0.6, 0.55, 0}, circle_color, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    state^.builder.color = {200, 201, 202, 255}
    state^.builder.brush_size = 0.9

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    record, find_status := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect(t, record^.state == buildermodel.Circle_State.Constructing &&
        record^.entity != 0)
    progress, found := operations.active_operation_observe(
        &state^.active_operations, state^.builder.active_reservation.execution)
    testing.expect(t, found)
    testing.expect_value(t, progress.duration, f64(8))

    builder_test_complete_circle_head(t, state, result.circle)
    record, _ = builder_find_circle(&state^.builder, result.circle)
    arc, arc_found := shapemodel.shape_component_get(
        &state^.shape_world.arcs, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.entity))
    transform, transform_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.entity))
    testing.expect(t, arc_found && transform_found && transform.position == center)
    testing.expect_value(t, arc.radius, result.circle_geometry.radius)
    testing.expect_value(t, arc.sweep_theta, f32(2 * math.PI))
    testing.expect_value(t, record^.color, circle_color)
    testing.expect_value(t, record^.brush_size, f32(0.08))
    view := bridge_scene.shape_get_view(state, record^.entity)
    testing.expect_value(t, view.color, circle_color)
    testing.expect_value(t, view.brush_size, f32(0.08))
    testing.expect_value(t, view.visible, u8(1))
}

// Apply circle inspection changes only after the native construction head completes.
@(test)
builder_pending_circle_edits_commit_in_fifo_order :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    initial: color.Color_RGBA8 = {12, 34, 56, 255}
    changed: color.Color_RGBA8 = {90, 80, 70, 255}
    result := builder_enqueue_circle(state,
        {0.4, 0.55, 0}, {0.6, 0.55, 0}, initial, 0.08)
    _, style_status := builder_enqueue_circle_style(state, result.circle, {
        color_set = true,
        color = changed,
        brush_set = true,
        brush_size = 0.12,
    })
    _, hide_status := builder_enqueue_circle_hide(state, result.circle)
    _, show_status := builder_enqueue_circle_show(state, result.circle)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    testing.expect_value(t, style_status, Builder_Status.Ok)
    testing.expect_value(t, hide_status, Builder_Status.Ok)
    testing.expect_value(t, show_status, Builder_Status.Ok)
    builder_test_complete_circle_head(t, state, result.circle)
    record, _ := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, record^.color, initial)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, record^.color, changed)
    testing.expect_value(t, record^.brush_size, f32(0.12))
    view := bridge_scene.shape_get_view(state, record^.entity)
    testing.expect_value(t, view.color, changed)
    testing.expect_value(t, view.brush_size, f32(0.12))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, !record^.visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, record^.entity).visible, u8(0))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, record^.visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, record^.entity).visible, u8(1))
}

// Circle edits retain the latest queued geometry across older FIFO commits.
@(test)
builder_circle_moves_preserve_fifo_effective_geometry :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    created := builder_enqueue_circle(state,
        {0.5, 0.5, 0}, {0.7, 0.5, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_circle_head(t, state, created.circle)
    record, _ := builder_find_circle(&state^.builder, created.circle)
    moved := builder_enqueue_circle_move(
        state, created.circle, .Center, {0.3, 0.4, 0}, 0)
    resized := builder_enqueue_circle_move(
        state, created.circle, .Radius, {}, 0.8)
    testing.expect_value(t, moved.status, Builder_Status.Ok)
    testing.expect_value(t, resized.status, Builder_Status.Ok)
    testing.expect_value(t, resized.circle_geometry.center, moved.circle_geometry.center)
    testing.expect_value(t, resized.circle_geometry.radius, f32(0.3))
    testing.expect_value(t, record^.circle_geometry, created.circle_geometry)
    testing.expect_value(t, record^.preview_command, resized.command)
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, resized.command)
    builder_test_expect_circle_geometry(t, state, record, moved.circle_geometry)
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect(t, !record^.preview_active)
    builder_test_expect_circle_geometry(t, state, record, resized.circle_geometry)
}

// Verify committed scene geometry and interpolation samples match the FIFO record.
builder_test_expect_circle_geometry :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    record: ^buildermodel.Circle_Record, expected: buildermodel.Circle_Geometry) {
    entity := shapemodel.shape_entity_unpack(record^.entity)
    transform, transform_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry, entity)
    arc, arc_found := shapemodel.shape_component_get(
        &state^.shape_world.arcs, &state^.shape_world.registry, entity)
    testing.expect(t, transform_found && arc_found)
    testing.expect_value(t, record^.circle_geometry, expected)
    testing.expect_value(t, transform.position, expected.center)
    testing.expect_value(t, transform.previous_position, expected.center)
    testing.expect_value(t, arc.radius, expected.radius)
    testing.expect_value(t, arc.previous_radius, expected.radius)
}

// Failed and stale circle admissions cannot replace an already accepted preview.
@(test)
builder_rejected_circle_move_preserves_accepted_preview :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    created := builder_enqueue_circle(state,
        {0.5, 0.5, 0}, {0.7, 0.5, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_circle_head(t, state, created.circle)
    record, _ := builder_find_circle(&state^.builder, created.circle)
    accepted := builder_enqueue_circle_move(
        state, created.circle, .Radius, {}, 0.1)
    stale := builder_enqueue_circle_move(state, {
        generation = 2,
        id = created.circle.id,
    }, .Center, {0.3, 0.3, 0}, 0)
    testing.expect_value(t, stale.status, Builder_Status.Stale_Identity)
    for state^.builder.job_count < buildermodel.BUILDER_JOB_CAPACITY {
        _, status := builder_enqueue_circle_hide(state, created.circle)
        testing.expect_value(t, status, Builder_Status.Ok)
    }
    rejected := builder_enqueue_circle_move(
        state, created.circle, .Center, {0.3, 0.3, 0}, 0)
    testing.expect_value(t, rejected.status, Builder_Status.Queue_Full)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, accepted.command)
    testing.expect_value(t, record^.preview_geometry, accepted.circle_geometry)
}

// Revalidate queued geometry before the scene transaction and leave the world intact.
@(test)
builder_invalid_circle_move_fails_without_scene_mutation :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    created := builder_enqueue_circle(state,
        {0.5, 0.5, 0}, {0.7, 0.5, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_circle_head(t, state, created.circle)
    record, _ := builder_find_circle(&state^.builder, created.circle)
    original := record^.circle_geometry
    accepted := builder_enqueue_circle_move(
        state, created.circle, .Radius, {}, 0.1)
    testing.expect_value(t, accepted.status, Builder_Status.Ok)
    state^.builder.jobs[state^.builder.job_head].circle_geometry.radius = 1
    testing.expect_value(t,
        builder_fixed_step(state, false), Builder_Status.Invalid_Argument)
    testing.expect(t, !record^.preview_active)
    builder_test_expect_circle_geometry(t, state, record, original)
}

// A completion cannot retire a preview with a different generation-qualified command.
@(test)
builder_circle_completion_preserves_nonmatching_preview :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    created := builder_enqueue_circle(state,
        {0.5, 0.5, 0}, {0.7, 0.5, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_circle_head(t, state, created.circle)
    record, _ := builder_find_circle(&state^.builder, created.circle)
    moved := builder_enqueue_circle_move(
        state, created.circle, .Center, {0.4, 0.4, 0}, 0)
    testing.expect_value(t, moved.status, Builder_Status.Ok)
    record^.preview_command.generation += 1
    expected := record^.preview_command
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, expected)
}

// Reject circle record and world-capacity exhaustion before publishing native state.
@(test)
builder_circle_admission_and_world_capacity_are_bounded :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    center: geometry.Vector3 = {0.5, 0.5, 0}
    state^.builder.job_count = buildermodel.BUILDER_JOB_CAPACITY
    queue_full := builder_enqueue_circle(
        state, center, center, {}, 0.08)
    testing.expect_value(t, queue_full.status, Builder_Status.Queue_Full)
    testing.expect_value(t, state^.builder.circle_count, 0)

    state^.builder.job_count = 0
    state^.builder.circle_count = buildermodel.BUILDER_CIRCLE_CAPACITY
    capacity_full := builder_enqueue_circle(
        state, center, center, {}, 0.08)
    testing.expect_value(
        t, capacity_full.status, Builder_Status.Circle_Capacity_Full)
    testing.expect_value(
        t, state^.builder.circle_count, buildermodel.BUILDER_CIRCLE_CAPACITY)
    state^.builder.circle_count = 0

    result := builder_enqueue_circle(state, center, center, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    arcs_count := state^.shape_world.arcs.count
    state^.shape_world.arcs.count = shapemodel.MAX_SHAPE_ENTITIES
    testing.expect_value(
        t, builder_fixed_step(state, true), Builder_Status.Circle_Capacity_Full)
    state^.shape_world.arcs.count = arcs_count
    record, find_status := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Circle_State.Failed)
    testing.expect_value(t, record^.entity, u64(0))
}

// Roll back cancelled circle construction and invalidate its generation identity.
@(test)
builder_circle_cancellation_rolls_back_and_restart_stales_identity :: proc(
    t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    center: geometry.Vector3 = {0.5, 0.5, 0}
    result := builder_enqueue_circle(
        state, center, {0.7, 0.5, 0}, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    base_count := state^.builder.base_entity_count

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(
        t, state^.shape_world.registry.entity_count, base_count + 1)
    reservation := state^.builder.active_reservation
    testing.expect_value(t, active_operation_cancel_on_display(
        state, reservation.execution), operations.Active_Operation_Status.Ok)
    testing.expect_value(
        t, builder_fixed_step(state, true), Builder_Status.Native_Failure)
    record, find_status := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Circle_State.Failed)
    testing.expect_value(t, record^.entity, u64(0))
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)

    generation := state^.builder.generation
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.generation, generation + 1)
    _, stale_status := builder_find_circle(&state^.builder, result.circle)
    testing.expect_value(t, stale_status, Builder_Status.Stale_Identity)
}

// Construct a captured line through the native FIFO and commit both endpoint transforms.
@(test)
builder_line_constructs_and_commits_captured_geometry :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    first: geometry.Vector3 = {0.2, 0.3, 0}
    second: geometry.Vector3 = {0.8, 0.7, 0}
    line_color: color.Color_RGBA8 = {12, 34, 56, 255}
    result := builder_enqueue_line(state, first, second, line_color, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    state^.builder.color = {200, 201, 202, 255}
    state^.builder.brush_size = 0.9

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    record, find_status := builder_find_line(&state^.builder, result.line)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Line_State.Constructing)
    testing.expect(t, record^.shape_entity != 0 &&
        record^.first_entity != 0 && record^.second_entity != 0)
    builder_test_expect_line_transform_position(t, state, record^.first_entity, first)
    builder_test_expect_line_transform_position(t, state, record^.second_entity, first)
    progress, found := operations.active_operation_observe(
        &state^.active_operations, state^.builder.active_reservation.execution)
    testing.expect(t, found)
    testing.expect_value(t, progress.duration, f64(7.5))

    builder_test_complete_line_head(t, state, result.line)
    record, _ = builder_find_line(&state^.builder, result.line)
    first_transform, first_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.first_entity))
    second_transform, second_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.second_entity))
    testing.expect(t, first_found && second_found)
    testing.expect_value(t, first_transform.position, first)
    testing.expect_value(t, second_transform.position, second)
    testing.expect_value(t, record^.color, line_color)
    testing.expect_value(t, record^.brush_size, f32(0.08))
}

// Keep the first visible sample interpolated from the start, then follow pen progress.
@(test)
builder_line_construction_advances_from_empty_geometry :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    first: geometry.Vector3 = {0.2, 0.3, 0}
    second: geometry.Vector3 = {0.8, 0.7, 0}
    result := builder_enqueue_line(state, first, second, {12, 34, 56, 255}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    record, status := builder_find_line(&state^.builder, result.line)
    testing.expect_value(t, status, Builder_Status.Ok)
    shapes.shape_world_update_previous_values(&state^.shape_world)
    state^.fixed_step += 1
    advance_active_operations(state, 2.17)
    builder_test_expect_line_transform_position(t, state, record^.second_entity, first)
    shapes.shape_world_update_previous_values(&state^.shape_world)
    state^.fixed_step += 1
    advance_active_operations(state, 0.01)
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.second_entity))
    testing.expect(t, found)
    testing.expect_value(t, transform.previous_position, first)
    testing.expect(t, transform.position.x > first.x && transform.position.x < second.x)
    builder_test_expect_line_midpoint(t, state, record, first, second)
    state^.fixed_step += 1
    advance_active_operations(state, 3.75)
    builder_test_expect_line_transform_position(t, state, record^.first_entity, first)
    transform, found = shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.second_entity))
    testing.expect(t, found)
    testing.expect_value(t, transform.position, second)
}

// Verify midpoint interpolation and pen position during line construction.
builder_test_expect_line_midpoint :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    record: ^buildermodel.Line_Record, first, second: geometry.Vector3) {
    shapes.shape_world_update_previous_values(&state^.shape_world)
    state^.fixed_step += 1
    advance_active_operations(state, 1.57)
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(record^.second_entity))
    testing.expect(t, found)
    testing.expect(t, math.abs(transform.position.x - (first.x + second.x) * 0.5) < 1e-5)
    testing.expect(t, math.abs(transform.position.y - (first.y + second.y) * 0.5) < 1e-5)
    testing.expect(t, transform.previous_position.x < transform.position.x)
    pen := bridge_scene.shape_get_view(
        state, shapemodel.shape_entity_pack(state^.world_pen.joint1))
    testing.expect_value(t, pen.position, transform.position)
}

// Keep the line head pending when the shared FIFO is full and enforce line-record bounds.
@(test)
builder_line_admission_respects_queue_and_record_capacity :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    first: geometry.Vector3 = {0.2, 0.3, 0}
    second: geometry.Vector3 = {0.8, 0.7, 0}
    result := builder_enqueue_line(state, first, second, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    for _ in 0..<buildermodel.BUILDER_JOB_CAPACITY - 1 {
        queued := builder_enqueue_line(state, first, second, {}, 0.08)
        testing.expect_value(t, queued.status, Builder_Status.Ok)
    }
    full := builder_enqueue_line(state, first, second, {}, 0.08)
    testing.expect_value(t, full.status, Builder_Status.Queue_Full)
    testing.expect_value(t, state^.builder.job_count, buildermodel.BUILDER_JOB_CAPACITY)
    testing.expect_value(t, state^.builder.line_count, buildermodel.BUILDER_JOB_CAPACITY)

    testing.expect_value(
        t, builder_restart(state), Builder_Status.Ok)
    state^.builder.line_count = buildermodel.BUILDER_LINE_CAPACITY
    exhausted := builder_enqueue_line(state, first, second, {}, 0.08)
    testing.expect_value(t, exhausted.status, Builder_Status.Line_Capacity_Full)
}

// Reject world-capacity exhaustion before line publication and retain failure status.
@(test)
builder_line_native_capacity_failure_publishes_no_entities :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    result := builder_enqueue_line(
        state, {0.2, 0.3, 0}, {0.8, 0.7, 0}, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    base_count := state^.builder.base_entity_count
    state^.shape_world.registry.entity_count = shapemodel.MAX_SHAPE_ENTITIES - 2

    testing.expect_value(
        t, builder_fixed_step(state, true), Builder_Status.Line_Capacity_Full)
    state^.shape_world.registry.entity_count = base_count
    record, find_status := builder_find_line(&state^.builder, result.line)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Line_State.Failed)
    testing.expect_value(t, record^.shape_entity, u64(0))
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
}

// Create a Builder baseline with every native operation slot occupied.
builder_test_native_pressure_state_create :: proc(t: ^testing.T) -> (
    ^core.Euclid_General_State,
    [operations.ACTIVE_OPERATION_SLOT_COUNT]operations.Active_Operation_Reservation) {
    state := active_operation_test_state()
    particles.formation_reset_generation(&state^.particle_system, 4)
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    points: [operations.ACTIVE_OPERATION_SLOT_COUNT]shapemodel.Shape_Point_Handle
    for index in 0..<operations.ACTIVE_OPERATION_SLOT_COUNT {
        point, point_status := shapes.world_create_point(
            &state^.shape_world, {f32(index) * 0.01, 0.1, 0}, {})
        testing.expect_value(t, point_status, shapemodel.Shape_World_Status.Ok)
        points[index] = point
    }
    testing.expect_value(t, builder_begin(state), Builder_Status.Ok)
    RESERVATION_COUNT :: operations.ACTIVE_OPERATION_SLOT_COUNT
    reservations: [RESERVATION_COUNT]operations.Active_Operation_Reservation
    for index in 0..<operations.ACTIVE_OPERATION_SLOT_COUNT {
        entity := shapemodel.shape_entity_pack(points[index].entity)
        request: modifier.Modifier_Request = {
            kind = .Set_Point_Position,
            entity = entity,
            duration = 1,
            displacement = {0.01, 0, 0},
        }
        submission := active_operation_test_submission(
            u64(index + 100), request, active_operation_test_claim(entity))
        submission.consumer = .Native
        reservation, admission_status := active_operation_submit_modifier(
            state, submission)
        testing.expect_value(t, admission_status, operations.Active_Operation_Status.Ok)
        reservations[index] = reservation
    }
    return state, reservations
}

// Retry a queued line while native operation slots are temporarily exhausted.
@(test)
builder_line_retries_native_operation_slot_pressure :: proc(t: ^testing.T) {
    state, reservations := builder_test_native_pressure_state_create(t)
    defer builder_test_state_destroy(state)
    result := builder_enqueue_line(
        state, {0.2, 0.3, 0}, {0.8, 0.7, 0}, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    base_count := state^.builder.base_entity_count

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Retry)
    record, _ := builder_find_line(&state^.builder, result.line)
    testing.expect_value(t, record^.state, buildermodel.Line_State.Pending)
    testing.expect_value(t, record^.shape_entity, u64(0))
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
    for reservation in reservations {
        testing.expect_value(t, active_operation_cancel_on_display(
            state, reservation.execution), operations.Active_Operation_Status.Ok)
        _, consume_status := active_operation_consume_native_outcome(
            state, reservation.outcome)
        testing.expect_value(t, consume_status, operations.Active_Operation_Status.Ok)
    }
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(
        t, state^.shape_world.registry.entity_count, base_count + 3)
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
}

// Roll back the complete host/endpoint group when its native recipe is cancelled.
@(test)
builder_line_cancellation_rolls_back_owned_entities :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    result := builder_enqueue_line(
        state, {0.2, 0.3, 0}, {0.8, 0.7, 0}, {}, 0.08)
    testing.expect_value(t, result.status, Builder_Status.Ok)
    base_count := state^.builder.base_entity_count
    base_transform_count := state^.shape_world.transforms.count
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(
        t, state^.shape_world.registry.entity_count, base_count + 3)
    reservation := state^.builder.active_reservation
    testing.expect_value(t, active_operation_cancel_on_display(
        state, reservation.execution), operations.Active_Operation_Status.Ok)

    testing.expect_value(
        t, builder_fixed_step(state, true), Builder_Status.Native_Failure)
    record, find_status := builder_find_line(&state^.builder, result.line)
    testing.expect_value(t, find_status, Builder_Status.Ok)
    testing.expect_value(t, record^.state, buildermodel.Line_State.Failed)
    testing.expect_value(t, record^.shape_entity, u64(0))
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
    testing.expect_value(t, state^.shape_world.transforms.count,
        base_transform_count)
}

// Retire mixed point and line groups in reverse native suffix order.
@(test)
builder_restart_retires_mixed_point_and_line_groups :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    builder_test_complete_head(t, state)
    line := builder_enqueue_line(
        state, {0.2, 0.3, 0}, {0.8, 0.7, 0}, {}, 0.08)
    testing.expect_value(t, line.status, Builder_Status.Ok)
    builder_test_complete_line_head(t, state, line.line)
    base_count := state^.builder.base_entity_count

    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
    _, stale_status := builder_find_line(&state^.builder, line.line)
    testing.expect_value(t, stale_status, Builder_Status.Stale_Identity)
    _, point_stale_status := builder_find_point(&state^.builder, point)
    testing.expect_value(t, point_stale_status, Builder_Status.Stale_Identity)
}

// Advance one construction through the Terminal-default full pen duration.
builder_test_complete_head :: proc(t: ^testing.T, state: ^core.Euclid_General_State) {
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    for _ in 0..<300 {
        state^.fixed_step += 1
        advance_active_operations(state, 0.02)
        status := builder_fixed_step(state, true)
        particles.update_particles(&state^.particle_system, 0.02)
        if !state^.builder.active_operation {
            testing.expect_value(t, status, Builder_Status.Ok)
            break
        }
    }
    record, _ := builder_find_point(
        &state^.builder, state^.builder.points[0].identity)
    testing.expect_value(t, record^.state, buildermodel.Point_State.Ready)
}

// Count the active head against all 32 bounded FIFO positions.
@(test)
builder_fifo_capacity_includes_active_construction :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    _ = builder_test_enqueue_point(t, state)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    for _ in 0 ..< buildermodel.BUILDER_JOB_CAPACITY - 1 {
        result := builder_enqueue_point(
            state, {0.3, 0.4, 0}, {1, 2, 3, 255}, 0.04)
        testing.expect_value(t, result.status, Builder_Status.Ok)
    }
    result := builder_enqueue_point(
        state, {0.4, 0.5, 0}, {1, 2, 3, 255}, 0.04)
    testing.expect_value(t, result.status, Builder_Status.Queue_Full)
    testing.expect_value(t, state^.builder.job_count, buildermodel.BUILDER_JOB_CAPACITY)
}

// Preserve command order and FIFO ring wraparound while reusing one ready point.
@(test)
builder_fifo_wraparound_preserves_visibility_order :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    builder_test_complete_head(t, state)
    for index in 0 ..< buildermodel.BUILDER_JOB_CAPACITY {
        _, status := builder_enqueue_visibility(state, point, index % 2 == 1)
        testing.expect_value(t, status, Builder_Status.Ok)
    }
    _, full_status := builder_enqueue_hide(state, point)
    testing.expect_value(t, full_status, Builder_Status.Queue_Full)
    for _ in 0 ..< buildermodel.BUILDER_JOB_CAPACITY / 2 {
        testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    }
    for index in 0 ..< buildermodel.BUILDER_JOB_CAPACITY / 2 {
        _, status := builder_enqueue_visibility(state, point, index % 2 == 0)
        testing.expect_value(t, status, Builder_Status.Ok)
    }
    for _ in 0 ..< buildermodel.BUILDER_JOB_CAPACITY {
        testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    }
    testing.expect(t, !state^.builder.points[0].visible)
}

// Position changes commit in order and preserve point identity and style.
@(test)
builder_move_commits_transactionally_in_fifo_order :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    builder_test_complete_head(t, state)
    record := &state^.builder.points[0]
    entity := record^.entity
    initial := record^.position
    target: geometry.Vector3 = {0.6, 0.7, 0}
    _, style_status := builder_enqueue_style(state, point, {
        color_set = true,
        color = {90, 80, 70, 255},
    })
    command, status := builder_enqueue_move(state, point, target)
    testing.expect_value(t, style_status, Builder_Status.Ok)
    testing.expect_value(t, status, Builder_Status.Ok)
    record^.preview_active = true
    record^.preview_position = target
    record^.preview_command = command
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect_value(t, record^.position, initial)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect_value(t, record^.position, target)
    testing.expect_value(t, record^.identity, point)
    testing.expect_value(t, record^.entity, entity)
    testing.expect_value(t, record^.color, color.Color_RGBA8{90, 80, 70, 255})
    testing.expect(t, !record^.preview_active)
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(entity))
    testing.expect(t, found)
    testing.expect_value(t, transform.position, target)
    testing.expect_value(t, transform.previous_position, target)
    _, invalid := builder_enqueue_move(state, point, {2, 0, 0})
    testing.expect_value(t, invalid, Builder_Status.Invalid_Argument)
}

// An older committed move cannot retire a newer move's displayed preview.
@(test)
builder_move_preview_tracks_latest_admitted_command :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    builder_test_complete_head(t, state)
    first: geometry.Vector3 = {0.4, 0.4, 0}
    second: geometry.Vector3 = {0.6, 0.6, 0}
    _, first_status := builder_enqueue_move(state, point, first)
    command, second_status := builder_enqueue_move(state, point, second)
    testing.expect_value(t, first_status, Builder_Status.Ok)
    testing.expect_value(t, second_status, Builder_Status.Ok)
    record := &state^.builder.points[0]
    record^.preview_active = true
    record^.preview_position = second
    record^.preview_command = command
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect_value(t, record^.position, first)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_position, second)
    testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
    testing.expect_value(t, record^.position, second)
    testing.expect(t, !record^.preview_active)
}

// Stress native-only Builder edits beyond interval-ledger capacity without Julia ticks.
@(test)
builder_native_only_steps_exceed_formation_ledger_without_tick_requests :: proc(
    t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    builder_test_complete_head(t, state)
    service := new(Julia_Runtime_Service, context.allocator)
    state^.julia_runtime_service = service
    defer free(service, context.allocator)
    defer state^.julia_runtime_service = nil
    service^.animation_tick_sequence = 257
    before_tick_sequence := service^.animation_tick_sequence
    for index in 0..<300 {
        color: color.Color_RGBA8 = {u8(index % 255), 20, 30, 255}
        _, enqueue_status := builder_enqueue_style(state, point, {
            color_set = true,
            color = color,
        })
        testing.expect_value(t, enqueue_status, Builder_Status.Ok)
        testing.expect_value(t, builder_fixed_step(state, false), Builder_Status.Ok)
        testing.expect_value(t, state^.builder.job_count, 0)
    }
    testing.expect_value(t, service^.animation_tick_sequence, before_tick_sequence)
    diagnostics := operations.active_operation_storage_diagnostics(
        &state^.active_operations)
    testing.expect_value(t, diagnostics.execution_live, 0)
    testing.expect_value(t, diagnostics.execution_reserved, 0)
    testing.expect_value(t, diagnostics.outcome_used, 0)
    testing.expect_value(t, diagnostics.payload_used, 0)
    testing.expect_value(t, diagnostics.claim_used, 0)
}

// Resolve edits accepted against a pending point after its native recipe commits.
@(test)
builder_pending_point_edits_commit_in_fifo_order :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    initial: color.Color_RGBA8 = {12, 34, 56, 255}
    changed: color.Color_RGBA8 = {90, 80, 70, 255}
    point_result := builder_enqueue_point(state, {0.25, 0.3, 0}, initial, 0.08)
    point := point_result.point
    _, style_status := builder_enqueue_style(state, point, {
        color_set = true,
        color = changed,
    })
    _, hide_status := builder_enqueue_hide(state, point)
    _, show_status := builder_enqueue_show(state, point)
    testing.expect_value(t, style_status, Builder_Status.Ok)
    testing.expect_value(t, hide_status, Builder_Status.Ok)
    testing.expect_value(t, show_status, Builder_Status.Ok)
    builder_test_complete_head(t, state)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.points[0].color, changed)
    testing.expect_value(t, state^.builder.points[0].brush_size, f32(0.08))
    view := bridge_scene.shape_get_view(state, state^.builder.points[0].entity)
    testing.expect_value(t, view.color, changed)
    testing.expect_value(t, view.brush_size, f32(0.08))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, !state^.builder.points[0].visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, state^.builder.points[0].entity).visible, u8(0))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, state^.builder.points[0].visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, state^.builder.points[0].entity).visible, u8(1))
}

// Apply line inspection changes only after the native construction head completes.
@(test)
builder_pending_line_edits_commit_in_fifo_order :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    initial: color.Color_RGBA8 = {12, 34, 56, 255}
    changed: color.Color_RGBA8 = {90, 80, 70, 255}
    line_result := builder_enqueue_line(
        state, {0.25, 0.3, 0}, {0.75, 0.3, 0}, initial, 0.08)
    line := line_result.line
    _, style_status := builder_enqueue_line_style(state, line, {
        color_set = true,
        color = changed,
        brush_set = true,
        brush_size = 0.12,
    })
    _, hide_status := builder_enqueue_line_hide(state, line)
    _, show_status := builder_enqueue_line_show(state, line)
    testing.expect_value(t, line_result.status, Builder_Status.Ok)
    testing.expect_value(t, style_status, Builder_Status.Ok)
    testing.expect_value(t, hide_status, Builder_Status.Ok)
    testing.expect_value(t, show_status, Builder_Status.Ok)

    builder_test_complete_line_head(t, state, line)
    record, _ := builder_find_line(&state^.builder, line)
    testing.expect_value(t, record^.color, initial)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, record^.color, changed)
    testing.expect_value(t, record^.brush_size, f32(0.12))
    view := bridge_scene.shape_get_view(state, record^.shape_entity)
    testing.expect_value(t, view.color, changed)
    testing.expect_value(t, view.brush_size, f32(0.12))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, !record^.visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, record^.shape_entity).visible, u8(0))
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, record^.visible)
    testing.expect_value(t, bridge_scene.shape_get_view(
        state, record^.shape_entity).visible, u8(1))
}

// Resolve paused endpoint edits against the newest accepted preview and retire by command.
@(test)
builder_line_endpoint_moves_preserve_fifo_effective_geometry :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    line_result := builder_enqueue_line(
        state, {0.25, 0.3, 0}, {0.75, 0.3, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_line_head(t, state, line_result.line)
    record, _ := builder_find_line(&state^.builder, line_result.line)
    original: buildermodel.Line_Geometry = {
        first = record^.first_position,
        second = record^.second_position,
    }

    first_move := builder_enqueue_line_endpoint_move(
        state, line_result.line, .First, {0.2, 0.42, 0})
    testing.expect_value(t, first_move.status, Builder_Status.Ok)
    testing.expect_value(t, record^.first_position, original.first)
    testing.expect_value(t, record^.preview_first, first_move.first_position)
    testing.expect_value(t, record^.preview_second, original.second)
    second_move := builder_enqueue_line_endpoint_move(
        state, line_result.line, .Second, {0.8, 0.62, 0})
    testing.expect_value(t, second_move.status, Builder_Status.Ok)
    testing.expect_value(t, second_move.first_position, first_move.first_position)
    testing.expect_value(t, record^.preview_command, second_move.command)

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, record^.first_position, first_move.first_position)
    testing.expect_value(t, record^.second_position, original.second)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, second_move.command)
    builder_test_expect_line_transform_position(
        t, state, record^.first_entity, first_move.first_position)

    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, record^.first_position, second_move.first_position)
    testing.expect_value(t, record^.second_position, second_move.second_position)
    testing.expect(t, !record^.preview_active)
    testing.expect_value(t, record^.preview_command, buildermodel.Command_Identity{})
}

// Whole-line moves and endpoint edits retain FIFO previews and commit together.
@(test)
builder_line_move_orders_with_endpoint_edit :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    line := builder_enqueue_line(
        state, {0.25, 0.3, 0}, {0.75, 0.3, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_line_head(t, state, line.line)
    record, _ := builder_find_line(&state^.builder, line.line)
    first := builder_enqueue_line_endpoint_move(
        state, line.line, .First, {0.2, 0.4, 0})
    moved := builder_enqueue_line_move(state, line.line, {0.5, 0.1, 0})
    testing.expect_value(t, first.status, Builder_Status.Ok)
    testing.expect_value(t, moved.status, Builder_Status.Ok)
    testing.expect_value(t, moved.first_position, geometry.Vector3{0.45, 0.5, 0})
    testing.expect_value(t, moved.second_position, geometry.Vector3{1, 0.4, 0})
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, moved.command)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, record^.first_position, moved.first_position)
    testing.expect_value(t, record^.second_position, moved.second_position)
    testing.expect(t, !record^.preview_active)
    builder_test_expect_line_transform_position(t, state, record^.first_entity,
        moved.first_position)
    builder_test_expect_line_transform_position(t, state, record^.second_entity,
        moved.second_position)
}

// Verify committed and previous positions agree to suppress stale interpolation.
builder_test_expect_line_transform_position :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    entity: u64, expected: geometry.Vector3) {
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(entity))
    testing.expect(t, found)
    testing.expect_value(t, transform.position, expected)
    testing.expect_value(t, transform.previous_position, expected)
}

// A rejected endpoint command cannot replace the last admitted effective geometry.
@(test)
builder_rejected_line_endpoint_move_preserves_preview :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    line_result := builder_enqueue_line(
        state, {0.25, 0.3, 0}, {0.75, 0.3, 0}, {12, 34, 56, 255}, 0.08)
    builder_test_complete_line_head(t, state, line_result.line)
    record, _ := builder_find_line(&state^.builder, line_result.line)
    accepted := builder_enqueue_line_endpoint_move(
        state, line_result.line, .Second, {0.8, 0.5, 0})
    testing.expect_value(t, accepted.status, Builder_Status.Ok)
    for state^.builder.job_count < buildermodel.BUILDER_JOB_CAPACITY {
        _, status := builder_enqueue_line_style(state, line_result.line, {
            color_set = true,
            color = {90, 80, 70, 255},
        })
        testing.expect_value(t, status, Builder_Status.Ok)
    }
    rejected := builder_enqueue_line_endpoint_move(
        state, line_result.line, .First, {0.2, 0.5, 0})
    testing.expect_value(t, rejected.status, Builder_Status.Queue_Full)
    testing.expect_value(t, record^.preview_command, accepted.command)
    testing.expect_value(t, record^.preview_first, accepted.first_position)
    testing.expect_value(t, record^.preview_second, accepted.second_position)
    rejected_move := builder_enqueue_line_move(
        state, line_result.line, {0.1, 0.1, 0})
    testing.expect_value(t, rejected_move.status, Builder_Status.Queue_Full)
    testing.expect_value(t, record^.preview_command, accepted.command)
    testing.expect_value(t, record^.preview_first, accepted.first_position)
    testing.expect_value(t, record^.preview_second, accepted.second_position)
}

// Retain the pending head and avoid point publication while operation slots are full.
@(test)
builder_retries_native_slot_pressure_without_leaking_point :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    particles.formation_reset_generation(&state^.particle_system, 4)
    RESERVATION_COUNT :: operations.ACTIVE_OPERATION_SLOT_COUNT
    reservations: [RESERVATION_COUNT]operations.Active_Operation_Reservation
    for index in 0..<operations.ACTIVE_OPERATION_SLOT_COUNT {
        host := bridge_scene.shape_create_point(
            state, bridge_shape_test_input({f32(index), 0, 0}))
        request: modifier.Modifier_Request = {
            kind = .Set_Point_Position,
            entity = host.entity,
            duration = 1,
            displacement = {0.01, 0, 0},
        }
        submission := active_operation_test_submission(
            u64(index + 100), request, active_operation_test_claim(host.entity))
        submission.consumer = .Native
        reservation, status := active_operation_submit_modifier(state, submission)
        testing.expect_value(t, status, operations.Active_Operation_Status.Ok)
        reservations[index] = reservation
    }
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    testing.expect_value(t, builder_begin(state), Builder_Status.Ok)
    point := builder_test_enqueue_point(t, state)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Retry)
    record, _ := builder_find_point(&state^.builder, point)
    testing.expect_value(t, record^.entity, u64(0))
    testing.expect_value(t, state^.builder.job_count, 1)
    for reservation in reservations {
        testing.expect_value(t, active_operation_cancel_on_display(
            state, reservation.execution), operations.Active_Operation_Status.Ok)
        _, status := active_operation_consume_native_outcome(
            state, reservation.outcome)
        testing.expect_value(t, status, operations.Active_Operation_Status.Ok)
    }
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
}

// Roll back rejected initial admission, stop later work, and reject active-only identities.
@(test)
builder_rejected_admission_rolls_back_and_stops_fifo :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    joint := shapemodel.shape_entity_pack(state^.world_pen.joint1)
    request: modifier.Modifier_Request = {
        kind = .Set_Point_Position,
        entity = joint,
        duration = 1,
        displacement = {0.01, 0, 0},
    }
    submission := active_operation_test_submission(
        600, request, active_operation_test_claim(joint))
    competing, admission_status := active_operation_submit_modifier(state, submission)
    testing.expect_value(t, admission_status, operations.Active_Operation_Status.Ok)
    point := builder_test_enqueue_point(t, state)
    _, queued_status := builder_enqueue_hide(state, point)
    testing.expect_value(t, queued_status, Builder_Status.Ok)
    base_count := state^.builder.base_entity_count
    testing.expect_value(t,
        builder_fixed_step(state, true), Builder_Status.Native_Failure)
    record, _ := builder_find_point(&state^.builder, point)
    testing.expect_value(t, record^.state, buildermodel.Point_State.Failed)
    testing.expect_value(t, record^.entity, u64(0))
    testing.expect_value(t, state^.shape_world.registry.entity_count, base_count)
    testing.expect(t, state^.builder.failed)
    testing.expect_value(t, state^.builder.job_count, 1)
    point_count := state^.builder.point_count
    result := builder_enqueue_point(
        state, {0.6, 0.6, 0}, {1, 2, 3, 255}, 0.04)
    testing.expect_value(t, result.status, Builder_Status.Failed)
    testing.expect_value(t, state^.builder.point_count, point_count)
    _, stale_status := builder_enqueue_hide(state, {
        generation = point.generation,
        id = point.id + 99,
    })
    testing.expect_value(t, stale_status, Builder_Status.Point_Not_Found)
    testing.expect_value(t, active_operation_cancel_on_display(
        state, competing.execution), operations.Active_Operation_Status.Ok)
}

// Stop on cancellation, preserve later accepted work, and retire generation-owned points.
@(test)
builder_failure_stop_and_restart_retire_points :: proc(t: ^testing.T) {
    previous_logger := context.logger
    context.logger = log.nil_logger()
    defer context.logger = previous_logger
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    point := builder_test_enqueue_point(t, state)
    _, queued_status := builder_enqueue_hide(state, point)
    testing.expect_value(t, queued_status, Builder_Status.Ok)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    reservation := state^.builder.active_reservation
    testing.expect_value(t, active_operation_cancel_on_display(
        state, reservation.execution), operations.Active_Operation_Status.Ok)
    testing.expect_value(t,
        builder_fixed_step(state, true), Builder_Status.Native_Failure)
    record, _ := builder_find_point(&state^.builder, point)
    testing.expect_value(t, record^.state, buildermodel.Point_State.Failed)
    pen := shapemodel.shape_entity_pack(state^.world_pen.shape)
    testing.expect_value(t, bridge_scene.shape_get_view(state, pen).visible, u8(0))
    testing.expect_value(t, state^.builder.job_count, 1)
    generation := state^.builder.generation
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.generation, generation + 1)
    _, stale_status := builder_enqueue_hide(state, point)
    testing.expect_value(t, stale_status, Builder_Status.Stale_Identity)
    testing.expect_value(t, state^.shape_world.registry.entity_count,
        state^.builder.base_entity_count)
}

// Cancel an active native recipe and remove its owned point during explicit restart.
@(test)
builder_restart_cancels_active_recipe_and_cleans_entities :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    _ = builder_test_enqueue_point(t, state)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    pen := shapemodel.shape_entity_pack(state^.world_pen.shape)
    testing.expect_value(t, bridge_scene.shape_get_view(state, pen).visible, u8(1))
    entity_count := state^.shape_world.registry.entity_count
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect_value(t, state^.shape_world.registry.entity_count,
        entity_count - 1)
    pen_view := bridge_scene.shape_get_view(state, pen)
    testing.expect_value(t, pen_view.visible, u8(0))
    testing.expect_value(t, pen_view.active_feature, u16(0))
    testing.expect(t, !state^.builder.active_operation)
    diagnostics := operations.active_operation_storage_diagnostics(
    &state^.active_operations)
    testing.expect_value(t, diagnostics.execution_live, 0)
    testing.expect_value(t, diagnostics.execution_reserved, 0)
    testing.expect_value(t, diagnostics.outcome_used, 0)
    testing.expect_value(t, diagnostics.payload_used, 0)
    testing.expect_value(t, diagnostics.claim_used, 0)
}

// Retire active and queued work on departure and keep reentry free of late geometry.
@(test)
builder_departure_and_reentry_leave_no_late_geometry :: proc(t: ^testing.T) {
    state := builder_test_state_create(t)
    defer builder_test_state_destroy(state)
    _ = builder_test_enqueue_point(t, state)
    _ = builder_test_enqueue_point(t, state)
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Ok)
    testing.expect_value(t, state^.builder.job_count, 2)
    for _ in 0..<300 {
        state^.fixed_step += 1
        advance_active_operations(state, 0.02)
        _ = builder_fixed_step(state, false)
        particles.update_particles(&state^.particle_system, 0.02)
        if !state^.builder.active_operation {
            break
        }
    }
    testing.expect(t, !state^.builder.active_operation)
    testing.expect_value(t, state^.builder.points[0].state,
        buildermodel.Point_State.Ready)
    testing.expect_value(t, state^.builder.job_count, 1)
    testing.expect_value(t, builder_restart(state), Builder_Status.Ok)
    testing.expect(t, builder_reset_after_animation_rewind(state))
    testing.expect_value(t, state^.builder.point_count, 0)
    testing.expect_value(t, state^.builder.job_count, 0)
    entity_count := state^.shape_world.registry.entity_count
    testing.expect_value(t, builder_fixed_step(state, true), Builder_Status.Idle)
    testing.expect_value(t, state^.shape_world.registry.entity_count, entity_count)
    reentry := builder_test_enqueue_point(t, state)
    testing.expect_value(t, reentry.generation, state^.builder.generation)
}
