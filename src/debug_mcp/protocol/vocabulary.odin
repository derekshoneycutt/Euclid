package debugmcpprotocol

// Public MCP vocabulary shared by advertised schemas and adapter validation.
// Wait names are the scenario vocabulary; the display owner remains authoritative.

// Event names accepted by wait_event.
WAIT_EVENT_NAMES :: [?]string{
    "runtime_ready", "runtime_reload_committed", "runtime_reload_rolled_back",
    "animation_selected", "animation_reset_committed", "animation_tick_committed",
    "animation_cycle_boundary", "animation_loaded", "animation_completed",
    "animation_completion_failed", "terminal_session_ready",
    "terminal_raster_published", "terminal_live_highlight_published",
    "terminal_history_highlight_published", "terminal_highlight_discarded",
    "terminal_highlight_failed", "animation_frame_presented",
    "animation_playback_completed", "dust_emission_committed", "scene_batch_committed",
    "recording_playback_action_completed", "recording_playback_completed",
    "constraint_solve_completed", "arc_geometry_committed",
    "trochoid_frontier_committed", "trochoid_tool_parameter_committed",
    "cycloid_frontier_committed", "parabola_frontier_committed",
    "hyperbola_frontier_committed", "shape_orientation_committed",
    "cycloid_tool_parameter_committed", "presentation_cleared",
    "presentation_superseded", "presentation_semantic_published", "dynview_published",
    "frame_presented", "capture_completed", "gif_completed", "library_search_committed",
    "checkpoint_stored", "runtime_shutdown_complete", "settings_save_submitted",
    "settings_save_committed", "settings_save_failed",
}

// State predicates accepted by wait_state.
WAIT_STATE_NAMES :: [?]string{
    "dynview_enabled", "inspection_view_isometric", "inspection_view_top",
    "inspection_view_moving", "gif_active", "gif_idle", "gif_armed", "png_saved",
    "png_saved_twice", "png_idle", "png_available", "png_unavailable",
    "library_search_idle", "library_search_has_matches", "tooltip_visible",
    "tooltip_hidden", "construction_paused", "construction_playing",
    "animation_completed", "animation_completion_failed", "runtime_ready",
    "runtime_idle", "animation_idle", "simulation_paused", "simulation_running",
    "animation_paused", "animation_controls_hidden", "animation_controls_visible",
    "recording_playback_requested", "recording_playback_loading",
    "recording_playback_ready", "recording_playback_playing",
    "recording_playback_completed", "construction_compass_visible",
    "construction_compass_hidden", "exchange_exported", "exchange_import_staged",
    "exchange_imported", "exercise_header_visible", "exercise_header_hidden",
    "exercise_header_expanded", "exercise_header_collapsed",
    "exercise_header_scroll_clamped", "exercise_header_scroll_at_limit",
    "animation_speed_1x", "animation_speed_2x", "animation_speed_4x",
    "animation_effective_speed_1x", "animation_effective_speed_2x",
    "animation_effective_speed_4x", "dust_settled", "dust_active", "dust_airborne",
    "particle_effects_disabled", "terminal_ready", "terminal_idle",
    "terminal_interactive", "terminal_continuation", "terminal_completion_ready",
    "settings_saved", "settings_saving", "settings_unavailable", "settings_failed",
    "settings_worker_only", "accordion_transitioning", "accordion_settled",
    "tree_transitioning", "tree_settled", "collection_delete_ready",
    "collection_note_ready", "collection_note_editing", "collection_note_dirty",
    "collection_note_clean", "collection_note_order_top",
    "collection_note_order_bottom", "interface_reduced_motion", "presentation_visible",
    "presentation_hidden", "presentation_effects_active", "presentation_idle",
    "presentation_effects_settled", "presentation_dust_active",
    "presentation_arrival_active", "presentation_arrival_idle",
    "presentation_arrival_particles", "presentation_arrival_completed",
    "presentation_arrival_quick", "presentation_pool_bounded",
    "presentation_surface_primary", "presentation_surface_secondary",
    "presentation_departure_dust", "presentation_departure_particles",
    "builder_selected", "builder_idle", "builder_active",
    "builder_has_selection", "builder_failed",
    "builder_recording_idle", "builder_recording_active",
    "builder_recording_stopped",
}

