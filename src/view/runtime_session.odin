package view

import bridge_animation "../bridge/animation"

import capturemodel "capture/model"

import bridgemodel "../bridge/model"
import shapemodel "../shapes/model"
import viewcontent "content"
import setting_model "../settings"
import user_data "../persistence/userdata"
import core "../core"
import color "../core/color"
import dynview "../dynview"
import evidence_artifact "../evidence/artifact"
import evidence_export "../evidence/export"
import observe "../evidence/observe"
import evidence_session "../evidence/session"
import evidence_trace "../evidence/trace"
import diagnostics "../diagnostics"
import files "../files"
import shapes "../shapes"
import julia "../bridge/host"
import taskpool "../taskpool"
import fmt "core:fmt"
import log "core:log"
import runtime "base:runtime"
import math "core:math"
import linalg "core:math/linalg"
import time "core:time"
import projection "world/projection"
import worldmodel "world/model"
import simulationmodel "simulation/model"
import viewmodel "ui/model"
import viewcapture "capture"
import geometry "../core/geometry"
import viewpresentation "presentation"
import terminalservice "terminal/service"
import terminalview "terminal"
import viewuserdata "userdata"
import viewsimulation "simulation"
import viewscenario "scenario"
import viewevidence "evidence"
import viewpreferences "preferences"
import viewsharing "sharing"
import uiregions "ui/layout/regions"
import collections "../collections"
import operations "../animation/operations"

when !core.SCENARIOS_ENABLED {
    _ :: observe
}

// Carry app-resolved settings and borrowed store ownership into the view session.
Session_Startup_Inputs :: struct {
    preferences: setting_model.Preferences,
    collections: ^collections.Set,
    user_store: ^user_data.Store,
    logging_state: ^diagnostics.Logging_State,
}

Euclid_Runtime_Session :: struct {
    state: ^core.Euclid_General_State,
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    presentation: ^viewpresentation.Presentation_Runtime,
    content_service: ^viewcontent.Content_Service,
    startup: Session_Startup_Inputs,
}

//   Created Julia runtime service plus its completed initialize request id.
Session_Julia_Service :: struct {
    service: ^bridgemodel.Julia_Runtime_Service,
    initialize_id: u64,
}

// Supply no-database defaults for existing direct runtime-session callers.
session_startup_inputs :: proc(
    startup: ^Session_Startup_Inputs) -> Session_Startup_Inputs {
    if startup != nil {
        return startup^
    }
    defaults: Session_Startup_Inputs
    defaults.preferences = setting_model.default_preferences()
    return defaults
}

//   Wait for one Julia startup request without driving a window event loop.
wait_for_julia_request :: proc(
    service: ^bridgemodel.Julia_Runtime_Service,
    request_id: u64,
    expected_kind: bridgemodel.Julia_Event_Kind,
    timeout_seconds: f64) -> bool {

    started_at := time.tick_now()
    for {
        event, ok := julia.try_route_julia_egress(service, request_id, expected_kind)
        if ok && event.request_id == request_id && event.kind == expected_kind {
            return event.succeeded
        }
        if time.duration_seconds(time.tick_since(started_at)) >= timeout_seconds {
            fmt.eprintln("Julia request timed out; request id: ", request_id)
            log.errorf("julia_request_timeout request_id=%d expected_kind=%d",
                request_id, int(expected_kind))
            return false
        }
        free_all(context.temp_allocator)
    }
}

//   Create the Julia runtime service and wait for its Initialize phase.
//
// Returns:
//   - ok: true when the service was created and initialized.
session_start_julia_service :: proc(
    out: ^Session_Julia_Service,
    profile_path: string = "",
    asset_config: ^files.Asset_Root_Config = nil) -> bool {
    julia_service, service_err := julia.create_julia_runtime_service(
        context.allocator, profile_path, asset_config)
    if service_err != .None || julia_service == nil {
        log.errorf("julia_startup_failed phase=service_create error=%d",
            int(service_err))
        return false
    }

    initialize_id, initialize_sent :=
        julia.try_submit_runtime_initialize(julia_service)
    if !initialize_sent {
        log.error("julia_startup_failed phase=initialize_submit")
        julia.destroy_julia_runtime_service(julia_service)
        return false
    }
    if !wait_for_julia_request(
        julia_service, initialize_id, .Initialized, 10.0) {
        julia.destroy_julia_runtime_service(julia_service)
        return false
    }
    out.service = julia_service
    out.initialize_id = initialize_id
    return true
}

