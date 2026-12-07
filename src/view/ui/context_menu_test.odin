#+test
package ui

import viewmodel "model"
import core "../../core"
import bridgemodel "../../bridge/model"
import dynviewmodel "../../dynview/model"
import input "../input"
import testing "core:testing"
import uisemantics "semantics"
import uipresentation "presentation"
import uioverlay "overlay"
import ui_dynview "dynview"
import uiterminal "terminal"
import uiwidgets "widgets"
import native "../native"
import theme "theme"

// context_menu_test_state supplies owned localization and bounded semantic storage.
context_menu_test_state :: proc(t: ^testing.T) -> ^core.Euclid_General_State {
    state := make_shell_test_state(t)
    runtime := &state^.ui_runtime
    runtime^.semantic_focus = &state^.semantic_focus
    runtime^.layout.window = {
        width = 640,
        height = 400,
    }
    runtime^.presentation.visible = true
    runtime^.layout.ui_regions.text_rect = {
        x = 100,
        y = 100,
        width = 400,
        height = 200,
    }
    runtime^.context_menu = {
        active = true,
        generation = 1,
        target = uipresentation.presentation_semantic_id(state),
        count = 2,
        focused = 0,
        bounds = {
            x = 120,
            y = 120,
            width = 160,
            height = 72,
        },
        pressed_item = -1,
        viewport = uiwidgets.text_content_panel(runtime^.layout.ui_regions.text_rect),
        window = runtime^.layout.window,
    }
    runtime^.context_menu.items[0] = {
        command = .Copy,
        enabled = true,
    }
    runtime^.context_menu.items[1] = {
        command = .Select_All,
        enabled = true,
    }
    uioverlay.context_menu_focus(&runtime^.context_menu, runtime^.semantic_focus)
    return state
}

// context_menu_test_destroy releases synthetic owners without native teardown.
context_menu_test_destroy :: proc(state: ^core.Euclid_General_State) {
    destroy_shell_test_state(state)
}

// Verify stable menu sets and opening preservation of logical Dynview selection.
@(test)
context_menu_opens_exact_surface_commands :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    state^.dynview.enabled = true
    state^.dynview.cache_access_state = .Display_Readable
    state^.dynview.compile_cache.is_valid = true
    state^.dynview.content.presentation_mime = .Text_Latex
    source := "x"
    state^.dynview.content.presentation_bytes = transmute([]u8)source
    selection := &state^.ui_runtime.presentation.selection
    selection^ = {
        mode = .Atomic_Source,
        active = true,
        head = {
            unit_index = 1,
        },
    }
    state^.ui_runtime.preferences.values.interface.text_size_percent = 175
    uioverlay.context_menu_open(state,
        uipresentation.presentation_semantic_id(state), {120, 120})
    menu := &state^.ui_runtime.context_menu
    testing.expect_value(t, menu^.count, 2)
    testing.expect_value(t, menu^.items[0].command, viewmodel.Ui_Context_Command.Copy)
    testing.expect_value(t, menu^.items[1].command,
        viewmodel.Ui_Context_Command.Select_All)
    testing.expect_value(t,
        string(menu^.items[1].label[:menu^.items[1].label_length]), "Select All")
    testing.expect_value(t, menu^.padding, uioverlay.CONTEXT_MENU_PADDING)
    testing.expect_value(t, menu^.row_height, uioverlay.CONTEXT_MENU_ROW_HEIGHT)
    state^.ui_runtime.preferences.values.interface.control_size_percent = 200
    uioverlay.context_menu_open(state,
        uipresentation.presentation_semantic_id(state), {120, 120})
    testing.expect_value(t, menu^.padding, uioverlay.CONTEXT_MENU_PADDING * 2)
    testing.expect_value(t, menu^.row_height, uioverlay.CONTEXT_MENU_ROW_HEIGHT * 2)
    testing.expect(t, selection^.active && selection^.head.unit_index == 1)
    animation: bridgemodel.Euclid_Julia_Animation_Interface = {
        node_kind = .Terminal,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.selected_animation = &animation
    uioverlay.context_menu_open(state, uiterminal.terminal_semantic_id(state), {120, 120})
    testing.expect_value(t, menu^.items[1].command, viewmodel.Ui_Context_Command.Paste)
    testing.expect_value(t,
        string(menu^.items[1].label[:menu^.items[1].label_length]), "Paste")
}

