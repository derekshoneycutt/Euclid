package julia_host

import recording "../../animation/recording"
import modifier "../../animation"
import core "../../core"
import shapes "../../shapes"
import shapemodel "../../shapes/model"
import particles "../../particles"
import operations "../../animation/operations"
import evidence_trace "../../evidence/trace"
import uuid "core:encoding/uuid"
import math "core:math"
import testing "core:testing"

// Retire persistent tools with hidden styles and off-board transform poses.
@(test)
animation_recording_playback_retires_persistent_tools :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    compass, compass_status := shapes.world_create_compass(&state^.shape_world, {
        joint1 = {0.5, 0.5, 1.4},
        joint2 = {0.7, 0.5, 1.4},
        limb_length = 0.2,
    })
    testing.expect_value(t, compass_status, shapemodel.Shape_World_Status.Ok)
    state^.world_compass = compass
    testing.expect(t, animation_retire_persistent_tools(state))
    pen_style, pen_style_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry,
        state^.world_pen.shape)
    testing.expect(t, pen_style_found && !pen_style.visible)
    pen_joint, pen_joint_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        state^.world_pen.joint1)
    testing.expect(t, pen_joint_found &&
        pen_joint.position.z == PERSISTENT_TOOL_OFF_BOARD_Z)
    compass_style, compass_style_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry,
        state^.world_compass.shape)
    testing.expect(t, compass_style_found && !compass_style.visible)
}

// Verify cycloid retirement preserves a valid literal rail.
@(test)
animation_recording_playback_preserves_cycloid_rail :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    handle, status := shapes.world_create_cycloid_tool(&state^.shape_world, {
        first = {0.04, 0.38, 0},
        second = {0.96, 0.38, 0},
        rolling_radius = 0.06,
        parameter_start = 0,
        parameter_finish = 4 * math.PI,
        parameter = 0,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    state^.world_cycloid_tool = handle
    testing.expect(t, animation_retire_persistent_tools(state))
    first, first_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry, handle.first)
    second, second_found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry, handle.second)
    testing.expect(t, first_found && second_found)
    if first_found && second_found {
        testing.expect(t, second.position.x > first.position.x)
        testing.expect(t, first.position.z == PERSISTENT_TOOL_OFF_BOARD_Z)
        testing.expect(t, second.position.z == PERSISTENT_TOOL_OFF_BOARD_Z)
    }
}

// Rebuild the figure after playback without reacquiring the fixed-step mutex.
@(test)
native_recording_playback_completes_after_timed_run :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    testing.expect_value(t, shapemodel.shape_world_freeze_baseline(
        &state^.shape_world), shapemodel.Shape_World_Status.Ok)
    old_host, _ := animation_recording_playback_test_visible_host(t, state)
    playback := &state^.animation_recording_playback
    recording_id, _ := uuid.read("33333333-3333-4333-8333-333333333333")
    selection_id, _ := uuid.read("44444444-4444-4444-8444-444444444444")
    playback^.request = {
        request_id = 1,
        recording_id = recording_id,
        recording_selection_id = selection_id,
    }
    playback^.status = .Completed
    playback^.actions[0] = recording.recording_action_clear(1)
    playback^.actions[1] = recording.recording_action_point(2, 91, {
        position = {0.5, 0.5, 0},
        brush = 0.1,
        color_packed = 0x123456ff,
    })
    playback^.action_count = 2
    playback^.host_identities[0] = old_host
    playback^.host_identity_count = 1
    state^.ui_runtime.playback.recording_placement_id = selection_id
    state^.ui_runtime.playback.completion_requested = true
    animation_recording_playback_fixed_step(state, 0.1, false)

    testing.expect(t, state^.ui_runtime.playback.completed)
    snapshot := recording.playback_status(playback)
    testing.expect_value(t, snapshot.status, recording.Playback_Status.Completed)
    testing.expect_value(t, snapshot.cursor, 2)
    testing.expect_value(t, playback^.host_identity_count, 1)
    testing.expect(t, playback^.host_identities[0] != old_host)
}

