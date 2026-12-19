#+test
package userdata

import recording "../../animation/recording"
import collections "../../collections"
import "core:os"
import "core:testing"
import uuid "core:encoding/uuid"
import buildermodel "../../animation/builder"

User_Recording_Save_Reopen_Request :: struct {
    recording_id: uuid.Identifier,
    actions: [2]recording.Recording_Action,
}

// Commit compact Builder save refs in the same user-data transaction.
@(test)
userdata_builder_recording_save_ref_commits_actions :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t,
        store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)
    actions: [2]buildermodel.Compact_Recorded_Action = {
        {
            kind = recording.Action_Kind.Clear,
        },
        {
            kind = recording.Action_Kind.Point,
            identity_count = 1,
            identities = {1, 0, 0},
            first_position = {0.25, 0.35, 0},
            duration = 5.5,
            brush = 5,
            color_packed = 0xff123456,
        },
    }
    recording_id: uuid.Identifier = {
        0x81, 0, 0, 0, 0, 0, 0x40,
        0, 0, 0, 0, 0, 0, 0, 0, 0,
    }
    ref: buildermodel.Builder_Recording_Save_Ref = {
        recording_id = recording_id,
        memory_generation = 7,
        required_through_revision = 9,
        title_length = u16(len("Builder Take")),
        actions = actions[:],
    }
    title := "Builder Take"
    copy(ref.title[:len(title)], transmute([]u8)title)
    result := store_commit_user_data_with_recording_saves(
        &store, {}, []collections.Mutation{},
        []buildermodel.Builder_Recording_Save_Ref{ref})
    testing.expect_value(t, result.outcome, Commit_Outcome.Committed)
    read_actions: [2]recording.Recording_Action
    read := store_user_recording_read_by_id(&store, recording_id, read_actions[:])
    testing.expect(t, store_error_is_clear(read.failure))
    testing.expect_value(t, read.action_count, 2)
    testing.expect_value(t, read_actions[0].kind, recording.Action_Kind.Clear)
    testing.expect_value(t, read_actions[1].kind, recording.Action_Kind.Point)
}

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

// Preserve same-title UUID definitions and mixed stock/recorded parent links.
@(test)
userdata_recording_collection_definitions_round_trip :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    snapshot := new(collections.Set, context.allocator)
    defer userdata_test_free_collection_set(snapshot)
    testing.expect(t, collections.initialize(snapshot))

    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    defer store_close(&store)
    mutation, failure := collections.make_collection_create_mutation(
        snapshot, userdata_test_id(91), "Recordings")
    testing.expect_value(t, failure, collections.Policy_Error.None)
    testing.expect_value(t, store_commit_user_data(
        &store, {}, []collections.Mutation{mutation}).outcome,
        Commit_Outcome.Committed)
    testing.expect_value(t,
        store_load_collections(&store, snapshot).kind, Store_Error_Kind.None)

    userdata_recording_test_insert_definitions(t, &store)
    collection_id := userdata_test_id(91)
    userdata_recording_test_append_mixed_entries(
        t, snapshot, collection_id)
    testing.expect_value(t,
        store_replace_collections(&store, snapshot).kind, Store_Error_Kind.None)
    testing.expect_value(t,
        collections.validate(snapshot), collections.Validation_Error.None)

    testing.expect_value(t, store_close(&store).kind, Store_Error_Kind.None)
    testing.expect_value(t, store_open(&store, fixture.path).kind, Store_Error_Kind.None)
    testing.expect_value(t,
        store_load_collections(&store, snapshot).kind, Store_Error_Kind.None)
    testing.expect_value(t, snapshot.entry_count, 4)
    userdata_recording_test_favorite_lifetime(t, &store, snapshot, collection_id)
}

