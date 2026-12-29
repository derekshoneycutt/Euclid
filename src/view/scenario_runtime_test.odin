package view

import transport "../bridge/transport"

import bridgemodel "../bridge/model"
import presentation_model "../bridge/presentation"
import julia "../bridge/host"
import core "../core"
import geometry "../core/geometry"
import capture "../evidence/capture"
import diagnostics "../diagnostics"
import artifact "../evidence/artifact"
import scenario "../evidence/scenario"
import evidence_session "../evidence/session"
import evidence_trace "../evidence/trace"
import particlemodel "../particles/model"
import buildermodel "../animation/builder"
import input "input"
import setting_model "../settings"
import log "core:log"
import os "core:os"
import strings "core:strings"
import runtime "base:runtime"
import testing "core:testing"
import preferencesmodel "preferences/model"
import viewmodel "ui/model"
import uilibrary "ui/library"
import uisemantics "ui/semantics"
import viewscenario "scenario"
import viewsimulation "simulation"
import inspectionview "inspection"
import uiaccordion "ui/layout/accordion"
import uianimation "ui/animation"
import uuid "core:encoding/uuid"

// Prepare one minimal indexed tree node for scenario rejection fixtures.
scenario_runtime_test_add_tree_item :: proc(
    state: ^core.Euclid_General_State,
    item: viewmodel.Ui_Tree_Item) -> bool {
    projection := &state^.ui_runtime.library.tree.projection
    if !viewmodel.ui_tree_projection_init(projection) {
        return false
    }
    if viewmodel.ui_tree_projection_add_node(projection, item, "") ==
        viewmodel.UI_TREE_NO_ITEM {
        return false
    }
    projection^.valid = true
    return true
}

// Verify swap sampling freezes test input time without allowing time to run backwards on resume.
@(test)
scenario_reorder_sampling_is_bounded_and_monotonic :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    testing.expect(t, !viewscenario.scenario_reorder_sample(&runtime, "middle"))
    state^.ui_runtime.library.actions.reorder = {
        active = true,
        start_seconds = 10,
    }
    testing.expect(t, !viewscenario.scenario_reorder_sample(&runtime, "unknown"))
    testing.expect(t, viewscenario.scenario_reorder_sample(&runtime, "start"))
    frame := viewscenario.scenario_pointer_frame(&runtime, {
        sample_time_seconds = 20,
    })
    testing.expect_value(t, frame.sample_time_seconds, f64(10))
    testing.expect(t, viewscenario.scenario_reorder_sample(&runtime, "middle"))
    testing.expect(t, !viewscenario.scenario_reorder_sample(&runtime, "start"))
    testing.expect(t, viewscenario.scenario_reorder_sample(&runtime, "resume"))
    frame = viewscenario.scenario_pointer_frame(&runtime, {
        sample_time_seconds = 10,
    })
    testing.expect_value(t, frame.sample_time_seconds,
        10 + uiaccordion.INTERFACE_TRANSITION_SECONDS * 0.5)
    frame = viewscenario.scenario_pointer_frame(&runtime, {
        sample_time_seconds = 20,
    })
    testing.expect_value(t, frame.sample_time_seconds, f64(20))
}

// Consume synthetic pointer edges once while preserving held state between display frames.
@(test)
scenario_favorites_pointer_edges_are_one_shot :: proc(t: ^testing.T) {
    runtime: viewscenario.Scenario_Runtime
    testing.expect(t,
        !viewscenario.scenario_favorites_pointer(&runtime, {}, "press"))
    bounds: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }
    testing.expect(t,
        !viewscenario.scenario_favorites_pointer(&runtime, bounds, "unknown"))
    testing.expect(t,
        viewscenario.scenario_favorites_pointer(&runtime, bounds, "press"))
    first := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect_value(t, first.mouse_position.x, f32(25))
    testing.expect_value(t, first.mouse_position.y, f32(40))
    testing.expect(t, .Left in first.mouse_pressed && .Left in first.mouse_down)
    held := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t, .Left not_in held.mouse_pressed && .Left in held.mouse_down)
    testing.expect(t,
        viewscenario.scenario_favorites_pointer(&runtime, bounds, "release"))
    released := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t,
        .Left in released.mouse_released && .Left not_in released.mouse_down)
    settled := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t, .Left not_in settled.mouse_released)
}

// Scenario Builder pointer injection preserves press/hold/release and wheel edges.
@(test)
scenario_builder_pointer_uses_ordinary_frame_input :: proc(t: ^testing.T) {
    runtime: viewscenario.Scenario_Runtime
    command: scenario.Command = {
        kind = .Builder_Pointer,
        builder_pointer = {
            position = {410, 330},
            action = .Press,
        },
    }
    handled, accepted := viewscenario.scenario_issue_builder_action(
        &runtime, &command)
    testing.expect(t, handled && accepted)
    pressed := viewscenario.scenario_pointer_frame(&runtime, {
        window_focused = false,
    })
    testing.expect(t, pressed.window_focused)
    testing.expect_value(t, pressed.mouse_position.x, f32(410))
    testing.expect_value(t, pressed.mouse_position.y, f32(330))
    testing.expect(t, .Left in pressed.mouse_pressed && .Left in pressed.mouse_down)

    command.builder_pointer.action = .Hold
    _, accepted = viewscenario.scenario_issue_builder_action(&runtime, &command)
    held := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t, accepted && .Left in held.mouse_down)
    testing.expect(t, .Left not_in held.mouse_pressed)

    command.builder_pointer.action = .Wheel_Down
    _, accepted = viewscenario.scenario_issue_builder_action(&runtime, &command)
    wheeled := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t, accepted)
    testing.expect_value(t, wheeled.mouse_wheel_delta, f32(-1))
    testing.expect(t, .Left in wheeled.mouse_down)

    command.builder_pointer.action = .Release
    _, accepted = viewscenario.scenario_issue_builder_action(&runtime, &command)
    released := viewscenario.scenario_pointer_frame(&runtime, {})
    testing.expect(t, accepted && .Left in released.mouse_released)
    testing.expect(t, .Left not_in released.mouse_down)
}

