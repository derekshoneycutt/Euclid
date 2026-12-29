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
import uuid "core:encoding/uuid"
import uilibrary "library"
import collectionmodel "../../collections"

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

// Verify shortcut hints are bounded, orthogonal, and absent from legacy menus.
@(test)
context_menu_shortcut_admission :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.count = 0
    testing.expect(t, uioverlay.context_menu_append_item(
        state, .Library_Move_Up, .Library_Move_Up, .Library_Shortcut_Move_Up))
    item := &menu^.items[0]
    testing.expect_value(t, string(item^.label[:item^.label_length]), "Move Up")
    testing.expect_value(t, string(item^.shortcut[:item^.shortcut_length]), "Alt+↑")
    menu^.count = 0
    testing.expect(t, uioverlay.context_menu_append_item(
        state, .Copy, .Context_Copy))
    testing.expect_value(t, menu^.items[0].shortcut_length, 0)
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

// Verify pointer UUIDs outrank the independent roving Library keyboard target.
@(test)
context_menu_library_pointer_and_keyboard_targets :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    row_a: uuid.Identifier
    row_b: uuid.Identifier
    row_a[0] = 101
    row_b[0] = 102
    testing.expect(t, viewmodel.ui_tree_projection_add_node(projection, {
        key = row_a,
        kind = .Animation,
        selectable = true,
    }, "A") != viewmodel.UI_TREE_NO_ITEM)
    testing.expect(t, viewmodel.ui_tree_projection_add_node(projection, {
        key = row_b,
        kind = .Animation,
        selectable = true,
    }, "B") != viewmodel.UI_TREE_NO_ITEM)
    tree := &state^.ui_runtime.library.tree
    tree.visible_row_count = 2
    tree.visible_rows[0] = {
        entry_id = row_a,
        clip_bounds = {
            x = 10,
            y = 20,
            width = 100,
            height = 20,
        },
    }
    tree.visible_rows[1] = {
        entry_id = row_b,
        clip_bounds = {
            x = 10,
            y = 40,
            width = 100,
            height = 20,
        },
    }
    state^.ui_runtime.layout.active_accordion_section = .Library
    state^.ui_runtime.semantic_focus^.active_tree_item = row_b
    frame: input.Input_Frame = {
        window_focused = true,
        mouse_position = {
            x = 15,
            y = 25,
        },
    }
    target := uioverlay.context_menu_pointer_target(state, frame, false)
    testing.expect_value(t, target.stable_id, row_a)
    target_container: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target_container))
    testing.expect_value(t, state^.ui_runtime.context_menu.library_entry_id, row_b)
}

// Add a projected row and its visible snapshot to the popup fixture together.
context_menu_test_publish_library_row :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    item: viewmodel.Ui_Tree_Item, label: string) -> int {
    tree := &state^.ui_runtime.library.tree
    index := viewmodel.ui_tree_projection_add_node(&tree^.projection, item, label)
    if !testing.expect(t, index != viewmodel.UI_TREE_NO_ITEM) {
        return index
    }
    row := tree^.visible_row_count
    tree^.visible_rows[row] = {
        entry_id = item.key,
        clip_bounds = {
            x = 10,
            y = 20 + 20 * f32(row),
            width = 100,
            height = 20,
        },
    }
    tree^.visible_row_count += 1
    state^.ui_runtime.layout.active_accordion_section = .Library
    return index
}

