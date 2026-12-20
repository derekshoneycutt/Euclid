package uilibrary

import core "../../../core"
import collections "../../../collections"
import viewmodel "../model"
import viewpreferences "../../preferences"
import bridgemodel "../../../bridge/model"
import uuid "core:encoding/uuid"
import log "core:log"

// Reload or retain a clean note after generation changes without debounced writes.
library_collection_note_service :: proc(
    state: ^core.Euclid_General_State, delta_seconds: f32) {
    if state == nil {
        return
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.pending_selection_entry_id != (uuid.Identifier{}) &&
        note^.generation == state^.animation_memory.generation &&
        note^.status == .Ready {
        tree_collection_note_apply_pending_selection(state)
        if note^.pending_selection_entry_id == (uuid.Identifier{}) {
            return
        }
    }
    if note^.status == .Idle {
        return
    }
    if note^.generation != state^.animation_memory.generation {
        library_collection_note_refresh_generation(state, note)
        return
    }
}

// Reload only a clean note whose placement still owns the active animation.
library_collection_note_refresh_generation :: proc(
    state: ^core.Euclid_General_State,
    note: ^viewmodel.Ui_Library_Collection_Note) {
    draft := &state^.ui_runtime.library.placement_edit
    if draft^.active && !state^.preferences_runtime.combined_save_pending {
        _ = library_collection_note_cancel_edit(state)
    }
    if note^.dirty {
        note^.status = .Failed
        note^.save_failed = true
        log.error("collection_note_generation_retired_with_dirty_text")
        return
    }
    if !library_collection_note_matches_selection(state) {
        _ = viewpreferences.settings_save_collection_note_clear(state)
        return
    }
    identity := note^.identity
    request_edit := note^.editing || note^.edit_requested
    _ = viewpreferences.settings_save_collection_note_load(
        state, identity, request_edit)
}

// Match the note owner to the active recording, even before its scene commits.
library_collection_note_owns_recording :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) -> bool {
    note := &runtime^.library.collection_note
    return note^.identity.entry_id != {} && note^.recording_id != {} &&
        note^.identity.entry_id == runtime^.playback.recording_placement_id
}

// Match the exact placement and its committed scene owner independently of note lifetime.
library_collection_note_matches_selection :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.julia_interface == nil {
        return false
    }
    runtime := &state^.ui_runtime
    note := &runtime^.library.collection_note
    ji := state^.julia_interface
    if note^.recording_id != {} {
        return library_collection_note_owns_recording(runtime) &&
            ji^.current_animation == &ji^.null_animation &&
            ji^.selected_animation == &ji^.null_animation
    }
    return note^.identity.entry_id != {} &&
        note^.identity.entry_id == runtime^.library.tree.selected_item_id &&
        ji^.current_animation != nil &&
        ji^.current_animation^.stable_id == note^.animation_id
}

// Keep the active animation generation alive until its latest note revision is durable.
library_collection_note_prepare_retirement :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return true
    }
    if state^.ui_runtime.library.placement_edit.active {
        return library_collection_note_cancel_edit(state)
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.status == .Idle {
        return true
    }
    if note^.generation != state^.animation_memory.generation {
        if note^.dirty {
            log.error("collection_note_retirement_generation_mismatch")
            return false
        }
        return true
    }
    if note^.dirty {
        note^.leave_editing_after_save = true
        _ = viewpreferences.settings_save_collection_note_flush(state)
        return false
    }
    note^.editing = false
    note^.edit_requested = false
    return true
}

// Request a durable flush before the authoring surface is retired.
library_collection_note_done :: proc(state: ^core.Euclid_General_State) -> bool {
    return viewpreferences.settings_save_collection_note_flush(state)
}

// Resolve an exact, writable placement and live note owner before entering edit.
library_collection_note_enter_edit_resolve :: proc(
    state: ^core.Euclid_General_State,
    entry_id: uuid.Identifier) -> (collections.Placement_View, bool) {
    if state == nil ||
        state^.ui_runtime.library.placement_edit.active ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked ||
        state^.preferences_runtime.combined_save_pending {
        return {}, false
    }
    library := &state^.ui_runtime.library
    note := &library^.collection_note
    buffer := state^.animation_memory.note_buffer
    if note^.status != .Ready || note^.identity.entry_id != entry_id ||
        note^.generation != state^.animation_memory.generation ||
        !library_collection_note_matches_selection(state) ||
        note^.text_length < 0 || note^.text_length > len(buffer) {
        return {}, false
    }
    set := &state^.preferences_runtime.collections_state
    placement, eligible := viewpreferences.settings_save_collection_note_placement(
        set, note^.identity)
    index := collections.find_collection(set, note^.identity.collection_id)
    if !eligible || index < 0 || set^.collections[index].is_read_only {
        return {}, false
    }
    return placement, true
}

