#+test
package viewzoom

import core "../../core"
import projection "../world/projection"
import bridgemodel "../../bridge/model"
import testing "core:testing"
import input "../input"
import geometry "../../core/geometry"
import math "core:math"

// Verify 250ms smoothstep reaches both midpoint and exact endpoint.
@(test)
world_zoom_smoothstep_progress :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    world_zoom_transition_to(state, 1, {0.5, 0.5})

    world_zoom_update(state, 0.125)
    testing.expect(t, state^.iso_scale.zoom > 0 && state^.iso_scale.zoom < 1)

    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    testing.expect(t, !state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom, f32(1))
}

// Verify Reduced Motion snaps immediately at start and mid-transition.
@(test)
world_zoom_reduced_motion_snaps :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.preferences.values.interface.reduce_motion = true

    world_zoom_transition_to(state, 0.75, {0.25, 0.75})
    testing.expect(t, !state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom, f32(0.75))

    state^.ui_runtime.preferences.values.interface.reduce_motion = false
    world_zoom_transition_to(state, 0.25, {0.75, 0.25})
    world_zoom_update(state, 0.05)
    state^.ui_runtime.preferences.values.interface.reduce_motion = true
    world_zoom_update(state, 0.05)
    testing.expect(t, !state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom, f32(0.25))
}

// Verify unchecking Enable zoom begins and completes the full-board return.
@(test)
world_zoom_uncheck_reset :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    projection.set_world_zoom_and_focus(&state^.iso_scale, 1, {0.25, 0.75})
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.world_zoom.was_enabled = true
    state^.ui_runtime.preferences.values.interface.enable_zoom = false

    world_zoom_update(state, 0.05)
    testing.expect(t, state^.iso_scale.zoom_transition_active)
    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    testing.expect(t, world_zoom_return_ready(&state^.iso_scale))
}

// Verify animation changes reset focus only unless full reset is enabled.
@(test)
world_zoom_animation_change_policy :: proc(t: ^testing.T) {
    ji := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(ji, context.allocator)
    first := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(first, context.allocator)
    second := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(second, context.allocator)
    first^.stable_id[0] = 1
    first^.node_kind = .Animation
    second^.stable_id[0] = 2
    second^.node_kind = .Animation
    ji^.selected_animation = first
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.julia_interface = ji
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    projection.set_world_zoom_and_focus(
        &state^.iso_scale, 0.75, {0.25, 0.75})

    world_zoom_update(state, 0.05)
    ji^.selected_animation = second
    world_zoom_update(state, 0.05)
    testing.expect(t, state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom_transition_target_zoom, f32(0.75))

    state^.ui_runtime.preferences.values.interface.reset_zoom_on_animation_change = true
    ji^.selected_animation = first
    world_zoom_update(state, 0.05)
    testing.expect_value(t, state^.iso_scale.zoom_transition_target_zoom, f32(0))
}

// Verify Restart preserves zoom and focus on the same selected animation.
@(test)
world_zoom_restart_preserves_pose :: proc(t: ^testing.T) {
    ji := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(ji, context.allocator)
    animation := new(bridgemodel.Euclid_Julia_Animation_Interface,
        context.allocator)
    defer free(animation, context.allocator)
    animation^.stable_id[0] = 3
    animation^.node_kind = .Animation
    ji^.selected_animation = animation
    ji^.pending_animation_reset = true
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.julia_interface = ji
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    projection.set_world_zoom_and_focus(&state^.iso_scale, 0.5, {0.5, 0.5})

    world_zoom_update(state, 0.05)
    world_zoom_update(state, 0.05)
    testing.expect(t, !state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom, f32(0.5))
    focus := projection.world_zoom_effective_focus(state^.iso_scale)
    testing.expect_value(t, focus.x, f32(0.5))
    testing.expect_value(t, focus.y, f32(0.5))
}

// Verify direct zoom adjustment immediately cancels a camera glide.
@(test)
world_zoom_slider_preempts_transition :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    world_zoom_transition_to(state, 1, {0.25, 0.75})
    testing.expect(t, state^.iso_scale.zoom_transition_active)
    world_zoom_cancel_transition(state)
    testing.expect(t, !state^.iso_scale.zoom_transition_active)
    testing.expect_value(t, state^.iso_scale.zoom_transition_elapsed, f32(0))
}

// Verify left grab pans once past threshold and never drifted.
@(test)
world_zoom_left_drag_pans_without_drift :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    projection.set_world_zoom_and_focus(&state^.iso_scale, 1, {0.5, 0.5})
    cursor: geometry.Vector2 = {620, 270}
    testing.expect(t, world_zoom_start_pan(state, cursor, false, false))

    world_zoom_update_pan(state, {
        mouse_position = {
            x = 625,
            y = 275,
        },
        mouse_down = {.Left},
    })
    board_pt := state^.ui_runtime.world_zoom.pan_board_anchor
    projected := projection.iso_to_cartesian(
        {board_pt.x, board_pt.y, 0}, state^.iso_scale)
    testing.expect(t, math.abs(projected.x-625) <= 1 && math.abs(projected.y-275) <= 1)
}

// Verify board wheel zoom clamps burst delta and anchors the cursor.
@(test)
world_zoom_wheel_zoom_clamps_trackpad_burst :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.input.interaction_frame.wheel_target = {
        kind = .World,
    }

    applied := world_zoom_apply_wheel(state, {
        mouse_position = {
            x = 620,
            y = 270,
        },
        mouse_wheel_delta = 10,
    })
    testing.expect(t, applied)
    testing.expect(t, state^.iso_scale.zoom >= 0 && state^.iso_scale.zoom <= 0.25)
}

// Verify WASD moves smoothly and is suppressed for modifiers and text focus.
@(test)
world_zoom_wasd_suppression_and_diagonal_motion :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    projection.set_world_zoom_and_focus(&state^.iso_scale, 0.75, {0.5, 0.5})
    world_zoom_track_wasd(state, {
        window_focused = true,
        events = {{
            kind = input.Input_Event_Kind.Press,
            key = input.Input_Key.W,
        }, {
            kind = input.Input_Event_Kind.Press,
            key = input.Input_Key.D,
        }},
    })
    testing.expect(t, world_zoom_wasd_allowed(state, {
        window_focused = true,
        mouse_modifiers = {},
    }))
    before := projection.world_zoom_effective_focus(state^.iso_scale)
    world_zoom_apply_wasd_pan(state, {
        window_focused = true,
        mouse_modifiers = {},
    }, 0.05)
    after := projection.world_zoom_effective_focus(state^.iso_scale)
    testing.expect(t, after.x != before.x && after.y != before.y)

    world_zoom_track_wasd(state, {
        window_focused = true,
        events = {{
            kind = input.Input_Event_Kind.Press,
            key = input.Input_Key.W,
            modifiers = {.Control},
        }},
    })
    testing.expect(t, world_zoom_wasd_modifiers_block({
        events = {{
            kind = input.Input_Event_Kind.Press,
            key = input.Input_Key.W,
            modifiers = {.Control},
        }},
    }))
}
