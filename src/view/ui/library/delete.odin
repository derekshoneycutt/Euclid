package uilibrary

import collections "../../../collections"
import uuid "core:encoding/uuid"
import log "core:log"
import math "core:math"
import viewmodel "../model"
import viewpreferences "../../preferences"

TREE_DELETE_GUARD_SECONDS :: f64(0.5)
TREE_DELETE_SHAKE_SECONDS :: f64(0.3)

// Arm first; every repeated activation restarts the quiet interval across all input origins.
tree_collection_delete :: proc(
    params: Tree_List_Params, id: uuid.Identifier,
    multiple_pointer_click: bool = false) -> bool {
    if !tree_actions_move_is_admitted(params, id) {
        return false
    }
    _, failure := collections.collection_edit_index(params.collections, id)
    if failure != .None {
        log.warnf("library_collection_delete_rejected policy=%v", failure)
        return false
    }
    confirmation := &params.ui_runtime^.library.actions.delete_confirmation
    now := params.mouse_input.sample_time_seconds
    same := confirmation^.armed && confirmation^.collection_id == id &&
        confirmation^.generation == params.ji^.content_generation
    previous := confirmation^.last_activation_seconds
    confirmation^ = {
        collection_id = id,
        generation = params.ji^.content_generation,
        armed = true,
        last_activation_seconds = now,
        shake_started_seconds = now if !same else confirmation^.shake_started_seconds,
    }
    if !same {
        return true
    }
    if !tree_collection_delete_quiet(previous, now) ||
        multiple_pointer_click {
        return true
    }
    return tree_collection_delete_submit(params, id)
}

// Strictly exceed the last-attempt boundary; backward samples never confirm.
tree_collection_delete_quiet :: proc(previous, now: f64) -> bool {
    return now > previous + TREE_DELETE_GUARD_SECONDS
}

// Flush accepted naming first; rejected flush or queue admission leaves the armed owner intact.
tree_collection_delete_submit :: proc(
    params: Tree_List_Params, id: uuid.Identifier) -> bool {
    if !library_entry_name_flush(params.general_state, id) {
        return false
    }
    note := &params.general_state^.ui_runtime.library.collection_note
    if note^.identity.collection_id == id && note^.dirty {
        _ = library_collection_note_done(params.general_state)
        log.warn("library_collection_delete_waiting_for_note_save")
        return false
    }
    mutation, failure := collections.make_collection_delete_mutation(
        params.collections, id)
    if failure != .None {
        log.warnf("library_collection_delete_rejected policy=%v", failure)
        return false
    }
    result := viewpreferences.settings_save_collection_mutation(
        params.general_state, mutation)
    if result != .None {
        log.warnf("library_collection_delete_rejected error=%v", result)
        return false
    }
    return true
}

// Shift the confirmed row and disclosure once per layout.
tree_collection_delete_apply_motion :: proc(
    params: Tree_List_Params, layout: ^viewmodel.Ui_Tree_Prepared_Layout) {
    confirmation := params.ui_runtime^.library.actions.delete_confirmation
    if !confirmation.armed || params.reduce_motion {
        return
    }
    elapsed := params.mouse_input.sample_time_seconds - confirmation.shake_started_seconds
    if elapsed < 0 || elapsed >= TREE_DELETE_SHAKE_SECONDS {
        return
    }
    offset := f32(math.sin(elapsed / TREE_DELETE_SHAKE_SECONDS * 6 * math.PI) *
        5 * (1 - elapsed / TREE_DELETE_SHAKE_SECONDS))
    for &row in layout^.rows[:layout^.count] {
        if row.item^.key != confirmation.collection_id {
            continue
        }
        row.offset_x = offset
    }
}
