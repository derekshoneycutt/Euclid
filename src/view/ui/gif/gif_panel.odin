package uigif

import uilayout "../layout"
import native "../../native"

import core "../../../core"
import contentdata "../../../core/content"
import geometry "../../../core/geometry"
import view_font "../../font"
import viewmodel "../model"
import capturemodel "../../capture/model"
import viewmessages "../../messages"
import viewtext "../text"
import input "../../input"
import uiwidgets "../widgets"
import theme "../theme"
import uisemantics "../semantics"
import uisettings "../settings"
import sharinglayout "../layout/sharing"

GIF_SAVE_BUTTON_ID :: 3001
GIF_PATH_INPUT_BOX_ID :: 6205
GIF_PATH_LABEL_WIDTH :: f32(42)
GIF_PATH_INPUT_HEIGHT :: f32(24)
GIF_PATH_INPUT_TOP_OFFSET :: f32(30)
GIF_STATUS_NODE_ID :: 6301
GIF_STATUS_NOTE_NODE_ID :: 6302

// Saved_Path_Input binds the retained text revision to its independent widget state.
Saved_Path_Input :: struct {
    state: ^viewmodel.Ui_Input_Box_State,
    id: int,
    revision: u64,
    label: string,
    order: u32,
}

//   Row y-positions for the GIF panel's two sliders.
Gif_Slider_Rows :: struct {
    downsample_y: f32,
    frame_step_y: f32,
}

//   Shared dependencies for controls in one GIF panel frame.
Gif_Panel_Context :: struct {
    state: ^core.Euclid_General_State,
    panel: geometry.Rectangle,
    mouse_input: input.Input_Frame,
    ui_runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    gif_capture_status: ^capturemodel.Gif_Capture_Status,
    font: view_font.Font_Face,
    resolver: view_font.Font_Resolver,
}

//   Row positions for all controls in one GIF panel layout.
Gif_View_Rows :: struct {
    sliders: Gif_Slider_Rows,
    timing_y: f32,
    save_button_y: f32,
    status_y: f32,
}

//   Fixed prepared interaction results for all GIF panel controls.
Gif_View_Preparation :: struct {
    rows: Gif_View_Rows,
    downsample: uiwidgets.Integer_Slider_Result,
    frame_step: uiwidgets.Integer_Slider_Result,
    animation_timing: uiwidgets.Text_Button_Result,
    recorded_timing: uiwidgets.Text_Button_Result,
    timing_mode: capturemodel.Gif_Capture_Timing_Mode,
    save_button: uiwidgets.Text_Button_Result,
    phase: capturemodel.Gif_Capture_Phase,
    captured_frames: int,
    status_note: [260]u8,
    status_note_len: int,
    last_path: string,
    path_input: uiwidgets.Input_Box_Result,
}

// Gif_Timing_Button_Descriptor describes one playback timing choice.
Gif_Timing_Button_Descriptor :: struct {
    id: int,
    label: string,
    semantic_label: string,
    order: u32,
    rectangle: geometry.Rectangle,
}

// gif_path_input_rect_for_panel resolves the saved-path field from GIF row layout.
gif_path_input_rect_for_panel :: proc(
    panel: geometry.Rectangle,
    text_size_percent := theme.TEXT_SIZE_DEFAULT_PERCENT,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> geometry.Rectangle {
    inset := theme.ui_control_size_metric(
        theme.SETTINGS_PANEL_INSET, control_size_percent)
    header_offset := theme.ui_control_size_metric(
        theme.SETTINGS_HEADER_TOP_OFFSET, control_size_percent)
    stack: geometry.Rectangle = {
        x = panel.x + inset,
        y = panel.y + header_offset,
        width = panel.width - inset * 2,
        height = panel.height - header_offset,
    }
    rows := gif_view_layout_rows(stack, text_size_percent, control_size_percent)
    label_width := theme.ui_scaled_metric(
        GIF_PATH_LABEL_WIDTH, text_size_percent)
    return {
        x = stack.x + label_width,
        y = rows.status_y + gif_path_input_top_offset(
            text_size_percent, control_size_percent),
        width = max(f32(0), stack.width - label_width),
        height = gif_path_input_height(text_size_percent, control_size_percent),
    }
}

// gif_path_input_visible reports whether the saved-path control exists this frame.
gif_path_input_visible :: #force_inline proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    capture_view: capturemodel.Gif_Capture_View) -> bool {
    return runtime != nil && runtime^.layout.active_accordion_section == .Save_Gif &&
        capture_view.phase == .Saved && capture_view.path_available
}

// gif_path_input_rect resolves the visible field against active accordion geometry.
gif_path_input_rect :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) -> geometry.Rectangle {
    return gif_path_input_rect_for_panel(
        sharinglayout.sharing_layout_for_runtime(runtime).gif_panel,
        runtime^.preferences.values.interface.text_size_percent,
        runtime^.preferences.values.interface.control_size_percent)
}

