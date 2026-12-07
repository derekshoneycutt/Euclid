package uiterminal

import viewterminalmodel "../../terminal/model"
import core "../../../core"
import coretext "../../../core/text"
import geometry "../../../core/geometry"
import termemulator "../../../terminal/emulator"
import termhist "../../../terminal/history"
import font "../../font"
import input "../../input"
import native "../../native"
import terminalview "../../terminal"
import viewmodel "../model"
import viewmessages "../../messages"
import uiwidgets "../widgets"
import uisemantics "../semantics"
import theme "../theme"
import uiaccordion "../layout/accordion"

// Terminal_Editable_Cursor_Position holds row-local caret geometry for the draft.
Terminal_Editable_Cursor_Position :: struct {
    row: int,
    column: int,
    prompt_prefix_columns: int,
}

// UI-facing actions produced by one terminal input frame.
Terminal_Frame_Update :: terminalview.Terminal_Frame_Update

// Frame-local Terminal layout and interaction prepared before rendering.
Terminal_Prepared_Frame :: struct {
    available: bool,
    bounds: geometry.Rectangle,
    layout: terminalview.Terminal_Draw_Layout,
    scroll: uiwidgets.Scroll_Container_Update_Result,
    content_frame: input.Input_Frame,
    hyperlink_hover: terminalview.Terminal_Link_Hit,
    geometry_change: terminalview.Terminal_Geometry_Change,
    editable_descriptor: viewmodel.Ui_Editable_Text_Descriptor,
    editable_geometry: viewmodel.Ui_Editable_Text_Geometry,
    explorer_active: bool,
    explorer: Terminal_Explorer_Layout,
}

// Scroll result and routed Terminal content input prepared together.
Terminal_Scroll_Preparation :: struct {
    scroll: uiwidgets.Scroll_Container_Update_Result,
    content_frame: input.Input_Frame,
}

// Inputs needed to route Terminal content after committing prepared scrolling.
Terminal_Content_Route :: struct {
    resolved: input.Input_Frame,
    bounds: geometry.Rectangle,
    layout: terminalview.Terminal_Draw_Layout,
    child_pointer_capture: bool,
    over_track: bool,
}

// terminal_apply_text_size keeps the pixel scroll anchor aligned when glyph pitch changes.
terminal_apply_text_size :: proc(
    term: ^viewterminalmodel.Terminal_State, percent: int) {
    previous := term^.text_size_percent
    if previous > 0 && previous != percent {
        ratio := terminalview.terminal_text_scale_factor(percent) /
            terminalview.terminal_text_scale_factor(previous)
        term^.scroll_offset_y *= ratio
        term^.scroll_content_height *= ratio
    }
    term^.text_size_percent = percent
}

// terminal_semantic_id identifies one replaceable Terminal animation session.
terminal_semantic_id :: #force_inline proc(
    state: ^core.Euclid_General_State) -> viewmodel.Ui_Node_Id {
    if state == nil {
        return {}
    }
    return {
        domain = .Terminal,
        local_id = 0,
        generation = state^.terminal.animation_generation,
    }
}

// Resolve row-local prompt coordinates for one editable byte offset.
terminal_editable_cursor_position :: proc(
    term: ^viewterminalmodel.Terminal_State, text: string, cursor: int) ->
        Terminal_Editable_Cursor_Position {
    columns := terminalview.terminal_live_input_wrap_columns(term, text)
    row, column := termhist.termhist_visual_cursor_row(text, cursor, columns)
    prefix := terminalview.TERMINAL_CONTINUATION_PROMPT
    if row == 0 {
        prefix = terminalview.terminal_primary_prompt_prefix(term)
    }
    return {
        row = row,
        column = column,
        prompt_prefix_columns = coretext.text_grapheme_column(prefix, len(prefix)),
    }
}

