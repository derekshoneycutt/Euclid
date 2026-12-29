#+test
package ui

import viewmodel "model"
import geometry "../../core/geometry"
import input "../input"
import core "../../core"
import testing "core:testing"
import theme "theme"
import uiwidgets "widgets"
import uisemantics "semantics"
import uiaccordion "layout/accordion"
import uisettings "settings"

// accordion_transition_test_context supplies a fixed full-height panel and injected time.
accordion_transition_test_context :: proc(
    transition: ^viewmodel.Ui_Accordion_Transition) -> uiaccordion.Accordion_Context {
    return {
        panel = {
            x = 10,
            y = 20,
            width = 300,
            height = 700,
        },
        transition = transition,
    }
}

// Check one transition frame's pane extent, old-content mask, and reveal edge.
accordion_transition_frame_test :: proc(
    t: ^testing.T, layout: uiaccordion.Accordion_Layout,
    height: f32, milliseconds: f64) {
    testing.expect_value(t, layout.content.height, height)
    testing.expect_value(t,
        layout.contents[int(viewmodel.Ui_Accordion_Section.Library)].height, height)
    testing.expect_value(t,
        layout.clips[int(viewmodel.Ui_Accordion_Section.Library)].height, f32(0))
    incoming := layout.clips[int(viewmodel.Ui_Accordion_Section.Settings)]
    testing.expect_value(t, incoming.y + incoming.height,
        layout.content.y + layout.content.height)
    testing.expect_value(t, incoming.height > 0, milliseconds > 0)
}

// The incoming pane reveals upward over an opaque background hiding old content.
@(test)
accordion_transition_reveals_from_bottom_and_finishes_at_180_ms :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    initial := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    height := initial.content.height
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, transition.running)
    previous := f32(0)
    test_milliseconds: []f64 = {20, 40, 70, 100, 140, 160, 179, 180, 200}
    for milliseconds in test_milliseconds {
        ctx.mouse_input.sample_time_seconds = milliseconds / 1000
        layout := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
        testing.expect_value(t, transition.running, milliseconds < 180)
        testing.expect(t, transition.reveal_fraction >= previous)
        previous = transition.reveal_fraction
        accordion_transition_frame_test(t, layout, height, milliseconds)
    }
    testing.expect(t, !transition.running)
    testing.expect_value(t, transition.heights[
        int(viewmodel.Ui_Accordion_Section.Settings)], height)
    endpoint := uiaccordion.accordion_layout(ctx.panel, sections, .Settings)
    testing.expect_value(t,
        transition.contents[int(viewmodel.Ui_Accordion_Section.Settings)],
        geometry.Rectangle(endpoint.content))
}

// The incoming title moves with the body edge while bounds and tabs stay fixed.
@(test)
accordion_transition_moves_header_over_settled_title :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    initial := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    start := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, start.show_settled_header)
    testing.expect_value(t, start.settled_header_section,
        viewmodel.Ui_Accordion_Section.Library)
    testing.expect_value(t, start.header.y,
        start.content.y + start.content.height - start.header.height)
    testing.expect_value(t, start.tabs, initial.tabs)
    testing.expect_value(t, start.content, initial.content)
    testing.expect_value(t, start.clips[
        int(viewmodel.Ui_Accordion_Section.Settings)].height, f32(0))

    ctx.mouse_input.sample_time_seconds = 0.09
    middle := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    clip := middle.clips[int(viewmodel.Ui_Accordion_Section.Settings)]
    testing.expect(t, clip.height > 0 && clip.height < middle.content.height)
    testing.expect_value(t, middle.header.y + middle.header.height, clip.y)
    testing.expect_value(t, middle.settled_header_section,
        viewmodel.Ui_Accordion_Section.Library)
    testing.expect_value(t, middle.content, initial.content)

    ctx.mouse_input.sample_time_seconds = uiaccordion.ACCORDION_TRANSITION_SECONDS
    settled := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, !settled.show_settled_header)
    testing.expect_value(t, settled.header.y, settled.settled_header.y)
    testing.expect_value(t, settled.settled_header_section,
        viewmodel.Ui_Accordion_Section.Settings)
    testing.expect_value(t, settled.tabs, initial.tabs)
    testing.expect_value(t, settled.content, initial.content)
}

