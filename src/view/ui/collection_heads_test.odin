#+test
package ui

import collections "../../collections"
import bridgemodel "../../bridge/model"
import testing "core:testing"
import uilibrary "library"
import viewmodel "model"
import userdata "../../persistence/userdata"
import input "../input"
import uisemantics "semantics"
import uuid "core:encoding/uuid"

// F2 starts direct Collection-folder rename and transfers native input focus.
@(test)
tree_collection_f2_starts_transient_name_editor :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    id := tree_collection_f2_test_create(t, &params)
    tree_collection_f2_test_focus(t, &params, id)
    tree_collection_f2_test_issue(t, &params, id)
}

// Set direct Collection-row focus before issuing F2.
tree_collection_f2_test_focus :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    id: uuid.Identifier) {
    state := params^.general_state
    state^.ui_runtime.library.tree.selected_item_id = id
    index := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, id)
    testing.expect(t, index >= 0)
    if index >= 0 {
        state^.ui_runtime.semantic_focus^.logical_focus =
            uilibrary.tree_placement_semantic_id(
                state^.ui_runtime.library.tree.projection.items[index])
    }
    _ = tree_actions_test_semantic_frame(t, params)
}

// Issue F2 and verify direct inline editor admission and native focus.
tree_collection_f2_test_issue :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    id: uuid.Identifier) {
    state := params^.general_state
    tree_collection_f2_test_assert_row(t, params, id)
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = .F2,
    }}
    defer params^.mouse_input.events = nil
    params.mouse_input.events = events[:]
    claims := uisemantics.semantic_route_keyboard(state^.ui_runtime.semantic_focus, {
        events = events[:],
        window_focused = true,
    })
    testing.expect(t, claims.claimed[0])
    _ = tree_actions_test_semantic_frame(t, params)
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t, state^.ui_runtime.library.entry_name.entry_id, id)
    testing.expect(t,
        state^.ui_runtime.input.interaction_frame.effective_focus.kind ==
            viewmodel.Ui_Focus_Kind.Input_Box)
}

// Verify prefill, sharing, and row identity before F2 routing.
tree_collection_f2_test_assert_row :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    id: uuid.Identifier) {
    state := params^.general_state
    active_index := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, id)
    testing.expect(t, active_index >= 0)
    prefill := uilibrary.library_collection_name_prefill(params.collections, id)
    testing.expect(t, prefill.valid)
    testing.expect(t, !state^.ui_runtime.library.search.active)
    testing.expect(t, !state^.ui_runtime.sharing.edit_admission_blocked)
    testing.expect(t, !state^.ui_runtime.sharing.collection_edit_locked)
    focused_row := state^.ui_runtime.semantic_focus^.logical_focus
    testing.expect(t, focused_row == uilibrary.tree_semantic_id() ||
        focused_row.domain == viewmodel.Ui_Node_Domain.Animation_Tree &&
        focused_row.stable_id == id)
    selected_index := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, id)
    testing.expect(t, selected_index >= 0)
    if selected_index >= 0 {
        testing.expect(t,
            state^.ui_runtime.library.tree.projection.items[selected_index].kind ==
                viewmodel.Ui_Tree_Item_Kind.Collection)
    }
}

// Create the root-owned Collection fixture used by direct F2 rename tests.
tree_collection_f2_test_create :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params) -> uuid.Identifier {
    state := params^.general_state
    _ = tree_actions_test_semantic_frame(t, params)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, params)
    testing.expect(t, uilibrary.tree_collection_create(params^))
    return state^.ui_runtime.library.tree.selected_item_id
}

// Head naming shares debounce/flush while empty input preserves accepted text and draft.
@(test)
tree_collection_name_editor_debounce_and_rejection :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    id := state^.ui_runtime.library.tree.selected_item_id
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, "  Teaching  "))
    testing.expect(t, uilibrary.library_entry_name_flush(state))
    testing.expect_value(t, string(params.collections^.collections[1].name), "Teaching")
    testing.expect(t, uilibrary.library_entry_name_begin(state, id, "Teaching"))
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, " \t "))
    testing.expect(t, !uilibrary.library_entry_name_flush(state))
    testing.expect(t, state^.ui_runtime.library.entry_name.admission_failed)
    testing.expect_value(t, string(params.collections^.collections[1].name), "Teaching")
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, "Revised"))
    testing.expect(t, uilibrary.library_entry_name_flush(state))
    testing.expect_value(t, string(params.collections^.collections[1].name), "Revised")
    testing.expect(t, !state^.ui_runtime.library.entry_name.active)
}

