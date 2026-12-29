package viewpreferences

import taskpool "../../taskpool"
import setting_model "../../settings"
import user_data "../../persistence/userdata"
import evidence_session "../../evidence/session"
import evidence_trace "../../evidence/trace"
import log "core:log"
import sync "core:sync"
import preferencesmodel "model"
import core "../../core"
import collections "../../collections"
import viewmodel "../ui/model"
import viewuserdata "../userdata"
import animation_model "../../core/animation"
import recording "../../animation/recording"
import buildermodel "../../animation/builder"
import uuid "core:encoding/uuid"

SETTINGS_SAVE_MAX_ATTEMPTS :: 3
SETTINGS_SAVE_RETRY_DELAY_FRAMES :: 60

Combined_Admission_Inputs :: struct {
    placement: collections.Placement_View,
    mutation: collections.Mutation,
    valid: bool,
}

// Commit one immutable preference payload on a shared worker.
settings_save_worker :: proc(
    payload: rawptr, token: taskpool.Task_Cancellation_Token) -> taskpool.Task_Result {
    _ = token
    task := cast(^preferencesmodel.Settings_Save_Task_Payload)payload
    task^.worker_thread_id = sync.current_thread_id()
    switch task^.kind {
    case .User_Data_Batch:
        settings_save_worker_user_data(task)
    case .Collection_Note_Read:
        settings_save_worker_note_read(task)
    case .Collection_Note_Write:
        settings_save_worker_note_write(task)
    case .Combined_Placement_Save:
        settings_save_worker_combined(task)
    case .User_Exercise:
        return settings_save_worker_user_exercise(task)
    case .Animation_Recording:
        return settings_save_worker_recording(task)
    case .Animation_Recording_Load:
        return settings_save_worker_recording_load(task)
    }
    return settings_save_worker_note_result(task)
}

// Commit the coalesced settings and collection batch on the worker.
settings_save_worker_user_data :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) {
    task^.result = user_data.store_commit_user_data_with_recording_saves(
        task^.store, task^.changes, task^.mutations[:task^.mutation_count],
        task^.recording_save_refs[:task^.recording_save_count])
}

// Read one note snapshot on the shared user-data worker.
settings_save_worker_note_read :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) {
    task^.note_read_result, task^.note_failure = user_data.store_read_collection_note(
        task^.store, task^.note_identity, task^.note_text[:])
}

// Write one note-only task on the shared user-data worker.
settings_save_worker_note_write :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) {
    task^.note_failure = user_data.store_write_collection_note(
        task^.store, task^.note_identity,
        string(task^.note_text[:task^.note_text_length]),
        task^.note_notes_on_top)
}

// Execute one recording journal task and return its bounded worker outcome.
settings_save_worker_recording :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) -> taskpool.Task_Result {
    task^.recording_task.failure =
        user_data.store_recording_journal_task_execute(
            task^.store, &task^.recording_task)
    return .Succeeded if
        user_data.store_error_is_clear(task^.recording_task.failure) else .Failed
}

// Execute one recording playback-load task and return its worker outcome.
settings_save_worker_recording_load :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) -> taskpool.Task_Result {
    task^.recording_load_task.failure = user_data.store_user_recording_load_task_execute(
        task^.store, &task^.recording_load_task)
    return .Succeeded if user_data.store_error_is_clear(
        task^.recording_load_task.failure) else .Failed
}

// Copy a combined payload and commit it on the shared user-data worker.
settings_save_worker_combined :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) {
    combined: user_data.Combined_Placement_Save = {
        identity = task^.combined_save.identity,
        name_mutation = task^.combined_save.name_mutation,
        name_changed = task^.combined_save.name_changed,
        note_changed = task^.combined_save.note_changed,
        note_text_length = task^.combined_save.note_text_length,
        notes_on_top = task^.combined_save.notes_on_top,
    }
    copy(combined.note_text[:combined.note_text_length],
        task^.combined_save.note_text[:combined.note_text_length])
    task^.result =
        user_data.store_commit_combined_placement_save(task^.store, combined)
}

// Convert note-task failures into the shared worker's bounded result shape.
settings_save_worker_note_result :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) -> taskpool.Task_Result {
    if task^.kind == .Combined_Placement_Save {
        return .Succeeded if task^.result.outcome == .Committed else .Failed
    }
    if task^.kind != .User_Data_Batch {
        outcome := user_data.Commit_Outcome.Not_Committed
        if user_data.store_error_is_clear(task^.note_failure) {
            outcome = .Committed
        }
        task^.result = {
            outcome = outcome,
            failure = task^.note_failure,
        }
    }
    return .Succeeded if task^.result.outcome == .Committed else .Failed
}

// Match a joined journal result to its take before publishing or discarding it.
settings_save_apply_recording_result :: proc(
    state: ^core.Euclid_General_State,
    task_result: taskpool.Task_Result) {
    task := state^.preferences_runtime.settings_save_payload.recording_task
    succeeded := task_result == .Succeeded &&
        user_data.store_error_is_clear(task.failure)
    destination: recording.Journal_Destination_Result = {
        uuid_text = task.destination_uuid,
        uuid_length = task.destination_uuid_length,
    }
    if !recording.journal_complete_destination(
        &state^.animation_recording_journal,
        task.request_id, task.take_generation, succeeded,
        &destination) {
        if !recording.journal_is_retiring(
            &state^.animation_recording_journal) {
            log.error("recording_journal_completion_identity_mismatch")
        }
    }

    if succeeded && task.operation == .Save &&
       task.destination_kind != .Terminal {
        settings_save_refresh_recording_collection(state)
    }
    if !succeeded {
        settings_save_log_recording_failure(&task)
    }
}

// Report one joined recording save or write failure with store details.
settings_save_log_recording_failure :: proc(
    task: ^user_data.User_Recording_Journal_Task) {
    if task.operation == .Save {
        log.errorf(
            "recording_journal_save_failed generation=%d request_id=%d error=%d sqlite_operation=%d sqlite_result=%d sqlite_extended=%d sqlite_validation=%d",
            task.take_generation, task.request_id, int(task.failure.kind),
            int(task.failure.sqlite_error.operation),
            int(task.failure.sqlite_error.result),
            task.failure.sqlite_error.extended_result,
            int(task.failure.sqlite_error.validation))
        return
    }
    log.errorf(
        "recording_journal_write_failed generation=%d request_id=%d error=%d sqlite_operation=%d sqlite_result=%d sqlite_extended=%d sqlite_validation=%d",
        task.take_generation, task.request_id, int(task.failure.kind),
        int(task.failure.sqlite_error.operation),
        int(task.failure.sqlite_error.result),
        task.failure.sqlite_error.extended_result,
        int(task.failure.sqlite_error.validation))
}

// Reload the committed Collection snapshot and reconcile its Library projection.
settings_save_refresh_recording_collection :: proc(
    state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    runtime := &state^.preferences_runtime
    if runtime^.settings_store == nil {
        return
    }
    failure := user_data.store_load_collections(runtime^.settings_store,
        &runtime^.collections_state)
    if !user_data.store_error_is_clear(failure) {
        log.error("recording_collection_library_refresh_failed")
        state^.ui_runtime.library.tree.projection.valid = false
        return
    }
    runtime^.collection_revision += 1
    state^.ui_runtime.library.tree.projection.valid = false
}

// Run an exercise operation through the existing joined user-store worker lane.
settings_save_worker_user_exercise :: proc(
    task: ^preferencesmodel.Settings_Save_Task_Payload) -> taskpool.Task_Result {
    failure := user_data.store_user_exercise_task_execute(
        task^.store, &task^.user_exercise)
    task^.user_exercise.failure = failure
    return .Succeeded if user_data.store_error_is_clear(failure) else .Failed
}

// Treat settings and collection edits as one outstanding persistence batch.
settings_save_has_pending :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime) -> bool {
    return runtime^.settings_pending.count > 0 ||
        runtime^.collection_mutation_count > 0 ||
        runtime^.recording_save_count > 0 ||
        runtime^.combined_save_pending ||
        runtime^.note_request_kind != .None ||
        runtime^.user_exercise_request_state == .Pending
}

// Admit one bounded exercise operation into the existing user-data save lane.
settings_save_user_exercise_request :: proc(
    state: ^core.Euclid_General_State,
    request: user_data.User_Exercise_Task) ->
        preferencesmodel.User_Exercise_Request_Outcome {
    if state == nil || !user_data.store_user_exercise_task_is_valid(request) {
        return .Invalid_Request
    }
    runtime := &state^.preferences_runtime
    if runtime^.settings_store == nil ||
       (!user_data.store_user_exercise_task_is_read_only(request) &&
        (state^.ui_runtime.preferences.save_status == .Unavailable ||
         state^.ui_runtime.preferences.save_status == .Failed)) {
        return .Unavailable
    }
    if runtime^.user_exercise_request_state != .None {
        return .Busy
    }
    sharing := &state^.ui_runtime.sharing
    if sharing.edit_admission_blocked || sharing.collection_edit_locked {
        return .Busy
    }
    runtime^.user_exercise_request = request
    runtime^.user_exercise_request_state = .Pending
    return .Accepted
}

