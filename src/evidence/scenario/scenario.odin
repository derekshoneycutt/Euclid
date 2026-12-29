package scenario

// Package scenario validates and executes bounded semantic workflows.

import particlemodel "../../particles/model"
import uidust "../../particles/ui_dust"
import settings "../../settings"
import recording "../../animation/recording"
import sharing "../../sharing"
import "../observe"
import trace "../trace"
import json "core:encoding/json"
import "core:math"

SCENARIO_COMMAND_CAPACITY :: 128
SCENARIO_TEXT_CAPACITY :: 768
SCENARIO_NAME_CAPACITY :: 64
SCENARIO_DEFAULT_TIMEOUT_MS :: u32(5_000)
SCENARIO_MAX_TIMEOUT_MS :: u32(60_000)
SCENARIO_SOURCE_MAX_BYTES :: 64 * 1024
SCENARIO_LINE_MAX_BYTES :: 1024

// Stable public scenario spelling paired with its typed evidence identity.
Event_Kind_Entry :: struct {
    name: string,
    kind: trace.Kind,
}

// Stable payload-free action spelling paired with its command identity.
Action_Kind_Entry :: struct {
    name: string,
    kind: Command_Kind,
}

// Event names accepted by `wait_event`; spellings are part of the scenario format.
EVENT_KINDS :: [?]Event_Kind_Entry {
    {
        name = "runtime_ready",
        kind = .Runtime_Ready,
    },
    {
        name = "runtime_reload_committed",
        kind = .Runtime_Reload_Committed,
    },
    {
        name = "runtime_reload_rolled_back",
        kind = .Runtime_Reload_Rolled_Back,
    },
    {
        name = "animation_selected",
        kind = .Animation_Selected,
    },
    {
        name = "animation_reset_committed",
        kind = .Animation_Reset_Committed,
    },
    {
        name = "animation_tick_committed",
        kind = .Animation_Tick_Committed,
    },
    {
        name = "animation_cycle_boundary",
        kind = .Animation_Cycle_Boundary,
    },
    {
        name = "animation_loaded",
        kind = .Animation_Loaded,
    },
    {
        name = "animation_completed",
        kind = .Animation_Completed_Committed,
    },
    {
        name = "animation_completion_failed",
        kind = .Animation_Completed_Rejected,
    },
    {
        name = "terminal_session_ready",
        kind = .Terminal_Session_Ready,
    },
    {
        name = "terminal_raster_published",
        kind = .Terminal_Raster_Published,
    },
    {
        name = "terminal_live_highlight_published",
        kind = .Terminal_Live_Highlight_Published,
    },
    {
        name = "terminal_history_highlight_published",
        kind = .Terminal_History_Highlight_Published,
    },
    {
        name = "terminal_highlight_discarded",
        kind = .Terminal_Highlight_Discarded,
    },
    {
        name = "terminal_highlight_failed",
        kind = .Terminal_Highlight_Failed,
    },
    {
        name = "animation_frame_presented",
        kind = .Animation_Frame_Presented,
    },
    {
        name = "animation_playback_completed",
        kind = .Animation_Playback_Completed,
    },
    {
        name = "dust_emission_committed",
        kind = .Dust_Emission_Committed,
    },
    {
        name = "scene_batch_committed",
        kind = .Scene_Batch_Committed,
    },
    {
        name = "recording_playback_action_completed",
        kind = .Recording_Playback_Action_Completed,
    },
    {
        name = "recording_playback_completed",
        kind = .Recording_Playback_Completed,
    },
    {
        name = "constraint_solve_completed",
        kind = .Constraint_Solve_Completed,
    },
    {
        name = "arc_geometry_committed",
        kind = .Arc_Geometry_Committed,
    },
    {
        name = "trochoid_frontier_committed",
        kind = .Trochoid_Frontier_Committed,
    },
    {
        name = "trochoid_tool_parameter_committed",
        kind = .Trochoid_Tool_Parameter_Committed,
    },
    {
        name = "cycloid_frontier_committed",
        kind = .Cycloid_Frontier_Committed,
    },
    {
        name = "parabola_frontier_committed",
        kind = .Parabola_Frontier_Committed,
    },
    {
        name = "hyperbola_frontier_committed",
        kind = .Hyperbola_Frontier_Committed,
    },
    {
        name = "shape_orientation_committed",
        kind = .Shape_Orientation_Committed,
    },
    {
        name = "cycloid_tool_parameter_committed",
        kind = .Cycloid_Tool_Parameter_Committed,
    },
    {
        name = "presentation_cleared",
        kind = .Presentation_Cleared,
    },
    {
        name = "presentation_superseded",
        kind = .Presentation_Superseded,
    },
    {
        name = "presentation_semantic_published",
        kind = .Presentation_Semantic_Published,
    },
    {
        name = "dynview_published",
        kind = .Dynview_Published,
    },
    {
        name = "frame_presented",
        kind = .Frame_Presented,
    },
    {
        name = "capture_completed",
        kind = .Capture_Completed,
    },
    {
        name = "gif_completed",
        kind = .Gif_Completed,
    },
    {
        name = "library_search_committed",
        kind = .Library_Search_Committed,
    },
    {
        name = "checkpoint_stored",
        kind = .Checkpoint_Stored,
    },
    {
        name = "runtime_shutdown_complete",
        kind = .Runtime_Shutdown_Complete,
    },
    {
        name = "settings_save_submitted",
        kind = .Settings_Save_Submitted,
    },
    {
        name = "settings_save_committed",
        kind = .Settings_Save_Committed,
    },
    {
        name = "settings_save_failed",
        kind = .Settings_Save_Failed,
    },
}

// Stable semantic operation represented by one validated scenario command.
Command_Kind :: enum u8 {
    Reset_Animation,
    Select_Animation,
    Reload_Runtime,
    Inject_Reload_Failure,
    Type_Text,
    Activate_Terminal_Link,
    Type_Library_Name,
    Type_Collection_Note,
    Key,
    Pause_Simulation,
    Resume_Simulation,
    Pause_Animation,
    Resume_Animation,
    Emit_Dust,
    Contact_Dust,
    Kick_Dust,
    Set_View_Content,
    Set_View_Scroll,
    Set_Splitters,
    Set_Inspection_View,
    Set_Library_Search,
    Apply_Library_Search_Suggestion,
    Clear_Library_Search,
    Request_Screenshot,
    Start_Gif,
    Stop_Gif,
    Wait_Event,
    Wait_State,
    Wait_Terminal_Contains,
    Wait_Terminal_History_Idle,
    Wait_Terminal_Explorer,
    Assert_Terminal_Editor,
    Assert_Terminal_Preview,
    Confirm_Terminal_History_Delete,
    Assert_State,
    Assert_Focus,
    Assert_Library_Search,
    Assert_Terminal_Contains,
    Checkpoint,
    Allocation_Checkpoint,
    Assert_Allocation_Baseline,
    Assert_No_Bad_Frees,
    Shutdown,
    Set_Setting,
    Assert_Setting,
    Favorite_Control,
    Library_Placement,
    Assert_Favorites,
    Set_Arrival_Style,
    Pause_Construction,
    Resume_Construction,
    Show_Completed,
    Set_Exercise_Header,
    Hide_Exercise_Header,
    Expand_Exercise_Header,
    Set_Exercise_Header_Scroll,
    Assert_Exercise_Header,
    Builder_Pointer,
    Builder_Control,
    Wait_Builder,
    Assert_Builder,
}

Builder_Pointer_Action :: enum u8 {
    Hover,
    Press,
    Hold,
    Release,
    Wheel_Up,
    Wheel_Down,
}

Builder_Control_Action :: enum u8 {
    Focus,
    Activate,
    Increment,
    Decrement,
    Scroll_Up,
    Scroll_Down,
}

Builder_Control :: enum u8 {
    Tool,
    Line_Tool,
    Circle_Tool,
    Start_Recording,
    Stop_Recording,
    Select,
    Palette0,
    Palette1,
    Palette2,
    Palette3,
    Brush,
    Hide,
    Show,
    Surface,
}

Builder_Point_State :: enum u8 {
    Pending,
    Constructing,
    Ready,
    Failed,
}

Builder_Queue_Kind :: enum u8 {
    Construct,
    Edit_Style,
    Hide,
    Show,
    Move,
    Construct_Line,
    Edit_Line_Style,
    Hide_Line,
    Show_Line,
    Move_Line_Endpoint,
    Move_Line,
    Construct_Circle,
    Edit_Circle_Style,
    Hide_Circle,
    Show_Circle,
    Move_Circle,
    Resize_Circle,
}

Builder_Placement_Phase :: enum u8 {
    Idle,
    Hover,
    Held,
    Waiting,
}

Builder_Recording_Phase :: enum u8 {
    Idle,
    Recording,
    Stopped,
}

