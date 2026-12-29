package viewzoom

import core "../../core"
import projection "../world/projection"
import worldmodel "../world/model"
import viewpresentation "../presentation"
import capturemodel "../capture/model"
import viewmodel "../ui/model"
import uuid "core:encoding/uuid"
import geometry "../../core/geometry"
import math "core:math"
import input "../input"
import bridgemodel "../../bridge/model"
import uisemantics "../ui/semantics"

WORLD_PAN_PRESS_ID :: 2112
WORLD_PAN_THRESHOLD_PX :: f32(4)
WORLD_PAN_SPEED_PX_PER_SECOND :: f32(180)

// World_Zoom_Selection_Identity captures display-observed animation selection fields.
World_Zoom_Selection_Identity :: struct {
    animation_id: uuid.Identifier,
    node_kind: i32,
    placement_id: uuid.Identifier,
    null_selection: bool,
}

// world_zoom_cancel_transition preempts an active camera glide without retargeting pose.
world_zoom_cancel_transition :: proc(state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    scale := &state^.iso_scale
    scale^.zoom_transition_active = false
    scale^.zoom_transition_elapsed = 0
}

// world_zoom_pan_capture_locked rejects pan while capture or zoom is unavailable.
world_zoom_pan_capture_locked :: proc(state: ^core.Euclid_General_State) -> bool {
    return capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
}

// world_zoom_start_pan captures and anchors one board grab at the current cursor.
world_zoom_start_pan :: proc(
    state: ^core.Euclid_General_State,
    cursor: geometry.Vector2,
    requires_middle: bool,
    shake_enabled: bool) -> bool {
    if state == nil || !state^.ui_runtime.preferences.values.interface.enable_zoom ||
       state^.iso_scale.zoom <= 0 || world_zoom_pan_capture_locked(state) ||
        state^.ui_runtime.input.press_owner.active {
        return false
    }
    board_pt, ok := projection.cartesian_to_iso_board(
        cursor, state^.iso_scale, shake_enabled)
    if !ok {
        return false
    }
    runtime := &state^.ui_runtime.world_zoom
    runtime^.pan_gesture_active = true
    runtime^.pan_started = requires_middle
    runtime^.pan_requires_middle = requires_middle
    runtime^.pan_board_anchor = {board_pt.x, board_pt.y}
    runtime^.pan_cursor = cursor
    runtime^.pan_shake_enabled = shake_enabled
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .World_Pan,
        id = WORLD_PAN_PRESS_ID,
    }
    return true
}

// world_zoom_transition_to starts a clamped camera target or snaps for reduced motion.
world_zoom_transition_to :: proc(
    state: ^core.Euclid_General_State,
    target_zoom: f32,
    target_focus: geometry.Vector2) {
    if state == nil {
        return
    }
    scale := &state^.iso_scale
    target_clamped := math.clamp(target_zoom, f32(0), f32(1))
    focus_clamped: geometry.Vector2 = {
        math.clamp(target_focus.x, f32(0), f32(1)),
        math.clamp(target_focus.y, f32(0), f32(1)),
    }
    if viewpresentation.presentation_reduced_motion_enabled(state) {
        world_zoom_cancel_transition(state)
        projection.set_world_zoom_and_focus(scale, target_clamped, focus_clamped)
        return
    }
    start_zoom := scale^.zoom
    start_focus := projection.world_zoom_effective_focus(scale^)
    if start_zoom == target_clamped && start_focus.x == focus_clamped.x &&
        start_focus.y == focus_clamped.y {
        world_zoom_cancel_transition(state)
        projection.set_world_zoom_and_focus(scale, target_clamped, focus_clamped)
        return
    }
    scale^.zoom_transition_start_zoom = start_zoom
    scale^.zoom_transition_target_zoom = target_clamped
    scale^.zoom_transition_start_focus = start_focus
    scale^.zoom_transition_target_focus = focus_clamped
    scale^.zoom_transition_elapsed = 0
    scale^.zoom_transition_active = true
}

// world_zoom_return_ready reports exact full-board zoom readiness.
world_zoom_return_ready :: proc(scale: ^worldmodel.Iso_Scale) -> bool {
    if scale == nil || scale^.zoom != 0 ||
        scale^.zoom_transition_active {
        return false
    }
    focus := projection.world_zoom_effective_focus(scale^)
    return focus.x == 0.5 && focus.y == 0.5
}

