package ui

import native "../native"
import core "../../core"
import geometry "../../core/geometry"
import contentdata "../../core/content"
import worldmodel "../world/model"
import viewmodel "model"
import theme "theme"
import viewtext "text"
import viewmessages "../messages"
import uisemantics "semantics"
import uiwidgets "widgets"
import uiaccordion "layout/accordion"
import uisettings "settings"
import builderui "builder"
import uisharing "sharing"
import uilibrary "library"
import uipresentation "presentation"
import uiterminal "terminal"
import font "../font"

Ui_View_Content_Draw :: struct {
    terminal: uiterminal.Terminal_Prepared_Frame,
    presentation: uipresentation.Presentation_Preparation,
    effects: uipresentation.Presentation_Effects_Draw_Params,
    builder: builderui.Builder_Surface_Preparation,
    ui_icon_atlas: native.Ui_Icon_Atlas,
}

// draw_encoded_panel_geometry encodes visible composition backgrounds without text.
draw_encoded_panel_geometry :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    controls: ^Ui_Control_Preparation, icon_atlas: native.Ui_Icon_Atlas) {
    regions := state^.ui_runtime.layout.ui_regions
    window := state^.ui_runtime.layout.window
    if state^.ui_runtime.layout.current_layout_mode == .Portrait {
        _ = native.draw_encoder_rectangle(encoder, {
            x = 0,
            y = regions.world_rect.height,
            width = f32(window.width),
            height = f32(window.height) - regions.world_rect.height,
        }, theme.UI_BACK_COLOR)
        draw_encoded_accordion_geometry(state, encoder, controls, icon_atlas)
        return
    }
    _ = native.draw_encoder_rectangle(encoder, {
        x = regions.world_rect.x,
        y = regions.world_rect.y + regions.world_rect.height,
        width = regions.world_rect.width,
        height = f32(window.height) - regions.world_rect.height,
    }, theme.UI_BACK_COLOR)
    _ = native.draw_encoder_rectangle(encoder, {
        x = regions.world_rect.x + regions.world_rect.width,
        y = 0,
        width = f32(window.width) - regions.world_rect.width,
        height = f32(window.height),
    }, theme.UI_BACK_COLOR)
    if state^.julia_interface != nil {
        _ = uiwidgets.surface_shadow_draw(
            encoder, geometry.Rectangle(regions.text_rect), .Low)
    }
    uipresentation.draw_encoded_presentation_geometry(
        state, encoder, regions.text_rect)
    draw_encoded_accordion_geometry(state, encoder, controls, icon_atlas)
}


// draw_encoded_accordion_content masks old pane content before revealing the selection.
draw_encoded_accordion_content :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    layout: uiaccordion.Accordion_Layout, controls: ^Ui_Control_Preparation) {
    _ = native.draw_encoder_rectangle(
        encoder, layout.content, theme.UI_COMPONENT_BACKGROUND_COLOR)
    draw_encoded_accordion_section(
        state, encoder, layout, layout.selected, controls)
}

// draw_encoded_accordion_section paints one final-size pane through its current clip.
draw_encoded_accordion_section :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    layout: uiaccordion.Accordion_Layout,
    section: viewmodel.Ui_Accordion_Section,
    controls: ^Ui_Control_Preparation) {
    clip := layout.clips[int(section)]
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    _ = native.draw_encoder_push_scissor(encoder, clip)
    draw_encoded_accordion_child(
        state, encoder, section, layout.contents[int(section)], controls)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// draw_encoded_accordion_child draws one full-size child beneath its reveal clip.
draw_encoded_accordion_child :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    section: viewmodel.Ui_Accordion_Section, content: geometry.Rectangle,
    controls: ^Ui_Control_Preparation) {
    _ = native.draw_encoder_rectangle(
        encoder, content, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, content, 1, theme.UI_BORDER_COLOR)
    switch section {
    case .View:
        uipresentation.draw_encoded_presentation_geometry(
            state, encoder, content)
    case .Library:
        uilibrary.draw_encoded_tree_geometry(state, encoder, &controls^.tree)
    case .Save_Gif:
        uisharing.draw_encoded_sharing_geometry(encoder, controls.sharing)
    case .Settings:
        uisettings.draw_encoded_settings_geometry(encoder, controls.settings)
    }
}

