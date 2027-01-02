package uilibrary

import core "../../../core"
import collections "../../../collections"
import viewmodel "../model"
import viewpreferences "../../preferences"
import bridgemodel "../../../bridge/model"
import uuid "core:encoding/uuid"
import log "core:log"
import recording "../../../animation/recording"

// Reload or retain a clean note after generation changes without debounced writes.
library_collection_note_service :: proc(
    state: ^core.Euclid_General_State, delta_seconds: f32) {
    if state == nil {
        return
    }
    library_collection_note_service_edit_intent(state)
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
    draft^.name_focus_pending = true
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

// Admit exact Board Edit immediately or retain one bounded selection/Notes intent.
library_collection_note_admit_edit :: proc(
    state: ^core.Euclid_General_State, entry_id: uuid.Identifier) -> bool {
    identity, allowed := library_collection_note_edit_admission(state, entry_id)
    if !allowed {
        return false
    }
    if library_collection_note_enter_library_edit(state, entry_id) {
        library_collection_note_clear_edit_intent(state)
        return true
    }
    index := tree_projection_find(&state^.ui_runtime.library.tree.projection, entry_id)
    if index == TREE_NO_ITEM {
        return false
    }
    item := state^.ui_runtime.library.tree.projection.items[index]
    if item == nil || item^.kind != .Placement {
        return false
    }
    if library_collection_note_exact_loading(state, identity) {
        library_collection_note_bind_edit_intent(state, identity)
        _ = viewpreferences.settings_save_collection_note_load(state, identity, true)
        return true
    }
    admission := tree_request_placement_selection(state, item, false)
    if admission == .Rejected {
        library_collection_note_clear_edit_intent(state)
        return false
    }
    library_collection_note_bind_edit_intent(state, identity)
    _ = viewpreferences.settings_save_collection_note_load(state, identity, true)
    return true
}

// Resolve exact writable placement identity under the shared Library Edit guards.
library_collection_note_edit_admission :: proc(
    state: ^core.Euclid_General_State,
    entry_id: uuid.Identifier) -> (collections.Placement_Identity, bool) {
    if state == nil || entry_id == {} ||
        state^.ui_runtime.library.placement_edit.active ||
        state^.ui_runtime.library.search.active ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked ||
        state^.preferences_runtime.combined_save_pending {
        return {}, false
    }
    set := &state^.preferences_runtime.collections_state
    identity, failure := collections.placement_identity_for_entry(set, entry_id)
    if failure != .None {
        return {}, false
    }
    index := collections.find_collection(set, identity.collection_id)
    return identity, index >= 0 && !set^.collections[index].is_read_only
}

// Bind exact placement and current owner generations for one Edit intent.
library_collection_note_bind_edit_intent :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity) {
    library := &state^.ui_runtime.library
    intent := &library^.edit_intent
    intent^.active = true
    intent^.identity = identity
    intent^.selection_attempt = library^.edit_selection_attempt
    intent^.runtime_generation = 0
    intent^.content_generation = 0
    if state^.julia_runtime_service != nil {
        intent^.runtime_generation =
            state^.julia_runtime_service^.runtime_generation
    }
    if state^.julia_interface != nil {
        intent^.content_generation =
            state^.julia_interface^.content_generation
    }
    intent^.memory_generation = state^.animation_memory.generation
    intent^.note_request_id = library^.collection_note.request_id
}

// Clear one deferred Edit intent without touching a live placement draft.
library_collection_note_clear_edit_intent :: proc(
    state: ^core.Euclid_General_State) {
    state^.ui_runtime.library.edit_intent = {}
}

