package ui

import capturemodel "../capture/model"

import view_font "../font"
import input "../input"
import core "../../core"
import geometry "../../core/geometry"
import viewmodel "model"
import viewmessages "../messages"
import uisemantics "semantics"
import uiwidgets "widgets"
import uisplitter "layout/splitter"
import uianimation "animation"
import uiaccordion "layout/accordion"
import uisettings "settings"
import uigif "gif"
import uisharing "sharing"
import uilibrary "library"
import uipresentation "presentation"
import uiregions "layout/regions"
import uiterminal "terminal"
import uioverlay "overlay"
import builderui "builder"

// Fixed frame-local control results prepared before services and rendering.
Ui_Control_Preparation :: struct {
    animation_controls: uianimation.Animation_Control_Preparation,
    accordion: uiaccordion.Accordion_Preparation,
    settings: uisettings.Settings_View_Preparation,
    sharing: uisharing.Sharing_Preparation,
    tree: uilibrary.Tree_List_Preparation,
    library_search: uilibrary.Library_Search_Preparation,
    builder: builderui.Builder_Surface_Preparation,
}

// Post-layout interaction results prepared after Dynview compilation completes.
Ui_Layout_Interaction_Preparation :: struct {
    presentation: uipresentation.Presentation_Preparation,
}

// Resolve static UI targets after authoritative panel geometry is available.
prepare_ui_static_interaction :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    capture: viewmodel.Ui_Press_Owner_State) {
    state.ui_runtime.sharing.png_path_available = state.png_capture_status.path_len > 0
    draft := &state^.ui_runtime.library.placement_edit
    if draft^.active {
        selected := state^.ui_runtime.playback.recording_placement_id
        if selected == {} {
            selected = state^.ui_runtime.library.tree.selected_item_id
        }
        if selected != draft^.entry_id {
            _ = uilibrary.library_collection_note_cancel_edit(state)
        }
    }
    header_layout: uianimation.Exercise_Header_Layout
    header_visible := state^.exercise_header.visible &&
        !state^.ui_runtime.playback.controls_hidden
    if header_visible {
        preferences := state^.ui_runtime.preferences.values.interface
        header_layout = uianimation.exercise_header_layout(
            geometry.Rectangle(state^.ui_runtime.layout.ui_regions.world_rect),
            string(state^.exercise_header.text[:state^.exercise_header.count]),
            state^.exercise_header.expanded,
            preferences.control_size_percent, preferences.text_size_percent)
    }
    controls := prepare_ui_animation_control_eligibility(
        state, header_layout, header_visible)
    _ = ui_route_interaction_frame(&state^.ui_runtime, {
        frame = frame,
        terminal_present = uiterminal.is_terminal_selected(state),
        builder_present = builderui.is_builder_selected(state),
        animation_controls = controls,
        capture = capture,
        capture_view = capturemodel.gif_capture_view(&state^.gif_capture_status),
    })
    if uiwidgets.input_frame_left_pressed(frame) && !capture.active {
        uisemantics.semantic_clear_pointer_focus(state^.ui_runtime.semantic_focus)
    }
}

// Resolve the shared world-control eligibility facts once per static frame.
prepare_ui_animation_control_eligibility :: proc(
    state: ^core.Euclid_General_State,
    header_layout: uianimation.Exercise_Header_Layout,
    header_visible: bool) -> Ui_Animation_Control_Eligibility {
    favorite := uianimation.animation_favorite_available(state)
    builder_present := builderui.is_builder_selected(state)
    return {
        favorite = favorite,
        edit_visible = uianimation.animation_edit_available(state),
        edit_active = state^.ui_runtime.library.placement_edit.active,
        membership = favorite && uioverlay.membership_available(state),
        inspection_view =
            uianimation.animation_inspection_view_status(state).visible,
        zoom = state^.ui_runtime.preferences.values.interface.enable_zoom &&
            !state^.ui_runtime.playback.controls_hidden &&
            state^.gif_capture_status.gif_capture_phase != .Recording,
        exercise_header_visible = header_visible,
        exercise_header = header_layout,
        exercise_header_scroll_dragging =
            state^.exercise_header.scroll_dragging,
        builder_present = builder_present,
        builder_save_visible =
            builder_present &&
            state^.builder.recording_phase == .Stopped &&
            state^.builder.stopped_take.shape_count > 0,
    }
}

