package view


import fontmodel "font/model"
import font "font"
import input "input"
import native "native"
import viewcontent "content"
import ui "ui"
import core "../core"
import corecolor "../core/color"
import "core:math"
import geometry "../core/geometry"
import dynview "../dynview"
import julia "../bridge/host"
import capture "../evidence/capture"
import evidence_profile "../evidence/profile"
import evidence_session "../evidence/session"
import log "core:log"
import worldmodel "world/model"
import viewzoom "zoom"
import viewmodel "ui/model"
import viewcapture "capture"
import viewmessages "messages"
import viewtext "ui/text"
import world "world"
import projection "world/projection"
import uisemantics "ui/semantics"
import viewpresentation "presentation"
import inspectionview "inspection"
import uipresentation "ui/presentation"
import viewscenario "scenario"
import builderui "ui/builder"
import buildermodel "../animation/builder"
import terminalservice "terminal/service"
import exercise_link "exercise_link"
import terminalview "terminal"
import uiaccessibility "ui/accessibility"
import viewpreferences "preferences"
import libraryservice "ui/library/service"
import uilibrary "ui/library"
import viewsimulation "simulation"
import viewtelemetry "telemetry"
import uiterminal "ui/terminal"
import uisplitter "ui/layout/splitter"
import uioverlay "ui/overlay"
import uianimation "ui/animation"
import capturemodel "capture/model"
import storage "../core/storage"
import nativeaccessibility "native/accessibility"
import uitheme "ui/theme"
import termhist "../terminal/history"
import uiwidgets "ui/widgets"
import uigif "ui/gif"
import uisharing "ui/sharing"
import uisettings "ui/settings"
import viewmagnifier "magnifier"
import viewsharing "sharing"
import sharingmodel "sharing/model"
import uuid "core:encoding/uuid"
import viewdebugmcp "debug_mcp"
import debugmcpprotocol "../debug_mcp/protocol"

when !core.DEBUG_MCP_ENABLED {
    _ :: viewdebugmcp
}

when !core.SCENARIOS_ENABLED {
    _ :: storage
    _ :: nativeaccessibility
}

// Here is where we initialize the application state and load up the window, running
// the loop for the lifetime of this instance.


// Display-lifetime services and optional scenario sinks used by each window frame.
Window_Frame_Context :: struct {
    platform: ^native.Sdl_Platform,
    draw_runtime: ^native.Sdl_Draw_Runtime,
    chalk_audio: ^native.Sdl_Chalk_Audio_Runtime,
    input_runtime: ^input.Input_Runtime,
    presentation: ^viewpresentation.Presentation_Runtime,
    content_service: ^viewcontent.Content_Service,
    scenario_runtime: ^viewscenario.Scenario_Runtime,
    capture_sink: capture.Sink,
    framebuffer_operations: capturemodel.Framebuffer_Capture_Operations,
    display_profile: ^evidence_profile.State,
    presentation_unavailable: bool,
    debug_mcp: ^viewdebugmcp.Session_Owner,
}

//   Frame-local values consumed only by observational drawing.
Frame_Draw_Preparation :: struct {
    increased_contrast: bool,
    terminal_frame: uiterminal.Terminal_Prepared_Frame,
    magnifier: viewmodel.Ui_Magnifier_Presentation,
    controls: ui.Ui_Control_Preparation,
    splitters: uisplitter.Splitter_Preparation,
    layout_interaction: ui.Ui_Layout_Interaction_Preparation,
}

// Sdl_Frame_Update groups the routed input and geometry shared by frame owners.
Sdl_Frame_Update :: struct {
    frame_dt: f32,
    input_frame: input.Input_Frame,
    routed_frame: input.Input_Frame,
    ui_geometry: ui.Ui_Geometry_Preparation,
}

Sdl_Mcp_Builder_Pointer :: struct {
    pointer: builderui.Builder_Mcp_Pointer_Sample,
    sample: viewdebugmcp.Builder_Pointer_Sample,
    request_present: bool,
}

// Caller-owned overlay buffers outlive every consumer of the returned input frame.
Sdl_Ui_Input_Storage :: struct {
    membership_events: [input.INPUT_EVENT_CAPACITY]input.Input_Event,
    context_menu_events: [input.INPUT_EVENT_CAPACITY]input.Input_Event,
}

// Sdl_Text_Input_Target carries the eligible portable owner and caret rectangle.
Sdl_Text_Input_Target :: struct {
    kind: input.Input_Text_Target_Kind,
    id: int,
    area: geometry.Rectangle,
    clip_bounds: geometry.Rectangle,
}

//   - Owns state/window setup and teardown via deferred cleanup calls.
//   - Resets temp allocator each frame after drawing.
//
// Parameters:
//   - settings: The settings describing how to operate the window
//
// Returns:
//   - exit_code: non-zero when strict trace validation failed.
//   Submit one GIF frame while recording, aborting and noting the error on failure.
run_gif_capture_frame :: proc(
    state: ^core.Euclid_General_State,
    operations: capturemodel.Framebuffer_Capture_Operations) {
    if state^.gif_capture_status.gif_capture_phase != .Recording {
        return
    }
    state^.gif_capture.recording_presentations += 1
    if state^.ui_runtime.playback.simulation_paused ||
        state^.ui_runtime.playback.construction_paused {
        state^.gif_capture.paused_presentations += 1
        return
    }
    if viewcapture.gif_capture_submit_frame(state, operations) {
        return
    }
    viewcapture.gif_capture_abort_session(&state^.gif_capture)
    state^.gif_capture_status.gif_capture_phase = .Error
    viewcapture.set_gif_status_note(&state^.gif_capture_status,
        viewmessages.shell_message(state, .Gif_Error_Submit_Frame))
}

//   Publish frame evidence, close profiling zones, and release temporary storage.
finish_window_frame :: proc(
    state: ^core.Euclid_General_State, display_profile: ^evidence_profile.State,
    presented := true) {
    if presented {
        _ = evidence_session.session_record(
            &state^.evidence_session, &state^.evidence_ring, {
                lane = .Presentation,
                kind = .Frame_Presented,
                correlation_kind = .Fixed_Step,
                correlation = state^.fixed_step,
                tick = state^.fixed_step,
            })
    }
    evidence_session.session_accept_ring(
        &state^.evidence_session, &state^.evidence_ring)
    evidence_profile.zone_end(display_profile)
    evidence_profile.frame(display_profile)
    free_all(context.temp_allocator)
}

//   Synchronize Dynview shaping when the resident math-font generation changes.
sync_window_math_shaping :: proc(state: ^core.Euclid_General_State) {
    entry := &state^.font_cache.entries[int(font.Font_Key.Math_Regular)]
    generation_changed :=
        state^.dynview.math_shaping.generation != entry.generation &&
        state^.dynview.math_shaping.failed_generation != entry.generation
    if !generation_changed {
        return
    }
    if font.math_shaping_sync(&state^.font_cache, &state^.dynview.math_shaping) {
        log.infof("dynview_math_shaper_ready generation=%d",
            state^.dynview.math_shaping.generation)
    } else {
        log.errorf("dynview_math_shaper_failed generation=%d", entry.generation)
    }
    dynview.invalidate(&state^.dynview, dynview.DYNVIEW_INVALIDATE_FONT)
}

