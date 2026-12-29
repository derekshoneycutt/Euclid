"""Return a contiguous, explicitly typed SQLite binding list."""
function euclid_sqlite_bindings(values::SQLiteValue...)
    return SQLiteBind[SQLiteBind(slot, value) for (slot, value) in enumerate(values)]
end

"""Create a file-backed step whose identity is stable within its case."""
function euclid_sqlite_file_step(path; role::Symbol=:operation, bindings=SQLiteBind[])
    name = splitext(basename(path))[1]
    return SQLiteFileStep(replace(name, "_" => "-"), path; role, bindings)
end

"""Install ephemeral and durable history schemas before exercising their statements."""
function euclid_history_schema_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/schema.sql"; role=:setup),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/index.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/history/sql/user_terminal_history.sql"; role=:setup),
    ]
end

"""Insert and update session/durable rows with the native caller's slot types."""
function euclid_history_mutation_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/insert_persistent.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("persisted source"), SQLiteInteger(1), SQLiteInteger(100),
                SQLiteInteger(1), SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/history/sql/insert_linked_session.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(2), SQLiteInteger(1), SQLiteText("linked source"),
                SQLiteInteger(1), SQLiteInteger(101),
                SQLiteInteger(1), SQLiteInteger(1))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(3), SQLiteText("session source"), SQLiteInteger(0),
                SQLiteInteger(102), SQLiteInteger(1), SQLiteInteger(1))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/update_persistent.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("updated persistent"), SQLiteInteger(1), SQLiteInteger(2),
                SQLiteInteger(1), SQLiteInteger(1))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/update.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("updated session"), SQLiteInteger(0), SQLiteInteger(2),
                SQLiteInteger(3), SQLiteInteger(1))),
    ]
end

"""Exercise history lookups, navigation boundaries, and cleanup operations."""
function euclid_history_query_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/get_by_id.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(3))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/get_persistent_by_id.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/older.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(3))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/newer.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(2))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/combined_older.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(101), SQLiteInteger(0), SQLiteInteger(2))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/combined_newer.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(101), SQLiteInteger(0), SQLiteInteger(2))),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/combined_latest.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/history/sql/durable_table_exists.sql"),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/delete_persistent.sql"),
        euclid_sqlite_file_step("src/persistence/userdata/history/sql/delete_session.sql"),
    ]
end

"""Validate matching-page SQL using the runner's declared source-query fixture."""
function euclid_history_search_steps()
    steps = SQLiteValidationStep[]
    for name in ("search_older", "search_newer",
            "search_combined_older", "search_combined_newer")
        combined = startswith(name, "search_combined")
        for cursor_valid in (0, 1)
            bindings = SQLiteBind[
                SQLiteBind(1, SQLiteInteger(cursor_valid)),
                SQLiteBind(4, SQLiteInteger(2)),
                SQLiteBind(5, SQLiteInteger(2)),
                SQLiteBind(6, SQLiteInteger(1)),
                SQLiteBind(7, SQLiteInteger(260)),
                SQLiteBind(8, SQLiteInteger(1)),
            ]
            if combined
                push!(bindings, SQLiteBind(2, SQLiteInteger(101)),
                    SQLiteBind(3, SQLiteInteger(0)))
            end
            push!(steps, SQLiteFileStep(
                "$name-$cursor_valid",
                "src/persistence/userdata/history/sql/$name.sql"; bindings))
        end
    end
    return steps
end

"""Exercise history schemas and operations with the native caller's slot types."""
function euclid_sqlite_history_case()
    steps = vcat(
        euclid_history_schema_steps(),
        euclid_history_mutation_steps(),
        euclid_history_search_steps(),
        euclid_history_query_steps())
    return SQLiteValidationCase("terminal-history";
        requirements=["history_matches"], steps)
end

