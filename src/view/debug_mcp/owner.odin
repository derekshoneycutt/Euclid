package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import endpoint "../../debug_mcp/endpoint"
import live_events "../../debug_mcp/live_events"
import core "../../core"
import diagnostics "../../diagnostics"
import viewevidence "../evidence"
import allocation "../../evidence/allocation"
import uisemantics "../ui/semantics"
import bridgemodel "../../bridge/model"
import trace "../../evidence/trace"
import observe "../../evidence/observe"
import builderui "../ui/builder"
import storage "../../core/storage"
import animation_model "../../core/animation"
import viewsharing "../sharing"

import "core:sync"
import "core:thread"
import "core:time"
import uuid "core:encoding/uuid"

Slot_State :: enum u8 {
    Idle,
    Pending_Display,
    Waiting_Async,
    Reply_Ready,
}

Published_Snapshot :: struct {
    loading: bool,
    ready: bool,
    drawable_unavailable: bool,
    fixed_step: u64,
    simulation_time: f32,
    runtime_lifecycle: int,
    active_animation_name: [128]u8,
    active_animation_name_length: int,
    active_animation_id: [36]u8,
    active_animation_id_length: int,
    focus_name: [64]u8,
    focus_name_length: int,
    process_live_allocations: int,
    process_current_bytes: i64,
    process_peak_bytes: i64,
    process_total_allocations: i64,
    process_bad_frees: int,
    display: observe.Display,
    arena_animation: allocation.Arena_Snapshot,
    arena_snapshot_slots: allocation.Arena_Snapshot,
    arena_display_cache: allocation.Arena_Snapshot,
    arena_sharing_exchange: allocation.Arena_Snapshot,
    ui_native_memory: storage.Tlsf_Owner_Diagnostics,
}

Active_Wait :: struct {
    kind: protocol.Tool_Request_Kind,
    event_kind: trace.Kind,
    event_name: [64]u8,
    event_name_length: int,
    state_name: [64]u8,
    state_name_length: int,
    correlation: protocol.Correlation_Identity,
    after_cursor: protocol.Cursor,
    report_gap: bool,
    started: time.Tick,
    timeout: time.Duration,
    connection_id: u64,
    request_id: u64,
    start_frame_count: u64,
    active: bool,
}

Builder_Pointer_Sample :: struct {
    active: bool,
    action: protocol.Builder_Pointer_Action,
    compound_action: protocol.Builder_Pointer_Action,
    board_x: f32,
    board_y: f32,
    from_x: f32,
    from_y: f32,
    to_x: f32,
    to_y: f32,
    steps: u32,
    step_index: u32,
    generation: u64,
    connection_id: u64,
    request_id: u64,
}

Session_Owner :: struct {
    mutex: sync.Mutex,
    changed: sync.Cond,
    server: endpoint.Server,
    worker: ^thread.Thread,
    shutdown_requested: bool,
    connection_id: u64,
    active_request_id: u64,
    display_connection_id: u64,
    slot_state: Slot_State,
    cancel_requested: bool,
    request_slot: protocol.Local_Request,
    reply_slot: protocol.Local_Reply,
    rx_frame: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REQUEST_BYTES]u8,
    tx_frame: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REPLY_BYTES]u8,
    live_window: live_events.Window,
    published: Published_Snapshot,
    state: ^core.Euclid_General_State,
    logging_state: ^diagnostics.Logging_State,
    pending_viewport: Pending_Viewport_Mutation,
    active_wait: Active_Wait,
    dispatch_cursor: protocol.Cursor,
    last_mutation_cursor: protocol.Cursor,
    text_submission_count: u64,
    active_capture: Active_Capture,
    retained_capture_path: [512]u8,
    retained_capture_connection: u64,
    builder_pointer: Builder_Pointer_Sample,
    builder_held_pointer: Builder_Pointer_Sample,
    dust_identity_sequence: u64,
}