// world_zoom_cancel_pan_and_keys clears live pan input before GIF return gating.
world_zoom_cancel_pan_and_keys :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.world_zoom
    runtime^.pan_gesture_active = false
    runtime^.pan_wasd_w = false
    runtime^.pan_wasd_a = false
    runtime^.pan_wasd_s = false
    runtime^.pan_wasd_d = false
    runtime^.pan_velocity = {}
}

// world_zoom_wasd_modifiers_block rejects Ctrl, Alt, and Super WASD chords.
world_zoom_wasd_modifiers_block :: proc(frame: input.Input_Frame) -> bool {
    for event in frame.events {
        if event.kind == .Press || event.kind == .Repeat {
            if .Control in event.modifiers ||
                .Alt in event.modifiers ||
                .Super in event.modifiers {
                return true
            }
        }
    }
    return false
}

// world_zoom_semantic_text_focus reports text or Terminal semantic focus.
world_zoom_semantic_text_focus :: proc(
    state: ^core.Euclid_General_State) -> bool {
    semantic := state^.ui_runtime.semantic_focus
    if semantic == nil {
        return false
    }
    focus := semantic^.logical_focus
    if focus == {} {
        return false
    }
    snapshot := uisemantics.semantic_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot, semantic^.logical_focus)
    if index < 0 || index >= snapshot^.node_count {
        return false
    }
    node := snapshot^.nodes[index]
    return node.role == .Input || node.role == .Terminal
}

// world_zoom_track_wasd updates the inline 4-bit held-key state from key edges.
world_zoom_track_wasd :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) {
    runtime := &state^.ui_runtime.world_zoom
    if input.input_key_pressed(frame, .W) {
        runtime^.pan_wasd_w = true
    }
    if input.input_key_released(frame, .W) {
        runtime^.pan_wasd_w = false
    }
    if input.input_key_pressed(frame, .A) {
        runtime^.pan_wasd_a = true
    }
    if input.input_key_released(frame, .A) {
        runtime^.pan_wasd_a = false
    }
    if input.input_key_pressed(frame, .S) {
        runtime^.pan_wasd_s = true
    }
    if input.input_key_released(frame, .S) {
        runtime^.pan_wasd_s = false
    }
    if input.input_key_pressed(frame, .D) {
        runtime^.pan_wasd_d = true
    }
    if input.input_key_released(frame, .D) {
        runtime^.pan_wasd_d = false
    }
}

// world_zoom_wasd_allowed rejects every text, modifier, focus, and capture gate.
world_zoom_wasd_allowed :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) -> bool {
    if !state^.ui_runtime.preferences.values.interface.enable_zoom ||
        state^.iso_scale.zoom <= 0 ||
        !frame.window_focused ||
        world_zoom_pan_capture_locked(state) ||
        world_zoom_wasd_modifiers_block(frame) ||
        state^.ui_runtime.input.interaction_frame.terminal_focused ||
        world_zoom_semantic_text_focus(state) ||
        state^.ui_runtime.library.search.input.preedit_active ||
        state^.ui_runtime.library.entry_name.input.preedit_active ||
        state^.ui_runtime.gif_path_input.preedit_active ||
        state^.ui_runtime.png_path_input.preedit_active ||
        state^.ui_runtime.library.collection_note.input.preedit_active {
        return false
    }
    return true
}

// world_zoom_apply_wheel zooms the live board around the routed cursor.
world_zoom_apply_wheel :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) -> bool {
    wheel_target := state^.ui_runtime.input.interaction_frame.wheel_target
    if frame.mouse_wheel_delta == 0 ||
        wheel_target.kind != .World ||
        !state^.ui_runtime.preferences.values.interface.enable_zoom ||
        world_zoom_pan_capture_locked(state) ||
        state^.ui_runtime.input.press_owner.active {
        return false
    }
    delta := math.clamp(frame.mouse_wheel_delta*f32(0.10), f32(-0.25), f32(0.25))
    target_zoom := math.clamp(state^.iso_scale.zoom+delta, f32(0), f32(1))
    world_zoom_cancel_transition(state)
    projection.zoom_world_at_screen_point(&state^.iso_scale, target_zoom,
        {frame.mouse_position.x, frame.mouse_position.y},
        state^.gif_capture_status.gif_capture_phase != .Recording)
    return true
}