"""Exercise preference and collection persistence with storage-class-accurate bindings."""
function euclid_sqlite_userdata_case()
    collection_id = SQLiteBlob(fill(UInt8(0x11), 16))
    entry_id = SQLiteBlob(fill(UInt8(0x22), 16))
    animation_id = SQLiteBlob(fill(UInt8(0x33), 16))
    steps = SQLiteValidationStep[
        euclid_sqlite_userdata_setup_steps()...,
        euclid_sqlite_file_step("src/persistence/userdata/sql/upsert_setting.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("phase5"), SQLiteText("manifest"), SQLiteText("text"),
                SQLiteNull(), SQLiteText("typed validation"))),
        euclid_sqlite_file_step("src/persistence/userdata/sql/read_setting.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("phase5"), SQLiteText("manifest"))),
        euclid_sqlite_file_step("src/persistence/userdata/sql/insert_collection.sql";
            bindings=euclid_sqlite_bindings(
                collection_id, SQLiteNull(), SQLiteText("Validation collection"),
                SQLiteInteger(1), SQLiteInteger(0))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/insert_collection_entry.sql";
            bindings=euclid_sqlite_bindings(
                entry_id, collection_id, SQLiteNull(), SQLiteInteger(0),
                SQLiteText("animation"), animation_id, SQLiteNull(), SQLiteNull())),
        euclid_sqlite_collection_lookup_steps(collection_id)...,
        euclid_sqlite_file_step("src/persistence/userdata/sql/read_collections.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_entries.sql"),
        euclid_sqlite_collection_exchange_steps(collection_id)...,
        euclid_sqlite_note_steps(collection_id, entry_id)...,
        euclid_sqlite_file_step("src/persistence/userdata/sql/delete_setting.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("phase5"), SQLiteText("manifest"))),
        euclid_sqlite_collection_delete_steps()...,
    ]
    return SQLiteValidationCase("user-settings-and-collections"; steps)
end

"""Exercise final Collection topology deletion and recording reclamation."""
function euclid_sqlite_collection_delete_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/delete_collection_entries.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/delete_orphan_collection_recordings.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/delete_collections.sql"),
    ]
end

"""Exercise connection-local journal DDL and every named journal statement."""
function euclid_sqlite_recording_journal_case()
    payload = SQLiteBlob(fill(UInt8(0), 512))
    steps = SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_schema.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_begin.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1), SQLiteInteger(2))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_definition.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_append.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(1), SQLiteInteger(1), SQLiteInteger(2), payload)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_read_actions.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_close.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1), SQLiteInteger(2))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/recording_journal_discard.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1))),
    ]
    append!(steps, euclid_sqlite_named_recording_steps())
    return SQLiteValidationCase("animation-recording-journal"; steps)
end

"""Exercise durable recording DDL and every named-recording statement."""
function euclid_sqlite_named_recording_steps()
    payload = SQLiteBlob(fill(UInt8(0), 512))
    recording_id = SQLiteBlob(fill(UInt8(0x51), 16))
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_schema.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_insert.sql";
            bindings=euclid_sqlite_bindings(
                recording_id, SQLiteText("Journal validation"),
                SQLiteInteger(2), SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_terminal_recording_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("Journal validation"), recording_id)),
        euclid_sqlite_collection_recording_steps(recording_id, payload)...,
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_by_name.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("Journal validation"))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_action_rows.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("Journal validation"))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_delete.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("Journal validation"))),
    ]
end

"""Exercise UUID-keyed Collection recording definition and action statements."""
function euclid_sqlite_collection_recording_steps(recording_id, payload)
    upsert_recording_id = SQLiteBlob(fill(UInt8(0x53), 16))
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_collection_recording_upsert.sql";
            bindings=euclid_sqlite_bindings(
                upsert_recording_id, SQLiteText("Builder Take"),
                SQLiteInteger(2), SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_action_upsert.sql";
            bindings=euclid_sqlite_bindings(
                upsert_recording_id, SQLiteInteger(1),
                SQLiteInteger(2), payload)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_collection_recording_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteBlob(fill(UInt8(0x52), 16)),
                SQLiteText("Collection validation"),
                SQLiteInteger(2), SQLiteInteger(1))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_by_id.sql";
            bindings=euclid_sqlite_bindings(recording_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_action_insert.sql";
            bindings=euclid_sqlite_bindings(
                recording_id, SQLiteInteger(1),
                SQLiteInteger(2), payload)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_action_rows_by_id.sql";
            bindings=euclid_sqlite_bindings(recording_id)),
    ]
