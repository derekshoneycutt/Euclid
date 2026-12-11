package userdata

import sqlite "../../sqlite"
import recording "../../animation/recording"
import collections "../../collections"
import uuid "core:encoding/uuid"

// User_Recording_Definition_Result owns the validated durable definition metadata.
User_Recording_Definition_Result :: struct {
    action_count: int,
    found: bool,
    failure: Store_Error,
}

User_Recording_Collection_Lookup_Result :: struct {
    collection_id: uuid.Identifier,
    found: bool,
    is_read_only: bool,
    failure: Store_Error,
}

User_Recording_Collection_Save_Result :: struct {
    destination_id: uuid.Identifier,
    recording_id: uuid.Identifier,
    entry_id: uuid.Identifier,
    action_count: int,
    failure: Store_Error,
}

User_Recording_Read_Step_Result :: struct {
    statement: ^sqlite.Statement,
    status: sqlite.Step_Status,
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
    if task^.recording_id != {} {
        result := store_user_recording_read_by_id(
            store, task^.recording_id, task^.actions[:])
        task^.action_count = result.action_count
        task^.found = result.found
        task^.failure = result.failure
        return task^.failure
    }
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
       (task^.recording_id == {} &&
        (task^.name_length == 0 ||
         task^.name_length > USER_RECORDING_NAME_MAX_BYTES)) {
        return false
    }
    if task^.recording_id != {} {
        return task^.recording_selection_id != {}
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

// Resolve an exact Collection name occurrence in persisted collection order.
store_user_recording_collection_lookup :: proc(
    store: ^Store, name: string,
    occurrence: int) -> User_Recording_Collection_Lookup_Result {
    if store == nil || store^.status == .Closed ||
       store^.status == .Unusable ||
       !collections.collection_name_bytes_are_valid(
            transmute([]u8)name, len(name)) ||
       occurrence <= 0 {
        return {
            failure = {
                kind = .Invalid_Batch,
            },
        }
    }
    return store_user_recording_collection_lookup_execute(store, name, occurrence)
}

// Execute one validated Collection name lookup and exact row check.
store_user_recording_collection_lookup_execute :: proc(
    store: ^Store, name: string,
    occurrence: int) -> User_Recording_Collection_Lookup_Result {
    statement := &store^.read_collection_by_name
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_i64(statement, 2, i64(occurrence - 1))
    }
    if !store_sqlite_error_is_clear(failure) {
        reset := store_reset_preserving(statement, failure)
        return {
            failure = {
                kind = .Read,
                sqlite_error = reset,
            },
        }
    }
    status, step_failure := sqlite.statement_step(statement)
    if !store_sqlite_error_is_clear(step_failure) {
        reset := store_reset_preserving(statement, step_failure)
        return {
            failure = {
                kind = .Read,
                sqlite_error = reset,
            },
        }
    }
    if status == .Done {
        reset := sqlite.statement_reset(statement)
        return {
            failure = {
                kind = .Not_Found,
                sqlite_error = reset,
            },
        }
    }
    return store_user_recording_collection_lookup_row(statement)
}

// Decode and fully consume one exact Collection lookup row.
store_user_recording_collection_lookup_row :: proc(
    statement: ^sqlite.Statement) -> User_Recording_Collection_Lookup_Result {
    id_result := store_read_uuid(statement, 0)
    read_only, read_only_failure := sqlite.column_i64(statement, 1)
    failure := id_result.failure
    if store_sqlite_error_is_clear(failure) {
        failure = read_only_failure
    }
    if store_sqlite_error_is_clear(failure) &&
       (read_only != 0 && read_only != 1) {
        failure = sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    if store_sqlite_error_is_clear(failure) {
        status, step_failure := sqlite.statement_step(statement)
        failure = step_failure
        if store_sqlite_error_is_clear(failure) && status != .Done {
            failure = sqlite.sqlite_make_validation_error(.Step, .Invalid_State)
        }
    }
    reset := store_reset_preserving(statement, failure)
    if !store_sqlite_error_is_clear(reset) {
        return {
            failure = {
                kind = .Read,
                sqlite_error = reset,
            },
        }
    }
    return {
        collection_id = id_result.value,
        found = true,
        is_read_only = read_only == 1,
    }
}

// Resolve one UUID-pinned Collection and reject missing or read-only destinations.
store_user_recording_collection_resolve_id :: proc(
    store: ^Store,
    collection_id: uuid.Identifier) -> User_Recording_Collection_Lookup_Result {
    if store == nil || collection_id == {} {
        return {
            failure = {
                kind = .Not_Found,
            },
        }
    }
    return store_user_recording_collection_resolve_id_execute(store, collection_id)
}

// Execute one validated Collection UUID lookup.
store_user_recording_collection_resolve_id_execute :: proc(
    store: ^Store,
    collection_id: uuid.Identifier) -> User_Recording_Collection_Lookup_Result {
    statement := &store^.read_collection_by_id
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := collection_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
    }
    status: sqlite.Step_Status
    step_failure: sqlite.Error
    if store_sqlite_error_is_clear(failure) {
        status, step_failure = sqlite.statement_step(statement)
        failure = step_failure
    }
    if !store_sqlite_error_is_clear(failure) {
        reset := store_reset_preserving(statement, failure)
        return {
            failure = {
                kind = .Read,
                sqlite_error = reset,
            },
        }
    }
    if status == .Done {
        _ = sqlite.statement_reset(statement)
        return {
            failure = {
                kind = .Not_Found,
            },
        }
    }
    return store_user_recording_collection_resolve_id_row(statement, collection_id)
}

// Decode a resolved Collection row and distinguish read-only ownership.
store_user_recording_collection_resolve_id_row :: proc(
    statement: ^sqlite.Statement,
    collection_id: uuid.Identifier) -> User_Recording_Collection_Lookup_Result {
    read_only, failure := sqlite.column_i64(statement, 0)
    if store_sqlite_error_is_clear(failure) &&
       read_only != 0 && read_only != 1 {
        failure = sqlite.sqlite_make_validation_error(.Column, .Invalid_State)
    }
    reset := store_reset_preserving(statement, failure)
    if !store_sqlite_error_is_clear(reset) {
        return {
            failure = {
                kind = .Read,
                sqlite_error = reset,
            },
        }
    }
    if read_only == 1 {
        return {
            collection_id = collection_id,
            found = true,
            is_read_only = true,
            failure = {
                kind = .Not_Writable,
            },
        }
    }
    return {
        collection_id = collection_id,
        found = true,
    }
}

// Save one finalized take to an exact Collection name in a single transaction.
store_user_recording_collection_save_by_name :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    collection_name: string) -> User_Recording_Collection_Save_Result {
    failure := store_user_recording_collection_save_preflight_name(
        store, take_generation, title, collection_name)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    actions, source_failure :=
        store_user_recording_load_source(store, take_generation)
    if !store_error_is_clear(source_failure) {
        return {
            failure = source_failure,
        }
    }
    defer delete(actions, context.temp_allocator)
    return store_user_recording_collection_save_by_name_transaction(
        store, take_generation, title, collection_name, actions)
}

