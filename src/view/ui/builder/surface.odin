package builderui

import buildermodel "../../../animation/builder"
import corecolor "../../../core/color"
import core "../../../core"
import contentdata "../../../core/content"
import geometry "../../../core/geometry"
import shapemodel "../../../shapes/model"
import input "../../input"
import native "../../native"
import projection "../../world/projection"
import viewworld "../../world"
import worldmodel "../../world/model"
import viewfont "../../font"
import viewmodel "../model"
import uisemantics "../semantics"
import theme "../theme"
import uiwidgets "../widgets"
import viewtext "../text"
import uipresentation "../presentation"
import uiaccordion "../layout/accordion"
import viewpresentation "../../presentation"
import viewmessages "../../messages"
import uioverlay "../overlay"
import math "core:math"
import viewzoom "../../zoom"

Builder_Command_Kind :: enum u8 {
    None,
    Edit_Style,
    Edit_Line_Style,
    Hide_Point,
    Show_Point,
    Hide_Line,
    Show_Line,
    Edit_Circle_Style,
    Hide_Circle,
    Show_Circle,
    Move_Point,
    Move_Line_Endpoint,
    Move_Line,
    Move_Circle,
    Resize_Circle,
}

BUILDER_SELECTION_BREATH_PERIOD_SECONDS :: f32(1.6)
BUILDER_SELECTION_BREATH_MAX_EXPANSION :: f32(0.6)
BUILDER_DRAG_THRESHOLD :: f32(4)
BUILDER_LINE_ENDPOINT_HIT_RADIUS :: f32(12)
BUILDER_LINE_ENDPOINT_HANDLE_RADIUS :: f32(5)
BUILDER_CIRCLE_CENTER_HIT_RADIUS :: f32(12)

Builder_Command_Request :: struct {
    kind: Builder_Command_Kind,
    point: buildermodel.Point_Identity,
    line: buildermodel.Line_Identity,
    circle: buildermodel.Circle_Identity,
    endpoint: buildermodel.Line_Endpoint_Kind,
    style: buildermodel.Point_Style_Edit,
    position: geometry.Vector3,
    radius: f32,
}

Builder_Placement_Request :: struct {
    kind: Builder_Placement_Kind,
    active: bool,
    anchor_position: geometry.Vector3,
    position: geometry.Vector3,
    color: corecolor.Color_RGBA8,
    brush_size: f32,
}

Builder_Placement_Kind :: enum u8 {
    Point,
    Line,
    Circle,
}

Builder_Hit_Accumulator :: struct {
    selection: buildermodel.Selection,
    distance_squared: f32,
    creation_order: u64,
}

Builder_Surface_Layout :: struct {
    panel: geometry.Rectangle,
    panel_clip: geometry.Rectangle,
    tool_section: geometry.Rectangle,
    tool_clip: geometry.Rectangle,
    options_section: geometry.Rectangle,
    clip: geometry.Rectangle,
    select_tool: geometry.Rectangle,
    tool: geometry.Rectangle,
    line_tool: geometry.Rectangle,
    circle_tool: geometry.Rectangle,
    palette: [4]geometry.Rectangle,
    brush_row_y: f32,
    hide: geometry.Rectangle,
    show: geometry.Rectangle,
    status_y: f32,
    text_size: f32,
    scale: f32,
    content_height: f32,
}

Builder_Options_Layout :: struct {
    palette: [4]geometry.Rectangle,
    brush_row_y: f32,
    hide: geometry.Rectangle,
    show: geometry.Rectangle,
    status_y: f32,
    content_height: f32,
}

Builder_Options_Layout_Request :: struct {
    section: geometry.Rectangle,
    section_y: f32,
    padding: f32,
    button_height: f32,
    text_size: f32,
    scale: f32,
}

Builder_Surface_Sections :: struct {
    panel_clip: geometry.Rectangle,
    tool_section: geometry.Rectangle,
    tool_clip: geometry.Rectangle,
    options_section: geometry.Rectangle,
    options_clip: geometry.Rectangle,
    toolbar: [4]geometry.Rectangle,
    options: Builder_Options_Layout,
}

Builder_Surface_Preparation :: struct {
    active: bool,
    mcp_pointer_consumed: bool,
    layout: Builder_Surface_Layout,
    select_button: uiwidgets.Text_Button_Result,
    tool_button: uiwidgets.Text_Button_Result,
    line_button: uiwidgets.Text_Button_Result,
    circle_button: uiwidgets.Text_Button_Result,
    palette_buttons: [4]uiwidgets.Text_Button_Result,
    brush: uiwidgets.Integer_Slider_Result,
    hide_button: uiwidgets.Text_Button_Result,
    show_button: uiwidgets.Text_Button_Result,
    scroll: uiwidgets.Scroll_Container_Update_Result,
    tool_active: bool,
    line_tool_active: bool,
    circle_tool_active: bool,
    contextual_options_visible: bool,
    command: Builder_Command_Request,
    placement: Builder_Placement_Request,
}

Builder_Button_Semantics_Input :: struct {
    id: int,
    label: string,
    order: u32,
    clip: geometry.Rectangle,
    interactive: bool,
    value: string,
    selected: bool,
}

Builder_Pointer_Gesture_Input :: struct {
    frame: input.Input_Frame,
    mouse: geometry.Vector2,
    over_board: bool,
    shake_enabled: bool,
}

Builder_Mcp_Pointer_Action :: enum u8 {
    Hover,
    Press,
    Hold,
    Release,
    Cancel,
}

Builder_Mcp_Pointer_Sample :: struct {
    active: bool,
    action: Builder_Mcp_Pointer_Action,
    board_position: geometry.Vector2,
}

Builder_Visibility_Button_Input :: struct {
    layout: Builder_Surface_Layout,
    interactive: bool,
    selected_visible: bool,
    show: bool,
}

Builder_Brush_Slider_Input :: struct {
    frame: input.Input_Frame,
    layout: Builder_Surface_Layout,
    interactive: bool,
    brush_value: int,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
}

Builder_Point_Marker_Draw :: struct {
    position: geometry.Vector3,
    color: corecolor.Color_RGBA8,
    brush_size: f32,
    waiting: bool,
}

Builder_Text_Button_Draw :: struct {
    bounds: geometry.Rectangle,
    prepared: uiwidgets.Text_Button_Result,
    label: string,
    layout: Builder_Surface_Layout,
    selected: bool,
}

// Resolve one of the four fixed Builder palette colors.
builder_palette_color :: #force_inline proc(index: int) -> corecolor.Color_RGBA8 {
    switch index {
    case 0:
        return {70, 130, 180, 255}
    case 1:
        return {255, 130, 171, 255}
    case 2:
        return {205, 198, 115, 255}
    case 3:
        return {153, 153, 153, 255}
    }
    return buildermodel.BUILDER_DEFAULT_COLOR
}

// Resolve a Builder palette control's accessible name from the active locale.
builder_palette_name :: proc(
    state: ^core.Euclid_General_State, index: int) -> string {
    id := contentdata.Content_Message_Id.Builder_Palette_Steelblue
    switch index {
    case 1:
        id = .Builder_Palette_Palevioletred
    case 2:
        id = .Builder_Palette_Khaki
    case 3:
        id = .Builder_Palette_Grey
    }
    return viewmessages.shell_message(state, id)
}

// Reconcile inactive Builder selection and report whether the surface may prepare.
builder_surface_selection_ready :: proc(state: ^core.Euclid_General_State) -> bool {
    if is_builder_selected(state) {
        return true
    }
    if state == nil {
        return false
    }
    if state^.builder.gesture_active || state^.builder.drag_active ||
        state^.builder.line_endpoint_drag_active || state^.builder.line_drag_active ||
        state^.builder.circle_drag_active ||
        builder_control_press_id(state^.ui_runtime.input.press_owner.id) {
        builder_release_surface_capture(state)
    }
    return false
}

// Prepare Builder controls, gestures, semantic nodes, and frame-local commands.
prepare_builder_surface :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    mcp_pointer: ^Builder_Mcp_Pointer_Sample = nil) -> Builder_Surface_Preparation {
    result: Builder_Surface_Preparation
    if state == nil {
        return result
    }
    if !builder_surface_selection_ready(state) {
        return result
    }
    runtime := &state^.ui_runtime
    panel := geometry.Rectangle(runtime^.layout.ui_regions.text_rect)
    clip := geometry.Rectangle(uiaccordion.ui_presentation_clip(
        &runtime^.layout, panel))
    visible := uipresentation.ui_presentation_is_visible(&runtime^.presentation) &&
        clip.width > 0 && clip.height > 0
    interactive := builder_reconcile_surface_interaction(
        state, visible, frame.window_focused)
    surface_frame := frame
    if !interactive {
        surface_frame = input.input_frame_filter_pointer(frame, {.Screen_Position})
    }
    result.active = true
    result.layout = builder_surface_layout(state, panel, clip)
    builder_reconcile_capture_layout(state, panel, clip,
        geometry.Rectangle(runtime^.layout.ui_regions.world_rect))
    builder_prepare_surface_interactions(
        state, surface_frame, interactive,
        visible && !builder_surface_overlay_active(state), &result)
    builder_prepare_mcp_or_board_gesture(state, surface_frame, mcp_pointer, &result)
    return result
}

// Prepare scrolling, semantics, controls, and board gestures for one surface frame.
builder_prepare_surface_interactions :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive, semantics_visible: bool,
    result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    builder_prepare_scroll(state, frame, interactive, result)
    builder_reconcile_waiting_point(builder)
    builder_reconcile_waiting_line(builder)
    builder_reconcile_waiting_circle(builder)
    builder_prepare_selection_draft(builder)
    builder_prepare_pending_action(state, &result^.command)
    if result^.command.kind == .None && !builder_brush_slider_captured(state) {
        result^.command = builder_pending_style_request(builder)
    }
    builder_register_surface_semantics(
        state, semantics_visible, result^.layout.panel_clip)
    builder_prepare_surface_controls(state, frame, interactive, result)
    result^.tool_active, result^.line_tool_active, result^.circle_tool_active =
        builder^.tool == .Point, builder^.tool == .Line, builder^.tool == .Circle
}

// Route one MCP board sample only to Builder, preserving ordinary UI pointer input.
builder_prepare_mcp_or_board_gesture :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    mcp_pointer: ^Builder_Mcp_Pointer_Sample,
    result: ^Builder_Surface_Preparation) {
    if mcp_pointer == nil || !mcp_pointer.active {
        builder_prepare_board_gesture(state, frame, result)
        return
    }
    if mcp_pointer.action == .Cancel {
        builder_cancel_gesture(state)
        result.mcp_pointer_consumed = true
        return
    }
    pointer_frame, valid := builder_mcp_pointer_frame(state, frame, mcp_pointer^)
    if !valid {
        return
    }
    builder_prepare_board_gesture(state, pointer_frame, result)
    result.mcp_pointer_consumed = true
}

// Project a board-space MCP sample through the current Builder pose and shake.
builder_mcp_pointer_frame :: proc(
    state: ^core.Euclid_General_State,
    base: input.Input_Frame,
    sample: Builder_Mcp_Pointer_Sample) ->
    (input.Input_Frame, bool) {
    if math.is_nan(sample.board_position.x) || math.is_inf(sample.board_position.x) ||
        math.is_nan(sample.board_position.y) || math.is_inf(sample.board_position.y) ||
        sample.board_position.x < -0.25 ||
        sample.board_position.x > 1.25 ||
        sample.board_position.y < -0.25 ||
        sample.board_position.y > 1.25 {
        return {}, false
    }
    shake_enabled :=
        state^.gif_capture_status.gif_capture_phase != .Recording &&
        !viewpresentation.presentation_reduced_motion_enabled(state)
    scale := state^.iso_scale
    _ = projection.screenshake_apply_origin(&scale, shake_enabled)
    result := base
    result.window_focused = true
    result.mouse_moved = true
    projected := projection.iso_to_cartesian(
        geometry.Vector3{
            sample.board_position.x,
            sample.board_position.y,
            0,
        },
        scale)
    result.mouse_position = {
        x = projected.x,
        y = projected.y,
    }
    builder_mcp_pointer_apply_phase(&result, sample.action)
    return result, true
}

// Apply exact press, hold, release or hover button phases to a synthetic frame.
builder_mcp_pointer_apply_phase :: proc(
    frame: ^input.Input_Frame,
    action: Builder_Mcp_Pointer_Action) {
    frame.mouse_pressed = {}
    frame.mouse_released = {}
    frame.mouse_down = {}
    switch action {
    case .Hover:
    case .Press:
        frame.mouse_pressed = {.Left}
        frame.mouse_down = {.Left}
    case .Hold:
        frame.mouse_down = {.Left}
    case .Release:
        frame.mouse_released = {.Left}
    case .Cancel:
    }
}

// Release Builder captures and gate input behind focus loss or modal overlays.
builder_reconcile_surface_interaction :: proc(
    state: ^core.Euclid_General_State, visible, window_focused: bool) -> bool {
    interactive := visible && window_focused &&
        !builder_surface_overlay_active(state)
    if !interactive {
        builder_release_surface_capture(state)
    }
    return interactive
}

// Identify UI overlays that must own all pointer and keyboard interaction.
builder_surface_overlay_active :: #force_inline proc(
    state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.ui_runtime
    return runtime^.context_menu.active || runtime^.membership.active
}

// Compute compact Builder panel geometry using the active UI scale.
builder_surface_layout :: proc(
    state: ^core.Euclid_General_State,
    panel, clip: geometry.Rectangle) -> Builder_Surface_Layout {
    prefs := state^.ui_runtime.preferences.values.interface
    scale := theme.ui_control_size_scale(prefs.control_size_percent)
    text_size := theme.ui_font_size(prefs.text_size_percent)
    sections := builder_surface_layout_sections(panel, clip, text_size, scale)
    return builder_surface_layout_result(panel, sections, text_size, scale)
}

// Compute fixed sections, toolbar controls, and contextual control geometry.
builder_surface_layout_sections :: proc(
    panel, clip: geometry.Rectangle, text_size, scale: f32) ->
    Builder_Surface_Sections {
    inset := 6 * scale
    button_height := max(26 * scale, text_size + 8 * scale)
    section_padding := 6 * scale
    section_gap := 8 * scale
    inner_width := max(f32(0), panel.width - inset * 2)
    tool_section: geometry.Rectangle = {
        x = panel.x + inset,
        y = panel.y + inset,
        width = inner_width,
        height = button_height + section_padding * 2,
    }
    toolbar := builder_toolbar_buttons_layout(
        tool_section, section_padding, button_height, 6 * scale)
    options_y := tool_section.y + tool_section.height + section_gap
    options_section: geometry.Rectangle = {
        x = panel.x + inset,
        y = options_y,
        width = inner_width,
        height = max(f32(0), panel.y + panel.height - inset - options_y),
    }
    options := builder_options_layout({
        section = options_section,
        section_y = options_y,
        padding = section_padding,
        button_height = button_height,
        text_size = text_size,
        scale = scale,
    })
    panel_clip := geometry.Rectangle(clip)
    tool_clip := builder_rectangle_intersection(tool_section, panel_clip)
    options_clip := builder_rectangle_intersection(options_section, panel_clip)
    return {
        panel_clip = panel_clip,
        tool_section = tool_section,
        tool_clip = tool_clip,
        options_section = options_section,
        options_clip = options_clip,
        toolbar = toolbar,
        options = options,
    }
}

// Clear the transient waiting line only after its own construction completes.
builder_reconcile_waiting_line :: proc(builder: ^buildermodel.Runtime) {
    if builder^.waiting_line.generation == 0 {
        return
    }
    line := builder_find_line(builder, builder^.waiting_line)
    if line == nil || line^.state == .Ready || line^.state == .Failed {
        builder^.waiting_line = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
    }
}

// Clear the transient waiting circle only after its construction completes.
builder_reconcile_waiting_circle :: proc(builder: ^buildermodel.Runtime) {
    if builder^.waiting_circle.generation == 0 {
        return
    }
    circle := builder_find_circle(builder, builder^.waiting_circle)
    if circle == nil || circle^.state == .Ready || circle^.state == .Failed {
        builder^.waiting_circle = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
    }
}