// Scenario Builder observations bind point facts to the current generation and projection tolerance.
@(test)
scenario_builder_observation_matches_fifo_and_tolerant_point :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    identity: buildermodel.Point_Identity = {
        generation = 3,
        id = 7,
    }
    state^.builder.generation = 3
    state^.builder.point_count = 1
    state^.builder.job_count = 1
    state^.builder.selected_point = identity
    state^.builder.points[0] = {
        identity = identity,
        position = {0.25, 0.3, 0},
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    state^.builder.jobs[0] = {
        identity = {
            generation = 3,
            id = 9,
        },
        kind = .Hide_Point,
        point = identity,
    }
    expected: scenario.Builder_Observation = {
        generation = 3,
        point_count = 1,
        queue_count = 1,
        selected_point_id = 7,
        phase_present = true,
        phase = .Idle,
        status_present = true,
        status = .Ready,
        tool_present = true,
        tool = .None,
        point_present = true,
        point = {
            id = 7,
            state = .Ready,
            position = {0.25, 0.3, 0},
            color = {70, 130, 180, 255},
            brush_size = 5,
            visible = true,
        },
        queue_head_present = true,
        queue_head = {
            command_id = 9,
            kind = .Hide,
            point_id = 7,
        },
    }
    testing.expect(t,
        viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.points[0].position.x +=
        viewscenario.SCENARIO_BUILDER_POSITION_TOLERANCE * 0.5
    testing.expect(t,
        viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.points[0].position.x += 0.001
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.points[0].position.x -= 0.001 +
        viewscenario.SCENARIO_BUILDER_POSITION_TOLERANCE * 0.5
    expected.queue_head.command_id += 1
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
    expected.queue_head.command_id -= 1
    expected.generation += 1
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
    expected.generation -= 1
    expected.phase = .Hover
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
}

// Scenario line observations compare committed endpoints and generation-qualified FIFO identity.
@(test)
scenario_builder_observation_matches_line_geometry_and_endpoint_job :: proc(
    t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    line_identity: buildermodel.Line_Identity = {
        generation = 4,
        id = 8,
    }
    state^.builder.generation = 4
    state^.builder.line_count = 1
    state^.builder.job_count = 1
    state^.builder.selected_line = line_identity
    state^.builder.lines[0] = {
        identity = line_identity,
        first_position = {0.25, 0.3, 0},
        second_position = {0.75, 0.3, 0},
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    state^.builder.jobs[0] = {
        identity = {
            generation = 4,
            id = 12,
        },
        kind = .Move_Line_Endpoint,
        line = line_identity,
        endpoint = .Second,
        first_position = {0.25, 0.3, 0},
        second_position = {0.8, 0.5, 0},
    }
    expected: scenario.Builder_Observation = {
        generation = 4,
        point_count = 0,
        line_count_present = true,
        line_count = 1,
        queue_count = 1,
        selected_point_id = 0,
        selected_line_present = true,
        selected_line_id = 8,
        line_present = true,
        line = {
            id = 8,
            state = .Ready,
            first_position = {0.25, 0.3, 0},
            second_position = {0.75, 0.3, 0},
            color = {70, 130, 180, 255},
            brush_size = 5,
            visible = true,
        },
        queue_head_present = true,
        queue_head = {
            command_id = 12,
            kind = .Move_Line_Endpoint,
            line_id = 8,
            endpoint_present = true,
            endpoint = .Second,
        },
    }
    testing.expect(t,
        viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.lines[0].second_position.x +=
        viewscenario.SCENARIO_BUILDER_POSITION_TOLERANCE * 0.5
    testing.expect(t,
        viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.lines[0].second_position.x += 0.001
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.lines[0].second_position.x -=
        0.001 + viewscenario.SCENARIO_BUILDER_POSITION_TOLERANCE * 0.5
    expected.queue_head.endpoint = .First
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
    expected.queue_head.endpoint = .Second
    expected.selected_line_id += 1
    testing.expect(t,
        !viewscenario.scenario_builder_observation_matches(state, expected))
}

// Circle assertions distinguish committed geometry, active previews, and FIFO identity.
@(test)
scenario_builder_observation_matches_circle_geometry_and_queue :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    identity: buildermodel.Circle_Identity = {
        generation = 4,
        id = 8,
    }
    state^.builder.generation = 4
    state^.builder.circle_count = 1
    state^.builder.selected_circle = identity
    state^.builder.circles[0] = {
        identity = identity,
        circle_geometry = {
            center = {0.4, 0.5, 0},
            radius = 0.2,
        },
        state = .Ready,
        color = {70, 130, 180, 255},
        brush_size = 5,
        visible = true,
        preview_active = true,
        preview_geometry = {
            center = {0.3, 0.5, 0},
            radius = 0.1,
        },
    }
    state^.builder.job_count = 1
    state^.builder.jobs[0] = {
        identity = {
            generation = 4,
            id = 12,
        },
        kind = .Resize_Circle,
        circle = identity,
    }
    expected: scenario.Builder_Observation = {
        generation = 4,
        circle_count_present = true,
        circle_count = 1,
        selected_circle_present = true,
        selected_circle_id = 8,
        queue_count = 1,
        circle_present = true,
        circle = {
            geometry = {
                id = 8,
                center = {0.4, 0.5, 0},
                radius = 0.2,
            },
            state = .Ready,
            color = {70, 130, 180, 255},
            brush_size = 5,
            visible = true,
        },
        circle_preview_present = true,
        circle_preview = {
            id = 8,
            center = {0.3, 0.5, 0},
            radius = 0.1,
        },
        queue_head_present = true,
        queue_head = {
            command_id = 12,
            kind = .Resize_Circle,
            circle_id = 8,
        },
    }
    testing.expect(t, viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.circle_drag_active = true
    state^.builder.circle_drag_circle = identity
    state^.builder.circle_drag_preview = {
        center = {0.6, 0.5, 0},
        radius = 0.1,
    }
    testing.expect(t, !viewscenario.scenario_builder_observation_matches(state, expected))
    expected.circle_preview.center[0] = 0.6
    testing.expect(t, viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.jobs[0].identity.generation = 5
    testing.expect(t, !viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.jobs[0].identity.generation = 4
    state^.builder.circles[0].visible = false
    testing.expect(t, !viewscenario.scenario_builder_observation_matches(state, expected))
    state^.builder.circles[0].visible = true
    state^.builder.jobs[0].circle.generation = 5
    testing.expect(t, !viewscenario.scenario_builder_observation_matches(state, expected))
}

// Missing or unpublished placements and ineligible star actions reject without injecting input.
@(test)
scenario_favorites_unpublished_actions_are_rejected :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_tree_projection_destroy(
        &state^.ui_runtime.library.tree.projection)
    ji: bridgemodel.Euclid_Julia_Interface
    node: bridgemodel.Euclid_Julia_Animation_Interface
    node.name = "Point"
    node.node_kind = .Animation
    node.stable_id[0] = 1
    ji.animation_head = &node
    ji.animation_count = 1
    state^.julia_interface = &ji
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    testing.expect(t, !viewscenario.scenario_favorite_control(&runtime, "press"))
    testing.expect(t, !viewscenario.scenario_library_placement(
        &runtime, "press:favorite:Point"))
    testing.expect(t, !viewscenario.scenario_library_placement(
        &runtime, "press:catalogue:Unknown"))
    testing.expect(t, scenario_runtime_test_add_tree_item(state, {
        key = node.stable_id,
        target_animation_id = node.stable_id,
        kind = .Animation,
        parent = viewmodel.UI_TREE_NO_ITEM,
        first_child = viewmodel.UI_TREE_NO_ITEM,
        last_child = viewmodel.UI_TREE_NO_ITEM,
        next_sibling = viewmodel.UI_TREE_NO_ITEM,
    }))
    testing.expect(t, !viewscenario.scenario_library_placement(
        &runtime, "press:catalogue:Point"))
    testing.expect(t, !runtime.pointer_override)
}

// Published but hidden or disabled rows cannot receive scenario pointer actions.
@(test)
scenario_favorites_hidden_and_disabled_rows_reject_input :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_tree_projection_destroy(
        &state^.ui_runtime.library.tree.projection)
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    ji: bridgemodel.Euclid_Julia_Interface
    node: bridgemodel.Euclid_Julia_Animation_Interface
    node.name = "Point"
    node.stable_id[0] = 1
    ji.animation_head = &node
    ji.animation_count = 1
    state^.julia_interface = &ji
    state^.ui_runtime.semantic_focus = focus
    testing.expect(t, scenario_runtime_test_add_tree_item(state, {
        key = node.stable_id,
        target_animation_id = node.stable_id,
        kind = .Animation,
        parent = viewmodel.UI_TREE_NO_ITEM,
        first_child = viewmodel.UI_TREE_NO_ITEM,
        last_child = viewmodel.UI_TREE_NO_ITEM,
        next_sibling = viewmodel.UI_TREE_NO_ITEM,
    }))
    item := state^.ui_runtime.library.tree.projection.items[0]
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    scenario_runtime_test_reject_hidden_tree_row(
        t, focus, &runtime, item, true)
    scenario_runtime_test_reject_hidden_tree_row(
        t, focus, &runtime, item, false)
}

// Ensure hidden and disabled semantic rows reject pointer actions.
scenario_runtime_test_reject_hidden_tree_row :: proc(
    t: ^testing.T,
    focus: ^viewmodel.Ui_Semantic_Focus_State,
    runtime: ^viewscenario.Scenario_Runtime,
    item: ^viewmodel.Ui_Tree_Item,
    hidden: bool) {
    testing.expect(t, uisemantics.semantic_begin(focus))
    status := uisemantics.semantic_register_node(focus, {
        node = {
            id = uilibrary.tree_placement_semantic_id(item),
            role = .Tree_Item,
            states = {.Enabled} if hidden else {.Visible},
            bounds = {
                x = 0,
                y = 0,
                width = 100,
                height = 20,
            },
        },
    })
    testing.expect_value(t, status, viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(focus), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t, !viewscenario.scenario_library_placement(
        runtime, "press:catalogue:Point"))
    testing.expect(t, !runtime^.pointer_override)
}

// Verify scenario edits share control policy and assertions observe intent, not hardware fallback.
@(test)
scenario_runtime_settings_use_control_owner :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    particles := &state^.particle_system
    state^.ui_runtime.preferences.values = setting_model.default_preferences()
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity
    command: scenario.Command = {
        kind = .Set_Setting,
        setting_id = .Drawing_Dust_Limit,
        setting_value = setting_model.integer_value(1400),
    }
    handled, accepted := viewscenario.scenario_issue_display_action(
        &runtime, &command, &identity)
    testing.expect(t, handled && accepted)
    testing.expect_value(t, particles^.use_max_dust_particles, 1400)
    testing.expect_value(t, state^.preferences_runtime.settings_pending.count, 1)
    testing.expect_value(t, state^.ui_runtime.preferences.save_status,
        preferencesmodel.Settings_Save_Status.Unavailable)
    command.kind = .Assert_Setting
    handled, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &command, &identity)
    testing.expect(t, handled && accepted)
    command.setting_value = setting_model.integer_value(1401)
    _, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &command, &identity)
    testing.expect(t, !accepted)
    command.kind = .Set_Setting
    command.setting_id = .Window_Width
    command.setting_value = setting_model.integer_value(800)
    _, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &command, &identity)
    testing.expect(t, !accepted)
}

// Accept one injected post-presentation capture.
scenario_runtime_test_capture :: proc(
    user_data: rawptr, checkpoint: capture.Checkpoint) -> bool {
    captured := cast(^capture.Checkpoint)user_data
    captured^ = checkpoint
    return true
}

// Reject one injected post-presentation capture.
scenario_runtime_test_capture_failure :: proc(
    user_data: rawptr, checkpoint: capture.Checkpoint) -> bool {
    return false
}

// Verify the expected passed and failed scenario records in one completed log.
scenario_runtime_expect_outcome_logs :: proc(t: ^testing.T, path: string) {
    context.logger = log.nil_logger()
    content_bytes, read_error := os.read_entire_file(path, context.allocator)
    testing.expect(t, read_error == nil)
    defer delete(content_bytes)
    defer os.remove(path)
    content := string(content_bytes)
    testing.expect(t, strings.contains(content,
        "scenario_passed step=3 assertions=0 failures=0 reason=0"))
    testing.expect(t, strings.contains(content,
        "scenario_failed step=5 assertions=3 failures=1"))
}

// Verify a running native session remains eligible for scenario-driven input.
@(test)
scenario_runtime_terminal_input_tracks_foreground_owner :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.terminal.initialized = true
    state^.terminal.julia_session_ready = true
    testing.expect(t, viewscenario.scenario_terminal_input_available(state))

    state^.terminal.awaiting_eval = true
    testing.expect(t, !viewscenario.scenario_terminal_input_available(state))

    state^.terminal.interactive_input_request_id = 1
    testing.expect(t, viewscenario.scenario_terminal_input_available(state))
    state^.terminal.interactive_input_request_id = 0

    state^.shell.phase = .Running
    testing.expect(t, viewscenario.scenario_terminal_input_available(state))
}

