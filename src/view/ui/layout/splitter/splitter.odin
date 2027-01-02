package uisplitter

import native "../../../native"
import color "../../../../core/color"
import geometry "../../../../core/geometry"
import viewmodel "../../model"
import capturemodel "../../../capture/model"
import sem "../../semantics"
import theme "../../theme"
import input "../../../input"
import uiwidgets "../../widgets"
import uiregions "../regions"

SPLITTER_VISIBLE_WIDTH :: 3.0
SPLITTER_HIT_WIDTH :: 8.0
SPLITTER_FADE_SECONDS :: 0.15
SPLITTER_VERTICAL_PRESS_ID :: 6201
SPLITTER_HORIZONTAL_PRESS_ID :: 6202
SPLITTER_ACTIVE_COLOR :: color.Color_RGBA8{70, 130, 180, 255}

Splitter_Axis :: enum {
    Vertical,
    Horizontal,
}

// Shared pane geometry facts used to lay out and route splitter controls.
Splitter_Geometry_Context :: struct {
    mode: viewmodel.Ui_Layout_Mode,
    split_x: f32,
    split_y: f32,
    window: viewmodel.Ui_Window_Metrics,
    control_size_percent: int,
}

//   Visible and interactive rectangles for one pane splitter.
Splitter_Geometry :: struct {
    visible_rect: geometry.Rectangle,
    hit_rect: geometry.Rectangle,
}

// Prepared geometry and visibility for one splitter axis.
Splitter_Axis_Preparation :: struct {
    control_geometry: viewmodel.Ui_Control_Geometry,
    visible_rect: geometry.Rectangle,
    value: f32,
    minimum: f32,
    maximum: f32,
    step: f32,
    changed: bool,
    sources: viewmodel.Ui_Control_Action_Source,
    orientation: viewmodel.Ui_Range_Orientation,
    opacity: f32,
    present: bool,
}

// Frame-local splitter geometry consumed by routing and observational drawing.
Splitter_Preparation :: struct {
    vertical: Splitter_Axis_Preparation,
    horizontal: Splitter_Axis_Preparation,
    locked: bool,
    cursor: viewmodel.Ui_Cursor_Kind,
}

// Splitter_Value_Result carries converged axis values and their input provenance.
Splitter_Value_Result :: struct {
    vertical: f32,
    horizontal: f32,
    sources: viewmodel.Ui_Control_Action_Source,
}

// Inputs converged before preparing both splitter axes for one frame.
Splitter_Preparation_Input :: struct {
    layout: ^viewmodel.Ui_Layout_State,
    locked: bool,
    values: Splitter_Value_Result,
    control_size_percent: int,
}

// Splitter_Update_Context carries resolved frame facts through the interaction stages.
Splitter_Update_Context :: struct {
    layout: ^viewmodel.Ui_Layout_State,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    mouse_input: input.Input_Frame,
    control_size_percent: int,
    dt: f32,
    capture_view: capturemodel.Gif_Capture_View,
    axis: Splitter_Axis,
    hovered: bool,
    locked: bool,
}

// splitter_cancel_geometry_capture clears transient feedback invalidated by layout changes.
splitter_cancel_geometry_capture :: proc(layout: ^viewmodel.Ui_Layout_State) {
    layout^.splitter_drag_offset = 0
    layout^.vertical_split_hover = 0
    layout^.horizontal_split_hover = 0
}

// splitter_semantic_id returns the stable application-level axis identity.
splitter_semantic_id :: #force_inline proc(axis: Splitter_Axis) ->
    viewmodel.Ui_Node_Id {
    if axis == .Vertical {
        return sem.semantic_control_id(.Application, SPLITTER_VERTICAL_PRESS_ID)
    }
    return sem.semantic_control_id(.Application, SPLITTER_HORIZONTAL_PRESS_ID)
}

