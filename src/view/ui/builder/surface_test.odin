package builderui

import buildermodel "../../../animation/builder"
import core "../../../core"
import corecolor "../../../core/color"
import contentdata "../../../core/content"
import geometry "../../../core/geometry"
import shapemodel "../../../shapes/model"
import input "../../input"
import native "../../native"
import projection "../../world/projection"
import viewmodel "../model"
import uiwidgets "../widgets"
import testing "core:testing"

// Create the minimum display state needed to exercise Builder board gestures.
builder_surface_test_state_create :: proc() -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    state^.ui_runtime.layout.ui_regions.world_rect = {
        x = 0,
        y = 0,
        width = 900,
        height = 500,
    }
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 900, 500)
    state^.builder.tool = .Point
    state^.builder.color = {10, 20, 30, 255}
    state^.builder.brush_size = 7
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    return state
}

// Release the test-owned state with the same allocator used by its fixture.
builder_surface_test_state_destroy :: proc(state: ^core.Euclid_General_State) {
    free(state, context.allocator)
}

// Construct a focused pointer sample for one Builder gesture phase.
builder_surface_test_frame :: proc(
    position: geometry.Vector2,
    pressed, down, released: input.Input_Mouse_Buttons) -> input.Input_Frame {
    return {
        window_focused = true,
        mouse_position = {
            x = position.x,
            y = position.y,
        },
        mouse_pressed = pressed,
        mouse_down = down,
        mouse_released = released,
    }
}

// Project one board coordinate through the configured display projection.
builder_surface_test_screen :: proc(
    state: ^core.Euclid_General_State,
    position: geometry.Vector3) -> geometry.Vector2 {
    return projection.iso_to_cartesian(position, state^.iso_scale)
}

// Add one completed visible point to the fixed Builder test fixture.
builder_surface_test_point :: proc(
    state: ^core.Euclid_General_State) -> buildermodel.Point_Identity {
    point: buildermodel.Point_Identity = {
        generation = 1,
        id = 1,
    }
    state^.builder.generation = 1
    state^.builder.point_count = 1
    state^.builder.points[0] = {
        identity = point,
        position = {0.25, 0.35, 0},
        state = .Ready,
        visible = true,
        brush_size = 5,
    }
    return point
}

// Add one completed visible line to the fixed Builder surface fixture.
builder_surface_test_line :: proc(
    state: ^core.Euclid_General_State,
    first, second: geometry.Vector3) -> buildermodel.Line_Identity {
    line: buildermodel.Line_Identity = {
        generation = 1,
        id = 1,
    }
    state^.builder.generation = 1
    state^.builder.line_count = 1
    state^.builder.lines[0] = {
        identity = line,
        creation_order = 1,
        first_position = first,
        second_position = second,
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    return line
}

// Add one completed visible circle to the fixed Builder surface fixture.
builder_surface_test_circle :: proc(
    state: ^core.Euclid_General_State) -> buildermodel.Circle_Identity {
    circle: buildermodel.Circle_Identity = {
        generation = 1,
        id = 1,
    }
    state^.builder.generation = 1
    state^.builder.circle_count = 1
    state^.builder.circles[0] = {
        identity = circle,
        creation_order = 1,
        circle_geometry = {
            center = {0.5, 0.5, 0},
            radius = 0.2,
        },
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    return circle
}

// Select a point with a gesture that moves but must not initiate dragging.
builder_surface_test_select_first :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    point: buildermodel.Point_Identity, press, moved: geometry.Vector2) {
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect_value(t, state^.builder.selected_point, point)
    testing.expect(t, !state^.builder.drag_active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
}

// Selection consumes the first gesture; a later drag preserves the grab offset.
@(test)
builder_drag_requires_selection_and_tracks_offset :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    point := builder_surface_test_point(state)
    origin := state^.builder.points[0].position
    screen := builder_surface_test_screen(state, origin)
    press := screen + {3, 0}
    moved := press + {60, 20}
    state^.builder.tool = .None
    builder_surface_test_select_first(t, state, point, press, moved)
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.drag_active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press + {2, 0}, {}, {.Left}, {}), &result)
    testing.expect(t, !state^.builder.points[0].preview_active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.points[0].preview_active)
    preview := state^.builder.points[0].preview_position
    expected_screen := screen + (moved - press)
    actual_screen := builder_surface_test_screen(state, preview)
    delta := actual_screen - expected_screen
    testing.expect(t, delta.x * delta.x + delta.y * delta.y < 0.001)
    testing.expect_value(t, state^.builder.points[0].position, origin)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Move_Point)
    testing.expect_value(t, result.command.position, preview)
    testing.expect(t, !state^.builder.drag_active)
}

// MCP board samples project through the Builder pose and map exact pointer phases.
@(test)
builder_mcp_board_pointer_projection :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    base := builder_surface_test_frame({10, 10}, {}, {}, {})
    sample: Builder_Mcp_Pointer_Sample = {
        active = true,
        action = .Press,
        board_position = {0.25, 0.35},
    }
    pointer_frame, valid := builder_mcp_pointer_frame(state, base, sample)
    testing.expect(t, valid)
    testing.expect(t, pointer_frame.window_focused)
    testing.expect(t, uiwidgets.input_frame_left_pressed(pointer_frame))
    testing.expect(t, uiwidgets.input_frame_left_down(pointer_frame))
    projected, round_trip_valid := projection.cartesian_to_iso_board(
        {pointer_frame.mouse_position.x, pointer_frame.mouse_position.y},
        state.iso_scale)
    testing.expect(t, round_trip_valid)
    testing.expect(t, projected.x - 0.25 < 0.001)
    testing.expect(t, projected.y - 0.35 < 0.001)

    sample.action = .Release
    pointer_frame, valid = builder_mcp_pointer_frame(state, base, sample)
    testing.expect(t, valid)
    testing.expect(t, uiwidgets.input_frame_left_released(pointer_frame))
    testing.expect(t, !uiwidgets.input_frame_left_down(pointer_frame))

    cancel_result: Builder_Surface_Preparation
    sample.action = .Cancel
    state.builder.gesture_active = true
    builder_prepare_mcp_or_board_gesture(
        state, base, &sample, &cancel_result)
    testing.expect(t, cancel_result.mcp_pointer_consumed)
    testing.expect(t, !state.builder.gesture_active)
}

// Cancellation restores a previous pending preview and never submits a move.
@(test)
builder_drag_cancellation_restores_pending_preview :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    point := builder_surface_test_point(state)
    builder_select_point(&state^.builder, point)
    record := &state^.builder.points[0]
    record^.preview_active = true
    record^.preview_position = {0.4, 0.4, 0}
    record^.preview_command = {
        generation = 1,
        id = 4,
    }
    original := record^.preview_position
    press := builder_surface_test_screen(state, original)
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press + {40, 10}, {}, {.Left}, {}), &result)
    testing.expect(t, record^.preview_position != original)
    escape := builder_surface_test_frame(press, {}, {.Left}, {})
    events := [?]input.Input_Event{{
        kind = .Press,
        key = .Escape,
    }}
    escape.events = events[:]
    builder_prepare_board_gesture(state, escape, &result)
    testing.expect(t, !state^.builder.drag_active)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_position, original)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}

// Queue backpressure restores the prior admitted position rather than the rejected drag.
@(test)
builder_rejected_move_restores_prior_preview :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    point := builder_surface_test_point(state)
    record := &state^.builder.points[0]
    record^.preview_active = true
    record^.preview_command = {
        generation = 1,
        id = 4,
    }
    state^.builder.drag_original = {0.4, 0.4, 0}
    request: Builder_Command_Request = {
        kind = .Move_Point,
        point = point,
        position = {0.6, 0.6, 0},
    }
    builder_move_command_result(&state^.builder, request, {}, false)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_position, state^.builder.drag_original)
    record^.preview_command = {}
    builder_move_command_result(&state^.builder, request, {}, false)
    testing.expect(t, !record^.preview_active)
}

// Lost capture, focus, layout, and outside release discard uncommitted previews.
@(test)
builder_drag_cancels_on_interaction_loss :: proc(t: ^testing.T) {
    for mode in 0..<4 {
        state := builder_surface_test_state_create()
        point := builder_surface_test_point(state)
        builder_select_point(&state^.builder, point)
        press := builder_surface_test_screen(state, state^.builder.points[0].position)
        result: Builder_Surface_Preparation
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(press + {30, 0}, {}, {.Left}, {}), &result)
        testing.expect(t, state^.builder.points[0].preview_active)
        switch mode {
        case 0:
            frame := builder_surface_test_frame(press, {}, {.Left}, {})
            frame.window_focused = false
            builder_prepare_board_gesture(state, frame, &result)
        case 1:
            state^.ui_runtime.input.press_owner = {}
            builder_prepare_board_gesture(
                state, builder_surface_test_frame(press, {}, {.Left}, {}), &result)
        case 2:
            builder_release_surface_capture(state)
        case 3:
            builder_prepare_board_gesture(state,
                builder_surface_test_frame({-10, -10}, {}, {}, {.Left}), &result)
        }
        testing.expect(t, !state^.builder.drag_active)
        testing.expect(t, !state^.builder.points[0].preview_active)
        testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
        builder_surface_test_state_destroy(state)
    }
}

// Keep the initial empty workspace limited to its fixed Point control.
@(test)
builder_empty_workspace_hides_contextual_options :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .None
    testing.expect(t, !builder_contextual_options_visible(&state^.builder))
}

// Show style controls for an armed tool, placement, or selected point.
@(test)
builder_contextual_options_follow_builder_state :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    testing.expect(t, builder_contextual_options_visible(&state^.builder))

    state^.builder.tool = .None
    state^.builder.placement_phase = .Hover
    testing.expect(t, builder_contextual_options_visible(&state^.builder))

    state^.builder.placement_phase = .Idle
    state^.builder.selected_point = {
        generation = 1,
        id = 1,
    }
    state^.builder.selection = {
        kind = .Point,
        point = state^.builder.selected_point,
    }
    testing.expect(t, builder_contextual_options_visible(&state^.builder))
}