// Library refresh preserves the canonical commands without Presentation content.
@(test)
context_menu_library_refresh_preserves_exact_matrix :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    canonical: uuid.Identifier
    canonical[0] = 109
    testing.expect(t,
        collectionmodel.initialize(&state^.preferences_runtime.collections_state))
    node: bridgemodel.Euclid_Julia_Animation_Interface = {
        stable_id = canonical,
        node_kind = .Animation,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.animation_head = &node
    state^.julia_interface^.animation_count = 1

    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    _ = context_menu_test_publish_library_row(t, state, {
        key = canonical,
        target_animation_id = canonical,
        kind = .Animation,
        selectable = true,
    }, "Canonical")
    target: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = canonical,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target))
    menu := &state^.ui_runtime.context_menu
    testing.expect_value(t, menu^.count, 2)
    testing.expect_value(t, menu^.items[0].command,
        viewmodel.Ui_Context_Command.Library_Open)
    testing.expect_value(t, menu^.items[1].command,
        viewmodel.Ui_Context_Command.Library_Toggle_Favorite)
    uioverlay.context_menu_refresh(state)
    testing.expect(t, menu^.items[0].enabled)
    testing.expect(t, menu^.items[1].enabled)
    node.node_kind = .Builder
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target))
    testing.expect_value(t, menu^.count, 1)
}

// Library refresh keeps the exact Favorites placement actions, not an asset toggle.
@(test)
context_menu_library_refresh_preserves_favorites_placement :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    set := &state^.preferences_runtime.collections_state
    testing.expect(t, collectionmodel.initialize(set))
    entry, animation: uuid.Identifier
    entry[0], animation[0] = 110, 111
    testing.expect_value(t, collectionmodel.favorites_add(set, entry, animation),
        collectionmodel.Policy_Error.None)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    _ = context_menu_test_publish_library_row(t, state, {
        key = entry,
        target_animation_id = animation,
        kind = .Placement,
        selectable = true,
    }, "Favorite")
    target: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = entry,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target))
    uioverlay.context_menu_refresh(state)
    menu := &state^.ui_runtime.context_menu
    expected := [?]viewmodel.Ui_Context_Command{
        .Library_Open, .Library_Edit_Placement, .Library_Move_Up,
        .Library_Move_Down, .Library_Remove_Placement,
    }
    testing.expect_value(t, menu^.count, len(expected))
    for command, index in expected {
        testing.expect_value(t, menu^.items[index].command, command)
    }
    testing.expect(t, menu^.items[0].enabled)
}

// Custom placements publish every placement command and disable unavailable sibling moves.
@(test)
context_menu_library_custom_placement_full_matrix :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    set := &state^.preferences_runtime.collections_state
    testing.expect(t, collectionmodel.initialize(set))
    collection_id, first_entry, second_entry, animation, second_animation: uuid.Identifier
    collection_id[0] = 121
    first_entry[0], second_entry[0] = 122, 123
    animation[0], second_animation[0] = 124, 125
    create, create_error := collectionmodel.make_collection_create_mutation(
        set, collection_id, "Custom")
    testing.expect_value(t, create_error, collectionmodel.Policy_Error.None)
    testing.expect_value(t,
        collectionmodel.apply_mutation(set, create), collectionmodel.Mutation_Error.None)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    animations := [?]uuid.Identifier{animation, second_animation}
    entries := [?]uuid.Identifier{first_entry, second_entry}
    for entry, index in entries {
        add, failure := collectionmodel.make_collection_animation_add_mutation(
            set, collection_id, entry, animations[index])
        testing.expect_value(t, failure, collectionmodel.Policy_Error.None)
        testing.expect_value(t, collectionmodel.apply_mutation(set, add),
            collectionmodel.Mutation_Error.None)
        _ = context_menu_test_publish_library_row(t, state, {
            key = entry,
            target_animation_id = animations[index],
            kind = .Placement,
            selectable = true,
        }, "Placement")
    }
    target: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = first_entry,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target))
    menu := &state^.ui_runtime.context_menu
    context_menu_test_custom_placement_items(t, menu)
}

