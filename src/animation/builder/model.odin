package buildermodel

import corecolor "../../core/color"
import geometry "../../core/geometry"
import operations "../operations"
import recording "../recording"
import storage "../../core/storage"
import uuid "core:encoding/uuid"

BUILDER_JOB_CAPACITY :: 32
BUILDER_POINT_CAPACITY :: 128
BUILDER_LINE_CAPACITY :: 64
BUILDER_CIRCLE_CAPACITY :: 64
BUILDER_DEFAULT_COLOR :: corecolor.Color_RGBA8{70, 130, 180, 255}
BUILDER_DEFAULT_BRUSH_SIZE :: f32(5)
BUILDER_LINE_MIN_LENGTH :: f32(0.025)
BUILDER_LINE_MIN_LENGTH_GUARD :: f32(0.000001)
BUILDER_CIRCLE_MIN_RADIUS :: f32(0.035)
BUILDER_RECORDING_BYTE_BUDGET :: 1024 * 1024

Recording_Phase :: enum u8 {
    Idle,
    Recording,
    Stopped,
}

Take_Step_Kind :: enum u8 {
    Construct_Point,
    Construct_Line,
    Construct_Circle,
    Hide_Point,
    Show_Point,
    Hide_Line,
    Show_Line,
    Hide_Circle,
    Show_Circle,
}

Take_Step :: struct {
    kind: Take_Step_Kind,
    object_id: u64,
}

Compact_Recorded_Action :: struct {
    kind: recording.Action_Kind,
    identity_count: u8,
    identities: [3]u16,
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    radius: f32,
    duration: f32,
    brush: f32,
    color_packed: u32,
}

Finalized_Take :: struct {
    recording_id: uuid.Identifier,
    memory_generation: u64,
    builder_generation: u64,
    serial: u64,
    shape_count: u16,
    actions: []Compact_Recorded_Action,
}

// Borrow one sealed Builder take until a covering user-data batch commits.
Builder_Recording_Save_Ref :: struct {
    recording_id: uuid.Identifier,
    memory_generation: u64,
    required_through_revision: u64,
    title: [recording.RECORDING_NAME_MAX_BYTES]u8,
    title_length: u16,
    actions: []Compact_Recorded_Action,
}

Tool_Mode :: enum u8 {
    None,
    Point,
    Line,
    Circle,
}

Placement_Phase :: enum u8 {
    Idle,
    Hover,
    Held,
    Waiting,
}

Placement_Status :: enum u8 {
    Ready,
    Point_Queued,
    Queue_Full,
    Point_Capacity_Full,
    Failed,
    Line_Queued,
    Line_Capacity_Full,
    Circle_Queued,
    Circle_Capacity_Full,
    Circle_Infeasible,
}

// Identify a point within one Builder generation.
Point_Identity :: struct {
    generation: u64,
    id: u64,
}

// Identify a line within one Builder generation.
Line_Identity :: struct {
    generation: u64,
    id: u64,
}

// Identify a circle within one Builder generation.
Circle_Identity :: struct {
    generation: u64,
    id: u64,
}

Line_Endpoint_Kind :: enum u8 {
    First,
    Second,
}

// Identify one native defining transform without making it a Builder point.
Line_Endpoint_Identity :: struct {
    line: Line_Identity,
    endpoint: Line_Endpoint_Kind,
}

Selection_Kind :: enum u8 {
    None,
    Point,
    Line,
    Circle,
}

// Select one generation-qualified Builder object without ambiguous numeric IDs.
Selection :: struct {
    kind: Selection_Kind,
    point: Point_Identity,
    line: Line_Identity,
    circle: Circle_Identity,
}

// Identify one accepted command within one Builder generation.
Command_Identity :: struct {
    generation: u64,
    id: u64,
}

// Select one operation in the bounded Builder FIFO.
Job_Kind :: enum u8 {
    Construct_Point,
    Edit_Point_Style,
    Hide_Point,
    Show_Point,
    Move_Point,
    Construct_Line,
    Construct_Circle,
    Edit_Line_Style,
    Hide_Line,
    Show_Line,
    Move_Line_Endpoint,
    Move_Line,
    Edit_Circle_Style,
    Hide_Circle,
    Show_Circle,
    Move_Circle,
    Resize_Circle,
}

// Hold the per-field style values captured when a command is accepted.
Point_Style_Edit :: struct {
    color_set: bool,
    color: corecolor.Color_RGBA8,
    brush_set: bool,
    brush_size: f32,
}

// Hold one immutable accepted Builder command.
Job :: struct {
    identity: Command_Identity,
    kind: Job_Kind,
    point: Point_Identity,
    line: Line_Identity,
    circle: Circle_Identity,
    endpoint: Line_Endpoint_Kind,
    position: geometry.Vector3,
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    circle_geometry: Circle_Geometry,
    style: Point_Style_Edit,
}

// Track logical point identity independently of native entity reservation.
Point_State :: enum u8 {
    Pending,
    Constructing,
    Ready,
    Failed,
}

// Retain the captured initial style and current native point projection.
Point_Record :: struct {
    identity: Point_Identity,
    creation_order: u64,
    entity: u64,
    position: geometry.Vector3,
    color: corecolor.Color_RGBA8,
    brush_size: f32,
    visible: bool,
    state: Point_State,
    preview_active: bool,
    preview_position: geometry.Vector3,
    preview_command: Command_Identity,
}

