package view

import core "../core"
import input "input"
import terminalview "terminal"
import termemulator "../terminal/emulator"
import log "core:log"
import viewmodel "ui/model"
import uioverlay "ui/overlay"
import uipresentation "ui/presentation"
import exerciseheader "../core/exercise_header"
import uilibrary "ui/library"
import uianimation "ui/animation"
import collectionmodel "../collections"
import viewpreferences "preferences"
import uuid "core:encoding/uuid"
import portable "../accessibility"
import uisemantics "ui/semantics"

// execute_context_menu_paste uses the same bounded owner paths as keyboard paste.
execute_context_menu_paste :: proc(
    state: ^core.Euclid_General_State, runtime: ^input.Input_Runtime) {
    if !uioverlay.context_menu_paste_available(state) {
        log.warn("context_menu_paste_rejected reason=input_unavailable")
        return
    }
    text, read := input.input_read_clipboard_text()
    if !read || len(text) == 0 {
        return
    }
    accepted := false
    if state^.shell.phase == .Running && runtime != nil {
        _ = input.input_runtime_set_owner(runtime, {
            kind = .Terminal_Session,
            id = u64(state^.shell.operation_id.slot),
            generation = state^.shell.operation_id.generation,
        })
        mode := termemulator.interpreter_input_mode(&state^.terminal.output_interpreter)
        accepted = input.input_terminal_enqueue_paste(runtime, text, mode.bracketed_paste)
    } else if state^.shell.phase == .Inactive {
        accepted = terminalview.terminal_insert_clipboard_text(&state^.terminal, text)
    }
    if !accepted {
        log.warn("context_menu_paste_rejected reason=admission")
    }
}

// execute_context_menu_command revalidates the retained target before owner mutation.
execute_context_menu_command :: proc(
    state: ^core.Euclid_General_State, runtime: ^input.Input_Runtime) {
    menu := &state^.ui_runtime.context_menu
    command := menu^.pending
    if command == .None {
        return
    }
    if execute_context_menu_library_command(state, menu, command) {
        return
    }
    execute_context_menu_surface_command(state, runtime, menu, command)
}

// Route one bounded Library command or report whether the command belongs elsewhere.
execute_context_menu_library_command :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    command: viewmodel.Ui_Context_Command) -> bool {
    token := menu^.library_activation_token
    armed := menu^.library_delete_armed || menu^.library_removal_armed
    strong := menu^.library_delete_escalated
    active := menu^.active
    if command == .Library_Open {
        execute_context_menu_library_open(state, menu)
    } else if command == .Library_Edit_Placement {
        execute_context_menu_library_edit(state, menu)
    } else if command == .Library_Toggle_Favorite {
        execute_context_menu_library_toggle_favorite(state, menu)
    } else if command == .Library_Remove_Placement {
        execute_context_menu_library_remove(state, menu)
    } else if command == .Library_Move_Up || command == .Library_Move_Down ||
        command == .Library_Rename_Collection ||
        command == .Library_Delete_Collection ||
        command == .Library_New_Collection {
        execute_context_menu_library_mutation(state, menu, command)
    } else {
        return false
    }
    if command == .Library_Rename_Collection || command == .Library_Delete_Collection ||
       command == .Library_Remove_Placement {
        applied := active && !menu^.active || !armed &&
            (menu^.library_delete_armed || menu^.library_removal_armed) ||
            strong != menu^.library_delete_escalated
        execute_context_menu_library_receipt(state, token, applied)
    }
    menu^.pending = .None
    menu^.library_activation_active = false
    menu^.library_reorder_commit_time_seconds = 0
    menu^.library_activation_token = {}
    return true
}

// execute_context_menu_library_receipt reports commit, confirmation arm, or rejection.
execute_context_menu_library_receipt :: proc(
    state: ^core.Euclid_General_State, token: portable.Action_Token, applied: bool) {
    if applied {
        uisemantics.semantic_command_consumed(state^.ui_runtime.semantic_focus, token)
    } else {
        uisemantics.semantic_command_rejected(state^.ui_runtime.semantic_focus, token)
    }
}

