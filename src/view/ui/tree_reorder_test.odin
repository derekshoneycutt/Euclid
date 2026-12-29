#+test
package ui

import bridgemodel "../../bridge/model"
import collections "../../collections"
import app_core "../../core"
import testing "core:testing"
import uilibrary "library"
import viewmodel "model"
import log "core:log"

// tree_reorder_test_open prepares position motion.
tree_reorder_test_open :: proc(
    t: ^testing.T,
    params: ^uilibrary.Tree_List_Params) -> uilibrary.Tree_List_Preparation {
    params^.ui_runtime^.platform_reduce_motion = false
    params^.reduce_motion = false
    if params^.ui_runtime^.semantic_focus == nil {
        params^.ui_runtime^.semantic_focus =
            &params^.general_state^.semantic_focus
    }
    owner := params^.ui_runtime^.library.tree.selected_item_id
    index := uilibrary.tree_projection_find(
        &params^.ui_runtime^.library.tree.projection, owner)
    if index >= 0 {
        item := params^.ui_runtime^.library.tree.projection.items[index]
        params^.ui_runtime^.semantic_focus^.logical_focus =
            uilibrary.tree_placement_semantic_id(item)
        params^.ui_runtime^.semantic_focus^.active_tree_item = owner
    }
    return tree_actions_test_semantic_frame(t, params)
}

// tree_reorder_test_move exercises the common owner and updates the caller's projection revision.
tree_reorder_test_move :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    direction: collections.Move_Direction) -> viewmodel.Ui_Tree_Prepared_Layout {
    owner := params^.ui_runtime^.library.tree.selected_item_id
    testing.expect(t, uilibrary.tree_actions_move(params^, owner, direction))
    params^.collections_revision =
        params^.general_state^.preferences_runtime.collection_revision
    layout: viewmodel.Ui_Tree_Prepared_Layout
    uilibrary.tree_prepare_layout(params^, &layout)
    return layout
}

// tree_reorder_test_expect_positions compares sampled positions across a retarget boundary.
tree_reorder_test_expect_positions :: proc(
    t: ^testing.T, before: viewmodel.Ui_Tree_Reorder_Motion,
    after: ^viewmodel.Ui_Tree_Prepared_Layout) {
    for index in 0..<before.count {
        row := before.rows[index]
        other := tree_actions_test_row(after, row.id)
        testing.expect(t, other != nil)
        if other != nil {
            testing.expect(t, abs(other^.content_y - row.from_y) < 0.00001)
        }
    }
}

// Verify endpoint rejection leaves a running exchange untouched and reduced motion snaps it.
@(test)
tree_reorder_rejection_and_reduce_motion_preserve_model :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_actions_test_fixture(state, &ji, &nodes)
    _ = tree_reorder_test_open(t, &params)
    _ = tree_reorder_test_move(t, &params, .Down)
    _ = tree_reorder_test_move(t, &params, .Down)
    before := state^.ui_runtime.library.actions.reorder
    prior_logger := context.logger
    context.logger = log.nil_logger()
    testing.expect(t, !uilibrary.tree_actions_move(params,
        state^.ui_runtime.library.tree.selected_item_id, .Down))
    context.logger = prior_logger
    after := state^.ui_runtime.library.actions.reorder
    testing.expect_value(t, after.active, before.active)
    testing.expect_value(t, after.count, before.count)
    testing.expect_value(t, after.owner, before.owner)
    testing.expect_value(t, after.generation, before.generation)
    for index in 0..<before.count {
        testing.expect_value(t, after.rows[index], before.rows[index])
    }
    state^.ui_runtime.platform_reduce_motion = true
    params.reduce_motion = true
    layout: viewmodel.Ui_Tree_Prepared_Layout
    uilibrary.tree_prepare_layout(params, &layout)
    testing.expect(t, !state^.ui_runtime.library.actions.reorder.active)
    for row in layout.rows[:layout.count] {
        testing.expect_value(t, row.content_y, row.canonical_y)
    }
    _ = tree_reorder_test_move(t, &params, .Up)
    testing.expect(t, !state^.ui_runtime.library.actions.reorder.active)
}

// Apply one interruption between an accepted move and its visual settling.
tree_reorder_test_apply_boundary :: proc(
    boundary: int,
    state: ^app_core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    params: ^uilibrary.Tree_List_Params) {
    switch boundary {
    case 0:
        uilibrary.tree_actions_toggle(
            params^, state^.ui_runtime.library.tree.selected_item_id)
    case 1:
        state^.ui_runtime.library.tree.selected_item_id =
            params^.collections^.entries[0].id
    case 2:
        state^.ui_runtime.layout.active_accordion_section = .Settings
    case 3:
        state^.ui_runtime.library.search.active = true
    case 4:
        ji^.content_generation += 1
    case 5:
        params^.list_panel.width += 10
    case 6:
        parent := uilibrary.tree_projection_find(
            &state^.ui_runtime.library.tree.projection,
            collections.FAVORITES_COLLECTION_ID)
        state^.ui_runtime.library.tree.projection.items[parent].expanded = false
    case 7:
        params^.collections_revision += 1
    }
}

