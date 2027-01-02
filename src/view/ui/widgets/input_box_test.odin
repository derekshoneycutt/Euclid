package uiwidgets

import input "../../input"
import testing "core:testing"
import viewmodel "../model"
import uisemantics "../semantics"

// Verify reusable input boxes publish only their caller-supplied control relation.
@(test)
input_box_semantics_use_owner_control_relation :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    owner: viewmodel.Ui_Press_Owner_State
    input_state: viewmodel.Ui_Input_Box_State
    target: viewmodel.Ui_Node_Id = {
        domain = .Gif_Control,
        local_id = 8,
    }
    params: Input_Box_Params = {
        rect = {
            x = 0,
            y = 0,
            width = 120,
            height = 24,
        },
        clip_rect = {
            x = 0,
            y = 0,
            width = 120,
            height = 24,
        },
        descriptor = {
            id = target,
            text = "saved.gif",
            mode = .Read_Only,
        },
        semantic_focus = semantic,
        state = &input_state,
        column_advance = 8,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = input_box_prepare(params, &owner)
    snapshot := uisemantics.semantic_staging_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot, target)
    testing.expect(t, index >= 0)
    if index < 0 {
        return
    }
    testing.expect_value(t, snapshot^.nodes[index].controls, viewmodel.Ui_Node_Id{})
    params.controls = {
        domain = .Animation_Tree,
        local_id = 73,
    }
    testing.expect(t, uisemantics.semantic_begin(semantic))
    _ = input_box_prepare(params, &owner)
    snapshot = uisemantics.semantic_staging_snapshot(semantic)
    index = uisemantics.semantic_node_index(snapshot, target)
    testing.expect(t, index >= 0)
    if index >= 0 {
        testing.expect_value(t, snapshot^.nodes[index].controls, params.controls)
    }
}

// input_box_test_frame creates one ordered keyboard frame for pure widget tests.
input_box_test_frame :: proc(events: []input.Input_Event) -> input.Input_Frame {
    return {
        events = events,
    }
}

// Verify content publication resets selection to the UTF-8 text end exactly once.
@(test)
input_box_content_revision_reconciles_to_end :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 1,
        anchor_byte = 1,
    }
    testing.expect(t, input_box_reconcile_content(&state, "aé", 4))
    testing.expect_value(t, state.cursor_byte, len("aé"))
    testing.expect_value(t, state.anchor_byte, len("aé"))
    testing.expect(t, !input_box_reconcile_content(&state, "aé", 4))
}

// Verify navigation advances by UTF-8 codepoints and Shift preserves its anchor.
@(test)
input_box_keyboard_navigation_is_utf8_safe :: proc(t: ^testing.T) {
    text := "aéz"
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len(text),
        anchor_byte = len(text),
    }
    events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .Left,
        },
        {
            kind = .Repeat,
            key = .Left,
            modifiers = {.Shift},
        },
    }
    _ = input_box_apply_keyboard(&state, text, input_box_test_frame(events[:]))
    testing.expect_value(t, state.anchor_byte, len("aé"))
    testing.expect_value(t, state.cursor_byte, len("a"))
}

// Verify select-all and copy report an ordered borrowed-text range without mutation.
@(test)
input_box_keyboard_select_all_and_copy :: proc(t: ^testing.T) {
    text := "/tmp/euclid.gif"
    state: viewmodel.Ui_Input_Box_State
    events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .A,
            modifiers = {.Control},
        },
        {
            kind = .Press,
            key = .C,
            modifiers = {.Control},
        },
    }
    update := input_box_apply_keyboard(&state, text, input_box_test_frame(events[:]))
    testing.expect(t, update.copy_requested)
    testing.expect_value(t, update.copy_start, 0)
    testing.expect_value(t, update.copy_end, len(text))
}

// Verify text and mutation events cannot alter read-only input-box state.
@(test)
input_box_keyboard_rejects_mutation :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 2,
        anchor_byte = 1,
    }
    events: [3]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'x',
        },
        {
            kind = .Press,
            key = .Backspace,
        },
        {
            kind = .Press,
            key = .Delete,
        },
    }
    _ = input_box_apply_keyboard(&state, "path", input_box_test_frame(events[:]))
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 1)
}

// Verify editable input replaces UTF-8 selections and applies bounded deletion.
@(test)
input_box_edit_keyboard_preserves_utf8_boundaries :: proc(t: ^testing.T) {
    buffer: [8]u8
    copy(buffer[:], "aéz")
    text_length := len("aéz")
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len("aé"),
        anchor_byte = 1,
    }
    events: [2]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'β',
        },
        {
            kind = .Press,
            key = .Backspace,
        },
    }
    update := input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame(events[:]))
    testing.expect(t, update.changed)
    testing.expect_value(t, string(buffer[:text_length]), "az")
    testing.expect_value(t, state.cursor_byte, 1)
}