// world_zoom_apply_wasd_pan translates normalized screen velocity onto board focus.
world_zoom_apply_wasd_pan :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    frame_dt: f32) {
    runtime := &state^.ui_runtime.world_zoom
    dx: f32 = f32(-1) if runtime^.pan_wasd_a else f32(0)
    dx += f32(1) if runtime^.pan_wasd_d else f32(0)
    dy: f32 = f32(1) if runtime^.pan_wasd_s else f32(0)
    dy += f32(-1) if runtime^.pan_wasd_w else f32(0)
    if dx == 0 && dy == 0 {
        runtime^.pan_velocity = {}
        return
    }
    length := math.sqrt(f64(dx*dx+dy*dy))
    screen_dx := dx/f32(length)*WORLD_PAN_SPEED_PX_PER_SECOND*
        min(max(frame_dt, f32(0)), f32(0.05))
    screen_dy := dy/f32(length)*WORLD_PAN_SPEED_PX_PER_SECOND*
        min(max(frame_dt, f32(0)), f32(0.05))
    board_delta, ok := projection.cartesian_delta_to_iso_board(
        {screen_dx, screen_dy}, state^.iso_scale)
    if !ok {
        return
    }
    focus := projection.world_zoom_effective_focus(state^.iso_scale)
    projection.set_world_zoom_and_focus(&state^.iso_scale, state^.iso_scale.zoom, {
        focus.x+board_delta.x,
        focus.y+board_delta.y,
    })
    runtime^.pan_velocity = {screen_dx, screen_dy}
}

// world_zoom_cancel_pan_owner releases captured world-pan state and press ownership.
world_zoom_cancel_pan_owner :: proc(state: ^core.Euclid_General_State) {
    world_zoom_cancel_pan_and_keys(state)
    state^.ui_runtime.input.press_owner = {}
}

// world_zoom_pan_release reports whether a captured left or middle grab released.
world_zoom_pan_release :: proc(frame: input.Input_Frame) -> bool {
    return frame.mouse_released != {} &&
        (frame.mouse_released == {.Left} || frame.mouse_released == {.Middle})
}

// world_zoom_pan_held reports whether the captured pan button remains held.
world_zoom_pan_held :: proc(
    runtime: ^viewmodel.Ui_World_Zoom_State,
    frame: input.Input_Frame) -> bool {
    if runtime^.pan_requires_middle {
        return .Middle in frame.mouse_down
    }
    return .Left in frame.mouse_down
}

// world_zoom_update_pan applies a captured grab with threshold and 1:1 tracking.
world_zoom_update_pan :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) {
    runtime := &state^.ui_runtime.world_zoom
    owner := state^.ui_runtime.input.press_owner
    if !runtime^.pan_gesture_active || owner.kind != .World_Pan ||
       owner.id != WORLD_PAN_PRESS_ID {
        return
    }
    if world_zoom_pan_release(frame) {
        world_zoom_cancel_pan_owner(state)
        return
    }
    if !world_zoom_pan_held(runtime, frame) {
        world_zoom_cancel_pan_owner(state)
        return
    }
    cursor: geometry.Vector2 = {
        frame.mouse_position.x,
        frame.mouse_position.y,
    }
    if !runtime^.pan_started &&
        math.sqrt(f64((cursor.x-runtime^.pan_cursor.x)*(cursor.x-runtime^.pan_cursor.x) +
            (cursor.y-runtime^.pan_cursor.y)*
            (cursor.y-runtime^.pan_cursor.y))) < f64(WORLD_PAN_THRESHOLD_PX) {
        return
    }
    runtime^.pan_started = true
    projection.pan_world_anchor_to_screen_point(&state^.iso_scale,
        runtime^.pan_board_anchor, cursor, runtime^.pan_shake_enabled)
}