// splitter_axis_preparation builds one axis's prepared range and geometry.
splitter_axis_preparation :: proc(
    layout: ^viewmodel.Ui_Layout_State, axis: Splitter_Axis,
    shape: Splitter_Geometry, value: f32,
    sources: viewmodel.Ui_Control_Action_Source) -> Splitter_Axis_Preparation {
    vertical := axis == .Vertical
    minimum := f32(theme.WORLD_MIN_HEIGHT)
    maximum := max(theme.WORLD_MIN_HEIGHT,
        f32(layout^.window.height) - theme.BOTTOM_PANEL_MIN_HEIGHT)
    original := layout^.horizontal_split_y
    orientation := viewmodel.Ui_Range_Orientation.Vertical
    present := true
    if vertical {
        minimum = f32(theme.WORLD_MIN_WIDTH)
        maximum = max(theme.WORLD_MIN_WIDTH,
            f32(layout^.window.width) - theme.RIGHT_PANEL_MIN_WIDTH)
        original = layout^.vertical_split_x
        orientation = .Horizontal
        present = layout^.current_layout_mode == .Landscape
    }
    window_rect: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = f32(layout^.window.width),
        height = f32(layout^.window.height),
    }
    return {
        control_geometry = {
            bounds = shape.hit_rect,
            clip_bounds = window_rect,
        },
        visible_rect = shape.visible_rect,
        value = value,
        minimum = minimum,
        maximum = maximum,
        step = 8,
        changed = value != original,
        sources = sources,
        orientation = orientation,
        opacity = vertical ? layout^.vertical_split_hover :
            layout^.horizontal_split_hover,
        present = present,
    }
}

// Assemble pane geometry facts with the default control-size scale when omitted.
splitter_geometry_context :: proc(
    mode: viewmodel.Ui_Layout_Mode,
    split_x, split_y: f32,
    window: viewmodel.Ui_Window_Metrics,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) ->
        Splitter_Geometry_Context {
    return {
        mode = mode,
        split_x = split_x,
        split_y = split_y,
        window = window,
        control_size_percent = control_size_percent,
    }
}

// Build centered visible and hit rectangles for one splitter axis.
splitter_geometry :: proc(
    axis: Splitter_Axis,
    ctx: Splitter_Geometry_Context) -> Splitter_Geometry {
    scale := theme.ui_control_size_scale(ctx.control_size_percent)
    visible_width := SPLITTER_VISIBLE_WIDTH * scale
    hit_width := SPLITTER_HIT_WIDTH * scale

    if axis == .Vertical {
        return {
            visible_rect = {
                x = ctx.split_x - visible_width * 0.5,
                y = 0,
                width = visible_width,
                height = f32(ctx.window.height),
            },
            hit_rect = {
                x = ctx.split_x - hit_width * 0.5,
                y = 0,
                width = hit_width,
                height = f32(ctx.window.height),
            },
        }
    }
    horizontal_width := ctx.split_x
    if ctx.mode == .Portrait {
        horizontal_width = f32(ctx.window.width)
    }
    return {
        visible_rect = {
            x = 0,
            y = ctx.split_y - visible_width * 0.5,
            width = horizontal_width,
            height = visible_width,
        },
        hit_rect = {
            x = 0,
            y = ctx.split_y - hit_width * 0.5,
            width = horizontal_width,
            height = hit_width,
        },
    }
}

// Select the nearest hovered splitter, preferring vertical on an exact tie.
splitter_hovered_axis :: proc(
    mouse: geometry.Vector2,
    ctx: Splitter_Geometry_Context) ->
    (Splitter_Axis, bool) {

    horizontal := splitter_geometry(.Horizontal, ctx)
    if ctx.mode == .Portrait {
        return .Horizontal, geometry.rectangle_contains(horizontal.hit_rect, mouse)
    }
    vertical := splitter_geometry(.Vertical, ctx)
    over_vertical := geometry.rectangle_contains(vertical.hit_rect, mouse)
    over_horizontal := geometry.rectangle_contains(horizontal.hit_rect, mouse)
    if over_vertical && over_horizontal {
        if abs(mouse.y - ctx.split_y) < abs(mouse.x - ctx.split_x) {
            return .Horizontal, true
        }
        return .Vertical, true
    }
    if over_vertical {
        return .Vertical, true
    }
    return .Horizontal, over_horizontal
}