// Return a frame copy containing only pointer fields routed to the accordion.
ui_accordion_input_frame :: proc(
    frame: input.Input_Frame,
    routed: viewmodel.Ui_Surface_Interaction) -> input.Input_Frame {
    if routed.pointer && routed.wheel {
        return input.input_frame_filter_pointer(frame, {
            .Screen_Position, .Motion, .Press_Edges, .Release_Edges, .Levels, .Wheel})
    }
    if routed.pointer {
        return input.input_frame_filter_pointer(frame, {
            .Screen_Position, .Motion, .Press_Edges, .Release_Edges, .Levels})
    }
    if routed.wheel {
        return input.input_frame_filter_pointer(frame, {.Screen_Position, .Wheel})
    }
    return input.input_frame_filter_pointer(frame, {.Screen_Position})
}

// Route pointer fields only while Builder owns the visible pointer target or capture.
ui_builder_input_frame :: proc(
    frame: input.Input_Frame,
    routed: viewmodel.Ui_Surface_Interaction) -> input.Input_Frame {
    fields: input.Input_Pointer_Fields = {.Screen_Position}
    if routed.pointer {
        fields += {.Motion, .Press_Edges, .Release_Edges, .Levels}
    }
    if routed.wheel {
        fields += {.Wheel}
    }
    return input.input_frame_filter_pointer(frame, fields)
}

// Return pointer input only when the animation overlay owns this frame.
ui_animation_control_input_frame :: proc(
    frame: input.Input_Frame,
    routed: viewmodel.Ui_Interaction_Frame) -> input.Input_Frame {
    target := routed.pointer_target
    header_scroll := target.kind == .Scrollbar &&
        target.id == uianimation.EXERCISE_HEADER_SCROLLBAR_ID
    if target.kind == .Control && uianimation.animation_control_id(target.id) {
        fields: input.Input_Pointer_Fields = {
            .Screen_Position, .Motion, .Press_Edges, .Release_Edges, .Levels,
        }
        if target.id == uianimation.EXERCISE_HEADER_PANEL_ID {
            fields += {.Wheel}
        }
        if target.id == uianimation.ANIMATION_ZOOM_SLIDER_ID {
            fields += {.Wheel}
        }
        return input.input_frame_filter_pointer(frame, fields)
    }
    if header_scroll {
        return input.input_frame_filter_pointer(frame, {
            .Screen_Position, .Motion, .Press_Edges, .Release_Edges, .Levels,
        })
    }
    return input.input_frame_filter_pointer(frame, {.Screen_Position})
}

// ui_input_box_keyboard_frame restores events only for the focused input owner.
ui_input_box_keyboard_frame :: proc(
    focus: viewmodel.Ui_Focus_Target,
    filtered, complete: input.Input_Frame,
    id: int) -> input.Input_Frame {
    result := filtered
    if focus.kind == .Input_Box && focus.id == id {
        result.events = complete.events
    }
    return result
}

// prepare_active_accordion_controls resolves controls for one selected section.
prepare_active_accordion_controls :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    routed: input.Input_Frame, content: geometry.Rectangle,
    result: ^Ui_Control_Preparation) {
    switch state^.ui_runtime.layout.active_accordion_section {
    case .View:
    case .Library:
        prepare_active_library_controls(state, frame, routed, content, result)
    case .Save_Gif:
        gif_frame := ui_input_box_keyboard_frame(
            state^.ui_runtime.input.interaction_frame.effective_focus,
            routed, frame, uigif.GIF_PATH_INPUT_BOX_ID)
        sharing_frame := ui_input_box_keyboard_frame(
            state.ui_runtime.input.interaction_frame.effective_focus,
            gif_frame, frame, uisharing.PNG_PATH_INPUT_ID)
        result.sharing = uisharing.prepare_sharing_view(state, content, sharing_frame)
    case .Settings:
        result^.settings = uisettings.prepare_settings_view(state, content, routed)
    }
}