// Mark only the color currently used by the point or selected-point draft.
@(test)
builder_palette_selection_matches_active_color :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.color = builder_palette_color(0)
    testing.expect(t, builder_palette_is_selected(&state^.builder, 0))
    testing.expect(t, !builder_palette_is_selected(&state^.builder, 1))

    state^.builder.selected_point = {
        generation = 1,
        id = 1,
    }
    state^.builder.selection = {
        kind = .Point,
        point = state^.builder.selected_point,
    }
    state^.builder.style_draft_color = builder_palette_color(2)
    testing.expect(t, builder_palette_is_selected(&state^.builder, 2))
    testing.expect(t, !builder_palette_is_selected(&state^.builder, 0))
}

// Keep the neutral and Point toolbar controls square and left-aligned.
@(test)
builder_toolbar_controls_are_square_and_left_aligned :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    layout := builder_surface_layout(state, {
        x = 0,
        y = 0,
        width = 400,
        height = 180,
    }, {
        x = 0,
        y = 0,
        width = 400,
        height = 180,
    })
    testing.expect_value(t, layout.select_tool.width, layout.select_tool.height)
    testing.expect_value(t, layout.tool.width, layout.tool.height)
    testing.expect_value(t, layout.line_tool.width, layout.line_tool.height)
    testing.expect(t, layout.select_tool.x < layout.tool.x)
    testing.expect(t, layout.tool.x < layout.line_tool.x)
    testing.expect(t, layout.select_tool.x < layout.options_section.x +
        layout.options_section.width * 0.5)
}

// Clear selection and disarm Point while retaining the next-point style.
@(test)
builder_select_button_returns_to_neutral_mode :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.selected_point = {
        generation = 1,
        id = 2,
    }
    state^.builder.selection = {
        kind = .Point,
        point = state^.builder.selected_point,
    }
    state^.builder.style_draft_point = state^.builder.selected_point
    state^.builder.placement_phase = .Hover
    state^.builder.placement_status = .Point_Queued
    color_before := state^.builder.color
    brush_before := state^.builder.brush_size
    builder_clear_selection(&state^.builder)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
    testing.expect_value(t, state^.builder.selected_point, buildermodel.Point_Identity{})
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Idle)
    testing.expect_value(t, state^.builder.placement_status,
        buildermodel.Placement_Status.Ready)
    testing.expect_value(t, state^.builder.color, color_before)
    testing.expect_value(t, state^.builder.brush_size, brush_before)

    state^.builder.placement_phase = .Waiting
    state^.builder.placement_status = .Point_Queued
    builder_clear_selection(&state^.builder)
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Waiting)
    testing.expect_value(t, state^.builder.placement_status,
        buildermodel.Placement_Status.Point_Queued)
}

// Admit dirty inspector edits before the Select button clears its point.
@(test)
builder_select_button_waits_for_dirty_style_admission :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.generation = 1
    point: buildermodel.Point_Identity = {
        generation = 1,
        id = 3,
    }
    state^.builder.selected_point = point
    state^.builder.selection = {
        kind = .Point,
        point = point,
    }
    state^.builder.style_draft_point = point
    state^.builder.style_draft_color_dirty = true
    state^.builder.style_draft_color = builder_palette_color(1)
    result: Builder_Surface_Preparation
    builder_apply_select_button_activation(state, &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Edit_Style)
    testing.expect_value(t, state^.builder.selected_point, point)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Clear_Selection)

    builder_style_command_result(&state^.builder, result.command, true)
    builder_prepare_pending_action(state, &result.command)
    testing.expect_value(t, state^.builder.selected_point,
        buildermodel.Point_Identity{})
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.None)
}

// A captured gesture emits the release coordinate with its press-time style.
@(test)
builder_gesture_uses_release_position_and_captured_style :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    start := builder_surface_test_screen(state, {0.1, 0.2, 0})
    pressed := builder_surface_test_frame(start, {.Left}, {.Left}, {})
    builder_prepare_board_gesture(state, pressed, nil)
    testing.expect(t, state^.builder.gesture_active)

    state^.builder.color = {90, 80, 70, 255}
    state^.builder.brush_size = 12
    moved := builder_surface_test_screen(state, {0.25, 0.35, 0})
    moving := builder_surface_test_frame(moved, {}, {.Left}, {})
    builder_prepare_board_gesture(state, moving, nil)
    expected_preview, preview_valid := projection.cartesian_to_iso_board(
        moved, state^.iso_scale, false)
    testing.expect(t, preview_valid)
    testing.expect_value(t, state^.builder.placement_position, expected_preview)
    released := builder_surface_test_screen(state, {0.3, 0.4, 0})
    frame := builder_surface_test_frame(released, {}, {}, {.Left})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state, frame, &result)
    expected, valid := projection.cartesian_to_iso_board(
        released, state^.iso_scale, false)
    testing.expect(t, valid)
    testing.expect(t, result.placement.active)
    testing.expect_value(t, result.placement.position, expected)
    testing.expect_value(t,
        result.placement.color, corecolor.Color_RGBA8{10, 20, 30, 255})
    testing.expect_value(t, result.placement.brush_size, f32(7))
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}

// Keep the line preview, valid release, and press-time style on one geometry.
@(test)
builder_line_gesture_preview_matches_release :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Line
    anchor_target: geometry.Vector3 = {0.1, 0.2, 0}
    press := builder_surface_test_screen(state, anchor_target)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), nil)
    testing.expect(t, state^.builder.gesture_active)
    testing.expect_value(t, state^.builder.gesture_tool, buildermodel.Tool_Mode.Line)
    anchor, anchor_valid := projection.cartesian_to_iso_board(
        press, state^.iso_scale, false)
    testing.expect(t, anchor_valid)
    captured_color := state^.builder.gesture_style.color
    captured_brush := state^.builder.gesture_style.brush_size

    pointer := builder_surface_test_screen(state, {0.32, 0.48, 0})
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {.Left}, {}), nil)
    requested, valid := projection.cartesian_to_iso_board(
        pointer, state^.iso_scale, false)
    expected, resolved := buildermodel.line_resolve_creation(anchor, requested)
    testing.expect(t, valid && resolved)
    testing.expect_value(t, state^.builder.placement_anchor_position, anchor)
    testing.expect_value(t, state^.builder.placement_position, expected.second)

    state^.builder.color = {90, 80, 70, 255}
    state^.builder.brush_size = 12
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    testing.expect(t, result.placement.active)
    testing.expect_value(t, result.placement.kind, Builder_Placement_Kind.Line)
    testing.expect_value(t, result.placement.anchor_position, anchor)
    testing.expect_value(t, result.placement.position, expected.second)
    testing.expect_value(t, result.placement.color, captured_color)
    testing.expect_value(t, result.placement.brush_size, captured_brush)
    testing.expect(t, buildermodel.line_geometry_is_valid({
        first = result.placement.anchor_position,
        second = result.placement.position,
    }))
}

// An exact Line click resolves to the same usable minimum line as its preview.
@(test)
builder_line_click_uses_minimum_length_preview :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Line
    anchor: geometry.Vector3 = {0.4, 0.4, 0}
    pointer := builder_surface_test_screen(state, anchor)
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {.Left}, {.Left}, {}), &result)
    preview := state^.builder.placement_position
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    testing.expect(t, result.placement.active)
    testing.expect_value(t, result.placement.anchor_position, anchor)
    testing.expect_value(t, result.placement.position, preview)
    testing.expect(t, buildermodel.line_geometry_is_valid({
        first = anchor,
        second = preview,
    }))
}

// Escape or an outside release cancels only the owned Line placement.
@(test)
builder_line_gesture_cancels_without_admission :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Line
    position := builder_surface_test_screen(state, {0.25, 0.35, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(position, {.Left}, {.Left}, {}), &result)
    escape := builder_surface_test_frame(position, {}, {.Left}, {})
    events := [?]input.Input_Event{{
        kind = .Press,
        key = .Escape,
    }}
    escape.events = events[:]
    builder_prepare_board_gesture(state, escape, &result)
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(position, {}, {}, {.Left}), &result)
    testing.expect(t, !result.placement.active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(position, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame({-10, -10}, {}, {}, {.Left}), &result)
    testing.expect(t, !result.placement.active)
    testing.expect_value(t, state^.builder.line_count, 0)
}

// Circle drag preview and release resolve the same clamped geometry and captured style.
@(test)
builder_circle_gesture_preview_matches_release :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Circle
    press := builder_surface_test_screen(state, {0.2, 0.4, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.gesture_active)
    pointer := builder_surface_test_screen(state, {0.8, 0.4, 0})
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {.Left}, {}), &result)
    preview, valid := buildermodel.circle_resolve_creation(
        state^.builder.placement_anchor_position, state^.builder.placement_position)
    testing.expect(t, valid)
    testing.expect(t, preview.radius <= preview.center.x)
    state^.builder.color = {90, 80, 70, 255}
    state^.builder.brush_size = 12
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    released, released_valid := buildermodel.circle_resolve_creation(
        result.placement.anchor_position, result.placement.position)
    testing.expect(t, result.placement.active && released_valid)
    testing.expect_value(t, result.placement.kind, Builder_Placement_Kind.Circle)
    testing.expect_value(t, released, preview)
    testing.expect_value(t,
        result.placement.color, corecolor.Color_RGBA8{10, 20, 30, 255})
    testing.expect_value(t, result.placement.brush_size, f32(7))
}

// A Circle click produces the same minimum radius as the held preview.
@(test)
builder_circle_click_uses_minimum_radius :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Circle
    pointer := builder_surface_test_screen(state, {0.4, 0.4, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {.Left}, {.Left}, {}), &result)
    preview, valid := buildermodel.circle_resolve_creation(
        state^.builder.placement_anchor_position, state^.builder.placement_position)
    testing.expect(t, valid)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    released, released_valid := buildermodel.circle_resolve_creation(
        result.placement.anchor_position, result.placement.position)
    testing.expect(t, result.placement.active && released_valid)
    testing.expect_value(t, released, preview)
    testing.expect_value(t, released.radius, buildermodel.BUILDER_CIRCLE_MIN_RADIUS)
}

// Held Circle preview draws the resolved geometry with the press-time style.
@(test)
builder_circle_preview_draws_captured_geometry_and_style :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.ui_runtime.preferences.values.animation.scale_percent = 100
    state^.builder.tool = .Circle
    press := builder_surface_test_screen(state, {0.4, 0.4, 0})
    pointer := builder_surface_test_screen(state, {0.6, 0.5, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {.Left}, {}), &result)
    preview, valid := buildermodel.circle_resolve_creation(
        state^.builder.placement_anchor_position, state^.builder.placement_position)
    testing.expect(t, valid)
    state^.builder.color = {90, 80, 70, 255}
    state^.builder.brush_size = 12
    builder_surface_test_expect_circle_preview(t, state, preview)
}