// Consume one completed exercise operation only after its worker has joined.
settings_save_user_exercise_take_result :: proc(
    state: ^core.Euclid_General_State) -> (user_data.User_Exercise_Task, bool) {
    if state == nil {
        return {}, false
    }
    runtime := &state^.preferences_runtime
    if runtime^.user_exercise_request_state != .Complete {
        return {}, false
    }
    result := runtime^.user_exercise_request
    runtime^.user_exercise_request = {}
    runtime^.user_exercise_request_state = .None
    return result, true
}

// Report whether a save can currently compete for the shared connection.
settings_save_ready :: proc(state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return false
    }
    runtime := &state^.preferences_runtime
    status := state^.ui_runtime.preferences.save_status
    sharing := &state^.ui_runtime.sharing
    exercise_read_pending :=
        runtime^.user_exercise_request_state == .Pending &&
        user_data.store_user_exercise_task_is_read_only(
            runtime^.user_exercise_request)
    if recording.journal_has_pending(&state^.animation_recording_journal) {
        return runtime^.settings_store != nil && !runtime^.settings_save_active &&
            !sharing.exchange_task_active && !sharing.collection_edit_locked &&
            runtime^.collection_mutation_count == 0 &&
            runtime^.settings_pending.count == 0
    }
    return runtime^.settings_store != nil && !runtime^.settings_save_active &&
        !sharing.exchange_task_active && !sharing.collection_edit_locked &&
        settings_save_has_pending(runtime) && runtime^.settings_retry_frames == 0 &&
        (status != .Unavailable && status != .Failed || exercise_read_pending ||
            runtime^.note_request_kind == .Read)
}

// Record an accepted user-data edit and preserve unresolved failure context.
settings_save_note_edit :: proc(state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    runtime := &state^.preferences_runtime
    runtime^.user_data_revision += 1
    if runtime^.settings_store == nil {
        state^.ui_runtime.preferences.save_status = .Unavailable
        return
    }
    if runtime^.settings_save_active {
        state^.ui_runtime.preferences.save_status = .Saving
        return
    }
    if runtime^.user_data_failure_unresolved {
        state^.ui_runtime.preferences.save_status = .Pending
        return
    }
    if (state^.ui_runtime.preferences.save_status == .Unavailable ||
        state^.ui_runtime.preferences.save_status == .Failed) &&
        runtime^.note_request_kind != .Read {
        runtime^.settings_failure_count = 0
        runtime^.settings_retry_frames = 0
    }
    state^.ui_runtime.preferences.save_status = .Pending
}

// Request an identity-qualified note read for the selected collection placement.
settings_save_collection_note_load :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity,
    request_edit := false) -> bool {
    if state == nil || state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked {
        return false
    }
    note := &state^.ui_runtime.library.collection_note
    generation := state^.animation_memory.generation
    if state^.preferences_runtime.settings_store == nil || generation == 0 {
        settings_save_collection_note_mark_load_failed(state, identity, generation)
        log.error("collection_note_load_unavailable")
        return false
    }
    placement, eligible := settings_save_collection_note_placement(
        &state^.preferences_runtime.collections_state, identity)
    if !eligible {
        settings_save_collection_note_mark_load_failed(state, identity, generation)
        log.error("collection_note_load_rejected_ineligible_placement")
        return false
    }
    if settings_save_collection_note_owner_matches(note, identity, generation) {
        return settings_save_collection_note_load_current(
            state, identity, request_edit)
    }
    if note^.dirty {
        _ = settings_save_collection_note_queue_write(state)
        log.warn("collection_note_selection_waiting_for_save")
        return false
    }
    settings_save_collection_note_start_read(
        state, placement, generation, request_edit)
    return true
}

// Resolve an installed animation or recording placement owned by a user collection.
settings_save_collection_note_placement :: proc(
    snapshot: ^collections.Set,
    identity: collections.Placement_Identity) -> (collections.Placement_View, bool) {
    placement, policy := collections.placement_resolve(snapshot, identity)
    collection_index := collections.find_collection(snapshot, identity.collection_id)
    eligible := policy == .None &&
        ((placement.kind == .Animation && placement.animation_id != {}) ||
         (placement.kind == .Recording && placement.recording_id != {})) &&
        collection_index >= 0
    return placement, eligible
}

// Match every placement and generation component before accepting a cached note.
settings_save_collection_note_owner_matches :: proc(
    note: ^viewmodel.Ui_Library_Collection_Note,
    identity: collections.Placement_Identity, generation: u64) -> bool {
    return note^.generation == generation &&
        note^.identity.collection_id == identity.collection_id &&
        note^.identity.entry_id == identity.entry_id &&
        note^.identity.parent_entry_id == identity.parent_entry_id
}

// Reuse a current owner or restart only its failed, clean read.
settings_save_collection_note_load_current :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity, request_edit: bool) -> bool {
    note := &state^.ui_runtime.library.collection_note
    note^.edit_requested = note^.edit_requested || request_edit
    if note^.status == .Ready {
        note^.editing = note^.editing || request_edit
        return true
    }
    if note^.status == .Loading {
        return true
    }
    if note^.status == .Failed && !note^.dirty {
        note^.request_id += 1
        note^.status = .Loading
        settings_save_collection_note_schedule_read(
            state, identity, note^.generation, note^.request_id)
        return true
    }
    return false
}

// Initialize one new placement owner and schedule its bounded read.
settings_save_collection_note_start_read :: proc(
    state: ^core.Euclid_General_State,
    placement: collections.Placement_View,
    generation: u64,
    request_edit: bool) {
    note := &state^.ui_runtime.library.collection_note
    request_id := note^.request_id + 1
    split_ratio := note^.split_ratio
    if split_ratio <= 0 || split_ratio >= 1 {
        split_ratio = 0.5
    }
    note^ = {
        identity = placement.identity,
        animation_id = placement.animation_id,
        recording_id = placement.recording_id,
        generation = generation,
        request_id = request_id,
        split_ratio = split_ratio,
        status = .Loading,
        edit_requested = request_edit,
    }
    settings_save_collection_note_schedule_read(
        state, placement.identity, generation, request_id)
}

// Publish one identity-qualified read request to the shared save owner.
settings_save_collection_note_schedule_read :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity,
    generation: u64,
    request_id: u64) {
    runtime := &state^.preferences_runtime
    runtime^.note_request_kind = .Read
    runtime^.note_identity = identity
    runtime^.note_generation = generation
    runtime^.note_request_id = request_id
    runtime^.note_revision = 0
    runtime^.note_text_length = 0
    runtime^.note_notes_on_top = false
}

// Publish an explicit failed load owner without retiring an unsaved draft.
settings_save_collection_note_mark_load_failed :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity, generation: u64) {
    note := &state^.ui_runtime.library.collection_note
    if note^.dirty {
        return
    }
    request_id := note^.request_id + 1
    split_ratio := note^.split_ratio
    note^ = {
        identity = identity,
        generation = generation,
        request_id = request_id,
        split_ratio = split_ratio,
        status = .Failed,
    }
}

// Coalesce a dirty note revision into the shared bounded user-data worker.
settings_save_collection_note_queue_write :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil ||
        state^.ui_runtime.sharing.collection_edit_locked {
        return false
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.status != .Ready || !note^.dirty ||
        !note^.editing || note^.generation != state^.animation_memory.generation {
        return false
    }
    if note^.save_failed {
        return false
    }
    runtime := &state^.preferences_runtime
    runtime^.note_request_kind = .Write
    runtime^.note_identity = note^.identity
    runtime^.note_generation = note^.generation
    runtime^.note_request_id = note^.request_id
    runtime^.note_revision = note^.revision
    runtime^.note_text_length = note^.text_length
    runtime^.note_notes_on_top = note^.notes_on_top
    return true
}

