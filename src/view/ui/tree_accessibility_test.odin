#+test
package ui

import "core:testing"
import uuid "core:encoding/uuid"
import portable "../../accessibility"
import bridgemodel "../../bridge/model"
import collections "../../collections"
import core "../../core"
import input "../input"
import uilibrary "library"
import viewmodel "model"
import uisemantics "semantics"

// tree_accessibility_fixture prepares ordinary Library focus and a bounded viewport.
tree_accessibility_fixture :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[3]bridgemodel.Euclid_Julia_Animation_Interface) ->
        uilibrary.Tree_List_Params {
    params := tree_actions_test_fixture(state, ji, nodes)
    state^.ui_runtime.semantic_focus = &state^.semantic_focus
    state^.semantic_focus.logical_focus = uilibrary.tree_semantic_id()
    state^.semantic_focus.active_tree_item =
        state^.ui_runtime.library.tree.selected_item_id
    _ = tree_actions_test_semantic_frame(t, &params)
    return params
}

// tree_accessibility_node finds one committed semantic row by exact stable placement.
tree_accessibility_node :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    id: uuid.Identifier) -> ^viewmodel.Ui_Semantic_Node {
    snapshot := uisemantics.semantic_snapshot(semantic)
    target: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = id,
    }
    index := uisemantics.semantic_node_index(snapshot, target)
    if index < 0 {
        return nil
    }
    return &snapshot^.nodes[index]
}

// Verify Alt reordering retains IDs, one Tab stop and coherent sibling positions.
@(test)
tree_accessibility_reorder_keeps_stable_ids_and_positions :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_accessibility_fixture(t, state, &ji, &nodes)
    semantic := &state^.semantic_focus
    owner := state^.ui_runtime.library.tree.selected_item_id
    node := tree_accessibility_node(semantic, owner)
    testing.expect(t, node != nil)
    testing.expect_value(t, node^.position_in_set, u32(1))
    tree_actions_test_key(t, &params, input.Input_Key.Down, false, true)
    node = tree_accessibility_node(semantic, owner)
    testing.expect(t, node != nil)
    testing.expect_value(t, node^.position_in_set, u32(2))
    testing.expect_value(t, node^.set_size, u32(3))
    snapshot := uisemantics.semantic_snapshot(semantic)
    stops := 0
    for item in snapshot^.nodes[:snapshot^.node_count] {
        if item.role == .Tree || item.role == .Tree_Item {
            if .Tab_Stop in item.states {
                stops += 1
                testing.expect(t, item.role == .Tree)
            }
        }
    }
    testing.expect_value(t, stops, 1)
}

// tree_accessibility_request assigns an exact owner token to one reveal command.
tree_accessibility_request :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    target: uuid.Identifier) -> portable.Action_Request {
    semantic^.commands[0] = {
        target = {
            domain = .Animation_Tree,
            stable_id = target,
        },
        kind = .Scroll_Into_View,
        accessibility = {
            token = {
                session_generation = 1,
                value = 1,
            },
            target = {
                native_id = 9,
                publication_generation = 1,
            },
            kind = .Scroll_Into_View,
            completion = .Commit,
            deadline_ns = 100,
        },
    }
    semantic^.command_count = 1
    return semantic^.commands[0].accessibility
}

// Verify reveal commits scrolling without moving focus and hidden targets become stale.
@(test)
tree_accessibility_reveal_and_collapse_revalidate_targets :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_accessibility_fixture(t, state, &ji, &nodes)
    params.list_panel.height = 48
    semantic := &state^.semantic_focus
    target := params.collections^.entries[0].id
    prior := semantic^.active_tree_item
    request := tree_accessibility_request(semantic, target)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    prepared: uilibrary.Tree_List_Preparation
    uilibrary.prepare_tree_list_panel(params, &prepared)
    testing.expect(t, params.scroll_y^ > 0)
    testing.expect_value(t, semantic^.active_tree_item, prior)
    receipt: portable.Action_Receipt
    testing.expect(t, uisemantics.semantic_accessibility_commit(semantic, &receipt))
    testing.expect_value(t, receipt.token, request.token)
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Applied)
    projection := &state^.ui_runtime.library.tree.projection
    favorites := uilibrary.tree_projection_find(
        projection, collections.FAVORITES_COLLECTION_ID)
    projection^.items[favorites].expanded = false
    _ = tree_actions_test_semantic_frame(t, &params)
    hidden := tree_accessibility_node(semantic, target)
    testing.expect(t, hidden == nil || .Visible not_in hidden^.states)
    request = tree_accessibility_request(semantic, target)
    testing.expect(t, uisemantics.semantic_begin(semantic))
    uilibrary.prepare_tree_list_panel(params, &prepared)
    testing.expect(t, uisemantics.semantic_accessibility_commit(semantic, &receipt))
    testing.expect_value(t, receipt.token, request.token)
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Stale)
}