// A measured link receives exercise commands in direct mode and expires on recompile.
@(test)
context_menu_targets_visible_exercise_link_in_direct_mode :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    runtime := &state^.ui_runtime
    runtime^.context_menu.active = false
    runtime^.preferences.values.interface.exercise_link_destination = .Builder
    runtime^.preferences.values.interface.text_size_percent = 175
    runtime^.layout.window = {
        width = 320,
        height = 400,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    documents: [1]dynviewmodel.Dynview_Document
    state^.dynview.content.documents = documents[:]
    inlines := [?]dynviewmodel.Dynview_Document_Inline{
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
        },
    }
    state^.dynview.content.document_inlines = inlines[:]
    cache := &state^.dynview.compile_cache
    cache^.document_layout_is_valid = true
    cache^.compiled_revision = 7
    targets := [?]dynviewmodel.Dynview_Document_Layout_Copy_Target{
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
            width = 60,
            height = 30,
        },
    }
    cache^.document_layout_copy_targets = targets[:]
    context_menu_assert_exercise_pointer(t, state)
    testing.expect(t, runtime^.context_menu.row_height >=
        2*theme.ui_font_size(175)+2*uioverlay.CONTEXT_MENU_PADDING)
    cache^.compiled_revision += 1
    testing.expect(t, !uioverlay.context_menu_target_valid(state))
}

// A primary click on the visible exercise chevron opens the destination menu.
@(test)
context_menu_opens_from_exercise_chevron_click :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    runtime := &state^.ui_runtime
    runtime^.context_menu.active = false
    runtime^.preferences.values.interface.exercise_link_destination = .Ask
    state^.julia_interface = &state^.julia_interface_slots[0]
    documents: [1]dynviewmodel.Dynview_Document
    inlines: [1]dynviewmodel.Dynview_Document_Inline = {
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
        },
    }
    targets: [1]dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
            width = 32,
            height = 16,
        },
    }
    state^.dynview.content.documents = documents[:]
    state^.dynview.content.document_inlines = inlines[:]
    cache := &state^.dynview.compile_cache
    cache^.document_layout_is_valid = true
    cache^.compiled_revision = 7
    cache^.document_layout_copy_targets = targets[:]
    visual := uipresentation.prepare_presentation_visual(
        state, runtime^.layout.ui_regions.text_rect)
    indicator := uipresentation.presentation_link_indicator(
        state, visual.selection_view, visual.text_panel, 0)
    point: input.Input_Position = {
        x = indicator.x + indicator.width * 0.5,
        y = indicator.y + indicator.height * 0.5,
    }
    content: ui_dynview.Dynview_Selection_Content = {
        mode = .Semantic_Document,
        revision = 7,
        unit_count = 1,
    }
    request: uipresentation.Presentation_Content_Interaction = {
        selection_view = visual.selection_view,
        original_screen = visual.text_panel,
        mouse_input = {
            mouse_position = point,
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
    }
    uipresentation.presentation_update_selection_mouse(state, request, content)
    request.mouse_input = {
        mouse_position = point,
        mouse_released = {.Left},
    }
    uipresentation.presentation_update_selection_mouse(state, request, content)
    uioverlay.context_menu_prepare(state)
    testing.expect(t, runtime^.context_menu.active)
    testing.expect_value(t, runtime^.context_menu.target,
        uipresentation.presentation_link_semantic_id(state, 12))
    testing.expect_value(t, runtime^.context_menu.items[0].command,
        viewmodel.Ui_Context_Command.Open_In_Builder)
    testing.expect_value(t, runtime^.context_menu.items[1].command,
        viewmodel.Ui_Context_Command.Open_In_Terminal)
}

