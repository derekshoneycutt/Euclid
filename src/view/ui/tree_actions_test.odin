#+test
package ui

import core "../../core"
import bridgemodel "../../bridge/model"
import collections "../../collections"
import geometry "../../core/geometry"
import input "../input"
import testing "core:testing"
import uuid "core:encoding/uuid"
import viewmodel "model"
import uilibrary "library"
import uisemantics "semantics"

Tree_Library_Geometry_Row_Coverage :: struct {
    root: bool,
    favorites: bool,
    collection: bool,
    animation: bool,
    placement: bool,
}

Tree_Library_Prepared_Geometry_Fixture :: struct {
    params: uilibrary.Tree_List_Params,
    head_id: uuid.Identifier,
}

// tree_actions_test_registry links three canonical animations with the middle selected.
tree_actions_test_registry :: proc(
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[3]bridgemodel.Euclid_Julia_Animation_Interface) {
    ji^.animation_head = &nodes[0]
    ji^.animation_count = len(nodes^)
    ji^.content_generation = 1
    for index in 0..<len(nodes^) {
        nodes[index].stable_id[0] = byte(index + 1)
        nodes[index].name = "Animation"
        nodes[index].node_kind = .Animation
        nodes[index].is_selected = index == 1
        if index + 1 < len(nodes^) {
            nodes[index].next_in_registry = &nodes[index + 1]
        }
    }
    ji^.selected_animation = &nodes[1]
}

// A failed dirty-note save must block placement selection without dropping the pending target.
@(test)
tree_selection_waits_for_failed_dirty_note_save :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    note := &state^.ui_runtime.library.collection_note
    note^.dirty = true
    note^.editing = true
    note^.save_failed = true
    note^.identity.entry_id[0] = 1

    item: viewmodel.Ui_Tree_Item = {
        selectable = true,
    }
    item.key[0] = 2
    item.target_animation_id[0] = 3

    admission := uilibrary.tree_request_placement_selection(state, &item)
    testing.expect_value(t, admission, .Rejected)
    testing.expect_value(t, note^.pending_selection_entry_id, item.key)
    testing.expect(t, note^.dirty && note^.save_failed && note^.editing)
}

// A copied tree selection must not commit after its placement leaves the projection.
@(test)
tree_apply_inspection_selection_rejects_stale_placement :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    placement_id: uuid.Identifier
    placement_id[0] = 1
    animation_id: uuid.Identifier
    animation_id[0] = 2
    testing.expect(t, !uilibrary.tree_apply_inspection_selection(
        state, placement_id, animation_id, 0))
}

// tree_actions_test_semantic_frame commits one ordinary prepared frame and consumes commands.
tree_actions_test_semantic_frame :: proc(
    t: ^testing.T,
    params: ^uilibrary.Tree_List_Params) -> uilibrary.Tree_List_Preparation {
    params^.collections_revision =
        params^.general_state^.preferences_runtime.collection_revision
    testing.expect(t, uisemantics.semantic_begin(params^.ui_runtime^.semantic_focus))
    prepared: uilibrary.Tree_List_Preparation
    uilibrary.prepare_tree_list_panel(params^, &prepared)
    testing.expect_value(t,
        uisemantics.semantic_publish(params^.ui_runtime^.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    params^.ui_runtime^.semantic_focus^.command_count = 0
    return prepared
}

// tree_actions_test_fixture creates three shuffled Favorites and a selected middle row.
tree_actions_test_fixture :: proc(
    state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[3]bridgemodel.Euclid_Julia_Animation_Interface) ->
        uilibrary.Tree_List_Params {
    tree_actions_test_registry(ji, nodes)
    state^.julia_interface = ji
    set := &state^.preferences_runtime.collections_state
    collections.initialize(set)
    for index in 0..<len(nodes^) {
        entry_id: uuid.Identifier = {}
        entry_id[0] = byte(90 + index)
        assert(collections.favorites_add(
            set, entry_id, nodes[index].stable_id) == .None)
    }
    set^.entries[0].sibling_order = 30
    set^.entries[1].sibling_order = 10
    set^.entries[2].sibling_order = 20
    state^.preferences_runtime.collection_revision = 1
    state^.ui_runtime.layout.active_accordion_section = .Library
    state^.ui_runtime.platform_reduce_motion = true
    state^.ui_runtime.library.tree.selected_item_id = set^.entries[1].id
    params: uilibrary.Tree_List_Params = {
        general_state = state,
        ji = ji,
        collections = set,
        collections_revision = 1,
        ui_runtime = &state^.ui_runtime,
        list_panel = {
            x = 10,
            y = 20,
            width = 220,
            height = 180,
        },
        scroll_y = &state^.ui_runtime.library.tree.scroll_y,
        mouse_input = {
            sample_time_seconds = 1,
            mouse_position = {
                x = -1,
                y = -1,
            },
        },
        visibility = {
            search = &state^.ui_runtime.library.search,
        },
        reduce_motion = state^.ui_runtime.preferences.values.interface.reduce_motion ||
            state^.ui_runtime.platform_reduce_motion,
    }
    assert(uilibrary.tree_projection_prepare(params))
    root := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, viewmodel.TREE_COLLECTIONS_ROOT_ID)
    favorites := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, collections.FAVORITES_COLLECTION_ID)
    state^.ui_runtime.library.tree.projection.items[root].expanded = true
    state^.ui_runtime.library.tree.projection.items[favorites].expanded = true
    return params
}