// Admit one exact placement name-and-note transaction independent of live editor retirement.
settings_save_admit_combined_placement_save :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity,
    name: string,
    note: string,
    notes_on_top: bool) -> bool {
    if state == nil ||
        !settings_save_combined_admission_ready(state) {
        return false
    }
    live_note := &state^.ui_runtime.library.collection_note
    if !settings_save_combined_owner_ready(state, identity) {
        return false
    }
    inputs := settings_save_combined_inputs(state, identity, name, note)
    if !inputs.valid {
        return false
    }
    name_changed := settings_save_combined_name_changed(inputs.placement, name)
    note_changed, note_valid :=
        settings_save_combined_note_changed(state, note, notes_on_top)
    if !note_valid {
        return false
    }
    if !name_changed && !note_changed {
        return true
    }
    save: preferencesmodel.Combined_Placement_Save_Payload = {
        identity = identity,
        revision = live_note^.revision,
        request_id = live_note^.request_id,
        generation = live_note^.generation,
        name_mutation = inputs.mutation,
        name_changed = name_changed,
        note_changed = note_changed,
        note_text_length = len(note),
        notes_on_top = notes_on_top,
    }
    copy(save.note_text[:save.note_text_length], transmute([]u8)note)
    return settings_save_stage_combined_payload(state, save)
}

// Resolve and validate one combined name mutation before change comparison.
settings_save_combined_inputs :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity,
    name, note: string) -> Combined_Admission_Inputs {
    runtime := &state^.preferences_runtime
    placement, eligible := settings_save_collection_note_placement(
        &runtime^.collections_state, identity)
    index := collections.find_collection(
        &runtime^.collections_state, identity.collection_id)
    if !eligible || index < 0 ||
       runtime^.collections_state.collections[index].is_read_only {
        return {}
    }
    mutation, mutation_error :=
        collections.make_placement_name_mutation(identity, name)
    if mutation_error != .None ||
        !user_data.store_note_text_is_valid(note) {
        return {}
    }
    return {
        placement = placement,
        mutation = mutation,
        valid = true,
    }
}

// Stage one fully copied combined payload in preferences-owned state.
settings_save_stage_combined_payload :: proc(
    state: ^core.Euclid_General_State,
    save: preferencesmodel.Combined_Placement_Save_Payload) -> bool {
    runtime := &state^.preferences_runtime
    runtime^.combined_save = save
    runtime^.combined_save_pending = true
    runtime^.combined_save_attempts = 0
    settings_save_note_edit(state)
    return true
}

// Check shared save lane and Sharing locks before combined admission.
settings_save_combined_admission_ready :: proc(
    state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.preferences_runtime
    return runtime^.settings_store != nil &&
        !runtime^.combined_save_pending &&
        !runtime^.settings_save_active &&
        !state^.ui_runtime.sharing.edit_admission_blocked &&
        !state^.ui_runtime.sharing.collection_edit_locked
}

// Verify the live note owner, placement generation, and revision for admission.
settings_save_combined_owner_ready :: proc(
    state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity) -> bool {
    note := &state^.ui_runtime.library.collection_note
    return note^.status == .Ready &&
        note^.identity.collection_id == identity.collection_id &&
        note^.identity.entry_id == identity.entry_id &&
        note^.identity.parent_entry_id == identity.parent_entry_id &&
        note^.generation == state^.animation_memory.generation
}

// Compare one resolved placement name with the submitted display name.
settings_save_combined_name_changed :: proc(
    placement: collections.Placement_View, name: string) -> bool {
    original_name := placement.custom_name
    original_length := placement.custom_name_length
    if original_length == 0 {
        original_name = placement.canonical_name
        original_length = placement.canonical_name_length
    }
    return string(original_name[:original_length]) != name
}

// Compare bounded live note bytes and reading order with the submitted draft.
settings_save_combined_note_changed :: proc(
    state: ^core.Euclid_General_State, note: string,
    notes_on_top: bool) -> (bool, bool) {
    live := &state^.ui_runtime.library.collection_note
    buffer := state^.animation_memory.note_buffer
    if len(buffer) != animation_model.ANIMATION_NOTE_BUFFER_CAPACITY ||
        live^.text_length < 0 ||
        live^.text_length > len(buffer) {
        return false, false
    }
    changed := live^.notes_on_top != notes_on_top ||
        string(buffer[:live^.text_length]) != note
    return changed, true
}

// Mark one accepted editor or reading-order change for debounced persistence.
settings_save_collection_note_edit :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked {
        return false
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.status != .Ready || !note^.editing ||
        note^.generation != state^.animation_memory.generation {
        return false
    }
    note^.revision += 1
    note^.dirty = true
    note^.save_failed = false
    settings_save_note_edit(state)
    return true
}

// Flush the current note revision before the editor can be retired.
settings_save_collection_note_flush :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return true
    }
    note := &state^.ui_runtime.library.collection_note
    if !note^.dirty {
        note^.editing = false
        note^.edit_requested = false
        return true
    }
    if note^.save_failed {
        return false
    }
    note^.leave_editing_after_save = true
    active := &state^.preferences_runtime.settings_save_payload
    if state^.preferences_runtime.settings_save_active &&
        active^.kind == .Collection_Note_Write &&
        active^.note_revision == note^.revision &&
        active^.note_request_id == note^.request_id &&
        active^.note_generation == note^.generation &&
        active^.note_identity.collection_id == note^.identity.collection_id &&
        active^.note_identity.entry_id == note^.identity.entry_id {
        return false
    }
    return settings_save_collection_note_queue_write(state)
}

// Retire an unedited note owner while invalidating any pending stale read.
settings_save_collection_note_clear :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil {
        return true
    }
    note := &state^.ui_runtime.library.collection_note
    if note^.dirty {
        _ = settings_save_collection_note_queue_write(state)
        return false
    }
    request_id := note^.request_id + 1
    if state^.preferences_runtime.note_request_kind == .Read {
        state^.preferences_runtime.note_request_kind = .None
    }
    note^ = {
        request_id = request_id,
    }
    return true
}

// Accept one locally prepared collection edit and retain its immutable durable replay.
settings_save_collection_mutation :: proc(
    state: ^core.Euclid_General_State,
    mutation: collections.Mutation,
    canonical_name: string = "") -> collections.Mutation_Error {
    if mutation.recording_id != {} &&
        (mutation.kind == .Add_Collection_Recording || mutation.kind == .Add_Favorite) &&
        (state == nil || collections.recording_placement_count(
            &state^.preferences_runtime.collections_state, mutation.recording_id) == 0) {
        return .Invalid_Entry
    }
    return settings_save_collection_mutation_impl(state, mutation, canonical_name)
}

// Admit and publish one ordinary collection mutation through the existing owner.
settings_save_collection_mutation_impl :: proc(
    state: ^core.Euclid_General_State,
    mutation: collections.Mutation,
    canonical_name: string) -> collections.Mutation_Error {
    if state == nil {
        return .Invalid_Entry
    }
    if state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked {
        return .Policy
    }
    if settings_save_note_mutation_retires_owner(state, mutation) &&
       state^.ui_runtime.library.collection_note.dirty {
        log.warn("collection_note_mutation_blocked_by_dirty_revision")
        return .Policy
    }
    runtime := &state^.preferences_runtime
    if !settings_save_collection_mutation_has_capacity(runtime) {
        return .Capacity
    }
    projection := &state^.ui_runtime.library.tree.projection
    prepare_error := viewmodel.ui_tree_projection_prepare_mutation(
        projection, mutation, canonical_name)
    if prepare_error != .None {
        return prepare_error
    }
    mutation_error := collections.apply_mutation(
        &runtime^.collections_state, mutation)
    if mutation_error != .None {
        viewmodel.ui_tree_projection_abort_mutation(projection)
        return mutation_error
    }
    settings_save_publish_collection_mutation(state, mutation)
    return .None
}

// Stage a stopped Builder take as a read-only animation-memory borrow and replay mutation.
settings_save_recording_save_inputs_valid :: proc(
    state: ^core.Euclid_General_State,
    stopped_take: buildermodel.Finalized_Take,
    title: string) -> bool {
    return state != nil &&
        stopped_take.memory_generation == state^.animation_memory.generation &&
        len(stopped_take.actions) > 0 &&
        stopped_take.recording_id != {} &&
        len(title) > 0 &&
        len(title) <= recording.RECORDING_NAME_MAX_BYTES &&
        recording.recording_name_is_valid(title)
}

// Stage a stopped Builder take as a read-only animation-memory borrow and replay mutation.
settings_save_collection_recording_add :: proc(
    state: ^core.Euclid_General_State,
    mutation: collections.Mutation,
    stopped_take: buildermodel.Finalized_Take,
    title: string) -> collections.Mutation_Error {
    if !settings_save_recording_save_inputs_valid(state, stopped_take, title) {
        return .Invalid_Entry
    }
    runtime := &state^.preferences_runtime
    if runtime^.settings_store == nil {
        return settings_save_collection_mutation_impl(state, mutation, title)
    }
    slot, available := settings_save_recording_save_slot(
        runtime, stopped_take.recording_id)
    if !available {
        return .Capacity
    }
    mutation_error := settings_save_collection_mutation_impl(state, mutation, title)
    if mutation_error != .None {
        return mutation_error
    }
    if slot == runtime^.recording_save_count {
        runtime^.recording_save_count += 1
    }
    settings_save_recording_save_stage(runtime, slot, stopped_take, title)
    return .None
}