// Compare the encoded preview with the resolved circle and captured style.
builder_surface_test_expect_circle_preview :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    preview: buildermodel.Circle_Geometry) {
    vertices: [2048]native.Draw_Vertex
    indices: [6144]u32
    batches: [8]native.Draw_Batch
    commands: [8]native.Draw_Command
    expected_vertices: [2048]native.Draw_Vertex
    expected_indices: [6144]u32
    expected_batches: [8]native.Draw_Batch
    expected_commands: [8]native.Draw_Command
    encoder, expected: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    testing.expect(t, native.draw_encoder_begin(&expected, {
        vertices = expected_vertices[:],
        indices = expected_indices[:],
        batches = expected_batches[:],
        commands = expected_commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    builder_draw_placement_markers(state, &encoder, &state^.builder)
    builder_draw_circle_outline(state, &expected, preview, {10, 20, 30, 220}, 7)
    testing.expect(t, encoder.vertex_count > 0)
    testing.expect_value(t, encoder.vertex_count, expected.vertex_count)
    for index in 0..<min(encoder.vertex_count, expected.vertex_count) {
        testing.expect_value(t, vertices[index], expected_vertices[index])
    }
}

// Infeasible centers give localized feedback without capturing or admitting a circle.
@(test)
builder_circle_infeasible_center_reports_status :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.tool = .Circle
    pointer := builder_surface_test_screen(state, {0.01, 0.5, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {}), &result)
    testing.expect_value(t, builder_status_override(
        &state^.builder, builder_status_message(&state^.builder)),
        contentdata.Content_Message_Id.Builder_Status_Circle_Infeasible)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    testing.expect(t, !result.placement.active)
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
    testing.expect_value(t, state^.builder.circle_count, 0)
    pointer = builder_surface_test_screen(state, {0.4, 0.4, 0})
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {}), &result)
    testing.expect_value(t, builder_status_override(
        &state^.builder, builder_status_message(&state^.builder)),
        contentdata.Content_Message_Id.Builder_Status_Circle_Armed)
}

// Circle placement cannot survive outside release, focus loss, or lost ownership.
@(test)
builder_circle_placement_cancels_on_interaction_loss :: proc(t: ^testing.T) {
    for mode in 0..<6 {
        state := builder_surface_test_state_create()
        state^.builder.tool = .Circle
        pointer := builder_surface_test_screen(state, {0.4, 0.4, 0})
        result: Builder_Surface_Preparation
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(pointer, {.Left}, {.Left}, {}), &result)
        testing.expect(t, state^.builder.gesture_active)
        builder_surface_test_cancel_circle(state, pointer, mode, &result)
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
        testing.expect(t, !result.placement.active)
        testing.expect(t, !state^.builder.gesture_active)
        testing.expect_value(t, state^.builder.circle_count, 0)
        builder_surface_test_state_destroy(state)
    }
}

// Exercise the distinct interaction-loss paths for a held Circle placement.
builder_surface_test_cancel_circle :: proc(
    state: ^core.Euclid_General_State, pointer: geometry.Vector2,
    mode: int, result: ^Builder_Surface_Preparation) {
    switch mode {
    case 0:
        builder_prepare_board_gesture(state,
            builder_surface_test_frame({-10, -10}, {}, {}, {.Left}), result)
    case 1:
        frame := builder_surface_test_frame(pointer, {}, {.Left}, {})
        frame.window_focused = false
        builder_prepare_board_gesture(state, frame, result)
    case 2:
        state^.ui_runtime.input.press_owner = {}
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(pointer, {}, {.Left}, {}), result)
    case 3:
        builder_release_surface_capture(state)
    case 4:
        frame := builder_surface_test_frame(pointer, {}, {.Left}, {})
        events := [?]input.Input_Event{{
            kind = .Press,
            key = .Escape,
        }}
        frame.events = events[:]
        builder_prepare_board_gesture(state, frame, result)
    case 5:
        builder_reconcile_capture_layout(state, {
            x = 0,
            y = 0,
            width = 200,
            height = 200,
        }, {
            x = 0,
            y = 0,
            width = 200,
            height = 200,
        }, {
            x = 0,
            y = 0,
            width = 900,
            height = 500,
        })
        builder_reconcile_capture_layout(state, {
            x = 0,
            y = 0,
            width = 200,
            height = 150,
        }, {
            x = 0,
            y = 0,
            width = 200,
            height = 150,
        }, {
            x = 0,
            y = 0,
            width = 900,
            height = 500,
        })
    }
}

// Circle has its own toolbar identity and localized armed status.
@(test)
builder_circle_tool_uses_its_own_control_and_status :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    testing.expect(t, builder_control_press_id(BUILDER_CIRCLE_TOOL_BUTTON_ID))
    result: Builder_Surface_Preparation
    builder_apply_tool_button_activation(state, .Circle, &result)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.Circle)
    testing.expect_value(t, builder_status_message(&state^.builder),
        contentdata.Content_Message_Id.Builder_Status_Circle_Armed)
    builder_apply_tool_button_activation(state, .Circle, &result)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
}

// Keep the Line toolbar capture identity and toggle semantics distinct from Point.
@(test)
builder_line_tool_uses_its_own_control_and_mode :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    testing.expect(t, builder_control_press_id(BUILDER_LINE_TOOL_BUTTON_ID))
    result: Builder_Surface_Preparation
    builder_apply_tool_button_activation(state, .Line, &result)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.Line)
    builder_apply_tool_button_activation(state, .Point, &result)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.Point)
    builder_apply_tool_button_activation(state, .Point, &result)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
}

// Escape cancellation releases capture and cannot emit a placement on release.
@(test)
builder_gesture_escape_cancels_release :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    position := builder_surface_test_screen(state, {0.2, 0.3, 0})
    pressed := builder_surface_test_frame(position, {.Left}, {.Left}, {})
    builder_prepare_board_gesture(state, pressed, nil)
    events: [1]input.Input_Event
    events[0] = {
        kind = .Press,
        key = .Escape,
    }
    frame := builder_surface_test_frame(position, {}, {}, {.Left})
    frame.events = events[:]
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state, frame, &result)
    testing.expect(t, !result.placement.active)
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}

// An outside-board release cancels rather than placing at a clamped position.
@(test)
builder_gesture_outside_release_is_cancelled :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    position := builder_surface_test_screen(state, {0.2, 0.3, 0})
    pressed := builder_surface_test_frame(position, {.Left}, {.Left}, {})
    builder_prepare_board_gesture(state, pressed, nil)
    outside := builder_surface_test_frame({-10, -10}, {}, {}, {.Left})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state, outside, &result)
    testing.expect(t, !result.placement.active)
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}

// A release without Builder's press capture cannot create a point.
@(test)
builder_unowned_release_does_not_place :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    position := builder_surface_test_screen(state, {0.2, 0.3, 0})
    released := builder_surface_test_frame(position, {}, {}, {.Left})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state, released, &result)
    testing.expect(t, !result.placement.active)
    testing.expect(t, !state^.builder.gesture_active)
}

// Builder cannot replace a press owner already admitted by another UI control.
@(test)
builder_gesture_respects_existing_press_owner :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Text_Button,
        id = 12,
    }
    position := builder_surface_test_screen(state, {0.2, 0.3, 0})
    pressed := builder_surface_test_frame(position, {.Left}, {.Left}, {})
    builder_prepare_board_gesture(state, pressed, nil)
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect_value(t, state^.ui_runtime.input.press_owner.kind,
        viewmodel.Ui_Press_Owner_Kind.Text_Button)
    testing.expect_value(t, state^.ui_runtime.input.press_owner.id, 12)
}

// Account for presentation shake when aligning the board preview to the pointer.
@(test)
builder_preview_tracks_screen_shake :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.iso_scale.screenshake_trauma = 0.8
    state^.iso_scale.screenshake_phase = 0.5
    projection.screenshake_set_offsets_from_trauma(&state^.iso_scale)
    expected: geometry.Vector3 = {0.25, 0.35, 0}
    screen := builder_surface_test_screen(state, expected)
    screen.x += state^.iso_scale.screenshake_offset_x
    screen.y += state^.iso_scale.screenshake_offset_y
    frame := builder_surface_test_frame(screen, {}, {}, {})
    builder_prepare_board_gesture(state, frame, nil)
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Hover)
    delta := state^.builder.placement_position - expected
    testing.expect(t, delta.x * delta.x + delta.y * delta.y < 1.0e-10)
}

// Completing an admitted placement cannot overwrite a newer point selection.
@(test)
builder_waiting_point_completion_preserves_newer_selection :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    first: buildermodel.Point_Identity = {
        generation = 1,
        id = 1,
    }
    state^.builder.selection = {
        kind = .Point,
        point = state^.builder.selected_point,
    }
    newer: buildermodel.Point_Identity = {
        generation = 1,
        id = 2,
    }
    state^.builder.generation = 1
    state^.builder.placement_phase = .Waiting
    state^.builder.point_count = 1
    state^.builder.points[0] = {
        identity = first,
        state = .Ready,
        visible = true,
    }
    builder_placement_result(&state^.builder, first, .Point_Queued)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
    testing.expect_value(t, state^.builder.selected_point, first)
    state^.builder.selected_point = newer
    state^.builder.selection = {
        kind = .Point,
        point = newer,
    }
    builder_reconcile_waiting_point(&state^.builder)
    testing.expect_value(t, state^.builder.selected_point, newer)
    testing.expect(t, state^.builder.waiting_point.generation == 0)
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Idle)
}