end

"""Combine the user-data schema and exercise fixture steps."""
function euclid_sqlite_userdata_setup_steps()
    animation_id = SQLiteBlob(fill(UInt8(0x33), 16))
    exercise_id = SQLiteBlob(fill(UInt8(0x44), 16))
    return vcat(
        euclid_sqlite_userdata_schema_steps(),
        euclid_sqlite_user_exercise_steps(exercise_id, animation_id))
end

"""Exercise the 1B Collection lookup and root-order statements."""
function euclid_sqlite_collection_lookup_steps(collection_id)
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_by_name.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("Validation collection"), SQLiteInteger(0))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_by_id.sql";
            bindings=euclid_sqlite_bindings(collection_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_root_next_order.sql";
            bindings=euclid_sqlite_bindings(collection_id)),
    ]
end

"""Exercise the streamed collection cursor and import-order query."""
function euclid_sqlite_collection_exchange_steps(collection_id)
    recording_id = SQLiteBlob(fill(UInt8(0x44), 16))
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_export.sql";
            bindings=euclid_sqlite_bindings(collection_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_export_entries.sql";
            bindings=euclid_sqlite_bindings(collection_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_next_collection_order.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_recording_definition.sql";
            bindings=euclid_sqlite_bindings(recording_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/read_collection_recording_actions.sql";
            bindings=euclid_sqlite_bindings(recording_id)),
    ]
end

"""Create the settings, collection, note, and exercise schemas in dependency order."""
function euclid_sqlite_userdata_schema_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_setting.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_collection_schema.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_recording_schema.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_collection_note_schema.sql"; role=:setup),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/user_exercises.sql"; role=:setup),
    ]
end

"""Exercise exercise-row queries and permanent alias/identity retirement."""
function euclid_sqlite_user_exercise_steps(exercise_id, animation_id)
    return vcat(
        euclid_sqlite_user_exercise_create_read_steps(exercise_id, animation_id),
        euclid_sqlite_user_exercise_update_delete_steps(exercise_id, animation_id))
end

"""Create a row and execute identity, alias, and active-admission queries."""
function euclid_sqlite_user_exercise_create_read_steps(exercise_id, animation_id)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/sql/exercise_insert.sql";
            bindings=euclid_sqlite_bindings(
                exercise_id, animation_id, SQLiteText("triangle-basic"),
                SQLiteText("Triangle"), SQLiteText("Construct a triangle."))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_by_identity.sql";
            bindings=euclid_sqlite_bindings(exercise_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_by_alias.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("triangle-basic"))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_list_count.sql";
            bindings=euclid_sqlite_bindings(animation_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_list_rows.sql";
            bindings=euclid_sqlite_bindings(
                animation_id, SQLiteInteger(16), SQLiteInteger(0))),
        SQLiteFileStep(
            "exercise-list-count-all",
            "src/persistence/userdata/sql/exercise_list_count.sql";
            bindings=euclid_sqlite_bindings(SQLiteNull())),
        SQLiteFileStep(
            "exercise-list-rows-all",
            "src/persistence/userdata/sql/exercise_list_rows.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteNull(), SQLiteInteger(16), SQLiteInteger(0))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_rows_for_admission.sql"),
    ]
end