// Verify the real right-click opening path selects the link rather than the pane.
context_menu_assert_exercise_pointer :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    panel := uiwidgets.text_content_panel(state^.ui_runtime.layout.ui_regions.text_rect)
    frame: input.Input_Frame = {
        window_focused = true,
        mouse_position = {
            x = panel.x+15,
            y = panel.y+15,
        },
        mouse_pressed = {.Right},
        mouse_down = {.Right},
    }
    routed := uioverlay.context_menu_route_pointer(state, frame, false)
    menu := &state^.ui_runtime.context_menu
    testing.expect(t, routed.mouse_pressed == {} && menu^.active)
    testing.expect_value(t,
        menu^.target, uipresentation.presentation_link_semantic_id(state, 12))
    testing.expect_value(t,
        menu^.items[0].command, viewmodel.Ui_Context_Command.Open_In_Builder)
    testing.expect_value(t,
        menu^.items[1].command, viewmodel.Ui_Context_Command.Open_In_Terminal)
    testing.expect(t, uioverlay.context_menu_target_valid(state))
}

// Verify navigation skips disabled rows and remains safe when every row is disabled.
@(test)
context_menu_navigation_is_bounded :: proc(t: ^testing.T) {
    menu: viewmodel.Ui_Context_Menu_State = {
        count = 3,
        focused = 0,
    }
    menu.items[0].enabled = true
    menu.items[2].enabled = true
    uioverlay.context_menu_move(&menu, 1)
    testing.expect_value(t, menu.focused, 2)
    uioverlay.context_menu_move(&menu, 1)
    testing.expect_value(t, menu.focused, 0)
    uioverlay.context_menu_move(&menu, -1, true)
    testing.expect_value(t, menu.focused, 2)
    menu.items[0].enabled = false
    menu.items[2].enabled = false
    uioverlay.context_menu_move(&menu, 1)
    testing.expect_value(t, menu.focused, -1)
}

// Verify outside pointer presses survive dismissal without old-pane focus restoration.
@(test)
context_menu_outside_click_passes_through_once :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    frame: input.Input_Frame = {
        mouse_position = {
            x = 10,
            y = 10,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }
    routed := uioverlay.context_menu_route_pointer(state, frame, false)
    testing.expect(t, !state^.ui_runtime.context_menu.active)
    testing.expect_value(t, routed.mouse_pressed, frame.mouse_pressed)
    testing.expect_value(t, routed.mouse_down, frame.mouse_down)
    testing.expect(t, state^.ui_runtime.semantic_focus^.logical_focus == {})
}

// Verify item presses stay owned and execute only on matching release.
@(test)
context_menu_item_click_never_reaches_underlying_content :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    pressed: input.Input_Frame = {
        mouse_position = {
            x = 130,
            y = 135,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }
    routed := uioverlay.context_menu_route_pointer(state, pressed, false)
    testing.expect(t, routed.mouse_pressed == {} && routed.mouse_down == {})
    released := pressed
    released.mouse_pressed = {}
    released.mouse_down = {}
    released.mouse_released = {.Left}
    routed = uioverlay.context_menu_route_pointer(state, released, false)
    menu := &state^.ui_runtime.context_menu
    testing.expect(t, routed.mouse_released == {} && !menu^.active)
    testing.expect_value(t, menu^.pending, viewmodel.Ui_Context_Command.Copy)
    testing.expect_value(t, state^.ui_runtime.semantic_focus^.logical_focus, menu^.target)
}

// Verify Escape restores the origin while popup keyboard/text never reaches Terminal.
@(test)
context_menu_claims_ordered_keyboard_and_text :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    events: [3]input.Input_Event = {
        {
            kind = .Press,
            key = .Escape,
        },
        {
            kind = .Text,
            codepoint = 'x',
        },
        {
            kind = .Press,
            key = .Enter,
        },
    }
    frame: input.Input_Frame = {
        events = events[:],
    }
    claims: input.Input_Event_Claim_State
    uioverlay.context_menu_route_keyboard(state, frame, &claims)
    testing.expect(t, claims.claimed[0] && claims.claimed[1] && claims.claimed[2])
    testing.expect(t, !state^.ui_runtime.context_menu.active)
    testing.expect_value(t, state^.ui_runtime.context_menu.pending,
        viewmodel.Ui_Context_Command.None)
}

// Verify pointer activation cannot leak same-frame text after closing the popup.
@(test)
context_menu_pointer_activation_claims_remaining_text :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    frame: input.Input_Frame = {
        mouse_position = {
            x = 130,
            y = 135,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }
    _ = uioverlay.context_menu_route_pointer(state, frame, false)
    frame.mouse_pressed = {}
    frame.mouse_down = {}
    frame.mouse_released = {.Left}
    _ = uioverlay.context_menu_route_pointer(state, frame, false)
    events: [1]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'x',
        },
    }
    claims: input.Input_Event_Claim_State
    uioverlay.context_menu_route_keyboard(state, {
        events = events[:],
    }, &claims)
    testing.expect(t, claims.claimed[0])
}