// Return whether exact selection and a staged/loading owner already match.
library_collection_note_exact_loading :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity) -> bool {
    library := &state^.ui_runtime.library
    note := &library^.collection_note
    if note^.identity.entry_id != identity.entry_id {
        return false
    }
    if note^.status == .Idle || note^.status == .Failed {
        return false
    }
    if note^.recording_id != {} {
        playback_status := recording.playback_status(&state^.animation_recording_playback)
        return state^.ui_runtime.playback.recording_placement_id == identity.entry_id &&
            playback_status.status != .Failed && playback_status.status != .Cancelled &&
            playback_status.status != .Idle
    }
    ji := state^.julia_interface
    if ji == nil || ji^.current_animation == nil || ji^.selected_animation == nil {
        return false
    }
    target := ji^.current_animation
    return target^.stable_id == note^.animation_id &&
        ji^.selected_animation^.stable_id == note^.animation_id
}

// Consume one exact Edit intent only after exact selection, Notes, and owner generations commit.
library_collection_note_service_edit_intent :: proc(
    state: ^core.Euclid_General_State) {
    library := &state^.ui_runtime.library
    intent := &library^.edit_intent
    if !intent^.active {
        return
    }
    if !library_collection_note_edit_intent_is_current(state, intent) {
        library_collection_note_clear_edit_intent(state)
        return
    }
    library_collection_note_edit_intent_consume(state, intent)
}

// Qualify one Edit intent against generations, locks, attempt, and live placement.
library_collection_note_edit_intent_is_current :: proc(
    state: ^core.Euclid_General_State,
    intent: ^viewmodel.Ui_Library_Edit_Intent) -> bool {
    library := &state^.ui_runtime.library
    if library^.search.active ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked ||
        intent^.selection_attempt != library^.edit_selection_attempt {
        return false
    }
    if state^.julia_runtime_service != nil &&
        intent^.runtime_generation !=
            state^.julia_runtime_service^.runtime_generation {
        return false
    }
    if state^.julia_interface != nil &&
        intent^.content_generation != state^.julia_interface^.content_generation {
        return false
    }
    _, failure := collections.placement_identity_for_entry(
        &state^.preferences_runtime.collections_state,
        intent^.identity.entry_id)
    return failure == .None
}

// Consume one current Edit intent after exact note and owner readiness.
library_collection_note_edit_intent_consume :: proc(
    state: ^core.Euclid_General_State,
    intent: ^viewmodel.Ui_Library_Edit_Intent) {
    library := &state^.ui_runtime.library
    note := &library^.collection_note
    if note^.identity.entry_id != intent^.identity.entry_id &&
        note^.status == .Ready {
        library_collection_note_clear_edit_intent(state)
        return
    }
    if note^.identity.entry_id == intent^.identity.entry_id {
        intent^.note_request_id = note^.request_id
        intent^.memory_generation = note^.generation
        if note^.status == .Ready &&
            library_collection_note_matches_selection(state) &&
            library_collection_note_enter_library_edit(state, intent^.identity.entry_id) {
            library_collection_note_clear_edit_intent(state)
            return
        }
        if note^.status == .Failed {
            library_collection_note_clear_edit_intent(state)
            return
        }
    }
    if note^.recording_id != {} && note^.identity.entry_id == intent^.identity.entry_id {
        playback_status := recording.playback_status(
            &state^.animation_recording_playback)
        if playback_status.status == .Failed || playback_status.status == .Cancelled {
            library_collection_note_clear_edit_intent(state)
        }
    }
}

// Enter Edit from the Library and request one Name focus handoff for this draft.
library_collection_note_enter_library_edit :: proc(
    state: ^core.Euclid_General_State, entry_id: uuid.Identifier) -> bool {
    if !library_collection_note_enter_edit(state, entry_id) {
        return false
    }
    draft := &state^.ui_runtime.library.placement_edit
    draft^.library_origin = true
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

// Explicitly cancel Board Edit and request a return to its visible Library origin.
library_collection_note_cancel_edit_from_input :: proc(
    state: ^core.Euclid_General_State) {
    library := &state^.ui_runtime.library
    if library^.placement_edit.active && library^.placement_edit.library_origin {
        library^.placement_edit_return_focus = library^.placement_edit.entry_id
    } else if library^.placement_edit.active {
        library^.placement_edit_return_board = true
    }
    _ = library_collection_note_cancel_edit(state)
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
        library_collection_note_cancel_edit_from_input(state)
        return true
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