// world_zoom_selection_identity resolves the current display-observed selection identity.
world_zoom_selection_identity :: proc(
    state: ^core.Euclid_General_State) -> World_Zoom_Selection_Identity {
    if state == nil || state^.julia_interface == nil ||
        state^.julia_interface^.selected_animation == nil {
        return {
            placement_id = state^.ui_runtime.playback.recording_placement_id,
            null_selection = true,
        }
    }
    selected := state^.julia_interface^.selected_animation
    return {
        animation_id = selected^.stable_id,
        node_kind = i32(selected^.node_kind),
        placement_id = state^.ui_runtime.playback.recording_placement_id,
        null_selection = false,
    }
}

// world_zoom_observe_enable applies one independent Enable zoom lifecycle reset.
world_zoom_observe_enable :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.world_zoom
    enabled := state^.ui_runtime.preferences.values.interface.enable_zoom
    if !enabled && (state^.iso_scale.zoom > 0 ||
        projection.world_zoom_effective_focus(state^.iso_scale) != {0.5, 0.5}) {
        already_returning := state^.iso_scale.zoom_transition_active &&
            state^.iso_scale.zoom_transition_target_zoom == 0 &&
            state^.iso_scale.zoom_transition_target_focus.x == 0.5 &&
            state^.iso_scale.zoom_transition_target_focus.y == 0.5
        if !already_returning {
            world_zoom_transition_to(state, 0, {0.5, 0.5})
        }
    }
    runtime^.was_enabled = enabled
}

// world_zoom_observe_selection applies animation identity transition policy.
world_zoom_observe_selection :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime.world_zoom
    identity := world_zoom_selection_identity(state)
    if !runtime^.selection_observed {
        world_zoom_record_selection(runtime, identity)
        runtime^.selection_observed = true
        return
    }
    changed := world_zoom_selection_changed(runtime, identity)
    same_selected := runtime^.observed_animation_id == identity.animation_id &&
        runtime^.observed_node_kind == identity.node_kind &&
        runtime^.observed_null_selection == identity.null_selection
    world_zoom_record_selection(runtime, identity)
    if !changed {
        return
    }
    world_zoom_apply_selection_change(state, identity, same_selected)
}

// world_zoom_record_selection stores one observed animation identity snapshot.
world_zoom_record_selection :: proc(
    runtime: ^viewmodel.Ui_World_Zoom_State,
    identity: World_Zoom_Selection_Identity) {
    runtime^.observed_animation_id = identity.animation_id
    runtime^.observed_node_kind = identity.node_kind
    runtime^.observed_placement_id = identity.placement_id
    runtime^.observed_null_selection = identity.null_selection
}

// world_zoom_selection_changed compares identity against the observed snapshot.
world_zoom_selection_changed :: proc(
    runtime: ^viewmodel.Ui_World_Zoom_State,
    identity: World_Zoom_Selection_Identity) -> bool {
    return runtime^.observed_animation_id != identity.animation_id ||
        runtime^.observed_node_kind != identity.node_kind ||
        runtime^.observed_placement_id != identity.placement_id ||
        runtime^.observed_null_selection != identity.null_selection
}

// world_zoom_apply_selection_change admits a non-Restart selection transition.
world_zoom_apply_selection_change :: proc(
    state: ^core.Euclid_General_State,
    identity: World_Zoom_Selection_Identity,
    same_selected: bool) {
    if state^.julia_interface != nil &&
        state^.julia_interface^.pending_animation_reset &&
        !identity.null_selection && same_selected {
        return
    }
    target_zoom := state^.iso_scale.zoom
    reset_zoom :=
        state^.ui_runtime.preferences.values.interface.reset_zoom_on_animation_change
    if reset_zoom {
        target_zoom = 0
    }
    world_zoom_transition_to(state, target_zoom, {0.5, 0.5})
}