// Verify custom-placement commands and the advertised Board Edit shortcut.
context_menu_test_custom_placement_items :: proc(
    t: ^testing.T, menu: ^viewmodel.Ui_Context_Menu_State) {
    testing.expect(t, menu^.count == 6)
    up_enabled, down_enabled := false, false
    edit_count, remove_count, favorite_count := 0, 0, 0
    for &item in menu^.items[:menu^.count] {
        if item.command == .Library_Move_Up {
            up_enabled = item.enabled
        } else if item.command == .Library_Move_Down {
            down_enabled = item.enabled
        } else if item.command == .Library_Edit_Placement {
            edit_count += 1
            testing.expect_value(t, string(item.shortcut[:item.shortcut_length]), "F2")
        } else if item.command == .Library_Remove_Placement {
            remove_count += 1
        } else if item.command == .Library_Toggle_Favorite {
            favorite_count += 1
        }
    }
    testing.expect(t, !up_enabled)
    testing.expect(t, down_enabled)
    testing.expect_value(t, edit_count, 1)
    testing.expect_value(t, remove_count, 1)
    testing.expect_value(t, favorite_count, 1)
}

// Collection folders publish Rename, both Moves, and Delete even at edit locks.
@(test)
context_menu_library_collection_full_matrix :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    set := &state^.preferences_runtime.collections_state
    testing.expect(t, collectionmodel.initialize(set))
    first_collection, second_collection: uuid.Identifier
    first_collection[0], second_collection[0] = 131, 132
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    names := [?]string{"First", "Second"}
    ids := [?]uuid.Identifier{first_collection, second_collection}
    for id, index in ids {
        create, failure := collectionmodel.make_collection_create_mutation(
            set, id, names[index])
        testing.expect_value(t, failure, collectionmodel.Policy_Error.None)
        testing.expect_value(t, collectionmodel.apply_mutation(set, create),
            collectionmodel.Mutation_Error.None)
        _ = context_menu_test_publish_library_row(t, state, {
            key = id,
            kind = .Collection,
            selectable = true,
        }, names[index])
    }
    target: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = first_collection,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, target))
    menu := &state^.ui_runtime.context_menu
    expected := [?]viewmodel.Ui_Context_Command{
        .Library_Rename_Collection, .Library_Move_Up,
        .Library_Move_Down, .Library_Delete_Collection,
    }
    testing.expect_value(t, menu^.count, len(expected))
    for command, index in expected {
        testing.expect_value(t, menu^.items[index].command, command)
    }
    testing.expect(t, !menu^.items[1].enabled)
    testing.expect(t, menu^.items[2].enabled)
}

// Verify Favorites headings and stale snapshots reject right-click capture.
@(test)
context_menu_library_rejects_heading_without_capture :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    heading: uuid.Identifier
    heading[0] = 103
    testing.expect(t, viewmodel.ui_tree_projection_add_node(projection, {
        key = heading,
        kind = .Collection,
        selectable = true,
    }, "Favorites") != viewmodel.UI_TREE_NO_ITEM)
    tree := &state^.ui_runtime.library.tree
    tree.visible_row_count = 1
    tree.visible_rows[0] = {
        entry_id = heading,
        clip_bounds = {
            x = 10,
            y = 20,
            width = 100,
            height = 20,
        },
    }
    state^.ui_runtime.layout.active_accordion_section = .Library
    state^.ui_runtime.context_menu.active = false
    frame: input.Input_Frame = {
        window_focused = true,
        mouse_position = {
            x = 15,
            y = 25,
        },
        mouse_pressed = {.Right},
        mouse_down = {.Right},
    }
    routed := uioverlay.context_menu_route_pointer(state, frame, false)
    testing.expect(t, routed.mouse_pressed == {.Right})
    testing.expect(t, !state^.ui_runtime.context_menu.active)
}