// Assemble all prepared Builder geometry into its public layout record.
builder_surface_layout_result :: proc(
    panel: geometry.Rectangle, sections: Builder_Surface_Sections,
    text_size, scale: f32) -> Builder_Surface_Layout {
    return {
        panel = panel,
        panel_clip = sections.panel_clip,
        tool_section = sections.tool_section,
        tool_clip = sections.tool_clip,
        options_section = sections.options_section,
        clip = sections.options_clip,
        select_tool = sections.toolbar[0],
        tool = sections.toolbar[1],
        line_tool = sections.toolbar[2],
        circle_tool = sections.toolbar[3],
        palette = sections.options.palette,
        brush_row_y = sections.options.brush_row_y,
        hide = sections.options.hide,
        show = sections.options.show,
        status_y = sections.options.status_y,
        text_size = text_size,
        scale = scale,
        content_height = sections.options.content_height,
    }
}

// Lay out the fixed neutral, Point, Line, and Circle controls in the toolbar row.
builder_toolbar_buttons_layout :: proc(
    section: geometry.Rectangle,
    padding, button_size, gap: f32) -> [4]geometry.Rectangle {
    x := section.x + padding
    y := section.y + padding
    return {
        {
            x = x,
            y = y,
            width = button_size,
            height = button_size,
        },
        {
            x = x + button_size + gap,
            y = y,
            width = button_size,
            height = button_size,
        },
        {
            x = x + (button_size + gap) * 2,
            y = y,
            width = button_size,
            height = button_size,
        },
        {
            x = x + (button_size + gap) * 3,
            y = y,
            width = button_size,
            height = button_size,
        },
    }
}

// Lay out style controls within the contextual Builder section.
builder_options_layout :: proc(
    request: Builder_Options_Layout_Request) -> Builder_Options_Layout {
    gap := 6 * request.scale
    control_width := max(f32(0), request.section.width -
        request.padding * 2 - theme.SCROLLBAR_WIDTH * request.scale)
    palette_width := max(f32(0), (control_width - gap * 3) / 4)
    palette_y := request.section_y + request.padding
    palette := builder_palette_layout(
        request.section.x + request.padding, palette_y, palette_width, gap,
        request.button_height)
    brush_row_y := palette_y + request.button_height +
        request.text_size + 10 * request.scale
    action_y := brush_row_y + request.text_size + 38 * request.scale
    action_width := max(f32(0), (control_width - gap) * 0.5)
    status_y := action_y + request.button_height + 12 * request.scale
    return {
        palette = palette,
        brush_row_y = brush_row_y,
        hide = {
            x = request.section.x + request.padding,
            y = action_y,
            width = action_width,
            height = request.button_height,
        },
        show = {
            x = request.section.x + request.padding + action_width + gap,
            y = action_y,
            width = action_width,
            height = request.button_height,
        },
        status_y = status_y,
        content_height = status_y + request.text_size +
            request.padding - request.section_y,
    }
}

// Lay out the four equally sized Builder palette swatches.
builder_palette_layout :: proc(
    x, y, width, gap, height: f32) -> [4]geometry.Rectangle {
    palette: [4]geometry.Rectangle
    for index in 0..<4 {
        palette[index] = {
            x = x + f32(index) * (width + gap),
            y = y,
            width = width,
            height = height,
        }
    }
    return palette
}

// Intersect a fixed Builder section with the visible presentation clip.
builder_rectangle_intersection :: #force_inline proc(
    rect, clip: geometry.Rectangle) -> geometry.Rectangle {
    left := max(rect.x, clip.x)
    top := max(rect.y, clip.y)
    right := min(rect.x + rect.width, clip.x + clip.width)
    bottom := min(rect.y + rect.height, clip.y + clip.height)
    return {
        x = left,
        y = top,
        width = max(f32(0), right - left),
        height = max(f32(0), bottom - top),
    }
}

// Prepare the contextual section's scroll range without moving the fixed header.
builder_prepare_scroll :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    ui := &state^.ui_runtime
    builder_ui := &ui^.builder
    layout := &result^.layout
    content_height := f32(0)
    if builder_contextual_options_visible(&state^.builder) {
        content_height = layout^.content_height
    }
    if interactive {
        step := layout^.text_size * theme.WHEEL_SCROLL_MULTIPLIER
        result^.scroll = uiwidgets.scroll_container_update({
            id = BUILDER_SCROLLBAR_ID,
            rect = layout^.clip,
            scroll_y_in = builder_ui^.scroll_y,
            content_height = content_height,
            mouse_input = frame,
            interaction_space_rect = layout^.clip,
            wheel_step = step,
            control_size_percent = ui^.preferences.values.interface.control_size_percent,
            press_owner = &ui^.input.press_owner,
            state_in = {
                is_dragging_thumb = builder_ui^.scroll_dragging,
                drag_offset_y = builder_ui^.scroll_drag_off,
            },
            semantic_focus = ui^.semantic_focus,
            semantic_id = uisemantics.semantic_control_id(
                .Builder, BUILDER_SURFACE_SEMANTIC_ID),
        })
    } else {
        result^.scroll = uiwidgets.scroll_container_visual(
            layout^.clip, content_height, builder_ui^.scroll_y,
            layout^.text_size * theme.WHEEL_SCROLL_MULTIPLIER,
            ui^.preferences.values.interface.control_size_percent)
        builder_ui^.scroll_dragging = false
        builder_ui^.scroll_drag_off = 0
    }
    builder_ui^.scroll_y = result^.scroll.scroll_y_out
    builder_ui^.scroll_dragging = result^.scroll.state_out.is_dragging_thumb
    builder_ui^.scroll_drag_off = result^.scroll.state_out.drag_offset_y
    builder_scroll_layout(layout, result^.scroll.scroll_y_out)
}

// Offset only contextual controls; the panel, sections, and toolbar stay fixed.
builder_scroll_layout :: proc(layout: ^Builder_Surface_Layout, scroll_y: f32) {
    for &palette in layout^.palette {
        palette.y -= scroll_y
    }
    layout^.brush_row_y -= scroll_y
    layout^.hide.y -= scroll_y
    layout^.show.y -= scroll_y
    layout^.status_y -= scroll_y
}

// Register the scrollable Builder surface as the accessible keyboard target.
builder_register_surface_semantics :: proc(
    state: ^core.Euclid_General_State, visible: bool,
    clip: geometry.Rectangle) {
    if !visible {
        return
    }
    label := viewmessages.shell_message(state, .Builder_Status_Idle)
    _ = uisemantics.semantic_register_control(state^.ui_runtime.semantic_focus, {
        id = uisemantics.semantic_control_id(.Builder, BUILDER_SURFACE_SEMANTIC_ID),
        role = .Panel,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Scroll, .Set_Value},
        region = .Presentation,
        traversal_order = 0,
        bounds = clip,
        clip_bounds = clip,
        label = label,
        value = label,
    })
}

// Invalidate Builder captures when its panel or world geometry changes.
builder_reconcile_capture_layout :: proc(
    state: ^core.Euclid_General_State,
    panel, clip, world_rect: geometry.Rectangle) {
    ui := &state^.ui_runtime.builder
    changed := ui^.layout_initialized &&
        (ui^.last_panel != panel || ui^.last_clip != clip ||
            ui^.last_world != world_rect)
    if changed {
        builder_release_surface_capture(state)
    }
    ui^.layout_initialized = true
    ui^.last_panel = panel
    ui^.last_clip = clip
    ui^.last_world = world_rect
}

// Release only a Builder-owned gesture or scrollbar capture.
builder_release_surface_capture :: proc(state: ^core.Euclid_General_State) {
    builder_cancel_gesture(state)
    ui := &state^.ui_runtime
    uiwidgets.scroll_container_release_press(
        &ui^.input.press_owner, BUILDER_SCROLLBAR_ID,
        &ui^.builder.scroll_dragging, &ui^.builder.scroll_drag_off)
    if ui^.input.press_owner.active &&
        builder_control_press_id(ui^.input.press_owner.id) {
        ui^.input.press_owner = {}
    }
}

// Prepare Builder buttons and the brush slider without owning frame submission.
builder_prepare_surface_controls :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    visible: bool, result: ^Builder_Surface_Preparation) {
    builder_prepare_select_button(state, frame, visible, result)
    builder_prepare_tool_button(state, frame, visible, result)
    builder_prepare_line_tool_button(state, frame, visible, result)
    builder_prepare_circle_tool_button(state, frame, visible, result)
    result^.contextual_options_visible =
        builder_contextual_options_visible(&state^.builder)
    if !result^.contextual_options_visible {
        return
    }
    builder_prepare_palette_buttons(state, frame, visible, result)
    builder_prepare_brush_slider(state, frame, visible, result)
    builder_prepare_visibility_buttons(state, frame, visible, result)
}

// Prepare the neutral selection control and clear selection on activation.
builder_prepare_select_button :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    layout := result^.layout
    label := viewmessages.shell_message(state, .Builder_Tool_Select)
    selected := builder^.tool == .None &&
        builder^.selection.kind == .None
    result^.select_button = uiwidgets.prepare_text_button({
        id = BUILDER_SELECT_BUTTON_ID,
        rect = layout.select_tool,
        label = label,
        enabled = true,
        mouse = frame,
        interaction_space_rect = layout.tool_clip,
        interaction_enabled = interactive,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantics = builder_button_semantics(runtime, {
            id = BUILDER_SELECT_BUTTON_ID,
            label = label,
            order = 1,
            clip = layout.tool_clip,
            interactive = interactive,
            value = builder_tool_semantic_value(state, builder^.tool, .None),
            selected = selected,
        }),
    }, &runtime^.input.press_owner, interactive)
    builder_offer_toolbar_tooltip(state, BUILDER_SELECT_BUTTON_ID, label,
        layout.select_tool, result^.select_button)
    if result^.select_button.action.activated {
        builder_apply_select_button_activation(state, result)
    }
}

// Show style controls while either tool is armed or a shape is selected.
builder_contextual_options_visible :: #force_inline proc(
    builder: ^buildermodel.Runtime) -> bool {
    return builder^.tool != .None ||
        builder^.selection.kind != .None ||
        builder^.placement_phase != .Idle
}

// Prepare and apply the Builder tool button for one surface frame.
builder_prepare_tool_button :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    layout := result^.layout
    tool_label := viewmessages.shell_message(state, .Builder_Tool_Point)
    tool_value := builder_tool_semantic_value(state, builder^.tool, .Point)
    result^.tool_button = uiwidgets.prepare_text_button({
        id = BUILDER_TOOL_BUTTON_ID,
        rect = layout.tool,
        label = tool_label,
        enabled = true,
        mouse = frame,
        interaction_space_rect = result^.layout.tool_clip,
        interaction_enabled = interactive,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantics = builder_button_semantics(runtime, {
            id = BUILDER_TOOL_BUTTON_ID,
            label = tool_label,
            order = 2,
            clip = layout.tool_clip,
            interactive = interactive,
            value = tool_value,
            selected = builder^.tool == .Point,
        }),
    }, &runtime^.input.press_owner, interactive)
    builder_offer_toolbar_tooltip(state, BUILDER_TOOL_BUTTON_ID, tool_label,
        layout.tool, result^.tool_button)
    if result^.tool_button.action.activated {
        builder_apply_tool_button_activation(state, .Point, result)
    }
}

// Prepare the Line tool beside Point with matching localized semantics.
builder_prepare_line_tool_button :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    label := viewmessages.shell_message(state, .Builder_Tool_Line)
    result^.line_button = uiwidgets.prepare_text_button({
        id = BUILDER_LINE_TOOL_BUTTON_ID,
        rect = result^.layout.line_tool,
        label = label,
        enabled = true,
        mouse = frame,
        interaction_space_rect = result^.layout.tool_clip,
        interaction_enabled = interactive,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantics = builder_button_semantics(runtime, {
            id = BUILDER_LINE_TOOL_BUTTON_ID,
            label = label,
            order = 3,
            clip = result^.layout.tool_clip,
            interactive = interactive,
            value = builder_tool_semantic_value(state, builder^.tool, .Line),
            selected = builder^.tool == .Line,
        }),
    }, &runtime^.input.press_owner, interactive)
    builder_offer_toolbar_tooltip(state, BUILDER_LINE_TOOL_BUTTON_ID, label,
        result^.layout.line_tool, result^.line_button)
    if result^.line_button.action.activated {
        builder_apply_tool_button_activation(state, .Line, result)
    }
}

// Prepare the Circle tool beside Line with matching localized semantics.
builder_prepare_circle_tool_button :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    label := viewmessages.shell_message(state, .Builder_Tool_Circle)
    result^.circle_button = uiwidgets.prepare_text_button({
        id = BUILDER_CIRCLE_TOOL_BUTTON_ID,
        rect = result^.layout.circle_tool,
        label = label,
        enabled = true,
        mouse = frame,
        interaction_space_rect = result^.layout.tool_clip,
        interaction_enabled = interactive,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantics = builder_button_semantics(runtime, {
            id = BUILDER_CIRCLE_TOOL_BUTTON_ID,
            label = label,
            order = 4,
            clip = result^.layout.tool_clip,
            interactive = interactive,
            value = builder_tool_semantic_value(state, builder^.tool, .Circle),
            selected = builder^.tool == .Circle,
        }),
    }, &runtime^.input.press_owner, interactive)
    builder_offer_toolbar_tooltip(state, BUILDER_CIRCLE_TOOL_BUTTON_ID, label,
        result^.layout.circle_tool, result^.circle_button)
    if result^.circle_button.action.activated {
        builder_apply_tool_button_activation(state, .Circle, result)
    }
}

// Offer a localized toolbar label as the shared pointer and keyboard tooltip.
builder_offer_toolbar_tooltip :: proc(
    state: ^core.Euclid_General_State, id: int, label: string,
    bounds: geometry.Rectangle, button: uiwidgets.Text_Button_Result) {
    runtime := &state^.ui_runtime
    owner := uisemantics.semantic_control_id(.Builder, id)
    if button.pressed || button.action.activated {
        uioverlay.tooltip_dismiss(&runtime^.tooltip, owner)
    }
    uioverlay.tooltip_offer(&runtime^.tooltip, {
        owner = owner,
        source = uioverlay.tooltip_control_source(
            &runtime^.input, runtime^.semantic_focus, owner, id),
        anchor = bounds,
        prefer_above = true,
        text = label,
    })
}

// Preserve inspector edits before clearing selection or disarming the Point tool.
builder_apply_select_button_activation :: proc(
    state: ^core.Euclid_General_State,
    result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        builder_defer_action(state, .Clear_Selection, builder^.selection)
        if !builder_brush_slider_captured(state) {
            result^.command = builder_pending_style_request(builder)
        }
        return
    }
    builder_clear_selection(builder)
}

// Return to neutral selection mode without discarding the next-point style.
builder_clear_selection :: proc(builder: ^buildermodel.Runtime) {
    builder^.tool = .None
    builder^.selected_point = {}
    builder^.selected_line = {}
    builder_set_selection(builder, {})
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
    if builder^.placement_phase != .Waiting {
        builder^.placement_phase = .Idle
        builder^.placement_status = .Ready
    }
    builder^.selected_circle = {}
}

// Preserve a dirty point-style draft before toggling the construction tool.
builder_apply_tool_button_activation :: proc(
    state: ^core.Euclid_General_State,
    requested: buildermodel.Tool_Mode,
    result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        action := viewmodel.Ui_Builder_Pending_Action.Arm_Point_Tool
        if requested == .Line {
            action = .Arm_Line_Tool
        } else if requested == .Circle {
            action = .Arm_Circle_Tool
        }
        builder_defer_action(state, action, builder^.selection)
        if !builder_brush_slider_captured(state) {
            result^.command = builder_pending_style_request(builder)
        }
        return
    }
    builder_activate_tool(builder, requested)
}

// Describe the localized active or inactive tool value for accessibility.
builder_tool_semantic_value :: proc(
    state: ^core.Euclid_General_State,
    tool, requested: buildermodel.Tool_Mode) -> string {
    if tool == requested {
        return viewmessages.shell_message(state, .Builder_Tool_Active)
    }
    return viewmessages.shell_message(state, .Builder_Tool_Inactive)
}

// Prepare the fixed palette buttons and apply any selected color.
builder_prepare_palette_buttons :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    font := viewfont.cache_borrow(&state^.font_cache, .Regular)
    resolver := viewfont.cache_terminal_resolver(&state^.font_cache)
    for index in 0..<BUILDER_PALETTE_BUTTON_COUNT {
        id := BUILDER_PALETTE_BUTTON_BASE_ID + index
        label := builder_palette_name(state, index)
        result^.palette_buttons[index] = uiwidgets.prepare_text_button({
            id = id,
            rect = result^.layout.palette[index],
            label = label,
            enabled = true,
            mouse = frame,
            interaction_space_rect = result^.layout.clip,
            interaction_enabled = interactive,
            font = font,
            font_resolver = resolver,
            semantics = builder_button_semantics(runtime, {
                id = id,
                label = label,
                order = u32(index + 5),
                clip = result^.layout.clip,
                interactive = interactive,
                selected = builder_palette_is_selected(builder, index),
            }),
        }, &runtime^.input.press_owner, interactive)
        if !result^.palette_buttons[index].action.activated {
            continue
        }
        builder_apply_palette_choice(builder, index, &result^.command)
    }
}