// draw_encoded_gif_geometry encodes GIF controls while capture stays deferred.
draw_encoded_gif_geometry :: proc(
    encoder: ^native.Draw_Encoder, prepared: Gif_View_Preparation) {
    uisettings.draw_encoded_slider_geometry(encoder, prepared.downsample)
    uisettings.draw_encoded_slider_geometry(encoder, prepared.frame_step)
    control_scale := prepared.downsample.track.height / theme.SETTINGS_TRACK_HEIGHT
    animation := prepared.animation_timing.control_geometry.bounds
    recorded := prepared.recorded_timing.control_geometry.bounds
    if prepared.timing_mode == .Animation {
        _ = native.draw_encoder_rectangle(
            encoder, animation, theme.draw_color(encoder, .Selection_Background))
    } else {
        _ = native.draw_encoder_rectangle(
            encoder, recorded, theme.draw_color(encoder, .Selection_Background))
    }
    _ = native.draw_encoder_rectangle_outline(
        encoder, animation, control_scale,
        theme.draw_color(encoder, .Control_Border))
    _ = native.draw_encoder_rectangle_outline(
        encoder, recorded, control_scale,
        theme.draw_color(encoder, .Control_Border))
    button := prepared.save_button.control_geometry.bounds
    _ = native.draw_encoder_rectangle(
        encoder, geometry.Rectangle(button), theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder,         geometry.Rectangle(button), control_scale,
        theme.draw_color(encoder, .Control_Border))
}

// draw_encoded_gif_text emits capture controls while readback remains deferred.
draw_encoded_gif_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    panel: geometry.Rectangle, prepared: Gif_View_Preparation) {
    control_percent :=
        state^.ui_runtime.preferences.values.interface.control_size_percent
    inset := theme.ui_control_size_metric(theme.SETTINGS_PANEL_INSET, control_percent)
    header_offset := theme.ui_control_size_metric(
        theme.SETTINGS_HEADER_TOP_OFFSET, control_percent)
    rows := gif_view_layout_rows({
        x = panel.x + inset,
        y = panel.y + header_offset,
        width = panel.width - inset * 2,
        height = panel.height - header_offset,
    }, state^.ui_runtime.preferences.values.interface.text_size_percent, control_percent)
    x := panel.x + inset
    draw_encoded_gif_slider_text(state, encoder, panel, rows, prepared)
    viewtext.draw_encoded_label(&state^.font_cache, encoder,
        viewmessages.shell_message(state, .Gif_Playback_Timing), x, rows.timing_y)
    animation := prepared.animation_timing.control_geometry.bounds
    recorded := prepared.recorded_timing.control_geometry.bounds
    draw_encoded_gif_button_text(state, encoder,
        viewmessages.shell_message(state, .Gif_Timing_Animation), animation,
        prepared.timing_mode == .Animation)
    draw_encoded_gif_button_text(state, encoder,
        viewmessages.shell_message(state, .Gif_Timing_Recorded), recorded,
        prepared.timing_mode == .Recorded)
    draw_encoded_gif_button_text(state, encoder,
        gif_capture_button_label(state, prepared.phase),
        prepared.save_button.control_geometry.bounds, false)
    draw_encoded_gif_status(state, encoder, prepared, x, rows.status_y)
}

// Draws the scaled value labels associated with the GIF slider controls.
draw_encoded_gif_slider_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    panel: geometry.Rectangle, rows: Gif_View_Rows,
    prepared: Gif_View_Preparation) {
    x := panel.x + theme.ui_control_size_metric(
        theme.SETTINGS_PANEL_INSET,
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    viewtext.draw_encoded_label(
        &state^.font_cache, encoder, viewmessages.shell_message(state, .Gif_Output_Scale),
        x, rows.sliders.downsample_y)
    draw_encoded_gif_value(
        state, encoder, panel, gif_output_scale_label(state, prepared.downsample.value),
        rows.sliders.downsample_y)
    viewtext.draw_encoded_label(
        &state^.font_cache, encoder,
        viewmessages.shell_message(state, .Gif_Capture_Every),
        x, rows.sliders.frame_step_y)
    draw_encoded_gif_value(
        state, encoder, panel,
        gif_capture_cadence_label(state, prepared.frame_step.value, storage[:]),
        rows.sliders.frame_step_y)
}

// draw_encoded_gif_status emits prepared phase, note, and published-path rows.
draw_encoded_gif_status :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Gif_View_Preparation, x, row_y: f32) {
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    viewtext.draw_encoded_label(&state^.font_cache, encoder,
        gif_capture_status_label(state,
            prepared.phase, prepared.captured_frames, storage[:]),
        x, row_y)
    if prepared.status_note_len > 0 {
        status_note := prepared.status_note
        note := string(status_note[:prepared.status_note_len])
        viewtext.draw_encoded_label(&state^.font_cache, encoder, note,
            x, row_y + gif_status_note_offset(
                state^.ui_runtime.preferences.values.interface.text_size_percent))
    }
    if prepared.phase == .Saved && len(prepared.last_path) > 0 {
        text_percent :=
            state^.ui_runtime.preferences.values.interface.text_size_percent
        field := gif_path_input_rect_for_panel(
            sharinglayout.sharing_layout_for_runtime(&state.ui_runtime).gif_panel,
            text_percent,
            state^.ui_runtime.preferences.values.interface.control_size_percent)
        viewtext.draw_encoded_label(&state^.font_cache, encoder,
            viewmessages.shell_message(state, .Gif_Saved_Path_Label), x,
                field.y + (field.height - theme.ui_font_size(text_percent)) * 0.5)
        params := gif_path_input_params(state, field, {}, prepared.last_path)
        uiwidgets.draw_encoded_input_box(encoder, params, prepared.path_input)
    }
}