// Allocate and initialize one display-owned MCP session owner.
owner_create :: proc() -> ^Session_Owner {
    owner := new(Session_Owner, context.allocator)
    if owner == nil {
        return nil
    }
    live_events.window_init(&owner.live_window, 0)
    owner.published.loading = true
    return owner
}

// Attach display-owned state and logging sources once startup reaches Julia content.
owner_attach_state :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State,
    logging_state: ^diagnostics.Logging_State) {
    if owner == nil {
        return
    }
    sync.mutex_lock(&owner.mutex)
    owner.state = state
    owner.logging_state = logging_state
    owner.published.ready = state != nil
    owner.published.loading = state == nil
    sync.mutex_unlock(&owner.mutex)
}

// Publish a pointer-free display observation at an owner-controlled frame boundary.
owner_publish_snapshot :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State,
    drawable_unavailable: bool,
    ready: bool,
    ui_native_memory: storage.Tlsf_Owner_Diagnostics = {}) {
    if owner == nil || state == nil {
        return
    }
    display := viewevidence.observe_display_state(state)
    process := allocation.domain_snapshot(state.evidence_allocations)
    snapshot: Published_Snapshot = {
        loading = !ready,
        ready = ready,
        drawable_unavailable = drawable_unavailable,
        fixed_step = display.fixed_step,
        simulation_time = display.simulation_time,
        runtime_lifecycle = int(display.runtime_lifecycle),
        process_live_allocations = process.live_allocations,
        process_current_bytes = process.current_bytes,
        process_peak_bytes = process.peak_bytes,
        process_total_allocations = process.total_allocations,
        process_bad_frees = process.bad_frees,
        display = display,
        arena_animation = owner_arena_animation_snapshot(state),
        arena_snapshot_slots = owner_arena_snapshot_slots_snapshot(state),
        arena_display_cache = owner_arena_display_cache_snapshot(state),
        arena_sharing_exchange = owner_arena_sharing_exchange_snapshot(state),
        ui_native_memory = ui_native_memory,
    }
    owner_snapshot_animation(&snapshot, state)
    owner_snapshot_focus(&snapshot, state)
    sync.mutex_lock(&owner.mutex)
    owner.published = snapshot
    sync.mutex_unlock(&owner.mutex)
}

// Aggregate one arena-owner diagnostic into MCP scalar arena evidence.
owner_add_arena_diagnostics :: proc(
    snapshot: ^allocation.Arena_Snapshot,
    diagnostics: storage.Arena_Owner_Diagnostics) {
    if diagnostics.initialized {
        snapshot.initialized_count += 1
    }
    snapshot.current_used += diagnostics.current_used
    snapshot.current_reserved += diagnostics.current_reserved
    snapshot.current_committed += diagnostics.current_committed
    snapshot.peak_used += diagnostics.peak_used
    snapshot.peak_reserved += diagnostics.peak_reserved
    snapshot.peak_committed += diagnostics.peak_committed
    snapshot.reset_count += diagnostics.reset_count
}

// Sample the display-owned animation arena at the MCP observation boundary.
owner_arena_animation_snapshot :: proc(
    state: ^core.Euclid_General_State) -> allocation.Arena_Snapshot {
    snapshot: allocation.Arena_Snapshot
    owner_add_arena_diagnostics(&snapshot,
        animation_model.animation_memory_diagnostics(&state.animation_memory))
    return snapshot
}

// Sample all bounded Julia view snapshot arenas.
owner_arena_snapshot_slots_snapshot :: proc(
    state: ^core.Euclid_General_State) -> allocation.Arena_Snapshot {
    snapshot: allocation.Arena_Snapshot
    if state.julia_runtime_service == nil {
        return snapshot
    }
    for &slot in state.julia_runtime_service.view_snapshots {
        owner_add_arena_diagnostics(
            &snapshot, storage.arena_owner_diagnostics(&slot.arena))
    }
    return snapshot
}

// Sample the display cache arena.
owner_arena_display_cache_snapshot :: proc(
    state: ^core.Euclid_General_State) -> allocation.Arena_Snapshot {
    snapshot: allocation.Arena_Snapshot
    owner_add_arena_diagnostics(
        &snapshot, storage.arena_owner_diagnostics(&state.dynview.cache_arena))
    return snapshot
}