//   Report whether GIF capture currently requires stable pane geometry.
splitters_locked_for_gif :: #force_inline proc(
    phase: capturemodel.Gif_Capture_Phase) -> bool {
    return phase == .Armed || phase == .Recording || phase == .Finalizing
}

//   Report whether scenario-driven splitter geometry may change now.
splitter_positions_are_mutable :: #force_inline proc(
    capture_view: capturemodel.Gif_Capture_View) -> bool {

    return !capture_view.requested &&
        !splitters_locked_for_gif(capture_view.phase)
}

//   Clamp one requested vertical split while preserving both horizontal pane minimums.
splitter_clamp_vertical :: #force_inline proc(
    value: f32, window_width: int) -> f32 {
    return uiregions.layout_clamp_split(value, f32(window_width),
        theme.WORLD_MIN_WIDTH, theme.RIGHT_PANEL_MIN_WIDTH)
}

//   Clamp one requested horizontal split while preserving both vertical pane minimums.
splitter_clamp_horizontal :: #force_inline proc(
    value: f32, window_height: int) -> f32 {
    return uiregions.layout_clamp_split(value, f32(window_height),
        theme.WORLD_MIN_HEIGHT, theme.BOTTOM_PANEL_MIN_HEIGHT)
}

//   Update normalized landscape split intent from current clamped pixels.
splitter_store_ratios :: proc(layout: ^viewmodel.Ui_Layout_State) {
    if layout^.current_layout_mode == .Portrait {
        if layout^.window.height > 0 {
            layout^.portrait.world_height_ratio =
                layout^.horizontal_split_y / f32(layout^.window.height)
        }
        return
    }
    if layout^.window.width > 0 {
        layout^.landscape.vertical_ratio =
            layout^.vertical_split_x / f32(layout^.window.width)
    }
    if layout^.window.height > 0 {
        layout^.landscape.horizontal_ratio =
            layout^.horizontal_split_y / f32(layout^.window.height)
    }
}

//   Report whether one splitter owns the shared UI press capture.
splitter_owns_press :: #force_inline proc(
    owner: viewmodel.Ui_Press_Owner_State, press_id: int) -> bool {

    return owner.active && owner.kind == .Splitter && owner.id == press_id
}

//   Move one hover fade toward its target without overshoot.
splitter_update_fade :: #force_inline proc(value, target, dt: f32) -> f32 {
    step := clamp(dt / SPLITTER_FADE_SECONDS, f32(0), f32(1))
    if value < target {
        return min(target, value + step)
    }
    return max(target, value - step)
}

//   Release splitter capture when geometry locks or the pointer is released.
splitter_release_capture :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    press_owner: ^viewmodel.Ui_Press_Owner_State) {
    if press_owner^.kind != .Splitter {
        return
    }
    press_owner^ = {}
    layout^.splitter_drag_offset = 0
}

//   Atomically apply scenario-requested splitter positions through ordinary UI policy.
set_splitter_positions :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    vertical, horizontal: f32,
    capture_view: capturemodel.Gif_Capture_View) -> bool {

    if !splitter_positions_are_mutable(capture_view) {
        return false
    }
    splitter_release_capture(layout, press_owner)
    vertical_value := layout^.vertical_split_x
    if layout^.current_layout_mode == .Landscape {
        vertical_value = splitter_clamp_vertical(
            vertical, layout^.window.width)
    }
    horizontal_value := splitter_clamp_horizontal(
        horizontal, layout^.window.height)
    prepared := splitter_preparation({
        layout = layout,
        values = {
            vertical = vertical_value,
            horizontal = horizontal_value,
            sources = {.Scenario},
        },
        control_size_percent = theme.CONTROL_SIZE_DEFAULT_PERCENT,
    })
    apply_splitter_preparation(layout, prepared)
    splitter_cancel_geometry_capture(layout)
    return true
}

