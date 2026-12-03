package userdata

import sqlite "../../sqlite"
import recording "../../animation/recording"

// User_Recording_Definition_Result owns the validated durable definition metadata.
User_Recording_Definition_Result :: struct {
    action_count: int,
    found: bool,
    failure: Store_Error,
}

// Load one complete saved definition into task-owned storage for native playback.
store_user_recording_load_task_execute :: proc(
    store: ^Store, task: ^User_Recording_Load_Task) -> Store_Error {
    if store == nil || task == nil ||
       !store_user_recording_load_task_is_valid(task) {
        return {
            kind = .Invalid_Recording,
        }
    }
    task^.action_count = 0
    task^.found = false
    task^.failure = {}
    name := string(task^.name[:task^.name_length])
    result := store_user_recording_read(store, name, task^.actions[:])
    task^.action_count = result.action_count
    task^.found = result.found
    task^.failure = result.failure
    if store_error_is_clear(result.failure) && result.action_count == 0 {
        task^.failure.kind = .Invalid_Recording
    }
    return task^.failure
}

// Reject malformed identity and name fields before reading through SQLite.
store_user_recording_load_task_is_valid :: proc(
    task: ^User_Recording_Load_Task) -> bool {
    if task == nil || task^.request_id == 0 ||
       task^.session_generation == 0 ||
       task^.runtime_generation == 0 ||
       task^.animation_generation == 0 ||
       task^.name_length == 0 ||
       task^.name_length > USER_RECORDING_NAME_MAX_BYTES {
        return false
    }
    length := int(task^.name_length)
    return recording.recording_name_is_valid(string(task^.name[:length])) &&
        store_recording_journal_bytes_are_zero(task^.name[length:])
}

// Save one finalized TEMP take as an atomic exact-name replacement.
store_user_recording_save :: proc(
    store: ^Store, take_generation: u64, name: string) -> Store_Error {
    failure := store_user_exercise_write_state(store)
    if !store_error_is_clear(failure) {
        return failure
    }
    if !recording.recording_name_is_valid(name) {
        return {
            kind = .Invalid_Recording,
        }
    }
    actions, source_failure :=
        store_user_recording_load_source(store, take_generation)
    if !store_error_is_clear(source_failure) {
        return source_failure
    }
    defer delete(actions, context.temp_allocator)
    return store_user_recording_replace_transaction(store, name, actions)
}

// Copy the complete validated TEMP take into task-local storage for replacement.
store_user_recording_load_source :: proc(
    store: ^Store,
    take_generation: u64) -> ([]recording.Recording_Action, Store_Error) {
    definition := store_recording_journal_definition_exists(store, take_generation)
    if !store_error_is_clear(definition.failure) {
        return nil, definition.failure
    }
    if !definition.found {
        return nil, {
            kind = .Recording_Not_Found,
        }
    }
    if !definition.closed {
        return nil, {
            kind = .Invalid_Recording,
        }
    }
    actions, allocation_error := make(
        []recording.Recording_Action,
        definition.action_count,
        context.temp_allocator)
    if allocation_error != nil {
        return nil, {
            kind = .Allocation,
        }
    }
    read := store_recording_journal_read(store, take_generation, actions)
    if !store_error_is_clear(read.failure) {
        delete(actions, context.temp_allocator)
        return nil, read.failure
    }
    return actions, {}
}

// Commit a complete take replacement, rolling back every failed write.
store_user_recording_replace_transaction :: proc(
    store: ^Store,
    name: string,
    actions: []recording.Recording_Action) -> Store_Error {
    failure := store_user_recording_begin(store)
    if !store_error_is_clear(failure) {
        return failure
    }
    failure = store_user_recording_replace(store, name, actions)
    if !store_error_is_clear(failure) {
        return store_user_recording_rollback(store, failure)
    }
    return store_user_recording_commit(store)
}

// Read one exact-name recording into caller-owned bounded storage.
store_user_recording_read :: proc(
    store: ^Store,
    name: string,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    failure := store_user_exercise_read_preflight(store)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    if !recording.recording_name_is_valid(name) {
        return {
            failure = {
                kind = .Invalid_Recording,
            },
        }
    }
    return store_user_recording_read_named(store, name, destination)
}

// Resolve a named definition and copy its ordered actions into caller storage.
store_user_recording_read_named :: proc(
    store: ^Store,
    name: string,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    definition := store_user_recording_definition(store, name)
    if !store_error_is_clear(definition.failure) {
        return {
            failure = definition.failure,
        }
    }
    if !definition.found {
        return {
            failure = {
                kind = .Recording_Not_Found,
            },
        }
    }
    if definition.action_count > len(destination) {
        return {
            failure = store_recording_journal_error(
                .Read, sqlite.sqlite_make_validation_error(.Step, .Capacity)),
        }
    }
    result := store_user_recording_read_actions(
        store, name, definition.action_count, destination)
    if store_error_is_clear(result.failure) {
        result.found = true
    }
    return result
}

