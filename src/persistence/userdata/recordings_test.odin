#+test
package userdata

import recording "../../animation/recording"
import "core:os"
import "core:testing"

// Persist a named take and recover its copied actions after reopening the store.
@(test)
userdata_recording_save_survives_store_reopen :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    userdata_recordings_test_write_take(t, &store, 51, 101)
    save := userdata_recordings_test_save_task(4, 51, "Example")
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &save).kind,
        Store_Error_Kind.None)
    testing.expect_value(t, store_close(&store).kind, Store_Error_Kind.None)
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)

    userdata_recordings_test_expect_reopened_take(t, &store)
}

// Verify the durable read API and worker-load copy after reopening the store.
userdata_recordings_test_expect_reopened_take :: proc(t: ^testing.T, store: ^Store) {
    actions: [2]recording.Recording_Action
    read := store_user_recording_read(store, "Example", actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect(t, read.found)
    testing.expect_value(t, read.action_count, 1)
    testing.expect_value(t, actions[0].identities[0], 101)

    load := new(User_Recording_Load_Task, context.allocator)
    defer free(load, context.allocator)
    load^.request_id = 7
    load^.session_generation = 8
    load^.runtime_generation = 9
    load^.animation_generation = 10
    load^.name_length = u16(len("Example"))
    name := "Example"
    copy(load^.name[:], transmute([]u8)name)
    testing.expect_value(t,
        store_user_recording_load_task_execute(store, load).kind,
        Store_Error_Kind.None)
    testing.expect(t, load^.found)
    testing.expect_value(t, load^.action_count, 1)
    testing.expect_value(t, load^.actions[0].identities[0], 101)
}

// Verify one exact-name result contains the expected Point identity.
userdata_recordings_test_expect_saved_point :: proc(
    t: ^testing.T, store: ^Store, name: string, identity: u64) {
    actions: [2]recording.Recording_Action
    read := store_user_recording_read(store, name, actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect(t, read.found)
    testing.expect_value(t, actions[0].identities[0], identity)
}

// Keep names case-sensitive and preserve a previous save if replacement rolls back.
@(test)
userdata_recording_save_is_exact_and_transactional :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)
    userdata_recordings_test_write_take(t, &store, 52, 201)
    userdata_recordings_test_write_take(t, &store, 53, 202)
    upper := userdata_recordings_test_save_task(4, 52, "Case")
    lower := userdata_recordings_test_save_task(5, 53, "case")
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &upper).kind,
        Store_Error_Kind.None)
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &lower).kind,
        Store_Error_Kind.None)
    userdata_recordings_test_write_take(t, &store, 54, 302)
    trigger := "CREATE TRIGGER reject_recording_replacement "+
        "BEFORE INSERT ON user_recording_action "+
        "WHEN NEW.name = 'Case' BEGIN "+
        "SELECT RAISE(ABORT, 'recording replacement test'); END"
    testing.expect(t, store_sqlite_error_is_clear(store_exec(&store, trigger)))
    replacement := userdata_recordings_test_save_task(6, 54, "Case")
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &replacement).kind,
        Store_Error_Kind.Write)

    userdata_recordings_test_expect_saved_point(t, &store, "Case", 201)
    userdata_recordings_test_expect_saved_point(t, &store, "case", 202)
}

// Allow saved reads on read-only stores and reject writes after closure.
@(test)
userdata_recording_save_reports_read_only_and_closed_stores :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    userdata_recordings_test_write_take(t, &store, 55, 501)
    save := userdata_recordings_test_save_task(4, 55, "Readonly")
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &save).kind,
        Store_Error_Kind.None)
    testing.expect_value(t, store_close(&store).kind, Store_Error_Kind.None)
    testing.expect_value(t,
        store_open_internal(&store, fixture.path, false, true).kind,
        Store_Error_Kind.None)
    read_only_save := userdata_recordings_test_save_task(5, 56, "Readonly")
    testing.expect_value(t,
        store_recording_journal_task_execute(&store, &read_only_save).kind,
        Store_Error_Kind.Not_Writable)
    actions: [1]recording.Recording_Action
    read := store_user_recording_read(&store, "Readonly", actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect(t, read.found)
    testing.expect_value(t, actions[0].identities[0], 501)
    testing.expect_value(t, store_close(&store).kind, Store_Error_Kind.None)
    read = store_user_recording_read(&store, "Readonly", actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.Closed)
}

// Build and close one source take through the same TEMP-journal operations as the worker.
userdata_recordings_test_write_take :: proc(
    t: ^testing.T, store: ^Store, generation, identity: u64) {
    begin := userdata_recording_test_task(1, generation, .Begin)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &begin).kind,
        Store_Error_Kind.None)
    action := userdata_recording_test_point(1, identity)
    append := userdata_recording_test_append(2, generation, action)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &append).kind,
        Store_Error_Kind.None)
    close := userdata_recording_test_task(3, generation, .Close)
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &close).kind,
        Store_Error_Kind.None)
}

// Copy an exact bounded name into one immutable save worker request.
userdata_recordings_test_save_task :: proc(
    request_id, generation: u64, name: string) -> User_Recording_Journal_Task {
    task := userdata_recording_test_task(
        request_id, generation, .Save)
    task.name_length = u16(len(name))
    copy(task.name[:len(name)], transmute([]u8)name)
    return task
}