// Save one finalized take to a UUID-pinned writable Collection.
store_user_recording_collection_save :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    destination_id: uuid.Identifier) -> User_Recording_Collection_Save_Result {
    failure := store_user_recording_collection_save_preflight(
        store, take_generation, title, destination_id)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    actions, source_failure :=
        store_user_recording_load_source(store, take_generation)
    if !store_error_is_clear(source_failure) {
        return {
            failure = source_failure,
        }
    }
    defer delete(actions, context.temp_allocator)
    return store_user_recording_collection_save_transaction(
        store, take_generation, title, destination_id, actions)
}

// Validate save inputs and the store write boundary before loading TEMP actions.
store_user_recording_collection_save_preflight :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    destination_id: uuid.Identifier) -> Store_Error {
    if store == nil || (store^.status != .Ready) ||
       take_generation == 0 || destination_id == {} ||
       !recording.recording_name_is_valid(title) {
        kind := Store_Error_Kind.Invalid_Recording
        if store == nil || store^.status == .Closed ||
           store^.status == .Unusable {
            kind = .Closed
        } else if store^.status == .Read_Only {
            kind = .Not_Writable
        } else if destination_id == {} {
            kind = .Not_Found
        }
        return {
            kind = kind,
        }
    }
    return {}
}

// Validate name-save inputs before TEMP action loading and transaction admission.
store_user_recording_collection_save_preflight_name :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    collection_name: string) -> Store_Error {
    if store == nil || store^.status != .Ready ||
       take_generation == 0 ||
       !recording.recording_name_is_valid(title) ||
       !collections.collection_name_bytes_are_valid(
            transmute([]u8)collection_name, len(collection_name)) {
        kind := Store_Error_Kind.Invalid_Recording
        if store == nil || store^.status == .Closed ||
           store^.status == .Unusable {
            kind = .Closed
        } else if store^.status == .Read_Only {
            kind = .Not_Writable
        } else if len(collection_name) == 0 {
            kind = .Invalid_Batch
        }
        return {
            kind = kind,
        }
    }
    return {}
}