// Track effective JuliaMono face generations after display-thread publication.
sync_window_prose_shaping :: proc(state: ^core.Euclid_General_State) {
    count := int(font.Font_Key.Math_Regular)
    effective_keys: [int(font.Font_Key.Math_Regular)]fontmodel.Font_Key
    generations: [int(font.Font_Key.Math_Regular)]u64
    for key_index in 0..<count {
        identity, ready := font.cache_shaping_identity(
            &state^.font_cache, font.Font_Key(key_index))
        if !ready {
            return
        }
        effective_keys[key_index] = identity.key
        generations[key_index] = identity.generation
    }
    dynview.track_prose_fonts(
        &state^.dynview, effective_keys[:], generations[:])
}

// Apply accepted scenario UI state before panel geometry and Dynview layout are prepared.
service_scenario_before_ui :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context) {
    when core.SCENARIOS_ENABLED {
        if ctx.scenario_runtime != nil {
            _ = viewscenario.scenario_runtime_apply_pending_ui(ctx.scenario_runtime)
        }
    }
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp != nil {
            viewdebugmcp.apply_pending_viewport(state, ctx.debug_mcp)
        }
    }
}

// Advance one active scenario before the frame is presented.
service_scenario_before_present :: proc(ctx: Window_Frame_Context) {
    when core.SCENARIOS_ENABLED {
        if ctx.scenario_runtime != nil {
            ctx.scenario_runtime.native_memory = storage.tlsf_owner_diagnostics(
                &ctx.platform^.accessibility.memory)
            publication := &ctx.platform^.accessibility.control_publication.current
            ctx.scenario_runtime.native_control_count = publication^.control_count
            ctx.scenario_runtime.native_text_bytes = publication^.text_count
            diagnostics := nativeaccessibility.adapter_diagnostics_snapshot(
                &ctx.platform^.accessibility)
            ctx.scenario_runtime.native_toolkit_updates = diagnostics.control_tree_updates
            ctx.scenario_runtime.native_toolkit_nodes = diagnostics.control_tree_nodes
            _ = viewscenario.scenario_runtime_update_current(
                ctx.scenario_runtime, ctx.input_runtime, ctx.presentation)
        }
    }
}

// Capture one active scenario after the frame is presented.
service_scenario_after_present :: proc(ctx: Window_Frame_Context) {
    when core.SCENARIOS_ENABLED {
        if ctx.scenario_runtime != nil {
            _ = viewscenario.scenario_runtime_after_present(
                ctx.scenario_runtime, ctx.capture_sink)
        }
    }
}

// Apply one portable UI cursor request through the active SDL platform owner.
apply_sdl_cursor :: proc(
    state: ^core.Euclid_General_State, platform: ^native.Sdl_Platform) {
    kind := native.Sdl_Cursor_Kind.Default
    if state^.ui_runtime.input.cursor == .Text {
        kind = .Text
    } else if state^.ui_runtime.input.cursor == .Resize_Ew {
        kind = .Resize_Ew
    } else if state^.ui_runtime.input.cursor == .Resize_Ns {
        kind = .Resize_Ns
    }
    if !native.sdl_platform_set_cursor(platform, kind) {
        log.warn("sdl_cursor_update_failed")
    }
}

// service_sdl_frame_runtime advances non-UI display services for one frame.
service_sdl_frame_runtime :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    frame_dt: f32, sample_seconds: f64) {
    state^.ui_runtime.platform_reduce_motion = native.sdl_platform_refresh_motion(
        ctx.platform, sample_seconds)
    state^.ui_runtime.platform_increased_contrast =
        native.sdl_platform_refresh_contrast(ctx.platform, sample_seconds)
    font.cache_service(
        &state^.font_cache, &state^.simulation_executor^.pool)
    sync_window_math_shaping(state)
    sync_window_prose_shaping(state)
    julia.publish_available_view_snapshot(state, false)
    viewpresentation.service_presentation_runtime(state, ctx.presentation)
    _ = apply_window_metrics(state, {
        width = ctx.platform^.metrics.logical_width,
        height = ctx.platform^.metrics.logical_height,
    })
    service_scenario_before_ui(state, ctx)
}

// route_ui_keyboard_frame claims semantic keys and returns ordered remaining input.
route_ui_keyboard_frame :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    storage: []input.Input_Event) -> input.Input_Frame {
    semantic := state^.ui_runtime.semantic_focus
    event_claims := uisemantics.semantic_route_keyboard(
        semantic, frame, state^.ui_runtime.input.interaction_frame.terminal_focused,
        sdl_frame_composition_active(state))
    if uisemantics.semantic_focus_moved(semantic) {
        ui.ui_apply_semantic_focus(&state^.ui_runtime, frame,
            uiterminal.is_terminal_selected(state))
    }
    return input.input_frame_copy_unclaimed_events(frame, &event_claims, storage)
}

// Read transient composition from the existing display-owned editors.
sdl_frame_composition_active :: proc(state: ^core.Euclid_General_State) -> bool {
    ui := &state^.ui_runtime
    return ui.library.search.input.preedit_active ||
        ui.library.entry_name.input.preedit_active || ui.gif_path_input.preedit_active ||
        ui.library.placement_edit.name_input.preedit_active ||
        ui.png_path_input.preedit_active ||
        ui.library.collection_note.input.preedit_active ||
        (state^.terminal.history != nil && state^.terminal.history.preedit_active)
}

// frame_gif_capture_extents resolves logical and render dimensions for capture.
frame_gif_capture_extents :: proc(
    state: ^core.Euclid_General_State,
    platform: ^native.Sdl_Platform) -> capturemodel.Gif_Capture_Extents {
    world_rect := state^.ui_runtime.layout.ui_regions.world_rect
    return {
        logical_width = max(1, int(world_rect.width)),
        logical_height = max(1, int(world_rect.height)),
        screen_width = platform^.metrics.logical_width,
        screen_height = platform^.metrics.logical_height,
        render_width = platform^.metrics.pixel_width,
        render_height = platform^.metrics.pixel_height,
    }
}

// Arbitrate popup input using storage retained through ordinary frame-owner preparation.
prepare_sdl_ui_input :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    device_frame: input.Input_Frame, frame_dt: f32,
    event_storage: ^Sdl_Ui_Input_Storage) -> (
    input.Input_Frame, ui.Ui_Geometry_Preparation) {
    scenario_frame := device_frame
    when core.SCENARIOS_ENABLED {
        if ctx.scenario_runtime != nil {
            scenario_frame = viewscenario.scenario_pointer_frame(
                ctx.scenario_runtime, device_frame)
        }
    }
    popup_frame := uioverlay.membership_route(
        state, scenario_frame, event_storage.membership_events[:])
    input_frame := uioverlay.context_menu_route(
        state, popup_frame, event_storage.context_menu_events[:],
        ctx.input_runtime != nil && card(ctx.input_runtime^.mouse_captured) > 0)
    geometry := ui.prepare_ui_geometry(state, input_frame, frame_dt)
    ui.prepare_ui_static_interaction(state, input_frame, geometry.pointer_capture)
    viewzoom.world_zoom_update_frame(state, frame_dt, input_frame)
    if state^.ui_runtime.context_menu.focus_changed {
        ui.ui_apply_semantic_focus(&state^.ui_runtime,
            input_frame, uiterminal.is_terminal_selected(state))
        state^.ui_runtime.context_menu.focus_changed = false
    }
    return input_frame, geometry
}

