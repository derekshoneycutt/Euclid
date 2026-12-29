package preferencesmodel

import settings "../../../settings"
import user_data "../../../persistence/userdata"
import taskpool "../../../taskpool"
import collections "../../../collections"
import buildermodel "../../../animation/builder"

Settings_Save_Task_Kind :: enum u8 {
    User_Data_Batch,
    Collection_Note_Read,
    Collection_Note_Write,
    Combined_Placement_Save,
    User_Exercise,
    Animation_Recording,
    Animation_Recording_Load,
}

Collection_Note_Request_Kind :: enum u8 {
    None,
    Read,
    Write,
}

User_Exercise_Request_Outcome :: enum u8 {
    Accepted,
    Invalid_Request,
    Busy,
    Unavailable,
}

BUILDER_RECORDING_SAVE_CAPACITY :: 4

// Combined_Placement_Save_Payload retains one immutable placement transaction.
Combined_Placement_Save_Payload :: struct {
    identity: collections.Placement_Identity,
    revision: u64,
    request_id: u64,
    generation: u64,
    name_mutation: collections.Mutation,
    name_changed: bool,
    note_changed: bool,
    note_text: [user_data.COLLECTION_NOTE_MAX_BYTES]u8,
    note_text_length: int,
    notes_on_top: bool,
}

// Settings_Save_Status is the shared user-data durability state of local edits.
Settings_Save_Status :: enum u8 {
    Saved,
    Pending,
    Saving,
    Unavailable,
    Failed,
}

// Settings_Save_Task_Payload is immutable from submit until its handle is joined.
Settings_Save_Task_Payload :: struct {
    kind: Settings_Save_Task_Kind,
    store: ^user_data.Store,
    changes: settings.Change_Set,
    mutations: [collections.MUTATION_CAPACITY]collections.Mutation,
    mutation_count: int,
    user_data_revision: u64,
    note_identity: collections.Placement_Identity,
    note_request_id: u64,
    note_generation: u64,
    note_revision: u64,
    note_text: [user_data.COLLECTION_NOTE_MAX_BYTES]u8,
    note_text_length: int,
    note_notes_on_top: bool,
    note_read_result: user_data.Collection_Note_Read_Result,
    note_failure: user_data.Store_Error,
    combined_save: Combined_Placement_Save_Payload,
    user_exercise: user_data.User_Exercise_Task,
    recording_task: user_data.User_Recording_Journal_Task,
    recording_load_task: user_data.User_Recording_Load_Task,
    recording_save_refs:
        [BUILDER_RECORDING_SAVE_CAPACITY]buildermodel.Builder_Recording_Save_Ref,
    recording_save_count: int,
    result: user_data.Commit_Result,
    owner_thread_id: int,
    worker_thread_id: int,
}

// Settings_Save_Runtime owns bounded persistence work until its worker is joined.
Settings_Save_Runtime :: struct {
    settings_pending: settings.Change_Set,
    collections_state: collections.Set,
    collection_mutations: [collections.MUTATION_CAPACITY]collections.Mutation,
    collection_mutation_count: int,
    collection_revision: u64,
    user_data_revision: u64,
    user_data_failure_revision: u64,
    user_data_failure: user_data.Store_Error,
    user_data_failure_unresolved: bool,
    note_request_kind: Collection_Note_Request_Kind,
    note_identity: collections.Placement_Identity,
    note_request_id: u64,
    note_generation: u64,
    note_revision: u64,
    note_text_length: int,
    note_notes_on_top: bool,
    combined_save_pending: bool,
    combined_save_attempts: int,
    combined_save: Combined_Placement_Save_Payload,
    note_failure_revision: u64,
    note_failure_unresolved: bool,
    user_exercise_request_state: user_data.User_Exercise_Request_State,
    user_exercise_request: user_data.User_Exercise_Task,
    settings_store: ^user_data.Store,
    settings_failure_count: int,
    settings_retry_frames: int,
    settings_save_payload: Settings_Save_Task_Payload,
    recording_save_refs:
        [BUILDER_RECORDING_SAVE_CAPACITY]buildermodel.Builder_Recording_Save_Ref,
    recording_save_count: int,
    settings_save_handle: taskpool.Task_Handle,
    settings_save_active: bool,
    settings_save_commit_count: u64,
    settings_save_failure_count: u64,
    settings_save_owner_execution_count: u64,
}