//   Capture the hovered splitter when no other control owns the pointer press.
splitter_try_capture :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    mouse_input: input.Input_Frame,
    hovered_axis: Splitter_Axis,
    hovered: bool) {

    if !hovered || !uiwidgets.input_frame_left_pressed(mouse_input) ||
        press_owner^.active {
        return
    }
    press_id := SPLITTER_VERTICAL_PRESS_ID
    split_position := layout^.vertical_split_x
    mouse_position := mouse_input.mouse_position.x
    if hovered_axis == .Horizontal ||
        layout^.current_layout_mode == .Portrait {
        press_id = SPLITTER_HORIZONTAL_PRESS_ID
        split_position = layout^.horizontal_split_y
        mouse_position = mouse_input.mouse_position.y
    }
    press_owner^ = {
        active = true,
        kind = .Splitter,
        id = press_id,
    }
    layout^.splitter_drag_offset = split_position - mouse_position
}

//   Apply the active splitter drag while preserving all pane minimums.
splitter_apply_drag :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    mouse_input: input.Input_Frame,
    vertical, horizontal: ^f32) {

    if !uiwidgets.input_frame_left_down(mouse_input) {
        splitter_release_capture(layout, press_owner)
        return
    }
    if splitter_owns_press(press_owner^, SPLITTER_VERTICAL_PRESS_ID) {
        vertical^ = splitter_clamp_vertical(
            mouse_input.mouse_position.x + layout^.splitter_drag_offset,
            layout^.window.width)
    } else if splitter_owns_press(
        press_owner^, SPLITTER_HORIZONTAL_PRESS_ID) {
        horizontal^ = splitter_clamp_horizontal(
            mouse_input.mouse_position.y + layout^.splitter_drag_offset,
            layout^.window.height)
    }
}

// Resolve one portable cursor from current splitter hover and capture targets.
splitter_cursor :: proc(
    vertical_target, horizontal_target: f32) -> viewmodel.Ui_Cursor_Kind {
    if vertical_target > 0 {
        return .Resize_Ew
    }
    if horizontal_target > 0 {
        return .Resize_Ns
    }
    return .Default
}

// splitter_apply_semantic_axis resolves bounded keyboard changes for one axis.
splitter_apply_semantic_axis :: proc(
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    axis: Splitter_Axis,
    value, minimum, maximum: f32) -> f32 {
    if semantic_focus == nil {
        return value
    }
    id := splitter_semantic_id(axis)
    spec, valid := uiwidgets.range_float_spec(minimum, maximum, 8,
        max(f32(8), (maximum - minimum) / 10))
    if !valid {
        return value
    }
    result := value
    if sem.semantic_command_requested(semantic_focus, id, .Increment) {
        result = uiwidgets.range_float_step(result, 1, spec)
    }
    if sem.semantic_command_requested(semantic_focus, id, .Decrement) {
        result = uiwidgets.range_float_step(result, -1, spec)
    }
    if sem.semantic_command_requested(semantic_focus, id, .Set_Minimum) {
        result = spec.minimum
    }
    if sem.semantic_command_requested(semantic_focus, id, .Set_Maximum) {
        result = spec.maximum
    }
    for command in semantic_focus.commands[:semantic_focus.command_count] {
        if command.target == id && command.kind == .Set_Value {
            result = f32(command.numeric_value)
            sem.semantic_command_consumed(semantic_focus, command.accessibility.token)
        }
        if command.target == id && command.kind == .Page_Step {
            result = uiwidgets.range_float_step(result, f32(command.amount), spec, true)
        }
    }
    return result
}

