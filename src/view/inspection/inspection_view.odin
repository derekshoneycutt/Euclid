package inspectionview

import julia "../../bridge/host"
import core "../../core"
import projection "../world/projection"
import worldmodel "../world/model"
import viewpresentation "../presentation"
import viewmodel "../ui/model"
import uianimation "../ui/animation"
import uilibrary "../ui/library"
import capturemodel "../capture/model"
import math "core:math"
import log "core:log"

INSPECTION_VIEW_TRANSITION_SECONDS :: f32(0.36)
INSPECTION_VIEW_MAX_FRAME_DELTA :: f32(0.05)

// Admit manual pose changes only for the committed, paused completed figure.
inspection_view_request :: proc(
    state: ^core.Euclid_General_State, top: bool) -> bool {
    if state == nil {
        return false
    }
    capture_locked := capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
    return viewmodel.inspection_view_control_request(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, capture_locked, top)
}

// Return whether a manual pose request would be admitted, without queueing it.
inspection_view_request_admissible :: proc(state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    capture_locked := capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
    status := viewmodel.inspection_view_control_status(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, capture_locked)
    return status.visible && status.enabled
}

// Begin the common pose transition, snapping when reduced motion is effective.
inspection_view_transition_to :: proc(
    state: ^core.Euclid_General_State, target: f32) {
    scale := &state^.iso_scale
    scale^.view_target_progress = target
    if viewpresentation.presentation_reduced_motion_enabled(state) {
        inspection_view_settled_pose(scale, target)
        return
    }
    if scale^.view_progress == target {
        scale^.view_transition_active = false
        scale^.view_transition_elapsed = 0
        return
    }
    scale^.view_transition_start = scale^.view_progress
    scale^.view_transition_elapsed = 0
    scale^.view_transition_active = true
}

// Advance view motion and execute retained owner intent only at the return endpoint.
inspection_view_update :: proc(
    state: ^core.Euclid_General_State, frame_delta: f32) {
    if state == nil {
        return
    }
    inspection_view_consume_control_request(state)
    inspection_view_request_owner_return(state)
    runtime := &state^.ui_runtime.inspection_view
    if runtime^.return_requested {
        runtime^.return_requested = false
        runtime^.return_active = true
        inspection_view_transition_to(state, 0)
    }
    if runtime^.return_active {
        julia.clear_animation_accumulated_time(state^.julia_runtime_service)
    }
    scale := &state^.iso_scale
    if !scale^.view_transition_active {
        if runtime^.return_active {
            inspection_view_finish_return(state)
        }
        return
    }
    if !inspection_view_advance_transition(state, frame_delta) {
        return
    }
    if runtime^.return_active && !scale^.view_transition_active &&
        scale^.view_progress == 0 {
        inspection_view_finish_return(state)
    }
}

// Consume one still-eligible manual request before advancing the view owner.
inspection_view_consume_control_request :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.inspection_view
    if !runtime^.control_request_pending {
        return
    }
    capture_locked := capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
    status := viewmodel.inspection_view_control_status(
        runtime, &state^.iso_scale, &state^.ui_runtime.playback, capture_locked)
    top := runtime^.control_request_top
    runtime^.control_request_pending = false
    runtime^.control_request_top = false
    if !status.visible || !status.enabled {
        return
    }
    target := f32(0)
    if top {
        target = 1
    }
    inspection_view_transition_to(state, target)
}

// Advance one active transition, retaining the current pose for invalid frame deltas.
inspection_view_advance_transition :: proc(
    state: ^core.Euclid_General_State, frame_delta: f32) -> bool {
    scale := &state^.iso_scale
    if viewpresentation.presentation_reduced_motion_enabled(state) {
        inspection_view_settled_pose(scale, scale^.view_target_progress)
    } else {
        if frame_delta <= 0 || math.is_nan(f64(frame_delta)) {
            return false
        }
        scale^.view_transition_elapsed = min(
            scale^.view_transition_elapsed +
                min(frame_delta, INSPECTION_VIEW_MAX_FRAME_DELTA),
            INSPECTION_VIEW_TRANSITION_SECONDS)
        progress := scale^.view_transition_elapsed /
            INSPECTION_VIEW_TRANSITION_SECONDS
        eased := progress * progress * (3 - 2*progress)
        current := scale^.view_transition_start +
            (scale^.view_target_progress-scale^.view_transition_start)*eased
        if scale^.view_transition_elapsed >= INSPECTION_VIEW_TRANSITION_SECONDS {
            current = scale^.view_target_progress
            scale^.view_transition_active = false
        }
        projection.set_projection_progress(scale, current)
    }
    return true
}

// Preserve reload and capture intent in their existing owner-held state.
inspection_view_request_owner_return :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.inspection_view
    scale := &state^.iso_scale
    if runtime^.return_requested || runtime^.return_active ||
        viewmodel.inspection_view_return_ready(runtime, scale) {
        return
    }
    if julia.animation_lifecycle_work_pending(state) ||
       capturemodel.gif_capture_request_will_arm(&state^.gif_capture_status) {
        viewmodel.inspection_view_request_return(runtime)
    }
}

// Release the automatic-return lock and consume its single typed continuation.
inspection_view_finish_return :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.inspection_view
    continuation := runtime^.continuation
    runtime^.continuation = {}
    runtime^.return_requested = false
    runtime^.return_active = false
    julia.clear_animation_accumulated_time(state^.julia_runtime_service)
    #partial switch continuation.kind {
    case .Play:
        uianimation.apply_animation_control_hit(state, {
            toggle_pause_requested = true,
        })
    case .Restart:
        uianimation.apply_animation_control_hit(state, {
            refresh_requested = true,
        })
    case .Select_Animation:
        inspection_view_execute_selection(state, continuation)
    case .None:
    }
}

// Resolve copied destination identities after the old scene has returned to isometric.
inspection_view_execute_selection :: proc(
    state: ^core.Euclid_General_State,
    continuation: viewmodel.Ui_Inspection_View_Continuation) {
    target := julia.find_animation_by_stable_id(
        state, continuation.animation_id)
    if target == nil {
        log.warn("inspection_view_selection_destination_stale")
        return
    }
    if continuation.placement_id != {} {
        if !uilibrary.tree_apply_inspection_selection(
            state, continuation.placement_id, continuation.animation_id,
            continuation.selection_attempt) {
            log.warn("inspection_view_selection_placement_stale")
        }
        return
    }
    if julia.request_animation_selection(state, target) != .Apply {
        log.warn("inspection_view_selection_rejected_at_return")
    }
}

// Snap one reduced-motion request and keep its current and target pose aligned.
inspection_view_settled_pose :: proc(scale: ^worldmodel.Iso_Scale, target: f32) {
    scale^.view_target_progress = target
    scale^.view_transition_start = target
    scale^.view_transition_elapsed = 0
    scale^.view_transition_active = false
    projection.set_projection_progress(scale, target)
}
