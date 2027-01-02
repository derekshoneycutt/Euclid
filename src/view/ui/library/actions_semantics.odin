package uilibrary

import geometry "../../../core/geometry"
import uuid "core:encoding/uuid"
import log "core:log"
import viewmodel "../model"
import uiwidgets "../widgets"

TREE_ENTRY_NAME_INPUT :: u64(5)
TREE_ENTRY_NAME_TEXT_RUN :: u64(6)

// tree_actions_semantic_id qualifies controls by placement and content lifetime.
tree_actions_semantic_id :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    action: u64) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Library_Action,
        local_id = action,
        stable_id = entry_id,
        generation = params.ji^.content_generation,
    }
}


// tree_actions_command_item rejects stale, hidden, or deselected action identities.
tree_actions_command_item :: proc(
    params: Tree_List_Params,
    target: viewmodel.Ui_Node_Id) -> ^viewmodel.Ui_Tree_Item {
    item := tree_actions_command_item_base(params, target)
    if item == nil {
        return nil
    }
    if !tree_actions_eligible(
        &params.ui_runtime^.library.tree.projection,
        params.collections,
        params.ui_runtime^.library.tree.selected_item_id,
        params.visibility.search != nil && params.visibility.search^.active,
        item) {
        return nil
    }
    if target.local_id == TREE_ENTRY_NAME_INPUT {
        draft := &params.ui_runtime^.library.entry_name
        if !draft^.active || draft^.entry_id != item^.key {
            return nil
        }
    }
    return item
}

// Validate the stable action identity and its placement-kind relationship.
tree_actions_command_item_base :: proc(
    params: Tree_List_Params,
    target: viewmodel.Ui_Node_Id) -> ^viewmodel.Ui_Tree_Item {
    if target.domain != .Library_Action || !tree_actions_known_action(target.local_id) ||
        target.generation != params.ji^.content_generation ||
        params.general_state != nil &&
            params.ui_runtime^.layout.active_accordion_section != .Library {
        return nil
    }
    index := tree_projection_find(
        &params.ui_runtime^.library.tree.projection, target.stable_id)
    if index == TREE_NO_ITEM {
        return nil
    }
    item := params.ui_runtime^.library.tree.projection.items[index]
    if target.local_id == TREE_ENTRY_NAME_INPUT {
        if item^.kind != .Collection {
            return nil
        }
        return item
    }
    return nil
}

// Keep the public Library action vocabulary explicit.
tree_actions_known_action :: proc(action: u64) -> bool {
    switch action {
    case TREE_ENTRY_NAME_INPUT:
        return true
    }
    return false
}


// tree_actions_apply_command converges keyboard and native intents with owned mutations.
tree_actions_apply_command :: proc(
    params: Tree_List_Params, command: viewmodel.Ui_Focus_Command) {
    item := tree_actions_command_item(params, command.target)
    if item == nil {
        log.warn("library_tree_actions_stale_command")
        return
    }
    if command.kind != .Dismiss &&
        !tree_actions_command_visible(params, item, command.target.local_id) {
        log.warn("library_tree_actions_hidden_command")
        return
    }
    tree_actions_dispatch_command(params, item, command)
}

// Dispatch a validated visible intent to the collection or branch owner.
tree_actions_dispatch_command :: proc(
    params: Tree_List_Params, item: ^viewmodel.Ui_Tree_Item,
    command: viewmodel.Ui_Focus_Command) {
    action := command.target.local_id
    if command.kind == .Dismiss {
        if action == TREE_ENTRY_NAME_INPUT {
            library_entry_name_cancel(params.general_state)
            return
        }
        return
    }
    if command.kind == .Focus {
        params.ui_runtime^.library.actions.reveal_pending = true
    }
}

// tree_actions_command_visible rechecks current clipping and action admission.
tree_actions_command_visible :: proc(
    params: Tree_List_Params,
    item: ^viewmodel.Ui_Tree_Item,
    action: u64) -> bool {
    layout: viewmodel.Ui_Tree_Prepared_Layout
    if !tree_prepare_layout_scratch(params, &layout) {
        return false
    }
    row := tree_layout_find_item(&layout, item)
    if row == nil || !row^.logical || !row^.actions.eligible {
        return false
    }
    bounds := tree_actions_screen_rect(
        tree_actions_content_bounds(row^, action), params.list_panel, params.scroll_y^)
    row_geometry := tree_row_screen_geometry(row^, params.list_panel, params.scroll_y^)
    clip := row_geometry.clip_bounds
    return geometry.rectangles_intersect(bounds, clip)
}

