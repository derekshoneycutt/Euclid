#+test
package ui

import color "../../core/color"
import viewmodel "model"
import preferencesmodel "../preferences/model"
import capturemodel "../capture/model"
import viewmessages "../messages"
import geometry "../../core/geometry"
import bridgemodel "../../bridge/model"
import dynviewmodel "../../dynview/model"
import testing "core:testing"
import app_core "../../core"
import contentdata "../../core/content"
import app_dynview "../../dynview"
import setting_model "../../settings"
import termhist "../../terminal/history"
import input "../input"
import worldmodel "../world/model"
import theme "theme"
import uiwidgets "widgets"
import uisemantics "semantics"
import uiregions "layout/regions"
import uisettings "settings"
import uigif "gif"
import uiaccordion "layout/accordion"
import uianimation "animation"
import uilibrary "library"
import uiterminal "terminal"
import uisplitter "layout/splitter"
import uipresentation "presentation"
import native "../native"
import portable "../../accessibility"

// make_baseline_layout_state builds only the default landscape layout component.
make_baseline_layout_state :: proc() -> viewmodel.Ui_Layout_State {
    return {
        window = {
            width = viewmodel.WINDOW_WIDTH,
            height = viewmodel.WINDOW_HEIGHT,
        },
        vertical_split_x = worldmodel.VIEW_WIDTH,
        horizontal_split_y = worldmodel.VIEW_HEIGHT,
        ui_regions = uiregions.compute_ui_regions(
            .Landscape, viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
            worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT),
    }
}

// ui_test_shadow_vertex_count counts vertices emitted by the shared shadow tint.
ui_test_shadow_vertex_count :: proc(vertices: []native.Draw_Vertex) -> int {
    count := 0
    for vertex in vertices {
        if vertex.color[0] == theme.UI_SHADOW_TINT[0] &&
            vertex.color[1] == theme.UI_SHADOW_TINT[1] &&
            vertex.color[2] == theme.UI_SHADOW_TINT[2] {
            count += 1
        }
    }
    return count
}

// ui_test_shadow_origin_present locates a panel's zero-alpha contact origin.
ui_test_shadow_origin_present :: proc(
    vertices: []native.Draw_Vertex, panel: geometry.Rectangle) -> bool {
    origin: geometry.Vector2 = {panel.x, panel.y}
    for vertex in vertices {
        if vertex.color[0] == theme.UI_SHADOW_TINT[0] &&
            vertex.color[1] == theme.UI_SHADOW_TINT[1] &&
            vertex.color[2] == theme.UI_SHADOW_TINT[2] &&
            vertex.color[3] == 0 &&
            vertex.position == origin {
            return true
        }
    }
    return false
}

// Verify logical elevation presets increase together and low support fits gutters.
@(test)
ui_shadow_presets_form_ordered_family_with_bounded_low_support :: proc(
    t: ^testing.T) {
    low := theme.UI_ELEVATION_LOW
    medium := theme.UI_ELEVATION_MEDIUM
    high := theme.UI_ELEVATION_HIGH
    low_distance := low.cast_offset.x * low.cast_offset.x +
        low.cast_offset.y * low.cast_offset.y
    medium_distance := medium.cast_offset.x * medium.cast_offset.x +
        medium.cast_offset.y * medium.cast_offset.y
    high_distance := high.cast_offset.x * high.cast_offset.x +
        high.cast_offset.y * high.cast_offset.y
    testing.expect(t, low_distance < medium_distance)
    testing.expect(t, medium_distance < high_distance)
    testing.expect(t, low.feather < medium.feather)
    testing.expect(t, medium.feather < high.feather)
    low_outer_expansion := low.feather +
        min(low.contact_offset.x, low.contact_offset.y) * 0.5
    testing.expect(t,
        low.cast_offset.x + low_outer_expansion <= theme.TREE_PANEL_PADDING)
    testing.expect(t,
        low.cast_offset.y + low_outer_expansion <= theme.TREE_PANEL_PADDING)
}

// Verify shadow vertices remain logical pixels while physical scissors scale.
@(test)
ui_shadow_geometry_uses_logical_pixels_at_multiple_scales :: proc(t: ^testing.T) {
    vertices: [64]native.Draw_Vertex
    indices: [256]u32
    batches: [2]native.Draw_Batch
    commands: [2]native.Draw_Command
    encoder: native.Draw_Encoder
    physical_extents: [2][2]u32 = {{100, 100}, {200, 200}}
    expected_scissors: [2]native.Draw_Scissor = {
        {
            x = 1,
            y = 2,
            width = 11,
            height = 12,
        },
        {
            x = 2,
            y = 4,
            width = 22,
            height = 24,
        },
    }
    logical_positions: [native.DRAW_SHADOW_VERTEX_COUNT]geometry.Vector2
    for physical_extent, scale_index in physical_extents {
        testing.expect(t, native.draw_encoder_begin(&encoder, {
            vertices = vertices[:],
            indices = indices[:],
            batches = batches[:],
            commands = commands[:],
            custom = nil,
        }, {100, 100}, physical_extent))
        testing.expect(t, native.draw_encoder_push_scissor(&encoder, {
            x = 1.25,
            y = 2.25,
            width = 10.5,
            height = 11.5,
        }))
        testing.expect(t, uiwidgets.surface_shadow_draw(&encoder, {
            x = 10.25,
            y = 20.5,
            width = 30.5,
            height = 18.25,
        }, .Low))
        testing.expect_value(t, encoder.vertex_count, native.DRAW_SHADOW_VERTEX_COUNT)
        testing.expect_value(t, encoder.index_count, native.DRAW_SHADOW_INDEX_COUNT)
        testing.expect_value(t, batches[0].scissor, expected_scissors[scale_index])
        for vertex, index in vertices[:encoder.vertex_count] {
            if scale_index == 0 {
                logical_positions[index] = vertex.position
            } else {
                testing.expect_value(t, vertex.position, logical_positions[index])
            }
        }
        testing.expect(t, native.draw_encoder_pop_scissor(&encoder))
        testing.expect_value(t, encoder.scissor_count, 1)
    }
}

// ui_test_docked_shadow_mode verifies each layout's intended shadow owners.
ui_test_docked_shadow_mode :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    mode: viewmodel.Ui_Layout_Mode) {
    controls: Ui_Control_Preparation
    vertices: [256]native.Draw_Vertex
    indices: [512]u32
    batches: [8]native.Draw_Batch
    commands: [8]native.Draw_Command
    encoder: native.Draw_Encoder
    layout := state^.ui_runtime.layout
    layout.current_layout_mode = mode
    layout.ui_regions = uiregions.compute_ui_regions(
        mode, f32(layout.window.width), f32(layout.window.height), 640, 360)
    state^.ui_runtime.layout = layout
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {f32(layout.window.width), f32(layout.window.height)},
        {u32(layout.window.width), u32(layout.window.height)}))
    draw_encoded_panel_geometry(state, &encoder, &controls, {})
    regions := layout.ui_regions
    ui_test_assert_docked_shadows(t, vertices[:encoder.vertex_count],
        regions.text_rect, regions.accordion_rect,
        mode == .Landscape && state^.julia_interface != nil)
    testing.expect_value(t, encoder.scissor_count, 1)
}

// Verify docked shadow ownership and count for one resolved layout.
ui_test_assert_docked_shadows :: proc(
    t: ^testing.T, vertices: []native.Draw_Vertex,
    text_rect: geometry.Rectangle,
    accordion_rect: geometry.Rectangle, separate_surface_visible: bool) {
    shadow_count := 20
    if separate_surface_visible {
        shadow_count = 40
        testing.expect(t, ui_test_shadow_origin_present(vertices, text_rect))
    } else {
        testing.expect(t, !ui_test_shadow_origin_present(vertices, text_rect))
    }
    testing.expect_value(t,
        ui_test_shadow_vertex_count(vertices), shadow_count)
    testing.expect(t, ui_test_shadow_origin_present(
        vertices, accordion_rect))
}

// Count encoded vertices by their resolved paint color.
ui_test_count_color_vertices :: proc(
    vertices: []native.Draw_Vertex, target: color.Color_RGBA8) -> int {
    count := 0
    for vertex in vertices {
        if vertex.color == target {
            count += 1
        }
    }
    return count
}

// Locate one encoded paint vertex at a logical position.
ui_test_has_color_at :: proc(
    vertices: []native.Draw_Vertex, position: geometry.Vector2,
    target: color.Color_RGBA8) -> bool {
    for vertex in vertices {
        if vertex.position == position && vertex.color == target {
            return true
        }
    }
    return false
}

// Build representative navigation paint, including an error badge and hover.
accordion_navigation_test_controls :: proc() -> Ui_Control_Preparation {
    controls: Ui_Control_Preparation
    controls.accordion.sections = {
        items = {
            {
                section = .Library,
                label = "Library",
            },
            {
                section = .Save_Gif,
                label = "Sharing",
                error_indicator = true,
            },
            {
                section = .Settings,
                label = "Settings",
            },
            {},
        },
        count = 3,
    }
    controls.accordion.layout.selected = .Library
    for index in 0..<3 {
        controls.accordion.layout.tabs[index] = {
            x = f32(index * 36),
            y = 100,
            width = 36,
            height = 36,
        }
    }
    controls.accordion.layout.selection_indicator =
        uiaccordion.accordion_tab_indicator_rect(controls.accordion.layout.tabs[0], 1)
    controls.accordion.tabs[1].hovered = true
    return controls
}

// Assert tab surface, hover, selection, and status colors from one encoded frame.
accordion_navigation_assert_encoded :: proc(
    t: ^testing.T, vertices: []native.Draw_Vertex, increased: bool) {
    testing.expect(t, ui_test_count_color_vertices(
        vertices, theme.UI_COMPONENT_BACKGROUND_COLOR) >= 12)
    testing.expect(t, ui_test_count_color_vertices(vertices, theme.UI_HOVER_COLOR) >= 4)
    testing.expect(t, ui_test_count_color_vertices(
        vertices, theme.UI_BORDER_COLOR) > 0)
    testing.expect_value(t, ui_test_count_color_vertices(
        vertices, theme.appearance_color(increased, .Control_Border)), 0)
    testing.expect(t, ui_test_count_color_vertices(
        vertices, theme.appearance_color(increased, .Text)) > 0)
    testing.expect(t, ui_test_count_color_vertices(
        vertices, theme.appearance_color(increased, .Error_Text)) > 0)
    testing.expect(t, ui_test_has_color_at(
        vertices, {0, 100}, theme.UI_COMPONENT_BACKGROUND_COLOR))
    testing.expect(t, ui_test_has_color_at(vertices, {0, 100}, theme.UI_BORDER_COLOR))
    testing.expect(t, !ui_test_has_color_at(vertices, {36, 100}, theme.UI_BORDER_COLOR))
    testing.expect(t, ui_test_has_color_at(vertices, {108, 136}, theme.UI_BORDER_COLOR))
    testing.expect(t, ui_test_has_color_at(
        vertices, {4, 104}, theme.appearance_color(increased, .Text)))
    testing.expect(t, ui_test_has_color_at(
        vertices, {200, 200}, worldmodel.BACKGROUND_COLOR))
}

// Verify emitted navigation surfaces and icon paint in one contrast mode.
accordion_navigation_test_mode :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    controls: ^Ui_Control_Preparation, increased: bool) {
    fake_texture: u8
    icon_atlas: native.Ui_Icon_Atlas = {
        texture = {
            handle = &fake_texture,
            width = 256,
            height = 256,
        },
        ready = true,
    }
    vertices: [512]native.Draw_Vertex
    indices: [1024]u32
    batches: [32]native.Draw_Batch
    commands: [32]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {256, 256}, {256, 256}))
    theme.prepare_draw_colors(&encoder, increased)
    draw_encoded_accordion_tabs(
        state, &encoder, controls^.accordion.layout, controls, icon_atlas)
    draw_encoded_accordion_header_surface(&encoder, {
        x = 200,
        y = 200,
        width = 100,
        height = 32,
    }, 1)
    accordion_navigation_assert_encoded(t, vertices[:encoder.vertex_count], increased)
}

// Tab and title surfaces use adaptive essential cues in either contrast mode.
@(test)
accordion_navigation_encodes_palette_roles :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.ui_runtime.layout.accordion_transition.scale = 1
    controls := accordion_navigation_test_controls()
    modes := [?]bool{false, true}
    for increased in modes {
        accordion_navigation_test_mode(t, state, &controls, increased)
    }
}

// Keep the inset selection stripe clear of the two keyboard focus outlines and badge.
@(test)
accordion_tab_marker_clears_focus_and_status_badge :: proc(t: ^testing.T) {
    tab: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 96,
        height = theme.ACCORDION_TAB_BAR_HEIGHT,
    }
    percent := theme.CONTROL_SIZE_MIN_PERCENT
    for percent <= theme.CONTROL_SIZE_MAX_PERCENT {
        scale := theme.ui_control_size_scale(percent)
        marker := uiaccordion.accordion_tab_indicator_rect(tab, scale)
        focus_inner_end := tab.y + 3 * scale
        badge_center, badge_radius :=
            uiaccordion.accordion_tab_badge_geometry(tab, scale)
        testing.expect(t, marker.y > focus_inner_end)
        testing.expect(t, marker.y + marker.height <
            badge_center.y - badge_radius)
        percent += theme.CONTROL_SIZE_STEP_PERCENT
    }
}

// Find the last vertex index matching an exact position and color, or -1.
ui_test_last_vertex_index :: proc(
    vertices: []native.Draw_Vertex, position: geometry.Vector2,
    target: color.Color_RGBA8) -> int {
    found := -1
    for vertex, index in vertices {
        if vertex.position == position && vertex.color == target {
            found = index
        }
    }
    return found
}

// Ensure a sliding selection indicator paints after neighboring tab hover surfaces.
@(test)
accordion_sliding_selection_indicator_draws_over_hovered_neighbor :: proc(
    t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.ui_runtime.layout.accordion_transition.scale = 1
    controls := accordion_navigation_test_controls()
    controls.accordion.layout.selection_indicator.x = 22
    fake_texture: u8
    icon_atlas: native.Ui_Icon_Atlas = {
        texture = {
            handle = &fake_texture,
            width = 256,
            height = 256,
        },
        ready = true,
    }
    vertices: [512]native.Draw_Vertex
    indices: [1024]u32
    batches: [32]native.Draw_Batch
    commands: [32]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
    }, {256, 256}, {256, 256}))
    theme.prepare_draw_colors(&encoder, false)
    draw_encoded_accordion_tabs(
        state, &encoder, controls.accordion.layout, &controls, icon_atlas)
    emitted := vertices[:encoder.vertex_count]
    hover_index := ui_test_last_vertex_index(
        emitted, {36, 100}, theme.UI_HOVER_COLOR)
    indicator_index := ui_test_last_vertex_index(
        emitted, {50, 104}, theme.appearance_color(false, .Text))
    testing.expect(t, hover_index >= 0)
    testing.expect(t, indicator_index > hover_index)
}

// Verify landscape adds one View shadow and both layouts elevate the accordion once.
@(test)
ui_docked_panel_shadows_match_surface_ownership :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    state^.julia_interface = &ji
    state^.ui_runtime.layout = make_baseline_layout_state()
    ui_test_docked_shadow_mode(t, state, .Landscape)
    ui_test_docked_shadow_mode(t, state, .Portrait)
    state^.julia_interface = nil
    ui_test_docked_shadow_mode(t, state, .Landscape)
}

// ui_test_update_splitters binds a composed fixture to the narrow splitter boundary.
ui_test_update_splitters :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    frame: input.Input_Frame, dt: f32,
    capture_view: capturemodel.Gif_Capture_View) -> uisplitter.Splitter_Preparation {
    return uisplitter.update_splitters(uisplitter.Splitter_Update_Context{
        layout = &runtime^.layout,
        press_owner = &runtime^.input.press_owner,
        semantic_focus = runtime^.semantic_focus,
        mouse_input = frame,
        dt = dt,
        capture_view = capture_view,
    })
}

//   Verify the baseline UI regions are valid and mutually consistent.
@(test)
ui_regions_baseline_is_valid_and_consistent :: proc(t: ^testing.T) {
    // Verifies baseline UI region construction is internally consistent and matches fixed panel sizing contracts.
    regions := uiregions.compute_ui_regions(
        .Landscape, viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
        worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)

    testing.expect(t, uiregions.validate_ui_regions(regions))
    testing.expect_value(t, regions.world_rect.width, worldmodel.VIEW_WIDTH)
    testing.expect_value(t, regions.world_rect.height, worldmodel.VIEW_HEIGHT)
    testing.expect_value(
        t, regions.accordion_rect.x, worldmodel.VIEW_WIDTH + theme.TREE_PANEL_PADDING)
    testing.expect_value(
        t, regions.text_rect.y, worldmodel.VIEW_HEIGHT + theme.TREE_PANEL_PADDING)
    testing.expect(t, regions.terminal_rect.width >= 0)
    testing.expect(t, regions.terminal_rect.height >= 0)
}