// Rapid switches discard old pane clips rather than retaining partial content.
@(test)
accordion_transition_retargets_one_opaque_background :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_portrait_sections("")
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .View)
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    ctx.mouse_input.sample_time_seconds = 0.03
    before := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    after := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect_value(t, after.settled_header_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect(t, after.show_settled_header)
    testing.expect_value(t, after.header.y,
        after.content.y + after.content.height - after.header.height)
    testing.expect_value(t, before.tabs, after.tabs)
    testing.expect_value(t,
        after.clips[int(viewmodel.Ui_Accordion_Section.Library)].height,
        f32(0))
    testing.expect_value(t,
        after.clips[int(viewmodel.Ui_Accordion_Section.Settings)].height,
        f32(0))
    ctx.mouse_input.sample_time_seconds = 0.05
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    ctx.mouse_input.sample_time_seconds = 0.07
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .View)
    testing.expect_value(t,
        transition.heights[int(viewmodel.Ui_Accordion_Section.Library)], f32(0))
    testing.expect_value(t,
        transition.heights[int(viewmodel.Ui_Accordion_Section.Settings)], f32(0))
    ctx.mouse_input.sample_time_seconds = 0.07 + uiaccordion.ACCORDION_TRANSITION_SECONDS
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .View)
    testing.expect(t, !transition.running)
    testing.expect_value(t, transition.settled_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect_value(t, transition.heights[int(viewmodel.Ui_Accordion_Section.View)],
        before.content.height)
}

// Same-section activation does not reset the clock or prolong an in-flight transition.
@(test)
accordion_transition_selected_section_is_not_restarted :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    ctx.mouse_input.sample_time_seconds = 1
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    ctx.mouse_input.sample_time_seconds = 1.07
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    testing.expect_value(t, transition.start_seconds, f64(1))
    ctx.mouse_input.sample_time_seconds = 1 + uiaccordion.ACCORDION_TRANSITION_SECONDS
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    testing.expect(t, !transition.running)
}

// Geometry changes and reduced motion settle the selected panel without reflow animation.
@(test)
accordion_transition_settles_for_geometry_and_policy_changes :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    ctx.panel.width += 1
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, !transition.running)
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    ctx.reduce_motion = true
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    testing.expect(t, !transition.running)
    testing.expect_value(t,
        transition.heights[int(viewmodel.Ui_Accordion_Section.Settings)], f32(0))
    ctx.reduce_motion = false
    _ = uiaccordion.accordion_transition_layout(
        ctx, uiaccordion.accordion_portrait_sections(""), .View)
    testing.expect(t, !transition.running)
    ctx.panel.height = 0
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect_value(t, transition.heights, [4]f32{})
}

// Selection bar slides over 180 ms and redirects from its live mid-slide x.
@(test)
accordion_selection_indicator_slides_and_retargets_smoothly :: proc(t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    initial := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    slot_0 := uiaccordion.accordion_tab_indicator_rect(initial.tabs[0], 1)
    slot_1 := uiaccordion.accordion_tab_indicator_rect(initial.tabs[1], 1)
    slot_2 := uiaccordion.accordion_tab_indicator_rect(initial.tabs[2], 1)
    testing.expect_value(t, initial.selection_indicator, slot_0)

    start := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect_value(t, start.selection_indicator, slot_0)
    ctx.mouse_input.sample_time_seconds = 0.04
    early := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    ctx.mouse_input.sample_time_seconds = 0.09
    mid := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, early.selection_indicator.x > slot_0.x)
    testing.expect(t, mid.selection_indicator.x > early.selection_indicator.x)
    testing.expect(t, mid.selection_indicator.x < slot_2.x)

    retargeted := uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    testing.expect_value(t,
        retargeted.selection_indicator.x, mid.selection_indicator.x)
    ctx.mouse_input.sample_time_seconds = 0.15
    toward_mid_tab := uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    testing.expect(t, toward_mid_tab.selection_indicator.x < mid.selection_indicator.x)
    testing.expect(t, toward_mid_tab.selection_indicator.x > slot_1.x)
    ctx.mouse_input.sample_time_seconds = 0.09 + uiaccordion.ACCORDION_TRANSITION_SECONDS
    settled := uiaccordion.accordion_transition_layout(ctx, sections, .Save_Gif)
    testing.expect_value(t, settled.selection_indicator, slot_1)
}