// prepare_active_library_controls prepares search and its dependent tree panel.
prepare_active_library_controls :: proc(
    state: ^core.Euclid_General_State, frame, routed: input.Input_Frame,
    content: geometry.Rectangle, result: ^Ui_Control_Preparation) {
    search_frame := ui_input_box_keyboard_frame(
        state^.ui_runtime.input.interaction_frame.effective_focus,
        routed, frame, uilibrary.LIBRARY_SEARCH_INPUT_ID)
    result^.library_search = uilibrary.prepare_library_search(
        state, content, search_frame)
    tree_frame := ui_input_box_keyboard_frame(
        state^.ui_runtime.input.interaction_frame.effective_focus,
        routed, frame, uilibrary.TREE_ENTRY_NAME_INPUT_ID)
    uilibrary.prepare_tree_list_panel({
        label = viewmessages.shell_message(state, .Library_Tree_Accessible_Label),
        general_state = state,
        ji = state^.julia_interface,
        collections = &state^.preferences_runtime.collections_state,
        collections_revision = state^.preferences_runtime.collection_revision,
        ui_runtime = &state^.ui_runtime,
        list_panel = result^.library_search.layout.tree,
        mouse_input = tree_frame,
        scroll_y = &state^.ui_runtime.library.tree.scroll_y,
        font = view_font.cache_borrow(&state^.font_cache, .Regular),
        font_resolver = view_font.cache_terminal_resolver(&state^.font_cache),
        visibility = {
            search = &state^.ui_runtime.library.search,
        },
        reduce_motion = uiaccordion.ui_reduced_motion(
            state^.ui_runtime.preferences.values.interface.reduce_motion,
            state^.ui_runtime.platform_reduce_motion),
    }, &result^.tree)
    state^.ui_runtime.library.tree.panel = result^.library_search.layout.tree
    if result^.tree.cancel_geometry_capture {
        ui_release_geometry_capture(&state^.ui_runtime)
    }
}

// Resolve geometry-known controls and commit their actions before services run.
prepare_ui_controls :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    splitters: uisplitter.Splitter_Preparation,
    mcp_pointer: ^builderui.Builder_Mcp_Pointer_Sample,
    result: ^Ui_Control_Preparation) {
    uioverlay.membership_commands(state)
    uioverlay.membership_commit(state, frame.sample_time_seconds)
    _ = uisemantics.semantic_begin(state^.ui_runtime.semantic_focus)
    uioverlay.tooltip_frame_begin(&state^.ui_runtime.tooltip)
    uisplitter.register_splitter_semantics(state^.ui_runtime.semantic_focus, splitters)
    resolved_frame := ui_guard_library_entry_name_focus(state, frame)
    animation_frame := ui_animation_control_input_frame(
        resolved_frame, state^.ui_runtime.input.interaction_frame)
    routed_frame := ui_accordion_input_frame(
        resolved_frame, state^.ui_runtime.input.interaction_frame.accordion)
    result^.animation_controls = uianimation.prepare_animation_controls(
        state, animation_frame)
    accordion_panel := state^.ui_runtime.layout.ui_regions.accordion_rect
    result^.accordion = prepare_accordion_view(
        state, geometry.Rectangle(accordion_panel), routed_frame)
    child_frame := ui_clip_accordion_child_frame(&state^.ui_runtime, routed_frame)
    prepare_active_accordion_controls(state, resolved_frame, child_frame,
        geometry.Rectangle(result^.accordion.layout.content), result)
    builder_frame := ui_builder_input_frame(
        resolved_frame, state^.ui_runtime.input.interaction_frame.builder)
    result^.builder = builderui.prepare_builder_surface(
        state, builder_frame, mcp_pointer)
    prepare_outgoing_accordion_controls(state, result)
    finish_ui_control_preparation(state, resolved_frame)
}