// Resolve a definition's validated format and bounded action count by exact name.
store_user_recording_definition :: proc(
    store: ^Store, name: string) -> User_Recording_Definition_Result {
    statement := &store^.user_recording_by_name
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    if !store_sqlite_error_is_clear(failure) {
        failure = store_reset_preserving(statement, failure)
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    status, step_failure := sqlite.statement_step(statement)
    failure = step_failure
    if !store_sqlite_error_is_clear(failure) || status == .Failed {
        failure = store_reset_preserving(statement, failure)
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    if status == .Done {
        failure = sqlite.statement_reset(statement)
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    return store_user_recording_definition_row(statement)
}

// Validate one definition row and restore its reusable statement.
store_user_recording_definition_row :: proc(
    statement: ^sqlite.Statement) -> User_Recording_Definition_Result {
    version, version_failure := sqlite.column_i64(statement, 0)
    count, count_failure := sqlite.column_i64(statement, 1)
    failure := version_failure
    if store_sqlite_error_is_clear(failure) {
        failure = count_failure
    }
    if store_sqlite_error_is_clear(failure) &&
       (version != i64(recording.RECORDING_FORMAT_VERSION) ||
        count < 0 || count > i64(recording.RECORDING_MAX_ACTIONS)) {
        failure = sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    if store_sqlite_error_is_clear(failure) {
        status, step_failure := sqlite.statement_step(statement)
        failure = step_failure
        if store_sqlite_error_is_clear(failure) && status != .Done {
            failure = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
        }
    }
    failure = store_reset_preserving(statement, failure)
    return {
        action_count = int(count),
        found = store_sqlite_error_is_clear(failure),
        failure = store_recording_journal_error(.Read, failure),
    }
}

// Copy and validate all rows for one durable definition.
store_user_recording_read_actions :: proc(
    store: ^Store,
    name: string,
    expected_count: int,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    statement := &store^.user_recording_action_rows
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    count := 0
    for store_sqlite_error_is_clear(failure) {
        status, step_failure := sqlite.statement_step(statement)
        failure = step_failure
        if status == .Done || !store_sqlite_error_is_clear(failure) {
            break
        }
        if status != .Row || count >= expected_count ||
           count >= len(destination) {
            failure = sqlite.sqlite_make_validation_error(.Step, .Capacity)
            break
        }
        failure = store_recording_journal_decode_row(
            statement, &destination[count])
        count += 1 if store_sqlite_error_is_clear(failure) else 0
    }
    failure = store_reset_preserving(statement, failure)
    return store_user_recording_read_result(
        count, expected_count, destination, failure)
}

// Reject missing, extra, malformed, or unordered persisted action rows.
store_user_recording_read_result :: proc(
    count, expected_count: int,
    destination: []recording.Recording_Action,
    failure: sqlite.Error) -> User_Recording_Journal_Read_Result {
    result_failure := failure
    if store_sqlite_error_is_clear(result_failure) &&
       (count != expected_count ||
        recording.recording_actions_valid(destination[:count]) != .None) {
        result_failure = sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    return {
        action_count = count if store_sqlite_error_is_clear(result_failure) else 0,
        failure = store_recording_journal_error(.Read, result_failure),
    }
}

// Replace a named definition and its action rows inside the caller transaction.
store_user_recording_replace :: proc(
    store: ^Store,
    name: string,
    actions: []recording.Recording_Action) -> Store_Error {
    failure := store_user_recording_delete(store, name)
    if store_error_is_clear(failure) {
        failure = store_user_recording_insert_definition(store, name, len(actions))
    }
    for action in actions {
        if !store_error_is_clear(failure) {
            break
        }
        failure = store_user_recording_insert_action(store, name, action)
    }
    return failure
}

// Delete an exact-name definition; the foreign key removes its former actions.
store_user_recording_delete :: proc(store: ^Store, name: string) -> Store_Error {
    statement := &store^.user_recording_delete
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Insert a new definition row with its exact action count and format.
store_user_recording_insert_definition :: proc(
    store: ^Store, name: string, action_count: int) -> Store_Error {
    statement := &store^.user_recording_insert
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(
            statement, 2, i32(recording.RECORDING_FORMAT_VERSION))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(statement, 3, i32(action_count))
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Insert one encoded action row into the replacement transaction.
store_user_recording_insert_action :: proc(
    store: ^Store, name: string, action: recording.Recording_Action) -> Store_Error {
    statement := &store^.user_recording_action_insert
    encoded: [USER_RECORDING_ACTION_BYTES]u8
    if !recording.recording_action_encode(action, encoded[:]) {
        return {
            kind = .Invalid_Recording,
        }
    }
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(statement, 2, i64(action.sequence))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i32(
            statement, 3, i32(recording.RECORDING_FORMAT_VERSION))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_blob(statement, 4, encoded[:])
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Execute one prepared write and reset it while retaining the first failure.
store_user_recording_step_write :: proc(
    statement: ^sqlite.Statement, failure: sqlite.Error) -> sqlite.Error {
    result := failure
    if store_sqlite_error_is_clear(result) {
        status, step_failure := sqlite.statement_step(statement)
        result = step_failure
        if store_sqlite_error_is_clear(result) && status != .Done {
            result = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
        }
    }
    return store_reset_preserving(statement, result)
}

// Start an immediate durable replacement transaction.
store_user_recording_begin :: proc(store: ^Store) -> Store_Error {
    failure := store_exec(store, "BEGIN IMMEDIATE")
    return store_recording_journal_error(.Write, failure)
}

// Commit a complete replacement and roll back if commit fails.
store_user_recording_commit :: proc(store: ^Store) -> Store_Error {
    failure := store_exec(store, "COMMIT")
    if store_sqlite_error_is_clear(failure) {
        return {}
    }
    return store_user_recording_rollback(
        store, store_recording_journal_error(.Write, failure))
}

// Preserve the original transaction error and expose rollback failure.
store_user_recording_rollback :: proc(
    store: ^Store, failure: Store_Error) -> Store_Error {
    rollback := store_exec(store, "ROLLBACK")
    if !store_sqlite_error_is_clear(rollback) {
        store^.status = .Unusable
        result := failure
        result.cleanup_error = rollback
        return result
    }
    return failure
}
