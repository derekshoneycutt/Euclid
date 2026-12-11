package userdata

import sqlite "../../sqlite"
import recording "../../animation/recording"
import "core:strings"
import uuid "core:encoding/uuid"

USER_RECORDING_ACTION_BYTES :: recording.RECORDING_ACTION_ENCODED_BYTES

USER_RECORDING_JOURNAL_SCHEMA_SQL :: #load("sql/recording_journal_schema.sql", string)
USER_RECORDING_JOURNAL_BEGIN_SQL :: #load("sql/recording_journal_begin.sql", string)
USER_RECORDING_JOURNAL_APPEND_SQL :: #load("sql/recording_journal_append.sql", string)
USER_RECORDING_JOURNAL_CLOSE_SQL :: #load("sql/recording_journal_close.sql", string)
USER_RECORDING_JOURNAL_DISCARD_SQL :: #load("sql/recording_journal_discard.sql", string)
USER_RECORDING_JOURNAL_DEFINITION_SQL :: #load(
    "sql/recording_journal_definition.sql", string)
USER_RECORDING_JOURNAL_READ_ACTIONS_SQL :: #load(
    "sql/recording_journal_read_actions.sql", string)

// Identify one copied operation on the connection-local recording journal.
User_Recording_Journal_Operation :: enum u8 {
    Begin,
    Append,
    Close,
    Discard,
    Save,
    Collection_Lookup,
}

// User_Recording_Journal_Task owns one generation-qualified write request.
User_Recording_Journal_Task :: struct {
    request_id: u64,
    take_generation: u64,
    sequence: u64,
    operation: User_Recording_Journal_Operation,
    format_version: u16,
    action_bytes: [USER_RECORDING_ACTION_BYTES]u8,
    name: [USER_RECORDING_NAME_MAX_BYTES]u8,
    name_length: u16,
    destination_kind: recording.Journal_Destination_Kind,
    collection_name: [USER_RECORDING_NAME_MAX_BYTES]u8,
    collection_name_length: u16,
    collection_uuid: [37]u8,
    collection_uuid_length: u16,
    occurrence: u32,
    destination_uuid: [37]u8,
    destination_uuid_length: u16,
    failure: Store_Error,
}

// Own one decoded bounded action list copied out of SQLite row lifetimes.
User_Recording_Journal_Read_Result :: struct {
    action_count: int,
    found: bool,
    failure: Store_Error,
}

// User_Recording_Load_Task owns one complete saved-action read until its worker joins.
User_Recording_Load_Task :: struct {
    request_id: u64,
    session_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
    name: [USER_RECORDING_NAME_MAX_BYTES]u8,
    name_length: u16,
    actions: [recording.RECORDING_MAX_ACTIONS]recording.Recording_Action,
    action_count: int,
    found: bool,
    failure: Store_Error,
    recording_id: uuid.Identifier,
    recording_selection_id: uuid.Identifier,
}

// User_Recording_Journal_Definition_Result owns the validated TEMP take metadata.
User_Recording_Journal_Definition_Result :: struct {
    action_count: int,
    found: bool,
    closed: bool,
    failure: Store_Error,
}

// Validate the full request before it reaches the shared user-data worker.
store_recording_journal_task_is_valid :: proc(
    task: User_Recording_Journal_Task) -> bool {
    task_copy := task
    if task.request_id == 0 ||
       (task.operation != .Collection_Lookup &&
        (task.take_generation == 0 ||
         task.take_generation > u64(max(i64)))) ||
       task.format_version != recording.RECORDING_FORMAT_VERSION {
        return false
    }
    switch task.operation {
    case .Begin, .Close, .Discard:
        return task.sequence == 0 &&
            store_recording_journal_bytes_are_zero(task_copy.action_bytes[:]) &&
            store_recording_journal_name_is_zero(task_copy)
    case .Append:
        action, valid := recording.recording_action_decode(task_copy.action_bytes[:])
        return valid && task.sequence == action.sequence &&
            task.sequence <= u64(recording.RECORDING_MAX_ACTIONS) &&
            store_recording_journal_name_is_zero(task_copy)
    case .Save:
        return task.sequence == 0 &&
            store_recording_journal_bytes_are_zero(task_copy.action_bytes[:]) &&
            store_recording_journal_name_is_valid(task_copy)
    case .Collection_Lookup:
        return task.sequence == 0 &&
            task.take_generation == 0 &&
            task.occurrence > 0 &&
            task.name_length == 0 &&
            task.collection_name_length > 0 &&
            task.collection_name_length <=
                USER_RECORDING_NAME_MAX_BYTES &&
            store_recording_journal_bytes_are_zero(task_copy.action_bytes[:])
    }
    return false
}