// Durable replay keeps a definition through a Favorites-only lifetime and reclaims it last.
userdata_recording_test_favorite_lifetime :: proc(
    t: ^testing.T, store: ^Store, snapshot: ^collections.Set,
    collection_id: uuid.Identifier) {
    testing.expect_value(t,
        collections.validate(snapshot), collections.Validation_Error.None)
    id := userdata_test_id(66)
    favorites := collections.FAVORITES_COLLECTION_ID
    favorite_id := userdata_test_id(205)
    add, policy := collections.make_collection_recording_add_mutation(
        snapshot, favorites, favorite_id, id, "Favorite alias")
    testing.expect_value(t, policy, collections.Policy_Error.None)
    original, _ := collections.collection_recording_identity(snapshot, collection_id, id)
    remove, _ := collections.make_collection_recording_remove_mutation(snapshot, original)
    testing.expect_value(t, store_commit_user_data(store, {},
        []collections.Mutation{add, remove}).outcome, Commit_Outcome.Committed)
    testing.expect_value(t, store_load_collections(store, snapshot).kind,
        Store_Error_Kind.None)
    favorite, found := collections.placement_resolve(snapshot, add.placement)
    if !testing.expect_value(t, found, collections.Policy_Error.None) {
        return
    }
    testing.expect_value(t, string(favorite.custom_name), "Favorite alias")
    testing.expect_value(t, string(favorite.canonical_name), "Same")
    testing.expect_value(t, store_commit_user_data(store, {}, []collections.Mutation{{
        kind = .Remove_Favorite,
        entry_id = favorite_id,
        placement = add.placement,
        recording_id = id,
    }}).outcome, Commit_Outcome.Committed)
    count, failure := store_read_integer_query(&store^.connection,
        "SELECT COUNT(*) FROM user_recording WHERE scope='collection'")
    testing.expect(t, store_sqlite_error_is_clear(failure))
    testing.expect_value(t, count, i64(1))
}

// Insert two same-title collection definitions and their fixed action payloads.
userdata_recording_test_insert_definitions :: proc(t: ^testing.T, store: ^Store) {
    testing.expect(t, store_sqlite_error_is_clear(store_exec(
        store, "INSERT INTO user_recording "+
        "(recording_id,title,scope,format_version,action_count) VALUES "+
        "(X'00000000000000000000000000000041','Same','collection',2,1)")))
    testing.expect(t, store_sqlite_error_is_clear(store_exec(
        store, "INSERT INTO user_recording "+
        "(recording_id,title,scope,format_version,action_count) VALUES "+
        "(X'00000000000000000000000000000042','Same','collection',2,1)")))
    testing.expect(t, store_sqlite_error_is_clear(store_exec(
        store, "INSERT INTO user_recording_action "+
        "(recording_id,sequence,format_version,payload) VALUES "+
        "(X'00000000000000000000000000000041',1,2,zeroblob(512))")))
    testing.expect(t, store_sqlite_error_is_clear(store_exec(
        store, "INSERT INTO user_recording_action "+
        "(recording_id,sequence,format_version,payload) VALUES "+
        "(X'00000000000000000000000000000042',1,2,zeroblob(512))")))
}

// Add mixed stock and recorded placements through one Collection snapshot.
userdata_recording_test_append_mixed_entries :: proc(
    t: ^testing.T,
    snapshot: ^collections.Set,
    collection_id: uuid.Identifier) {
    stock_root := userdata_test_id(201)
    recording_root := userdata_test_id(202)
    title := "Same"
    testing.expect_value(t, collections.append_entry(snapshot, {
        id = stock_root,
        collection_id = collection_id,
        sibling_order = 0,
        kind = .Animation,
        animation_id = userdata_test_id(45),
    }), collections.Policy_Error.None)
    testing.expect_value(t, collections.append_entry(snapshot, {
        id = recording_root,
        collection_id = collection_id,
        sibling_order = 1,
        kind = .Recording,
        recording_id = userdata_test_id(65),
        canonical_name = transmute([]u8)title,
        canonical_name_length = 4,
    }), collections.Policy_Error.None)
    testing.expect_value(t, collections.append_entry(snapshot, {
        id = userdata_test_id(203),
        collection_id = collection_id,
        parent_entry_id = stock_root,
        sibling_order = 0,
        kind = .Recording,
        recording_id = userdata_test_id(66),
        canonical_name = transmute([]u8)title,
        canonical_name_length = 4,
    }), collections.Policy_Error.None)
    testing.expect_value(t, collections.append_entry(snapshot, {
        id = userdata_test_id(204),
        collection_id = collection_id,
        parent_entry_id = recording_root,
        sibling_order = 0,
        kind = .Animation,
        animation_id = userdata_test_id(46),
    }), collections.Policy_Error.None)
}

