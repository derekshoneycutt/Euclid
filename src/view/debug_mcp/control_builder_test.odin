#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import bridgemodel "../../bridge/model"
import buildermodel "../../animation/builder"
import viewmodel "../ui/model"
import animation_model "../../core/animation"
import juliahost "../../bridge/host"

import "core:testing"

// Build a selected Builder state with an interactive surface.
control_builder_fixture :: proc(
    state: ^core.Euclid_General_State) -> ^bridgemodel.Euclid_Julia_Interface {
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    builder_node := new(
        bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    builder_node.name = "Builder"
    builder_node.node_kind = .Builder
    interface.selected_animation = builder_node
    state.julia_interface = interface
    state.ui_runtime.presentation.visible = true
    return interface
}

// Typed controls admit through Builder UI and preserve exact palette/brush values.
@(test)
control_builder_typed_controls_round_trip :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := control_builder_fixture(state)
    defer free(interface.selected_animation)
    defer free(interface)

    arm: protocol.Local_Request = {
        builder_control_action = .Arm_Tool,
        builder_control_fields = {.Tool},
        builder_tool = .Line,
    }

    reply := handle_control_builder(state, arm)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.tool, buildermodel.Tool_Mode.Line)
    reply = handle_control_builder(state, arm)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.tool, buildermodel.Tool_Mode.Line)

    palette: protocol.Local_Request = {
        builder_control_action = .Set_Palette,
        builder_control_fields = {.Palette},
        builder_palette = 0,
    }
    reply = handle_control_builder(state, palette)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.palette_index, 0)

    brush: protocol.Local_Request = {
        builder_control_action = .Set_Brush_Size,
        builder_control_fields = {.Brush_Size},
        builder_brush_size = 20,
    }
    reply = handle_control_builder(state, brush)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.brush_size, f32(20))
}

// Verify MCP recording start and stop dispatch through the Builder lifecycle.
@(test)
control_builder_recording_lifecycle_round_trip :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := control_builder_fixture(state)
    defer free(interface.selected_animation)
    defer free(interface)
    testing.expect(t, animation_model.animation_memory_init(
        &state.animation_memory))
    defer animation_model.animation_memory_destroy(&state.animation_memory)
    testing.expect_value(t, animation_model.animation_memory_begin_generation(
        &state.animation_memory, 51),
        animation_model.Animation_Memory_Status.Ok)
    testing.expect_value(t, juliahost.builder_begin(state),
        juliahost.Builder_Status.Ok)

    start: protocol.Local_Request = {
        builder_control_action = .Start_Recording,
    }
    reply := handle_control_builder(state, start)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.recording_phase,
        buildermodel.Recording_Phase.Recording)

    stop: protocol.Local_Request = {
        builder_control_action = .Stop_Recording,
    }
    reply = handle_control_builder(state, stop)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect_value(t, state.builder.recording_phase,
        buildermodel.Recording_Phase.Idle)
}

// Dirty style drafts defer navigation and cancellation remains a local gesture action.
@(test)
control_builder_dirty_draft_and_cancel :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := control_builder_fixture(state)
    defer free(interface.selected_animation)
    defer free(interface)

    state.builder.style_draft_color_dirty = true
    state.builder.gesture_active = true
    state.builder.placement_phase = .Held
    select_mode: protocol.Local_Request = {
        builder_control_action = .Select_Mode,
        builder_control_fields = {.Mode},
        builder_mode = .None,
    }
    reply := handle_control_builder(state, select_mode)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect(t,
        state.ui_runtime.builder.pending_action ==
            viewmodel.Ui_Builder_Pending_Action.Clear_Selection)

    cancel: protocol.Local_Request = {
        builder_control_action = .Cancel_Gesture,
    }
    reply = handle_control_builder(state, cancel)
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    testing.expect(t, !state.builder.gesture_active)
}
