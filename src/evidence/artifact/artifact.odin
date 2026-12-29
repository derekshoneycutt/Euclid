package artifact

// Package artifact writes completed scenario evidence without runtime authority.

import "../observe"
import trace "../trace"
import "core:fmt"
import "core:os"
import json "core:encoding/json"
import log "core:log"
import allocation_evidence "../allocation"

ARTIFACT_MAX_EVENTS :: trace.TRACE_RING_CAPACITY * 16

ARTIFACT_SCHEMA_VERSION :: 2

// Stable scenario outcome serialized into the canonical manifest.
Result :: enum u8 {
    Passed,
    Failed,
    Inconclusive,
}

// Stable explanation for a failed or inconclusive scenario outcome.
//
// None accompanies successful runs. The remaining values distinguish behavioral
// failure from missing evidence so consumers do not infer success from process exit.
Reason :: enum u8 {
    None,
    Wait_Timeout,
    Assertion_Failed,
    Required_Evidence_Lost,
    Capture_Failed,
}

// Fixed prefix identifying and describing the binary trace payload.
//
// The header precedes contiguous trace.Event records and remains eight bytes so
// readers can reject incompatible schemas before decoding any event.
Trace_Header :: struct {
    // File identity; canonical bundles write the ASCII bytes "EUCL".
    magic: [4]u8,

    // Trace vocabulary version and serialized record width.
    schema_version: u16,
    event_size: u16,
}

#assert(size_of(Trace_Header) == 8)

// Canonical scenario result and trace-completeness summary.
//
// This value contains only scalar evidence selected by the scenario owner. The
// artifact writer serializes it but does not reinterpret or authorize the outcome.
Manifest :: struct {
    // Overall scenario outcome and its stable explanation.
    result: Result,
    reason: Reason,
    failed_step: int,

    // Completeness and final sequence metadata for the exported trace snapshot.
    trace_complete: bool,
    last_trace_sequence: u64,
}

// Borrowed and scalar evidence required to write one canonical bundle.
Bundle :: struct {
    manifest: Manifest,
    events: []trace.Event,
    state: observe.Display,
    julia_host: observe.Julia_Host,
    simulation: observe.Simulation,
    allocations: allocation_evidence.Snapshot,
    arena_baselines: allocation_evidence.Arena_Baselines,
    library_storage: observe.Library_Storage,
}

//   Serialize one retained arena checkpoint and its final assertion sample.
artifact_arena_baseline_json :: proc(
    baselines: allocation_evidence.Arena_Baselines,
    kind: allocation_evidence.Arena_Domain_Kind) -> string {

    checkpoint := baselines.snapshots[kind]
    observed := baselines.observed[kind]
    return fmt.tprintf(
        "{{\"checkpoint_present\":%v,\"assertion_present\":%v," +
        "\"matched\":%v,\"checkpoint\":{{\"current_used\":%d," +
        "\"current_reserved\":%d,\"current_committed\":%d," +
        "\"peak_used\":%d,\"peak_reserved\":%d,\"peak_committed\":%d," +
        "\"reset_count\":%d,\"initialized_count\":%d}}," +
        "\"observed\":{{\"current_used\":%d,\"current_reserved\":%d," +
        "\"current_committed\":%d,\"peak_used\":%d," +
        "\"peak_reserved\":%d,\"peak_committed\":%d," +
        "\"reset_count\":%d,\"initialized_count\":%d}}}}",
        baselines.present[kind], baselines.observed_present[kind],
        baselines.matched[kind], checkpoint.current_used,
        checkpoint.current_reserved, checkpoint.current_committed,
        checkpoint.peak_used, checkpoint.peak_reserved,
        checkpoint.peak_committed, checkpoint.reset_count,
        checkpoint.initialized_count, observed.current_used,
        observed.current_reserved, observed.current_committed,
        observed.peak_used, observed.peak_reserved, observed.peak_committed,
        observed.reset_count, observed.initialized_count)
}