// Reduced motion, panel resize, and mode switches snap the selection bar immediately.
@(test)
accordion_selection_indicator_snaps_on_reduce_motion_and_reflow :: proc(
    t: ^testing.T) {
    transition: viewmodel.Ui_Accordion_Transition
    ctx := accordion_transition_test_context(&transition)
    sections := uiaccordion.accordion_landscape_sections()
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    ctx.reduce_motion = true
    snapped := uiaccordion.accordion_transition_layout(ctx, sections, .Settings)
    testing.expect(t, !transition.running)
    testing.expect_value(t, snapped.selection_indicator,
        uiaccordion.accordion_tab_indicator_rect(snapped.tabs[2], 1))

    ctx.reduce_motion = false
    ctx.mouse_input.sample_time_seconds = 1.0
    _ = uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    ctx.mouse_input.sample_time_seconds = 1.05
    sliding := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    testing.expect(t, sliding.selection_indicator.x >
        uiaccordion.accordion_tab_indicator_rect(sliding.tabs[0], 1).x)
    ctx.panel.width += 12
    resized := uiaccordion.accordion_transition_layout(ctx, sections, .Library)
    testing.expect(t, !transition.running)
    testing.expect_value(t, resized.selection_indicator,
        uiaccordion.accordion_tab_indicator_rect(resized.tabs[0], 1))

    portrait := uiaccordion.accordion_portrait_sections("")
    mode_switched := uiaccordion.accordion_transition_layout(
        ctx, portrait, .Save_Gif)
    testing.expect(t, !transition.running)
    testing.expect_value(t, mode_switched.selection_indicator,
        uiaccordion.accordion_tab_indicator_rect(mode_switched.tabs[2], 1))
}

// Either user intent or platform policy disables only interface animation.
@(test)
accordion_reduced_motion_policy_is_an_or :: proc(t: ^testing.T) {
    runtime := new(viewmodel.Euclid_Ui_Runtime_State, context.allocator)
    defer free(runtime, context.allocator)
    testing.expect(t, !uiaccordion.ui_reduced_motion(
        runtime^.preferences.values.interface.reduce_motion,
        runtime^.platform_reduce_motion))
    runtime^.preferences.values.interface.reduce_motion = true
    testing.expect(t, uiaccordion.ui_reduced_motion(
        runtime^.preferences.values.interface.reduce_motion,
        runtime^.platform_reduce_motion))
    runtime^.preferences.values.interface.reduce_motion = false
    runtime^.platform_reduce_motion = true
    testing.expect(t, uiaccordion.ui_reduced_motion(
        runtime^.preferences.values.interface.reduce_motion,
        runtime^.platform_reduce_motion))
    testing.expect(t,
        !runtime^.playback.simulation_paused &&
        !runtime^.playback.animation_policy_paused)
}

// Pointer edges and wheel cannot reach full-size controls behind an unrevealed clip.
@(test)
accordion_child_input_is_clipped_without_discarding_keyboard :: proc(t: ^testing.T) {
    runtime := new(viewmodel.Euclid_Ui_Runtime_State, context.allocator)
    defer free(runtime, context.allocator)
    runtime^.layout.active_accordion_section = .Library
    ctx := accordion_transition_test_context(&runtime^.layout.accordion_transition)
    _ = uiaccordion.accordion_transition_layout(
        ctx, uiaccordion.accordion_landscape_sections(), .Library)
    clip_index := int(viewmodel.Ui_Accordion_Section.Library)
    runtime^.layout.accordion_transition.clips[clip_index].height = 10
    clip := uiaccordion.accordion_content_clip(&runtime^.layout, .Library)
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = .Tab,
    }}
    frame: input.Input_Frame = {
        mouse_position = {
            x = clip.x + 1,
            y = clip.y + 20,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
        mouse_wheel_delta = 1,
        events = events[:],
    }
    hidden := ui_clip_accordion_child_frame(runtime, frame)
    testing.expect(t, !uiwidgets.input_frame_left_pressed(hidden))
    testing.expect_value(t, hidden.mouse_wheel_delta, f32(0))
    testing.expect_value(t, hidden.events[0].key, input.Input_Key.Tab)
    testing.expect(t, hidden.mouse_position.x < 0 && hidden.mouse_position.y < 0)
    frame.mouse_position.y = clip.y + 5
    shown := ui_clip_accordion_child_frame(runtime, frame)
    testing.expect(t, uiwidgets.input_frame_left_pressed(shown))
    testing.expect_value(t, shown.mouse_wheel_delta, f32(1))
    runtime^.layout.accordion_transition.clips[clip_index].height = 0
    testing.expect(t,
        !ui_accordion_pointer_is_revealed(&runtime^.layout, .Library, {clip.x, clip.y}))
}