// Reconcile dependent portrait regions and suppress tooltips under either active popup.
finish_ui_control_preparation :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame) {
    if state^.ui_runtime.layout.current_layout_mode == .Portrait {
        state^.ui_runtime.layout.ui_regions.text_rect = geometry.Rectangle(
            uiaccordion.accordion_content_rect(
                &state^.ui_runtime.layout, .View))
        state^.ui_runtime.layout.ui_regions.terminal_rect =
            uiregions.layout_terminal_rect(state^.ui_runtime.layout.ui_regions.text_rect)
    }
    uioverlay.tooltip_frame_resolve(&state^.ui_runtime.tooltip, {
        now_seconds = frame.sample_time_seconds,
        window_focused = frame.window_focused,
        suppressed = state^.gif_capture_status.gif_capture_phase == .Recording ||
            state^.ui_runtime.context_menu.active || state.ui_runtime.membership.active,
        dismiss = uioverlay.tooltip_escape_pressed(frame),
    })
}

// ui_guard_library_entry_name_focus rejects a blur whose pending name cannot be saved.
ui_guard_library_entry_name_focus :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) -> input.Input_Frame {
    runtime := &state^.ui_runtime
    draft := &runtime^.library.entry_name
    semantic := runtime^.semantic_focus
    if !draft^.active || semantic == nil {
        return frame
    }
    escape_frame, escaped := ui_library_entry_name_escape_frame(state, frame)
    if escaped {
        return escape_frame
    }
    if !ui_library_entry_name_blur_requested(state, frame, draft, semantic) {
        return frame
    }
    if !draft^.dirty {
        uilibrary.library_entry_name_cancel(state)
        return frame
    }
    if uilibrary.library_entry_name_flush(state, draft^.entry_id) {
        return frame
    }
    return ui_retain_library_entry_name_focus(state, frame)
}

// Filter Escape before pointer blur so cancel commits no partial text.
ui_library_entry_name_escape_frame :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) -> (input.Input_Frame, bool) {
    for event in frame.events {
        if event.kind == .Press && event.key == .Escape &&
            event.modifiers == {} {
            uilibrary.library_entry_name_cancel(state)
            filtered := frame
            filtered.events = frame.events[:0]
            return filtered, true
        }
    }
    return frame, false
}

// Detect external focus or pointer blur for one active Library name draft.
ui_library_entry_name_blur_requested :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    draft: ^viewmodel.Ui_Library_Entry_Name_Draft,
    semantic: ^viewmodel.Ui_Semantic_Focus_State) -> bool {
    editor_id: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = uilibrary.TREE_ENTRY_NAME_INPUT,
        stable_id = draft^.entry_id,
        generation = state^.julia_interface.content_generation,
    }
    pointer_pressed := uiwidgets.input_frame_left_pressed(frame)
    mouse := uiwidgets.input_frame_mouse_position(frame)
    pointer_inside := pointer_pressed &&
        geometry.rectangle_contains(draft^.rect, mouse) &&
        geometry.rectangle_contains(draft^.clip_rect, mouse)
    pointer_blur := pointer_pressed && !pointer_inside
    focus_blur := semantic^.logical_focus != editor_id && !pointer_inside
    return pointer_blur || focus_blur
}

// Keep a rejected dirty edit focused until its save can be admitted.
ui_retain_library_entry_name_focus :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame) -> input.Input_Frame {
    runtime := &state^.ui_runtime
    semantic := runtime^.semantic_focus
    draft := &runtime^.library.entry_name
    editor_id: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = uilibrary.TREE_ENTRY_NAME_INPUT,
        stable_id = draft^.entry_id,
        generation = state^.julia_interface.content_generation,
    }
    semantic^.logical_focus = editor_id
    semantic^.focus_origin = .Keyboard
    semantic^.last_region = .Accordion_Content
    semantic^.last_traversal_order =
        uilibrary.LIBRARY_ENTRY_NAME_INPUT_TRAVERSAL_ORDER
    semantic^.command_count = 0
    runtime^.input.interaction.logical_focus = {
        kind = .Input_Box,
        id = uilibrary.TREE_ENTRY_NAME_INPUT_ID,
    }
    runtime^.input.interaction_frame.logical_focus = {
        kind = .Input_Box,
        id = uilibrary.TREE_ENTRY_NAME_INPUT_ID,
    }
    runtime^.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uilibrary.TREE_ENTRY_NAME_INPUT_ID,
    }
    filtered := input.input_frame_filter_pointer(frame, {.Screen_Position})
    filtered.events = frame.events[:0]
    ui_apply_semantic_focus(runtime, filtered, uiterminal.is_terminal_selected(state))
    return filtered
}