//   Serialize aggregate tracking counters and all retained arena assertions.
artifact_allocations_json :: proc(bundle: Bundle) -> string {
    animation_json := artifact_arena_baseline_json(
        bundle.arena_baselines, .Animation)
    snapshot_slots_json := artifact_arena_baseline_json(
        bundle.arena_baselines, .Snapshot_Slots)
    display_cache_json := artifact_arena_baseline_json(
        bundle.arena_baselines, .Display_Cache)
    sharing_exchange_json := artifact_arena_baseline_json(
        bundle.arena_baselines, .Sharing_Exchange)
    return fmt.tprintf(
        "{{\"live_allocations\":%d,\"current_bytes\":%d," +
        "\"peak_bytes\":%d,\"total_allocations\":%d,\"bad_frees\":%d," +
        "\"arenas\":{{\"animation\":%s,\"snapshot_slots\":%s," +
        "\"display_cache\":%s,\"sharing_exchange\":%s}},\"library\":%s}}\n",
        bundle.allocations.live_allocations, bundle.allocations.current_bytes,
        bundle.allocations.peak_bytes, bundle.allocations.total_allocations,
        bundle.allocations.bad_frees, animation_json, snapshot_slots_json,
        display_cache_json, sharing_exchange_json,
        artifact_library_storage_json(bundle.library_storage))
}

//   Serialize canonical scenario outcome metadata.
artifact_manifest_json :: proc(manifest: Manifest) -> string {
    return fmt.tprintf(
        "{{\"schema_version\":%d,\"result\":\"%s\",\"reason\":\"%s\"," +
        "\"failed_step\":%d,\"trace_complete\":%v," +
        "\"last_trace_sequence\":%d,\"artifacts\":{{" +
        "\"trace\":\"evidence.bin\",\"state\":\"state.json\"," +
        "\"allocations\":\"allocations.json\"}}}}\n",
        ARTIFACT_SCHEMA_VERSION, artifact_result_name(manifest.result),
        artifact_reason_name(manifest.reason), manifest.failed_step,
        manifest.trace_complete, manifest.last_trace_sequence)
}

// Serialize particle settling diagnostics as an embeddable JSON object body.
artifact_dust_state_json :: proc(state: observe.Display) -> string {
    return fmt.tprintf(
        "\"dust_live_count\":%d,\"dust_airborne_count\":%d," +
        "\"dust_grounded_count\":%d," +
        "\"dust_peak_speed_sq\":%g," +
        "\"dust_kinetic_measure\":%g," +
        "\"dust_field_solve_node_count\":%d," +
        "\"dust_tool_contact_overflow_count\":%d," +
        "\"dust_tool_contact_coalesced_count\":%d," +
        "\"dust_tool_contact_sample_count\":%d," +
        "\"dust_tool_contact_field_node_visit_count\":%d," +
        "\"dust_rendered_count\":%d",
        state.dust_live_count, state.dust_airborne_count,
        state.dust_grounded_count, state.dust_peak_speed_sq,
        state.dust_kinetic_measure, state.dust_field_solve_node_count,
        state.dust_tool_contact_overflow_count,
        state.dust_tool_contact_coalesced_count,
        state.dust_tool_contact_sample_count,
        state.dust_tool_contact_field_node_visit_count,
        state.dust_rendered_count)
}

// Serialize one synchronized producer-ring summary as an embeddable JSON object.
artifact_trace_state_json :: proc(state: observe.Trace_State) -> string {
    return fmt.tprintf(
        "{{\"producer\":%d,\"evidence_complete\":%v," +
        "\"event_count\":%d,\"pending_drops\":%d,\"next_sequence\":%d}}",
        state.producer, state.evidence_complete, state.event_count,
        state.pending_drops, state.next_sequence)
}