// world_zoom_advance_transition advances one bounded smoothstep pose sample.
world_zoom_advance_transition :: proc(
    state: ^core.Euclid_General_State, frame_dt: f32) {
    scale := &state^.iso_scale
    if viewpresentation.presentation_reduced_motion_enabled(state) &&
        scale^.zoom_transition_active {
        world_zoom_transition_to(state, scale^.zoom_transition_target_zoom,
            scale^.zoom_transition_target_focus)
        return
    }
    if !scale^.zoom_transition_active || frame_dt <= 0 ||
        math.is_nan(f64(frame_dt)) {
        return
    }
    scale^.zoom_transition_elapsed = min(
        scale^.zoom_transition_elapsed +
            min(frame_dt, worldmodel.WORLD_ZOOM_MAX_FRAME_DELTA),
        worldmodel.WORLD_ZOOM_TRANSITION_SECONDS)
    progress := scale^.zoom_transition_elapsed / worldmodel.WORLD_ZOOM_TRANSITION_SECONDS
    eased := progress*progress*(3-2*progress)
    zoom := scale^.zoom_transition_start_zoom +
        (scale^.zoom_transition_target_zoom-scale^.zoom_transition_start_zoom)*eased
    focus: geometry.Vector2 = {
        scale^.zoom_transition_start_focus.x +
            (scale^.zoom_transition_target_focus.x-scale^.zoom_transition_start_focus.x)*
            eased,
        scale^.zoom_transition_start_focus.y +
            (scale^.zoom_transition_target_focus.y-scale^.zoom_transition_start_focus.y)*
            eased,
    }
    if scale^.zoom_transition_elapsed >= worldmodel.WORLD_ZOOM_TRANSITION_SECONDS {
        zoom = scale^.zoom_transition_target_zoom
        focus = scale^.zoom_transition_target_focus
        scale^.zoom_transition_active = false
    }
    projection.set_world_zoom_and_focus(scale, zoom, focus)
}

// world_zoom_update observes lifecycle policy and advances the smoothstep pose.
world_zoom_update :: proc(state: ^core.Euclid_General_State, frame_dt: f32) {
    if state == nil {
        return
    }
    if capturemodel.gif_capture_request_will_arm(&state^.gif_capture_status) &&
        !world_zoom_return_ready(&state^.iso_scale) {
        world_zoom_cancel_pan_and_keys(state)
        already_returning := state^.iso_scale.zoom_transition_active &&
            state^.iso_scale.zoom_transition_target_zoom == 0 &&
            state^.iso_scale.zoom_transition_target_focus.x == 0.5 &&
            state^.iso_scale.zoom_transition_target_focus.y == 0.5
        if !already_returning {
            world_zoom_transition_to(state, 0, {0.5, 0.5})
        }
    }
    world_zoom_observe_enable(state)
    world_zoom_observe_selection(state)
    world_zoom_advance_transition(state, frame_dt)
}

// world_zoom_update_frame admits Middle pan and non-Builder Left pan from world hover.
world_zoom_update_frame :: proc(
    state: ^core.Euclid_General_State, frame_dt: f32,
    frame: input.Input_Frame) {
    world_zoom_update(state, frame_dt)
    world_zoom_apply_wheel(state, frame)
    world_zoom_track_wasd(state, frame)
    if world_zoom_wasd_allowed(state, frame) {
        world_zoom_apply_wasd_pan(state, frame, frame_dt)
    } else {
        world_zoom_cancel_pan_and_keys(state)
    }
    target := state^.ui_runtime.input.interaction_frame.pointer_target
    if target.kind == .World &&
        frame.mouse_pressed != {} &&
        !state^.ui_runtime.input.press_owner.active &&
        state^.ui_runtime.preferences.values.interface.enable_zoom &&
        state^.iso_scale.zoom > 0 &&
        !world_zoom_pan_capture_locked(state) {
        shake_enabled := state^.gif_capture_status.gif_capture_phase != .Recording &&
            !viewpresentation.presentation_reduced_motion_enabled(state)
        if .Middle in frame.mouse_pressed {
            _ = world_zoom_start_pan(
                state, {frame.mouse_position.x, frame.mouse_position.y},
                true, shake_enabled)
        } else if .Left in frame.mouse_pressed &&
            state^.julia_interface != nil &&
            state^.julia_interface^.selected_animation != nil &&
            state^.julia_interface^.selected_animation^.node_kind !=
                bridgemodel.Animation_Node_Kind.Builder {
            _ = world_zoom_start_pan(
                state, {frame.mouse_position.x, frame.mouse_position.y},
                false, shake_enabled)
        }
    }
    world_zoom_update_pan(state, frame)
}