// Releasing outside a reveal cancels child capture without admitting a hidden activation.
@(test)
accordion_hidden_release_cancels_only_child_capture :: proc(t: ^testing.T) {
    runtime := new(viewmodel.Euclid_Ui_Runtime_State, context.allocator)
    defer free(runtime, context.allocator)
    runtime^.layout.active_accordion_section = .Library
    ctx := accordion_transition_test_context(&runtime^.layout.accordion_transition)
    _ = uiaccordion.accordion_transition_layout(
        ctx, uiaccordion.accordion_landscape_sections(), .Library)
    runtime^.layout.accordion_transition.clips[
        int(viewmodel.Ui_Accordion_Section.Library)] = {}
    runtime^.input.press_owner = {
        active = true,
        kind = .Checkbox,
        id = 4006,
    }
    frame: input.Input_Frame = {
        mouse_released = {.Left},
    }
    released := ui_clip_accordion_child_frame(runtime, frame)
    testing.expect(t, !runtime^.input.press_owner.active)
    testing.expect(t, !uiwidgets.input_frame_left_released(released))
    runtime^.input.press_owner = {
        active = true,
        kind = .Splitter,
        id = 1,
    }
    _ = ui_clip_accordion_child_frame(runtime, frame)
    testing.expect(t, runtime^.input.press_owner.active)
}

// Outgoing controls neither consume queued actions nor publish operable semantics.
@(test)
accordion_visual_checkbox_preserves_actions_and_press_ownership :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    id := uisemantics.semantic_control_id(.Settings_Control, 4006)
    semantic^.commands[0] = {
        target = id,
        kind = .Toggle,
    }
    semantic^.command_count = 1
    owner: viewmodel.Ui_Press_Owner_State = {
        active = true,
        kind = .Checkbox,
        id = 4006,
    }
    before := owner
    params: uiwidgets.Checkbox_Params = {
        id = 4006,
        rect = {
            x = 0,
            y = 0,
            width = 20,
            height = 20,
        },
        enabled = true,
        interaction_enabled = true,
        semantic_focus = semantic,
        semantic_domain = .Settings_Control,
        semantic_clip = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        mouse = {
            mouse_released = {.Left},
            mouse_position = {
                x = 5,
                y = 5,
            },
        },
    }
    drawn := uiwidgets.prepare_checkbox(params, &owner, false)
    testing.expect(t, !drawn.toggled && !drawn.checked_out)
    testing.expect_value(t, owner, before)
    testing.expect_value(t,
        uisemantics.semantic_staging_snapshot(semantic)^.node_count, 0)
    testing.expect(t, uisemantics.semantic_command_requested(semantic, id, .Toggle))
}