// Serialize the joined simulation worker observations as an embeddable object body.
artifact_simulation_state_json :: proc(state: observe.Simulation) -> string {
    return fmt.tprintf(
        "\"simulation_workers\":{{\"particle\":%s,\"constraint\":%s," +
        "\"shape_cache\":%s,\"dynview\":%s}}",
        artifact_trace_state_json(state.particle),
        artifact_trace_state_json(state.constraint),
        artifact_trace_state_json(state.shape_cache),
        artifact_trace_state_json(state.dynview))
}

    // Serialize terminal graphics counters as an embeddable JSON object body.
    artifact_terminal_graphics_state_json :: proc(state: observe.Display) -> string {
        return fmt.tprintf(
        "\"terminal_graphics\":{{\"transfer_admission_count\":%d," +
        "\"transfer_rejection_count\":%d,\"decode_count\":%d," +
        "\"failure_count\":%d,\"cancellation_count\":%d," +
        "\"publication_count\":%d,\"stale_completion_count\":%d," +
        "\"eviction_count\":%d,\"draw_count\":%d," +
        "\"draw_rejection_count\":%d,\"cpu_byte_count\":%d," +
        "\"gpu_byte_count\":%d,\"animation_decode_byte_count\":%d," +
        "\"animated_attachment_count\":%d," +
        "\"animation_admission_count\":%d," +
        "\"animation_rejection_count\":%d," +
        "\"gif_preflight_acceptance_count\":%d," +
        "\"gif_preflight_rejection_count\":%d,\"queue_full_count\":%d," +
        "\"playback_transition_count\":%d," +
        "\"playback_completion_count\":%d," +
        "\"playback_upload_failure_count\":%d," +
        "\"playback_stale_count\":%d,\"visibility_pause_count\":%d," +
        "\"visibility_resume_count\":%d}}",
        state.graphics_transfer_admission_count,
        state.graphics_transfer_rejection_count, state.graphics_decode_count,
        state.graphics_failure_count, state.graphics_cancellation_count,
        state.graphics_publication_count, state.graphics_stale_completion_count,
        state.graphics_eviction_count, state.graphics_draw_count,
        state.graphics_draw_rejection_count, state.graphics_cpu_byte_count,
        state.graphics_gpu_byte_count, state.graphics_animation_decode_byte_count,
        state.graphics_animated_attachment_count,
        state.graphics_animation_admission_count,
        state.graphics_animation_rejection_count,
        state.graphics_gif_preflight_acceptance_count,
        state.graphics_gif_preflight_rejection_count,
        state.graphics_queue_full_count, state.graphics_playback_transition_count,
        state.graphics_playback_completion_count,
        state.graphics_playback_upload_failure_count,
        state.graphics_playback_stale_count,
        state.graphics_visibility_pause_count, state.graphics_visibility_resume_count)
    }

// artifact_colored_draw_state_json serializes bounded stroke-reduction evidence.
artifact_colored_draw_state_json :: proc(state: observe.Display) -> string {
    return fmt.tprintf(
        "\"colored_draw\":{{\"vertices\":%d,\"indices\":%d," +
        "\"curve_candidate_points\":%d,\"curve_retained_points\":%d," +
        "\"curve_retention_ratio\":%g,\"primitive_overflows\":%d}}",
        state.colored_vertex_count, state.colored_index_count,
        state.curve_candidate_point_count, state.curve_retained_point_count,
        state.curve_retention_ratio, state.colored_primitive_overflow_count)
}

// Serialize session playback choices and effective capture timing at the snapshot root.
artifact_playback_state_json :: proc(state: observe.Display) -> string {
    return fmt.tprintf(
        "\"simulation_paused\":%v,\"animation_policy_paused\":%v," +
        "\"construction_paused\":%v,\"animation_completed\":%v," +
        "\"animation_completion_pending\":%v,\"animation_completion_failed\":%v," +
        "\"animation_controls_hidden\":%v,\"animation_playback_rate\":%d," +
        "\"animation_effective_rate\":%d,\"recording_playback_status\":%d," +
        "\"recording_playback_action_count\":%d,\"recording_playback_cursor\":%d," +
        "\"exchange_phase\":%d,\"exported_collection_count\":%d," +
        "\"imported_collection_count\":%d,\"builder_recording_phase\":%d," +
        "\"builder_take_step_count\":%d,\"builder_recorded_shape_count\":%d," +
        "\"builder_save_available\":%v",
        state.simulation_paused, state.animation_policy_paused,
        state.construction_paused, state.animation_completed,
        state.animation_completion_pending, state.animation_completion_failed,
        state.animation_controls_hidden, state.animation_playback_rate,
        state.animation_effective_rate, state.recording_playback_status,
        state.recording_playback_action_count, state.recording_playback_cursor,
        int(state.exchange_phase), state.exported_collection_count,
        state.imported_collection_count, state.builder_recording_phase,
        state.builder_take_step_count, state.builder_recorded_shape_count,
        state.builder_save_available)
}