// Build caret and selection geometry for committed Terminal text.
terminal_editable_text_geometry :: proc(
    state: ^core.Euclid_General_State,
    layout: terminalview.Terminal_Draw_Layout,
    scroll: uiwidgets.Scroll_Container_Update_Result,
    text: string,
    cursor: int) -> viewmodel.Ui_Editable_Text_Geometry {
    term := &state^.terminal
    cursor_position := terminal_editable_cursor_position(term, text, cursor)
    anchor := termhist.termhist_anchor(term.history)
    anchor_position := terminal_editable_cursor_position(term, text, anchor)
    column_width := layout.column_width
    origin_y := scroll.view_rect.y - scroll.scroll_y_out
    caret: geometry.Rectangle = {
        x = layout.padded_bounds.x +
            f32(cursor_position.prompt_prefix_columns + cursor_position.column) *
                column_width,
        y = origin_y + f32(layout.line_count + cursor_position.row) * layout.line_height,
        width = max(f32(1), column_width),
        height = layout.line_height,
    }
    selection := terminal_editable_selection_geometry(
        layout, caret, cursor_position, anchor_position)
    control := scroll.control_geometry
    return {
        control = control,
        caret = caret,
        selection = selection,
        cursor_column = cursor_position.column,
        anchor_column = anchor_position.column,
    }
}

// Resolve the selection rectangle between cursor and anchor on one visual row.
terminal_editable_selection_geometry :: proc(
    layout: terminalview.Terminal_Draw_Layout, caret: geometry.Rectangle,
    cursor, anchor: Terminal_Editable_Cursor_Position) ->
        geometry.Rectangle {
    selection: geometry.Rectangle = {
        x = caret.x,
        y = caret.y,
        width = 0,
        height = caret.height,
    }
    if cursor.row != anchor.row {
        return selection
    }
    anchor_x := layout.padded_bounds.x +
        f32(anchor.prompt_prefix_columns + anchor.column) * layout.column_width
    selection.x = min(caret.x, anchor_x)
    selection.width = abs(caret.x - anchor_x)
    return selection
}

// terminal_editable_text_adapter exposes committed prompt input without preview text.
terminal_editable_text_adapter :: proc(
    state: ^core.Euclid_General_State,
    layout: terminalview.Terminal_Draw_Layout,
    scroll: uiwidgets.Scroll_Container_Update_Result) ->
        (viewmodel.Ui_Editable_Text_Descriptor, viewmodel.Ui_Editable_Text_Geometry) {
    term := &state^.terminal
    if term.history == nil {
        return {}, {}
    }
    text := termhist.termhist_current_text(term.history)
    cursor := termhist.termhist_cursor(term.history)
    anchor := termhist.termhist_anchor(term.history)
    geometry := terminal_editable_text_geometry(state, layout, scroll, text, cursor)
    descriptor: viewmodel.Ui_Editable_Text_Descriptor = {
        id = terminal_semantic_id(state),
        region = .Presentation,
        label = "Terminal input",
        text = text,
        mode = .Editable,
        cursor_byte = cursor,
        anchor_byte = anchor,
        content_revision = termhist.termhist_content_revision(term.history),
    }
    return descriptor, geometry
}

// register_terminal_semantics publishes one application-level Terminal surface.
register_terminal_semantics :: proc(
    state: ^core.Euclid_General_State,
    bounds: geometry.Rectangle,
    scroll: uiwidgets.Scroll_Container_Update_Result) {
    id := terminal_semantic_id(state)
    _ = uisemantics.semantic_register_control(state^.ui_runtime.semantic_focus, {
        id = id,
        role = .Terminal,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Scroll, .Show_Context_Menu},
        region = .Presentation,
        traversal_order = 0,
        bounds = geometry.Rectangle(bounds),
        clip_bounds = geometry.Rectangle(
            uiaccordion.ui_presentation_clip(&state^.ui_runtime.layout, bounds)),
        numeric_range = {
            minimum = f64(scroll.minimum),
            maximum = f64(scroll.maximum),
            current = f64(scroll.scroll_y_out),
            step = f64(scroll.step),
            orientation = scroll.orientation,
            present = true,
        },
        label = viewmessages.shell_message(state, .Terminal_Accessible_Label),
    })
    semantic := state^.ui_runtime.semantic_focus
    needs_initial_focus := !state^.ui_runtime.terminal.semantic_focus_initialized ||
        state^.ui_runtime.terminal.semantic_focus_generation !=
            state^.terminal.animation_generation
    if !state^.ui_runtime.context_menu.active && (needs_initial_focus ||
        state^.ui_runtime.input.interaction.logical_focus.kind == .Terminal &&
        semantic^.logical_focus.domain != .Terminal) {
        if uisemantics.semantic_request_pointer_focus(semantic, id) {
            state^.ui_runtime.terminal.semantic_focus_initialized = true
            state^.ui_runtime.terminal.semantic_focus_generation =
                state^.terminal.animation_generation
        }
    }
}

