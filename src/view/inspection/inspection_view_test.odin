#+test
package inspectionview

import core "../../core"
import bridgemodel "../../bridge/model"
import geometry "../../core/geometry"
import viewmodel "../ui/model"
import capturemodel "../capture/model"
import "core:testing"

// Manual view motion runs while simulation is paused and reverses from its current pose.
@(test)
inspection_view_motion_reverses_while_simulation_is_paused :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    state^.ui_runtime.playback.simulation_paused = true

    testing.expect(t, inspection_view_request(state, true))
    inspection_view_update(state, 0.05)
    middle := state^.iso_scale.view_progress
    testing.expect(t, middle > 0 && middle < 1)

    testing.expect(t, inspection_view_request(state, false))
    inspection_view_update(state, 0.05)
    testing.expect_value(t, state^.iso_scale.view_transition_start, middle)
    reversed := state^.iso_scale.view_progress
    testing.expect(t, reversed < middle && reversed > 0)

    testing.expect(t, inspection_view_request(state, true))
    inspection_view_update(state, 0.05)
    testing.expect_value(t, state^.iso_scale.view_transition_start, reversed)
    for _ in 0..<8 {
        inspection_view_update(state, 0.05)
    }
    testing.expect(t, !state^.iso_scale.view_transition_active)
    testing.expect_value(t, state^.iso_scale.view_progress, f32(1))
    testing.expect_value(t, state^.iso_scale.view_up, geometry.Vector3{0, 1, 0})
    testing.expect_value(t, state^.iso_scale.view_forward, geometry.Vector3{0, 0, 1})
    testing.expect(t, state^.ui_runtime.playback.simulation_paused)
}

// Incomplete figures are rejected, while an effective reduced-motion policy snaps.
@(test)
inspection_view_admission_and_reduced_motion :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    testing.expect(t, !inspection_view_request(state, true))
    state^.ui_runtime.playback.completed = true
    state^.ui_runtime.playback.construction_paused = false
    testing.expect(t, !inspection_view_request(state, true))
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completion_requested = true
    testing.expect(t, !inspection_view_request(state, true))

    state^.ui_runtime.playback.completion_requested = false
    state^.ui_runtime.preferences.values.interface.reduce_motion = true
    testing.expect(t, inspection_view_request(state, true))
    inspection_view_update(state, 0.05)
    testing.expect(t, !state^.iso_scale.view_transition_active)
    testing.expect_value(t, state^.iso_scale.view_progress, f32(1))
    testing.expect_value(t, state^.iso_scale.view_target_progress, f32(1))
}

// Shared eligibility rejects pending captures and exposes their disabled state.
@(test)
inspection_view_control_status_tracks_capture_and_return_locks :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    status := viewmodel.inspection_view_control_status(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, false)
    testing.expect(t, status.visible && status.enabled && !status.target_top)

    state^.png_capture_status.phase = capturemodel.Png_Capture_Phase.Pending
    testing.expect(t, !inspection_view_request(state, true))
    status = viewmodel.inspection_view_control_status(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, true)
    testing.expect(t, status.visible && !status.enabled && status.capture_locked)

    state^.png_capture_status.phase = .Idle
    state^.ui_runtime.inspection_view.return_active = true
    status = viewmodel.inspection_view_control_status(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, false)
    testing.expect(t, status.visible && !status.enabled && status.returning)
    testing.expect(t, !inspection_view_request(state, true))
}

// Keep transport paused until automatic return reaches its endpoint, then apply once.
@(test)
inspection_view_deferred_play_executes_after_return :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    ji: bridgemodel.Euclid_Julia_Interface
    state^.julia_interface = &ji
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    state^.iso_scale.view_progress = 1
    state^.iso_scale.view_target_progress = 1

    play_continuation: viewmodel.Ui_Inspection_View_Continuation = {
        kind = .Play,
    }
    admission := viewmodel.inspection_view_admit_action(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, play_continuation)
    testing.expect_value(t, admission, .Deferred)
    inspection_view_update(state, 0.05)
    testing.expect(t, state^.ui_runtime.playback.construction_paused)
    testing.expect(t, state^.ui_runtime.playback.completed)
    testing.expect(t, !ji.pending_animation_reset)

    for _ in 0..<8 {
        inspection_view_update(state, 0.05)
    }
    testing.expect_value(t, state^.iso_scale.view_progress, f32(0))
    testing.expect(t, !state^.ui_runtime.playback.construction_paused)
    testing.expect(t, !state^.ui_runtime.playback.completed)
    testing.expect(t, ji.pending_animation_reset)

    ji.pending_animation_reset = false
    inspection_view_update(state, 0.05)
    testing.expect(t, !ji.pending_animation_reset)
}

// Keep only the latest copied selection while the non-interruptible return is active.
@(test)
inspection_view_selection_continuation_replaces_latest_target :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    state^.iso_scale.view_progress = 1
    state^.iso_scale.view_target_progress = 1
    first: viewmodel.Ui_Inspection_View_Continuation = {
        kind = .Select_Animation,
    }
    first.animation_id[0] = 1
    first.placement_id[0] = 11
    second := first
    second.animation_id[0] = 2
    second.placement_id[0] = 12

    testing.expect_value(t, viewmodel.inspection_view_admit_action(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, first), .Deferred)
    inspection_view_update(state, 0.05)
    testing.expect(t, state^.ui_runtime.inspection_view.return_active)
    testing.expect_value(t, viewmodel.inspection_view_admit_action(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, second), .Deferred)
    testing.expect_value(t,
        state^.ui_runtime.inspection_view.continuation, second)
}

// Preserve GIF arming intent and return before the capture owner consumes it.
@(test)
inspection_view_gif_intent_requests_return_without_consumption :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    state^.iso_scale.view_progress = 1
    state^.iso_scale.view_target_progress = 1
    state^.gif_capture_status.save_gif_requested = true

    inspection_view_update(state, 0.05)
    testing.expect(t, state^.ui_runtime.inspection_view.return_active)
    testing.expect(t, state^.gif_capture_status.save_gif_requested)
    for _ in 0..<8 {
        inspection_view_update(state, 0.05)
    }
    testing.expect(t, !state^.ui_runtime.inspection_view.return_active)
    testing.expect_value(t, state^.iso_scale.view_progress, f32(0))
    testing.expect(t, state^.gif_capture_status.save_gif_requested)
}