// Verify multiline insertion normalizes clipboard line endings without partial edits.
@(test)
input_box_multiline_insert_and_clipboard_normalize_lines :: proc(t: ^testing.T) {
    buffer: [24]u8
    copy(buffer[:], "ab")
    text_length := 2
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 1,
        anchor_byte = 1,
    }
    enter: input.Input_Event = {
        kind = .Press,
        key = .Enter,
    }
    update := input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame([]input.Input_Event{enter}), {
        layout = {
            multiline = true,
        },
    })
    testing.expect(t, update.changed)
    testing.expect_value(t, string(buffer[:text_length]), "a\nb")
    testing.expect_value(t, state.cursor_byte, 2)

    paste_buffer: [24]u8
    paste_length := 0
    state.cursor_byte = 0
    state.anchor_byte = 0
    paste: input.Input_Event = {
        kind = .Press,
        key = .V,
        modifiers = {.Control},
    }
    update = input_box_apply_edit_keyboard(&state, {
        bytes = paste_buffer[:],
        length = &paste_length,
    }, input_box_test_frame([]input.Input_Event{paste}), {
        clipboard_text = "first\r\nsecond\rthird",
        layout = {
            multiline = true,
        },
    })
    testing.expect(t, update.changed)
    testing.expect_value(t, string(paste_buffer[:paste_length]),
        "first\nsecond\nthird")
}

// Verify multiline Home/End and vertical movement preserve grapheme-safe columns.
@(test)
input_box_multiline_navigation_tracks_hard_lines :: proc(t: ^testing.T) {
    text := "a\nbc"
    buffer: [16]u8
    copy(buffer[:], text)
    text_length := len(text)
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len(text),
        anchor_byte = len(text),
    }
    up: input.Input_Event = {
        kind = .Press,
        key = .Up,
    }
    down: input.Input_Event = {
        kind = .Press,
        key = .Down,
        modifiers = {.Shift},
    }
    events: [2]input.Input_Event = {up, down}
    _ = input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame(events[:]), {
        layout = {
            multiline = true,
        },
    })
    testing.expect_value(t, state.anchor_byte, 1)
    testing.expect_value(t, state.cursor_byte, len(text))

    state.cursor_byte = len(text)
    home: input.Input_Event = {
        kind = .Press,
        key = .Home,
    }
    end: input.Input_Event = {
        kind = .Press,
        key = .End,
    }
    _ = input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame([]input.Input_Event{home}), {
        layout = {
            multiline = true,
        },
    })
    testing.expect_value(t, state.cursor_byte, 2)
    _ = input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame([]input.Input_Event{end}), {
        layout = {
            multiline = true,
        },
    })
    testing.expect_value(t, state.cursor_byte, len(text))
}

// Verify note-capacity rejection preserves both text and caret.
@(test)
input_box_multiline_capacity_rejects_enter_atomically :: proc(t: ^testing.T) {
    buffer: [4]u8
    copy(buffer[:], "note")
    text_length := 4
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 2,
        anchor_byte = 2,
    }
    enter: input.Input_Event = {
        kind = .Press,
        key = .Enter,
    }
    update := input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame([]input.Input_Event{enter}), {
        layout = {
            multiline = true,
        },
    })
    testing.expect(t, update.edit_rejected)
    testing.expect(t, !update.changed)
    testing.expect_value(t, string(buffer[:text_length]), "note")
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 2)
}

// Verify wrapped display coordinates map consistently between bytes and visual rows.
@(test)
input_box_multiline_wrapping_maps_visual_positions :: proc(t: ^testing.T) {
    text := "abcdef\nxy"
    position := input_box_visual_position(text, 4, 3)
    testing.expect_value(t, position.row, 1)
    testing.expect_value(t, position.column, 1)
    testing.expect_value(t, input_box_visual_boundary(text, 1, 2, 3), 5)
    testing.expect_value(t, input_box_visual_row_count(text, 3), 3)
}

// Verify preedit remains transient and whole commits replace the captured selection.
@(test)
input_box_ime_preedit_and_commit_are_atomic :: proc(t: ^testing.T) {
    buffer: [16]u8
    copy(buffer[:], "ab")
    text_length := 2
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 2,
        anchor_byte = 1,
    }
    target: Input_Box_Edit_Target = {
        bytes = buffer[:],
        length = &text_length,
    }
    preedit: input.Input_Event = {
        kind = .Text_Preedit,
        text_length = 3,
        preedit_start = 0,
        preedit_length = 1,
    }
    copy(preedit.text[:3], "仮")
    _ = input_box_apply_edit_keyboard(
        &state, target, input_box_test_frame([]input.Input_Event{preedit}))
    testing.expect_value(t, string(buffer[:text_length]), "ab")
    testing.expect(t, state.preedit_active)
    blocked: []input.Input_Event = {
        {
            kind = .Press,
            key = .Enter,
        },
        {
            kind = .Press,
            key = .Tab,
        },
        {
            kind = .Press,
            key = .Backspace,
        },
        {
            kind = .Press,
            key = .Left,
        },
        {
            kind = .Press,
            key = .Escape,
        },
    }
    blocked_update := input_box_apply_edit_keyboard(
        &state, target, input_box_test_frame(blocked))
    testing.expect(t, !blocked_update.changed && !blocked_update.submit_requested &&
        !blocked_update.tab_requested)
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 1)
    commit: input.Input_Event = {
        kind = .Text_Commit,
        text_length = 6,
    }
    copy(commit.text[:6], "確定")
    enter: input.Input_Event = {
        kind = .Press,
        key = .Enter,
    }
    ordered_events: [2]input.Input_Event = {commit, enter}
    update := input_box_apply_edit_keyboard(
        &state, target, input_box_test_frame(ordered_events[:]))
    testing.expect(t, update.changed)
    testing.expect(t, update.submit_requested)
    testing.expect_value(t, string(buffer[:text_length]), "a確定")
    testing.expect(t, !state.preedit_active)
}