// Verify stale and overwritten Library activations are rejected exactly once.
@(test)
context_menu_library_activation_is_single_and_stale_checked :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.active = true
    menu^.generation = 7
    menu^.library_entry_id[0] = 104
    menu^.count = 2
    menu^.items[0] = {
        command = .Library_Open,
        enabled = true,
    }
    menu^.items[1] = {
        command = .Library_Open,
        enabled = true,
    }
    uioverlay.context_menu_activate(menu, state^.ui_runtime.semantic_focus, 0, 12.5, 2)
    pending_generation := menu^.library_activation_popup_generation
    uioverlay.context_menu_activate(menu, state^.ui_runtime.semantic_focus, 1, 13.5, 3)
    testing.expect_value(t, menu^.library_activation_popup_generation,
        pending_generation)
    testing.expect_value(t, menu^.library_activation_sample_time_seconds, f64(12.5))
    testing.expect_value(t, menu^.library_activation_press_click_count, u8(2))
    menu^.library_activation_popup_generation = 8
    tree := &state^.ui_runtime.library.tree
    tree.visible_row_count = 0
    testing.expect(t, !uioverlay.context_menu_library_activation_valid(state))
}

// Mouse press and mouse release retain separate guard and reorder-start timestamps.
@(test)
context_menu_mouse_move_activation_uses_release_commit_time :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.active = true
    menu^.generation = 7
    menu^.count = 1
    menu^.items[0] = {
        command = .Library_Move_Down,
        enabled = true,
    }
    press_time: f64 = 1.25
    commit_time: f64 = 1.26
    menu^.library_reorder_commit_time_seconds = commit_time
    uioverlay.context_menu_activate(
        menu, state^.ui_runtime.semantic_focus, 0, press_time, u8(1))
    testing.expect_value(t,
        menu^.pending, viewmodel.Ui_Context_Command.Library_Move_Down)
    testing.expect_value(t,
        menu^.library_activation_sample_time_seconds, f64(1.25))
    testing.expect_value(t,
        menu^.library_reorder_commit_time_seconds, f64(1.26))
}

// Removal activation remains popup-local and rejects a second overwrite.
@(test)
context_menu_library_remove_activation_is_latched :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.active = true
    menu^.generation = 9
    menu^.library_entry_id[0] = 107
    menu^.count = 2
    menu^.items[0] = {
        command = .Library_Remove_Placement,
        enabled = true,
    }
    menu^.items[1] = {
        command = .Library_Remove_Placement,
        enabled = true,
    }
    uioverlay.context_menu_activate(
        menu, state^.ui_runtime.semantic_focus, 0, 1.25, 1)
    first_generation := menu^.library_activation_popup_generation
    uioverlay.context_menu_activate(
        menu, state^.ui_runtime.semantic_focus, 1, 2.25, 3)
    testing.expect_value(t,
        menu^.pending, viewmodel.Ui_Context_Command.Library_Remove_Placement)
    testing.expect(t, menu^.active)
    testing.expect_value(t, menu^.library_activation_popup_generation,
        first_generation)
    testing.expect_value(t, menu^.library_activation_sample_time_seconds, f64(1.25))
    testing.expect_value(t, menu^.library_activation_press_click_count, u8(1))
}

// Folder-delete activation stays popup-local and replaces the label only while armed.
@(test)
context_menu_library_delete_activation_is_popup_local :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    collection_id: uuid.Identifier
    collection_id[0] = 108
    menu^.active = true
    menu^.generation = 11
    menu^.library_entry_id = collection_id
    menu^.count = 1
    menu^.items[0] = {
        command = .Library_Delete_Collection,
        enabled = true,
    }
    uioverlay.context_menu_activate(
        menu, state^.ui_runtime.semantic_focus, 0, 1.5, 1)
    testing.expect(t, menu^.active)
    testing.expect_value(t, menu^.pending,
        viewmodel.Ui_Context_Command.Library_Delete_Collection)
    testing.expect_value(t, menu^.library_activation_sample_time_seconds, f64(1.5))
    menu^.library_delete_armed = true
    menu^.library_delete_collection_id = collection_id
    uioverlay.context_menu_refresh_library_delete_label(state, collection_id)
    label := string(menu^.items[0].label[:menu^.items[0].label_length])
    testing.expect(t, label == "Confirm Delete?" ||
        label == "Confirm: permanently delete recording")
    uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, false)
    testing.expect(t, !menu^.library_delete_armed)
    testing.expect_value(t, menu^.library_delete_collection_id,
        uuid.Identifier{})
}

