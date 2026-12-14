package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import trace "../../evidence/trace"
import live_events "../../debug_mcp/live_events"
import diagnostics "../../diagnostics"
import observe "../../evidence/observe"
import allocation "../../evidence/allocation"
import storage "../../core/storage"
import "core:fmt"

// Copy the requested bounded state sections into fixed reply text.
// No section mask selects the one-line summary.
inspect_get_state :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Get_State,
        error = .None,
    }
    sections := request.sections
    if sections == 0 {
        sections = protocol.STATE_SECTION_SUMMARY
    }
    published := &owner.published
    if sections & protocol.STATE_SECTION_SUMMARY != 0 {
        inspect_state_summary(&reply, published)
    }
    if sections & protocol.STATE_SECTION_RUNTIME != 0 {
        inspect_state_runtime(&reply, &published.display)
    }
    if sections & protocol.STATE_SECTION_ANIMATION != 0 {
        inspect_state_animation(&reply, &published.display)
    }
    if sections & protocol.STATE_SECTION_PRESENTATION != 0 {
        inspect_state_presentation(&reply, &published.display)
    }
    if sections & protocol.STATE_SECTION_UI != 0 {
        inspect_state_ui(&reply, published)
    }
    if sections & protocol.STATE_SECTION_PARTICLES != 0 {
        inspect_state_particles(&reply, &published.display)
    }
    if sections & protocol.STATE_SECTION_MEMORY != 0 {
        inspect_state_memory(&reply, published)
    }
    return reply
}

// Append the one-line lifecycle, allocation and selection summary.
inspect_state_summary :: proc(
    reply: ^protocol.Local_Reply, published: ^Published_Snapshot) {
    inspect_section_begin(reply, "summary")
    if published.loading {
        inspect_text_append(reply, " phase=loading")
    } else {
        inspect_text_append(reply, " phase=ready")
    }
    inspect_u64_append(reply, " fixed_step=", published.fixed_step)
    inspect_bool_append(reply, " drawable_unavailable=", published.drawable_unavailable)
    inspect_i64_append(reply, " process_current_bytes=", published.process_current_bytes)
    inspect_i64_append(reply, " process_peak_bytes=", published.process_peak_bytes)
    inspect_i64_append(reply, " process_total_allocations=",
        published.process_total_allocations)
    inspect_int_append(reply, " process_bad_frees=", published.process_bad_frees)
    if published.active_animation_name_length > 0 {
        inspect_bytes_append(reply, " active_animation=",
            published.active_animation_name[:published.active_animation_name_length])
    }
    if published.focus_name_length > 0 {
        inspect_bytes_append(reply, " focus=",
            published.focus_name[:published.focus_name_length])
    }
}

// Append Julia runtime lifecycle and tick-admission counters.
inspect_state_runtime :: proc(reply: ^protocol.Local_Reply, display: ^observe.Display) {
    inspect_section_begin(reply, "runtime")
    inspect_field(reply, "lifecycle", display.runtime_lifecycle)
    inspect_field(reply, "runtime_generation", display.runtime_generation)
    inspect_field(reply, "active_request_id", display.active_runtime_request_id)
    inspect_field(reply, "failed_requests", display.failed_runtime_request_count)
    inspect_field(reply, "request_saturations", display.runtime_request_saturation_count)
    inspect_field(reply, "animation_generation", display.animation_generation)
    inspect_field(reply, "tick_sequence", display.animation_tick_sequence)
    inspect_field(reply, "last_committed_tick", display.animation_last_committed_sequence)
    inspect_field(reply, "tick_pending", display.animation_tick_pending)
    inspect_field(reply, "ticks_dropped", display.animation_ticks_dropped)
    inspect_field(reply, "terminal_ready", display.terminal_ready)
    inspect_field(reply, "terminal_idle", display.terminal_idle)
}