//   Derive the independent Julia-worker stream from the configured display path.
julia_worker_profile_path :: proc(profile_path: string) -> string {
    if len(profile_path) == 0 {
        return ""
    }
    return fmt.tprintf("%s.worker.spall", profile_path)
}

//   Record one required Julia runtime lifecycle transition.
record_runtime_lifecycle :: proc(
    state: ^core.Euclid_General_State, kind: evidence_trace.Kind,
    correlation: u64) {
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, {
            lane = .Lifecycle,
            kind = kind,
            correlation_kind = .Runtime_Request,
            correlation = correlation,
            generation = state^.julia_runtime_service^.runtime_generation,
            flags = {.Required},
        })
}

//   Allocate runtime state and complete the Julia content Invoke phase.
session_initialize_content :: proc(
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    state: ^core.Euclid_General_State, content_id_out: ^u64) -> bool {
    content_id, content_sent := julia.try_submit_runtime_content_initialize(
        julia_service, state)
    if !content_sent {
        log.error("julia_startup_failed phase=content_submit")
        return false
    }
    content_id_out^ = content_id
    return wait_for_julia_request(
        julia_service, content_id, .Invoke_Complete, 10.0)
}

// Copy the admitted content's catalogue into interface-owned deferred-draw storage.
session_materialize_content :: proc(
    state: ^core.Euclid_General_State,
    content_service: ^viewcontent.Content_Service) -> bool {
    state^.content_service = content_service
    generation := viewcontent.content_service_generation(content_service)
    if generation == nil || !bridge_animation.content_generation_materialize(
        state^.julia_interface, generation) {
        return false
    }
    return true
}

//   Allocate runtime state and complete the Julia content Invoke phase.
//
// Returns:
//   - ok: true when state was created and content initialization completed.
session_load_content :: proc(
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    content_service: ^viewcontent.Content_Service,
    settings: ^core.Euclid_Run_Settings,
    initialize_id: u64,
    out_state: ^^core.Euclid_General_State) -> bool {

    state := initiate_animations_state(julia_service, settings)
    if state == nil {
        log.error("julia_startup_failed phase=state_create")
        julia.destroy_julia_runtime_service(julia_service)
        return false
    }
    if !session_materialize_content(state, content_service) {
        log.error("content_startup_failed phase=registry_materialize")
        shutdown_runtime_session(Euclid_Runtime_Session{
            state = state,
            julia_service = julia_service,
        })
        return false
    }
    record_runtime_lifecycle(state, .Runtime_Starting, initialize_id)
    content_id: u64
    if !session_initialize_content(julia_service, state, &content_id) {
        shutdown_runtime_session(Euclid_Runtime_Session{
            state = state,
            julia_service = julia_service,
        })
        return false
    }

    julia.mark_julia_runtime_ready(julia_service)
    record_runtime_lifecycle(state, .Runtime_Ready, content_id)
    evidence_session.session_accept_ring(
        &state^.evidence_session, &state^.evidence_ring)
    out_state^ = state
    return true
}

// Resolve and start the immutable complete content store for one runtime session.
session_create_content_service :: proc(
    asset_config: ^files.Asset_Root_Config = nil) -> ^viewcontent.Content_Service {
    asset, asset_ok := files.packaged_content_asset_with_config(
        asset_config, context.temp_allocator)
    if asset_ok {
        service := viewcontent.content_service_create(
            asset.database_path, asset.corpus_fingerprint)
        if service != nil {
            return service
        }
    }
    log.error("content_startup_failed phase=database_admission")
    return nil
}

//   Create and attach presentation resources to one initialized runtime session.
session_start_presentation :: proc(session: ^Euclid_Runtime_Session) -> bool {
    session.presentation = viewpresentation.create_presentation_runtime()
    if session.presentation == nil {
        return false
    }
    julia_egress_router_attach(session.state, session.presentation)
    return true
}

// Attach presentation resources and return the fully initialized session value.
session_finalize_presentation :: proc(
    state: ^core.Euclid_General_State,
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    content_service: ^viewcontent.Content_Service,
    out_session: ^Euclid_Runtime_Session,
    startup: ^Session_Startup_Inputs = nil) -> bool {
    session: Euclid_Runtime_Session = {
        state = state,
        julia_service = julia_service,
        content_service = content_service,
        startup = session_startup_inputs(startup),
    }
    if !session_apply_startup_preferences(
        state, session.startup.preferences,
        session.startup.collections, session.startup.user_store) {
        log.error("runtime_startup_failed phase=collections_clone")
        _ = shutdown_runtime_session(session)
        return false
    }
    if !session_start_presentation(&session) {
        _ = shutdown_runtime_session(session)
        return false
    }
    out_session^ = session
    return true
}