// Show the complete circle and line without leaving the partial circle or compass.
@(test)
native_recording_show_completed_reveals_figure_and_hides_compass :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    compass, status := shapes.world_create_compass(&state^.shape_world, {
        joint1 = {0.5, 0.5, 0},
        joint2 = {0.75, 0.5, 0},
        limb_length = 0.25,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    state^.world_compass = compass
    playback := animation_recording_playback_test_library_point(t, state)
    actions := animation_recording_playback_test_completed_figure()
    copy(playback^.actions[:], actions[:])
    playback^.action_count = len(actions)
    animation_recording_playback_test_step(state, 0.1)
    animation_recording_playback_test_step(state, 0.2)
    tool, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, compass.shape)
    testing.expect(t, found && tool^.visible)
    testing.expect_value(t, playback^.cursor, 1)
    testing.expect(t, playback^.action_active)

    state^.ui_runtime.playback.completion_requested = true
    animation_recording_playback_fixed_step(state, 0.1, false)

    testing.expect(t, state^.ui_runtime.playback.completed)
    testing.expect(t, !tool^.visible)
    animation_recording_playback_test_expect_completed_figure(t, state, playback)
}

// Keep the line after the circle so Show Completed must publish both actions.
animation_recording_playback_test_completed_figure :: proc() ->
        [2]recording.Recording_Action {
    return {
        recording.recording_action_circle(1, 91, {
            center = {0.5, 0.5, 0},
            radius = 0.25,
            sweep_theta = 2 * math.PI,
            duration = 1,
            brush = 2,
            color_packed = 0xffaa55ff,
            filled = true,
        }),
        recording.recording_action_line(2, 92, 93, 94, {
            first_position = {0.2, 0.35, 0},
            second_position = {0.8, 0.35, 0},
            duration = 1,
            brush = 2,
            color_packed = 0xaa55ffff,
        }),
    }
}

// Check visible host styles as well as the completed arc's signed extent.
animation_recording_playback_test_expect_completed_figure :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, playback: ^recording.Playback) {
    testing.expect_value(t, playback^.host_identity_count, 2)
    world := &state^.shape_world
    for host in playback^.host_identities[:playback^.host_identity_count] {
        entity := shapemodel.shape_entity_unpack(host)
        style, found := shapemodel.shape_component_get(
            &world^.render_styles, &world^.registry, entity)
        testing.expect(t, found && style^.visible)
    }
    circle := shapemodel.shape_entity_unpack(playback^.host_identities[0])
    arc, found := shapemodel.shape_component_get(&world^.arcs, &world^.registry, circle)
    testing.expect(t, found && arc^.sweep_theta == f32(2 * math.PI))
    testing.expect_value(t, int(world^.arcs.count - world^.arcs.animation_start), 1)
}

// On first visibility, the rendered line must grow from the start, not the far end.
@(test)
native_recording_line_first_visible_sample_does_not_flash :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    playback := animation_recording_playback_test_library_point(t, state)
    action := animation_recording_playback_test_completed_figure()[1]
    payload := action.payload.(recording.Recording_Line_Payload)
    playback^.actions[0] = action
    world := &state^.shape_world
    line, available := builder_next_line_handle(world)
    testing.expect(t, available)
    for _ in 0..<60 {
        shapes.shape_world_update_previous_values(world)
        animation_recording_playback_test_step(state, 1.0 / 60)
        style, found := shapemodel.shape_component_get(
            &world^.render_styles, &world^.registry, line.shape)
        if !found || !style^.visible {
            continue
        }
        rendered, renderable := shapes.shape_world_lerped_position(
            world, line.second, 0.5)
        tip, live := shapes.shape_world_lerped_position(world, line.second, 1)
        testing.expect(t, renderable && live)
        testing.expect(t, rendered.x >= payload.first_position.x && rendered.x <= tip.x)
        testing.expect(t, tip.x < payload.second_position.x)
        return
    }
    testing.expect(t, false, "recorded line never became visible during its draw phase")
}

