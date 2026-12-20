package uioverlay

import recording "../../../animation/recording"
import julia "../../../bridge/host"
import bridgemodel "../../../bridge/model"
import collections "../../../collections"
import core "../../../core"
import viewpreferences "../../preferences"
import uilibrary "../library"
import uuid "core:encoding/uuid"
import log "core:log"

// Borrow the active durable occurrence, not the stopped Builder take.
saved_recording_selection :: proc(
    state: ^core.Euclid_General_State) -> ^collections.Entry {
    if state == nil || state^.julia_interface == nil ||
        state^.julia_interface^.selected_animation !=
            &state^.julia_interface^.null_animation {
        return nil
    }
    set := &state^.preferences_runtime.collections_state
    index := collections.find_entry(
        set, state^.ui_runtime.playback.recording_placement_id)
    if index < 0 || set^.entries[index].kind != .Recording {
        return nil
    }
    return &set^.entries[index]
}

// Capture the visible name in the immutable add mutation and keep the original title.
saved_recording_add :: proc(
    state: ^core.Euclid_General_State,
    destination: uuid.Identifier) -> collections.Mutation_Error {
    source := saved_recording_selection(state)
    if source == nil {
        return .Invalid_Entry
    }
    set := &state^.preferences_runtime.collections_state
    id, ok := membership_new_id(set)
    if !ok {
        return .Invalid_Entry
    }
    name := source^.custom_name if source^.custom_name_length > 0 else
        source^.canonical_name
    mutation, failure := collections.make_collection_recording_add_mutation(
        set, destination, id, source^.recording_id, string(name))
    if failure != .None {
        log.warnf("saved_recording_placement_rejected policy=%v", failure)
        return .Policy
    }
    result := viewpreferences.settings_save_collection_mutation(
        state, mutation, string(source^.canonical_name))
    if result == .None {
        state^.ui_runtime.recording_removal = {}
    }
    return result
}

// Add one exact addressed recording occurrence, inheriting that placement's source name.
saved_recording_add_exact :: proc(
    state: ^core.Euclid_General_State, entry_id,
    destination: uuid.Identifier) -> collections.Mutation_Error {
    set := &state^.preferences_runtime.collections_state
    index := collections.find_entry(set, entry_id)
    if index < 0 || set^.entries[index].kind != .Recording {
        return .Invalid_Entry
    }
    source := &set^.entries[index]
    id, ok := membership_new_id(set)
    if !ok {
        return .Invalid_Entry
    }
    name := source^.custom_name if source^.custom_name_length > 0 else
        source^.canonical_name
    mutation, failure := collections.make_collection_recording_add_mutation(
        set, destination, id, source^.recording_id, string(name))
    if failure != .None {
        log.warnf("saved_recording_placement_rejected policy=%v", failure)
        return .Policy
    }
    result := viewpreferences.settings_save_collection_mutation(
        state, mutation, string(source^.canonical_name))
    if result == .None {
        state^.ui_runtime.recording_removal = {}
    }
    return result
}

// Read the exact armed occurrence only while its membership and generation still match.
saved_recording_confirmation :: proc(
    state: ^core.Euclid_General_State) -> collections.Placement_Identity {
    confirmation := &state^.ui_runtime.recording_removal
    if confirmation^.placement.entry_id == {} {
        return {}
    }
    active := saved_recording_selection(state)
    set := &state^.preferences_runtime.collections_state
    if active == nil || active^.id != confirmation^.placement.entry_id ||
        state^.julia_interface^.content_generation != confirmation^.generation ||
        collections.recording_placement_count(set, active^.recording_id) != 1 {
        return {}
    }
    return confirmation^.placement
}

