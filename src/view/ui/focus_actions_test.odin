#+test
package ui

import input "../input"
import testing "core:testing"
import viewmodel "model"
import uilibrary "library"
import bridgemodel "../../bridge/model"
import geometry "../../core/geometry"
import collections "../../collections"
import uuid "core:encoding/uuid"
import uiwidgets "widgets"
import app_core "../../core"

// Native addressed events edit collection heads through their remapped input identity.
@(test)
library_collection_name_accepts_native_text :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    _ = tree_actions_test_semantic_frame(t, &params)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    library_name_test_native_edit(t, params)
}

// Preserve transient preedit and reject another owner before committing native text.
library_name_test_native_edit :: proc(t: ^testing.T, params: uilibrary.Tree_List_Params) {
    draft := &params.ui_runtime^.library.entry_name
    before := draft^.value
    before_length := draft^.value_length
    draft^.input.anchor_byte = 0
    draft^.input.cursor_byte = before_length
    rect: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 30,
    }
    event: input.Input_Event = {
        kind = .Text_Preedit,
        text_length = 3,
        text_target = {
            kind = .Input_Box,
            id = uilibrary.TREE_ENTRY_NAME_INPUT_ID,
        },
    }
    copy(event.text[:3], "名")
    edit := uilibrary.library_entry_name_input_params(
        params, draft^.entry_id, rect, rect, {
            events = []input.Input_Event{event},
        })
    resolved := edit
    _ = uiwidgets.input_box_apply_focused_input(edit, &resolved)
    testing.expect(t, draft^.input.preedit_active)
    testing.expect_value(t, string(draft^.value[:draft^.value_length]),
        string(before[:before_length]))
    event.kind = .Text_Commit
    event.text_target.id += 1
    edit.frame.events = []input.Input_Event{event}
    _ = uiwidgets.input_box_apply_focused_input(edit, &resolved)
    testing.expect(t, draft^.input.preedit_active)
    event.text_target.id = uilibrary.TREE_ENTRY_NAME_INPUT_ID
    edit.frame.events = []input.Input_Event{event}
    update := uiwidgets.input_box_apply_focused_input(edit, &resolved)
    testing.expect(t, update.changed && !draft^.input.preedit_active)
    testing.expect_value(t, string(draft^.value[:draft^.value_length]), "名")
    testing.expect(t, uilibrary.library_entry_name_edit(params.general_state,
        draft^.entry_id, string(draft^.value[:draft^.value_length])))
    entry_id := draft^.entry_id
    testing.expect(t, uilibrary.library_entry_name_flush(params.general_state))
    collection_index := collections.find_collection(params.collections, entry_id)
    testing.expect(t, collection_index >= 0)
    if collection_index >= 0 {
        collection := params.collections^.collections[collection_index]
        testing.expect_value(t, string(collection.name[:collection.name_length]), "名")
    }
}

// Verify selecting another placement flushes exact text and preserves its owned draft.
@(test)
library_entry_name_selection_flush_preserves_exact_text :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    entry_id := state^.ui_runtime.library.tree.selected_item_id
    name := "Compare these"
    testing.expect(t, uilibrary.library_entry_name_begin(
        state, entry_id, "Animation"))
    testing.expect(t, uilibrary.library_entry_name_edit(state, entry_id, name))

    root_index := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection,
        viewmodel.TREE_COLLECTIONS_ROOT_ID)
    testing.expect(t, root_index != uilibrary.TREE_NO_ITEM)
    if root_index == uilibrary.TREE_NO_ITEM {
        return
    }
    uilibrary.tree_select_item(
        params, state^.ui_runtime.library.tree.projection.items[root_index])

    collection_index := collections.find_collection(params.collections, entry_id)
    testing.expect(t, collection_index >= 0)
    if collection_index < 0 {
        return
    }
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id,
        viewmodel.TREE_COLLECTIONS_ROOT_ID)
    testing.expect_value(t,
        string(params.collections^.collections[collection_index].name[
            :params.collections^.collections[collection_index].name_length]), name)
}

