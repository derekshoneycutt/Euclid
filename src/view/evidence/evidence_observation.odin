package viewevidence

import observe "../../evidence/observe"
import viewgraphics "../terminal/graphics"
import core "../../core"
import uilibrary "../ui/library"
import native "../native"
import recording "../../animation/recording"
import shapemodel "../../shapes/model"
import viewsharing "../sharing"
import builderui "../ui/builder"

// Copy display-owned composition into the evidence model at an owner boundary.
// Presentation effects are copied by their session-owned runtime beforehand.
observe_display_state :: proc(
    state: ^core.Euclid_General_State,
    presentation_effects: observe.Presentation_Effects = {}) -> observe.Display {
    if state == nil {
        return {}
    }
    source: observe.Display_Source = {
        fixed_step = state.fixed_step,
        simulation_time = state.simulation_time,
        ui_layout = &state.ui_runtime.layout,
        ui_library = &state.ui_runtime.library,
        ui_presentation = &state.ui_runtime.presentation,
        ui_preferences = &state.ui_runtime.preferences,
        ui_playback = &state.ui_runtime.playback,
        inspection_view_progress = state.iso_scale.view_progress,
        inspection_view_target_progress = state.iso_scale.view_target_progress,
        inspection_view_moving = state.iso_scale.view_transition_active,
        ui_tooltip = &state.ui_runtime.tooltip,
        ui_platform_reduce_motion = state.ui_runtime.platform_reduce_motion,
        presentation_effects = presentation_effects,
        preferences_runtime = &state.preferences_runtime,
        telemetry = &state.telemetry,
        gif_capture = &state.gif_capture,
        gif_capture_status = &state.gif_capture_status,
        png_capture_status = &state.png_capture_status,
        terminal = &state.terminal,
        dynview = &state.dynview,
        shape_world = &state.shape_world,
        particle_system = &state.particle_system,
        julia_service = state.julia_runtime_service,
        required_evidence_complete =
            state.evidence_session.required_evidence_complete,
        evidence_ring = &state.evidence_ring,
    }
    result := observe.display(&source)
    observe_builder_state(state, &result)
    compass, has_compass := shapemodel.shape_component_get(
        &state.shape_world.render_styles, &state.shape_world.registry,
        state.world_compass.shape)
    result.construction_compass_visible = has_compass && compass^.visible
    observe_exercise_header_state(state, &result)
    observe_collection_delete_state(state, &result)
    observe_recording_exchange_state(state, &result)
    viewgraphics.service_observe(
        cast(^viewgraphics.Service)state.terminal_graphics_user_data, &result)
    return result
}

// Copy selected Builder lifecycle facts into the display-owned observation.
observe_builder_state :: proc(
    state: ^core.Euclid_General_State,
    result: ^observe.Display) {
    if state == nil {
        return
    }
    builder_selected := builderui.is_builder_selected(state)
    result.builder_selected = builder_selected
    result.builder_generation = state.builder.generation
    result.builder_has_selection =
        builder_selected && state.builder.selection.kind != .None
    result.builder_failed = builder_selected && state.builder.failed
    observe_builder_recording_state(state, result)
    if !builder_selected {
        return
    }
    active_input := state.builder.gesture_active ||
        state.builder.drag_active ||
        state.builder.line_endpoint_drag_active ||
        state.builder.line_drag_active ||
        state.builder.circle_drag_active ||
        state.builder.placement_phase != .Idle
    deferred_control := state.builder.style_draft_color_dirty ||
        state.builder.style_draft_brush_dirty
    waiting_selection := state.builder.waiting_point.generation != 0 ||
        state.builder.waiting_line.generation != 0 ||
        state.builder.waiting_circle.generation != 0
    result.builder_active = active_input || deferred_control ||
        state.builder.job_count > 0 || state.builder.active_operation ||
        waiting_selection
    result.builder_idle = !result.builder_active
}

// Copy recording lifecycle facts without exposing owned slices.
observe_builder_recording_state :: proc(
    state: ^core.Euclid_General_State,
    result: ^observe.Display) {
    result.builder_recording_phase = int(state.builder.recording_phase)
    result.builder_take_step_count = state.builder.take_steps.count
    result.builder_recorded_shape_count = int(state.builder.stopped_take.shape_count)
    result.builder_save_available =
        state.builder.recording_phase == .Stopped &&
        state.builder.stopped_take.shape_count > 0 &&
        len(state.builder.stopped_take.actions) > 0
}

// Copy recording and exchange progress without exposing owner storage.
observe_recording_exchange_state :: proc(
    state: ^core.Euclid_General_State, result: ^observe.Display) {
    playback := recording.playback_status(&state^.animation_recording_playback)
    result^.recording_playback_status = int(playback.status)
    result^.recording_playback_action_count = int(playback.action_count)
    result^.recording_playback_cursor = int(playback.cursor)
    exchange := viewsharing.exchange_runtime_get(state)
    if exchange != nil {
        result^.exchange_phase = exchange.phase
        result^.exported_collection_count = exchange.exported_collection_count
        result^.imported_collection_count = exchange.imported_collection_count
    }
}

// Copy exercise-header visibility and retained-scroll assertions into evidence.
observe_exercise_header_state :: proc(
    state: ^core.Euclid_General_State, result: ^observe.Display) {
    header := &state^.exercise_header
    result^.exercise_header_visible = header^.visible
    result^.exercise_header_expanded = header^.expanded
    result^.exercise_header_scroll_clamped =
        !header^.visible || !header^.expanded || header^.scroll_y <= header^.scroll_max
    result^.exercise_header_scroll_at_limit =
        header^.visible && header^.expanded && header^.scroll_max > 0 &&
        header^.scroll_y == header^.scroll_max
}

// Copy the display-owned destructive-intent guard using the same SDL clock as input.
observe_collection_delete_state :: proc(
    state: ^core.Euclid_General_State, result: ^observe.Display) {
    confirmation := state.ui_runtime.library.actions.delete_confirmation
    result.collection_delete_armed = confirmation.armed
    result.collection_delete_ready = confirmation.armed &&
        uilibrary.tree_collection_delete_quiet(
            confirmation.last_activation_seconds, native.sdl_time_seconds())
}

// Copy joined simulation producer rings into the evidence model.
observe_simulation_executor :: proc(
    executor: ^core.Simulation_Executor) -> observe.Simulation {
    if executor == nil {
        return {}
    }
    source: observe.Simulation_Source = {
        particle = &executor.particle_task.evidence_ring,
        constraint = &executor.constraint_task.evidence_ring,
        shape_cache = &executor.shape_cache_task.evidence_ring,
        dynview = &executor.dynview_task.evidence_ring,
    }
    return observe.simulation(&source)
}