Builder_Placement_Status :: enum u8 {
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

Builder_Tool_Mode :: enum u8 {
    None,
    Point,
    Line,
    Circle,
}

Builder_Line_Endpoint :: enum u8 {
    First,
    Second,
}

Builder_Point_Observation :: struct {
    id: u64,
    state: Builder_Point_State,
    position: [3]f32,
    color: [4]u8,
    brush_size: f32,
    visible: bool,
}

Builder_Line_Observation :: struct {
    id: u64,
    state: Builder_Point_State,
    first_position: [3]f32,
    second_position: [3]f32,
    color: [4]u8,
    brush_size: f32,
    visible: bool,
}

Builder_Circle_Geometry_Observation :: struct {
    id: u64,
    center: [3]f32,
    radius: f32,
}

Builder_Circle_Observation :: struct {
    geometry: Builder_Circle_Geometry_Observation,
    state: Builder_Point_State,
    color: [4]u8,
    brush_size: f32,
    visible: bool,
}

Builder_Queue_Observation :: struct {
    command_id: u64,
    kind: Builder_Queue_Kind,
    point_id: u64,
    line_id: u64,
    circle_id: u64,
    endpoint_present: bool,
    endpoint: Builder_Line_Endpoint,
}

Builder_Observation :: struct {
    generation: u64,
    point_count: int,
    line_count_present: bool,
    line_count: int,
    circle_count_present: bool,
    circle_count: int,
    queue_count: int,
    selected_point_id: u64,
    selected_line_present: bool,
    selected_line_id: u64,
    selected_circle_present: bool,
    selected_circle_id: u64,
    failed: bool,
    phase_present: bool,
    phase: Builder_Placement_Phase,
    status_present: bool,
    status: Builder_Placement_Status,
    tool_present: bool,
    tool: Builder_Tool_Mode,
    recording_phase_present: bool,
    recording_phase: Builder_Recording_Phase,
    take_step_count_present: bool,
    take_step_count: int,
    recorded_shape_count_present: bool,
    recorded_shape_count: int,
    save_available_present: bool,
    save_available: bool,
    point_present: bool,
    point: Builder_Point_Observation,
    line_present: bool,
    line: Builder_Line_Observation,
    circle_present: bool,
    circle: Builder_Circle_Observation,
    circle_preview_present: bool,
    circle_preview: Builder_Circle_Geometry_Observation,
    queue_head_present: bool,
    queue_head: Builder_Queue_Observation,
}

Builder_Pointer_Request :: struct {
    position: [2]f32,
    action: Builder_Pointer_Action,
}

Builder_Control_Request :: struct {
    control: Builder_Control,
    action: Builder_Control_Action,
}

// Payload-free action names accepted by the `do` scenario field.
ACTION_KINDS :: [?]Action_Kind_Entry {
    {
        name = "reset_animation",
        kind = .Reset_Animation,
    },
    {
        name = "reload_runtime",
        kind = .Reload_Runtime,
    },
    {
        name = "pause_simulation",
        kind = .Pause_Simulation,
    },
    {
        name = "resume_simulation",
        kind = .Resume_Simulation,
    },
    {
        name = "pause_animation",
        kind = .Pause_Animation,
    },
    {
        name = "resume_animation",
        kind = .Resume_Animation,
    },
    {
        name = "pause_construction",
        kind = .Pause_Construction,
    },
    {
        name = "resume_construction",
        kind = .Resume_Construction,
    },
    {
        name = "show_completed",
        kind = .Show_Completed,
    },
    {
        name = "kick_dust",
        kind = .Kick_Dust,
    },
    {
        name = "stop_gif",
        kind = .Stop_Gif,
    },
    {
        name = "hide_exercise_header",
        kind = .Hide_Exercise_Header,
    },
    {
        name = "expand_exercise_header",
        kind = .Expand_Exercise_Header,
    },
}

// Canonical presentation MIME accepted by scenario-authored view content.
View_Content_Mime :: enum u8 {
    Text_Plain,
    Text_Latex,
}

// Supported endpoints of the debug inspection-view control.
Inspection_View_Target :: enum u8 {
    Isometric,
    Top,
}

// Deterministic spatial layout used by one scenario dust emission.
Dust_Distribution :: enum u8 {
    Point,
    Disc,
    Grid,
}

// Stable reason a bounded JSON Lines source could not become a complete program.
Parse_Error :: enum u8 {
    None,
    Too_Many_Commands,
    Invalid_Json,
    Invalid_Command,
    Text_Too_Long,
    Name_Too_Long,
    Invalid_Timeout,
    Source_Too_Long,
    Line_Too_Long,
}

// Lifecycle of one runner from initialization through a terminal outcome.
//
// Inconclusive means required evidence was unavailable, not that behavior passed
// or failed.
Run_Status :: enum u8 {
    Ready,
    Running,
    Passed,
    Failed,
    Inconclusive,
}

// Fixed inline storage for a command payload or predicate name.
//
// The initialized prefix is not NUL-terminated; count selects the valid bytes.
Text :: struct {
    // Inline bytes and initialized prefix length.
    bytes: [SCENARIO_TEXT_CAPACITY]u8,
    count: int,
}

// Fixed inline storage for an action alias or correlation reference.
//
// The initialized prefix is not NUL-terminated; count selects the valid bytes.
Name :: struct {
    // Inline bytes and initialized prefix length.
    bytes: [SCENARIO_NAME_CAPACITY]u8,
    count: int,
}

// Fully validated, allocation-free scenario instruction.
Command :: struct {
    // Operation identity and its inline payload or predicate text.
    kind: Command_Kind,
    text: Text,
    view_content_mime: View_Content_Mime,
    inspection_view_target: Inspection_View_Target,

    // Optional produced alias and alias required by a later event wait.
    alias: Name,
    correlation: Name,

    // Bounded wait duration in milliseconds; nonwait commands leave this zero.
    timeout_ms: u32,

    // Optional one-based animation frame selected by an event wait.
    frame_number: u32,

    // Fixed numeric payload used by display-owned viewport actions.
    value: f32,
    secondary_value: f32,
    tertiary_value: f32,
    dust_count: u32,
    dust_seed: u64,
    dust_distribution: Dust_Distribution,
    key_shift: bool,
    key_control: bool,
    key_alt: bool,
    key_primary: bool,
    setting_id: settings.Setting_Id,
    setting_value: settings.Setting_Value,
    arrival_style: uidust.Ui_Dust_Arrival_Style,
    terminal_editor: Terminal_Editor_Expectation,
    builder_pointer: Builder_Pointer_Request,
    builder_control: Builder_Control_Request,
    builder_observation: Builder_Observation,
}

// Stable scenario spelling for one retained presentation arrival policy.
Arrival_Style_Entry :: struct {
    name: string,
    style: uidust.Ui_Dust_Arrival_Style,
}

// Debug-only arrival overrides; this is not a preference or persisted setting.
ARRIVAL_STYLES :: [?]Arrival_Style_Entry {
    {
        name = "immediate",
        style = .Immediate,
    },
    {
        name = "fade",
        style = .Fade,
    },
    {
        name = "falling_ink",
        style = .Falling_Ink,
    },
    {
        name = "draw_in",
        style = .Draw_In,
    },
}

// Temporary decoded payload for one exact view-content action object.
Raw_View_Content :: struct {
    mime: string,
    source: string,
}

// Temporary decoded payload for one exact scenario dust emission.
Raw_Dust_Emission :: struct {
    distribution: string,
    count: i64,
    x: f64,
    y: f64,
    radius: f64,
    seed: u64,
}

// Temporary decoded payload for one exact scenario dust contact.
Raw_Dust_Contact :: struct {
    x: f64,
    y: f64,
}

Raw_Builder_Pointer :: struct {
    x: f64,
    y: f64,
    action: string,
}

Raw_Builder_Control :: struct {
    name: string,
    action: string,
}

Raw_Builder_Point_Observation :: struct {
    id: u64,
    state: string,
    x: f64,
    y: f64,
    z: f64,
    r: i64,
    g: i64,
    b: i64,
    a: i64,
    brush_size: f64,
    visible: bool,
}

Raw_Builder_Line_Observation :: struct {
    id: u64,
    state: string,
    first_x: f64,
    first_y: f64,
    first_z: f64,
    second_x: f64,
    second_y: f64,
    second_z: f64,
    r: i64,
    g: i64,
    b: i64,
    a: i64,
    brush_size: f64,
    visible: bool,
}

Raw_Builder_Circle_Geometry :: struct {
    id: u64,
    center_x: f64,
    center_y: f64,
    center_z: f64,
    radius: f64,
}

Raw_Builder_Circle_Observation :: struct {
    id: u64,
    center_x: f64,
    center_y: f64,
    center_z: f64,
    radius: f64,
    state: string,
    r: i64,
    g: i64,
    b: i64,
    a: i64,
    brush_size: f64,
    visible: bool,
}

Raw_Builder_Queue_Observation :: struct {
    command_id: u64,
    kind: string,
    point_id: u64,
    line_id: u64,
    circle_id: u64,
    endpoint: string,
}

Raw_Builder_Observation :: struct {
    generation: u64,
    point_count: i64,
    line_count: i64,
    circle_count: i64,
    queue_count: i64,
    selected_point: u64,
    selected_line: u64,
    selected_circle: u64,
    failed: bool,
    phase: string,
    status: string,
    tool: string,
    recording_phase: string,
    take_step_count: i64,
    recorded_shape_count: i64,
    save_available: bool,
    point: Raw_Builder_Point_Observation,
    line: Raw_Builder_Line_Observation,
    circle: Raw_Builder_Circle_Observation,
    circle_preview: Raw_Builder_Circle_Geometry,
    queue_head: Raw_Builder_Queue_Observation,
}

// Fixed-capacity scenario program produced from one complete JSON Lines source.
Program :: struct {
    // Command storage; only the count-selected prefix is initialized.
    commands: [SCENARIO_COMMAND_CAPACITY]Command,
    count: int,
}

// Runtime binding from one inline scenario name to an existing correlation ID.
Alias :: struct {
    name: Name,
    correlation: trace.Identity,
}

// Result returned by one synchronous owner-routed scenario action.
Action_Result :: struct {
    accepted: bool,
    correlation: trace.Identity,
}

// Synchronous runtime action boundary used by the runner.
Action_Proc :: proc(user_data: rawptr, command: ^Command) -> Action_Result

// Optional runtime action destination supplied by the owner control loop.
Action_Sink :: struct {
    // Opaque state interpreted exclusively by the callback implementation.
    user_data: rawptr,

    // Synchronous action callback; nil leaves ordinary actions without correlation.
    issue: Action_Proc,
}

// Borrowed observations and action boundary for one runner advancement.
Runner_Frame :: struct {
    now_ns: u64,
    events: []trace.Event,
    display: observe.Display,
    actions: Action_Sink,
}

// Owner-controlled execution state for one validated fixed program.
Runner :: struct {
    // Immutable command program copied into the runner at initialization.
    program: Program,

    // Bounded action-alias registry; only the alias_count prefix is initialized.
    aliases: [SCENARIO_COMMAND_CAPACITY]Alias,
    alias_count: int,

    // Lifecycle and next command index. Terminal statuses are sticky.
    status: Run_Status,
    step: int,

    // Cursor into the cumulative trace snapshot and active monotonic wait deadline.
    trace_cursor: int,
    deadline_ns: u64,

    // Cumulative assertion and failure evidence for the current run.
    assertion_count: u32,
    failure_count: u32,
}

// Temporary JSON decoding shape for exactly one source line.
//
// Action fields are mutually exclusive after validation. Dynamic strings borrow
// decoder-managed storage only until command_from_raw copies accepted values inline.
Raw_Command :: struct {
    // Named payload-free action selected through the public `do` field.
    action: string `json:"do"`,

    // Text-bearing runtime and capture actions.
    select_animation: string,
    inject_reload_failure: string,
    type_text: string `json:"type"`,
    type_library_name: string,
    type_collection_note: string,
    screenshot: string,
    start_gif: string,
    set_arrival_style: string,
    set_inspection_view: string,
    set_exercise_header: string,
    activate_terminal_link: string,
    set_library_search: string,
    favorite_control: string,
    library_placement: string,
    assert_favorites: string,
    apply_library_search_suggestion: bool,
    clear_library_search: bool,
    set_view_content: Raw_View_Content,
    emit_dust: Raw_Dust_Emission,
    contact_dust: Raw_Dust_Contact,
    builder_pointer: Raw_Builder_Pointer,
    builder_control: Raw_Builder_Control,
    wait_builder: Raw_Builder_Observation,
    assert_builder: Raw_Builder_Observation,

    // Event waits and display-state predicates.
    wait_event: string,
    wait_state: string,
    wait_terminal_contains: string,
    wait_terminal_history_idle: bool,
    wait_terminal_explorer: string,
    assert_terminal_preview: string,
    confirm_terminal_history_delete: string,
    assert_state: string,
    assert_focus: string,
    assert_library_search: string,
    assert_terminal_contains: string,
    assert_exercise_header: string,

    // State checkpoint action.
    checkpoint: string,

    // Allocation checkpoint and assertion actions.
    allocation_checkpoint: string,
    assert_allocation_baseline: string,
    assert_no_bad_frees: bool,

    // Optional produced alias, event correlation reference, and wait bound.
    alias: string `json:"as"`,
    correlation: string,
    timeout_ms: u32,
    frame_number: u32,

    // Payload-free terminal action represented directly in JSON.
    shutdown: bool,
}

// Temporary decoded representations and stable outcome for one JSONL line.
Scenario_Parsed_Line :: struct {
    raw: Raw_Command,
    value: json.Value,
    root: json.Object,
    error: Parse_Error,
}

// Decode canonical startup enum names for read-only setting assertions.
scenario_setting_enum :: proc(
    id: settings.Setting_Id, name: string) -> (settings.Setting_Value, bool) {
    if id == .Window_Mode {
        switch name {
        case "fixed":
            return settings.window_mode_value(.Fixed), true
        case "resizable":
            return settings.window_mode_value(.Resizable), true
        }
    } else if id == .Window_Layout {
        switch name {
        case "auto":
            return settings.layout_preference_value(.Auto), true
        case "landscape":
            return settings.layout_preference_value(.Landscape), true
        case "portrait":
            return settings.layout_preference_value(.Portrait), true
        }
    }
    return {}, false
}

// Decode a canonical preference scalar without accepting lossy numeric conversion.
scenario_setting_scalar :: proc(
    id: settings.Setting_Id, value: json.Value) -> (settings.Setting_Value, bool) {
    result: settings.Setting_Value
    #partial switch scalar in value {
    case bool:
        result = settings.boolean_value(scalar)
    case json.Integer:
        if scalar < json.Integer(min(int)) || scalar > json.Integer(max(int)) {
            return {}, false
        }
        result = settings.integer_value(int(scalar))
    case string:
        return scenario_setting_enum(id, scalar)
    case:
        return {}, false
    }
    return result, settings.valid_setting_value(id, result)
}

// Validate an exact key/value payload against the existing typed setting registry.
scenario_setting_payload :: proc(
    value: json.Value, command: ^Command) -> bool {
    payload, object_ok := value.(json.Object)
    if !object_ok || len(payload) != 2 {
        return false
    }
    key_value, key_present := payload["key"]
    scalar, value_present := payload["value"]
    key, key_ok := key_value.(string)
    if !key_present || !value_present || !key_ok {
        return false
    }
    for definition in settings.SETTING_DEFINITIONS {
        if len(key) != len(definition.namespace) + len(definition.key) + 1 ||
            key[:len(definition.namespace)] != definition.namespace ||
            key[len(definition.namespace)] != '.' ||
            key[len(definition.namespace) + 1:] != definition.key {
            continue
        }
        decoded, valid := scenario_setting_scalar(definition.id, scalar)
        if !valid {
            return false
        }
        command^.setting_id = definition.id
        command^.setting_value = decoded
        return true
    }
    return false
}

// Select one typed settings action while retaining exact-one command validation.
scenario_setting_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    selected := 0
    fields := [?]string{"set_setting", "assert_setting"}
    for field in fields {
        if value, present := root[field]; present {
            if !scenario_setting_payload(value, command) {
                return 0, false
            }
            command^.kind = .Set_Setting if field == "set_setting" else .Assert_Setting
            selected += 1
        }
    }
    return selected, true
}

//   Decode one exact MIME-bearing view-content action from the parsed root object.
scenario_view_content_action_select :: proc(
    root: json.Object, raw: Raw_Command, command: ^Command) -> (int, bool) {
    value, present := root["set_view_content"]
    if !present {
        return 0, true
    }
    payload, payload_ok := value.(json.Object)
    if !payload_ok || len(payload) != 2 {
        return 0, false
    }
    _, mime_present := payload["mime"]
    _, source_present := payload["source"]
    if !mime_present || !source_present {
        return 0, false
    }
    switch raw.set_view_content.mime {
    case "text/plain":
        command^.view_content_mime = .Text_Plain
    case "text/latex":
        command^.view_content_mime = .Text_Latex
    case:
        return 0, false
    }
    content, copied := text_copy(raw.set_view_content.source)
    if !copied {
        return 0, false
    }
    command^.kind = .Set_View_Content
    command^.text = content
    return 1, true
}

// Decode one stable public dust-distribution spelling.
scenario_dust_distribution :: proc(name: string) -> (Dust_Distribution, bool) {
    switch name {
    case "point":
        return .Point, true
    case "disc":
        return .Disc, true
    case "grid":
        return .Grid, true
    }
    return {}, false
}