// Build semantic button metadata for one control in the Builder surface.
builder_button_semantics :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    request: Builder_Button_Semantics_Input) -> uiwidgets.Button_Semantics {
    states := uiwidgets.button_semantic_states(true)
    if request.selected {
        states += {.Selected}
    }
    return {
        publish = request.interactive,
        focus = runtime^.semantic_focus,
        id = uisemantics.semantic_control_id(.Builder, request.id),
        role = .Button,
        states = states,
        region = .Presentation,
        traversal_order = request.order,
        clip_bounds = request.clip,
        label = request.label,
        value = request.value,
    }
}

// Describe which palette color is currently applied to the active style draft.
builder_palette_is_selected :: #force_inline proc(
    builder: ^buildermodel.Runtime, index: int) -> bool {
    color := builder^.color
    if builder^.selection.kind != .None {
        color = builder^.style_draft_color
    }
    return color == builder_palette_color(index)
}

// Report whether the inspector draft belongs to the currently tagged selection.
builder_style_draft_matches_selection :: #force_inline proc(
    builder: ^buildermodel.Runtime) -> bool {
    if builder^.selection.kind == .Point {
        return builder^.style_draft_point == builder^.selection.point
    }
    if builder^.selection.kind == .Line {
        return builder^.style_draft_line == builder^.selection.line
    }
    if builder^.selection.kind == .Circle {
        return builder^.style_draft_circle == builder^.selection.circle
    }
    return false
}

// Resolve visibility from the selected generation-qualified object.
builder_selected_visibility :: proc(
    builder: ^buildermodel.Runtime) -> (bool, bool) {
    if builder^.selection.kind == .Point {
        record := builder_find_record(builder, builder^.selection.point)
        if record != nil {
            return record^.visible, true
        }
    } else if builder^.selection.kind == .Line {
        record := builder_find_line(builder, builder^.selection.line)
        if record != nil {
            return record^.visible, true
        }
    } else if builder^.selection.kind == .Circle {
        record := builder_find_circle(builder, builder^.selection.circle)
        if record != nil {
            return record^.visible, true
        }
    }
    return false, false
}

// Apply a tool toggle and relinquish a prior selection when arming a tool.
builder_activate_tool :: proc(
    builder: ^buildermodel.Runtime, requested: buildermodel.Tool_Mode) {
    if builder^.placement_status == .Circle_Infeasible {
        builder^.placement_status = .Ready
    }
    if builder^.tool == requested {
        builder^.tool = .None
        return
    }
    builder^.tool = requested
    builder^.selected_point = {}
    builder^.selected_line = {}
    builder^.selected_circle = {}
    builder_set_selection(builder, {})
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
}

// Return whether typed Builder controls may enter the ordinary interactive surface.
builder_typed_controls_admissible :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil || !is_builder_selected(state) ||
        builder_surface_overlay_active(state) {
        return false
    }
    runtime := &state^.ui_runtime
    visible := uipresentation.ui_presentation_is_visible(&runtime^.presentation)
    return visible
}

// Clear Builder selection through the same neutral-mode path as the surface control.
builder_apply_typed_select_mode :: proc(
    state: ^core.Euclid_General_State) -> bool {
    builder := &state^.builder
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        result: Builder_Surface_Preparation
        builder_apply_select_button_activation(state, &result)
        return true
    }
    builder_clear_selection(builder)
    return true
}

// Arm exactly one requested tool without toggling it off when already armed.
builder_apply_typed_arm_tool :: proc(
    state: ^core.Euclid_General_State,
    requested: buildermodel.Tool_Mode) -> bool {
    builder := &state^.builder
    if builder^.tool == requested {
        return true
    }
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        action := viewmodel.Ui_Builder_Pending_Action.Arm_Point_Tool
        if requested == .Line {
            action = .Arm_Line_Tool
        } else if requested == .Circle {
            action = .Arm_Circle_Tool
        }
        builder_defer_action(state, action, builder^.selection)
        return true
    }
    builder_activate_tool(builder, requested)
    return true
}

// Apply a palette through the same next-point or selection-draft behavior.
builder_apply_typed_palette :: proc(
    state: ^core.Euclid_General_State,
    index: int) -> bool {
    if index < 0 || index >= BUILDER_PALETTE_BUTTON_COUNT {
        return false
    }
    result: Builder_Command_Request
    builder_apply_palette_choice(&state^.builder, index, &result)
    return true
}

// Apply brush size to the next-point style or selected-style draft.
builder_apply_typed_brush_size :: proc(
    state: ^core.Euclid_General_State,
    size: int) -> bool {
    if size < 1 || size > 20 {
        return false
    }
    builder := &state^.builder
    if builder^.selection.kind == .None {
        builder^.brush_size = f32(size)
        return true
    }
    if !builder_style_draft_matches_selection(builder) {
        builder_prepare_selection_draft(builder)
    }
    builder^.style_draft_brush_size = f32(size)
    builder^.style_draft_brush_dirty = true
    return true
}

// Apply visibility through the existing style-before-visibility request path.
builder_apply_typed_visibility :: proc(
    state: ^core.Euclid_General_State,
    visible: bool) -> bool {
    builder := &state^.builder
    if builder^.selection.kind == .None {
        return false
    }
    action, _ := builder_visibility_request(builder^.selection, visible)
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        builder_defer_action(state, action, builder^.selection)
        return true
    }
    builder_defer_action(state, action, builder^.selection)
    return true
}

// Retain the exact user action until the dirty style draft is admitted.
builder_defer_action :: proc(
    state: ^core.Euclid_General_State,
    action: viewmodel.Ui_Builder_Pending_Action,
    selection: buildermodel.Selection) {
    pending := &state^.ui_runtime.builder
    pending^.pending_action = action
    pending^.pending_selection_kind = .None
    pending^.pending_point_generation = 0
    pending^.pending_point_id = 0
    pending^.pending_line_generation = 0
    pending^.pending_line_id = 0
    pending^.pending_circle_generation = 0
    pending^.pending_circle_id = 0
    if selection.kind == .Point {
        pending^.pending_selection_kind = .Point
        pending^.pending_point_generation = selection.point.generation
        pending^.pending_point_id = selection.point.id
    } else if selection.kind == .Line {
        pending^.pending_selection_kind = .Line
        pending^.pending_line_generation = selection.line.generation
        pending^.pending_line_id = selection.line.id
    } else if selection.kind == .Circle {
        pending^.pending_selection_kind = .Circle
        pending^.pending_circle_generation = selection.circle.generation
        pending^.pending_circle_id = selection.circle.id
    }
}

// Apply deferred navigation only after all style fields have entered the FIFO.
builder_prepare_pending_action :: proc(
    state: ^core.Euclid_General_State,
    command: ^Builder_Command_Request) {
    pending := &state^.ui_runtime.builder
    builder := &state^.builder
    if pending^.pending_action == .None {
        return
    }
    selection := builder_pending_action_selection(pending)
    if (selection.kind == .Point &&
            selection.point.generation != builder^.generation) ||
        (selection.kind == .Line &&
            selection.line.generation != builder^.generation) ||
        (selection.kind == .Circle &&
            selection.circle.generation != builder^.generation) {
        builder_clear_pending_action(pending)
        return
    }
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        if !builder_brush_slider_captured(state) {
            command^ = builder_pending_style_request(builder)
        }
        return
    }
    builder_apply_pending_navigation(builder, pending, command)
}

// Apply one admitted deferred selection, tool toggle, or visibility request.
builder_apply_pending_navigation :: proc(
    builder: ^buildermodel.Runtime,
    pending: ^viewmodel.Ui_Builder_Interaction_State,
    command: ^Builder_Command_Request) {
    switch pending^.pending_action {
    case .Select_Point:
        builder_apply_pending_selection(builder, pending, .Point)
    case .Select_Line:
        builder_apply_pending_selection(builder, pending, .Line)
    case .Select_Circle:
        builder_apply_pending_selection(builder, pending, .Circle)
    case .Arm_Point_Tool:
        builder_apply_pending_tool(builder, pending, .Point)
    case .Arm_Line_Tool:
        builder_apply_pending_tool(builder, pending, .Line)
    case .Arm_Circle_Tool:
        builder_apply_pending_tool(builder, pending, .Circle)
    case .Toggle_Tool:
        builder_apply_pending_tool(builder, pending, .Point)
    case .Clear_Selection:
        builder_apply_pending_clear(builder, pending)
    case .Hide_Point:
        builder_set_pending_visibility_command(
            pending, command, .Hide_Point)
    case .Show_Point:
        builder_set_pending_visibility_command(
            pending, command, .Show_Point)
    case .Hide_Line:
        builder_set_pending_visibility_command(
            pending, command, .Hide_Line)
    case .Show_Line:
        builder_set_pending_visibility_command(
            pending, command, .Show_Line)
    case .Hide_Circle:
        builder_set_pending_visibility_command(
            pending, command, .Hide_Circle)
    case .Show_Circle:
        builder_set_pending_visibility_command(
            pending, command, .Show_Circle)
    case .None:
    }
}

// Apply a deferred typed selection and clear its completed navigation intent.
builder_apply_pending_selection :: proc(
    builder: ^buildermodel.Runtime,
    pending: ^viewmodel.Ui_Builder_Interaction_State,
    kind: viewmodel.Ui_Builder_Pending_Selection_Kind) {
    selection := builder_pending_action_selection(pending)
    if kind == .Line {
        if builder_find_line(builder, selection.line) != nil {
            builder_select_line(builder, selection.line)
        }
    } else if kind == .Circle {
        if builder_find_circle(builder, selection.circle) != nil {
            builder_select_circle(builder, selection.circle)
        }
    } else if builder_find_record(builder, selection.point) != nil {
        builder_select_point(builder, selection.point)
    }
    builder_clear_pending_action(pending)
}

// Apply a deferred tool choice and clear its completed navigation intent.
builder_apply_pending_tool :: proc(
    builder: ^buildermodel.Runtime,
    pending: ^viewmodel.Ui_Builder_Interaction_State,
    tool: buildermodel.Tool_Mode) {
    builder_activate_tool(builder, tool)
    builder_clear_pending_action(pending)
}

// Clear the selection after a deferred clear action.
builder_apply_pending_clear :: proc(
    builder: ^buildermodel.Runtime,
    pending: ^viewmodel.Ui_Builder_Interaction_State) {
    builder_clear_selection(builder)
    builder_clear_pending_action(pending)
}

// Build a pending visibility command with its tagged target identity.
builder_set_pending_visibility_command :: proc(
    pending: ^viewmodel.Ui_Builder_Interaction_State,
    command: ^Builder_Command_Request,
    kind: Builder_Command_Kind) {
    selection := builder_pending_action_selection(pending)
    if selection.kind == .Line {
        command^ = {
            kind = kind,
            line = selection.line,
        }
    } else if selection.kind == .Circle {
        command^ = {
            kind = kind,
            circle = selection.circle,
        }
    } else {
        command^ = {
            kind = kind,
            point = selection.point,
        }
    }
}

// Clear one completed deferred command without disturbing scroll state.
builder_clear_pending_action :: proc(pending: ^viewmodel.Ui_Builder_Interaction_State) {
    pending^.pending_action = .None
    pending^.pending_selection_kind = .None
    pending^.pending_point_generation = 0
    pending^.pending_point_id = 0
    pending^.pending_line_generation = 0
    pending^.pending_line_id = 0
    pending^.pending_circle_generation = 0
    pending^.pending_circle_id = 0
}

// Rebuild the tagged identity retained by one deferred action.
builder_pending_action_selection :: #force_inline proc(
    pending: ^viewmodel.Ui_Builder_Interaction_State) -> buildermodel.Selection {
    if pending^.pending_selection_kind == .Line {
        line: buildermodel.Line_Identity = {
            generation = pending^.pending_line_generation,
            id = pending^.pending_line_id,
        }
        return {
            kind = .Line,
            line = line,
        }
    }
    if pending^.pending_selection_kind == .Circle {
        circle: buildermodel.Circle_Identity = {
            generation = pending^.pending_circle_generation,
            id = pending^.pending_circle_id,
        }
        return {
            kind = .Circle,
            circle = circle,
        }
    }
    if pending^.pending_selection_kind != .Point {
        return {}
    }
    point: buildermodel.Point_Identity = {
        generation = pending^.pending_point_generation,
        id = pending^.pending_point_id,
    }
    return {
        kind = .Point,
        point = point,
    }
}

// Apply a palette action to either the next-point style or selected-point draft.
builder_apply_palette_choice :: proc(
    builder: ^buildermodel.Runtime, index: int,
    command: ^Builder_Command_Request) {
    if builder^.selection.kind == .None {
        builder^.color = builder_palette_color(index)
        builder^.palette_index = index
        return
    }
    if !builder_style_draft_matches_selection(builder) {
        builder_prepare_selection_draft(builder)
    }
    builder^.style_draft_color = builder_palette_color(index)
    builder^.style_draft_color_dirty = true
    builder^.palette_index = index
    command^ = builder_pending_style_request(builder)
}

// Prepare a bounded brush slider and coalesce selected-point edits until release.
builder_prepare_brush_slider :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    selected := builder^.selection.kind != .None
    brush_value := int(builder^.brush_size)
    if selected {
        brush_value = int(builder^.style_draft_brush_size)
    }
    owner := &runtime^.input.press_owner
    owned_before := owner^.active && owner^.kind == .Slider &&
        owner^.id == BUILDER_BRUSH_SLIDER_ID
    params := builder_brush_slider_params(state, {
        frame = builder_brush_slider_input_frame(
            frame, result^.layout.clip, owned_before),
        layout = result^.layout,
        interactive = interactive,
        brush_value = brush_value,
        press_owner = owner,
    })
    result^.brush = uiwidgets.prepare_integer_slider(params, interactive)
    builder_apply_brush_slider_change(state, frame, owned_before, result)
}

// Keep captured slider motion local and filter pointer samples outside its clip.
builder_brush_slider_input_frame :: proc(
    frame: input.Input_Frame, clip: geometry.Rectangle,
    owned_before: bool) -> input.Input_Frame {
    if owned_before || geometry.rectangle_contains(
        clip, uiwidgets.input_frame_mouse_position(frame)) {
        return frame
    }
    filtered := frame
    filtered.mouse_position = {
        x = -1,
        y = -1,
    }
    filtered.mouse_pressed = {}
    filtered.mouse_released = {}
    filtered.mouse_down = {}
    filtered.mouse_wheel_delta = 0
    return filtered
}

// Build the slider contract from the prepared Builder surface and owner state.
builder_brush_slider_params :: proc(
    state: ^core.Euclid_General_State,
    request: Builder_Brush_Slider_Input) -> uiwidgets.Integer_Slider_Params {
    runtime := &state^.ui_runtime
    domain := viewmodel.Ui_Node_Domain.None
    if request.interactive {
        domain = .Builder
    }
    return {
        panel = request.layout.clip,
        row_y = request.layout.brush_row_y,
        mouse_input = request.frame,
        press_owner = request.press_owner,
        semantic_focus = runtime^.semantic_focus,
        press_id = BUILDER_BRUSH_SLIDER_ID,
        label = viewmessages.shell_message(state, .Builder_Brush_Label),
        value = request.brush_value,
        min_value = 1,
        max_value = 20,
        step = 1,
        value_suffix = "",
        text_size_percent = runtime^.preferences.values.interface.text_size_percent,
        control_size_percent = runtime^.preferences.values.interface.control_size_percent,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantic_domain = domain,
        semantic_order = 9,
    }
}

// Preserve next-point values and selected-point drafts after slider input.
builder_apply_brush_slider_change :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    owned_before: bool, result: ^Builder_Surface_Preparation) {
    if !result^.brush.changed {
        return
    }
    builder := &state^.builder
    selected := builder^.selection.kind != .None
    if !selected {
        builder^.brush_size = f32(result^.brush.value)
        return
    }
    builder^.style_draft_brush_size = f32(result^.brush.value)
    builder^.style_draft_brush_dirty = true
    semantic_change := .Semantic in result^.brush.sources
    released := owned_before && uiwidgets.input_frame_left_released(frame)
    if semantic_change || released {
        result^.command = builder_pending_style_request(builder)
    }
}