// Resolve exact duplicate names in persisted order and pin UUID destinations.
@(test)
userdata_recording_collection_lookup_order_occurrence_and_read_only :: proc(
    t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    snapshot := new(collections.Set, context.allocator)
    defer userdata_test_free_collection_set(snapshot)
    testing.expect(t, collections.initialize(snapshot))
    first, _ := collections.make_collection_create_mutation(
        snapshot, userdata_test_id(91), "Same")
    second, _ := collections.make_collection_create_mutation(
        snapshot, userdata_test_id(92), "Same")
    _ = collections.apply_mutation(snapshot, first)
    _ = collections.apply_mutation(snapshot, second)
    snapshot.collections[1].is_read_only = true
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind,
        Store_Error_Kind.None)
    defer store_close(&store)
    testing.expect_value(t, store_replace_collections(
        &store, snapshot).kind, Store_Error_Kind.None)

    first_lookup := store_user_recording_collection_lookup(&store, "Same", 1)
    testing.expect(t, first_lookup.found)
    testing.expect(t, first_lookup.is_read_only)
    testing.expect_value(t, first_lookup.collection_id, userdata_test_id(91))
    second_lookup := store_user_recording_collection_lookup(&store, "Same", 2)
    testing.expect(t, second_lookup.found)
    testing.expect(t, !second_lookup.is_read_only)
    testing.expect_value(t, second_lookup.collection_id, userdata_test_id(92))
    missing := store_user_recording_collection_lookup(&store, "Same", 3)
    testing.expect_value(t, missing.failure.kind, Store_Error_Kind.Not_Found)
    invalid := store_user_recording_collection_lookup(&store, "Same", 0)
    testing.expect_value(t, invalid.failure.kind, Store_Error_Kind.Invalid_Batch)
}

// Save by UUID and name, reopen, and reject mid-write placement insertion.
@(test)
userdata_recording_collection_save_reopens_and_rolls_back :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    snapshot := new(collections.Set, context.allocator)
    defer userdata_test_free_collection_set(snapshot)
    testing.expect(t, collections.initialize(snapshot))
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind,
        Store_Error_Kind.None)
    result, actions := userdata_recording_save_test_seed(t, &store, snapshot)

    userdata_recordings_test_write_take(t, &store, 72, 702)
    named := store_user_recording_collection_save_by_name(
        &store, 72, "Second take", "Destination")
    testing.expect_value(t, named.failure.kind, Store_Error_Kind.None)
    testing.expect(t, named.recording_id != result.recording_id)
    request: User_Recording_Save_Reopen_Request = {
        recording_id = named.recording_id,
        actions = actions,
    }
    userdata_recording_save_test_reopen(t, fixture.path, &store, snapshot, request)
}

// Adding an installed animation must not delete an existing recording placement's note.
@(test)
userdata_recording_note_survives_collection_membership_add :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    if !testing.expect(t, fixture.valid) {
        return
    }
    defer os.remove_all(fixture.directory)
    snapshot := new(collections.Set, context.allocator)
    defer userdata_test_free_collection_set(snapshot)
    testing.expect(t, collections.initialize(snapshot))
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind, .None)
    defer store_close(&store)
    saved, _ := userdata_recording_save_test_seed(t, &store, snapshot)
    testing.expect_value(t, store_load_collections(&store, snapshot).kind, .None)
    identity, policy := collections.placement_identity_for_entry(snapshot, saved.entry_id)
    testing.expect_value(t, policy, .None)
    text := "Notes for the saved construction."
    testing.expect_value(t,
        store_write_collection_note(&store, identity, text, true).kind, .None)

    add, add_policy := collections.make_collection_animation_add_mutation(
        snapshot, identity.collection_id, userdata_test_id(92), userdata_test_id(93))
    testing.expect_value(t, add_policy, .None)
    testing.expect_value(t, store_commit_user_data(
        &store, {}, []collections.Mutation{add}).outcome, .Committed)

    userdata_note_test_expect_read(t, &store, identity, text, true)
}