// Exact context moves leave an inactive playback selection unchanged.
@(test)
tree_collection_context_move_preserves_off_selection :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    _ = tree_actions_test_semantic_frame(t, &params)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    testing.expect(t, uilibrary.tree_collection_create(params))
    first := state^.ui_runtime.library.tree.selected_item_id
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    testing.expect(t, uilibrary.tree_collection_create(params))
    second := state^.ui_runtime.library.tree.selected_item_id
    state^.ui_runtime.library.tree.selected_item_id = first
    state^.ui_runtime.library.tree.panel = params.list_panel
    state^.ui_runtime.context_menu.library_activation_sample_time_seconds = 1
    state^.ui_runtime.context_menu.library_reorder_commit_time_seconds = 1.25
    testing.expect(t, uilibrary.tree_context_move(
        state, second, collections.Move_Direction.Up, f64(1.25)))
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id, first)
    testing.expect_value(t,
        state^.ui_runtime.library.actions.reorder.owner, second)
    testing.expect_value(t,
        state^.ui_runtime.library.actions.reorder.start_seconds, f64(1.25))
}

// Exact move admission rejects only real sibling boundaries.
@(test)
tree_collection_context_move_rejects_sibling_boundaries :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    first := state^.ui_runtime.library.tree.selected_item_id
    testing.expect(t, !uilibrary.tree_context_move(
        state, first, collections.Move_Direction.Up))
    testing.expect(t, !uilibrary.tree_context_move(
        state, first, collections.Move_Direction.Down))
}

// Collection rename handoff focuses the exact text input without playback selection.
@(test)
tree_collection_context_rename_hands_off_text_focus :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    id := tree_collection_f2_test_create(t, &params)
    playing := state^.ui_runtime.library.tree.selected_item_id
    testing.expect(t, uilibrary.tree_context_collection_rename(state, id))
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
    testing.expect(t, state^.ui_runtime.input.interaction.logical_focus.kind ==
        .Input_Box)
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id,
        playing)
}

// Root creation is admitted without retaining a preselected Collections root.
@(test)
tree_collection_context_create_without_root_preselection :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    state^.ui_runtime.library.tree.selected_item_id = {}
    _ = tree_actions_test_semantic_frame(t, &params)
    before := params.collections^.collection_count
    testing.expect(t, uilibrary.tree_context_collection_create(state))
    testing.expect_value(t, params.collections^.collection_count, before+1)
    testing.expect(t, state^.ui_runtime.library.tree.selected_item_id !=
        viewmodel.TREE_COLLECTIONS_ROOT_ID)
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
}

// Head moves preserve stable nodes and build counts through reversal and narrow layouts.
@(test)
tree_collection_move_is_local_and_retargets_motion :: proc(t: ^testing.T) {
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
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, second, collections.Move_Direction.Up))
    testing.expect(t, first != second)
    testing.expect_value(t, ji.selected_animation, &nodes[1])
}

// Queue rejection leaves accepted head text, order and retained editor unchanged.
@(test)
tree_collection_rename_rejection_retains_dirty_draft :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    id := state^.ui_runtime.library.tree.selected_item_id
    store: userdata.Store
    state^.preferences_runtime.settings_store = &store
    defer state^.preferences_runtime.settings_store = nil
    state^.preferences_runtime.collection_mutation_count = collections.MUTATION_CAPACITY
    testing.expect(t, uilibrary.library_entry_name_edit(state, id, "Rejected"))
    testing.expect(t, !uilibrary.library_entry_name_flush(state))
    testing.expect_value(t,
        string(params.collections^.collections[1].name), "New Collection")
    testing.expect_value(t,
        state^.ui_runtime.library.entry_name.value_length, len("Rejected"))
    testing.expect(t, state^.ui_runtime.library.entry_name.dirty)
}