// Verify focus assertions resolve stable names through committed UI semantics.
@(test)
scenario_runtime_focus_assertion_uses_committed_snapshot :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    semantic^.logical_focus = {
        domain = .Terminal,
        local_id = 0,
        stable_id = {},
        generation = 4,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect_value(t, uisemantics.semantic_register_node(semantic, {
        node = {
            id = semantic^.logical_focus,
            role = .Terminal,
            states = {.Visible, .Enabled, .Focusable},
        },
    }),
        viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(semantic),
        viewmodel.Ui_Semantic_Status.Ok)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity
    command: scenario.Command = {
        kind = .Assert_Focus,
    }
    command.text, _ = scenario.text_copy("terminal")

    handled, accepted := viewscenario.scenario_issue_generic_action(
        &runtime, &command, &identity)

    testing.expect(t, handled && accepted)
    command.text, _ = scenario.text_copy("presentation")
    handled, accepted = viewscenario.scenario_issue_generic_action(
        &runtime, &command, &identity)
    testing.expect(t, handled && !accepted)
    state^.ui_runtime.semantic_focus = nil
    handled, accepted = viewscenario.scenario_issue_generic_action(
        &runtime, &command, &identity)
    testing.expect(t, handled && !accepted)
}

// Verify ordinary control activation keys are available without Terminal readiness.
@(test)
scenario_runtime_key_injection_is_display_wide :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    input_runtime := new(input.Input_Runtime, context.allocator)
    defer free(input_runtime)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
        input_runtime = input_runtime,
    }
    command: scenario.Command = {
        kind = .Key,
    }
    command.text, _ = scenario.text_copy("space")

    testing.expect(t, viewscenario.scenario_issue_key(&runtime, &command))
    testing.expect_value(t, input_runtime^.injected_event_count, 2)
    testing.expect_value(t,
        input_runtime^.injected_events[0].key, input.Input_Key.Space)
    testing.expect_value(t,
        input_runtime^.injected_events[1].kind, input.Input_Event_Kind.Release)
    command.text, _ = scenario.text_copy("z")
    command.key_control = true
    command.key_shift = true
    testing.expect(t, viewscenario.scenario_issue_key(&runtime, &command))
    testing.expect_value(t,
        input_runtime^.injected_events[2].key, input.Input_Key.Z)
    testing.expect_value(t, input_runtime^.injected_events[2].modifiers,
        input.Input_Modifiers{.Control, .Shift})
}