//   Verify split coordinates preserve minimum sizes for all four panes.
@(test)
ui_regions_clamp_all_pane_minimums :: proc(t: ^testing.T) {
    minimums := uiregions.compute_ui_regions(.Landscape,
        viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT, 0, 0)
    testing.expect_value(t, minimums.world_rect.width, f32(theme.WORLD_MIN_WIDTH))
    testing.expect_value(t, minimums.world_rect.height, f32(theme.WORLD_MIN_HEIGHT))

    maximums := uiregions.compute_ui_regions(.Landscape,
        viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
        viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT)
    testing.expect_value(t, maximums.world_rect.width,
        f32(viewmodel.WINDOW_WIDTH - theme.RIGHT_PANEL_MIN_WIDTH))
    testing.expect_value(t, maximums.world_rect.height,
        f32(viewmodel.WINDOW_HEIGHT - theme.BOTTOM_PANEL_MIN_HEIGHT))
    testing.expect(t, maximums.accordion_rect.width >= 0)
    testing.expect(t, maximums.text_rect.height >= 0)
}

//   Verify compact live extents degrade without inverted clamps or rectangles.
@(test)
ui_regions_compact_extent_remains_non_negative :: proc(t: ^testing.T) {
    regions := uiregions.compute_ui_regions(.Landscape, 320, 240, 225, 167)

    testing.expect(t, uiregions.validate_ui_regions(regions))
    testing.expect_value(t, regions.world_rect.width, f32(225))
    testing.expect_value(t, regions.world_rect.height, f32(167))
    testing.expect(t, regions.accordion_rect.width >= 0)
    testing.expect(t, regions.text_rect.height >= 0)
    testing.expect(t, regions.world_rect.width <= 320)
    testing.expect(t, regions.world_rect.height <= 240)
}

// Verify a full-capacity dust value remains inside the settings panel inset.
@(test)
settings_dust_value_is_right_aligned_inside_panel :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 100,
        y = 0,
        width = 180,
        height = 240,
    }
    text_width: f32 = 40
    x := uisettings.settings_right_aligned_x(geometry.Rectangle(panel), text_width)

    testing.expect_value(t, x, panel.x + panel.width - theme.SETTINGS_PANEL_INSET - 40)
    testing.expect(t, x >= panel.x + theme.SETTINGS_PANEL_INSET)
    testing.expect(t, x + text_width <=
        panel.x + panel.width - theme.SETTINGS_PANEL_INSET)
}

// Verify GIF button labels and enabled states describe every capture phase.
@(test)
gif_button_presentation_matches_capture_phase :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    phases: [6]capturemodel.Gif_Capture_Phase = {
        .Idle, .Armed, .Recording, .Finalizing, .Saved, .Error}
    labels: [6]string = {
        "Save GIF", "Cancel GIF", "Recording...", "Saving...", "Save GIF", "Save GIF"}
    enabled: [6]bool = {true, true, false, false, true, true}
    for phase, index in phases {
        testing.expect_value(t,
            uigif.gif_capture_button_label(state, phase), labels[index])
        testing.expect_value(t, uigif.gif_capture_button_enabled(phase), enabled[index])
    }
}

// Verify GIF status labels include phase state and prepared recording progress.
@(test)
gif_status_labels_cover_capture_phases :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    testing.expect_value(t,
        uigif.gif_capture_status_label(state, .Idle, 0, storage[:]), "Status: Idle")
    testing.expect_value(t,
        uigif.gif_capture_status_label(state, .Armed, 0, storage[:]), "Status: Armed")
    testing.expect_value(t,
        uigif.gif_capture_status_label(state, .Recording, 12, storage[:]),
        "Status: Recording (12 frames)")
    testing.expect_value(t,
        uigif.gif_capture_status_label(state, .Finalizing, 12, storage[:]),
        "Status: Saving")
    testing.expect_value(t, uigif.gif_capture_status_label(
        state, .Saved, 12, storage[:]), "Status: Saved")
    testing.expect_value(t, uigif.gif_capture_status_label(
        state, .Error, 0, storage[:]), "Status: Error")
    phases: [6]capturemodel.Gif_Capture_Phase = {
        .Idle, .Armed, .Recording, .Finalizing, .Saved, .Error}
    milestones: [6]string = {"GIF capture idle", "GIF capture armed",
        "GIF capture recording", "GIF capture saving", "GIF capture saved",
        "GIF capture error"}
    for phase, index in phases {
        testing.expect_value(t,
            uigif.gif_accessibility_status_label(state, phase), milestones[index])
    }

}

// GIF button and status busy clear on completion and error while progress stays separate.
@(test)
gif_accessibility_busy_progress_and_terminal_status :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    focus := &state^.semantic_focus
    state^.ui_runtime.semantic_focus = focus
    panel: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 500,
    }
    phases := [?]capturemodel.Gif_Capture_Phase{
        .Armed, .Recording, .Finalizing, .Saved, .Error,
    }
    for phase, index in phases {
        state^.gif_capture_status.gif_capture_phase = phase
        state^.gif_capture_status.gif_captured_frames = 12
        testing.expect(t, uisemantics.semantic_begin(focus))
        _ = uigif.prepare_gif_view(state, panel, {})
        snapshot := uisemantics.semantic_staging_snapshot(focus)
        button := uisemantics.semantic_control_id(
            .Gif_Control, uigif.GIF_SAVE_BUTTON_ID)
        status := uisemantics.semantic_control_id(
            .Gif_Control, uigif.GIF_STATUS_NODE_ID)
        button_index := uisemantics.semantic_node_index(snapshot, button)
        status_index := uisemantics.semantic_node_index(snapshot, status)
        testing.expect(t, button_index >= 0 && status_index >= 0)
        if button_index < 0 || status_index < 0 {
            continue
        }
        testing.expect_value(t,
            .Busy in snapshot^.nodes[button_index].states, index < 3)
        testing.expect_value(t,
            .Busy in snapshot^.nodes[status_index].states, index < 3)
        testing.expect_value(t, snapshot^.nodes[status_index].facts.live,
            portable.Live_Kind.Polite)
        if phase == .Recording {
            testing.expect_value(t, uisemantics.semantic_node_text(
                snapshot, snapshot^.nodes[status_index].value_offset,
                snapshot^.nodes[status_index].value_length),
                "Status: Recording (12 frames)")
        }
    }
}

// Verify GIF slider values use export-oriented labels instead of raw factors.
@(test)
gif_control_value_labels_are_human_readable :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    testing.expect_value(t, uigif.gif_output_scale_label(state, 1), "100%")
    testing.expect_value(t, uigif.gif_output_scale_label(state, 2), "50%")
    testing.expect_value(t, uigif.gif_output_scale_label(state, 3), "33%")
    testing.expect_value(t, uigif.gif_output_scale_label(state, 4), "25%")
    testing.expect_value(t, uigif.gif_output_scale_label(state, 0), "100%")
    testing.expect_value(t, uigif.gif_output_scale_label(state, 5), "25%")
    cadence: [4]string = {"frame", "2 frames", "3 frames", "4 frames"}
    for expected, index in cadence {
        testing.expect_value(t,
            uigif.gif_capture_cadence_label(state, index + 1, storage[:]), expected)
    }
    testing.expect_value(t,
        uigif.gif_capture_cadence_label(state, 0, storage[:]), "frame")
    testing.expect_value(t,
        uigif.gif_capture_cadence_label(state, 5, storage[:]), "4 frames")
}

// Verify GIF timing segments remain inside the minimum panel width.
@(test)
gif_timing_segments_fit_compact_panel :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 240,
        height = 300,
    }
    animation, recorded := uigif.gif_timing_button_rects(panel, 100)
    testing.expect(t, animation.width > 0)
    testing.expect_value(t, animation.width, recorded.width)
    testing.expect(t, animation.x >= panel.x + theme.SETTINGS_PANEL_INSET)
    testing.expect(t, recorded.x + recorded.width <=
        panel.x + panel.width - theme.SETTINGS_PANEL_INSET)
}

// Verify GIF controls and the saved-path field fit each supported text size.
@(test)
gif_controls_fit_supported_text_sizes :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 240,
        height = 480,
    }
    stack: geometry.Rectangle = {
        x = 18,
        y = 28,
        width = 224,
        height = 472,
    }
    text_percents: [4]int = {100, 125, 150, 175}
    for text_percent in text_percents {
        rows := uigif.gif_view_layout_rows(stack, text_percent)
        animation, recorded := uigif.gif_timing_button_rects(
            panel, rows.timing_y, text_percent)
        timing_bottom := max(animation.y + animation.height,
            recorded.y + recorded.height)
        timing_row_bottom := rows.timing_y +
            uigif.gif_timing_segment_size(stack.width, text_percent)
        testing.expect(t, timing_bottom <= timing_row_bottom)
        testing.expect(t, rows.save_button_y >= timing_bottom)
        testing.expect(t, uigif.gif_save_button_height(text_percent) >=
            theme.ui_font_size(text_percent))
        field := uigif.gif_path_input_rect_for_panel(panel, text_percent)
        testing.expect(t, field.height >= theme.ui_font_size(text_percent))
        testing.expect(t, field.y >= rows.status_y +
            uigif.gif_path_input_top_offset(text_percent))
    }

}

// Verify control scaling preserves text-sized GIF layout while enlarging targets.
@(test)
gif_control_size_preserves_text_layout_baseline :: proc(t: ^testing.T) {
    text_percent := 175
    text_scale := theme.ui_text_scale_factor(text_percent)
    text_segment := max(theme.SETTINGS_GIF_SLIDER_ROW_GAP * text_scale,
        uiwidgets.slider_track_top_offset(text_percent) +
            theme.SETTINGS_TRACK_HEIGHT + theme.SETTINGS_TRACK_HIT_PAD_Y * 2 +
            theme.ui_scaled_metric(4, text_percent))
    testing.expect_value(t, uigif.gif_slider_row_segment_size(text_percent, 100),
        text_segment)

    control_scale := theme.ui_control_size_scale(200)
    control_segment := max(theme.SETTINGS_GIF_SLIDER_ROW_GAP * control_scale,
        uiwidgets.slider_track_top_offset(text_percent, 200) +
            (theme.SETTINGS_TRACK_HEIGHT + theme.SETTINGS_TRACK_HIT_PAD_Y * 2) *
                control_scale +
            4 * control_scale)
    testing.expect_value(t,
        uigif.gif_slider_row_segment_size(text_percent, 200),
        max(text_segment, control_segment))

    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 240,
        height = 480,
    }
    field := uigif.gif_path_input_rect_for_panel(panel, text_percent, 100)
    testing.expect_value(t, field.x,
        panel.x + theme.SETTINGS_PANEL_INSET +
        theme.ui_scaled_metric(uigif.GIF_PATH_LABEL_WIDTH, text_percent))
}

// Verify optional settings labels expose unavailable controls without audio changes.
@(test)
settings_capability_labels_match_prepared_availability :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    testing.expect_value(t,
        uisettings.settings_simd_label(state, true), "Use SIMD Projection")
    testing.expect_value(t, uisettings.settings_simd_label(state, false),
        "Use SIMD Projection (Unavailable)")
    testing.expect_value(t,
        uisettings.settings_gpu_dust_label(state, true), "GPU Dust Instancing")
    testing.expect_value(t, uisettings.settings_gpu_dust_label(state, false),
        "GPU Dust Instancing (Unavailable)")
}

// Verify the settings statistics use complete production templates and named counts.
@(test)
settings_statistic_messages_preserve_rendered_counts :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    statistics: [5]struct{id: contentdata.Content_Message_Id, expected: string} = {
        {
            id = .Settings_Stats_Dust,
            expected = "Dust particles Rendered: 12",
        },
        {
            id = .Settings_Stats_Trail,
            expected = "Trail particles Rendered: 12",
        },
        {
            id = .Settings_Stats_Flicker,
            expected = "Flicker particles Rendered: 12",
        },
        {
            id = .Settings_Stats_Ui_Dust,
            expected = "UI Dust particles: 12",
        },
        {
            id = .Settings_Stats_Animation_Entries,
            expected = "Julia animation entries added: 12",
        },
    }
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    for statistic in statistics {
        label := viewmessages.shell_format(state, statistic.id,
            []contentdata.Content_Format_Argument{{
                name = "count",
                value = i64(12),
            }}, storage[:])
        testing.expect_value(t, label, statistic.expected)
    }
}

// Verify GIF and settings visible and semantic static labels retain authored output.
@(test)
gif_and_settings_static_messages_preserve_labels :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    labels: []struct{id: contentdata.Content_Message_Id, expected: string} = {
        {
            id = .Settings_Display_Fps,
            expected = "Display FPS",
        },
        {
            id = .Settings_Limit_Fps,
            expected = "Limit FPS",
        },
        {
            id = .Settings_Drawing_Sound,
            expected = "Enable Drawing Sound",
        },
        {
            id = .Settings_Maximum_Dust,
            expected = "Maximum Dust particles",
        },
        {
            id = .Settings_Stats_Interval,
            expected = "Peaks per 5-second interval.",
        },
        {
            id = .Gif_Output_Scale,
            expected = "Output scale",
        },
        {
            id = .Gif_Capture_Every,
            expected = "Capture every",
        },
        {
            id = .Gif_Playback_Timing,
            expected = "Playback timing",
        },
        {
            id = .Gif_Timing_Animation,
            expected = "Animation",
        },
        {
            id = .Gif_Timing_Recorded,
            expected = "Recorded",
        },
        {
            id = .Gif_Timing_Animation_Description,
            expected = "Use animation timing",
        },
        {
            id = .Gif_Timing_Recorded_Description,
            expected = "Use recorded timing",
        },
        {
            id = .Gif_Downsample_Accessible,
            expected = "Downsample",
        },
        {
            id = .Gif_Saved_Path_Label,
            expected = "Path",
        },
        {
            id = .Gif_Saved_Path_Accessible,
            expected = "Saved GIF path",
        },
    }
    for label in labels {
        testing.expect_value(t,
            viewmessages.shell_message(state, label.id), label.expected)
    }
}

//   Verify forced modes and automatic hysteresis resolve deterministically.
@(test)
layout_mode_resolution_honors_preference_and_hysteresis :: proc(t: ^testing.T) {
    testing.expect_value(t, uiregions.resolve_initial_layout_mode(.Auto, 1280, 720),
        viewmodel.Ui_Layout_Mode.Landscape)
    testing.expect_value(t, uiregions.resolve_initial_layout_mode(.Auto, 640, 720),
        viewmodel.Ui_Layout_Mode.Portrait)
    testing.expect_value(t,
        uiregions.resolve_layout_mode(.Portrait, .Landscape, 1600, 700),
        viewmodel.Ui_Layout_Mode.Portrait)
    testing.expect_value(t,
        uiregions.resolve_layout_mode(.Landscape, .Portrait, 600, 900),
        viewmodel.Ui_Layout_Mode.Landscape)
    testing.expect_value(t, uiregions.resolve_layout_mode(.Auto, .Landscape, 89, 100),
        viewmodel.Ui_Layout_Mode.Portrait)
    testing.expect_value(t, uiregions.resolve_layout_mode(.Auto, .Portrait, 111, 100),
        viewmodel.Ui_Layout_Mode.Landscape)
    testing.expect_value(t, uiregions.resolve_layout_mode(.Auto, .Landscape, 100, 100),
        viewmodel.Ui_Layout_Mode.Landscape)
    testing.expect_value(t, uiregions.resolve_layout_mode(.Auto, .Portrait, 100, 100),
        viewmodel.Ui_Layout_Mode.Portrait)
}

//   Verify portrait uses one full-width world above a nonnegative accordion.
@(test)
ui_regions_portrait_is_full_width_and_compact_safe :: proc(t: ^testing.T) {
    regions := uiregions.compute_ui_regions(.Portrait, 640, 720, 0, 360)
    testing.expect_value(t, regions.world_rect.width, f32(640))
    testing.expect_value(t, regions.world_rect.height, f32(360))
    testing.expect_value(t, regions.accordion_rect.x, f32(theme.TREE_PANEL_PADDING))
    testing.expect_value(t, regions.accordion_rect.width, f32(620))
    view_layout := uiaccordion.accordion_layout(
        geometry.Rectangle(regions.accordion_rect),
        uiaccordion.accordion_portrait_sections("Animation"), .View)
    testing.expect_value(
        t, regions.text_rect, geometry.Rectangle(view_layout.content))
    testing.expect(t, regions.terminal_rect.width >= 0)
    testing.expect(t, uiregions.validate_ui_regions(regions))

    compact := uiregions.compute_ui_regions(.Portrait, 200, 180, 0, 90)
    testing.expect(t, uiregions.validate_ui_regions(compact))
    testing.expect(t, compact.world_rect.height <= 180)
    testing.expect(t, compact.accordion_rect.height >= 0)
}