// Execute one copied request while the existing worker owns the userdata connection.
store_recording_journal_task_execute :: proc(
    store: ^Store, task: ^User_Recording_Journal_Task) -> Store_Error {
    if store == nil || task == nil ||
       !store_recording_journal_task_is_valid(task^) {
        return store_recording_journal_task_failure(task, .Invalid_Recording)
    }
    if store^.connection.handle == nil || store^.status == .Closed ||
       store^.status == .Unusable {
        return store_recording_journal_task_failure(task, .Closed)
    }
    failure := store_recording_journal_ensure_schema(store)
    if !store_error_is_clear(failure) {
        return store_recording_journal_task_failure(
            task, failure.kind, failure.sqlite_error)
    }
    switch task^.operation {
    case .Begin:
        failure = store_recording_journal_begin(store, task^)
    case .Append:
        failure = store_recording_journal_append(store, task^)
    case .Close:
        failure = store_recording_journal_close(store, task^)
    case .Discard:
        failure = store_recording_journal_discard(store, task^)
    case .Save:
        failure = store_recording_journal_execute_save(store, task)
    case .Collection_Lookup:
        failure = store_recording_journal_execute_lookup(store, task)
    }
    task^.failure = failure
    return failure
}

// Dispatch one admitted save destination through the existing store transaction.
store_recording_journal_execute_save :: proc(
    store: ^Store,
    task: ^User_Recording_Journal_Task) -> Store_Error {
    name := string(task^.name[:task^.name_length])
    switch task^.destination_kind {
    case .Terminal:
        return store_user_recording_save(
            store, task^.take_generation, name)
    case .Collection_Name:
        collection_name := string(
            task^.collection_name[:task^.collection_name_length])
        result := store_user_recording_collection_save_by_name(
            store, task^.take_generation, name, collection_name)
        store_user_recording_journal_copy_destination(
            task, result.destination_id)
        return result.failure
    case .Collection_Uuid:
        return store_recording_journal_execute_save_uuid(store, task, name)
    }
    return {
        kind = .Invalid_Recording,
    }
}

// Resolve and execute one UUID-pinned Collection save.
store_recording_journal_execute_save_uuid :: proc(
    store: ^Store,
    task: ^User_Recording_Journal_Task,
    name: string) -> Store_Error {
    uuid_text := string(
        task^.collection_uuid[:task^.collection_uuid_length])
    destination, uuid_failure := uuid.read(uuid_text)
    if uuid_failure != .None {
        return {
            kind = .Invalid_Batch,
        }
    }
    result := store_user_recording_collection_save(
        store, task^.take_generation, name, destination)
    store_user_recording_journal_copy_destination(
        task, result.destination_id)
    return result.failure
}

// Resolve one exact-name Collection occurrence in the worker transaction.
store_recording_journal_execute_lookup :: proc(
    store: ^Store,
    task: ^User_Recording_Journal_Task) -> Store_Error {
    name := string(
        task^.collection_name[:task^.collection_name_length])
    lookup := store_user_recording_collection_lookup(
        store, name, int(task^.occurrence))
    store_user_recording_journal_copy_destination(
        task, lookup.collection_id)
    return lookup.failure
}

// Copy a resolved destination UUID into the worker task result text.
store_user_recording_journal_copy_destination :: proc(
    task: ^User_Recording_Journal_Task,
    destination: uuid.Identifier) {
    if task == nil {
        return
    }
    task^.destination_uuid_length = 0
    if destination == {} {
        return
    }
    destination_text := uuid.to_string(destination, task^.destination_uuid[:])
    task^.destination_uuid_length = u16(len(destination_text))
}

// Copy and validate all journal rows in deterministic sequence order.
store_recording_journal_read :: proc(
    store: ^Store,
    take_generation: u64,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    if store == nil || store^.connection.handle == nil ||
       take_generation == 0 || take_generation > u64(max(i64)) ||
       len(destination) > recording.RECORDING_MAX_ACTIONS {
        return {
            failure = {
                kind = .Invalid_Recording,
            },
        }
    }
    failure := store_recording_journal_ensure_schema(store)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    definition := store_recording_journal_definition_exists(store, take_generation)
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
    result := store_recording_journal_read_actions(
        store, take_generation, destination, definition.action_count)
    result.found = store_error_is_clear(result.failure)
    return result
}

// Ensure connection-local TEMP tables exist without changing durable schema.
store_recording_journal_ensure_schema :: proc(store: ^Store) -> Store_Error {
    failure := sqlite.connection_exec(
        &store^.connection,
        strings.clone_to_cstring(
            USER_RECORDING_JOURNAL_SCHEMA_SQL, context.temp_allocator))
    if !store_sqlite_error_is_clear(failure) {
        return {
            kind = .Schema,
            sqlite_error = failure,
        }
    }
    return {}
}