// Sample the sharing-exchange arena owned by the display runtime.
owner_arena_sharing_exchange_snapshot :: proc(
    state: ^core.Euclid_General_State) -> allocation.Arena_Snapshot {
    snapshot: allocation.Arena_Snapshot
    arena := viewsharing.exchange_runtime_arena(state)
    if arena != nil {
        owner_add_arena_diagnostics(&snapshot, storage.arena_owner_diagnostics(arena))
        snapshot.initialized_count = max(snapshot.initialized_count, 1)
    }
    return snapshot
}

// Copy active animation identity and PARENT/NAME text into fixed snapshot storage.
owner_snapshot_animation :: proc(
    snapshot: ^Published_Snapshot,
    state: ^core.Euclid_General_State) {
    if state == nil || state.julia_interface == nil {
        return
    }
    animation := state.julia_interface.current_animation
    if animation == nil {
        animation = state.julia_interface.selected_animation
    }
    if animation == nil {
        return
    }
    snapshot.active_animation_name_length = owner_animation_name(snapshot, animation)
    uuid_buffer: [36]u8
    id_text := uuid.to_string(animation.stable_id, uuid_buffer[:])
    copy(snapshot.active_animation_id[:], transmute([]u8)id_text)
    snapshot.active_animation_id_length = len(id_text)
}

// Copy PARENT/NAME for one animation registry node into fixed snapshot storage.
owner_animation_name :: proc(
    snapshot: ^Published_Snapshot,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) -> int {
    if animation == nil {
        return 0
    }
    written := 0
    if animation.parent != nil {
        parent_length := len(animation.parent.name)
        if parent_length > len(snapshot.active_animation_name) {
            parent_length = len(snapshot.active_animation_name)
        }
        copy(snapshot.active_animation_name[:parent_length],
            transmute([]u8)animation.parent.name)
        written = parent_length
        if written < len(snapshot.active_animation_name) {
            snapshot.active_animation_name[written] = '/'
            written += 1
        }
    }
    name_length := len(animation.name)
    if written + name_length > len(snapshot.active_animation_name) {
        name_length = len(snapshot.active_animation_name) - written
    }
    copy(snapshot.active_animation_name[written:],
        transmute([]u8)animation.name[:name_length])
    return written + name_length
}

// Copy the stable label for the currently focused semantic node.
owner_snapshot_focus :: proc(
    snapshot: ^Published_Snapshot,
    state: ^core.Euclid_General_State) {
    snapshot.focus_name_length = 0
    if state == nil {
        return
    }
    focus_snapshot := uisemantics.semantic_snapshot(&state.semantic_focus)
    if focus_snapshot == nil {
        return
    }
    index := uisemantics.semantic_node_index(
        focus_snapshot, state.semantic_focus.logical_focus)
    if index < 0 {
        return
    }
    node := focus_snapshot.nodes[index]
    label_length := int(node.label_length)
    if label_length == 0 || label_length > len(snapshot.focus_name) {
        return
    }
    start := int(node.label_offset)
    copy(snapshot.focus_name[:label_length],
        focus_snapshot.text[start:start + label_length])
    snapshot.focus_name_length = label_length
}