//   Serialize the synchronized display, host, and simulation observation snapshot.
artifact_state_json :: proc(
    state: observe.Display, julia_host: observe.Julia_Host,
    simulation: observe.Simulation) -> string {
    return fmt.tprintf(
        "{{\"fixed_step\":%d,\"simulation_time\":%g,%s," +
        "\"runtime_lifecycle\":%d," +
        "\"runtime_generation\":%d,\"active_runtime_request_id\":%d," +
        "\"failed_runtime_request_count\":%d,\"animation_generation\":%d," +
        "\"animation_tick_sequence\":%d," +
        "\"animation_last_committed_sequence\":%d," +
        "\"point_count\":%d,\"transform_count\":%d,\"arc_count\":%d," +
        "\"constraint_count\":%d," +
        "\"particle_count\":%d,%s,\"dynview_enabled\":%v," +
        "%s," +
        "\"gif_capture_active\":%v,\"gif_captured_frames\":%d," +
        "\"png_save_count\":%d,\"png_width\":%d,\"png_height\":%d," +
        "\"evidence_complete\":%v,\"display_event_count\":%d," +
        "\"display_pending_drops\":%d,%s,%s,%s,%s,%s,%s,%s,%s}}\n",
        state.fixed_step, state.simulation_time, artifact_playback_state_json(state),
        state.runtime_lifecycle, state.runtime_generation,
        state.active_runtime_request_id, state.failed_runtime_request_count,
        state.animation_generation, state.animation_tick_sequence,
        state.animation_last_committed_sequence, state.point_count,
        state.transform_count, state.arc_count, state.constraint_count,
        state.particle_count,
        artifact_dust_state_json(state), state.dynview_enabled,
        artifact_view_state_json(state),
        state.gif_capture_active, state.gif_captured_frames,
        state.png_save_count, state.png_width, state.png_height,
        state.required_evidence_complete, state.trace.event_count,
        state.trace.pending_drops, artifact_julia_host_state_json(julia_host),
        artifact_colored_draw_state_json(state),
        artifact_terminal_graphics_state_json(state),
        artifact_simulation_state_json(simulation), artifact_settings_state_json(state),
        artifact_accordion_state_json(state), artifact_tree_state_json(state),
        artifact_presentation_effects_state_json(state.presentation_effects))
}

// Serialize view motion and viewport scalars as one stable JSON fragment.
artifact_view_state_json :: proc(state: observe.Display) -> string {
    return fmt.tprintf(
        "\"inspection_view_progress\":%g,\"inspection_view_target_progress\":%g," +
        "\"inspection_view_moving\":%v,\"view_text_scroll_y\":%g," +
        "\"view_text_scroll_max\":%g,\"vertical_split_x\":%g," +
        "\"horizontal_split_y\":%g",
        state.inspection_view_progress, state.inspection_view_target_progress,
        state.inspection_view_moving, state.view_text_scroll_y,
        state.view_text_scroll_max, state.vertical_split_x, state.horizontal_split_y)
}

// Serialize pane-local surface identity, dust counts, and arrival styles.
artifact_presentation_effects_state_json :: proc(
    effects: observe.Presentation_Effects) -> string {
    return fmt.tprintf("\"presentation_effects\":{{\"publication_pending\":%v,\"surface\":\"%v\"," +
        "\"surface_switch_count\":%d,\"arrival_selection\":\"%v\"," +
        "\"arrival_style\":\"%v\",\"arrival_active\":%v," +
        "\"arrival_awaiting_targets\":%v,\"arrival_particle_count\":%d," +
        "\"departure_particle_count\":%d,%s}}",
        effects.publication_pending, effects.surface, effects.surface_switch_count,
        effects.arrival_selection, effects.arrival_style, effects.arrival_active,
        effects.arrival_awaiting_targets, effects.arrival_particle_count,
        effects.departure_particle_count, artifact_reclamation_state_json(effects))
}