// Execute retained non-Library popup commands after stale-target revalidation.
execute_context_menu_surface_command :: proc(
    state: ^core.Euclid_General_State,
    runtime: ^input.Input_Runtime,
    menu: ^viewmodel.Ui_Context_Menu_State,
    command: viewmodel.Ui_Context_Command) {
    menu^.pending = .None
    if !uioverlay.context_menu_target_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_target")
        return
    }
    if menu^.target.domain == .Presentation {
        execute_context_menu_presentation(state, menu^.target, command)
        return
    }

    if command == viewmodel.Ui_Context_Command.Paste {
        execute_context_menu_paste(state, runtime)
    } else if command == .Copy {
        if !terminalview.terminal_copy_view_selection(&state^.terminal) {
            log.warn("context_menu_copy_rejected")
        }
    }
}

// Open one exact Library placement through the ordinary selection owner.
execute_context_menu_library_open :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State) {
    if !uioverlay.context_menu_library_activation_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_library_activation")
        return
    }
    projection := &state^.ui_runtime.library.tree.projection
    index := uilibrary.tree_projection_find(projection, menu^.library_entry_id)
    if index == uilibrary.TREE_NO_ITEM {
        log.warn("context_menu_command_rejected reason=stale_library_row")
        return
    }
    item := projection^.items[index]
    if item == nil || item^.kind != .Animation && item^.kind != .Placement ||
        !item^.selectable {
        log.warn("context_menu_command_rejected reason=library_row_not_selectable")
        return
    }
    if uilibrary.tree_request_placement_selection(
        state, item, false) == .Rejected {
        log.warn("context_menu_command_rejected reason=library_selection")
    }
}

// Bind one exact Library Edit request to its placement Notes and selection owner.
execute_context_menu_library_edit :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State) {
    if !uioverlay.context_menu_library_activation_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_library_activation")
        return
    }
    if !uilibrary.library_collection_note_admit_edit(state, menu^.library_entry_id) {
        log.warn("context_menu_command_rejected reason=library_edit")
        return
    }
    uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, false)
}

// Toggle the exact canonical or recording asset represented by the Library row.
execute_context_menu_library_toggle_favorite :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State) {
    if !uioverlay.context_menu_library_activation_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_library_activation")
        return
    }
    projection := &state^.ui_runtime.library.tree.projection
    index := uilibrary.tree_projection_find(projection, menu^.library_entry_id)
    if index == uilibrary.TREE_NO_ITEM {
        return
    }
    item := projection^.items[index]
    if item == nil {
        return
    }
    if item^.kind == .Animation {
        node := uilibrary.tree_find_stable_id(
            state^.julia_interface, item^.target_animation_id)
        if node == nil || node^.node_kind != .Animation {
            log.warn("context_menu_command_rejected reason=not_favoritable")
            return
        }
        _, accepted := uianimation.toggle_animation_favorite_id(
            state, item^.target_animation_id)
        if accepted {
            uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, true)
        }
        return
    }
    execute_context_menu_library_toggle_recording(state, menu, item)
}

// Toggle one exact recording placement or Favorites occurrence.
execute_context_menu_library_toggle_recording :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    item: ^viewmodel.Ui_Tree_Item) {
    set := &state^.preferences_runtime.collections_state
    entry_index := collectionmodel.find_entry(set, item^.key)
    if entry_index < 0 {
        return
    }
    entry := &set^.entries[entry_index]
    if entry.kind == .Recording {
        execute_context_menu_library_toggle_recording_entry(state, menu, item, entry)
    } else if entry.kind == .Animation {
        execute_context_menu_library_toggle_placement_animation(
            state, menu, entry.animation_id)
    }
}

// Toggle the exact addressed canonical animation placement.
execute_context_menu_library_toggle_placement_animation :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    animation_id: uuid.Identifier) {
    _, accepted := uianimation.toggle_animation_favorite_id(state, animation_id)
    if accepted {
        uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, true)
    }
}

// Toggle one exact recording asset across add or guarded remove admission.
execute_context_menu_library_toggle_recording_entry :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    item: ^viewmodel.Ui_Tree_Item,
    entry: ^collectionmodel.Entry) {
    set := &state^.preferences_runtime.collections_state
    _, failure := collectionmodel.placement_identity_for_entry(set, item^.key)
    if failure != .None {
        return
    }
    favorite, policy := collectionmodel.collection_recording_identity(
        set, collectionmodel.FAVORITES_COLLECTION_ID, entry.recording_id)
    if policy == .Not_In_Collection {
        execute_context_menu_library_add_recording_favorite(state, menu, item)
    } else if policy == .None {
        execute_context_menu_library_remove_recording_favorite(
            state, menu, favorite)
    }
}