// Append simulation, construction playback and scene-size state.
inspect_state_animation :: proc(reply: ^protocol.Local_Reply, display: ^observe.Display) {
    inspect_section_begin(reply, "animation")
    inspect_field(reply, "fixed_step", display.fixed_step)
    inspect_field(reply, "simulation_time", display.simulation_time)
    inspect_field(reply, "simulation_paused", display.simulation_paused)
    inspect_field(reply, "animation_paused", display.animation_policy_paused)
    inspect_field(reply, "construction_paused", display.construction_paused)
    inspect_field(reply, "completed", display.animation_completed)
    inspect_field(reply, "completion_pending", display.animation_completion_pending)
    inspect_field(reply, "completion_failed", display.animation_completion_failed)
    inspect_field(reply, "playback_rate", display.animation_playback_rate)
    inspect_field(reply, "effective_rate", display.animation_effective_rate)
    inspect_field(reply, "points", display.point_count)
    inspect_field(reply, "transforms", display.transform_count)
    inspect_field(reply, "arcs", display.arc_count)
    inspect_field(reply, "constraints", display.constraint_count)
    inspect_field(reply, "recording_playback_status", display.recording_playback_status)
    inspect_field(reply, "builder_selected", display.builder_selected)
    inspect_field(reply, "builder_active", display.builder_active)
    inspect_field(reply, "builder_idle", display.builder_idle)
    inspect_field(reply, "builder_has_selection", display.builder_has_selection)
    inspect_field(reply, "builder_failed", display.builder_failed)
    inspect_u64_append(reply, " builder_generation=", display.builder_generation)
}

// Append presentation text, inspection pose and capture state.
inspect_state_presentation :: proc(
    reply: ^protocol.Local_Reply, display: ^observe.Display) {
    inspect_section_begin(reply, "presentation")
    inspect_field(reply, "visible", display.presentation_visible)
    inspect_field(reply, "dynview_enabled", display.dynview_enabled)
    inspect_field(reply, "scroll_y", display.view_text_scroll_y)
    inspect_field(reply, "scroll_max", display.view_text_scroll_max)
    inspect_field(reply, "arrival_style", display.presentation_effects.arrival_style)
    inspect_field(reply, "arrival_active", display.presentation_effects.arrival_active)
    inspect_field(reply, "inspection_view_progress", display.inspection_view_progress)
    inspect_field(reply, "inspection_view_target", display.inspection_view_target_progress)
    inspect_field(reply, "inspection_view_moving", display.inspection_view_moving)
    inspect_field(reply, "png_capture_phase", display.png_capture_phase)
    inspect_field(reply, "gif_capture_active", display.gif_capture_active)
    inspect_field(reply, "gif_capture_phase", display.gif_capture_phase)
}

// Append window geometry, panel and focus state.
inspect_state_ui :: proc(reply: ^protocol.Local_Reply, published: ^Published_Snapshot) {
    display := &published.display
    inspect_section_begin(reply, "ui")
    inspect_field(reply, "window_width", display.window_width)
    inspect_field(reply, "window_height", display.window_height)
    inspect_field(reply, "vertical_split_x", display.vertical_split_x)
    inspect_field(reply, "horizontal_split_y", display.horizontal_split_y)
    inspect_field(reply, "accordion_selected", display.accordion_selected)
    inspect_field(reply, "accordion_transitioning", display.accordion_transition_running)
    inspect_field(reply, "library_search_idle", display.library_search_idle)
    inspect_field(reply, "library_search_has_matches", display.library_search_has_matches)
    inspect_field(reply, "tooltip_visible", display.tooltip_visible)
    inspect_field(reply, "reduce_motion", display.interface_reduce_motion)
    if published.focus_name_length > 0 {
        inspect_bytes_append(reply, " focus=",
            published.focus_name[:published.focus_name_length])
    }
}

// Append particle and dust population counters.
inspect_state_particles :: proc(reply: ^protocol.Local_Reply, display: ^observe.Display) {
    inspect_section_begin(reply, "particles")
    inspect_field(reply, "particles", display.particle_count)
    inspect_field(reply, "dust_live", display.dust_live_count)
    inspect_field(reply, "dust_airborne", display.dust_airborne_count)
    inspect_field(reply, "dust_grounded", display.dust_grounded_count)
    inspect_field(reply, "dust_rendered", display.dust_rendered_count)
    inspect_field(reply, "dust_peak_speed_sq", display.dust_peak_speed_sq)
    inspect_field(reply,
        "presentation_dust_airborne", display.presentation_effects.airborne_count)
}