// Verify activation repeat/release is consumed after dismissal and cannot submit input.
@(test)
context_menu_activation_release_stays_owned :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    uioverlay.context_menu_key(
        &state^.ui_runtime.context_menu, state^.ui_runtime.semantic_focus,
        {
            kind = .Press,
            key = .Enter,
        })
    events: [2]input.Input_Event = {
        {
            kind = .Repeat,
            key = .Enter,
        },
        {
            kind = .Release,
            key = .Enter,
        },
    }
    claims: input.Input_Event_Claim_State
    uioverlay.context_menu_route_keyboard(state, {
        events = events[:],
    }, &claims)
    testing.expect(t, claims.claimed[0] && claims.claimed[1])
    testing.expect_value(t,
        state^.ui_runtime.context_menu.swallowed_activation_keys, u8(0))
}

// Verify target replacement and resized geometry invalidate the retained command owner.
@(test)
context_menu_rejects_stale_content_and_geometry :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    testing.expect(t, uioverlay.context_menu_target_valid(state))
    state^.dynview.content.revision += 1
    testing.expect(t, !uioverlay.context_menu_target_valid(state))
    state^.dynview.content.revision -= 1
    state^.ui_runtime.layout.window.width += 1
    testing.expect(t, !uioverlay.context_menu_target_valid(state))
}

// Verify placement is bounded at window edges and reserved chords are exact.
@(test)
context_menu_placement_and_opening_chords :: proc(t: ^testing.T) {
    box := uioverlay.context_menu_place({639, 399}, {160, 72}, {
        width = 640,
        height = 400,
    })
    testing.expect_value(t, box, {
        x = 480,
        y = 328,
        width = 160,
        height = 72,
    })
    testing.expect(t, uioverlay.context_menu_opening_key({
        kind = .Press,
        key = .Menu,
    }))
    testing.expect(t,
        uioverlay.context_menu_opening_key(
            {
                kind = .Press,
                key = .F10,
                modifiers = {.Shift},
            }))
    testing.expect(t, !uioverlay.context_menu_opening_key({
        kind = .Press,
        key = .F10,
    }))
    testing.expect(t, !uioverlay.context_menu_opening_key({
        kind = .Repeat,
        key = .Menu,
    }))
}

// The high shadow remains outside the menu content scissor and restores the stack.
@(test)
context_menu_shadow_precedes_content_scissor :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    state^.ui_runtime.context_menu.count = 0
    vertices: [64]native.Draw_Vertex
    indices: [256]u32
    batches: [4]native.Draw_Batch
    commands: [4]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {640, 400}, {640, 400}))

    uioverlay.draw_encoded_context_menu(state, &encoder)
    testing.expect_value(t, encoder.scissor_count, 1)
    testing.expect_value(t, encoder.statistics.scissor_overflows, u32(0))
    testing.expect_value(t, batches[0].scissor, {
        x = 0,
        y = 0,
        width = 640,
        height = 400,
    })
    testing.expect_value(t, batches[1].scissor, {
        x = 120,
        y = 120,
        width = 160,
        height = 72,
    })
    testing.expect_value(t, vertices[20].color,
        theme.UI_COMPONENT_BACKGROUND_COLOR)
}

// Verify bounded descriptor admission rejects overflow without changing existing rows.
@(test)
context_menu_command_admission_is_atomic :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.count = 0
    for _ in 0..<len(menu^.items) {
        testing.expect(t, uioverlay.context_menu_append_item(state, .Copy, .Context_Copy))
    }
    before := menu^.items
    testing.expect(t, !uioverlay.context_menu_append_item(state, .Paste, .Context_Paste))
    testing.expect_value(t, menu^.count, len(menu^.items))
    testing.expect_value(t, menu^.items, before)
}

