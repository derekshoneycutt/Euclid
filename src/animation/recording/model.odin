package recording

import geometry "../../core/geometry"
import strings "core:strings"
import sync "core:sync"
import uuid "core:encoding/uuid"
import utf8 "core:unicode/utf8"

RECORDING_FORMAT_VERSION :: u16(2)
RECORDING_ACTION_ENCODED_BYTES :: 512
RECORDING_LABEL_SOURCE_MAX_BYTES :: 256
RECORDING_MAX_IDENTITIES_PER_ACTION :: 16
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
    Cycloid,
    Trochoid,
    Transform,
    Polygon,
    Circle_Region,
    Label,
    Parabola,
    Hyperbola,
    Pen_Highlight,
    Compass_Highlight,
}

Identity_Role :: enum u8 {
    None = 0,
    Host = 1,
    First_Defining_Point,
    Second_Defining_Point,
    Target,
    Polygon_Vertex,
}

Circle_Region_Kind :: enum u8 {
    Lens,
    Lune,
}

Transform_Kind :: enum u8 {
    Translate,
    Rotate,
    Reflect,
}

Trochoid_Mode :: enum u8 {
    External,
    Internal,
}

Hyperbola_Branches :: enum u8 {
    Both,
    Positive,
    Negative,
}

Recording_Point_Payload :: struct {
    position: geometry.Vector3,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Line_Payload :: struct {
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Circle_Payload :: struct {
    center: geometry.Vector3,
    radius: f32,
    start_theta: f32,
    sweep_theta: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
    filled: bool,
}

Recording_Cycloid_Payload :: struct {
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    rolling_radius: f32,
    tracer_distance: f32,
    tracer_phase: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Trochoid_Payload :: struct {
    center: geometry.Vector3,
    mode: Trochoid_Mode,
    fixed_radius: f32,
    rolling_radius: f32,
    tracer_distance: f32,
    tracer_phase: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Polygon_Payload :: struct {
    vertices: [5]geometry.Vector3,
    duration: f32,
    color_packed: u32,
}

Recording_Circle_Region_Payload :: struct {
    first_center: geometry.Vector3,
    second_center: geometry.Vector3,
    first_radius: f32,
    second_radius: f32,
    kind: Circle_Region_Kind,
    duration: f32,
    color_packed: u32,
}

Recording_Label_Payload :: struct {
    position: geometry.Vector3,
    source: [RECORDING_LABEL_SOURCE_MAX_BYTES]u8,
    source_length: u16,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Parabola_Payload :: struct {
    vertex: geometry.Vector3,
    focal_distance: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    link_length: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Hyperbola_Payload :: struct {
    branches: Hyperbola_Branches,
    center: geometry.Vector3,
    semimajor: f32,
    semiminor: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    rail_half_length: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Recording_Pen_Highlight_Payload :: struct {
    start_position: geometry.Vector3,
    end_position: geometry.Vector3,
    tool_length: f32,
    tool_angle: f32,
    duration: f32,
    color_packed: u32,
}

Recording_Compass_Highlight_Payload :: struct {
    center: geometry.Vector3,
    start_position: geometry.Vector3,
    angle: f32,
    radius: f32,
    duration: f32,
    color_packed: u32,
    filled: bool,
}

Recording_Transform_Payload :: struct {
    host_identity: u64,
    kind: Transform_Kind,
    oriented: bool,
    displacement: geometry.Vector3,
    axis_a: geometry.Vector3,
    axis_b: geometry.Vector3,
    angle: f32,
    duration: f32,
}

Recording_Visibility_Payload :: struct {}
Recording_Clear_Payload :: struct {}

Recording_Wait_Payload :: struct {
    duration: f32,
}

Recording_Action_Payload :: union {
    Recording_Point_Payload,
    Recording_Line_Payload,
    Recording_Circle_Payload,
    Recording_Cycloid_Payload,
    Recording_Trochoid_Payload,
    Recording_Polygon_Payload,
    Recording_Circle_Region_Payload,
    Recording_Label_Payload,
    Recording_Parabola_Payload,
    Recording_Hyperbola_Payload,
    Recording_Pen_Highlight_Payload,
    Recording_Compass_Highlight_Payload,
    Recording_Transform_Payload,
    Recording_Visibility_Payload,
    Recording_Clear_Payload,
    Recording_Wait_Payload,
}

// Recording_Action_Values exposes shared playback fields without a tuple.
Recording_Action_Values :: struct {
    duration: f32,
    brush: f32,
    color_packed: u32,
    valid: bool,
}

// Recording_Action owns typed values; identity roles and values pair by array index.
Recording_Action :: struct {
    format_version: u16,
    kind: Action_Kind,
    sequence: u64,
    identity_roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role,
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
    identity_count: u8,
    payload: Recording_Action_Payload,
}

// Recording_Action_Bridge is a C-compatible transfer shape, not stored bytes.
Recording_Action_Bridge :: struct {
    format_version: u16,
    kind: u8,
    identity_count: u8,
    sequence: u64,
    identity_roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]u8,
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
    position: geometry.Vector3,
    second_position: geometry.Vector3,
    radius: f32,
    start_theta: f32,
    sweep_theta: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
    filled: bool,
    axis_b: geometry.Vector3,
    data: [10]f32,
    reference_identity: u64,
    payload_flags: u8,
    payload_mode: u8,
    label_source: [RECORDING_LABEL_SOURCE_MAX_BYTES]u8,
    label_length: u16,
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
    Collection_Lookup,
}

Journal_Destination_Kind :: enum u8 {
    Terminal,
    Collection_Name,
    Collection_Uuid,
}

Journal_Save_Destination_Request :: struct {
    take_generation: u64,
    title: [RECORDING_NAME_MAX_BYTES]u8,
    title_length: u16,
    destination_kind: Journal_Destination_Kind,
    collection_name: [RECORDING_NAME_MAX_BYTES]u8,
    collection_name_length: u16,
    collection_uuid: [37]u8,
    collection_uuid_length: u16,
}

Journal_Destination_Result :: struct {
    uuid_text: [37]u8,
    uuid_length: u16,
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
    destination_kind: Journal_Destination_Kind,
    collection_name: [RECORDING_NAME_MAX_BYTES]u8,
    collection_name_length: u16,
    collection_uuid: [37]u8,
    collection_uuid_length: u16,
    occurrence: u32,
    destination_uuid: [37]u8,
    destination_uuid_length: u16,
}

// Preserve the exact request identity and store outcome across the worker join.
Journal_Result :: struct {
    request_id: u64,
    take_generation: u64,
    sequence: u64,
    kind: Journal_Request_Kind,
    succeeded: bool,
    destination_uuid: [37]u8,
    destination_uuid_length: u16,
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
    recording_id: uuid.Identifier,
    recording_selection_id: uuid.Identifier,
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
    next_request_id: u64,
    request: Playback_Load_Request,
    staged_recording_id: uuid.Identifier,
    staged_recording_selection_id: uuid.Identifier,
    status: Playback_Status,
    actions: [RECORDING_MAX_ACTIONS]Recording_Action,
    action_count: int,
    cursor: int,
    failure: Playback_Failure,
    current_action: Recording_Action,
    action_active: bool,
    current_action_started: bool,
    wait_elapsed: f64,
    local_identities: [RECORDING_MAX_ENTITIES]u64,
    runtime_identities: [RECORDING_MAX_ENTITIES]u64,
    local_identity_count: int,
    host_identities: [RECORDING_MAX_ENTITIES]u64,
    host_identity_count: int,
    cancel_requested: bool,
    initial_clear_done: bool,
    completion_requested: bool,
    completed: bool,
    restart_requested: bool,
    cycle_hold_elapsed: f32,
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