// Prepare final splitter hit, clip, and visible geometry after interaction.
splitter_preparation :: proc(ctx: Splitter_Preparation_Input) -> Splitter_Preparation {
    layout := ctx.layout
    geometry_context := splitter_geometry_context(
        layout^.current_layout_mode,
        ctx.values.vertical, ctx.values.horizontal, layout^.window,
        ctx.control_size_percent)
    vertical := splitter_geometry(.Vertical, geometry_context)
    horizontal := splitter_geometry(.Horizontal, geometry_context)
    return {
        vertical = splitter_axis_preparation(
            layout, .Vertical, vertical, ctx.values.vertical, ctx.values.sources),
        horizontal = splitter_axis_preparation(
            layout, .Horizontal, horizontal, ctx.values.horizontal, ctx.values.sources),
        locked = ctx.locked,
    }
}

// splitter_resolve_values converges pointer and semantic axis changes.
splitter_resolve_values :: proc(ctx: Splitter_Update_Context) -> Splitter_Value_Result {
    layout := ctx.layout
    press_owner := ctx.press_owner
    semantic_focus := ctx.semantic_focus
    mouse_input := ctx.mouse_input
    result: Splitter_Value_Result = {
        vertical = layout^.vertical_split_x,
        horizontal = layout^.horizontal_split_y,
        sources = {},
    }
    if ctx.locked {
        splitter_release_capture(layout, press_owner)
        return result
    }
    splitter_try_capture(layout, press_owner, mouse_input, ctx.axis, ctx.hovered)
    if press_owner^.kind == .Splitter {
        splitter_apply_drag(layout, press_owner, mouse_input,
            &result.vertical, &result.horizontal)
    }
    pointer_changed := result.vertical != layout^.vertical_split_x ||
        result.horizontal != layout^.horizontal_split_y
    result.sources += uiwidgets.range_action_source(pointer_changed, .Pointer)
    before := result
    if layout^.current_layout_mode == .Landscape {
        result.vertical = splitter_apply_semantic_axis(semantic_focus, .Vertical,
            result.vertical, theme.WORLD_MIN_WIDTH, max(theme.WORLD_MIN_WIDTH,
                f32(layout^.window.width) - theme.RIGHT_PANEL_MIN_WIDTH))
    }
    result.horizontal = splitter_apply_semantic_axis(semantic_focus, .Horizontal,
        result.horizontal, theme.WORLD_MIN_HEIGHT, max(theme.WORLD_MIN_HEIGHT,
            f32(layout^.window.height) - theme.BOTTOM_PANEL_MIN_HEIGHT))
    semantic_changed := result.vertical != before.vertical ||
        result.horizontal != before.horizontal
    result.sources += uiwidgets.range_action_source(semantic_changed, .Semantic)
    return result
}

// splitter_update_feedback advances cursor and hover fades for both axes.
splitter_update_feedback :: proc(ctx: Splitter_Update_Context) ->
    viewmodel.Ui_Cursor_Kind {
    layout := ctx.layout
    press_owner := ctx.press_owner^
    vertical_target: f32
    horizontal_target: f32
    if !ctx.locked && ((ctx.hovered && ctx.axis == .Vertical) || splitter_owns_press(
        press_owner, SPLITTER_VERTICAL_PRESS_ID)) {
        vertical_target = 1
    }
    if !ctx.locked && ((ctx.hovered && ctx.axis == .Horizontal) || splitter_owns_press(
        press_owner, SPLITTER_HORIZONTAL_PRESS_ID)) {
        horizontal_target = 1
    }
    layout^.vertical_split_hover = splitter_update_fade(
        layout^.vertical_split_hover, vertical_target, ctx.dt)
    layout^.horizontal_split_hover = splitter_update_fade(
        layout^.horizontal_split_hover, horizontal_target, ctx.dt)
    return splitter_cursor(vertical_target, horizontal_target)
}

