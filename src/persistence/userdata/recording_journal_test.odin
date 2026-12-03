#+test
package userdata

import recording "../../animation/recording"
import sqlite "../../sqlite"
import "core:os"
import "core:testing"

// Keep ordered copied actions in TEMP rows and validate decoded local references.
@(test)
userdata_recording_journal_round_trips_ordered_actions_and_discards :: proc(
    t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)

    userdata_recording_journal_check_round_trip(t, &store)
}

// Verify order, close enforcement, cascade discard, and not-found readback.
userdata_recording_journal_check_round_trip :: proc(t: ^testing.T, store: ^Store) {
    begin := userdata_recording_test_task(1, 41, .Begin)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &begin).kind,
        Store_Error_Kind.None)
    point := userdata_recording_test_point(1, 11)
    line := userdata_recording_test_line(2, 21, 22, 23)
    point_task := userdata_recording_test_append(2, 41, point)
    line_task := userdata_recording_test_append(3, 41, line)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &point_task).kind,
        Store_Error_Kind.None)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &line_task).kind,
        Store_Error_Kind.None)

    actions: [4]recording.Recording_Action
    read := store_recording_journal_read(store, 41, actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect(t, read.found)
    testing.expect_value(t, read.action_count, 2)
    testing.expect_value(t, actions[0], point)
    testing.expect_value(t, actions[1], line)

    close := userdata_recording_test_task(4, 41, .Close)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &close).kind,
        Store_Error_Kind.None)
    testing.expect(t, !store_sqlite_error_is_clear(
        sqlite.connection_exec(&store^.connection,
            "INSERT INTO temp.animation_recording_action VALUES (41, 3, 1, zeroblob(88))")))
    discard := userdata_recording_test_task(5, 41, .Discard)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &discard).kind,
        Store_Error_Kind.None)
    read = store_recording_journal_read(store, 41, actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.Recording_Not_Found)
}

// Reject invalid action data and out-of-order writes without adding journal rows.
@(test)
userdata_recording_journal_rejects_invalid_and_out_of_order_actions :: proc(
    t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)

    begin := userdata_recording_test_task(1, 42, .Begin)
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &begin).kind,
        Store_Error_Kind.None)
    wrong_order := userdata_recording_test_append(
        2, 42, userdata_recording_test_point(2, 20))
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &wrong_order).kind,
        Store_Error_Kind.Write)
    testing.expect_value(t,
        wrong_order.failure.kind, Store_Error_Kind.Write)

    malformed := userdata_recording_test_append(
        3, 42, userdata_recording_test_point(1, 21))
    malformed.action_bytes[84] = 1
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &malformed).kind,
        Store_Error_Kind.Invalid_Recording)
    actions: [2]recording.Recording_Action
    read := store_recording_journal_read(&store, 42, actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect_value(t, read.action_count, 0)
}

// Reject truncated result buffers and malformed persisted BLOB rows explicitly.
@(test)
userdata_recording_journal_read_rejects_capacity_and_corrupt_payload :: proc(
    t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)

    userdata_recording_journal_check_capacity_and_corruption(t, &store)
}

// Verify bounded reads and reject persisted payloads that fail action decoding.
userdata_recording_journal_check_capacity_and_corruption :: proc(
    t: ^testing.T, store: ^Store) {
    begin := userdata_recording_test_task(1, 43, .Begin)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &begin).kind,
        Store_Error_Kind.None)
    for sequence in 1..=2 {
        sequence_value := u64(sequence)
        action := userdata_recording_test_point(
            sequence_value, u64(30 + sequence))
        task := userdata_recording_test_append(
            sequence_value + 1, 43, action)
        testing.expect_value(t,
            store_recording_journal_task_execute(store, &task).kind,
            Store_Error_Kind.None)
    }
    too_small: [1]recording.Recording_Action
    capacity_result := store_recording_journal_read(store, 43, too_small[:])
    testing.expect_value(t,
        capacity_result.failure.sqlite_error.validation,
        sqlite.Validation_Error.Capacity)
    testing.expect_value(t, capacity_result.action_count, 0)

    testing.expect(t, store_sqlite_error_is_clear(sqlite.connection_exec(
        &store^.connection,
        "UPDATE temp.animation_recording_action SET payload = zeroblob(88) WHERE sequence = 1")))
    actions: [4]recording.Recording_Action
    corrupt_result := store_recording_journal_read(store, 43, actions[:])
    testing.expect_value(t,
        corrupt_result.failure.kind, Store_Error_Kind.Read)
}

// Build one generation-qualified operation with a zeroed unused payload.
userdata_recording_test_task :: proc(
    request_id, take_generation: u64,
    operation: User_Recording_Journal_Operation) -> User_Recording_Journal_Task {
    return {
        request_id = request_id,
        take_generation = take_generation,
        operation = operation,
        format_version = recording.RECORDING_FORMAT_VERSION,
    }
}

// Build one valid point for journal codec and reference tests.
userdata_recording_test_point :: proc(
    sequence, identity: u64) -> recording.Recording_Action {
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = sequence,
        identity = identity,
        position = {0.25, 0.5, 0},
        duration = 1,
        brush = 5,
        color_packed = 0xff102030,
    }
}

// Build one line introducing a host and its two defining-point identities.
userdata_recording_test_line :: proc(
    sequence, identity: u64,
    first_identity, second_identity: u64) -> recording.Recording_Action {
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Line,
        sequence = sequence,
        identity = identity,
        first_identity = first_identity,
        second_identity = second_identity,
        position = {0.1, 0.2, 0},
        second_position = {0.8, 0.2, 0},
        duration = 2,
        brush = 3,
        color_packed = 0xffabcdef,
    }
}

// Encode one valid action into the immutable userdata worker request.
userdata_recording_test_append :: proc(
    request_id, take_generation: u64,
    action: recording.Recording_Action) -> User_Recording_Journal_Task {
    task := userdata_recording_test_task(
        request_id, take_generation, .Append)
    task.sequence = action.sequence
    _ = recording.recording_action_encode(action, task.action_bytes[:])
    return task
}