// Find an existing ref or admit the first free save slot.
settings_save_recording_save_slot :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime,
    recording_id: uuid.Identifier) -> (int, bool) {
    for index in 0..<runtime^.recording_save_count {
        if runtime^.recording_save_refs[index].recording_id == recording_id {
            return index, true
        }
    }
    if runtime^.recording_save_count >= preferencesmodel.BUILDER_RECORDING_SAVE_CAPACITY {
        return 0, false
    }
    return runtime^.recording_save_count, true
}

// Copy one stopped take into a bounded save-ref slot.
settings_save_recording_save_stage :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime,
    slot: int,
    stopped_take: buildermodel.Finalized_Take,
    title: string) {
    ref := &runtime^.recording_save_refs[slot]
    ref^ = {}
    ref^.recording_id = stopped_take.recording_id
    ref^.memory_generation = stopped_take.memory_generation
    ref^.required_through_revision = runtime^.user_data_revision
    ref^.title_length = u16(len(title))
    copy(ref^.title[:len(title)], transmute([]u8)title)
    ref^.actions = stopped_take.actions
}

// Identify collection operations that remove the currently borrowed note placement.
settings_save_note_mutation_retires_owner :: proc(
    state: ^core.Euclid_General_State, mutation: collections.Mutation) -> bool {
    note := &state^.ui_runtime.library.collection_note
    if note^.status == .Idle {
        return false
    }
    #partial switch mutation.kind {
    case .Delete_Collection:
        return mutation.collection_id == note^.identity.collection_id
    case .Remove_Collection_Animation, .Remove_Collection_Recording:
        return mutation.entry_id == note^.identity.entry_id
    case .Remove_Favorite:
        return mutation.recording_id != {} && mutation.entry_id == note^.identity.entry_id
    }
    return false
}

// Publish an accepted mutation to the display projection and ordered save queue.
settings_save_publish_collection_mutation :: proc(
    state: ^core.Euclid_General_State,
    mutation: collections.Mutation) {
    runtime := &state^.preferences_runtime
    projection := &state^.ui_runtime.library.tree.projection
    if mutation.kind == .Remove_Favorite &&
        state^.ui_runtime.library.entry_name.active &&
        state^.ui_runtime.library.entry_name.entry_id == mutation.entry_id {
        state^.ui_runtime.library.entry_name = {}
    }
    runtime^.collection_revision += 1
    if !viewmodel.ui_tree_projection_commit_mutation(
        &state^.ui_runtime, &runtime^.collections_state, mutation,
        runtime^.collection_revision) {
        log.error("library_projection_mutation_commit_failed")
        projection.valid = false
    }
    if runtime^.settings_store != nil {
        runtime^.collection_mutations[runtime^.collection_mutation_count] = mutation
        runtime^.collection_mutation_count += 1
    }
    if settings_save_note_mutation_retires_owner(state, mutation) {
        _ = settings_save_collection_note_clear(state)
    }
    settings_save_note_edit(state)
}

// Check pending and active batches against the bounded replay capacity.
settings_save_collection_mutation_has_capacity :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime) -> bool {
    if runtime == nil || runtime^.settings_store == nil {
        return runtime != nil
    }
    in_flight_mutation_count := 0
    if runtime^.settings_save_active {
        in_flight_mutation_count = runtime^.settings_save_payload.mutation_count
    }
    return runtime^.collection_mutation_count + in_flight_mutation_count <
        collections.MUTATION_CAPACITY
}

// Restore failed operations ahead of edits accepted during the worker transaction.
settings_save_requeue_mutations :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.preferences_runtime
    failed := &runtime^.settings_save_payload
    pending_count := runtime^.collection_mutation_count
    for index := pending_count; index > 0; index -= 1 {
        runtime^.collection_mutations[index + failed.mutation_count - 1] =
            runtime^.collection_mutations[index - 1]
    }
    for index in 0..<failed.mutation_count {
        runtime^.collection_mutations[index] = failed.mutations[index]
    }
    runtime^.collection_mutation_count += failed.mutation_count
}

// Retire save refs covered by the immutable committed user-data revision.
settings_save_retire_recording_save_refs :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime) {
    committed_revision := runtime^.settings_save_payload.user_data_revision
    write_index := 0
    for index in 0..<runtime^.recording_save_count {
        ref := runtime^.recording_save_refs[index]
        if ref.required_through_revision > committed_revision {
            if write_index != index {
                runtime^.recording_save_refs[write_index] = ref
            }
            write_index += 1
        }
    }
    for index in write_index..<runtime^.recording_save_count {
        runtime^.recording_save_refs[index] = {}
    }
    runtime^.recording_save_count = write_index
}

// Requeue failed save refs ahead of refs staged during the worker transaction.
settings_save_requeue_recording_save_refs :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime) {
    failed := &runtime^.settings_save_payload
    pending_count := runtime^.recording_save_count
    for index := pending_count; index > 0; index -= 1 {
        offset := index + failed.recording_save_count - 1
        if offset < preferencesmodel.BUILDER_RECORDING_SAVE_CAPACITY {
            runtime^.recording_save_refs[offset] = runtime^.recording_save_refs[index - 1]
        }
    }
    for index in 0..<failed.recording_save_count {
        if index < preferencesmodel.BUILDER_RECORDING_SAVE_CAPACITY {
            runtime^.recording_save_refs[index] = failed.recording_save_refs[index]
        }
    }
    runtime^.recording_save_count += failed.recording_save_count
    if runtime^.recording_save_count > preferencesmodel.BUILDER_RECORDING_SAVE_CAPACITY {
        runtime^.recording_save_count = preferencesmodel.BUILDER_RECORDING_SAVE_CAPACITY
    }
}

// Poll and join a completed save before its fixed payload can be reused.
settings_save_poll :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool) {
    runtime := &state^.preferences_runtime
    if !runtime^.settings_save_active {
        return
    }
    poll := taskpool.task_pool_poll(pool, runtime^.settings_save_handle)
    if poll == .Pending {
        return
    }
    if poll == .Stale_Handle {
        log.error("settings_save_handle_stale")
        state^.ui_runtime.preferences.save_status = .Failed
        return
    }
    result, joined := taskpool.task_pool_wait(pool, runtime^.settings_save_handle)
    if joined != .Joined {
        log.error("settings_save_join_failed")
        state^.ui_runtime.preferences.save_status = .Failed
        return
    }
    runtime^.settings_save_active = false
    settings_save_apply_result(state, result)
    if !viewuserdata.connection_admission_release_joined(
        &state^.user_data_admission, .Settings_Save) {
        log.error("settings_save_admission_release_failed")
        state^.ui_runtime.preferences.save_status = .Failed
    }
}

// Publish only a fully joined and validated saved-action snapshot.
settings_save_apply_recording_load_result :: proc(
    state: ^core.Euclid_General_State,
    task_result: taskpool.Task_Result) {
    task := &state^.preferences_runtime.settings_save_payload.recording_load_task
    if task^.recording_selection_id != {} &&
        !settings_save_recording_load_selection_current(state, task^.recording_id) {
        succeeded := false
        actions := task^.actions[:0]
        recording.playback_complete_load(&state^.animation_recording_playback,
            task^.request_id, actions, succeeded)
        log.warn("recording_library_load_superseded")
        return
    }
    succeeded := task_result == .Succeeded &&
        task^.found && user_data.store_error_is_clear(task^.failure)
    if task^.action_count < 0 ||
       task^.action_count > recording.RECORDING_MAX_ACTIONS {
        succeeded = false
    }
    actions := task^.actions[:0]
    if task^.action_count >= 0 &&
       task^.action_count <= recording.RECORDING_MAX_ACTIONS {
        actions = task^.actions[:task^.action_count]
    }
    if !recording.playback_complete_load(&state^.animation_recording_playback,
        task^.request_id, actions, succeeded) {
        log.error("recording_playback_load_completion_identity_mismatch")
        return
    }
    if !succeeded {
        log.errorf(
            "recording_playback_load_failed request_id=%d generation=%d error=%d",
            task^.request_id, task^.session_generation, int(task^.failure.kind))
    }
}

// A joined load can outlive its original occurrence, but not its selected definition.
settings_save_recording_load_selection_current :: proc(
    state: ^core.Euclid_General_State, id: uuid.Identifier) -> bool {
    set := &state^.preferences_runtime.collections_state
    index := collections.find_entry(
        set, state^.ui_runtime.playback.recording_placement_id)
    return index >= 0 && set^.entries[index].kind == .Recording &&
        set^.entries[index].recording_id == id
}