// Skip from a paused live operation, then restart the retained take from its baseline.
@(test)
native_recording_playback_restarts_after_mid_action_completion :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    playback := animation_recording_playback_test_library_point(t, state)
    animation_recording_playback_fixed_step(state, 0.1, true)
    partial_host := playback^.host_identities[0]
    outcome: operations.Active_Operation_Outcome_Handle = {
        index = playback^.active_outcome_index,
        generation = playback^.active_outcome_generation,
    }
    testing.expect(t, outcome.generation != 0)
    animation_recording_playback_fixed_step(state, 0.1, false)
    testing.expect_value(t, playback^.active_outcome_generation, outcome.generation)
    state^.ui_runtime.playback.completion_requested = true
    animation_recording_playback_fixed_step(state, 0.1, false)
    testing.expect(t, state^.ui_runtime.playback.completed)
    testing.expect_value(t, playback^.active_execution_generation, u64(0))
    _, status := operations.active_operation_read_outcome(
        &state^.active_operations, outcome)
    testing.expect_value(t, status, operations.Active_Operation_Status.Invalid_Handle)
    completed_host := playback^.host_identities[0]
    testing.expect(t, completed_host != partial_host)
    animation_recording_playback_fixed_step(state, 2, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    testing.expect(t, recording.playback_request_recording_restart(
        playback, playback^.request.recording_selection_id))
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t, playback^.action_count, 1)
    testing.expect(t, playback^.active_execution_generation != 0)
    testing.expect(t, playback^.host_identities[0] != completed_host)
}

// Keep the last frame through the hold and rewind only when timed playback continues.
@(test)
native_recording_playback_loops_after_unpaused_hold :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    playback := animation_recording_playback_test_library_point(t, state)
    for _ in 0..<4 {
        animation_recording_playback_test_step(state, 0.5)
    }
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    host := playback^.host_identities[0]
    animation_recording_playback_fixed_step(state, 0.75, true)
    animation_recording_playback_fixed_step(state, 2, false)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    testing.expect(t, animation_recording_playback_host_exists(state, host))
    animation_recording_playback_fixed_step(state, 0.25, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Playing)
    testing.expect(t, !animation_recording_playback_host_exists(state, host))
    testing.expect(t, playback^.active_execution_generation != 0)
}

// Install a bounded Library take and freeze its pen-bearing world baseline.
animation_recording_playback_test_library_point :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) -> ^recording.Playback {
    pen, status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    particles.formation_reset_generation(&state^.particle_system, 4)
    testing.expect_value(t, shapemodel.shape_world_freeze_baseline(
        &state^.shape_world), shapemodel.Shape_World_Status.Ok)
    playback := &state^.animation_recording_playback
    recording_id, _ := uuid.read("33333333-3333-4333-8333-333333333333")
    selection_id, _ := uuid.read("44444444-4444-4444-8444-444444444444")
    playback^.request = {
        request_id = 1,
        session_generation = 2,
        runtime_generation = 3,
        animation_generation = 4,
        recording_id = recording_id,
        recording_selection_id = selection_id,
    }
    playback^.status = .Ready
    playback^.actions[0] = recording.recording_action_point(1, 91, {
        position = {0.25, 0.4, 0},
        duration = 1,
        brush = 2,
        color_packed = 0xffffffff,
    })
    playback^.action_count = 1
    state^.ui_runtime.playback.recording_placement_id = selection_id
    return playback
}

// Keep the in-flight action when tree navigation changes, but stop on owner retirement.
@(test)
native_recording_playback_ignores_tree_navigation :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    playback := animation_recording_playback_test_library_point(t, state)
    tree := &state^.ui_runtime.library.tree
    tree^.selected_item_id = playback^.request.recording_selection_id
    animation_recording_playback_fixed_step(state, 0.1, true)
    execution := playback^.active_execution_generation
    testing.expect(t, execution != 0)

    tree^.selected_item_id[0] = 1
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Playing)
    testing.expect_value(t, playback^.active_execution_generation, execution)

    state^.ui_runtime.playback.recording_placement_id = {}
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Cancelled)
}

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
        actions[index] = recording.recording_action_wait(u64(index + 1), 0.01)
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
    testing.expect_value(t, recording.playback_request_load(playback, {
        request_id = request_id,
        session_generation = 2,
        runtime_generation = 3,
        animation_generation = 4,
    }, "Native test", clear_host_ids), recording.Playback_Admission_Result.Accepted)
    testing.expect(t, recording.playback_mark_loading(playback, request_id))
    testing.expect(t, recording.playback_complete_load(
        playback, request_id, actions, true))
    testing.expect(t, recording.playback_activate(playback, request_id))
}