// Scenario Alt+Down preserves the exact modifier chord for Tree reorder.
@(test)
scenario_runtime_alt_down_injection_is_exact :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    input_runtime := new(input.Input_Runtime, context.allocator)
    defer free(input_runtime)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
        input_runtime = input_runtime,
    }
    command: scenario.Command = {
        kind = .Key,
        key_alt = true,
    }
    command.text, _ = scenario.text_copy("down")
    testing.expect(t, viewscenario.scenario_issue_key(&runtime, &command))
    testing.expect_value(t, input_runtime^.injected_event_count, 1)
    testing.expect_value(t,
        input_runtime^.injected_events[0].key, input.Input_Key.Down)
    testing.expect_value(t,
        input_runtime^.injected_events[0].modifiers,
        input.Input_Modifiers{.Alt})
}

// Scenario text is rejected when the live Board Name owner is stale.
@(test)
scenario_runtime_board_name_text_rejects_wrong_owner :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    input_runtime := new(input.Input_Runtime, context.allocator)
    defer free(input_runtime)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
        input_runtime = input_runtime,
    }
    board := &state^.ui_runtime.library.placement_edit
    board^.active = true
    board^.entry_id = uuid.Identifier{}
    board^.entry_id[0] = 21
    state^.ui_runtime.library.placement_edit_serial = 1
    board_id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    board_id.stable_id = board^.entry_id
    board_id.generation = 2
    semantic^.logical_focus = board_id
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    }
    testing.expect(t, !viewscenario.scenario_issue_library_name_text(
        &runtime, "Rejected"))
    testing.expect_value(t, input_runtime^.injected_event_count, 0)
}

// Scenario text is injected for the exact live Board Name owner.
@(test)
scenario_runtime_board_name_text_accepts_live_owner :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    input_runtime := new(input.Input_Runtime, context.allocator)
    defer free(input_runtime)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
        input_runtime = input_runtime,
    }
    board := &state^.ui_runtime.library.placement_edit
    board^.active = true
    board^.entry_id = uuid.Identifier{}
    board^.entry_id[0] = 21
    state^.ui_runtime.library.placement_edit_serial = 1
    board_id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    board_id.stable_id = board^.entry_id
    board_id.generation = 1
    semantic^.logical_focus = board_id
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    }
    testing.expect(t, viewscenario.scenario_issue_library_name_text(
        &runtime, "First α name"))
    testing.expect(t, input_runtime^.injected_event_count > 0)
}

