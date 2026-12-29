package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import buildermodel "../../animation/builder"
import builderui "../ui/builder"
import julia "../../bridge/host"

// Admit one typed Builder control at the display-owner boundary.
handle_control_builder :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Control_Builder,
    }
    if state == nil || !builderui.is_builder_selected(state) {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Not_Selected
        return reply
    }
    if !builderui.builder_typed_controls_admissible(state) {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Modal
        return reply
    }
    return builder_control_dispatch(state, request, reply)
}

// Dispatch one validated Builder control to its focused action handler.
builder_control_dispatch :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    #partial switch request.builder_control_action {
    case .Select_Mode:
        return handle_builder_select_mode(state, request, reply)
    case .Arm_Tool:
        return handle_builder_arm_tool(state, request, reply)
    case .Set_Palette:
        return handle_builder_palette(state, request, reply)
    case .Set_Brush_Size:
        return handle_builder_brush(state, request, reply)
    case .Set_Visibility:
        return handle_builder_visibility(state, request, reply)
    case .Cancel_Gesture:
        return handle_builder_cancel_gesture(state, reply)
    case .Start_Recording:
        return handle_builder_start_recording(state, reply)
    case .Stop_Recording:
        return handle_builder_stop_recording(state, reply)
    }
    result := reply
    result.error = .Invalid_Argument
    result.detail = .Builder_Action_Invalid
    return result
}

// Cancel the active Builder gesture without mutating a recording take.
handle_builder_cancel_gesture :: proc(
    state: ^core.Euclid_General_State,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    builderui.builder_cancel_gesture(state)
    return reply
}

// Dispatch Start Recording through the Builder lifecycle owner.
handle_builder_start_recording :: proc(
    state: ^core.Euclid_General_State,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if julia.builder_start_recording(state) != julia.Builder_Status.Ok {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Action_Invalid
        return result
    }
    return reply
}

// Dispatch Stop Recording through the Builder lifecycle owner.
handle_builder_stop_recording :: proc(
    state: ^core.Euclid_General_State,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if julia.builder_stop_recording(state) != julia.Builder_Status.Ok {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Action_Invalid
        return result
    }
    return reply
}

// Apply typed Builder neutral or tool mode selection.
handle_builder_select_mode :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if request.builder_control_fields & {.Mode} == {} {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Field_Invalid
        return result
    }
    if request.builder_mode == .None {
        builderui.builder_apply_typed_select_mode(state)
        return reply
    }
    requested := buildermodel.Tool_Mode(request.builder_mode)
    builderui.builder_apply_typed_arm_tool(state, requested)
    return reply
}

// Arm exactly one Builder tool.
handle_builder_arm_tool :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if request.builder_control_fields & {.Tool} == {} ||
        request.builder_tool == .None {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Field_Invalid
        return result
    }
    builderui.builder_apply_typed_arm_tool(
        state, buildermodel.Tool_Mode(request.builder_tool))
    return reply
}

// Apply one bounded palette choice.
handle_builder_palette :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if request.builder_control_fields & {.Palette} == {} ||
        request.builder_palette > 3 {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Palette_Invalid
        return result
    }
    builderui.builder_apply_typed_palette(state, int(request.builder_palette))
    return reply
}

// Apply one bounded brush size.
handle_builder_brush :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if request.builder_control_fields & {.Brush_Size} == {} ||
        request.builder_brush_size < 1 ||
        request.builder_brush_size > 20 {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Brush_Size_Invalid
        return result
    }
    builderui.builder_apply_typed_brush_size(
        state, int(request.builder_brush_size))
    return reply
}

// Apply typed visibility to the selected shape.
handle_builder_visibility :: proc(
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    reply: protocol.Local_Reply) -> protocol.Local_Reply {
    if request.builder_control_fields & {.Visibility} == {} {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Field_Invalid
        return result
    }
    if !builderui.builder_apply_typed_visibility(
            state, request.builder_visibility) {
        result := reply
        result.error = .Invalid_Argument
        result.detail = .Builder_Action_Invalid
        return result
    }
    return reply
}

// Validate and admit one Builder board-pointer sample for next-frame consumption.
handle_builder_pointer :: proc(
    state: ^core.Euclid_General_State,
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Builder_Pointer,
    }
    if state == nil || !builderui.is_builder_selected(state) {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Not_Selected
        return reply
    }
    if !builderui.builder_typed_controls_admissible(state) {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Modal
        return reply
    }
    if !builder_pointer_request_valid(request) {
        reply.error = .Invalid_Argument
        reply.detail = builder_pointer_invalid_detail(request)
        return reply
    }
    if request.builder_pointer_action == .Cancel {
        builderui.builder_cancel_gesture(state)
        return reply
    }
    if !owner_admit_builder_pointer(owner, request, state) {
        reply.error = .Busy
        reply.detail = .Request_In_Flight
        return reply
    }
    return reply
}

// Validate one single-sample Builder pointer action and its payload.
builder_pointer_request_valid :: proc(request: protocol.Local_Request) -> bool {
    switch request.builder_pointer_action {
    case .Hover, .Press, .Hold, .Release:
        return request.builder_pointer_fields & {.From} != {} &&
            request.pointer_from_x >= -0.25 &&
            request.pointer_from_x <= 1.25 &&
            request.pointer_from_y >= -0.25 &&
            request.pointer_from_y <= 1.25
    case .Cancel:
        return request.builder_pointer_fields == {}
    case .Click:
        return request.builder_pointer_fields & {.From} != {} &&
            request.pointer_from_x >= -0.25 &&
            request.pointer_from_x <= 1.25 &&
            request.pointer_from_y >= -0.25 &&
            request.pointer_from_y <= 1.25 &&
            request.pointer_steps == 0
    case .Drag:
        return request.builder_pointer_fields & {.From, .To} != {} &&
            request.pointer_from_x >= -0.25 &&
            request.pointer_from_x <= 1.25 &&
            request.pointer_from_y >= -0.25 &&
            request.pointer_from_y <= 1.25 &&
            request.pointer_to_x >= -0.25 &&
            request.pointer_to_x <= 1.25 &&
            request.pointer_to_y >= -0.25 &&
            request.pointer_to_y <= 1.25 &&
            (request.pointer_steps >= 1 &&
                request.pointer_steps <= 32)
    }
    return false
}

// Resolve the owner rejection detail for an invalid pointer payload.
builder_pointer_invalid_detail :: proc(
    request: protocol.Local_Request) -> protocol.Error_Detail {
    switch request.builder_pointer_action {
    case .Click, .Drag:
        return .Pointer_Action_Invalid
    case .Cancel:
        return .Pointer_Action_Invalid
    case .Hover, .Press, .Hold, .Release:
        return .Pointer_Coordinates_Invalid
    }
    return .Pointer_Action_Invalid
}