// Verify blur retires composition and commits from another target are ignored.
@(test)
input_box_ime_target_retirement_and_blur :: proc(t: ^testing.T) {
    buffer: [8]u8
    copy(buffer[:], "ab")
    text_length := 2
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 2,
        anchor_byte = 2,
        preedit_active = true,
        preedit_length = 3,
    }
    copy(state.preedit[:3], "仮")
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 24,
        },
        clip_rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 24,
        },
        descriptor = {
            id = {
                domain = .Library_Control,
                local_id = 7,
            },
            text = "ab",
            mode = .Editable,
        },
        state = &state,
        column_advance = 8,
    }
    _ = input_box_prepare(params, &owner)
    testing.expect(t, !state.preedit_active)

    params.focused = true
    params.edit_target = {
        bytes = buffer[:],
        length = &text_length,
    }
    commit: input.Input_Event = {
        kind = .Text_Commit,
        text_length = 3,
        text_target = {
            kind = .Input_Box,
            id = 8,
        },
    }
    copy(commit.text[:3], "確")
    params.frame = input_box_test_frame([]input.Input_Event{commit})
    resolved := params
    _ = input_box_apply_focused_input(params, &resolved)
    testing.expect_value(t, string(buffer[:text_length]), "ab")
}

// Verify paste rejection is atomic while prior cut and later submission remain ordered.
@(test)
input_box_edit_keyboard_reports_cut_paste_and_submit :: proc(t: ^testing.T) {
    buffer: [6]u8
    copy(buffer[:], "abcd")
    text_length := 4
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 3,
        anchor_byte = 1,
    }
    events: [3]input.Input_Event = {
        {
            kind = .Press,
            key = .X,
            modifiers = {.Control},
        },
        {
            kind = .Press,
            key = .V,
            modifiers = {.Control},
        },
        {
            kind = .Press,
            key = .Enter,
        },
    }
    update := input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &text_length,
    }, input_box_test_frame(events[:]), {
        clipboard_text = "ééé",
    })
    testing.expect(t, update.copy_requested && update.changed)
    testing.expect_value(t, update.copy_start, 1)
    testing.expect_value(t, update.copy_end, 3)
    testing.expect(t, update.edit_rejected)
    testing.expect_value(t, string(buffer[:text_length]), "ad")
    testing.expect_value(t, state.cursor_byte, 1)
    testing.expect_value(t, state.anchor_byte, 1)
    testing.expect(t, update.submit_requested)
}

// Verify rejected bounded edits preserve source and selection and reject line breaks.
@(test)
input_box_edit_rejection_preserves_state :: proc(t: ^testing.T) {
    buffer: [4]u8
    copy(buffer[:], "abcd")
    length := 4
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 2,
        anchor_byte = 1,
    }
    before := buffer
    update: Input_Box_Update
    testing.expect(t, !input_box_replace_selection(&state, {
        bytes = buffer[:],
        length = &length,
    }, "wide", &update))
    testing.expect(t, update.edit_rejected)
    testing.expect_value(t, buffer, before)
    testing.expect_value(t, length, 4)
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 1)

    update = {}
    testing.expect(t, !input_box_replace_selection(&state, {
        bytes = buffer[:],
        length = &length,
    }, "a\nb", &update))
    testing.expect(t, update.edit_rejected)
    testing.expect_value(t, buffer, before)
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 1)
}

// Verify selection replacement rejects a range inside a grapheme without clamping it.
@(test)
input_box_edit_rejects_partial_grapheme_selection :: proc(t: ^testing.T) {
    buffer: [16]u8
    source := "e\u0301x"
    copy(buffer[:], source)
    length := len(source)
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len("e\u0301"),
        anchor_byte = 1,
    }
    before := buffer
    update: Input_Box_Update
    testing.expect(t, !input_box_replace_selection(&state, {
        bytes = buffer[:],
        length = &length,
    }, "X", &update))
    testing.expect(t, update.edit_rejected)
    testing.expect_value(t, buffer, before)
    testing.expect_value(t, length, len(source))
    testing.expect_value(t, state.cursor_byte, len("e\u0301"))
    testing.expect_value(t, state.anchor_byte, 1)
}