// Resolve and save by exact name while holding the destination write transaction.
store_user_recording_collection_save_by_name_transaction :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    collection_name: string,
    actions: []recording.Recording_Action) -> User_Recording_Collection_Save_Result {
    failure := store_user_recording_begin(store)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    lookup := store_user_recording_collection_lookup(
        store, collection_name, 1)
    if !store_error_is_clear(lookup.failure) {
        rollback := store_user_recording_rollback(store, lookup.failure)
        return {
            failure = rollback,
        }
    }
    if lookup.is_read_only {
        failure = {
            kind = .Not_Writable,
        }
        rollback := store_user_recording_rollback(store, failure)
        return {
            failure = rollback,
        }
    }
    return store_user_recording_collection_save_after_destination(
        store, take_generation, title, lookup.collection_id, actions)
}

// Commit a Collection definition, actions, and root placement transactionally.
store_user_recording_collection_save_transaction :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    destination_id: uuid.Identifier,
    actions: []recording.Recording_Action) -> User_Recording_Collection_Save_Result {
    failure := store_user_recording_begin(store)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    destination := store_user_recording_collection_resolve_id(
        store, destination_id)
    if !store_error_is_clear(destination.failure) {
        rollback := store_user_recording_rollback(store, destination.failure)
        return {
            failure = rollback,
        }
    }
    return store_user_recording_collection_save_after_destination(
        store, take_generation, title, destination_id, actions)
}

// Insert a fresh definition, ordered actions, and root placement inside the caller transaction.
store_user_recording_collection_save_after_destination :: proc(
    store: ^Store,
    take_generation: u64,
    title: string,
    destination_id: uuid.Identifier,
    actions: []recording.Recording_Action) -> User_Recording_Collection_Save_Result {
    recording_id, entry_id := store_user_recording_fresh_ids(
        store, take_generation, title)
    failure := store_user_recording_insert_collection_definition(
        store, recording_id, title, len(actions))
    if store_error_is_clear(failure) {
        failure = store_user_recording_insert_collection_actions(
            store, recording_id, actions)
    }
    sibling_order, order_failure :=
        store_user_recording_collection_root_order(store, destination_id)
    if store_error_is_clear(failure) {
        failure = order_failure
    }
    if store_error_is_clear(failure) {
        failure = store_user_recording_insert_collection_placement(
            store, entry_id, destination_id, sibling_order, recording_id)
    }
    if !store_error_is_clear(failure) {
        rollback := store_user_recording_rollback(store, failure)
        return {
            failure = rollback,
        }
    }
    failure = store_user_recording_commit(store)
    return {
        destination_id = destination_id,
        recording_id = recording_id,
        entry_id = entry_id,
        action_count = len(actions),
        failure = failure,
    }
}

// Generate distinct 16-byte IDs for one fresh take and root placement.
store_user_recording_fresh_ids :: proc(
    store: ^Store,
    take_generation: u64,
    title: string) -> (uuid.Identifier, uuid.Identifier) {
    store^.recording_id_sequence += 1
    store^.entry_id_sequence += 1
    recording_id := store_user_recording_identity(
        take_generation, store^.recording_id_sequence, title, 0x51)
    entry_id := store_user_recording_identity(
        take_generation, store^.entry_id_sequence, title, 0xe1)
    if recording_id == {} {
        recording_id[0] = 1
    }
    if entry_id == {} {
        entry_id[0] = 2
    }
    return recording_id, entry_id
}

// Build a stable per-request UUID-shaped value across title and generation data.
store_user_recording_identity :: proc(
    take_generation, sequence: u64,
    title: string,
    domain: u8) -> uuid.Identifier {
    hash: u64 = 1469598103934665603
    for byte in transmute([]u8)title {
        hash = hash * 1099511628211 + u64(byte)
    }
    hash = hash * 1099511628211 + take_generation
    hash = hash * 1099511628211 + sequence
    result: uuid.Identifier
    result[0] = domain
    for index in 1..<8 {
        result[index] = u8((hash >> u64(index * 8)) & 0xff)
    }
    for index in 8..<16 {
        shift := u64((index - 8) * 8)
        result[index] = u8((hash >> shift) & 0xff)
    }
    return result
}

