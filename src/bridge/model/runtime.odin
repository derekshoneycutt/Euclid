package bridgemodel

import contentmodel "../../core/content"
import protocol "../../core/protocol"
import evidence_profile "../../evidence/profile"
import evidence_session "../../evidence/session"
import evidence_trace "../../evidence/trace"
import presentationmodel "../presentation"
import operations "../../animation/operations"
import julialib "../../../libs/julia/bindings"
import userdata "../../persistence/userdata"
import particlemodel "../../particles/model"

import "core:encoding/uuid"
import "core:mem"
import "core:sync"
import "core:thread"
import "core:time"

FORMATION_TIME_INTERVAL_CAPACITY :: particlemodel.FORMATION_TIME_INTERVAL_CAPACITY
Formation_Time_Interval :: particlemodel.Formation_Time_Interval

JULIA_INBOX_MESSAGE_CAPACITY :: 64
DISPLAY_INBOX_MESSAGE_CAPACITY :: 64
JULIA_INBOX_INITIAL_BYTES :: 256 * 1024
DISPLAY_INBOX_INITIAL_BYTES :: 640 * 1024
JULIA_INBOX_BYTE_LIMIT :: 1024 * 1024
DISPLAY_INBOX_BYTE_LIMIT :: 2560 * 1024
JULIA_EVIDENCE_HANDOFF_CAPACITY :: 32
HARNESS_SCENARIO_NAME_CAPACITY :: 256
ANIMATION_TICK_SLOT_COUNT :: 2
JULIA_INTERFACE_GENERATION_SLOT_COUNT :: 2

// Julia_Request_Kind identifies legacy display-to-owner control requests.
Julia_Request_Kind :: enum {
    Initialize,
    Invoke,
    Animation_Tick,
    Shutdown,
}

// Julia_Event_Kind identifies legacy owner-to-display completion events.
Julia_Event_Kind :: enum {
    Initialized,
    Invoke_Complete,
    Animation_Tick_Complete,
    Shutdown_Complete,
}

// Animation_Tick_Slot_State tracks ownership of one bounded tick slot.
Animation_Tick_Slot_State :: enum u8 {
    Free,
    Pending,
    Complete,
    Accepted,
}

// Animation_Tick_Slot owns one immutable query and transactional result batch.
Animation_Tick_Slot :: struct {
    state: Animation_Tick_Slot_State,
    request_id: u64,
    reservation_generation: u64,
    generation: u64,
    sequence: u64,
    host_state: rawptr,
    animation: ^Euclid_Julia_Animation_Interface,
    dt: f32,
    maintenance_dt: f32,
    accelerated: bool,
    show_completed: bool,
    effective_progress: f64,
    formation_intervals: [FORMATION_TIME_INTERVAL_CAPACITY]Formation_Time_Interval,
    formation_interval_count: int,
    submitted_at: time.Tick,
    query_snapshot: Animation_Query_Snapshot,
    scene_batch: Scene_Command_Batch,
}

// Julia_Lifecycle_State tracks the embedded runtime service lifecycle.
Julia_Lifecycle_State :: enum {
    Not_Started,
    Starting,
    Ready,
    Shutdown_Requested,
    Failed,
    Stopped,
}

// Julia_Reload_State tracks one transactional runtime reload.
Julia_Reload_State :: enum {
    Idle,
    Quiescing,
    Including,
    Registering,
    Publishing,
    Failed,
}

// Julia_Reload_Failure_Injection selects one scenario-only reload failure site.
Julia_Reload_Failure_Injection :: enum u8 {
    None,
    Candidate_Load,
    Animation_Enter,
}

// Animation_Tick_Slot_Handle identifies one reservation generation.
Animation_Tick_Slot_Handle :: struct {
    index: i32,
    reservation_generation: u64,
}

// Animation_Lifecycle_Slot_Handle identifies one lifecycle reservation generation.
Animation_Lifecycle_Slot_Handle :: struct {
    index: i32,
    reservation_generation: u64,
}

// Animation_Lifecycle_Slot_State tracks ownership of the lifecycle slot.
Animation_Lifecycle_Slot_State :: enum u8 {
    Free,
    Pending,
    Complete,
}

// Animation_Lifecycle_Outcome records transactional lifecycle completion.
Animation_Lifecycle_Outcome :: enum u8 {
    None,
    Committed,
    Rolled_Back,
}

// Animation_Lifecycle_Slot owns one checked lifecycle transaction.
Animation_Lifecycle_Slot :: struct {
    state: Animation_Lifecycle_Slot_State,
    outcome: Animation_Lifecycle_Outcome,
    request_id: u64,
    reservation_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
    selected_stable_id: uuid.Identifier,
    reset_requested: bool,
    reload_requested: bool,
    host_state: rawptr,
}