// Serialize bounded material populations and retained formation outcomes.
artifact_reclamation_state_json :: proc(effects: observe.Presentation_Effects) -> string {
    return fmt.tprintf("\"transition\":\"%v\",\"airborne_count\":%d," +
        "\"resting_count\":%d,\"reclaimed_count\":%d,\"fresh_count\":%d," +
        "\"live_count\":%d,\"eviction_count\":%d,\"formation_reclaimed\":%d," +
        "\"formation_fresh\":%d,\"arrival_elapsed\":%g,\"arrival_duration\":%g," +
        "\"arrival_completed_count\":%d,\"arrival_cancelled_count\":%d," +
        "\"arrival_completed_duration\":%g",
        effects.transition, effects.airborne_count, effects.resting_count,
        effects.reclaimed_count, effects.fresh_count, effects.live_count,
        effects.eviction_count, effects.formation_reclaimed, effects.formation_fresh,
        effects.arrival_elapsed, effects.arrival_duration,
        effects.arrival_completed_count, effects.arrival_cancelled_count,
        effects.arrival_completed_duration)
}

// Serialize current tree motion count and fractional visual scroll geometry.
artifact_tree_state_json :: proc(state: observe.Display) -> string {
    return fmt.tprintf("\"tree\":{{\"transition_count\":%d," +
        "\"visual_height\":%g,\"scroll_y\":%g," +
        "\"collection_delete_armed\":%v,\"collection_delete_ready\":%v," +
        "\"collection_note\":{{\"ready\":%v,\"editing\":%v,\"dirty\":%v," +
        "\"notes_on_top\":%v}}}}",
        state.tree_transition_count, state.tree_visual_height, state.tree_scroll_y,
        state.collection_delete_armed, state.collection_delete_ready,
        state.collection_note_ready, state.collection_note_editing,
        state.collection_note_dirty, state.collection_note_notes_on_top)
}

// Serialize synchronized host lifecycle and trace health without changing top-level keys.
artifact_julia_host_state_json :: proc(host: observe.Julia_Host) -> string {
    return fmt.tprintf("\"julia_lifecycle\":%d,\"julia_active_request_id\":%d," +
        "\"julia_failed_requests\":%d,\"julia_event_count\":%d," +
        "\"julia_evidence_complete\":%v",
        host.lifecycle, host.active_request_id, host.failed_request_count,
        host.trace.event_count, host.trace.evidence_complete)
}

// artifact_accordion_state_json exposes pointer-free transition and effective motion facts.
artifact_accordion_state_json :: proc(state: observe.Display) -> string {
    heights := state.accordion_reveal_heights
    return fmt.tprintf("\"accordion\":{{\"selected\":%d,\"transitioning\":%v," +
        "\"reveal_heights\":[%g,%g,%g,%g],\"reduced_motion\":%v," +
        "\"presentation_visible\":%v}}",
        state.accordion_selected, state.accordion_transition_running,
        heights[0], heights[1], heights[2], heights[3], state.interface_reduce_motion,
        state.presentation_visible)
}