// Add the exact addressed recording placement to Favorites.
execute_context_menu_library_add_recording_favorite :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    item: ^viewmodel.Ui_Tree_Item) {
    result := uioverlay.saved_recording_add_exact(
        state, item^.key, collectionmodel.FAVORITES_COLLECTION_ID)
    if result == .None {
        uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, true)
    }
}

// Remove the exact addressed recording Favorites occurrence after quiet confirmation.
execute_context_menu_library_remove_recording_favorite :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    identity: collectionmodel.Placement_Identity) {
    if !execute_context_menu_library_confirm_removal(state, menu, identity) {
        return
    }
    result := uioverlay.saved_recording_remove(state, identity)
    if result == .None {
        uioverlay.context_menu_close(
            menu, state^.ui_runtime.semantic_focus, true)
    }
}

// Remove the exact addressed placement after membership and quiet revalidation.
execute_context_menu_library_remove :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State) {
    if !uioverlay.context_menu_library_activation_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_library_activation")
        return
    }
    set := &state^.preferences_runtime.collections_state
    identity, failure := collectionmodel.placement_identity_for_entry(
        set, menu^.library_entry_id)
    if failure != .None {
        return
    }
    entry_index := collectionmodel.find_entry(set, identity.entry_id)
    if entry_index < 0 {
        return
    }
    entry := &set^.entries[entry_index]
    if entry.kind == .Recording {
        execute_context_menu_library_remove_recording(state, menu, identity)
        return
    }
    if entry.kind != .Animation {
        return
    }
    execute_context_menu_library_remove_animation(state, menu, identity)
}

// Remove one exact recording placement after popup quiet confirmation.
execute_context_menu_library_remove_recording :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    identity: collectionmodel.Placement_Identity) {
    if execute_context_menu_library_confirm_removal(state, menu, identity) {
        result := uioverlay.saved_recording_remove(state, identity)
        if result == .None {
            uioverlay.context_menu_close(menu, state^.ui_runtime.semantic_focus, true)
        }
    }
}

// Remove one exact canonical animation placement through its mutation owner.
execute_context_menu_library_remove_animation :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    identity: collectionmodel.Placement_Identity) {
    set := &state^.preferences_runtime.collections_state
    mutation: collectionmodel.Mutation
    valid := false
    if identity.collection_id == collectionmodel.FAVORITES_COLLECTION_ID {
        index := collectionmodel.find_entry(set, identity.entry_id)
        if index < 0 {
            return
        }
        mutation, valid = uianimation.animation_favorite_make_mutation(
            set, set^.entries[index].animation_id, identity.entry_id, true)
    } else {
        policy: collectionmodel.Policy_Error
        mutation, policy = collectionmodel.make_collection_animation_remove_mutation(
            set, identity)
        valid = policy == .None
    }
    if !valid {
        return
    }
    if viewpreferences.settings_save_collection_mutation(state, mutation) == .None {
        uioverlay.context_menu_close(
            menu, state^.ui_runtime.semantic_focus, true)
    }
}

// Arm or confirm an exact last-recording removal with a strict popup-local quiet interval.
execute_context_menu_library_confirm_removal :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    identity: collectionmodel.Placement_Identity) -> bool {
    set := &state^.preferences_runtime.collections_state
    entry_index := collectionmodel.find_entry(set, identity.entry_id)
    if entry_index < 0 || set^.entries[entry_index].kind != .Recording {
        menu^.library_removal_armed = false
        return false
    }
    recording_id := set^.entries[entry_index].recording_id
    count := collectionmodel.recording_placement_count(set, recording_id)
    if count != 1 {
        menu^.library_removal_armed = false
        return true
    }
    now := menu^.library_activation_sample_time_seconds
    same := menu^.library_removal_armed &&
        menu^.library_removal_identity == identity &&
        menu^.library_removal_generation == state^.dynview.content.revision &&
        menu^.library_activation_popup_generation == menu^.generation
    previous := menu^.library_removal_last_activation_seconds
    menu^.library_removal_armed = true
    menu^.library_removal_identity = identity
    menu^.library_removal_generation = state^.dynview.content.revision
    menu^.library_removal_last_activation_seconds = now
    uioverlay.context_menu_refresh_library_removal_label(state)
    if !same {
        return false
    }
    if menu^.library_activation_press_click_count > 1 {
        return false
    }
    return uilibrary.tree_collection_delete_quiet(previous, now)
}

