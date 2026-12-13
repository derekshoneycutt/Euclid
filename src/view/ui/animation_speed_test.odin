#+test
package ui

import testing "core:testing"
import animationmodel "../../core/animation"
import bridgemodel "../../bridge/model"
import capturemodel "../capture/model"
import viewmodel "model"
import uianimation "animation"
import uisemantics "semantics"
import native "../native"
import geometry "../../core/geometry"
import theme "theme"

// Paused FF never changes speed; playing after completion restarts instead of resuming.
@(test)
animation_completed_transport_retains_speed_and_independent_pauses :: proc(
    t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer free(store, context.allocator)
    defer destroy_shell_test_state(state)
    playback := &state^.ui_runtime.playback
    playback^.rate = .Quadruple
    playback^.animation_policy_paused = true
    uianimation.apply_animation_control_hit(state, {
        toggle_pause_requested = true,
    })
    testing.expect(t, playback^.construction_paused)
    testing.expect(t, !playback^.simulation_paused)
    uianimation.apply_animation_control_hit(state, {
        cycle_speed_requested = true,
    })
    testing.expect(t, playback^.completion_requested)
    testing.expect_value(t, playback^.rate, animationmodel.Playback_Rate.Quadruple)
    playback^.completion_requested = false
    playback^.completed = true
    uianimation.apply_animation_control_hit(state, {
        toggle_pause_requested = true,
    })
    testing.expect(t, ji.pending_animation_reset)
    testing.expect(t, !playback^.completed && !playback^.construction_paused)
    testing.expect(t, playback^.animation_policy_paused)
    testing.expect_value(t, playback^.rate, animationmodel.Playback_Rate.Quadruple)
}

// Transport cycling retains pause and selected speed through reset and every capture exit.
@(test)
animation_speed_cycles_without_resuming_and_capture_restores_choice :: proc(
    t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer free(store, context.allocator)
    defer destroy_shell_test_state(state)
    state.ui_runtime.playback.simulation_paused = true
    expected_rates: [3]animationmodel.Playback_Rate = {.Double, .Quadruple, .Normal}
    for expected in expected_rates {
        uianimation.apply_animation_control_hit(state, {
            cycle_speed_requested = true,
        })
        testing.expect_value(t, state.ui_runtime.playback.rate, expected)
        testing.expect(t, state.ui_runtime.playback.simulation_paused)
    }
    state.ui_runtime.playback.rate = .Quadruple
    uianimation.apply_animation_control_hit(state, {
        refresh_requested = true,
    })
    testing.expect_value(t,
        state.ui_runtime.playback.rate, animationmodel.Playback_Rate.Quadruple)
    for phase in capturemodel.Gif_Capture_Phase {
        state.gif_capture_status.gif_capture_phase = phase
        effective := capturemodel.gif_capture_playback_rate(
            state.ui_runtime.playback.rate, phase)
        locked := capturemodel.gif_capture_locks_playback_rate(phase)
        testing.expect_value(t, effective,
            animationmodel.Playback_Rate.Normal if locked else .Quadruple)
        if locked {
            uianimation.apply_animation_control_hit(state, {
                cycle_speed_requested = true,
            })
            testing.expect_value(t, state.ui_runtime.playback.rate,
                animationmodel.Playback_Rate.Quadruple)
        }
    }
}

// The rate button keeps the fast-forward glyph and active-rate badge in one slot.
@(test)
animation_speed_glyphs_fit_one_transport_slot :: proc(t: ^testing.T) {
    slots := uianimation.animation_control_layout_slots({
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }, false)
    testing.expect_value(t, slots.speed.width, slots.pause.width)
    testing.expect_value(t, slots.panel.x + slots.panel.width,
        slots.speed.x + slots.speed.width + theme.ANIMATION_CONTROL_PADDING)
    for rate in animationmodel.Playback_Rate {
        animation_speed_test_draw_rate(t, rate)
    }
}