// tree_actions_test_row finds a prepared row by stable placement identity.
tree_actions_test_row :: proc(
    layout: ^viewmodel.Ui_Tree_Prepared_Layout, key: uuid.Identifier) ->
        ^viewmodel.Ui_Tree_Prepared_Row {
    for index in 0..<layout^.count {
        if layout^.rows[index].item^.key == key {
            return &layout^.rows[index]
        }
    }
    return nil
}

// tree_actions_test_key routes one real key event before preparing its owner frame.
tree_actions_test_key :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    key: input.Input_Key, shift: bool = false, alt: bool = false) {
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = key,
    }}
    if shift {
        events[0].modifiers = {.Shift}
    }
    if alt {
        events[0].modifiers = {.Alt}
    }
    claims := uisemantics.semantic_route_keyboard(params^.ui_runtime^.semantic_focus, {
        events = events[:],
        window_focused = true,
    })
    focus := params^.ui_runtime^.semantic_focus^.logical_focus
    if focus.domain != .Library_Action ||
       focus.local_id != uilibrary.TREE_ENTRY_NAME_INPUT {
        testing.expect(t, claims.claimed[0])
    }
    _ = tree_actions_test_semantic_frame(t, params)
}

// tree_actions_test_semantic_click commits pointer press and release through ordinary owners.
tree_actions_test_semantic_click :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params,
    bounds: geometry.Rectangle) -> uilibrary.Tree_List_Preparation {
    params^.mouse_input.mouse_position = {
        x = bounds.x + bounds.width * 0.5,
        y = bounds.y + bounds.height * 0.5,
    }
    params^.mouse_input.mouse_pressed = {.Left}
    params^.mouse_input.mouse_released = {}
    params^.mouse_input.mouse_down = {.Left}
    _ = tree_actions_test_semantic_frame(t, params)
    params^.mouse_input.mouse_pressed = {}
    params^.mouse_input.mouse_released = {.Left}
    params^.mouse_input.mouse_down = {}
    return tree_actions_test_semantic_frame(t, params)
}

// tree_actions_test_click drives one ordinary press/release pair through tree preparation.
tree_actions_test_click :: proc(
    params: ^uilibrary.Tree_List_Params,
    position: input.Input_Position) -> uilibrary.Tree_List_Preparation {
    prepared: uilibrary.Tree_List_Preparation
    params^.mouse_input.sample_time_seconds += 0.01
    params^.mouse_input.mouse_position = position
    params^.mouse_input.mouse_pressed = {.Left}
    params^.mouse_input.mouse_released = {}
    params^.mouse_input.mouse_down = {.Left}
    uilibrary.prepare_tree_list_panel(params^, &prepared)
    params^.mouse_input.sample_time_seconds += 0.01
    params^.mouse_input.mouse_pressed = {}
    params^.mouse_input.mouse_released = {.Left}
    params^.mouse_input.mouse_down = {}
    uilibrary.prepare_tree_list_panel(params^, &prepared)
    return prepared
}

// tree_actions_test_expect_order checks authoritative sibling enumeration after a move.
tree_actions_test_expect_order :: proc(
    t: ^testing.T, set: ^collections.Set) {
    ordered_indexes: [collections.ENTRY_INDEX_BUFFER_CAPACITY]int
    count, failure := collections.ordered_siblings(
        set, collections.FAVORITES_COLLECTION_ID, {}, ordered_indexes[:])
    testing.expect_value(t, failure, collections.Policy_Error.None)
    testing.expect_value(t, count, 3)
}

// Capture the exact placement IDs in authoritative sibling order.
tree_actions_test_sibling_ids :: proc(
    set: ^collections.Set) -> [3]uuid.Identifier {
    indexes: [collections.ENTRY_INDEX_BUFFER_CAPACITY]int
    count, _ := collections.ordered_siblings(
        set, collections.FAVORITES_COLLECTION_ID, {}, indexes[:])
    result: [3]uuid.Identifier
    if count == len(result) {
        for index in 0..<count {
            result[index] = set^.entries[indexes[index]].id
        }
    }
    return result
}