// Insert one UUID-keyed Collection recording definition.
store_user_recording_insert_collection_definition :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    title: string,
    action_count: int) -> Store_Error {
    statement := &store^.user_collection_recording_insert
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

// Insert the complete ordered action stream for one Collection definition.
store_user_recording_insert_collection_actions :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    actions: []recording.Recording_Action) -> Store_Error {
    for action in actions {
        failure := store_user_recording_insert_action(
            store, recording_id, action)
        if !store_error_is_clear(failure) {
            return failure
        }
    }
    return {}
}

// Resolve the next root sibling order for one destination Collection.
store_user_recording_collection_root_order :: proc(
    store: ^Store,
    destination_id: uuid.Identifier) -> (i64, Store_Error) {
    statement := &store^.read_collection_root_next_order
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := destination_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
    }
    if !store_sqlite_error_is_clear(failure) {
        reset := store_reset_preserving(statement, failure)
        return 0, {
            kind = .Read,
            sqlite_error = reset,
        }
    }
    status, step_failure := sqlite.statement_step(statement)
    failure = step_failure
    if !store_sqlite_error_is_clear(failure) {
        reset := store_reset_preserving(statement, failure)
        return 0, {
            kind = .Read,
            sqlite_error = reset,
        }
    }
    if status != .Row {
        reset := sqlite.statement_reset(statement)
        return 0, {
            kind = .Invalid_Schema,
            sqlite_error = reset,
        }
    }
    order, order_error := sqlite.column_i64(statement, 0)
    failure = order_error
    if store_sqlite_error_is_clear(failure) && order < 0 {
        failure = sqlite.sqlite_make_validation_error(.Column, .Range)
    }
    reset := store_reset_preserving(statement, failure)
    if !store_sqlite_error_is_clear(reset) {
        return 0, {
            kind = .Read,
            sqlite_error = reset,
        }
    }
    return order, {}
}

// Insert one root recorded placement with no installed-animation target.
store_user_recording_insert_collection_placement :: proc(
    store: ^Store,
    entry_id: uuid.Identifier,
    destination_id: uuid.Identifier,
    sibling_order: i64,
    recording_id: uuid.Identifier) -> Store_Error {
    statement := &store^.insert_collection_entry
    value: collections.Entry = {
        id = entry_id,
        collection_id = destination_id,
        parent_entry_id = {},
        sibling_order = sibling_order,
        kind = .Recording,
        recording_id = recording_id,
    }
    failure := store_bind_collection_entry_identity(
        statement, &value, sqlite.statement_reset(statement))
    failure = store_bind_collection_entry_values(
        statement, &value, failure)
    if store_sqlite_error_is_clear(failure) {
        _, failure = sqlite.statement_step(statement)
    }
    failure = store_reset_preserving(statement, failure)
    return store_recording_journal_error(.Write, failure)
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

// Resolve and copy one Collection recording by durable UUID.
store_user_recording_read_by_id :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    failure := store_user_exercise_read_preflight(store)
    if !store_error_is_clear(failure) {
        return {
            failure = failure,
        }
    }
    if recording_id == {} {
        return {
            failure = {
                kind = .Invalid_Recording,
            },
        }
    }
    return store_user_recording_read_by_id_execute(store, recording_id, destination)
}

// Execute a prevalidated UUID recording read and copy its action stream.
store_user_recording_read_by_id_execute :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    step := store_user_recording_read_by_id_step(store, recording_id)
    if !store_error_is_clear(step.failure) {
        return {
            failure = step.failure,
        }
    }
    if step.status == .Done {
        reset := store_reset_preserving(step.statement, {})
        kind := Store_Error_Kind.Recording_Not_Found
        return {
            failure = {
                kind = kind,
                sqlite_error = reset,
            },
        }
    }
    count, definition_failure :=
        store_user_recording_read_by_id_definition(step.statement)
    if !store_error_is_clear(definition_failure) {
        return {
            failure = definition_failure,
        }
    }
    if count > len(destination) {
        return {
            failure = store_recording_journal_error(.Read,
                sqlite.sqlite_make_validation_error(.Step, .Capacity)),
        }
    }
    result := store_user_recording_read_actions_by_id(
        store, recording_id, count, destination)
    if store_error_is_clear(result.failure) {
        result.found = true
    }
    return result
}