// gif_path_input_params builds shared saved-path field parameters for update and draw.
gif_path_input_params :: proc(
    state: ^core.Euclid_General_State, rect: geometry.Rectangle,
    frame: input.Input_Frame, text: string) -> uiwidgets.Input_Box_Params {
    return saved_path_input_params(state, rect, frame, text, {
        state = &state.ui_runtime.gif_path_input,
        id = GIF_PATH_INPUT_BOX_ID,
        revision = state.gif_capture_status.last_gif_path_revision,
        label = viewmessages.shell_message(state, .Gif_Saved_Path_Accessible),
        order = 15,
    })
}

// Build one selectable, read-only published-path field with independent selection storage.
saved_path_input_params :: proc(
    state: ^core.Euclid_General_State, rect: geometry.Rectangle,
    frame: input.Input_Frame, text: string,
    path: Saved_Path_Input) -> uiwidgets.Input_Box_Params {
    runtime := &state^.ui_runtime
    focus := runtime^.input.interaction_frame.effective_focus
    target := runtime^.input.interaction_frame.pointer_target
    text_percent := runtime^.preferences.values.interface.text_size_percent
    font_size := theme.ui_font_size(text_percent)
    advance, measured := viewtext.ui_text_column_advance(
        view_font.cache_borrow(&state^.font_cache, .Regular), font_size)
    if !measured {
        advance = theme.TEXT_WRAP_ADVANCE
    }
    return {
        rect = rect,
        clip_rect = runtime^.layout.ui_regions.accordion_rect,
        descriptor = {
            id = uisemantics.semantic_control_id(.Gif_Control, path.id),
            region = .Accordion_Content,
            traversal_order = path.order,
            label = path.label,
            text = text,
            mode = .Read_Only,
            cursor_byte = path.state.cursor_byte,
            anchor_byte = path.state.anchor_byte,
            content_revision = path.revision,
        },
        semantic_focus = runtime^.semantic_focus,
        state = path.state,
        frame = frame,
        focused = focus.kind == .Input_Box && focus.id == path.id,
        pointer_routed = target.focus.kind == .Input_Box &&
            target.id == path.id,
        control_scale = theme.ui_effective_control_scale(
            text_percent, runtime^.preferences.values.interface.control_size_percent),
        column_advance = advance,
        font_size = font_size,
        font = view_font.cache_borrow(&state^.font_cache, .Regular),
        resolver = view_font.cache_terminal_resolver(&state^.font_cache),
    }
}

// draw_encoded_gif_value right-aligns one prepared slider value in the panel.
draw_encoded_gif_value :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    panel: geometry.Rectangle, text: string, row_y: f32) {
    face := view_font.cache_borrow(&state^.font_cache, .Regular)
    font_size := theme.ui_font_size(
        state^.ui_runtime.preferences.values.interface.text_size_percent)
    width, measured := viewtext.ui_text_measure_monospace(
        text, face, font_size, 0)
    if !measured {
        width = 20
    }
    viewtext.draw_encoded_label(&state^.font_cache, encoder, text,
        uisettings.settings_right_aligned_x(panel, width), row_y)
}

// gif_output_scale_label describes one integer downsample factor as output scale.
gif_output_scale_label :: proc(
    state: ^core.Euclid_General_State, factor: int) -> string {
    switch clamp(factor, 1, 4) {
    case 1:
        return viewmessages.shell_message(state, .Gif_Output_Scale_Hundred)
    case 2:
        return viewmessages.shell_message(state, .Gif_Output_Scale_Fifty)
    case 3:
        return viewmessages.shell_message(state, .Gif_Output_Scale_Thirty_Three)
    case 4:
        return viewmessages.shell_message(state, .Gif_Output_Scale_Twenty_Five)
    }
    return viewmessages.shell_message(state, .Gif_Output_Scale_Hundred)
}

// gif_capture_cadence_label writes multi-frame cadence into caller-owned storage.
gif_capture_cadence_label :: proc(
    state: ^core.Euclid_General_State, frame_step: int, storage: []u8) -> string {
    clamped := clamp(frame_step, 1, 4)
    if clamped == 1 {
        return viewmessages.shell_message(state, .Gif_Cadence_Single)
    }
    return viewmessages.shell_format(state, .Gif_Cadence_Multiple,
        []contentdata.Content_Format_Argument{{
            name = "count",
            value = u32(clamped),
        }}, storage)
}