// Create one open TEMP definition row with the current action format.
store_recording_journal_begin :: proc(
    store: ^Store, task: User_Recording_Journal_Task) -> Store_Error {
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_BEGIN_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return store_recording_journal_error(.Write, failure)
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(task.take_generation))
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(
            &statement, 2, i64(task.format_version))
    }
    return store_recording_journal_finish_write(&statement, failure)
}

// Append one exact encoded action; SQLite triggers enforce contiguous order.
store_recording_journal_append :: proc(
    store: ^Store, task: User_Recording_Journal_Task) -> Store_Error {
    task_copy := task
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_APPEND_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return store_recording_journal_error(.Write, failure)
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(task.take_generation))
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(&statement, 2, i64(task.sequence))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(
            &statement, 3, i64(task.format_version))
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_blob(&statement, 4, task_copy.action_bytes[:])
    }
    return store_recording_journal_finish_write(&statement, failure)
}

// Close take membership on its serialized journal row.
store_recording_journal_close :: proc(
    store: ^Store, task: User_Recording_Journal_Task) -> Store_Error {
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_CLOSE_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return store_recording_journal_error(.Write, failure)
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(task.take_generation))
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(
            &statement, 2, i64(task.format_version))
    }
    failure = store_recording_journal_finish_write_sqlite(&statement, failure)
    if store_sqlite_error_is_clear(failure) {
        changes, changes_failure := store_read_integer_query(
            &store^.connection, "SELECT changes()")
        if !store_sqlite_error_is_clear(changes_failure) {
            failure = changes_failure
        } else if changes != 1 {
            failure = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
        }
    }
    return store_recording_journal_error(.Write, failure)
}

// Delete one take and let the TEMP foreign key cascade its action rows.
store_recording_journal_discard :: proc(
    store: ^Store, task: User_Recording_Journal_Task) -> Store_Error {
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_DISCARD_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return store_recording_journal_error(.Write, failure)
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(task.take_generation))
    return store_recording_journal_finish_write(&statement, failure)
}

// Check the TEMP definition before reading so empty takes remain distinguishable.
store_recording_journal_definition_exists :: proc(
    store: ^Store, take_generation: u64) -> User_Recording_Journal_Definition_Result {
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_DEFINITION_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(take_generation))
    if !store_sqlite_error_is_clear(failure) {
        failure = store_recording_journal_finalize(&statement, failure)
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    status, step_failure := sqlite.statement_step(&statement)
    failure = step_failure
    result: User_Recording_Journal_Definition_Result
    if status == .Row && store_sqlite_error_is_clear(failure) {
        result = store_recording_journal_definition_row(&statement)
        failure = result.failure.sqlite_error
    } else if status == .Failed && store_sqlite_error_is_clear(failure) {
        failure = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
    }
    failure = store_recording_journal_finalize(&statement, failure)
    if !store_sqlite_error_is_clear(failure) {
        result.failure = store_recording_journal_error(.Read, failure)
    }
    return result
}