// Verify an ordinary arrow collapses a selection before further navigation.
@(test)
input_box_keyboard_collapses_selection :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 1,
        anchor_byte = 4,
    }
    left: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Left,
        },
    }
    _ = input_box_apply_keyboard(&state, "path", input_box_test_frame(left[:]))
    testing.expect_value(t, state.cursor_byte, 1)
    testing.expect_value(t, state.anchor_byte, 1)
}

// Verify pointer capture creates an ordered selection across a drag.
@(test)
input_box_pointer_drag_selects_borrowed_text :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 10,
            y = 10,
            width = 80,
            height = 24,
        },
        descriptor = {
            id = {
                domain = .Library_Control,
                local_id = 8,
            },
            text = "abcdef",
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        pointer_routed = true,
        column_advance = 10,
        frame = {
            mouse_position = {
                x = 24,
                y = 15,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
    }
    _ = input_box_prepare(params, &owner)
    testing.expect(t, owner.active && state.dragging)
    testing.expect_value(t, state.anchor_byte, 1)
    params.frame = {
        mouse_position = {
            x = 44,
            y = 15,
        },
        mouse_released = {.Left},
    }
    _ = input_box_prepare(params, &owner)
    testing.expect_value(t, state.cursor_byte, 3)
    testing.expect(t, !owner.active && !state.dragging)
}

// Verify new content aligns to the end and Home reveals the beginning.
@(test)
input_box_scroll_tracks_caret_navigation :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 0,
            y = 0,
            width = 28,
            height = 24,
        },
        descriptor = {
            id = {
                domain = .Library_Control,
                local_id = 9,
            },
            text = "abcdef",
            mode = .Read_Only,
            content_revision = 1,
        },
        state = &state,
        column_advance = 10,
    }
    _ = input_box_prepare(params, &owner)
    testing.expect_value(t, state.scroll_x, f32(41))
    home: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Home,
        },
    }
    params.focused = true
    params.frame = input_box_test_frame(home[:])
    _ = input_box_prepare(params, &owner)
    testing.expect_value(t, state.scroll_x, f32(0))
}

// Verify compact padding aligns click mapping, Unicode selection, and caret geometry.
@(test)
input_box_compact_padding_aligns_utf8_pointer_selection :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 10,
            y = 20,
            width = 28,
            height = 24,
        },
        clip_rect = {
            x = 0,
            y = 0,
            width = 80,
            height = 60,
        },
        descriptor = {
            text = "a界z",
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        pointer_routed = true,
        padding = .Compact,
        column_advance = 10,
        frame = {
            mouse_position = {
                x = 23,
                y = 32,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
    }
    pressed := input_box_prepare(params, &owner)
    testing.expect_value(t, state.anchor_byte, len("a"))
    testing.expect_value(t, pressed.inner, {
        x = 12,
        y = 20,
        width = 24,
        height = 24,
    })
    testing.expect_value(t, pressed.caret.x, f32(22))

    params.frame = {
        mouse_position = {
            x = 33,
            y = 32,
        },
        mouse_released = {.Left},
    }
    released := input_box_prepare(params, &owner)
    testing.expect_value(t, state.cursor_byte, len("a界"))
    testing.expect_value(t, released.text_geometry.anchor_column, 1)
    testing.expect_value(t, released.text_geometry.cursor_column, 3)
    testing.expect_value(t, released.selection.x, f32(15))
    testing.expect_value(t, released.selection.width, f32(20))
    testing.expect_value(t, released.caret.x, f32(35))
}

// Verify compact padding keeps a narrow field's end caret inside its reveal range.
@(test)
input_box_compact_padding_reveals_caret_with_compact_inset :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 0,
            y = 0,
            width = 28,
            height = 24,
        },
        descriptor = {
            text = "abcdef",
            mode = .Read_Only,
            content_revision = 1,
        },
        state = &state,
        padding = .Compact,
        column_advance = 10,
    }
    prepared := input_box_prepare(params, &owner)
    testing.expect_value(t, state.scroll_x, f32(37))
    testing.expect_value(t, prepared.inner.width, f32(24))
    testing.expect_value(t, prepared.caret.x, f32(25))
}