// Copy validated dust-emission geometry and identity into one command.
scenario_apply_dust_emission :: proc(
    raw: Raw_Dust_Emission, payload: json.Object, command: ^Command) -> bool {
    distribution, distribution_ok := scenario_dust_distribution(raw.distribution)
    x, x_ok := scenario_json_f32(payload["x"])
    y, y_ok := scenario_json_f32(payload["y"])
    radius, radius_ok := scenario_json_f32(payload["radius"])
    if !x_ok || !y_ok || !radius_ok || x < 0 || x > 1 || y < 0 || y > 1 ||
        radius < 0 || radius > 1 || raw.count <= 0 ||
        raw.count > i64(max(u32)) || !distribution_ok {
        return false
    }
    command^.kind = .Emit_Dust
    command^.dust_distribution = distribution
    command^.value = x
    command^.secondary_value = y
    command^.tertiary_value = radius
    command^.dust_count = u32(raw.count)
    command^.dust_seed = raw.seed
    return true
}

// Decode one exact bounded scenario dust-emission action.
scenario_dust_emission_action_select :: proc(
    root: json.Object, raw: Raw_Command, command: ^Command) -> (int, bool) {
    value, present := root["emit_dust"]
    if !present {
        return 0, true
    }
    payload, payload_ok := value.(json.Object)
    if !payload_ok || len(payload) != 6 {
        return 0, false
    }
    required := [?]string{"distribution", "count", "x", "y", "radius", "seed"}
    for field in required {
        if _, found := payload[field]; !found {
            return 0, false
        }
    }
    if !scenario_apply_dust_emission(raw.emit_dust, payload, command) {
        return 0, false
    }
    return 1, true
}

// Decode one exact bounded scenario dust-contact action.
scenario_dust_contact_action_select :: proc(
    root: json.Object, raw: Raw_Command, command: ^Command) -> (int, bool) {
    value, present := root["contact_dust"]
    if !present {
        return 0, true
    }
    payload, payload_ok := value.(json.Object)
    if !payload_ok || len(payload) != 2 {
        return 0, false
    }
    x_value, x_present := payload["x"]
    y_value, y_present := payload["y"]
    if !x_present || !y_present {
        return 0, false
    }
    x, x_ok := scenario_json_f32(x_value)
    y, y_ok := scenario_json_f32(y_value)
    if !x_ok || !y_ok || x < 0 || x > 1 || y < 0 || y > 1 {
        return 0, false
    }
    command^.kind = .Contact_Dust
    command^.value = x
    command^.secondary_value = y
    return 1, true
}

// Decode one bounded absolute pointer sample used by ordinary Builder input routing.
scenario_builder_pointer_action_select :: proc(
    root: json.Object, raw: Raw_Builder_Pointer,
    command: ^Command) -> (int, bool) {
    value, present := root["builder_pointer"]
    if !present {
        return 0, true
    }
    payload, valid := value.(json.Object)
    testfields := [?]string{"x", "y", "action"}
    if !valid || !scenario_json_object_has_exact_fields(payload, testfields[:]) {
        return 0, false
    }
    x, x_valid := scenario_json_f32(payload["x"])
    y, y_valid := scenario_json_f32(payload["y"])
    if _, found := payload["x"]; !found {
        return 0, false
    }
    if _, found := payload["y"]; !found {
        return 0, false
    }
    if !x_valid || !y_valid || abs(x) > 16_384 || abs(y) > 16_384 {
        return 0, false
    }
    pointer_action, action_valid := scenario_builder_pointer_action(raw.action)
    if !action_valid {
        return 0, false
    }
    command^.kind = .Builder_Pointer
    command^.builder_pointer = {
        position = {x, y},
        action = pointer_action,
    }
    return 1, true
}

// Decode one supported pointer gesture name for the Builder scenario action.
scenario_builder_pointer_action :: proc(
    name: string) -> (Builder_Pointer_Action, bool) {
    switch name {
    case "hover":
        return .Hover, true
    case "press":
        return .Press, true
    case "hold":
        return .Hold, true
    case "release":
        return .Release, true
    case "wheel_up":
        return .Wheel_Up, true
    case "wheel_down":
        return .Wheel_Down, true
    }
    return {}, false
}

// Decode a stable Builder semantic-control name and operation.
scenario_builder_control_action_select :: proc(
    root: json.Object, raw: Raw_Builder_Control,
    command: ^Command) -> (int, bool) {
    value, present := root["builder_control"]
    if !present {
        return 0, true
    }
    payload, valid := value.(json.Object)
    testfields := [?]string{"name", "action"}
    if !valid || !scenario_json_object_has_exact_fields(payload, testfields[:]) {
        return 0, false
    }
    control, control_valid := scenario_builder_control(raw.name)
    action, action_valid := scenario_builder_control_action(raw.action)
    if !control_valid || !action_valid {
        return 0, false
    }
    command^.kind = .Builder_Control
    command^.builder_control = {
        control = control,
        action = action,
    }
    return 1, true
}

// Resolve the bounded public Builder control vocabulary.
scenario_builder_control :: proc(name: string) -> (Builder_Control, bool) {
    switch name {
    case "tool":
        return .Tool, true
    case "line_tool":
        return .Line_Tool, true
    case "circle_tool":
        return .Circle_Tool, true
    case "start_recording":
        return .Start_Recording, true
    case "stop_recording":
        return .Stop_Recording, true
    case "select":
        return .Select, true
    case "palette_0":
        return .Palette0, true
    case "palette_1":
        return .Palette1, true
    case "palette_2":
        return .Palette2, true
    case "palette_3":
        return .Palette3, true
    case "brush":
        return .Brush, true
    case "hide":
        return .Hide, true
    case "show":
        return .Show, true
    case "surface":
        return .Surface, true
    }
    return {}, false
}

// Resolve accessible operations supported by Builder controls.
scenario_builder_control_action :: proc(
    name: string) -> (Builder_Control_Action, bool) {
    switch name {
    case "focus":
        return .Focus, true
    case "activate":
        return .Activate, true
    case "increment":
        return .Increment, true
    case "decrement":
        return .Decrement, true
    case "scroll_up":
        return .Scroll_Up, true
    case "scroll_down":
        return .Scroll_Down, true
    }
    return {}, false
}

// Resolve one required stable Builder point-state spelling.
scenario_builder_point_state :: proc(
    name: string) -> (Builder_Point_State, bool) {
    switch name {
    case "pending":
        return .Pending, true
    case "constructing":
        return .Constructing, true
    case "ready":
        return .Ready, true
    case "failed":
        return .Failed, true
    }
    return {}, false
}

// Resolve one required Builder FIFO command spelling.
scenario_builder_queue_kind :: proc(
    name: string) -> (Builder_Queue_Kind, bool) {
    switch name {
    case "construct":
        return .Construct, true
    case "construct_line":
        return .Construct_Line, true
    case "edit_style":
        return .Edit_Style, true
    case "edit_line_style":
        return .Edit_Line_Style, true
    case "hide":
        return .Hide, true
    case "hide_line":
        return .Hide_Line, true
    case "show":
        return .Show, true
    case "show_line":
        return .Show_Line, true
    case "move":
        return .Move, true
    case "move_line_endpoint":
        return .Move_Line_Endpoint, true
    case "move_line":
        return .Move_Line, true
    case "construct_circle":
        return .Construct_Circle, true
    case "edit_circle_style":
        return .Edit_Circle_Style, true
    case "hide_circle":
        return .Hide_Circle, true
    case "show_circle":
        return .Show_Circle, true
    case "move_circle":
        return .Move_Circle, true
    case "resize_circle":
        return .Resize_Circle, true
    }
    return {}, false
}

// Resolve one optional placement phase for exact transient-state observations.
scenario_builder_phase :: proc(
    name: string) -> (Builder_Placement_Phase, bool) {
    switch name {
    case "idle":
        return .Idle, true
    case "hover":
        return .Hover, true
    case "held":
        return .Held, true
    case "waiting":
        return .Waiting, true
    }
    return {}, false
}

// Resolve one optional placement status for failure and handoff observations.
scenario_builder_status :: proc(
    name: string) -> (Builder_Placement_Status, bool) {
    switch name {
    case "ready":
        return .Ready, true
    case "point_queued":
        return .Point_Queued, true
    case "line_queued":
        return .Line_Queued, true
    case "queue_full":
        return .Queue_Full, true
    case "point_capacity_full":
        return .Point_Capacity_Full, true
    case "line_capacity_full":
        return .Line_Capacity_Full, true
    case "circle_queued":
        return .Circle_Queued, true
    case "circle_capacity_full":
        return .Circle_Capacity_Full, true
    case "circle_infeasible":
        return .Circle_Infeasible, true
    case "failed":
        return .Failed, true
    }
    return {}, false
}

// Resolve one optional point-tool mode for accessible toolbar observations.
scenario_builder_tool :: proc(name: string) -> (Builder_Tool_Mode, bool) {
    switch name {
    case "none":
        return .None, true
    case "point":
        return .Point, true
    case "line":
        return .Line, true
    case "circle":
        return .Circle, true
    }
    return {}, false
}

// Validate and copy one exact generation/queue/selection expectation.
scenario_builder_observation_action_select :: proc(
    root: json.Object, field: string, raw: Raw_Builder_Observation,
    kind: Command_Kind, command: ^Command) -> (int, bool) {
    value, present := root[field]
    if !present {
        return 0, true
    }
    payload, valid := value.(json.Object)
    if !valid || !scenario_builder_observation_fields_valid(payload) ||
        raw.point_count < 0 || raw.point_count > 128 ||
        raw.line_count < 0 || raw.line_count > 64 ||
        raw.circle_count < 0 || raw.circle_count > 64 ||
        raw.queue_count < 0 || raw.queue_count > 32 {
        return 0, false
    }
    observation: Builder_Observation = {
        generation = raw.generation,
        point_count = int(raw.point_count),
        queue_count = int(raw.queue_count),
        selected_point_id = raw.selected_point,
        failed = raw.failed,
    }
    scenario_builder_observation_counts(payload, raw, &observation)
    if !scenario_builder_observation_optional_fields(payload, raw, &observation) {
        return 0, false
    }
    if !scenario_builder_observation_details(payload, raw, &observation) {
        return 0, false
    }
    command^.kind = kind
    command^.builder_observation = observation
    return 1, true
}

// Copy optional shape counts and selection IDs when explicitly requested.
scenario_builder_observation_counts :: proc(
    payload: json.Object, raw: Raw_Builder_Observation,
    observation: ^Builder_Observation) {
    if _, found := payload["line_count"]; found {
        observation^.line_count = int(raw.line_count)
        observation^.line_count_present = true
    }
    if _, found := payload["selected_line"]; found {
        observation^.selected_line_id = raw.selected_line
        observation^.selected_line_present = true
    }
    if _, found := payload["circle_count"]; found {
        observation^.circle_count = int(raw.circle_count)
        observation^.circle_count_present = true
    }
    if _, found := payload["selected_circle"]; found {
        observation^.selected_circle_id = raw.selected_circle
        observation^.selected_circle_present = true
    }
}

// Decode optional point, line, and queue-head details for one observation.
scenario_builder_observation_details :: proc(
    payload: json.Object, raw: Raw_Builder_Observation,
    observation: ^Builder_Observation) -> bool {
    if _, found := payload["point"]; found {
        point, valid := scenario_builder_point_observation(
            payload, raw.point)
        if !valid {
            return false
        }
        observation^.point = point
        observation^.point_present = true
    }
    if _, found := payload["line"]; found {
        line, valid := scenario_builder_line_observation(payload, raw.line)
        if !valid {
            return false
        }
        observation^.line = line
        observation^.line_present = true
    }
    if !scenario_builder_circle_observation_details(payload, raw, observation) {
        return false
    }
    if _, found := payload["queue_head"]; found {
        queue_head, valid := scenario_builder_queue_observation(
            payload, raw.queue_head)
        if !valid {
            return false
        }
        observation^.queue_head = queue_head
        observation^.queue_head_present = true
    }
    return true
}

// Decode committed and transient Circle observations independently.
scenario_builder_circle_observation_details :: proc(
    payload: json.Object, raw: Raw_Builder_Observation,
    observation: ^Builder_Observation) -> bool {
    if _, found := payload["circle"]; found {
        circle, valid := scenario_builder_circle_observation(payload, raw.circle)
        if !valid {
            return false
        }
        observation^.circle = circle
        observation^.circle_present = true
    }
    if value, found := payload["circle_preview"]; found {
        preview_payload, valid := value.(json.Object)
        fields := [?]string{"id", "center_x", "center_y", "center_z", "radius"}
        if !valid || !scenario_json_object_has_exact_fields(preview_payload, fields[:]) {
            return false
        }
        preview, geometry_valid := scenario_builder_circle_geometry(raw.circle_preview)
        if !geometry_valid {
            return false
        }
        observation^.circle_preview = preview
        observation^.circle_preview_present = true
    }
    return true
}