// ui_accordion_child_owns_capture excludes header, splitter, and landscape View captures.
ui_accordion_child_owns_capture :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) -> bool {
    owner := runtime^.input.press_owner
    if uipresentation.ui_presentation_owns_capture(owner) {
        return runtime^.layout.current_layout_mode == .Portrait &&
            runtime^.layout.active_accordion_section == .View
    }
    #partial switch owner.kind {
    case .World_Pan:
        return false
    case .List_Item, .Input_Box, .Checkbox:
        return true
    case .Slider:
        return owner.id != uianimation.ANIMATION_ZOOM_SLIDER_ID
    case .Text_Button:
        return !uianimation.animation_control_id(owner.id) &&
            (owner.id < uiaccordion.ACCORDION_HEADER_ID_BASE ||
                owner.id >= uiaccordion.ACCORDION_HEADER_ID_BASE +
                    uiaccordion.ACCORDION_MAX_SECTION_COUNT)
    case .Scrollbar:
        if owner.id == uilibrary.UI_TREE_SCROLLBAR_ID || owner.id == 6102 {
            return true
        }
    }
    return false
}

// ui_clip_accordion_child_frame cancels released captures without activating hidden content.
ui_clip_accordion_child_frame :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    frame: input.Input_Frame) -> input.Input_Frame {
    clip := uiaccordion.accordion_content_clip(
        &runtime^.layout, runtime^.layout.active_accordion_section)
    if clip.width > 0 && clip.height > 0 &&
        geometry.rectangle_contains(clip, uiwidgets.input_frame_mouse_position(frame)) {
        return frame
    }
    if uiwidgets.input_frame_left_released(frame) && runtime^.input.press_owner.active &&
        ui_accordion_child_owns_capture(runtime) {
        ui_release_geometry_capture(runtime)
    }
    filtered := input.input_frame_filter_pointer(frame, {.Screen_Position})
    filtered.mouse_position = {
        x = -1,
        y = -1,
    }
    return filtered
}

// prepare_outgoing_accordion_controls borrows draw facts without actions or semantics.
prepare_outgoing_accordion_controls :: proc(
    state: ^core.Euclid_General_State, result: ^Ui_Control_Preparation) {
    if state^.ui_runtime.layout.active_accordion_section != .Library {
        state^.ui_runtime.library.motion = {}
    }
    sections := result^.accordion.sections
    for index in 0..<sections.count {
        section := sections.items[index].section
        if section == state^.ui_runtime.layout.active_accordion_section ||
            result^.accordion.layout.clips[int(section)].height <= 0 {
            continue
        }
        prepare_outgoing_accordion_section(
            state, section, result^.accordion.layout.contents[int(section)], result)
    }
}

// prepare_outgoing_accordion_section prepares visuals without interaction side effects.
prepare_outgoing_accordion_section :: proc(
    state: ^core.Euclid_General_State,
    section: viewmodel.Ui_Accordion_Section,
    content: geometry.Rectangle,
    result: ^Ui_Control_Preparation) {
    switch section {
    case .Settings:
        result^.settings = uisettings.prepare_settings_view(state, content, {}, false)
    case .Save_Gif:
        result.sharing = uisharing.prepare_sharing_view(state, content, {}, false)
    case .Library:
        result^.library_search =
            uilibrary.prepare_library_search_visual(state, content)
        uilibrary.prepare_tree_visual({
            general_state = state,
            ji = state^.julia_interface,
            collections = &state^.preferences_runtime.collections_state,
            collections_revision = state^.preferences_runtime.collection_revision,
            ui_runtime = &state^.ui_runtime,
            list_panel = result^.library_search.layout.tree,
            scroll_y = &state^.ui_runtime.library.tree.scroll_y,
            visibility = {
                search = &state^.ui_runtime.library.search,
            },
            reduce_motion = uiaccordion.ui_reduced_motion(
                state^.ui_runtime.preferences.values.interface.reduce_motion,
                state^.ui_runtime.platform_reduce_motion),
        }, &result^.tree)
    case .View:
    }
}