// Admit one decoded request only from the I/O worker at the idle slot boundary.
owner_admit_request :: proc(
    owner: ^Session_Owner,
    connection_id: u64,
    request: protocol.Local_Request) -> bool {
    if owner == nil {
        return false
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if owner.slot_state != .Idle || owner.shutdown_requested {
        return false
    }
    owner.connection_id = connection_id
    owner.active_request_id = request.request_id
    owner.request_slot = request
    owner.cancel_requested = false
    owner.slot_state = .Pending_Display
    sync.cond_broadcast(&owner.changed)
    return true
}

// Borrow the next display-pending request as a stable owner snapshot.
owner_take_pending :: proc(
    owner: ^Session_Owner) -> (protocol.Local_Request, bool) {
    if owner == nil {
        return {}, false
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if owner.slot_state != .Pending_Display || owner.cancel_requested {
        return {}, false
    }
    owner.display_connection_id = owner.connection_id
    return owner.request_slot, true
}

// Publish an immediate display reply at the pending slot boundary.
owner_reply_immediate :: proc(
    owner: ^Session_Owner,
    request_id: u64,
    reply: protocol.Local_Reply) -> bool {
    if owner == nil {
        return false
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    return owner_reply_immediate_locked(owner, request_id, reply)
}

// Commit a display reply with the session lock already held.
owner_reply_immediate_locked :: proc(
    owner: ^Session_Owner, request_id: u64,
    reply: protocol.Local_Reply) -> bool {
    slot_accepts_reply := owner.slot_state == .Pending_Display ||
        (owner.slot_state == .Waiting_Async &&
            reply.tool == .Builder_Pointer)
    if !slot_accepts_reply ||
        owner.active_request_id != request_id ||
        owner.connection_id != owner.display_connection_id || owner.cancel_requested {
        return false
    }
    owner.reply_slot = reply
    owner_stamp_reply(owner, &owner.reply_slot)
    owner.reply_slot.request_id = request_id
    owner.slot_state = .Reply_Ready
    sync.cond_broadcast(&owner.changed)
    return true
}

// Record cancellation for a matching in-flight request.
owner_cancel_request :: proc(owner: ^Session_Owner, request_id: u64) {
    if owner == nil {
        return
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if owner.active_request_id == request_id &&
        owner.slot_state != .Idle && owner.slot_state != .Reply_Ready {
        owner.cancel_requested = true
        if owner.builder_pointer.request_id == request_id {
            owner.builder_pointer = {}
        }
        sync.cond_broadcast(&owner.changed)
    }
}

// Invalidate all reply eligibility after an I/O disconnect.
owner_disconnect :: proc(owner: ^Session_Owner) {
    if owner == nil {
        return
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    owner.connection_id += 1
    owner.slot_state = .Idle
    owner.active_request_id = 0
    owner.cancel_requested = false
    owner.builder_pointer = {}
    sync.cond_broadcast(&owner.changed)
}

// Start the I/O worker after the server endpoint is bound.
owner_start_worker :: proc(owner: ^Session_Owner) -> bool {
    if owner == nil {
        return false
    }
    if endpoint.server_start(&owner.server) != .None {
        return false
    }
    owner.live_window.instance_id = u64(owner.server.pid)
    owner.worker = thread.create(owner_io_worker)
    if owner.worker == nil {
        endpoint.server_close(&owner.server)
        return false
    }
    owner.worker.data = owner
    owner.worker.init_context = context
    thread.start(owner.worker)
    return true
}

// Quiesce IPC before runtime shutdown, leaving the borrowed live window intact.
owner_stop_worker :: proc(owner: ^Session_Owner) {
    if owner == nil {
        return
    }
    sync.mutex_lock(&owner.mutex)
    owner.shutdown_requested = true
    sync.cond_broadcast(&owner.changed)
    sync.mutex_unlock(&owner.mutex)
    if owner.worker != nil {
        thread.join(owner.worker)
        thread.destroy(owner.worker)
        owner.worker = nil
    }
    endpoint.server_close(&owner.server)
}

// Reclaim the owner only after runtime teardown has retired evidence producers.
owner_destroy :: proc(owner: ^Session_Owner) {
    if owner == nil {
        return
    }
    capture_discard_retained(owner)
    free(owner)
}

// Stop an owner that has no live runtime borrowing its evidence window.
owner_stop_and_destroy :: proc(owner: ^Session_Owner) {
    owner_stop_worker(owner)
    owner_destroy(owner)
}

// Service a pending request once at a display frame boundary.
owner_service_pending :: proc(owner: ^Session_Owner) {
    if owner == nil {
        return
    }
    owner_evaluate_waits(owner)
    capture_retire_stale(owner)
    request, pending := owner_take_pending(owner)
    if !pending {
        return
    }
    owner.dispatch_cursor = {
        instance_id = owner.live_window.instance_id,
        sequence = owner.live_window.next_sequence,
    }
    owner_dispatch_pending(owner, request)
}

// Stamp display-boundary metadata on one reply before it becomes visible to I/O.
// Mutations report the live cursor captured before they were applied, so a later
// read or wait from that cursor observes every event the mutation produced.
owner_stamp_reply :: proc(owner: ^Session_Owner, reply: ^protocol.Local_Reply) {
    if reply.fixed_step == 0 {
        reply.fixed_step = owner.published.fixed_step
    }
    if reply.presented_frame == 0 {
        reply.presented_frame = owner.live_window.presented_frame_count
    }
    reply.observation_sequence = owner.live_window.next_sequence
    if reply.cursor != {} {
        return
    }
    if !owner_tool_mutates(reply.tool) {
        reply.cursor = {
            instance_id = owner.live_window.instance_id,
            sequence = owner.live_window.next_sequence,
        }
        return
    }
    reply.cursor = owner.dispatch_cursor
    if reply.error == .None {
        owner.last_mutation_cursor = owner.dispatch_cursor
    }
}

// Return whether one tool changes display-owned state when admitted.
owner_tool_mutates :: proc(tool: protocol.Tool_Request_Kind) -> bool {
    #partial switch tool {
    case .Select_Animation, .Control_Playback, .Set_Viewport,
        .Set_View_Content, .Search_Library, .Control_Builder,
        .Builder_Pointer, .Control_Dust, .Reload_Runtime:
        return true
    case:
        return false
    }
}

// Dispatch one admitted request by tool-kind.
owner_dispatch_pending :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    #partial switch request.kind {
    case .Get_State, .List_Animations, .Read_Events, .Read_Diagnostics,
        .Inspect_Builder, .Inspect_Scene:
        owner_dispatch_inspect(owner, request)
    case .Wait_Event, .Wait_State:
        owner_dispatch_wait(owner, request)
    case .Select_Animation:
        owner_dispatch_select(owner, request)
    case .Control_Playback:
        owner_dispatch_playback(owner, request)
    case .Set_Viewport:
        owner_dispatch_viewport(owner, request)
    case .Set_View_Content:
        owner_dispatch_view_content(owner, request)
    case .Search_Library:
        owner_dispatch_library(owner, request)
    case .Capture_Screenshot:
        owner_dispatch_capture(owner, request)
    case .Control_Builder:
        owner_dispatch_control_builder(owner, request)
    case .Builder_Pointer:
        owner_dispatch_builder_pointer(owner, request)
    case .Control_Dust:
        owner_dispatch_control_dust(owner, request)
    case .Reload_Runtime:
        owner_dispatch_reload(owner, request)
    case:
        owner_dispatch_invalid(owner, request)
    }
}

// Dispatch one ordinary runtime reload request.
owner_dispatch_reload :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    reply: protocol.Local_Reply = {
        tool = .Reload_Runtime,
        error = .Unavailable,
        detail = .Reload_Unavailable,
    }
    if owner.state != nil {
        reply = handle_reload_runtime(owner.state)
        reply.tool = .Reload_Runtime
    }
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one read-only inspect request.
owner_dispatch_inspect :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    reply := handle_inspect_request(owner, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one animation selection request.
owner_dispatch_select :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Select_Animation,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_select_animation(owner.state, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one playback transport request.
owner_dispatch_playback :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Control_Playback,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_control_playback(owner.state, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one typed Builder control to the ordinary Builder surface owner.
owner_dispatch_control_builder :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Control_Builder,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_control_builder(owner.state, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one board-pointer sample and keep the slot waiting for frame consumption.
owner_dispatch_builder_pointer :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Builder_Pointer,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_builder_pointer(owner.state, owner, request)
    if reply.error != .None {
        _ = owner_reply_immediate(owner, request.request_id, reply)
    }
}

// Dispatch one bounded dust admission through the particle owner.
owner_dispatch_control_dust :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Control_Dust,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_control_dust(owner, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Admit one frame-stepped Builder pointer sample at the display slot boundary.
owner_admit_builder_pointer :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request,
    state: ^core.Euclid_General_State) -> bool {
    if owner == nil || state == nil {
        return false
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    owner_reconcile_builder_hold(owner, state)
    action := request.builder_pointer_action
    continues_hold := owner.builder_held_pointer.active &&
        (action == .Hold || action == .Release)
    if owner.slot_state != .Pending_Display ||
        owner.cancel_requested ||
        owner.builder_pointer.active ||
        (state.ui_runtime.input.press_owner.active && !continues_hold) {
        return false
    }
    owner.builder_pointer = {
        active = true,
        action = request.builder_pointer_action,
        board_x = request.pointer_from_x,
        board_y = request.pointer_from_y,
        compound_action = request.builder_pointer_action,
        from_x = request.pointer_from_x,
        from_y = request.pointer_from_y,
        to_x = request.pointer_to_x,
        to_y = request.pointer_to_y,
        steps = request.pointer_steps,
        step_index = 0,
        generation = state.builder.generation,
        connection_id = owner.connection_id,
        request_id = request.request_id,
    }
    owner.slot_state = .Waiting_Async
    sync.cond_broadcast(&owner.changed)
    return true
}

// Prefer the pending request; otherwise keep an acknowledged Builder press down.
owner_take_builder_pointer :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State) -> (Builder_Pointer_Sample, bool) {
    if owner == nil || state == nil {
        return {}, false
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    owner_reconcile_builder_hold(owner, state)
    sample := owner.builder_pointer
    if !sample.active {
        held := owner.builder_held_pointer
        held.request_id = 0
        held.action = .Hold
        return held, held.active
    }
    if owner.cancel_requested ||
        sample.connection_id != owner.connection_id ||
        sample.generation != state.builder.generation ||
        !builderui.is_builder_selected(state) ||
        !builderui.builder_typed_controls_admissible(state) {
        return sample, false
    }
    visible := builder_pointer_visible_sample(sample)
    return visible, true
}

// Drop only the MCP-owned capture when its connection or Builder context is lost.
owner_reconcile_builder_hold :: proc(
    owner: ^Session_Owner, state: ^core.Euclid_General_State) {
    held := owner.builder_held_pointer
    if !held.active {
        return
    }
    same_generation := held.generation == state.builder.generation
    if !same_generation || !builderui.is_builder_selected(state) ||
        state.ui_runtime.input.press_owner.kind != .Builder_Placement ||
        !state.ui_runtime.input.press_owner.active {
        owner.builder_held_pointer = {}
        return
    }
    compound_abandoned := (held.compound_action == .Click ||
        held.compound_action == .Drag) &&
        held.request_id != owner.builder_pointer.request_id
    if held.connection_id != owner.connection_id || compound_abandoned ||
        !builderui.builder_typed_controls_admissible(state) {
        builderui.builder_cancel_gesture(state)
        owner.builder_held_pointer = {}
    }
}

// Derive the current visible phase for one fixed compound gesture record.
builder_pointer_visible_sample :: proc(
    record: Builder_Pointer_Sample) -> Builder_Pointer_Sample {
    result := record
    if record.compound_action == .Click {
        return builder_pointer_click_sample(record)
    }
    if record.compound_action == .Drag {
        return builder_pointer_drag_sample(record)
    }
    return result
}

// Resolve the press/release pair for one click gesture.
builder_pointer_click_sample :: proc(
    record: Builder_Pointer_Sample) -> Builder_Pointer_Sample {
    result := record
    result.action = record.step_index == 0 ? .Press : .Release
    result.board_x = record.from_x
    result.board_y = record.from_y
    return result
}

// Resolve press, interpolated holds and release for one drag gesture.
builder_pointer_drag_sample :: proc(
    record: Builder_Pointer_Sample) -> Builder_Pointer_Sample {
    result := record
    steps := record.steps
    if steps == 0 {
        steps = 4
    }
    if record.step_index == 0 {
        result.action = .Press
        result.board_x = record.from_x
        result.board_y = record.from_y
        return result
    }
    if record.step_index <= steps {
        ratio := f32(record.step_index) / f32(steps)
        result.action = .Hold
        result.board_x = record.from_x +
            (record.to_x - record.from_x) * ratio
        result.board_y = record.from_y +
            (record.to_y - record.from_y) * ratio
        return result
    }
    result.action = .Release
    result.board_x = record.to_x
    result.board_y = record.to_y
    return result
}

// Complete or reject one frame-consumed Builder pointer sample.
owner_finish_builder_pointer :: proc(
    owner: ^Session_Owner,
    sample: Builder_Pointer_Sample,
    consumed: bool) {
    if owner == nil || sample.request_id == 0 {
        return
    }
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if consumed && (sample.action == .Press || sample.action == .Hold) &&
        owner.state.ui_runtime.input.press_owner.kind == .Builder_Placement &&
        owner.state.ui_runtime.input.press_owner.active {
        owner.builder_held_pointer = sample
    } else if consumed && sample.action == .Release {
        owner.builder_held_pointer = {}
    }
    compound := &owner.builder_pointer
    if compound.request_id != sample.request_id ||
        compound.connection_id != sample.connection_id {
        return
    }
    reply: protocol.Local_Reply = {
        tool = .Builder_Pointer,
    }
    if !consumed {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Gesture_Invalid
    } else if (compound.compound_action == .Click ||
        compound.compound_action == .Drag) && sample.action != .Release {
        compound.step_index += 1
        return
    }
    owner.builder_pointer = {}
    _ = owner_reply_immediate_locked(owner, sample.request_id, reply)
}

// Dispatch one viewport request.
owner_dispatch_viewport :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Set_Viewport,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_set_viewport(owner.state, owner, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one view-content request.
owner_dispatch_view_content :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Set_View_Content,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_set_view_content(owner.state, owner, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one Library search request.
owner_dispatch_library :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Search_Library,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    reply := handle_search_library(owner.state, request)
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one unsupported tool-kind rejection.
owner_dispatch_invalid :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    reply: protocol.Local_Reply = {
        tool = request.kind,
        error = .Invalid_Argument,
    }
    _ = owner_reply_immediate(owner, request.request_id, reply)
}

// Dispatch one post-present screenshot admission.
owner_dispatch_capture :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = .Capture_Screenshot,
            error = .Unavailable,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    sync.mutex_lock(&owner.mutex)
    reply: protocol.Local_Reply
    if owner.active_request_id == request.request_id &&
        owner.connection_id == owner.display_connection_id &&
        owner.slot_state == .Pending_Display && !owner.cancel_requested {
        reply = handle_capture_screenshot(owner, owner.state, request,
            owner.published.drawable_unavailable)
        if reply.error == .None {
            owner.slot_state = .Waiting_Async
        }
    }
    sync.mutex_unlock(&owner.mutex)
    if reply.error != .None {
        _ = owner_reply_immediate(owner, request.request_id, reply)
    }
}

// Admit one wait or reject it immediately.
owner_dispatch_wait :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) {
    if owner.state == nil {
        reply: protocol.Local_Reply = {
            tool = request.kind,
            error = .Not_Ready,
        }
        _ = owner_reply_immediate(owner, request.request_id, reply)
        return
    }
    sync.mutex_lock(&owner.mutex)
    reply: protocol.Local_Reply
    if owner.active_request_id == request.request_id &&
        owner.connection_id == owner.display_connection_id &&
        owner.slot_state == .Pending_Display && !owner.cancel_requested {
        reply = handle_wait_request(owner, request)
    }
    sync.mutex_unlock(&owner.mutex)
    if reply.status == .Matched || reply.error != .None {
        _ = owner_reply_immediate(owner, request.request_id, reply)
    }
}