// Initialize editable preference intent without applying hardware fallbacks.
session_apply_startup_preferences :: proc(
    state: ^core.Euclid_General_State,
    preferences: setting_model.Preferences,
    collection_state: ^collections.Set,
    store: ^user_data.Store) -> bool {
    if state == nil {
        return false
    }
    state^.ui_runtime.preferences.values = preferences
    state^.preferences_runtime.settings_store = store
    if store != nil {
        terminalview.history_runtime_start(
            &state^.terminal_history_runtime, &store^.connection)
    } else {
        terminalview.history_runtime_start(
            &state^.terminal_history_runtime, nil)
    }
    if collection_state != nil {
        if !collections.clone(
            &state^.preferences_runtime.collections_state, collection_state) {
            return false
        }
    } else if !collections.initialize(
        &state^.preferences_runtime.collections_state) {
        return false
    }
    state^.ui_runtime.preferences.store_available = store != nil
    state^.ui_runtime.preferences.save_status =
        .Saved if store != nil else .Unavailable
    state^.ui_runtime.rendering.display_fps = preferences.interface.display_fps
    state^.ui_runtime.rendering.limit_fps = preferences.rendering.limit_fps
    state^.user_drawing_sound_enabled = preferences.drawing.sound_enabled
    state^.particle_system.use_max_dust_particles = preferences.drawing.dust_limit
    state^.ui_runtime.rendering.use_simd_batch_projection =
        preferences.rendering.simd && projection.simd_batch_projection_available()
    return true
}

//   Prepare runtime-owned subsystems and state without initializing presentation resources.
create_runtime_session :: proc(
    settings: ^core.Euclid_Run_Settings,
    asset_config: ^files.Asset_Root_Config = nil,
    startup: ^Session_Startup_Inputs = nil) -> (Euclid_Runtime_Session, bool) {
    if settings == nil {
        return {}, false
    }

    if !files.packaged_asset_archive_exists_root(asset_config) ||
        !files.ensure_packaged_assets_unpacked_root(asset_config) {
        return {}, false
    }
    content_service := session_create_content_service(asset_config)
    if content_service == nil {
        return {}, false
    }
    started: Session_Julia_Service
    if !session_start_julia_service(
        &started, julia_worker_profile_path(settings^.profile_path), asset_config) {
        viewcontent.content_service_destroy_owned(content_service)
        return {}, false
    }
    julia_service := started.service

    state: ^core.Euclid_General_State
    if !session_load_content(
        julia_service, content_service, settings, started.initialize_id, &state) {
        viewcontent.content_service_destroy_owned(content_service)
        return {}, false
    }
    session: Euclid_Runtime_Session
    if !session_finalize_presentation(
        state, julia_service, content_service, &session, startup) {
        return {}, false
    }
    return session, true
}

// Initialize the isometric projection scale in its application-owned storage.
make_iso_scale :: proc(iso_scale: ^worldmodel.Iso_Scale) {
    iso_scale^.scale = worldmodel.ISO_SCALE_VALUE
    iso_scale^.x_offset = worldmodel.ISO_X_OFFSET
    iso_scale^.y_offset = worldmodel.ISO_Y_OFFSET
    projection.recompute_iso_scale_precompute(iso_scale)
    iso_scale^.main_light_dir = linalg.normalize(geometry.Vector3{0.35, -0.45, -1.0})
    iso_scale^.use_directional_shadow = true
}

// Initialize the drawing surface quad in its application-owned storage.
make_drawing_surface :: proc(drawing_surface: ^worldmodel.Euclid_Drawing_Surface) {
    edge := f32(worldmodel.SURFACE_EDGE_SIZE)
    drawing_surface^.zeros = geometry.Vector3{0 - edge, 0 - edge, 0}
    drawing_surface^.right_up = geometry.Vector3{1 + edge, 0 - edge, 0}
    drawing_surface^.left_down = geometry.Vector3{0 - edge, 1 + edge, 0}
    drawing_surface^.right_down = geometry.Vector3{1 + edge, 1 + edge, 0}
    drawing_surface^.color = color.Color_RGBA8(worldmodel.SURFACE_COLOR)
    drawing_surface^.edge_color = color.Color_RGBA8(worldmodel.SURFACE_EDGE_COLOR)
    drawing_surface^.edge_size = worldmodel.SURFACE_EDGE_SIZE
}