// Verify popup opening preserves selection and exact Open selects the addressed row.
@(test)
context_menu_library_open_preserves_then_selects_exact_row :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect(t, viewmodel.ui_tree_projection_init(projection))
    defer viewmodel.ui_tree_projection_destroy(projection)
    addressed, playing, animation: uuid.Identifier
    addressed[0], playing[0], animation[0] = 105, 106, 107
    set := &state^.preferences_runtime.collections_state
    testing.expect(t, collectionmodel.initialize(set))
    testing.expect_value(t, collectionmodel.favorites_add(set, addressed, animation),
        collectionmodel.Policy_Error.None)
    node: bridgemodel.Euclid_Julia_Animation_Interface = {
        stable_id = animation,
        node_kind = .Animation,
    }
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.julia_interface^.animation_head = &node
    state^.julia_interface^.animation_count = 1
    index := context_menu_test_publish_library_row(t, state, {
        key = addressed,
        target_animation_id = animation,
        kind = .Placement,
        selectable = true,
    }, "Addressed")
    if index == viewmodel.UI_TREE_NO_ITEM {
        return
    }
    tree := &state^.ui_runtime.library.tree
    tree.selected_item_id = playing
    exact: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = addressed,
    }
    testing.expect(t, uioverlay.context_menu_open_at_focus(state, exact))
    testing.expect_value(t, tree.selected_item_id, playing)
    menu := &state^.ui_runtime.context_menu
    testing.expect_value(t,
        menu^.items[0].command, viewmodel.Ui_Context_Command.Library_Open)
    uioverlay.context_menu_activate(menu, state^.ui_runtime.semantic_focus, 0)
    testing.expect(t, uioverlay.context_menu_library_activation_valid(state))
    item := projection^.items[index]
    testing.expect(t, uilibrary.tree_request_placement_selection(
        state, item, false) != .Rejected)
    testing.expect_value(t, tree.selected_item_id, addressed)
}

// Superseded Edit attempts retire without entering or moving focus.
@(test)
context_menu_library_edit_stale_intent_retires :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    library := &state^.ui_runtime.library
    library^.edit_selection_attempt = 2
    library^.edit_intent = {
        active = true,
        selection_attempt = 1,
    }
    uilibrary.library_collection_note_service(state, 0)
    testing.expect(t, !library^.edit_intent.active)
}

// Sharing locks retire a deferred Edit without changing the live note owner.
@(test)
context_menu_library_edit_lock_retires_intent :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    library := &state^.ui_runtime.library
    library^.edit_intent = {
        active = true,
        selection_attempt = library^.edit_selection_attempt,
    }
    state^.ui_runtime.sharing.collection_edit_locked = true
    uilibrary.library_collection_note_service(state, 0)
    testing.expect(t, !library^.edit_intent.active)
    testing.expect(t, !library^.placement_edit.active)
}

// A Ready note from another placement of a shared asset cannot satisfy Edit.
@(test)
context_menu_library_edit_shared_asset_stale_owner :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    library := &state^.ui_runtime.library
    addressed: uuid.Identifier
    addressed[0] = 111
    other: uuid.Identifier
    other[0] = 112
    library^.edit_intent = {
        active = true,
        identity = {
            entry_id = addressed,
        },
        selection_attempt = library^.edit_selection_attempt,
    }
    library^.collection_note.status = .Ready
    library^.collection_note.identity.entry_id = other
    uilibrary.library_collection_note_service(state, 0)
    testing.expect(t, !library^.edit_intent.active)
    testing.expect(t, !library^.placement_edit.active)
}