// Verify every popup button release stays owned after dismissal, including disabled rows.
@(test)
context_menu_disabled_rows_capture_all_buttons :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    state^.ui_runtime.context_menu.items[0].enabled = false
    frame: input.Input_Frame = {
        mouse_position = {
            x = 130,
            y = 135,
        },
        mouse_pressed = {.Left, .Middle, .Right},
        mouse_down = {.Left, .Middle, .Right},
    }
    routed := uioverlay.context_menu_route_pointer(state, frame, false)
    testing.expect(t, routed.mouse_pressed == {} && routed.mouse_down == {})
    uioverlay.context_menu_close(
        &state^.ui_runtime.context_menu, state^.ui_runtime.semantic_focus, true)
    frame.mouse_pressed = {}
    frame.mouse_down = {}
    frame.mouse_released = {.Left, .Middle, .Right}
    routed = uioverlay.context_menu_route_pointer(state, frame, false)
    testing.expect(t, routed.mouse_released == {})
    testing.expect_value(t, state^.ui_runtime.context_menu.pending,
        viewmodel.Ui_Context_Command.None)
}

// Verify negotiated Terminal mouse reporting and existing capture outrank popup opening.
@(test)
context_menu_terminal_pointer_priority :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    animation: bridgemodel.Euclid_Julia_Animation_Interface = {
        node_kind = .Terminal,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.selected_animation = &animation
    state^.terminal.initialized = true
    state^.terminal.julia_session_ready = true
    state^.terminal.output_interpreter.input_mode = {
        mouse_tracking = .Button,
        mouse_sgr_encoding = true,
    }
    frame: input.Input_Frame = {
        window_focused = true,
        mouse_position = {
            x = 150,
            y = 150,
        },
        mouse_pressed = {.Right},
        mouse_down = {.Right},
    }
    testing.expect_value(t, uioverlay.context_menu_pointer_target(state, frame, false),
        viewmodel.Ui_Node_Id{})
    frame.mouse_modifiers = {.Shift}
    testing.expect_value(t, uioverlay.context_menu_pointer_target(state, frame, false),
        uiterminal.terminal_semantic_id(state))
    testing.expect_value(t, uioverlay.context_menu_pointer_target(state, frame, true),
        viewmodel.Ui_Node_Id{})
    state^.ui_runtime.input.press_owner.active = true
    testing.expect_value(t, uioverlay.context_menu_pointer_target(state, frame, false),
        viewmodel.Ui_Node_Id{})
    state^.terminal.initialized = false
}

// Verify focus loss, hidden panes and replacement foreground owners revoke the menu.
@(test)
context_menu_revokes_invalid_owners :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    storage: [input.INPUT_EVENT_CAPACITY]input.Input_Event
    _ = uioverlay.context_menu_route(state, {
        window_focused = false,
    }, storage[:], false)
    testing.expect(t, !state^.ui_runtime.context_menu.active)
    testing.expect_value(t, state^.ui_runtime.semantic_focus^.logical_focus,
        viewmodel.Ui_Node_Id{})
    state^.ui_runtime.presentation.visible = false
    testing.expect(t, !uioverlay.context_menu_target_valid(state))
    state^.ui_runtime.presentation.visible = true
    animation: bridgemodel.Euclid_Julia_Animation_Interface = {
        node_kind = .Terminal,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.selected_animation = &animation
    uioverlay.context_menu_open(state, uiterminal.terminal_semantic_id(state), {120, 120})
    testing.expect(t, uioverlay.context_menu_target_valid(state))
    state^.shell.operation_id.generation += 1
    testing.expect(t, !uioverlay.context_menu_target_valid(state))
}

// Verify Tab leaves the popup through application traversal rather than Terminal input.
@(test)
context_menu_tab_traverses_from_origin :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    semantic := state^.ui_runtime.semantic_focus
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect_value(t, uisemantics.semantic_register_node(semantic, {
        node = semantic_test_node(
            state^.ui_runtime.context_menu.target, {}, .Presentation, 0),
    }),
        viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(semantic, {
        node = semantic_test_node({
            domain = .Animation_Control,
            local_id = 1,
        }, {}, .Animation_Overlay, 0),
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(semantic),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(semantic)
    uioverlay.context_menu_key(
        &state^.ui_runtime.context_menu, state^.ui_runtime.semantic_focus,
        {
            kind = .Press,
            key = .Tab,
        })
    testing.expect(t, !state^.ui_runtime.context_menu.active)
    testing.expect_value(t, semantic^.logical_focus, snapshot^.nodes[1].id)
}