// Initialize the canonical shape world in the application root and build its baseline tools.
make_shape_storage :: proc(state: ^core.Euclid_General_State) -> bool {
    world := &state^.shape_world
    world_trochoid_tool, trochoid_tool_status := shapes.world_create_trochoid_tool(
        world, {
            mode = .External,
            fixed_radius = 0.2,
            rolling_radius = 0.1,
            style = {
                color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
                brush_size = 5,
            },
        })
    world_cycloid_tool, cycloid_tool_status := shapes.world_create_cycloid_tool(
        world, {
            first = {0.04, 0.38, 0},
            second = {0.96, 0.38, 0},
            rolling_radius = 0.06,
            parameter_start = 0,
            parameter_finish = 4 * math.PI,
            style = {
                color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
                brush_size = 5,
            },
        })
    world_parabola_tool, parabola_tool_status := shapes.world_create_parabola_tool(
        world, {
            vertex = {0.37, 0.5, 0},
            focal_distance = 0.075,
            link_length = 0.16,
            parameter_start = -1.6,
            parameter_finish = 1.6,
            style = {
                color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
                brush_size = 5,
            },
        })
    world_hyperbola_tool, hyperbola_tool_status := shapes.world_create_hyperbola_tool(
        world, {
            center = {0.5, 0.5, 0},
            semimajor = 0.12,
            semiminor = 0.10,
            parameter_start = -1.35,
            parameter_finish = 1.35,
            rail_half_length = 0.4,
            style = {
                color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
                brush_size = 5,
            },
        })
    world_compass, compass_status := shapes.world_create_compass(world, {
        joint1 = {0, 0, 0},
        pivot = {0.01, 0.01, 0.01},
        joint2 = {0.02, 0.02, 0},
        limb_length = worldmodel.TOOL_LENGTH,
        style = {
            color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
            brush_size = 5,
        },
    })
    world_pen, pen_status := shapes.world_create_pen(world, {
        joint1 = {0, 0, 0},
        joint2 = {0, 0, 0},
        length = worldmodel.TOOL_LENGTH,
        style = {
            color = color.Color_RGBA8(worldmodel.TOOL_COLOR),
            brush_size = 5,
        },
    })
    if trochoid_tool_status != .Ok || cycloid_tool_status != .Ok ||
        parabola_tool_status != .Ok || hyperbola_tool_status != .Ok ||
        compass_status != .Ok || pen_status != .Ok ||
        shapemodel.shape_world_freeze_baseline(world) != .Ok {
        return false
    }
    shapes.world_apply_all_constraints_to_error(
        world, simulationmodel.ALLOWED_CONSTRAINT_ERROR)
    shapes.shape_world_update_previous_values(world)
    state^.world_trochoid_tool = world_trochoid_tool
    state^.world_cycloid_tool = world_cycloid_tool
    state^.world_parabola_tool = world_parabola_tool
    state^.world_hyperbola_tool = world_hyperbola_tool
    state^.world_compass = world_compass
    state^.world_pen = world_pen
    return true
}

//   Derive initial split pixels and portrait-entry state from the resolved mode.
init_ui_layout_pixels :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State, width, height: int) {
    if runtime^.layout.current_layout_mode == .Portrait {
        runtime^.layout.vertical_split_x = f32(width)
        runtime^.layout.horizontal_split_y =
            f32(height) * runtime^.layout.portrait.world_height_ratio
        runtime^.layout.portrait.entered = true
        return
    }
    runtime^.layout.vertical_split_x =
        f32(width) * runtime^.layout.landscape.vertical_ratio
    runtime^.layout.horizontal_split_y =
        f32(height) * runtime^.layout.landscape.horizontal_ratio
}

//   Initialize display-owned GIF capture preferences and status.
init_gif_capture_fields :: proc(runtime: ^capturemodel.Gif_Capture_Status) {
    runtime^.gif_downsample_factor = 2
    runtime^.gif_frame_step = 2
    runtime^.gif_timing_mode = .Animation
    runtime^.gif_capture_phase = .Idle
    viewcapture.clear_gif_status_note(runtime)
}