// Keep a pointer brush gesture in the inspector draft until its release frame.
builder_brush_slider_captured :: #force_inline proc(
    state: ^core.Euclid_General_State) -> bool {
    owner := state^.ui_runtime.input.press_owner
    return owner.active && owner.id == BUILDER_BRUSH_SLIDER_ID
}

// Prepare Hide and Show without allowing a dirty style edit to be overtaken.
builder_prepare_visibility_buttons :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    interactive: bool, result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    if builder^.selection.kind == .None {
        return
    }
    visible, found := builder_selected_visibility(builder)
    if !found {
        return
    }
    result^.hide_button = builder_prepare_visibility_button(
        state, frame, {
            layout = result^.layout,
            interactive = interactive,
            selected_visible = visible,
        })
    result^.show_button = builder_prepare_visibility_button(
        state, frame, {
            layout = result^.layout,
            interactive = interactive,
            selected_visible = visible,
            show = true,
        })
    if result^.hide_button.action.activated {
        builder_prepare_visibility_request(
            state, builder, false, &result^.command)
    }
    if result^.show_button.action.activated {
        builder_prepare_visibility_request(
            state, builder, true, &result^.command)
    }
}

// Prepare one enabled Hide or Show control from the current point visibility.
builder_prepare_visibility_button :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    request: Builder_Visibility_Button_Input) -> uiwidgets.Text_Button_Result {
    runtime := &state^.ui_runtime
    id := BUILDER_HIDE_BUTTON_ID
    bounds := request.layout.hide
    message := contentdata.Content_Message_Id.Builder_Hide
    order := u32(10)
    enabled := request.selected_visible
    if request.show {
        id = BUILDER_SHOW_BUTTON_ID
        bounds = request.layout.show
        message = .Builder_Show
        order = 11
        enabled = !request.selected_visible
    }
    label := viewmessages.shell_message(state, message)
    return uiwidgets.prepare_text_button({
        id = id,
        rect = bounds,
        label = label,
        enabled = enabled,
        mouse = frame,
        interaction_space_rect = request.layout.clip,
        interaction_enabled = request.interactive,
        font = viewfont.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = viewfont.cache_terminal_resolver(&state^.font_cache),
        semantics = builder_button_semantics(runtime, {
            id = id,
            label = label,
            order = order,
            clip = request.layout.clip,
            interactive = request.interactive && enabled,
        }),
    }, &runtime^.input.press_owner, request.interactive)
}

// Preserve style-before-visibility FIFO ordering for selected-shape actions.
builder_prepare_visibility_request :: proc(
    state: ^core.Euclid_General_State, builder: ^buildermodel.Runtime, visible: bool,
    command: ^Builder_Command_Request) {
    action, visibility_request := builder_visibility_request(
        builder^.selection, visible)
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        builder_defer_action(state, action, builder^.selection)
        if !builder_brush_slider_captured(state) {
            command^ = builder_pending_style_request(builder)
        }
        return
    }
    command^ = visibility_request
}

// Resolve one selected shape's typed hide/show request and deferred intent.
builder_visibility_request :: proc(
    selection: buildermodel.Selection,
    visible: bool) -> (viewmodel.Ui_Builder_Pending_Action, Builder_Command_Request) {
    action := viewmodel.Ui_Builder_Pending_Action.Hide_Point
    request: Builder_Command_Request = {
        kind = .Hide_Point,
        point = selection.point,
    }
    switch selection.kind {
    case .Point:
        if visible {
            action, request.kind = .Show_Point, .Show_Point
        }
    case .Line:
        action, request.kind = .Hide_Line, .Hide_Line
        request.line = selection.line
        if visible {
            action, request.kind = .Show_Line, .Show_Line
        }
    case .Circle:
        action, request.kind = .Hide_Circle, .Hide_Circle
        request.circle = selection.circle
        if visible {
            action, request.kind = .Show_Circle, .Show_Circle
        }
    case .None:
        return action, request
    }
    return action, request
}

// Build the next retryable style request from only fields edited but not admitted.
builder_pending_style_request :: proc(
    builder: ^buildermodel.Runtime) -> Builder_Command_Request {
    if builder^.selection.kind == .None ||
        (!builder^.style_draft_color_dirty && !builder^.style_draft_brush_dirty) {
        return {}
    }
    request: Builder_Command_Request = {
        kind = .Edit_Style,
        style = {
            color_set = builder^.style_draft_color_dirty,
            color = builder^.style_draft_color,
            brush_set = builder^.style_draft_brush_dirty,
            brush_size = builder^.style_draft_brush_size,
        },
    }
    if builder^.selection.kind == .Line {
        request.kind = .Edit_Line_Style
        request.line = builder^.selection.line
        return request
    }
    if builder^.selection.kind == .Circle {
        request.kind = .Edit_Circle_Style
        request.circle = builder^.selection.circle
        return request
    }
    request.point = builder^.selection.point
    return request
}

// builder_try_begin_world_middle_pan admits the Builder escape-hatch pan gesture.
builder_try_begin_world_middle_pan :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    mouse: geometry.Vector2, over_board: bool) -> bool {
    if .Middle not_in frame.mouse_pressed || !over_board ||
        state^.ui_runtime.input.press_owner.active {
        return false
    }
    shake_enabled := state^.gif_capture_status.gif_capture_phase != .Recording &&
        !viewpresentation.presentation_reduced_motion_enabled(state)
    return viewzoom.world_zoom_start_pan(state, mouse, true, shake_enabled)
}

// Resolve a frame's selection, placement gesture, or one-shot placement.
builder_prepare_board_gesture :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    result: ^Builder_Surface_Preparation) {
    mouse := uiwidgets.input_frame_mouse_position(frame)
    over_board := geometry.rectangle_contains(
        state^.ui_runtime.layout.ui_regions.world_rect, mouse)
    shake_enabled := state^.gif_capture_status.gif_capture_phase != .Recording &&
        !viewpresentation.presentation_reduced_motion_enabled(state)
    if builder_escape_pressed(frame) || !frame.window_focused {
        builder_cancel_gesture(state)
        return
    }
    if builder_try_begin_world_middle_pan(state, frame, mouse, over_board) {
        return
    }
    gesture: Builder_Pointer_Gesture_Input = {
        frame = frame,
        mouse = mouse,
        over_board = over_board,
        shake_enabled = shake_enabled,
    }
    if builder_continue_drag(state, gesture, result) {
        return
    }
    if builder_continue_circle_drag(state, gesture, result) {
        return
    }
    if builder_continue_line_endpoint_drag(state, gesture, result) {
        return
    }
    if builder_continue_line_drag(state, gesture, result) {
        return
    }
    if builder_continue_pointer_gesture(state, gesture, result) {
        return
    }
    if uiwidgets.input_frame_left_pressed(frame) && over_board {
        builder_begin_pointer_gesture(state, mouse, shake_enabled, result)
        return
    }
    builder_update_placement_preview(state, mouse, over_board, shake_enabled)
}

// Continue a captured placement and publish only a valid in-board release.
builder_continue_pointer_gesture :: proc(
    state: ^core.Euclid_General_State, gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) -> bool {
    runtime := &state^.ui_runtime
    builder := &state^.builder
    owns_gesture := runtime^.input.press_owner.active &&
        runtime^.input.press_owner.kind == .Builder_Placement &&
        runtime^.input.press_owner.id == BUILDER_PLACEMENT_PRESS_ID
    if !owns_gesture || !builder^.gesture_active {
        return false
    }
    if uiwidgets.input_frame_left_down(gesture.frame) && gesture.over_board {
        position, valid := projection.cartesian_to_iso_board(
            gesture.mouse, state^.iso_scale, gesture.shake_enabled)
        if valid && builder_board_position_valid(position) {
            second, resolved := builder_resolve_placement_endpoint(
                builder, position)
            if resolved {
                builder^.placement_position = second
            }
        }
    }
    if uiwidgets.input_frame_left_released(gesture.frame) {
        builder_finish_pointer_gesture(state, gesture, result)
    }
    return true
}

// Admit a valid release point or end the placement without submitting it.
builder_finish_pointer_gesture :: proc(
    state: ^core.Euclid_General_State, gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    position, valid := projection.cartesian_to_iso_board(
        gesture.mouse, state^.iso_scale, gesture.shake_enabled)
    second, resolved := builder_resolve_placement_endpoint(builder, position)
    if gesture.over_board && valid && resolved &&
        !builder^.style_draft_color_dirty &&
        !builder^.style_draft_brush_dirty {
        result^.placement = {
            active = true,
            kind = builder_placement_kind(builder^.gesture_tool),
            anchor_position = builder^.placement_anchor_position,
            position = second,
            color = builder^.gesture_style.color,
            brush_size = builder^.gesture_style.brush_size,
        }
        builder^.placement_position = second
        builder^.placement_phase = .Waiting
    } else {
        builder^.placement_phase = .Idle
        if builder^.gesture_tool == .Circle && gesture.over_board && valid &&
            !resolved {
            builder^.placement_status = .Circle_Infeasible
        }
    }
    builder_cancel_gesture(state)
}

// Resolve a line endpoint from the fixed anchor or preserve a point target.
builder_resolve_placement_endpoint :: proc(
    builder: ^buildermodel.Runtime,
    pointer: geometry.Vector3) -> (geometry.Vector3, bool) {
    if builder^.gesture_tool == .Circle {
        _, valid := buildermodel.circle_resolve_creation(
            builder^.placement_anchor_position, pointer)
        return pointer, valid
    }
    if builder^.gesture_tool != .Line {
        return pointer, builder_board_position_valid(pointer)
    }
    line, valid := buildermodel.line_resolve_creation(
        builder^.placement_anchor_position, pointer)
    return line.second, valid
}

// Map a captured model tool to its typed placement request.
builder_placement_kind :: #force_inline proc(
    tool: buildermodel.Tool_Mode) -> Builder_Placement_Kind {
    if tool == .Line {
        return .Line
    }
    if tool == .Circle {
        return .Circle
    }
    return .Point
}

// Capture an eligible board press or select the nearest completed shape.
builder_begin_pointer_gesture :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool, result: ^Builder_Surface_Preparation) {
    if state^.ui_runtime.input.press_owner.active {
        return
    }
    if state^.builder.tool != .None {
        builder_begin_ordinary_pointer_gesture(state, mouse, shake_enabled, result)
        return
    }
    if builder_try_begin_circle_drag(state, mouse, shake_enabled) {
        return
    }
    if builder_try_begin_line_endpoint_drag(state, mouse, shake_enabled) {
        return
    }
    if builder_try_begin_line_drag(state, mouse, shake_enabled) {
        return
    }
    builder_begin_ordinary_pointer_gesture(state, mouse, shake_enabled, result)
}

// Capture the selected circle's center before its circumference or other shapes.
builder_try_begin_circle_drag :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool) -> bool {
    builder := &state^.builder
    if builder^.selection.kind != .Circle || builder^.style_draft_color_dirty ||
        builder^.style_draft_brush_dirty {
        return false
    }
    circle := builder_find_circle(builder, builder^.selection.circle)
    if circle == nil || circle^.identity.generation != builder^.generation ||
        circle^.state != .Ready || !circle^.visible {
        return false
    }
    current := builder_effective_circle_geometry(builder, circle)
    scale := state^.iso_scale
    _ = projection.screenshake_apply_origin(&scale, shake_enabled)
    center := projection.iso_to_cartesian(current.center, scale)
    kind := buildermodel.Circle_Drag_Kind.Center
    if builder_screen_distance_squared(mouse, center) >
        BUILDER_CIRCLE_CENTER_HIT_RADIUS * BUILDER_CIRCLE_CENTER_HIT_RADIUS {
        outline := builder_projected_circle_points(current, scale)
        radius := max(f32(8), projection.effective_ink_size(
            circle^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent) + 6)
        if builder_screen_circle_distance_squared(mouse, outline[:]) > radius * radius {
            return false
        }
        kind = .Radius
    }
    return builder_begin_circle_drag(state, current, kind, mouse, shake_enabled)
}

// Capture the selected circle's board pointer and radial direction without changing geometry.
builder_begin_circle_drag :: proc(
    state: ^core.Euclid_General_State, current: buildermodel.Circle_Geometry,
    kind: buildermodel.Circle_Drag_Kind,
    mouse: geometry.Vector2, shake_enabled: bool) -> bool {
    pointer, valid := projection.cartesian_to_iso_board(
        mouse, state^.iso_scale, shake_enabled)
    if !valid {
        return false
    }
    direction := pointer - current.center
    length := buildermodel.circle_distance_xy(pointer, current.center)
    if kind == .Radius && length <= 0 {
        return false
    }
    if kind == .Radius {
        direction /= length
    }
    builder := &state^.builder
    builder^.circle_drag_active = true
    builder^.circle_drag_moved = false
    builder^.circle_drag_kind = kind
    builder^.circle_drag_circle = builder^.selection.circle
    builder^.circle_drag_revision = builder^.selection_revision
    builder^.circle_drag_press = mouse
    builder^.circle_drag_pointer = pointer
    builder^.circle_drag_direction = direction
    builder^.circle_drag_original = current
    builder^.circle_drag_preview = current
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_CIRCLE_DRAG_PRESS_ID,
    }
    return true
}

// Continue one captured Circle edit and emit only a valid release request.
builder_continue_circle_drag :: proc(
    state: ^core.Euclid_General_State, gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) -> bool {
    builder := &state^.builder
    if !builder^.circle_drag_active {
        return false
    }
    if !builder_circle_drag_is_valid(state) {
        builder_cancel_gesture(state)
        return true
    }
    delta := gesture.mouse - builder^.circle_drag_press
    if delta.x * delta.x + delta.y * delta.y >=
        BUILDER_DRAG_THRESHOLD * BUILDER_DRAG_THRESHOLD {
        builder^.circle_drag_moved = true
    }
    pointer, valid := projection.cartesian_to_iso_board(
        gesture.mouse, state^.iso_scale, gesture.shake_enabled)
    valid = valid && gesture.over_board && builder_board_position_valid(pointer)
    if builder^.circle_drag_moved && valid {
        preview, resolved := builder_resolve_circle_drag(builder, pointer)
        valid = resolved
        if resolved {
            builder^.circle_drag_preview = preview
        }
    }
    if uiwidgets.input_frame_left_released(gesture.frame) {
        builder_finish_circle_drag(state, result, valid)
    } else if !uiwidgets.input_frame_left_down(gesture.frame) {
        builder_cancel_gesture(state)
    }
    return true
}

// Validate the exact capture, selection revision, and visible circle lifetime.
builder_circle_drag_is_valid :: proc(state: ^core.Euclid_General_State) -> bool {
    builder := &state^.builder
    owner := state^.ui_runtime.input.press_owner
    circle := builder_find_circle(builder, builder^.circle_drag_circle)
    return owner.active && owner.kind == .Builder_Placement &&
        owner.id == BUILDER_CIRCLE_DRAG_PRESS_ID && !builder^.failed &&
        circle != nil && circle^.identity.generation == builder^.generation &&
        circle^.state == .Ready && circle^.visible &&
        builder^.selection.kind == .Circle &&
        builder^.selection.circle == builder^.circle_drag_circle &&
        builder^.selection_revision == builder^.circle_drag_revision &&
        !builder^.style_draft_color_dirty && !builder^.style_draft_brush_dirty
}

// Apply pointer displacement while retaining the original grab offset.
builder_resolve_circle_drag :: proc(
    builder: ^buildermodel.Runtime,
    pointer: geometry.Vector3) -> (buildermodel.Circle_Geometry, bool) {
    delta := pointer - builder^.circle_drag_pointer
    if builder^.circle_drag_kind == .Center {
        return buildermodel.circle_resolve_translation(
            builder^.circle_drag_original, builder^.circle_drag_original.center + delta)
    }
    direction := builder^.circle_drag_direction
    radius := builder^.circle_drag_original.radius +
        delta.x * direction.x + delta.y * direction.y
    return buildermodel.circle_resolve_radius(builder^.circle_drag_original, radius)
}

// Publish one complete preview as a typed center or radius request on release.
builder_finish_circle_drag :: proc(
    state: ^core.Euclid_General_State,
    result: ^Builder_Surface_Preparation, valid: bool) {
    builder := &state^.builder
    if builder^.circle_drag_moved && valid && result^.command.kind == .None {
        kind := Builder_Command_Kind.Move_Circle
        if builder^.circle_drag_kind == .Radius {
            kind = .Resize_Circle
        }
        result^.command = {
            kind = kind,
            circle = builder^.circle_drag_circle,
            position = builder^.circle_drag_preview.center,
            radius = builder^.circle_drag_preview.radius,
        }
    }
    builder_cancel_gesture(state)
}