// prepare_sdl_frame advances UI, presentation, simulation, and display caches.
prepare_sdl_frame :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context,
    clock: ^native.Sdl_Frame_Clock,
    device_frame: input.Input_Frame,
    prepared: ^Frame_Draw_Preparation) {
    prepared^ = {}
    frame_dt := native.sdl_frame_clock_step(clock)
    service_sdl_frame_runtime(state, ctx, frame_dt, device_frame.sample_time_seconds)
    inspectionview.inspection_view_update(state, frame_dt)
    popup_event_storage: ^Sdl_Ui_Input_Storage =
        new(Sdl_Ui_Input_Storage, context.temp_allocator)
    input_frame, ui_geometry := prepare_sdl_ui_input(
        state, ctx, device_frame, frame_dt, popup_event_storage)
    routed_event_storage: []input.Input_Event =
        make([]input.Input_Event, input.INPUT_EVENT_CAPACITY, context.temp_allocator)
    routed_frame := route_ui_keyboard_frame(state, input_frame, routed_event_storage[:])
    prepare_sdl_frame_owners(state, ctx, Sdl_Frame_Update{
        frame_dt = frame_dt,
        input_frame = input_frame,
        routed_frame = routed_frame,
        ui_geometry = ui_geometry,
    }, prepared)
    sync_sdl_text_input_target(
        state, ctx.platform, ctx.input_runtime, input_frame,
        prepared^.terminal_frame)
    prepared^.increased_contrast = uitheme.increased_contrast(
        state^.ui_runtime.preferences.values.interface.increased_contrast,
        state^.ui_runtime.platform_increased_contrast)
}

// Prepare magnifier geometry from the current pointer and admitted window metrics.
prepare_sdl_frame_magnifier :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context,
    update: Sdl_Frame_Update,
    terminal_frame: uiterminal.Terminal_Prepared_Frame) ->
        viewmodel.Ui_Magnifier_Presentation {
    preferences := state^.ui_runtime.preferences.values.interface
    target := sdl_frame_resolve_text_input_target(
        state, update.input_frame.window_focused, terminal_frame)
    return viewmagnifier.magnifier_prepare(&state^.ui_runtime.magnifier, {
        enabled = preferences.show_magnifier,
        input_lock = preferences.magnifier_input_lock,
        caret_anchor = target.area,
        caret_clip = target.clip_bounds,
        caret_valid = target.kind != .None,
        window_focused = update.input_frame.window_focused,
        reduce_motion = preferences.reduce_motion ||
            state^.ui_runtime.platform_reduce_motion,
        pointer = {
            update.input_frame.mouse_position.x,
            update.input_frame.mouse_position.y,
        },
        width = f32(ctx.platform^.metrics.logical_width),
        height = f32(ctx.platform^.metrics.logical_height),
        delta_seconds = update.frame_dt,
    })
}

// prepare_sdl_frame_owners updates UI, services, simulation, and accessibility in frame order.
prepare_sdl_frame_owners :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context,
    update: Sdl_Frame_Update,
    prepared: ^Frame_Draw_Preparation) {
    prepare_sdl_interactive_frame_services(state, ctx, update, prepared)
    if state^.simulation_executor != nil {
        service_frame_user_data(state, ctx.platform)
    }

    libraryservice.service_library_search(state, ctx.content_service, update.frame_dt)
    service_exercise_queries(state)
    terminal_frame := terminalservice.terminal_service_update(
        state, ctx.input_runtime, update.routed_frame)
    apply_sdl_cursor(state, ctx.platform)
    prepare_sdl_simulation_frame(
        state, ctx, update.frame_dt, update.ui_geometry.compile_dynview)
    prepared^.layout_interaction = prepare_sdl_layout_and_effects(
        state, ctx, update, terminal_frame)
    execute_context_menu_command(state, ctx.input_runtime)
    uiaccessibility.finish_accessibility_actions(
        state^.ui_runtime.semantic_focus, ctx.platform)
    finish_sdl_frame_observations(
        state, ctx, update.routed_frame.sample_time_seconds)
    prepared^.terminal_frame = terminal_frame
    prepared^.splitters = update.ui_geometry.splitters
    prepared^.magnifier = prepare_sdl_frame_magnifier(
        state, ctx, update, terminal_frame)
}

// Prepare accessible controls and service UI-owned input before simulation work.
prepare_sdl_interactive_frame_services :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context,
    update: Sdl_Frame_Update,
    prepared: ^Frame_Draw_Preparation) {
    uiaccessibility.drain_accessibility_actions(
        state^.ui_runtime.semantic_focus, ctx.platform, native.sdl_time_ticks())
    when core.SCENARIOS_ENABLED {
        if ctx.scenario_runtime != nil {
            viewscenario.scenario_reorder_drain(ctx.scenario_runtime)
        }
    }
    mcp_request :=
        prepare_sdl_mcp_builder_pointer(state, ctx)
    ui.prepare_ui_controls(
        state, update.routed_frame, update.ui_geometry.splitters,
        mcp_request.pointer.active ? &mcp_request.pointer : nil,
        &prepared^.controls)
    finish_sdl_mcp_builder_pointer(
        ctx, mcp_request.sample, mcp_request.request_present,
        prepared^.controls.builder.mcp_pointer_consumed)
    builder_submit_ui_command(state, prepared^.controls.builder.command)
    builder_submit_ui_placement(state, prepared^.controls.builder.placement)
    uilibrary.library_collection_note_service(state, update.frame_dt)
}

// Borrow one eligible MCP Builder pointer sample for this display frame.
prepare_sdl_mcp_builder_pointer :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context) -> Sdl_Mcp_Builder_Pointer {
    result: Sdl_Mcp_Builder_Pointer
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp == nil {
            return result
        }
        taken: bool
        result.sample, taken = viewdebugmcp.owner_take_builder_pointer(
            ctx.debug_mcp, state)
        if !taken && result.sample.request_id == 0 {
            return result
        }
        if taken {
            result.pointer.active = true
            result.pointer.board_position = {
                result.sample.board_x,
                result.sample.board_y,
            }
            result.pointer.action = builder_mcp_pointer_action(
                result.sample.action)
        }
        result.request_present = result.sample.request_id != 0
        return result
    }
    return result
}

// Translate the fixed protocol pointer action into the surface-local action.
builder_mcp_pointer_action :: proc(
    action: debugmcpprotocol.Builder_Pointer_Action) ->
        builderui.Builder_Mcp_Pointer_Action {
    switch action {
    case .Hover:
        return .Hover
    case .Press:
        return .Press
    case .Hold:
        return .Hold
    case .Release:
        return .Release
    case .Cancel:
        return .Cancel
    case .Click, .Drag:
        return .Cancel
    }
    return .Cancel
}