// Resolve the initial accordion section and presentation visibility from layout.
init_ui_active_section :: proc(runtime: ^viewmodel.Euclid_Ui_Runtime_State) {
    runtime^.layout.active_accordion_section = runtime^.layout.landscape.active_section
    if runtime^.layout.current_layout_mode == .Portrait {
        runtime^.layout.active_accordion_section = runtime^.layout.portrait.active_section
    }
    runtime^.presentation.visible =
        runtime^.layout.current_layout_mode == .Landscape ||
        runtime^.layout.active_accordion_section == .View
}

//   Initialize display-owned UI policy and layout memory from run settings.
init_ui_semantic_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    focus: ^viewmodel.Ui_Semantic_Focus_State) -> bool {
    if runtime == nil || focus == nil {
        return false
    }
    runtime^.semantic_focus = focus
    return true
}

//   Initialize display-owned UI policy and layout memory from run settings.
init_ui_runtime_fields :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    focus: ^viewmodel.Ui_Semantic_Focus_State,
    settings: ^core.Euclid_Run_Settings) -> bool {
    if settings == nil || !init_ui_semantic_focus(runtime, focus) {
        return false
    }
    runtime^.rendering.limit_fps = settings^.limit_fps
    runtime^.playback.simulation_paused = false
    runtime^.rendering.use_simd_batch_projection =
        settings^.use_simd_batch_projection &&
        projection.simd_batch_projection_available()
    runtime^.rendering.use_gpu_dust_instancing = false
    runtime^.layout.window = {
        width = settings^.window.width,
        height = settings^.window.height,
    }
    runtime^.layout.layout_preference = settings^.window.layout
    runtime^.layout.landscape = {
        vertical_ratio = f32(worldmodel.VIEW_WIDTH) / f32(viewmodel.WINDOW_WIDTH),
        horizontal_ratio = f32(worldmodel.VIEW_HEIGHT) / f32(viewmodel.WINDOW_HEIGHT),
        active_section = .Library,
    }
    runtime^.layout.portrait = {
        world_height_ratio = 0.5,
        active_section = .View,
    }
    runtime^.layout.current_layout_mode = uiregions.resolve_initial_layout_mode(
        settings^.window.layout,
        f32(settings^.window.width), f32(settings^.window.height))
    init_ui_active_section(runtime)
    init_ui_layout_pixels(runtime, settings^.window.width, settings^.window.height)
    return true
}

//   Populate the simulation/UI scalar fields on the general state.
init_runtime_fields :: proc(
    state: ^core.Euclid_General_State, settings: ^core.Euclid_Run_Settings) -> bool {
    if !operations.active_operation_storage_init(&state^.active_operations) {
        return false
    }
    state^.julia_interface_active_slot = 0
    state^.julia_interface = &state^.julia_interface_slots[0]
    state^.user_drawing_sound_enabled = false
    state^.fixed_step = 0
    state^.simulation_time = 0
    state^.current_delta_time = simulationmodel.FIXED_DT
    state^.accumulator = 0
    if !init_ui_runtime_fields(
        &state^.ui_runtime, &state^.semantic_focus, settings) {
        return false
    }
    init_gif_capture_fields(&state^.gif_capture_status)
    dynview.set_enabled(&state.dynview, dynview.DYNVIEW_ENABLED_DEFAULT)
    projection.screenshake_clear(&state^.iso_scale)
    return true
}

//   Initialize typed evidence policy, freeing the state and returning false on failure.
init_evidence_session :: proc(
    state: ^core.Euclid_General_State, settings: ^core.Euclid_Run_Settings) -> bool {
    if !evidence_session.session_init(
        &state^.evidence_session, settings^.evidence) {
        fmt.eprintln("Invalid semantic evidence configuration.")
        terminalservice.terminal_graphics_runtime_destroy(state)
        viewsimulation.destroy_simulation_executor(state^.simulation_executor)
        state^.simulation_executor = nil
        free_animations_state(state)
        return false
    }
    state^.julia_runtime_service^.evidence_session = &state^.evidence_session
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, {
            lane = .Lifecycle,
            kind = .Session_Started,
            flags = {.Required},
        })
    _ = evidence_session.session_record(
        &state^.evidence_session, &state^.evidence_ring, {
            lane = .Lifecycle,
            kind = .Session_Configured,
            flags = {.Required},
        })
    return true
}