// Return the fixed terminal content rectangle inside the former text panel.
terminal_content_panel :: proc(panel: geometry.Rectangle) -> geometry.Rectangle {
    return uiwidgets.text_content_panel(panel)
}

// Update Terminal from one routed frame using the bounds later supplied to drawing.
terminal_update :: proc(
    term: ^viewterminalmodel.Terminal_State, frame: input.Input_Frame,
    font_face: font.Font_Face, bounds: geometry.Rectangle) -> Terminal_Frame_Update {
    resolved := terminalview.terminal_resolve_mouse_frame(
        term, frame, bounds)
    return terminalview.terminal_update(term, {
        frame = resolved,
        now = frame.sample_time_seconds,
        font = font_face,
        bounds = bounds,
        update_geometry = false,
    })
}

// Return the bounded output row count currently visible to the terminal UI.
terminal_line_count :: proc(term: ^viewterminalmodel.Terminal_State) -> int {
    return terminalview.terminal_line_count(term)
}

// Return one terminal output row as selectable UTF-8 text.
terminal_line_text :: proc(
    term: ^viewterminalmodel.Terminal_State, line: int) -> string {
    return terminalview.terminal_line_text(term, line)
}

// Return the fixed semantic colors used by Terminal presentation.
terminal_draw_theme :: proc(increased: bool = false) -> terminalview.Terminal_Draw_Theme {
    return {
        default_foreground = theme.appearance_color(increased, .Text),
        cursor_foreground = terminalview.Color(terminalview.TERMINAL_CURSOR_TEXT_COLOR),
        selection_foreground = terminalview.Color(
            theme.appearance_color(increased, .Text_Selection_Foreground)),
        selection_background = terminalview.Color(
            theme.appearance_color(increased, .Text_Selection_Background)),
        prompt_colors = {
            .None = {},
            .Julia = theme.appearance_color(increased, .Terminal_Prompt),
            .Help = theme.appearance_color(increased, .Terminal_Help),
            .Package = theme.appearance_color(increased, .Terminal_Package),
            .Shell = theme.appearance_color(increased, .Terminal_Shell),
        },
        completion_preview = theme.appearance_color(increased, .Terminal_Preview),
    }
}

// Filter Terminal pointer fields for focused routing tests and isolated callers.
terminal_filter_content_pointer :: proc(
    frame: input.Input_Frame, bounds: geometry.Rectangle,
    local_capture: bool, child_capture: bool) -> input.Input_Frame {
    fields := ui_terminal_captured_pointer_fields(local_capture, child_capture)
    return input.input_frame_filter_pointer(frame, fields, {
        x = bounds.x - 1,
        y = bounds.y - 1,
    })
}

// Resolve wheel input admitted to the local scroll container.
terminal_scroll_wheel_delta :: #force_inline proc(
    frame: input.Input_Frame,
    over_track: bool,
    child_owns_mouse: bool) -> f32 {
    if over_track || !child_owns_mouse || .Shift in frame.mouse_modifiers {
        return frame.mouse_wheel_delta
    }
    return 0
}

// Persist prepared scrolling and remove locally owned input from the content frame.
terminal_commit_prepared_scroll :: proc(
    state: ^core.Euclid_General_State,
    route: Terminal_Content_Route,
    scroll: uiwidgets.Scroll_Container_Update_Result) -> input.Input_Frame {
    state^.ui_runtime.terminal.scroll_dragging = scroll.state_out.is_dragging_thumb
    state^.ui_runtime.terminal.scroll_drag_off = scroll.state_out.drag_offset_y
    terminalview.terminal_commit_scroll(
        &state^.terminal, scroll.scroll_y_out, route.layout.content_height)
    ui_refine_terminal_scroll_route(
        &state^.ui_runtime.input.interaction_frame, route.over_track,
        scroll.pointer_reserved, route.resolved.mouse_wheel_delta != 0)
    local_capture := state^.terminal.view_selection_dragging ||
        state^.terminal.draft_selection_dragging ||
        state^.terminal.hyperlink_pressed != 0
    return ui_route_terminal_content_frame(
        state^.ui_runtime.input.interaction_frame.terminal, route.resolved,
        geometry.Rectangle(route.bounds), {
            local_capture = local_capture,
            child_capture = route.child_pointer_capture,
            wheel_consumed = scroll.wheel_consumed,
        })
}