// Create an initially visible host for playback's initial-clear assertion.
animation_recording_playback_test_visible_host :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State) -> (u64, ^shapemodel.Shape_Render_Style) {
    host, status := shapes.world_create_point(&state^.shape_world,
        {0.1, 0.1, 0}, {
            color = {10, 20, 30, 255},
            brush_size = 1,
        })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    identity := shapemodel.shape_entity_pack(host.entity)
    style, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry,
        host.entity)
    testing.expect(t, found)
    style^.visible = true
    return identity, style
}

// Preserve a copied run while fixed-step waits progress beyond the live queue bound.
@(test)
native_recording_playback_advances_more_than_thirty_two_waits_and_pauses :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    old_host_id, old_style :=
        animation_recording_playback_test_visible_host(t, state)
    clear_hosts: [1]u64 = {old_host_id}
    actions := animation_recording_playback_test_wait_actions()
    animation_recording_playback_test_activate(
        t, state, actions[:], 71, clear_hosts[:])
    actions[0].payload = recording.Recording_Wait_Payload{
        duration = 9,
    }
    loaded_wait, loaded_wait_valid :=
        state^.animation_recording_playback.actions[0].payload.(
            recording.Recording_Wait_Payload)
    testing.expect(t, loaded_wait_valid)
    testing.expect_value(t,
        loaded_wait.duration, f32(0.01))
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

// Replay conics and both temporary highlight sequences through native admission.
@(test)
native_recording_playback_replays_conics_and_tool_highlights :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    active_operation_test_create_rolling_tools(t, state)
    active_operation_test_create_conic_tools(t, state)
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    actions := animation_recording_playback_test_phase_four_actions()
    animation_recording_playback_test_activate(t, state, actions[:], 82)

    for _ in 0..<20 {
        animation_recording_playback_test_step(state, 0.1)
    }

    playback := &state^.animation_recording_playback
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    testing.expect_value(t, playback^.host_identity_count, 2)
    testing.expect_value(t, playback^.local_identity_count, 2)
    animation_recording_playback_test_expect_conics(t, state, playback)

    pen_request, pen_request_valid :=
        animation_recording_playback_highlight_request(actions[2])
    compass_request, compass_request_valid :=
        animation_recording_playback_highlight_request(actions[3])
    testing.expect(t, pen_request_valid && compass_request_valid)
    testing.expect_value(t, pen_request.kind, modifier.Modifier_Kind.Pen_Highlight)
    testing.expect_value(t, pen_request.second_entity, u64(1))
    testing.expect_value(t, compass_request.kind,
        modifier.Modifier_Kind.Compass_Highlight_Sequence)
    testing.expect_value(t, compass_request.flag, true)
}

// Verify the replayed conics retained their saved dimensions and identities.
animation_recording_playback_test_expect_conics :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    playback: ^recording.Playback) {
    parabola_identity, parabola_found :=
        animation_recording_playback_resolve(playback, 191)
    parabola, parabola_exists := shapemodel.shape_component_get(
        &state^.shape_world.parabolas, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(parabola_identity))
    testing.expect(t, parabola_found && parabola_exists)
    testing.expect_value(t, parabola.focal_distance, f32(0.1))
    hyperbola_identity, hyperbola_found :=
        animation_recording_playback_resolve(playback, 192)
    hyperbola, hyperbola_exists := shapemodel.shape_component_get(
        &state^.shape_world.hyperbolas, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(hyperbola_identity))
    testing.expect(t, hyperbola_found && hyperbola_exists)
    testing.expect_value(t, hyperbola.branches, shapemodel.Hyperbola_Branches.Negative)
    testing.expect_value(t, hyperbola.semiminor, f32(0.08))
}