// A delayed line completion clears only its waiting feedback, not newer selection.
@(test)
builder_waiting_line_completion_preserves_newer_selection :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.generation = 8
    line: buildermodel.Line_Identity = {
        generation = 8,
        id = 1,
    }
    point: buildermodel.Point_Identity = {
        generation = 8,
        id = 2,
    }
    state^.builder.line_count = 1
    state^.builder.lines[0] = {
        identity = line,
        state = .Pending,
    }
    state^.builder.placement_phase = .Waiting
    builder_line_placement_result(
        &state^.builder, line, .Line_Queued)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
    testing.expect_value(t, state^.builder.selected_line, line)
    state^.builder.points[0] = {
        identity = point,
        state = .Ready,
        visible = true,
    }
    state^.builder.point_count = 1
    builder_select_point(&state^.builder, point)
    state^.builder.lines[0].state = .Ready
    builder_reconcile_waiting_line(&state^.builder)
    expected: buildermodel.Selection = {
        kind = .Point,
        point = point,
    }
    testing.expect_value(t, state^.builder.selection, expected)
    testing.expect(t, state^.builder.waiting_line.generation == 0)
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Idle)
}

// Pending Circle completion clears only its own feedback, preserving later selection.
@(test)
builder_waiting_circle_completion_preserves_newer_selection :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    state^.builder.circles[0].state = .Pending
    state^.builder.placement_phase = .Waiting
    builder_circle_placement_result(&state^.builder, circle, .Circle_Queued)
    testing.expect_value(t, state^.builder.tool, buildermodel.Tool_Mode.None)
    testing.expect_value(t, state^.builder.selected_circle, circle)
    builder_reconcile_waiting_circle(&state^.builder)
    testing.expect_value(t, state^.builder.waiting_circle, circle)
    point := builder_surface_test_point(state)
    builder_select_point(&state^.builder, point)
    state^.builder.circles[0].state = .Ready
    builder_reconcile_waiting_circle(&state^.builder)
    testing.expect_value(t, state^.builder.selection, {
        kind = .Point,
        point = point,
    })
    testing.expect_value(t, state^.builder.waiting_circle, buildermodel.Circle_Identity{})
    testing.expect_value(t, state^.builder.placement_phase,
        buildermodel.Placement_Phase.Idle)
}

// Pending Circle feedback remains visible until construction completes or fails.
@(test)
builder_waiting_circle_draws_only_while_pending :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.ui_runtime.preferences.values.animation.scale_percent = 100
    circle := builder_surface_test_circle(state)
    state^.builder.waiting_circle = circle
    state^.builder.circles[0].state = .Pending
    vertices: [2048]native.Draw_Vertex
    indices: [6144]u32
    batches: [8]native.Draw_Batch
    commands: [8]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect(t, encoder.vertex_count > 0)
    count := encoder.vertex_count
    state^.builder.circles[0].state = .Ready
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, count)
    state^.builder.circles[0].state = .Failed
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, count)
}

// Keep the pending construction marker separate from the preview and ready-point passes.
@(test)
builder_waiting_marker_has_a_separate_draw_pass :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.generation = 1
    state^.ui_runtime.preferences.values.animation.scale_percent = 100
    state^.builder.waiting_point = {
        generation = 1,
        id = 1,
    }
    state^.builder.point_count = 1
    state^.builder.points[0] = {
        identity = state^.builder.waiting_point,
        state = .Pending,
        position = {0.25, 0.35, 0},
        color = {70, 130, 180, 255},
        brush_size = 5,
    }
    vertices: [256]native.Draw_Vertex
    indices: [768]u32
    batches: [4]native.Draw_Batch
    commands: [4]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    builder_draw_placement_markers(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, 0)
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, 97)
    testing.expect_value(t, encoder.index_count, 288)
    state^.builder.points[0].state = .Ready
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, 97)
    state^.builder.points[0].state = .Failed
    builder_draw_waiting_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, 97)
}

// Expand the selected point in its own color, then return to base size.
@(test)
builder_selection_breathing_scales_radius_and_respects_reduced_motion :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    before_selection := state^.builder.selection
    before_selected_point := state^.builder.selected_point
    start := builder_selection_breathing_scale(0, false)
    expanded := builder_selection_breathing_scale(
        BUILDER_SELECTION_BREATH_PERIOD_SECONDS * 0.5, false)
    returned := builder_selection_breathing_scale(
        BUILDER_SELECTION_BREATH_PERIOD_SECONDS, false)
    reduced := builder_selection_breathing_scale(0.5, true)
    testing.expect_value(t, start, f32(1))
    testing.expect_value(t, expanded, f32(1) + BUILDER_SELECTION_BREATH_MAX_EXPANSION)
    testing.expect_value(t, returned, f32(1))
    testing.expect_value(t, reduced, f32(1))
    testing.expect_value(t, state^.builder.selection, before_selection)
    testing.expect_value(t, state^.builder.selected_point, before_selected_point)
}

// Resolve overlapping points deterministically against the shaken screen projection.
@(test)
builder_hit_test_uses_stable_overlap_and_screen_shake :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.iso_scale.screenshake_trauma = 0.8
    state^.iso_scale.screenshake_phase = 0.5
    projection.screenshake_set_offsets_from_trauma(&state^.iso_scale)
    location: geometry.Vector3 = {0.25, 0.35, 0}
    state^.builder.generation = 4
    state^.builder.point_count = 2
    state^.builder.points[0] = {
        identity = {
            generation = 4,
            id = 1,
        },
        creation_order = 1,
        position = location,
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    state^.builder.points[1] = {
        identity = {
            generation = 4,
            id = 2,
        },
        creation_order = 2,
        position = location,
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    scale := state^.iso_scale
    _ = projection.screenshake_apply_origin(&scale, true)
    mouse := projection.iso_to_cartesian(location, scale)
    expected: buildermodel.Selection = {
        kind = buildermodel.Selection_Kind.Point,
        point = {
            generation = 4,
            id = 2,
        },
    }
    testing.expect_value(t, builder_hit_test(state, mouse), expected)
}

// Prefer nearest projected geometry, then newest creation order across shapes.
@(test)
builder_line_hit_testing_selects_segment_and_newest_overlap :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.generation = 6
    state^.builder.point_count = 1
    state^.builder.points[0] = {
        identity = {
            generation = 6,
            id = 1,
        },
        creation_order = 1,
        position = {0.5, 0.3, 0},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    state^.builder.line_count = 1
    state^.builder.lines[0] = {
        identity = {
            generation = 6,
            id = 2,
        },
        creation_order = 2,
        first_position = {0.2, 0.3, 0},
        second_position = {0.8, 0.3, 0},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    mouse := builder_surface_test_screen(state, {0.5, 0.3, 0})
    expected: buildermodel.Selection = {
        kind = .Line,
        line = {
            generation = 6,
            id = 2,
        },
    }
    testing.expect_value(t, builder_hit_test(state, mouse), expected)
    state^.builder.tool = .None
    builder_begin_pointer_gesture(state, mouse, false, nil)
    testing.expect_value(t, state^.builder.selection, expected)

    state^.builder.lines[0].visible = false
    expected = {
        kind = .Point,
        point = {
            generation = 6,
            id = 1,
        },
    }
    testing.expect_value(t, builder_hit_test(state, mouse), expected)
    state^.builder.lines[0].state = .Constructing
    state^.builder.points[0].visible = false
    testing.expect_value(t, builder_hit_test(state, mouse), buildermodel.Selection{})
}

// Select mode chooses a visible circle by distance and creation order.
@(test)
builder_circle_hit_testing_and_selection_priority :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    first := builder_surface_test_circle(state)
    state^.builder.circle_count = 2
    state^.builder.circles[1] = state^.builder.circles[0]
    state^.builder.circles[1].identity = {
        generation = 1,
        id = 2,
    }
    state^.builder.circles[1].creation_order = 2
    mouse := builder_projected_circle_points(
        state^.builder.circles[0].circle_geometry, state^.iso_scale)[0]
    expected: buildermodel.Selection = {
        kind = .Circle,
        circle = buildermodel.Circle_Identity{
            generation = 1,
            id = 2,
        },
    }
    testing.expect_value(t, builder_hit_test(state, mouse), expected)
    state^.builder.tool = .None
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(mouse, {.Left}, {.Left}, {}), &result)
    testing.expect_value(t, state^.builder.selection, expected)
    testing.expect(t, !state^.builder.gesture_active)
    state^.builder.circles[1].visible = false
    expected.circle = first
    testing.expect_value(t, builder_hit_test(state, mouse), expected)
    state^.builder.circles[0].state = .Constructing
    testing.expect_value(t, builder_hit_test(state, mouse), buildermodel.Selection{})
}

// Add one visible shape and return a board position on its selectable geometry.
builder_surface_test_overlap_anchor :: proc(
    state: ^core.Euclid_General_State, shape: int) -> geometry.Vector3 {
    anchor: geometry.Vector3
    switch shape {
    case 0:
        _ = builder_surface_test_point(state)
        anchor = state^.builder.points[0].position
    case 1:
        anchor = {0.35, 0.4, 0}
        _ = builder_surface_test_line(state, anchor, {0.65, 0.4, 0})
    case 2:
        _ = builder_surface_test_circle(state)
        anchor = {0.7, 0.5, 0}
    }
    return anchor
}

