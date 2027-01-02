package uiwidgets

import view_font "../../font"
import geometry "../../../core/geometry"
import fmt "core:fmt"
import viewmodel "../model"
import input "../../input"
import theme "../theme"
import uisemantics "../semantics"

//   Inputs for one reusable integer slider control: placement, pointer input,
//   shared UI/press state, label, value cell, and the allowed range, grouped so
//   the draw call passes one coherent value.
Integer_Slider_Params :: struct {
    panel: geometry.Rectangle,
    row_y: f32,
    mouse_input: input.Input_Frame,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    press_id: int,
    label: string,
    value: int,
    min_value: int,
    max_value: int,
    step: int,
    value_suffix: string,
    text_size_percent: int,
    control_size_percent: int,
    font: view_font.Font_Face,
    font_resolver: view_font.Font_Resolver,
    semantic_domain: viewmodel.Ui_Node_Domain,
    semantic_order: u32,
}

//   Prepared interaction and geometry for one integer slider draw.
Integer_Slider_Result :: struct {
    value: int,
    minimum: int,
    maximum: int,
    step: int,
    changed: bool,
    sources: viewmodel.Ui_Control_Action_Source,
    orientation: viewmodel.Ui_Range_Orientation,
    control_geometry: viewmodel.Ui_Control_Geometry,
    track: geometry.Rectangle,
    knob: geometry.Rectangle,
}

//   Value range and drag inputs for one slider drag update.
Slider_Drag_Input :: struct {
    min_value: int,
    max_value: int,
    denom: int,
    step: int,
    mouse_input: input.Input_Frame,
    track: geometry.Rectangle,
}

// Slider_Value_Result carries resolved pointer value and capture state.
Slider_Value_Result :: struct {
    value: int,
    owns_press: bool,
    changed: bool,
}

// slider_step returns the configured positive increment or the existing unit default.
slider_step :: #force_inline proc(params: Integer_Slider_Params) -> int {
    return max(1, params.step)
}

// slider_snap_value aligns a value to the nearest step from the minimum bound.
slider_snap_value :: #force_inline proc(
    value, minimum, maximum, step: int) -> int {
    offset := clamp(value, minimum, maximum) - minimum
    snapped := minimum + ((offset + step / 2) / step) * step
    return min(maximum, snapped)
}

// Build knob geometry from track bounds and normalized ratio.
build_slider_knob :: proc(
    slider_track: geometry.Rectangle,
    ratio: f32, scale := f32(1)) -> (f32, geometry.Rectangle) {
    knob_width := theme.SETTINGS_KNOB_WIDTH * scale
    knob_pad_y := theme.SETTINGS_KNOB_PAD_Y * scale
    knob_center_x := slider_track.x + ratio * slider_track.width
    knob: geometry.Rectangle = {
        x = knob_center_x - knob_width * 0.5,
        y = slider_track.y - knob_pad_y,
        width = knob_width,
        height = slider_track.height + knob_pad_y * 2,
    }
    return knob_center_x, knob
}

// Resolve the vertical gap needed to keep a slider below its row label.
slider_track_top_offset :: #force_inline proc(
    text_size_percent: int,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> f32 {
    control_scale := theme.ui_control_size_scale(control_size_percent)
    return max(theme.SETTINGS_TRACK_TOP_OFFSET * control_scale,
        theme.ui_font_size(text_size_percent) + 6)
}

//   Build the slider track rectangle for one settings row.
slider_track_rect :: #force_inline proc(
    panel: geometry.Rectangle, row_y: f32,
    text_size_percent := 100,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> geometry.Rectangle {
    scale := theme.ui_control_size_scale(control_size_percent)
    inset := theme.SETTINGS_PANEL_INSET * scale
    return geometry.Rectangle{
        x = panel.x + inset,
        y = row_y + slider_track_top_offset(text_size_percent, control_size_percent),
        width = panel.width - inset * 2,
        height = theme.SETTINGS_TRACK_HEIGHT * scale,
    }
}

//   Build the expanded hit area around a slider track.
slider_hit_rect :: #force_inline proc(
    track: geometry.Rectangle,
    scale := f32(1)) -> geometry.Rectangle {
    hit_pad_y := theme.SETTINGS_TRACK_HIT_PAD_Y * scale
    return geometry.Rectangle{
        x = track.x,
        y = track.y - hit_pad_y,
        width = track.width,
        height = track.height + hit_pad_y * 2,
    }
}