// Execute one exact Library move, rename, or root creation owner command.
execute_context_menu_library_mutation :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    command: viewmodel.Ui_Context_Command) {
    if !uioverlay.context_menu_library_activation_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_library_activation")
        return
    }
    entry_id := menu^.library_entry_id
    accepted := false
    if command == .Library_Move_Up {
        accepted = uilibrary.tree_context_move(
            state, entry_id, collectionmodel.Move_Direction.Up,
            menu^.library_reorder_commit_time_seconds)
    } else if command == .Library_Move_Down {
        accepted = uilibrary.tree_context_move(
            state, entry_id, collectionmodel.Move_Direction.Down,
            menu^.library_reorder_commit_time_seconds)
    } else if command == .Library_Rename_Collection {
        accepted = uilibrary.tree_context_collection_rename(state, entry_id)
    } else if command == .Library_Delete_Collection {
        accepted = execute_context_menu_library_confirm_delete(state, menu, entry_id)
    } else if command == .Library_New_Collection &&
        entry_id == viewmodel.TREE_COLLECTIONS_ROOT_ID {
        accepted = uilibrary.tree_context_collection_create(state)
    }
    if !accepted {
        log.warn("context_menu_command_rejected reason=library_mutation")
        return
    }
    runtime := &state^.ui_runtime
    restore := command != .Library_Rename_Collection &&
        command != .Library_Delete_Collection &&
        command != .Library_New_Collection
    uioverlay.context_menu_close(menu, runtime^.semantic_focus, restore)
}

// Arm or confirm exact folder deletion with popup-local revalidation and quiet timing.
execute_context_menu_library_confirm_delete :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    collection_id: uuid.Identifier) -> bool {
    set := &state^.preferences_runtime.collections_state
    _, failure := collectionmodel.collection_edit_index(set, collection_id)
    if failure != .None {
        menu^.library_delete_armed = false
        return false
    }
    strong := collectionmodel.collection_delete_loses_recording(set, collection_id)
    now := menu^.library_activation_sample_time_seconds
    same := menu^.library_delete_armed &&
        menu^.library_delete_collection_id == collection_id &&
        menu^.library_delete_generation == state^.dynview.content.revision &&
        menu^.library_activation_popup_generation == menu^.generation
    previous := menu^.library_delete_last_activation_seconds
    previous_strong := menu^.library_delete_escalated
    menu^.library_delete_armed = true
    menu^.library_delete_collection_id = collection_id
    menu^.library_delete_generation = state^.dynview.content.revision
    menu^.library_delete_last_activation_seconds = now
    menu^.library_delete_escalated = strong
    uioverlay.context_menu_refresh_library_delete_label(state, collection_id)
    if !same {
        return false
    }
    if strong != previous_strong ||
        menu^.library_activation_press_click_count > 1 {
        return false
    }
    if !uilibrary.tree_collection_delete_quiet(previous, now) {
        return false
    }
    return execute_context_menu_library_submit_delete(state, menu, collection_id)
}

// Submit exact folder deletion and transfer only playback owned by that subtree.
execute_context_menu_library_submit_delete :: proc(
    state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    collection_id: uuid.Identifier) -> bool {
    set := &state^.preferences_runtime.collections_state
    old_id := state^.ui_runtime.playback.recording_placement_id
    recording_id: uuid.Identifier = {}
    if old_id != {} {
        index := collectionmodel.find_entry(set, old_id)
        if index >= 0 && set^.entries[index].collection_id == collection_id {
            recording_id = set^.entries[index].recording_id
        }
    }
    mutation, failure :=
        collectionmodel.make_collection_delete_mutation(set, collection_id)
    if failure != .None {
        return false
    }
    result := viewpreferences.settings_save_collection_mutation(state, mutation)
    if result != .None {
        return false
    }
    menu^.library_delete_armed = false
    if old_id != {} && recording_id != {} {
        uioverlay.saved_recording_transfer_selection(state, old_id, recording_id)
    }
    return true
}

// Exercise commands bypass the primary-link preference without changing it.
execute_context_menu_presentation :: proc(
    state: ^core.Euclid_General_State, id: viewmodel.Ui_Node_Id,
    command: viewmodel.Ui_Context_Command) {
    if command != .Open_In_Builder && command != .Open_In_Terminal {
        uioverlay.context_menu_execute_presentation(state, command)
        return
    }
    link, visible := uipresentation.presentation_current_link(state, id)
    if !visible {
        log.warn("context_menu_command_rejected reason=stale_target")
        return
    }
    destination := exerciseheader.Link_Destination.Builder if
        command == .Open_In_Builder else exerciseheader.Link_Destination.Terminal
    uipresentation.presentation_launch_link(state, link.target, destination)
}