// Resolve a cancel return against the Library rows prepared for this frame.
ui_placement_edit_return_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) -> viewmodel.Ui_Node_Id {
    library := &runtime^.library
    entry_id := library^.placement_edit_return_focus
    board := library^.placement_edit_return_board
    if entry_id == {} || library^.placement_edit.active ||
        runtime^.layout.active_accordion_section != .Library ||
        library^.tree.visible_row_overflow {
        if board || entry_id != {} {
            library^.placement_edit_return_focus = {}
            return uisemantics.semantic_control_id(
                .Animation_Control, uianimation.ANIMATION_EDIT_BUTTON_ID)
        }
        return {}
    }
    for row in library^.tree.visible_rows[:library^.tree.visible_row_count] {
        if row.entry_id == entry_id {
            library^.placement_edit_return_focus = {}
            return {
                domain = .Animation_Tree,
                stable_id = entry_id,
            }
        }
    }
    if viewmodel.ui_tree_projection_find(&library^.tree.projection, entry_id) >= 0 {
        library^.tree.reveal_stable_id = entry_id
        library^.tree.reveal_pending = true
        library^.tree.reveal_reason = .Navigation
        return {}
    }
    library^.placement_edit_return_focus = {}
    return uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_BUTTON_ID)
}

// Move focus only to a freshly registered Library row or editable Board Name.
ui_apply_placement_edit_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) -> bool {
    target := ui_placement_edit_return_target(runtime)
    draft := &runtime^.library.placement_edit
    focus_name := draft^.active && draft^.name_focus_pending
    if focus_name {
        target = uianimation.animation_edit_name_id(&runtime^.library)
    }
    if target == (viewmodel.Ui_Node_Id{}) ||
        runtime^.context_menu.active || runtime^.membership.active {
        return false
    }
    semantic := runtime^.semantic_focus
    staging := uisemantics.semantic_staging_snapshot(semantic)
    index := uisemantics.semantic_node_index(staging, target)
    if index < 0 || semantic^.staging_rejected {
        return false
    }
    node := staging^.nodes[index]
    if !uisemantics.semantic_node_is_focus_candidate(node) ||
        focus_name && .Read_Only in node.states {
        return false
    }
    semantic^.logical_focus = node.id
    semantic^.focus_origin = .Keyboard
    semantic^.last_region = node.region
    semantic^.last_traversal_order = node.traversal_order
    if focus_name {
        draft^.name_focus_pending = false
    } else if target.domain == .Animation_Tree {
        semantic^.active_tree_item = target.stable_id
    } else if target.domain == .Animation_Control &&
        target.local_id == uianimation.ANIMATION_EDIT_BUTTON_ID {
        runtime^.library.placement_edit_return_board = false
    }
    return true
}

// finish_ui_semantics publishes controls and admits owner-approved hover focus.
finish_ui_semantics :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame) {
    if state == nil {
        return
    }
    runtime := &state^.ui_runtime
    semantic := runtime^.semantic_focus
    previous_focus := semantic^.logical_focus
    previous_origin := semantic^.focus_origin
    edit_focus := ui_apply_placement_edit_focus(runtime)
    interaction := runtime^.input.interaction_frame
    status := uisemantics.semantic_publish(semantic, {
        enabled = !edit_focus && runtime^.preferences.values.interface.hover_focus,
        window_focused = frame.window_focused,
        pointer_moved = frame.mouse_moved,
        pointer_captured = runtime^.input.press_owner.active ||
            interaction.pointer_capture.kind != .None,
        modal_routing = runtime^.context_menu.active || runtime^.membership.active,
        pointer_target = interaction.hover,
        position = {
            frame.mouse_position.x,
            frame.mouse_position.y,
        },
    })
    if status == .Ok && (edit_focus || semantic^.logical_focus != previous_focus ||
        semantic^.focus_origin != previous_origin) {
        ui_apply_semantic_focus(runtime, frame, uiterminal.is_terminal_selected(state))
    }
}