// Drawing tools capture and complete placement over every kind of visible shape.
@(test)
builder_drawing_tools_place_over_existing_shapes :: proc(t: ^testing.T) {
    tools := [?]buildermodel.Tool_Mode{.Point, .Line, .Circle}
    for tool in tools {
        for shape in 0..<3 {
            state := builder_surface_test_state_create()
            anchor := builder_surface_test_overlap_anchor(state, shape)
            state^.builder.tool = tool
            press := builder_surface_test_screen(state, anchor)
            release := builder_surface_test_screen(state, {0.5, 0.55, 0})
            testing.expect(t, builder_hit_test(state, press).kind != .None)
            result: Builder_Surface_Preparation
            builder_prepare_board_gesture(
                state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
            testing.expect(t, state^.builder.gesture_active)
            testing.expect_value(t, state^.builder.tool, tool)
            testing.expect_value(t, state^.builder.selection.kind,
                buildermodel.Selection_Kind.None)
            testing.expect(t, !state^.builder.drag_active &&
                !state^.builder.line_drag_active &&
                !state^.builder.line_endpoint_drag_active &&
                !state^.builder.circle_drag_active)
            builder_prepare_board_gesture(
                state, builder_surface_test_frame(release, {}, {}, {.Left}), &result)
            testing.expect(t, result.placement.active)
            testing.expect_value(t, result.placement.kind, builder_placement_kind(tool))
            projected, valid := projection.cartesian_to_iso_board(
                press, state^.iso_scale, false)
            testing.expect(t, valid)
            testing.expect_value(t, result.placement.anchor_position, projected)
            testing.expect_value(t, state^.builder.tool, tool)
            builder_surface_test_state_destroy(state)
        }
    }
}

// Circle outline hit testing competes with other shapes using the nearest target.
@(test)
builder_circle_hit_testing_competes_with_point :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    state^.builder.point_count = 1
    state^.builder.points[0] = {
        identity = {
            generation = 1,
            id = 2,
        },
        creation_order = 2,
        position = {0.5, 0.5, 0},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    center := builder_surface_test_screen(state, {0.5, 0.5, 0})
    testing.expect_value(t, builder_hit_test(state, center),
        buildermodel.Selection{
            kind = .Point,
            point = {
                generation = 1,
                id = 2,
            },
        })
    outline := builder_projected_circle_points(
        state^.builder.circles[0].circle_geometry, state^.iso_scale)[0]
    testing.expect_value(t, builder_hit_test(state, outline),
        buildermodel.Selection{
            kind = .Circle,
            circle = circle,
        })
}

// Center dragging preserves the grab offset and emits the previewed geometry.
@(test)
builder_circle_center_drag_preserves_grab_offset :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    builder_select_circle(&state^.builder, circle)
    press := builder_surface_test_screen(state, {0.5, 0.5, 0}) + {3, 0}
    moved := press + geometry.Vector2{40, 10}
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.circle_drag_active)
    testing.expect_value(t, state^.builder.circle_drag_kind,
        buildermodel.Circle_Drag_Kind.Center)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {.Left}, {}), &result)
    preview := state^.builder.circle_drag_preview
    actual := builder_surface_test_screen(state, preview.center) -
        builder_surface_test_screen(state, state^.builder.circle_drag_original.center)
    testing.expect(t, builder_screen_distance_squared(actual, moved - press) < 0.01)
    testing.expect_value(t, preview.radius, f32(0.2))
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Move_Circle)
    testing.expect_value(t, result.command.circle, circle)
    testing.expect_value(t, result.command.position, preview.center)
    testing.expect_value(t, result.command.radius, preview.radius)
}

// Circumference drags use the original radial direction, not tangential distance.
@(test)
builder_circle_radius_drag_uses_radial_displacement :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    builder_select_circle(&state^.builder, circle)
    press := builder_surface_test_screen(state, {0.7, 0.5, 0}) + {2, 0}
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.circle_drag_active)
    testing.expect_value(t, state^.builder.circle_drag_kind,
        buildermodel.Circle_Drag_Kind.Radius)
    origin := state^.builder.circle_drag_pointer
    direction := state^.builder.circle_drag_direction
    tangent: geometry.Vector3 = {-direction.y, direction.x, 0}
    tangential := builder_surface_test_screen(state, origin + tangent * 0.1)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(tangential, {}, {.Left}, {}), &result)
    testing.expect(t, abs(state^.builder.circle_drag_preview.radius - 0.2) < 0.00001)
    radial := builder_surface_test_screen(state, origin + direction * 0.15)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(radial, {}, {.Left}, {}), &result)
    preview := state^.builder.circle_drag_preview
    testing.expect(t, abs(preview.radius - 0.35) < 0.00001)
    testing.expect_value(t, preview.center, geometry.Vector3{0.5, 0.5, 0})
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(radial, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Resize_Circle)
    testing.expect_value(t, result.command.radius, preview.radius)
    testing.expect_value(t, result.command.circle, circle)
}

// Center and radius drags clamp at the board and agree with their release request.
@(test)
builder_circle_drag_preview_clamps_to_board :: proc(t: ^testing.T) {
    for kind in ([2]buildermodel.Circle_Drag_Kind{.Center, .Radius}) {
        state := builder_surface_test_state_create()
        circle := builder_surface_test_circle(state)
        builder_select_circle(&state^.builder, circle)
        press_position: geometry.Vector3 = {0.5, 0.5, 0}
        target: geometry.Vector3 = {0.99, 0.99, 0}
        if kind == .Radius {
            press_position = {0.7, 0.5, 0}
            target = {0.01, 0.5, 0}
        }
        press := builder_surface_test_screen(state, press_position)
        pointer := builder_surface_test_screen(state, target)
        result: Builder_Surface_Preparation
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(pointer, {}, {.Left}, {}), &result)
        preview := state^.builder.circle_drag_preview
        testing.expect(t, buildermodel.circle_geometry_is_valid(preview))
        if kind == .Center {
            testing.expect(t, abs(preview.center.x - 0.8) < 0.00001)
            testing.expect(t, abs(preview.center.y - 0.8) < 0.00001)
        } else {
            testing.expect_value(t,
                preview.radius, buildermodel.BUILDER_CIRCLE_MIN_RADIUS)
        }
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
        testing.expect_value(t, result.command.position, preview.center)
        testing.expect_value(t, result.command.radius, preview.radius)
        builder_surface_test_state_destroy(state)
    }
}

// A radius drag beyond the nearest edge clamps without moving the center.
@(test)
builder_circle_radius_drag_clamps_to_maximum :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    state^.builder.circles[0].circle_geometry = {
        center = {0.3, 0.5, 0},
        radius = 0.1,
    }
    builder_select_circle(&state^.builder, circle)
    press := builder_surface_test_screen(state, {0.4, 0.5, 0})
    pointer := builder_surface_test_screen(state, {0.9, 0.5, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {.Left}, {}), &result)
    preview := state^.builder.circle_drag_preview
    testing.expect_value(t, preview.radius, f32(0.3))
    testing.expect_value(t, preview.center, geometry.Vector3{0.3, 0.5, 0})
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(pointer, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Resize_Circle)
    testing.expect_value(t, result.command.radius, preview.radius)
}

// The first outline press selects; only a subsequent press captures a handle.
@(test)
builder_circle_first_press_selects_before_editing :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    mouse := builder_surface_test_screen(state, {0.7, 0.5, 0})
    state^.builder.tool = .None
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(mouse, {.Left}, {.Left}, {}), &result)
    testing.expect_value(t, state^.builder.selection.circle, circle)
    testing.expect(t, !state^.builder.circle_drag_active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(mouse, {}, {}, {.Left}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(mouse, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.circle_drag_active)
}

// Center priority and hit radii stay stable across breathing and reduced motion.
@(test)
builder_circle_handle_hits_ignore_breathing :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    state^.builder.circles[0].circle_geometry.radius =
        buildermodel.BUILDER_CIRCLE_MIN_RADIUS
    builder_select_circle(&state^.builder, circle)
    center := builder_surface_test_screen(state, {0.5, 0.5, 0})
    state^.simulation_time = BUILDER_SELECTION_BREATH_PERIOD_SECONDS * 0.5
    testing.expect(t, builder_try_begin_circle_drag(state, center, false))
    testing.expect_value(t, state^.builder.circle_drag_kind,
        buildermodel.Circle_Drag_Kind.Center)
    builder_cancel_gesture(state)
    state^.ui_runtime.preferences.values.interface.reduce_motion = true
    testing.expect(t, builder_try_begin_circle_drag(state, center, false))
    testing.expect_value(t, state^.builder.circle_drag_kind,
        buildermodel.Circle_Drag_Kind.Center)
}

// A stale selection or lost capture discards only the transient Circle drag.
@(test)
builder_circle_drag_cancel_preserves_accepted_preview :: proc(t: ^testing.T) {
    for mode in 0..<9 {
        state := builder_surface_test_state_create()
        circle := builder_surface_test_circle(state)
        builder_select_circle(&state^.builder, circle)
        record := &state^.builder.circles[0]
        record^.preview_active = true
        record^.preview_command = {
            generation = 1,
            id = 4,
        }
        record^.preview_geometry = {
            center = {0.4, 0.4, 0},
            radius = 0.1,
        }
        press := builder_surface_test_screen(state, {0.4, 0.4, 0})
        result: Builder_Surface_Preparation
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
        builder_prepare_board_gesture(
            state, builder_surface_test_frame(press + {40, 0}, {}, {.Left}, {}), &result)
        builder_surface_test_cancel_circle_drag(state, press, mode, &result)
        testing.expect(t, !state^.builder.circle_drag_active)
        testing.expect(t, record^.preview_active)
        testing.expect_value(t, record^.preview_command, {
            generation = 1,
            id = 4,
        })
        testing.expect_value(t,
            record^.preview_geometry.center, {0.4, 0.4, 0})
        testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
        builder_surface_test_state_destroy(state)
    }
}

// Trigger capture, focus, selection, layout, generation, and outside-release losses.
builder_surface_test_cancel_circle_drag :: proc(
    state: ^core.Euclid_General_State, press: geometry.Vector2, mode: int,
    result: ^Builder_Surface_Preparation) {
    if mode < 6 {
        builder_surface_test_cancel_circle(state, press, mode, result)
    } else {
        builder_surface_test_invalidate_circle_selection(state, mode)
    }
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {}, {}, {.Left}), result)
}

// Invalidate a captured Circle by selection or generation without touching its preview.
builder_surface_test_invalidate_circle_selection :: proc(
    state: ^core.Euclid_General_State, mode: int) {
    switch mode {
    case 6:
        builder_clear_selection(&state^.builder)
    case 7:
        state^.builder.generation += 1
    case 8:
        identity := state^.builder.selection.circle
        builder_clear_selection(&state^.builder)
        builder_select_circle(&state^.builder, identity)
    }
}