// Verify separate control groups follow the world's bottom-left and bottom-right edges.
@(test)
animation_controls_follow_world_splitters :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    slots := uianimation.animation_control_layout_slots(world, false)
    testing.expect_value(t, slots.panel.x, theme.ANIMATION_CONTROL_EDGE_INSET)
    testing.expect_value(t, slots.panel.y + slots.panel.height,
        world.height - theme.ANIMATION_CONTROL_EDGE_INSET)
    testing.expect_value(t, slots.refresh.width, theme.ANIMATION_CONTROL_BUTTON_SIZE)
    testing.expect_value(t, slots.pause.x - slots.refresh.x,
        theme.ANIMATION_CONTROL_BUTTON_SIZE + theme.ANIMATION_CONTROL_BUTTON_GAP)

    resized := uianimation.animation_control_layout_slots({
        x = 0,
        y = 0,
        width = 480,
        height = 320,
    }, false)
    testing.expect_value(t, resized.panel.x, slots.panel.x)
    testing.expect_value(t, resized.panel.y - slots.panel.y, f32(-160))

    favorite_slots := uianimation.animation_control_layout_slots(world, true)
    testing.expect_value(t, favorite_slots.panel, slots.panel)
    testing.expect_value(t,
        favorite_slots.favorite_panel.x + favorite_slots.favorite_panel.width,
        world.width - theme.ANIMATION_CONTROL_EDGE_INSET)
    testing.expect_value(t, favorite_slots.favorite_panel.y, slots.panel.y)
    testing.expect_value(t, favorite_slots.favorite_panel.height, slots.panel.height)
    portrait := uianimation.animation_control_layout_slots({
        x = 0,
        y = 0,
        width = 360,
        height = 640,
    }, true)
    testing.expect_value(t, portrait.panel.y + portrait.panel.height,
        f32(640) - theme.ANIMATION_CONTROL_EDGE_INSET)
    testing.expect_value(t, portrait.favorite.x + portrait.favorite.width,
        f32(360) - theme.ANIMATION_CONTROL_EDGE_INSET - theme.ANIMATION_CONTROL_PADDING)
}

// Verify relocated controls preserve reset, unpause, and pause-toggle semantics.
@(test)
animation_controls_apply_existing_actions :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    ji: bridgemodel.Euclid_Julia_Interface = {}
    state^.julia_interface = &ji
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.simulation_paused = true

    uianimation.apply_animation_control_hit(state, {
        refresh_requested = true,
    })
    testing.expect(t, !state^.ui_runtime.playback.construction_paused)
    testing.expect(t, state^.ui_runtime.playback.simulation_paused)
    testing.expect(t, ji.pending_animation_reset)

    uianimation.apply_animation_control_hit(state, {
        toggle_pause_requested = true,
    })
    testing.expect(t, state^.ui_runtime.playback.construction_paused)
}

// Verify drawing sound is a normal default-off Settings row and sole user gate.
@(test)
settings_drawing_sound_row_is_unconditional_and_user_owned :: proc(t: ^testing.T) {
    rows := uisettings.settings_view_layout_rows({
        x = 0,
        y = 0,
        width = 320,
        height = 480,
    })
    testing.expect(t, rows.fps_y >= rows.stats_y + 6 * theme.SETTINGS_STATS_ROW_GAP)
    testing.expect(t, rows.sound_y > rows.limit_y)
    testing.expect(t, rows.simd_y > rows.sound_y)

    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    testing.expect(t, !state^.user_drawing_sound_enabled)
    uisettings.apply_settings_preparation(state, {
        sound = {
            toggled = true,
            checked_out = true,
        },
    }, false, false)
    testing.expect(t, state^.user_drawing_sound_enabled)
}

// Verify Terminal entry focuses once while window activation only changes effective focus.
@(test)
ui_focus_terminal_entry_and_window_activation :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            ui_regions = uiregions.compute_ui_regions(.Landscape,
                viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
                worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT),
        },
        presentation = {
            visible = true,
        },
    }
    focused := ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true)
    testing.expect_value(t, focused.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Terminal)
    testing.expect(t, focused.terminal_focused)
    testing.expect(t, focused.terminal_focus_changed)

    unfocused := ui_reconcile_focus(&runtime, {
        window_focused = false,
    }, true)
    testing.expect_value(t, unfocused.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Terminal)
    testing.expect(t, !unfocused.terminal_focused)
    testing.expect(t, unfocused.terminal_focus_changed)

    restored := ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true)
    testing.expect(t, restored.terminal_focused)
    testing.expect(t, restored.terminal_focus_changed)
    stable := ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true)
    testing.expect(t, !stable.terminal_focus_changed)
}

// Verify primary presses retarget focus and Terminal exit invalidates its target.
@(test)
ui_focus_press_targets_and_terminal_exit :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    _ = ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true)

    tree := runtime.layout.ui_regions.accordion_rect
    moved := ui_reconcile_focus(&runtime, {
        window_focused = true,
        mouse_position = {
            x = tree.x + 1,
            y = tree.y + 1,
        },
        mouse_pressed = {.Left},
    }, true)
    testing.expect_value(t, moved.logical_focus.kind, viewmodel.Ui_Focus_Kind.Accordion)
    testing.expect_value(t, moved.effective_focus.kind, viewmodel.Ui_Focus_Kind.Accordion)
    testing.expect(t, !moved.terminal_focused)
    testing.expect(t, moved.terminal_focus_changed)

    terminal := runtime.layout.ui_regions.terminal_rect
    restored := ui_reconcile_focus(&runtime, {
        window_focused = true,
        mouse_position = {
            x = terminal.x + 1,
            y = terminal.y + 1,
        },
        mouse_pressed = {.Left},
    }, true)
    testing.expect_value(t, restored.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Terminal)
    testing.expect(t, restored.terminal_focused)

    exited := ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, false)
    testing.expect_value(t, exited.logical_focus.kind, viewmodel.Ui_Focus_Kind.None)
    testing.expect(t, !exited.terminal_focused)
    testing.expect(t, exited.terminal_focus_changed)
}

// Verify the visible GIF path takes exclusive keyboard focus from Terminal by ID.
@(test)
ui_focus_routes_visible_gif_path_input :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    runtime.layout.active_accordion_section = .Save_Gif
    capture_view: capturemodel.Gif_Capture_View = {
        phase = .Saved,
        path_available = true,
    }
    field := uigif.gif_path_input_rect(&runtime)
    routed := ui_reconcile_focus(&runtime, {
        window_focused = true,
        mouse_position = {
            x = field.x + 1,
            y = field.y + 1,
        },
        mouse_pressed = {.Left},
    }, true, capture_view)
    testing.expect_value(t, routed.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Input_Box)
    testing.expect_value(t, routed.logical_focus.id, uigif.GIF_PATH_INPUT_BOX_ID)
    testing.expect(t, !routed.terminal_focused)
    testing.expect(t, routed.accordion.pointer)

    runtime.layout.active_accordion_section = .Library
    hidden := ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true, capture_view)
    testing.expect_value(t, hidden.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.None)
}

// Verify static routing declares splitter and panel priority independently of drawing.
@(test)
ui_router_declares_static_target_priority :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    splitter := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = worldmodel.VIEW_WIDTH,
                y = 20,
            },
        },
        terminal_present = true,
    })
    testing.expect_value(t, splitter.hover.kind,
        viewmodel.Ui_Interaction_Target_Kind.Splitter)

    terminal := runtime.layout.ui_regions.terminal_rect
    routed := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = terminal.x + 1,
                y = terminal.y + 1,
            },
            mouse_wheel_delta = -1,
        },
        terminal_present = true,
    })
    testing.expect_value(t, routed.hover.focus.kind,
        viewmodel.Ui_Focus_Kind.Terminal)
    testing.expect(t, routed.terminal.pointer)
    testing.expect(t, routed.terminal.wheel)
    testing.expect(t, !routed.presentation.pointer)
    testing.expect(t, !routed.accordion.wheel)

}

// Footer and label hits route to Presentation and cannot be cancelled by Library clipping.
@(test)
ui_note_footer_routes_pointer_and_retains_release :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    runtime.library.collection_note.status = .Ready
    runtime.library.collection_note.editing = true
    widths: [2]f32 = {240, 800}
    scales: [2]int = {100, 200}
    for width in widths {
        for scale in scales {
            layout := uipresentation.presentation_note_edit_layout({
                x = 20,
                y = 40,
                width = width,
                height = 520,
            }, 0.5, scale)
            note := &runtime.library.collection_note
            note^.editor_rect = layout.editor_panel
            note^.editor_clip_rect = layout.editor_clip
            note^.done_rect = layout.done_rect
            note^.order_rect = layout.order_rect
            note^.order_rect.width = min(
                note^.order_rect.width+theme.ui_scaled_metric(120, scale),
                layout.editor_clip.x+layout.editor_clip.width-note^.order_rect.x)
            ui_test_note_footer_release(t, &runtime, .Checkbox,
                viewmodel.LIBRARY_COLLECTION_NOTE_ORDER_ID, note^.order_rect)
        }
    }
}

// Exercise the pre-layout clipping phase that previously discarded footer releases.
ui_test_note_footer_release :: proc(
    t: ^testing.T, runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    kind: viewmodel.Ui_Press_Owner_Kind, id: int, rect: geometry.Rectangle) {
    frame: input.Input_Frame = {
        mouse_position = {
            x = rect.x+rect.width-1,
            y = rect.y+rect.height*0.5,
        },
        mouse_released = {.Left},
    }
    target := ui_note_hover_target(runtime, uiwidgets.input_frame_mouse_position(frame))
    testing.expect_value(t, target.id, id)
    testing.expect_value(t, target.focus.kind, viewmodel.Ui_Focus_Kind.Presentation)
    runtime^.input.press_owner = {
        active = true,
        kind = kind,
        id = id,
    }
    capture := ui_capture_target(runtime^.input.press_owner)
    testing.expect_value(t, capture.focus.kind, viewmodel.Ui_Focus_Kind.Presentation)
    testing.expect(t, ui_note_pointer_is_routed(runtime, frame))
    _ = ui_clip_accordion_child_frame(runtime, frame)
    testing.expect(t, runtime^.input.press_owner.active)
    testing.expect(t, !ui_accordion_child_owns_capture(runtime))
    runtime^.layout.current_layout_mode = .Portrait
    runtime^.layout.active_accordion_section = .View
    testing.expect(t, ui_accordion_child_owns_capture(runtime))
    runtime^.layout.current_layout_mode = .Landscape
    runtime^.input.press_owner = {}
}

// Zoom slider captures stay in the world overlay instead of accordion children.
@(test)
ui_zoom_slider_capture_routes_to_world_overlay :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.input.press_owner = {
        active = true,
        kind = .Slider,
        id = uianimation.ANIMATION_ZOOM_SLIDER_ID,
    }
    target := ui_legacy_control_capture_target(runtime.input.press_owner)
    testing.expect_value(t, target.kind, viewmodel.Ui_Interaction_Target_Kind.Control)
    testing.expect_value(t, target.id, uianimation.ANIMATION_ZOOM_SLIDER_ID)
    testing.expect(t, !ui_accordion_child_owns_capture(&runtime))

    frame: input.Input_Frame = {
        mouse_position = {
            x = 25,
            y = 80,
        },
        mouse_wheel_delta = -1,
    }
    routed: viewmodel.Ui_Interaction_Frame = {
        pointer_target = target,
    }
    filtered := ui_animation_control_input_frame(frame, routed)
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(-1))
}

// Verify pause and Favorites controls route only when the latter is eligible.
@(test)
ui_router_declares_animation_control_targets :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    controls := uianimation.animation_control_layout_slots(
        runtime.layout.ui_regions.world_rect, false)
    animation := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = controls.pause.x + 1,
                y = controls.pause.y + 1,
            },
        },
    })
    testing.expect_value(t, animation.hover.kind,
        viewmodel.Ui_Interaction_Target_Kind.Control)
    testing.expect_value(t, animation.hover.id, uianimation.ANIMATION_PAUSE_BUTTON_ID)
    testing.expect_value(t, animation.hover.focus.kind,
        viewmodel.Ui_Focus_Kind.None)

    favorites := uianimation.animation_control_layout_slots(
        runtime.layout.ui_regions.world_rect, true)
    favorite := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = favorites.favorite.x + 1,
                y = favorites.favorite.y + 1,
            },
        },
        animation_controls = {
            favorite = true,
        },
    })
    testing.expect_value(t, favorite.hover.kind,
        viewmodel.Ui_Interaction_Target_Kind.Control)
    testing.expect_value(t, favorite.hover.id,
        uianimation.ANIMATION_FAVORITE_BUTTON_ID)
    ineligible := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = favorites.favorite.x + 1,
                y = favorites.favorite.y + 1,
            },
        },
    })
    testing.expect_value(t, ineligible.hover.kind,
        viewmodel.Ui_Interaction_Target_Kind.World)
}

// Header press and wheel routes remain local while suppressing Terminal ownership.
@(test)
ui_router_claims_exercise_header_input_before_terminal :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    source_buffer: [512]u8
    for index in 0..<256 {
        source_buffer[index] = 'x'
    }
    source := string(source_buffer[:256])
    world := geometry.Rectangle(runtime.layout.ui_regions.world_rect)
    layout := uianimation.exercise_header_layout(world, source, false)
    frame: input.Input_Frame = {
        mouse_position = {
            x = layout.slots.text.x+1,
            y = layout.slots.text.y+1,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
        mouse_wheel_delta = -1,
    }
    routed := ui_route_interaction_frame(&runtime, {
        frame = frame,
        terminal_present = true,
        animation_controls = {
            exercise_header_visible = true,
            exercise_header = layout,
        },
    })
    testing.expect_value(t, routed.pointer_target.id,
        uianimation.EXERCISE_HEADER_PANEL_ID)
    testing.expect(t, !routed.terminal.pointer && !routed.terminal.wheel)
    filtered := ui_animation_control_input_frame(frame, routed)
    testing.expect(t, uiwidgets.input_frame_left_pressed(filtered))
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(-1))
    expanded := uianimation.exercise_header_layout(world, source, true)
    runtime.input.press_owner = {
        active = true,
        kind = .Scrollbar,
        id = uianimation.EXERCISE_HEADER_SCROLLBAR_ID,
    }
    frame.mouse_pressed = {}
    frame.mouse_position = {
        x = expanded.slots.scroll.x+1,
        y = expanded.slots.scroll.y+1,
    }
    routed = ui_route_interaction_frame(&runtime, {
        frame = frame,
        terminal_present = true,
        capture = runtime.input.press_owner,
        animation_controls = {
            exercise_header_visible = true,
            exercise_header = expanded,
            exercise_header_scroll_dragging = true,
        },
    })
    testing.expect_value(t, routed.pointer_target.kind,
        viewmodel.Ui_Interaction_Target_Kind.Scrollbar)
    testing.expect_value(t, routed.pointer_target.id,
        uianimation.EXERCISE_HEADER_SCROLLBAR_ID)
    testing.expect(t, !routed.terminal.pointer && !routed.terminal.wheel)
}

// Verify capture from frame start outranks new hover and suppresses wheel routing.
@(test)
ui_router_retains_captured_target_through_release :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
            ui_regions = uiregions.compute_ui_regions(.Landscape,
                viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
                worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT),
        },
        presentation = {
            visible = true,
        },
    }
    terminal := runtime.layout.ui_regions.terminal_rect
    routed := ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = terminal.x + 1,
                y = terminal.y + 1,
            },
            mouse_released = {.Left},
            mouse_wheel_delta = -1,
        },
        terminal_present = true,
        capture = {
            active = true,
            kind = .Scrollbar,
            id = uilibrary.UI_TREE_SCROLLBAR_ID,
        },
    })
    testing.expect_value(t, routed.hover.focus.kind, viewmodel.Ui_Focus_Kind.Terminal)
    testing.expect_value(t, routed.pointer_capture.focus.kind,
        viewmodel.Ui_Focus_Kind.Accordion)
    testing.expect_value(t, routed.pointer_target.focus.kind,
        viewmodel.Ui_Focus_Kind.Accordion)
    testing.expect_value(t, routed.wheel_target.kind,
        viewmodel.Ui_Interaction_Target_Kind.None)
    testing.expect(t, routed.accordion.pointer)
    testing.expect(t, !routed.terminal.pointer)
}

// Verify prepared Terminal track geometry refines panel routing before consumption.
@(test)
ui_router_refines_terminal_scrollbar_target :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
            ui_regions = uiregions.compute_ui_regions(.Landscape,
                viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
                worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT),
        },
        presentation = {
            visible = true,
        },
    }
    terminal := runtime.layout.ui_regions.terminal_rect
    _ = ui_route_interaction_frame(&runtime, {
        frame = {
            mouse_position = {
                x = terminal.x + 1,
                y = terminal.y + 1,
            },
            mouse_wheel_delta = -1,
        },
        terminal_present = true,
    })
    uiterminal.ui_refine_terminal_scroll_route(
        &runtime.input.interaction_frame, true, true, true)

    routed := runtime.input.interaction_frame
    testing.expect_value(t,
        routed.hover.kind, viewmodel.Ui_Interaction_Target_Kind.Scrollbar)
    testing.expect_value(t, routed.pointer_target.id, uiterminal.UI_TERMINAL_SCROLLBAR_ID)
    testing.expect_value(t, routed.wheel_target.id, uiterminal.UI_TERMINAL_SCROLLBAR_ID)
    testing.expect(t, routed.terminal.pointer)
    testing.expect(t, routed.terminal.wheel)
}

