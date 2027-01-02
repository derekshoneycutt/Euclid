package uiwidgets

import fmt "core:fmt"
import geometry "../../../core/geometry"
import input "../../input"
import viewmodel "../model"
import uisemantics "../semantics"
import theme "../theme"
import native "../../native"

// Vertical_Integer_Slider_Params describes one reusable 0-to-100 world zoom slider.
Vertical_Integer_Slider_Params :: struct {
    panel: geometry.Rectangle,
    track: geometry.Rectangle,
    mouse_input: input.Input_Frame,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    press_id: int,
    label: string,
    value: int,
    min_value: int,
    max_value: int,
    drag_step: int,
    key_wheel_step: int,
    value_suffix: string,
    control_size_percent: int,
    enabled: bool,
    semantic_domain: viewmodel.Ui_Node_Domain,
    semantic_region: viewmodel.Ui_Focus_Region,
    semantic_order: u32,
}

// Vertical_Integer_Slider_Result exposes interaction and geometry for one frame.
Vertical_Integer_Slider_Result :: struct {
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

// vertical_slider_snap aligns a vertical value to the configured drag step.
vertical_slider_snap :: proc(value, minimum, maximum, step: int) -> int {
    spec := range_integer_spec(minimum, maximum, max(1, step), max(1, step))
    offset := range_integer_clamp(value, spec) - spec.minimum
    snapped := spec.minimum + ((offset + spec.step/2)/spec.step)*spec.step
    return range_integer_clamp(min(snapped, spec.maximum), spec)
}

// vertical_slider_ratio returns bottom-zero, top-max normalized position.
vertical_slider_ratio :: proc(
    track: geometry.Rectangle,
    mouse_y: f32) -> f32 {
    if track.height <= 0 {
        return 0
    }
    return clamp(1-(mouse_y-track.y)/track.height, f32(0), f32(1))
}

// vertical_slider_drag maps pointer position to a snapped bounded value.
vertical_slider_drag :: proc(
    params: Vertical_Integer_Slider_Params,
    owns_press: bool) -> int {
    if !owns_press || !input_frame_left_down(params.mouse_input) ||
        params.track.height <= 0 {
        return params.value
    }
    ratio := vertical_slider_ratio(params.track, params.mouse_input.mouse_position.y)
    spec := range_integer_spec(params.min_value, params.max_value,
        max(1, params.drag_step), max(1, params.key_wheel_step))
    value := range_integer_from_normalized(ratio, spec)
    return vertical_slider_snap(value, spec.minimum, spec.maximum, spec.step)
}

// vertical_slider_owns_press reports shared Slider ownership for this control.
vertical_slider_owns_press :: proc(
    params: Vertical_Integer_Slider_Params) -> bool {
    return params.press_owner^.active &&
        params.press_owner^.kind == .Slider &&
        params.press_owner^.id == params.press_id
}

// vertical_slider_try_capture acquires shared press ownership from the track.
vertical_slider_try_capture :: proc(
    params: Vertical_Integer_Slider_Params,
    hovered: bool,
    owns_press: ^bool) {
    if params.press_owner^.active ||
        !input_frame_left_pressed(params.mouse_input) || !hovered {
        return
    }
    params.press_owner^.active = true
    params.press_owner^.kind = .Slider
    params.press_owner^.id = params.press_id
    owns_press^ = true
}

// vertical_slider_release releases a press hold only after left-button release.
vertical_slider_release :: proc(
    params: Vertical_Integer_Slider_Params,
    owns_press: ^bool) {
    if !owns_press^ || input_frame_left_down(params.mouse_input) {
        return
    }
    params.press_owner^.active = false
    params.press_owner^.kind = .None
    params.press_owner^.id = -1
    owns_press^ = false
}

// vertical_slider_apply_wheel applies the separate key/wheel step to hover.
vertical_slider_apply_wheel :: proc(
    params: Vertical_Integer_Slider_Params,
    value: ^int) {
    hit := params.track
    hit.y -= theme.SETTINGS_TRACK_HIT_PAD_Y *
        theme.ui_control_size_scale(params.control_size_percent)
    hit.height += 2*theme.SETTINGS_TRACK_HIT_PAD_Y *
        theme.ui_control_size_scale(params.control_size_percent)
    if !geometry.rectangle_contains(hit, input_frame_mouse_position(params.mouse_input)) {
        return
    }
    wheel := params.mouse_input.mouse_wheel_delta
    if wheel == 0 {
        return
    }
    step := max(1, params.key_wheel_step)
    value^ = clamp(
        value^ + (step if wheel > 0 else -step), params.min_value, params.max_value)
}

// vertical_slider_apply_semantics applies bounded range commands.
vertical_slider_apply_semantics :: proc(
    params: Vertical_Integer_Slider_Params,
    id: viewmodel.Ui_Node_Id,
    value: int) -> int {
    result := value
    step := max(1, params.key_wheel_step)
    focus := params.semantic_focus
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
    return vertical_slider_snap(
        result, params.min_value, params.max_value, max(1, params.drag_step))
}

// vertical_slider_result builds fixed value, geometry, and range presentation.
vertical_slider_result :: proc(
    params: Vertical_Integer_Slider_Params,
    value: int,
    sources: viewmodel.Ui_Control_Action_Source) -> Vertical_Integer_Slider_Result {
    spec := range_integer_spec(params.min_value, params.max_value,
        max(1, params.drag_step), max(1, params.key_wheel_step))
    ratio := range_integer_normalized(value, spec)
    scale := theme.ui_control_size_scale(params.control_size_percent)
    knob_width := theme.SETTINGS_KNOB_WIDTH*scale
    knob_height := theme.SETTINGS_KNOB_WIDTH*scale
    knob: geometry.Rectangle = {
        x = params.track.x + params.track.width*0.5 - knob_width*0.5,
        y = params.track.y + params.track.height*(1-ratio) - knob_height*0.5,
        width = knob_width,
        height = knob_height,
    }
    return {
        value = value,
        minimum = spec.minimum,
        maximum = spec.maximum,
        step = spec.step,
        changed = value != params.value,
        sources = sources,
        orientation = .Vertical,
        control_geometry = {
            bounds = params.track,
            clip_bounds = params.panel,
        },
        track = params.track,
        knob = knob,
    }
}

// vertical_slider_register_control publishes one prepared vertical range node.
vertical_slider_register_control :: proc(
    params: Vertical_Integer_Slider_Params,
    result: Vertical_Integer_Slider_Result,
    enabled: bool,
    owns_press: bool) {
    if params.semantic_domain == .None || params.semantic_focus == nil {
        return
    }
    id := uisemantics.semantic_control_id(params.semantic_domain, params.press_id)
    states: viewmodel.Ui_Node_State = {.Visible}
    if enabled {
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop}
    }
    _ = uisemantics.semantic_register_control(params.semantic_focus, {
        id = id,
        role = .Slider,
        states = states,
        actions = {.Focus, .Increment, .Decrement, .Set_To_Bound, .Set_Value},
        region = params.semantic_region,
        traversal_order = params.semantic_order,
        bounds = result.control_geometry.bounds,
        clip_bounds = result.control_geometry.clip_bounds,
        numeric_range = {
            minimum = f64(result.minimum),
            maximum = f64(result.maximum),
            current = f64(result.value),
            step = f64(params.key_wheel_step),
            orientation = .Vertical,
            present = true,
        },
        label = params.label,
        value = fmt.tprintf("%d%s", result.value, params.value_suffix),
    })
    if owns_press {
        _ = uisemantics.semantic_request_pointer_focus(params.semantic_focus, id)
    }
}