// Frame-cache rendering uses active and admitted previews without changing records.
@(test)
builder_circle_frame_cache_uses_effective_preview :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    record := &state^.builder.circles[0]
    record^.entity = shapemodel.shape_entity_pack({
        slot = 5,
        generation = 9,
    })
    builder_select_circle(&state^.builder, circle)
    record^.preview_active = true
    record^.preview_geometry = {
        center = {0.4, 0.4, 0},
        radius = 0.1,
    }
    state^.shape_world.draw_cache.item_count = 1
    state^.shape_world.draw_cache.items[0] = shapemodel.Shapes_Circle_Draw{
        base = {
            kind = .Circle,
            source_index = 4,
            source_generation = 9,
        },
    }
    builder_prepare_frame_draw_cache(state)
    switch &item in &state^.shape_world.draw_cache.items[0] {
    case shapemodel.Shapes_Circle_Draw:
        testing.expect_value(t, item.center, record^.preview_geometry.center)
        testing.expect_value(t, item.radius, record^.preview_geometry.radius)
    case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
        shapemodel.Shapes_Line_Draw, shapemodel.Shapes_Filled_Circle_Draw,
        shapemodel.Shapes_Curve_Draw, shapemodel.Shapes_Polygon_Draw,
        shapemodel.Shapes_Trochoid_Tool_Draw,
        shapemodel.Shapes_Cycloid_Tool_Draw,
        shapemodel.Shapes_Parabola_Tool_Draw,
        shapemodel.Shapes_Hyperbola_Tool_Draw,
        shapemodel.Shapes_Pen_Draw, shapemodel.Shapes_Compass_Draw:
        testing.expect(t, false, "expected the Builder circle draw item")
    }
    testing.expect_value(t, record^.circle_geometry.center, geometry.Vector3{0.5, 0.5, 0})
}

// The selected line body beats overlapping shapes and commits outside the board.
@(test)
builder_line_body_drag_clamps_and_commits_outside :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(state, {0.25, 0.3, 0}, {0.75, 0.5, 0})
    midpoint: geometry.Vector3 = {0.5, 0.4, 0}
    press := builder_surface_test_screen(state, midpoint) + {0, 2}
    result: Builder_Surface_Preparation
    builder_select_line(&state^.builder, line)
    _ = builder_surface_test_point(state)
    state^.builder.points[0].creation_order = 2
    state^.builder.points[0].position = midpoint
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.line_drag_active)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press + {2, 0}, {}, {.Left}, {}), &result)
    testing.expect(t, !state^.builder.line_drag_moved)
    outside: geometry.Vector2 = {-500, -500}
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(outside, {}, {.Left}, {}), &result)
    preview := state^.builder.line_drag_preview
    original := state^.builder.line_drag_original
    testing.expect(t, buildermodel.line_geometry_is_valid(preview))
    testing.expect(t, preview.first != original.first)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(outside, {}, {}, {.Left}), &result)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.Move_Line)
    testing.expect_value(t, result.command.line, line)
    resolved, ok := buildermodel.line_resolve_translation(
        original, result.command.position)
    testing.expect(t, ok)
    testing.expect_value(t, resolved, preview)
    testing.expect(t, !state^.builder.line_drag_active)
}

// Cancel a body drag without losing an earlier accepted line preview.
@(test)
builder_line_body_drag_cancel_preserves_queued_preview :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(state, {0.25, 0.3, 0}, {0.75, 0.5, 0})
    builder_select_line(&state^.builder, line)
    record := &state^.builder.lines[0]
    record^.preview_active = true
    record^.preview_command = {
        generation = 1,
        id = 4,
    }
    record^.preview_first = {0.3, 0.3, 0}
    record^.preview_second = {0.8, 0.5, 0}
    press := builder_surface_test_screen(state, {0.55, 0.4, 0})
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press + {40, 20}, {}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.line_drag_active)
    events := [?]input.Input_Event{{
        kind = .Press,
        key = .Escape,
    }}
    frame := builder_surface_test_frame(press, {}, {.Left}, {})
    frame.events = events[:]
    builder_prepare_board_gesture(state, frame, &result)
    testing.expect(t, !state^.builder.line_drag_active && record^.preview_active)
    testing.expect_value(t, record^.preview_command, {
        generation = 1,
        id = 4,
    })
    testing.expect_value(t, record^.preview_first, geometry.Vector3{0.3, 0.3, 0})
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
}

// Keep the grabbed screen-space offset and reject an invalid release projection.
@(test)
builder_line_body_drag_tracks_offset_and_cancels_invalid_release :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(state, {0.25, 0.3, 0}, {0.75, 0.5, 0})
    builder_select_line(&state^.builder, line)
    press := builder_surface_test_screen(state, {0.5, 0.4, 0}) + {0, 3}
    moved := press + geometry.Vector2{40, 10}
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {.Left}, {}), &result)
    original := state^.builder.line_drag_original
    preview := state^.builder.line_drag_preview
    first_delta := builder_surface_test_screen(state, preview.first) -
        builder_surface_test_screen(state, original.first)
    second_delta := builder_surface_test_screen(state, preview.second) -
        builder_surface_test_screen(state, original.second)
    testing.expect(t, builder_screen_distance_squared(first_delta, moved - press) < 0.01)
    testing.expect(t,
        builder_screen_distance_squared(second_delta, moved - press) < 0.01)
    state^.iso_scale.screen_x_row = {}
    builder_prepare_board_gesture(
        state, builder_surface_test_frame(moved, {}, {}, {.Left}), &result)
    testing.expect(t, !state^.builder.line_drag_active)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
}

// Capture either selected endpoint, preserve its grab offset, and fix its mate.
@(test)
builder_line_endpoint_drag_moves_one_endpoint_at_a_time :: proc(t: ^testing.T) {
    endpoints: [2]buildermodel.Line_Endpoint_Kind = {.First, .Second}
    for endpoint in endpoints {
        state := builder_surface_test_state_create()
        line, original :=
            builder_surface_test_endpoint_drag_setup(state, endpoint)
        endpoint_position := builder_line_endpoint_position(original, endpoint)
        press := builder_surface_test_screen(state, endpoint_position) + {3, 0}
        moved := press + {40, 15}
        result: Builder_Surface_Preparation
        builder_prepare_board_gesture(state,
            builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
        testing.expect(t, state^.builder.line_endpoint_drag_active &&
            state^.builder.line_endpoint_drag_endpoint == endpoint)
        builder_prepare_board_gesture(state,
            builder_surface_test_frame(moved, {}, {.Left}, {}), &result)
        preview := state^.builder.line_endpoint_drag_preview
        fixed_before := builder_line_endpoint_position(
            original, buildermodel.Line_Endpoint_Kind(1 - int(endpoint)))
        fixed_after := builder_line_endpoint_position(
            preview, buildermodel.Line_Endpoint_Kind(1 - int(endpoint)))
        actual_screen := builder_surface_test_screen(
            state, builder_line_endpoint_position(preview, endpoint))
        delta := actual_screen -
            (builder_surface_test_screen(state, endpoint_position) + (moved - press))
        testing.expect(t, fixed_after == fixed_before &&
            buildermodel.line_geometry_is_valid(preview) &&
            delta.x * delta.x + delta.y * delta.y < 0.01)
        builder_prepare_board_gesture(state,
            builder_surface_test_frame(moved, {}, {}, {.Left}), &result)
        builder_surface_test_expect_endpoint_move(
            t, state, result, line, endpoint)
        builder_surface_test_state_destroy(state)
    }
}

// Assert release admission and cleanup for one endpoint resize.
builder_surface_test_expect_endpoint_move :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    result: Builder_Surface_Preparation,
    line: buildermodel.Line_Identity,
    endpoint: buildermodel.Line_Endpoint_Kind) {
    testing.expect(t,
        result.command.kind == Builder_Command_Kind.Move_Line_Endpoint &&
        result.command.line == line &&
        result.command.endpoint == endpoint)
    testing.expect(t, !state^.builder.line_endpoint_drag_active)
}

// Create the selected line and deterministic pointer path for one endpoint drag.
builder_surface_test_endpoint_drag_setup :: proc(
    state: ^core.Euclid_General_State,
    endpoint: buildermodel.Line_Endpoint_Kind) -> (
        buildermodel.Line_Identity, buildermodel.Line_Geometry) {
    line := builder_surface_test_line(
        state, {0.35, 0.4, 0}, {0.65, 0.4, 0})
    builder_select_line(&state^.builder, line)
    original: buildermodel.Line_Geometry = {
        first = state^.builder.lines[0].first_position,
        second = state^.builder.lines[0].second_position,
    }
    return line, original
}

// The first endpoint press selects its line; a later press captures its handle.
@(test)
builder_line_endpoint_first_press_selects_before_resize :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(
        state, {0.35, 0.4, 0}, {0.65, 0.4, 0})
    press := builder_surface_test_screen(state, {0.35, 0.4, 0})
    state^.builder.tool = .None
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state,
        builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    expected: buildermodel.Selection = {
        kind = .Line,
        line = line,
    }
    testing.expect_value(t, state^.builder.selection, expected)
    testing.expect(t, !state^.builder.line_endpoint_drag_active)
    builder_prepare_board_gesture(state,
        builder_surface_test_frame(press, {}, {}, {.Left}), &result)
    builder_prepare_board_gesture(state,
        builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    testing.expect(t, state^.builder.line_endpoint_drag_active)
    testing.expect_value(t, state^.builder.line_endpoint_drag_endpoint,
        buildermodel.Line_Endpoint_Kind.First)
}

// Cancel a later endpoint drag without discarding an earlier queued line preview.
@(test)
builder_line_endpoint_drag_cancellation_preserves_accepted_preview :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(
        state, {0.35, 0.4, 0}, {0.65, 0.4, 0})
    record := &state^.builder.lines[0]
    record^.preview_active = true
    record^.preview_first = {0.3, 0.45, 0}
    record^.preview_second = record^.second_position
    record^.preview_command = {
        generation = 1,
        id = 4,
    }
    original: buildermodel.Line_Geometry = {
        first = record^.preview_first,
        second = record^.preview_second,
    }
    builder_select_line(&state^.builder, line)
    press := builder_surface_test_screen(state, original.second)
    result: Builder_Surface_Preparation
    builder_prepare_board_gesture(state,
        builder_surface_test_frame(press, {.Left}, {.Left}, {}), &result)
    builder_prepare_board_gesture(state,
        builder_surface_test_frame(press + {40, 15}, {}, {.Left}, {}), &result)
    testing.expect(t, record^.preview_active)
    testing.expect(t, state^.builder.line_endpoint_drag_preview.second !=
        original.second)
    escape := builder_surface_test_frame(press, {}, {.Left}, {})
    events := [?]input.Input_Event{{
        kind = .Press,
        key = .Escape,
    }}
    escape.events = events[:]
    builder_prepare_board_gesture(state, escape, &result)
    testing.expect(t, !state^.builder.line_endpoint_drag_active)
    testing.expect(t, record^.preview_active)
    testing.expect_value(t, record^.preview_command, {
        generation = 1,
        id = 4,
    })
    testing.expect_value(t, record^.preview_first, original.first)
    testing.expect_value(t, record^.preview_second, original.second)
    testing.expect_value(t, result.command.kind, Builder_Command_Kind.None)
}