// Replay a pentagon with fresh identities, whole-vertex motion, and ordered visibility.
@(test)
native_recording_playback_replays_pentagon_and_vertex_group_transform :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    animation_recording_playback_test_setup_rolling_tools(t, state)
    particles.formation_reset_generation(&state^.particle_system, 4)
    vertex_ids: [5]u64 = {92, 93, 94, 95, 96}
    actions: [5]recording.Recording_Action = {
        recording.recording_action_polygon(1, 91, vertex_ids[:],
            recording.Recording_Polygon_Payload{
                vertices = {
                    {0, 0, 0}, {2, 0, 0}, {3, 1, 0}, {1.5, 2, 0}, {0, 1, 0},
                },
                duration = 0.5,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_transform(2, vertex_ids[:], {
            host_identity = 91,
            kind = .Translate,
            displacement = {0.25, 0.1, 0},
            duration = 0.2,
        }),
        recording.recording_action_visibility(.Hide, 3, 91),
        recording.recording_action_visibility(.Show, 4, 91),
        recording.recording_action_clear(5),
    }
    polygon_payload, _ :=
        actions[0].payload.(recording.Recording_Polygon_Payload)
    animation_recording_playback_test_activate(t, state, actions[:], 75)
    for _ in 0..<30 {
        animation_recording_playback_test_step(state, 0.1)
    }
    playback := &state^.animation_recording_playback
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    testing.expect_value(t, playback^.local_identity_count, 6)
    testing.expect(t, playback^.runtime_identities[0] != 91)
    animation_recording_playback_test_expect_polygon_vertices(
        t, state, playback, polygon_payload)
}

// Assert transformed vertex positions and the final hidden host state.
animation_recording_playback_test_expect_polygon_vertices :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    playback: ^recording.Playback,
    payload: recording.Recording_Polygon_Payload) {
    for index in 0..<5 {
        runtime := shapemodel.shape_entity_unpack(playback^.runtime_identities[index + 1])
        transform, found := shapemodel.shape_component_get(
            &state^.shape_world.transforms, &state^.shape_world.registry, runtime)
        testing.expect(t, found)
        expected := payload.vertices[index] + {0.25, 0.1, 0}
        testing.expect(t, math.abs(transform.position.x - expected.x) < 1e-5)
        testing.expect(t, math.abs(transform.position.y - expected.y) < 1e-5)
    }
    host := shapemodel.shape_entity_unpack(playback^.runtime_identities[0])
    style, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, host)
    testing.expect(t, found && !style^.visible)
}

// Cancel a live native region reveal and reclaim its generation-qualified particles.
@(test)
native_recording_playback_cancels_circle_region_reveal :: proc(t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    particles.formation_reset_generation(&state^.particle_system, 4)
    action := recording.recording_action_circle_region(1, 201, 202, 203,
        recording.Recording_Circle_Region_Payload{
            first_center = {0, 0, 0},
            second_center = {1.5, 0, 0},
            first_radius = 1,
            second_radius = 1,
            kind = .Lune,
            duration = 1,
            color_packed = 0xffabcdef,
        })
    actions: [1]recording.Recording_Action = {action}
    animation_recording_playback_test_activate(t, state, actions[:], 76)
    animation_recording_playback_fixed_step(state, 0.1, true)
    playback := &state^.animation_recording_playback
    testing.expect(t, playback^.current_action_started)
    testing.expect_value(t, state^.particle_system.formation.reveal_count, 1)
    host := shapemodel.shape_entity_unpack(playback^.runtime_identities[0])
    style, found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, host)
    testing.expect(t, found && !style^.visible)
    testing.expect(t, recording.playback_cancel(playback, 76))
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t, playback^.status, recording.Playback_Status.Cancelled)
    testing.expect_value(t, state^.particle_system.formation.reveal_count, 0)
    testing.expect(t, !style^.visible)
}