// draw_encoded_accordion_tabs encodes selected, hovered, and status tab visuals.
draw_encoded_accordion_tabs :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    layout: uiaccordion.Accordion_Layout,
    controls: ^Ui_Control_Preparation,
    icon_atlas: native.Ui_Icon_Atlas) {
    sections := controls^.accordion.sections
    scale := state^.ui_runtime.layout.accordion_transition.scale
    for index in 0..<sections.count {
        tab := layout.tabs[index]
        selected := sections.items[index].section == layout.selected
        _ = native.draw_encoder_rectangle(
            encoder, tab, theme.UI_COMPONENT_BACKGROUND_COLOR)
        button := controls^.accordion.tabs[index]
        if button.hovered && !selected {
            _ = native.draw_encoder_rectangle(encoder, tab, theme.UI_HOVER_COLOR)
        }
        tint := theme.draw_color(encoder, .Text)
        _ = native.draw_encoder_ui_icon(
            encoder, icon_atlas,
            uiaccordion.accordion_tab_icon(sections.items[index].section),
            button.icon_drawn_rect, tint)
        if selected {
            _ = native.draw_encoder_rectangle(encoder, {
                x = tab.x + 4 * scale,
                y = tab.y + 4 * scale,
                width = tab.width - 8 * scale,
                height = 2 * scale,
            }, tint)
        }
        draw_encoded_accordion_tab_badge(encoder, tab, sections.items[index], scale)
    }
    draw_encoded_accordion_tab_bar_outline(encoder, layout, sections.count, scale)
}

// Draw one quiet outline around all tabs without adding dividers between them.
draw_encoded_accordion_tab_bar_outline :: proc(
    encoder: ^native.Draw_Encoder, layout: uiaccordion.Accordion_Layout,
    count: int, scale: f32) {
    if count <= 0 {
        return
    }
    first := layout.tabs[0]
    last := layout.tabs[count - 1]
    tab_bar: geometry.Rectangle = {
        x = first.x,
        y = first.y,
        width = last.x + last.width - first.x,
        height = first.height,
    }
    _ = native.draw_encoder_rectangle_outline(
        encoder, tab_bar, scale, theme.UI_BORDER_COLOR)
}

// Draw a tab's fixed status indicator without changing its hit rectangle.
draw_encoded_accordion_tab_badge :: proc(
    encoder: ^native.Draw_Encoder, tab: geometry.Rectangle,
    descriptor: uiaccordion.Accordion_Section_Descriptor, scale: f32) {
    if !descriptor.error_indicator {
        return
    }
    center, radius := uiaccordion.accordion_tab_badge_geometry(tab, scale)
    _ = native.draw_encoder_circle(
        encoder, center, radius, theme.draw_color(encoder, .Error_Text))
}

// draw_encoded_accordion_geometry encodes panel chrome while labels stay deferred.
draw_encoded_accordion_geometry :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    controls: ^Ui_Control_Preparation, icon_atlas: native.Ui_Icon_Atlas) {
    runtime := &state^.ui_runtime
    panel := runtime^.layout.ui_regions.accordion_rect
    _ = uiwidgets.surface_shadow_draw(
        encoder, geometry.Rectangle(panel), .Low)
    _ = native.draw_encoder_rectangle(
        encoder, geometry.Rectangle(panel), worldmodel.BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, geometry.Rectangle(panel),
        theme.ui_control_size_scale(
            runtime^.preferences.values.interface.control_size_percent),
        theme.UI_BORDER_COLOR)
    layout := controls^.accordion.layout
    draw_encoded_accordion_content(state, encoder, layout, controls)
    draw_encoded_accordion_tabs(
        state, encoder, layout, controls, icon_atlas)
}


