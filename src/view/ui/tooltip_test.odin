package ui

import input "../input"
import geometry "../../core/geometry"
import testing "core:testing"
import viewmodel "model"
import uioverlay "overlay"
import native "../native"
import theme "theme"

TOOLTIP_TEST_WINDOW :: geometry.Rectangle{
    x = 0,
    y = 0,
    width = 400,
    height = 300,
}

// tooltip_test_offer constructs one bounded offer for an animation-control owner.
tooltip_test_offer :: proc(
    local_id: u64, source: viewmodel.Ui_Tooltip_Source,
    text: string = "Restart animation") -> uioverlay.Tooltip_Offer {
    return {
        owner = semantic_test_id(.Animation_Control, local_id),
        source = source,
        anchor = {
            x = 100,
            y = 100,
            width = 24,
            height = 24,
        },
        text = text,
    }
}

// tooltip_test_frame runs one focused, unsuppressed prepare pass carrying at most one
// offer; callers override gates through `facts`, whose time is replaced by `now_seconds`.
tooltip_test_frame :: proc(
    tooltip: ^viewmodel.Ui_Tooltip_State,
    offer: Maybe(uioverlay.Tooltip_Offer),
    now_seconds: f64,
    facts: uioverlay.Tooltip_Frame_Facts = {
        window_focused = true,
    }) {
    uioverlay.tooltip_frame_begin(tooltip)
    if value, present := offer.?; present {
        uioverlay.tooltip_offer(tooltip, value)
    }
    resolved := facts
    resolved.now_seconds = now_seconds
    uioverlay.tooltip_frame_resolve(tooltip, resolved)
}