// Replay a directional region through reveal completion and ordered controls.
@(test)
native_recording_playback_replays_lune_reveal_and_visibility :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    particles.formation_reset_generation(&state^.particle_system, 4)
    actions: [4]recording.Recording_Action = {
        recording.recording_action_circle_region(1, 211, 212, 213,
            recording.Recording_Circle_Region_Payload{
                first_center = {0, 0, 0},
                second_center = {1.5, 0, 0},
                first_radius = 1,
                second_radius = 1,
                kind = .Lune,
                duration = 0.2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_visibility(.Hide, 2, 211),
        recording.recording_action_visibility(.Show, 3, 211),
        recording.recording_action_clear(4),
    }
    animation_recording_playback_test_activate(t, state, actions[:], 77)
    animation_recording_playback_fixed_step(state, 0.1, true)
    playback := &state^.animation_recording_playback
    runtime_host := playback^.runtime_identities[0]
    testing.expect(t, runtime_host != actions[0].identities[0])
    for _ in 0..<8 {
        animation_recording_playback_test_step(state, 0.1)
    }
    testing.expect_value(t, playback^.status, recording.Playback_Status.Completed)
    host := shapemodel.shape_entity_unpack(runtime_host)
    geometry, geometry_found := shapemodel.shape_component_get(
        &state^.shape_world.geometries, &state^.shape_world.registry, host)
    style, style_found := shapemodel.shape_component_get(
        &state^.shape_world.render_styles, &state^.shape_world.registry, host)
    testing.expect(t, geometry_found && style_found)
    testing.expect_value(t, geometry.kind, shapemodel.Shape_Geometry_Kind.Circle_Region)
    testing.expect_value(t, geometry.payload.circle_region.value.operation,
        shapemodel.Shape_Circle_Region_Operation.Difference)
    testing.expect(t, !style^.visible)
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
    testing.expect(t, runtime_identity != action.identities[0])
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
        recording.recording_action_circle(
            1, 91, recording.Recording_Circle_Payload{
                center = {0.5, 0.55, 0},
                radius = 0.2,
                start_theta = 0.75,
                sweep_theta = -1.5,
                duration = 0.5,
                brush = 0.03,
                color_packed = 0xffaa55ff,
                filled = true,
            }),
        recording.recording_action_visibility(.Hide, 2, 91),
        recording.recording_action_visibility(.Show, 3, 91),
        recording.recording_action_clear(4),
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
    actions: [1]recording.Recording_Action = {
        recording.recording_action_point(1, 91, recording.Recording_Point_Payload{
            position = {0.25, 0.4, 0},
            duration = 1,
            brush = 2,
            color_packed = 0xffffffff,
        }),
    }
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

// Replay analytic curves and ordered transforms against fresh native identities.
@(test)
native_recording_playback_replays_curves_and_activation_sampled_transforms :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    animation_recording_playback_test_setup_rolling_tools(t, state)
    actions := animation_recording_playback_test_curve_transform_actions()
    animation_recording_playback_test_activate(t, state, actions[:], 75)

    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.1)
    animation_recording_playback_test_expect_trochoid(t, state)

    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_half_turn(t, state)

    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_trochoid_x(t, state, 0.6)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_trochoid_x(t, state, 0.7)
    animation_recording_playback_fixed_step(state, 0.1, true)

    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_cycloid(t, state)

    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_rail_y(t, state, 102, 0.1)
    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_test_expect_rail_y(t, state, 102, 0.2)
    animation_recording_playback_fixed_step(state, 0.1, true)
    testing.expect_value(t,
        state^.animation_recording_playback.status, recording.Playback_Status.Completed)
}