// Serialize pointer-free preference intent alongside terminal save and executor facts.
artifact_settings_state_json :: proc(state: observe.Display) -> string {
    preferences := state.settings_preferences
    return fmt.tprintf(
        "\"settings\":{{\"preferences\":{{" +
        "\"window\":{{\"width\":%d,\"height\":%d,\"mode\":%d,\"layout\":%d}}," +
        "\"rendering\":{{\"vsync\":%v,\"antialiasing\":%v,\"limit_fps\":%v," +
        "\"simd\":%v,\"gpu_dust_instancing\":%v}}," +
        "\"drawing\":{{\"dust_limit\":%d,\"sound_enabled\":%v}}," +
        "\"interface\":{{\"display_fps\":%v,\"reduce_motion\":%v," +
        "\"increased_contrast\":%v,\"enable_particle_effects\":%v}}," +
        "\"animation\":{{\"scale_percent\":%d,\"monochrome\":%v," +
        "\"open_completed\":%v}}}},\"status\":%d," +
        "\"store_available\":%v,\"active\":%v,\"pending_count\":%d," +
        "\"commit_count\":%d,\"failure_count\":%d,\"owner_execution_count\":%d," +
        "\"window_width\":%d,\"window_height\":%d}}",
        preferences.window.width, preferences.window.height,
        preferences.window.mode, preferences.window.layout,
        preferences.rendering.vsync, preferences.rendering.antialiasing,
        preferences.rendering.limit_fps, preferences.rendering.simd,
        preferences.rendering.gpu_dust_instancing, preferences.drawing.dust_limit,
        preferences.drawing.sound_enabled, preferences.interface.display_fps,
        preferences.interface.reduce_motion,
        preferences.interface.increased_contrast,
        preferences.interface.enable_particle_effects,
        preferences.animation.scale_percent, preferences.animation.monochrome,
        preferences.animation.open_completed,
        state.settings_save_status,
        state.settings_store_available, state.settings_save_active,
        state.settings_pending_count, state.settings_save_commit_count,
        state.settings_save_failure_count, state.settings_save_owner_execution_count,
        state.window_width, state.window_height)
}

//   Encode one unsigned 16-bit value in canonical little-endian order.
artifact_put_u16 :: proc(destination: []u8, offset: int, value: u16) {
    destination[offset] = u8(value)
    destination[offset + 1] = u8(value >> 8)
}

//   Encode one unsigned 32-bit value in canonical little-endian order.
artifact_put_u32 :: proc(destination: []u8, offset: int, value: u32) {
    for byte_index in 0..<4 {
        destination[offset + byte_index] = u8(value >> u32(byte_index * 8))
    }
}

//   Encode one unsigned 64-bit value in canonical little-endian order.
artifact_put_u64 :: proc(destination: []u8, offset: int, value: u64) {
    for byte_index in 0..<8 {
        destination[offset + byte_index] = u8(value >> u64(byte_index * 8))
    }
}

//   Encode the kind-selected payload variant field by field.
artifact_encode_payload :: proc(
    destination: []u8, kind: trace.Kind, payload: trace.Event_Payload) {
    #partial switch kind {
        case .Shape_Orientation_Committed, .Point_Position_Committed,
             .Point_Style_Committed,
             .Point_Visibility_Committed, .Arc_Geometry_Committed,
             .Trochoid_Geometry_Committed, .Trochoid_Frontier_Committed,
             .Trochoid_Tool_Geometry_Committed,
             .Trochoid_Tool_Parameter_Committed,
             .Cycloid_Geometry_Committed, .Cycloid_Frontier_Committed,
             .Cycloid_Tool_Geometry_Committed,
             .Cycloid_Tool_Parameter_Committed,
             .Parabola_Geometry_Committed, .Parabola_Frontier_Committed,
             .Hyperbola_Geometry_Committed, .Hyperbola_Frontier_Committed,
             .Parabola_Tool_Geometry_Committed, .Parabola_Tool_Parameter_Committed,
             .Hyperbola_Tool_Geometry_Committed, .Hyperbola_Tool_Parameter_Committed:
        artifact_put_u32(destination, 0, payload.point.point_index)
        artifact_put_u16(destination, 4, payload.point.field)
        destination[6] = payload.point.visible
        destination[7] = payload.point.reserved
    case .Animation_Tick_Accepted, .Animation_Tick_Rejected,
         .Animation_Completed_Accepted, .Animation_Completed_Rejected,
         .Scene_Batch_Rejected, .Scene_Command_Rejected:
        artifact_put_u16(destination, 0, payload.request.status)
        artifact_put_u16(destination, 2, payload.request.reason)
        artifact_put_u32(destination, 4, payload.request.slot)
    case .Checkpoint_Stored, .Checkpoint_Evicted:
        artifact_put_u16(destination, 0, payload.handle.slot)
        artifact_put_u16(destination, 2, payload.handle.generation)
        artifact_put_u16(destination, 4, payload.handle.flags)
        artifact_put_u16(destination, 6, payload.handle.reserved)
    case:
        artifact_put_u32(destination, 0, payload.counts.first)
        artifact_put_u32(destination, 4, payload.counts.second)
    }
}