// Scenario collection-note text replaces once, then appends bounded commits.
@(test)
scenario_runtime_collection_note_text_chunks_append :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    input_runtime := new(input.Input_Runtime, context.allocator)
    defer free(input_runtime)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
        input_runtime = input_runtime,
    }
    note := &state^.ui_runtime.library.collection_note
    draft := &state^.ui_runtime.library.placement_edit
    draft^.active = true
    draft^.entry_id = uuid.Identifier{}
    draft^.entry_id[0] = 31
    note^.status = .Ready
    note^.editing = true
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID,
    }
    testing.expect(t, viewscenario.scenario_issue_collection_note_text(
        &runtime, "\\textbf{Recorded construction}"))
    testing.expect(t, viewscenario.scenario_issue_collection_note_text(
        &runtime, "\n\nThe line crosses the circle."))
    testing.expect_value(t, input_runtime^.injected_event_count, 3)
    testing.expect_value(t,
        input_runtime^.injected_events[0].kind, input.Input_Event_Kind.Press)
    testing.expect_value(t,
        input_runtime^.injected_events[0].key, input.Input_Key.A)
    testing.expect_value(t,
        input_runtime^.injected_events[1].kind, input.Input_Event_Kind.Text_Commit)
    testing.expect_value(t,
        input_runtime^.injected_events[2].kind, input.Input_Event_Kind.Text_Commit)
}

// Verify ordinary state requests and orderly shutdown flow through the action sink.
@(test)
scenario_runtime_actions_use_display_owned_state :: proc(t: ^testing.T) {
    path := ".build/test-artifacts/scenario-outcomes.log"
    os.make_directory_all(".build/test-artifacts")
    os.remove(path)
    logging_state: diagnostics.Logging_State
    testing.expect(t, diagnostics.logging_start(&logging_state, path, .Info))
    context.logger = logging_state.logger
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.evidence_session.enabled = true
    state^.evidence_session.required_evidence_complete = true

    program: scenario.Program = {
        count = 3,
    }
    program.commands[0] = {
        kind = .Pause_Simulation,
    }
    program.commands[1] = {
        kind = .Resume_Simulation,
    }
    program.commands[2] = {
        kind = .Shutdown,
    }
    runtime: viewscenario.Scenario_Runtime
    viewscenario.scenario_runtime_init(&runtime, state, program)

    testing.expect_value(t,
        viewscenario.scenario_runtime_update(&runtime, 1), scenario.Run_Status.Passed)
    testing.expect(t, !state^.ui_runtime.playback.simulation_paused)
    testing.expect(t, runtime.shutdown_requested)

    failed: viewscenario.Scenario_Runtime = {
        state = state,
        terminal_reason = artifact.Reason.Assertion_Failed,
    }
    failed.runner.step = 5
    failed.runner.assertion_count = 3
    failed.runner.failure_count = 1
    viewscenario.scenario_runtime_record_terminal(&failed, .Failed)

    context.logger = log.nil_logger()
    diagnostics.logging_stop(&logging_state)
    scenario_runtime_expect_outcome_logs(t, path)
}

// Verify animation policy can pause independently from particle simulation.
@(test)
scenario_runtime_animation_pause_uses_display_owned_state :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity
    pause: scenario.Command = {
        kind = .Pause_Animation,
    }
    resume: scenario.Command = {
        kind = .Resume_Animation,
    }

    handled, accepted := viewscenario.scenario_issue_display_action(
        &runtime, &pause, &identity)
    testing.expect(t, handled && accepted)
    testing.expect(t, state^.ui_runtime.playback.animation_policy_paused)
    testing.expect(t, !state^.ui_runtime.playback.simulation_paused)
    handled, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &resume, &identity)
    testing.expect(t, handled && accepted)
    testing.expect(t, !state^.ui_runtime.playback.animation_policy_paused)
}

// Inspection-view scenario requests use the production completion admission gate.
@(test)
scenario_runtime_inspection_view_requires_completed_paused_figure :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.enable_particle_effects = true
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity
    request: scenario.Command = {
        kind = .Set_Inspection_View,
        inspection_view_target = .Top,
    }
    handled, accepted := viewscenario.scenario_issue_display_action(
        &runtime, &request, &identity)
    testing.expect(t, handled && accepted)
    testing.expect(t, state^.ui_runtime.inspection_view.control_request_pending)
    inspectionview.inspection_view_update(state, 0.05)
    testing.expect(t, state^.iso_scale.view_transition_active)

    state^.ui_runtime.playback.completed = false
    _, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &request, &identity)
    testing.expect(t, !accepted)
}

// Verify emit_dust queues one bounded worker request with scenario correlation.
@(test)
scenario_runtime_dust_emission_queues_particle_request :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    particle_system := &state^.particle_system
    executor := new(core.Simulation_Executor, context.allocator)
    defer free(executor)
    particle_system^.use_max_dust_particles = 100
    state^.simulation_executor = executor
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    command: scenario.Command = {
        kind = .Emit_Dust,
        dust_distribution = .Grid,
        dust_count = 50,
        value = 0.5,
        secondary_value = 0.4,
        tertiary_value = 0.2,
        dust_seed = 9,
    }
    identity: evidence_trace.Identity = {
        kind = .Scenario_Action,
        id = 12,
        generation = 1,
    }

    handled, accepted := viewscenario.scenario_issue_generic_action(
        &runtime, &command, &identity)

    testing.expect(t, handled && accepted)
    testing.expect_value(t, executor^.particle_task.dust_emission_queue.count, 1)
    request := executor^.particle_task.dust_emission_queue.items[0]
    testing.expect_value(t, request.count, u32(50))
    testing.expect_value(t, request.distribution,
        particlemodel.Dust_Emission_Distribution.Grid)
    testing.expect_value(t, request.correlation, u64(12))
    testing.expect_value(t, request.generation, u64(1))
}