// Capture the selected line body before testing overlapping shapes.
builder_try_begin_line_drag :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool) -> bool {
    builder := &state^.builder
    if builder^.selection.kind != .Line || builder^.style_draft_color_dirty ||
        builder^.style_draft_brush_dirty {
        return false
    }
    line := builder_find_line(builder, builder^.selection.line)
    if line == nil || line^.state != .Ready || !line^.visible ||
        line^.identity.generation != builder^.generation {
        return false
    }
    if !builder_selected_line_body_hit(state, line, mouse, shake_enabled) {
        return false
    }
    pointer, valid := projection.cartesian_to_iso_board(
        mouse, state^.iso_scale, shake_enabled)
    if !valid {
        return false
    }
    original := builder_effective_line_geometry(builder, line)
    builder^.line_drag_active = true
    builder^.line_drag_moved = false
    builder^.line_drag_line = line^.identity
    builder^.line_drag_press = mouse
    builder^.line_drag_pointer = pointer
    builder^.line_drag_original = original
    builder^.line_drag_preview = original
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_LINE_DRAG_PRESS_ID,
    }
    return true
}

// Hit-test the selected line using the same stable tolerance as ordinary selection.
builder_selected_line_body_hit :: proc(
    state: ^core.Euclid_General_State, line: ^buildermodel.Line_Record,
    mouse: geometry.Vector2, shake_enabled: bool) -> bool {
    scale := state^.iso_scale
    _ = projection.screenshake_apply_origin(&scale, shake_enabled)
    original := builder_effective_line_geometry(&state^.builder, line)
    distance := builder_screen_segment_distance_squared(mouse,
        projection.iso_to_cartesian(original.first, scale),
        projection.iso_to_cartesian(original.second, scale))
    radius := max(f32(8), projection.effective_ink_size(
        line^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent) + 6)
    return distance <= radius * radius
}

// Update a rigid preview and submit its pointer delta on release.
builder_continue_line_drag :: proc(
    state: ^core.Euclid_General_State, gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) -> bool {
    builder := &state^.builder
    if !builder^.line_drag_active {
        return false
    }
    if !builder_line_drag_is_valid(state) {
        builder_cancel_gesture(state)
        return true
    }
    delta := gesture.mouse - builder^.line_drag_press
    if delta.x * delta.x + delta.y * delta.y >=
        BUILDER_DRAG_THRESHOLD * BUILDER_DRAG_THRESHOLD {
        builder^.line_drag_moved = true
    }
    pointer, valid := projection.cartesian_to_iso_board(
        gesture.mouse, state^.iso_scale, gesture.shake_enabled)
    resolved, resolved_ok := buildermodel.line_resolve_translation(
        builder^.line_drag_original, pointer - builder^.line_drag_pointer)
    valid = valid && resolved_ok
    if builder^.line_drag_moved && valid {
        builder^.line_drag_preview = resolved
    }
    if uiwidgets.input_frame_left_released(gesture.frame) {
        if builder^.line_drag_moved && valid && result^.command.kind == .None {
            result^.command = {
                kind = .Move_Line,
                line = builder^.line_drag_line,
                position = pointer - builder^.line_drag_pointer,
            }
        }
        builder_cancel_gesture(state)
    } else if !uiwidgets.input_frame_left_down(gesture.frame) {
        builder_cancel_gesture(state)
    }
    return true
}

// Require the original captured owner and visible selected line to remain valid.
builder_line_drag_is_valid :: proc(state: ^core.Euclid_General_State) -> bool {
    builder := &state^.builder
    owner := state^.ui_runtime.input.press_owner
    line := builder_find_line(builder, builder^.line_drag_line)
    return owner.active && owner.kind == .Builder_Placement &&
        owner.id == BUILDER_LINE_DRAG_PRESS_ID && !builder^.failed &&
        line != nil && line^.state == .Ready && line^.visible &&
        builder^.selection.kind == .Line &&
        builder^.selection.line == builder^.line_drag_line
}

// Select a hit shape in Select mode or begin placement with the active tool.
builder_begin_ordinary_pointer_gesture :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool, result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    if builder^.tool == .None {
        hit := builder_hit_test(state, mouse)
        if hit.kind != .None {
            builder_handle_selection_press(state, hit, mouse, shake_enabled, result)
        } else {
            _ = viewzoom.world_zoom_start_pan(
                state, mouse, false, shake_enabled)
        }
        return
    }
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        return
    }
    position, valid := projection.cartesian_to_iso_board(
        mouse, state^.iso_scale, shake_enabled)
    if !valid || !builder_board_position_valid(position) {
        return
    }
    builder_begin_placement_gesture(state, position)
}

// Capture the selected tool's style and owner for a new placement gesture.
builder_begin_placement_gesture :: proc(
    state: ^core.Euclid_General_State, position: geometry.Vector3) {
    builder := &state^.builder
    builder^.gesture_active = true
    builder^.gesture_tool = builder^.tool
    builder^.gesture_style = {
        color_set = true,
        color = builder^.color,
        brush_set = true,
        brush_size = builder^.brush_size,
    }
    if !builder_set_placement_anchor(builder, position) {
        builder^.gesture_active = false
        builder^.gesture_tool = .None
        if builder^.tool == .Circle {
            builder^.placement_status = .Circle_Infeasible
        }
        return
    }
    builder^.placement_status = .Ready
    builder^.placement_phase = .Held
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_PLACEMENT_PRESS_ID,
    }
}

// Begin resizing when an eligible selected-line handle is hit.
builder_try_begin_line_endpoint_drag :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool) -> bool {
    endpoint, hit := builder_selected_line_endpoint_hit(
        state, mouse, shake_enabled)
    if !hit || state^.builder.style_draft_color_dirty ||
        state^.builder.style_draft_brush_dirty {
        return false
    }
    builder_begin_line_endpoint_drag(state, endpoint, mouse, shake_enabled)
    return true
}

// Find a targetable selected-line endpoint before ordinary shape hit testing.
builder_selected_line_endpoint_hit :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    shake_enabled: bool) -> (buildermodel.Line_Endpoint_Kind, bool) {
    builder := &state^.builder
    if builder^.selection.kind != .Line {
        return .First, false
    }
    line := builder_find_line(builder, builder^.selection.line)
    if line == nil || line^.state != .Ready || !line^.visible {
        return .First, false
    }
    scale := state^.iso_scale
    _ = projection.screenshake_apply_origin(&scale, shake_enabled)
    effective := builder_effective_line_geometry(builder, line)
    first := projection.iso_to_cartesian(effective.first, scale)
    second := projection.iso_to_cartesian(effective.second, scale)
    first_distance := builder_screen_distance_squared(mouse, first)
    second_distance := builder_screen_distance_squared(mouse, second)
    radius_squared := BUILDER_LINE_ENDPOINT_HIT_RADIUS *
        BUILDER_LINE_ENDPOINT_HIT_RADIUS
    first_hit := first_distance <= radius_squared
    second_hit := second_distance <= radius_squared
    if !first_hit && !second_hit {
        return .First, false
    }
    if first_hit && (!second_hit || first_distance <= second_distance) {
        return .First, true
    }
    return .Second, true
}

// Capture the line's fixed endpoint and the pointer's board-space grab offset.
builder_begin_line_endpoint_drag :: proc(
    state: ^core.Euclid_General_State,
    endpoint: buildermodel.Line_Endpoint_Kind,
    mouse: geometry.Vector2, shake_enabled: bool) {
    builder := &state^.builder
    line := builder_find_line(builder, builder^.selection.line)
    pointer, valid := projection.cartesian_to_iso_board(
        mouse, state^.iso_scale, shake_enabled)
    if line == nil || !valid || line^.state != .Ready || !line^.visible {
        return
    }
    original := builder_effective_line_geometry(builder, line)
    endpoint_position := builder_line_endpoint_position(original, endpoint)
    builder^.line_endpoint_drag_active = true
    builder^.line_endpoint_drag_moved = false
    builder^.line_endpoint_drag_line = line^.identity
    builder^.line_endpoint_drag_endpoint = endpoint
    builder^.line_endpoint_drag_press = mouse
    builder^.line_endpoint_drag_offset = endpoint_position - pointer
    builder^.line_endpoint_drag_original = original
    builder^.line_endpoint_drag_preview = original
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_LINE_ENDPOINT_PRESS_ID,
    }
}

// Continue a captured resize and retain only valid board-space previews.
builder_continue_line_endpoint_drag :: proc(
    state: ^core.Euclid_General_State,
    gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) -> bool {
    builder := &state^.builder
    if !builder^.line_endpoint_drag_active {
        return false
    }
    if !builder_line_endpoint_drag_is_valid(state) {
        builder_cancel_gesture(state)
        return true
    }
    delta := gesture.mouse - builder^.line_endpoint_drag_press
    if delta.x * delta.x + delta.y * delta.y >=
        BUILDER_DRAG_THRESHOLD * BUILDER_DRAG_THRESHOLD {
        builder^.line_endpoint_drag_moved = true
    }
    requested, valid := builder_line_drag_position(state, gesture)
    builder_update_line_endpoint_drag_preview(builder, requested, valid)
    if uiwidgets.input_frame_left_released(gesture.frame) {
        builder_finish_line_endpoint_drag(
            state, result, requested, gesture.over_board && valid)
    } else if !uiwidgets.input_frame_left_down(gesture.frame) {
        builder_cancel_gesture(state)
    }
    return true
}

// Require the original captured owner and visible selected line to remain valid.
builder_line_endpoint_drag_is_valid :: proc(
    state: ^core.Euclid_General_State) -> bool {
    builder := &state^.builder
    owner := state^.ui_runtime.input.press_owner
    record := builder_find_line(builder, builder^.line_endpoint_drag_line)
    return owner.active && owner.kind == .Builder_Placement &&
        owner.id == BUILDER_LINE_ENDPOINT_PRESS_ID && !builder^.failed &&
        record != nil && record^.state == .Ready && record^.visible &&
        builder^.selection.line == builder^.line_endpoint_drag_line
}

// Keep the last valid minimum-length preview while the pointer remains captured.
builder_update_line_endpoint_drag_preview :: proc(
    builder: ^buildermodel.Runtime, requested: geometry.Vector3, valid: bool) {
    if !builder^.line_endpoint_drag_moved || !valid {
        return
    }
    preview, resolved := buildermodel.line_resolve_endpoint_move(
        builder^.line_endpoint_drag_original,
        builder^.line_endpoint_drag_endpoint, requested)
    if resolved {
        builder^.line_endpoint_drag_preview = preview
    }
}

// Convert a captured screen pointer to its offset-preserving board target.
builder_line_drag_position :: proc(
    state: ^core.Euclid_General_State,
    gesture: Builder_Pointer_Gesture_Input) -> (geometry.Vector3, bool) {
    position, valid := projection.cartesian_to_iso_board(
        gesture.mouse, state^.iso_scale, gesture.shake_enabled)
    position += state^.builder.line_endpoint_drag_offset
    return position, gesture.over_board && valid &&
        builder_board_position_valid(position)
}

// Admit one validated endpoint move only on release; otherwise discard the drag.
builder_finish_line_endpoint_drag :: proc(
    state: ^core.Euclid_General_State,
    result: ^Builder_Surface_Preparation,
    requested: geometry.Vector3, valid: bool) {
    builder := &state^.builder
    if builder^.line_endpoint_drag_moved && valid &&
        result^.command.kind == .None {
        result^.command = {
            kind = .Move_Line_Endpoint,
            line = builder^.line_endpoint_drag_line,
            endpoint = builder^.line_endpoint_drag_endpoint,
            position = requested,
        }
    }
    builder_cancel_gesture(state)
}

// Set the captured anchor and its initial point or minimum-length line endpoint.
builder_set_placement_anchor :: proc(
    builder: ^buildermodel.Runtime, position: geometry.Vector3) -> bool {
    builder^.placement_anchor_position = position
    builder^.placement_position = position
    if builder^.gesture_tool == .Circle {
        _, valid := buildermodel.circle_resolve_creation(position, position)
        return valid
    }
    if builder^.gesture_tool != .Line {
        return true
    }
    line, resolved := buildermodel.line_resolve_creation(position, position)
    if !resolved {
        return false
    }
    builder^.placement_position = line.second
    return true
}

// Select a newly hit shape or preserve its style draft before switching.
builder_handle_selection_press :: proc(
    state: ^core.Euclid_General_State, hit: buildermodel.Selection,
    mouse: geometry.Vector2, shake_enabled: bool,
    result: ^Builder_Surface_Preparation) {
    builder := &state^.builder
    if builder^.style_draft_color_dirty || builder^.style_draft_brush_dirty {
        action := viewmodel.Ui_Builder_Pending_Action.Select_Point
        if hit.kind == .Line {
            action = .Select_Line
        } else if hit.kind == .Circle {
            action = .Select_Circle
        }
        builder_defer_action(state, action, hit)
        if result^.command.kind == .None {
            result^.command = builder_pending_style_request(builder)
        }
    } else if hit.kind == .Point &&
        hit.point == builder^.selected_point &&
        result^.command.kind == .None {
        builder_begin_drag(state, hit.point, mouse, shake_enabled)
    } else if hit.kind == .Line &&
        hit.line != builder^.selected_line {
        builder_select_line(builder, hit.line)
    } else if hit.kind == .Point &&
        hit.point != builder^.selected_point {
        builder_select_point(builder, hit.point)
    } else if hit.kind == .Circle &&
        hit.circle != builder^.selected_circle {
        builder_select_circle(builder, hit.circle)
    }
}

// Capture a second press on the selected point without moving it yet.
builder_begin_drag :: proc(
    state: ^core.Euclid_General_State, point: buildermodel.Point_Identity,
    mouse: geometry.Vector2, shake_enabled: bool) {
    record := builder_find_record(&state^.builder, point)
    position, valid := projection.cartesian_to_iso_board(
        mouse, state^.iso_scale, shake_enabled)
    if record == nil || !valid {
        return
    }
    original := record^.position
    if record^.preview_active {
        original = record^.preview_position
    }
    builder := &state^.builder
    builder^.drag_active = true
    builder^.drag_moved = false
    builder^.drag_point = point
    builder^.drag_press = mouse
    builder^.drag_original = original
    builder^.drag_offset = original - position
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Builder_Placement,
        id = BUILDER_DRAG_PRESS_ID,
    }
}

// Update a bounded preview and submit only the final valid drag position.
builder_continue_drag :: proc(
    state: ^core.Euclid_General_State, gesture: Builder_Pointer_Gesture_Input,
    result: ^Builder_Surface_Preparation) -> bool {
    builder := &state^.builder
    if !builder^.drag_active {
        return false
    }
    owner := state^.ui_runtime.input.press_owner
    record := builder_find_record(builder, builder^.drag_point)
    if !owner.active || owner.kind != .Builder_Placement ||
        owner.id != BUILDER_DRAG_PRESS_ID || builder^.failed || record == nil ||
        record^.state != .Ready || !record^.visible {
        builder_cancel_gesture(state)
        return true
    }
    delta := gesture.mouse - builder^.drag_press
    if delta.x * delta.x + delta.y * delta.y >=
        BUILDER_DRAG_THRESHOLD * BUILDER_DRAG_THRESHOLD {
        builder^.drag_moved = true
    }
    position, valid := projection.cartesian_to_iso_board(
        gesture.mouse, state^.iso_scale, gesture.shake_enabled)
    position += builder^.drag_offset
    if builder^.drag_moved && gesture.over_board && valid &&
        builder_board_position_valid(position) {
        record^.preview_active = true
        record^.preview_position = position
    }
    if uiwidgets.input_frame_left_released(gesture.frame) {
        builder_finish_drag(state, result, position,
            gesture.over_board && valid && builder_board_position_valid(position))
    } else if !uiwidgets.input_frame_left_down(gesture.frame) {
        builder_cancel_gesture(state)
    }
    return true
}

// Admit an eligible release for FIFO submission, otherwise restore the preview.
builder_finish_drag :: proc(
    state: ^core.Euclid_General_State, result: ^Builder_Surface_Preparation,
    position: geometry.Vector3, valid: bool) {
    builder := &state^.builder
    if builder^.drag_moved && valid && result^.command.kind == .None {
        result^.command = {
            kind = .Move_Point,
            point = builder^.drag_point,
            position = position,
        }
        builder^.drag_active = false
    }
    builder_cancel_gesture(state)
}