Runtime_Initialize_Requested :: struct {
    request_id: u64,
}
Runtime_Content_Initialize_Requested :: struct {
    request_id: u64,
    native_state: rawptr,
}
Animation_Tick_Requested :: struct {
    request_id: u64,
    handle: Animation_Tick_Slot_Handle,
    animation_generation: u64,
    sequence: u64,
}
Animation_Lifecycle_Requested :: struct {
    request_id: u64,
    handle: Animation_Lifecycle_Slot_Handle,
    runtime_generation: u64,
    animation_generation: u64,
}
Harness_Scenario_Requested :: struct {
    request_id: u64,
    scenario_name: string,
    step_count: i64,
}

// Scenario_View_Content_Requested carries display-owned source to the Julia owner.
Scenario_View_Content_Requested :: struct {
    origin: evidence_trace.Identity,
    request_id: u64,
    runtime_generation: u64,
    animation_generation: u64,
    animation: ^Euclid_Julia_Animation_Interface,
    mime: presentationmodel.Presentation_Mime,
    source: []u8,
}

// Active_Operation_Outcome_Ready owns one correlated terminal operation result.
Active_Operation_Outcome_Ready :: struct {
    request_id: u64,
    session_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
    outcome_generation: u64,
    state: u8,
}

// Active_Operation_Progress_Ready carries one immutable accepted-time observation.
Active_Operation_Progress_Ready :: struct {
    request_id: u64,
    session_generation: u64,
    runtime_generation: u64,
    animation_generation: u64,
    elapsed: f64,
    duration: f64,
}

// Active_Operation_Outcome_Acknowledged returns consumer receipt to display ownership.
Active_Operation_Outcome_Acknowledged :: struct {
    identity: operations.Active_Operation_Outcome_Identity,
}

Runtime_Shutdown_Requested :: struct {
    request_id: u64,
 }

// Julia_Completion carries bounded evidence with one owner-thread completion.
Julia_Completion :: struct {
    request_id: u64,
    succeeded: bool,
    evidence: [JULIA_EVIDENCE_HANDOFF_CAPACITY]evidence_trace.Event,
    evidence_count: int,
}

Runtime_Initialized :: struct {
    completion: Julia_Completion,
}
Runtime_Content_Initialized :: struct {
    completion: Julia_Completion,
}
Animation_Tick_Completed :: struct {
    completion: Julia_Completion,
    handle: Animation_Tick_Slot_Handle,
    animation_generation: u64,
    sequence: u64,
}
Animation_Lifecycle_Completed :: struct {
    completion: Julia_Completion,
    handle: Animation_Lifecycle_Slot_Handle,
    runtime_generation: u64,
    animation_generation: u64,
}
Harness_Scenario_Completed :: struct {
    completion: Julia_Completion,
}
Runtime_Shutdown_Completed :: struct {
    completion: Julia_Completion,
}

// Julia_Event is the scalar legacy event representation used by diagnostics and tests.
Julia_Event :: struct {
    kind: Julia_Event_Kind,
    request_kind: Julia_Request_Kind,
    request_id: u64,
    slot_index: i32,
    succeeded: bool,
    evidence: [JULIA_EVIDENCE_HANDOFF_CAPACITY]evidence_trace.Event,
    evidence_count: int,
}

// View_Content_Ready carries independently replaceable presentation source.
View_Content_Ready :: struct {
    origin: evidence_trace.Identity,
    request_id: u64,
    runtime_generation: u64,
    animation_generation: u64,
    presentation_generation: u64,
    animation: ^Euclid_Julia_Animation_Interface,
    content: presentationmodel.Presented_Text,
}

// Exercise_Header_Update carries bounded text to the display-owned header state.
Exercise_Header_Update :: struct {
    animation_generation: u64,
    request_id: u64,
    visible: bool,
    text: []u8,
}

// Exercise_Query_Intent crosses the existing Julia egress with no borrowed storage.
Exercise_Query_Intent :: struct {
    token: u64,
    animation_generation: u64,
    header_request_id: u64,
    load: bool,
    query: contentmodel.Exercise_Query_Request,
}

// Exercise_Operation_State separates admission, worker ownership, and completed copy-out.
Exercise_Operation_State :: enum u8 {
    Idle,
    Queued,
    Admitted,
    Waiting,
    Ready,
}

// Exercise_Operation is one bounded reply slot, guarded across Julia and display owners.
Exercise_Operation :: struct {
    mutex: sync.Mutex,
    next_token: u64,
    inflight_token: u64,
    state: Exercise_Operation_State,
    intent: Exercise_Query_Intent,
    index_generation: u64,
    result: contentmodel.Exercise_Query_Result,
}

// User_Exercise_Intent crosses Julia egress with one fully copied user-store task.
User_Exercise_Intent :: struct {
    request_id: u64,
    animation_generation: u64,
    header_request_id: u64,
    load: bool,
}