// Verify tree routing independently filters pointer edges and wheel input.
@(test)
ui_accordion_input_frame_filters_independent_pointer_classes :: proc(t: ^testing.T) {
    frame: input.Input_Frame = {
        mouse_position = {
            x = 12,
            y = 18,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
        mouse_wheel_delta = -2,
    }
    wheel_only := ui_accordion_input_frame(frame, {
        wheel = true,
    })
    testing.expect(t, card(wheel_only.mouse_pressed) == 0)
    testing.expect(t, card(wheel_only.mouse_down) == 0)
    testing.expect_value(t, wheel_only.mouse_wheel_delta, f32(-2))

    pointer_only := ui_accordion_input_frame(frame, {
        pointer = true,
    })
    testing.expect(t, .Left in pointer_only.mouse_pressed)
    testing.expect(t, .Left in pointer_only.mouse_down)
    testing.expect_value(t, pointer_only.mouse_wheel_delta, f32(0))
}

// Verify update-only checkbox interaction captures and toggles on matching release.
@(test)
checkbox_update_commits_without_drawing :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    params: uiwidgets.Checkbox_Params = {
        id = 41,
        rect = {
            x = 10,
            y = 10,
            width = 20,
            height = 20,
        },
        checked = false,
        enabled = true,
        mouse = {
            mouse_position = {
                x = 15,
                y = 15,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        interaction_enabled = true,
    }
    pressed := uiwidgets.update_checkbox(params, &owner)
    testing.expect(t, pressed.pressed && owner.active)

    params.mouse = {
        mouse_position = {
            x = 15,
            y = 15,
        },
        mouse_released = {.Left},
    }
    released := uiwidgets.update_checkbox(params, &owner)
    testing.expect(t, released.toggled && released.checked_out)
    testing.expect(t, !owner.active)
}

// Produce a checkbox toggle from an ordinary pointer press and release.
settings_test_pointer_toggle :: proc() -> uiwidgets.Checkbox_Result {
    pointer_owner: viewmodel.Ui_Press_Owner_State
    pointer_params: uiwidgets.Checkbox_Params = {
        id = 4001,
        rect = {
            x = 10,
            y = 10,
            width = 20,
            height = 20,
        },
        checked = false,
        enabled = true,
        mouse = {
            mouse_position = {
                x = 15,
                y = 15,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        interaction_enabled = true,
    }
    _ = uiwidgets.update_checkbox(pointer_params, &pointer_owner)
    pointer_params.mouse = {
        mouse_position = {
            x = 15,
            y = 15,
        },
        mouse_released = {.Left},
    }
    return uiwidgets.update_checkbox(pointer_params, &pointer_owner)
}

// Produce a checkbox toggle from one addressed semantic action.
settings_test_semantic_toggle :: proc(t: ^testing.T) -> uiwidgets.Checkbox_Result {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    semantic_id := uisemantics.semantic_control_id(.Settings_Control, 4002)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = semantic_id,
        kind = .Toggle,
    }))
    semantic_toggle := uiwidgets.update_checkbox({
        id = 4002,
        rect = {
            x = 10,
            y = 40,
            width = 20,
            height = 20,
        },
        checked = true,
        enabled = true,
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        interaction_enabled = true,
        semantic_focus = semantic,
        semantic_domain = .Settings_Control,
    }, &owner)
    return semantic_toggle
}

// Verify pointer and semantic edits preserve intent under hardware fallback.
@(test)
settings_toggle_routes_record_intent_not_hardware_fallback :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values = setting_model.default_preferences()
    state^.ui_runtime.preferences.store_available = true
    state^.ui_runtime.preferences.save_status = .Saved
    pointer_toggle := settings_test_pointer_toggle()
    semantic_toggle := settings_test_semantic_toggle(t)
    testing.expect(t, pointer_toggle.toggled && pointer_toggle.checked_out)
    testing.expect(t, semantic_toggle.toggled && !semantic_toggle.checked_out)
    prepared: uisettings.Settings_View_Preparation = {
        fps = pointer_toggle,
        limit = semantic_toggle,
    }
    uisettings.apply_settings_preparation(state, prepared, false, false)
    runtime := &state^.ui_runtime
    testing.expect(t, runtime^.preferences.values.interface.display_fps)
    testing.expect(t, !runtime^.preferences.values.rendering.limit_fps)
    testing.expect_value(t, state^.preferences_runtime.settings_pending.count, 2)
    testing.expect(t, runtime^.preferences.values.rendering.simd)
    testing.expect(t, !runtime^.rendering.use_simd_batch_projection)
    testing.expect(t, runtime^.preferences.values.rendering.gpu_dust_instancing)
    testing.expect(t, !runtime^.rendering.use_gpu_dust_instancing)
}

// Verify checkbox preparation preserves distinct visual, hit, and clip geometry.
@(test)
checkbox_result_publishes_authoritative_geometry :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    result := uiwidgets.update_checkbox({
        id = 42,
        rect = {
            x = 10,
            y = 20,
            width = 30,
            height = 18,
        },
        checked = false,
        enabled = true,
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        },
        interaction_enabled = true,
        semantic_clip = {
            x = 5,
            y = 6,
            width = 70,
            height = 80,
        },
    }, &owner)
    testing.expect_value(t, result.box_rect, {
        x = 16,
        y = 20,
        width = 18,
        height = 18,
    })
    testing.expect_value(t, result.control_geometry.bounds, {
        x = 10,
        y = 20,
        width = 30,
        height = 18,
    })
    testing.expect_value(t, result.control_geometry.clip_bounds, {
        x = 5,
        y = 6,
        width = 70,
        height = 80,
    })
}

// Verify button preparation converges semantic activation and publishes geometry.
@(test)
text_button_converges_semantic_action_and_geometry :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    id := uisemantics.semantic_control_id(.Gif_Control, 77)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = id,
        kind = .Activate,
    }))
    result := uiwidgets.update_text_button({
        id = 77,
        rect = {
            x = 10,
            y = 20,
            width = 80,
            height = 24,
        },
        label = "Save",
        enabled = true,
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 200,
            height = 200,
        },
        interaction_enabled = true,
        semantics = {
            publish = true,
            focus = semantic,
            id = id,
            role = .Button,
            states = uiwidgets.button_semantic_states(true),
            region = .Accordion_Content,
            clip_bounds = {
                x = 0,
                y = 0,
                width = 100,
                height = 100,
            },
            label = "Save",
        },
    }, &owner)
    testing.expect(t, result.action.activated)
    testing.expect(t, .Semantic in result.action.sources)
    testing.expect_value(t, result.control_geometry.bounds, {
        x = 10,
        y = 20,
        width = 80,
        height = 24,
    })
    testing.expect_value(t, result.control_geometry.clip_bounds, {
        x = 0,
        y = 0,
        width = 100,
        height = 100,
    })
}

// Verify disabled button semantics publish without admitting activation.
@(test)
disabled_text_button_rejects_semantic_activation :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    id := uisemantics.semantic_control_id(.Gif_Control, 78)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = id,
        kind = .Activate,
    }))
    result := uiwidgets.update_text_button({
        id = 78,
        rect = {
            x = 10,
            y = 20,
            width = 80,
            height = 24,
        },
        label = "Saving",
        enabled = false,
        interaction_space_rect = {
            x = 0,
            y = 0,
            width = 200,
            height = 200,
        },
        interaction_enabled = true,
        semantics = {
            publish = true,
            focus = semantic,
            id = id,
            role = .Button,
            states = uiwidgets.button_semantic_states(false),
            region = .Accordion_Content,
            clip_bounds = {
                x = 0,
                y = 0,
                width = 100,
                height = 100,
            },
            label = "Saving",
        },
    }, &owner)
    testing.expect(t, !result.action.activated)
    testing.expect(t, card(result.action.sources) == 0)
}

// Verify simultaneous pointer and semantic routes still produce one activation.
@(test)
button_action_coalesces_duplicate_sources :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    id := uisemantics.semantic_control_id(.Animation_Control, 79)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = id,
        kind = .Activate,
    }))
    result := uiwidgets.button_resolve_action({
        semantics = {
            focus = semantic,
            id = id,
            role = .Button,
            states = uiwidgets.button_semantic_states(true),
        },
        bounds = {
            x = 10,
            y = 20,
            width = 80,
            height = 24,
        },
        press_owner = &owner,
        press_kind = .Icon_Button,
        press_id = 79,
        pointer_activated = true,
    })
    testing.expect(t, result.activated)
    testing.expect(t, .Pointer in result.sources)
    testing.expect(t, .Semantic in result.sources)
}

//   Verify splitter geometry uses an eight-pixel hit target and three-pixel line.
@(test)
splitter_geometry_uses_distinct_hit_and_visible_widths :: proc(t: ^testing.T) {
    window: viewmodel.Ui_Window_Metrics = {
        width = viewmodel.WINDOW_WIDTH,
        height = viewmodel.WINDOW_HEIGHT,
    }
    geometry_context := uisplitter.splitter_geometry_context(
        .Landscape, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT, window)
    vertical := uisplitter.splitter_geometry(.Vertical, geometry_context)
    horizontal := uisplitter.splitter_geometry(.Horizontal, geometry_context)

    testing.expect_value(t, vertical.hit_rect.width, f32(8))
    testing.expect_value(t, vertical.visible_rect.width, f32(3))
    testing.expect_value(t, horizontal.hit_rect.height, f32(8))
    testing.expect_value(t, horizontal.visible_rect.height, f32(3))
    testing.expect_value(t, horizontal.hit_rect.width, f32(worldmodel.VIEW_WIDTH))
    scaled_context := uisplitter.splitter_geometry_context(
        .Landscape, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT, window, 200)
    scaled := uisplitter.splitter_geometry(.Vertical, scaled_context)
    testing.expect_value(t, scaled.hit_rect.width, f32(16))
    testing.expect_value(t, scaled.visible_rect.width, f32(6))

    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = window,
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
        },
    }
    prepared := uisplitter.splitter_preparation({
        layout = &runtime.layout,
        values = {
            vertical = worldmodel.VIEW_WIDTH,
            horizontal = worldmodel.VIEW_HEIGHT,
            sources = {},
        },
        control_size_percent = theme.CONTROL_SIZE_DEFAULT_PERCENT,
    })
    testing.expect_value(t, prepared.vertical.control_geometry.bounds, vertical.hit_rect)
    testing.expect_value(t, prepared.vertical.control_geometry.clip_bounds, {
        x = 0,
        y = 0,
        width = viewmodel.WINDOW_WIDTH,
        height = viewmodel.WINDOW_HEIGHT,
    })
    testing.expect_value(t, prepared.vertical.visible_rect, vertical.visible_rect)
}

// Accordion geometry stays compatible at text-only scale and follows control size.
@(test)
accordion_control_geometry_ignores_text_scale :: proc(t: ^testing.T) {
    ctx: uiaccordion.Accordion_Context = {
        control_size_percent = 100,
    }
    testing.expect_value(t, uiaccordion.accordion_control_scale(ctx), 1)
    ctx.control_size_percent = 200
    testing.expect_value(t, uiaccordion.accordion_control_scale(ctx), 2)
}

//   Verify a changed split width invalidates Dynview panel layout for reflow.
@(test)
split_width_change_invalidates_dynview_panel_layout :: proc(t: ^testing.T) {
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime)
    baseline := uiregions.compute_ui_regions(.Landscape,
        viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
        worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)
    resized := uiregions.compute_ui_regions(.Landscape,
        viewmodel.WINDOW_WIDTH, viewmodel.WINDOW_HEIGHT,
        worldmodel.VIEW_WIDTH - 100, worldmodel.VIEW_HEIGHT)

    app_dynview.track_panel(runtime, uiwidgets.text_content_panel(baseline.text_rect))
    runtime^.pending_invalidation_mask = 0
    runtime^.compile_cache.is_valid = true
    app_dynview.track_panel(runtime, uiwidgets.text_content_panel(resized.text_rect))

    testing.expect(t, runtime^.pending_invalidation_mask &
        app_dynview.DYNVIEW_INVALIDATE_PANEL != 0)
    testing.expect(t, !runtime^.compile_cache.is_valid)
}

//   Verify overlapping splitter targets select the nearest visible line.
@(test)
splitter_intersection_selects_nearest_axis :: proc(t: ^testing.T) {
    axis, hovered := uisplitter.splitter_hovered_axis(
        {worldmodel.VIEW_WIDTH - 1, worldmodel.VIEW_HEIGHT - 3},
        uisplitter.splitter_geometry_context(
            .Landscape, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT, {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            }))
    testing.expect(t, hovered)
    testing.expect_value(t, axis, uisplitter.Splitter_Axis.Vertical)

    axis, hovered = uisplitter.splitter_hovered_axis(
        {worldmodel.VIEW_WIDTH - 3, worldmodel.VIEW_HEIGHT - 1},
        uisplitter.splitter_geometry_context(
            .Landscape, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT, {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            }))
    testing.expect(t, hovered)
    testing.expect_value(t, axis, uisplitter.Splitter_Axis.Horizontal)

    axis, hovered = uisplitter.splitter_hovered_axis(
        {worldmodel.VIEW_WIDTH - 2, worldmodel.VIEW_HEIGHT - 2},
        uisplitter.splitter_geometry_context(
            .Landscape, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT, {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            }))
    testing.expect(t, hovered)
    testing.expect_value(t, axis, uisplitter.Splitter_Axis.Vertical)
}

//   Verify portrait exposes only one full-width horizontal splitter target.
@(test)
portrait_splitter_is_horizontal_and_full_width :: proc(t: ^testing.T) {
    window: viewmodel.Ui_Window_Metrics = {
        width = 640,
        height = 720,
    }
    horizontal_context := uisplitter.splitter_geometry_context(
        .Portrait, 640, 360, window)
    horizontal := uisplitter.splitter_geometry(.Horizontal, horizontal_context)
    testing.expect_value(t, horizontal.hit_rect.width, f32(640))

    axis, hovered := uisplitter.splitter_hovered_axis({639, 360}, horizontal_context)
    testing.expect(t, hovered)
    testing.expect_value(t, axis, uisplitter.Splitter_Axis.Horizontal)
    axis, hovered = uisplitter.splitter_hovered_axis({640, 100}, horizontal_context)
    testing.expect(t, !hovered)
}

//   Verify hidden portrait presentation surfaces cannot win pointer routing.
@(test)
portrait_routes_origin_to_world_not_hidden_presentation :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    runtime.layout.current_layout_mode = .Portrait
    runtime.layout.ui_regions = uiregions.compute_ui_regions(.Portrait, 640, 720, 0, 360)
    frame: input.Input_Frame = {
        mouse_position = {
            x = 0,
            y = 0,
        },
    }

    target := ui_hover_target(&runtime, {
        frame = frame,
        terminal_present = true,
    })
    testing.expect_value(t, target.kind,
        viewmodel.Ui_Interaction_Target_Kind.World)
}

//   Verify portrait routes only expanded View content to Presentation or Terminal.
@(test)
portrait_routes_expanded_view_content :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    runtime.layout.current_layout_mode = .Portrait
    runtime.layout.active_accordion_section = .View
    runtime.layout.ui_regions = uiregions.compute_ui_regions(.Portrait, 640, 720, 0, 360)
    _ = ui_publish_presentation_visibility(
        &runtime.layout, &runtime.presentation, &runtime.input, &runtime.terminal)
    point: input.Input_Position = {
        x = runtime.layout.ui_regions.terminal_rect.x + 1,
        y = runtime.layout.ui_regions.terminal_rect.y + 1,
    }
    terminal := ui_hover_target(&runtime, {
        frame = {
            mouse_position = point,
        },
        terminal_present = true,
    })
    testing.expect_value(t, terminal.focus.kind, viewmodel.Ui_Focus_Kind.Terminal)
    presentation := ui_hover_target(&runtime, {
        frame = {
            mouse_position = point,
        },
    })
    testing.expect_value(t, presentation.focus.kind,
        viewmodel.Ui_Focus_Kind.Presentation)

    runtime.layout.active_accordion_section = .Library
    _ = ui_publish_presentation_visibility(
        &runtime.layout, &runtime.presentation, &runtime.input, &runtime.terminal)
    hidden := ui_hover_target(&runtime, {
        frame = {
            mouse_position = point,
        },
        terminal_present = true,
    })
    testing.expect(t, hidden.focus.kind != viewmodel.Ui_Focus_Kind.Terminal &&
        hidden.focus.kind != viewmodel.Ui_Focus_Kind.Presentation)
}

