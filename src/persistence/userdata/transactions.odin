package userdata

import settings "../../settings"
import collections "../../collections"
import buildermodel "../../animation/builder"
import recording "../../animation/recording"
import sqlite "../../sqlite"
import uuid "core:encoding/uuid"

// Commit a coalesced settings batch in one transaction.
store_commit_batch :: proc(store: ^Store, changes: settings.Change_Set) -> Commit_Result {
    return store_commit_batch_internal(store, changes, -1)
}

// Commit a batch with a deterministic write failure point available to tests.
store_commit_batch_internal :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    fail_after_changes: int) -> Commit_Result {
    return store_commit_user_data_internal(
        store, changes, []collections.Mutation{}, fail_after_changes)
}

// Commit settings and ordered collection mutations on the same store transaction.
store_commit_user_data :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    mutations: []collections.Mutation) -> Commit_Result {
    return store_commit_user_data_internal(store, changes, mutations, -1)
}

// Commit settings, collection mutations, and immutable Builder take refs together.
store_commit_user_data_with_recording_saves :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    mutations: []collections.Mutation,
    recording_saves: []buildermodel.Builder_Recording_Save_Ref) -> Commit_Result {
    return store_commit_user_data_internal_with_recording_saves(
        store, changes, mutations, recording_saves, -1)
}

// Validate and commit one bounded immutable user-data task payload.
store_commit_user_data_internal :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    mutations: []collections.Mutation,
    fail_after_changes: int) -> Commit_Result {
    return store_commit_user_data_internal_with_recording_saves(
        store, changes, mutations, nil, fail_after_changes)
}

// Validate and commit one bounded user-data payload including recording refs.
store_commit_user_data_internal_with_recording_saves :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    mutations: []collections.Mutation,
    recording_saves: []buildermodel.Builder_Recording_Save_Ref,
    fail_after_changes: int) -> Commit_Result {
    if store == nil || store^.status == .Closed {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Closed,
            },
        }
    }
    if store^.status == .Unusable {
        return {
            outcome = .Store_Unusable,
            failure = {
                kind = .Unusable,
            },
        }
    }
    if !settings.valid_change_set(changes) {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Invalid_Batch,
            },
        }
    }
    if len(mutations) > collections.MUTATION_CAPACITY {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Invalid_Batch,
            },
        }
    }
    if len(recording_saves) > 4 {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Invalid_Batch,
            },
        }
    }
    if store^.status == .Read_Only {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Not_Writable,
            },
        }
    }
    if changes.count == 0 && len(mutations) == 0 &&
        len(recording_saves) == 0 {
        return {
            outcome = .Committed,
        }
    }
    return store_commit_transaction(
        store, changes, mutations, recording_saves, fail_after_changes)
}

// Apply and commit one nonempty transaction, rolling back every failed outcome.
store_commit_transaction :: proc(
    store: ^Store,
    changes: settings.Change_Set,
    mutations: []collections.Mutation,
    recording_saves: []buildermodel.Builder_Recording_Save_Ref,
    fail_after_changes: int) -> Commit_Result {
    begin_error := store_exec(store, "BEGIN IMMEDIATE")
    if !store_sqlite_error_is_clear(begin_error) {
        return {
            outcome = .Not_Committed,
            failure = {
                kind = .Write,
                sqlite_error = begin_error,
            },
        }
    }
    applied := store_apply_batch_changes(
        store, changes, fail_after_changes)
    if !store_sqlite_error_is_clear(applied.failure) {
        return store_commit_rollback_result(
            store, {
                kind = .Write,
                sqlite_error = applied.failure,
            },
            applied.failed_id, applied.has_failed_id)
    }
    recording_error := store_commit_recording_save_refs(store, recording_saves)
    if !store_error_is_clear(recording_error) {
        return store_commit_rollback_result(store, recording_error, {}, false)
    }
    collection_error := store_apply_collection_mutations(store, mutations)
    if !store_error_is_clear(collection_error) {
        return store_commit_rollback_result(store, collection_error, {}, false)
    }
    commit_error := store_exec(store, "COMMIT")
    if !store_sqlite_error_is_clear(commit_error) {
        return store_commit_rollback_result(
            store, {
                kind = .Write,
                sqlite_error = commit_error,
            }, {}, false)
    }
    return {
        outcome = .Committed,
    }
}