// Resolve overlapping endpoint hit targets by nearest distance, then First.
@(test)
builder_line_endpoint_hit_uses_distance_then_fixed_endpoint_order :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(
        state, {0.4, 0.4, 0}, {0.425, 0.4, 0})
    builder_select_line(&state^.builder, line)
    first := builder_surface_test_screen(state, {0.4, 0.4, 0})
    second := builder_surface_test_screen(state, {0.425, 0.4, 0})
    midpoint := (first + second) * 0.5
    endpoint, hit := builder_selected_line_endpoint_hit(state, midpoint, false)
    testing.expect(t, hit)
    testing.expect_value(t, endpoint, buildermodel.Line_Endpoint_Kind.First)
    endpoint, hit = builder_selected_line_endpoint_hit(state, first + {2, 0}, false)
    testing.expect(t, hit)
    testing.expect_value(t, endpoint, buildermodel.Line_Endpoint_Kind.First)
}

// Apply selected-line pulse and accepted endpoints to the normal frame draw packet.
@(test)
builder_line_frame_cache_uses_effective_geometry_and_breathing :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    record := builder_surface_test_line_draw_cache_setup(state)
    builder_surface_test_expect_line_draw_cache(
        t, state, record^.preview_first, record^.preview_second, 8)
    testing.expect_value(t, record^.brush_size, f32(5))
    record^.state = .Ready
    state^.ui_runtime.preferences.values.interface.reduce_motion = true
    builder_surface_test_expect_line_draw_cache(
        t, state, record^.preview_first, record^.preview_second, 5)
    record^.visible = false
    builder_surface_test_expect_line_draw_cache(
        t, state, record^.preview_first, record^.preview_second, 5)
}

// Preserve the native partial stroke even when an edit preview is queued.
@(test)
builder_line_frame_cache_preserves_constructing_stroke :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    record := builder_surface_test_line_draw_cache_setup(state)
    record^.state = .Constructing
    first: geometry.Vector3 = {0.25, 0.3, 0}
    for tip in ([3]geometry.Vector3{
        first, {0.5, 0.3, 0}, {0.75, 0.3, 0},
    }) {
        state^.shape_world.draw_cache.items[0] = shapemodel.Shapes_Line_Draw{
            base = {
                kind = .Line,
                source_index = 4,
                source_generation = 9,
                brush_size = 5,
            },
            point1 = first,
            point2 = tip,
        }
        builder_surface_test_expect_line_draw_cache(t, state, first, tip, 5)
    }
}

// Prepare one selected line and frame-cache item for focused display assertions.
builder_surface_test_line_draw_cache_setup :: proc(
    state: ^core.Euclid_General_State) -> ^buildermodel.Line_Record {
    line := builder_surface_test_line(
        state, {0.25, 0.3, 0}, {0.75, 0.3, 0})
    record := &state^.builder.lines[0]
    record^.shape_entity = shapemodel.shape_entity_pack({
        slot = 5,
        generation = 9,
    })
    record^.preview_active = true
    record^.preview_first = {0.2, 0.35, 0}
    record^.preview_second = {0.8, 0.35, 0}
    record^.preview_command = {
        generation = 1,
        id = 7,
    }
    builder_select_line(&state^.builder, line)
    state^.simulation_time = BUILDER_SELECTION_BREATH_PERIOD_SECONDS * 0.5
    state^.shape_world.draw_cache.item_count = 1
    state^.shape_world.draw_cache.items[0] = shapemodel.Shapes_Line_Draw{
        base = {
            kind = .Line,
            source_index = 4,
            source_generation = 9,
            brush_size = 5,
            color = {70, 130, 180, 255},
        },
        point1 = {0.25, 0.3, 0},
        point2 = {0.75, 0.3, 0},
    }
    return record
}

// Assert the draw-cache update preserves geometry and uses the expected brush.
builder_surface_test_expect_line_draw_cache :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    first, second: geometry.Vector3, brush_size: f32) {
    builder_prepare_frame_draw_cache(state)
    switch &item in &state^.shape_world.draw_cache.items[0] {
    case shapemodel.Shapes_Line_Draw:
        testing.expect_value(t, item.point1, first)
        testing.expect_value(t, item.point2, second)
        testing.expect_value(t, item.brush_size, brush_size)
    case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
        shapemodel.Shapes_Circle_Draw,
        shapemodel.Shapes_Filled_Circle_Draw,
        shapemodel.Shapes_Curve_Draw, shapemodel.Shapes_Polygon_Draw,
        shapemodel.Shapes_Trochoid_Tool_Draw,
        shapemodel.Shapes_Cycloid_Tool_Draw,
        shapemodel.Shapes_Parabola_Tool_Draw,
        shapemodel.Shapes_Hyperbola_Tool_Draw,
        shapemodel.Shapes_Pen_Draw, shapemodel.Shapes_Compass_Draw:
        testing.expect(t, false, "expected the Builder line draw item")
    }
}

// Draw two stable screen-space endpoint handles only for a ready visible selection.
@(test)
builder_selected_line_handles_are_static_and_visibility_gated :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    line := builder_surface_test_line(
        state, {0.3, 0.35, 0}, {0.7, 0.35, 0})
    builder_select_line(&state^.builder, line)
    vertices: [512]native.Draw_Vertex
    indices: [1536]u32
    batches: [8]native.Draw_Batch
    commands: [8]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    builder_draw_selected_line_handles(state, &encoder, &state^.builder)
    testing.expect(t, encoder.vertex_count > 0)
    before_hide := encoder.vertex_count
    state^.builder.lines[0].visible = false
    builder_draw_selected_line_handles(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, before_hide)
    state^.builder.lines[0].visible = true
    state^.builder.lines[0].state = .Constructing
    builder_draw_selected_line_handles(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, before_hide)
}

// Keep selected-line style, visibility, and deferred navigation generation-qualified.
@(test)
builder_line_inspector_emits_ordered_typed_commands :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.generation = 7
    identity: buildermodel.Line_Identity = {
        generation = 7,
        id = 3,
    }
    state^.builder.line_count = 1
    state^.builder.lines[0] = {
        identity = identity,
        color = builder_palette_color(0),
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    builder_select_line(&state^.builder, identity)
    command: Builder_Command_Request
    builder_apply_palette_choice(&state^.builder, 2, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Line_Style)
    testing.expect_value(t, command.line, identity)
    testing.expect_value(t, command.style.color, builder_palette_color(2))
    builder_style_command_result(&state^.builder, command, true)
    testing.expect(t, !state^.builder.style_draft_color_dirty)
    testing.expect_value(t, state^.builder.placement_status,
        buildermodel.Placement_Status.Line_Queued)

    builder_prepare_visibility_request(state, &state^.builder, false, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Hide_Line)
    testing.expect_value(t, command.line, identity)
    state^.builder.style_draft_brush_dirty = true
    builder_prepare_visibility_request(state, &state^.builder, true, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Line_Style)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Show_Line)
    testing.expect_value(t, state^.ui_runtime.builder.pending_line_id, identity.id)
    state^.builder.style_draft_brush_dirty = false
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Show_Line)
    builder_command_result(state, command, true)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.None)
}

// Circle style and visibility requests retain dirty drafts until FIFO admission.
@(test)
builder_circle_inspector_emits_ordered_typed_commands :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    builder_select_circle(&state^.builder, circle)
    command: Builder_Command_Request
    builder_apply_palette_choice(&state^.builder, 2, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Circle_Style)
    testing.expect_value(t, command.circle, circle)
    builder_style_command_result(&state^.builder, command, false)
    testing.expect(t, state^.builder.style_draft_color_dirty)
    builder_prepare_visibility_request(state, &state^.builder, false, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Circle_Style)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Hide_Circle)
    builder_style_command_result(&state^.builder, command, true)
    testing.expect(t, !state^.builder.style_draft_color_dirty)
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Hide_Circle)
    testing.expect_value(t, command.circle, circle)
    builder_command_result(state, command, false)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Hide_Circle)
    builder_command_result(state, command, true)
    state^.builder.circles[0].visible = false
    builder_prepare_visibility_request(state, &state^.builder, true, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Show_Circle)
    testing.expect_value(t, command.circle, circle)
    testing.expect_value(t, state^.builder.selection.circle, circle)
}

// Circle marker and stroke pulse are presentation-only and visibility-gated.
@(test)
builder_selected_circle_presentation_respects_visibility_and_motion :: proc(
    t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    builder_select_circle(&state^.builder, circle)
    state^.simulation_time = BUILDER_SELECTION_BREATH_PERIOD_SECONDS * 0.5
    record := &state^.builder.circles[0]
    testing.expect_value(t, builder_circle_display_brush_size(state, record), f32(8))
    testing.expect_value(t, record^.brush_size, f32(5))
    vertices: [512]native.Draw_Vertex
    indices: [1536]u32
    batches: [8]native.Draw_Batch
    commands: [8]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {900, 500}, {900, 500}))
    builder_draw_selected_circle_marker(state, &encoder, &state^.builder)
    testing.expect(t, encoder.vertex_count > 0)
    count := encoder.vertex_count
    state^.ui_runtime.preferences.values.interface.reduce_motion = true
    testing.expect_value(t, builder_circle_display_brush_size(state, record), f32(5))
    record^.visible = false
    builder_draw_selected_circle_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, count)
    record^.visible = true
    record^.state = .Constructing
    builder_draw_selected_circle_marker(state, &encoder, &state^.builder)
    testing.expect_value(t, encoder.vertex_count, count)
    testing.expect_value(t, builder_circle_display_brush_size(state, record), f32(5))
}