// Verify default placement prefers below, flips above near the bottom, and
// clamps horizontally.
@(test)
tooltip_place_prefers_below_and_flips_above :: proc(t: ^testing.T) {
    size: geometry.Vector2 = {80, 22}
    below := uioverlay.tooltip_place({
        x = 100,
        y = 100,
        width = 24,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW)
    testing.expect_value(t, below, {
        x = 72,
        y = 130,
        width = 80,
        height = 22,
    })

    above := uioverlay.tooltip_place({
        x = 100,
        y = 270,
        width = 24,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW)
    testing.expect_value(t, above, {
        x = 72,
        y = 242,
        width = 80,
        height = 22,
    })

    left := uioverlay.tooltip_place({
        x = 0,
        y = 100,
        width = 24,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW)
    testing.expect_value(t, left.x, uioverlay.TOOLTIP_WINDOW_MARGIN)
    right := uioverlay.tooltip_place({
        x = 390,
        y = 100,
        width = 10,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW)
    testing.expect_value(t, right.x, f32(400) - uioverlay.TOOLTIP_WINDOW_MARGIN - 80)
}

// Verify above preference and the below fallback when the preferred side cannot fit.
@(test)
tooltip_place_prefers_above_with_fallback :: proc(t: ^testing.T) {
    size: geometry.Vector2 = {80, 22}
    above := uioverlay.tooltip_place({
        x = 100,
        y = 100,
        width = 24,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW, true)
    testing.expect_value(t, above, {
        x = 72,
        y = 72,
        width = 80,
        height = 22,
    })

    below := uioverlay.tooltip_place({
        x = 100,
        y = 10,
        width = 24,
        height = 24,
    }, size, TOOLTIP_TEST_WINDOW, true)
    testing.expect_value(t, below, {
        x = 72,
        y = 40,
        width = 80,
        height = 22,
    })
}

// Verify an anchor with no room on either side clamps into the window margins.
@(test)
tooltip_place_clamps_when_neither_side_fits :: proc(t: ^testing.T) {
    window: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 60,
    }
    box := uioverlay.tooltip_place({
        x = 10,
        y = 10,
        width = 20,
        height = 40,
    }, {40, 22}, window)
    testing.expect(t, box.y >= uioverlay.TOOLTIP_WINDOW_MARGIN)
    testing.expect(t, box.y + box.height <= 60 - uioverlay.TOOLTIP_WINDOW_MARGIN)

    oversized := uioverlay.tooltip_place({
        x = 10,
        y = 10,
        width = 20,
        height = 20,
    }, {500, 22}, window)
    testing.expect_value(t, oversized.x, uioverlay.TOOLTIP_WINDOW_MARGIN)
}

// Verify preferred-side placement remains inside the window when neither side fits.
@(test)
tooltip_place_clamps_preferred_side_when_neither_fits :: proc(t: ^testing.T) {
    window: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 60,
    }
    box := uioverlay.tooltip_place({
        x = 10,
        y = 10,
        width = 20,
        height = 40,
    }, {40, 22}, window, true)
    testing.expect_value(t, box.y, f32(34))
}

// Verify placement preference is preserved from the current offer to the shown tooltip.
@(test)
tooltip_offer_preserves_placement_preference :: proc(t: ^testing.T) {
    tooltip: viewmodel.Ui_Tooltip_State
    offer := tooltip_test_offer(1, .Keyboard)
    offer.prefer_above = true
    tooltip_test_frame(&tooltip, offer, 1.0)
    testing.expect(t, tooltip.shown.prefer_above)
}

// Tooltip chrome uses the shared high shadow without changing its box or clipping.
@(test)
tooltip_panel_shadow_preserves_bounds_and_scissor :: proc(t: ^testing.T) {
    vertices: [64]native.Draw_Vertex
    indices: [256]u32
    batches: [4]native.Draw_Batch
    commands: [4]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {400, 300}, {800, 600}))
    box := uioverlay.tooltip_place({
        x = 100,
        y = 100,
        width = 24,
        height = 24,
    }, {80, 22}, TOOLTIP_TEST_WINDOW)

    uioverlay.draw_encoded_tooltip_panel(&encoder, box)
    testing.expect_value(t, vertices[20].position, {box.x, box.y})
    testing.expect_value(t, vertices[20].color, theme.UI_COMPONENT_BACKGROUND_COLOR)
    testing.expect_value(t, encoder.scissor_count, 1)
    testing.expect_value(t, encoder.statistics.scissor_overflows, u32(0))
    testing.expect_value(t, batches[0].scissor, {
        x = 0,
        y = 0,
        width = 800,
        height = 600,
    })
}

// Verify bounded text storage never splits a UTF-8 codepoint.
@(test)
tooltip_text_truncates_at_codepoint_boundary :: proc(t: ^testing.T) {
    text: [viewmodel.UI_TOOLTIP_TEXT_CAPACITY + 1]u8
    for index in 0 ..< len(text) - 2 {
        text[index] = 'a'
    }
    text[len(text) - 2] = 0xC3
    text[len(text) - 1] = 0xA9
    content: viewmodel.Ui_Tooltip_Content
    uioverlay.tooltip_copy_text(&content, string(text[:]))
    testing.expect_value(t, content.text_length, viewmodel.UI_TOOLTIP_TEXT_CAPACITY - 1)
}

// Verify pointer hover waits for the delay, then neighbours switch while warm.
@(test)
tooltip_pointer_hover_delay_and_warm_switching :: proc(t: ^testing.T) {
    tooltip: viewmodel.Ui_Tooltip_State
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Pointer), 1.0)
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Pointer), 1.49)
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Pointer), 1.5)
    testing.expect(t, tooltip.visible)

    tooltip_test_frame(&tooltip, tooltip_test_offer(2, .Pointer, "Pause"), 1.6)
    testing.expect(t, tooltip.visible)
    testing.expect_value(t,
        string(tooltip.shown.text[:tooltip.shown.text_length]), "Pause")

    tooltip_test_frame(&tooltip, nil, 1.7)
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Pointer), 2.5)
    testing.expect(t, !tooltip.visible)
}