// Insert staged Builder recording definitions and encoded actions in the batch.
store_commit_recording_save_refs :: proc(
    store: ^Store,
    recording_saves: []buildermodel.Builder_Recording_Save_Ref) -> Store_Error {
    for ref_index in 0..<len(recording_saves) {
        ref := &recording_saves[ref_index]
        failure := store_commit_recording_save_ref(store, ref)
        if !store_error_is_clear(failure) {
            return failure
        }
    }
    return {}
}

// Commit one borrowed Builder take in the caller's open transaction.
store_commit_recording_save_ref :: proc(
    store: ^Store,
    ref: ^buildermodel.Builder_Recording_Save_Ref) -> Store_Error {

    if ref.recording_id == {} ||
        ref.memory_generation == 0 ||
        ref.title_length <= 0 ||
        ref.title_length > recording.RECORDING_NAME_MAX_BYTES ||
        len(ref.actions) == 0 ||
        len(ref.actions) > recording.RECORDING_MAX_ACTIONS {
        return {
            kind = .Invalid_Recording,
        }
    }
    title_bytes: [recording.RECORDING_NAME_MAX_BYTES]u8
    length := int(ref.title_length)
    copy(title_bytes[:length], ref.title[:length])
    title := string(title_bytes[:length])
    failure := store_commit_upsert_recording_definition(
        store, ref.recording_id, title, len(ref.actions))
    if !store_error_is_clear(failure) {
        return failure
    }
    for compact, index in ref.actions {
        action := buildermodel.compact_recorded_action_expand(compact, u64(index + 1))
        if recording.recording_action_valid(action) != .None {
            return {
                kind = .Invalid_Recording,
            }
        }
        encoded: [recording.RECORDING_ACTION_ENCODED_BYTES]u8
        if !recording.recording_action_encode(action, encoded[:]) {
            return {
                kind = .Invalid_Recording,
            }
        }
        failure = store_commit_upsert_recording_action(
            store, ref.recording_id, action, encoded[:])
        if !store_error_is_clear(failure) {
            return failure
        }
    }
    return {}
}

// Upsert one immutable Collection recording definition inside the caller transaction.
store_commit_upsert_recording_definition :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    title: string,
    action_count: int) -> Store_Error {
    statement := &store^.user_collection_recording_upsert
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := recording_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 2, title)
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(
            statement, 3, i32(recording.RECORDING_FORMAT_VERSION))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(statement, 4, i32(action_count))
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Upsert one encoded recording action inside the caller transaction.
store_commit_upsert_recording_action :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    action: recording.Recording_Action,
    encoded: []u8) -> Store_Error {
    statement := &store^.user_recording_action_upsert
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := recording_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(statement, 2, i64(action.sequence))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(
            statement, 3, i32(recording.RECORDING_FORMAT_VERSION))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_blob(statement, 4, encoded)
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Preserve the failed write result and report a rollback failure as unusable.
store_commit_rollback_result :: proc(
    store: ^Store,
    failure: Store_Error,
    id: settings.Setting_Id,
    has_id: bool) -> Commit_Result {
    store_failure := store_rollback_failure(store, failure.kind, failure.sqlite_error)
    outcome := Commit_Outcome.Not_Committed
    if store^.status == .Unusable {
        outcome = .Store_Unusable
    }
    return {
        outcome = outcome,
        failure = store_failure,
        failed_id = id,
        has_failed_id = has_id,
    }
}

