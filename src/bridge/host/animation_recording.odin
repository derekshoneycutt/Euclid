package julia_host

import appcore "../../core"
import recording "../../animation/recording"
import shapemodel "../../shapes/model"

// Open a recording and append its ordered initial clear as one admission.
animation_recording_begin :: proc(
    state: ^appcore.Euclid_General_State,
    take_generation: u64,
    bridge: recording.Recording_Action_Bridge) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    clear_action, valid := recording.recording_action_from_bridge(bridge)
    if !valid {
        return i32(recording.Journal_Admission_Result.Invalid_Action)
    }
    outcome := recording.journal_begin_with_clear(
        &state^.animation_recording_journal, take_generation, clear_action)
    return i32(outcome)
}

// Reserve journal capacity before Julia creates a host identity.
animation_recording_prepare :: proc(
    state: ^appcore.Euclid_General_State,
    take_generation: u64,
    kind: recording.Action_Kind,
    identity_count: i32,
    reference_identity: u64) -> recording.Journal_Admission_Reservation {
    if state == nil || identity_count < 0 {
        return {
            status = .Invalid_Request,
        }
    }
    return recording.journal_prepare_append(
        &state^.animation_recording_journal, take_generation, kind,
        int(identity_count), reference_identity)
}

// Commit a typed action after successful Terminal FIFO admission.
animation_recording_commit :: proc(
    state: ^appcore.Euclid_General_State,
    token: u64,
    bridge: recording.Recording_Action_Bridge) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    action, valid := recording.recording_action_from_bridge(bridge)
    if !valid {
        return i32(recording.Journal_Admission_Result.Invalid_Action)
    }
    outcome := recording.journal_commit_append(
        &state^.animation_recording_journal, token, action)
    return i32(outcome)
}

// Cancel a preflight reservation after native shape reservation fails.
animation_recording_cancel :: proc(
    state: ^appcore.Euclid_General_State, token: u64) -> bool {
    if state == nil {
        return false
    }
    return recording.journal_cancel_append(
        &state^.animation_recording_journal, token)
}

// Roll back the most recently reserved Terminal shape when journal commit fails.
animation_recording_rollback_shape :: proc(
    state: ^appcore.Euclid_General_State,
    kind: recording.Action_Kind,
    host_identity, first_identity, second_identity: u64) -> bool {
    if state == nil {
        return false
    }
    return animation_recording_rollback_shape_dispatch(
        state, kind, host_identity, first_identity, second_identity)
}

// Dispatch rollback to the handler for the reserved shape kind.
animation_recording_rollback_shape_dispatch :: proc(
    state: ^appcore.Euclid_General_State,
    kind: recording.Action_Kind,
    host_identity, first_identity, second_identity: u64) -> bool {
    switch kind {
    case .Point:
        return animation_recording_rollback_point(state, host_identity)
    case .Line:
        return animation_recording_rollback_line(
            state, host_identity, first_identity, second_identity)
    case .Circle:
        return animation_recording_rollback_arc(state, host_identity)
    case .Cycloid:
        return animation_recording_rollback_cycloid(
            state, host_identity, first_identity, second_identity)
    case .Trochoid:
        return animation_recording_rollback_trochoid(state, host_identity)
    case .Label:
        return animation_recording_rollback_label(state, host_identity)
    case .Parabola:
        return animation_recording_rollback_parabola(state, host_identity)
    case .Hyperbola:
        return animation_recording_rollback_hyperbola(state, host_identity)
    case .Polygon:
        return animation_recording_rollback_polygon(
            state, host_identity, first_identity, second_identity)
    case .Circle_Region:
        return animation_recording_rollback_circle_region(
            state, host_identity, first_identity, second_identity)
    case .Pen_Highlight, .Compass_Highlight:
        return true
    case .Transform, .Hide, .Show, .Clear, .Wait:
        return false
    }
    return false
}