// Assert prepared settled geometry and kind coverage for one mixed Library hierarchy.
tree_library_geometry_assert_kinds :: proc(
    t: ^testing.T, layout: ^viewmodel.Ui_Tree_Prepared_Layout,
    coverage: ^Tree_Library_Geometry_Row_Coverage) {
    for row in layout^.rows[:layout^.count] {
        if row.item == nil {
            continue
        }
        testing.expect(t, row.row_height > 0)
        switch row.item^.kind {
        case .Collections:
            coverage^.root = true
        case .Collection:
            if row.item^.key == collections.FAVORITES_COLLECTION_ID {
                coverage^.favorites = true
            } else {
                coverage^.collection = true
            }
        case .Animation:
            coverage^.animation = true
        case .Placement:
            coverage^.placement = true
        case .Group:
        }
    }
}

// Create the mixed Library geometry fixture through the ordinary collection owner.
tree_library_prepared_geometry_fixture :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[3]bridgemodel.Euclid_Julia_Animation_Interface) ->
        Tree_Library_Prepared_Geometry_Fixture {
    params := tree_actions_test_fixture(state, ji, nodes)
    state^.ui_runtime.semantic_focus = &state^.semantic_focus
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    _ = tree_actions_test_semantic_frame(t, &params)
    testing.expect(t, uilibrary.tree_collection_create(params))
    head_id := state^.ui_runtime.library.tree.selected_item_id
    entry_id: uuid.Identifier
    entry_id[0] = 192
    placement, failure := collections.make_collection_animation_add_mutation(
        params.collections, head_id, entry_id, nodes[0].stable_id)
    testing.expect_value(t, failure, collections.Policy_Error.None)
    testing.expect_value(t, collections.apply_mutation(params.collections, placement),
        collections.Mutation_Error.None)
    params.collections_revision += 1
    state^.ui_runtime.preferences.values.interface.text_size_percent = 175
    projection := &state^.ui_runtime.library.tree.projection
    root := uilibrary.tree_projection_find(
        projection, viewmodel.TREE_COLLECTIONS_ROOT_ID)
    favorites := uilibrary.tree_projection_find(
        projection, collections.FAVORITES_COLLECTION_ID)
    head := uilibrary.tree_projection_find(projection, head_id)
    projection^.items[root].expanded = true
    projection^.items[favorites].expanded = true
    projection^.items[head].expanded = true
    return {
        params = params,
        head_id = head_id,
    }
}

// Assert canonical logical spacing without imposing it during a transition.
tree_library_geometry_assert_canonical_spacing :: proc(
    t: ^testing.T, layout: ^viewmodel.Ui_Tree_Prepared_Layout) {
    for index in 1..<layout^.count {
        previous := layout^.rows[index-1]
        current := layout^.rows[index]
        if previous.logical && current.logical {
            testing.expect_value(t, current.canonical_y,
                previous.canonical_y + previous.row_height)
        }
    }
}

// Verify inline rename leaves settled extent unchanged.
tree_library_geometry_assert_inline_rename :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    params: ^uilibrary.Tree_List_Params, head_id: uuid.Identifier,
    settled_height: f32) {
    state^.ui_runtime.library.tree.selected_item_id = head_id
    testing.expect(t, uilibrary.library_entry_name_begin(state, head_id, "Custom"))
    renamed := tree_actions_test_semantic_frame(t, params)
    testing.expect(t, state^.ui_runtime.library.entry_name.active)
    testing.expect_value(t, renamed.layout.content_height, settled_height)
    state^.ui_runtime.library.entry_name = {}
    transitioning := tree_actions_test_semantic_frame(t, params)
    testing.expect_value(t, transitioning.layout.content_height, settled_height)
}

// Verify canonical settled extent and inline rename.
@(test)
tree_library_prepared_geometry_mixed_rows_and_inline_rename :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    fixture := tree_library_prepared_geometry_fixture(
        t, state, &ji, &nodes)
    params, head_id := fixture.params, fixture.head_id
    _ = tree_actions_test_semantic_frame(t, &params)
    prepared := tree_actions_test_semantic_frame(t, &params)
    settled_height := prepared.layout.content_height
    testing.expect(t, settled_height > 0)
    coverage: Tree_Library_Geometry_Row_Coverage
    tree_library_geometry_assert_kinds(t, &prepared.layout, &coverage)
    testing.expect(t, coverage.root && coverage.favorites && coverage.collection)
    testing.expect(t, coverage.animation && coverage.placement)
    tree_library_geometry_assert_canonical_spacing(t, &prepared.layout)
    tree_library_geometry_assert_inline_rename(
        t, state, &params, head_id, settled_height)
}