//   Apply one wheel-step value change when the pointer is over the slider hit area.
slider_apply_wheel_step :: proc(
    clamped: ^int, params: Integer_Slider_Params,
    step: int, hit: geometry.Rectangle) {

    if !geometry.rectangle_contains(
        hit, geometry.Vector2(input_frame_mouse_position(params.mouse_input))) {
        return
    }

    wheel := params.mouse_input.mouse_wheel_delta
    if wheel == 0 {
        return
    }

    delta := step
    if wheel < 0 {
        delta = -step
    }
    clamped^ = clamp(clamped^ + delta, params.min_value, params.max_value)
}

//   Return whether this slider currently owns the shared global press state.
slider_owns_press :: #force_inline proc(
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    press_id: int) -> bool {

    return press_owner^.active &&
        press_owner^.kind == .Slider &&
        press_owner^.id == press_id
}

//   Capture shared press ownership for this slider if no control currently owns it.
slider_try_capture_press :: proc(
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    mouse_input: input.Input_Frame,
    press_id: int,
    hovered_hit: bool,
    owns_press: ^bool) {

    if press_owner^.active ||
        !input_frame_left_pressed(mouse_input) || !hovered_hit {
        return
    }

    press_owner^.active = true
    press_owner^.kind = .Slider
    press_owner^.id = press_id
    owns_press^ = true
}

//   Release shared press ownership when the current mouse hold ends.
slider_release_if_needed :: proc(
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    mouse_input: input.Input_Frame,
    owns_press: ^bool) {

    if !owns_press^ || input_frame_left_down(mouse_input) {
        return
    }

    press_owner^.active = false
    press_owner^.kind = .None
    press_owner^.id = -1
    owns_press^ = false
}

//   Apply drag position to compute slider value while this slider owns press.
slider_apply_drag_value :: proc(
    clamped: ^int,
    input: Slider_Drag_Input,
    owns_press: bool) {

    if !owns_press || !input_frame_left_down(input.mouse_input) ||
        input.track.width <= 0 {
        return
    }

    t := clamp((input.mouse_input.mouse_position.x - input.track.x) /
        input.track.width,
        0, 1)
    value := input.min_value + int(t * f32(input.denom) + 0.5)
    clamped^ = slider_snap_value(
        value, input.min_value, input.max_value, input.step)
}

//   Compute the clamped slider value after wheel/press/drag interaction.
//
// Returns:
//   - clamped: The resolved value.
//   - owns_press: true while this slider owns the press.
slider_resolve_value :: proc(
    params: Integer_Slider_Params,
    track: geometry.Rectangle,
    hit: geometry.Rectangle) -> Slider_Value_Result {

    step := slider_step(params)
    spec := range_integer_spec(params.min_value, params.max_value, step,
        max(step, ((params.max_value - params.min_value) / 10 / step) * step))
    clamped := slider_snap_value(
        params.value, spec.minimum, spec.maximum, step)
    before_pointer := clamped
    denom := max(1, params.max_value - params.min_value)

    slider_apply_wheel_step(&clamped, params, step, hit)

    hovered_hit := geometry.rectangle_contains(
        hit, geometry.Vector2(input_frame_mouse_position(params.mouse_input)))
    owns_press := slider_owns_press(params.press_owner, params.press_id)
    slider_try_capture_press(params.press_owner, params.mouse_input, params.press_id,
        hovered_hit, &owns_press)
    slider_release_if_needed(params.press_owner, params.mouse_input, &owns_press)
    slider_apply_drag_value(&clamped, {
        min_value = params.min_value,
        max_value = params.max_value,
        denom = denom,
        step = step,
        mouse_input = params.mouse_input,
        track = track,
    }, owns_press)
    return {
        value = clamped,
        owns_press = owns_press,
        changed = clamped != before_pointer,
    }
}