// Verify dust disturbances cross bounded owner requests without direct kick mutation.
@(test)
scenario_runtime_dust_disturbances_queue_owner_requests :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    particle_system := &state^.particle_system
    executor := new(core.Simulation_Executor, context.allocator)
    defer free(executor)
    state^.simulation_executor = executor
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity

    contact: scenario.Command = {
        kind = .Contact_Dust,
        value = 0.25,
        secondary_value = 0.75,
    }
    handled, accepted := viewscenario.scenario_issue_generic_action(
        &runtime, &contact, &identity)
    testing.expect(t, handled && accepted)
    testing.expect_value(t, particle_system^.dust_tool_contact_count, 1)
    testing.expect_value(t, particle_system^.dust_tool_contacts[0].source,
        particlemodel.Dust_Tool_Contact_Source.Scenario)

    kick: scenario.Command = {
        kind = .Kick_Dust,
    }
    handled, accepted = viewscenario.scenario_issue_generic_action(
        &runtime, &kick, &identity)
    testing.expect(t, handled && accepted)
    testing.expect(t, executor^.particle_task.scenario_dust_kick_requested)
}

// Verify the particle worker consumes one scenario clear-kick request.
@(test)
scenario_dust_kick_commits_on_particle_worker :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    particle_system := &state^.particle_system
    particle_system^.use_max_dust_particles = 1
    particle_system^.low_particles[0].alive = true
    particle_system^.low_particles[0].life = 1
    before_velocity := particle_system^.low_particles.vel_z[0]
    data: core.Simulation_Task_Data = {
        state = state,
        scenario_dust_kick_requested = true,
    }

    viewsimulation.consume_scenario_dust_requests(&data)

    testing.expect(t, !data.scenario_dust_kick_requested)
    testing.expect(t, particle_system^.low_particles.vel_z[0] > before_velocity)
}

// Verify the particle worker emits queued dust and records correlated completion.
@(test)
scenario_dust_emission_commits_on_particle_worker :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    particle_system := &state^.particle_system
    particle_system^.use_max_dust_particles = 16
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = evidence_session.ALL_LANES
    state^.evidence_session.required_evidence_complete = true
    data := new(core.Simulation_Task_Data, context.allocator)
    defer free(data)
    data^.state = state
    data^.dust_emission_queue.count = 1
    data^.dust_emission_queue.items[0] = {
        distribution = .Point,
        count = 8,
        x = 0.5,
        y = 0.5,
        seed = 3,
        correlation = 14,
        generation = 1,
    }
    evidence_trace.ring_init(&data^.evidence_ring, .Particle_Worker)

    viewsimulation.consume_scenario_dust_requests(data)
    evidence_session.session_accept_ring(
        &state^.evidence_session, &data^.evidence_ring)

    testing.expect_value(t, data^.dust_emission_queue.count, 0)
    testing.expect_value(t, particle_system^.dust_spawn_sequence, u64(8))
    testing.expect_value(t, state^.evidence_session.event_count, 1)
    event := state^.evidence_session.events[0]
    testing.expect_value(t, event.kind,
        evidence_trace.Kind.Dust_Emission_Committed)
    testing.expect_value(t, event.correlation, u64(14))
    testing.expect_value(t, event.payload.counts.first, u32(8))
    testing.expect_value(t, event.payload.counts.second, u32(8))
}

// Verify viewport actions remain deferred until the next pre-geometry boundary.
@(test)
scenario_runtime_defers_viewport_mutations :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.julia_interface = &state^.julia_interface_slots[0]
    animation := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(animation)
    state^.julia_interface^.selected_animation = animation
    state^.ui_runtime.layout.window = {
        width = 1280,
        height = 720,
    }
    state^.ui_runtime.presentation.visible = true
    state^.ui_runtime.layout.landscape = {
        vertical_ratio = f32(900) / 1280,
        horizontal_ratio = f32(500) / 720,
    }
    state^.ui_runtime.layout.vertical_split_x = 900
    state^.ui_runtime.layout.horizontal_split_y = 500
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity

    scroll: scenario.Command = {
        kind = .Set_View_Scroll,
        value = 90,
    }
    handled, accepted := viewscenario.scenario_issue_display_action(
        &runtime, &scroll, &identity)
    testing.expect(t, handled && accepted)
    testing.expect_value(t, state^.ui_runtime.presentation.text_scroll_y, f32(0))
    testing.expect(t, viewscenario.scenario_runtime_apply_pending_ui(&runtime))
    testing.expect_value(t, state^.ui_runtime.presentation.text_scroll_y, f32(90))

    splitters: scenario.Command = {
        kind = .Set_Splitters,
        value = 0,
        secondary_value = 720,
    }
    handled, accepted = viewscenario.scenario_issue_display_action(
        &runtime, &splitters, &identity)
    testing.expect(t, handled && accepted)
    testing.expect_value(t, state^.ui_runtime.layout.vertical_split_x, f32(900))
    testing.expect(t, viewscenario.scenario_runtime_apply_pending_ui(&runtime))
    testing.expect_value(t, state^.ui_runtime.layout.vertical_split_x, f32(320))
    testing.expect_value(t, state^.ui_runtime.layout.horizontal_split_y, f32(580))
}

// Verify portrait scenario splitter mutation ignores vertical and landscape intent.
@(test)
scenario_runtime_portrait_splitter_mutates_only_world_ratio :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.ui_runtime.layout.window = {
        width = 1280,
        height = 720,
    }
    state^.ui_runtime.layout.landscape = {
        vertical_ratio = f32(900) / 1280,
        horizontal_ratio = f32(500) / 720,
    }
    state^.ui_runtime.layout.vertical_split_x = 320
    state^.ui_runtime.layout.horizontal_split_y = 580
    state^.ui_runtime.layout.current_layout_mode = .Portrait
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity
    landscape := state^.ui_runtime.layout.landscape
    splitters: scenario.Command = {
        kind = .Set_Splitters,
        value = 1000,
        secondary_value = 360,
    }
    handled, accepted := viewscenario.scenario_issue_display_action(
        &runtime, &splitters, &identity)
    testing.expect(t, handled && accepted)
    testing.expect(t, viewscenario.scenario_runtime_apply_pending_ui(&runtime))
    testing.expect_value(t, state^.ui_runtime.layout.vertical_split_x, f32(320))
    testing.expect_value(t, state^.ui_runtime.layout.horizontal_split_y, f32(360))
    testing.expect_value(
        t, state^.ui_runtime.layout.portrait.world_height_ratio, f32(0.5))
    testing.expect_value(t, state^.ui_runtime.layout.landscape, landscape)
}