// draw_encoded_panel_text emits text for outgoing and selected panes in paint order.
draw_encoded_panel_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    controls: ^Ui_Control_Preparation) {
    layout := controls^.accordion.layout
    draw_encoded_accordion_section_text(
        state, encoder, layout, layout.selected, controls)
    draw_encoded_overlay_text(state, encoder)
}

// Draw the settled title behind the incoming title after portrait content is encoded.
draw_encoded_accordion_headers :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    controls: ^Ui_Control_Preparation) {
    layout := controls^.accordion.layout
    sections := controls^.accordion.sections
    if layout.show_settled_header {
        for index in 0..<sections.count {
            descriptor := sections.items[index]
            if descriptor.section == layout.settled_header_section {
                draw_encoded_accordion_header(
                    state, encoder, layout.settled_header, descriptor.label)
                break
            }
        }
    }
    for index in 0..<sections.count {
        descriptor := sections.items[index]
        if descriptor.section == layout.selected {
            draw_encoded_accordion_header(
                state, encoder, layout.header, descriptor.label)
            return
        }
    }
}

// Draw one opaque localized title strip with the former accordion panel styling.
draw_encoded_accordion_header :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    rect: geometry.Rectangle, label: string) {
    scale := state^.ui_runtime.layout.accordion_transition.scale
    text_percent := state^.ui_runtime.preferences.values.interface.text_size_percent
    draw_encoded_accordion_header_surface(encoder, rect, scale)
    _ = native.draw_encoder_push_scissor(encoder, rect)
    font_size := theme.ui_font_size(text_percent)
    viewtext.draw_encoded_label(&state^.font_cache, encoder, label,
        rect.x + theme.ACCORDION_HEADER_PADDING * scale,
        rect.y + (rect.height - font_size) * 0.5)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// Draw the opaque burgundy surface shared by settled and incoming titles.
draw_encoded_accordion_header_surface :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle, scale: f32) {
    _ = native.draw_encoder_rectangle(encoder, rect, worldmodel.BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(encoder, rect, scale, theme.UI_BORDER_COLOR)
}

// draw_encoded_accordion_section_text keeps pane text aligned with its geometry clip.
draw_encoded_accordion_section_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    layout: uiaccordion.Accordion_Layout,
    section: viewmodel.Ui_Accordion_Section,
    controls: ^Ui_Control_Preparation) {
    clip := layout.clips[int(section)]
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    _ = native.draw_encoder_push_scissor(encoder, clip)
    draw_encoded_accordion_child_text(
        state, encoder, section, layout.contents[int(section)], controls)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// draw_encoded_accordion_child_text shares the prepared full-size layout with geometry.
draw_encoded_accordion_child_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    section: viewmodel.Ui_Accordion_Section, content: geometry.Rectangle,
    controls: ^Ui_Control_Preparation) {
    switch section {
    case .Library:
        uilibrary.draw_encoded_library_search_geometry(
            state, encoder, controls^.library_search)
        uilibrary.draw_encoded_library_search_text(
            state, encoder, controls^.library_search)
        uilibrary.draw_encoded_tree_text(state, encoder, &controls^.tree)
    case .Save_Gif:
        uisharing.draw_encoded_sharing_text(state, encoder,
            content, controls.sharing)
    case .Settings:
        uisettings.draw_encoded_settings_text(
            state, encoder, controls^.settings)
    case .View:
    }
}

// draw_encoded_overlay_text emits transient overlay labels outside accordion panels.
draw_encoded_overlay_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    runtime := &state^.ui_runtime
    if !runtime^.rendering.display_fps {
        return
    }
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    fps := viewmessages.shell_format(state, .Fps_Overlay,
        []contentdata.Content_Format_Argument{{
            name = "fps",
            value = state^.telemetry.fps_avg_live,
        }}, storage[:])
    viewtext.draw_encoded_label(&state^.font_cache, encoder, fps, 8, 8)
}