// Verify compact double-click hit testing selects the intended UTF-8 run.
@(test)
input_box_compact_padding_maps_double_click_run :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params: Input_Box_Params = {
        rect = {
            x = 10,
            y = 20,
            width = 28,
            height = 24,
        },
        descriptor = {
            text = "界+z",
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        pointer_routed = true,
        padding = .Compact,
        column_advance = 10,
        frame = {
            mouse_position = {
                x = 13,
                y = 32,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
            mouse_left_clicks = 2,
        },
    }
    prepared := input_box_prepare(params, &owner)
    testing.expect_value(t, state.anchor_byte, 0)
    testing.expect_value(t, state.cursor_byte, len("界"))
    testing.expect_value(t, prepared.selection.x, f32(12))
    testing.expect_value(t, prepared.selection.width, f32(20))
}

// Verify default padding preserves the existing Library and GIF inset geometry.
@(test)
input_box_default_padding_preserves_existing_inset :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len("aé"),
        anchor_byte = len("a"),
        content_revision = 1,
    }
    params: Input_Box_Params = {
        rect = {
            x = 10,
            y = 20,
            width = 80,
            height = 24,
        },
        clip_rect = {
            x = 5,
            y = 6,
            width = 100,
            height = 90,
        },
        descriptor = {
            text = "aéz",
            mode = .Read_Only,
            content_revision = 1,
        },
        state = &state,
        column_advance = 10,
    }
    prepared := input_box_draw_result(params, false)
    testing.expect_value(t, params.padding, Input_Box_Padding.Default)
    testing.expect_value(t, prepared.inner, {
        x = 14,
        y = 20,
        width = 72,
        height = 24,
    })
    testing.expect_value(t, prepared.text_x, f32(14))
    testing.expect_value(t, prepared.selection.x, f32(24))
    testing.expect_value(t, prepared.selection.width, f32(10))
}

// Verify prepared descriptors expose UTF-8 byte boundaries and codepoint columns.
@(test)
input_box_descriptor_projects_utf8_selection_geometry :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = len("aé"),
        anchor_byte = len("a"),
        content_revision = 3,
    }
    owner: viewmodel.Ui_Press_Owner_State
    result := input_box_prepare({
        rect = {
            x = 10,
            y = 20,
            width = 80,
            height = 24,
        },
        clip_rect = {
            x = 5,
            y = 6,
            width = 100,
            height = 90,
        },
        descriptor = {
            id = {
                domain = .Library_Control,
                local_id = 10,
            },
            text = "aéz",
            mode = .Read_Only,
            cursor_byte = len("aé"),
            anchor_byte = len("a"),
            content_revision = 3,
        },
        state = &state,
        column_advance = 10,
    }, &owner)
    testing.expect_value(t, result.descriptor.cursor_byte, len("aé"))
    testing.expect_value(t, result.descriptor.anchor_byte, len("a"))
    testing.expect_value(t, result.text_geometry.cursor_column, 2)
    testing.expect_value(t, result.text_geometry.anchor_column, 1)
    testing.expect_value(t, result.text_geometry.control.clip_bounds, {
        x = 5,
        y = 6,
        width = 100,
        height = 90,
    })
    testing.expect_value(t, result.text_geometry.selection.width, f32(10))
}

// Verify copied native selection and replacement commands use ordinary edit storage.
@(test)
input_box_semantic_text_actions_preserve_utf8_boundaries :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    id: viewmodel.Ui_Node_Id = {
        domain = .Library_Control,
        local_id = 11,
    }
    buffer: [16]u8
    copy(buffer[:], "aβc")
    length := len("aβc")
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
        cursor_byte = length,
        anchor_byte = length,
    }
    semantic^.commands[0] = {
        target = id,
        kind = .Set_Text_Selection,
        selection_anchor = 1,
        selection_focus = 2,
    }
    semantic^.commands[1] = {
        target = id,
        kind = .Replace_Selected_Text,
        payload_length = 1,
    }
    semantic^.commands[1].payload[0] = 'x'
    semantic^.command_count = 2
    owner: viewmodel.Ui_Press_Owner_State
    result := input_box_prepare({
        rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 24,
        },
        descriptor = {
            id = id,
            text = string(buffer[:length]),
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        semantic_focus = semantic,
        edit_target = {
            bytes = buffer[:],
            length = &length,
        },
        column_advance = 10,
    }, &owner)
    testing.expect(t, result.changed)
    testing.expect_value(t, string(buffer[:length]), "axc")
    testing.expect_value(t, state.cursor_byte, 2)
    testing.expect_value(t, state.anchor_byte, 2)
}

// Verify native full-text replacement ignores the owner's current selection.
@(test)
input_box_semantic_full_text_action_replaces_all :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    id: viewmodel.Ui_Node_Id = {
        domain = .Library_Control,
        local_id = 11,
    }
    buffer: [16]u8
    copy(buffer[:], "old")
    length := 3
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
        cursor_byte = 2,
        anchor_byte = 1,
    }
    semantic^.commands[0] = {
        target = id,
        kind = .Replace_Text,
        payload_length = 3,
    }
    copy(semantic^.commands[0].payload[:], "new")
    semantic^.command_count = 1
    owner: viewmodel.Ui_Press_Owner_State
    result := input_box_prepare({
        rect = {
            x = 0,
            y = 0,
            width = 100,
            height = 24,
        },
        descriptor = {
            id = id,
            text = string(buffer[:length]),
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        semantic_focus = semantic,
        edit_target = {
            bytes = buffer[:],
            length = &length,
        },
        column_advance = 10,
    }, &owner)
    testing.expect(t, result.changed)
    testing.expect_value(t, string(buffer[:length]), "new")
}