// Validate the full committed Circle record requested by a scenario.
scenario_builder_circle_observation :: proc(
    payload: json.Object,
    raw: Raw_Builder_Circle_Observation) -> (Builder_Circle_Observation, bool) {
    value, found := payload["circle"]
    circle_payload, valid := value.(json.Object)
    fields := [?]string{
        "id", "center_x", "center_y", "center_z", "radius", "state",
        "r", "g", "b", "a", "brush_size", "visible",
    }
    if !found || !valid ||
        !scenario_json_object_has_exact_fields(circle_payload, fields[:]) {
        return {}, false
    }
    geometry, geometry_valid := scenario_builder_circle_geometry({
        id = raw.id,
        center_x = raw.center_x,
        center_y = raw.center_y,
        center_z = raw.center_z,
        radius = raw.radius,
    })
    state, state_valid := scenario_builder_point_state(raw.state)
    brush_size := f32(raw.brush_size)
    if !geometry_valid || !state_valid || math.is_nan(f64(brush_size)) ||
        math.is_inf(f64(brush_size), 0) ||
        brush_size < 0 || raw.r < 0 || raw.r > 255 || raw.g < 0 || raw.g > 255 ||
        raw.b < 0 || raw.b > 255 || raw.a < 0 || raw.a > 255 {
        return {}, false
    }
    return {
        geometry = geometry,
        state = state,
        color = {u8(raw.r), u8(raw.g), u8(raw.b), u8(raw.a)},
        brush_size = brush_size,
        visible = raw.visible,
    }, true
}

// Validate finite board-plane Circle geometry before matching it at runtime.
scenario_builder_circle_geometry :: proc(
    raw: Raw_Builder_Circle_Geometry) -> (Builder_Circle_Geometry_Observation, bool) {
    values := [?]f32{
        f32(raw.center_x), f32(raw.center_y), f32(raw.center_z), f32(raw.radius),
    }
    if raw.id == 0 || !scenario_builder_values_finite(values[:]) ||
        values[0] < 0 || values[0] > 1 || values[1] < 0 || values[1] > 1 ||
        values[2] != 0 || values[3] <= 0 || values[3] > 1 {
        return {}, false
    }
    return {
        id = raw.id,
        center = {values[0], values[1], values[2]},
        radius = values[3],
    }, true
}

// Validate required fields and optional point/line observation fields.
scenario_builder_observation_fields_valid :: proc(payload: json.Object) -> bool {
    if len(payload) < 5 || len(payload) > 21 {
        return false
    }
    required := [?]string{
        "generation", "point_count", "queue_count", "selected_point", "failed",
    }
    for field in required {
        if _, found := payload[field]; !found {
            return false
        }
    }
    for field in payload {
        if field != "generation" && field != "point_count" &&
            field != "queue_count" && field != "selected_point" &&
            field != "failed" && field != "point" && field != "queue_head" &&
            field != "phase" && field != "status" && field != "tool" &&
            field != "line_count" && field != "selected_line" && field != "line" &&
            field != "circle_count" && field != "selected_circle" &&
            field != "circle" && field != "circle_preview" &&
            field != "recording_phase" && field != "take_step_count" &&
            field != "recorded_shape_count" && field != "save_available" {
            return false
        }
    }
    return true
}

// Validate one optional line observation and copy its committed endpoints.
scenario_builder_line_observation :: proc(
    payload: json.Object,
    raw: Raw_Builder_Line_Observation) -> (Builder_Line_Observation, bool) {
    value, found := payload["line"]
    line_payload, valid := value.(json.Object)
    fields := [?]string{
        "id", "state", "first_x", "first_y", "first_z",
        "second_x", "second_y", "second_z", "r", "g", "b", "a",
        "brush_size", "visible",
    }
    if !found || !valid ||
        !scenario_json_object_has_exact_fields(line_payload, fields[:]) {
        return {}, false
    }
    state, state_valid := scenario_builder_point_state(raw.state)
    values := [?]f32{
        f32(raw.first_x), f32(raw.first_y), f32(raw.first_z),
        f32(raw.second_x), f32(raw.second_y), f32(raw.second_z),
        f32(raw.brush_size),
    }
    if raw.id == 0 || !state_valid ||
        !scenario_builder_values_finite(values[:]) ||
        !scenario_builder_line_positions_valid(values[:6]) ||
        raw.brush_size < 0 || raw.r < 0 || raw.r > 255 ||
        raw.g < 0 || raw.g > 255 || raw.b < 0 || raw.b > 255 ||
        raw.a < 0 || raw.a > 255 {
        return {}, false
    }
    return {
        id = raw.id,
        state = state,
        first_position = {values[0], values[1], values[2]},
        second_position = {values[3], values[4], values[5]},
        color = {u8(raw.r), u8(raw.g), u8(raw.b), u8(raw.a)},
        brush_size = values[6],
        visible = raw.visible,
    }, true
}

// Bound observed line coordinates to the Builder's board plane.
scenario_builder_line_positions_valid :: proc(values: []f32) -> bool {
    if len(values) != 6 || values[2] != 0 || values[5] != 0 {
        return false
    }
    coordinate_indices := [?]int{0, 1, 3, 4}
    for index in coordinate_indices {
        if values[index] < 0 || values[index] > 1 {
            return false
        }
    }
    return true
}

// Resolve optional phase, status, and tool fields into one observation.
scenario_builder_recording_phase :: proc(
    name: string) -> (Builder_Recording_Phase, bool) {
    switch name {
    case "idle":
        return .Idle, true
    case "recording":
        return .Recording, true
    case "stopped":
        return .Stopped, true
    }
    return {}, false
}

// Resolve optional phase, status, and tool fields into one observation.
scenario_builder_observation_optional_fields :: proc(
    payload: json.Object, raw: Raw_Builder_Observation,
    observation: ^Builder_Observation) -> bool {
    if _, found := payload["phase"]; found {
        phase, valid := scenario_builder_phase(raw.phase)
        if !valid {
            return false
        }
        observation^.phase = phase
        observation^.phase_present = true
    }
    if _, found := payload["status"]; found {
        observation^.status, observation^.status_present =
            scenario_builder_status(raw.status)
        if !observation^.status_present {
            return false
        }
    }
    if _, found := payload["tool"]; found {
        observation^.tool, observation^.tool_present =
            scenario_builder_tool(raw.tool)
        if !observation^.tool_present {
            return false
        }
    }
    return scenario_builder_observation_recording_fields(payload, raw, observation)
}

// Copy optional recording lifecycle fields into one Builder observation.
scenario_builder_observation_recording_fields :: proc(
    payload: json.Object,
    raw: Raw_Builder_Observation,
    observation: ^Builder_Observation) -> bool {
    if _, found := payload["recording_phase"]; found {
        phase, valid := scenario_builder_recording_phase(raw.recording_phase)
        if !valid {
            return false
        }
        observation^.recording_phase = phase
        observation^.recording_phase_present = true
    }
    if _, found := payload["take_step_count"]; found {
        if raw.take_step_count < 0 ||
            raw.take_step_count > recording.RECORDING_MAX_ACTIONS {
            return false
        }
        observation^.take_step_count = int(raw.take_step_count)
        observation^.take_step_count_present = true
    }
    if _, found := payload["recorded_shape_count"]; found {
        if raw.recorded_shape_count < 0 ||
            raw.recorded_shape_count > 256 {
            return false
        }
        observation^.recorded_shape_count = int(raw.recorded_shape_count)
        observation^.recorded_shape_count_present = true
    }
    if _, found := payload["save_available"]; found {
        observation^.save_available = raw.save_available
        observation^.save_available_present = true
    }
    return true
}

// Validate one optional point observation and copy its typed values.
scenario_builder_point_observation :: proc(
    payload: json.Object,
    raw: Raw_Builder_Point_Observation) -> (Builder_Point_Observation, bool) {
    value, found := payload["point"]
    point_payload, valid := value.(json.Object)
    fields := [?]string{
        "id", "state", "x", "y", "z", "r", "g", "b", "a",
        "brush_size", "visible",
    }
    if !found || !valid ||
        !scenario_json_object_has_exact_fields(point_payload, fields[:]) {
        return {}, false
    }
    state, state_valid := scenario_builder_point_state(raw.state)
    values := [?]f32{
        f32(raw.x), f32(raw.y), f32(raw.z), f32(raw.brush_size),
    }
    if raw.id == 0 || !state_valid || !scenario_builder_values_finite(values[:]) ||
        raw.brush_size < 0 || raw.r < 0 || raw.r > 255 ||
        raw.g < 0 || raw.g > 255 || raw.b < 0 || raw.b > 255 ||
        raw.a < 0 || raw.a > 255 {
        return {}, false
    }
    return {
        id = raw.id,
        state = state,
        position = {values[0], values[1], values[2]},
        color = {u8(raw.r), u8(raw.g), u8(raw.b), u8(raw.a)},
        brush_size = values[3],
        visible = raw.visible,
    }, true
}

// Check every numeric point field for finite f32 representation.
scenario_builder_values_finite :: proc(values: []f32) -> bool {
    for value in values {
        if math.is_nan(f64(value)) || math.is_inf(f64(value), 0) {
            return false
        }
    }
    return true
}

// Validate and copy one optional point or line FIFO head observation.
scenario_builder_queue_observation :: proc(
    payload: json.Object,
    raw: Raw_Builder_Queue_Observation) -> (Builder_Queue_Observation, bool) {
    value, found := payload["queue_head"]
    queue_payload, valid := value.(json.Object)
    kind, kind_valid := scenario_builder_queue_kind(raw.kind)
    if !found || !valid || !kind_valid || raw.command_id == 0 {
        return {}, false
    }
    if scenario_builder_point_queue_kind(kind) {
        return scenario_builder_point_queue_observation(
            queue_payload, raw, kind)
    }
    if scenario_builder_circle_queue_kind(kind) {
        return scenario_builder_circle_queue_observation(queue_payload, raw, kind)
    }
    return scenario_builder_line_queue_observation(queue_payload, raw, kind)
}

// Identify FIFO kinds whose targets are Builder points.
scenario_builder_point_queue_kind :: proc(kind: Builder_Queue_Kind) -> bool {
    #partial switch kind {
    case .Construct, .Edit_Style, .Hide, .Show, .Move:
        return true
    }
    return false
}

// Identify FIFO kinds targeting a Circle rather than a Point or Line.
scenario_builder_circle_queue_kind :: proc(kind: Builder_Queue_Kind) -> bool {
    #partial switch kind {
    case .Construct_Circle, .Edit_Circle_Style, .Hide_Circle, .Show_Circle,
        .Move_Circle, .Resize_Circle:
        return true
    }
    return false
}

// Validate one generation-qualified Circle FIFO head observation.
scenario_builder_circle_queue_observation :: proc(
    payload: json.Object, raw: Raw_Builder_Queue_Observation,
    kind: Builder_Queue_Kind) -> (Builder_Queue_Observation, bool) {
    fields := [?]string{"command_id", "kind", "circle_id"}
    if !scenario_json_object_has_exact_fields(payload, fields[:]) ||
        raw.circle_id == 0 {
        return {}, false
    }
    return {
        command_id = raw.command_id,
        kind = kind,
        circle_id = raw.circle_id,
    }, true
}

// Validate and copy one point-targeted FIFO head.
scenario_builder_point_queue_observation :: proc(
    payload: json.Object, raw: Raw_Builder_Queue_Observation,
    kind: Builder_Queue_Kind) -> (Builder_Queue_Observation, bool) {
    fields := [?]string{"command_id", "kind", "point_id"}
    if !scenario_json_object_has_exact_fields(payload, fields[:]) ||
        raw.point_id == 0 {
        return {}, false
    }
    return {
        command_id = raw.command_id,
        kind = kind,
        point_id = raw.point_id,
    }, true
}

// Validate and copy one line-targeted FIFO head and optional endpoint.
scenario_builder_line_queue_observation :: proc(
    payload: json.Object, raw: Raw_Builder_Queue_Observation,
    kind: Builder_Queue_Kind) -> (Builder_Queue_Observation, bool) {
    if raw.line_id == 0 {
        return {}, false
    }
    endpoint: Builder_Line_Endpoint
    endpoint_present := kind == .Move_Line_Endpoint
    if endpoint_present {
        fields := [?]string{"command_id", "kind", "line_id", "endpoint"}
        if !scenario_json_object_has_exact_fields(payload, fields[:]) {
            return {}, false
        }
        resolved_endpoint, endpoint_valid := scenario_builder_endpoint(raw.endpoint)
        if !endpoint_valid {
            return {}, false
        }
        endpoint = resolved_endpoint
    } else {
        fields := [?]string{"command_id", "kind", "line_id"}
        if !scenario_json_object_has_exact_fields(payload, fields[:]) {
            return {}, false
        }
    }
    return {
        command_id = raw.command_id,
        kind = kind,
        line_id = raw.line_id,
        endpoint_present = endpoint_present,
        endpoint = endpoint,
    }, true
}

// Resolve one required line endpoint spelling for typed queue observations.
scenario_builder_endpoint :: proc(
    name: string) -> (Builder_Line_Endpoint, bool) {
    switch name {
    case "first":
        return .First, true
    case "second":
        return .Second, true
    }
    return {}, false
}
// Require a JSON object to contain exactly the named bounded fields.
scenario_json_object_has_exact_fields :: proc(
    object: json.Object, fields: []string) -> bool {
    if len(object) != len(fields) {
        return false
    }
    for field in fields {
        if _, found := object[field]; !found {
            return false
        }
    }
    return true
}

//   Return one finite JSON number as f32 without accepting narrowing overflow.
scenario_json_f32 :: proc(value: json.Value) -> (f32, bool) {
    number: f64
    #partial switch scalar in value {
    case json.Integer:
        number = f64(scalar)
    case json.Float:
        number = scalar
    case:
        return 0, false
    }
    if math.is_nan(number) || math.is_inf(number, 0) ||
        number < -f64(max(f32)) || number > f64(max(f32)) {
        return 0, false
    }
    return f32(number), true
}