// Verify hiding View releases UI transactions without discarding selection or refocusing.
@(test)
portrait_view_hide_and_reopen_preserves_content_state :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = make_baseline_layout_state(),
        presentation = {
            visible = true,
        },
    }
    runtime.layout.current_layout_mode = .Portrait
    runtime.layout.active_accordion_section = .View
    runtime.layout.ui_regions = uiregions.compute_ui_regions(.Portrait, 640, 720, 0, 360)
    runtime.presentation.selection = {
        mode = .Wrapped_Text,
        revision = 7,
        anchor = {
            unit_index = 2,
        },
        head = {
            unit_index = 5,
        },
        active = true,
        dragging = true,
    }
    runtime.input.press_owner = {
        active = true,
        kind = .Dynview_Selection,
    }
    _ = ui_publish_presentation_visibility(
        &runtime.layout, &runtime.presentation, &runtime.input, &runtime.terminal)
    _ = ui_reconcile_focus(&runtime, {
        window_focused = true,
    }, true)

    runtime.layout.active_accordion_section = .Library
    testing.expect(t, ui_publish_presentation_visibility(
        &runtime.layout, &runtime.presentation, &runtime.input, &runtime.terminal))
    testing.expect(t, !runtime.input.press_owner.active)
    testing.expect(t, !runtime.presentation.selection.dragging)
    testing.expect(t, runtime.presentation.selection.active)
    testing.expect_value(t, runtime.presentation.selection.revision, u64(7))
    testing.expect(t, runtime.input.interaction_frame.terminal_focus_changed)

    runtime.layout.active_accordion_section = .View
    testing.expect(t, ui_publish_presentation_visibility(
        &runtime.layout, &runtime.presentation, &runtime.input, &runtime.terminal))
    testing.expect_value(t, runtime.input.interaction.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.None)
    terminal := runtime.layout.ui_regions.terminal_rect
    focused := ui_reconcile_focus(&runtime, {
        window_focused = true,
        mouse_position = {
            x = terminal.x + 1,
            y = terminal.y + 1,
        },
        mouse_pressed = {.Left},
    }, true)
    testing.expect_value(t, focused.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Terminal)
}

//   Verify splitter capture persists off-target, clamps, and releases on mouse-up.
@(test)
splitter_drag_owns_press_until_release :: proc(t: ^testing.T) {
    ui_runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            landscape = {
                vertical_ratio = f32(worldmodel.VIEW_WIDTH) / f32(viewmodel.WINDOW_WIDTH),
                horizontal_ratio =
                    f32(worldmodel.VIEW_HEIGHT) / f32(viewmodel.WINDOW_HEIGHT),
            },
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
        },
    }
    _ = ui_test_update_splitters(&ui_runtime, {
        mouse_position = {
            x = worldmodel.VIEW_WIDTH,
            y = 20,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }, 0.05, {})
    testing.expect(t, uisplitter.splitter_owns_press(
        ui_runtime.input.press_owner, uisplitter.SPLITTER_VERTICAL_PRESS_ID))

    dragged := ui_test_update_splitters(&ui_runtime, {
        mouse_position = {
            x = 0,
            y = 20,
        },
        mouse_down = {.Left},
    }, 0.05, {})
    testing.expect_value(
        t, ui_runtime.layout.vertical_split_x, f32(worldmodel.VIEW_WIDTH))
    testing.expect(t, dragged.vertical.changed)
    testing.expect(t, .Pointer in dragged.vertical.sources)
    uisplitter.apply_splitter_preparation(&ui_runtime.layout, dragged)
    testing.expect_value(
        t, ui_runtime.layout.vertical_split_x, f32(theme.WORLD_MIN_WIDTH))
    testing.expect(t, ui_runtime.input.press_owner.active)

    _ = ui_test_update_splitters(&ui_runtime, {
        mouse_position = {
            x = 0,
            y = 20,
        },
    }, 0.05, {})
    testing.expect(t, !ui_runtime.input.press_owner.active)
}

// Verify splitter keyboard commands prepare a bounded value before owner commit.
@(test)
splitter_semantic_step_precedes_owner_commit :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
        },
    }
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = uisplitter.splitter_semantic_id(.Vertical),
        kind = .Increment,
    }))
    prepared := ui_test_update_splitters(&runtime, {}, 0, {})
    testing.expect_value(
        t, runtime.layout.vertical_split_x, f32(worldmodel.VIEW_WIDTH))
    testing.expect_value(t, prepared.vertical.value, f32(worldmodel.VIEW_WIDTH + 8))
    testing.expect(t, prepared.vertical.changed)
    testing.expect(t, .Semantic in prepared.vertical.sources)
    uisplitter.apply_splitter_preparation(&runtime.layout, prepared)
    testing.expect_value(
        t, runtime.layout.vertical_split_x, f32(worldmodel.VIEW_WIDTH + 8))
}

//   Verify active GIF phases lock and release splitter interaction.
@(test)
gif_capture_phases_lock_splitters :: proc(t: ^testing.T) {
    phases: [3]capturemodel.Gif_Capture_Phase = {.Armed, .Recording, .Finalizing}
    for phase in phases {
        ui_runtime: viewmodel.Euclid_Ui_Runtime_State = {
            layout = {
                window = {
                    width = viewmodel.WINDOW_WIDTH,
                    height = viewmodel.WINDOW_HEIGHT,
                },
                landscape = {
                    vertical_ratio =
                        f32(worldmodel.VIEW_WIDTH) / f32(viewmodel.WINDOW_WIDTH),
                    horizontal_ratio =
                        f32(worldmodel.VIEW_HEIGHT) / f32(viewmodel.WINDOW_HEIGHT),
                },
                vertical_split_x = worldmodel.VIEW_WIDTH,
                horizontal_split_y = worldmodel.VIEW_HEIGHT,
            },
            input = {
                press_owner = {
                    active = true,
                    kind = .Splitter,
                    id = uisplitter.SPLITTER_VERTICAL_PRESS_ID,
                },
            },
        }
        ui_test_update_splitters(&ui_runtime, {
            mouse_position = {
                x = worldmodel.VIEW_WIDTH,
                y = 20,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        }, 0.05, {
            phase = phase,
        })
        testing.expect(t, !ui_runtime.input.press_owner.active)
        testing.expect_value(
            t, ui_runtime.layout.vertical_split_x, f32(worldmodel.VIEW_WIDTH))
    }
}

//   Verify programmatic splitter placement is atomic, clamped, and capture-safe.
@(test)
scenario_splitter_positions_follow_ui_policy :: proc(t: ^testing.T) {
    ui_runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = viewmodel.WINDOW_WIDTH,
                height = viewmodel.WINDOW_HEIGHT,
            },
            landscape = {
                vertical_ratio = f32(worldmodel.VIEW_WIDTH) / f32(viewmodel.WINDOW_WIDTH),
                horizontal_ratio =
                    f32(worldmodel.VIEW_HEIGHT) / f32(viewmodel.WINDOW_HEIGHT),
            },
            vertical_split_x = worldmodel.VIEW_WIDTH,
            horizontal_split_y = worldmodel.VIEW_HEIGHT,
            vertical_split_hover = 1,
            horizontal_split_hover = 1,
        },
        input = {
            press_owner = {
                active = true,
                kind = .Splitter,
                id = uisplitter.SPLITTER_VERTICAL_PRESS_ID,
            },
        },
    }

    testing.expect(t, uisplitter.set_splitter_positions(
        &ui_runtime.layout, &ui_runtime.input.press_owner,
        0, viewmodel.WINDOW_HEIGHT, {}))
    testing.expect_value(
        t, ui_runtime.layout.vertical_split_x, f32(theme.WORLD_MIN_WIDTH))
    testing.expect_value(t, ui_runtime.layout.horizontal_split_y,
        f32(viewmodel.WINDOW_HEIGHT - theme.BOTTOM_PANEL_MIN_HEIGHT))
    testing.expect(t, !ui_runtime.input.press_owner.active)
    testing.expect_value(t, ui_runtime.layout.vertical_split_hover, f32(0))
    testing.expect_value(t, ui_runtime.layout.horizontal_split_hover, f32(0))

    ui_test_expect_splitter_gif_locks(t, &ui_runtime)
}

// Verify both requested and active GIF capture reject programmatic splitter changes.
ui_test_expect_splitter_gif_locks :: proc(
    t: ^testing.T, runtime: ^viewmodel.Euclid_Ui_Runtime_State) {
    expected_vertical := f32(theme.WORLD_MIN_WIDTH)
    testing.expect(t, !uisplitter.set_splitter_positions(
        &runtime^.layout, &runtime^.input.press_owner,
        worldmodel.VIEW_WIDTH, viewmodel.WINDOW_HEIGHT, {
            requested = true,
        }))
    testing.expect_value(t, runtime^.layout.vertical_split_x, expected_vertical)
    testing.expect(t, !uisplitter.set_splitter_positions(
        &runtime^.layout, &runtime^.input.press_owner,
        worldmodel.VIEW_WIDTH, viewmodel.WINDOW_HEIGHT, {
            phase = .Recording,
        }))
    testing.expect_value(t, runtime^.layout.vertical_split_x, expected_vertical)
}

//   Verify resize derives split pixels from intent and releases stale UI capture.
@(test)
window_resize_preserves_split_ratios_and_releases_capture :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = 1280,
                height = 720,
            },
            landscape = {
                vertical_ratio = 0.703125,
                horizontal_ratio = f32(500) / f32(720),
            },
            vertical_split_x = 900,
            horizontal_split_y = 500,
        },
        input = {
            press_owner = {
                active = true,
                kind = .Splitter,
                id = uisplitter.SPLITTER_VERTICAL_PRESS_ID,
            },
        },
        library = {
            tree = {
                scroll_dragging = true,
            },
        },
        presentation = {
            selection = {
                dragging = true,
            },
        },
    }

    testing.expect(t, ui_apply_window_metrics(&runtime, {
        width = 1024,
        height = 768,
    }))
    testing.expect_value(t, runtime.layout.vertical_split_x, f32(720))
    testing.expect(t, abs(runtime.layout.horizontal_split_y - f32(533.3333)) < 0.001)
    testing.expect(t, !runtime.input.press_owner.active)
    testing.expect(t, !runtime.library.tree.scroll_dragging)
    testing.expect(t, !runtime.presentation.selection.dragging)
}

//   Verify entering portrait restores its split and accordion intent.
@(test)
layout_transition_restores_portrait_state :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = 1280,
                height = 720,
            },
            layout_preference = .Auto,
            landscape = {
                vertical_ratio = 0.7,
                horizontal_ratio = 0.6,
                active_section = .Settings,
            },
            portrait = {
                world_height_ratio = 0.45,
                active_section = .Save_Gif,
                entered = true,
            },
            current_layout_mode = .Landscape,
            active_accordion_section = .Settings,
        },
        input = {
            press_owner = {
                active = true,
                kind = .Splitter,
                id = uisplitter.SPLITTER_VERTICAL_PRESS_ID,
            },
        },
    }

    testing.expect(t, ui_apply_window_metrics(&runtime, {
        width = 640,
        height = 720,
    }))
    testing.expect_value(t, runtime.layout.current_layout_mode,
        viewmodel.Ui_Layout_Mode.Portrait)
    testing.expect_value(t, runtime.layout.horizontal_split_y, f32(324))
    testing.expect_value(t, runtime.layout.active_accordion_section,
        viewmodel.Ui_Accordion_Section.Save_Gif)
    testing.expect(t, runtime.layout.portrait.entered)
    testing.expect(t, !runtime.input.press_owner.active)
}

//   Verify first portrait entry selects View regardless of unentered memory.
@(test)
layout_first_portrait_entry_selects_view :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = 1280,
                height = 720,
            },
            layout_preference = .Auto,
            landscape = {
                active_section = .Library,
            },
            portrait = {
                world_height_ratio = 0.5,
                active_section = .Settings,
            },
            current_layout_mode = .Landscape,
            active_accordion_section = .Library,
        },
    }
    testing.expect(t, ui_apply_window_metrics(&runtime, {
        width = 640,
        height = 720,
    }))
    testing.expect_value(t, runtime.layout.active_accordion_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect_value(t, runtime.layout.portrait.active_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect(t, runtime.layout.portrait.entered)
}

//   Verify returning to landscape preserves portrait edits and restores landscape.
@(test)
layout_transition_restores_landscape_state :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        layout = {
            window = {
                width = 640,
                height = 720,
            },
            layout_preference = .Auto,
            landscape = {
                vertical_ratio = 0.7,
                horizontal_ratio = 0.6,
                active_section = .Settings,
            },
            portrait = {
                world_height_ratio = 0.5,
                active_section = .Library,
                entered = true,
            },
            current_layout_mode = .Portrait,
            active_accordion_section = .Library,
            horizontal_split_y = 360,
        },
    }
    testing.expect(t, ui_apply_window_metrics(&runtime, {
        width = 1280,
        height = 720,
    }))
    testing.expect_value(t, runtime.layout.current_layout_mode,
        viewmodel.Ui_Layout_Mode.Landscape)
    testing.expect_value(t, runtime.layout.vertical_split_x, f32(896))
    testing.expect(t, abs(runtime.layout.horizontal_split_y - f32(432)) < 0.001)
    testing.expect_value(t, runtime.layout.active_accordion_section,
        viewmodel.Ui_Accordion_Section.Settings)
    testing.expect_value(t, runtime.layout.portrait.world_height_ratio, f32(0.5))
    testing.expect_value(t, runtime.layout.portrait.active_section,
        viewmodel.Ui_Accordion_Section.Library)
}

//   Verify programmatic presentation scrolling clears capture and rejects Terminal.
@(test)
scenario_presentation_scroll_follows_ui_policy :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.julia_interface = &state^.julia_interface_slots[0]
    animation := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(animation)
    state^.julia_interface^.selected_animation = animation
    state^.ui_runtime.presentation.visible = true
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Scrollbar,
        id = uipresentation.UI_PRESENTATION_SCROLLBAR_ID,
    }
    state^.ui_runtime.presentation.scroll_dragging = true
    state^.ui_runtime.presentation.scroll_drag_off = 12

    testing.expect(t, uipresentation.set_presentation_scroll_position(state, -40))
    testing.expect_value(t, state^.ui_runtime.presentation.text_scroll_y, f32(0))
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
    testing.expect(t, !state^.ui_runtime.presentation.scroll_dragging)

    animation^.node_kind = .Terminal
    testing.expect(t, !uipresentation.set_presentation_scroll_position(state, 40))
    testing.expect_value(t, state^.ui_runtime.presentation.text_scroll_y, f32(0))
}

//   Verify UI region validation rejects negative dimensions.
@(test)
validate_ui_regions_rejects_negative_dimensions :: proc(t: ^testing.T) {
    // Ensures region validation fails when any panel rectangle has negative width or height.
    regions: viewmodel.Ui_Regions = {}
    regions.world_rect = {
        x = 0,
        y = 0,
        width = -1,
        height = 10,
    }

    testing.expect(t, !uiregions.validate_ui_regions(regions))

    regions.world_rect = {
        x = 0,
        y = 0,
        width = 1,
        height = 10,
    }
    regions.accordion_rect = {
        x = 0,
        y = 0,
        width = 10,
        height = -1,
    }
    testing.expect(t, !uiregions.validate_ui_regions(regions))
}

//   Verify the scrollbar thumb math clamps and positions correctly.
@(test)
scrollbar_thumb_math_clamps_and_positions_correctly :: proc(t: ^testing.T) {
    // Checks scrollbar thumb sizing and placement clamp correctly across top, bottom, and constructed panel geometry.
    thumb_h := uiwidgets.scrollbar_thumb_height(100, 1000, 24)
    testing.expect(t, thumb_h >= 24)
    testing.expect(t, thumb_h <= 100)

    y_top := uiwidgets.scrollbar_thumb_y(50, 100, thumb_h, 0, 300)
    y_bottom := uiwidgets.scrollbar_thumb_y(50, 100, thumb_h, 300, 300)
    testing.expect_value(t, y_top, f32(50))
    testing.expect_value(t, y_bottom, f32(150) - thumb_h)

    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 200,
        height = 120,
    }
    scrollbar := uiwidgets.build_vertical_scrollbar({
        panel = panel,
        content_h = 480,
        scroll_y = 60,
        max_scroll = 360,
    }, 8, 24)
    testing.expect(t, scrollbar.has_scrollbar)
    testing.expect_value(t, scrollbar.track_rect.x, panel.x + panel.width - 8)
    testing.expect_value(t, scrollbar.thumb_height, scrollbar.thumb_rect.height)
}

// Verify prepared scrolling owns the full track and applies wheel exactly once.
@(test)
scroll_container_update_reserves_track_and_wheel :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    result := uiwidgets.scroll_container_update({
        id = 1002,
        rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        content_height = 240,
        mouse_input = {
            mouse_position = {
                x = 106,
                y = 30,
            },
            mouse_wheel_delta = -1,
        },
        interaction_space_rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        wheel_step = 20,
        press_owner = &owner,
    })
    testing.expect(t, result.scrollbar.has_scrollbar)
    testing.expect(t, result.pointer_reserved)
    testing.expect(t, result.wheel_consumed)
    testing.expect_value(t, result.scroll_y_out, f32(20))
    testing.expect(t, result.changed)
    testing.expect(t, .Pointer in result.sources)
    testing.expect_value(t, result.minimum, f32(0))
    testing.expect_value(t, result.maximum, f32(160))
    testing.expect_value(t, result.orientation,
        viewmodel.Ui_Range_Orientation.Vertical)
    testing.expect_value(t, result.control_geometry.bounds, {
        x = 10,
        y = 20,
        width = 100,
        height = 80,
    })
    testing.expect_value(t, result.control_geometry.clip_bounds, {
        x = 10,
        y = 20,
        width = 100,
        height = 80,
    })
}