// gif_timing_button_rects divides one row into two stable timing choices.
gif_timing_button_rects :: proc(
    panel: geometry.Rectangle, row_y: f32,
    text_size_percent := theme.TEXT_SIZE_DEFAULT_PERCENT,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) ->
    (geometry.Rectangle, geometry.Rectangle) {
    control_scale := theme.ui_control_size_scale(control_size_percent)
    inset := theme.SETTINGS_PANEL_INSET * control_scale
    button_gap := theme.SETTINGS_GIF_TIMING_BUTTON_GAP * control_scale
    available := panel.width - inset * 2 - button_gap
    width := max(f32(0), available * 0.5)
    y := row_y + gif_timing_button_top_offset(text_size_percent, control_size_percent)
    height := gif_timing_button_height(text_size_percent, control_size_percent)
    animation: geometry.Rectangle = {
        x = panel.x + inset,
        y = y,
        width = width,
        height = height,
    }
    recorded: geometry.Rectangle = {
        x = animation.x + width + button_gap,
        y = y,
        width = width,
        height = height,
    }
    if gif_timing_buttons_stack(
        panel.width, text_size_percent, control_size_percent) {
        stacked_width := max(f32(0), panel.width - inset * 2)
        animation.width = stacked_width
        recorded = {
            x = animation.x,
            y = animation.y + height + button_gap,
            width = stacked_width,
            height = height,
        }
    }
    return animation, recorded
}

// draw_encoded_gif_button_text centers one timing choice in its segment.
draw_encoded_gif_button_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    text: string, rectangle: geometry.Rectangle, selected: bool) {
    face := view_font.cache_borrow(&state^.font_cache, .Regular)
    font_size := theme.ui_font_size(
        state^.ui_runtime.preferences.values.interface.text_size_percent)
    width, measured := viewtext.ui_text_measure_monospace(
        text, face, font_size, 0)
    if !measured {
        width = 0
    }
    tint := theme.draw_color(encoder, .Selection_Text) if
        selected else theme.draw_color(encoder, .Text)
    viewtext.draw_encoded_colored_label(&state^.font_cache, encoder, text,
        {rectangle.x + max(f32(0), (rectangle.width - width) * 0.5),
         rectangle.y + (rectangle.height - font_size) * 0.5}, tint)
}

//   Build one GIF slider parameter record shared by update and draw.
gif_slider_params :: proc(
    ctx: Gif_Panel_Context,
    row_y: f32,
    press_id: int,
    label: string,
    value: int) -> uiwidgets.Integer_Slider_Params {
    return {
        panel = geometry.Rectangle(ctx.panel),
        row_y = row_y,
        mouse_input = ctx.mouse_input,
        press_owner = &ctx.ui_runtime^.input.press_owner,
        semantic_focus = ctx.ui_runtime^.semantic_focus,
        press_id = press_id,
        label = label,
        value = value,
        min_value = 1,
        max_value = 4,
        font = ctx.font,
        text_size_percent =
            ctx.ui_runtime^.preferences.values.interface.text_size_percent,
        control_size_percent =
            ctx.ui_runtime^.preferences.values.interface.control_size_percent,
        font_resolver = ctx.resolver,
        semantic_domain = .Gif_Control,
        semantic_order = u32(press_id - 6201) + 10,
    }
}

//   Build the GIF save/cancel button parameters shared by update and draw.
gif_save_button_params :: proc(
    ctx: Gif_Panel_Context,
    row_y: f32) -> uiwidgets.Text_Button_Params {
    phase := ctx.gif_capture_status.gif_capture_phase
    states := uiwidgets.button_semantic_states(gif_capture_button_enabled(phase))
    if gif_capture_busy(phase) {
        states += {.Busy}
    }
    return {
        id = GIF_SAVE_BUTTON_ID,
        rect = {
            x = ctx.panel.x + theme.ui_control_size_metric(
                theme.SETTINGS_PANEL_INSET,
                ctx.ui_runtime^.preferences.values.interface.control_size_percent),
            y = row_y,
            width = max(f32(0), ctx.panel.width - theme.ui_control_size_metric(
                theme.SETTINGS_PANEL_INSET * 2,
                ctx.ui_runtime^.preferences.values.interface.control_size_percent)),
            height = gif_save_button_height(
                ctx.ui_runtime^.preferences.values.interface.text_size_percent,
                ctx.ui_runtime^.preferences.values.interface.control_size_percent),
        },
        label = gif_capture_button_label(ctx.state, phase),
        enabled = gif_capture_button_enabled(phase),
        mouse = ctx.mouse_input,
        interaction_space_rect = geometry.Rectangle(ctx.panel),
        interaction_enabled = true,
        font = ctx.font,
        font_resolver = ctx.resolver,
        semantics = {
            publish = true,
            focus = ctx.ui_runtime.semantic_focus,
            id = uisemantics.semantic_control_id(.Gif_Control, GIF_SAVE_BUTTON_ID),
            role = .Button,
            states = states,
            region = .Accordion_Content,
            traversal_order = 14,
            clip_bounds = geometry.Rectangle(ctx.panel),
            label = gif_capture_button_label(ctx.state, phase),
        },
    }
}

