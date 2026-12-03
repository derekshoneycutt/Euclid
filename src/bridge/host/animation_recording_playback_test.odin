package julia_host

import recording "../../animation/recording"
import core "../../core"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import particles "../../particles"
import evidence_trace "../../evidence/trace"
import math "core:math"
import testing "core:testing"

// Keep the Julia-facing playback snapshot layout fixed across the native bridge.
@(test)
native_recording_playback_status_abi_layout_is_stable :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(recording.Playback_Status_Snapshot), 24)
    testing.expect_value(t, size_of(recording.Playback_Request_Identity), 32)
}

// Preserve each completed action and terminal cursor position in semantic evidence.
@(test)
native_recording_playback_records_ordered_action_evidence :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = {.Domain}
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    actions := animation_recording_playback_test_wait_actions()
    animation_recording_playback_test_activate(t, state, actions[:2], 74)
    for _ in 0..<3 {
        animation_recording_playback_fixed_step(state, 0.1, true)
    }

    events: [3]evidence_trace.Event
    count := evidence_trace.ring_drain(&state^.evidence_ring, events[:])
    testing.expect_value(t, count, 3)
    for index in 0..<2 {
        event := events[index]
        testing.expect_value(t, event.kind,
            evidence_trace.Kind.Recording_Playback_Action_Completed)
        testing.expect_value(t, event.correlation, 74)
        testing.expect_value(t, event.revision, u64(index + 1))
        testing.expect_value(t, event.payload.counts.first,
            u32(recording.Action_Kind.Wait))
        testing.expect_value(t, event.payload.counts.second, u32(index + 1))
    }
    testing.expect_value(t, events[2].kind,
        evidence_trace.Kind.Recording_Playback_Completed)
    testing.expect_value(t, events[2].revision, u64(2))
    testing.expect_value(t, events[2].payload.counts.first, u32(2))
    testing.expect_value(t, events[2].payload.counts.second, u32(2))
}

// Make a long immutable wait sequence for cursor and pause-boundary checks.
animation_recording_playback_test_wait_actions :: proc() ->
        [40]recording.Recording_Action {
    actions: [40]recording.Recording_Action
    for index in 0..<len(actions) {
        actions[index] = {
            format_version = recording.RECORDING_FORMAT_VERSION,
            kind = .Wait,
            sequence = u64(index + 1),
            duration = 0.01,
        }
    }
    return actions
}

// Load and activate validated actions through the same public playback lifecycle.
animation_recording_playback_test_activate :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    actions: []recording.Recording_Action,
    request_id: u64,
    clear_host_ids: []u64 = nil) {
    playback := &state^.animation_recording_playback
    testing.expect_value(t, recording.playback_request_load(
        playback, {request_id, 2, 3, 4}, "Native test", clear_host_ids),
        recording.Playback_Admission_Result.Accepted)
    testing.expect(t, recording.playback_mark_loading(playback, request_id))
    testing.expect(t, recording.playback_complete_load(
        playback, request_id, actions, true))
    testing.expect(t, recording.playback_activate(playback, request_id))
}

// Preserve a copied run while fixed-step waits progress beyond the live queue bound.
@(test)
native_recording_playback_advances_more_than_thirty_two_waits_and_pauses :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    old_host, old_status := shapes.world_create_point(&state^.shape_world,
        {0.1, 0.1, 0}, {
            color = {10, 20, 30, 255},
            brush_size = 1,
        })
    testing.expect_value(t, old_status, shapemodel.Shape_World_Status.Ok)
    old_host_id := shapemodel.shape_entity_pack(old_host.entity)
    old_style, old_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry,
        old_host.entity)
    testing.expect(t, old_found)
    old_style^.visible = true
    clear_hosts: [1]u64 = {old_host_id}
    actions := animation_recording_playback_test_wait_actions()
    animation_recording_playback_test_activate(
        t, state, actions[:], 71, clear_hosts[:])
    actions[0].duration = 9
    testing.expect_value(t,
        state^.animation_recording_playback.actions[0].duration, f32(0.01))
    animation_recording_playback_fixed_step(state, 0.1, false)
    testing.expect_value(t, state^.animation_recording_playback.cursor, 0)
    testing.expect(t, old_style^.visible)
    for _ in 0..<len(actions) {
        animation_recording_playback_fixed_step(state, 0.1, true)
    }
    testing.expect(t, !old_style^.visible)
    testing.expect_value(t, state^.animation_recording_playback.cursor, 40)
    testing.expect_value(t,
        state^.animation_recording_playback.status, recording.Playback_Status.Playing)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t,
        state^.animation_recording_playback.status, recording.Playback_Status.Completed)
}