//   Decode one exact named-object viewport action from the parsed root object.
scenario_numeric_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    selected := 0
    if count, valid := scenario_view_scroll_action_select(root, command); !valid {
        return 0, false
    } else {
        selected += count
    }
    if count, valid := scenario_header_scroll_action_select(root, command); !valid {
        return 0, false
    } else {
        selected += count
    }
    if value, present := root["set_splitters"]; present {
        payload, payload_ok := value.(json.Object)
        if !payload_ok || len(payload) != 2 {
            return 0, false
        }
        vertical_value, vertical_present := payload["vertical"]
        horizontal_value, horizontal_present := payload["horizontal"]
        vertical, vertical_ok := scenario_json_f32(vertical_value)
        horizontal, horizontal_ok := scenario_json_f32(horizontal_value)
        if !vertical_present || !horizontal_present ||
            !vertical_ok || !horizontal_ok {
            return 0, false
        }
        command^.kind = .Set_Splitters
        command^.value = vertical
        command^.secondary_value = horizontal
        selected += 1
    }
    return selected, true
}

// Decode one exact named-object view-scroll action.
scenario_view_scroll_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    value, present := root["set_view_scroll"]
    if !present {
        return 0, true
    }
    payload, payload_ok := value.(json.Object)
    if !payload_ok || len(payload) != 1 {
        return 0, false
    }
    y_value, y_present := payload["y"]
    y, y_ok := scenario_json_f32(y_value)
    if !y_present || !y_ok {
        return 0, false
    }
    command^.kind = .Set_View_Scroll
    command^.value = y
    return 1, true
}

// Decode one bounded exercise-header scroll offset.
scenario_header_scroll_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    value, present := root["set_exercise_header_scroll"]
    if !present {
        return 0, true
    }
    scroll_y, valid := scenario_json_f32(value)
    if !valid || scroll_y < 0 || scroll_y > 1_000_000 {
        return 0, false
    }
    command^.kind = .Set_Exercise_Header_Scroll
    command^.value = scroll_y
    return 1, true
}

//   Decode one JSONL command line into its temporary struct and structured object.
scenario_parse_line :: proc(line: string) -> Scenario_Parsed_Line {
    raw: Raw_Command
    if json.unmarshal_string(line, &raw, allocator = context.temp_allocator) != nil {
        return {
            error = .Invalid_Json,
        }
    }
    parsed, parse_error := json.parse_string(
        line, parse_integers = true, allocator = context.temp_allocator)
    if parse_error != .None {
        return {
            error = .Invalid_Json,
        }
    }
    root, root_ok := parsed.(json.Object)
    if !root_ok {
        json.destroy_value(parsed, allocator = context.temp_allocator)
        return {
            error = .Invalid_Command,
        }
    }
    return {
        raw = raw,
        value = parsed,
        root = root,
    }
}

//   Parse and validate a complete bounded JSON Lines program.
//
// Parameters:
//   - source: Complete borrowed UTF-8 scenario source.
//   - program: Destination replaced only with commands parsed before an error.
//
// Returns:
//   - Stable parse outcome; `.None` means the complete source was accepted.
//
// Side effects:
//   - Clears program before parsing and retains the valid command prefix on error.
//   - Uses the context temporary allocator while decoding individual JSON objects.
//
// Notes:
//   - Empty lines are ignored. Every nonempty line must contain exactly one action.
//   - All retained command data is copied into program-owned fixed storage.
parse :: proc(source: string, program: ^Program) -> Parse_Error {
    program^ = {}
    if len(source) > SCENARIO_SOURCE_MAX_BYTES {
        return .Source_Too_Long
    }
    line_start := 0
    bytes := transmute([]u8)source
    for line_end := 0; line_end <= len(bytes); line_end += 1 {
        if line_end < len(bytes) && bytes[line_end] != '\n' {
            continue
        }
        line := source[line_start:line_end]
        line_start = line_end + 1
        if len(line) == 0 {
            continue
        }
        if len(line) > SCENARIO_LINE_MAX_BYTES {
            return .Line_Too_Long
        }
        if program.count == SCENARIO_COMMAND_CAPACITY {
            return .Too_Many_Commands
        }
        parsed_line := scenario_parse_line(line)
        if parsed_line.error != .None {
            return parsed_line.error
        }
        command, command_error := command_from_raw(parsed_line.raw, parsed_line.root)
        json.destroy_value(parsed_line.value, allocator = context.temp_allocator)
        if command_error != .None {
            return command_error
        }
        program.commands[program.count] = command
        program.count += 1
    }
    return .None
}

//   Initialize one runner over a validated fixed program.
//
// Parameters:
//   - runner: Owner-controlled destination replaced with fresh execution state.
//   - program: Validated fixed program copied into the runner.
//
// Side effects:
//   - Clears aliases, progress, deadlines, and counters, then sets status to Ready.
runner_init :: proc(runner: ^Runner, program: Program) {
    runner^ = {
        program = program,
        status = .Ready,
    }
}

//   Mark the current runner command as failed and stop command advancement.
runner_fail :: proc(runner: ^Runner) -> bool {
    runner.failure_count += 1
    runner.status = .Failed
    return false
}

//   Advance one event wait or retain the current command while waiting.
runner_update_event_wait :: proc(
    runner: ^Runner, command: ^Command, frame: Runner_Frame) -> bool {
    if runner.deadline_ns == 0 {
        runner.deadline_ns = deadline_from(frame.now_ns, command.timeout_ms)
    }
    if !runner_match_event(runner, command, frame.events) {
        runner_wait_or_fail(runner, frame.now_ns)
        return false
    }
    return true
}

//   Advance one observed-state wait or retain the current command while waiting.
runner_update_state_wait :: proc(
    runner: ^Runner, command: ^Command, frame: Runner_Frame) -> bool {
    if runner.deadline_ns == 0 {
        runner.deadline_ns = deadline_from(frame.now_ns, command.timeout_ms)
    }
    if !state_matches(text_string(&command.text), frame.display) {
        runner_wait_or_fail(runner, frame.now_ns)
        return false
    }
    return true
}

//   Evaluate one assertion against the bounded display observation.
runner_assert_state :: proc(
    runner: ^Runner, command: ^Command, display: observe.Display) -> bool {
    runner.assertion_count += 1
    if !state_matches(text_string(&command.text), display) {
        return runner_fail(runner)
    }
    return true
}

//   Evaluate one assertion through the owner-provided action boundary.
runner_assert_action :: proc(
    runner: ^Runner, command: ^Command, actions: Action_Sink) -> bool {
    runner.assertion_count += 1
    if actions.issue == nil || !actions.issue(actions.user_data, command).accepted {
        return runner_fail(runner)
    }
    return true
}

// Wait until one display-owned action predicate succeeds or its deadline expires.
runner_update_action_wait :: proc(
    runner: ^Runner, command: ^Command, frame: Runner_Frame) -> bool {
    if runner.deadline_ns == 0 {
        runner.deadline_ns = deadline_from(frame.now_ns, command.timeout_ms)
    }
    if frame.actions.issue != nil &&
        frame.actions.issue(frame.actions.user_data, command).accepted {
        return true
    }
    runner_wait_or_fail(runner, frame.now_ns)
    return false
}

//   Issue one ordinary action and retain any requested correlation alias.
runner_issue_action :: proc(
    runner: ^Runner, command: ^Command, actions: Action_Sink) -> bool {
    result: Action_Result = {
        accepted = actions.issue != nil,
    }
    if actions.issue != nil {
        result = actions.issue(actions.user_data, command)
    }
    if !result.accepted {
        return runner_fail(runner)
    }
    if command.alias.count > 0 && result.correlation.id != 0 &&
        !runner_store_alias(runner, &command.alias, result.correlation) {
        return runner_fail(runner)
    }
    return true
}

//   Execute the current command and report whether advancement may continue.
runner_update_command :: proc(
    runner: ^Runner, command: ^Command, frame: Runner_Frame) -> bool {
    switch command.kind {
    case .Wait_Event:
        return runner_update_event_wait(runner, command, frame)
    case .Wait_State:
        return runner_update_state_wait(runner, command, frame)
    case .Wait_Builder:
        return runner_update_action_wait(runner, command, frame)
    case .Wait_Terminal_Contains, .Wait_Terminal_History_Idle, .Wait_Terminal_Explorer,
         .Confirm_Terminal_History_Delete:
        return runner_update_action_wait(runner, command, frame)
    case .Assert_State:
        return runner_assert_state(runner, command, frame.display)
    case .Assert_Builder:
        return runner_assert_action(runner, command, frame.actions)
    case .Assert_Focus, .Assert_Library_Search, .Assert_Terminal_Contains,
         .Assert_Terminal_Editor, .Assert_Terminal_Preview,
         .Assert_Allocation_Baseline, .Assert_Setting, .Assert_Favorites,
         .Assert_No_Bad_Frees, .Assert_Exercise_Header:
        return runner_assert_action(runner, command, frame.actions)
    case .Reset_Animation, .Select_Animation, .Reload_Runtime,
         .Inject_Reload_Failure,
         .Type_Text, .Key,
         .Pause_Simulation, .Resume_Simulation,
         .Pause_Animation, .Resume_Animation, .Pause_Construction,
         .Resume_Construction, .Show_Completed, .Emit_Dust,
         .Contact_Dust, .Kick_Dust,
         .Set_View_Content, .Set_View_Scroll, .Set_Splitters,
         .Set_Library_Search, .Apply_Library_Search_Suggestion,
         .Clear_Library_Search,
         .Request_Screenshot, .Start_Gif, .Stop_Gif, .Checkpoint,
         .Allocation_Checkpoint, .Shutdown, .Set_Setting,
         .Favorite_Control, .Library_Placement, .Type_Library_Name,
         .Type_Collection_Note,
         .Set_Arrival_Style, .Set_Inspection_View, .Set_Exercise_Header,
         .Hide_Exercise_Header, .Expand_Exercise_Header,
         .Set_Exercise_Header_Scroll, .Activate_Terminal_Link,
         .Builder_Pointer, .Builder_Control:
        return runner_issue_action(runner, command, frame.actions)
    }
    return false
}

//   Advance semantic work until waiting, terminal success, or failure.
//
// Parameters:
//   - runner: Scenario state owned by the calling control loop.
//   - frame: Current time, evidence, observations, and ordinary action boundary.
//
// Returns:
//   - Current runner status after bounded progress.
//
// Side effects:
//   - Advances commands and the trace cursor, invokes actions synchronously, stores
//     aliases, updates assertion counters, and transitions runner status.
//
// Notes:
//   - `events` is a stable cumulative snapshot for one run and may only grow.
//   - A loss of required trace evidence immediately makes the run Inconclusive.
//   - Terminal statuses are sticky; later calls return without invoking actions.
runner_update :: proc(
    runner: ^Runner, frame: Runner_Frame) -> Run_Status {
    if runner.status == .Passed || runner.status == .Failed ||
        runner.status == .Inconclusive {
        return runner.status
    }
    if !frame.display.required_evidence_complete {
        runner.status = .Inconclusive
        return runner.status
    }
    runner.status = .Running
    for runner.step < runner.program.count {
        command := &runner.program.commands[runner.step]
        if !runner_update_command(runner, command, frame) {
            return runner.status
        }
        frame_boundary := command_kind_ends_frame(command.kind)
        runner.step += 1
        runner.deadline_ns = 0
        if frame_boundary && runner.step < runner.program.count {
            return runner.status
        }
    }
    runner.status = .Passed
    return runner.status
}

// Report whether a completed command must yield so its effect reaches the next frame.
command_kind_ends_frame :: proc(kind: Command_Kind) -> bool {
    #partial switch kind {
    case .Wait_Event, .Wait_State, .Wait_Terminal_Contains,
         .Wait_Builder,
         .Wait_Terminal_History_Idle, .Wait_Terminal_Explorer,
         .Confirm_Terminal_History_Delete,
         .Type_Text, .Type_Library_Name,
         .Type_Collection_Note,
         .Key, .Set_View_Content, .Set_Library_Search,
         .Apply_Library_Search_Suggestion, .Clear_Library_Search, .Emit_Dust,
        .Contact_Dust, .Kick_Dust, .Set_View_Scroll, .Set_Splitters,
        .Favorite_Control, .Library_Placement, .Set_Arrival_Style,
        .Set_Inspection_View, .Set_Setting,
        .Pause_Construction, .Resume_Construction, .Show_Completed,
        .Set_Exercise_Header, .Hide_Exercise_Header,
        .Expand_Exercise_Header, .Builder_Pointer, .Builder_Control:
        return true
    case:
        return false
    }
}

//   Select one nonempty text-bearing raw command field.
raw_text_command_select :: proc(
    source: string, kind: Command_Kind, command: ^Command) -> int {
    if len(source) == 0 {
        return 0
    }
    command.kind = kind
    command.text, _ = text_copy(source)
    return 1
}

//   Select one supported payload-free Euclid action name.
raw_action_command_select :: proc(source: string, command: ^Command) -> int {
    if len(source) == 0 {
        return 0
    }
    for entry in ACTION_KINDS {
        if entry.name == source {
            command.kind = entry.kind
            command.text, _ = text_copy(source)
            return 1
        }
    }
    return 2
}