// gif_timing_button_params builds one choice in the timing selector.
gif_timing_button_params :: proc(
    ctx: Gif_Panel_Context,
    descriptor: Gif_Timing_Button_Descriptor) -> uiwidgets.Text_Button_Params {
    enabled := gif_capture_button_enabled(ctx.gif_capture_status.gif_capture_phase)
    states := uiwidgets.button_semantic_states(enabled)
    animation_selected := descriptor.id == 6203 &&
        ctx.gif_capture_status.gif_timing_mode == .Animation
    recorded_selected := descriptor.id == 6204 &&
        ctx.gif_capture_status.gif_timing_mode == .Recorded
    if animation_selected || recorded_selected {
        states += {.Selected}
    }
    return {
        id = descriptor.id,
        rect = descriptor.rectangle,
        label = descriptor.label,
        enabled = enabled,
        mouse = ctx.mouse_input,
        interaction_space_rect = ctx.panel,
        interaction_enabled = true,
        font = ctx.font,
        font_resolver = ctx.resolver,
        semantics = {
            publish = true,
            focus = ctx.ui_runtime.semantic_focus,
            id = uisemantics.semantic_control_id(.Gif_Control, descriptor.id),
            role = .Button,
            states = states,
            region = .Accordion_Content,
            traversal_order = descriptor.order,
            clip_bounds = geometry.Rectangle(ctx.panel),
            label = descriptor.semantic_label,
        },
    }
}

// gif_capture_button_label describes the action or active work for one phase.
gif_capture_button_label :: proc(
    state: ^core.Euclid_General_State, phase: capturemodel.Gif_Capture_Phase) -> string {
    switch phase {
    case .Armed:
        return viewmessages.shell_message(state, .Gif_Action_Cancel)
    case .Recording:
        return viewmessages.shell_message(state, .Gif_Action_Recording)
    case .Finalizing:
        return viewmessages.shell_message(state, .Gif_Action_Saving)
    case .Idle, .Saved, .Error:
        return viewmessages.shell_message(state, .Gif_Save)
    }
    return viewmessages.shell_message(state, .Gif_Save)
}

// gif_capture_button_enabled reports whether one phase accepts button input.
gif_capture_button_enabled :: #force_inline proc(
    phase: capturemodel.Gif_Capture_Phase) -> bool {
    return phase != .Recording && phase != .Finalizing
}

// Armed capture is cancellable but still busy until it is cancelled, saved or failed.
gif_capture_busy :: #force_inline proc(phase: capturemodel.Gif_Capture_Phase) -> bool {
    return phase == .Armed || phase == .Recording || phase == .Finalizing
}

// gif_capture_status_label writes recording progress into caller-owned storage.
gif_capture_status_label :: proc(
    state: ^core.Euclid_General_State, phase: capturemodel.Gif_Capture_Phase,
    captured_frames: int, storage: []u8) -> string {
    switch phase {
    case .Idle:
        return viewmessages.shell_message(state, .Gif_Status_Idle)
    case .Armed:
        return viewmessages.shell_message(state, .Gif_Status_Armed)
    case .Recording:
        return viewmessages.shell_format(state, .Gif_Status_Recording,
            []contentdata.Content_Format_Argument{{
                name = "count",
                value = i64(captured_frames),
            }}, storage)
    case .Finalizing:
        return viewmessages.shell_message(state, .Gif_Status_Saving)
    case .Saved:
        return viewmessages.shell_message(state, .Gif_Status_Saved)
    case .Error:
        return viewmessages.shell_message(state, .Gif_Status_Error)
    }

    return viewmessages.shell_message(state, .Gif_Status_Idle)
}

// gif_accessibility_status_label reports only meaningful capture milestones.
gif_accessibility_status_label :: proc(
    state: ^core.Euclid_General_State, phase: capturemodel.Gif_Capture_Phase) -> string {
    switch phase {
    case .Idle:
        return viewmessages.shell_message(state, .Gif_Accessibility_Idle)
    case .Armed:
        return viewmessages.shell_message(state, .Gif_Accessibility_Armed)
    case .Recording:
        return viewmessages.shell_message(state, .Gif_Accessibility_Recording)
    case .Finalizing:
        return viewmessages.shell_message(state, .Gif_Accessibility_Saving)
    case .Saved:
        return viewmessages.shell_message(state, .Gif_Accessibility_Saved)
    case .Error:
        return viewmessages.shell_message(state, .Gif_Accessibility_Error)
    }
    return viewmessages.shell_message(state, .Gif_Accessibility_Idle)
}