// Enter the World Board placement draft and keep the exact note owner active.
library_collection_note_enter_edit :: proc(
    state: ^core.Euclid_General_State, entry_id: uuid.Identifier) -> bool {
    placement, eligible := library_collection_note_enter_edit_resolve(state, entry_id)
    if !eligible {
        return false
    }
    library := &state^.ui_runtime.library
    note := &library^.collection_note
    buffer := state^.animation_memory.note_buffer
    draft := &library^.placement_edit
    library_collection_note_initialize_edit(
        draft, entry_id, placement, state^.julia_interface)
    library^.placement_edit_serial += 1
    note^.request_id += 1
    draft^.note_request_id = note^.request_id
    draft^.note_generation = note^.generation
    draft^.note_revision = note^.revision
    draft^.note_length = copy(draft^.note_value[:], buffer[:note^.text_length])
    draft^.notes_on_top = note^.notes_on_top
    note^.input = {}
    note^.editing = true
    return true
}

// Initialize one value-typed Board name draft from a resolved placement.
library_collection_note_initialize_edit :: proc(
    draft: ^viewmodel.Ui_Library_Placement_Edit_Draft,
    entry_id: uuid.Identifier,
    placement: collections.Placement_View,
    ji: ^bridgemodel.Euclid_Julia_Interface) {
    draft^ = {
        active = true,
        entry_id = entry_id,
    }
    name := library_collection_note_edit_name(ji, placement)
    name_length := len(name)
    if name_length > len(draft^.name_value) {
        name_length = len(draft^.name_value)
        for name_length > 0 && name[name_length] & 0xC0 == 0x80 {
            name_length -= 1
        }
    }
    copy(draft^.name_value[:name_length], name[:name_length])
    copy(draft^.original_name[:name_length], name[:name_length])
    draft^.name_length = name_length
    draft^.original_name_length = name_length
    draft^.name_input = {}
}

// Resolve the editable display name without creating or retaining an allocated label.
library_collection_note_edit_name :: proc(
    ji: ^bridgemodel.Euclid_Julia_Interface,
    placement: collections.Placement_View) -> []u8 {
    if placement.custom_name_length > 0 {
        return placement.custom_name[:placement.custom_name_length]
    }
    if placement.kind == .Recording && placement.canonical_name_length > 0 {
        return placement.canonical_name[:placement.canonical_name_length]
    }
    target := tree_find_stable_id(ji, placement.animation_id)
    if target != nil && len(target^.name) > 0 {
        return transmute([]u8)target^.name
    }
    if placement.canonical_name_length > 0 {
        return placement.canonical_name[:placement.canonical_name_length]
    }
    return nil
}

// Discard the live placement and note draft without touching admitted work.
library_collection_note_cancel_edit :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    draft := &state^.ui_runtime.library.placement_edit
    if !draft^.active {
        return true
    }
    draft^ = {}
    note := &state^.ui_runtime.library.collection_note
    note^.editing = false
    note^.edit_requested = false
    note^.dirty = false
    note^.save_failed = false
    note^.leave_editing_after_save = false
    note^.input = {}
    return true
}

// Qualify the active edit against its note owner and committed playback selection.
library_collection_note_edit_is_current :: proc(
    state: ^core.Euclid_General_State) -> bool {
    library := &state^.ui_runtime.library
    draft := &library^.placement_edit
    note := &library^.collection_note
    return draft^.active && draft^.entry_id == note^.identity.entry_id &&
        draft^.note_request_id == note^.request_id &&
        draft^.note_generation == note^.generation &&
        draft^.note_revision == note^.revision &&
        library_collection_note_matches_selection(state)
}

// Save the exact live name and note draft through the immutable combined admission.
library_collection_note_save_edit :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    draft := &state^.ui_runtime.library.placement_edit
    if !draft^.active {
        return false
    }
    identity, failure := collections.placement_identity_for_entry(
        &state^.preferences_runtime.collections_state, draft^.entry_id)
    if failure != .None {
        return false
    }
    if !library_collection_note_edit_is_current(state) {
        log.warn("board_save_stale_placement")
        return false
    }
    name := string(draft^.name_value[:draft^.name_length])
    if name == string(draft^.original_name[:draft^.original_name_length]) {
        placement, _ := collections.placement_resolve(
            &state^.preferences_runtime.collections_state, identity)
        name = string(placement.custom_name[:placement.custom_name_length])
        if placement.custom_name_length == 0 {
            name = string(placement.canonical_name[:placement.canonical_name_length])
        }
    }
    admitted := viewpreferences.settings_save_admit_combined_placement_save(
        state, identity, name, string(draft^.note_value[:draft^.note_length]),
        draft^.notes_on_top)
    if admitted {
        return library_collection_note_cancel_edit(state)
    }
    log.warn("board_save_admission_rejected")
    return admitted
}

// Record one accepted active-editor text revision with the shared save owner.
library_collection_note_edit :: proc(state: ^core.Euclid_General_State) -> bool {
    return viewpreferences.settings_save_collection_note_edit(state)
}

// Persist a changed reading-order preference through the same note revision.
library_collection_note_toggle_order :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.status != .Ready || !note^.editing ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked {
        return false
    }
    draft := &state^.ui_runtime.library.placement_edit
    if draft^.active {
        draft^.notes_on_top = !draft^.notes_on_top
        return true
    }
    note^.notes_on_top = !note^.notes_on_top
    return viewpreferences.settings_save_collection_note_edit(state)
}
