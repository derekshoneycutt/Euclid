package recording

import geometry "../../core/geometry"
import strings "core:strings"
import sync "core:sync"
import utf8 "core:unicode/utf8"

RECORDING_FORMAT_VERSION :: u16(1)
RECORDING_ACTION_ENCODED_BYTES :: 88
RECORDING_MAX_ACTIONS :: 4096
RECORDING_MAX_ENTITIES :: 256
RECORDING_NAME_MAX_BYTES :: 256
RECORDING_JOURNAL_REQUEST_CAPACITY :: 8
RECORDING_JOURNAL_RESULT_CAPACITY :: 8
RECORDING_PLAYBACK_CLEAR_CAPACITY :: 4096

Action_Kind :: enum u8 {
    Point,
    Line,
    Circle,
    Hide,
    Show,
    Clear,
    Wait,
}

// Recording_Action owns the resolved values needed to reproduce one admitted action.
Recording_Action :: struct {
    format_version: u16,
    kind: Action_Kind,
    sequence: u64,
    identity: u64,
    first_identity: u64,
    second_identity: u64,
    position: geometry.Vector3,
    second_position: geometry.Vector3,
    radius: f32,
    start_theta: f32,
    sweep_theta: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
    filled: bool,
}

// Reason one copied action or a complete take was rejected.
Validation_Error :: enum u8 {
    None,
    Invalid_Version,
    Invalid_Kind,
    Invalid_Sequence,
    Invalid_Identity,
    Duplicate_Identity,
    Missing_Reference,
    Invalid_Geometry,
    Invalid_Style,
    Invalid_Duration,
    Invalid_Fields,
    Capacity,
    Invalid_Order,
}

// Identify one queued or completed TEMP-journal request.
Journal_Request_Kind :: enum u8 {
    Begin,
    Append,
    Close,
    Discard,
    Save,
}

Journal_Request :: struct {
    request_id: u64,
    take_generation: u64,
    sequence: u64,
    kind: Journal_Request_Kind,
    format_version: u16,
    action_bytes: [RECORDING_ACTION_ENCODED_BYTES]u8,
    name: [RECORDING_NAME_MAX_BYTES]u8,
    name_length: u16,
}

// Preserve the exact request identity and store outcome across the worker join.
Journal_Result :: struct {
    request_id: u64,
    take_generation: u64,
    sequence: u64,
    kind: Journal_Request_Kind,
    succeeded: bool,
}

Journal_Admission_Result :: enum u8 {
    Accepted,
    Invalid_Request,
    Not_Recording,
    Closed,
    Queue_Full,
    Invalid_Action,
    Invalid_Order,
    Unavailable,
}

// Reserve one journal request while Julia completes an animation-side admission.
Journal_Admission_Reservation :: struct {
    status: Journal_Admission_Result,
    token: u64,
    sequence: u64,
}

// Copy the journal state required by nonblocking Terminal status queries.
Journal_Status :: struct {
    take_generation: u64,
    next_sequence: u64,
    request_count: u32,
    result_count: u32,
    recording: bool,
    closed: bool,
    failed: bool,
    retiring: bool,
    save_requested: bool,
    request_active: bool,
}

Journal :: struct {
    mutex: sync.Mutex,
    take_generation: u64,
    next_request_id: u64,
    reserved_request_id: u64,
    reserved_take_generation: u64,
    reserved_sequence: u64,
    reserved_identity_count: int,
    next_sequence: u64,
    closed: bool,
    failed: bool,
    retiring: bool,
    requests: [RECORDING_JOURNAL_REQUEST_CAPACITY]Journal_Request,
    request_head: int,
    request_count: int,
    active_request: Journal_Request,
    request_active: bool,
    results: [RECORDING_JOURNAL_RESULT_CAPACITY]Journal_Result,
    result_head: int,
    result_count: int,
    local_identities: [RECORDING_MAX_ENTITIES]u64,
    local_identity_count: int,
    host_identities: [RECORDING_MAX_ENTITIES]u64,
    host_identity_count: int,
    save_requested: bool,
    retiring_after_save: bool,
}

Playback_Status :: enum u8 {
    Idle,
    Requested,
    Loading,
    Ready,
    Playing,
    Completed,
    Failed,
    Cancelled,
}

Playback_Admission_Result :: enum u8 {
    Accepted,
    Invalid_Request,
    Busy,
    Unavailable,
}

Playback_Failure :: enum u8 {
    None,
    Load_Failed,
    Invalid_Actions,
    Operation_Failed,
}

// Qualify one playback request across Terminal, Julia, and runtime generations.
Playback_Request_Identity :: struct {
    request_id: u64,
    session_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
}

// Playback_Load_Request owns the exact name and clear boundary submitted by its caller.
Playback_Load_Request :: struct {
    request_id: u64,
    session_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
    name: [RECORDING_NAME_MAX_BYTES]u8,
    name_length: u16,
    clear_host_count: u16,
    clear_host_ids: [RECORDING_PLAYBACK_CLEAR_CAPACITY]u64,
}

// Playback_Status_Snapshot is safe to copy across the native bridge.
Playback_Status_Snapshot :: struct {
    request_id: u64,
    action_count: u32,
    cursor: u32,
    status: Playback_Status,
    failure: Playback_Failure,
}

// Playback owns immutable loaded actions and fresh runtime identities for one native run.
Playback :: struct {
    mutex: sync.Mutex,
    request: Playback_Load_Request,
    status: Playback_Status,
    actions: [RECORDING_MAX_ACTIONS]Recording_Action,
    action_count: int,
    cursor: int,
    failure: Playback_Failure,
    current_action: Recording_Action,
    action_active: bool,
    wait_elapsed: f64,
    local_identities: [RECORDING_MAX_ENTITIES]u64,
    runtime_identities: [RECORDING_MAX_ENTITIES]u64,
    local_identity_count: int,
    host_identities: [RECORDING_MAX_ENTITIES]u64,
    host_identity_count: int,
    cancel_requested: bool,
    initial_clear_done: bool,
    active_execution_index: u16,
    active_execution_generation: u64,
    active_outcome_index: u16,
    active_outcome_generation: u64,
}

// Require a bounded, valid, nonblank UTF-8 name without altering its exact bytes.
recording_name_is_valid :: proc(name: string) -> bool {
    if len(name) < 1 || len(name) > RECORDING_NAME_MAX_BYTES ||
       !utf8.valid_string(name) || len(strings.trim_space(name)) == 0 {
        return false
    }
    for value in transmute([]u8)name {
        if value == 0 {
            return false
        }
    }
    return true
}