// Append process allocation evidence and per-frame geometry volume.
inspect_state_memory :: proc(
    reply: ^protocol.Local_Reply, published: ^Published_Snapshot) {
    inspect_section_begin(reply, "memory")
    inspect_field(reply, "live_allocations", published.process_live_allocations)
    inspect_field(reply, "current_bytes", published.process_current_bytes)
    inspect_field(reply, "peak_bytes", published.process_peak_bytes)
    inspect_field(reply, "total_allocations", published.process_total_allocations)
    inspect_field(reply, "bad_frees", published.process_bad_frees)
    inspect_field(reply, "colored_vertices", published.display.colored_vertex_count)
    inspect_field(reply, "colored_indices", published.display.colored_index_count)
    inspect_field(reply,
        "primitive_overflows", published.display.colored_primitive_overflow_count)
    inspect_field(reply, "graphics_cpu_bytes", published.display.graphics_cpu_byte_count)
    inspect_field(reply, "graphics_gpu_bytes", published.display.graphics_gpu_byte_count)
    inspect_state_arena(reply, "animation", published.arena_animation)
    inspect_state_arena(reply, "snapshot_slots", published.arena_snapshot_slots)
    inspect_state_arena(reply, "display_cache", published.arena_display_cache)
    inspect_state_arena(reply, "sharing_exchange", published.arena_sharing_exchange)
    inspect_state_ui_tlsf(reply, published.ui_native_memory)
}

// Append one named arena sample and distinguish unavailable domains from zeros.
inspect_state_arena :: proc(
    reply: ^protocol.Local_Reply,
    name: string,
    snapshot: allocation.Arena_Snapshot) {
    if reply.text_length > 0 {
        inspect_text_append(reply, "\n")
    }
    inspect_text_append(reply, "[arena]")
    inspect_field(reply, "name", name)
    inspect_bool_append(reply, " available=", snapshot.initialized_count > 0)
    inspect_field(reply, "initialized", snapshot.initialized_count)
    inspect_field(reply, "current_used", snapshot.current_used)
    inspect_field(reply, "current_reserved", snapshot.current_reserved)
    inspect_field(reply, "current_committed", snapshot.current_committed)
    inspect_field(reply, "peak_used", snapshot.peak_used)
    inspect_field(reply, "peak_reserved", snapshot.peak_reserved)
    inspect_field(reply, "peak_committed", snapshot.peak_committed)
    inspect_field(reply, "reset_count", snapshot.reset_count)
}

// Append platform UI TLSF counters and explicitly mark unavailable ownership.
inspect_state_ui_tlsf :: proc(
    reply: ^protocol.Local_Reply,
    diagnostics: storage.Tlsf_Owner_Diagnostics) {
    inspect_section_begin(reply, "ui_tlsf")
    inspect_bool_append(reply, " available=", diagnostics.initialized)
    inspect_field(reply, "current_live_bytes", diagnostics.current_live_bytes)
    inspect_field(reply, "retained_bytes", diagnostics.retained_bytes)
    inspect_field(reply, "live_allocations", diagnostics.live_allocation_count)
    inspect_field(reply, "pools", diagnostics.pool_count)
    inspect_field(reply, "peak_live_bytes", diagnostics.peak_live_bytes)
    inspect_field(reply, "peak_allocations", diagnostics.peak_allocation_count)
    inspect_field(reply, "growth_failures", diagnostics.growth_failure_count)
    inspect_field(reply, "destroy_count", diagnostics.destroy_count)
}

// Start one named section line; the first section has no leading newline.
inspect_section_begin :: proc(reply: ^protocol.Local_Reply, name: string) {
    if reply.text_length > 0 {
        inspect_text_append(reply, "\n")
    }
    inspect_text_append(reply, "[")
    inspect_text_append(reply, name)
    inspect_text_append(reply, "]")
}