// User_Exercise_Operation_State separates egress admission and joined completion.
User_Exercise_Operation_State :: enum u8 {
    Idle,
    Queued,
    Waiting,
    Ready,
}

// User_Exercise_Result_Status keeps store, alias, and owner failures distinguishable.
User_Exercise_Result_Status :: enum u8 {
    Unavailable,
    Ready,
    Invalid_Request,
    Not_Found,
    Retired,
    Database_Failed,
    Missing_Animation,
    Busy,
    Reference_Collision,
    Identity_Collision,
    Read_Only,
    Superseded,
}

// User_Exercise_Operation owns the one bounded reply slot for user exercises.
User_Exercise_Operation :: struct {
    mutex: sync.Mutex,
    next_request_id: u64,
    state: User_Exercise_Operation_State,
    intent: User_Exercise_Intent,
    task: userdata.User_Exercise_Task,
    status: User_Exercise_Result_Status,
    result: userdata.User_Exercise_Task,
    animation_available: bool,
    page_animation_available: [userdata.USER_EXERCISE_LIST_PAGE_CAPACITY]bool,
}

// Exercise_Header_Request_Sequence synchronizes request ordering across owners.
Exercise_Header_Request_Sequence :: struct {
    mutex: sync.Mutex,
    last_issued: u64,
}

// Communication_Send_Outcome distinguishes pressure, allocation, and closure failures.
// Queue_Full also reports temporarily paused admission during a mailbox drain.
Communication_Send_Outcome :: enum u8 {
    Sent,
    Queue_Full,
    Allocation_Failed,
    Runtime_Stopping,
    Channel_Closed,
    Storage_Full,
}

// Julia_Host_Ingress contains display-produced messages borrowed by the Julia owner.
Julia_Host_Ingress :: union {
    Runtime_Initialize_Requested,
    Runtime_Content_Initialize_Requested,
    Animation_Tick_Requested,
    Animation_Lifecycle_Requested,
    Harness_Scenario_Requested,
    Scenario_View_Content_Requested,
    Runtime_Shutdown_Requested,
    protocol.Terminal_Session_Started,
    protocol.Terminal_Session_Closed,
    protocol.Evaluation_Requested,
    protocol.Completion_Requested,
    protocol.Highlight_Requested,
    protocol.Terminal_Interactive_Input,
    protocol.Terminal_Geometry_Accepted,
    protocol.Terminal_Capabilities_Accepted,
    protocol.Tick_Stream_Configuration_Acknowledged,
    protocol.Tick_Pulse,
    Active_Operation_Progress_Ready,
    Active_Operation_Outcome_Ready,
}

// Julia_Host_Egress contains Julia-produced messages borrowed by the display owner.
Julia_Host_Egress :: union {
    Runtime_Initialized,
    Runtime_Content_Initialized,
    Animation_Tick_Completed,
    Animation_Lifecycle_Completed,
    Harness_Scenario_Completed,
    Runtime_Shutdown_Completed,
    View_Content_Ready,
    Exercise_Header_Update,
    Exercise_Query_Intent,
    User_Exercise_Intent,
    Active_Operation_Outcome_Acknowledged,
    protocol.Terminal_Output_Batch,
    protocol.Evaluation_Incomplete,
    protocol.Evaluation_Completed,
    protocol.Completion_Result,
    protocol.Completion_Failed,
    protocol.Highlight_Result,
    protocol.Highlight_Failed,
    protocol.Terminal_Input_Acquired,
    protocol.Terminal_Input_Released,
    protocol.Terminal_Geometry_Observed,
    protocol.Terminal_Capabilities_Observed,
    protocol.Terminal_Session_Ready,
    protocol.Terminal_Session_Stopped,
    protocol.Tick_Stream_Configure_Requested,
    protocol.Tick_Stream_Stop_Requested,
}

// Julia_Egress_Dispatch_Proc borrows one non-event only through display dispatch.
// Destinations must copy anything retained; the router always releases the batch borrow.
Julia_Egress_Dispatch_Proc :: #type proc(
    user_data: rawptr, message: ^Julia_Host_Egress)