// Complete the trailing TeX command without exceeding the name's byte capacity.
library_entry_name_test_complete_unicode_name :: proc(
    t: ^testing.T, params: uilibrary.Tree_List_Params,
    selected: uuid.Identifier, expected: []u8) -> int {
    state := params.general_state
    prefix_length := collections.ENTRY_NAME_MAX_BYTES - len("\\alpha")
    prefill: [collections.ENTRY_NAME_MAX_BYTES]u8
    for index in 0..<prefix_length {
        prefill[index] = 'x'
    }
    copy(prefill[prefix_length:], "\\alpha")
    testing.expect(t, uilibrary.library_entry_name_begin(
        state, selected, string(prefill[:])))
    testing.expect(t, uilibrary.library_entry_name_edit(
        state, selected, string(prefill[:])))

    edit_events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .End,
        },
        {
            kind = .Press,
            key = .Right,
        }}
    rect: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 30,
    }
    input_params := uilibrary.library_entry_name_input_params(
        params, selected, rect, rect, {
            events = edit_events[:],
        })
    input_params.focused = true
    testing.expect(t, input_params.edit_policy.unicode_completion)
    testing.expect(t, uiwidgets.input_box_unicode_enabled(input_params))
    draft := &state^.ui_runtime.library.entry_name
    prepared := uiwidgets.input_box_apply_edit_keyboard(
        input_params.state, input_params.edit_target, input_params.frame, {
            policy = input_params.edit_policy,
        })
    copy(expected[:prefix_length], prefill[:prefix_length])
    copy(expected[prefix_length:], "α")
    expected_length := prefix_length + len("α")
    testing.expect(t, prepared.changed)
    testing.expect_value(t, string(draft^.value[:draft^.value_length]),
        string(expected[:expected_length]))
    testing.expect(t, uilibrary.library_entry_name_edit(
        state, selected, string(draft^.value[:draft^.value_length])))
    testing.expect(t, draft^.dirty)
    return expected_length
}

// Verify the Library editor completes and saves a name at its UTF-8 byte limit.
@(test)
library_entry_name_unicode_completion_saves_within_byte_limit :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    selected := state^.ui_runtime.library.tree.selected_item_id
    expected: [collections.ENTRY_NAME_MAX_BYTES]u8
    expected_length := library_entry_name_test_complete_unicode_name(
        t, params, selected, expected[:])
    rect: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 30,
    }
    enter: [1]input.Input_Event = {{
        kind = .Press,
        key = .Enter,
    }}
    input_params := uilibrary.library_entry_name_input_params(
        params, selected, rect, rect, {
            events = enter[:],
        })
    prepared := uiwidgets.input_box_apply_edit_keyboard(
        input_params.state, input_params.edit_target, input_params.frame, {
            policy = input_params.edit_policy,
        })
    testing.expect(t, prepared.submit_requested)
    testing.expect(t, uilibrary.library_entry_name_flush(state, selected))
    collection_index := collections.find_collection(params.collections, selected)
    testing.expect(t, collection_index >= 0)
    if collection_index < 0 {
        return
    }
    collection := params.collections^.collections[collection_index]
    testing.expect_value(t, string(collection.name[:collection.name_length]),
        string(expected[:expected_length]))
    testing.expect_value(t, collection.name_length, expected_length)
}


// Verify Alt reorder moves the focused Collection and preserves focus identity.
@(test)
semantic_favorites_actions_move_focus_and_boundary :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    first := state^.ui_runtime.library.tree.selected_item_id
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    second := state^.ui_runtime.library.tree.selected_item_id
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, second, collections.Move_Direction.Up))
    testing.expect(t, first != second)
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id, second)
}

// Commit an inline Collection name through the real Enter submit path.
library_collection_name_test_enter_commit :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    id: uuid.Identifier, name: string) {
    testing.expect(t, uilibrary.library_entry_name_edit(params^.general_state, id, name))
    rect: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 30,
    }
    enter: [1]input.Input_Event = {{
        kind = .Press,
        key = .Enter,
    }}
    input_params := uilibrary.library_entry_name_input_params(params^, id, rect, rect, {
        events = enter[:],
    })
    prepared := uiwidgets.input_box_apply_edit_keyboard(
        input_params.state, input_params.edit_target, input_params.frame, {
            policy = input_params.edit_policy,
        })
    testing.expect(t, prepared.submit_requested)
    testing.expect(t, uilibrary.library_entry_name_flush(params^.general_state, id))
    index := collections.find_collection(params^.collections, id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        collection := params^.collections^.collections[index]
        testing.expect_value(t,
            string(collection.name[:collection.name_length]), name)
    }
    testing.expect(t, !params^.general_state^.ui_runtime.library.entry_name.active)
}