// Validate the TEMP take definition fields while its row is current.
store_recording_journal_definition_row :: proc(
    statement: ^sqlite.Statement) -> User_Recording_Journal_Definition_Result {
    version, version_failure := sqlite.column_i64(statement, 0)
    next_sequence, sequence_failure := sqlite.column_i64(statement, 1)
    closed, closed_failure := sqlite.column_i64(statement, 2)
    failure := version_failure
    if store_sqlite_error_is_clear(failure) {
        failure = sequence_failure
    }
    if store_sqlite_error_is_clear(failure) {
        failure = closed_failure
    }
    if store_sqlite_error_is_clear(failure) &&
       (version != i64(recording.RECORDING_FORMAT_VERSION) ||
        next_sequence < 1 ||
        next_sequence > i64(recording.RECORDING_MAX_ACTIONS + 1) ||
        (closed != 0 && closed != 1)) {
        failure = sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    if !store_sqlite_error_is_clear(failure) {
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    return {
        action_count = int(next_sequence - 1),
        found = true,
        closed = closed == 1,
    }
}

// Read each BLOB into fixed storage before decoding or stepping SQLite again.
store_recording_journal_read_actions :: proc(
    store: ^Store,
    take_generation: u64,
    destination: []recording.Recording_Action,
    expected_count: int) -> User_Recording_Journal_Read_Result {
    statement: sqlite.Statement
    failure := store_recording_journal_prepare(
        store, &statement, USER_RECORDING_JOURNAL_READ_ACTIONS_SQL)
    if !store_sqlite_error_is_clear(failure) {
        return {
            failure = store_recording_journal_error(.Read, failure),
        }
    }
    failure = sqlite.statement_bind_i64(&statement, 1, i64(take_generation))
    count := 0
    for store_sqlite_error_is_clear(failure) {
        status, step_failure := sqlite.statement_step(&statement)
        failure = step_failure
        if status == .Done {
            break
        }
        if status != .Row || count >= len(destination) {
            failure = sqlite.sqlite_make_validation_error(.Step, .Capacity)
            break
        }
        failure = store_recording_journal_decode_row(&statement, &destination[count])
        count += 1 if store_sqlite_error_is_clear(failure) else 0
    }
    failure = store_recording_journal_finalize(&statement, failure)
    return store_recording_journal_read_result(
        count, expected_count, destination, failure)
}

// Validate the ordered decoded actions before exposing them to the caller.
store_recording_journal_read_result :: proc(
    count: int,
    expected_count: int,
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

// Copy one row's sequence and BLOB before validating its format version.
store_recording_journal_decode_row :: proc(
    statement: ^sqlite.Statement,
    action: ^recording.Recording_Action) -> sqlite.Error {
    sequence, sequence_failure := sqlite.column_i64(statement, 0)
    version, version_failure := sqlite.column_i64(statement, 1)
    encoded: [USER_RECORDING_ACTION_BYTES]u8
    byte_count, blob_failure := sqlite.column_blob_copy(
        statement, 2, encoded[:])
    if !store_sqlite_error_is_clear(sequence_failure) ||
       !store_sqlite_error_is_clear(version_failure) ||
       !store_sqlite_error_is_clear(blob_failure) ||
       version != i64(recording.RECORDING_FORMAT_VERSION) ||
       byte_count != USER_RECORDING_ACTION_BYTES {
        return sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    decoded, valid := recording.recording_action_decode(encoded[:])
    if !valid || decoded.sequence != u64(sequence) {
        return sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    action^ = decoded
    return {}
}

// Prepare one static journal query without retaining SQLite row storage.
store_recording_journal_prepare :: proc(
    store: ^Store, statement: ^sqlite.Statement, sql: string) -> sqlite.Error {
    return sqlite.statement_prepare_text(&store^.connection, statement, sql)
}

// Execute one write, finalize it, and preserve the first SQLite failure.
store_recording_journal_finish_write :: proc(
    statement: ^sqlite.Statement, failure: sqlite.Error) -> Store_Error {
    return store_recording_journal_error(
        .Write, store_recording_journal_finish_write_sqlite(statement, failure))
}

// Step one prepared write to Done and finalize on all paths.
store_recording_journal_finish_write_sqlite :: proc(
    statement: ^sqlite.Statement, failure: sqlite.Error) -> sqlite.Error {
    result := failure
    if store_sqlite_error_is_clear(result) {
        status, step_failure := sqlite.statement_step(statement)
        result = step_failure
        if store_sqlite_error_is_clear(result) && status != .Done {
            result = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
        }
    }
    return store_recording_journal_finalize(statement, result)
}

// Finalize a statement while preserving the original operation error.
store_recording_journal_finalize :: proc(
    statement: ^sqlite.Statement, failure: sqlite.Error) -> sqlite.Error {
    if statement == nil || statement^.handle == nil {
        return failure
    }
    finalize_failure := sqlite.statement_finalize(statement)
    return failure if !store_sqlite_error_is_clear(failure) else finalize_failure
}

// Map a SQLite result to one explicit userdata journal failure.
store_recording_journal_error :: proc(
    kind: Store_Error_Kind, failure: sqlite.Error) -> Store_Error {
    if store_sqlite_error_is_clear(failure) {
        return {}
    }
    return {
        kind = kind,
        sqlite_error = failure,
    }
}

// Retain a validation or storage error on its immutable worker task.
store_recording_journal_task_failure :: proc(
    task: ^User_Recording_Journal_Task,
    kind: Store_Error_Kind,
    sqlite_failure: sqlite.Error = {}) -> Store_Error {
    failure: Store_Error = {
        kind = kind,
        sqlite_error = sqlite_failure,
    }
    if task != nil {
        task^.failure = failure
    }
    return failure
}

// Verify unused request bytes are zero for non-append operations.
store_recording_journal_bytes_are_zero :: proc(bytes: []u8) -> bool {
    for value in bytes {
        if value != 0 {
            return false
        }
    }
    return true
}

// Require non-save requests to leave name storage unused.
store_recording_journal_name_is_zero :: proc(
    task: User_Recording_Journal_Task) -> bool {
    task_copy := task
    return task.name_length == 0 &&
        store_recording_journal_bytes_are_zero(task_copy.name[:])
}

// Validate a copied save name and its zero-filled unused storage.
store_recording_journal_name_is_valid :: proc(
    task: User_Recording_Journal_Task) -> bool {
    task_copy := task
    length := int(task.name_length)
    if length == 0 || length > USER_RECORDING_NAME_MAX_BYTES ||
       !recording.recording_name_is_valid(string(task_copy.name[:length])) {
        return false
    }
    return store_recording_journal_bytes_are_zero(task_copy.name[length:])
}