// Remove the reserved label suffix using its packed host identity.
animation_recording_rollback_label :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_label(&state^.shape_world, host) == .Ok
}

// Remove the reserved parabola suffix using its packed host identity.
animation_recording_rollback_parabola :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_parabola(
        &state^.shape_world, host) == .Ok
}

// Remove the reserved hyperbola suffix using its packed host identity.
animation_recording_rollback_hyperbola :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_hyperbola(
        &state^.shape_world, host) == .Ok
}

// Remove the reserved point suffix using its packed host identity.
animation_recording_rollback_point :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_point(&state^.shape_world, host) == .Ok
}

// Remove the reserved line suffix using its packed ordered identities.
animation_recording_rollback_line :: proc(
    state: ^appcore.Euclid_General_State,
    host_identity, first_identity, second_identity: u64) -> bool {
    return shapemodel.shape_world_remove_last_line(&state^.shape_world, {
        shape = shapemodel.shape_entity_unpack(host_identity),
        first = shapemodel.shape_entity_unpack(first_identity),
        second = shapemodel.shape_entity_unpack(second_identity),
    }) == .Ok
}

// Remove the reserved circular-arc suffix using its packed host identity.
animation_recording_rollback_arc :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_arc(&state^.shape_world, host) == .Ok
}

// Remove the reserved cycloid suffix using its packed ordered identities.
animation_recording_rollback_cycloid :: proc(
    state: ^appcore.Euclid_General_State,
    host_identity, first_identity, second_identity: u64) -> bool {
    return shapemodel.shape_world_remove_last_cycloid(&state^.shape_world, {
        shape = shapemodel.shape_entity_unpack(host_identity),
        first = shapemodel.shape_entity_unpack(first_identity),
        second = shapemodel.shape_entity_unpack(second_identity),
    }) == .Ok
}

// Remove the reserved trochoid suffix using its packed host identity.
animation_recording_rollback_trochoid :: proc(
    state: ^appcore.Euclid_General_State, host_identity: u64) -> bool {
    host := shapemodel.shape_entity_unpack(host_identity)
    return shapemodel.shape_world_remove_last_trochoid(&state^.shape_world, host) == .Ok
}

// Remove the reserved polygon suffix using its packed ordered identities.
animation_recording_rollback_polygon :: proc(
    state: ^appcore.Euclid_General_State,
    host_identity, first_identity, second_identity: u64) -> bool {
    return shapemodel.shape_world_remove_last_polygon(
        &state^.shape_world, shapemodel.shape_entity_unpack(host_identity),
        shapemodel.shape_entity_unpack(first_identity),
        shapemodel.shape_entity_unpack(second_identity)) == .Ok
}

// Remove the reserved circle-region suffix using its packed center identities.
animation_recording_rollback_circle_region :: proc(
    state: ^appcore.Euclid_General_State,
    host_identity, first_identity, second_identity: u64) -> bool {
    return shapemodel.shape_world_remove_last_circle_region(
        &state^.shape_world, shapemodel.shape_entity_unpack(host_identity),
        shapemodel.shape_entity_unpack(first_identity),
        shapemodel.shape_entity_unpack(second_identity)) == .Ok
}

// Close take membership immediately and queue the ordered finalization request.
animation_recording_close :: proc(
    state: ^appcore.Euclid_General_State, take_generation: u64) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_close(
        &state^.animation_recording_journal, take_generation)
    return i32(outcome)
}

// Copy and queue a validated exact-name save request.
animation_recording_save :: proc(
    state: ^appcore.Euclid_General_State,
    take_generation: u64,
    name: cstring) -> i32 {
    if state == nil || name == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_save(
        &state^.animation_recording_journal, take_generation, string(name))
    return i32(outcome)
}