// Commit an inline Collection name through ordinary semantic focus blur.
library_collection_name_test_blur_commit :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    id: uuid.Identifier, name: string) {
    testing.expect(t, uilibrary.library_entry_name_edit(params^.general_state, id, name))
    semantic := params^.general_state^.ui_runtime.semantic_focus
    semantic^.logical_focus = uilibrary.tree_semantic_id()
    frame: input.Input_Frame = {
        window_focused = true,
    }
    _ = ui_guard_library_entry_name_focus(params^.general_state, frame)
    index := collections.find_collection(params^.collections, id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        collection := params^.collections^.collections[index]
        testing.expect_value(t,
            string(collection.name[:collection.name_length]), name)
    }
    testing.expect(t, !params^.general_state^.ui_runtime.library.entry_name.active)
}

// Verify tree keyboard navigation reveals focus and Collection F2 commits or discards.
semantic_collection_name_escape_assertion :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    params: ^uilibrary.Tree_List_Params, id: uuid.Identifier) {
    tree_actions_test_key(t, params, .F2)
    _ = tree_actions_test_semantic_frame(t, params)
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, "Discarded"))
    escape: [1]input.Input_Event = {{
        kind = .Press,
        key = .Escape,
    }}
    escape_frame: input.Input_Frame = {
        window_focused = true,
        events = escape[:],
    }
    _ = ui_guard_library_entry_name_focus(state, escape_frame)
    testing.expect(t, !state^.ui_runtime.library.entry_name.active)
    index := collections.find_collection(params.collections, id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        collection := params.collections^.collections[index]
        testing.expect_value(t,
            string(collection.name[:collection.name_length]), "Blurred")
    }
}

// Verify Enter commit and blur commit through the collection-head Name owner.
semantic_collection_name_commit_assertions :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params, id: uuid.Identifier) {
    tree_actions_test_key(t, params, .F2)
    _ = tree_actions_test_semantic_frame(t, params)
    testing.expect(t, params^.general_state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t,
        params^.general_state^.ui_runtime.library.entry_name.entry_id, id)
    library_collection_name_test_enter_commit(t, params, id, "Entered")
    tree_actions_test_key(t, params, .F2)
    _ = tree_actions_test_semantic_frame(t, params)
    testing.expect(t, params^.general_state^.ui_runtime.library.entry_name.active)
    library_collection_name_test_blur_commit(t, params, id, "Blurred")
}

// Verify tree keyboard navigation reveals Collection F2 input and Escape discard.
@(test)
semantic_collection_tree_navigation_reveals_focus_and_escape :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    id := state^.ui_runtime.library.tree.selected_item_id
    semantic := state^.ui_runtime.semantic_focus
    semantic^.logical_focus = uilibrary.tree_semantic_id()
    semantic^.active_tree_item = id
    semantic^.focus_origin = .Pointer
    tree_actions_test_key(t, &params, .Down)
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id, id)
    testing.expect_value(t, semantic^.focus_origin,
        viewmodel.Ui_Focus_Origin.Keyboard)

    testing.expect(t,
        state^.ui_runtime.input.interaction_frame.effective_focus.kind ==
            viewmodel.Ui_Focus_Kind.Input_Box)
    semantic_collection_name_commit_assertions(t, &params, id)

    semantic_collection_name_escape_assertion(t, state, &params, id)
    testing.expect_value(t, semantic^.logical_focus,
        uilibrary.tree_placement_semantic_id(
            state^.ui_runtime.library.tree.projection.items[
                uilibrary.tree_projection_find(
                    &state^.ui_runtime.library.tree.projection, id)]))
}