// Publish the frame-consumption outcome back through the MCP reply slot.
finish_sdl_mcp_builder_pointer :: proc(
    ctx: Window_Frame_Context,
    sample: viewdebugmcp.Builder_Pointer_Sample,
    request_present: bool,
    consumed: bool) {
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp != nil && request_present {
            viewdebugmcp.owner_finish_builder_pointer(
                ctx.debug_mcp, sample, consumed)
        }
    }
}

// Submit a released Builder placement and retain its authoritative admission result.
builder_submit_ui_placement :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Placement_Request) {
    if !request.active {
        return
    }
    if request.kind == .Point {
        builder_submit_point_placement(state, request)
    } else if request.kind == .Line {
        builder_submit_line_placement(state, request)
    } else {
        _ = builder_submit_circle_placement(
            state, request.anchor_position, request.position,
            request.color, request.brush_size)
    }
}

// Submit a point placement and publish its typed admission result.
builder_submit_point_placement :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Placement_Request) {
    admitted := julia.builder_enqueue_point(
        state, request.position, request.color, request.brush_size)
    builderui.builder_placement_result(
        &state^.builder, admitted.point,
        builder_placement_status(admitted.status, .Point))
}

// Submit a line placement and publish its typed admission result.
builder_submit_line_placement :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Placement_Request) {
    admitted := julia.builder_enqueue_line(
        state, request.anchor_position, request.position,
        request.color, request.brush_size)
    builderui.builder_line_placement_result(
        &state^.builder, admitted.line,
        builder_placement_status(admitted.status, .Line))
}

// Submit a released Circle placement through the display-owned native scheduler.
builder_submit_circle_placement :: proc(
    state: ^core.Euclid_General_State,
    center, requested_point: geometry.Vector3,
    initial_color: corecolor.Color_RGBA8,
    brush_size: f32) -> julia.Builder_Circle_Enqueue_Result {
    admitted := julia.builder_enqueue_circle(
        state, center, requested_point, initial_color, brush_size)
    builderui.builder_circle_placement_result(
        &state^.builder, admitted.circle,
        builder_placement_status(admitted.status, .Circle))
    return admitted
}

// Translate scheduler admission into the placement feedback vocabulary.
builder_placement_status :: proc(
    status: julia.Builder_Status,
    kind: builderui.Builder_Placement_Kind) -> buildermodel.Placement_Status {
    if status == .Ok {
        if kind == .Line {
            return .Line_Queued
        }
        if kind == .Circle {
            return .Circle_Queued
        }
        return .Point_Queued
    }
    if status == .Queue_Full {
        return .Queue_Full
    }
    if kind == .Line && status == .Line_Capacity_Full {
        return .Line_Capacity_Full
    }
    if kind == .Circle && status == .Circle_Capacity_Full {
        return .Circle_Capacity_Full
    }
    if kind == .Point && status == .Point_Capacity_Full {
        return .Point_Capacity_Full
    }
    return .Failed
}

// Submit one Builder UI command through the display-owned native scheduler.
builder_submit_ui_command :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request) {
    if request.kind == .None {
        return
    }
    identity: buildermodel.Command_Identity
    status := builder_enqueue_ui_command(state, request, &identity)
    builder_finish_ui_command(state, request, identity, status)
}

// Enqueue the selected typed command through the display-owned scheduler.
builder_enqueue_ui_command :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request,
    identity: ^buildermodel.Command_Identity) -> julia.Builder_Status {
    status := julia.Builder_Status.Invalid_State
    switch request.kind {
    case .Edit_Style:
        _, status = julia.builder_enqueue_style(
            state, request.point, request.style)
    case .Hide_Point:
        _, status = julia.builder_enqueue_hide(state, request.point)
    case .Show_Point:
        _, status = julia.builder_enqueue_show(state, request.point)
    case .Edit_Line_Style:
        _, status = julia.builder_enqueue_line_style(
            state, request.line, request.style)
    case .Hide_Line:
        _, status = julia.builder_enqueue_line_hide(state, request.line)
    case .Show_Line:
        _, status = julia.builder_enqueue_line_show(state, request.line)
    case .Edit_Circle_Style:
        _, status = julia.builder_enqueue_circle_style(
            state, request.circle, request.style)
    case .Hide_Circle:
        _, status = julia.builder_enqueue_circle_hide(state, request.circle)
    case .Show_Circle:
        _, status = julia.builder_enqueue_circle_show(state, request.circle)
    case .Move_Point:
        identity^, status = julia.builder_enqueue_move(
            state, request.point, request.position)
    case .Move_Line_Endpoint:
        identity^, status = builder_enqueue_ui_line_endpoint_move(state, request)
    case .Move_Line:
        identity^, status = builder_enqueue_ui_line_move(state, request)
    case .Move_Circle, .Resize_Circle:
        identity^, status = builder_enqueue_ui_circle_move(state, request)
    case .None:
        return status
    }
    return status
}

// Route a selected-circle handle edit to the bounded native FIFO.
builder_enqueue_ui_circle_move :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request) -> (
        buildermodel.Command_Identity, julia.Builder_Status) {
    kind := buildermodel.Circle_Drag_Kind.Center
    if request.kind == .Resize_Circle {
        kind = .Radius
    }
    moved := julia.builder_enqueue_circle_move(
        state, request.circle, kind, request.position, request.radius)
    return moved.command, moved.status
}

// Route a line geometry edit to the scheduler's matching admission path.
builder_enqueue_ui_line_move :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request) -> (
        buildermodel.Command_Identity, julia.Builder_Status) {
    moved := julia.builder_enqueue_line_move(
        state, request.line, request.position)
    return moved.command, moved.status
}

// Route an endpoint edit to the scheduler's constrained admission path.
builder_enqueue_ui_line_endpoint_move :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request) -> (
        buildermodel.Command_Identity, julia.Builder_Status) {
    moved := julia.builder_enqueue_line_endpoint_move(
        state, request.line, request.endpoint, request.position)
    return moved.command, moved.status
}

// Publish command admission and update its matching interaction state.
builder_finish_ui_command :: proc(
    state: ^core.Euclid_General_State,
    request: builderui.Builder_Command_Request,
    identity: buildermodel.Command_Identity,
    status: julia.Builder_Status) {
    admitted := status == .Ok
    if request.kind == .Move_Point {
        builderui.builder_move_command_result(
            &state^.builder, request, identity, admitted)
    }
    builderui.builder_command_result(state, request, admitted)
    builder_update_command_status(&state^.builder, status, request.kind)
}

// Surface the scheduler's admission result in the Builder status control.
builder_update_command_status :: proc(
    builder: ^buildermodel.Runtime, status: julia.Builder_Status,
    kind: builderui.Builder_Command_Kind) {
    if status == .Ok {
        builder^.placement_status = .Point_Queued
        if kind == .Edit_Line_Style || kind == .Hide_Line ||
            kind == .Show_Line || kind == .Move_Line_Endpoint ||
            kind == .Move_Line {
            builder^.placement_status = .Line_Queued
        } else if kind == .Edit_Circle_Style || kind == .Hide_Circle ||
            kind == .Show_Circle || kind == .Move_Circle ||
            kind == .Resize_Circle {
            builder^.placement_status = .Circle_Queued
        }
    } else if status == .Line_Capacity_Full {
        builder^.placement_status = .Line_Capacity_Full
    } else if status == .Queue_Full {
        builder^.placement_status = .Queue_Full
    } else if status == .Point_Capacity_Full {
        builder^.placement_status = .Point_Capacity_Full
    } else if status == .Circle_Capacity_Full {
        builder^.placement_status = .Circle_Capacity_Full
    } else {
        builder^.placement_status = .Failed
    }
}