// Draw one rate state and verify its icon command and active badge geometry.
animation_speed_test_draw_rate :: proc(
    t: ^testing.T, rate: animationmodel.Playback_Rate) {
    vertices: [1024]native.Draw_Vertex
    indices: [2048]u32
    batches: [8]native.Draw_Batch
    commands: [16]native.Draw_Command
    encoder: native.Draw_Encoder
    atlas := animation_speed_test_atlas()

    bounds: geometry.Rectangle = {
        width = 30,
        height = 30,
    }
    if !native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {30, 30}, {30, 30}) {
        testing.expect(t, false)
        return
    }
    icon_rect: geometry.Rectangle = {
        x = 3,
        y = 3,
        width = 24,
        height = 24,
    }
    uianimation.draw_encoded_speed_glyph(
        &encoder, atlas, icon_rect, theme.UI_TEXT_COLOR, rate)
    testing.expect_value(
        t, encoder.batches[0].pipeline, native.Draw_Pipeline.Textured)
    testing.expect_value(
        t, encoder.commands[0].kind, native.Draw_Command_Kind.Batch)
    animation_speed_test_validate_rate_vertices(
        t, vertices[:encoder.vertex_count], bounds, rate)
}

// Provide a non-native atlas handle to inspect encoded speed glyph batches.
animation_speed_test_atlas :: proc() -> native.Ui_Icon_Atlas {
    return {
        texture = {
            handle = rawptr(uintptr(1)),
            width = u32(native.UI_ICON_ATLAS_WIDTH),
            height = u32(native.UI_ICON_ATLAS_HEIGHT),
        },
        ready = true,
    }
}

// Verify one speed glyph's geometry and whether its active-rate badge is present.
animation_speed_test_validate_rate_vertices :: proc(
    t: ^testing.T, vertices: []native.Draw_Vertex,
    bounds: geometry.Rectangle, rate: animationmodel.Playback_Rate) {
    badge_vertices := 0
    for vertex in vertices {
        testing.expect(t, geometry.rectangle_contains(bounds, vertex.position))
        if vertex.color == theme.UI_COMPONENT_BACKGROUND_COLOR {
            badge_vertices += 1
        }
    }
    testing.expect_value(t, badge_vertices > 0, rate != .Normal)
    testing.expect(t, len(vertices) > 0)
}

// Disabled speed has honest semantics and ignores a previously addressed activation.
@(test)
animation_speed_capture_disables_semantic_activation :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer free(store, context.allocator)
    defer destroy_shell_test_state(state)
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state.ui_runtime.semantic_focus = focus
    state.ui_runtime.playback.rate = .Double
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t,
        uisemantics.semantic_publish(focus), viewmodel.Ui_Semantic_Status.Ok)
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_SPEED_BUTTON_ID)
    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = id,
        kind = .Activate,
    }))
    state.gif_capture_status.save_gif_requested = true
    testing.expect(t, uisemantics.semantic_begin(focus))
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, prepared.speed_locked && !prepared.speed.action.activated)
    testing.expect_value(t,
        state.ui_runtime.playback.rate, animationmodel.Playback_Rate.Double)
    testing.expect_value(t,
        uisemantics.semantic_publish(focus), viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(focus)
    testing.expect(t,
        .Enabled not_in
            snapshot.nodes[uisemantics.semantic_node_index(snapshot, id)].states)
}

// Semantic activation dismisses the old rate tooltip just like pointer activation.
@(test)
animation_speed_keyboard_activation_dismisses_tooltip :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer free(store, context.allocator)
    defer destroy_shell_test_state(state)
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state.ui_runtime.semantic_focus = focus
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_SPEED_BUTTON_ID)
    testing.expect(t, uisemantics.semantic_append_command(focus,{
        target = id,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, state.ui_runtime.playback.rate,
        animationmodel.Playback_Rate.Double)
    testing.expect_value(t, state.ui_runtime.tooltip.dismissed_owner, id)
}