// draw_encoded_focus_outline emits the current keyboard-visible focus bounds.
draw_encoded_focus_outline :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    encoder: ^native.Draw_Encoder) {
    semantic := runtime^.semantic_focus
    if semantic == nil || !semantic^.window_focused ||
        semantic^.focus_origin != .Keyboard {
        return
    }
    snapshot := uisemantics.semantic_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot, semantic^.logical_focus)
    if index < 0 || .Focus_Visible not_in snapshot^.nodes[index].states {
        return
    }
    node := snapshot^.nodes[index]
    _ = native.draw_encoder_push_scissor(encoder, node.clip_bounds)
    uiwidgets.draw_encoded_focus_ring(encoder, node.bounds,
        theme.ui_control_size_scale(
            runtime^.preferences.values.interface.control_size_percent))
    _ = native.draw_encoder_pop_scissor(encoder)
}


// draw_encoded_view_content separates a render-only portrait tail from logical visibility.
draw_encoded_view_content :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    content: Ui_View_Content_Draw) {
    runtime := &state^.ui_runtime
    panel := geometry.Rectangle(runtime^.layout.ui_regions.text_rect)
    clip := uiaccordion.ui_presentation_clip(&runtime^.layout, panel)
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    _ = native.draw_encoder_push_scissor(encoder, clip)
    if builderui.is_builder_selected(state) {
        builderui.draw_encoded_builder_surface(
            state, encoder, content.builder, content.ui_icon_atlas)
    } else if uiterminal.is_terminal_selected(state) {
        draw_encoded_terminal_content(
            state, encoder, content.terminal, panel, content.effects)
    } else {
        prepared := content.presentation
        if !prepared.active ||
            !uipresentation.ui_presentation_is_visible(&runtime^.presentation) {
            prepared = uipresentation.prepare_presentation_visual(state, panel)
        }
        uipresentation.draw_encoded_presentation_text(state, encoder, prepared)
        if uipresentation.ui_presentation_is_visible(&runtime^.presentation) {
            uipresentation.presentation_draw_effects(
                encoder, prepared.scroll.view_rect, content.effects)
        }
    }
    _ = native.draw_encoder_pop_scissor(encoder)
}

// draw_encoded_terminal_content reveals sampled glyphs while keeping non-ink Terminal content immediate.
draw_encoded_terminal_content :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    terminal: uiterminal.Terminal_Prepared_Frame, panel: geometry.Rectangle,
    effects: uipresentation.Presentation_Effects_Draw_Params) {
    visible := uipresentation.ui_presentation_is_visible(&state^.ui_runtime.presentation)
    prepared := terminal
    if !visible {
        prepared = uiterminal.terminal_prepare_visual(
            state, uiterminal.terminal_content_panel(panel))
    }
    previous := encoder^.ink_sink
    sink: native.Draw_Ink_Sink = {
        user_data = &state^.font_cache,
        record = font.cache_ink_capture_sample,
        glyphs_only = true,
    }
    if effects.dust != nil && visible {
        sink.visibility_data = effects.dust
        sink.alpha = uipresentation.presentation_ink_alpha
    }
    native.draw_encoder_set_ink_sink(encoder, sink)
    uiterminal.terminal_draw_encoded(state, encoder, prepared)
    native.draw_encoder_set_ink_sink(encoder, previous)
    if visible {
        viewport := geometry.Rectangle(prepared.scroll.view_rect)
        if prepared.explorer_active {
            viewport = prepared.explorer.bounds
        } else if !prepared.available && effects.dust != nil {
            viewport = effects.dust^.viewport
        }
        uipresentation.presentation_draw_dust_clipped(encoder, viewport, effects)
    }
}