// Publish current Terminal/accessibility observations before scenario waits.
finish_sdl_frame_observations :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    sample_time_seconds: f64) {
    terminalview.terminal_highlight_observe_live(
        &state^.terminal, sample_time_seconds)
    uiaccessibility.publish_accessibility_controls(
        state^.ui_runtime.semantic_focus, ctx.platform)
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp != nil {
            viewdebugmcp.owner_publish_snapshot(ctx.debug_mcp, state,
                ctx.presentation_unavailable, true,
                storage.tlsf_owner_diagnostics(&ctx.platform^.accessibility.memory))
        }
    }
    service_scenario_before_present(ctx)
}

// Give both SQLite borrowers a fair admission turn before Terminal input is handled.
service_frame_user_data :: proc(
    state: ^core.Euclid_General_State, platform: ^native.Sdl_Platform) {
    persist_history := state^.ui_runtime.preferences.values.terminal.persist_history
    if terminalview.history_runtime_set_persistence(
        &state^.terminal_history_runtime, persist_history) {
        terminalview.terminal_history_navigation_invalidate(&state^.terminal)
    }
    pool := &state^.simulation_executor^.pool
    history_ready := terminalview.history_runtime_has_work(
        &state^.terminal_history_runtime)
    service_sharing_file_dialog(state, platform)
    viewsharing.exchange_runtime_service(
        state, pool, frame_exchange_animation_installed, rawptr(state),
        history_ready)
    settings_ready := viewpreferences.settings_save_ready(state)
    terminalview.history_runtime_service(
        &state^.terminal_history_runtime, &state^.user_data_admission,
        pool, settings_ready)
    if uisettings.settings_history_delete_observe_completion(
        &state^.ui_runtime.settings_panel,
        state^.terminal_history_runtime.clear_completion_serial,
        state^.terminal_history_runtime.last_clear_result.outcome == .Cleared) {
        _ = terminalview.terminal_history_navigation_clear(&state^.terminal)
    }
    viewpreferences.settings_save_service(state, pool, history_ready)
    service_user_exercise_operations(state)
    exercise_link.exercise_link_service(state)
}

// Route one UI-requested collection dialog and publish its result on the display owner.
service_sharing_file_dialog :: proc(
    state: ^core.Euclid_General_State, platform: ^native.Sdl_Platform) {
    if state == nil || platform == nil {
        return
    }
    sharing := &state^.ui_runtime.sharing
    service_sharing_dialog_start(platform, sharing)
    if sharing.exchange_dialog_intent == .None {
        return
    }
    result := native.sdl_file_dialog_poll(&platform^.collection_dialog)
    if result.kind == .Pending || result.kind == .Idle {
        return
    }
    intent := sharing.exchange_dialog_intent
    sharing.exchange_dialog_intent = .None
    if result.kind == .Cancelled {
        return
    }
    if result.kind == .Failed {
        sharing.exchange_error = .Write if intent == .Export else .Read
        log.error("collection_file_dialog_failed")
        return
    }
    service_sharing_dialog_choice(state, intent, result)
}

// Start an accepted native file dialog once, recording failure on the display owner.
service_sharing_dialog_start :: proc(
    platform: ^native.Sdl_Platform,
    sharing: ^viewmodel.Ui_Sharing_State) {
    if sharing.exchange_dialog_request == .None ||
        sharing.exchange_dialog_intent != .None {
        return
    }
    request := sharing.exchange_dialog_request
    start := native.Sdl_File_Dialog_Start_Result.Native_Failure
    if request == .Export {
        start = native.sdl_file_dialog_start_save(
            &platform^.collection_dialog, platform^.window,
            native.SDL_COLLECTIONS_DEFAULT_FILENAME)
    } else {
        start = native.sdl_file_dialog_start_open(
            &platform^.collection_dialog, platform^.window, "")
    }
    sharing.exchange_dialog_request = .None
    if start == .Started {
        sharing.exchange_dialog_intent = request
        sharing.exchange_error = .None
        return
    }
    sharing.exchange_error = .Write if request == .Export else .Read
    log.errorf("collection_file_dialog_start_failed result=%v", start)
}

// Dispatch a chosen path through the existing bounded exchange runtime.
service_sharing_dialog_choice :: proc(
    state: ^core.Euclid_General_State,
    intent: viewmodel.Ui_Sharing_Dialog_Kind,
    result: native.Sdl_File_Dialog_Result) {
    sharing := &state^.ui_runtime.sharing
    result_path := result.path
    path := string(result_path[:result.path_length])
    request := sharingmodel.Exchange_Request_Result.Invalid_Request
    if intent == .Export {
        request = viewsharing.exchange_runtime_request_export(
            state, sharing.export_selected_ids[:sharing.export_selected_count], path)
    } else {
        request = viewsharing.exchange_runtime_request_import(state, path)
        sharing.import_selection_initialized = false
    }
    if request != .Started {
        sharing.exchange_error = .Write if intent == .Export else .Read
        log.errorf("collection_exchange_request_failed result=%v", request)
        return
    }
    sharing.exchange_last_action = intent
    sharing.exchange_error = .None
}

// Resolve imported animation IDs against the active display-owned Julia catalogue.
frame_exchange_animation_installed :: proc(
    animation_id: uuid.Identifier, user_data: rawptr) -> bool {
    state := cast(^core.Euclid_General_State)user_data
    return state != nil &&
        julia.find_animation_by_stable_id(state, animation_id) != nil
}

// sync_sdl_text_input_target publishes the focused editable owner and native caret area.
sync_sdl_text_input_target :: proc(
    state: ^core.Euclid_General_State, platform: ^native.Sdl_Platform,
    runtime: ^input.Input_Runtime, frame: input.Input_Frame,
    terminal_frame: uiterminal.Terminal_Prepared_Frame) {
    if state == nil || platform == nil || runtime == nil {
        return
    }
    target := sdl_frame_resolve_text_input_target(
        state, frame.window_focused, terminal_frame)
    sdl_frame_retire_preedit(state, target)
    if input.input_runtime_set_text_target(runtime, target.kind, target.id) {
        native.sdl_platform_sync_text_input(platform, false)
    }
    native.sdl_platform_sync_text_input(platform, target.kind != .None)
    if target.kind != .None {
        native.sdl_platform_set_text_input_area(platform, {
            x = i32(target.area.x),
            y = i32(target.area.y),
            w = max(i32(1), i32(target.area.width)),
            h = max(i32(1), i32(target.area.height)),
        }, 0)
    }
}