// register_gif_status publishes bounded milestone and optional error detail nodes.
register_gif_status :: proc(
    ctx: Gif_Panel_Context, result: ^Gif_View_Preparation) {
    text_percent := ctx.ui_runtime.preferences.values.interface.text_size_percent
    inset := theme.ui_control_size_metric(
        theme.SETTINGS_PANEL_INSET,
        ctx.ui_runtime.preferences.values.interface.control_size_percent)
    bounds: geometry.Rectangle = {
        x = ctx.panel.x + inset,
        y = result^.rows.status_y,
        width = max(f32(0), ctx.panel.width - inset * 2),
        height = gif_status_line_height(text_percent),
    }
    states: viewmodel.Ui_Node_State = {.Visible}
    if gif_capture_busy(result^.phase) {
        states += {.Busy}
    }
    progress_storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    progress := ""
    if result^.phase == .Recording {
        progress = gif_capture_status_label(
            ctx.state, result^.phase, result^.captured_frames, progress_storage[:])
    }
    _ = uisemantics.semantic_register_control(ctx.ui_runtime.semantic_focus, {
        id = uisemantics.semantic_control_id(.Gif_Control, GIF_STATUS_NODE_ID),
        role = .Status,
        states = states,
        bounds = bounds,
        clip_bounds = geometry.Rectangle(ctx.panel),
        label = gif_accessibility_status_label(ctx.state, result^.phase),
        value = progress,
        live = .Polite,
        live_progress = true,
    })
    if result^.status_note_len <= 0 {
        return
    }
    note_bounds := bounds
    note_bounds.y += gif_status_note_offset(text_percent)
    note_bounds.height = gif_status_line_height(text_percent)
    note := string(result^.status_note[:result^.status_note_len])
    _ = uisemantics.semantic_register_control(ctx.ui_runtime.semantic_focus, {
        id = uisemantics.semantic_control_id(.Gif_Control, GIF_STATUS_NOTE_NODE_ID),
        role = .Status,
        states = {.Visible},
        bounds = note_bounds,
        clip_bounds = geometry.Rectangle(ctx.panel),
        label = note,
        live = .Polite,
    })
}

//   Place one fixed-size GIF settings row and return it with the advanced cursor.
gif_stack_row :: #force_inline proc(
    rect: geometry.Rectangle, segment_size: f32,
    cursor: uilayout.Stack_Panel_Cursor) -> uilayout.Stack_Panel_Result {

    return uilayout.stack_panel_place_segment(uilayout.Stack_Panel_Params{
        origin_x = rect.x,
        origin_y = rect.y,
        axis = .Y,
        direction_sign = 1,
        rect = geometry.Rectangle(rect),
        can_expand = false,
        segment_size_is_set = true,
        segment_size = segment_size,
        cursor_in = cursor,
    })
}

// Give each GIF slider enough room for its scaled label, track, and hit target.
gif_slider_row_segment_size :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    text_scale := theme.ui_text_scale_factor(text_size_percent)
    control_scale := theme.ui_control_size_scale(control_size_percent)
    text_track_extent := uiwidgets.slider_track_top_offset(text_size_percent) +
        theme.SETTINGS_TRACK_HEIGHT + theme.SETTINGS_TRACK_HIT_PAD_Y * 2 +
        theme.ui_scaled_metric(4, text_size_percent)
    control_track_extent := uiwidgets.slider_track_top_offset(
        text_size_percent, control_size_percent) +
        (theme.SETTINGS_TRACK_HEIGHT + theme.SETTINGS_TRACK_HIT_PAD_Y * 2) *
            control_scale + 4 * control_scale
    return max(max(theme.SETTINGS_GIF_SLIDER_ROW_GAP * text_scale,
        text_track_extent), max(theme.SETTINGS_GIF_SLIDER_ROW_GAP * control_scale,
        control_track_extent))
}

// Scale timing buttons while preserving room for the selected font's glyphs.
gif_timing_button_height :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    return theme.ui_panel_button_height(
        text_size_percent, control_size_percent)
}

// Keep the timing choices below their label with text-scale-aware separation.
gif_timing_button_top_offset :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    scale := theme.ui_effective_control_scale(
        text_size_percent, control_size_percent)
    return max(theme.SETTINGS_GIF_TIMING_BUTTON_TOP_OFFSET * scale,
        theme.ui_font_size(text_size_percent) +
            2 * scale)
}

// Stack timing choices when scaled text no longer fits each side-by-side button.
gif_timing_buttons_stack :: #force_inline proc(
    panel_width: f32, text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> bool {
    scale := theme.ui_control_size_scale(control_size_percent)
    available := max(f32(0), panel_width -
        (theme.SETTINGS_PANEL_INSET * 2 +
            theme.SETTINGS_GIF_TIMING_BUTTON_GAP) * scale)
    estimated_label_width := theme.ui_font_size(text_size_percent) * 5
    return estimated_label_width > available * 0.5
}

// Reserve both timing choices and their margins inside the timing section.
gif_timing_segment_size :: #force_inline proc(
    panel_width: f32, text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    scale := theme.ui_effective_control_scale(
        text_size_percent, control_size_percent)
    buttons_height := gif_timing_button_height(text_size_percent, control_size_percent)
    button_count := 1
    if gif_timing_buttons_stack(
        panel_width + theme.SETTINGS_PANEL_INSET * 2 *
            theme.ui_control_size_scale(control_size_percent),
        text_size_percent, control_size_percent) {
        button_count = 2
    }
    return gif_timing_button_top_offset(
        text_size_percent, control_size_percent) +
        f32(button_count) * buttons_height +
        f32(button_count - 1) * theme.SETTINGS_GIF_TIMING_BUTTON_GAP * scale +
        6 * scale
}