// Verify one scroll result coalesces pointer and composite semantic input.
@(test)
scroll_container_update_coalesces_input_sources :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    id := uisemantics.semantic_control_id(.Presentation, 7)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = id,
        kind = .Scroll_Page,
        amount = 1,
    }))
    result := uiwidgets.scroll_container_update({
        id = 1002,
        rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        content_height = 240,
        mouse_input = {
            mouse_position = {
                x = 20,
                y = 30,
            },
            mouse_wheel_delta = -1,
        },
        interaction_space_rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        wheel_step = 20,
        press_owner = &owner,
        semantic_focus = semantic,
        semantic_id = id,
    })
    testing.expect_value(t, result.scroll_y_out, f32(80))
    testing.expect(t, .Pointer in result.sources)
    testing.expect(t, .Semantic in result.sources)
}

// Verify reusable integer range operations normalize, round, and clamp values.
@(test)
integer_range_operations_are_bounded :: proc(t: ^testing.T) {
    spec := uiwidgets.range_integer_spec(10, 0, -2, -5)
    testing.expect_value(t, spec, {
        minimum = 0,
        maximum = 10,
        step = 2,
        page_step = 5,
    })
    testing.expect_value(t, uiwidgets.range_integer_step(9, 1, spec), 10)
    testing.expect_value(t, uiwidgets.range_integer_step(2, -1, spec, true), 0)
    testing.expect_value(t, uiwidgets.range_integer_from_normalized(0.55, spec), 6)
    testing.expect_value(t, uiwidgets.range_integer_normalized(5, spec), f32(0.5))
}

// Verify thumb capture survives pointer exit and clears on physical release.
scroll_container_drag_test_update :: proc(
    owner: ^viewmodel.Ui_Press_Owner_State,
    state: uiwidgets.Scroll_Container_State,
    mouse_input: input.Input_Frame,
    scroll_y: f32 = 0) -> uiwidgets.Scroll_Container_Update_Result {
    return uiwidgets.scroll_container_update({
        id = 1002,
        rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        scroll_y_in = scroll_y,
        content_height = 240,
        mouse_input = mouse_input,
        interaction_space_rect = {
            x = 10,
            y = 20,
            width = 100,
            height = 80,
        },
        wheel_step = 20,
        press_owner = owner,
        state_in = state,
    })
}

// Verify thumb capture survives pointer exit and clears on physical release.
@(test)
scroll_container_update_retains_drag_outside_track :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    pressed := scroll_container_drag_test_update(&owner, {}, {
        mouse_position = {
            x = 106,
            y = 21,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    testing.expect(t, pressed.state_out.is_dragging_thumb)
    testing.expect(t, pressed.pointer_reserved)

    dragged := scroll_container_drag_test_update(&owner, pressed.state_out, {
        mouse_position = {
            x = 200,
            y = 95,
        },
        mouse_down = {.Left},
    })
    testing.expect(t, dragged.state_out.is_dragging_thumb)
    testing.expect(t, dragged.pointer_reserved)
    testing.expect_value(t, dragged.scroll_y_out, f32(160))

    released := scroll_container_drag_test_update(&owner, dragged.state_out, {
        mouse_position = {
            x = 200,
            y = 95,
        },
        mouse_released = {.Left},
    }, dragged.scroll_y_out)
    testing.expect(t, !released.state_out.is_dragging_thumb)
    testing.expect(t, !owner.active)
}

// Verify Terminal wheel policy gives track and Shift override priority over the child.
@(test)
terminal_scroll_wheel_routes_to_one_owner :: proc(t: ^testing.T) {
    frame: input.Input_Frame = {
        mouse_wheel_delta = -2,
    }
    testing.expect_value(t,
        uiterminal.terminal_scroll_wheel_delta(frame, false, false), f32(-2))
    testing.expect_value(t,
        uiterminal.terminal_scroll_wheel_delta(frame, false, true), f32(0))
    testing.expect_value(t,
        uiterminal.terminal_scroll_wheel_delta(frame, true, true), f32(-2))

    frame.mouse_modifiers = {.Shift}
    testing.expect_value(t,
        uiterminal.terminal_scroll_wheel_delta(frame, false, true), f32(-2))
}

// Verify scrollbar routing blocks all uncaptured Terminal pointer input.
@(test)
terminal_scrollbar_filter_blocks_uncaptured_pointer :: proc(t: ^testing.T) {
    bounds: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 100,
        height = 80,
    }
    filtered := uiterminal.terminal_filter_content_pointer({
        mouse_position = {
            x = 106,
            y = 30,
        },
        mouse_moved = true,
        mouse_pressed = {.Left},
        mouse_released = {.Left},
        mouse_down = {.Left},
        mouse_wheel_delta = -1,
        terminal_mouse_inside = true,
        terminal_mouse_owned = true,
        terminal_mouse_position_valid = true,
        terminal_mouse_position = {
            column = 12,
            row = 3,
        },
    }, bounds, false, false)
    testing.expect(t, !filtered.mouse_moved)
    testing.expect(t, card(filtered.mouse_pressed) == 0)
    testing.expect(t, card(filtered.mouse_released) == 0)
    testing.expect(t, card(filtered.mouse_down) == 0)
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(0))
    testing.expect(t, !filtered.terminal_mouse_inside)
    testing.expect(t, !filtered.terminal_mouse_owned)
    testing.expect(t, !filtered.terminal_mouse_position_valid)
    testing.expect_value(t, filtered.mouse_position, {
        x = bounds.x - 1,
        y = bounds.y - 1,
    })
}

// Verify local capture retains its real release point but cannot start another press.
@(test)
terminal_scrollbar_filter_preserves_local_release :: proc(t: ^testing.T) {
    bounds: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 100,
        height = 80,
    }
    frame: input.Input_Frame = {
        mouse_position = {
            x = 106,
            y = 30,
        },
        mouse_pressed = {.Left},
        mouse_released = {.Left},
        mouse_wheel_delta = -1,
    }
    filtered := uiterminal.terminal_filter_content_pointer(frame, bounds, true, false)
    testing.expect_value(t, filtered.mouse_position, frame.mouse_position)
    testing.expect(t, card(filtered.mouse_pressed) == 0)
    testing.expect(t, .Left in filtered.mouse_released)
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(0))
}

// Verify child capture retains routed drag and release data outside content.
@(test)
terminal_scrollbar_filter_preserves_child_capture :: proc(t: ^testing.T) {
    bounds: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 100,
        height = 80,
    }
    filtered := uiterminal.terminal_filter_content_pointer({
        mouse_position = {
            x = 106,
            y = 30,
        },
        mouse_moved = true,
        mouse_pressed = {.Middle},
        mouse_released = {.Left},
        mouse_down = {.Left},
        mouse_wheel_delta = -1,
        terminal_mouse_owned = true,
        terminal_mouse_position_valid = true,
        terminal_mouse_position = {
            column = 12,
            row = 3,
        },
    }, bounds, false, true)
    testing.expect(t, filtered.mouse_moved)
    testing.expect(t, card(filtered.mouse_pressed) == 0)
    testing.expect(t, .Left in filtered.mouse_released)
    testing.expect(t, .Left in filtered.mouse_down)
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(0))
    testing.expect(t, filtered.terminal_mouse_owned)
    testing.expect(t, filtered.terminal_mouse_position_valid)
    testing.expect_value(t, filtered.terminal_mouse_position.column, 12)
}

//   Seed one tree node with a name and optional children for testing.
seed_tree_node :: proc(
    node: ^bridgemodel.Euclid_Julia_Animation_Interface,
    parent: ^bridgemodel.Euclid_Julia_Animation_Interface,
    first_child: ^bridgemodel.Euclid_Julia_Animation_Interface,
    next_sibling: ^bridgemodel.Euclid_Julia_Animation_Interface,
    expanded: bool) {

    node^.parent = parent
    node^.first_child = first_child
    node^.next_sibling = next_sibling
    node^.is_expanded = expanded
}

//   Verify the tree row count respects each node's expansion state.
@(test)
tree_row_count_respects_expansion_state :: proc(t: ^testing.T) {
    // Verifies visible tree row counting respects node expansion state and first-child expansion helper behavior.
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_tail = &nodes[2]
    ji.animation_count = 3

    nodes[0].next_in_registry = &nodes[1]
    nodes[1].next_in_registry = &nodes[2]

    // root(0) -> child(1) -> sibling(2)
    seed_tree_node(&nodes[0], nil, &nodes[1], nil, true)
    seed_tree_node(&nodes[1], &nodes[0], nil, &nodes[2], false)
    seed_tree_node(&nodes[2], &nodes[0], nil, nil, false)

    count_expanded := uilibrary.count_visible_tree_rows_all_roots(&ji)
    testing.expect_value(t, count_expanded, 3)

    nodes[0].is_expanded = false
    count_collapsed := uilibrary.count_visible_tree_rows_all_roots(&ji)
    testing.expect_value(t, count_collapsed, 1)

    testing.expect_value(t, uilibrary.expanded_first_child(&nodes[1]), nil)
    nodes[0].is_expanded = true
    testing.expect_value(t, uilibrary.expanded_first_child(&nodes[0]), &nodes[1])
}

// Verify search topology retains ancestors and derives expansion without mutation.
@(test)
tree_search_policy_retains_ancestors_without_changing_expansion :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)
    nodes[0].next_in_registry = &nodes[1]
    nodes[1].next_in_registry = &nodes[2]
    nodes[0].stable_id[0] = 1
    nodes[1].stable_id[0] = 2
    nodes[2].stable_id[0] = 3
    seed_tree_node(&nodes[0], nil, &nodes[1], nil, false)
    seed_tree_node(&nodes[1], &nodes[0], nil, &nodes[2], false)
    seed_tree_node(&nodes[2], &nodes[0], nil, nil, false)
    search: viewmodel.Library_Search_State
    defer viewmodel.library_search_destroy(&search)
    testing.expect(t, viewmodel.library_search_reserve_ids(&search, false, 2))
    search.active = true
    search.visible_id_count = 2
    search.visible_ids[0] = nodes[0].stable_id
    search.visible_ids[1] = nodes[2].stable_id
    policy: uilibrary.Tree_Visibility_Policy = {
        search = &search,
    }

    testing.expect_value(t, uilibrary.count_visible_tree_rows_all_roots(&ji, policy), 2)
    testing.expect(t, uilibrary.tree_node_is_effectively_expanded(policy, &nodes[0]))
    testing.expect(t, !nodes[0].is_expanded)
    row, found := uilibrary.tree_visible_row(&ji, &nodes[2], policy)
    testing.expect(t, found)
    testing.expect_value(t, row, 1)
}

// Verify Library search layout reserves correction rows only when populated.
@(test)
library_search_layout_reserves_only_visible_rows :: proc(t: ^testing.T) {
    plain := uilibrary.library_search_layout({
        x = 10,
        y = 20,
        width = 240,
        height = 180,
    }, false)
    testing.expect_value(t, plain.input.height, uilibrary.LIBRARY_SEARCH_INPUT_HEIGHT)
    testing.expect_value(t, plain.suggestion_prompt.height, f32(0))
    testing.expect_value(t, plain.suggestion.height, f32(0))
    testing.expect_value(t, plain.tree.y, plain.input.y + plain.input.height)
    suggested := uilibrary.library_search_layout({
        x = 10,
        y = 20,
        width = 240,
        height = 180,
    }, true)
    testing.expect_value(t, suggested.suggestion_prompt.height,
        uilibrary.LIBRARY_SEARCH_PROMPT_HEIGHT)
    testing.expect_value(t, suggested.suggestion.height,
        uilibrary.LIBRARY_SEARCH_SUGGESTION_HEIGHT)
    testing.expect(t, suggested.suggestion.x > suggested.suggestion_prompt.x)
    testing.expect_value(t, suggested.tree.y,
        suggested.suggestion.y + suggested.suggestion.height)
    testing.expect(t, suggested.tree.height >= 0)
}

// Verify Library Search status remains bounded to meaningful milestones.
@(test)
library_search_status_reports_results_and_empty_queries :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    storage: [64]u8
    search: viewmodel.Library_Search_State
    testing.expect_value(t,
        uilibrary.library_search_status_text(state, &search, storage[:]), "")
    search.query[0] = 'x'
    search.query_length = 1
    testing.expect_value(t,
        uilibrary.library_search_status_text(state, &search, storage[:]),
        "Searching animations")
    search.active = true
    testing.expect_value(t,
        uilibrary.library_search_status_text(state, &search, storage[:]),
        "No matching animations")
    search.total_match_count = 42
    search.more_available = true
    testing.expect_value(t,
        uilibrary.library_search_status_text(state, &search, storage[:]),
        "Matching animations: 42 or more")
}

// Verify the spoken suggestion action identifies its proposed correction.
@(test)
library_search_suggestion_label_names_target :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    storage: [64]u8
    testing.expect_value(t,
        uilibrary.library_search_suggestion_label(state, "Elements", storage[:]),
        "Use suggested search: Elements")
}

// Verify edits debounce, Enter bypasses debounce, and clear restores ordinary state.
@(test)
library_search_input_policy_handles_edit_submit_and_clear :: proc(t: ^testing.T) {
    search: viewmodel.Library_Search_State = {
        query_length = 4,
        active = true,
        visible_id_count = 2,
        suggestion_length = 3,
    }
    uilibrary.library_search_apply_input(&search, {
        changed = true,
    })
    testing.expect_value(t, search.generation, u64(1))
    testing.expect(t, search.query_dirty && !search.active)
    testing.expect_value(t, search.debounce_remaining_seconds,
        uilibrary.LIBRARY_SEARCH_DEBOUNCE_SECONDS)
    uilibrary.library_search_apply_input(&search, {
        submit_requested = true,
    })
    testing.expect(t, search.submit_requested)
    testing.expect_value(t, search.debounce_remaining_seconds, f32(0))
    uilibrary.library_search_clear_query(&search)
    testing.expect_value(t, search.query_length, 0)
    testing.expect(t, !search.query_dirty && !search.active)
    testing.expect_value(t, search.visible_id_count, 0)
}

// Verify keyboard suggestion activation replaces the full bounded query.
@(test)
library_search_suggestion_replaces_query_and_submits :: proc(t: ^testing.T) {
    search: viewmodel.Library_Search_State = {
        query_length = 3,
        suggestion_length = len("perpendicular"),
    }
    copy(search.query[:], "bad")
    copy(search.suggestion[:], "perpendicular")
    uilibrary.library_search_apply_suggestion(&search)
    testing.expect_value(t, string(search.query[:search.query_length]),
        "perpendicular")
    testing.expect(t, search.query_dirty && search.submit_requested)
    testing.expect_value(t, search.input.cursor_byte, search.query_length)
}

// Verify Search accepts Right only at a collapsed end caret and never uses Tab.
@(test)
library_search_suggestion_key_requires_collapsed_end_caret :: proc(t: ^testing.T) {
    search: viewmodel.Library_Search_State = {
        query_length = 3,
        suggestion_length = 4,
        input = {
            cursor_byte = 3,
            anchor_byte = 3,
        },
    }
    copy(search.query[:], "bad")
    copy(search.suggestion[:], "line")
    right: [1]input.Input_Event = {{
        kind = .Press,
        key = .Right,
    }}
    policy: uiwidgets.Input_Box_Edit_Policy = {
        end_suggestion = "line",
    }
    target: uiwidgets.Input_Box_Edit_Target = {
        bytes = search.query[:],
        length = &search.query_length,
    }
    result := uiwidgets.input_box_apply_edit_keyboard(&search.input, target, {
        events = right[:],
    }, {
        policy = policy,
    })
    testing.expect(t, result.suggestion_accepted)
    search.input.anchor_byte = 1
    result = uiwidgets.input_box_apply_edit_keyboard(&search.input, target, {
        events = right[:],
    }, {
        policy = policy,
    })
    testing.expect(t, !result.suggestion_accepted)
    search.input.anchor_byte = search.input.cursor_byte
    tab: [1]input.Input_Event = {{
        kind = .Press,
        key = .Tab,
    }}
    result = uiwidgets.input_box_apply_edit_keyboard(&search.input, target, {
        events = tab[:],
    }, {
        policy = policy,
    })
    testing.expect(t, !result.suggestion_accepted)
}

// Verify Unicode acceptance is a normal debounced search edit, not a correction submit.
@(test)
library_search_unicode_acceptance_debounces_once :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    search := &state^.ui_runtime.library.search
    copy(search^.query[:], "\\alpha")
    search^.query_length = len("\\alpha")
    search^.input = {
        cursor_byte = search^.query_length,
        anchor_byte = search^.query_length,
    }
    search^.active = true
    search^.suggestion_length = len("line")
    copy(search^.suggestion[:], "line")
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uilibrary.LIBRARY_SEARCH_INPUT_ID,
    }
    unchanged := uilibrary.prepare_library_search(state, {
        x = 0,
        y = 0,
        width = 240,
        height = 180,
    }, {})
    testing.expect_value(t, unchanged.input.unicode_completion.text, "α")
    testing.expect_value(t, search^.generation, u64(0))
    testing.expect_value(t, string(search^.query[:search^.query_length]), "\\alpha")
    events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .Right,
        },
        {
            kind = .Press,
            key = .Right,
        },
    }
    accepted := uilibrary.prepare_library_search(state, {
        x = 0,
        y = 0,
        width = 240,
        height = 180,
    }, {
        events = events[:],
    })
    testing.expect(t, accepted.input.changed && !accepted.input.suggestion_accepted)
    testing.expect_value(t, string(search^.query[:search^.query_length]), "α")
    testing.expect_value(t, search^.generation, u64(1))
    testing.expect(t, search^.query_dirty && !search^.active && !search^.submit_requested)
    testing.expect_value(t, search^.debounce_remaining_seconds,
        uilibrary.LIBRARY_SEARCH_DEBOUNCE_SECONDS)
}