// Resolve Terminal scrollbar and content wheel ownership for one frame.
terminal_scroll_input :: proc(
    term: ^viewterminalmodel.Terminal_State,
    resolved: input.Input_Frame, over_track: bool) -> input.Input_Frame {
    mode := termemulator.interpreter_input_mode(&term.output_interpreter)
    child_owns_mouse := mode.mouse_tracking != .None && mode.mouse_sgr_encoding
    result := resolved
    result.mouse_wheel_delta = terminal_scroll_wheel_delta(
        resolved, over_track, child_owns_mouse)
    return result
}

// Resolve Terminal scrollbar and content wheel ownership for one frame.
terminal_prepare_scroll :: proc(
    state: ^core.Euclid_General_State,
    resolved: input.Input_Frame,
    layout: terminalview.Terminal_Draw_Layout,
    bounds: geometry.Rectangle,
    child_pointer_capture: bool) -> Terminal_Scroll_Preparation {
    term := &state^.terminal
    initial_scroll := terminalview.terminal_initial_scroll_offset(
        term, layout.padded_bounds, layout.content_height)
    max_scroll := max(0.0, layout.content_height - layout.padded_bounds.height)
    preview := uiwidgets.build_vertical_scrollbar({
        panel = layout.padded_bounds,
        content_h = layout.content_height,
        scroll_y = initial_scroll,
        max_scroll = max_scroll,
    }, theme.ui_control_size_metric(theme.SCROLLBAR_WIDTH,
        state^.ui_runtime.preferences.values.interface.control_size_percent),
        theme.ui_control_size_metric(theme.SCROLLBAR_THUMB_MIN_HEIGHT,
            state^.ui_runtime.preferences.values.interface.control_size_percent))
    mouse := uiwidgets.input_frame_mouse_position(resolved)
    over_track := preview.has_scrollbar && geometry.rectangle_contains(
        preview.track_rect, mouse)
    scroll_frame := terminal_scroll_input(term, resolved, over_track)
    scroll := uiwidgets.scroll_container_update({
        id = 1002,
        rect = geometry.Rectangle(layout.padded_bounds),
        scroll_y_in = initial_scroll,
        content_height = layout.content_height,
        mouse_input = scroll_frame,
        interaction_space_rect = bounds,
        wheel_step = layout.line_height * theme.WHEEL_SCROLL_MULTIPLIER,
        control_size_percent =
            state^.ui_runtime.preferences.values.interface.control_size_percent,
        press_owner = &state^.ui_runtime.input.press_owner,
        state_in = {
            is_dragging_thumb = state^.ui_runtime.terminal.scroll_dragging,
            drag_offset_y = state^.ui_runtime.terminal.scroll_drag_off,
        },
        semantic_focus = state^.ui_runtime.semantic_focus,
        semantic_id = terminal_semantic_id(state),
    })
    route: Terminal_Content_Route = {
        resolved = resolved,
        bounds = bounds,
        layout = layout,
        child_pointer_capture = child_pointer_capture,
        over_track = over_track,
    }
    content_frame := terminal_commit_prepared_scroll(state, route, scroll)
    return {
        scroll = scroll,
        content_frame = content_frame,
    }
}

