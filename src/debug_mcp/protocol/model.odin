package debugmcpprotocol

import evidence_trace "../../evidence/trace"

MAX_WIRE_REQUEST_BYTES :: 2 * 1024
MAX_WIRE_REPLY_BYTES :: 64 * 1024
MAX_VIEW_SOURCE_BYTES :: 768
MAX_QUERY_BYTES :: 256
MAX_EVENT_PAGE :: 128
MAX_ANIMATION_PAGE :: 128
MAX_DIAGNOSTIC_PAGE :: 64
MAX_CAPTURE_PNG_BYTES :: 8 * 1024 * 1024

WIRE_HEADER_BYTES :: 20
LOCAL_REQUEST_BYTES :: 2 * 1024
LOCAL_REPLY_METADATA_BYTES :: 512
MAX_LOCAL_REPLY_PAYLOAD_BYTES :: MAX_WIRE_REPLY_BYTES - LOCAL_REPLY_METADATA_BYTES

Frame_Kind :: enum u8 {
    Request,
    Cancel_Request,
    Reply,
    Endpoint_Busy,
}

Error_Code :: enum u8 {
    None,
    Not_Ready,
    Busy,
    Cancelled,
    Invalid_Argument,
    Ambiguous_Animation,
    Not_Found,
    Unavailable,
    Presentation_Unavailable,
    Stale_Instance_Cursor,
    Oversize_Capture,
    Internal_Failure,
}

// Static owner-side rejection reasons; the adapter maps each to fixed reply text.
Error_Detail :: enum u8 {
    None,
    State_Not_Ready,
    Request_In_Flight,
    Unknown_Event,
    Unknown_State,
    Timeout_Out_Of_Range,
    Animation_Not_Found,
    Selection_Deferred,
    Selection_Rejected,
    Show_Completed_Not_Admissible,
    Show_Completed_Rejected,
    Transport_Rejected,
    Inspection_View_Not_Admissible,
    Scroll_Unavailable,
    Splitters_Locked,
    Viewport_Pending,
    Viewport_Empty,
    Source_Invalid,
    Query_Invalid,
    No_Suggestion,
    Julia_Ingress_Full,
    Drawable_Unavailable,
    World_Capture_Unavailable,
    Capture_In_Flight,
    Capture_Oversize,
    Capture_Failed,
    Stale_Cursor,
    Unsupported_Tool,
}

// get_state section bits carried in Local_Request.sections.
STATE_SECTION_SUMMARY :: u32(1)
STATE_SECTION_RUNTIME :: u32(2)
STATE_SECTION_ANIMATION :: u32(4)
STATE_SECTION_PRESENTATION :: u32(8)
STATE_SECTION_UI :: u32(16)
STATE_SECTION_PARTICLES :: u32(32)
STATE_SECTION_MEMORY :: u32(64)

Tool_Request_Kind :: enum u8 {
    Get_State,
    List_Animations,
    Read_Events,
    Read_Diagnostics,
    Wait_Event,
    Wait_State,
    Select_Animation,
    Control_Playback,
    Set_Viewport,
    Set_View_Content,
    Search_Library,
    Capture_Screenshot,
}

// Stable aliases make tool implementations readable without changing wire values.
Tool_Get_State :: Tool_Request_Kind.Get_State
Tool_List_Animations :: Tool_Request_Kind.List_Animations
Tool_Read_Events :: Tool_Request_Kind.Read_Events
Tool_Read_Diagnostics :: Tool_Request_Kind.Read_Diagnostics
Tool_Wait_Event :: Tool_Request_Kind.Wait_Event
Tool_Wait_State :: Tool_Request_Kind.Wait_State
Tool_Select_Animation :: Tool_Request_Kind.Select_Animation
Tool_Control_Playback :: Tool_Request_Kind.Control_Playback
Tool_Set_Viewport :: Tool_Request_Kind.Set_Viewport
Tool_Set_View_Content :: Tool_Request_Kind.Set_View_Content
Tool_Search_Library :: Tool_Request_Kind.Search_Library
Tool_Capture_Screenshot :: Tool_Request_Kind.Capture_Screenshot

Cursor :: struct {
    instance_id: u64,
    sequence: u64,
}

Correlation_Identity :: struct {
    kind: evidence_trace.Correlation_Kind,
    id: u64,
    generation: u64,
}

Wire_Header :: struct #packed {
    magic: [4]u8,
    version: u16,
    kind: Frame_Kind,
    flags: u8,
    payload_bytes: u32,
    request_id: u64,
}

#assert(size_of(Wire_Header) == WIRE_HEADER_BYTES)

Playback_Action :: enum u8 {
    Pause_Simulation,
    Resume_Simulation,
    Pause_Construction,
    Resume_Construction,
    Reset_Animation,
    Show_Completed,
}

Viewport_Kind :: enum u8 {
    None,
    Oblique,
    Top,
}

// Presence of each optional viewport field, so zero remains a requestable value.
Viewport_Field :: enum u8 {
    Inspection_View,
    View_Scroll,
    Vertical_Split,
    Horizontal_Split,
}

Viewport_Fields :: bit_set[Viewport_Field; u8]

View_Content_Mime :: enum u8 {
    Text_Latex,
    Text_Plain,
}

Search_Action :: enum u8 {
    Search,
    Apply_Suggestion,
    Clear,
}

Capture_Target :: enum u8 {
    Window,
    World,
}

Diagnostic_Level :: enum u8 {
    Warn,
    Error,
    Fatal,
}

Reply_Status :: enum u8 {
    None,
    Matched,
    Timed_Out,
    Superseded,
    Evidence_Gap,
}

Local_Request :: struct {
    request_id: u64,
    kind: Tool_Request_Kind,
    sections: u32,
    cursor: Cursor,
    correlation: Correlation_Identity,
    after_cursor: Cursor,
    query: [MAX_QUERY_BYTES]u8,
    query_length: u16,
    text: [MAX_VIEW_SOURCE_BYTES]u8,
    text_length: u16,
    state_text: [64]u8,
    state_text_length: u16,
    stable_id: [16]u8,
    offset: u32,
    limit: u32,
    lane_mask: u8,
    kind_count: u16,
    kinds: [MAX_EVENT_PAGE]u16,
    since_sequence: u64,
    min_level: Diagnostic_Level,
    event_kind: evidence_trace.Kind,
    timeout_ms: u32,
    playback_action: Playback_Action,
    viewport: Viewport_Kind,
    viewport_fields: Viewport_Fields,
    view_scroll_y: f32,
    vertical_split_x: f32,
    horizontal_split_y: f32,
    mime: View_Content_Mime,
    search_action: Search_Action,
    capture_target: Capture_Target,
    max_dimension: u32,
}

#assert(size_of(Local_Request) <= MAX_WIRE_REQUEST_BYTES)

Local_Reply :: struct {
    request_id: u64,
    tool: Tool_Request_Kind,
    error: Error_Code,
    detail: Error_Detail,
    status: Reply_Status,
    cursor: Cursor,
    correlation: Correlation_Identity,
    fixed_step: u64,
    observation_sequence: u64,
    presented_frame: u64,
    width: u32,
    height: u32,
    capture_byte_count: u32,
    dropped_count: u32,
    next_sequence: u64,
    text: [MAX_LOCAL_REPLY_PAYLOAD_BYTES]u8,
    text_length: u32,
}