// Append one " name=value" field formatted directly into the remaining reply text.
inspect_field :: proc(reply: ^protocol.Local_Reply, name: string, value: any) {
    start := int(reply.text_length)
    written := fmt.bprintf(reply.text[start:], " %s=%v", name, value)
    reply.text_length += u32(len(written))
}

// Copy a bounded authored-animation catalogue page.
inspect_list_animations :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .List_Animations,
        error = .None,
    }
    if owner.state == nil || owner.state.julia_interface == nil {
        inspect_text_append(&reply, "count=0")
        return reply
    }
    limit := inspect_page_limit(request.limit, protocol.MAX_ANIMATION_PAGE)
    query: [protocol.MAX_QUERY_BYTES]u8
    query_length := int(request.query_length)
    if query_length > protocol.MAX_QUERY_BYTES {
        query_length = protocol.MAX_QUERY_BYTES
    }
    for index in 0..<query_length {
        query[index] = request.query[index]
    }
    copied := inspect_copy_animation_page(
        &reply, owner.state.julia_interface,
        int(request.offset), limit, query[:query_length])
    if reply.text_length > 0 {
        inspect_text_append(&reply, "\n")
    }
    inspect_u64_append(&reply, "count=", u64(copied))
    return reply
}

// Copy one bounded live-event page.
inspect_read_events :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Read_Events,
        error = .None,
    }
    limit := inspect_page_limit(request.limit, protocol.MAX_EVENT_PAGE)
    lanes := inspect_lane_set(request.lane_mask)
    kinds: [protocol.MAX_EVENT_PAGE]trace.Kind
    kind_count := int(request.kind_count)
    if kind_count > protocol.MAX_EVENT_PAGE {
        kind_count = protocol.MAX_EVENT_PAGE
    }
    inspect_copy_kinds(kinds[:kind_count], request)
    events: [protocol.MAX_EVENT_PAGE]trace.Event
    page := live_events.window_read_page(&owner.live_window, {
        instance_id = request.cursor.instance_id,
        sequence = request.cursor.sequence,
    }, lanes, kinds[:kind_count], events[:limit])
    if page.stale_instance_cursor {
        reply.error = .Stale_Instance_Cursor
        reply.detail = .Stale_Cursor
        return reply
    }
    reply.cursor = {
        instance_id = page.next_cursor.instance_id,
        sequence = page.next_cursor.sequence,
    }
    inspect_u64_append(&reply, "count=", u64(page.count))
    inspect_u64_append(&reply, " missed=", page.missed_live_events)
    inspect_u64_append(&reply, " producer_drops=", page.producer_drops)
    inspect_u64_append(&reply, " frames=", page.presented_frame_count)
    inspect_u64_append(&reply, " next_instance=", page.next_cursor.instance_id)
    inspect_u64_append(&reply, " next_sequence=", page.next_cursor.sequence)
    for event in events[:page.count] {
        inspect_append_event(&reply, event)
    }
    return reply
}

// Copy one bounded diagnostic ring page.
inspect_read_diagnostics :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Read_Diagnostics,
        error = .None,
    }
    if owner.logging_state == nil {
        inspect_text_append(&reply, "count=0 next_sequence=0 dropped=0")
        return reply
    }
    limit := inspect_page_limit(
        request.limit, protocol.MAX_DIAGNOSTIC_PAGE)
    records: [protocol.MAX_DIAGNOSTIC_PAGE]diagnostics.Diagnostic_Record
    result := diagnostics.diagnostics_copy_since(
        owner.logging_state, request.since_sequence, inspect_min_level(request.min_level),
        records[:limit])
    // since_sequence is exclusive, so a full page resumes after its last record.
    reply.next_sequence = result.next_sequence
    if result.count == limit && limit > 0 {
        reply.next_sequence = records[limit - 1].sequence
    }
    inspect_u64_append(&reply, "count=", u64(result.count))
    inspect_u64_append(&reply, " next_sequence=", reply.next_sequence)
    inspect_u64_append(&reply, " dropped=", result.dropped_count)
    for record in records[:result.count] {
        inspect_append_diagnostic(&reply, record)
    }
    return reply
}