//   Initialize allocation domains and bind the state-owned runtime resources.
init_animations_state_resources :: proc(
    state: ^core.Euclid_General_State,
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    settings: ^core.Euclid_Run_Settings) -> bool {
    if state == nil || settings == nil {
        return false
    }
    state^.evidence_allocations = settings^.evidence_allocations
    state^.saved_context = context
    state^.julia_runtime_service = julia_service
    state^.particle_system.use_max_dust_particles = settings^.dust_particle_max
    make_iso_scale(&state^.iso_scale)
    make_drawing_surface(&state^.draw_surface)
    if !make_shape_storage(state) {
        return false
    }
    return init_runtime_fields(state, settings)
}

//   Allocate runtime state shared by the windowed frontend and the headless harness.
init_native_shell_or_release :: proc(state: ^core.Euclid_General_State) -> bool {
    if terminalservice.shell_service_runtime_init(state) {
        return true
    }
    fmt.eprintln("Failed to initialize the native shell runtime.")
    free_animations_state(state)
    return false
}

//   Allocate runtime state shared by the windowed frontend and the headless harness.
init_runtime_executors :: proc(state: ^core.Euclid_General_State) -> bool {
    evidence_trace.ring_init(&state^.evidence_ring, .Display)
    state^.simulation_executor = viewsimulation.create_simulation_executor(state)
    if state^.simulation_executor == nil {
        fmt.eprintln("Failed to initialize the simulation task pool.")
        return false
    }
    if terminalservice.terminal_graphics_runtime_init(state) {
        return true
    }
    fmt.eprintln("Failed to initialize terminal graphics.")
    viewsimulation.destroy_simulation_executor(state^.simulation_executor)
    state^.simulation_executor = nil
    return false
}

//   Allocate runtime state shared by the windowed frontend and the headless harness.
make_animations_state :: proc(
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    settings: ^core.Euclid_Run_Settings) -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    if state == nil {
        return nil
    }
    if init_animations_state_resources(state, julia_service, settings) {
        return state
    }
    free(state, context.allocator)
    return nil
}

//   Allocate runtime state shared by the windowed frontend and the headless harness.
initiate_animations_state :: proc(
    julia_service: ^bridgemodel.Julia_Runtime_Service,
    settings: ^core.Euclid_Run_Settings) -> ^core.Euclid_General_State {
    state := make_animations_state(julia_service, settings)
    if state == nil {
        return nil
    }
    if !bridge_animation.animation_storage_init(
        &state^.animation_memory,
        &state^.animation_values,
        &state^.dynview_documents) {
        fmt.eprintln("Failed to initialize animation storage.")
        free_animations_state(state)
        return nil
    }
    if !init_native_shell_or_release(state) {
        return nil
    }
    if !init_runtime_executors(state) {
        free_animations_state(state)
        return nil
    }

    if !init_evidence_session(state, settings) {
        return nil
    }

    return state
}

when core.SCENARIOS_ENABLED {
    // Join display and final-frame native observations without borrowing callback storage.
    observe_scenario_library_storage :: proc(
        runtime: ^viewscenario.Scenario_Runtime) -> observe.Library_Storage {
        result := viewevidence.observe_library_storage(
            runtime^.state, runtime^.native_memory)
        result.native_control_count = runtime^.native_control_count
        result.native_text_bytes = runtime^.native_text_bytes
        result.native_toolkit_updates = runtime^.native_toolkit_updates
        result.native_toolkit_nodes = runtime^.native_toolkit_nodes
        return result
    }

    //   Write the terminal scenario artifact when one was requested.
    write_scenario_artifact :: proc(
        session: Euclid_Runtime_Session, runtime: ^viewscenario.Scenario_Runtime,
        simulation: observe.Simulation, presentation: observe.Presentation_Effects,
        output: string) -> bool {
        if runtime == nil || len(output) == 0 {
            return true
        }
        result := evidence_artifact.Result.Inconclusive
        if runtime^.runner.status == .Passed {
            result = .Passed
        } else if runtime.runner.status == .Failed {
            result = .Failed
        }
        events := session.state.evidence_session.events[
            :session.state.evidence_session.event_count]
        last_trace_sequence: u64
        if len(events) > 0 {
            last_trace_sequence = events[len(events) - 1].sequence
        }
        return evidence_artifact.write_bundle(output, {
            manifest = {
                result = result,
                reason = runtime.terminal_reason,
                failed_step = runtime.runner.step,
                trace_complete =
                    session.state.evidence_session.required_evidence_complete,
                last_trace_sequence = last_trace_sequence,
            },
            events = events,
            state = viewevidence.observe_display_state(session.state, presentation),
            julia_host = observe.julia_host(session.julia_service),
            simulation = simulation,
            allocations = observe.allocation(session.state.evidence_allocations),
            arena_baselines = session.state.evidence_arena_baselines,
            library_storage = observe_scenario_library_storage(runtime),
        })
    }
}