// Retire hidden, blurred, or leased editor compositions before the next input drain.
sdl_frame_retire_preedit :: proc(
    state: ^core.Euclid_General_State, target: Sdl_Text_Input_Target) {
    ui := &state^.ui_runtime
    if target.kind != .Terminal {
        termhist.termhist_clear_preedit(state^.terminal.history)
        termhist.termhist_clear_preedit(&state^.terminal.history_explorer.query_editor)
    }
    if target.kind != .Input_Box || target.id != uilibrary.LIBRARY_SEARCH_INPUT_ID {
        uiwidgets.input_box_clear_preedit(&ui.library.search.input)
    }
    if target.kind != .Input_Box || target.id != uilibrary.TREE_ENTRY_NAME_INPUT_ID {
        uiwidgets.input_box_clear_preedit(&ui.library.entry_name.input)
    }
    if target.kind != .Input_Box ||
        target.id != uianimation.ANIMATION_EDIT_NAME_INPUT_ID {
        uiwidgets.input_box_clear_preedit(&ui.library.placement_edit.name_input)
    }
    if target.kind != .Input_Box || target.id != uigif.GIF_PATH_INPUT_BOX_ID {
        uiwidgets.input_box_clear_preedit(&ui.gif_path_input)
    }
    if target.kind != .Input_Box || target.id != uisharing.PNG_PATH_INPUT_ID {
        uiwidgets.input_box_clear_preedit(&ui.png_path_input)
    }
    if target.kind != .Input_Box ||
        target.id != viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        uiwidgets.input_box_clear_preedit(&ui.library.collection_note.input)
    }
}

// sdl_frame_resolve_text_input_target selects an eligible focused edit surface.
sdl_frame_resolve_text_input_target :: proc(
    state: ^core.Euclid_General_State, window_focused: bool,
    terminal_frame: uiterminal.Terminal_Prepared_Frame) -> Sdl_Text_Input_Target {
    if !window_focused {
        return {}
    }
    target := state^.ui_runtime.input.interaction_frame.effective_focus
    if target.kind == .Terminal && terminal_frame.available &&
        state^.terminal.history != nil {
        return {
            kind = .Terminal,
            id = target.id,
            area = terminal_frame.editable_geometry.caret,
            clip_bounds = terminal_frame.editable_geometry.control.clip_bounds,
        }
    }
    if target.kind == .Input_Box {
        return sdl_frame_input_box_caret_target(state, target.id)
    }
    return {}
}

// Resolve the focused mutable semantic input node and its prepared caret clip.
sdl_frame_input_box_caret_target :: proc(
    state: ^core.Euclid_General_State,
    target_id: int) -> Sdl_Text_Input_Target {
    if target_id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID &&
        (!state^.ui_runtime.library.placement_edit.active ||
         state^.ui_runtime.sharing.edit_admission_blocked ||
         state^.ui_runtime.sharing.collection_edit_locked) {
        return {}
    }
    if target_id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID &&
        (!state^.ui_runtime.library.collection_note.editing ||
         state^.ui_runtime.sharing.edit_admission_blocked ||
         state^.ui_runtime.sharing.collection_edit_locked) {
        return {}
    }
    snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    if snapshot == nil {
        return {}
    }
    focus := state^.ui_runtime.input.interaction_frame.effective_focus
    if focus.kind != .Input_Box || focus.id != target_id {
        return {}
    }
    semantic_id := state^.ui_runtime.semantic_focus^.logical_focus
    if !sdl_frame_placement_edit_focus_is_current(state, target_id, semantic_id) {
        return {}
    }
    for node in snapshot^.nodes[:snapshot^.node_count] {
        if node.id == semantic_id && node.role == .Input &&
            .Visible in node.states && .Enabled in node.states &&
            .Read_Only not_in node.states {
            return {
                kind = .Input_Box,
                id = target_id,
                area = node.text_input_area,
                clip_bounds = node.clip_bounds,
            }
        }
    }
    return {}
}

// Do not reuse a native text area from an older placement editor.
sdl_frame_placement_edit_focus_is_current :: proc(
    state: ^core.Euclid_General_State, id: int,
    semantic_id: viewmodel.Ui_Node_Id) -> bool {
    library := &state^.ui_runtime.library
    if id == uilibrary.TREE_ENTRY_NAME_INPUT_ID {
        return semantic_id.domain == .Library_Action &&
            semantic_id.local_id == uilibrary.TREE_ENTRY_NAME_INPUT &&
            semantic_id.stable_id == library^.entry_name.entry_id &&
            library^.entry_name.active
    }
    if id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID {
        return semantic_id.domain == .Animation_Control &&
            semantic_id.stable_id == library^.placement_edit.entry_id &&
            semantic_id.generation == library^.placement_edit_serial
    }
    if id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        return semantic_id.domain == .Presentation &&
            semantic_id.stable_id == library^.collection_note.identity.entry_id &&
            semantic_id.generation == library^.collection_note.request_id
    }
    return true
}

// prepare_sdl_layout_and_effects resolves UI layout, then advances presentation
// effects against that frame's Presentation viewport.
prepare_sdl_layout_and_effects :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    update: Sdl_Frame_Update,
    terminal_frame: uiterminal.Terminal_Prepared_Frame) ->
        ui.Ui_Layout_Interaction_Preparation {
    layout_interaction := ui.prepare_and_finish_ui_layout(
        state, update.routed_frame, terminal_frame)
    update_sdl_presentation_effects(
        state, ctx, update.frame_dt, layout_interaction.presentation, terminal_frame)
    return layout_interaction
}

// update_sdl_presentation_effects advances the display-owned transition lifecycle.
update_sdl_presentation_effects :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    delta_seconds: f32,
    presentation: uipresentation.Presentation_Preparation,
    terminal: uiterminal.Terminal_Prepared_Frame) {
    viewpresentation.presentation_effects_update(
        state, ctx.presentation, delta_seconds, {
            presentation = presentation,
            terminal = terminal,
            visual_signature = presentation_visual_signature(state, ctx.platform),
        })
}

// presentation_visual_signature invalidates effects after font or scale changes.
presentation_visual_signature :: proc(
    state: ^core.Euclid_General_State,
    platform: ^native.Sdl_Platform) -> u64 {
    if state == nil || platform == nil {
        return 0
    }
    signature := u64(platform^.scene_width)*0x9e3779b185ebca87 +
        u64(platform^.scene_height)*0xc2b2ae3d27d4eb4f +
        u64(platform^.metrics.logical_width)*0x165667b19e3779f9 +
        u64(platform^.metrics.logical_height)
    for entry in state^.font_cache.entries {
        signature = signature*0x100000001b3 + entry.generation
    }
    return signature
}

// Step simulation, update drawing audio, and join caches before layout interaction.
prepare_sdl_simulation_frame :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    frame_dt: f32, compile_dynview: bool) {
    gif_extents := frame_gif_capture_extents(state, ctx.platform)
    alpha := viewsimulation.accumulate_and_update_systems(state, frame_dt, gif_extents)
    native.sdl_chalk_audio_update(ctx.chalk_audio, &state^.chalk_audio,
        state^.user_drawing_sound_enabled,
        state^.ui_runtime.playback.simulation_paused ||
            state^.ui_runtime.playback.construction_paused ||
            state^.ui_runtime.playback.animation_policy_paused,
        frame_dt)
    viewsimulation.run_parallel_frame_preparation_after_ui(state, alpha, compile_dynview)
}