// Verify keyboard offers show immediately and a pointer offer takes precedence.
@(test)
tooltip_keyboard_immediate_and_pointer_precedence :: proc(t: ^testing.T) {
    tooltip: viewmodel.Ui_Tooltip_State
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.0)
    testing.expect(t, tooltip.visible)

    uioverlay.tooltip_frame_begin(&tooltip)
    uioverlay.tooltip_offer(&tooltip, tooltip_test_offer(2, .Pointer, "Pause"))
    uioverlay.tooltip_offer(&tooltip, tooltip_test_offer(1, .Keyboard))
    testing.expect_value(t, tooltip.offer.source, viewmodel.Ui_Tooltip_Source.Pointer)
    testing.expect_value(t, tooltip.offer.owner, semantic_test_id(.Animation_Control, 2))
}

// Verify dismissal persists for the same owner and clears when the owner changes.
@(test)
tooltip_dismissal_persists_until_owner_changes :: proc(t: ^testing.T) {
    tooltip: viewmodel.Ui_Tooltip_State
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.0, {
        window_focused = true,
        dismiss = true,
    })
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.1)
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(2, .Keyboard), 1.2)
    testing.expect(t, tooltip.visible)

    uioverlay.tooltip_frame_begin(&tooltip)
    uioverlay.tooltip_dismiss(&tooltip, semantic_test_id(.Animation_Control, 2))
    uioverlay.tooltip_offer(&tooltip, tooltip_test_offer(2, .Pointer))
    uioverlay.tooltip_frame_resolve(&tooltip, {
        now_seconds = 1.3,
        window_focused = true,
    })
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, nil, 1.4)
    tooltip_test_frame(&tooltip, tooltip_test_offer(2, .Keyboard), 1.5)
    testing.expect(t, tooltip.visible)
}

// Verify GIF suppression and lost window focus hide an otherwise ready tooltip.
@(test)
tooltip_suppression_and_unfocused_window_hide :: proc(t: ^testing.T) {
    tooltip: viewmodel.Ui_Tooltip_State
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.0, {
        window_focused = true,
        suppressed = true,
    })
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.1, {})
    testing.expect(t, !tooltip.visible)
    tooltip_test_frame(&tooltip, tooltip_test_offer(1, .Keyboard), 1.2)
    testing.expect(t, tooltip.visible)
}

// Verify control source detection follows the routed pointer and keyboard focus rule.
@(test)
tooltip_control_source_follows_pointer_and_keyboard_focus :: proc(t: ^testing.T) {
    owner := semantic_test_id(.Animation_Control, 7)
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    focus^.window_focused = true
    focus^.logical_focus = owner
    focus^.focus_origin = .Keyboard
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.semantic_focus = focus
    testing.expect_value(t, uioverlay.tooltip_control_source(
        &runtime.input, runtime.semantic_focus, owner, 7),
        viewmodel.Ui_Tooltip_Source.Keyboard)

    focus^.focus_origin = .Pointer
    testing.expect_value(t, uioverlay.tooltip_control_source(
        &runtime.input, runtime.semantic_focus, owner, 7),
        viewmodel.Ui_Tooltip_Source.None)

    runtime.input.interaction_frame.pointer_target = {
        kind = .Control,
        id = 7,
    }
    testing.expect_value(t, uioverlay.tooltip_control_source(
        &runtime.input, runtime.semantic_focus, owner, 7),
        viewmodel.Ui_Tooltip_Source.Pointer)
}

// Verify only an Escape press requests tooltip dismissal.
@(test)
tooltip_escape_press_requests_dismissal :: proc(t: ^testing.T) {
    events := [?]input.Input_Event{{
        kind = .Release,
        key = .Escape,
    }}
    testing.expect(t, !uioverlay.tooltip_escape_pressed({
        events = events[:],
    }))
    events[0].kind = .Press
    testing.expect(t, uioverlay.tooltip_escape_pressed({
        events = events[:],
    }))
}