// Seed one Collection save and verify its initial UUID read.
userdata_recording_save_test_seed :: proc(
    t: ^testing.T,
    store: ^Store,
    snapshot: ^collections.Set) -> (
        User_Recording_Collection_Save_Result, [2]recording.Recording_Action) {
    mutation, policy := collections.make_collection_create_mutation(
        snapshot, userdata_test_id(91), "Destination")
    testing.expect_value(t, policy, collections.Policy_Error.None)
    testing.expect_value(t, store_commit_user_data(
        store, {}, []collections.Mutation{mutation}).outcome,
        Commit_Outcome.Committed)
    userdata_recordings_test_write_take(t, store, 71, 701)
    result := store_user_recording_collection_save(
        store, 71, "Saved take", userdata_test_id(91))
    testing.expect_value(t, result.failure.kind, Store_Error_Kind.None)
    testing.expect(t, result.recording_id != {})
    testing.expect(t, result.entry_id != {})
    actions: [2]recording.Recording_Action
    read := store_user_recording_read_by_id(store, result.recording_id, actions[:])
    testing.expect_value(t, read.failure.kind, Store_Error_Kind.None)
    testing.expect(t, read.found)
    testing.expect_value(t, actions[0].identities[0], 701)
    return result, actions
}

// Reopen a saved destination and verify the durable placement and action load.
userdata_recording_save_test_reopen :: proc(
    t: ^testing.T,
    path: string,
    store: ^Store,
    snapshot: ^collections.Set,
    request: User_Recording_Save_Reopen_Request) {
    testing.expect_value(t, store_close(store).kind, Store_Error_Kind.None)
    testing.expect_value(t, store_open(store, path).kind, Store_Error_Kind.None)
    defer store_close(store)
    testing.expect_value(t,
        store_load_collections(store, snapshot).kind, Store_Error_Kind.None)
    testing.expect_value(t, snapshot.entry_count, 2)
    for entry in snapshot.entries[:snapshot.entry_count] {
        if entry.kind == collections.Entry_Kind.Recording &&
           entry.recording_id == request.recording_id {
            testing.expect_value(t, entry.canonical_name_length, 11)
            testing.expect_value(t,
                string(entry.canonical_name[:entry.canonical_name_length]),
                "Second take")
        }
    }
    actions := request.actions
    reopening := store_user_recording_read_by_id(
        store, request.recording_id, actions[:])
    testing.expect_value(t, reopening.failure.kind, Store_Error_Kind.None)
    testing.expect_value(t, actions[0].identities[0], 702)
}

// A mid-write failure leaves neither definition, actions, nor placement rows.
@(test)
userdata_recording_collection_save_mid_write_rolls_back :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    snapshot := new(collections.Set, context.allocator)
    defer userdata_test_free_collection_set(snapshot)
    testing.expect(t, collections.initialize(snapshot))
    mutation, _ := collections.make_collection_create_mutation(
        snapshot, userdata_test_id(91), "Destination")
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind,
        Store_Error_Kind.None)
    defer store_close(&store)
    testing.expect_value(t, store_commit_user_data(
        &store, {}, []collections.Mutation{mutation}).outcome,
        Commit_Outcome.Committed)
    userdata_recordings_test_write_take(t, &store, 73, 703)
    trigger := "CREATE TRIGGER reject_collection_recording_placement "+
        "BEFORE INSERT ON user_collection_entry "+
        "WHEN NEW.entry_kind = 'recording' "+
        "BEGIN SELECT RAISE(ABORT, 'recording placement test'); END"
    testing.expect(t, store_sqlite_error_is_clear(store_exec(
        &store, trigger)))
    result := store_user_recording_collection_save(
        &store, 73, "Rolled back", userdata_test_id(91))
    testing.expect_value(t, result.failure.kind, Store_Error_Kind.Write)
    userdata_recording_mid_write_test_expect_empty(t, &store)
}

