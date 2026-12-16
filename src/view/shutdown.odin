package view

import bridge_animation "../bridge/animation"
import "core:log"

import bridgemodel "../bridge/model"
import font "font"
import terminalview "terminal"
import core "../core"
import animation_model "../core/animation"
import julia "../bridge/host"
import evidence_session "../evidence/session"
import runtime "base:runtime"
import fmt "core:fmt"
import time "core:time"

import viewcapture "capture"
import viewscenario "scenario"
import terminalservice "terminal/service"
import uilibrary "ui/library"
import viewsharing "sharing"
import collections "../collections"
import viewmodel "ui/model"
import operations "../animation/operations"
import audio "../audio"

JULIA_SHUTDOWN_TIMEOUT_SECONDS :: 5.0

// shutdown_starting_julia_runtime stops an admitted host even before application state exists.
shutdown_starting_julia_runtime :: proc(service: ^bridgemodel.Julia_Runtime_Service) {
    started_at := time.tick_now()
    shutdown_id := submit_julia_shutdown(service, started_at)
    wait_for_julia_shutdown(service, shutdown_id, started_at)
}

//   Release graphics-owned resources before destroying their backing runtime state.
shutdown_window_runtime :: proc(
    session: Euclid_Runtime_Session,
    scenario_runtime: ^viewscenario.Scenario_Runtime = nil,
    artifact_output: string = "") -> int {
    if session.state != nil {
        if session.state^.simulation_executor != nil &&
            !viewsharing.exchange_runtime_shutdown(
                session.state, &session.state^.simulation_executor^.pool) {
            fmt.eprintln(
                "Unable to join collection exchange before saving shutdown state.")
            runtime.exit(1)
        }
        if !uilibrary.library_entry_name_flush(session.state) {
            shutdown_shared_user_data(
                session.state, &session.state^.simulation_executor^.pool, false)
            if session.state^.ui_runtime.library.entry_name.active &&
                session.state^.ui_runtime.library.entry_name.dirty {
                _ = uilibrary.library_entry_name_flush(session.state)
            }
        }
        // Optional-font shutdown may stop the pool; finalize SQLite borrowers first.
        shutdown_shared_user_data(
            session.state, &session.state^.simulation_executor^.pool, true)
        font.cache_shutdown_service(
            &session.state^.font_cache,
            &session.state^.simulation_executor^.pool)
        font.math_shaping_destroy(&session.state^.dynview.math_shaping)
        font.cache_destroy(&session.state^.font_cache)
    }
    return shutdown_runtime_session(session, scenario_runtime, artifact_output)
}

// Submit orderly host shutdown within the shared deadline; saturation terminates the process.
submit_julia_shutdown :: proc(
    service: ^bridgemodel.Julia_Runtime_Service, started_at: time.Tick) -> u64 {
    shutdown_id, sent := julia.submit_runtime_shutdown_until(
        service, started_at, JULIA_SHUTDOWN_TIMEOUT_SECONDS)
    if !sent {
        fmt.eprintln(
            "Julia shutdown request queue remained saturated; terminating process.")
        runtime.exit(1)
    }
    return shutdown_id
}

//   Wait for the matching shutdown completion within the shared timeout window.
wait_for_julia_shutdown :: proc(
    service: ^bridgemodel.Julia_Runtime_Service, shutdown_id: u64,
    started_at: time.Tick) {
    if !julia.wait_runtime_shutdown_completion(
        service, shutdown_id, started_at, JULIA_SHUTDOWN_TIMEOUT_SECONDS) {
        fmt.eprintln("Julia shutdown timed out; terminating process.")
        runtime.exit(1)
    }
}

// Join the host shutdown request before accepting the final display lifecycle evidence.
shutdown_julia_runtime :: proc(
    state: ^core.Euclid_General_State, service: ^bridgemodel.Julia_Runtime_Service) {
    started_at := time.tick_now()
    shutdown_id := submit_julia_shutdown(service, started_at)
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, {
            lane = .Lifecycle,
            kind = .Runtime_Shutdown_Started,
            correlation_kind = .Runtime_Request,
            correlation = shutdown_id,
            generation = service^.runtime_generation,
            flags = {.Required},
        })
    wait_for_julia_shutdown(service, shutdown_id, started_at)
    evidence_session.session_accept_ring(
        &state^.evidence_session, &state^.evidence_ring)
}

//   Release the application root and finalize Julia/GIF runtime resources.
//
// Notes:
//   - Must be paired with initiate_animations_state to release owned allocations.
free_animations_state :: proc(state: ^core.Euclid_General_State) {
    if state == nil {
        return
    }
    state^.ui_runtime.inspection_view = {}
    state^.ui_runtime.world_zoom = {}
    state^.iso_scale.view_transition_active = false
    state^.iso_scale.zoom_transition_active = false
    state^.iso_scale.zoom_transition_elapsed = 0
    shutdown_active_operations(state)
    viewcapture.gif_capture_destroy_session(&state^.gif_capture)
    if state.png_capture_status.phase == .Pending {
        state.png_capture_status.phase = .Error
        log.warn("png_capture_cancelled_shutdown")
    }
    terminalservice.terminal_graphics_runtime_destroy(state)
    terminalservice.shell_service_runtime_destroy(state)
    terminalview.terminal_destroy(&state^.terminal,
        animation_model.animation_memory_allocator(&state^.animation_memory))
    viewmodel.ui_tree_projection_destroy(
        &state^.ui_runtime.library.tree.projection)
    viewmodel.library_search_destroy(&state^.ui_runtime.library.search)
    viewmodel.ui_membership_destroy(&state.ui_runtime.membership)
    viewmodel.ui_semantic_focus_destroy(&state^.semantic_focus)
    state^.preferences_runtime.recording_save_count = 0
    for &ref in state^.preferences_runtime.recording_save_refs {
        ref = {}
    }
    collections.destroy(&state^.preferences_runtime.collections_state)
    bridge_animation.animation_storage_destroy(
        &state^.animation_memory,
        &state^.animation_values,
        &state^.dynview_documents)
    julia.destroy_julia_interface_resources(state)
    free(state, context.allocator)
}

// Retire native operation activity and fixed storage before releasing the app root.
shutdown_active_operations :: proc(state: ^core.Euclid_General_State) {
    audio.clear_native_drawing_activity(&state^.chalk_audio)
    operations.active_operation_storage_destroy(&state^.active_operations)
}