// Select one populated library-search action while preserving exact-one semantics.
raw_library_search_command_select :: proc(
    raw: Raw_Command, command: ^Command) -> int {
    selected := raw_text_command_select(
        raw.set_library_search, .Set_Library_Search, command)
    selected += raw_text_command_select(
        raw.assert_library_search, .Assert_Library_Search, command)
    if raw.apply_library_search_suggestion {
        command.kind = .Apply_Library_Search_Suggestion
        selected += 1
    }
    if raw.clear_library_search {
        command.kind = .Clear_Library_Search
        selected += 1
    }
    return selected
}

//   Select every populated action field and return the number selected.
raw_favorites_command_select :: proc(raw: Raw_Command, command: ^Command) -> int {
    selected := raw_text_command_select(
        raw.favorite_control, .Favorite_Control, command)
    selected += raw_text_command_select(
        raw.library_placement, .Library_Placement, command)
    selected += raw_text_command_select(
        raw.assert_favorites, .Assert_Favorites, command)
    return selected
}

// Select one supported arrival-style override; unknown names invalidate the line.
raw_arrival_style_command_select :: proc(source: string, command: ^Command) -> int {
    if len(source) == 0 {
        return 0
    }
    for entry in ARRIVAL_STYLES {
        if entry.name == source {
            command.kind = .Set_Arrival_Style
            command.text, _ = text_copy(source)
            command.arrival_style = entry.style
            return 1
        }
    }
    return 2
}

// Select populated Terminal or Library name typing fields.
raw_typing_command_select :: proc(raw: Raw_Command, command: ^Command) -> int {
    selected := raw_text_command_select(raw.type_text, .Type_Text, command)
    selected += raw_text_command_select(
        raw.type_library_name, .Type_Library_Name, command)
    selected += raw_text_command_select(
        raw.type_collection_note, .Type_Collection_Note, command)
    return selected
}

// Select all populated fields, retaining exact-one-action validation.
raw_command_select :: proc(raw: Raw_Command, command: ^Command) -> int {
    selected := 0
    selected += raw_action_command_select(raw.action, command)
    selected += raw_text_command_select(
        raw.select_animation, .Select_Animation, command)
    selected += raw_text_command_select(
        raw.inject_reload_failure, .Inject_Reload_Failure, command)
    selected += raw_typing_command_select(raw, command)
    selected += raw_text_command_select(
        raw.screenshot, .Request_Screenshot, command)
    selected += raw_text_command_select(raw.start_gif, .Start_Gif, command)
    selected += raw_arrival_style_command_select(raw.set_arrival_style, command)
    selected += raw_inspection_view_command_select(
        raw.set_inspection_view, command)
    selected += raw_text_command_select(
        raw.set_exercise_header, .Set_Exercise_Header, command)
    selected += raw_text_command_select(
        raw.activate_terminal_link, .Activate_Terminal_Link, command)
    selected += raw_library_search_command_select(raw, command)
    selected += raw_favorites_command_select(raw, command)
    selected += raw_wait_command_select(raw, command)
    selected += raw_text_command_select(raw.checkpoint, .Checkpoint, command)
    selected += raw_text_command_select(raw.allocation_checkpoint,
        .Allocation_Checkpoint, command)
    selected += raw_text_command_select(raw.assert_allocation_baseline,
        .Assert_Allocation_Baseline, command)
    if raw.assert_no_bad_frees {
        command.kind = .Assert_No_Bad_Frees
        selected += 1
    }
    if raw.shutdown {
        command.kind = .Shutdown
        selected += 1
    }
    return selected
}

// Select one supported inspection-view endpoint and reject unknown spellings.
raw_inspection_view_command_select :: proc(
    source: string, command: ^Command) -> int {
    if len(source) == 0 {
        return 0
    }
    command.kind = .Set_Inspection_View
    command.text, _ = text_copy(source)
    switch source {
    case "isometric":
        command.inspection_view_target = .Isometric
    case "top":
        command.inspection_view_target = .Top
    case:
        return 2
    }
    return 1
}

// Select event, predicate, and asynchronous history confirmation waits.
raw_wait_command_select :: proc(raw: Raw_Command, command: ^Command) -> int {
    selected := raw_text_command_select(raw.wait_event, .Wait_Event, command)
    selected += raw_text_command_select(raw.wait_state, .Wait_State, command)
    selected += raw_text_command_select(raw.wait_terminal_contains,
        .Wait_Terminal_Contains, command)
    if raw.wait_terminal_history_idle {
        command.kind = .Wait_Terminal_History_Idle
        selected += 1
    }
    selected += raw_text_command_select(raw.confirm_terminal_history_delete,
        .Confirm_Terminal_History_Delete, command)
    selected += raw_text_command_select(raw.assert_state, .Assert_State, command)
    selected += raw_text_command_select(raw.assert_focus, .Assert_Focus, command)
    selected += raw_text_command_select(raw.assert_terminal_contains,
        .Assert_Terminal_Contains, command)
    selected += raw_text_command_select(
        raw.assert_exercise_header, .Assert_Exercise_Header, command)
    selected += raw_text_command_select(
        raw.wait_terminal_explorer, .Wait_Terminal_Explorer, command)
    selected += raw_text_command_select(
        raw.assert_terminal_preview, .Assert_Terminal_Preview, command)
    return selected
}

// scenario_key_payload_fields_are_valid rejects unsupported structured key fields.
scenario_key_payload_fields_are_valid :: proc(payload: json.Object) -> bool {
    if len(payload) < 1 || len(payload) > 5 {
        return false
    }
    for field in payload {
        if field != "name" && field != "shift" && field != "ctrl" &&
            field != "alt" && field != "primary" {
            return false
        }
    }
    return true
}

// scenario_key_optional_bool decodes one absent or Boolean structured key field.
scenario_key_optional_bool :: proc(
    payload: json.Object, field: string, result: ^bool) -> bool {
    value, found := payload[field]
    if !found {
        return true
    }
    decoded, valid := value.(bool)
    if !valid {
        return false
    }
    result^ = decoded
    return true
}

// scenario_key_payload applies one exact modifier-bearing key object.
scenario_key_payload :: proc(payload: json.Object, command: ^Command) -> bool {
    if !scenario_key_payload_fields_are_valid(payload) {
        return false
    }
    name_value, name_present := payload["name"]
    name, name_ok := name_value.(string)
    if !name_present || !name_ok || len(name) == 0 {
        return false
    }
    if !scenario_key_optional_bool(payload, "shift", &command^.key_shift) ||
        !scenario_key_optional_bool(payload, "ctrl", &command^.key_control) ||
        !scenario_key_optional_bool(payload, "alt", &command^.key_alt) ||
        !scenario_key_optional_bool(payload, "primary", &command^.key_primary) {
        return false
    }
    command^.kind = .Key
    command^.text, _ = text_copy(name)
    return true
}

// Decode one legacy string or exact modifier-bearing key action.
scenario_key_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    value, present := root["key"]
    if !present {
        return 0, true
    }
    if name, name_ok := value.(string); name_ok {
        command^.kind = .Key
        command^.text, _ = text_copy(name)
        return 1, len(name) > 0
    }
    payload, payload_ok := value.(json.Object)
    if !payload_ok || !scenario_key_payload(payload, command) {
        return 0, false
    }
    return 1, true
}

//   Copy bounded aliases and validate command-specific optional fields.
command_apply_options :: proc(raw: Raw_Command, command: ^Command) -> Parse_Error {
    command^.alias, _ = name_copy(raw.alias)
    command^.correlation, _ = name_copy(raw.correlation)
    if len(raw.alias) > SCENARIO_NAME_CAPACITY ||
        len(raw.correlation) > SCENARIO_NAME_CAPACITY {
        return .Name_Too_Long
    }
    command^.timeout_ms = raw.timeout_ms
    command^.frame_number = raw.frame_number
    if command^.kind == .Wait_Event || command^.kind == .Wait_State ||
        command^.kind == .Wait_Terminal_Contains ||
        command^.kind == .Wait_Builder ||
        command^.kind == .Wait_Terminal_History_Idle ||
        command^.kind == .Wait_Terminal_Explorer ||
        command^.kind == .Confirm_Terminal_History_Delete {
        if command^.timeout_ms == 0 {
            command^.timeout_ms = SCENARIO_DEFAULT_TIMEOUT_MS
        }
        if command^.timeout_ms > SCENARIO_MAX_TIMEOUT_MS {
            return .Invalid_Timeout
        }
    }
    if command^.frame_number > 0 &&
        (command^.kind != .Wait_Event ||
         text_string(&command^.text) != "animation_frame_presented") {
        return .Invalid_Command
    }
    return .None
}