// Verify a failed Collection save leaves no durable definition or action rows.
userdata_recording_mid_write_test_expect_empty :: proc(
    t: ^testing.T, store: ^Store) {
    count, count_failure := store_read_integer_query(
        &store.connection,
        "SELECT COUNT(*) FROM user_recording WHERE scope='collection'")
    testing.expect(t, store_sqlite_error_is_clear(count_failure))
    testing.expect_value(t, count, i64(0))
    action_count, action_failure := store_read_integer_query(
        &store.connection,
        "SELECT COUNT(*) FROM user_recording_action")
    testing.expect(t, store_sqlite_error_is_clear(action_failure))
    testing.expect_value(t, action_count, i64(0))
}

// Reclaim only the last Collection reference and preserve Terminal-only saves.
@(test)
userdata_recording_collection_reclaim_after_final_topology :: proc(t: ^testing.T) {
    fixture := userdata_test_path(t)
    testing.expect(t, fixture.valid)
    if !fixture.valid {
        return
    }
    defer os.remove_all(fixture.directory)
    store: Store
    testing.expect_value(t, store_open(&store, fixture.path).kind,
        Store_Error_Kind.None)
    defer store_close(&store)
    userdata_recording_reclaim_test_seed(t, &store)
    remaining_after_delete, remaining_failure := store_read_integer_query(
        &store.connection,
        "SELECT COUNT(*) FROM user_recording WHERE scope='collection'")
    testing.expect(t, store_sqlite_error_is_clear(remaining_failure))
    testing.expect_value(t, remaining_after_delete, i64(0))
    terminal_count, terminal_failure := store_read_integer_query(
        &store.connection,
        "SELECT COUNT(*) FROM user_recording WHERE scope='terminal'")
    testing.expect(t, store_sqlite_error_is_clear(terminal_failure))
    testing.expect_value(t, terminal_count, i64(1))
}

// Seed and reclaim one Collection recording while preserving Terminal storage.
userdata_recording_reclaim_test_seed :: proc(t: ^testing.T, store: ^Store) {
    testing.expect(t,
        store_sqlite_error_is_clear(store_exec(store,
            "INSERT INTO user_collection "+
            "(collection_id,system_role,display_name,collection_order,is_read_only) "+
            "VALUES (X'00000000000000000000000000000091',NULL,'Destination',1,0)")))
    testing.expect(t,
        store_sqlite_error_is_clear(store_exec(store,
            "INSERT INTO user_recording "+
            "(recording_id,title,scope,format_version,action_count) VALUES "+
            "(X'00000000000000000000000000000065','Shared','collection',2,1)")))
    testing.expect(t,
        store_sqlite_error_is_clear(store_exec(store,
            "INSERT INTO user_recording_action "+
            "(recording_id,sequence,format_version,payload) VALUES "+
            "(X'00000000000000000000000000000065',1,2,zeroblob(512))")))
    testing.expect(t,
        store_sqlite_error_is_clear(store_exec(store,
            "INSERT INTO user_collection_entry "+
            "(entry_id,collection_id,parent_entry_id,sibling_order,entry_kind," +
            "animation_id,recording_id,custom_name) VALUES "+
            "(X'00000000000000000000000000000201',"+
            "X'00000000000000000000000000000091',NULL,0,'recording',"+
            "NULL,X'00000000000000000000000000000065',NULL)")))
    userdata_recordings_test_write_take(t, store, 74, 704)
    terminal_save := userdata_recordings_test_save_task(8, 74, "Terminal only")
    testing.expect_value(t,
        store_recording_journal_task_execute(store, &terminal_save).kind,
        Store_Error_Kind.None)
    testing.expect(t,
        store_sqlite_error_is_clear(store_exec(store,
            "DELETE FROM user_collection_entry "+
            "WHERE entry_id=X'00000000000000000000000000000201'")))
    testing.expect(t, store_sqlite_error_is_clear(
        store_execute_prepared(&store^.delete_orphan_collection_recordings)))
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
        "WHEN NEW.recording_id IS NOT NULL BEGIN "+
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