// Verify granular owner commands use Unicode offsets and ordinary bounded edit storage.
@(test)
input_box_semantic_granular_unicode_edits :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    id: viewmodel.Ui_Node_Id = {
        domain = .Library_Control,
        local_id = 11,
    }
    buffer: [32]u8
    copy(buffer[:], "Aé🦉")
    length := len("Aé🦉")
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
        cursor_byte = length,
        anchor_byte = length,
    }
    semantic^.commands[0] = {
        target = id,
        kind = .Insert_Text,
        selection_anchor = 2,
        selection_focus = 2,
        payload_length = u16(len("界")),
    }
    copy(semantic^.commands[0].payload[:], "界")
    semantic^.commands[1] = {
        target = id,
        kind = .Delete_Text,
        selection_anchor = 1,
        selection_focus = 2,
    }
    semantic^.command_count = 2
    owner: viewmodel.Ui_Press_Owner_State
    result := input_box_prepare({
        descriptor = {
            id = id,
            text = string(buffer[:length]),
            mode = .Editable,
            content_revision = 1,
        },
        state = &state,
        semantic_focus = semantic,
        edit_target = {
            bytes = buffer[:],
            length = &length,
        },
    }, &owner)
    testing.expect(t, result.changed)
    testing.expect_value(t, string(buffer[:length]), "A界🦉")
}

// Verify read-only descriptor policy wins even when mutable storage is supplied.
@(test)
input_box_descriptor_rejects_read_only_mutation :: proc(t: ^testing.T) {
    buffer: [8]u8
    copy(buffer[:], "path")
    length := 4
    state: viewmodel.Ui_Input_Box_State = {
        cursor_byte = 4,
        anchor_byte = 4,
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    events: [1]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'x',
        },
    }
    result := input_box_prepare({
        descriptor = {
            id = {
                domain = .Gif_Control,
                local_id = 11,
            },
            text = "path",
            mode = .Read_Only,
            content_revision = 1,
        },
        state = &state,
        focused = true,
        frame = input_box_test_frame(events[:]),
        edit_target = {
            bytes = buffer[:],
            length = &length,
        },
    }, &owner)
    testing.expect(t, !result.changed)
    testing.expect_value(t, string(buffer[:length]), "path")
}

// input_box_test_pointer_params borrows text and state for isolated gesture tests.
input_box_test_pointer_params :: proc(
    state: ^viewmodel.Ui_Input_Box_State,
    text: string, clicks: u8, x: f32) -> Input_Box_Params {
    return {
        rect = {
            x = 0,
            y = 0,
            width = 120,
            height = 24,
        },
        clip_rect = {
            x = 0,
            y = 0,
            width = 120,
            height = 24,
        },
        descriptor = {
            id = {
                domain = .Library_Control,
                local_id = 8,
            },
            text = text,
            mode = .Editable,
            content_revision = 1,
        },
        state = state,
        pointer_routed = true,
        column_advance = 10,
        frame = {
            mouse_position = {
                x = x,
                y = 12,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
            mouse_left_clicks = clicks,
        },
    }
}

// Verify double-click runs distinguish identifiers, Unicode, spaces, and punctuation.
@(test)
input_box_double_click_selects_utf8_runs :: proc(t: ^testing.T) {
    cases := [?]struct {text: string, offset, first, last: int}{
        {
            text = "foo_bar42 next",
            offset = 4,
            first = 0,
            last = 9,
        },
        {
            text = "42+17",
            offset = 1,
            first = 0,
            last = 2,
        },
        {
            text = "αβ_界9!",
            offset = len("α"),
            first = 0,
            last = len("αβ_界9"),
        },
        {
            text = "foo...bar",
            offset = 4,
            first = 3,
            last = 6,
        },
        {
            text = "a \t b",
            offset = 2,
            first = 1,
            last = 4,
        },
        {
            text = "a\u00a0\u2003b",
            offset = 1,
            first = 1,
            last = len("a\u00a0\u2003"),
        },
        {
            text = "one two",
            offset = 3,
            first = 3,
            last = 4,
        },
        {
            text = "one two",
            offset = 4,
            first = 4,
            last = 7,
        },
        {
            text = "one two",
            offset = 99,
            first = 4,
            last = 7,
        },
        {
            text = "one two",
            offset = -1,
            first = 0,
            last = 3,
        },
        {
            text = "",
            offset = 0,
            first = 0,
            last = 0,
        },
    }
    for item in cases {
        state: viewmodel.Ui_Input_Box_State
        input_box_select_run(&state, item.text, item.offset)
        testing.expect_value(t, state.anchor_byte, item.first)
        testing.expect_value(t, state.cursor_byte, item.last)
    }
}

// Verify double-click cell hits do not round the right half into the next run.
@(test)
input_box_double_click_hits_character_cells :: proc(t: ^testing.T) {
    cases := [?]struct {x: f32, first, last: int}{
        {
            x = 3,
            first = 0,
            last = 3,
        },
        {
            x = 33,
            first = 0,
            last = 3,
        },
        {
            x = 34,
            first = 3,
            last = 4,
        },
        {
            x = 43,
            first = 3,
            last = 4,
        },
        {
            x = 44,
            first = 4,
            last = 7,
        },
        {
            x = 114,
            first = 4,
            last = 7,
        },
    }
    for item in cases {
        state: viewmodel.Ui_Input_Box_State = {
            content_revision = 1,
        }
        owner: viewmodel.Ui_Press_Owner_State
        params := input_box_test_pointer_params(&state, "one two", 2, item.x)
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, item.first)
        testing.expect_value(t, state.cursor_byte, item.last)
    }
}