// Update visible status and bounded retry state for one joined result.
settings_save_apply_result :: proc(
    state: ^core.Euclid_General_State,
    task_result: taskpool.Task_Result) {
    runtime := &state^.preferences_runtime
    if runtime^.settings_save_payload.kind == .Combined_Placement_Save {
        settings_save_apply_combined_result(state, task_result)
        return
    }
    if runtime^.settings_save_payload.kind == .Animation_Recording {
        settings_save_apply_recording_result(state, task_result)
        return
    }
    if runtime^.settings_save_payload.kind == .Animation_Recording_Load {
        settings_save_apply_recording_load_result(state, task_result)
        return
    }
    if runtime^.settings_save_payload.kind == .User_Exercise {
        settings_save_apply_user_exercise_result(state, task_result)
        return
    }
    if runtime^.settings_save_payload.kind != .User_Data_Batch {
        settings_save_apply_note_result(state, task_result)
        return
    }
    committed := task_result == .Succeeded &&
        runtime^.settings_save_payload.result.outcome == .Committed
    settings_save_record_result(state, committed)
    if committed {
        settings_save_apply_committed_result(state, runtime)
        return
    }
    settings_save_apply_failed_result(state, runtime)
}

// Publish an exercise result only after the stable worker payload is joined.
settings_save_apply_user_exercise_result :: proc(
    state: ^core.Euclid_General_State, task_result: taskpool.Task_Result) {
    runtime := &state^.preferences_runtime
    if runtime^.user_exercise_request_state != .In_Flight {
        log.error("user_exercise_request_join_transition_failed")
        runtime^.user_exercise_request = {
            failure = {
                kind = .Invalid_State,
            },
        }
    } else {
        runtime^.user_exercise_request = runtime^.settings_save_payload.user_exercise
    }
    if task_result != .Succeeded &&
       user_data.store_error_is_clear(runtime^.user_exercise_request.failure) {
        log.error("user_exercise_worker_failed_without_store_error")
        runtime^.user_exercise_request.failure.kind = .Write
    }
    runtime^.user_exercise_request_state = .Complete
}

// Publish or retry one joined combined placement transaction without live retirement.
settings_save_apply_combined_result :: proc(
    state: ^core.Euclid_General_State,
    task_result: taskpool.Task_Result) {
    runtime := &state^.preferences_runtime
    task := &runtime^.settings_save_payload
    committed := task_result == .Succeeded &&
        task^.result.outcome == .Committed
    if !committed {
        settings_save_apply_combined_failure(state, task)
        return
    }
    settings_save_apply_combined_name(state, task^.combined_save)
    settings_save_apply_combined_note(state, task^.combined_save)
    runtime^.combined_save_pending = false
    runtime^.combined_save = {}
    runtime^.combined_save_attempts = 0
    state^.ui_runtime.preferences.save_status =
        .Saved if !settings_save_has_pending(runtime) else .Pending
    settings_save_record_result(state, true)
}

// Retain one combined failure in the shared bounded retry lane.
settings_save_apply_combined_failure :: proc(
    state: ^core.Euclid_General_State,
    task: ^preferencesmodel.Settings_Save_Task_Payload) {
    runtime := &state^.preferences_runtime
    status := settings_save_failure_status(
        task^.result.failure.kind, runtime^.combined_save_attempts)
    runtime^.combined_save_pending = status == .Pending
    if runtime^.combined_save_pending {
        runtime^.settings_retry_frames = SETTINGS_SAVE_RETRY_DELAY_FRAMES
    }
    state^.ui_runtime.preferences.save_status = status
    settings_save_record_result(state, false)
    log.errorf("combined_placement_save_failed revision=%d error=%d",
        task^.combined_save.revision,
        int(task^.result.failure.kind))
}

// Apply one committed combined name mutation to display-owned collection state.
settings_save_apply_combined_name :: proc(
    state: ^core.Euclid_General_State,
    save: preferencesmodel.Combined_Placement_Save_Payload) {
    if !save.name_changed {
        return
    }
    runtime := &state^.preferences_runtime
    mutation_error := collections.apply_mutation(
        &runtime^.collections_state, save.name_mutation)
    if mutation_error != .None {
        log.errorf("combined_placement_name_publication_failed error=%v", mutation_error)
        return
    }
    runtime^.collection_revision += 1
    if !viewmodel.ui_tree_projection_commit_mutation(
        &state^.ui_runtime, &runtime^.collections_state,
        save.name_mutation, runtime^.collection_revision) {
        state^.ui_runtime.library.tree.projection.valid = false
    }
}

// Acknowledge the exact combined note revision in the live owner.
settings_save_apply_combined_note :: proc(
    state: ^core.Euclid_General_State,
    save: preferencesmodel.Combined_Placement_Save_Payload) {
    note := &state^.ui_runtime.library.collection_note
    if !save.note_changed || note^.identity != save.identity ||
        note^.request_id != save.request_id || note^.generation != save.generation ||
        state^.animation_memory.generation != save.generation ||
        note^.revision != save.revision {
        return
    }
    buffer := state^.animation_memory.note_buffer
    if save.note_text_length > len(buffer) {
        log.error("combined_placement_note_publication_buffer_unavailable")
        return
    }
    bytes := save.note_text
    note^.text_length = copy(buffer, bytes[:save.note_text_length])
    note^.notes_on_top = save.notes_on_top
    note^.revision += 1
    note^.saved_revision = note^.revision
    note^.dirty = false
    note^.save_failed = false
}

// Publish a joined placement-note read or save only to its matching owner.
settings_save_apply_note_result :: proc(
    state: ^core.Euclid_General_State,
    task_result: taskpool.Task_Result) {
    runtime := &state^.preferences_runtime
    task := &runtime^.settings_save_payload
    note := &state^.ui_runtime.library.collection_note
    current := settings_save_note_owner_matches(state, task, note)
    if task^.kind == .Collection_Note_Read {
        settings_save_apply_note_read(state, task, note, current, task_result)
        return
    }
    committed := task_result == .Succeeded &&
        task^.result.outcome == .Committed
    if !committed {
        settings_save_note_record_failure(state, task, note, current)
        return
    }
    if current {
        settings_save_note_acknowledge_revision(note, task^.note_revision)
    }
    if runtime^.note_failure_unresolved &&
        task^.note_revision >= runtime^.note_failure_revision {
        runtime^.note_failure_unresolved = false
        runtime^.note_failure_revision = 0
    }
    if !runtime^.note_failure_unresolved &&
        state^.ui_runtime.preferences.save_status == .Saving {
        state^.ui_runtime.preferences.save_status =
            .Saved if !settings_save_has_pending(runtime) else .Pending
    }
}

// Retire editing only when the committed snapshot covers the live note revision.
settings_save_note_acknowledge_revision :: proc(
    note: ^viewmodel.Ui_Library_Collection_Note, revision: u64) {
    note^.saved_revision = max(note^.saved_revision, revision)
    if note^.revision > revision {
        return
    }
    note^.dirty = false
    note^.save_failed = false
    if note^.leave_editing_after_save {
        note^.editing = false
        note^.edit_requested = false
        note^.leave_editing_after_save = false
    }
}

// Reject stale worker output before allocating or publishing active note bytes.
settings_save_apply_note_read :: proc(
    state: ^core.Euclid_General_State,
    task: ^preferencesmodel.Settings_Save_Task_Payload,
    note: ^viewmodel.Ui_Library_Collection_Note,
    current: bool,
    task_result: taskpool.Task_Result) {
    if !current {
        return
    }
    if task_result != .Succeeded ||
        !user_data.store_error_is_clear(task^.note_failure) {
        note^.status = .Failed
        log.errorf("collection_note_load_failed error=%d sqlite_result=%d",
            int(task^.note_failure.kind), int(task^.note_failure.sqlite_error.result))
        return
    }
    buffer, available := animation_model.animation_memory_note_buffer(
        &state^.animation_memory)
    if !available {
        note^.status = .Failed
        log.error("collection_note_buffer_allocation_failed")
        return
    }
    text_length := task^.note_read_result.text_length if
        task^.note_read_result.found else 0
    copy(buffer[:text_length], task^.note_text[:text_length])
    note^.text_length = text_length
    note^.notes_on_top = task^.note_read_result.notes_on_top
    note^.status = .Ready
    if note^.edit_requested {
        note^.editing = true
        note^.edit_requested = false
    }
}

