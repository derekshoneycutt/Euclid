#+test
package ui

import "core:testing"
import portable "../../accessibility"
import bridgemodel "../../bridge/model"
import collections "../../collections"
import input "../input"
import uilibrary "library"
import viewmodel "model"
import uioverlay "overlay"
import uisemantics "semantics"

// Verify Enter and Escape preserve the editor on rejection and restore exact row identity.
@(test)
rename_accessibility_enter_rejection_and_escape_restore_exact_row :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    id := tree_collection_f2_test_create(t, &params)
    testing.expect(t, uilibrary.tree_context_collection_rename(state, id))
    _ = tree_actions_test_semantic_frame(t, &params)
    editor: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = uilibrary.TREE_ENTRY_NAME_INPUT,
        stable_id = id,
        generation = ji.content_generation,
    }
    testing.expect_value(t, state^.semantic_focus.logical_focus, editor)
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, " \t "))
    params.mouse_input.events = []input.Input_Event{{
        kind = .Press,
        key = .Enter,
    }}
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t, state^.semantic_focus.logical_focus, editor)
    snapshot := uisemantics.semantic_snapshot(&state^.semantic_focus)
    testing.expect(t, uisemantics.semantic_node_index(snapshot, editor) >= 0)
    params.mouse_input.events = nil
    escape: [1]input.Input_Event = {{
        kind = .Press,
        key = .Escape,
    }}
    _ = ui_guard_library_entry_name_focus(state, {
        window_focused = true,
        events = escape[:],
    })
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, !state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t, state^.semantic_focus.logical_focus, viewmodel.Ui_Node_Id{
        domain = .Animation_Tree,
        stable_id = id,
    })
    snapshot = uisemantics.semantic_snapshot(&state^.semantic_focus)
    testing.expect(t, uisemantics.semantic_node_index(snapshot, editor) < 0)
}

// Verify successful Enter removes the editor from publication and restores its exact row.
@(test)
rename_accessibility_enter_commit_retires_editor_and_restores_row :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    id := tree_collection_f2_test_create(t, &params)
    testing.expect(t, uilibrary.tree_context_collection_rename(state, id))
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, "Renamed"))
    params.mouse_input.events = []input.Input_Event{{
        kind = .Press,
        key = .Enter,
    }}
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, !state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t, state^.semantic_focus.logical_focus, viewmodel.Ui_Node_Id{
        domain = .Animation_Tree,
        stable_id = id,
    })
    editor: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = uilibrary.TREE_ENTRY_NAME_INPUT,
        stable_id = id,
        generation = ji.content_generation,
    }
    snapshot := uisemantics.semantic_snapshot(&state^.semantic_focus)
    testing.expect(t, uisemantics.semantic_node_index(snapshot, editor) < 0)
    index := collections.find_collection(params.collections, id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        collection := params.collections^.collections[index]
        testing.expect_value(t,
            string(collection.name[:collection.name_length]), "Renamed")
    }
}

// Verify popup confirmation names change independently from localized shortcut facts.
@(test)
rename_accessibility_menu_confirmation_and_shortcut_projection :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.target, menu^.count = {}, 0
    testing.expect(t, uioverlay.context_menu_append_item(
        state, .Library_Rename_Collection, .Library_Context_Rename,
        .Library_Shortcut_Rename))
    testing.expect(t, uioverlay.context_menu_append_item(
        state, .Library_Delete_Collection, .Library_Delete_Collection))
    testing.expect(t, uisemantics.semantic_begin(&state^.semantic_focus))
    uioverlay.context_menu_publish(state)
    testing.expect_value(t, uisemantics.semantic_publish(&state^.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(&state^.semantic_focus)
    rename := uioverlay.context_menu_id(menu, 1)
    index := uisemantics.semantic_node_index(snapshot, rename)
    testing.expect(t, index >= 0)
    node := snapshot^.nodes[index]
    testing.expect_value(t, string(node.facts.menu.shortcut.bytes[
        :node.facts.menu.shortcut.length]), "F2")
    menu^.library_delete_armed = true
    menu^.library_delete_collection_id[0] = 1
    uioverlay.context_menu_refresh_library_delete_label(
        state, menu^.library_delete_collection_id)
    testing.expect(t, uisemantics.semantic_begin(&state^.semantic_focus))
    uioverlay.context_menu_publish(state)
    testing.expect_value(t, uisemantics.semantic_publish(&state^.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot = uisemantics.semantic_snapshot(&state^.semantic_focus)
    index = uisemantics.semantic_node_index(snapshot, uioverlay.context_menu_id(menu, 2))
    testing.expect(t, index >= 0)
    node = snapshot^.nodes[index]
    testing.expect_value(t, uisemantics.semantic_node_text(
        snapshot, node.label_offset, node.label_length), "Confirm Delete?")
    testing.expect_value(t, node.facts.menu.shortcut.length, 0)
}

// Verify native menu activation retains a token until its owner actually executes it.
@(test)
rename_accessibility_menu_activation_retains_exact_owner_token :: proc(t: ^testing.T) {
    state := context_menu_test_state(t)
    defer context_menu_test_destroy(state)
    menu := &state^.ui_runtime.context_menu
    menu^.target, menu^.count = {}, 0
    testing.expect(t, uioverlay.context_menu_append_item(
        state, .Library_Rename_Collection, .Library_Context_Rename,
        .Library_Shortcut_Rename))
    semantic := &state^.semantic_focus
    request: portable.Action_Request = {
        token = {
            session_generation = 1,
            value = 7,
        },
        target = {
            native_id = 9,
            publication_generation = 1,
        },
        kind = .Activate,
        completion = .Commit,
        deadline_ns = 100,
    }
    semantic^.commands[0] = {
        target = uioverlay.context_menu_id(menu, 1),
        kind = .Activate,
        accessibility = request,
    }
    semantic^.command_count = 1
    uioverlay.context_menu_prepare_commands(state, 1)
    testing.expect_value(t, menu^.library_activation_token, request.token)
    receipt: portable.Action_Receipt
    testing.expect(t, !uisemantics.semantic_accessibility_commit(semantic, &receipt))
}