// Update the idle placement preview without disturbing a pending release.
builder_update_placement_preview :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    over_board, shake_enabled: bool) {
    builder := &state^.builder
    if builder^.gesture_active {
        builder_cancel_gesture(state)
        return
    }
    if builder^.tool != .None && over_board {
        position, valid := projection.cartesian_to_iso_board(
            mouse, state^.iso_scale, shake_enabled)
        if valid && builder_board_position_valid(position) {
            builder^.gesture_tool = builder^.tool
            builder^.placement_anchor_position = position
            second, resolved := builder_resolve_placement_endpoint(
                builder, position)
            if !resolved {
                builder^.placement_phase = .Idle
                if builder^.tool == .Circle {
                    builder^.placement_status = .Circle_Infeasible
                }
                return
            }
            if builder^.tool == .Circle &&
                builder^.placement_status == .Circle_Infeasible {
                builder^.placement_status = .Ready
            }
            builder^.placement_position = second
            builder^.placement_phase = .Hover
            return
        }
    }
    if builder^.placement_phase != .Waiting {
        builder^.placement_phase = .Idle
    }
}

// Confirm that an inverse-projected position lies on the bounded drawing board.
builder_board_position_valid :: #force_inline proc(position: geometry.Vector3) -> bool {
    return position.x >= 0 && position.x <= 1 &&
        position.y >= 0 && position.y <= 1
}

// Select the nearest completed visible Builder shape under the pointer.
builder_hit_test :: proc(
    state: ^core.Euclid_General_State,
    mouse: geometry.Vector2) -> buildermodel.Selection {
    scale := state^.iso_scale
    shake_enabled :=
        state^.gif_capture_status.gif_capture_phase != .Recording &&
        !viewpresentation.presentation_reduced_motion_enabled(state)
    _ = projection.screenshake_apply_origin(&scale, shake_enabled)
    best: Builder_Hit_Accumulator
    best.distance_squared = 1.0e30
    builder_consider_point_hits(state, mouse, scale, &best)
    builder_consider_line_hits(state, mouse, scale, &best)
    builder_consider_circle_hits(state, mouse, scale, &best)
    return best.selection
}

// Consider completed visible points against the nearest screen-space hit.
builder_consider_point_hits :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    scale: worldmodel.Iso_Scale,
    best: ^Builder_Hit_Accumulator) {
    builder := &state^.builder
    for index in 0..<builder^.point_count {
        point := &builder^.points[index]
        if point^.state != .Ready || !point^.visible ||
            point^.identity.generation != builder^.generation {
            continue
        }
        position := point^.position
        if point^.preview_active {
            position = point^.preview_position
        }
        projected := projection.iso_to_cartesian(position, scale)
        dx := projected.x - mouse.x
        dy := projected.y - mouse.y
        radius := max(f32(8), projection.effective_ink_size(
            point^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent) + 6)
        distance := dx * dx + dy * dy
        if builder_hit_candidate_is_better(
            distance, radius, point^.creation_order,
            best^.creation_order, best^.distance_squared) {
            best^.selection = {
                kind = .Point,
                point = point^.identity,
            }
            best^.distance_squared = distance
            best^.creation_order = point^.creation_order
        }
    }
}

// Consider completed visible line segments against the nearest screen-space hit.
builder_consider_line_hits :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    scale: worldmodel.Iso_Scale,
    best: ^Builder_Hit_Accumulator) {
    builder := &state^.builder
    for index in 0..<builder^.line_count {
        line := &builder^.lines[index]
        if line^.state != .Ready || !line^.visible ||
            line^.identity.generation != builder^.generation {
            continue
        }
        effective := builder_effective_line_geometry(builder, line)
        first_screen := projection.iso_to_cartesian(effective.first, scale)
        second_screen := projection.iso_to_cartesian(effective.second, scale)
        distance := builder_screen_segment_distance_squared(
            mouse, first_screen, second_screen)
        radius := max(f32(8), projection.effective_ink_size(
            line^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent) + 6)
        if builder_hit_candidate_is_better(
            distance, radius, line^.creation_order,
            best^.creation_order, best^.distance_squared) {
            best^.selection = {
                kind = .Line,
                line = line^.identity,
            }
            best^.distance_squared = distance
            best^.creation_order = line^.creation_order
        }
    }
}

// Consider completed visible circles using their projected full outline.
builder_consider_circle_hits :: proc(
    state: ^core.Euclid_General_State, mouse: geometry.Vector2,
    scale: worldmodel.Iso_Scale,
    best: ^Builder_Hit_Accumulator) {
    builder := &state^.builder
    for index in 0..<builder^.circle_count {
        circle := &builder^.circles[index]
        if circle^.state != .Ready || !circle^.visible ||
            circle^.identity.generation != builder^.generation {
            continue
        }
        points := builder_projected_circle_points(
            builder_effective_circle_geometry(builder, circle), scale)
        distance := builder_screen_circle_distance_squared(mouse, points[:])
        radius := max(f32(8), projection.effective_ink_size(
            circle^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent) + 6)
        if builder_hit_candidate_is_better(
            distance, radius, circle^.creation_order,
            best^.creation_order, best^.distance_squared) {
            best^.selection = {
                kind = .Circle,
                circle = circle^.identity,
            }
            best^.distance_squared = distance
            best^.creation_order = circle^.creation_order
        }
    }
}

// Project a full board-space circle using the world's canonical arc sampling.
builder_projected_circle_points :: proc(
    circle: buildermodel.Circle_Geometry,
    scale: worldmodel.Iso_Scale) -> [viewworld.CIRCLE_ARC_SEGMENTS + 1]geometry.Vector2 {
    arc := viewworld.circle_arc_geometry(
        circle.center, circle.radius, 0, f32(2 * math.PI))
    world_points: [viewworld.CIRCLE_ARC_SEGMENTS + 1]geometry.Vector3
    viewworld.circle_arc_sample_world(&arc, world_points[:])
    screen_points: [viewworld.CIRCLE_ARC_SEGMENTS + 1]geometry.Vector2
    for index in 0..<len(world_points) {
        screen_points[index] = projection.iso_to_cartesian(
            world_points[index], scale)
    }
    return screen_points
}

// Measure pointer distance to the projected full-circle polyline.
builder_screen_circle_distance_squared :: proc(
    point: geometry.Vector2, outline: []geometry.Vector2) -> f32 {
    best := f32(1.0e30)
    for index in 1..<len(outline) {
        best = min(best, builder_screen_segment_distance_squared(
            point, outline[index - 1], outline[index]))
    }
    return best
}

// Choose candidates by distance first, then stable FIFO creation order.
builder_hit_candidate_is_better :: #force_inline proc(
    distance, radius: f32, order, best_order: u64,
    best_distance: f32) -> bool {
    return distance <= radius * radius &&
        (distance < best_distance ||
            distance == best_distance && order > best_order)
}

// Measure the closest screen-space distance to a projected line segment.
builder_screen_segment_distance_squared :: #force_inline proc(
    point, first, second: geometry.Vector2) -> f32 {
    segment := second - first
    length_squared := segment.x * segment.x + segment.y * segment.y
    if length_squared <= 0 {
        delta := point - first
        return delta.x * delta.x + delta.y * delta.y
    }
    offset := point - first
    amount := clamp((offset.x * segment.x + offset.y * segment.y) /
        length_squared, 0, 1)
    closest := first + segment * amount
    delta := point - closest
    return delta.x * delta.x + delta.y * delta.y
}

// Measure squared screen-space distance without changing hit radius policy.
builder_screen_distance_squared :: #force_inline proc(
    first, second: geometry.Vector2) -> f32 {
    delta := first - second
    return delta.x * delta.x + delta.y * delta.y
}

// Resolve the newest live line geometry, including the active drag preview.
builder_effective_line_geometry :: #force_inline proc(
    builder: ^buildermodel.Runtime,
    line: ^buildermodel.Line_Record) -> buildermodel.Line_Geometry {
    if builder^.line_drag_active && builder^.line_drag_line == line^.identity {
        return builder^.line_drag_preview
    }
    if builder^.line_endpoint_drag_active &&
        builder^.line_endpoint_drag_line == line^.identity {
        return builder^.line_endpoint_drag_preview
    }
    if line^.preview_active {
        return {
            first = line^.preview_first,
            second = line^.preview_second,
        }
    }
    return {
        first = line^.first_position,
        second = line^.second_position,
    }
}

// Resolve a circle's active gesture or most recently admitted FIFO geometry.
builder_effective_circle_geometry :: #force_inline proc(
    builder: ^buildermodel.Runtime,
    circle: ^buildermodel.Circle_Record) -> buildermodel.Circle_Geometry {
    if builder^.circle_drag_active && builder^.circle_drag_circle == circle^.identity {
        return builder^.circle_drag_preview
    }
    if circle^.preview_active {
        return circle^.preview_geometry
    }
    return circle^.circle_geometry
}

// Advance the selection revision whenever the tagged selection changes.
builder_set_selection :: proc(
    builder: ^buildermodel.Runtime, selection: buildermodel.Selection) {
    if builder^.selection != selection {
        builder^.selection_revision += 1
        builder^.selection = selection
    }
}

// Select one coordinate from a typed line geometry endpoint.
builder_line_endpoint_position :: #force_inline proc(
    line: buildermodel.Line_Geometry,
    endpoint: buildermodel.Line_Endpoint_Kind) -> geometry.Vector3 {
    if endpoint == .First {
        return line.first
    }
    return line.second
}

// Apply a new selection and initialize its inspector draft from committed style.
builder_select_point :: proc(
    builder: ^buildermodel.Runtime, identity: buildermodel.Point_Identity) {
    record := builder_find_record(builder, identity)
    if record == nil {
        return
    }
    builder^.selected_point = identity
    builder^.selected_line = {}
    builder^.selected_circle = {}
    builder_set_selection(builder, {
        kind = .Point,
        point = identity,
    })
    builder^.tool = .None
    builder^.style_draft_point = identity
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
    builder^.palette_index = builder_palette_index(record^.color)
}

// Apply a new circle selection and initialize its inspector draft.
builder_select_circle :: proc(
    builder: ^buildermodel.Runtime, identity: buildermodel.Circle_Identity) {
    record := builder_find_circle(builder, identity)
    if record == nil {
        return
    }
    builder^.selected_point = {}
    builder^.selected_line = {}
    builder^.selected_circle = identity
    builder_set_selection(builder, {
        kind = .Circle,
        circle = identity,
    })
    builder^.tool = .None
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = identity
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
    builder^.palette_index = builder_palette_index(record^.color)
}

// Apply a new line selection and initialize its inspector draft.
builder_select_line :: proc(
    builder: ^buildermodel.Runtime, identity: buildermodel.Line_Identity) {
    record := builder_find_line(builder, identity)
    if record == nil {
        return
    }
    builder^.selected_point = {}
    builder^.selected_line = identity
    builder^.selected_circle = {}
    builder_set_selection(builder, {
        kind = .Line,
        line = identity,
    })
    builder^.tool = .None
    builder^.style_draft_point = {}
    builder^.style_draft_line = identity
    builder^.style_draft_circle = {}
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
    builder^.palette_index = builder_palette_index(record^.color)
}

// Find the compact palette index matching a committed point color.
builder_palette_index :: proc(value: corecolor.Color_RGBA8) -> int {
    for index in 0..<BUILDER_PALETTE_BUTTON_COUNT {
        if value == builder_palette_color(index) {
            return index
        }
    }
    return 0
}

// Rebase an inspector draft after the selected point changes or commits style.
builder_prepare_selection_draft :: proc(builder: ^buildermodel.Runtime) {
    if builder^.selection.kind == .None {
        return
    }
    if builder_style_draft_matches_selection(builder) {
        return
    }
    if !builder_rebase_selection_draft(builder) {
        builder_clear_selection(builder)
    }
}

// Copy committed selected-shape styling into the inspector's clean draft.
builder_rebase_selection_draft :: proc(builder: ^buildermodel.Runtime) -> bool {
    rebased := false
    switch builder^.selection.kind {
    case .Point:
        rebased = builder_rebase_point_draft(builder)
    case .Line:
        rebased = builder_rebase_line_draft(builder)
    case .Circle:
        rebased = builder_rebase_circle_draft(builder)
    case .None:
        return false
    }
    if !rebased {
        return false
    }
    builder^.style_draft_color_dirty = false
    builder^.style_draft_brush_dirty = false
    return true
}

// Rebase selected-point identity and committed inspector styling.
builder_rebase_point_draft :: proc(builder: ^buildermodel.Runtime) -> bool {
    record := builder_find_record(builder, builder^.selection.point)
    if record == nil {
        return false
    }
    builder^.style_draft_point, builder^.style_draft_line,
        builder^.style_draft_circle = builder^.selection.point,
        buildermodel.Line_Identity{}, buildermodel.Circle_Identity{}
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    return true
}

// Rebase selected-line identity and committed inspector styling.
builder_rebase_line_draft :: proc(builder: ^buildermodel.Runtime) -> bool {
    record := builder_find_line(builder, builder^.selection.line)
    if record == nil {
        return false
    }
    builder^.style_draft_point, builder^.style_draft_line,
        builder^.style_draft_circle = buildermodel.Point_Identity{},
        builder^.selection.line, buildermodel.Circle_Identity{}
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    return true
}

// Rebase selected-circle identity and committed inspector styling.
builder_rebase_circle_draft :: proc(builder: ^buildermodel.Runtime) -> bool {
    record := builder_find_circle(builder, builder^.selection.circle)
    if record == nil {
        return false
    }
    builder^.style_draft_point, builder^.style_draft_line,
        builder^.style_draft_circle = buildermodel.Point_Identity{},
        buildermodel.Line_Identity{}, builder^.selection.circle
    builder^.style_draft_color = record^.color
    builder^.style_draft_brush_size = record^.brush_size
    return true
}

// Find one retained logical point without exposing a slot as its public identity.
builder_find_record :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Point_Identity) -> ^buildermodel.Point_Record {
    for index in 0..<builder^.point_count {
        if builder^.points[index].identity == identity {
            return &builder^.points[index]
        }
    }
    return nil
}

// Find one retained logical line without exposing a bounded slot as its identity.
builder_find_line :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Line_Identity) -> ^buildermodel.Line_Record {
    if builder == nil || identity.generation == 0 ||
        identity.generation != builder^.generation {
        return nil
    }
    for index in 0..<builder^.line_count {
        if builder^.lines[index].identity == identity {
            return &builder^.lines[index]
        }
    }
    return nil
}

// Find one retained logical circle by its generation-qualified identity.
builder_find_circle :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Circle_Identity) -> ^buildermodel.Circle_Record {
    if builder == nil || identity.generation == 0 ||
        identity.generation != builder^.generation {
        return nil
    }
    for index in 0..<builder^.circle_count {
        if builder^.circles[index].identity == identity {
            return &builder^.circles[index]
        }
    }
    return nil
}

// Clear the transient waiting marker once its native operation completes.
builder_reconcile_waiting_point :: proc(builder: ^buildermodel.Runtime) {
    if builder^.waiting_point.generation == 0 {
        return
    }
    point := builder_find_record(builder, builder^.waiting_point)
    if point == nil || point^.state == .Ready || point^.state == .Failed {
        builder^.waiting_point = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
    }
}

// Cancel only the active pointer gesture and its owner capture.
builder_cancel_gesture :: proc(state: ^core.Euclid_General_State) {
    builder := &state^.builder
    if builder^.drag_active {
        record := builder_find_record(builder, builder^.drag_point)
        if record != nil {
            record^.preview_active = record^.preview_command.id != 0
            record^.preview_position = builder^.drag_original
        }
    }
    builder^.drag_active = false
    builder_clear_shape_drags(builder)
    builder^.gesture_active = false
    builder^.gesture_tool = .None
    if builder^.placement_phase == .Held {
        builder^.placement_phase = .Idle
    }
    owner := &state^.ui_runtime.input.press_owner
    if owner^.active && owner^.kind == .Builder_Placement &&
        (owner^.id == BUILDER_PLACEMENT_PRESS_ID ||
            owner^.id == BUILDER_DRAG_PRESS_ID ||
            owner^.id == BUILDER_LINE_ENDPOINT_PRESS_ID ||
            owner^.id == BUILDER_LINE_DRAG_PRESS_ID ||
            owner^.id == BUILDER_CIRCLE_DRAG_PRESS_ID) {
        owner^ = {}
    }
}