// Verify spelling corrections still submit immediately through the same ordered editor.
@(test)
library_search_keyboard_correction_preserves_submit :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    search := &state^.ui_runtime.library.search
    copy(search^.query[:], "bad")
    search^.query_length = 3
    search^.input = {
        cursor_byte = 3,
        anchor_byte = 3,
    }
    copy(search^.suggestion[:], "line")
    search^.suggestion_length = 4
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uilibrary.LIBRARY_SEARCH_INPUT_ID,
    }
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = .Right,
    }}
    result := uilibrary.prepare_library_search(state, {
        x = 0,
        y = 0,
        width = 240,
        height = 180,
    }, {
        events = events[:],
    })
    testing.expect(t, result.input.suggestion_accepted)
    testing.expect_value(t, string(search^.query[:search^.query_length]), "line")
    testing.expect(t, search^.submit_requested && search^.query_dirty)
    testing.expect_value(t, search^.debounce_remaining_seconds, f32(0))
}

// Verify integer sliders apply addressed keyboard commands through normal clamping.
@(test)
integer_slider_applies_semantic_keyboard_step :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
    }
    value := 2
    id := uisemantics.semantic_control_id(.Gif_Control, 6201)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect(t, uisemantics.semantic_append_command(semantic, {
        target = id,
        kind = .Increment,
    }))
    result := uiwidgets.update_settings_integer_slider({
        panel = {
            x = 0,
            y = 0,
            width = 200,
            height = 100,
        },
        row_y = 0,
        press_owner = &runtime.input.press_owner,
        semantic_focus = runtime.semantic_focus,
        press_id = 6201,
        label = "Output scale",
        value = value,
        min_value = 1,
        max_value = 4,
        semantic_domain = .Gif_Control,
    })
    testing.expect_value(t, result.value, 3)
    testing.expect_value(t, value, 2)
    testing.expect(t, result.changed)
    testing.expect(t, .Semantic in result.sources)
    testing.expect(t, .Pointer not_in result.sources)
    testing.expect_value(t, result.minimum, 1)
    testing.expect_value(t, result.maximum, 4)
    testing.expect_value(t, result.track, {
        x = 8,
        y = 22,
        width = 184,
        height = 8,
    })
    testing.expect_value(t, result.control_geometry.bounds, {
        x = 8,
        y = 16,
        width = 184,
        height = 20,
    })
    testing.expect_value(t, result.control_geometry.clip_bounds, {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    })
    testing.expect(t, result.knob.width > result.track.height)
}

//   Verify tree row lookup follows visible depth-first order across roots.
@(test)
tree_visible_row_follows_draw_order :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [4]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)
    for index in 0..<len(nodes) - 1 {
        nodes[index].next_in_registry = &nodes[index + 1]
    }
    seed_tree_node(&nodes[0], nil, &nodes[1], nil, true)
    seed_tree_node(&nodes[1], &nodes[0], nil, &nodes[2], false)
    seed_tree_node(&nodes[2], &nodes[0], nil, nil, false)
    seed_tree_node(&nodes[3], nil, nil, nil, false)

    row, found := uilibrary.tree_visible_row(&ji, &nodes[2])
    testing.expect(t, found)
    testing.expect_value(t, row, 2)
    row, found = uilibrary.tree_visible_row(&ji, &nodes[3])
    testing.expect(t, found)
    testing.expect_value(t, row, 3)

    nodes[0].is_expanded = false
    _, found = uilibrary.tree_visible_row(&ji, &nodes[2])
    testing.expect(t, !found)
}

// Seed a selected Library root and named child for composite-publication assertions.
tree_semantic_hierarchy_fixture :: proc(
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[2]bridgemodel.Euclid_Julia_Animation_Interface) {
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes^)
    ji.selected_animation = &nodes[0]
    nodes[0].next_in_registry = &nodes[1]
    nodes[0].stable_id[0] = 1
    nodes[1].stable_id[0] = 2
    nodes[0].name = "Book I"
    nodes[1].name = "Proposition I"
    seed_tree_node(&nodes[0], nil, &nodes[1], nil, true)
    seed_tree_node(&nodes[1], &nodes[0], nil, nil, false)
}

// Verify committed tree relations, traversal ownership, and child position metadata.
tree_semantic_expect_composite_hierarchy :: proc(
    t: ^testing.T, snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    nodes: ^[2]bridgemodel.Euclid_Julia_Animation_Interface) {
    testing.expect_value(t, snapshot^.node_count, 4)
    tree_index := uisemantics.semantic_node_index(snapshot, uilibrary.tree_semantic_id())
    testing.expect(t, tree_index >= 0)
    tree := snapshot^.nodes[tree_index]
    testing.expect(t, .Tab_Stop in tree.states)
    testing.expect_value(t, tree.active_descendant,
        uilibrary.tree_item_semantic_id(&nodes[0]))
    child_index := uisemantics.semantic_node_index(snapshot,
        uilibrary.tree_item_semantic_id(&nodes[1]))
    testing.expect(t, child_index >= 0)
    child := snapshot^.nodes[child_index]
    testing.expect_value(t, child.parent, uilibrary.tree_item_semantic_id(&nodes[0]))
    testing.expect_value(t, child.level, u32(2))
    testing.expect_value(t, child.position_in_set, u32(1))
    testing.expect_value(t, child.set_size, u32(1))
    testing.expect(t, .Tab_Stop not_in child.states)
}

// Verify the Library tree publishes one Tab stop with UUID-backed descendants.
@(test)
tree_semantics_publish_composite_hierarchy :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
    }
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [2]bridgemodel.Euclid_Julia_Animation_Interface
    tree_semantic_hierarchy_fixture(&ji, &nodes)
    runtime.library.tree.selected_item_id = nodes[0].stable_id
    scroll_y: f32

    testing.expect(t, uisemantics.semantic_begin(semantic))
    prepared: uilibrary.Tree_List_Preparation
    uilibrary.prepare_tree_list_panel({
        ji = &ji,
        ui_runtime = &runtime,
        list_panel = {
            x = 0,
            y = 0,
            width = 200,
            height = 100,
        },
        scroll_y = &scroll_y,
    }, &prepared)
    testing.expect_value(t, runtime.library.tree.projection.items[1].first_child, 2)
    testing.expect(t, runtime.library.tree.projection.items[1].expanded)
    testing.expect_value(t, prepared.layout.count, 3)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    tree_semantic_expect_composite_hierarchy(
        t, uisemantics.semantic_snapshot(semantic), &nodes)
}

// Build the semantic tree fixture used by the command-routing test.
tree_semantic_commands_fixture :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: []bridgemodel.Euclid_Julia_Animation_Interface,
    scroll_y: ^f32) -> uilibrary.Tree_List_Params {
    runtime^.semantic_focus = semantic
    ji^.animation_head = &nodes[0]
    ji^.animation_count = len(nodes)
    ji^.selected_animation = &nodes[0]
    for index in 0..<len(nodes) {
        nodes[index].stable_id[0] = byte(index + 1)
        if index + 1 < len(nodes) {
            nodes[index].next_in_registry = &nodes[index + 1]
        }
    }
    seed_tree_node(&nodes[0], nil, &nodes[1], nil, true)
    seed_tree_node(&nodes[1], &nodes[0], nil, &nodes[2], false)
    seed_tree_node(&nodes[2], &nodes[0], nil, nil, false)
    return uilibrary.Tree_List_Params{
        ji = ji,
        ui_runtime = runtime,
        list_panel = {
            x = 0,
            y = 0,
            width = 200,
            height = theme.TREE_ROW_HEIGHT,
        },
        scroll_y = scroll_y,
    }
}

// Verify routed tree commands move, reveal, and select through existing state.
@(test)
tree_semantic_commands_roam_and_select :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
    }
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    scroll_y: f32
    params := tree_semantic_commands_fixture(semantic, &runtime, &ji, nodes[:], &scroll_y)
    prepared: uilibrary.Tree_List_Preparation
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uilibrary.prepare_tree_list_panel(params, &prepared)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    semantic^.logical_focus = uilibrary.tree_semantic_id()

    _ = uisemantics.semantic_route_keyboard(semantic, {
        events = {{
            kind = .Press,
            key = .End,
        }},
    })
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uilibrary.prepare_tree_list_panel(params, &prepared)
    testing.expect_value(t, semantic^.active_tree_item, nodes[2].stable_id)
    testing.expect_value(t, scroll_y, theme.TREE_ROW_HEIGHT * 3)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)

    _ = uisemantics.semantic_route_keyboard(semantic, {
        events = {{
            kind = .Press,
            key = .Enter,
        }},
    })
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uilibrary.prepare_tree_list_panel(params, &prepared)
    testing.expect_value(t, ji.selected_animation, &nodes[2])
    testing.expect(t, nodes[2].is_selected)
}

// Verify item-addressed native commands mutate their stable branch, not the roving item.
@(test)
tree_semantic_commands_target_addressed_branch :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
    }
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)
    for index in 0..<len(nodes) {
        nodes[index].stable_id[0] = byte(index + 1)
        if index + 1 < len(nodes) {
            nodes[index].next_in_registry = &nodes[index + 1]
        }
    }
    seed_tree_node(&nodes[0], nil, nil, &nodes[1], false)
    seed_tree_node(&nodes[1], nil, &nodes[2], nil, true)
    seed_tree_node(&nodes[2], &nodes[1], nil, nil, false)
    semantic^.active_tree_item = nodes[0].stable_id
    semantic^.commands[0] = {
        target = uilibrary.tree_item_semantic_id(&nodes[1]),
        kind = .Toggle,
    }
    semantic^.command_count = 1
    scroll_y: f32
    params: uilibrary.Tree_List_Params = {
        ji = &ji,
        ui_runtime = &runtime,
        list_panel = {
            x = 0,
            y = 0,
            width = 200,
            height = theme.TREE_ROW_HEIGHT,
        },
        scroll_y = &scroll_y,
    }
    testing.expect(t, uilibrary.tree_projection_prepare(params))

    active := uilibrary.tree_apply_semantic_commands(params)

    testing.expect(t, !runtime.library.tree.projection.items[2].expanded)
    testing.expect_value(t, active, runtime.library.tree.projection.items[2])
    testing.expect_value(t, semantic^.active_tree_item, nodes[1].stable_id)
}

// Verify the roving tree descendant is identified only for keyboard-visible focus.
@(test)
tree_keyboard_active_descendant_is_visible :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = semantic,
    }
    node: bridgemodel.Euclid_Julia_Animation_Interface = {}
    node.stable_id[0] = 1
    semantic^.window_focused = true
    semantic^.focus_origin = .Keyboard
    semantic^.logical_focus = uilibrary.tree_semantic_id()
    semantic^.active_tree_item = node.stable_id

    testing.expect(t, uilibrary.tree_item_is_keyboard_active(&runtime, &node))
    semantic^.focus_origin = .Pointer
    testing.expect(t, !uilibrary.tree_item_is_keyboard_active(&runtime, &node))
    semantic^.focus_origin = .Keyboard
    semantic^.window_focused = false
    testing.expect(t, !uilibrary.tree_item_is_keyboard_active(&runtime, &node))
}

// Verify document replacement preserves keyboard focus on the document surface.
@(test)
presentation_semantics_reconcile_compilation_generation :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    state^.ui_runtime.input.interaction.logical_focus = {
        kind = .Presentation,
    }
    state^.dynview.compile_cache.compiled_revision = 12

    testing.expect(t, uisemantics.semantic_begin(semantic))
    uipresentation.register_presentation_semantics(state, {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    }, {})
    parent := uipresentation.presentation_semantic_id(state)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    semantic^.logical_focus = parent
    semantic^.focus_origin = .Keyboard

    state^.dynview.compile_cache.compiled_revision = 13
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uipresentation.register_presentation_semantics(state, {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    }, {})
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        semantic^.logical_focus, uipresentation.presentation_semantic_id(state))
    testing.expect_value(t, semantic^.focus_origin, viewmodel.Ui_Focus_Origin.Keyboard)
}

// Verify Terminal's editable descriptor excludes completion and output policy state.
@(test)
terminal_editable_descriptor_exposes_only_committed_input :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    bytes: [16]u8
    copy(bytes[:], "x=α")
    history: termhist.Termhist_State = {
        text = bytes[:],
        text_len = len("x=α"),
        cursor = len("x=α"),
        anchor = len("x=α"),
        content_revision = 9,
    }
    state^.terminal.history = &history
    state^.terminal.completion_preview_insertion = " + preview"
    scroll: uiwidgets.Scroll_Container_Update_Result = {
        view_rect = {
            x = 10,
            y = 20,
            width = 200,
            height = 100,
        },
        control_geometry = {
            bounds = {
                x = 10,
                y = 20,
                width = 200,
                height = 100,
            },
            clip_bounds = {
                x = 5,
                y = 6,
                width = 220,
                height = 130,
            },
        },
        scroll_y_out = 12,
    }
    descriptor, text_geometry := uiterminal.terminal_editable_text_adapter(state, {
        padded_bounds = {
            x = 14,
            y = 24,
            width = 192,
            height = 92,
        },
        line_height = 18,
        line_count = 3,
    }, scroll)
    testing.expect_value(t, descriptor.text, "x=α")
    testing.expect_value(t, descriptor.cursor_byte, len("x=α"))
    testing.expect_value(t, descriptor.anchor_byte, len("x=α"))
    testing.expect_value(t, descriptor.content_revision, u64(9))
    testing.expect(t, descriptor.text != state^.terminal.completion_preview_insertion)
    testing.expect_value(t, text_geometry.cursor_column, 3)
    testing.expect_value(t, text_geometry.selection.width, f32(0))
    testing.expect_value(t, text_geometry.control, scroll.control_geometry)
}

// Verify Terminal registration publishes one generation-scoped global stop.
@(test)
terminal_semantics_publish_single_surface :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    state^.terminal.animation_generation = 9
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uiterminal.register_terminal_semantics(state, {
        x = 5,
        y = 6,
        width = 200,
        height = 120,
    }, {})
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot,
        uiterminal.terminal_semantic_id(state))
    testing.expect(t, index >= 0)
    testing.expect_value(t, snapshot^.nodes[index].role,
        viewmodel.Ui_Node_Role.Terminal)
    testing.expect(t, .Tab_Stop in snapshot^.nodes[index].states)
    testing.expect(t, semantic_focus_matches_name(semantic, "terminal"))
}

//   Verify tree reveal scrolling moves only enough to expose the target row.
@(test)
tree_reveal_scroll_is_minimal_and_clamped :: proc(t: ^testing.T) {
    testing.expect_value(t, uilibrary.tree_reveal_scroll(44, 3, 66, 220), f32(44))
    testing.expect_value(t, uilibrary.tree_reveal_scroll(88, 2, 66, 220), f32(44))
    testing.expect_value(t, uilibrary.tree_reveal_scroll(0, 5, 66, 220), f32(66))
    testing.expect_value(t, uilibrary.tree_reveal_scroll(200, 0, 66, 220), f32(0))
    testing.expect_value(t, uilibrary.tree_reveal_scroll(30, 1, 100, 44), f32(0))
}

//   Verify a stable reveal request scrolls, cancels dragging, and is consumed.
@(test)
pending_tree_reveal_applies_display_state :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [2]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)
    nodes[0].next_in_registry = &nodes[1]
    nodes[0].stable_id[0] = 1
    nodes[1].stable_id[0] = 2
    ui_runtime: viewmodel.Euclid_Ui_Runtime_State = {
        library = {
            tree = {
                reveal_pending = true,
                reveal_stable_id = nodes[1].stable_id,
                scroll_dragging = true,
                scroll_drag_off = 5,
            },
        },
        input = {
            press_owner = {
                active = true,
                kind = .Scrollbar,
                id = 1003,
            },
        },
    }
    scroll_y: f32
    uilibrary.apply_pending_tree_reveal({
        ji = &ji,
        ui_runtime = &ui_runtime,
        list_panel = {
            height = theme.TREE_ROW_HEIGHT,
        },
        scroll_y = &scroll_y,
    }, theme.TREE_ROW_HEIGHT * 2)

    testing.expect_value(t, scroll_y, theme.TREE_ROW_HEIGHT)
    testing.expect(t, !ui_runtime.library.tree.reveal_pending)
    testing.expect(t, !ui_runtime.library.tree.scroll_dragging)
    testing.expect(t, !ui_runtime.input.press_owner.active)

    ui_runtime.library.tree.reveal_pending = true
    ui_runtime.library.tree.reveal_stable_id[0] = 3
    uilibrary.apply_pending_tree_reveal({
        ji = &ji,
        ui_runtime = &ui_runtime,
        list_panel = {
            height = theme.TREE_ROW_HEIGHT,
        },
        scroll_y = &scroll_y,
    }, theme.TREE_ROW_HEIGHT * 2)
    testing.expect(t, ui_runtime.library.tree.reveal_pending)
}