// get_state sections in Local_Request.sections bit order.
STATE_SECTION_NAMES :: [?]string{
    "summary", "runtime", "animation", "presentation", "ui", "particles", "memory",
}

// control_playback actions in Playback_Action order.
PLAYBACK_ACTION_NAMES :: [?]string{
    "pause_simulation", "resume_simulation", "pause_construction",
    "resume_construction", "reset_animation", "show_completed",
}

// search_library actions in Search_Action order.
SEARCH_ACTION_NAMES :: [?]string{"search", "apply_suggestion", "clear"}

// capture_screenshot targets in Capture_Target order.
CAPTURE_TARGET_NAMES :: [?]string{"window", "world"}

// read_diagnostics minimum levels in Diagnostic_Level order.
DIAGNOSTIC_LEVEL_NAMES :: [?]string{"warn", "error", "fatal"}

// set_view_content MIME types in View_Content_Mime order.
VIEW_CONTENT_MIME_NAMES :: [?]string{"text/latex", "text/plain"}

// set_viewport inspection views in Viewport_Kind order after None.
INSPECTION_VIEW_NAMES :: [?]string{"oblique", "top"}

// Builder inspection sections in BUILDER_SECTION_* bit order.
BUILDER_SECTION_NAMES :: [?]string{
    "summary", "style", "selection", "fifo", "points", "lines", "circles",
}

// control_builder actions in Builder_Control_Action order.
BUILDER_CONTROL_ACTION_NAMES :: [?]string{
    "select_mode", "arm_tool", "set_palette", "set_brush_size",
    "set_visibility", "cancel_gesture", "start_recording", "stop_recording",
}

// builder_pointer actions in Builder_Pointer_Action order.
BUILDER_POINTER_ACTION_NAMES :: [?]string{
    "hover", "press", "hold", "release", "cancel", "click", "drag",
}

// Builder tool modes in Builder_Mode order.
BUILDER_MODE_NAMES :: [?]string{"none", "point", "line", "circle"}

// control_dust actions in Dust_Action order.
DUST_ACTION_NAMES :: [?]string{"emit", "contact", "kick"}

// Dust distributions in Dust_Distribution order.
DUST_DISTRIBUTION_NAMES :: [?]string{"point", "disc", "grid"}

// inspect_scene sections in SCENE_SECTION_* bit order.
SCENE_SECTION_NAMES :: [?]string{
    "summary", "entities", "labels", "constraints",
}

#assert(len(PLAYBACK_ACTION_NAMES) == len(Playback_Action))
#assert(len(SEARCH_ACTION_NAMES) == len(Search_Action))
#assert(len(CAPTURE_TARGET_NAMES) == len(Capture_Target))
#assert(len(DIAGNOSTIC_LEVEL_NAMES) == len(Diagnostic_Level))
#assert(len(VIEW_CONTENT_MIME_NAMES) == len(View_Content_Mime))
#assert(len(INSPECTION_VIEW_NAMES) + 1 == len(Viewport_Kind))
#assert(len(STATE_SECTION_NAMES) == 7)
#assert(len(BUILDER_SECTION_NAMES) == 7)
#assert(len(BUILDER_CONTROL_ACTION_NAMES) == len(Builder_Control_Action))
#assert(len(BUILDER_POINTER_ACTION_NAMES) == len(Builder_Pointer_Action))
#assert(len(BUILDER_MODE_NAMES) == len(Builder_Mode))
#assert(len(DUST_ACTION_NAMES) == len(Dust_Action))
#assert(len(DUST_DISTRIBUTION_NAMES) == len(Dust_Distribution))
#assert(len(SCENE_SECTION_NAMES) == 4)