// Discard transient line and circle handle previews without touching queued edits.
builder_clear_shape_drags :: proc(builder: ^buildermodel.Runtime) {
    builder^.line_endpoint_drag_active = false
    builder^.line_endpoint_drag_moved = false
    builder^.line_endpoint_drag_line = {}
    builder^.line_endpoint_drag_endpoint = .First
    builder^.line_endpoint_drag_offset = {}
    builder^.line_endpoint_drag_original = {}
    builder^.line_endpoint_drag_preview = {}
    builder^.line_drag_active = false
    builder^.line_drag_moved = false
    builder^.line_drag_line = {}
    builder^.line_drag_pointer = {}
    builder^.line_drag_original = {}
    builder^.line_drag_preview = {}
    builder^.circle_drag_active = false
    builder^.circle_drag_moved = false
    builder^.circle_drag_circle = {}
    builder^.circle_drag_revision = 0
    builder^.circle_drag_pointer = {}
    builder^.circle_drag_direction = {}
    builder^.circle_drag_original = {}
    builder^.circle_drag_preview = {}
}

// Detect an unmodified Escape press in the immutable device frame.
builder_escape_pressed :: proc(frame: input.Input_Frame) -> bool {
    for event in frame.events {
        if event.kind == .Press && event.key == .Escape {
            return true
        }
    }
    return false
}

// Apply the frame-owner admission result to the waiting point and feedback state.
builder_placement_result :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Point_Identity,
    status: buildermodel.Placement_Status) {
    builder^.placement_status = status
    if status != .Point_Queued || identity.generation == 0 {
        builder^.waiting_point = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
        return
    }
    builder^.selected_point = identity
    builder^.selected_line = {}
    builder_set_selection(builder, {
        kind = .Point,
        point = identity,
    })
    builder^.tool = .None
    builder^.waiting_point = identity
    builder^.waiting_line = {}
    builder^.waiting_circle = {}
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
}

// Select and retain one admitted line while its native pen operation is pending.
builder_line_placement_result :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Line_Identity,
    status: buildermodel.Placement_Status) {
    builder^.placement_status = status
    if status != .Line_Queued || identity.generation == 0 {
        builder^.waiting_line = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
        return
    }
    builder^.selected_point = {}
    builder^.selected_line = identity
    builder^.selected_circle = {}
    builder_set_selection(builder, {
        kind = .Line,
        line = identity,
    })
    builder^.tool = .None
    builder^.waiting_point = {}
    builder^.waiting_line = identity
    builder^.waiting_circle = {}
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
}

// Select and retain one admitted circle while its compass operation is pending.
builder_circle_placement_result :: proc(
    builder: ^buildermodel.Runtime,
    identity: buildermodel.Circle_Identity,
    status: buildermodel.Placement_Status) {
    builder^.placement_status = status
    if status != .Circle_Queued || identity.generation == 0 {
        builder^.waiting_circle = {}
        if builder^.placement_phase == .Waiting {
            builder^.placement_phase = .Idle
        }
        return
    }
    builder^.selected_point = {}
    builder^.selected_line = {}
    builder^.selected_circle = identity
    builder_set_selection(builder, {
        kind = .Circle,
        circle = identity,
    })
    builder^.tool = .None
    builder^.waiting_point = {}
    builder^.waiting_line = {}
    builder^.waiting_circle = identity
    builder^.style_draft_point = {}
    builder^.style_draft_line = {}
    builder^.style_draft_circle = {}
}

// Clear only the style fields admitted by the shared Builder scheduler.
builder_style_command_result :: proc(
    builder: ^buildermodel.Runtime, request: Builder_Command_Request,
    admitted: bool) {
    if !admitted {
        return
    }
    is_point := request.kind == .Edit_Style &&
        builder^.selection.kind == .Point &&
        request.point == builder^.selection.point
    is_line := request.kind == .Edit_Line_Style &&
        builder^.selection.kind == .Line &&
        request.line == builder^.selection.line
    is_circle := request.kind == .Edit_Circle_Style &&
        builder^.selection.kind == .Circle &&
        request.circle == builder^.selection.circle
    if !is_point && !is_line && !is_circle {
        return
    }
    if request.style.color_set &&
        request.style.color == builder^.style_draft_color {
        builder^.style_draft_color_dirty = false
    }
    if request.style.brush_set &&
        request.style.brush_size == builder^.style_draft_brush_size {
        builder^.style_draft_brush_dirty = false
    }
    builder^.placement_status = .Point_Queued
    if is_line {
        builder^.placement_status = .Line_Queued
    } else if is_circle {
        builder^.placement_status = .Circle_Queued
    }
}

// Keep an admitted preview until its exact FIFO command commits, or restore it.
builder_move_command_result :: proc(
    builder: ^buildermodel.Runtime, request: Builder_Command_Request,
    identity: buildermodel.Command_Identity, admitted: bool) {
    record := builder_find_record(builder, request.point)
    if record == nil {
        return
    }
    if admitted {
        record^.preview_active = true
        record^.preview_position = request.position
        record^.preview_command = identity
    } else {
        record^.preview_active = record^.preview_command.id != 0
        record^.preview_position = builder^.drag_original
    }
}

// Retire a deferred visibility intent only after its exact FIFO command is admitted.
builder_command_result :: proc(
    state: ^core.Euclid_General_State,
    request: Builder_Command_Request, admitted: bool) {
    builder_style_command_result(&state^.builder, request, admitted)
    if !admitted {
        return
    }
    pending := &state^.ui_runtime.builder
    selection := builder_pending_action_selection(pending)
    same_point := selection.kind == .Point && request.point == selection.point
    same_line := selection.kind == .Line && request.line == selection.line
    same_circle := selection.kind == .Circle && request.circle == selection.circle
    if (same_point || same_line || same_circle) &&
        ((pending^.pending_action == .Hide_Point &&
            request.kind == .Hide_Point) ||
            (pending^.pending_action == .Show_Point &&
                request.kind == .Show_Point) ||
            (pending^.pending_action == .Hide_Line &&
                request.kind == .Hide_Line) ||
            (pending^.pending_action == .Show_Line &&
                request.kind == .Show_Line) ||
            (pending^.pending_action == .Hide_Circle &&
                request.kind == .Hide_Circle) ||
            (pending^.pending_action == .Show_Circle &&
                request.kind == .Show_Circle)) {
        builder_clear_pending_action(pending)
    }
}

// Draw Builder's waiting marker on the board below tools and their shadows.
draw_world_waiting_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    if !is_builder_selected(state) {
        return
    }
    builder_draw_waiting_marker(state, encoder, &state^.builder)
}

// Draw Builder's clipped preview and selected-point markers.
draw_world_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    if !is_builder_selected(state) {
        return
    }
    builder := &state^.builder
    builder_draw_placement_markers(state, encoder, builder)
    builder_draw_selected_point_marker(state, encoder, builder)
    builder_draw_selected_line_handles(state, encoder, builder)
    builder_draw_selected_circle_marker(state, encoder, builder)
}

// Apply endpoint previews and selected-line breathing to the frame-local cache.
builder_prepare_frame_draw_cache :: proc(state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    builder := &state^.builder
    cache := &state^.shape_world.draw_cache
    for index in 0..<cache^.item_count {
        switch &item in &cache^.items[index] {
        case shapemodel.Shapes_Line_Draw:
            line := builder_find_draw_line(
                builder, item.source_index, item.source_generation)
            if line == nil {
                continue
            }
            if line^.state != .Constructing {
                effective := builder_effective_line_geometry(builder, line)
                item.point1, item.point2 = effective.first, effective.second
            }
            item.brush_size = builder_line_display_brush_size(state, line)
        case shapemodel.Shapes_Circle_Draw:
            builder_prepare_circle_draw(state, &item)
        case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
            shapemodel.Shapes_Filled_Circle_Draw,
            shapemodel.Shapes_Curve_Draw, shapemodel.Shapes_Polygon_Draw,
            shapemodel.Shapes_Trochoid_Tool_Draw,
            shapemodel.Shapes_Cycloid_Tool_Draw,
            shapemodel.Shapes_Parabola_Tool_Draw,
            shapemodel.Shapes_Hyperbola_Tool_Draw,
            shapemodel.Shapes_Pen_Draw, shapemodel.Shapes_Compass_Draw:
        }
    }
}

// Apply effective Circle geometry and selection styling to a frame-local draw item.
builder_prepare_circle_draw :: proc(
    state: ^core.Euclid_General_State, item: ^shapemodel.Shapes_Circle_Draw) {
    builder := &state^.builder
    circle := builder_find_draw_circle(
        builder, item.source_index, item.source_generation)
    if circle == nil {
        return
    }
    effective := builder_effective_circle_geometry(builder, circle)
    item.center = effective.center
    item.radius = effective.radius
    item.brush_size = builder_circle_display_brush_size(state, circle)
}

// Find a Builder circle by the generation-qualified draw-cache source identity.
builder_find_draw_circle :: proc(
    builder: ^buildermodel.Runtime,
    source_index: int, source_generation: u32) -> ^buildermodel.Circle_Record {
    for index in 0..<builder^.circle_count {
        circle := &builder^.circles[index]
        if circle^.entity == 0 {
            continue
        }
        shape := shapemodel.shape_entity_unpack(circle^.entity)
        if int(shape.slot) - 1 == source_index &&
            shape.generation == source_generation {
            return circle
        }
    }
    return nil
}

// Find a Builder line by the generation-qualified draw-cache source identity.
builder_find_draw_line :: proc(
    builder: ^buildermodel.Runtime,
    source_index: int, source_generation: u32) -> ^buildermodel.Line_Record {
    for index in 0..<builder^.line_count {
        line := &builder^.lines[index]
        if line^.shape_entity == 0 {
            continue
        }
        shape := shapemodel.shape_entity_unpack(line^.shape_entity)
        if int(shape.slot) - 1 == source_index &&
            shape.generation == source_generation {
            return line
        }
    }
    return nil
}

// Return the immutable line brush with the selected, ready pulse applied.
builder_line_display_brush_size :: proc(
    state: ^core.Euclid_General_State,
    line: ^buildermodel.Line_Record) -> f32 {
    selected := state^.builder.selection.kind == .Line &&
        state^.builder.selection.line == line^.identity &&
        line^.state == .Ready && line^.visible
    if !selected {
        return line^.brush_size
    }
    reduced_motion := viewpresentation.presentation_reduced_motion_enabled(state)
    scale := builder_selection_breathing_scale(
        state^.simulation_time, reduced_motion)
    return line^.brush_size * scale
}

// Return the immutable circle brush with the selected, ready pulse applied.
builder_circle_display_brush_size :: proc(
    state: ^core.Euclid_General_State,
    circle: ^buildermodel.Circle_Record) -> f32 {
    selected := state^.builder.selection.kind == .Circle &&
        state^.builder.selection.circle == circle^.identity &&
        circle^.state == .Ready && circle^.visible
    if !selected {
        return circle^.brush_size
    }
    reduced_motion := viewpresentation.presentation_reduced_motion_enabled(state)
    scale := builder_selection_breathing_scale(
        state^.simulation_time, reduced_motion)
    return circle^.brush_size * scale
}

// Draw the transient placement preview for the active Builder.
builder_draw_placement_markers :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    if builder^.tool == .Point &&
        (builder^.placement_phase == .Hover ||
            builder^.placement_phase == .Held) {
        alpha := u8(110)
        if builder^.placement_phase == .Held {
            alpha = 255
        }
        preview_color := builder^.color
        preview_color[3] = alpha
        builder_draw_point_marker(state, encoder, {
            position = builder^.placement_position,
            color = preview_color,
            brush_size = builder^.brush_size,
        })
    } else if builder^.tool == .Line &&
        (builder^.placement_phase == .Hover ||
            builder^.placement_phase == .Held) {
        builder_draw_line_preview(state, encoder, builder)
    } else if builder^.tool == .Circle &&
        (builder^.placement_phase == .Hover ||
            builder^.placement_phase == .Held) {
        builder_draw_circle_placement_preview(state, encoder, builder)
    }
}

// Draw a full-circle preview from the captured or next-circle style.
builder_draw_circle_placement_preview :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    if builder^.placement_phase == .Hover {
        color := builder^.color
        color[3] = 110
        builder_draw_point_marker(state, encoder, {
            position = builder^.placement_anchor_position,
            color = color,
            brush_size = builder^.brush_size,
        })
        return
    }
    circle, valid := buildermodel.circle_resolve_creation(
        builder^.placement_anchor_position, builder^.placement_position)
    if !valid {
        return
    }
    alpha := u8(110)
    color := builder^.color
    brush_size := builder^.brush_size
    if builder^.placement_phase == .Held {
        alpha = 220
        color = builder^.gesture_style.color
        brush_size = builder^.gesture_style.brush_size
    }
    color[3] = alpha
    builder_draw_circle_outline(state, encoder, circle, color, brush_size)
}

// Draw one projected circle with the ordinary native polyline stroke path.
builder_draw_circle_outline :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    circle: buildermodel.Circle_Geometry,
    color: corecolor.Color_RGBA8, brush_size: f32) {
    points := builder_projected_circle_points(circle, state^.iso_scale)
    width := projection.effective_ink_size(brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    _ = native.draw_encoder_polyline(encoder, points[:], nil, {
        width = width,
        miter_limit = 2,
        color = color,
        topology = .Closed,
        start_cap = .Round,
        finish_cap = .Round,
    })
}

// Draw a line preview using captured style while held and current style on hover.
builder_draw_line_preview :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    alpha := u8(110)
    if builder^.placement_phase == .Held {
        alpha = 220
    }
    color := builder^.gesture_style.color
    brush_size := builder^.brush_size
    if builder^.placement_phase == .Hover {
        color = builder^.color
    } else {
        brush_size = builder^.gesture_style.brush_size
    }
    color[3] = alpha
    builder_draw_line_segment(state, encoder,
        [2]geometry.Vector3{
            builder^.placement_anchor_position,
            builder^.placement_position,
        }, color, brush_size)
}

// Draw a frame-local line preview through the ordinary projected stroke path.
builder_draw_line_segment :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    positions: [2]geometry.Vector3, color: corecolor.Color_RGBA8,
    brush_size: f32) {
    points: [2]geometry.Vector2 = {
        projection.iso_to_cartesian(positions[0], state^.iso_scale),
        projection.iso_to_cartesian(positions[1], state^.iso_scale),
    }
    width := projection.effective_ink_size(brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    _ = native.draw_encoder_polyline(encoder, points[:], nil, {
        width = width,
        miter_limit = 2,
        color = color,
        topology = .Open,
        start_cap = .Round,
        finish_cap = .Round,
    })
}

// Draw the pending construction marker until its operation finishes.
builder_draw_waiting_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    waiting := builder_find_record(builder, builder^.waiting_point)
    if waiting != nil && waiting^.state != .Ready && waiting^.state != .Failed {
        marker_color := waiting^.color
        marker_color[3] = 120
        builder_draw_point_marker(state, encoder, {
            position = waiting^.position,
            color = marker_color,
            brush_size = waiting^.brush_size,
            waiting = true,
        })
    }
    waiting_line := builder_find_line(builder, builder^.waiting_line)
    if waiting_line != nil && waiting_line^.state != .Ready &&
        waiting_line^.state != .Failed {
        color := waiting_line^.color
        color[3] = 120
        builder_draw_line_segment(state, encoder,
            [2]geometry.Vector3{
                waiting_line^.first_position,
                waiting_line^.second_position,
            }, color, waiting_line^.brush_size)
    }
    waiting_circle := builder_find_circle(builder, builder^.waiting_circle)
    if waiting_circle != nil && waiting_circle^.state != .Ready &&
        waiting_circle^.state != .Failed {
        color := waiting_circle^.color
        color[3] = 120
        builder_draw_circle_outline(state, encoder,
            waiting_circle^.circle_geometry, color, waiting_circle^.brush_size)
    }
}

// Draw the selected point's pulse without changing its authored base style.
builder_draw_selected_point_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    selected := builder_find_record(builder, builder^.selected_point)
    if selected != nil && selected^.state == .Ready && selected^.visible {
        prefs := state^.ui_runtime.preferences.values
        position := selected^.position
        if selected^.preview_active {
            position = selected^.preview_position
        }
        projected := projection.iso_to_cartesian(position, state^.iso_scale)
        radius := projection.effective_ink_size(selected^.brush_size,
            state^.iso_scale, prefs.animation.scale_percent)
        reduced_motion := viewpresentation.presentation_reduced_motion_enabled(state)
        radius *= builder_selection_breathing_scale(
            state^.simulation_time, reduced_motion)
        _ = native.draw_encoder_circle(encoder, projected, radius, selected^.color)
    }
}