// Admit ordinary removals immediately; last removals require a separate quiet activation.
saved_recording_confirm_removal :: proc(
    state: ^core.Euclid_General_State, identity: collections.Placement_Identity,
    recording_id: uuid.Identifier, now: f64, multiple_click: bool) -> bool {
    set := &state^.preferences_runtime.collections_state
    if collections.recording_placement_count(set, recording_id) != 1 {
        return true
    }
    previous := saved_recording_confirmation(state)
    last := state^.ui_runtime.recording_removal.last_activation_seconds
    state^.ui_runtime.recording_removal = {
        placement = identity,
        generation = state^.julia_interface^.content_generation,
        last_activation_seconds = now,
    }
    return previous == identity && !multiple_click &&
        uilibrary.tree_collection_delete_quiet(last, now)
}

// Apply an exact removal and transfer the active selection only if it owned that occurrence.
saved_recording_remove :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity) -> collections.Mutation_Error {
    set := &state^.preferences_runtime.collections_state
    index := collections.find_entry(set, identity.entry_id)
    if index < 0 || set^.entries[index].kind != .Recording ||
        !uilibrary.library_entry_name_flush(state, identity.entry_id) {
        return .Policy
    }
    source := &set^.entries[index]
    note := &state^.ui_runtime.library.collection_note
    if note^.identity.entry_id == identity.entry_id && note^.dirty {
        _ = uilibrary.library_collection_note_done(state)
        return .Policy
    }
    recording_id, active_id := source^.recording_id, source^.id
    mutation: collections.Mutation = {
        kind = .Remove_Favorite,
        entry_id = identity.entry_id,
        placement = identity,
        recording_id = recording_id,
    }
    if identity.collection_id != collections.FAVORITES_COLLECTION_ID {
        store := &state^.preferences_runtime.collections_state
        prepared, failure := collections.make_collection_recording_remove_mutation(
            store, identity)
        if failure != .None || prepared.recording_id != recording_id {
            return .Policy
        }
        mutation = prepared
    }
    result := viewpreferences.settings_save_collection_mutation(state, mutation)
    if result == .None && active_id == identity.entry_id {
        saved_recording_transfer_selection(state, active_id, recording_id)
    }
    return result
}

// Preserve playback on a surviving occurrence or leave the recording for a usable view.
saved_recording_transfer_selection :: proc(
    state: ^core.Euclid_General_State, old_id, recording_id: uuid.Identifier) {
    runtime := &state^.ui_runtime
    runtime^.recording_removal = {}
    set := &state^.preferences_runtime.collections_state
    for entry in set^.entries[:set^.entry_count] {
        if entry.kind == .Recording && entry.recording_id == recording_id {
            recording.playback_rebind_recording_placement(
                &state^.animation_recording_playback, old_id, entry.id)
            runtime^.playback.recording_placement_id = entry.id
            runtime^.library.tree.selected_item_id = entry.id
            runtime^.library.tree.reveal_stable_id = entry.id
            runtime^.library.tree.reveal_pending = true
            runtime^.library.tree.reveal_reason = .Programmatic
            if !uilibrary.tree_collection_note_select(state, entry.id) {
                log.warn("saved_recording_rebound_note_rejected")
            }
            return
        }
    }
    membership_close(state, false)
    julia.animation_recording_playback_retire_selection(state, old_id)
    runtime^.playback.recording_placement_id = {}
    saved_recording_select_fallback(state)
}

// Prefer Builder; select a registered canonical animation if Builder is unavailable.
saved_recording_select_fallback :: proc(state: ^core.Euclid_General_State) {
    fallback: ^bridgemodel.Euclid_Julia_Animation_Interface
    for node := state^.julia_interface^.animation_head; node != nil;
        node = node^.next_in_registry {
        if node^.node_kind == .Builder {
            fallback = node
            break
        }
        if fallback == nil && node^.node_kind == .Animation {
            fallback = node
        }
    }
    if fallback == nil {
        log.error("saved_recording_fallback_unavailable")
        return
    }
    admission := julia.request_animation_selection(state, fallback, fallback^.stable_id)
    if admission == .Apply {
        state^.ui_runtime.library.tree.selected_item_id = fallback^.stable_id
    } else if admission == .Rejected {
        log.error("saved_recording_fallback_selection_rejected")
    }
}