// Bind and step one UUID definition query while retaining its prepared statement.
store_user_recording_read_by_id_step :: proc(
    store: ^Store,
    recording_id: uuid.Identifier) -> User_Recording_Read_Step_Result {
    statement := &store^.user_recording_by_id
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := recording_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
    }
    if !store_sqlite_error_is_clear(failure) {
        reset := store_reset_preserving(statement, failure)
        return {
            statement = statement,
            status = .Failed,
            failure = store_recording_journal_error(.Read, reset),
        }
    }
    status, step_failure := sqlite.statement_step(statement)
    if !store_sqlite_error_is_clear(step_failure) {
        reset := store_reset_preserving(statement, step_failure)
        return {
            statement = statement,
            status = .Failed,
            failure = store_recording_journal_error(.Read, reset),
        }
    }
    return {
        statement = statement,
        status = status,
    }
}

// Validate one Collection recording definition row and return its bounded count.
store_user_recording_read_by_id_definition :: proc(
    statement: ^sqlite.Statement) -> (int, Store_Error) {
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
    reset := store_reset_preserving(statement, failure)
    if !store_sqlite_error_is_clear(reset) {
        return 0, store_recording_journal_error(.Read, reset)
    }
    return int(count), {}
}

// Copy and validate one UUID-keyed action stream in sequence order.
store_user_recording_read_actions_by_id :: proc(
    store: ^Store,
    recording_id: uuid.Identifier,
    expected_count: int,
    destination: []recording.Recording_Action) -> User_Recording_Journal_Read_Result {
    statement := &store^.user_recording_action_rows_by_id
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        identifier := recording_id
        failure = sqlite.statement_bind_blob(statement, 1, identifier[:])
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
    recording_id := store_user_recording_terminal_identity(name)
    failure := store_user_recording_delete(store, name)
    if store_error_is_clear(failure) {
        failure = store_user_recording_insert_definition(
            store, recording_id, name, len(actions))
    }
    if store_error_is_clear(failure) {
        failure = store_user_terminal_recording_insert(
            store, name, recording_id)
    }
    for action in actions {
        if !store_error_is_clear(failure) {
            break
        }
        failure = store_user_recording_insert_action(
            store, recording_id, action)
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
    store: ^Store, recording_id: uuid.Identifier,
    title: string, action_count: int) -> Store_Error {
    statement := &store^.user_recording_insert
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

// Insert one encoded action row into the replacement transaction.
store_user_recording_insert_action :: proc(
    store: ^Store, recording_id: uuid.Identifier,
    action: recording.Recording_Action) -> Store_Error {
    statement := &store^.user_recording_action_insert
    encoded: [USER_RECORDING_ACTION_BYTES]u8
    if !recording.recording_action_encode(action, encoded[:]) {
        return {
            kind = .Invalid_Recording,
        }
    }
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
        failure = sqlite.statement_bind_blob(statement, 4, encoded[:])
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Bind one exact Terminal title to its UUID-keyed terminal definition.
store_user_terminal_recording_insert :: proc(
    store: ^Store, name: string,
    recording_id: uuid.Identifier) -> Store_Error {
    statement := &store^.user_terminal_recording_insert
    failure := sqlite.statement_reset(statement)
    if store_sqlite_error_is_clear(failure) {
        failure = sqlite.statement_bind_text(statement, 1, name)
    }
    if store_sqlite_error_is_clear(failure) {
        identifier := recording_id
        failure = sqlite.statement_bind_blob(statement, 2, identifier[:])
    }
    failure = store_user_recording_step_write(statement, failure)
    return store_recording_journal_error(.Write, failure)
}

// Derive a stable 16-byte identity for a Terminal exact-name replacement.
store_user_recording_terminal_identity :: proc(name: string) -> uuid.Identifier {
    hash: u64 = 1469598103934665603
    for byte in transmute([]u8)name {
        hash = hash * 1099511628211 + u64(byte)
    }
    result: uuid.Identifier
    for index in 0..<8 {
        result[index] = u8((hash >> u64(index * 8)) & 0xff)
    }
    for index in 8..<16 {
        shifted := (hash >> u64((index - 8) * 8)) & 0xff
        result[index] = u8(shifted) + u8(index)
    }
    if result == {} {
        result[0] = 1
    }
    return result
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