// Keep exact Phase 4 conic frontiers, branch mode, and highlight style in the run.
animation_recording_playback_test_phase_four_actions :: proc() ->
        [4]recording.Recording_Action {
    return {
        recording.recording_action_parabola(1, 191,
            recording.Recording_Parabola_Payload{
                vertex = {0.4, 0.5, 0},
                focal_distance = 0.1,
                rotation = 0.3,
                parameter_start = 1,
                parameter_finish = -1,
                draw_parameter = -0.5,
                link_length = 0.2,
                duration = 0.2,
                brush = 2,
                color_packed = 0xff123456,
            }),
        recording.recording_action_hyperbola(2, 192,
            recording.Recording_Hyperbola_Payload{
                branches = .Negative,
                center = {0.5, 0.5, 0},
                semimajor = 0.12,
                semiminor = 0.08,
                rotation = 0.6,
                parameter_start = 1,
                parameter_finish = -1,
                draw_parameter = 0.5,
                rail_half_length = 0.3,
                duration = 0.2,
                brush = 2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_pen_highlight(
            3, recording.Recording_Pen_Highlight_Payload{
                start_position = {0.2, 0.3, 0},
                end_position = {0.8, 0.3, 0},
                tool_length = 0.35,
                tool_angle = 0.4,
                duration = 0.2,
                color_packed = 0xff00ff00,
            }),
        recording.recording_action_compass_highlight(
            4, recording.Recording_Compass_Highlight_Payload{
                center = {0.5, 0.5, 0},
                start_position = {0.8, 0.5, 0},
                angle = -f32(math.PI / 2),
                radius = 0.3,
                duration = 0.2,
                color_packed = 0xff00ff00,
                filled = true,
            }),
    }
}

// Assert the named eleven-halves preset's fresh identity and resolved fields.
animation_recording_playback_test_expect_trochoid :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    runtime_identity, found := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 91)
    testing.expect(t, found && runtime_identity != 91)
    trochoid, has_trochoid := shapemodel.shape_component_get(
        &state^.shape_world.trochoids, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(runtime_identity))
    testing.expect(t, has_trochoid)
    testing.expect_value(t, trochoid.mode, shapemodel.Shape_Trochoid_Mode.Internal)
    testing.expect(t,
        math.abs(trochoid.fixed_radius - f32(0.44)) < f32(1e-6) &&
        math.abs(trochoid.rolling_radius - f32(0.08)) < f32(1e-6))
    testing.expect_value(t, trochoid.parameter_start, f32(0))
    testing.expect_value(t, trochoid.parameter_finish, f32(12.566371))
    testing.expect_value(t, trochoid.draw_parameter, f32(12.566371))
}

// Assert that a two-pi host rotation remains visible at its midpoint.
animation_recording_playback_test_expect_half_turn :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    runtime_identity, _ := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 91)
    orientation, found := shapemodel.shape_component_get(
        &state^.shape_world.orientations, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(runtime_identity))
    testing.expect(t, found)
    testing.expect(t,
        math.abs(orientation.orientation.z) > f32(0.99) &&
        math.abs(orientation.orientation.w) < f32(0.01))
}

// Assert a sampled host translation at either midpoint or completion.
animation_recording_playback_test_expect_trochoid_x :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, expected: f32) {
    runtime_identity, _ := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 91)
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(runtime_identity))
    testing.expect(t, found)
    testing.expect(t, math.abs(transform.position.x - expected) < f32(1e-5))
}

// Assert the cycloid retains its reversed partial domain and final frontier.
animation_recording_playback_test_expect_cycloid :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    runtime_identity, found := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 101)
    testing.expect(t, found)
    cycloid, has_cycloid := shapemodel.shape_component_get(
        &state^.shape_world.cycloids, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(runtime_identity))
    testing.expect(t, has_cycloid)
    testing.expect_value(t, cycloid.parameter_start, f32(12.566371))
    testing.expect_value(t, cycloid.parameter_finish, f32(0))
    testing.expect_value(t, cycloid.draw_parameter, f32(6.2831855))
}

// Assert a mapped defining point moves by the expected sampled Y distance.
animation_recording_playback_test_expect_rail_y :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    local_identity: u64, expected: f32) {
    runtime_identity, found := animation_recording_playback_resolve(
        &state^.animation_recording_playback, local_identity)
    testing.expect(t, found)
    transform, has_transform := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(runtime_identity))
    testing.expect(t, has_transform)
    testing.expect(t, math.abs(transform.position.y - expected) < f32(1e-5))
}