// prepare_and_finish_ui_layout resolves layout interaction and publishes semantics.
prepare_and_finish_ui_layout :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    terminal: uiterminal.Terminal_Prepared_Frame) -> Ui_Layout_Interaction_Preparation {
    result := prepare_ui_layout_interaction(state, frame, terminal)
    uioverlay.context_menu_prepare(state, frame.sample_time_seconds)
    uioverlay.membership_prepare(state)
    finish_ui_semantics(state, frame)
    return result
}

// Register Terminal bounds and anchor popup keyboard placement to the prepared caret.
prepare_terminal_layout_semantics :: proc(
    state: ^core.Euclid_General_State, terminal: uiterminal.Terminal_Prepared_Frame) {
    bounds := uiterminal.terminal_content_panel(
        state^.ui_runtime.layout.ui_regions.text_rect)
    if terminal.available {
        bounds = terminal.bounds
        state^.ui_runtime.context_menu.keyboard_anchor =
            terminal.editable_geometry.caret
    }
    if terminal.explorer_active {
        uiterminal.register_terminal_explorer_semantics(state, terminal)
    } else {
        uiterminal.register_terminal_semantics(state, bounds, terminal.scroll)
    }
}

// Resolve layout-dependent presentation interaction before drawing begins.
prepare_ui_layout_interaction :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    terminal: uiterminal.Terminal_Prepared_Frame) -> Ui_Layout_Interaction_Preparation {
    if builderui.is_builder_selected(state) {
        state^.ui_runtime.terminal.semantic_focus_initialized = false
        return {}
    }
    if !uipresentation.ui_presentation_is_visible(
        &state^.ui_runtime.presentation) {
        state^.ui_runtime.presentation.text_scroll_max = 0
        return {}
    }
    if uiterminal.is_terminal_selected(state) {
        prepare_terminal_layout_semantics(state, terminal)
        return {}
    }
    state^.ui_runtime.terminal.semantic_focus_initialized = false
    routed := state^.ui_runtime.input.interaction_frame.presentation
    note_pointer := ui_note_pointer_is_routed(&state^.ui_runtime, frame)
    presentation_frame := input.input_frame_filter_pointer(frame,
        routed.pointer || note_pointer ? input.Input_Pointer_Fields{
            .Screen_Position, .Motion, .Press_Edges, .Release_Edges, .Levels, .Wheel} :
            input.Input_Pointer_Fields{.Screen_Position})
    if !routed.wheel && !note_pointer {
        presentation_frame.mouse_wheel_delta = 0
    }
    if state^.ui_runtime.layout.current_layout_mode == .Portrait {
        presentation_frame = ui_clip_accordion_child_frame(
            &state^.ui_runtime, presentation_frame)
    }
    return {
        presentation = uipresentation.prepare_presentation_interaction(state,
            state^.ui_runtime.layout.ui_regions.text_rect, presentation_frame,
            routed.keyboard),
    }
}

// Keep note editing and splitter gestures routed while their display owner captures.
ui_note_pointer_is_routed :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    frame: input.Input_Frame) -> bool {
    note := &runtime^.library.collection_note
    mouse := uiwidgets.input_frame_mouse_position(frame)
    note_capture := runtime^.input.press_owner.active &&
        uipresentation.ui_presentation_owns_capture(runtime^.input.press_owner)
    return note^.status == .Ready && note^.editing &&
        (geometry.rectangle_contains(note^.editor_clip_rect, mouse) ||
         geometry.rectangle_contains(note^.splitter_rect, mouse) ||
         note_capture)
}