"""Rename and delete the row, executing each alias-retirement query."""
function euclid_sqlite_user_exercise_update_delete_steps(exercise_id, animation_id)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/sql/exercise_update.sql";
            bindings=euclid_sqlite_bindings(
                animation_id, SQLiteText("equilateral"), SQLiteText("Equilateral"),
                SQLiteText("Construct an equilateral triangle."), exercise_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_retire_alias.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("triangle-basic"), exercise_id, SQLiteInteger(0))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_alias_state.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("triangle-basic"))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/retired_exercise_alias.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("triangle-basic"))),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_retire_identity.sql";
            bindings=euclid_sqlite_bindings(exercise_id)),
        euclid_sqlite_file_step("src/persistence/userdata/sql/exercise_delete.sql";
            bindings=euclid_sqlite_bindings(exercise_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/retired_exercise_rows_for_admission.sql"),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/exercise_identity_taken.sql";
            bindings=euclid_sqlite_bindings(exercise_id)),
    ]
end

"""Exercise placement-note binding, readback, and cleanup before deleting topology."""
function euclid_sqlite_note_steps(collection_id, entry_id)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/userdata/sql/upsert_collection_note.sql";
            bindings=euclid_sqlite_bindings(
                collection_id, entry_id, SQLiteText("π note"), SQLiteInteger(1))),
        euclid_sqlite_file_step("src/persistence/userdata/sql/read_collection_note.sql";
            bindings=euclid_sqlite_bindings(collection_id, entry_id)),
        euclid_sqlite_file_step(
            "src/persistence/userdata/sql/delete_orphan_collection_notes.sql"),
    ]
end

"""Seed the locale, message arguments, and translations used by content reads."""
function euclid_content_localization_write_steps(locale, message)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("tools/content_builder/sql/locale_insert.sql";
            bindings=euclid_sqlite_bindings(locale, SQLiteInteger(1))),
        euclid_sqlite_file_step("tools/content_builder/sql/message_insert.sql";
            bindings=euclid_sqlite_bindings(
                message, SQLiteInteger(1), SQLiteText("validation fixture"))),
        euclid_sqlite_file_step("tools/content_builder/sql/argument_insert.sql";
            bindings=euclid_sqlite_bindings(
                message, SQLiteInteger(0), SQLiteText("label"), SQLiteText("text"))),
        euclid_sqlite_file_step("tools/content_builder/sql/translation_insert.sql";
            bindings=euclid_sqlite_bindings(
                locale, message, SQLiteText("Validation {label}"))),
    ]
end

"""Insert typed metadata, localization, and catalog data into the authored schema."""
function euclid_content_builder_write_steps(
    namespace, animation, locale, edition, message)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("tools/content_builder/sql/schema.sql"; role=:setup),
        euclid_sqlite_file_step("tools/content_builder/sql/metadata_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("catalog_projection_schema_version"), SQLiteText("2"))),
        euclid_content_localization_write_steps(locale, message)...,
        euclid_sqlite_file_step("tools/content_builder/sql/subject_insert.sql";
            bindings=euclid_sqlite_bindings(namespace, animation)),
        euclid_sqlite_file_step("tools/content_builder/sql/node_insert.sql";
            bindings=euclid_sqlite_bindings(
                namespace, animation, SQLiteNull(), SQLiteInteger(1), SQLiteInteger(0),
                SQLiteInteger(0), SQLiteText("validation/case.jl"))),
        euclid_sqlite_file_step("tools/content_builder/sql/name_insert.sql";
            bindings=euclid_sqlite_bindings(
                namespace, animation, locale, SQLiteText("Case study"))),
        euclid_sqlite_file_step("tools/content_builder/sql/edition_insert.sql";
            bindings=euclid_sqlite_bindings(
                edition, SQLiteText("case"), locale, SQLiteText("Validation edition"))),
        euclid_sqlite_file_step("tools/content_builder/sql/availability_insert.sql";
            bindings=euclid_sqlite_bindings(
                namespace, animation, locale, edition, SQLiteInteger(1))),
        euclid_sqlite_file_step("tools/content_builder/sql/projection_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(1), namespace, animation, locale, edition,
                SQLiteText("Case study"), SQLiteText("Root/Case study"),
                SQLiteText("Euclid validation case"), SQLiteText("case study"))),
        euclid_content_exercise_write_steps(animation)...,
        euclid_sqlite_file_step("tools/content_builder/sql/plain_insert.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("plain validation content"))),
    ]