// Encode all shape and tool shadow coverage through the finite board receivers.
encode_sdl_world_shadows :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    encoder: ^native.Draw_Encoder) {
    shadow_encoder: native.Draw_Encoder
    ready := native.draw_encoder_begin(&shadow_encoder,
        ctx.draw_runtime^.shadow_storage, encoder^.logical_extent,
        encoder^.physical_extent)
    assert(ready)
    world.draw_encoded_cached_shadow_pass(state, &shadow_encoder)
    world.draw_encoded_cached_tool_shadow_pass(state, &shadow_encoder)
    receivers := world.shadow_receiver_geometry(state^.draw_surface, state^.iso_scale)
    world.shadow_submit_receivers(encoder, &shadow_encoder, receivers)
}

// encode_sdl_world_geometry encodes the clipped world draw stream. Screen shake
// offsets the projection origin only for this encode; recordings stay steady.
encode_sdl_world_geometry :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    encoder: ^native.Draw_Encoder) {
    shake_enabled :=
        state^.gif_capture_status.gif_capture_phase != .Recording &&
        !viewpresentation.presentation_reduced_motion_enabled(state)
    base_origin := projection.screenshake_apply_origin(
        &state^.iso_scale, shake_enabled)
    defer projection.screenshake_restore_origin(&state^.iso_scale, base_origin)
    builderui.builder_prepare_frame_draw_cache(state)
    _ = native.draw_encoder_push_scissor(
        encoder, state^.ui_runtime.layout.ui_regions.world_rect)
    world.prepare_formation_targets(&state^.particle_system, state, encoder)
    world.draw_encoded_drawing_surface(state, encoder)
    if state^.ui_runtime.playback.completion_initial {
        world.encode_low_particles(&state^.particle_system, state, encoder,
            ctx.draw_runtime^.dust_atlas.handle)
        _ = native.draw_encoder_pop_scissor(encoder)
        return
    }
    world.draw_encoded_cached_basic_pass(state, encoder, false)
    builderui.draw_world_waiting_marker(state, encoder)
    world.encode_low_particles(&state^.particle_system, state, encoder,
        ctx.draw_runtime^.dust_atlas.handle)
    encode_sdl_world_shadows(state, ctx, encoder)
    world.draw_encoded_shapes_high_merged_cached(state, encoder)
    world.encode_mid_particles(&state^.particle_system, state, encoder,
        ctx.draw_runtime^.dust_atlas.handle)
    world.encode_formation_particles(&state^.particle_system, state, encoder,
        ctx.draw_runtime^.dust_atlas.handle)
    builderui.draw_world_marker(state, encoder)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// encode_sdl_ui_geometry encodes panel geometry and deferred text.
encode_sdl_ui_geometry :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    encoder: ^native.Draw_Encoder,
    prepared: ^Frame_Draw_Preparation) {
    effects: uipresentation.Presentation_Effects_Draw_Params = {
        monochrome = state^.ui_runtime.preferences.values.animation.monochrome,
        effective_contrast = prepared^.increased_contrast,
    }
    if ctx.presentation != nil {
        effects.dust = &ctx.presentation^.dust
    }
    if ctx.draw_runtime != nil {
        effects.dust_atlas = ctx.draw_runtime^.dust_atlas.handle
    }
    view_content: ui.Ui_View_Content_Draw = {
        terminal = prepared^.terminal_frame,
        presentation = prepared^.layout_interaction.presentation,
        effects = effects,
        builder = prepared^.controls.builder,
        ui_icon_atlas = ctx.draw_runtime^.ui_icon_atlas,
    }
    encode_sdl_ui_panel_geometry(state, ctx, encoder, prepared)
    ui.draw_encoded_panel_text(state, encoder, &prepared^.controls)
    if uiterminal.is_terminal_selected(state) {
        terminalservice.terminal_graphics_set_draw_encoder(state, encoder)
        ui.draw_encoded_view_content(state, encoder, view_content)
        terminalservice.terminal_graphics_set_draw_encoder(state, nil)
    } else {
        ui.draw_encoded_view_content(state, encoder, view_content)
    }
    ui.draw_encoded_accordion_headers(state, encoder, &prepared^.controls)
    ui.draw_encoded_focus_outline(&state^.ui_runtime, encoder)
    draw_exercise_link_notice(state, encoder)
    uioverlay.draw_encoded_tooltip(state, encoder)
    uioverlay.draw_encoded_context_menu(state, encoder)
    uioverlay.draw_encoded_membership(state, encoder)
}

// Encode the window's panel geometry and controls in their shared frame order.
encode_sdl_ui_panel_geometry :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    encoder: ^native.Draw_Encoder, prepared: ^Frame_Draw_Preparation) {
    icon_atlas: native.Ui_Icon_Atlas
    if ctx.draw_runtime != nil {
        icon_atlas = ctx.draw_runtime^.ui_icon_atlas
    }
    ui.draw_encoded_panel_geometry(
        state, encoder, &prepared^.controls, icon_atlas)
    uianimation.draw_encoded_animation_controls(
        state, encoder, prepared^.controls.animation_controls,
        ctx.draw_runtime^.ui_icon_atlas)
    uisplitter.draw_encoded_splitters(encoder, prepared^.splitters)
}

// Keep link failure feedback visible even when the destination has no Terminal output.
draw_exercise_link_notice :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    generation := state^.ui_runtime.exercise_link_failure_generation
    if generation == 0 || state^.julia_runtime_service == nil ||
        generation != state^.julia_runtime_service.animation_generation {
        return
    }
    panel := state^.ui_runtime.layout.ui_regions.world_rect
    line_height := uitheme.ui_font_size(encoder^.ui_text_size_percent)
    bounds: geometry.Rectangle = {
        x = panel.x+8,
        y = max(panel.y, panel.y+panel.height-line_height-20),
        width = max(f32(0), panel.width-16),
        height = line_height+12,
    }
    _ = native.draw_encoder_push_scissor(encoder, bounds)
    _ = native.draw_encoder_rectangle(
        encoder, bounds, uitheme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, bounds, 1, uitheme.UI_BORDER_COLOR)
    viewtext.draw_encoded_colored_label(&state^.font_cache, encoder,
        viewmessages.shell_message(state, .Exercise_Link_Open_Failed),
        {bounds.x+8, bounds.y+6}, uitheme.draw_color(encoder, .Error_Text))
    _ = native.draw_encoder_pop_scissor(encoder)
}