// Decode Builder pointer, control, and observation commands from one JSON object.
scenario_builder_action_select :: proc(
    root: json.Object, raw: Raw_Command, command: ^Command) -> (int, bool) {
    selected := 0
    count, valid := scenario_builder_pointer_action_select(
        root, raw.builder_pointer, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_builder_control_action_select(
        root, raw.builder_control, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_builder_observation_action_select(
        root, "wait_builder", raw.wait_builder, .Wait_Builder, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_builder_observation_action_select(
        root, "assert_builder", raw.assert_builder, .Assert_Builder, command)
    return selected + count, valid
}

//   Select structured object and numeric actions while preserving exact-one semantics.
scenario_structured_action_select :: proc(
    root: json.Object, raw: Raw_Command, command: ^Command) -> (int, bool) {
    selected := 0
    count, valid := scenario_key_action_select(root, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_view_content_action_select(root, raw, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_dust_emission_action_select(root, raw, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_dust_contact_action_select(root, raw, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_builder_action_select(root, raw, command)
    if !valid {
        return 0, false
    }
    selected += count
    count, valid = scenario_setting_numeric_action_select(root, command)
    if !valid {
        return 0, false
    }
    return selected + count, true
}

// Decode scalar setting and numeric actions after structured payloads.
scenario_setting_numeric_action_select :: proc(
    root: json.Object, command: ^Command) -> (int, bool) {
    selected, valid := scenario_setting_action_select(root, command)
    if !valid {
        return 0, false
    }
    count: int
    count, valid = scenario_numeric_action_select(root, command)
    if !valid {
        return 0, false
    }
    return selected + count, true
}

//   Convert one decoded JSON object into exactly one bounded command.
//
// Parameters:
//   - raw: Temporary decoded fields from one nonempty JSON Lines record.
//
// Returns:
//   - The fixed command and None, or a zero command and stable validation error.
//
// Notes:
//   - Exactly one action field must be selected. Waits receive the default timeout
//     when omitted and reject values beyond the configured maximum.
command_from_raw :: proc(
    raw: Raw_Command, root: json.Object) -> (Command, Parse_Error) {
    command: Command
    selected := raw_command_select(raw, &command)
    structured_selected, structured_valid :=
        scenario_structured_action_select(root, raw, &command)
    if !structured_valid {
        return {}, .Invalid_Command
    }
    selected += structured_selected
    count, valid := scenario_terminal_editor_select(root, &command)
    if !valid {
        return {}, .Invalid_Command
    }
    selected += count
    if selected != 1 {
        return {}, .Invalid_Command
    }
    if len(text_string(&command.text)) == 0 &&
        !command_kind_allows_empty_text(command.kind) {
        return {}, .Text_Too_Long
    }
    if command.kind == .Confirm_Terminal_History_Delete &&
        text_string(&command.text) != "cleared" &&
        text_string(&command.text) != "failed" {
        return {}, .Invalid_Command
    }
    if options_error := command_apply_options(raw, &command); options_error != .None {
        return {}, options_error
    }
    return command, .None
}

//   Report whether one command intentionally carries no text payload.
command_kind_allows_empty_text :: proc(kind: Command_Kind) -> bool {
    switch kind {
    case .Emit_Dust, .Contact_Dust, .Kick_Dust,
         .Set_View_Content, .Set_View_Scroll, .Set_Splitters,
         .Apply_Library_Search_Suggestion, .Clear_Library_Search,
         .Wait_Terminal_History_Idle,
         .Assert_No_Bad_Frees, .Shutdown, .Set_Setting, .Assert_Setting,
         .Assert_Terminal_Editor, .Hide_Exercise_Header,
         .Expand_Exercise_Header, .Set_Exercise_Header_Scroll,
         .Builder_Pointer, .Builder_Control, .Wait_Builder, .Assert_Builder:
        return true
    case .Reset_Animation, .Select_Animation, .Reload_Runtime,
         .Inject_Reload_Failure,
         .Type_Text, .Activate_Terminal_Link, .Type_Library_Name,
         .Type_Collection_Note, .Key,
         .Pause_Simulation, .Resume_Simulation,
         .Pause_Animation, .Resume_Animation, .Pause_Construction,
         .Resume_Construction, .Show_Completed,
         .Set_Library_Search,
         .Request_Screenshot, .Start_Gif, .Stop_Gif, .Wait_Event,
         .Wait_State, .Wait_Terminal_Contains, .Wait_Terminal_Explorer,
         .Assert_Terminal_Preview, .Confirm_Terminal_History_Delete,
         .Set_Exercise_Header, .Assert_Exercise_Header,
         .Assert_State, .Assert_Focus,
         .Assert_Terminal_Contains, .Assert_Library_Search,
         .Checkpoint, .Allocation_Checkpoint,
         .Assert_Allocation_Baseline, .Favorite_Control, .Library_Placement,
         .Assert_Favorites, .Set_Arrival_Style, .Set_Inspection_View:
        return false
    }
    return false
}

//   Copy borrowed text into fixed command storage.
//
// Parameters:
//   - source: Borrowed command payload bytes to copy.
//
// Returns:
//   - Inline text and true, or zero text and false when capacity is exceeded.
text_copy :: proc(source: string) -> (Text, bool) {
    if len(source) > SCENARIO_TEXT_CAPACITY {
        return {}, false
    }
    result: Text
    copy(result.bytes[:], transmute([]u8)source)
    result.count = len(source)
    return result, true
}

//   Copy borrowed text into fixed alias storage.
//
// Parameters:
//   - source: Borrowed alias bytes to copy.
//
// Returns:
//   - Inline name and true, or zero name and false when capacity is exceeded.
name_copy :: proc(source: string) -> (Name, bool) {
    if len(source) > SCENARIO_NAME_CAPACITY {
        return {}, false
    }
    result: Name
    copy(result.bytes[:], transmute([]u8)source)
    result.count = len(source)
    return result, true
}

//   Return a borrowed string over fixed text storage.
//
// Parameters:
//   - text: Fixed text whose initialized prefix will be exposed.
//
// Returns:
//   - A string borrowing the initialized inline bytes.
//
// Notes:
//   - The result remains valid only while text storage remains alive and stable.
text_string :: proc(text: ^Text) -> string {
    return string(text.bytes[:text.count])
}

//   Return a borrowed string over fixed name storage.
//
// Parameters:
//   - name: Fixed name whose initialized prefix will be exposed.
//
// Returns:
//   - A string borrowing the initialized inline bytes.
//
// Notes:
//   - The result remains valid only while name storage remains alive and stable.
name_string :: proc(name: ^Name) -> string {
    return string(name.bytes[:name.count])
}

//   Compute a saturating monotonic deadline from bounded milliseconds.
//
// Parameters:
//   - now_ns: Current monotonic timestamp in nanoseconds.
//   - timeout_ms: Nonnegative bounded duration in milliseconds.
//
// Returns:
//   - now_ns plus the converted duration, saturated at the maximum u64 value.
deadline_from :: proc(now_ns: u64, timeout_ms: u32) -> u64 {
    duration := u64(timeout_ms) * 1_000_000
    if now_ns > max(u64) - duration {
        return max(u64)
    }
    return now_ns + duration
}

//   Resolve a wait correlation and scan newly supplied events.
//
// Parameters:
//   - runner: Active runner owning the cumulative trace cursor and aliases.
//   - command: Current Wait_Event command.
//   - events: Stable cumulative event snapshot that may only grow.
//
// Returns:
//   - True when a matching event is consumed; false while absent or after failure.
//
// Side effects:
//   - Advances trace_cursor across every inspected event. Invalid event names or aliases
//     fail the runner; a cursor beyond the snapshot makes evidence Inconclusive.
runner_match_event :: proc(
    runner: ^Runner, command: ^Command, events: []trace.Event) -> bool {
    if runner.trace_cursor > len(events) {
        runner.status = .Inconclusive
        return false
    }
    expected_kind, valid := event_kind(text_string(&command.text))
    if !valid {
        runner.status = .Failed
        runner.failure_count += 1
        return false
    }
    correlation, correlation_valid := runner_alias_correlation(
        runner, &command.correlation)
    if !correlation_valid {
        runner.status = .Failed
        runner.failure_count += 1
        return false
    }
    for index in runner.trace_cursor..<len(events) {
        event := events[index]
        runner.trace_cursor = index + 1
        frame_matches := command.frame_number == 0 ||
            event.payload.counts.first == command.frame_number
        if event.kind == expected_kind && frame_matches &&
            (correlation.id == 0 ||
                (event.correlation_kind == correlation.kind &&
                 event.correlation == correlation.id &&
                 event.generation == correlation.generation)) {
            return true
        }
    }
    return false
}

//   Convert one stable script event name into vocabulary identity.
//
// Parameters:
//   - name: Public scenario event spelling.
//
// Returns:
//   - The trace kind and true, or Unknown and false for unsupported names.
event_kind :: proc(name: string) -> (trace.Kind, bool) {
    for entry in EVENT_KINDS {
        if entry.name == name {
            return entry.kind, true
        }
    }
    return .Unknown, false
}

// Resolve one public event name to its typed semantic kind.
event_kind_from_name :: proc(name: string) -> (trace.Kind, bool) {
    for entry in EVENT_KINDS {
        if entry.name == name {
            return entry.kind, true
        }
    }
    return .Unknown, false
}

// Return whether one public wait-state name is recognized.
is_known_state_name :: proc(name: string) -> bool {
    switch name {
    case "dynview_enabled", "inspection_view_isometric", "inspection_view_top",
        "inspection_view_moving", "gif_active", "gif_idle", "gif_armed",
        "png_saved", "png_saved_twice", "png_idle", "png_available",
        "png_unavailable", "library_search_idle", "library_search_has_matches",
        "tooltip_visible", "tooltip_hidden", "construction_paused",
        "construction_playing", "animation_completed", "animation_completion_failed",
        "runtime_ready", "runtime_idle", "animation_idle", "simulation_paused",
        "simulation_running", "animation_paused", "animation_controls_hidden",
        "animation_controls_visible", "recording_playback_requested",
        "recording_playback_loading", "recording_playback_ready",
        "recording_playback_playing", "recording_playback_completed",
        "construction_compass_visible", "construction_compass_hidden",
        "exchange_exported", "exchange_import_staged", "exchange_imported",
        "exercise_header_visible", "exercise_header_hidden",
        "exercise_header_expanded", "exercise_header_collapsed",
        "exercise_header_scroll_clamped", "exercise_header_scroll_at_limit",
        "animation_speed_1x", "animation_speed_2x", "animation_speed_4x",
        "animation_effective_speed_1x", "animation_effective_speed_2x",
        "animation_effective_speed_4x", "dust_settled", "dust_active",
        "dust_airborne", "particle_effects_disabled", "terminal_ready",
        "terminal_idle", "terminal_interactive", "terminal_continuation",
        "terminal_completion_ready", "settings_saved", "settings_saving",
        "settings_unavailable", "settings_failed", "settings_worker_only",
        "accordion_transitioning", "accordion_settled", "tree_transitioning",
        "tree_settled", "collection_delete_ready", "collection_note_ready",
        "collection_note_editing", "collection_note_dirty", "collection_note_clean",
        "collection_note_order_top", "collection_note_order_bottom",
        "interface_reduced_motion", "presentation_visible",
        "presentation_hidden", "builder_selected", "builder_idle", "builder_active",
        "builder_has_selection", "builder_failed",
        "builder_recording_idle", "builder_recording_active",
        "builder_recording_stopped":
        return true
    case:
        return presentation_effects_state_name_known(name)
    }
}

//   Evaluate one stable scalar-state predicate.
//
// Parameters:
//   - name: Public scenario state-predicate spelling.
//   - display: Current pointer-free display observation.
//
// Returns:
//   - True when the named predicate currently holds; false for unknown names.
state_matches :: proc(name: string, display: observe.Display) -> bool {
    // Keep to the flat switch style here:
    //  Only pure boolean expressions; no equalities, inequalities, just raw
    //  booleans or function calls. Use #force_inline for painfully obvious ones.
    switch name {
    case "dynview_enabled":
        return display.dynview_enabled
    case "inspection_view_isometric":
        return inspection_view_at_isometric_endpoint(display)
    case "inspection_view_top":
        return inspection_view_at_top_endpoint(display)
    case "inspection_view_moving":
        return display.inspection_view_moving
    case "gif_active":
        return display.gif_capture_active
    case "gif_idle":
        return !display.gif_capture_active
    case "gif_armed":
        return gif_capture_armed(display)
    case "png_saved":
        return png_capture_saved(display)
    case "png_saved_twice":
        return png_capture_saved_twice(display)
    case "png_idle":
        return png_capture_idle(display)
    case "png_available":
        return display.png_available
    case "png_unavailable":
        return !display.png_available
    case "library_search_idle":
        return display.library_search_idle
    case "library_search_has_matches":
        return display.library_search_has_matches
    case "tooltip_visible":
        return display.tooltip_visible
    case "tooltip_hidden":
        return !display.tooltip_visible
    case "construction_paused":
        return construction_pause_acknowledged(display)
    case "construction_playing":
        return construction_playing(display)
    case "animation_completed":
        return animation_completion_published(display)
    case "animation_completion_failed":
        return display.animation_completion_failed
    case "runtime_ready":
        return runtime_ready(display)
    case "runtime_idle":
        return runtime_request_idle(display)
    case "animation_idle":
        return animation_ticks_idle(display)
    case "simulation_paused":
        return display.simulation_paused
    case "simulation_running":
        return !display.simulation_paused
    case "animation_paused":
        return display.animation_policy_paused
    case "animation_controls_hidden":
        return display.animation_controls_hidden
    case "animation_controls_visible":
        return !display.animation_controls_hidden
    case "recording_playback_requested":
        return recording_playback_has_status(display, .Requested)
    case "recording_playback_loading":
        return recording_playback_has_status(display, .Loading)
    case "recording_playback_ready":
        return recording_playback_has_status(display, .Ready)
    case "recording_playback_playing":
        return recording_playback_has_status(display, .Playing)
    case "recording_playback_completed":
        return recording_playback_has_status(display, .Completed)
    case "construction_compass_visible":
        return display.construction_compass_visible
    case "construction_compass_hidden":
        return !display.construction_compass_visible
    case "exchange_exported":
        return collection_exchange_completed(display, display.exported_collection_count)
    case "exchange_import_staged":
        return collection_exchange_has_phase(display, .Staged)
    case "exchange_imported":
        return collection_exchange_completed(display, display.imported_collection_count)
    case "exercise_header_visible":
        return display.exercise_header_visible
    case "exercise_header_hidden":
        return !display.exercise_header_visible
    case "exercise_header_expanded":
        return display.exercise_header_expanded
    case "exercise_header_collapsed":
        return !display.exercise_header_expanded
    case "exercise_header_scroll_clamped":
        return display.exercise_header_scroll_clamped
    case "exercise_header_scroll_at_limit":
        return display.exercise_header_scroll_at_limit
    case "animation_speed_1x":
        return animation_speed_normal(display)
    case "animation_speed_2x":
        return animation_speed_double(display)
    case "animation_speed_4x":
        return animation_speed_quadruple(display)
    case "animation_effective_speed_1x":
        return animation_effective_speed_normal(display)
    case "animation_effective_speed_2x":
        return animation_effective_speed_double(display)
    case "animation_effective_speed_4x":
        return animation_effective_speed_quadruple(display)
    case "dust_settled":
        return world_dust_settled(display)
    case "dust_active":
        return world_dust_active(display)
    case "dust_airborne":
        return world_dust_airborne(display)
    case "particle_effects_disabled":
        return particle_effects_retired(display)
    case "terminal_ready":
        return display.terminal_ready
    case "terminal_idle":
        return display.terminal_idle
    case "terminal_interactive":
        return display.terminal_interactive
    case "terminal_continuation":
        return display.terminal_continuation
    case "terminal_completion_ready":
        return display.terminal_completion_ready
    case "settings_saved":
        return settings_save_joined(display)
    case "settings_saving":
        return display.settings_save_active
    case "settings_unavailable":
        return settings_store_unavailable(display)
    case "settings_failed":
        return settings_save_failed(display)
    case "settings_worker_only":
        return settings_save_worker_only(display)
    case "accordion_transitioning":
        return display.accordion_transition_running
    case "accordion_settled":
        return !display.accordion_transition_running
    case "tree_transitioning":
        return tree_transitioning(display)
    case "tree_settled":
        return !tree_transitioning(display)
    case "collection_delete_ready":
        return display.collection_delete_ready
    case "collection_note_ready":
        return display.collection_note_ready
    case "collection_note_editing":
        return display.collection_note_editing
    case "collection_note_dirty":
        return display.collection_note_dirty
    case "collection_note_clean":
        return collection_note_is_clean(display)
    case "collection_note_order_top":
        return display.collection_note_notes_on_top
    case "collection_note_order_bottom":
        return collection_note_is_ordered_on_bottom(display)
    case "interface_reduced_motion":
        return display.interface_reduce_motion
    case "presentation_visible":
        return display.presentation_visible
    case "presentation_hidden":
        return !display.presentation_visible
    case "builder_selected":
        return display.builder_selected
    case "builder_idle":
        return display.builder_idle
    case "builder_active":
        return display.builder_active
    case "builder_has_selection":
        return display.builder_has_selection
    case "builder_failed":
        return display.builder_failed
    case "builder_recording_idle":
        return builder_recording_idle(display)
    case "builder_recording_active":
        return builder_recording_active(display)
    case "builder_recording_stopped":
        return builder_recording_stopped(display)
    case:
        return presentation_effects_state_matches(name, display.presentation_effects)
    }
}

// Match the idle Builder recording phase.
builder_recording_idle :: #force_inline proc(display: observe.Display) -> bool {
    return display.builder_recording_phase == 0
}

// Match the active Builder recording phase.
builder_recording_active :: #force_inline proc(display: observe.Display) -> bool {
    return display.builder_recording_phase == 1
}

// Match the stopped Builder recording phase.
builder_recording_stopped :: #force_inline proc(display: observe.Display) -> bool {
    return display.builder_recording_phase == 2
}

// Match the observed recording status against a typed playback state.
recording_playback_has_status :: #force_inline proc(
    display: observe.Display, status: recording.Playback_Status) -> bool {
    return display.recording_playback_status == int(status)
}

// Match the observed collection exchange phase against a typed phase.
collection_exchange_has_phase :: #force_inline proc(
    display: observe.Display, phase: sharing.Exchange_Phase) -> bool {
    return display.exchange_phase == phase
}

// A successful exchange has published a nonzero result and returned to idle.
collection_exchange_completed :: #force_inline proc(
    display: observe.Display, collection_count: int) -> bool {
    return collection_count > 0 && collection_exchange_has_phase(display, .Idle)
}

// Report whether the observed inspection pose has reached the isometric endpoint.
inspection_view_at_isometric_endpoint :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.inspection_view_progress <= 0
}