// Size the Save button row and following status gap for the active text scale.
gif_save_button_height :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    return theme.ui_panel_button_height(
        text_size_percent, control_size_percent)
}

// Reserves scaled button height and the status row's top margin.
gif_save_button_segment_size :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    scale := theme.ui_effective_control_scale(
        text_size_percent, control_size_percent)
    return gif_save_button_height(text_size_percent, control_size_percent) +
        theme.SETTINGS_PANEL_INSET * 0.75 * scale
}

// Provides enough vertical room for one line of status text.
gif_status_line_height :: #force_inline proc(text_size_percent: int) -> f32 {
    return theme.ui_font_size(text_size_percent) +
        4 * theme.ui_text_scale_factor(text_size_percent)
}

// Positions an optional detail line below the capture status.
gif_status_note_offset :: #force_inline proc(text_size_percent: int) -> f32 {
    return max(theme.ui_scaled_metric(
        theme.SETTINGS_GIF_STATUS_NOTE_ROW_OFFSET, text_size_percent),
        gif_status_line_height(text_size_percent))
}

// Places the saved-path field below status and optional detail text.
gif_path_input_top_offset :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    scale := theme.ui_effective_control_scale(
        text_size_percent, control_size_percent)
    note_bottom := gif_status_note_offset(text_size_percent) +
        gif_status_line_height(text_size_percent) +
        6 * scale
    return max(GIF_PATH_INPUT_TOP_OFFSET * scale, note_bottom)
}

// Reserves a readable, scale-aware height for the saved-path input.
gif_path_input_height :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    scale := theme.ui_effective_control_scale(
        text_size_percent, control_size_percent)
    return max(GIF_PATH_INPUT_HEIGHT * scale,
        theme.ui_font_size(text_size_percent) +
            8 * scale)
}

