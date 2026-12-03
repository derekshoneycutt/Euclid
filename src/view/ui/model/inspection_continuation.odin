package viewmodel

import worldmodel "../../world/model"

// Resolve one completed-figure control state for drawing and activation.
inspection_view_control_status :: proc(
    state: ^Ui_Inspection_View_State, scale: ^worldmodel.Iso_Scale,
    playback: ^Ui_Playback_Control_State, capture_locked: bool) ->
    Ui_Inspection_View_Control_Status {
    if state == nil || scale == nil || playback == nil ||
        !playback^.construction_paused || !playback^.completed ||
        playback^.completion_requested || playback^.completion_initial {
        return {}
    }
    returning := state^.return_requested || state^.return_active
    target_top := scale^.view_target_progress >= 0.5
    if state^.control_request_pending {
        target_top = state^.control_request_top
    }
    return {
        visible = true,
        enabled = !returning && !capture_locked,
        returning = returning,
        capture_locked = capture_locked,
        target_top = target_top,
    }
}

// Retain the newest eligible manual pose request for the inspection owner.
inspection_view_control_request :: proc(
    state: ^Ui_Inspection_View_State, scale: ^worldmodel.Iso_Scale,
    playback: ^Ui_Playback_Control_State, capture_locked: bool, top: bool) -> bool {
    status := inspection_view_control_status(
        state, scale, playback, capture_locked)
    if !status.visible || !status.enabled {
        return false
    }
    state^.control_request_pending = true
    state^.control_request_top = top
    return true
}

// Require the common isometric return for motion, queued actions, or nonzero pose.
inspection_view_return_required :: proc(
    state: ^Ui_Inspection_View_State,
    scale: ^worldmodel.Iso_Scale) -> bool {
    if state == nil || scale == nil {
        return false
    }
    return state^.return_requested || state^.return_active ||
        state^.control_request_pending || state^.continuation.kind != .None ||
        scale^.view_transition_active || scale^.view_progress > 0 ||
        scale^.view_target_progress > 0
}

// Admit deferred owner work only after the pose and its continuation have settled.
inspection_view_return_ready :: proc(
    state: ^Ui_Inspection_View_State,
    scale: ^worldmodel.Iso_Scale) -> bool {
    if state == nil || scale == nil {
        return false
    }
    return !inspection_view_return_required(state, scale)
}

// Hold construction while the completed figure is returning or being inspected.
inspection_view_construction_blocked :: proc(
    state: ^Ui_Inspection_View_State,
    scale: ^worldmodel.Iso_Scale) -> bool {
    return !inspection_view_return_ready(state, scale)
}

// Admit an action immediately or retain one copied continuation for the return.
inspection_view_admit_action :: proc(
    state: ^Ui_Inspection_View_State,
    scale: ^worldmodel.Iso_Scale,
    playback: ^Ui_Playback_Control_State,
    continuation: Ui_Inspection_View_Continuation) -> Ui_Inspection_View_Admission {
    if state == nil || scale == nil || playback == nil ||
        continuation.kind == .None {
        return .Rejected
    }
    if !inspection_view_return_required(state, scale) {
        return .Apply
    }
    if state^.return_requested || state^.return_active {
        if continuation.kind == .Select_Animation {
            state^.continuation = continuation
            return .Deferred
        }
        return .Rejected
    }
    if !playback^.construction_paused || !playback^.completed ||
        playback^.completion_requested || playback^.completion_initial {
        return .Rejected
    }
    state^.continuation = continuation
    state^.return_requested = true
    return .Deferred
}

// Request an owner-intent return without introducing a second command queue.
inspection_view_request_return :: proc(state: ^Ui_Inspection_View_State) {
    if state == nil || state^.return_requested || state^.return_active {
        return
    }
    state^.return_requested = true
}