//   Export the completed evidence session through its selected encoding owner.
write_session_evidence :: proc(session: ^evidence_session.Session) -> bool {
    if session == nil || session.output_mode != .Binary_File {
        return evidence_export.write_session_jsonl(session)
    }
    path := string(session.output_path[:session.output_path_count])
    events := session.events[:session.event_count]
    return evidence_artifact.write_trace(path, events)
}

// Export final evidence from observations captured before their owners were destroyed.
finish_runtime_evidence :: proc(
    session: Euclid_Runtime_Session, scenario_runtime: ^viewscenario.Scenario_Runtime,
    simulation: observe.Simulation, presentation: observe.Presentation_Effects,
    artifact_output: string) -> (artifact_succeeded, evidence_exit_failed: bool) {
    _ = evidence_session.session_record(
        &session.state^.evidence_session, &session.state^.evidence_ring, {
            lane = .Lifecycle,
            kind = .Session_Finished,
            flags = {.Required},
        })
    evidence_session.session_accept_ring(
        &session.state^.evidence_session, &session.state^.evidence_ring)
    when core.SCENARIOS_ENABLED {
        artifact_succeeded = write_scenario_artifact(
            session, scenario_runtime, simulation, presentation, artifact_output)
    } else {
        artifact_succeeded = true
    }
    export_succeeded := write_session_evidence(
        &session.state^.evidence_session) && artifact_succeeded
    evidence_session.session_finish(
        &session.state^.evidence_session, export_succeeded)
    evidence_exit_failed = evidence_session.session_should_fail_process(
        &session.state^.evidence_session)
    return
}

// Quiesce and release presentation, copying its final facts only for scenario export.
shutdown_runtime_presentation :: proc(
    session: Euclid_Runtime_Session,
    capture_evidence: bool) -> observe.Presentation_Effects {
    viewpresentation.quiesce_presentation_runtime(session.state, session.presentation)
    julia_egress_router_detach(session.state, session.presentation)
    presentation: observe.Presentation_Effects
    when core.SCENARIOS_ENABLED {
        if capture_evidence {
            presentation = viewpresentation.presentation_effects_observe(
                session.presentation)
        }
    }
    viewpresentation.destroy_presentation_runtime(session.presentation)
    return presentation
}

//   Shut down one runtime session in reverse ownership order.
shutdown_runtime_session :: proc(
    session: Euclid_Runtime_Session,
    scenario_runtime: ^viewscenario.Scenario_Runtime = nil,
    artifact_output: string = "") -> int {
    if session.state == nil || session.julia_service == nil {
        return 0
    }

    presentation := shutdown_runtime_presentation(
        session, scenario_runtime != nil && len(artifact_output) > 0)
    terminalservice.terminal_graphics_runtime_destroy(session.state)
    if session.state^.simulation_executor != nil &&
        !viewsharing.exchange_runtime_shutdown(
            session.state, &session.state^.simulation_executor^.pool) {
        fmt.eprintln("Unable to join collection exchange before database teardown.")
        runtime.exit(1)
    }
    shutdown_shared_user_data(
        session.state, &session.state^.simulation_executor^.pool, true)
    taskpool.task_pool_shutdown(&session.state^.simulation_executor^.pool)
    simulation := viewevidence.observe_simulation_executor(
        session.state^.simulation_executor)
    viewsimulation.destroy_simulation_executor(session.state^.simulation_executor)
    session.state^.simulation_executor = nil
    shutdown_julia_runtime(session.state, session.julia_service)
    session_retire_content(session)
    artifact_succeeded, evidence_exit_failed := finish_runtime_evidence(
        session, scenario_runtime, simulation, presentation, artifact_output)
    julia.release_published_view_snapshot(session.state, session.julia_service)
    julia.destroy_julia_runtime_service(session.julia_service)
    session.state^.julia_runtime_service = nil
    free_animations_state(session.state)
    if evidence_exit_failed || !artifact_succeeded {
        return 1
    }
    return 0
}