// Report whether the observed inspection pose has reached the top endpoint.
inspection_view_at_top_endpoint :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.inspection_view_progress >= 1
}

// Report whether the current scenario sees a GIF armed but not yet recording.
gif_capture_armed :: #force_inline proc(display: observe.Display) -> bool {
    return display.gif_capture_phase == .Armed
}

// A clean active note is ready, out of edit mode, and fully durable.
collection_note_is_clean :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.collection_note_ready &&
        !display.collection_note_editing && !display.collection_note_dirty
}

// Bottom order is authoritative only for a ready note owner.
collection_note_is_ordered_on_bottom :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.collection_note_ready &&
        !display.collection_note_notes_on_top
}

// Runtime readiness reflects the host's committed lifecycle.
runtime_ready :: #force_inline proc(display: observe.Display) -> bool {
    return display.runtime_lifecycle == .Ready
}

// Runtime request idleness requires no active host request.
runtime_request_idle :: #force_inline proc(display: observe.Display) -> bool {
    return display.active_runtime_request_id == 0
}

// Normal playback is the selected one-times session rate.
animation_speed_normal :: #force_inline proc(display: observe.Display) -> bool {
    return display.animation_playback_rate == .Normal
}

// Double playback is the selected two-times session rate.
animation_speed_double :: #force_inline proc(display: observe.Display) -> bool {
    return display.animation_playback_rate == .Double
}

// Quadruple playback is the selected four-times session rate.
animation_speed_quadruple :: #force_inline proc(display: observe.Display) -> bool {
    return display.animation_playback_rate == .Quadruple
}

// Effective normal playback reflects capture and completion policy, not selection.
animation_effective_speed_normal :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.animation_effective_rate == .Normal
}

// Effective double playback reflects the owner-resolved two-times rate.
animation_effective_speed_double :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.animation_effective_rate == .Double
}

// Effective quadruple playback reflects the owner-resolved four-times rate.
animation_effective_speed_quadruple :: #force_inline proc(
    display: observe.Display) -> bool {
    return display.animation_effective_rate == .Quadruple
}

// Airborne dust has at least one live slot above the floor.
world_dust_airborne :: #force_inline proc(display: observe.Display) -> bool {
    return display.dust_airborne_count > 0
}

// Unavailable settings reflect a store that cannot accept durable writes.
settings_store_unavailable :: #force_inline proc(display: observe.Display) -> bool {
    return display.settings_save_status == .Unavailable
}

// Failed settings retain the owner's failed save outcome.
settings_save_failed :: #force_inline proc(display: observe.Display) -> bool {
    return display.settings_save_status == .Failed
}

// Worker-only saving excludes any recorded display-owner execution.
settings_save_worker_only :: #force_inline proc(display: observe.Display) -> bool {
    return display.settings_save_owner_execution_count == 0
}

// Tree motion remains active while any retained transition is running.
tree_transitioning :: #force_inline proc(display: observe.Display) -> bool {
    return display.tree_transition_count > 0
}

// PNG success is observable only after publication completes.
png_capture_saved :: #force_inline proc(display: observe.Display) -> bool {
    return display.png_capture_phase == .Saved
}

// PNG work is idle when no current-frame request remains pending.
png_capture_idle :: #force_inline proc(display: observe.Display) -> bool {
    return display.png_capture_phase != .Pending
}

// Two PNG saves are acknowledged only after the latest publication succeeds.
png_capture_saved_twice :: #force_inline proc(display: observe.Display) -> bool {
    return display.png_capture_phase == .Saved && display.png_save_count >= 2
}

// A construction pause is acknowledged only after the outstanding tick settles.
construction_pause_acknowledged :: #force_inline proc(display: observe.Display) -> bool {
    return display.construction_paused && !display.animation_tick_pending
}

// Ordinary construction playback excludes both paused and held completed figures.
construction_playing :: #force_inline proc(display: observe.Display) -> bool {
    return !display.construction_paused && !display.animation_completed
}

// Completion is observable only after its pending publication has resolved.
animation_completion_published :: #force_inline proc(display: observe.Display) -> bool {
    return display.animation_completed && !display.animation_completion_pending
}

// Animation idleness excludes outstanding ticks, not independent presentation parsing.
animation_ticks_idle :: #force_inline proc(display: observe.Display) -> bool {
    return !display.animation_tick_pending ||
        display.animation_tick_sequence == display.animation_last_committed_sequence
}

// Settled dust requires live grounded material below the shared speed threshold.
world_dust_settled :: #force_inline proc(display: observe.Display) -> bool {
    return display.dust_live_count > 0 && display.dust_airborne_count == 0 &&
        display.dust_grounded_count == display.dust_live_count &&
        display.dust_peak_speed_sq <= particlemodel.DUST_SETTLED_SPEED_SQ
}

// Active dust requires live material with airborne slots or meaningful velocity.
world_dust_active :: #force_inline proc(display: observe.Display) -> bool {
    return display.dust_live_count > 0 &&
        (display.dust_airborne_count > 0 ||
            display.dust_peak_speed_sq > particlemodel.DUST_SETTLED_SPEED_SQ)
}

// Disabling particles is acknowledged only after world and UI material retire.
particle_effects_retired :: #force_inline proc(display: observe.Display) -> bool {
    return !display.settings_preferences.interface.enable_particle_effects &&
        display.particle_count == 0 && display.dust_live_count == 0 &&
        display.presentation_effects.live_count == 0 &&
        !display.presentation_effects.arrival_active
}

// Saved preferences require a joined write and no pending replacement.
settings_save_joined :: #force_inline proc(display: observe.Display) -> bool {
    return display.settings_save_status == .Saved &&
        !display.settings_save_active && display.settings_pending_count == 0
}

// Return whether one public name is a presentation-effects-only state.
presentation_effects_state_name_known :: proc(name: string) -> bool {
    switch name {
    case "presentation_effects_active", "presentation_idle",
        "presentation_effects_settled", "presentation_dust_active",
        "presentation_arrival_active", "presentation_arrival_idle",
        "presentation_arrival_particles", "presentation_arrival_completed",
        "presentation_arrival_quick", "presentation_pool_bounded",
        "presentation_surface_primary", "presentation_surface_secondary",
        "presentation_departure_dust", "presentation_departure_particles":
        return true
    case:
        return false
    }
}

// Evaluate pane-local surface, material, and arrival predicates from effects-only observations.
presentation_effects_state_matches :: proc(
    name: string, effects: observe.Presentation_Effects) -> bool {
    // Keep to the flat switch style here:
    //  Only pure boolean expressions; no equalities, inequalities, just raw
    //  booleans or function calls. Use #force_inline for painfully obvious ones.
    switch name {
    case "presentation_effects_active":
        return presentation_effects_active(effects)
    case "presentation_idle":
        return !effects.publication_pending
    case "presentation_effects_settled":
        return !presentation_effects_active(effects)
    case "presentation_dust_active":
        return presentation_dust_active(effects)
    case "presentation_arrival_active":
        return effects.arrival_active
    case "presentation_arrival_idle":
        return !effects.arrival_active
    case "presentation_arrival_particles":
        return presentation_arrival_particles(effects)
    case "presentation_surface_dynview":
        return presentation_surface_dynview(effects)
    case "presentation_surface_terminal":
        return presentation_surface_terminal(effects)
    case "presentation_surface_history":
        return presentation_surface_history(effects)
    case "presentation_reclaimed":
        return presentation_material_reclaimed(effects)
    case "presentation_formation_reclaimed":
        return presentation_formation_reclaimed(effects)
    case "presentation_fresh":
        return presentation_material_fresh(effects)
    case "presentation_floor_dust":
        return presentation_floor_dust(effects)
    case "presentation_evicted":
        return presentation_material_evicted(effects)
    case "presentation_cancelled":
        return presentation_arrival_cancelled(effects)
    case "presentation_reclaim_mode":
        return presentation_reclaim_mode(effects)
    case "presentation_pool_bounded":
        return presentation_pool_bounded(effects)
    case "presentation_arrival_completed":
        return presentation_arrival_completed(effects)
    case "presentation_arrival_quick":
        return presentation_arrival_quick(effects)
    }
    return false
}

// Departing particles keep pane-local dust active.
presentation_dust_active :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.departure_particle_count > 0
}

// Arrival particles distinguish ink formation from an ordinary fade.
presentation_arrival_particles :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.arrival_particle_count > 0
}

// Dynview identity describes the prepared document surface.
presentation_surface_dynview :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.surface == .Dynview
}

// Terminal identity describes the prepared interactive surface.
presentation_surface_terminal :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.surface == .Terminal
}

// History identity describes the prepared explorer surface.
presentation_surface_history :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.surface == .History
}

// Reclaimed material requires live slots transferred into arrival ownership.
presentation_material_reclaimed :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.reclaimed_count > 0
}

// Formation reclaim retains the latest transfer outcome after particles retire.
presentation_formation_reclaimed :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.formation_reclaimed > 0
}

// Fresh material identifies live arrival slots emitted for ink shortages.
presentation_material_fresh :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.fresh_count > 0
}

// Floor dust requires live resting departure residue.
presentation_floor_dust :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.resting_count > 0
}

// Eviction is observable after any bounded pool replacement.
presentation_material_evicted :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.eviction_count > 0
}

// Cancellation retains evidence of an interrupted arrival.
presentation_arrival_cancelled :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.arrival_cancelled_count > 0
}

// Reclaim mode selects reuse rather than independent material emission.
presentation_reclaim_mode :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.transition == .Reclaim
}

// Completion requires a retained successful arrival endpoint.
presentation_arrival_completed :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.arrival_completed_count > 0
}

// Either departing material or an incoming reveal keeps presentation effects active.
presentation_effects_active :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.departure_particle_count > 0 || effects.arrival_active
}

// The live presentation population must remain within its fixed shared pool.
presentation_pool_bounded :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.live_count >= 0 && effects.live_count <= uidust.UI_DUST_TOTAL_PARTICLES
}

// Quick arrival requires a recorded completion within the product handoff deadline.
presentation_arrival_quick :: #force_inline proc(
    effects: observe.Presentation_Effects) -> bool {
    return effects.arrival_completed_count > 0 &&
        effects.arrival_completed_duration <= 0.30
}

//   Return running before the deadline and fail at or after it.
//
// Parameters:
//   - runner: Active runner with an established monotonic deadline.
//   - now_ns: Current monotonic timestamp in nanoseconds.
//
// Returns:
//   - Existing terminal status, Running before the deadline, or Failed at timeout.
//
// Side effects:
//   - At timeout, increments failure_count and makes the runner status Failed.
runner_wait_or_fail :: proc(runner: ^Runner, now_ns: u64) -> Run_Status {
    if runner.status == .Failed || runner.status == .Inconclusive {
        return runner.status
    }
    if now_ns >= runner.deadline_ns {
        runner.failure_count += 1
        runner.status = .Failed
    }
    return runner.status
}

//   Store or replace one bounded action alias.
//
// Parameters:
//   - runner: Runner owning the fixed alias registry.
//   - name: Nonempty inline alias identity.
//   - correlation: Existing runtime correlation produced by the action sink.
//
// Returns:
//   - True after replacement or append; false when registry capacity is exhausted.
//
// Side effects:
//   - Replaces a matching correlation or appends one copied alias entry.
runner_store_alias :: proc(
    runner: ^Runner, name: ^Name, correlation: trace.Identity) -> bool {
    for &entry in runner.aliases[:runner.alias_count] {
        if name_string(&entry.name) == name_string(name) {
            entry.correlation = correlation
            return true
        }
    }
    if runner.alias_count < len(runner.aliases) {
        runner.aliases[runner.alias_count] = {
            name = name^,
            correlation = correlation,
        }
        runner.alias_count += 1
        return true
    }
    return false
}

//   Resolve one alias, with an empty name representing no correlation constraint.
//
// Parameters:
//   - runner: Runner owning previously produced action aliases.
//   - name: Alias reference to resolve; an empty name selects wildcard correlation.
//
// Returns:
//   - Correlation and true for an empty or known name; zero and false if unknown.
runner_alias_correlation :: proc(
    runner: ^Runner, name: ^Name) -> (trace.Identity, bool) {
    if name.count == 0 {
        return {}, true
    }
    for &entry in runner.aliases[:runner.alias_count] {
        if name_string(&entry.name) == name_string(name) {
            return entry.correlation, true
        }
    }
    return {}, false
}