// Prepare Terminal geometry, scroll ownership, and routed content input.
terminal_prepare_frame :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    font_face: font.Font_Face, bounds: geometry.Rectangle,
    child_pointer_capture: bool) -> Terminal_Prepared_Frame {
    term := &state^.terminal
    terminal_apply_text_size(term,
        state^.ui_runtime.preferences.values.interface.text_size_percent)
    geometry_change := terminalview.terminal_update_geometry(
        term, font_face, geometry.Rectangle(bounds))
    resolver := font.cache_terminal_resolver(&state^.font_cache)
    layout := terminalview.terminal_draw_layout(
        term, resolver, bounds, terminal_draw_theme(theme.increased_contrast(
            state^.ui_runtime.preferences.values.interface.increased_contrast,
            state^.ui_runtime.platform_increased_contrast)))
    layout.terminal_focused = state^.ui_runtime.input.interaction_frame.terminal_focused
    if term^.history_explorer.active {
        return terminal_prepare_explorer_frame(
            state, frame, layout, bounds, geometry_change)
    }
    resolved := terminalview.terminal_resolve_mouse_frame(
        term, frame, bounds)
    prepared_scroll := terminal_prepare_scroll(
        state, resolved, layout, bounds, child_pointer_capture)
    hover := terminalview.terminal_hyperlink_hover_hit(
        term, prepared_scroll.content_frame, geometry.Rectangle(bounds))
    descriptor, text_geometry := terminal_editable_text_adapter(
        state, layout, prepared_scroll.scroll)
    return {
        available = true,
        bounds = bounds,
        layout = layout,
        scroll = prepared_scroll.scroll,
        content_frame = prepared_scroll.content_frame,
        hyperlink_hover = hover,
        geometry_change = geometry_change,
        editable_descriptor = descriptor,
        editable_geometry = text_geometry,
    }
}

// terminal_draw_encoded emits one prepared Terminal surface into the SDL encoder.
terminal_draw_encoded :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Terminal_Prepared_Frame) {
    term := &state^.terminal
    if encoder == nil || !term.initialized || !prepared.available {
        return
    }
    surface: font.Font_Ink_Surface = .Terminal
    if prepared.explorer_active {
        surface = .History
    }
    font.cache_ink_capture_mark_drawn(&state^.font_cache, surface)
    if prepared.explorer_active {
        terminal_draw_explorer(state, encoder, prepared)
        return
    }

    resolver := font.cache_terminal_resolver(&state^.font_cache)
    layout := prepared.layout
    layout.encoder = encoder
    scroll := prepared.scroll
    origin: geometry.Vector2 = {
        scroll.view_rect.x,
        scroll.view_rect.y - scroll.scroll_y_out,
    }
    _ = native.draw_encoder_push_scissor(
        encoder, geometry.Rectangle(scroll.view_rect))
    terminalview.terminal_draw_content(
        term, resolver, term.raster_renderer, {
            encoder = encoder,
            layout = layout,
            origin = origin,
            bounds = prepared.bounds,
            frame = prepared.content_frame,
            hyperlink_hover = prepared.hyperlink_hover,
        })
    _ = native.draw_encoder_pop_scissor(encoder)
    terminalview.terminal_draw_overlays(term, resolver, layout)
    uiwidgets.draw_encoded_scrollbar(encoder, scroll.scrollbar)
}

// terminal_prepare_visual preserves grid and service ownership for an outgoing View tail.
terminal_prepare_visual :: proc(
    state: ^core.Euclid_General_State,
    bounds: geometry.Rectangle) -> Terminal_Prepared_Frame {
    term := &state^.terminal
    if !term.initialized {
        return {}
    }
    terminal_apply_text_size(term,
        state^.ui_runtime.preferences.values.interface.text_size_percent)
    resolver := font.cache_terminal_resolver(&state^.font_cache)
    layout := terminalview.terminal_draw_layout(
        term, resolver, bounds, terminal_draw_theme(theme.increased_contrast(
            state^.ui_runtime.preferences.values.interface.increased_contrast,
            state^.ui_runtime.platform_increased_contrast)))
    layout.terminal_focused = false
    if term^.history_explorer.active {
        layout = terminal_explorer_draw_layout(layout, bounds)
        return {
            available = true,
            bounds = bounds,
            layout = layout,
            explorer_active = true,
            explorer = terminal_explorer_layout(
                layout, viewmessages.shell_message(state, .Terminal_History_Query)),
        }
    }
    initial_scroll := terminalview.terminal_initial_scroll_offset(
        term, layout.padded_bounds, layout.content_height)
    scroll := uiwidgets.scroll_container_visual(
        layout.padded_bounds, layout.content_height,
        initial_scroll, layout.line_height * theme.WHEEL_SCROLL_MULTIPLIER,
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    return {
        available = true,
        bounds = bounds,
        layout = layout,
        scroll = scroll,
    }
}