// Julia_Runtime_Service owns bridge resources and coordinates worker, presentation,
// request, reload, and animation state for the embedded Julia runtime.
Julia_Runtime_Service :: struct {
    // Service-lifetime allocation backing and evidence state.
    bootstrap_allocator: mem.Allocator,
    asset_root_override: string,
    profile: evidence_profile.State,
    evidence_ring: evidence_trace.Ring,
    evidence_session: ^evidence_session.Session,

    // Embedded runtime handles and worker lifecycle state.
    runtime_host: ^julialib.jl_value_t,
    worker: ^thread.Thread,
    owner_thread_id: int,
    lifecycle: Julia_Lifecycle_State,
    runtime_generation: u64,

    // Bounded worker transport and messages retained across handoffs.
    julia_inbox: Consumer_Mailbox(Julia_Host_Ingress),
    display_inbox: Consumer_Mailbox(Julia_Host_Egress),
    pending_view_content: ^Julia_Host_Egress,
    pending_view_storage: Owned_View_Content,
    display_egress_dispatch: Julia_Egress_Dispatch_Proc,
    display_egress_user_data: rawptr,
    display_pending_view_content: ^Julia_Host_Egress,
    display_pending_view_storage: Owned_View_Content,

    // Request identity, active work, and admission/failure diagnostics.
    next_request_id: u64,
    exercise_header_request_sequence: Exercise_Header_Request_Sequence,
    exercise_operation: Exercise_Operation,
    user_exercise_operation: User_Exercise_Operation,
    active_request_id: u64,
    active_request_kind: Julia_Request_Kind,
    failed_request_count: u64,
    last_failed_request_id: u64,
    last_failed_request_kind: Julia_Request_Kind,
    request_saturation_count: u64,

    // Transactional runtime-reload state and failure diagnostics.
    reload_state: Julia_Reload_State,
    reload_requested: bool,
    reload_failure_injection: Julia_Reload_Failure_Injection,
    reload_failed_package_identity: [32]byte,
    reload_failed_package_identity_valid: bool,

    // Active and staged content plus presentation override state.
    active_content_specification: contentmodel.Animation_Content_Specification,
    pending_content_specification: contentmodel.Animation_Content_Specification,
    presentation_generation: u64,
    presentation_animation_generation_override: u64,
    presentation_animation_override: ^Euclid_Julia_Animation_Interface,
    host_exercise_header_animation_generation: u64,

    // Double-buffered view snapshots and their publication generation.
    view_snapshots: [VIEW_SNAPSHOT_SLOT_COUNT]View_Snapshot,
    view_snapshot_generation: u64,
    published_view_snapshot_index: int,

    // Bounded animation work slots, accumulated timing, and outcome metrics.
    animation_tick_slots: [ANIMATION_TICK_SLOT_COUNT]Animation_Tick_Slot,
    animation_lifecycle_slot: Animation_Lifecycle_Slot,
    animation_generation: u64,
    animation_tick_sequence: u64,
    animation_last_committed_sequence: u64,
    animation_tick_pending: bool,
    animation_accumulated_dt: f32,
    animation_accumulated_authored_dt: f32,
    animation_accumulated_accelerated: bool,
    animation_accumulated_intervals:
        [FORMATION_TIME_INTERVAL_CAPACITY]Formation_Time_Interval,
    animation_accumulated_interval_count: int,
    animation_time_backpressured: bool,
    animation_last_commit_accelerated: bool,
    animation_progress: f64,
    animation_ticks_submitted: u64,
    animation_ticks_committed: u64,
    animation_ticks_coalesced: u64,
    animation_ticks_stale: u64,
    animation_ticks_dropped: u64,
    animation_queue_high_water: u64,
    animation_last_latency_ms: f64,
    animation_max_latency_ms: f64,
}

// Reserve an exercise-header request identity on its producer thread.
exercise_header_request_next :: proc(sequence: ^Exercise_Header_Request_Sequence) -> u64 {
    sync.mutex_lock(&sequence^.mutex)
    defer sync.mutex_unlock(&sequence^.mutex)
    sequence^.last_issued += 1
    if sequence^.last_issued == 0 {
        sequence^.last_issued = 1
    }
    return sequence^.last_issued
}

// Snapshot the latest issued request before a lifecycle transition begins.
exercise_header_request_latest :: proc(
    sequence: ^Exercise_Header_Request_Sequence) -> u64 {
    sync.mutex_lock(&sequence^.mutex)
    defer sync.mutex_unlock(&sequence^.mutex)
    return sequence^.last_issued
}

// Invalidate producer requests issued before a display-owned hide or navigation.
exercise_header_invalidate_requests :: proc(
    sequence: ^Exercise_Header_Request_Sequence, last_applied: ^u64) {
    sync.mutex_lock(&sequence^.mutex)
    defer sync.mutex_unlock(&sequence^.mutex)
    last_applied^ = max(last_applied^, sequence^.last_issued)
}

// animation_capture_rate_ready excludes accelerated work from a new recording cycle.
animation_capture_rate_ready :: proc(service: ^Julia_Runtime_Service) -> bool {
    if service == nil {
        return true
    }
    if service.animation_last_commit_accelerated ||
        service.animation_accumulated_accelerated {
        return false
    }
    for &slot in service.animation_tick_slots {
        if slot.state != .Free && slot.accelerated {
            return false
        }
    }
    return true
}
