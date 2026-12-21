package viewscenario

import collections "../../collections"
import viewmodel "../ui/model"
import uilibrary "../ui/library"
import uuid "core:encoding/uuid"

// Route only the explicit lifecycle-control vocabulary through published UI controls.
scenario_collection_control :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> (bool, bool) {
    switch operation {
    }
    return false, false
}

// Observe bounded lifecycle facts by UUID rather than duplicate visible labels.
scenario_collection_assertion :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    if operation == "membership_open" || operation == "membership_closed" {
        return runtime.state.ui_runtime.membership.active ==
            (operation == "membership_open")
    }
    if operation == "context_menu_open" || operation == "context_menu_closed" {
        return runtime.state.ui_runtime.context_menu.active ==
            (operation == "context_menu_open")
    }
    if operation == "context_menu_delete_focused" {
        menu := &runtime.state.ui_runtime.context_menu
        if menu.focused < 0 || menu.focused >= menu.count {
            return false
        }
        return menu.items[menu.focused].command ==
            viewmodel.Ui_Context_Command.Library_Delete_Collection
    }
    if operation == "context_menu_delete_armed" {
        menu := &runtime.state.ui_runtime.context_menu
        return menu.active && menu.library_delete_armed
    }
    if operation == "context_menu_delete_disarmed" {
        menu := &runtime.state.ui_runtime.context_menu
        return !menu.active && !menu.library_delete_armed
    }
    if operation == "one_custom_empty" || operation == "two_custom_empty" {
        return scenario_empty_collections_assertion(
            runtime, operation == "two_custom_empty")
    }
    return false
}

// Resolve an ordinal destination to its UUID without treating a duplicate label as a key.
scenario_collection_endpoint :: proc(
    set: ^collections.Set, first: bool) -> uuid.Identifier {
    chosen := -1
    for head, index in set^.collections[:set^.collection_count] {
        if head.role != .User {
            continue
        }
        if chosen < 0 || first && head.order < set^.collections[chosen].order ||
            !first && head.order > set^.collections[chosen].order {
            chosen = index
        }
    }
    return set^.collections[chosen].id if chosen >= 0 else uuid.Identifier{}
}

// Require the exact empty-head count and matching visible stable projection records.
scenario_empty_collections_assertion :: proc(
    runtime: ^Scenario_Runtime, two: bool) -> bool {
    state := runtime^.state
    set := &state^.preferences_runtime.collections_state
    expected := 2 if two else 1
    if set^.collection_count != expected + 1 || set^.entry_count != 0 ||
        collections.validate(set) != .None {
        return false
    }
    projection := &state^.ui_runtime.library.tree.projection
    for collection in set^.collections[:set^.collection_count] {
        if collection.role != .User {
            continue
        }
        index := uilibrary.tree_projection_find(projection, collection.id)
        if index < 0 || projection^.items[index].kind != .Collection ||
            string(collection.name[:collection.name_length]) != "New Collection" {
            return false
        }
    }
    return uilibrary.tree_projection_find(
        projection, collections.FAVORITES_COLLECTION_ID) == uilibrary.TREE_NO_ITEM
}