// prepare_vertical_integer_slider resolves pointer and semantic range actions.
prepare_vertical_integer_slider :: proc(
    params: Vertical_Integer_Slider_Params,
    interactive: bool) -> Vertical_Integer_Slider_Result {
    value := vertical_slider_snap(
        params.value, params.min_value, params.max_value,
        max(1, params.drag_step))
    if !interactive || !params.enabled {
        result := vertical_slider_result(params, value, {})
        vertical_slider_register_control(params, result, false, false)
        return result
    }
    before_pointer := value
    hovered := geometry.rectangle_contains(
        params.track, input_frame_mouse_position(params.mouse_input))
    owns_press := vertical_slider_owns_press(params)
    vertical_slider_try_capture(params, hovered, &owns_press)
    vertical_slider_apply_wheel(params, &value)
    value = vertical_slider_drag(params, owns_press)
    vertical_slider_release(params, &owns_press)
    sources := range_action_source(value != before_pointer, .Pointer)
    before_semantic := value
    if params.semantic_domain != .None && params.semantic_focus != nil {
        id := uisemantics.semantic_control_id(params.semantic_domain, params.press_id)
        value = vertical_slider_apply_semantics(params, id, value)
    }
    sources += range_action_source(value != before_semantic, .Semantic)
    result := vertical_slider_result(params, value, sources)
    vertical_slider_register_control(params, result, true, owns_press)
    return result
}

// draw_encoded_vertical_slider paints track, active fill, knob, and border.
draw_encoded_vertical_slider :: proc(
    encoder: ^native.Draw_Encoder,
    prepared: Vertical_Integer_Slider_Result,
    enabled: bool,
    control_size_percent: int) {
    scale := theme.ui_control_size_scale(control_size_percent)
    track_color := theme.UI_COMPONENT_BACKGROUND_COLOR
    knob_color := theme.draw_color(encoder, .Text)
    border_color := theme.draw_color(encoder, .Control_Border)
    if !enabled {
        knob_color = theme.draw_color(encoder, .Disabled_Text)
    }
    _ = native.draw_encoder_rectangle(encoder, prepared.track, track_color)
    ratio := f32(prepared.value-prepared.minimum) /
        f32(max(1, prepared.maximum-prepared.minimum))
    active_height := prepared.track.height*clamp(ratio, f32(0), f32(1))
    active: geometry.Rectangle = {
        x = prepared.track.x,
        y = prepared.track.y + prepared.track.height-active_height,
        width = prepared.track.width,
        height = active_height,
    }
    _ = native.draw_encoder_rectangle(encoder, active, knob_color)
    _ = native.draw_encoder_rectangle(encoder, prepared.knob, knob_color)
    _ = native.draw_encoder_rectangle_outline(encoder, prepared.knob, scale, border_color)
}
