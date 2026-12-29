package uilibrary

import core "../../../core"
import collections "../../../collections"
import geometry "../../../core/geometry"
import theme "../theme"
import viewmodel "../model"
import viewpreferences "../../preferences"
import log "core:log"
import uuid "core:encoding/uuid"

TREE_ENTRY_NAME_INPUT_ID :: 6411

// tree_actions_close_context flushes an owned name before discarding transient action state.
tree_actions_close_context :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    state: ^core.Euclid_General_State = nil) -> bool {
    if runtime == nil {
        return true
    }
    runtime^.library.actions.delete_confirmation = {}
    if state != nil {
        if !library_entry_name_flush(state) {
            return false
        }
    } else if runtime^.library.entry_name.active &&
        runtime^.library.entry_name.dirty {
        log.error("library_actions_close_blocked_by_unflushed_name")
        return false
    }
    if runtime^.semantic_focus != nil &&
        runtime^.semantic_focus^.logical_focus.domain == .Library_Action {
        runtime^.semantic_focus^.logical_focus = tree_semantic_id()
        runtime^.semantic_focus^.last_region = .Accordion_Content
    }
    runtime^.library.actions.reorder = {}
    runtime^.library.actions.delete_confirmation = {}
    runtime^.library.actions.press_entry = {}
    runtime^.library.entry_name = {}
    return true
}

// Admit selected creation, custom disclosure, Favorites, or writable custom placements.
tree_actions_eligible :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    set: ^collections.Set,
    selected_item_id: uuid.Identifier,
    search_active: bool,
    item: ^viewmodel.Ui_Tree_Item) -> bool {
    if item == nil || item^.key != selected_item_id || search_active {
        return false
    }
    if item^.kind == .Collections {
        return true
    }
    if item^.kind == .Collection {
        return item^.key != collections.FAVORITES_COLLECTION_ID &&
            tree_actions_ancestors_expanded(projection, item^.parent)
    }
    if item^.kind != .Placement {
        return false
    }
    return tree_actions_placement_eligible(projection, set, item)
}

// Resolve the owning head before admitting controls for a visible placement.
tree_actions_placement_eligible :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    set: ^collections.Set,
    item: ^viewmodel.Ui_Tree_Item) -> bool {
    collection := item^.parent
    for _ in 0..<projection^.count {
        if collection == TREE_NO_ITEM || collection < 0 ||
            collection >= projection^.count {
            return false
        }
        if projection^.items[collection].kind == .Collection {
            break
        }
        collection = projection^.items[collection].parent
    }
    if collection == TREE_NO_ITEM || collection < 0 ||
        collection >= projection^.count {
        return false
    }
    collection_item := projection^.items[collection]
    if collection_item.kind != .Collection ||
        !tree_actions_ancestors_expanded(projection, item^.parent) {
        return false
    }
    if collection_item.key == collections.FAVORITES_COLLECTION_ID {
        return item^.parent == collection
    }
    _, failure := collections.collection_edit_index(set, collection_item.key)
    return failure == .None
}

// tree_actions_ancestors_expanded rejects controls hidden by either collection branch.
tree_actions_ancestors_expanded :: proc(
    projection: ^viewmodel.Ui_Tree_Projection, index: int) -> bool {
    for parent, steps := index, 0;
        parent != TREE_NO_ITEM && steps < projection^.count;
        parent, steps = projection^.items[parent].parent, steps + 1 {
        if !projection^.items[parent].expanded {
            return false
        }
    }
    return true
}

// tree_actions_reconcile closes transient action state that no longer matches context.
tree_actions_reconcile :: proc(params: Tree_List_Params) {
    runtime := params.ui_runtime
    if params.general_state != nil &&
        params.general_state^.ui_runtime.layout.active_accordion_section != .Library {
        _ = tree_actions_close_context(runtime, params.general_state)
    }
}

// tree_actions_toggle starts or reverses motion only for the current selected entry.
tree_actions_toggle :: proc(params: Tree_List_Params, entry_id: uuid.Identifier) {
    index := tree_projection_find(&params.ui_runtime^.library.tree.projection, entry_id)
    if index == TREE_NO_ITEM ||
        !tree_actions_eligible(
            &params.ui_runtime^.library.tree.projection,
            params.collections,
            params.ui_runtime^.library.tree.selected_item_id,
            params.visibility.search != nil && params.visibility.search^.active,
            params.ui_runtime^.library.tree.projection.items[index]) {
        return
    }
    item := params.ui_runtime^.library.tree.projection.items[index]
    if item^.kind != .Collections && item^.kind != .Collection {
        return
    }
    item^.expanded = !item^.expanded
}

