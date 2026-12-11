package bridge_abi

import host "../host"
import core "../../core"
import recording "../../animation/recording"

// Open a recording and append its ordered initial clear as one admission.
@(export)
animation_recording_begin :: proc "c" (
    state: ^core.Euclid_General_State,
    take_generation: u64,
    clear_action: recording.Recording_Action_Bridge) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_begin(state, take_generation, clear_action)
}

// Reserve journal capacity before Julia creates a host identity.
@(export)
animation_recording_prepare :: proc "c" (
    state: ^core.Euclid_General_State,
    take_generation: u64,
    kind: recording.Action_Kind,
    identity_count: i32,
    reference_identity: u64) -> recording.Journal_Admission_Reservation {
    if state == nil {
        return {
            status = .Invalid_Request,
        }
    }
    context = state^.saved_context
    return host.animation_recording_prepare(
        state, take_generation, kind, identity_count, reference_identity)
}

// Commit a typed action after successful Terminal FIFO admission.
@(export)
animation_recording_commit :: proc "c" (
    state: ^core.Euclid_General_State,
    token: u64,
    action: recording.Recording_Action_Bridge) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_commit(state, token, action)
}

// Cancel a preflight reservation after native shape reservation fails.
@(export)
animation_recording_cancel :: proc "c" (
    state: ^core.Euclid_General_State, token: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_cancel(state, token)
}

// Roll back the most recently reserved Terminal shape after journal rejection.
@(export)
animation_recording_rollback_shape :: proc "c" (
    state: ^core.Euclid_General_State,
    kind: recording.Action_Kind,
    host_identity, first_identity, second_identity: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_rollback_shape(
        state, kind, host_identity, first_identity, second_identity)
}

// Close take membership immediately and queue the ordered finalization request.
@(export)
animation_recording_close :: proc "c" (
    state: ^core.Euclid_General_State, take_generation: u64) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_close(state, take_generation)
}

// Copy and queue a validated exact-name save request.
@(export)
animation_recording_save :: proc "c" (
    state: ^core.Euclid_General_State,
    take_generation: u64,
    name: cstring) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_save(state, take_generation, name)
}

// Copy and queue a Collection-name save destination.
@(export)
animation_recording_save_collection_name :: proc "c" (
    state: ^core.Euclid_General_State,
    take_generation: u64,
    title: cstring,
    collection_name: cstring) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_save_collection_name(
        state, take_generation, title, collection_name)
}

// Copy and queue a pinned-UUID Collection save destination.
@(export)
animation_recording_save_collection_uuid :: proc "c" (
    state: ^core.Euclid_General_State,
    take_generation: u64,
    title: cstring,
    collection_uuid: cstring) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_save_collection_uuid(
        state, take_generation, title, collection_uuid)
}

// Queue exact-name Collection lookup in the existing worker lane.
@(export)
animation_recording_collection_lookup :: proc "c" (
    state: ^core.Euclid_General_State,
    name: cstring,
    occurrence: u32) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_collection_lookup(
        state, name, occurrence)
}

// Copy journal status fields to caller-owned storage without exposing live state.
@(export)
animation_recording_status :: proc "c" (
    state: ^core.Euclid_General_State,
    destination: ^recording.Journal_Status) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_status(state, destination)
}

// Copy one joined worker result into Julia-owned output storage.
@(export)
animation_recording_take_result :: proc "c" (
    state: ^core.Euclid_General_State,
    destination: ^recording.Journal_Result) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_take_result(state, destination)
}

// Queue terminal retirement while preserving any admitted named save.
@(export)
animation_recording_retire :: proc "c" (
    state: ^core.Euclid_General_State) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    return host.animation_recording_retire(state)
}

// Queue one immutable saved take and a copied clear boundary for native playback.
@(export)
animation_recording_playback_request :: proc "c" (
    state: ^core.Euclid_General_State,
    identity: ^recording.Playback_Request_Identity,
    name: cstring,
    clear_host_ids: ^u64,
    clear_host_count: i32) -> i32 {
    if state == nil || identity == nil || clear_host_count < 0 ||
       clear_host_count > recording.RECORDING_PLAYBACK_CLEAR_CAPACITY ||
       (clear_host_count > 0 && clear_host_ids == nil) {
        return i32(recording.Playback_Admission_Result.Invalid_Request)
    }
    context = state^.saved_context
    clear_ids: []u64
    if clear_host_count > 0 {
        clear_ids = (cast([^]u64)clear_host_ids)[0:int(clear_host_count)]
    }
    return host.animation_recording_playback_request(
        state,
        identity^,
        name,
        clear_ids)
}


// Copy native playback lifecycle state to caller-owned storage.
@(export)
animation_recording_playback_status :: proc "c" (
    state: ^core.Euclid_General_State,
    destination: ^recording.Playback_Status_Snapshot) -> bool {
    if state == nil || destination == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_playback_status(state, destination)
}

// Activate the native playback cursor at its ordered FIFO boundary.
@(export)
animation_recording_playback_activate :: proc "c" (
    state: ^core.Euclid_General_State, request_id: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_playback_activate(state, request_id)
}

// Request native playback cancellation.
@(export)
animation_recording_playback_cancel :: proc "c" (
    state: ^core.Euclid_General_State, request_id: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return host.animation_recording_playback_cancel(state, request_id)
}