// Retain failure feedback while blocking only a failure that covers the live revision.
settings_save_note_record_failure :: proc(
    state: ^core.Euclid_General_State,
    task: ^preferencesmodel.Settings_Save_Task_Payload,
    note: ^viewmodel.Ui_Library_Collection_Note,
    current: bool) {
    runtime := &state^.preferences_runtime
    runtime^.note_failure_unresolved = true
    runtime^.note_failure_revision = max(
        runtime^.note_failure_revision, task^.note_revision)
    if current {
        note^.dirty = true
        if settings_save_note_failure_covers_current_revision(
            note^.revision, task^.note_revision) {
            note^.save_failed = true
        }
    }
    state^.ui_runtime.preferences.save_status = .Failed
    log.errorf("collection_note_save_failed revision=%d error=%d sqlite_result=%d",
        task^.note_revision, int(task^.note_failure.kind),
        int(task^.note_failure.sqlite_error.result))
}

// Only a failure at or beyond the live revision can block its retry.
settings_save_note_failure_covers_current_revision :: proc(
    current_revision, failed_revision: u64) -> bool {
    return current_revision <= failed_revision
}

// Match placement, request, and animation generation before consuming note results.
settings_save_note_owner_matches :: proc(
    state: ^core.Euclid_General_State,
    task: ^preferencesmodel.Settings_Save_Task_Payload,
    note: ^viewmodel.Ui_Library_Collection_Note) -> bool {
    return state^.animation_memory.generation == task^.note_generation &&
        note^.generation == task^.note_generation &&
        note^.request_id == task^.note_request_id &&
        note^.identity.collection_id == task^.note_identity.collection_id &&
        note^.identity.entry_id == task^.note_identity.entry_id &&
        note^.identity.parent_entry_id == task^.note_identity.parent_entry_id
}

// Publish aggregate status after a committed batch resolves covered errors.
settings_save_apply_committed_result :: proc(
    state: ^core.Euclid_General_State,
    runtime: ^preferencesmodel.Settings_Save_Runtime) {
    settings_save_retire_recording_save_refs(runtime)
    settings_save_resolve_failure(runtime)
    if runtime^.user_data_failure_unresolved || runtime^.note_failure_unresolved {
        state^.ui_runtime.preferences.save_status = .Failed
        return
    }
    state^.ui_runtime.preferences.save_status =
        .Saved if !settings_save_has_pending(runtime) else .Pending
}

// Retain and report a failed transaction before its bounded retry policy.
settings_save_apply_failed_result :: proc(
    state: ^core.Euclid_General_State,
    runtime: ^preferencesmodel.Settings_Save_Runtime) {
    settings_save_requeue(state, runtime^.settings_save_payload.changes)
    settings_save_requeue_mutations(state)
    settings_save_requeue_recording_save_refs(runtime)
    failure := runtime^.settings_save_payload.result.failure
    settings_save_remember_failure(
        runtime, runtime^.settings_save_payload.user_data_revision, failure)
    status := settings_save_failure_status(
        failure.kind, runtime^.settings_failure_count)
    state^.ui_runtime.preferences.save_status = status
    if status == .Unavailable {
        settings_save_log_failure(
            "user_data_save_unavailable", runtime^.settings_failure_count, failure)
        return
    }
    if status == .Failed {
        settings_save_log_failure(
            "user_data_save_retry_exhausted", runtime^.settings_failure_count, failure)
        return
    }
    runtime^.settings_retry_frames = SETTINGS_SAVE_RETRY_DELAY_FRAMES
    settings_save_log_failure(
        "user_data_save_retry_scheduled", runtime^.settings_failure_count, failure)
}

// Retain only the newest unresolved transaction failure.
settings_save_remember_failure :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime,
    revision: u64,
    failure: user_data.Store_Error) {
    if !runtime^.user_data_failure_unresolved ||
        revision >= runtime^.user_data_failure_revision {
        runtime^.user_data_failure = failure
        runtime^.user_data_failure_revision = revision
        runtime^.user_data_failure_unresolved = true
    }
}

// Resolve an error only when a committed batch covers its failed revision.
settings_save_resolve_failure :: proc(
    runtime: ^preferencesmodel.Settings_Save_Runtime) {
    if runtime^.user_data_failure_unresolved &&
        runtime^.settings_save_payload.user_data_revision <
            runtime^.user_data_failure_revision {
        return
    }
    runtime^.user_data_failure = {}
    runtime^.user_data_failure_revision = 0
    runtime^.user_data_failure_unresolved = false
    runtime^.settings_failure_count = 0
    runtime^.settings_retry_frames = 0
}

// Log structured SQLite and store error details without discarding them from state.
settings_save_log_failure :: proc(
    event: string, attempt: int, failure: user_data.Store_Error) {
    if event == "user_data_save_retry_scheduled" {
        log.warnf(
            "%s attempt=%d error=%d sqlite_operation=%d sqlite_result=%d sqlite_extended=%d sqlite_validation=%d cleanup_result=%d",
            event, attempt, int(failure.kind),
            int(failure.sqlite_error.operation), int(failure.sqlite_error.result),
            int(failure.sqlite_error.extended_result),
            int(failure.sqlite_error.validation), int(failure.cleanup_error.result))
        return
    }
    log.errorf(
        "%s attempt=%d error=%d sqlite_operation=%d sqlite_result=%d sqlite_extended=%d sqlite_validation=%d cleanup_result=%d",
        event, attempt, int(failure.kind),
        int(failure.sqlite_error.operation), int(failure.sqlite_error.result),
        int(failure.sqlite_error.extended_result),
        int(failure.sqlite_error.validation), int(failure.cleanup_error.result))
}

// Map one commit failure and attempt count to its durable UI state.
settings_save_failure_status :: proc(
    failure: user_data.Store_Error_Kind,
    attempts: int) -> preferencesmodel.Settings_Save_Status {
    if failure == .Unusable || failure == .Closed || failure == .Not_Writable ||
        failure == .Invalid_Batch {
        return .Unavailable
    }
    return .Failed if attempts >= SETTINGS_SAVE_MAX_ATTEMPTS else .Pending
}

// Requeue failed values while newer pending edits retain precedence.
settings_save_requeue :: proc(
    state: ^core.Euclid_General_State, failed: setting_model.Change_Set) {
    merged := failed
    pending := state^.preferences_runtime.settings_pending
    for change in pending.changes[:pending.count] {
        if change.kind == .Set {
            _ = setting_model.change_set_set(&merged, change.id, change.value)
        } else {
            _ = setting_model.change_set_reset(&merged, change.id)
        }
    }
    state^.preferences_runtime.settings_pending = merged
}

// Submit one pending batch without allowing owner-help execution of its SQLite IO.
settings_save_service :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool, history_ready: bool = false) {
    if state == nil || pool == nil {
        return
    }
    runtime := &state^.preferences_runtime
    settings_save_poll(state, pool)
    if runtime^.settings_store == nil {
        state^.ui_runtime.preferences.save_status = .Unavailable
        return
    }
    settings_save_service_pending(state, pool, history_ready)
}

// Choose and submit one ready settings, recording, or playback request.
settings_save_service_pending :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    history_ready: bool) {
    runtime := &state^.preferences_runtime
    if recording.journal_has_pending(&state^.animation_recording_journal) {
        settings_save_submit_recording(state, pool, false, history_ready)
        return
    }
    _, playback_load_pending := recording.playback_pending_load(
        &state^.animation_recording_playback)
    if playback_load_pending {
        settings_save_submit_recording_playback(state, pool, history_ready)
        return
    }
    if state^.ui_runtime.preferences.save_status == .Unavailable ||
        state^.ui_runtime.preferences.save_status == .Failed {
        return
    }
    sharing := &state^.ui_runtime.sharing
    if sharing.exchange_task_active || sharing.collection_edit_locked {
        return
    }
    if runtime^.settings_save_active || !settings_save_has_pending(runtime) {
        return
    }
    if runtime^.settings_retry_frames > 0 {
        runtime^.settings_retry_frames -= 1
        return
    }
    settings_save_submit(state, pool, false, history_ready)
}

// Submit one copied saved-playback load through the serialized userdata lane.
settings_save_submit_recording_playback :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    history_ready: bool) {
    runtime := &state^.preferences_runtime
    if runtime^.settings_store == nil || runtime^.settings_save_active {
        return
    }
    sharing := &state^.ui_runtime.sharing
    if sharing.exchange_task_active || sharing.collection_edit_locked {
        return
    }
    admission := &state^.user_data_admission
    if !viewuserdata.connection_admission_claim(
        admission, .Settings_Save, history_ready, false) {
        return
    }
    request, available := recording.playback_pending_load(
        &state^.animation_recording_playback)
    if !available {
        if !viewuserdata.connection_admission_release_rejected(
            admission, .Settings_Save) {
            log.error("recording_playback_empty_claim_release_failed")
        }
        return
    }
    payload := &runtime^.settings_save_payload
    payload^.kind = .Animation_Recording_Load
    payload^.store = runtime^.settings_store
    payload^.owner_thread_id = sync.current_thread_id()
    settings_save_recording_load_task(&request, &payload^.recording_load_task)
    settings_save_submit_claimed(state, pool)
}