// Verify scrolling maps a double click to the visible UTF-8 word without allocation.
@(test)
input_box_double_click_accounts_for_scroll :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
        scroll_x = 40,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params := input_box_test_pointer_params(&state, "one αβ_界9 end", 2, 13)
    params.rect.width = 54
    result := input_box_prepare(params, &owner)
    testing.expect_value(t, result.descriptor.anchor_byte, len("one "))
    testing.expect_value(t, result.descriptor.cursor_byte, len("one αβ_界9"))
    testing.expect_value(t, result.text_geometry.anchor_column, 4)
    testing.expect_value(t, result.text_geometry.cursor_column, 10)
}

// Verify multi-click selections stay fixed across movement and focus-loss release.
@(test)
input_box_multi_click_preserves_selection_until_release :: proc(t: ^testing.T) {
    click_counts := [?]u8{2, 3, 4}
    for clicks in click_counts {
        state: viewmodel.Ui_Input_Box_State = {
            content_revision = 1,
        }
        owner: viewmodel.Ui_Press_Owner_State
        params := input_box_test_pointer_params(&state, "one two", clicks, 49)
        _ = input_box_prepare(params, &owner)
        first := 4 if clicks == 2 else 0
        testing.expect_value(t, state.anchor_byte, first)
        testing.expect_value(t, state.cursor_byte, 7)
        testing.expect(t, state.dragging && state.fixed_selection && owner.active)
        params.frame = {
            mouse_position = {
                x = 14,
                y = 12,
            },
            mouse_down = {.Left},
        }
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, first)
        testing.expect_value(t, state.cursor_byte, 7)
        params.frame = {
            mouse_position = {
                x = -10,
                y = 12,
            },
            mouse_released = {.Left},
            window_focus_changed = true,
            window_focused = false,
        }
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, first)
        testing.expect_value(t, state.cursor_byte, 7)
        testing.expect(t, !owner.active && !state.dragging && !state.fixed_selection)
    }
}

// Verify all-text gestures include hidden content in editable and read-only fields.
@(test)
input_box_triple_click_selects_complete_content :: proc(t: ^testing.T) {
    modes := [?]viewmodel.Ui_Editable_Text_Mode{.Editable, .Read_Only}
    texts := [?]string{"αβ hidden text", ""}
    for mode in modes {
        for text in texts {
            state: viewmodel.Ui_Input_Box_State = {
                content_revision = 1,
                scroll_x = 20,
            }
            owner: viewmodel.Ui_Press_Owner_State
            params := input_box_test_pointer_params(&state, text, 3, 14)
            params.descriptor.mode = mode
            params.rect.width = 28
            params.frame.mouse_down = {}
            params.frame.mouse_released = {.Left}
            result := input_box_prepare(params, &owner)
            testing.expect_value(t, result.descriptor.anchor_byte, 0)
            testing.expect_value(t, result.descriptor.cursor_byte, len(text))
            testing.expect(t, !result.changed && !owner.active)
        }
    }
}

// Verify absent/single-click metadata preserves caret rounding and character dragging.
@(test)
input_box_single_click_metadata_preserves_dragging :: proc(t: ^testing.T) {
    click_counts := [?]u8{0, 1}
    for clicks in click_counts {
        state: viewmodel.Ui_Input_Box_State = {
            content_revision = 1,
        }
        owner: viewmodel.Ui_Press_Owner_State
        params := input_box_test_pointer_params(&state, "one two", clicks, 33)
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, 3)
        testing.expect_value(t, state.cursor_byte, 3)
        testing.expect(t, !state.fixed_selection)
        params.frame = {
            mouse_position = {
                x = 64,
                y = 12,
            },
            mouse_released = {.Left},
        }
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, 3)
        testing.expect_value(t, state.cursor_byte, 6)
    }
}

// Verify multi-click presses cannot bypass routing, bounds, or another press owner.
@(test)
input_box_multi_click_respects_pointer_admission :: proc(t: ^testing.T) {
    for denied in 0..<3 {
        state: viewmodel.Ui_Input_Box_State = {
            content_revision = 1,
            anchor_byte = 1,
            cursor_byte = 1,
        }
        owner: viewmodel.Ui_Press_Owner_State
        params := input_box_test_pointer_params(&state, "one two", 3, 14)
        if denied == 0 {
            params.pointer_routed = false
        } else if denied == 1 {
            params.frame.mouse_position.x = -10
        } else {
            owner = {
                active = true,
                kind = .Input_Box,
                id = 99,
            }
        }
        _ = input_box_prepare(params, &owner)
        testing.expect_value(t, state.anchor_byte, 1)
        testing.expect_value(t, state.cursor_byte, 1)
        testing.expect(t, !state.dragging && !state.fixed_selection)
    }
}