// Update splitter capture, positions, and hover fades before layout is prepared.
update_splitters :: proc(ctx: Splitter_Update_Context) -> Splitter_Preparation {
    layout := ctx.layout
    locked := splitters_locked_for_gif(ctx.capture_view.phase)
    axis, hovered := splitter_hovered_axis(
        uiwidgets.input_frame_mouse_position(ctx.mouse_input),
        splitter_geometry_context(
            layout^.current_layout_mode,
            layout^.vertical_split_x, layout^.horizontal_split_y,
            layout^.window, ctx.control_size_percent))
    update := ctx
    update.axis = axis
    update.hovered = hovered
    update.locked = locked
    values := splitter_resolve_values(update)
    cursor := splitter_update_feedback(update)
    prepared := splitter_preparation({
        layout = layout,
        locked = locked,
        values = values,
        control_size_percent = ctx.control_size_percent,
    })
    prepared.cursor = cursor
    return prepared
}

// apply_splitter_preparation commits prepared pane positions and ratio intent once.
apply_splitter_preparation :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    prepared: Splitter_Preparation) {
    if !prepared.vertical.changed && !prepared.horizontal.changed {
        return
    }
    layout^.vertical_split_x = prepared.vertical.value
    layout^.horizontal_split_y = prepared.horizontal.value
    splitter_store_ratios(layout)
}

// register_splitter_semantics publishes unlocked axis controls from prepared facts.
register_splitter_semantics :: proc(
    focus: ^viewmodel.Ui_Semantic_Focus_State,
    prepared: Splitter_Preparation) {
    if prepared.locked {
        return
    }
    axes: [2]struct {
        axis: Splitter_Axis,
        prepared: Splitter_Axis_Preparation,
        label: string,
    } = {
        {
            axis = .Vertical,
            prepared = prepared.vertical,
            label = "Resize left and right panes",
        },
        {
            axis = .Horizontal,
            prepared = prepared.horizontal,
            label = "Resize upper and lower panes",
        },
    }
    for entry, order in axes {
        if !entry.prepared.present {
            continue
        }
        _ = sem.semantic_register_control(focus, {
            id = splitter_semantic_id(entry.axis),
            role = .Slider,
            states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
            actions = {.Focus, .Increment, .Decrement, .Set_To_Bound, .Set_Value},
            region = .Pane_Layout,
            traversal_order = u32(order),
            bounds = entry.prepared.control_geometry.bounds,
            clip_bounds = entry.prepared.control_geometry.clip_bounds,
            numeric_range = {
                minimum = f64(entry.prepared.minimum),
                maximum = f64(entry.prepared.maximum),
                current = f64(entry.prepared.value),
                step = f64(entry.prepared.step),
                orientation = entry.prepared.orientation,
                present = true,
            },
            label = entry.label,
        })
    }
}

// draw_encoded_splitters encodes current splitter feedback without changing policy.
draw_encoded_splitters :: proc(
    encoder: ^native.Draw_Encoder,
    prepared: Splitter_Preparation) {
    if prepared.vertical.present && prepared.vertical.opacity > 0 {
        draw_color := SPLITTER_ACTIVE_COLOR
        draw_color.a = u8(255 * clamp(prepared.vertical.opacity, f32(0), f32(1)))
        _ = native.draw_encoder_rectangle(
            encoder, prepared.vertical.visible_rect, draw_color)
    }
    if prepared.horizontal.present && prepared.horizontal.opacity > 0 {
        draw_color := SPLITTER_ACTIVE_COLOR
        draw_color.a = u8(255 * clamp(prepared.horizontal.opacity, f32(0), f32(1)))
        _ = native.draw_encoder_rectangle(
            encoder, prepared.horizontal.visible_rect, draw_color)
    }
}