// tree_actions_layout prepares shared content-space geometry for every consumer.
tree_actions_layout :: proc(
    ctx: Tree_Geometry_Context, item: ^viewmodel.Ui_Tree_Item,
    depth: int, content_y: f32) -> viewmodel.Ui_Tree_Actions_Layout {
    result: viewmodel.Ui_Tree_Actions_Layout
    if !tree_actions_eligible(
        ctx.projection, ctx.collections, ctx.selected_item_id,
        ctx.search_active, item) {
        return result
    }
    result.eligible = true
    scale := ctx.row_height / f32(theme.TREE_ROW_HEIGHT)
    label_x := (f32(depth) * theme.TREE_INDENT +
        theme.TREE_ROW_LABEL_OFFSET_X) * scale
    result.label_clip = {
        x = label_x,
        y = content_y,
        width = max(ctx.panel.width - label_x, 0),
        height = ctx.row_height,
    }
    return result
}

// tree_actions_label_clip returns the reserved-name area in screen coordinates.
tree_actions_label_clip :: proc(
    layout: viewmodel.Ui_Tree_Actions_Layout, bounds,
    clip: geometry.Rectangle) -> geometry.Rectangle {
    if !layout.eligible {
        return bounds
    }
    return tree_reveal_intersection({
        x = bounds.x + layout.label_clip.x,
        y = bounds.y,
        width = layout.label_clip.width,
        height = bounds.height,
    }, clip)
}

// tree_actions_screen_rect translates content-space control geometry after scrolling.
tree_actions_screen_rect :: #force_inline proc(
    rect, panel: geometry.Rectangle, scroll_y: f32) -> geometry.Rectangle {
    return {
        x = panel.x + rect.x,
        y = panel.y + rect.y - scroll_y,
        width = rect.width,
        height = rect.height,
    }
}

// tree_actions_move_is_admitted checks the selected, open writable placement.
tree_actions_move_is_admitted :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier) -> bool {
    state := params.general_state
    if state == nil {
        log.error("library_tree_actions_move_without_current_owner")
        return false
    }
    index := tree_projection_find(&params.ui_runtime^.library.tree.projection, entry_id)
    if index == TREE_NO_ITEM ||
        state^.ui_runtime.layout.active_accordion_section != .Library ||
        params.visibility.search != nil && params.visibility.search^.active {
        log.error("library_tree_actions_move_without_current_owner")
        return false
    }
    item := params.ui_runtime^.library.tree.projection.items[index]
    if item == nil || item^.kind != .Placement && item^.kind != .Collection {
        log.error("library_tree_actions_move_without_moveable_owner")
        return false
    }
    return true
}

// tree_actions_move submits a fresh immutable swap through the durable mutation queue.
tree_actions_move :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    state := params.general_state
    if !tree_actions_move_is_admitted(params, entry_id) {
        return false
    }
    if !library_entry_name_flush(state, entry_id) {
        return false
    }
    return tree_actions_submit_move(params, entry_id, direction)
}

// Submit one admitted immutable reorder without changing ordinary selection.
tree_actions_submit_move :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    if !tree_actions_submit_move_exact(params, entry_id, direction) {
        return false
    }
    state := params.general_state
    if state == nil {
        return false
    }
    if params.ui_runtime^.semantic_focus != nil {
        params.ui_runtime^.semantic_focus^.active_tree_item = entry_id
    }
    return true
}

// Submit an exact reorder without changing playback or roving selection.
tree_actions_submit_move_exact :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    state := params.general_state
    if state == nil {
        return false
    }
    set := &state^.preferences_runtime.collections_state
    mutation, failure := tree_actions_move_mutation(set, entry_id, direction)
    if failure != .None {
        log.errorf("library_tree_actions_move_rejected policy=%v", failure)
        return false
    }
    sampled: viewmodel.Ui_Tree_Reorder_Motion
    tree_reorder_capture(params, entry_id, &sampled)
    result := viewpreferences.settings_save_collection_mutation(state, mutation)
    if result != .None {
        log.errorf("library_tree_actions_move_rejected error=%v", result)
        return false
    }
    tree_actions_refresh_projection(params)
    sampled.topology_revision =
        params.ui_runtime^.library.tree.projection.topology_revision
    params.ui_runtime^.library.actions.reorder = sampled
    return true
}