//   Encode one fixed event without relying on native layout or endianness.
artifact_encode_event :: proc(destination: []u8, event: trace.Event) {
    artifact_put_u64(destination, 0, event.sequence)
    artifact_put_u64(destination, 8, event.timestamp_ns)
    artifact_put_u64(destination, 16, event.correlation)
    artifact_put_u64(destination, 24, event.generation)
    artifact_put_u64(destination, 32, event.tick)
    artifact_put_u64(destination, 40, event.revision)
    destination[48] = u8(event.producer)
    destination[49] = u8(event.lane)
    destination[50] = u8(event.correlation_kind)
    destination[51] = event.reserved
    artifact_put_u16(destination, 52, u16(event.kind))
    artifact_put_u16(destination, 54, transmute(u16)event.flags)
    artifact_encode_payload(destination[56:64], event.kind, event.payload)
}

//   Allocate and explicitly encode the schema header and trace records.
//
// The caller owns and must delete the returned bytes with the temporary allocator.
artifact_trace_bytes :: proc(
    events: []trace.Event) -> ([]byte, bool) {
    trace_size := size_of(Trace_Header) + len(events) * size_of(trace.Event)
    trace_bytes, trace_error := make([]byte, trace_size, context.temp_allocator)
    if trace_error != nil {
        return nil, false
    }
    copy(trace_bytes[:4], []u8{'E', 'U', 'C', 'L'})
    artifact_put_u16(trace_bytes, 4, trace.TRACE_SCHEMA_VERSION)
    artifact_put_u16(trace_bytes, 6, trace.TRACE_EVENT_SIZE_BYTES)
    for event, event_index in events {
        offset := size_of(Trace_Header) + event_index * trace.TRACE_EVENT_SIZE_BYTES
        artifact_encode_event(
            trace_bytes[offset:offset + trace.TRACE_EVENT_SIZE_BYTES], event)
    }
    return trace_bytes, true
}

//   Write borrowed events using the canonical binary trace encoding.
//
// The destination must be a safe relative path whose parent already exists. Events
// remain caller-owned and are bounded by the artifact retention capacity.
write_trace :: proc(
    path: string, events: []trace.Event) -> bool {
    if !artifact_path_safe(path) || len(events) > ARTIFACT_MAX_EVENTS {
        return false
    }
    trace_bytes, trace_ok := artifact_trace_bytes(events)
    if !trace_ok {
        return false
    }
    defer delete(trace_bytes, context.temp_allocator)
    return os.write_entire_file(path, trace_bytes) == nil
}

//   Write one named artifact using the temporary allocator for its path.
artifact_write_named_file :: proc(
    directory, filename, contents: string) -> bool {
    path := fmt.aprintf(
        "%s/%s", directory, filename, allocator = context.temp_allocator)
    defer delete(path, context.temp_allocator)
    return len(path) > 0 && os.write_entire_file(path, contents) == nil
}