// Drain both SQLite borrowers before finalizing history statements or closing the pool.
shutdown_shared_user_data :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    close_history: bool) {
    if state == nil || pool == nil {
        return
    }
    if !viewsharing.exchange_runtime_shutdown(state, pool) {
        fmt.eprintln("Unable to join collection exchange before database teardown.")
        runtime.exit(1)
    }
    shutdown_shared_user_data_prepare(state, close_history)
    history := &state^.terminal_history_runtime
    for {
        settings_done, history_done :=
            shutdown_shared_user_data_step(state, pool, close_history)
        shutdown_shared_user_data_validate(state)
        if settings_done && history_done {
            if close_history &&
                state^.ui_runtime.library.collection_note.dirty {
                fmt.eprintln("Collection notes could not be saved before shutdown.")
                runtime.exit(1)
            }
            return
        }
        // A joined borrower can release the peer's turn without leaving active work.
        if state^.preferences_runtime.settings_save_active || history^.task_active {
            taskpool.task_pool_wait_for_progress(pool)
        }
    }
}

// Drain note, settings, and history ownership before the shutdown join loop.
shutdown_shared_user_data_prepare :: proc(
    state: ^core.Euclid_General_State, close_history: bool) {
    viewpreferences.settings_save_recording_retire(state)
    if close_history {
        note := &state^.ui_runtime.library.collection_note
        if note^.dirty {
            note^.leave_editing_after_save = true
            _ = viewpreferences.settings_save_collection_note_flush(state)
        }
    }
    viewuserdata.connection_admission_begin_drain(&state^.user_data_admission)
    history := &state^.terminal_history_runtime
    if close_history {
        terminalview.history_runtime_begin_shutdown(history)
    } else {
        terminalview.history_runtime_retire_reads(history)
    }
}

// Advance each eligible SQLite borrower once and report their settled states.
shutdown_shared_user_data_step :: proc(
    state: ^core.Euclid_General_State,
    pool: ^taskpool.Task_Pool,
    close_history: bool) -> (bool, bool) {
    settings_ready := viewpreferences.settings_save_ready(state)
    history := &state^.terminal_history_runtime
    history_ready := terminalview.history_runtime_has_work(history)
    settings_done := viewpreferences.settings_save_shutdown_step(
        state, pool, history_ready)
    if close_history {
        history_done := terminalview.history_runtime_shutdown_step(
            history, &state^.user_data_admission, pool, settings_ready)
        return settings_done, history_done
    }
    terminalview.history_runtime_service(
        history, &state^.user_data_admission, pool, settings_ready, true)
    return settings_done, !terminalview.history_runtime_has_pending_tasks(history)
}

// Refuse teardown if a stale task handle leaves SQLite ownership unresolved.
shutdown_shared_user_data_validate :: proc(state: ^core.Euclid_General_State) {
    settings := &state^.preferences_runtime
    history := &state^.terminal_history_runtime
    if settings^.settings_save_active &&
       state^.ui_runtime.preferences.save_status == .Failed {
        fmt.eprintln("Unable to join settings work before database teardown.")
        runtime.exit(1)
    }
    if history^.task_active && history^.status == .Failed {
        fmt.eprintln("Unable to join Terminal history work before database teardown.")
        runtime.exit(1)
    }
    if state^.user_data_admission.owner == .Settings_Save &&
       !settings^.settings_save_active {
        fmt.eprintln("Settings connection admission remained owned after join.")
        runtime.exit(1)
    }
    if state^.user_data_admission.owner == .Terminal_History &&
       !history^.task_active {
        fmt.eprintln("History connection admission remained owned after join.")
        runtime.exit(1)
    }
    if state^.user_data_admission.owner == .Collection_Exchange {
        fmt.eprintln("Collection exchange admission remained owned after join.")
        runtime.exit(1)
    }
    if history^.shutdown_failed {
        fmt.eprintln("Terminal history shutdown could not complete safely.")
        runtime.exit(1)
    }
}

// Retire content only after Julia lifecycle readers have acknowledged shutdown.
session_retire_content :: proc(session: Euclid_Runtime_Session) {
    if session.content_service != nil {
        viewcontent.content_service_destroy_owned(session.content_service)
    }
    session.state^.content_service = nil
}