// Apply Circle breathing to its matching frame-cache item without changing geometry.
@(test)
builder_circle_frame_cache_breathes_without_changing_geometry :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    circle := builder_surface_test_circle(state)
    record := &state^.builder.circles[0]
    record^.entity = shapemodel.shape_entity_pack({
        slot = 5,
        generation = 9,
    })
    builder_select_circle(&state^.builder, circle)
    state^.simulation_time = BUILDER_SELECTION_BREATH_PERIOD_SECONDS * 0.5
    state^.shape_world.draw_cache.item_count = 1
    state^.shape_world.draw_cache.items[0] = shapemodel.Shapes_Circle_Draw{
        base = {
            kind = .Circle,
            source_index = 4,
            source_generation = 9,
            brush_size = 5,
        },
        center = record^.circle_geometry.center,
        radius = record^.circle_geometry.radius,
    }
    builder_prepare_frame_draw_cache(state)
    switch &item in &state^.shape_world.draw_cache.items[0] {
    case shapemodel.Shapes_Circle_Draw:
        testing.expect_value(t, item.brush_size, f32(8))
        testing.expect_value(t, item.center, record^.circle_geometry.center)
        testing.expect_value(t, item.radius, record^.circle_geometry.radius)
    case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
        shapemodel.Shapes_Line_Draw, shapemodel.Shapes_Filled_Circle_Draw,
        shapemodel.Shapes_Curve_Draw, shapemodel.Shapes_Polygon_Draw,
        shapemodel.Shapes_Trochoid_Tool_Draw,
        shapemodel.Shapes_Cycloid_Tool_Draw,
        shapemodel.Shapes_Parabola_Tool_Draw,
        shapemodel.Shapes_Hyperbola_Tool_Draw,
        shapemodel.Shapes_Pen_Draw, shapemodel.Shapes_Compass_Draw:
        testing.expect(t, false, "expected the Builder circle draw item")
    }
}

// Hidden selection remains editable and showable until another selection is made.
@(test)
builder_hidden_selection_retains_inspector_identity :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    hidden: buildermodel.Point_Identity = {
        generation = 5,
        id = 1,
    }
    other: buildermodel.Point_Identity = {
        generation = 5,
        id = 2,
    }
    state^.builder.generation = 5
    state^.builder.point_count = 2
    state^.builder.points[0] = {
        identity = hidden,
        position = {0.2, 0.3, 0},
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = false,
        state = .Ready,
    }
    state^.builder.points[1] = {
        identity = other,
        position = {0.7, 0.8, 0},
        visible = true,
        state = .Ready,
    }
    builder_select_point(&state^.builder, hidden)
    testing.expect_value(t, state^.builder.selected_point, hidden)
    testing.expect_value(t, builder_hit_test(state, {0, 0}), buildermodel.Selection{})
    command: Builder_Command_Request
    builder_apply_palette_choice(&state^.builder, 1, &command)
    testing.expect_value(t, command.point, hidden)
    testing.expect(t, command.style.color_set)
    state^.builder.style_draft_color_dirty = false
    builder_prepare_visibility_request(
        state, &state^.builder, true, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Show_Point)
    testing.expect_value(t, command.point, hidden)
    builder_select_point(&state^.builder, other)
    testing.expect_value(t, state^.builder.selected_point, other)
}

// Flush a selected-point style draft before applying a deferred selection change.
@(test)
builder_pending_selection_waits_for_style_admission :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    first: buildermodel.Point_Identity = {
        generation = 2,
        id = 1,
    }
    second: buildermodel.Point_Identity = {
        generation = 2,
        id = 2,
    }
    state^.builder.generation = 2
    state^.builder.selected_point = first
    state^.builder.selection = {
        kind = .Point,
        point = first,
    }
    state^.builder.style_draft_point = first
    state^.builder.style_draft_color_dirty = true
    state^.builder.style_draft_color = {20, 30, 40, 255}
    state^.builder.point_count = 2
    state^.builder.points[0] = {
        identity = first,
        state = .Ready,
        visible = true,
    }
    state^.builder.points[1] = {
        identity = second,
        state = .Ready,
        visible = true,
    }
    builder_defer_action(state, .Select_Point, {
        kind = .Point,
        point = second,
    })
    command: Builder_Command_Request
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Style)
    testing.expect_value(t, command.point, first)
    testing.expect_value(t, state^.builder.selected_point, first)
    state^.builder.style_draft_color = {90, 80, 70, 255}
    builder_style_command_result(&state^.builder, command, true)
    testing.expect(t, state^.builder.style_draft_color_dirty)
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.style.color, state^.builder.style_draft_color)
    builder_style_command_result(&state^.builder, command, true)
    testing.expect(t, !state^.builder.style_draft_color_dirty)
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, state^.builder.selected_point, second)
    testing.expect_value(t, state^.builder.style_draft_color,
        state^.builder.points[1].color)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.None)
}

// Keep a visibility intent attached to its selected point until FIFO admission.
@(test)
builder_pending_visibility_waits_for_style_admission :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    point: buildermodel.Point_Identity = {
        generation = 3,
        id = 7,
    }
    state^.builder.generation = 3
    state^.builder.selected_point = point
    state^.builder.selection = {
        kind = .Point,
        point = point,
    }
    state^.builder.style_draft_point = point
    state^.builder.style_draft_brush_dirty = true
    state^.builder.style_draft_brush_size = 9
    command: Builder_Command_Request
    builder_prepare_visibility_request(state, &state^.builder, false, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Style)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Hide_Point)
    state^.builder.style_draft_brush_dirty = false
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Hide_Point)
    testing.expect_value(t, command.point, point)
    builder_command_result(state, command, false)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.Hide_Point)
    builder_command_result(state, command, true)
    testing.expect_value(t, state^.ui_runtime.builder.pending_action,
        viewmodel.Ui_Builder_Pending_Action.None)
}

// Coalesce pointer brush changes into one command on release.
@(test)
builder_brush_drag_emits_one_release_command :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    point: buildermodel.Point_Identity = {
        generation = 1,
        id = 4,
    }
    state^.builder.generation = 1
    state^.builder.selected_point = point
    state^.builder.selection = {
        kind = .Point,
        point = point,
    }
    state^.builder.style_draft_point = point
    state^.builder.style_draft_brush_size = 8
    state^.builder.style_draft_brush_dirty = true
    state^.ui_runtime.input.press_owner = {
        active = true,
        id = BUILDER_BRUSH_SLIDER_ID,
    }
    state^.ui_runtime.builder.pending_action =
        viewmodel.Ui_Builder_Pending_Action.Hide_Point
    state^.ui_runtime.builder.pending_selection_kind = .Point
    state^.ui_runtime.builder.pending_point_generation = 1
    state^.ui_runtime.builder.pending_point_id = point.id
    command: Builder_Command_Request
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.None)
    state^.ui_runtime.input.press_owner = {}
    builder_prepare_pending_action(state, &command)
    testing.expect_value(t, command.kind, Builder_Command_Kind.Edit_Style)

    held_frame := builder_surface_test_frame({}, {}, {.Left}, {})
    held_result: Builder_Surface_Preparation = {
        brush = {
            changed = true,
            value = 8,
            sources = {.Pointer},
        },
    }
    builder_apply_brush_slider_change(state, held_frame, true, &held_result)
    testing.expect_value(t, held_result.command.kind, Builder_Command_Kind.None)
    release_frame := builder_surface_test_frame({}, {}, {}, {.Left})
    release_result: Builder_Surface_Preparation = {
        brush = {
            changed = true,
            value = 9,
            sources = {.Pointer},
        },
    }
    builder_apply_brush_slider_change(state, release_frame, true, &release_result)
    testing.expect_value(t, release_result.command.kind, Builder_Command_Kind.Edit_Style)
    testing.expect_value(t, release_result.command.point, point)
    testing.expect(t, release_result.command.style.brush_set)
    testing.expect_value(t, release_result.command.style.brush_size, f32(9))
}

// Keep the virtual Builder inspector scrollable and clipped to its fixed viewport.
@(test)
builder_inspector_scroll_moves_controls_inside_clip :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    result: Builder_Surface_Preparation = {
        layout = {
            panel = {
                x = 0,
                y = 0,
                width = 200,
                height = 100,
            },
            clip = {
                x = 0,
                y = 0,
                width = 200,
                height = 100,
            },
            tool = {
                x = 10,
                y = 20,
                width = 160,
                height = 24,
            },
            brush_row_y = 80,
            hide = {
                x = 10,
                y = 110,
                width = 70,
                height = 24,
            },
            show = {
                x = 90,
                y = 110,
                width = 70,
                height = 24,
            },
            status_y = 140,
            text_size = 16,
            scale = 1,
            content_height = 220,
        },
    }
    result.layout.palette[0] = {
        x = 10,
        y = 80,
        width = 40,
        height = 24,
    }
    frame := builder_surface_test_frame({100, 50}, {}, {}, {})
    frame.mouse_wheel_delta = -2
    builder_prepare_scroll(state, frame, true, &result)
    testing.expect(t, result.scroll.scroll_y_out > 0)
    testing.expect(t, result.scroll.scrollbar.has_scrollbar)
    testing.expect_value(t, result.layout.tool.y, f32(20))
    testing.expect_value(t,
        result.layout.palette[0].y, f32(80) - result.scroll.scroll_y_out)
    testing.expect_value(t, result.layout.panel, {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    })
    testing.expect_value(t, result.layout.clip, {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    })
}

// Release placement and scrollbar captures when the surface geometry changes.
@(test)
builder_layout_change_invalidates_capture :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.gesture_active = true
    state^.builder.placement_phase = .Held
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_PLACEMENT_PRESS_ID,
    }
    builder_reconcile_capture_layout(state, {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    }, {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    }, {
        x = 0,
        y = 0,
        width = 900,
        height = 500,
    })
    builder_reconcile_capture_layout(state, {
        x = 0,
        y = 0,
        width = 200,
        height = 150,
    }, {
        x = 0,
        y = 0,
        width = 200,
        height = 150,
    }, {
        x = 0,
        y = 0,
        width = 900,
        height = 500,
    })
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}

// Modal overlays and focus loss release Builder-owned pointer captures.
@(test)
builder_surface_modal_overlay_releases_capture :: proc(t: ^testing.T) {
    state := builder_surface_test_state_create()
    defer builder_surface_test_state_destroy(state)
    state^.builder.gesture_active = true
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_PLACEMENT_PRESS_ID,
    }
    state^.ui_runtime.context_menu.active = true
    testing.expect(t, !builder_reconcile_surface_interaction(state, true, true))
    testing.expect(t, !state^.builder.gesture_active)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)

    state^.ui_runtime.context_menu.active = false
    state^.ui_runtime.membership.active = true
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_PLACEMENT_PRESS_ID,
    }
    testing.expect(t, !builder_reconcile_surface_interaction(state, true, true))
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
}
