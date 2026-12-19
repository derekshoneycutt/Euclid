package recording

import sync "core:sync"
import uuid "core:encoding/uuid"

// Admit one generation-qualified playback request and copy its clear boundary.
playback_request_load :: proc(
    playback: ^Playback,
    identity: Playback_Request_Identity,
    name: string,
    clear_host_ids: []u64) -> Playback_Admission_Result {
    if playback == nil ||
       !playback_request_is_valid(identity, name, clear_host_ids) {
        return .Invalid_Request
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status == .Requested || playback^.status == .Loading ||
       playback^.status == .Ready || playback^.status == .Playing {
        return .Busy
    }
    playback^.request = {
        request_id = identity.request_id,
        session_generation = identity.session_generation,
        runtime_generation = identity.runtime_generation,
        animation_generation = identity.animation_generation,
        name_length = u16(len(name)),
        clear_host_count = u16(len(clear_host_ids)),
    }
    copy(playback^.request.name[:], transmute([]u8)name)
    copy(playback^.request.clear_host_ids[:], clear_host_ids)
    playback_reset_after_request(playback)
    playback^.status = .Requested
    return .Accepted
}

// Stage a Library recording until the Julia animation lifecycle reaches the null owner.
playback_stage_recording_load :: proc(
    playback: ^Playback,
    recording_id: uuid.Identifier,
    recording_selection_id: uuid.Identifier) -> bool {
    if playback == nil || recording_id == {} || recording_selection_id == {} {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    playback^.staged_recording_id = recording_id
    playback^.staged_recording_selection_id = recording_selection_id
    playback^.cancel_requested = true
    return true
}

// Retarget an occurrence without restarting its definition or in-flight load.
playback_rebind_recording_placement :: proc(
    playback: ^Playback, old_id, new_id: uuid.Identifier) {
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.staged_recording_selection_id == old_id {
        playback^.staged_recording_selection_id = new_id
        if new_id == {} {
            playback^.staged_recording_id = {}
        }
    }
    if playback^.request.recording_selection_id == old_id && new_id != {} {
        playback^.request.recording_selection_id = new_id
    }
}

// Admit a staged recording with post-lifecycle runtime and animation generations.
playback_admit_staged_recording_load :: proc(
    playback: ^Playback,
    identity: Playback_Request_Identity,
    selection_id: uuid.Identifier) -> Playback_Admission_Result {
    if playback == nil {
        return .Invalid_Request
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    recording_id := playback^.staged_recording_id
    recording_selection_id := playback^.staged_recording_selection_id
    if recording_selection_id != selection_id {
        playback^.staged_recording_id = {}
        playback^.staged_recording_selection_id = {}
        return .Invalid_Request
    }
    if recording_id == {} || recording_selection_id == {} ||
       playback^.active_execution_generation != 0 ||
       (playback^.status != .Idle && playback^.status != .Cancelled &&
        playback^.status != .Completed && playback^.status != .Failed) ||
       identity.request_id == 0 ||
       identity.session_generation == 0 ||
       identity.runtime_generation == 0 ||
       identity.animation_generation == 0 {
        return .Invalid_Request
    }
    playback^.staged_recording_id = {}
    playback^.staged_recording_selection_id = {}
    playback^.request = {
        request_id = identity.request_id,
        session_generation = identity.session_generation,
        runtime_generation = identity.runtime_generation,
        animation_generation = identity.animation_generation,
        recording_id = recording_id,
        recording_selection_id = recording_selection_id,
    }
    playback_reset_after_request(playback)
    playback^.status = .Requested
    return .Accepted
}

// Admit a Library recording UUID load with selection-qualified identity.
playback_request_recording_load :: proc(
    playback: ^Playback,
    identity: Playback_Request_Identity,
    recording_id: uuid.Identifier,
    recording_selection_id: uuid.Identifier,
    clear_host_ids: []u64) -> Playback_Admission_Result {
    if playback == nil || recording_id == {} ||
       recording_selection_id == {} ||
       len(clear_host_ids) > RECORDING_PLAYBACK_CLEAR_CAPACITY {
        return .Invalid_Request
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status == .Playing {
        return .Busy
    }
    if identity.request_id == 0 ||
       identity.session_generation == 0 ||
       identity.runtime_generation == 0 ||
       identity.animation_generation == 0 {
        return .Invalid_Request
    }
    playback^.request = {
        request_id = identity.request_id,
        session_generation = identity.session_generation,
        runtime_generation = identity.runtime_generation,
        animation_generation = identity.animation_generation,
        clear_host_count = u16(len(clear_host_ids)),
        recording_id = recording_id,
        recording_selection_id = recording_selection_id,
    }
    copy(playback^.request.clear_host_ids[:], clear_host_ids)
    playback_reset_after_request(playback)
    playback^.status = .Requested
    return .Accepted
}

// Reset mutable playback storage immediately after a validated load request.
playback_reset_after_request :: proc(playback: ^Playback) {
    playback^.action_count = 0
    playback_reset_run_locked(playback)
}

// Reset one run without discarding its loaded actions or their request identity.
playback_reset_run_locked :: proc(playback: ^Playback) {
    playback^.cursor = 0
    playback^.current_action = {}
    playback^.action_active = false
    playback^.current_action_started = false
    playback^.wait_elapsed = 0
    playback^.local_identity_count = 0
    playback^.host_identity_count = 0
    playback^.failure = .None
    playback^.cancel_requested = false
    playback^.initial_clear_done = false
    playback^.completion_requested = false
    playback^.completed = false
    playback^.restart_requested = false
    playback^.cycle_hold_elapsed = 0
}

// Allocate one bounded monotonic playback request identity.
playback_next_request_id :: proc(playback: ^Playback) -> u64 {
    if playback == nil {
        return 0
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.next_request_id >= u64(1) << 49 {
        playback^.next_request_id = 0
    }
    playback^.next_request_id += 1
    return playback^.next_request_id
}

// Validate request generations, exact name bytes, and the bounded clear boundary.
playback_request_is_valid :: proc(
    identity: Playback_Request_Identity,
    name: string,
    clear_host_ids: []u64) -> bool {
    if identity.request_id == 0 ||
       identity.request_id >= (u64(1) << 49) ||
       identity.session_generation == 0 ||
       identity.runtime_generation == 0 ||
       identity.animation_generation == 0 ||
       !recording_name_is_valid(name) ||
       len(clear_host_ids) > RECORDING_PLAYBACK_CLEAR_CAPACITY {
        return false
    }
    for host_id in clear_host_ids {
        if host_id == 0 {
            return false
        }
    }
    return true
}

// Copy a pending load request without changing its state before worker admission.
playback_pending_load :: proc(
    playback: ^Playback) -> (Playback_Load_Request, bool) {
    if playback == nil {
        return {}, false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Requested {
        return {}, false
    }
    return playback^.request, true
}

// Mark the request in flight only after its worker task has been accepted.
playback_mark_loading :: proc(playback: ^Playback, request_id: u64) -> bool {
    if playback == nil || request_id == 0 {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Requested ||
       playback^.request.request_id != request_id {
        return false
    }
    playback^.status = .Loading
    return true
}

// Activate a fully loaded run only when its ordered Terminal segment reaches the head.
playback_activate :: proc(playback: ^Playback, request_id: u64) -> bool {
    if playback == nil || request_id == 0 {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Ready ||
       playback^.request.request_id != request_id {
        return false
    }
    playback^.status = .Playing
    return true
}

// Begin direct evaluation of a loaded Library take while holding its mutex.
playback_request_completion_locked :: proc(playback: ^Playback) -> bool {
    if (playback^.status != .Ready && playback^.status != .Playing &&
        playback^.status != .Completed) ||
       playback^.request.recording_id == {} ||
       playback^.cancel_requested || playback^.completed {
        return false
    }
    playback^.completion_requested = true
    playback^.completed = false
    playback^.cursor = 0
    playback^.action_active = false
    playback^.wait_elapsed = 0
    playback^.initial_clear_done = false
    return true
}

// Publish direct completion under the same mutex used to evaluate the figure.
playback_complete_completion_locked :: proc(playback: ^Playback) {
    playback^.completion_requested = false
    playback^.completed = true
    playback^.action_active = false
    playback^.status = .Completed
}

// Route restart to the selected recording's fixed-step owner instead of Julia.
playback_request_recording_restart :: proc(
    playback: ^Playback, selection_id: uuid.Identifier) -> bool {
    if playback == nil || selection_id == {} {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.staged_recording_selection_id == selection_id {
        return true
    }
    if playback^.request.recording_id == {} ||
       playback^.request.recording_selection_id != selection_id ||
       playback^.cancel_requested {
        return false
    }
    if playback^.status == .Ready || playback^.status == .Playing ||
       playback^.status == .Completed {
        playback^.restart_requested = true
    }
    return true
}

// Publish one joined immutable action list after complete validation.
playback_complete_load :: proc(
    playback: ^Playback,
    request_id: u64,
    actions: []Recording_Action,
    succeeded: bool) -> bool {
    if playback == nil || request_id == 0 {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Loading ||
       playback^.request.request_id != request_id {
        return false
    }
    if playback^.cancel_requested {
        playback^.status = .Cancelled
        return true
    }
    if !succeeded {
        playback^.failure = .Load_Failed
        playback^.status = .Failed
        return true
    }
    if len(actions) > RECORDING_MAX_ACTIONS ||
       recording_actions_valid(actions) != .None {
        playback^.failure = .Invalid_Actions
        playback^.status = .Failed
        return true
    }
    copy(playback^.actions[:], actions)
    playback^.action_count = len(actions)
    playback^.cursor = 0
    playback^.action_active = false
    playback^.wait_elapsed = 0
    playback^.status = .Ready
    return true
}

// Claim the next validated action for the native sequential executor.
playback_take_action :: proc(
    playback: ^Playback) -> (Recording_Action, bool) {
    if playback == nil {
        return {}, false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Playing || playback^.action_active {
        return {}, false
    }
    if playback^.cancel_requested {
        playback^.status = .Cancelled
        return {}, false
    }
    if playback^.cursor >= playback^.action_count {
        playback^.status = .Completed
        return {}, false
    }
    action := playback^.actions[playback^.cursor]
    playback^.cursor += 1
    playback^.current_action = action
    playback^.action_active = true
    playback^.wait_elapsed = 0
    return action, true
}

// Retire one completed action and permit the cursor to admit its successor.
playback_complete_action :: proc(playback: ^Playback) -> bool {
    if playback == nil {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.status != .Playing || !playback^.action_active {
        return false
    }
    playback^.current_action = {}
    playback^.action_active = false
    playback^.wait_elapsed = 0
    return true
}

// Return the bounded playback status to a bridge caller.
playback_status :: proc(playback: ^Playback) -> Playback_Status_Snapshot {
    if playback == nil {
        return {
            status = .Failed,
            failure = .Load_Failed,
        }
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    return {
        request_id = playback^.request.request_id,
        action_count = u32(playback^.action_count),
        cursor = u32(playback^.cursor),
        status = playback^.status,
        failure = playback^.failure,
    }
}

// Request cancellation and let the display owner retire any active native operation.
playback_cancel :: proc(playback: ^Playback, request_id: u64) -> bool {
    if playback == nil || request_id == 0 {
        return false
    }
    sync.mutex_lock(&playback^.mutex)
    defer sync.mutex_unlock(&playback^.mutex)
    if playback^.request.request_id != request_id ||
       playback^.status == .Idle || playback^.status == .Completed ||
       playback^.status == .Failed || playback^.status == .Cancelled {
        return false
    }
    playback^.cancel_requested = true
    if playback^.status == .Requested {
        playback^.status = .Cancelled
    }
    return true
}