// Draw the selected Circle's breathing hollow center marker only when visible.
builder_draw_selected_circle_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    circle := builder_find_circle(builder, builder^.selected_circle)
    if circle == nil || circle^.state != .Ready || !circle^.visible {
        return
    }
    effective := builder_effective_circle_geometry(builder, circle)
    center := projection.iso_to_cartesian(effective.center, state^.iso_scale)
    prefs := state^.ui_runtime.preferences.values
    radius := projection.effective_ink_size(circle^.brush_size,
        state^.iso_scale, prefs.animation.scale_percent)
    reduced_motion := viewpresentation.presentation_reduced_motion_enabled(state)
    radius *= builder_selection_breathing_scale(
        state^.simulation_time, reduced_motion)
    marker_color := viewworld.resolve_animation_authored_ink(state, circle^.color)
    outer_radius := max(f32(4), radius)
    _ = native.draw_encoder_ring(
        encoder, center, outer_radius - 2, outer_radius, marker_color)
}

// Draw stable, separately targetable handles for one selected visible line.
builder_draw_selected_line_handles :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    builder: ^buildermodel.Runtime) {
    if builder^.selection.kind != .Line {
        return
    }
    line := builder_find_line(builder, builder^.selection.line)
    if line == nil || line^.state != .Ready || !line^.visible {
        return
    }
    positions := builder_effective_line_geometry(builder, line)
    builder_draw_endpoint_handle(state, encoder, positions.first, line^.color)
    builder_draw_endpoint_handle(state, encoder, positions.second, line^.color)
}

// Draw one fixed-size endpoint affordance using the live authored-color policy.
builder_draw_endpoint_handle :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    position: geometry.Vector3, authored_color: corecolor.Color_RGBA8) {
    screen := projection.iso_to_cartesian(position, state^.iso_scale)
    center := geometry.Vector2(screen)
    _ = native.draw_encoder_ring(
        encoder, center, 6, 8, theme.UI_BORDER_COLOR)
    handle_color := viewworld.resolve_animation_authored_ink(
        state, authored_color)
    _ = native.draw_encoder_circle(
        encoder, center, BUILDER_LINE_ENDPOINT_HANDLE_RADIUS, handle_color)
}

// Return the visible radius scale for one selected-point breathing cycle.
builder_selection_breathing_scale :: #force_inline proc(
    simulation_time: f32, reduced_motion: bool) -> f32 {
    if reduced_motion {
        return 1
    }
    phase := simulation_time * f32(2 * math.PI) /
        BUILDER_SELECTION_BREATH_PERIOD_SECONDS
    pulse := (1 - f32(math.cos(f64(phase)))) * 0.5
    return 1 + BUILDER_SELECTION_BREATH_MAX_EXPANSION * pulse
}

// Draw one preview or waiting marker in the same projected ink scale as points.
builder_draw_point_marker :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    marker: Builder_Point_Marker_Draw) {
    projected := projection.iso_to_cartesian(marker.position, state^.iso_scale)
    radius := projection.effective_ink_size(marker.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    _ = native.draw_encoder_circle(encoder, projected, radius, marker.color)
    if marker.waiting {
        outlined_color := marker.color
        outlined_color[3] = 210
        _ = native.draw_encoder_ring(encoder, projected, radius + 2, radius + 4,
            outlined_color)
    }
}

// Draw the Builder controls and status inside the presentation panel clip.
draw_encoded_builder_surface :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Builder_Surface_Preparation, atlas: native.Ui_Icon_Atlas) {
    if !prepared.active {
        return
    }
    _ = native.draw_encoder_push_scissor(encoder, prepared.layout.panel_clip)
    builder_draw_surface_sections(encoder, prepared.layout)
    _ = native.draw_encoder_push_scissor(encoder, prepared.layout.tool_clip)
    builder_draw_toolbar_controls(state, encoder, prepared, atlas)
    _ = native.draw_encoder_pop_scissor(encoder)
    _ = native.draw_encoder_push_scissor(encoder, prepared.layout.clip)
    builder_draw_contextual_controls(state, encoder, prepared)
    uiwidgets.draw_encoded_scrollbar(encoder, prepared.scroll.scrollbar)
    _ = native.draw_encoder_pop_scissor(encoder)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// Draw the Builder panel and its two outlined component sections.
builder_draw_surface_sections :: proc(
    encoder: ^native.Draw_Encoder, layout: Builder_Surface_Layout) {
    _ = native.draw_encoder_rectangle(
        encoder, layout.panel, worldmodel.BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, layout.panel, layout.scale, theme.UI_BORDER_COLOR)
    _ = native.draw_encoder_rectangle(
        encoder, layout.tool_section, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, layout.tool_section, 1, theme.UI_BORDER_COLOR)
    _ = native.draw_encoder_rectangle(
        encoder, layout.options_section, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, layout.options_section, 1, theme.UI_BORDER_COLOR)
}

// Draw the neutral, Point, Line, and Circle controls with shared hover feedback.
builder_draw_toolbar_controls :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Builder_Surface_Preparation, atlas: native.Ui_Icon_Atlas) {
    select_active := state^.builder.tool == .None &&
        state^.builder.selection.kind == .None
    builder_draw_toolbar_button(
        encoder, prepared.layout.select_tool, prepared.select_button,
        select_active, prepared.layout.scale)
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, .Mouse_Pointer_Two,
        uiwidgets.icon_button_icon_draw_rect(
            prepared.layout.select_tool, uiwidgets.ICON_BUTTON_DEFAULT_INSET_SCALE),
        theme.draw_color(encoder, .Text))
    builder_draw_toolbar_button(
        encoder, prepared.layout.tool, prepared.tool_button,
        prepared.tool_active, prepared.layout.scale)
    builder_draw_point_icon(encoder, prepared.layout.tool,
        theme.draw_color(encoder, .Text))
    builder_draw_toolbar_button(
        encoder, prepared.layout.line_tool, prepared.line_button,
        prepared.line_tool_active, prepared.layout.scale)
    builder_draw_line_icon(encoder, prepared.layout.line_tool,
        theme.draw_color(encoder, .Text))
    builder_draw_toolbar_button(
        encoder, prepared.layout.circle_tool, prepared.circle_button,
        prepared.circle_tool_active, prepared.layout.scale)
    builder_draw_circle_icon(encoder, prepared.layout.circle_tool,
        theme.draw_color(encoder, .Text))
}

// Draw contextual style controls, point visibility actions, and status.
builder_draw_contextual_controls :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Builder_Surface_Preparation) {
    if prepared.contextual_options_visible {
        builder_draw_palette(state, encoder, prepared)
        builder_draw_slider(state, encoder, prepared.brush, prepared.layout)
        if state^.builder.selection.kind != .None {
            builder_draw_text_button(state, encoder, {
                bounds = prepared.layout.hide,
                prepared = prepared.hide_button,
                label = viewmessages.shell_message(state, .Builder_Hide),
                layout = prepared.layout,
            })
            builder_draw_text_button(state, encoder, {
                bounds = prepared.layout.show,
                prepared = prepared.show_button,
                label = viewmessages.shell_message(state, .Builder_Show),
                layout = prepared.layout,
            })
        }
        builder_draw_status(state, encoder, prepared)
    }
}

// Draw the Line tool's diagonal stroke icon.
builder_draw_line_icon :: proc(
    encoder: ^native.Draw_Encoder, bounds: geometry.Rectangle,
    color: corecolor.Color_RGBA8) {
    points: [2]geometry.Vector2 = {
        {bounds.x + bounds.width * 0.26, bounds.y + bounds.height * 0.72},
        {bounds.x + bounds.width * 0.74, bounds.y + bounds.height * 0.28},
    }
    _ = native.draw_encoder_polyline(encoder, points[:], nil, {
        width = max(f32(2), bounds.width * 0.08),
        miter_limit = 2,
        color = color,
        topology = .Open,
        start_cap = .Round,
        finish_cap = .Round,
    })
}

// Draw the Circle tool's unfilled circle icon.
builder_draw_circle_icon :: proc(
    encoder: ^native.Draw_Encoder, bounds: geometry.Rectangle,
    color: corecolor.Color_RGBA8) {
    center: geometry.Vector2 = {
        bounds.x + bounds.width * 0.5,
        bounds.y + bounds.height * 0.5,
    }
    radius := min(bounds.width, bounds.height) * 0.29
    thickness := max(f32(1), bounds.width * 0.07)
    _ = native.draw_encoder_ring(
        encoder, center, radius - thickness, radius, color)
}

// Draw a compact square toolbar button with the shared selected and hover feedback.
builder_draw_toolbar_button :: proc(
    encoder: ^native.Draw_Encoder, bounds: geometry.Rectangle,
    prepared: uiwidgets.Text_Button_Result, selected: bool, scale: f32) {
    fill := theme.UI_COMPONENT_BACKGROUND_COLOR
    if selected || prepared.pressed || prepared.hovered {
        fill = theme.draw_color(encoder, .Control_Border)
    }
    _ = native.draw_encoder_rectangle(encoder, bounds, fill)
    _ = native.draw_encoder_rectangle_outline(
        encoder, bounds, scale, theme.UI_BORDER_COLOR)
}

// Draw the Point tool's filled-dot icon.
builder_draw_point_icon :: proc(
    encoder: ^native.Draw_Encoder, bounds: geometry.Rectangle,
    color: corecolor.Color_RGBA8) {
    center: geometry.Vector2 = {
        bounds.x + bounds.width * 0.5,
        bounds.y + bounds.height * 0.5,
    }
    radius := min(bounds.width, bounds.height) * 0.16
    _ = native.draw_encoder_circle(encoder, center, radius, color)
}

// Draw fixed palette swatches and indicate the active next-point color.
builder_draw_palette :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Builder_Surface_Preparation) {
    for index in 0..<len(prepared.palette_buttons) {
        bounds := prepared.layout.palette[index]
        _ = native.draw_encoder_rectangle(encoder, bounds,
            theme.UI_COMPONENT_BACKGROUND_COLOR)
        color_rect: geometry.Rectangle = {
            x = bounds.x + 3,
            y = bounds.y + 3,
            width = max(f32(0), bounds.width - 6),
            height = max(f32(0), bounds.height - 6),
        }
        _ = native.draw_encoder_rectangle(
            encoder, color_rect, builder_palette_color(index))
        selected := builder_palette_is_selected(&state^.builder, index)
        if selected {
            _ = native.draw_encoder_rectangle_outline(encoder, bounds, 1,
                theme.UI_BORDER_COLOR)
        }
    }
}

// Draw one Builder text button using prepared action geometry.
builder_draw_text_button :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    draw: Builder_Text_Button_Draw) {
    fill := theme.UI_COMPONENT_BACKGROUND_COLOR
    if draw.selected || draw.prepared.pressed || draw.prepared.hovered {
        fill = theme.draw_color(encoder, .Control_Border)
    }
    _ = native.draw_encoder_rectangle(encoder, draw.bounds, fill)
    _ = native.draw_encoder_rectangle_outline(
        encoder, draw.bounds, draw.layout.scale,
        theme.UI_BORDER_COLOR)
    viewtext.draw_encoded_label(&state^.font_cache, encoder, draw.label,
        draw.bounds.x + 7 * draw.layout.scale,
        draw.bounds.y + (draw.bounds.height - draw.layout.text_size) * 0.5)
}

// Draw the captured brush range and its current value.
builder_draw_slider :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    slider: uiwidgets.Integer_Slider_Result, layout: Builder_Surface_Layout) {
    storage: [contentdata.UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    value := viewmessages.shell_format(state, .Builder_Brush_Value,
        []contentdata.Content_Format_Argument{{
            name = "value",
            value = u32(slider.value),
        }}, storage[:])
    viewtext.draw_encoded_label(&state^.font_cache, encoder, value,
        layout.options_section.x + 8 * layout.scale, layout.brush_row_y)
    scale := slider.track.height / theme.SETTINGS_TRACK_HEIGHT
    knob_center_x := slider.knob.x + slider.knob.width * 0.5
    _ = native.draw_encoder_rectangle(encoder, slider.track,
        worldmodel.BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle(encoder, {
        x = slider.track.x,
        y = slider.track.y,
        width = max(f32(0), knob_center_x - slider.track.x),
        height = slider.track.height,
    }, theme.draw_color(encoder, .Control_Border))
    _ = native.draw_encoder_rectangle(encoder, slider.knob,
        theme.draw_color(encoder, .Text))
    _ = native.draw_encoder_rectangle_outline(encoder, slider.track, scale,
        theme.draw_color(encoder, .Control_Border))
}

// Draw the selected-point and placement status without changing scheduler state.
builder_draw_status :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Builder_Surface_Preparation) {
    message_id := builder_status_message(&state^.builder)
    message_id = builder_status_override(&state^.builder, message_id)
    viewtext.draw_encoded_label(&state^.font_cache, encoder,
        viewmessages.shell_message(state, message_id),
        prepared.layout.options_section.x + 8 * prepared.layout.scale,
        prepared.layout.status_y)
}

// Select the localized status implied by the active tool and selected shape.
builder_status_message :: proc(
    builder: ^buildermodel.Runtime) -> contentdata.Content_Message_Id {
    message_id := contentdata.Content_Message_Id.Builder_Status_Idle
    if builder^.tool == .Point {
        message_id = .Builder_Status_Armed
    } else if builder^.tool == .Line {
        message_id = .Builder_Status_Line_Armed
    } else if builder^.tool == .Circle {
        message_id = .Builder_Status_Circle_Armed
    }
    if builder^.selection.kind == .Point {
        point := builder_find_record(builder, builder^.selection.point)
        if point != nil {
            return builder_point_status_message(builder, point)
        }
    } else if builder^.selection.kind == .Line {
        line := builder_find_line(builder, builder^.selection.line)
        if line != nil {
            return builder_line_status_message(builder, line)
        }
    } else if builder^.selection.kind == .Circle {
        circle := builder_find_circle(builder, builder^.selection.circle)
        if circle != nil {
            return builder_circle_status_message(builder, circle)
        }
    }
    return message_id
}

// Select status for a selected point and its pending ordered changes.
builder_point_status_message :: proc(
    builder: ^buildermodel.Runtime,
    point: ^buildermodel.Point_Record) -> contentdata.Content_Message_Id {
    if point^.state == .Pending || point^.state == .Constructing {
        return .Builder_Status_Constructing
    }
    if point^.state == .Failed {
        return .Builder_Status_Point_Failed
    }
    if !point^.visible {
        return .Builder_Status_Hidden
    }
    if builder^.job_count > 0 {
        return .Builder_Status_Queued
    }
    return .Builder_Status_Selected
}

// Select status for a selected line and its pending ordered changes.
builder_line_status_message :: proc(
    builder: ^buildermodel.Runtime,
    line: ^buildermodel.Line_Record) -> contentdata.Content_Message_Id {
    if line^.state == .Pending || line^.state == .Constructing {
        return .Builder_Status_Line_Constructing
    }
    if line^.state == .Failed {
        return .Builder_Status_Line_Failed
    }
    if !line^.visible {
        return .Builder_Status_Hidden
    }
    if builder^.job_count > 0 {
        return .Builder_Status_Line_Queued
    }
    return .Builder_Status_Line_Selected
}

// Select status for a selected circle and its pending ordered changes.
builder_circle_status_message :: proc(
    builder: ^buildermodel.Runtime,
    circle: ^buildermodel.Circle_Record) -> contentdata.Content_Message_Id {
    if circle^.state == .Pending || circle^.state == .Constructing {
        return .Builder_Status_Circle_Constructing
    }
    if circle^.state == .Failed {
        return .Builder_Status_Circle_Failed
    }
    if !circle^.visible {
        return .Builder_Status_Hidden
    }
    if builder^.job_count > 0 {
        return .Builder_Status_Circle_Queued
    }
    return .Builder_Status_Circle_Selected
}

// Give queue and capacity failures precedence over ordinary shape status.
builder_status_override :: proc(
    builder: ^buildermodel.Runtime,
    current: contentdata.Content_Message_Id) -> contentdata.Content_Message_Id {
    message_id := current
    if builder^.placement_status == .Queue_Full {
        message_id = .Builder_Status_Queue_Full
    } else if builder^.placement_status == .Point_Capacity_Full {
        message_id = .Builder_Status_Point_Capacity
    } else if builder^.placement_status == .Line_Capacity_Full {
        message_id = .Builder_Status_Line_Capacity
    } else if builder^.placement_status == .Circle_Capacity_Full {
        message_id = .Builder_Status_Circle_Capacity
    } else if builder^.placement_status == .Circle_Infeasible {
        message_id = .Builder_Status_Circle_Infeasible
    } else if builder^.placement_status == .Failed {
        message_id = .Builder_Status_Failed
    }
    return message_id
}