// Copy a pending native playback request into the joined worker payload.
settings_save_recording_load_task :: proc(
    request: ^recording.Playback_Load_Request,
    task: ^user_data.User_Recording_Load_Task) {
    task^.request_id = request^.request_id
    task^.session_generation = request^.session_generation
    task^.runtime_generation = request^.runtime_generation
    task^.animation_generation = request^.animation_generation
    task^.name_length = request^.name_length
    copy(task^.name[:], request^.name[:])
    task^.recording_id = request^.recording_id
    task^.recording_selection_id = request^.recording_selection_id
}

// Submit one bounded journal request through the shared userdata connection lane.
settings_save_submit_recording :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    drain_work, history_ready: bool) {
    if state == nil || pool == nil {
        return
    }
    runtime := &state^.preferences_runtime
    if runtime^.settings_store == nil || runtime^.settings_save_active {
        return
    }
    sharing := &state^.ui_runtime.sharing
    if sharing.exchange_task_active || sharing.collection_edit_locked {
        return
    }
    admission := &state^.user_data_admission
    if !viewuserdata.connection_admission_claim(
        admission, .Settings_Save, history_ready, drain_work) {
        return
    }
    request, available := recording.journal_peek_request(
        &state^.animation_recording_journal)
    if !available {
        if !viewuserdata.connection_admission_release_rejected(
            admission, .Settings_Save) {
            log.error("recording_journal_empty_claim_release_failed")
        }
        return
    }
    runtime^.settings_save_payload = {
        kind = .Animation_Recording,
        store = runtime^.settings_store,
        recording_task = settings_save_recording_task(request),
        owner_thread_id = sync.current_thread_id(),
    }
    settings_save_submit_claimed(state, pool)
}

// Convert one animation-owned request into the userdata worker's copied task.
settings_save_recording_task :: proc(
    request: recording.Journal_Request) -> user_data.User_Recording_Journal_Task {
    operation := user_data.User_Recording_Journal_Operation.Begin
    switch request.kind {
    case .Begin:
        operation = .Begin
    case .Append:
        operation = .Append
    case .Close:
        operation = .Close
    case .Discard:
        operation = .Discard
    case .Save:
        operation = .Save
    case .Collection_Lookup:
        operation = .Collection_Lookup
    }
    return {
        request_id = request.request_id,
        take_generation = request.take_generation,
        sequence = request.sequence,
        operation = operation,
        format_version = request.format_version,
        action_bytes = request.action_bytes,
        name = request.name,
        name_length = request.name_length,
        destination_kind = request.destination_kind,
        collection_name = request.collection_name,
        collection_name_length = request.collection_name_length,
        collection_uuid = request.collection_uuid,
        collection_uuid_length = request.collection_uuid_length,
        occurrence = request.occurrence,
    }
}

// Admit a named save independently from its later durable completion result.
settings_save_recording_named_save :: proc(
    state: ^core.Euclid_General_State,
    take_generation: u64,
    name: string) -> (recording.Journal_Admission_Result, u64) {
    if state == nil {
        return .Invalid_Request, 0
    }
    if !recording.recording_name_is_valid(name) {
        return .Invalid_Request, 0
    }
    store := state^.preferences_runtime.settings_store
    if store == nil || store^.status != .Ready {
        return .Unavailable, 0
    }
    return recording.journal_save(
        &state^.animation_recording_journal, take_generation, name)
}

// Retire an unsaved take and preserve an ordered cleanup request for shutdown.
settings_save_recording_retire :: proc(state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    outcome, _ := recording.journal_retire_current(
        &state^.animation_recording_journal)
    if outcome != .Accepted && outcome != .Not_Recording &&
       outcome != .Closed {
        log.errorf("recording_journal_retire_failed outcome=%d", int(outcome))
    }
}

// Preserve pending edits when the shared pool cannot admit save work.
settings_save_submit :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    drain_work: bool = false,
    history_ready: bool = false) {
    sharing := &state^.ui_runtime.sharing
    if sharing.exchange_task_active || sharing.collection_edit_locked {
        return
    }
    admission := &state^.user_data_admission
    if !viewuserdata.connection_admission_claim(
        admission, .Settings_Save, history_ready, drain_work) {
        return
    }
    if !settings_save_prepare_payload(state) {
        if !viewuserdata.connection_admission_release_rejected(
            admission, .Settings_Save) {
            log.error("settings_save_invalid_payload_admission_release_failed")
        }
        return
    }
    settings_save_submit_claimed(state, pool)
}

// Snapshot pending edits into the stable payload before task-pool admission.
settings_save_prepare_payload :: proc(state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.preferences_runtime
    if runtime^.combined_save_pending {
        return settings_save_prepare_combined_payload(state)
    }
    if runtime^.user_exercise_request_state == .Pending {
        payload := &runtime^.settings_save_payload
        payload^ = {}
        payload^.kind = .User_Exercise
        payload^.store = runtime^.settings_store
        payload^.user_exercise = runtime^.user_exercise_request
        payload^.user_data_revision = runtime^.user_data_revision
        payload^.owner_thread_id = sync.current_thread_id()
        return true
    }
    if runtime^.note_request_kind == .None {
        payload := &runtime^.settings_save_payload
        payload^ = {}
        payload^.kind = .User_Data_Batch
        payload^.store = runtime^.settings_store
        payload^.changes = runtime^.settings_pending
        payload^.mutations = runtime^.collection_mutations
        payload^.mutation_count = runtime^.collection_mutation_count
        payload^.recording_save_count = runtime^.recording_save_count
        for index in 0..<runtime^.recording_save_count {
            payload^.recording_save_refs[index] =
                runtime^.recording_save_refs[index]
        }
        payload^.user_data_revision = runtime^.user_data_revision
        payload^.owner_thread_id = sync.current_thread_id()
        return true
    }
    return settings_save_prepare_note_payload(state)
}

// Snapshot the immutable combined placement payload before task admission.
settings_save_prepare_combined_payload :: proc(
    state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.preferences_runtime
    payload := &runtime^.settings_save_payload
    payload^ = {}
    payload^.kind = .Combined_Placement_Save
    payload^.store = runtime^.settings_store
    payload^.combined_save = runtime^.combined_save
    payload^.user_data_revision = runtime^.user_data_revision
    payload^.owner_thread_id = sync.current_thread_id()
    return true
}

// Snapshot the current placement read or write into its stable worker payload.
settings_save_prepare_note_payload :: proc(
    state: ^core.Euclid_General_State) -> bool {
    runtime := &state^.preferences_runtime
    note := &state^.ui_runtime.library.collection_note
    if runtime^.note_identity != note^.identity ||
        runtime^.note_request_id != note^.request_id ||
        runtime^.note_generation != note^.generation {
        log.error("collection_note_request_lost_owner")
        runtime^.note_request_kind = .None
        return false
    }
    task_kind := preferencesmodel.Settings_Save_Task_Kind.Collection_Note_Write
    if runtime^.note_request_kind == .Read {
        task_kind = .Collection_Note_Read
    }
    payload := &runtime^.settings_save_payload
    payload^ = {}
    payload^.kind = task_kind
    payload^.store = runtime^.settings_store
    payload^.user_data_revision = runtime^.user_data_revision
    payload^.note_identity = runtime^.note_identity
    payload^.note_request_id = runtime^.note_request_id
    payload^.note_generation = runtime^.note_generation
    payload^.note_revision = runtime^.note_revision
    payload^.note_text_length = runtime^.note_text_length
    payload^.note_notes_on_top = runtime^.note_notes_on_top
    payload^.owner_thread_id = sync.current_thread_id()
    if payload^.kind == .Collection_Note_Write {
        return settings_save_snapshot_note_bytes(state, payload)
    }
    return true
}