// Verify content publication clears a captured multi-click gesture's interaction state.
@(test)
input_box_revision_clears_multi_click_state :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params := input_box_test_pointer_params(&state, "one two", 2, 14)
    _ = input_box_prepare(params, &owner)
    testing.expect(t, state.fixed_selection)
    testing.expect(t, input_box_reconcile_content(&state, "new", 2))
    testing.expect(t, !state.dragging && !state.fixed_selection)
    testing.expect_value(t, state.anchor_byte, 3)
    testing.expect_value(t, state.cursor_byte, 3)
}

// Verify editing and deletion consume the UTF-8 range selected by a double click.
@(test)
input_box_multi_click_selection_supports_edits :: proc(t: ^testing.T) {
    keys := [?]input.Input_Key{.Space, .Backspace, .Delete}
    for key in keys {
        buffer: [32]u8
        copy(buffer[:], "αβ end")
        length := len("αβ end")
        state: viewmodel.Ui_Input_Box_State = {
            content_revision = 1,
        }
        owner: viewmodel.Ui_Press_Owner_State
        params := input_box_test_pointer_params(&state, string(buffer[:length]), 2, 14)
        _ = input_box_prepare(params, &owner)
        events: [1]input.Input_Event = {
            {
                kind = .Press,
                key = key,
            },
        }
        expected := " end"
        if key == .Space {
            events[0] = {
                kind = .Text,
                codepoint = '界',
            }
            expected = "界 end"
        }
        update := input_box_apply_edit_keyboard(&state, {
            bytes = buffer[:],
            length = &length,
        }, input_box_test_frame(events[:]))
        testing.expect(t, update.changed)
        testing.expect_value(t, string(buffer[:length]), expected)
        testing.expect_value(t, state.anchor_byte, state.cursor_byte)
    }
}

// Verify read-only word selection permits copy/navigation but rejects text mutation.
@(test)
input_box_read_only_double_click_supports_copy_navigation :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params := input_box_test_pointer_params(&state, "αβ end", 2, 14)
    params.descriptor.mode = .Read_Only
    _ = input_box_prepare(params, &owner)
    events: [2]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'x',
        },
        {
            kind = .Press,
            key = .C,
            modifiers = {.Control},
        },
    }
    update := input_box_apply_keyboard(&state, params.descriptor.text,
        input_box_test_frame(events[:]))
    testing.expect(t, update.copy_requested)
    testing.expect_value(t, update.copy_start, 0)
    testing.expect_value(t, update.copy_end, len("αβ"))
    input_box_move_cursor(&state, params.descriptor.text, .Right, false)
    testing.expect_value(t, state.anchor_byte, len("αβ"))
    testing.expect_value(t, state.cursor_byte, len("αβ"))
}

// Verify multi-click ranges reach the existing accessibility selection publication.
@(test)
input_box_multi_click_publishes_semantic_selection :: proc(t: ^testing.T) {
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params := input_box_test_pointer_params(&state, "αβ end", 2, 14)
    params.semantic_focus = semantic
    testing.expect(t, uisemantics.semantic_begin(semantic))
    result := input_box_prepare(params, &owner)
    testing.expect_value(t, result.text_geometry.selection.width, f32(20))
    testing.expect_value(t, result.text_geometry.anchor_column, 0)
    testing.expect_value(t, result.text_geometry.cursor_column, 2)
    snapshot := uisemantics.semantic_staging_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot, params.descriptor.id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        testing.expect_value(t, snapshot^.nodes[index].text_anchor_byte, 0)
        testing.expect_value(t, snapshot^.nodes[index].text_cursor_byte, len("αβ"))
    }
}

// Verify cutting and pasting consume a triple-click selection through bounded storage.
@(test)
input_box_triple_click_supports_cut_paste :: proc(t: ^testing.T) {
    buffer: [32]u8
    copy(buffer[:], "αβ end")
    length := len("αβ end")
    state: viewmodel.Ui_Input_Box_State = {
        content_revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    params := input_box_test_pointer_params(&state, string(buffer[:length]), 3, 14)
    _ = input_box_prepare(params, &owner)
    events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .X,
            modifiers = {.Control},
        },
        {
            kind = .Press,
            key = .V,
            modifiers = {.Control},
        },
    }
    update := input_box_apply_edit_keyboard(&state, {
        bytes = buffer[:],
        length = &length,
    }, input_box_test_frame(events[:]), {
        clipboard_text = "replacement",
    })
    testing.expect(t, update.changed && update.copy_requested)
    testing.expect_value(t, string(update.copied_bytes[:update.copied_length]), "αβ end")
    testing.expect_value(t, string(buffer[:length]), "replacement")
}