Line_State :: enum u8 {
    Pending,
    Constructing,
    Ready,
    Failed,
}

// Retain the logical line, its native endpoint identities, and captured style.
Line_Record :: struct {
    identity: Line_Identity,
    creation_order: u64,
    first_endpoint: Line_Endpoint_Identity,
    second_endpoint: Line_Endpoint_Identity,
    shape_entity: u64,
    first_entity: u64,
    second_entity: u64,
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    color: corecolor.Color_RGBA8,
    brush_size: f32,
    visible: bool,
    state: Line_State,
    preview_active: bool,
    preview_first: geometry.Vector3,
    preview_second: geometry.Vector3,
    preview_command: Command_Identity,
}

Circle_State :: enum u8 {
    Pending,
    Constructing,
    Ready,
    Failed,
}

Circle_Drag_Kind :: enum u8 {
    Center,
    Radius,
}

// Retain the logical circle, native arc host, and captured construction style.
Circle_Record :: struct {
    identity: Circle_Identity,
    creation_order: u64,
    entity: u64,
    circle_geometry: Circle_Geometry,
    color: corecolor.Color_RGBA8,
    brush_size: f32,
    visible: bool,
    state: Circle_State,
    preview_active: bool,
    preview_geometry: Circle_Geometry,
    preview_command: Command_Identity,
}

// Own the bounded FIFO, shape records, active result, and generation counters.
Runtime :: struct {
    // Generation identity and the shape-world prefix owned by this runtime.
    generation: u64,
    next_command_id: u64,
    next_point_id: u64,
    next_line_id: u64,
    next_circle_id: u64,
    base_entity_count: u32,

    // Bounded accepted-command queue.
    jobs: [BUILDER_JOB_CAPACITY]Job,
    job_head: int,
    job_count: int,

    // Bounded logical shape records.
    points: [BUILDER_POINT_CAPACITY]Point_Record,
    point_count: int,
    lines: [BUILDER_LINE_CAPACITY]Line_Record,
    line_count: int,
    circles: [BUILDER_CIRCLE_CAPACITY]Circle_Record,
    circle_count: int,

    // Native operation currently being applied.
    active_operation: bool,
    active_reservation: operations.Active_Operation_Reservation,
    failed: bool,

    // Current tool and style selection.
    tool: Tool_Mode,
    color: corecolor.Color_RGBA8,
    palette_index: int,
    brush_size: f32,

    // Placement cursor and status.
    placement_phase: Placement_Phase,
    placement_anchor_position: geometry.Vector3,
    placement_position: geometry.Vector3,
    placement_status: Placement_Status,

    // Tool and style captured when a placement gesture starts.
    gesture_active: bool,
    gesture_tool: Tool_Mode,
    gesture_style: Point_Style_Edit,

    // Point drag capture and preview.
    drag_active: bool,
    drag_moved: bool,
    drag_point: Point_Identity,
    drag_press: geometry.Vector2,
    drag_offset: geometry.Vector3,
    drag_original: geometry.Vector3,

    // Line endpoint drag capture and preview.
    line_endpoint_drag_active: bool,
    line_endpoint_drag_moved: bool,
    line_endpoint_drag_line: Line_Identity,
    line_endpoint_drag_endpoint: Line_Endpoint_Kind,
    line_endpoint_drag_press: geometry.Vector2,
    line_endpoint_drag_offset: geometry.Vector3,
    line_endpoint_drag_original: Line_Geometry,
    line_endpoint_drag_preview: Line_Geometry,

    // Whole-line drag capture and preview.
    line_drag_active: bool,
    line_drag_moved: bool,
    line_drag_line: Line_Identity,
    line_drag_press: geometry.Vector2,
    line_drag_pointer: geometry.Vector3,
    line_drag_original: Line_Geometry,
    line_drag_preview: Line_Geometry,

    // Circle handle capture and its uncommitted geometry.
    circle_drag_active: bool,
    circle_drag_moved: bool,
    circle_drag_kind: Circle_Drag_Kind,
    circle_drag_circle: Circle_Identity,
    circle_drag_revision: u64,
    circle_drag_press: geometry.Vector2,
    circle_drag_pointer: geometry.Vector3,
    circle_drag_direction: geometry.Vector3,
    circle_drag_original: Circle_Geometry,
    circle_drag_preview: Circle_Geometry,

    // Selected logical object.
    selected_point: Point_Identity,
    selected_line: Line_Identity,
    selected_circle: Circle_Identity,
    selection: Selection,

    // Selection identities awaiting native operation completion.
    waiting_point: Point_Identity,
    waiting_line: Line_Identity,
    waiting_circle: Circle_Identity,
    selection_revision: u64,

    // In-progress edits for the selected object's style.
    style_draft_point: Point_Identity,
    style_draft_line: Line_Identity,
    style_draft_circle: Circle_Identity,
    style_draft_color: corecolor.Color_RGBA8,
    style_draft_brush_size: f32,
    style_draft_color_dirty: bool,
    style_draft_brush_dirty: bool,

    recording_phase: Recording_Phase,
    recording_memory_generation: u64,
    next_take_serial: u64,
    recording_sealed_bytes: int,
    take_steps: storage.Bounded_Element_Builder(Take_Step),
    stopped_take: Finalized_Take,
}