// Verify portrait startup resolves directly to the selected-title View section.
@(test)
runtime_fields_initialize_portrait_view :: proc(t: ^testing.T) {
    settings: core.Euclid_Run_Settings = {
        window = {
            width = 640,
            height = 720,
            layout = .Portrait,
        },
    }
    runtime: viewmodel.Euclid_Ui_Runtime_State
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    testing.expect(t, init_ui_runtime_fields(&runtime, focus, &settings))
    testing.expect_value(t, runtime.layout.current_layout_mode,
        viewmodel.Ui_Layout_Mode.Portrait)
    testing.expect_value(t, runtime.layout.active_accordion_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect_value(t, runtime.layout.portrait.active_section,
        viewmodel.Ui_Accordion_Section.View)
    testing.expect(t, runtime.layout.portrait.entered)
}

// Verify a required screenshot keeps the run active until post-presentation completion.
@(test)
scenario_runtime_waits_for_post_present_capture :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.evidence_session.enabled = true
    state^.evidence_session.required_evidence_complete = true
    state^.fixed_step = 11

    path, copied := scenario.text_copy(".build/test-artifacts/frame.png")
    testing.expect(t, copied)
    program: scenario.Program = {
        count = 1,
    }
    program.commands[0] = {
        kind = .Request_Screenshot,
        text = path,
    }
    runtime: viewscenario.Scenario_Runtime
    viewscenario.scenario_runtime_init(&runtime, state, program)

    testing.expect_value(t,
        viewscenario.scenario_runtime_update(&runtime, 1), scenario.Run_Status.Running)
    captured: capture.Checkpoint
    testing.expect_value(t, viewscenario.scenario_runtime_after_present(&runtime, {
        user_data = &captured,
        capture = scenario_runtime_test_capture,
    }), capture.Checkpoint_Status.Completed)
    testing.expect_value(t, captured.fixed_step, u64(11))
    testing.expect_value(t,
        viewscenario.scenario_runtime_update(&runtime, 2), scenario.Run_Status.Passed)
}

// Verify failed screenshot materialization terminates with required failure evidence.
@(test)
scenario_runtime_records_post_present_capture_failure :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = evidence_session.ALL_LANES
    state^.evidence_session.required_evidence_complete = true
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    path, copied := scenario.text_copy(".build/test-artifacts/failed-frame.png")
    testing.expect(t, copied)
    program: scenario.Program = {
        count = 1,
    }
    program.commands[0] = {
        kind = .Request_Screenshot,
        text = path,
    }
    runtime: viewscenario.Scenario_Runtime
    viewscenario.scenario_runtime_init(&runtime, state, program)
    testing.expect_value(t,
        viewscenario.scenario_runtime_update(&runtime, 1), scenario.Run_Status.Running)

    status := viewscenario.scenario_runtime_after_present(&runtime, {
        capture = scenario_runtime_test_capture_failure,
    })

    testing.expect_value(t, status, capture.Checkpoint_Status.Failed)
    testing.expect_value(t, runtime.runner.status, scenario.Run_Status.Failed)
    testing.expect_value(t, runtime.runner.failure_count, 1)
    testing.expect(t, state^.evidence_ring.count > 0)
    event := state^.evidence_ring.events[state^.evidence_ring.count - 1]
    testing.expect_value(t, event.kind, evidence_trace.Kind.Capture_Failed)
    testing.expect(t, .Required in event.flags && .Failure in event.flags)
}

// Verify scenario selection uses the programmatic tree synchronization path.
@(test)
scenario_animation_selection_requests_tree_reveal :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    service := new(bridgemodel.Julia_Runtime_Service, context.allocator)
    defer free(service, context.allocator)
    state^.julia_runtime_service = service
    ji := &state^.julia_interface_slots[0]
    state^.julia_interface = ji
    nodes: [2]bridgemodel.Euclid_Julia_Animation_Interface
    nodes[0].name = "Group"
    nodes[1].name = "Target"
    nodes[0].next_in_registry = &nodes[1]
    nodes[0].first_child = &nodes[1]
    nodes[1].parent = &nodes[0]
    nodes[1].stable_id[0] = 7
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)
    command_text, copied := scenario.text_copy("Target")
    testing.expect(t, copied)
    command: scenario.Command = {
        kind = .Select_Animation,
        text = command_text,
    }
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity

    handled, accepted := viewscenario.scenario_issue_julia_action(
        &runtime, &command, &identity)

    testing.expect(t, handled && accepted)
    testing.expect_value(t, ji.selected_animation, &nodes[1])
    testing.expect(t, nodes[0].is_expanded && nodes[1].is_selected)
    testing.expect(t, state^.ui_runtime.library.tree.reveal_pending)
    testing.expect_value(t, identity.kind, evidence_trace.Correlation_Kind.Animation)
}

// Verify deferred reload actions identify the runtime generation they will publish.
@(test)
scenario_reload_action_targets_next_runtime_generation :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    service := new(bridgemodel.Julia_Runtime_Service, context.allocator)
    defer free(service)
    state^.julia_runtime_service = service
    service^.runtime_generation = 7
    command: scenario.Command = {
        kind = .Reload_Runtime,
    }
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity

    handled, accepted := viewscenario.scenario_issue_julia_action(
        &runtime, &command, &identity)

    testing.expect(t, handled && accepted && service^.reload_requested)
    testing.expect_value(t, identity.kind,
        evidence_trace.Correlation_Kind.Runtime_Request)
    testing.expect_value(t, identity.id, u64(8))
    testing.expect_value(t, identity.generation, u64(8))
}