end

"""Seed a built-in exercise and retired alias under the admitted catalogue identity."""
function euclid_content_exercise_write_steps(animation)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("tools/content_builder/sql/exercise_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("00000000-0000-0000-0000-000000000011"),
                SQLiteText("builtin"), animation, SQLiteText("case-exercise"),
                SQLiteText("Case exercise"), SQLiteInteger(0),
                SQLiteText("Construct a case."))),
        euclid_sqlite_file_step("tools/content_builder/sql/retired_reference_insert.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("00000000-0000-0000-0000-000000000011"),
                SQLiteText("old-case"), SQLiteInteger(0))),
    ]
end

"""Read authored content interfaces and query both compiled-in search modules."""
function euclid_content_search_read_steps(animation)
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/content/sql/argument_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/availability_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/catalog_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/edition_rows.sql"),
        euclid_content_exercise_read_steps(animation)...,
        euclid_content_catalogue_read_steps()...,
    ]
end

"""Validate bounded exercise queries against the same seeded catalogue identity."""
function euclid_content_exercise_read_steps(animation)
    return SQLiteValidationStep[
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_validation_rows.sql"),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/retired_exercise_validation_rows.sql"),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_list_rows.sql";
            bindings=euclid_sqlite_bindings(
                animation, SQLiteInteger(1), SQLiteInteger(0))),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_list_count.sql";
            bindings=euclid_sqlite_bindings(animation)),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_resolve.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteInteger(1), SQLiteText("case-exercise"))),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_retired.sql";
            bindings=euclid_sqlite_bindings(SQLiteInteger(1), SQLiteText("old-case"))),
        euclid_sqlite_file_step(
            "src/persistence/content/sql/exercise_read.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("00000000-0000-0000-0000-000000000011"))),
    ]
end

"""Read remaining catalogue metadata and exercise the compiled search modules."""
function euclid_content_catalogue_read_steps()
    return SQLiteValidationStep[
        euclid_sqlite_file_step("src/persistence/content/sql/locale_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/message_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/name_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/projection_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/raw_metadata_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/search_metadata.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("schema_version"))),
        euclid_sqlite_file_step("src/persistence/content/sql/search_count.sql";
            bindings=euclid_sqlite_bindings(SQLiteText("case"))),
        euclid_sqlite_file_step("src/persistence/content/sql/search_rows.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("case"), SQLiteInteger(10), SQLiteInteger(0))),
        euclid_sqlite_file_step("src/persistence/content/sql/search_spellfix.sql";
            bindings=euclid_sqlite_bindings(
                SQLiteText("case"), SQLiteInteger(10), SQLiteInteger(10))),
        euclid_sqlite_file_step("src/persistence/content/sql/subject_rows.sql"),
        euclid_sqlite_file_step("src/persistence/content/sql/translation_rows.sql"),
    ]
end

"""Build ordered builder/search rows with the exact source schema and required modules."""
function euclid_sqlite_content_case()
    namespace = SQLiteText("builtin")
    animation = SQLiteText("case-study")
    locale = SQLiteText("en-US")
    edition = SQLiteText("case-edition")
    message = SQLiteText("case.message")
    steps = vcat(
        euclid_content_builder_write_steps(
            namespace, animation, locale, edition, message),
        euclid_content_search_read_steps(animation))
    return SQLiteValidationCase(
        "content-builder-and-search"; requirements=["fts5", "spellfix1"], steps)
end

"""Return native validation cases covering every authored first-party SQL file."""
function euclid_sqlite_validation_cases()
    return SQLiteValidationCase[
        euclid_sqlite_history_case(),
        euclid_sqlite_userdata_case(),
        euclid_sqlite_recording_journal_case(),
        euclid_sqlite_content_case(),
    ]
end