// Keep directed reflection axes distinguishable at the half-turn sample.
@(test)
native_recording_playback_preserves_both_reflection_directions :: proc(
    t: ^testing.T) {
    state := active_operation_test_state()
    defer active_operation_test_destroy(state)
    pen, pen_status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
    actions := animation_recording_playback_test_reflection_actions()
    animation_recording_playback_test_activate(t, state, actions[:], 76)

    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.1)
    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    forward_runtime, forward_found := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 201)
    forward_transform, forward_has_transform := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(forward_runtime))
    testing.expect(t, forward_found && forward_has_transform)
    testing.expect(t, forward_transform.position.z > f32(0.99))

    animation_recording_playback_test_step(state, 0.5)
    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.1)
    animation_recording_playback_fixed_step(state, 0.1, true)
    animation_recording_playback_test_step(state, 0.5)
    reverse_runtime, reverse_found := animation_recording_playback_resolve(
        &state^.animation_recording_playback, 202)
    reverse_transform, reverse_has_transform := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry,
        shapemodel.shape_entity_unpack(reverse_runtime))
    testing.expect(t, reverse_found && reverse_has_transform)
    testing.expect(t, reverse_transform.position.z < f32(-0.99))
}

// Establish the native apparatus required by both recorded rolling recipes.
animation_recording_playback_test_setup_rolling_tools :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    active_operation_test_create_rolling_tools(t, state)
    pen, status := shapes.world_create_pen(&state^.shape_world, {
        joint1 = {0.25, 0.3, 1.4},
        joint2 = {0.25, 0.3, 1.75},
        length = 0.35,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    state^.world_pen = pen
}

// Advance one active native operation and let playback consume its outcome.
animation_recording_playback_test_step :: proc(
    state: ^core.Euclid_General_State, dt: f32) {
    state^.fixed_step += 1
    advance_active_operations(state, dt)
    animation_recording_playback_fixed_step(state, dt, true)
}

// Keep captured directed domains and consecutive host/rail transforms explicit.
animation_recording_playback_test_curve_transform_actions :: proc() ->
        [5]recording.Recording_Action {
    return [5]recording.Recording_Action{
        recording.recording_action_trochoid(1, 91,
            recording.Recording_Trochoid_Payload{
                center = {0.5, 0.5, 0},
                mode = .Internal,
                fixed_radius = 0.44,
                rolling_radius = 0.08,
                tracer_distance = 0.08,
                tracer_phase = 0,
                rotation = 0,
                parameter_start = 0,
                parameter_finish = 12.566371,
                draw_parameter = 12.566371,
                duration = 0.1,
                brush = 2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_transform(2, {91}, {
            host_identity = 91,
            kind = .Rotate,
            oriented = true,
            axis_a = {0.5, 0.5, 0},
            axis_b = {0.5, 0.5, 1},
            angle = 6.2831855,
            duration = 1,
        }),
        recording.recording_action_transform(3, {91}, {
            host_identity = 91,
            kind = .Translate,
            displacement = {0.2, 0, 0},
            duration = 1,
        }),
        recording.recording_action_cycloid(4, 101, 102, 103,
            recording.Recording_Cycloid_Payload{
                first_position = {0, 0, 0},
                second_position = {8, 0, 0},
                rolling_radius = 0.1,
                tracer_distance = 0.08,
                tracer_phase = 0.2,
                parameter_start = 12.566371,
                parameter_finish = 0,
                draw_parameter = 6.2831855,
                duration = 1,
                brush = 2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_transform(5, {102}, {
            host_identity = 101,
            kind = .Translate,
            displacement = {0, 0.2, 0},
            duration = 1,
        }),
    }
}

// Keep opposite directed axes in the native playback fixture.
animation_recording_playback_test_reflection_actions :: proc() ->
        [4]recording.Recording_Action {
    return [4]recording.Recording_Action{
        recording.recording_action_point(1, 201,
            recording.Recording_Point_Payload{
                position = {0, 1, 0},
                duration = 0.1,
                brush = 2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_transform(2, {201}, {
            host_identity = 201,
            kind = .Reflect,
            axis_a = {0, 0, 0},
            axis_b = {1, 0, 0},
            duration = 1,
        }),
        recording.recording_action_point(3, 202,
            recording.Recording_Point_Payload{
                position = {0, 1, 0},
                duration = 0.1,
                brush = 2,
                color_packed = 0xffabcdef,
            }),
        recording.recording_action_transform(4, {202}, {
            host_identity = 202,
            kind = .Reflect,
            axis_a = {1, 0, 0},
            axis_b = {0, 0, 0},
            duration = 1,
        }),
    }
}