// Verify correlated set and suggestion actions mutate ordinary search state.
scenario_expect_library_search_mutations :: proc(
    t: ^testing.T, runtime: ^viewscenario.Scenario_Runtime) {
    identity: evidence_trace.Identity = {
        kind = .Scenario_Action,
        id = 17,
        generation = 1,
    }
    query, copied := scenario.text_copy("perpendiculr")
    testing.expect(t, copied)
    set_command: scenario.Command = {
        kind = .Set_Library_Search,
        text = query,
    }

    handled, accepted := viewscenario.scenario_issue_library_search_action(
        runtime, &set_command, &identity)

    search := &runtime^.state^.ui_runtime.library.search
    testing.expect(t, handled && accepted)
    testing.expect_value(t,
        string(search^.query[:search^.query_length]), "perpendiculr")
    testing.expect(t, search^.query_dirty && search^.submit_requested)
    testing.expect_value(t, search^.scenario_correlation, u64(17))

    copy(search^.suggestion[:], "perpendicular")
    search^.suggestion_length = len("perpendicular")
    correction: evidence_trace.Identity = {
        kind = .Scenario_Action,
        id = 18,
        generation = 1,
    }
    suggestion_command: scenario.Command = {
        kind = .Apply_Library_Search_Suggestion,
    }
    handled, accepted = viewscenario.scenario_issue_library_search_action(
        runtime, &suggestion_command, &correction)
    testing.expect(t, handled && accepted)
    testing.expect_value(t,
        string(search^.query[:search^.query_length]), "perpendicular")
    testing.expect_value(t, search^.scenario_correlation, u64(18))
}

// Verify clear restores ordinary search state and publishes its exact correlation.
scenario_expect_library_search_clear :: proc(
    t: ^testing.T, runtime: ^viewscenario.Scenario_Runtime) {
    search := &runtime^.state^.ui_runtime.library.search
    clear: evidence_trace.Identity = {
        kind = .Scenario_Action,
        id = 19,
        generation = 1,
    }
    clear_command: scenario.Command = {
        kind = .Clear_Library_Search,
    }
    handled, accepted := viewscenario.scenario_issue_library_search_action(
        runtime, &clear_command, &clear)
    testing.expect(t, handled && accepted)
    testing.expect_value(t, search^.query_length, 0)
    testing.expect_value(t, search^.committed_generation, search^.generation)
    event := runtime^.state^.evidence_ring.events[
        runtime^.state^.evidence_ring.count - 1]
    testing.expect_value(t, event.kind,
        evidence_trace.Kind.Library_Search_Committed)
    testing.expect_value(t, event.correlation, u64(19))
    testing.expect_value(t, event.tick, search^.generation)
    testing.expect_value(t, event.revision, search^.index_generation)
    testing.expect_value(t, event.payload.counts.first, u32(0))
    testing.expect_value(t, event.payload.counts.second, u32(0))
}

// Verify scenario search actions retain correlation through submit and clear commit.
@(test)
scenario_library_search_actions_are_correlated :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state^.evidence_session.enabled = true
    state^.evidence_session.lanes = evidence_session.ALL_LANES
    state^.evidence_session.required_evidence_complete = true
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    state^.ui_runtime.library.search.worker_available = true
    runtime: viewscenario.Scenario_Runtime = {
        state = state,
    }
    scenario_expect_library_search_mutations(t, &runtime)
    scenario_expect_library_search_clear(t, &runtime)
}

// Verify a parent-qualified selector disambiguates duplicate leaf names.
@(test)
scenario_animation_selection_qualified_name :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    service := new(bridgemodel.Julia_Runtime_Service, context.allocator)
    defer free(service)
    state^.julia_runtime_service = service
    ji := &state^.julia_interface_slots[0]
    state^.julia_interface = ji
    nodes: [4]bridgemodel.Euclid_Julia_Animation_Interface
    nodes[0].name = "Elements"
    nodes[1].name = "Circle"
    nodes[2].name = "Curves"
    nodes[3].name = "Circle"
    for i in 0..<len(nodes) - 1 {
        nodes[i].next_in_registry = &nodes[i + 1]
    }
    nodes[1].parent = &nodes[0]
    nodes[3].parent = &nodes[2]
    ji.animation_head = &nodes[0]
    ji.animation_count = len(nodes)

    selected := viewscenario.scenario_find_animation(ji, "Curves/Circle")

    testing.expect_value(t, selected, &nodes[3])
}

// Verify one queued view-content request retains exact source and lifecycle identity.
scenario_expect_view_content_request :: proc(
    t: ^testing.T, service: ^bridgemodel.Julia_Runtime_Service,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface,
    identity: evidence_trace.Identity) {
    message, received := transport.consumer_mailbox_try_recv(&service^.julia_inbox)
    testing.expect(t, received)
    request, request_ok := message^.(bridgemodel.Scenario_View_Content_Requested)
    testing.expect(t, request_ok)
    testing.expect_value(t, string(request.source), "$A_1$")
    testing.expect_value(t, request.mime, presentation_model.Presentation_Mime.Text_Latex)
    testing.expect_value(t, request.runtime_generation, u64(7))
    testing.expect_value(t, request.animation_generation, u64(9))
    testing.expect_value(t, request.animation, animation)
    testing.expect_value(t, request.origin, identity)
    transport.consumer_mailbox_release(&service^.julia_inbox, message)
    testing.expect_value(t, service.julia_inbox.outstanding, 0)
}

// Verify view-content actions copy exact source and lifecycle identity into ingress.
@(test)
scenario_view_content_submits_typed_owner_request :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    service := new(bridgemodel.Julia_Runtime_Service, context.allocator)
    defer free(service)
    testing.expect_value(t, julia.init_julia_runtime_mailboxes(service),
        runtime.Allocator_Error.None)
    defer julia.destroy_julia_runtime_mailboxes(service)
    state^.julia_runtime_service = service
    state^.julia_interface = &state^.julia_interface_slots[0]
    animation := &state^.julia_interface^.null_animation
    state^.julia_interface^.current_animation = animation
    service^.lifecycle = .Ready
    service^.runtime_generation = 7
    service^.animation_generation = 9
    source, copied := scenario.text_copy("$A_1$")
    testing.expect(t, copied)
    command: scenario.Command = {
        kind = .Set_View_Content,
        view_content_mime = .Text_Latex,
        text = source,
    }
    runtime_state: viewscenario.Scenario_Runtime = {
        state = state,
    }
    identity: evidence_trace.Identity = {
        kind = .Scenario_Action,
        id = 4,
        generation = 1,
    }

    handled, accepted := viewscenario.scenario_issue_julia_action(
        &runtime_state, &command, &identity)
    testing.expect(t, handled && accepted)
    scenario_expect_view_content_request(t, service, animation, identity)
}