// encode_sdl_geometry_frame builds and submits one bounded geometry frame.
encode_sdl_geometry_frame :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    prepared: ^Frame_Draw_Preparation) -> native.Sdl_Frame_Result {
    font.cache_frame_begin(&state^.font_cache)
    encoder: ^native.Draw_Encoder = new(native.Draw_Encoder, context.temp_allocator)
    _ = native.draw_encoder_begin(encoder, ctx.draw_runtime^.storage, {
        f32(ctx.platform^.metrics.logical_width),
        f32(ctx.platform^.metrics.logical_height),
    }, {ctx.platform^.scene_width, ctx.platform^.scene_height})
    uitheme.prepare_draw_colors(encoder, prepared^.increased_contrast,
        state^.ui_runtime.preferences.values.interface.text_size_percent)
    native.draw_encoder_enable_strokes(encoder, ctx.draw_runtime^.stroke_ready)
    native.draw_encoder_enable_dust_instancing(
        encoder, ctx.draw_runtime^.dust_ready)
    font.cache_ink_capture_begin(&state^.font_cache)
    encode_sdl_world_geometry(state, ctx, encoder)
    native.draw_encoder_seal_world(encoder)
    viewtelemetry.collect_particle_counts(&state^.telemetry.particle_counts,
        native.sdl_time_ticks(), {
            dust = state^.particle_system.last_render_low,
            trail = state^.particle_system.last_render_mid,
            ui_dust = ctx.presentation^.dust.live_count,
        })
    encode_sdl_ui_geometry(state, ctx, encoder, prepared)
    magnifier: native.Sdl_Magnifier_Presentation = {
        visible = prepared^.magnifier.visible,
        source_x = prepared^.magnifier.source.x,
        source_y = prepared^.magnifier.source.y,
        lens_x = prepared^.magnifier.lens_rect.x,
        lens_y = prepared^.magnifier.lens_rect.y,
        lens_width = prepared^.magnifier.lens_rect.width,
        lens_height = prepared^.magnifier.lens_rect.height,
        zoom = viewmagnifier.MAGNIFIER_ZOOM,
    }
    result := present_sdl_geometry_with_capture(state, ctx, encoder, magnifier)
    font.cache_frame_end(&state^.font_cache)
    return result
}

// Present visible geometry and fulfill PNG work before retiring its operation-scoped targets.
present_sdl_geometry_with_capture :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    encoder: ^native.Draw_Encoder,
    magnifier: native.Sdl_Magnifier_Presentation) -> native.Sdl_Frame_Result {
    ctx.platform.world_capture.requested =
        state.png_capture_status.phase == .Pending &&
        !capturemodel.gif_capture_locks_playback_rate(
            state.gif_capture_status.gif_capture_phase,
            state.gif_capture_status.save_gif_requested)
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp != nil {
            viewdebugmcp.capture_arm_world(
                ctx.debug_mcp, &ctx.platform.world_capture.requested)
        }
    }
    defer native.sdl_world_capture_release(ctx.platform)
    result := native.sdl_platform_present_draw(
        ctx.platform, ctx.draw_runtime, encoder,
        native.to_sdl_color(worldmodel.BACKGROUND_COLOR), magnifier)
    if result == .Presented {
        finish_png_capture_frame(state, ctx)
        // World targets are released by the deferred call above, so an MCP
        // capture must read them before this procedure returns.
        frame_service_mcp_capture(state, ctx, true)
    } else if result == .Failed && state.png_capture_status.phase == .Pending {
        state.png_capture_status.phase = .Error
        log.error("png_capture_frame_failed")
    }
    return result
}

// Return the physical top-left extent of the world pane in the scene target.
frame_world_capture_extent :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context) -> (int, int) {
    extents := frame_gif_capture_extents(state, ctx.platform)
    width := max(1,
        int(math.ceil(f64(state.ui_runtime.layout.ui_regions.world_rect.width) *
            f64(extents.render_width) / f64(extents.screen_width))))
    height := max(1,
        int(math.ceil(f64(state.ui_runtime.layout.ui_regions.world_rect.height) *
            f64(extents.render_height) / f64(extents.screen_height))))
    return width, height
}

// Fulfill one request at the presented-frame boundary using current physical world bounds.
finish_png_capture_frame :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context) {
    width, height := frame_world_capture_extent(state, ctx)
    viewcapture.png_capture_save(&state.png_capture_status,
        capturemodel.gif_capture_view(&state.gif_capture_status),
        width, height, ctx.framebuffer_operations)
}

// Finish an MCP capture against this presentation attempt; a presented frame is
// serviced while its operation-scoped world targets still exist.
frame_service_mcp_capture :: proc(
    state: ^core.Euclid_General_State,
    ctx: Window_Frame_Context, presented: bool) {
    when core.DEBUG_MCP_ENABLED {
        if ctx.debug_mcp != nil {
            world_width, world_height := frame_world_capture_extent(state, ctx)
            viewdebugmcp.capture_after_present(
                ctx.debug_mcp, state, ctx.framebuffer_operations,
                !presented, {world_width, world_height})
        }
    }
}

// Run one SDL geometry frame while later visual capabilities remain dormant.
run_sdl_geometry_frame :: proc(
    state: ^core.Euclid_General_State, ctx: Window_Frame_Context,
    clock: ^native.Sdl_Frame_Clock,
    input_frame: input.Input_Frame) -> native.Sdl_Frame_Result {
    evidence_profile.zone_begin(ctx.display_profile, "display_frame")
    if ctx.platform^.close_requested {
        finish_window_frame(state, ctx.display_profile, false)
        return .Unavailable
    }
    prepared: Frame_Draw_Preparation
    prepare_sdl_frame(state, ctx, clock, input_frame, &prepared)
    if ctx.presentation_unavailable {
        frame_service_mcp_capture(state, ctx, false)
        finish_window_frame(state, ctx.display_profile, false)
        return .Unavailable
    }
    result := encode_sdl_geometry_frame(state, ctx, &prepared)
    if result == .Failed {
        log.error("sdl_frame_present_failed")
        finish_window_frame(state, ctx.display_profile, false)
        return .Failed
    }
    presented := result == .Presented
    if presented {
        font.cache_ink_capture_publish(&state^.font_cache)
        viewtelemetry.publish_draw_frame_observation(state, ctx.draw_runtime)
        viewtelemetry.report_draw_frame_telemetry(state, ctx.draw_runtime)
        run_gif_capture_frame(state, ctx.framebuffer_operations)
        service_scenario_after_present(ctx)
    } else {
        frame_service_mcp_capture(state, ctx, false)
    }
    finish_window_frame(state, ctx.display_profile, presented)
    return result
}

// Abort protected GIF work before accepting a changed logical window extent.
apply_window_metrics :: proc(
    state: ^core.Euclid_General_State,
    metrics: viewmodel.Ui_Window_Metrics) -> bool {
    runtime := &state^.ui_runtime
    dimensions_changed := runtime^.layout.window != metrics
    protected := state^.gif_capture_status.gif_capture_phase == .Armed ||
        state^.gif_capture_status.gif_capture_phase == .Recording ||
        state^.gif_capture_status.gif_capture_phase == .Finalizing
    if dimensions_changed && protected {
        previous := state^.gif_capture_status.gif_capture_phase
        viewcapture.gif_capture_abort_session(&state^.gif_capture)
        state^.gif_capture_status.gif_capture_phase = .Error
        state^.gif_capture_status.gif_capture_frame_counter = 0
        viewcapture.set_gif_status_note(&state^.gif_capture_status,
            viewmessages.shell_message(state, .Gif_Cancelled_Window_Resize))
        viewcapture.record_gif_capture_transition(state, previous, .Error)
    }
    return ui.ui_apply_window_metrics(runtime, metrics)
}