//   Write one canonical bounded evidence bundle beneath a caller-selected directory.
//
// Parameters:
//   - directory: Destination created recursively when absent.
//   - bundle: Canonical outcome, trace, observations, and allocation evidence.
//
// Returns:
//   - True only when every requested artifact was written.
//
// Side effects:
//   - Creates the destination directory and writes the manifest, trace, state,
//     allocation artifacts in canonical filenames.
//   - Uses the temporary allocator for path strings and the complete binary trace
//     buffer; each is released after its corresponding write.
//
// Notes:
//   - The directory must be a safe relative path, and bounded inputs are rejected before
//     serialization. A filesystem failure may leave an earlier artifact already written.
//   - Trace records are copied from their fixed native representation; readers must
//     validate the header schema and event size before interpreting the payload.
write_bundle :: proc(
    directory: string, bundle: Bundle) -> bool {
    if !artifact_path_safe(directory) {
        return false
    }
    if len(bundle.events) > ARTIFACT_MAX_EVENTS {
        log.errorf("scenario_artifact_write_failed stage=event_count count=%d",
            len(bundle.events))
        return false
    }
    if !os.is_directory(directory) && os.make_directory_all(directory) != nil {
        log.error("scenario_artifact_write_failed stage=directory")
        return false
    }
    manifest_json := artifact_manifest_json(bundle.manifest)
    state_json := artifact_state_json(
        bundle.state, bundle.julia_host, bundle.simulation)
    if !json.is_valid(transmute([]byte)manifest_json) ||
        !json.is_valid(transmute([]byte)state_json) {
        log.error("scenario_artifact_write_failed stage=json")
        return false
    }
    allocations_json := artifact_allocations_json(bundle)
    return artifact_write_bundle_files(
        directory, manifest_json, state_json, allocations_json, bundle.events)
}

// Write each canonical artifact after bundle validation and serialization succeed.
artifact_write_bundle_files :: proc(
    directory, manifest_json, state_json, allocations_json: string,
    events: []trace.Event) -> bool {
    if !artifact_write_named_file(directory, "manifest.json", manifest_json) {
        log.error("scenario_artifact_write_failed stage=manifest")
        return false
    }
    trace_path := fmt.aprintf(
        "%s/evidence.bin", directory, allocator = context.temp_allocator)
    defer delete(trace_path, context.temp_allocator)
    if len(trace_path) == 0 || !write_trace(trace_path, events) {
        log.error("scenario_artifact_write_failed stage=trace")
        return false
    }
    if !artifact_write_named_file(directory, "state.json", state_json) {
        log.error("scenario_artifact_write_failed stage=state")
        return false
    }
    if !artifact_write_named_file(
        directory, "allocations.json", allocations_json) {
        log.error("scenario_artifact_write_failed stage=allocations")
        return false
    }
    return true
}

//   Return whether a bundle path is relative and contains no parent segment.
//
// Parameters:
//   - path: Candidate directory path supplied by the artifact caller.
//
// Returns:
//   - True for a nonempty relative path without parent traversal, NUL, or drive syntax.
//
// Notes:
//   - Both slash forms delimit segments so the same check protects cross-platform runs.
artifact_path_safe :: proc(path: string) -> bool {
    if len(path) == 0 {
        return false
    }
    bytes := transmute([]u8)path
    if bytes[0] == '/' || bytes[0] == '\\' {
        return false
    }
    segment_start := 0
    for index := 0; index <= len(bytes); index += 1 {
        if index < len(bytes) && bytes[index] != '/' && bytes[index] != '\\' {
            if bytes[index] == 0 || bytes[index] == ':' {
                return false
            }
            continue
        }
        if index - segment_start == 2 && bytes[segment_start] == '.' &&
            bytes[segment_start + 1] == '.' {
            return false
        }
        segment_start = index + 1
    }
    return true
}

//   Return the stable serialized spelling of one run result.
//
// Parameters:
//   - result: Scenario outcome represented in the manifest schema.
//
// Returns:
//   - A static lowercase name; unknown backing values conservatively map to
//     "inconclusive".
artifact_result_name :: proc(result: Result) -> string {
    switch result {
    case .Passed:
        return "passed"
    case .Failed:
        return "failed"
    case .Inconclusive:
        return "inconclusive"
    }
    return "inconclusive"
}

//   Return the stable serialized spelling of one failure reason.
//
// Parameters:
//   - reason: Scenario reason represented in the manifest schema.
//
// Returns:
//   - A static lowercase snake-case name; unknown backing values map to "none".
artifact_reason_name :: proc(reason: Reason) -> string {
    switch reason {
    case .None:
        return "none"
    case .Wait_Timeout:
        return "wait_timeout"
    case .Assertion_Failed:
        return "assertion_failed"
    case .Required_Evidence_Lost:
        return "required_evidence_lost"
    case .Capture_Failed:
        return "capture_failed"
    }
    return "none"
}