// Copy active-generation note bytes into the immutable worker-owned save snapshot.
settings_save_snapshot_note_bytes :: proc(
    state: ^core.Euclid_General_State,
    payload: ^preferencesmodel.Settings_Save_Task_Payload) -> bool {
    buffer, available := animation_model.animation_memory_note_buffer(
        &state^.animation_memory)
    if !available || payload^.note_text_length < 0 ||
        payload^.note_text_length > len(buffer) {
        log.error("collection_note_save_buffer_unavailable")
        return false
    }
    copy(payload^.note_text[:payload^.note_text_length],
        buffer[:payload^.note_text_length])
    return true
}
// Submit a previously claimed immutable batch and release admission on rejection.
settings_save_submit_claimed :: proc(
    state: ^core.Euclid_General_State, pool: ^taskpool.Task_Pool) {
    runtime := &state^.preferences_runtime
    admission := &state^.user_data_admission
    handle, outcome := taskpool.task_pool_submit(
        pool, settings_save_worker, &runtime^.settings_save_payload, .Worker_Only)
    if outcome != .Queued {
        if !viewuserdata.connection_admission_release_rejected(
            admission, .Settings_Save) {
            log.error("settings_save_rejected_admission_release_failed")
        }
        state^.ui_runtime.preferences.save_status = .Pending
        return
    }
    if !viewuserdata.connection_admission_mark_submitted(admission, .Settings_Save) {
        log.error("settings_save_admission_submit_transition_failed")
    }
    runtime^.settings_save_handle = handle
    runtime^.settings_save_active = true
    settings_save_mark_payload_submitted(state)
    settings_save_publish_submission(state)
}

// Advance the owner record matching the immutable payload that was submitted.
settings_save_mark_payload_submitted :: proc(
    state: ^core.Euclid_General_State) {
    runtime := &state^.preferences_runtime
    if runtime^.settings_save_payload.kind == .User_Exercise {
        settings_save_mark_user_exercise_submitted(state)
    } else if runtime^.settings_save_payload.kind == .Animation_Recording {
        request := runtime^.settings_save_payload.recording_task
        if !recording.journal_mark_submitted(
            &state^.animation_recording_journal,
            request.request_id, request.take_generation) {
            log.error("recording_journal_submit_transition_failed")
        }
    } else if runtime^.settings_save_payload.kind == .Animation_Recording_Load {
        request_id :=
            runtime^.settings_save_payload.recording_load_task.request_id
        if !recording.playback_mark_loading(
            &state^.animation_recording_playback, request_id) {
            log.error("recording_playback_load_submit_transition_failed")
        }
    }
}

// Retain the single request until its task result is consumed or shutdown ends.
settings_save_mark_user_exercise_submitted :: proc(
    state: ^core.Euclid_General_State) {
    runtime := &state^.preferences_runtime
    if runtime^.user_exercise_request_state != .Pending {
        log.error("user_exercise_request_submit_transition_failed")
        runtime^.user_exercise_request_state = .Complete
        runtime^.user_exercise_request.failure.kind = .Invalid_State
        return
    }
    runtime^.user_exercise_request_state = .In_Flight
}

// Publish the accepted immutable batch and its existing durable-save status.
settings_save_publish_submission :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.preferences_runtime
    if runtime^.settings_save_payload.kind == .Animation_Recording ||
       runtime^.settings_save_payload.kind == .Animation_Recording_Load {
        return
    }
    if runtime^.settings_save_payload.kind == .User_Data_Batch {
        runtime^.settings_failure_count += 1
        runtime^.settings_pending = {}
        runtime^.collection_mutation_count = 0
        state^.ui_runtime.preferences.save_status = .Saving
        settings_save_record_event(state, .Settings_Save_Submitted)
    } else if runtime^.settings_save_payload.kind == .Combined_Placement_Save {
        runtime^.combined_save_attempts += 1
        state^.ui_runtime.preferences.save_status = .Saving
        settings_save_record_event(state, .Settings_Save_Submitted)
    } else {
        runtime^.note_request_kind = .None
        if runtime^.settings_save_payload.kind == .Collection_Note_Write {
            state^.ui_runtime.preferences.save_status = .Saving
        }
    }
}

// Publish joined durability and executor evidence without reading a live worker payload.
settings_save_record_result :: proc(
    state: ^core.Euclid_General_State, committed: bool) {
    runtime := &state^.preferences_runtime
    task := &runtime^.settings_save_payload
    if task^.worker_thread_id != 0 &&
        task^.worker_thread_id == task^.owner_thread_id {
        runtime^.settings_save_owner_execution_count += 1
    }
    if committed {
        runtime^.settings_save_commit_count += 1
    } else {
        runtime^.settings_save_failure_count += 1
    }
    settings_save_record_event(state,
        .Settings_Save_Committed if committed else .Settings_Save_Failed)
}

// Record an accepted task identity, batch size, and joined error or owner-execution bit.
settings_save_record_event :: proc(
    state: ^core.Euclid_General_State, kind: evidence_trace.Kind) {
    runtime := &state^.preferences_runtime
    detail: u32
    flags: evidence_trace.Flags = {.Required}
    if kind == .Settings_Save_Failed {
        detail = u32(runtime^.settings_save_payload.result.failure.kind)
        flags += {.Failure}
    } else if kind == .Settings_Save_Committed {
        task := &runtime^.settings_save_payload
        detail = u32(task^.worker_thread_id == task^.owner_thread_id)
    }
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, {
            lane = .Domain,
            kind = kind,
            flags = flags,
            correlation_kind = .Task,
            correlation = u64(runtime^.settings_save_handle.index + 1),
            generation = runtime^.settings_save_handle.generation,
            payload = {
                counts = {
                    first = u32(runtime^.settings_save_payload.changes.count +
                        runtime^.settings_save_payload.mutation_count),
                    second = detail,
                },
            },
        })
}

// Join accepted saves and make a bounded final flush before pool teardown.
settings_save_shutdown :: proc(
    state: ^core.Euclid_General_State, pool: ^taskpool.Task_Pool) {
    if state == nil || pool == nil {
        return
    }
    runtime := &state^.preferences_runtime
    viewuserdata.connection_admission_begin_drain(&state^.user_data_admission)
    if runtime^.note_request_kind == .Read {
        runtime^.note_request_kind = .None
    }
    _ = settings_save_collection_note_queue_write(state)
    settings_save_shutdown_drain(state, pool)
}

// Drain recording and durable work after shutdown has joined any active task.
settings_save_shutdown_drain :: proc(
    state: ^core.Euclid_General_State, pool: ^taskpool.Task_Pool) {
    runtime := &state^.preferences_runtime
    for {
        if runtime^.settings_save_active &&
           !settings_save_shutdown_join_active(state, pool) {
            return
        }
        if recording.journal_has_pending(&state^.animation_recording_journal) {
            settings_save_submit_recording(state, pool, true, false)
            if !runtime^.settings_save_active {
                log.error("recording_journal_shutdown_admission_failed")
                return
            }
            continue
        }
        if !settings_save_has_pending(runtime) {
            return
        }
        if !settings_save_shutdown_can_retry(state, runtime) {
            return
        }
        runtime^.settings_retry_frames = 0
        settings_save_submit(state, pool, true)
        if !runtime^.settings_save_active {
            log.error("settings_save_shutdown_admission_failed")
            state^.ui_runtime.preferences.save_status = .Failed
            return
        }
    }
}

// Advance one save-drain step while allowing the other connection borrower to finish.
settings_save_shutdown_step :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    history_ready: bool) -> bool {
    if state == nil || pool == nil {
        return true
    }
    runtime := &state^.preferences_runtime
    if runtime^.note_request_kind == .Read {
        runtime^.note_request_kind = .None
    }
    _ = settings_save_collection_note_queue_write(state)
    if runtime^.settings_save_active {
        if !settings_save_shutdown_join_active(state, pool) {
            return false
        }
    }
    if recording.journal_has_pending(&state^.animation_recording_journal) {
        settings_save_submit_recording(state, pool, true, history_ready)
        return false
    }
    if !settings_save_has_pending(runtime) ||
       !settings_save_shutdown_can_retry(state, runtime) {
        return true
    }
    runtime^.settings_retry_frames = 0
    settings_save_submit(state, pool, true, history_ready)
    return false
}

// Join, consume, and release the connection for one shutdown-owned save task.
settings_save_shutdown_join_active :: proc(
    state: ^core.Euclid_General_State, pool: ^taskpool.Task_Pool) -> bool {
    runtime := &state^.preferences_runtime
    result, joined := taskpool.task_pool_wait(pool, runtime^.settings_save_handle)
    if joined != .Joined {
        log.error("settings_save_shutdown_join_failed")
        state^.ui_runtime.preferences.save_status = .Failed
        return false
    }
    runtime^.settings_save_active = false
    settings_save_apply_result(state, result)
    if !viewuserdata.connection_admission_release_joined(
        &state^.user_data_admission, .Settings_Save) {
        log.error("settings_save_shutdown_admission_release_failed")
        state^.ui_runtime.preferences.save_status = .Failed
        return false
    }
    return true
}

// Continue shutdown retries only while durable settings remain eligible to save.
settings_save_shutdown_can_retry :: proc(
    state: ^core.Euclid_General_State,
    runtime: ^preferencesmodel.Settings_Save_Runtime) -> bool {
    return runtime^.settings_store != nil &&
        state^.ui_runtime.preferences.save_status != .Unavailable &&
        state^.ui_runtime.preferences.save_status != .Failed
}