// Lay out every GIF control using the active interface text scale.
gif_view_layout_rows :: proc(
    stack_rect: geometry.Rectangle,
    text_size_percent := theme.TEXT_SIZE_DEFAULT_PERCENT,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> Gif_View_Rows {
    stack_cursor := uilayout.stack_panel_cursor_zero()
    downsample_row := gif_stack_row(
        stack_rect,
        gif_slider_row_segment_size(text_size_percent, control_size_percent),
        stack_cursor)
    frame_step_row := gif_stack_row(stack_rect,
        gif_slider_row_segment_size(text_size_percent, control_size_percent),
        downsample_row.cursor_out)
    timing_row := gif_stack_row(stack_rect,
        gif_timing_segment_size(
            stack_rect.width, text_size_percent, control_size_percent),
        frame_step_row.cursor_out)
    save_button_row := gif_stack_row(stack_rect,
        gif_save_button_segment_size(text_size_percent, control_size_percent),
        timing_row.cursor_out)
    status_row := gif_stack_row(stack_rect, 0, save_button_row.cursor_out)
    return {
        sliders = {
            downsample_y = downsample_row.segment_rect.y,
            frame_step_y = frame_step_row.segment_rect.y,
        },
        timing_y = timing_row.segment_rect.y,
        save_button_y = save_button_row.segment_rect.y,
        status_y = status_row.segment_rect.y,
    }
}

//   Resolve the GIF timing selector and publish the selected mode.
prepare_gif_timing_controls :: proc(
    ctx: Gif_Panel_Context, panel: geometry.Rectangle,
    timing_y: f32, result: ^Gif_View_Preparation, interactive := true) {
    text_percent := ctx.ui_runtime^.preferences.values.interface.text_size_percent
    animation_rect, recorded_rect := gif_timing_button_rects(
        panel, timing_y, text_percent,
        ctx.ui_runtime^.preferences.values.interface.control_size_percent)
    result^.animation_timing = uiwidgets.prepare_text_button(gif_timing_button_params(
        ctx, {
            id = 6203,
            label = viewmessages.shell_message(ctx.state, .Gif_Timing_Animation),
            semantic_label = viewmessages.shell_message(
                ctx.state, .Gif_Timing_Animation_Description),
            order = 12,
            rectangle = animation_rect,
        }),
        &ctx.ui_runtime.input.press_owner, interactive)
    result^.recorded_timing = uiwidgets.prepare_text_button(gif_timing_button_params(
        ctx, Gif_Timing_Button_Descriptor{
            id = 6204,
            label = viewmessages.shell_message(ctx.state, .Gif_Timing_Recorded),
            semantic_label = viewmessages.shell_message(
                ctx.state, .Gif_Timing_Recorded_Description),
            order = 13,
            rectangle = recorded_rect,
        }), &ctx.ui_runtime.input.press_owner, interactive)
    if result^.animation_timing.action.activated {
        ctx.gif_capture_status.gif_timing_mode = .Animation
    }
    if result^.recorded_timing.action.activated {
        ctx.gif_capture_status.gif_timing_mode = .Recorded
    }
    result^.timing_mode = ctx.gif_capture_status.gif_timing_mode
}

// prepare_gif_path_input borrows published path text and resolves its interaction.
prepare_gif_path_input :: proc(
    state: ^core.Euclid_General_State, ctx: Gif_Panel_Context,
    mouse_input: input.Input_Frame, result: ^Gif_View_Preparation, interactive := true) {
    result^.last_path = string(ctx.gif_capture_status.last_gif_path[
        :ctx.gif_capture_status.last_gif_path_len])
    if ctx.gif_capture_status.gif_capture_phase != .Saved || len(result^.last_path) == 0 {
        return
    }
    params := gif_path_input_params(state,
        gif_path_input_rect_for_panel(ctx.panel,
            ctx.ui_runtime^.preferences.values.interface.text_size_percent,
            ctx.ui_runtime^.preferences.values.interface.control_size_percent),
        mouse_input, result^.last_path)
    if !interactive {
        params.focused = false
        result^.path_input = uiwidgets.input_box_draw_result(params, false)
        return
    }
    result^.path_input = uiwidgets.input_box_prepare(
        params, &ctx.ui_runtime.input.press_owner)
    if result^.path_input.hovered ||
       ctx.ui_runtime.input.press_owner.kind == .Input_Box {
        ctx.ui_runtime.input.cursor = .Text
    }
}

// prepare_gif_sliders resolves the two bounded value controls.
prepare_gif_sliders :: proc(
    ctx: Gif_Panel_Context, result: ^Gif_View_Preparation, interactive := true) {
    result^.downsample = uiwidgets.prepare_integer_slider(gif_slider_params(
        ctx, result^.rows.sliders.downsample_y, 6201,
        viewmessages.shell_message(ctx.state, .Gif_Downsample_Accessible),
        ctx.gif_capture_status.gif_downsample_factor), interactive)
    result^.frame_step = uiwidgets.prepare_integer_slider(gif_slider_params(
        ctx, result^.rows.sliders.frame_step_y, 6202,
        viewmessages.shell_message(ctx.state, .Gif_Capture_Every),
        ctx.gif_capture_status.gif_frame_step), interactive)
    if result^.downsample.changed {
        ctx.gif_capture_status.gif_downsample_factor = result^.downsample.value
    }
    if result^.frame_step.changed {
        ctx.gif_capture_status.gif_frame_step = result^.frame_step.value
    }
}

// prepare_gif_capture_button resolves and applies the current capture action.
prepare_gif_capture_button :: proc(
    ctx: Gif_Panel_Context,
    result: ^Gif_View_Preparation, interactive := true) {
    params := gif_save_button_params(ctx, result^.rows.save_button_y)
    result^.save_button = uiwidgets.prepare_text_button(
        params, &ctx.ui_runtime.input.press_owner, interactive)
    if result^.save_button.action.activated {
        ctx.gif_capture_status.save_gif_requested = true
    }
}

//   Resolve GIF controls and commit their action before rendering.
prepare_gif_view :: proc(
    state: ^core.Euclid_General_State,
    panel: geometry.Rectangle,
    mouse_input: input.Input_Frame, interactive := true) -> Gif_View_Preparation {
    if state == nil {
        return {}
    }
    ctx: Gif_Panel_Context = {
        state = state,
        panel = panel,
        mouse_input = mouse_input,
        ui_runtime = &state.ui_runtime,
        gif_capture_status = &state.gif_capture_status,
        font = view_font.cache_borrow(&state.font_cache, .Regular),
        resolver = view_font.cache_terminal_resolver(&state.font_cache),
    }
    control_percent := ctx.ui_runtime^.preferences.values.interface.control_size_percent
    inset := theme.ui_control_size_metric(theme.SETTINGS_PANEL_INSET, control_percent)
    header_offset := theme.ui_control_size_metric(
        theme.SETTINGS_HEADER_TOP_OFFSET, control_percent)
    stack_rect: geometry.Rectangle = {
        x = panel.x + inset,
        y = panel.y + header_offset,
        width = panel.width - inset * 2,
        height = panel.height - header_offset,
    }
    text_percent := ctx.ui_runtime^.preferences.values.interface.text_size_percent
    result: Gif_View_Preparation = {
        rows = gif_view_layout_rows(stack_rect, text_percent, control_percent),
    }
    prepare_gif_sliders(ctx, &result, interactive)
    prepare_gif_timing_controls(ctx, panel, result.rows.timing_y, &result, interactive)
    prepare_gif_capture_button(ctx, &result, interactive)
    result.phase = ctx.gif_capture_status.gif_capture_phase
    result.captured_frames = ctx.gif_capture_status.gif_captured_frames
    result.status_note = ctx.gif_capture_status.gif_status_note
    result.status_note_len = ctx.gif_capture_status.gif_status_note_len
    if interactive {
        register_gif_status(ctx, &result)
    }
    prepare_gif_path_input(state, ctx, mouse_input, &result, interactive)
    return result
}