// slider_apply_semantic_commands applies bounded keyboard adjustments.
slider_apply_semantic_commands :: proc(
    params: Integer_Slider_Params,
    id: viewmodel.Ui_Node_Id,
    value: int) -> int {
    result := value
    focus := params.semantic_focus
    step := slider_step(params)
    if uisemantics.semantic_command_requested(focus, id, .Increment) {
        result += step
    }
    if uisemantics.semantic_command_requested(focus, id, .Decrement) {
        result -= step
    }
    if uisemantics.semantic_command_requested(focus, id, .Set_Minimum) {
        result = params.min_value
    }
    if uisemantics.semantic_command_requested(focus, id, .Set_Maximum) {
        result = params.max_value
    }
    for command in focus.commands[:focus.command_count] {
        if command.target == id && command.kind == .Set_Value {
            result = int(command.numeric_value)
            uisemantics.semantic_command_consumed(focus, command.accessibility.token)
        }
    }
    page_step := max(step,
        ((params.max_value - params.min_value) / 10 / step) * step)
    for command in focus.commands[:focus.command_count] {
        if command.target == id && command.kind == .Page_Step {
            result += page_step * int(command.amount)
        }
    }
    return slider_snap_value(result, params.min_value, params.max_value, step)
}

// Build authoritative slider hit, clip, track, and knob geometry.
slider_result :: proc(
    params: Integer_Slider_Params, track, hit: geometry.Rectangle,
    value: int, sources: viewmodel.Ui_Control_Action_Source) ->
    Integer_Slider_Result {
    step := slider_step(params)
    spec := range_integer_spec(params.min_value, params.max_value, step,
        max(step, ((params.max_value - params.min_value) / 10 / step) * step))
    ratio := range_integer_normalized(value, spec)
    scale := theme.ui_control_size_scale(params.control_size_percent)
    _, knob := build_slider_knob(track, ratio, scale)
    return {
        value = value,
        minimum = spec.minimum,
        maximum = spec.maximum,
        step = spec.step,
        changed = value != params.value,
        sources = sources,
        orientation = .Horizontal,
        control_geometry = {
            bounds = geometry.Rectangle(hit),
            clip_bounds = geometry.Rectangle(params.panel),
        },
        track = track,
        knob = knob,
    }
}

//   Resolve one integer slider update without issuing drawing commands.
update_settings_integer_slider :: proc(
    params: Integer_Slider_Params) -> Integer_Slider_Result {
    track := slider_track_rect(
        params.panel, params.row_y, params.text_size_percent,
        params.control_size_percent)
    scale := theme.ui_control_size_scale(params.control_size_percent)
    hit := slider_hit_rect(track, scale)

    pointer := slider_resolve_value(params, track, hit)
    clamped := pointer.value
    sources := range_action_source(pointer.changed, .Pointer)
    if params.semantic_domain != .None {
        id := uisemantics.semantic_control_id(params.semantic_domain, params.press_id)
        before_semantic := clamped
        clamped = slider_apply_semantic_commands(params, id, clamped)
        sources += range_action_source(clamped != before_semantic, .Semantic)
        result := slider_result(params, track, hit, clamped, sources)
        _ = uisemantics.semantic_register_control(params.semantic_focus, {
            id = id,
            role = .Slider,
            states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
            actions = {.Focus, .Increment, .Decrement, .Set_To_Bound, .Set_Value},
            region = .Accordion_Content,
            traversal_order = params.semantic_order,
            bounds = result.control_geometry.bounds,
            clip_bounds = result.control_geometry.clip_bounds,
            numeric_range = {
                minimum = f64(result.minimum),
                maximum = f64(result.maximum),
                current = f64(result.value),
                step = f64(result.step),
                orientation = result.orientation,
                present = true,
            },
            label = params.label,
            value = fmt.tprintf("%d%s", clamped, params.value_suffix),
        })
        if pointer.owns_press {
            _ = uisemantics.semantic_request_pointer_focus(
                params.semantic_focus, id)
        }
        return result
    }
    return slider_result(params, track, hit, clamped, sources)
}

// prepare_integer_slider preserves full-size geometry without mutating visual-only panels.
prepare_integer_slider :: proc(
    params: Integer_Slider_Params, interactive: bool) -> Integer_Slider_Result {
    if interactive {
        return update_settings_integer_slider(params)
    }
    track := slider_track_rect(
        params.panel, params.row_y, params.text_size_percent,
        params.control_size_percent)
    scale := theme.ui_control_size_scale(params.control_size_percent)
    return slider_result(params, track, slider_hit_rect(track, scale),
        slider_snap_value(params.value, params.min_value, params.max_value,
            slider_step(params)), {})
}