// Copy and queue a save destined by exact Collection name.
animation_recording_save_collection_name :: proc(
    state: ^appcore.Euclid_General_State,
    take_generation: u64,
    title: cstring,
    collection_name: cstring) -> i32 {
    if state == nil || title == nil || collection_name == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_save_collection_name(
        &state^.animation_recording_journal,
        take_generation, string(title), string(collection_name))
    return i32(outcome)
}

// Copy and queue a save destined by a pinned Collection UUID text.
animation_recording_save_collection_uuid :: proc(
    state: ^appcore.Euclid_General_State,
    take_generation: u64,
    title: cstring,
    collection_uuid: cstring) -> i32 {
    if state == nil || title == nil || collection_uuid == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_save_collection_uuid(
        &state^.animation_recording_journal,
        take_generation, string(title), string(collection_uuid))
    return i32(outcome)
}

// Queue exact-name Collection occurrence lookup in the existing worker lane.
animation_recording_collection_lookup :: proc(
    state: ^appcore.Euclid_General_State,
    name: cstring,
    occurrence: u32) -> i32 {
    if state == nil || name == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_collection_lookup(
        &state^.animation_recording_journal, string(name), occurrence)
    return i32(outcome)
}

// Copy journal status fields to caller-owned storage without exposing live state.
animation_recording_status :: proc(
    state: ^appcore.Euclid_General_State,
    destination: ^recording.Journal_Status) -> bool {
    if state == nil || destination == nil {
        return false
    }
    destination^ = recording.journal_status(
        &state^.animation_recording_journal)
    return true
}

// Copy one joined worker result into Julia-owned output storage.
animation_recording_take_result :: proc(
    state: ^appcore.Euclid_General_State,
    destination: ^recording.Journal_Result) -> bool {
    if state == nil || destination == nil {
        return false
    }
    result, available := recording.journal_take_result(
        &state^.animation_recording_journal)
    if available {
        destination^ = result
    }
    return available
}

// Queue terminal retirement while preserving any admitted named save.
animation_recording_retire :: proc(
    state: ^appcore.Euclid_General_State) -> i32 {
    if state == nil {
        return i32(recording.Journal_Admission_Result.Invalid_Request)
    }
    outcome, _ := recording.journal_retire_current(
        &state^.animation_recording_journal)
    return i32(outcome)
}

// Queue one immutable saved take and its caller-owned clear boundary for loading.
animation_recording_playback_request :: proc(
    state: ^appcore.Euclid_General_State,
    identity: recording.Playback_Request_Identity,
    name: cstring,
    clear_host_ids: []u64) -> i32 {
    if state == nil || name == nil {
        return i32(recording.Playback_Admission_Result.Invalid_Request)
    }
    store := state^.preferences_runtime.settings_store
    if store == nil || store^.status != .Ready {
        return i32(recording.Playback_Admission_Result.Unavailable)
    }
    context = state^.saved_context
    return i32(recording.playback_request_load(
        &state^.animation_recording_playback,
        identity,
        string(name),
        clear_host_ids))
}

// Copy native playback lifecycle state for the ordered Terminal segment.
animation_recording_playback_status :: proc(
    state: ^appcore.Euclid_General_State,
    destination: ^recording.Playback_Status_Snapshot) -> bool {
    if state == nil || destination == nil {
        return false
    }
    context = state^.saved_context
    destination^ = recording.playback_status(
        &state^.animation_recording_playback)
    return true
}

// Start the loaded scheduler when its segment reaches the Terminal FIFO head.
animation_recording_playback_activate :: proc(
    state: ^appcore.Euclid_General_State, request_id: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return recording.playback_activate(
        &state^.animation_recording_playback, request_id)
}

// Request native cancellation without touching state owned by the display thread.
animation_recording_playback_cancel :: proc(
    state: ^appcore.Euclid_General_State, request_id: u64) -> bool {
    if state == nil {
        return false
    }
    context = state^.saved_context
    return recording.playback_cancel(
        &state^.animation_recording_playback, request_id)
}