// Commit a filled arc with its captured signed sweep through a native recipe.
@(test)
native_recording_playback_preserves_filled_circle_sweep :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    particles.formation_reset_generation(&state^.particle_system, 4)
    compass, compass_status := shapes.world_create_compass(&state^.shape_world, {
        joint1 = {0.5, 0.5, 0},
        joint2 = {0.7, 0.5, 0},
        limb_length = 0.2,
    })
    testing.expect_value(t, compass_status, shapemodel.Shape_World_Status.Ok)
    state^.world_compass = compass
    actions := animation_recording_playback_test_circle_actions()
    animation_recording_playback_test_activate(t, state, actions[:], 72)
    animation_recording_playback_test_advance_circle(state)
    animation_recording_playback_test_expect_circle_actions(t, state)
    animation_recording_playback_test_expect_filled_arc(t, state, actions[0])
}

// Run the native recipe until its first construction action has committed.
animation_recording_playback_test_advance_circle :: proc(
    state: ^core.Euclid_General_State) {
    animation_recording_playback_fixed_step(state, 0.1, true)
    playback := &state^.animation_recording_playback
    for _ in 0..<20 {
        state^.fixed_step += 1
        advance_active_operations(state, 0.1)
        animation_recording_playback_fixed_step(state, 0.1, true)
        if playback^.cursor == 1 && !playback^.action_active &&
           playback^.active_execution_generation == 0 {
            break
        }
    }
}

// Assert the recorded hide, show, and clear actions against the committed host.
animation_recording_playback_test_expect_circle_actions :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    playback := &state^.animation_recording_playback
    runtime_identity := playback^.runtime_identities[0]
    entity := shapemodel.shape_entity_unpack(runtime_identity)
    style, style_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, entity)
    testing.expect(t, style_found && style^.visible)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect(t, !style^.visible)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect(t, style^.visible)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect(t, !style^.visible)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
}

// Assert the native filled-arc recipe retained its exact signed angle data.
animation_recording_playback_test_expect_filled_arc :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    action: recording.Recording_Action) {
    runtime_identity := state^.animation_recording_playback.runtime_identities[0]
    entity := shapemodel.shape_entity_unpack(runtime_identity)
    testing.expect(t, runtime_identity != action.identity)
    arc, arc_found := shapemodel.shape_component_get(
        &state^.shape_world.arcs, &state^.shape_world.registry, entity)
    geometry, geometry_found := shapemodel.shape_component_get(
        &state^.shape_world.geometries, &state^.shape_world.registry, entity)
    testing.expect(t, arc_found && geometry_found)
    testing.expect_value(t, geometry.kind, shapemodel.Shape_Geometry_Kind.Filled_Arc)
    testing.expect(t, math.abs(arc.start_theta - f32(0.75)) < f32(1e-5))
    testing.expect(t, math.abs(arc.sweep_theta - f32(-1.5)) < f32(1e-5))
}

// Keep the signed, filled-arc recipe under test with its captured identity.
animation_recording_playback_test_circle_actions :: proc() ->
        [4]recording.Recording_Action {
    return [4]recording.Recording_Action{
        {
            format_version = recording.RECORDING_FORMAT_VERSION,
            kind = .Circle,
            sequence = 1,
            identity = 91,
            position = {0.5, 0.55, 0},
            radius = 0.2,
            start_theta = 0.75,
            sweep_theta = -1.5,
            duration = 0.5,
            brush = 0.03,
            color_packed = 0xffaa55ff,
            filled = true,
        },
        {
            format_version = recording.RECORDING_FORMAT_VERSION,
            kind = .Hide,
            sequence = 2,
            identity = 91,
        },
        {
            format_version = recording.RECORDING_FORMAT_VERSION,
            kind = .Show,
            sequence = 3,
            identity = 91,
        },
        {
            format_version = recording.RECORDING_FORMAT_VERSION,
            kind = .Clear,
            sequence = 4,
        },
    }
}

// Cancel an in-flight construction on the display owner and hide its partial host.
@(test)
native_recording_playback_cancels_an_active_operation :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    actions: [1]recording.Recording_Action = {{
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = 1,
        identity = 91,
        position = {0.25, 0.4, 0},
        duration = 1,
        brush = 2,
        color_packed = 0xffffffff,
    }}
    animation_recording_playback_test_activate(t, state, actions[:], 73)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect(t,
        state^.animation_recording_playback.active_execution_generation != 0)
    testing.expect(t, recording.playback_cancel(
        &state^.animation_recording_playback, 73))
    animation_recording_playback_fixed_step(state, 0.1, true)
    playback := &state^.animation_recording_playback
    testing.expect_value(t, playback^.status, recording.Playback_Status.Cancelled)
    entity := shapemodel.shape_entity_unpack(playback^.runtime_identities[0])
    style, style_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, entity)
    testing.expect(t, style_found)
    testing.expect(t, !style^.visible)
}