// Share action geometry between command admission, reveal and focus rendering.
tree_actions_content_bounds :: proc(
    row: viewmodel.Ui_Tree_Prepared_Row, action: u64) -> geometry.Rectangle {
    if action == TREE_ENTRY_NAME_INPUT {
        return {
            x = row.actions.label_clip.x + row.offset_x,
            y = row.content_y,
            width = row.actions.label_clip.width,
            height = tree_prepared_row_height(row),
        }
    }
    return {}
}

// tree_actions_apply_commands revalidates each queued action after earlier mutations.
tree_actions_apply_commands :: proc(params: Tree_List_Params) {
    semantic := params.ui_runtime^.semantic_focus
    if semantic == nil {
        return
    }
    for command in semantic^.commands[:semantic^.command_count] {
        if command.target.domain == .Library_Action &&
            command.target.local_id != TREE_ENTRY_NAME_TEXT_RUN {
            if command.target.local_id != TREE_ENTRY_NAME_INPUT ||
                command.kind == .Dismiss {
                tree_actions_apply_command(params, command)
                tree_actions_refresh_projection(params)
            }
        }
    }
}

// tree_actions_refresh_projection reacquires row pointers at the current durable revision.
tree_actions_refresh_projection :: proc(params: Tree_List_Params) {
    if params.general_state == nil {
        return
    }
    updated := params
    updated.collections_revision =
        params.general_state^.preferences_runtime.collection_revision
    if !tree_projection_prepare(updated) {
        log.error("library_tree_actions_projection_rejected")
    }
}

// tree_actions_prepare_focus reveals newly addressed controls, never ordinary scrolls.
tree_actions_prepare_focus :: proc(params: Tree_List_Params) {
    runtime := params.ui_runtime
    semantic := runtime^.semantic_focus
    if semantic == nil || semantic^.logical_focus.domain != .Library_Action {
        runtime^.library.actions.last_focus = {}
        return
    }
    target := semantic^.logical_focus
    if tree_actions_command_item(params, target) == nil {
        semantic^.logical_focus = tree_semantic_id()
        semantic^.last_region = .Accordion_Content
        runtime^.library.actions.last_focus = {}
        runtime^.library.actions.reveal_pending = false
        return
    }
    if runtime^.library.actions.last_focus != target {
        runtime^.library.actions.reveal_pending = true
        runtime^.library.actions.last_focus = target
    }
    if target.local_id == TREE_ENTRY_NAME_INPUT {
        return
    }
}

// tree_actions_reveal_focus scrolls the addressed action rectangle into the list viewport.
tree_actions_reveal_focus :: proc(
    params: Tree_List_Params, layout: ^viewmodel.Ui_Tree_Prepared_Layout) {
    runtime := params.ui_runtime
    if !runtime^.library.actions.reveal_pending || runtime^.semantic_focus == nil {
        return
    }
    target := runtime^.semantic_focus^.logical_focus
    for row in layout^.rows[:layout^.count] {
        if row.item^.key != target.stable_id || !row.actions.eligible {
            continue
        }
        bounds := tree_actions_content_bounds(row, target.local_id)
        if runtime^.library.actions.reorder.active {
            bounds.y += row.canonical_y - row.content_y
        }
        scroll := params.scroll_y^
        if bounds.y < scroll {
            scroll = bounds.y
        } else if bounds.y + bounds.height > scroll + params.list_panel.height {
            scroll = bounds.y + bounds.height - params.list_panel.height
        }
        params.scroll_y^ = clamp(scroll, 0,
            max(layout^.content_height - params.list_panel.height, 0))
        runtime^.library.actions.reveal_pending = false
        return
    }
}


// tree_actions_publish registers controls once, after final topology and geometry settle.
tree_actions_publish :: proc(
    params: Tree_List_Params, prepared: ^Tree_List_Preparation) {
    if params.ui_runtime^.semantic_focus == nil {
        return
    }
    if prepared^.entry_name_prepared {
        draft := &params.ui_runtime^.library.entry_name
        if !draft^.active {
            return
        }
        input_params := library_entry_name_input_params(
            params, draft^.entry_id, draft^.rect, draft^.clip_rect, {})
        uiwidgets.input_box_publish_prepared_semantics(
            input_params, &params.ui_runtime^.input.press_owner,
            &prepared^.entry_name_input)
    }
}
