#+test
package uiwidgets

import geometry "../../../core/geometry"
import testing "core:testing"
import viewmodel "../model"
import uisemantics "../semantics"

// Verify bottom-to-top vertical position maps to 0 and 100.
@(test)
vertical_slider_maps_bottom_and_top :: proc(t: ^testing.T) {
    track: geometry.Rectangle = {
        x = 20,
        y = 30,
        width = 10,
        height = 100,
    }
    testing.expect_value(t, vertical_slider_ratio(track, 130), f32(0))
    testing.expect_value(t, vertical_slider_ratio(track, 30), f32(1))
    owner: viewmodel.Ui_Press_Owner_State
    owner.active = true
    owner.kind = .Slider
    owner.id = 2111
    bottom: Vertical_Integer_Slider_Params = {
        track = track,
        mouse_input = {
            mouse_position = {
                x = 25,
                y = 130,
            },
            mouse_down = {.Left},
        },
        press_owner = &owner,
        press_id = 2111,
        value = 50,
        min_value = 0,
        max_value = 100,
        drag_step = 1,
        key_wheel_step = 5,
    }
    testing.expect_value(t, vertical_slider_drag(bottom, true), 0)
    top := bottom
    top.mouse_input.mouse_position.y = 30
    testing.expect_value(t, vertical_slider_drag(top, true), 100)
}

// Verify hover wheel and semantic Increment use the separate 5% step.
@(test)
vertical_slider_wheel_and_semantic_steps_use_five_percent :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    id := uisemantics.semantic_control_id(.Animation_Control, 2111)
    semantic^.commands[0] = {
        target = id,
        kind = .Increment,
    }
    semantic^.command_count = 1
    params: Vertical_Integer_Slider_Params = {
        panel = {
            x = 0,
            y = 0,
            width = 100,
            height = 200,
        },
        track = {
            x = 20,
            y = 30,
            width = 10,
            height = 100,
        },
        mouse_input = {
            mouse_position = {
                x = 25,
                y = 80,
            },
            mouse_wheel_delta = 1,
        },
        press_owner = &owner,
        semantic_focus = semantic,
        press_id = 2111,
        label = "World zoom",
        value = 20,
        min_value = 0,
        max_value = 100,
        drag_step = 1,
        key_wheel_step = 5,
        enabled = true,
        semantic_domain = .Animation_Control,
        semantic_region = .Animation_Overlay,
        semantic_order = 1,
    }
    wheel_value := 20
    vertical_slider_apply_wheel(params, &wheel_value)
    testing.expect_value(t, wheel_value, 25)

    semantic_value := vertical_slider_apply_semantics(params, id, 20)
    testing.expect_value(t, semantic_value, 25)
}

// Verify disabled vertical ranges stay visible without mutating or enabling.
@(test)
vertical_slider_disabled_state_and_vertical_range :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    params: Vertical_Integer_Slider_Params = {
        panel = {
            x = 0,
            y = 0,
            width = 100,
            height = 200,
        },
        track = {
            x = 20,
            y = 30,
            width = 10,
            height = 100,
        },
        mouse_input = {
            mouse_position = {
                x = 25,
                y = 80,
            },
            mouse_wheel_delta = 1,
            mouse_pressed = {.Left},
        },
        press_owner = &owner,
        semantic_focus = semantic,
        press_id = 2111,
        label = "World zoom",
        value = 40,
        min_value = 0,
        max_value = 100,
        drag_step = 1,
        key_wheel_step = 5,
        enabled = false,
        semantic_domain = .Animation_Control,
        semantic_region = .Animation_Overlay,
        semantic_order = 1,
    }
    result := prepare_vertical_integer_slider(params, true)
    testing.expect_value(t, result.value, 40)
    testing.expect(t, !result.changed)
    snapshot := uisemantics.semantic_staging_snapshot(semantic)
    id := uisemantics.semantic_control_id(.Animation_Control, 2111)
    node := snapshot^.nodes[uisemantics.semantic_node_index(snapshot, id)]
    testing.expect(t, .Visible in node.states)
    testing.expect(t, .Enabled not_in node.states)
    testing.expect_value(t, node.numeric_range.orientation,
        viewmodel.Ui_Range_Orientation.Vertical)
}