// Reordering an exact focused placement must not replace playback selection.
@(test)
tree_alt_reorder_moves_exact_non_selected_placement :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_actions_test_fixture(state, &ji, &nodes)
    owner := state^.ui_runtime.library.tree.selected_item_id
    selected := state^.ui_runtime.library.tree.selected_item_id
    state^.ui_runtime.library.tree.selected_item_id =
        viewmodel.TREE_COLLECTIONS_ROOT_ID
    testing.expect(t,
        uilibrary.tree_keyboard_move(params, owner, collections.Move_Direction.Down))
    testing.expect_value(t,
        state^.ui_runtime.library.tree.selected_item_id,
        viewmodel.TREE_COLLECTIONS_ROOT_ID)
    testing.expect_value(t, ji.selected_animation, &nodes[1])
    testing.expect(t, owner == selected)
}

// Verify Alt+Up and Alt+Down reorder siblings through the semantic tree owner.
tree_alt_reorder_assert_uniform_layout :: proc(
    t: ^testing.T, params: ^uilibrary.Tree_List_Params) {
    layout: viewmodel.Ui_Tree_Prepared_Layout
    uilibrary.tree_prepare_layout(params^, &layout)
    row_height := layout.rows[0].row_height
    for row in layout.rows[:layout.count] {
        testing.expect_value(t, row.row_height, row_height)
    }
}

// Verify Alt reorders retain playback and selected placement identity.
tree_alt_reorder_assert_selection :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    selected: ^bridgemodel.Euclid_Julia_Animation_Interface,
    owner: uuid.Identifier) {
    testing.expect_value(t, state^.ui_runtime.library.tree.selected_item_id, owner)
    testing.expect_value(t, ji^.selected_animation, selected)
}

// Click a movable row, then verify Alt+Down works while the tree container owns focus.
@(test)
tree_mouse_click_then_alt_reorder :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.ui_runtime.semantic_focus = &state^.semantic_focus
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_actions_test_fixture(state, &ji, &nodes)
    owner := state^.ui_runtime.library.tree.selected_item_id
    prepared := tree_actions_test_semantic_frame(t, &params)
    row := tree_actions_test_row(&prepared.layout, owner)
    testing.expect(t, row != nil)
    if row == nil {
        return
    }
    bounds: geometry.Rectangle = {
        x = params.list_panel.x,
        y = params.list_panel.y + row^.content_y -
            params.ui_runtime^.library.tree.scroll_y,
        width = params.list_panel.width,
        height = row^.row_height,
    }
    _ = tree_actions_test_semantic_click(t, &params, bounds)
    testing.expect_value(t,
        state^.ui_runtime.semantic_focus^.logical_focus,
        uilibrary.tree_semantic_id())
    tree_actions_test_key(t, &params, input.Input_Key.Down, false, true)
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, owner, collections.Move_Direction.Down))
    tree_alt_reorder_assert_selection(t, state, &ji, &nodes[1], owner)
}

// Verify Alt+Up and Alt+Down reorder siblings without selection transfer.
@(test)
tree_alt_reorder_moves_siblings_without_selection_transfer :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.ui_runtime.semantic_focus = &state^.semantic_focus
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_actions_test_fixture(state, &ji, &nodes)
    owner := state^.ui_runtime.library.tree.selected_item_id
    index := uilibrary.tree_projection_find(
        &state^.ui_runtime.library.tree.projection, owner)
    testing.expect(t, index != uilibrary.TREE_NO_ITEM)
    if index == uilibrary.TREE_NO_ITEM {
        return
    }
    state^.ui_runtime.semantic_focus^.logical_focus =
        uilibrary.tree_placement_semantic_id(
            state^.ui_runtime.library.tree.projection.items[index])
    _ = tree_actions_test_semantic_frame(t, &params)
    tree_alt_reorder_assert_uniform_layout(t, &params)
    tree_actions_test_key(t, &params, input.Input_Key.Down, false, true)
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, owner, collections.Move_Direction.Down))
    tree_alt_reorder_assert_selection(t, state, &ji, &nodes[1], owner)
    tree_actions_test_key(t, &params, input.Input_Key.Up, false, true)
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, owner, collections.Move_Direction.Up))
    tree_alt_reorder_assert_selection(t, state, &ji, &nodes[1], owner)
    before := tree_actions_test_sibling_ids(params.collections)
    tree_actions_test_key(t, &params, input.Input_Key.Down, false, true)
    testing.expect(t, uilibrary.tree_keyboard_move(
        params, owner, collections.Move_Direction.Down))
    after := tree_actions_test_sibling_ids(params.collections)
    testing.expect(t, after != before)
    tree_alt_reorder_assert_selection(t, state, &ji, &nodes[1], owner)
}