// Partial semantic bounds share the reveal, while wholly hidden children cannot focus.
@(test)
accordion_semantic_children_respect_the_selected_reveal :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    semantic^.staging_accordion_clip_set = true
    semantic^.staging_accordion_clip = {
        x = 0,
        y = 0,
        width = 100,
        height = 10,
    }
    for index in 0..<2 {
        testing.expect_value(t, uisemantics.semantic_register_control(semantic, {
            id = uisemantics.semantic_control_id(.Settings_Control, 4006 + index),
            role = .Checkbox,
            states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
            actions = {.Focus},
            region = .Accordion_Content,
            bounds = {
                x = 0,
                y = f32(index * 20),
                width = 20,
                height = 20,
            },
            clip_bounds = {
                x = 0,
                y = 0,
                width = 100,
                height = 100,
            },
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    snapshot := uisemantics.semantic_staging_snapshot(semantic)
    testing.expect_value(t, snapshot^.nodes[0].clip_bounds, {
        x = 0,
        y = 0,
        width = 100,
        height = 10,
    })
    testing.expect(t, uisemantics.semantic_node_is_tab_stop(snapshot^.nodes[0]))
    testing.expect(t, !uisemantics.semantic_node_is_focus_candidate(snapshot^.nodes[1]))
    testing.expect(t, .Visible not_in snapshot^.nodes[1].states)
}

// Short Settings viewports retain scroll and reveal the new row through keyboard paging.
// Queue one Settings page-scroll command in the semantic test snapshot.
accordion_settings_scroll_page_command :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    semantic: ^viewmodel.Ui_Semantic_Focus_State) {
    state^.ui_runtime.semantic_focus = semantic
    testing.expect(t, uisemantics.semantic_begin(semantic))
    semantic^.commands[0] = {
        target = uisemantics.semantic_control_id(.Settings_Control, 6102),
        kind = .Scroll_Page,
        amount = 1,
    }
    semantic^.command_count = 1
}

// Short Settings viewports retain scroll and reveal the new row through keyboard paging.
@(test)
accordion_settings_scroll_is_retained_and_visual_preparation_is_pure :: proc(
    t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    accordion_settings_scroll_page_command(t, state, semantic)
    command, amount := uisemantics.semantic_command_for_event(nil, {
        role = .Panel,
        actions = {.Scroll},
    }, {
        kind = .Press,
        key = .Page_Down,
    })
    testing.expect_value(t, command, viewmodel.Ui_Focus_Command_Kind.Scroll_Page)
    testing.expect_value(t, amount, i32(1))
    panel: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 600,
        height = 290,
    }
    ctx: uisettings.Settings_View_Context = {
        panel = panel,
        settings_panel = &state^.ui_runtime.settings_panel,
        press_owner = &state^.ui_runtime.input.press_owner,
        semantic_focus = semantic,
    }
    visual := uisettings.prepare_settings_scroll(ctx, false)
    testing.expect(t, visual.scrollbar.has_scrollbar)
    testing.expect_value(t, state^.ui_runtime.settings_panel.scroll_y, f32(0))
    testing.expect_value(t,
        uisemantics.semantic_staging_snapshot(semantic)^.node_count, 0)
    selected := uisettings.prepare_settings_scroll(ctx, true)
    testing.expect(t, selected.scroll_y_out > 0)
    testing.expect(t, selected.scroll_y_out <= selected.maximum)
    rows := uisettings.settings_view_layout_rows({
        x = theme.SETTINGS_PANEL_INSET,
        y = theme.SETTINGS_HEADER_TOP_OFFSET - selected.scroll_y_out,
        width = panel.width - theme.SETTINGS_PANEL_INSET * 2,
        height = panel.height - theme.SETTINGS_HEADER_TOP_OFFSET,
    })
    testing.expect(t, rows.particles_header_y < panel.height)
    retained := uisettings.prepare_settings_scroll(ctx, false)
    testing.expect_value(t, retained.scroll_y_out, selected.scroll_y_out)
    testing.expect_value(t,
        state^.ui_runtime.settings_panel.scroll_y, selected.scroll_y_out)
}

// Each independent platform accessibility request reserves its own Settings notice row.
@(test)
accordion_settings_system_notice_reserves_one_row :: proc(t: ^testing.T) {
    with_notice := uisettings.settings_scroll_content_height(true)
    without_notice := uisettings.settings_scroll_content_height(false)
    testing.expect_value(t, with_notice - without_notice,
        f32(theme.SETTINGS_TOGGLE_ROW_GAP))
    contrast_notice := uisettings.settings_scroll_content_height(false, true)
    both_notices := uisettings.settings_scroll_content_height(true, true)
    testing.expect_value(t, contrast_notice - without_notice,
        f32(theme.SETTINGS_TOGGLE_ROW_GAP))
    testing.expect_value(t, both_notices - without_notice,
        f32(2 * theme.SETTINGS_TOGGLE_ROW_GAP))
}