// Verify the header, body, and tab bar occupy stable vertical bands.
@(test)
accordion_layout_reserves_header_and_bottom_tabs :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 300,
        height = 500,
    }
    sections := uiaccordion.accordion_landscape_sections()
    layout := uiaccordion.accordion_layout(panel, sections, .Save_Gif)
    testing.expect_value(t, layout.settled_header.y, f32(26))
    testing.expect_value(t, layout.settled_header.height,
        theme.ACCORDION_HEADER_HEIGHT)
    testing.expect_value(t, layout.content.y,
        layout.settled_header.y + layout.settled_header.height)
    testing.expect_value(t, layout.content.height,
        panel.height - theme.ACCORDION_PANEL_INSET * 2 -
            theme.ACCORDION_TAB_BAR_HEIGHT -
            theme.ACCORDION_HEADER_HEIGHT)
    testing.expect_value(t, layout.tabs[0].y,
        layout.content.y + layout.content.height)
    testing.expect_value(t, layout.tabs[1].x,
        layout.tabs[0].x + layout.tabs[0].width)
    testing.expect_value(t, layout.tabs[2].x,
        layout.tabs[1].x + layout.tabs[1].width)
    testing.expect_value(t, layout.tabs[2].y, layout.tabs[0].y)
}

// Tab artwork stays 18 logical pixels in the compact navigation slots.
@(test)
accordion_tab_icons_use_compact_size :: proc(t: ^testing.T) {
    layout := uiaccordion.accordion_layout({
        x = 0,
        y = 0,
        width = 300,
        height = 300,
    }, uiaccordion.accordion_landscape_sections(), .Library)
    icon := uiwidgets.icon_button_icon_draw_rect(
        layout.tabs[0], theme.ACCORDION_TAB_ICON_SCALE)
    expected := theme.ACCORDION_TAB_ICON_SIZE
    testing.expect(t, abs(icon.width - expected) < 0.001)
    testing.expect(t, abs(icon.height - expected) < 0.001)
}

// Larger UI text expands the title strip without changing the icon bar.
@(test)
accordion_header_height_tracks_text_size_only_as_needed :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 300,
        height = 300,
    }
    sections := uiaccordion.accordion_landscape_sections()
    normal := uiaccordion.accordion_layout(panel, sections, .Library)
    larger_text := uiaccordion.accordion_layout(
        panel, sections, .Library, 1, 175)
    testing.expect_value(t, normal.settled_header.height,
        theme.ACCORDION_HEADER_HEIGHT)
    testing.expect_value(t, larger_text.settled_header.height, f32(40))
    testing.expect_value(t, larger_text.tabs, normal.tabs)
    testing.expect(t, larger_text.content.y > normal.content.y)
}

// Verify portrait tabs lead with the stable localized View label.
@(test)
accordion_portrait_descriptors_include_stable_view_label :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    sections := accordion_sections_for_layout(.Portrait, "Euclid's Elements", state)
    testing.expect_value(t, sections.count, 4)
    testing.expect_value(t, sections.items[0].section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect_value(t, sections.items[0].label, "View")
    testing.expect_value(t, sections.items[1].section,
        viewmodel.Ui_Accordion_Section.Library)
    testing.expect_value(t, sections.items[3].section,
        viewmodel.Ui_Accordion_Section.Settings)
    testing.expect_value(t,
        accordion_sections_for_layout(.Portrait, "", state).items[0].label, "View")
}

// Verify landscape retains three utility headers without a View descriptor.
@(test)
accordion_landscape_descriptors_remain_unchanged :: proc(t: ^testing.T) {
    sections := uiaccordion.accordion_landscape_sections()
    testing.expect_value(t, sections.count, 3)
    testing.expect_value(t, sections.items[0].section,
        viewmodel.Ui_Accordion_Section.Library)
    testing.expect_value(t, sections.items[1].section,
        viewmodel.Ui_Accordion_Section.Save_Gif)
    testing.expect_value(t, sections.items[2].section,
        viewmodel.Ui_Accordion_Section.Settings)
}

// Error decoration stays on the Settings tab in both layouts and is semantic.
accordion_user_data_error_sections :: proc(
    state: ^app_core.Euclid_General_State,
    mode: viewmodel.Ui_Layout_Mode) -> (
        uiaccordion.Accordion_Section_Set, geometry.Rectangle) {
    sections := accordion_sections_for_layout(mode, "Animation", state)
    settings_index := 2
    if mode == .Portrait {
        settings_index = 3
    }
    layout := uiaccordion.accordion_layout({
        x = 10,
        y = 20,
        width = 300,
        height = 500,
    }, sections, .Library)
    return sections, layout.tabs[settings_index]
}

// Check the fixed status badge remains within its tab slot.
accordion_status_badge_geometry_test :: proc(
    t: ^testing.T, tab: geometry.Rectangle) {
    center, radius := uiaccordion.accordion_tab_badge_geometry(tab, 1)
    testing.expect(t, radius > 0)
    testing.expect(t, center.x > tab.x && center.x < tab.x + tab.width)
    testing.expect(t, center.y > tab.y && center.y < tab.y + tab.height)
}

// Verify the status badge and published value without moving tab hit geometry.
accordion_user_data_error_layout_test :: proc(
    t: ^testing.T,
    state: ^app_core.Euclid_General_State,
    mode: viewmodel.Ui_Layout_Mode) {
    sections, header := accordion_user_data_error_sections(state, mode)
    settings_index := 2
    if mode == .Portrait {
        settings_index = 3
    }
    baseline := uiaccordion.accordion_section_descriptors(mode, "Animation")
    baseline_layout := uiaccordion.accordion_layout({
        x = 10,
        y = 20,
        width = 300,
        height = 500,
    }, baseline, .Library)
    testing.expect_value(t, header, baseline_layout.tabs[settings_index])
    testing.expect(t, sections.items[settings_index].error_indicator)
    testing.expect_value(t, sections.items[settings_index].accessible_value,
        "User data could not be saved")
    accordion_status_badge_geometry_test(t, header)

    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    active := viewmodel.Ui_Accordion_Section.Library
    testing.expect(t, uisemantics.semantic_begin(semantic))
    ctx: uiaccordion.Accordion_Context = {
        panel = {
            x = 10,
            y = 20,
            width = 300,
            height = 500,
        },
        press_owner = &owner,
        semantic_focus = semantic,
        active = active,
    }
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t, uisemantics.semantic_publish(semantic),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(semantic)
    node := snapshot^.nodes[uisemantics.semantic_node_index(
        snapshot, uiaccordion.accordion_semantic_id(.Settings))]
    testing.expect_value(t, uisemantics.semantic_node_text(
        snapshot, node.value_offset, node.value_length),
        "User data could not be saved")
}

// Error decoration persists while Settings is open and clears only after recovery.
@(test)
accordion_user_data_error_indicator_persists_and_is_accessible :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.preferences_runtime.user_data_failure_unresolved = true
    state^.ui_runtime.preferences.save_status =
        preferencesmodel.Settings_Save_Status.Failed
    modes: [2]viewmodel.Ui_Layout_Mode = {.Landscape, .Portrait}
    for mode in modes {
        accordion_user_data_error_layout_test(t, state, mode)
    }

    state^.ui_runtime.layout.active_accordion_section = .Settings
    opened_sections := accordion_sections_for_layout(.Landscape, "", state)
    testing.expect(t, opened_sections.items[2].error_indicator)
    testing.expect(t, state^.preferences_runtime.user_data_failure_unresolved)
    state^.preferences_runtime.user_data_failure_unresolved = false
    state^.ui_runtime.preferences.save_status =
        preferencesmodel.Settings_Save_Status.Saved
    recovered := accordion_sections_for_layout(.Landscape, "", state)
    testing.expect(t, !recovered.items[2].error_indicator)
    testing.expect_value(t, recovered.items[2].accessible_value, "")
    state^.ui_runtime.preferences.save_status =
        preferencesmodel.Settings_Save_Status.Unavailable
    unavailable := accordion_sections_for_layout(.Landscape, "", state)
    testing.expect(t, unavailable.items[2].error_indicator)
    testing.expect_value(t, unavailable.items[2].accessible_value,
        "User-data storage unavailable")
}

// Verify portrait keeps the View title above its body and four bottom tabs.
@(test)
accordion_portrait_layout_places_view_above_bottom_tabs :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 300,
        height = 500,
    }
    sections := uiaccordion.accordion_portrait_sections("View")
    layout := uiaccordion.accordion_layout(geometry.Rectangle(panel), sections, .View)
    testing.expect_value(t, layout.settled_header.y, f32(26))
    testing.expect_value(t, layout.content.y,
        layout.settled_header.y + layout.settled_header.height)
    testing.expect_value(t, layout.tabs[0].y,
        layout.content.y + layout.content.height)
    testing.expect_value(t, layout.tabs[1].x, layout.tabs[0].x + layout.tabs[0].width)
    testing.expect_value(t, layout.content.height,
        panel.height - theme.ACCORDION_PANEL_INSET * 2 -
            theme.ACCORDION_TAB_BAR_HEIGHT -
            theme.ACCORDION_HEADER_HEIGHT)
}

// Verify the selected catalogue title is borrowed with an Animation fallback.
@(test)
selected_animation_title_tracks_current_selection :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface = {}
    animation: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Proclus's Commentary",
    }
    state^.julia_interface = &ji
    testing.expect_value(t, uilibrary.selected_animation_title(state), "Animation")
    ji.selected_animation = &animation
    testing.expect_value(t, uilibrary.selected_animation_title(state),
        "Proclus's Commentary")
    animation.name = ""
    testing.expect_value(t, uilibrary.selected_animation_title(state), "Animation")
}

// Verify tab activation selects exactly one section without changing pane geometry.
@(test)
accordion_tab_click_selects_one_section :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    active := viewmodel.Ui_Accordion_Section.Library
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 300,
        height = 500,
    }
    sections := uiaccordion.accordion_landscape_sections()
    settings_index := uiaccordion.accordion_section_index(sections, .Settings)
    settings := uiaccordion.accordion_layout(
        panel, sections, .Library).tabs[settings_index]
    mouse_position: input.Input_Position = {
        x = settings.x + settings.width * 0.5,
        y = settings.y + settings.height * 0.5,
    }
    pressed_context: uiaccordion.Accordion_Context = {
        panel = panel,
        mouse_input = {
            mouse_position = mouse_position,
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
        press_owner = &owner,
        semantic_focus = semantic,
        active = active,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(pressed_context, sections, &active)
    testing.expect_value(t, active, viewmodel.Ui_Accordion_Section.Settings)

    released_context := pressed_context
    released_context.mouse_input = {
        mouse_position = mouse_position,
        mouse_released = {.Left},
    }
    prepared := uiaccordion.prepare_accordion(released_context, sections, &active)
    testing.expect_value(t, active, viewmodel.Ui_Accordion_Section.Settings)
    testing.expect_value(t, prepared.layout.tabs[settings_index], settings)
    testing.expect(t, !owner.active)
}

// Verify a focused tab consumes activation without using arrow navigation as selection.
@(test)
accordion_tab_keyboard_activation_selects_section :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    active := viewmodel.Ui_Accordion_Section.Library
    sections := uiaccordion.accordion_landscape_sections()
    ctx: uiaccordion.Accordion_Context = {
        panel = {
            x = 10,
            y = 20,
            width = 300,
            height = 500,
        },
        press_owner = &owner,
        semantic_focus = semantic,
        active = active,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    semantic^.logical_focus = uiaccordion.accordion_semantic_id(.Settings)
    _ = uisemantics.semantic_route_keyboard(semantic, {
        events = {{
            kind = .Press,
            key = .Left,
        }},
    })
    testing.expect_value(t, semantic^.logical_focus,
        uiaccordion.accordion_semantic_id(.Save_Gif))
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t, active, viewmodel.Ui_Accordion_Section.Library)
    _ = uisemantics.semantic_publish(semantic)
    _ = uisemantics.semantic_route_keyboard(semantic, {
        events = {{
            kind = .Press,
            key = .Space,
        }},
    })
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t, active, viewmodel.Ui_Accordion_Section.Save_Gif)
}

// Verify composing keys are claimed before traversal while commit restores key delivery.
@(test)
ime_routing_preserves_order_and_explicit_traversal :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    events: []input.Input_Event = {
        {
            kind = .Text_Preedit,
            text_length = 1,
        },
        {
            kind = .Press,
            key = .Tab,
        },
        {
            kind = .Press,
            key = .Enter,
        },
        {
            kind = .Press,
            key = .Escape,
        },
        {
            kind = .Press,
            key = .Tab,
            modifiers = {.Control},
        },
        {
            kind = .Text_Commit,
            text_length = 1,
        },
        {
            kind = .Press,
            key = .Enter,
        },
    }
    claims := uisemantics.semantic_route_keyboard(semantic, {
        events = events,
    }, true)
    testing.expect(t, claims.claimed[1] && claims.claimed[2] && claims.claimed[3])
    testing.expect(t, !claims.claimed[0] && !claims.claimed[4] &&
        !claims.claimed[5] && !claims.claimed[6])
    claims = uisemantics.semantic_route_keyboard(semantic, {
        events = events[1:4],
    }, true, true)
    testing.expect(t, claims.claimed[0] && claims.claimed[1] && claims.claimed[2])
}

// Verify native activation selects the same tab section owner.
@(test)
accordion_tab_external_activation_selects_section :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    active := viewmodel.Ui_Accordion_Section.Library
    sections := uiaccordion.accordion_landscape_sections()
    ctx: uiaccordion.Accordion_Context = {
        panel = {
            x = 10,
            y = 20,
            width = 300,
            height = 500,
        },
        press_owner = &owner,
        semantic_focus = semantic,
        active = active,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t,
        uisemantics.semantic_publish(semantic), viewmodel.Ui_Semantic_Status.Ok)
    target := uiaccordion.accordion_semantic_id(.Settings)
    testing.expect(t, uisemantics.semantic_apply_external_action(
        semantic, target, .Activate))
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion(ctx, sections, &active)
    testing.expect_value(t, active, viewmodel.Ui_Accordion_Section.Settings)
}

// Verify the selected tab controls the shared panel that owns its content.
@(test)
accordion_tab_controls_shared_content_panel :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    active := viewmodel.Ui_Accordion_Section.Settings
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = uiaccordion.prepare_accordion({
        panel = {
            x = 10,
            y = 20,
            width = 300,
            height = 500,
        },
        press_owner = &owner,
        semantic_focus = semantic,
        active = active,
    }, uiaccordion.accordion_landscape_sections(), &active)
    child_id := uisemantics.semantic_control_id(.Settings_Control, 99)
    _ = uisemantics.semantic_register_control(semantic, {
        id = child_id,
        role = .Button,
        states = {.Visible, .Enabled},
        region = .Accordion_Content,
        bounds = {
            x = 20,
            y = 80,
            width = 100,
            height = 24,
        },
        clip_bounds = {
            x = 10,
            y = 20,
            width = 300,
            height = 500,
        },
        label = "Child",
    })
    staging := uisemantics.semantic_staging_snapshot(semantic)
    tab_index := uisemantics.semantic_node_index(
        staging, uiaccordion.accordion_semantic_id(.Settings))
    panel_id := uiaccordion.accordion_panel_semantic_id(.Settings)
    panel_index := uisemantics.semantic_node_index(staging, panel_id)
    child_index := uisemantics.semantic_node_index(staging, child_id)
    testing.expect(t, tab_index >= 0 && panel_index >= 0 && child_index >= 0)
    if tab_index >= 0 && child_index >= 0 {
        testing.expect_value(t, staging^.nodes[tab_index].controls, panel_id)
        testing.expect_value(t, staging^.nodes[child_index].parent, panel_id)
    }
}

//   Verify the tree row-count guard stops recursive walks.
@(test)
tree_row_count_guard_stops_recursive_walks :: proc(t: ^testing.T) {
    // Verifies row counting guard limits recursive traversal depth to prevent runaway tree walks.
    ji: bridgemodel.Euclid_Julia_Interface = {}
    nodes: [2]bridgemodel.Euclid_Julia_Animation_Interface
    ji.animation_head = &nodes[0]
    ji.animation_tail = &nodes[1]
    ji.animation_count = 2

    nodes[0].next_in_registry = &nodes[1]

    seed_tree_node(&nodes[0], nil, &nodes[1], nil, true)
    seed_tree_node(&nodes[1], &nodes[0], nil, nil, true)

    testing.expect_value(t,
        uilibrary.count_visible_tree_rows_limited(&ji, &nodes[0], 1), 1)
}

// Keep Builder wheel input routed without leaking pointer gestures into its panel.
@(test)
builder_input_frame_routes_wheel_independently :: proc(t: ^testing.T) {
    frame: input.Input_Frame = {
        mouse_pressed = {.Left},
        mouse_wheel_delta = -1,
    }
    routed: viewmodel.Ui_Surface_Interaction = {
        wheel = true,
    }
    filtered := ui_builder_input_frame(frame, routed)
    testing.expect_value(t, filtered.mouse_wheel_delta, f32(-1))
    testing.expect_value(t, filtered.mouse_pressed, {})
}
