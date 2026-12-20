package ui

import capturemodel "../capture/model"

import geometry "../../core/geometry"
import input "../input"
import viewmodel "model"
import uiwidgets "widgets"
import uisemantics "semantics"
import uianimation "animation"
import uipresentation "presentation"
import uiterminal "terminal"
import uiaccordion "layout/accordion"
import uisplitter "layout/splitter"
import uigif "gif"
import uisharing "sharing"
import uilibrary "library"
import theme "theme"
import builderui "builder"

// Eligible world-overlay controls share one geometry admission fact.
Ui_Animation_Control_Eligibility :: struct {
    favorite: bool,
    membership: bool,
    edit_visible: bool,
    edit_active: bool,
    inspection_view: bool,
    zoom: bool,
    exercise_header_visible: bool,
    exercise_header: uianimation.Exercise_Header_Layout,
    exercise_header_scroll_dragging: bool,
    builder_present: bool,
    builder_save_visible: bool,
}

// Inputs needed to resolve one immutable device frame against current UI geometry.
Ui_Interaction_Route_Input :: struct {
    frame: input.Input_Frame,
    terminal_present: bool,
    builder_present: bool,
    animation_controls: Ui_Animation_Control_Eligibility,
    capture: viewmodel.Ui_Press_Owner_State,
    capture_view: capturemodel.Gif_Capture_View,
}
// Classify icon-button capture between the world overlay and tree controls.
ui_icon_button_capture_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    if uianimation.animation_control_id(capture.id) {
        return viewmodel.ui_interaction_target(.Control, id = capture.id)
    }
    return viewmodel.ui_interaction_target(.Control, .Accordion, capture.id)
}

// ui_scrollbar_capture_target classifies one scrollbar by its owning surface.
ui_scrollbar_capture_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    if capture.id == uianimation.EXERCISE_HEADER_SCROLLBAR_ID {
        return viewmodel.ui_interaction_target(.Scrollbar, .None, capture.id)
    }
    focus := viewmodel.Ui_Focus_Kind.Accordion
    if capture.id == uipresentation.UI_PRESENTATION_SCROLLBAR_ID {
        focus = .Presentation
    }
    if capture.id == uiterminal.UI_TERMINAL_SCROLLBAR_ID {
        focus = .Terminal
    }
    if capture.id == builderui.BUILDER_SCROLLBAR_ID {
        focus = .Builder
    }
    return viewmodel.ui_interaction_target(.Scrollbar, focus, capture.id)
}

// Classify legacy singleton capture until widget call sites register with the router.
ui_capture_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    if !capture.active {
        return {}
    }
    presentation := ui_presentation_control_capture_target(capture)
    if presentation.kind != .None {
        return presentation
    }
    return ui_capture_kind_target(capture)
}

// Classify a legacy Presentation button or checkbox capture.
ui_presentation_control_capture_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    if uipresentation.ui_presentation_owns_capture(capture) &&
        (capture.kind == .Text_Button || capture.kind == .Checkbox) {
        return viewmodel.ui_interaction_target(.Control, .Presentation, capture.id)
    }
    return {}
}

// Resolve legacy capture ownership by widget kind.
ui_capture_kind_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    switch capture.kind {
    case .Splitter:
        return viewmodel.ui_interaction_target(.Splitter, id = capture.id)
    case .Scrollbar:
        return ui_scrollbar_capture_target(capture)
    case .Dynview_Selection:
        return viewmodel.ui_interaction_target(.Control, .Presentation, capture.id)
    case .Builder_Placement:
        return viewmodel.ui_interaction_target(.World, .Builder, capture.id)
    case .World_Pan:
        return viewmodel.ui_interaction_target(.World, id = capture.id)
    case .Icon_Button:
        return ui_icon_button_capture_target(capture)
    case .Input_Box:
        return viewmodel.ui_interaction_target(.Control, .Input_Box, capture.id)
    case .None:
        return {}
    case .List_Item, .Text_Button, .Checkbox, .Slider:
        return ui_legacy_control_capture_target(capture)
    }
    return {}
}

// Classify a legacy control capture by its stable owning surface.
ui_legacy_control_capture_target :: proc(
    capture: viewmodel.Ui_Press_Owner_State) -> viewmodel.Ui_Interaction_Target {
    if builderui.builder_control_press_id(capture.id) {
        return viewmodel.ui_interaction_target(.Control, .Builder, capture.id)
    }
    if capture.kind == .Slider &&
        capture.id == uianimation.ANIMATION_ZOOM_SLIDER_ID {
        return viewmodel.ui_interaction_target(.Control, id = capture.id)
    }
    return viewmodel.ui_interaction_target(.Control, .Accordion, capture.id)
}






// Resolve a visible Presentation or Terminal target.
ui_presentation_target :: proc(
    mouse: geometry.Vector2, regions: viewmodel.Ui_Regions,
    terminal_present: bool,
    builder_present := false) -> viewmodel.Ui_Interaction_Target {
    if terminal_present &&
        geometry.rectangle_contains(
            geometry.Rectangle(regions.terminal_rect), mouse) {
        return viewmodel.ui_interaction_target(.Panel_Content, .Terminal)
    }
    if builder_present &&
        geometry.rectangle_contains(geometry.Rectangle(regions.text_rect), mouse) {
        return viewmodel.ui_interaction_target(.Panel_Content, .Builder)
    }
    if geometry.rectangle_contains(
        geometry.Rectangle(regions.text_rect), mouse) {
        return viewmodel.ui_interaction_target(.Panel_Content, .Presentation)
    }
    return {}
}

// ui_accordion_pointer_is_revealed admits only positive-area visible child bounds.
ui_accordion_pointer_is_revealed :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    section: viewmodel.Ui_Accordion_Section, mouse: geometry.Vector2) -> bool {
    clip := uiaccordion.accordion_content_clip(layout, section)
    return clip.width > 0 && clip.height > 0 &&
        geometry.rectangle_contains(clip, mouse)
}

// Resolve the topmost static target under the current pointer sample.
ui_world_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    mouse: geometry.Vector2,
    phase: capturemodel.Gif_Capture_Phase,
    controls: Ui_Animation_Control_Eligibility,
    builder_present := false) -> viewmodel.Ui_Interaction_Target {
    control_id, over_control := uianimation.animation_control_hit_test(
        geometry.Rectangle(runtime^.layout.ui_regions.world_rect),
        phase, mouse, {
            favorite = controls.favorite,
            membership = controls.membership,
            edit_visible = controls.edit_visible,
            edit_active = controls.edit_active,
            inspection_view = controls.inspection_view,
            zoom = controls.zoom,
            hidden = runtime.playback.controls_hidden,
            exercise_header_visible = controls.exercise_header_visible,
            exercise_header = controls.exercise_header,
            builder_present = controls.builder_present,
            builder_save_visible = controls.builder_save_visible,
        },
        runtime^.preferences.values.interface.control_size_percent)
    if over_control {
        if control_id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID {
            return viewmodel.ui_interaction_target(.Control, .Input_Box, control_id)
        }
        return viewmodel.ui_interaction_target(.Control, id = control_id)
    }
    if geometry.rectangle_contains(
        geometry.Rectangle(runtime^.layout.ui_regions.world_rect), mouse) {
        if builder_present {
            return viewmodel.ui_interaction_target(.World, .Builder)
        }
        return viewmodel.ui_interaction_target(.World)
    }
    return {}
}

// ui_splitter_hover_target resolves one unlocked splitter under the pointer.
ui_splitter_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    mouse: geometry.Vector2,
    phase: capturemodel.Gif_Capture_Phase) -> viewmodel.Ui_Interaction_Target {
    if uisplitter.splitters_locked_for_gif(phase) {
        return {}
    }
    axis, hovered := uisplitter.splitter_hovered_axis(mouse,
        uisplitter.splitter_geometry_context(
            runtime^.layout.current_layout_mode,
            runtime^.layout.vertical_split_x,
            runtime^.layout.horizontal_split_y,
            runtime^.layout.window,
            runtime^.preferences.values.interface.control_size_percent))
    if !hovered {
        return {}
    }
    id := uisplitter.SPLITTER_VERTICAL_PRESS_ID
    if axis == .Horizontal {
        id = uisplitter.SPLITTER_HORIZONTAL_PRESS_ID
    }
    return viewmodel.ui_interaction_target(.Splitter, id = id)
}

// Resolve the topmost static target under the current pointer sample.
ui_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    route: Ui_Interaction_Route_Input) -> viewmodel.Ui_Interaction_Target {
    frame := route.frame
    capture_view := route.capture_view
    mouse := uiwidgets.input_frame_mouse_position(frame)
    splitter := ui_splitter_hover_target(runtime, mouse, capture_view.phase)
    if splitter.kind != .None {
        return splitter
    }
    regions := runtime^.layout.ui_regions
    if uipresentation.ui_presentation_is_visible(&runtime^.presentation) &&
        (runtime^.layout.current_layout_mode != .Portrait ||
            ui_accordion_pointer_is_revealed(
                &runtime^.layout, .View, geometry.Vector2(mouse))) {
        note_target := ui_note_hover_target(runtime, geometry.Vector2(mouse))
        if note_target.kind != .None {
            return note_target
        }
        target := ui_presentation_target(
            geometry.Vector2(mouse), regions,
            route.terminal_present, route.builder_present)
        if target.kind != .None {
            return target
        }
    }
    accordion := ui_accordion_hover_target(runtime, geometry.Vector2(mouse), capture_view)
    if accordion.kind != .None {
        return accordion
    }
    return ui_world_hover_target(runtime, geometry.Vector2(mouse),
        capture_view.phase, route.animation_controls, route.builder_present)
}

// Resolve the editor and splitter before the presentation backing under them.
ui_note_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    mouse: geometry.Vector2) -> viewmodel.Ui_Interaction_Target {
    note := &runtime^.library.collection_note
    if note^.status != .Ready || !note^.editing {
        return {}
    }
    if note^.generation > 0 && geometry.rectangle_contains(note^.splitter_rect, mouse) {
        return viewmodel.ui_interaction_target(
            .Splitter, id = viewmodel.PRESENTATION_NOTE_SPLITTER_ID)
    }
    if geometry.rectangle_contains(note^.editor_clip_rect, mouse) {
        if geometry.rectangle_contains(note^.order_rect, mouse) {
            return viewmodel.ui_interaction_target(
                .Control, .Presentation, viewmodel.LIBRARY_COLLECTION_NOTE_ORDER_ID)
        }
    }
    if geometry.rectangle_contains(note^.editor_rect, mouse) &&
        geometry.rectangle_contains(note^.editor_clip_rect, mouse) {
        return viewmodel.ui_interaction_target(
            .Control, .Input_Box, viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID)
    }
    return {}
}

// Resolve input targets within the revealed accordion content.
ui_accordion_input_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State, mouse: geometry.Vector2,
    capture_view: capturemodel.Gif_Capture_View) -> viewmodel.Ui_Interaction_Target {
    if uisharing.png_path_input_visible(runtime) &&
       geometry.rectangle_contains(uisharing.png_path_input_rect(runtime), mouse) {
        return viewmodel.ui_interaction_target(
            .Control, .Input_Box, uisharing.PNG_PATH_INPUT_ID)
    }
    if uigif.gif_path_input_visible(runtime, capture_view) &&
       geometry.rectangle_contains(
        uigif.gif_path_input_rect(runtime), geometry.Vector2(mouse)) {
        return viewmodel.ui_interaction_target(
            .Control, .Input_Box, uigif.GIF_PATH_INPUT_BOX_ID)
    }
    if uilibrary.library_search_visible(runtime) &&
       geometry.rectangle_contains(
            uilibrary.library_search_input_rect(runtime), geometry.Vector2(mouse)) {
        return viewmodel.ui_interaction_target(
            .Control, .Input_Box, uilibrary.LIBRARY_SEARCH_INPUT_ID)
    }
    if uilibrary.library_entry_name_visible(runtime) &&
        geometry.rectangle_contains(runtime^.library.entry_name.rect,
            geometry.Vector2(mouse)) &&
        geometry.rectangle_contains(runtime^.library.entry_name.clip_rect,
            geometry.Vector2(mouse)) {
        return viewmodel.ui_interaction_target(
            .Control, .Input_Box, uilibrary.TREE_ENTRY_NAME_INPUT_ID)
    }
    return {}
}

// Resolve revealed accordion inputs before the surrounding panel background.
ui_accordion_hover_target :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State, mouse: geometry.Vector2,
    capture_view: capturemodel.Gif_Capture_View) -> viewmodel.Ui_Interaction_Target {
    sections := uiaccordion.accordion_section_descriptors(
        runtime^.layout.current_layout_mode, "")
    scale := theme.ui_control_size_scale(
        runtime^.preferences.values.interface.control_size_percent)
    layout := uiaccordion.accordion_layout(
        runtime^.layout.ui_regions.accordion_rect,
        sections, runtime^.layout.active_accordion_section, scale)
    for index in 0..<sections.count {
        if geometry.rectangle_contains(layout.tabs[index], mouse) {
            return viewmodel.ui_interaction_target(.Control, .Accordion,
                uiaccordion.ACCORDION_HEADER_ID_BASE + int(sections.items[index].section))
        }
    }
    if ui_accordion_pointer_is_revealed(
        &runtime^.layout, runtime^.layout.active_accordion_section, mouse) {
        target := ui_accordion_input_hover_target(runtime, mouse, capture_view)
        if target.kind != .None {
            return target
        }
    }
    if geometry.rectangle_contains(
        geometry.Rectangle(runtime^.layout.ui_regions.accordion_rect), mouse) {
        return viewmodel.ui_interaction_target(.Panel_Content, .Accordion)
    }
    return {}
}

// Resolve persistent logical focus from presentation and routed press transitions.
ui_route_logical_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    input: Ui_Interaction_Route_Input,
    pointer_target: viewmodel.Ui_Interaction_Target) -> viewmodel.Ui_Focus_Target {
    result := ui_reconcile_existing_focus(
        runtime, runtime^.input.interaction.logical_focus, input.capture_view)
    result = ui_reconcile_surface_focus(runtime, input, result)
    if uiwidgets.input_frame_left_pressed(input.frame) && !input.capture.active {
        result = pointer_target.focus
    }
    return result
}

// Clear focus for controls that ceased to be visible or editable.
ui_reconcile_existing_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    focus: viewmodel.Ui_Focus_Target,
    capture_view: capturemodel.Gif_Capture_View) -> viewmodel.Ui_Focus_Target {
    result := focus
    if result.kind == .Input_Box && result.id == uisharing.PNG_PATH_INPUT_ID &&
        !uisharing.png_path_input_visible(runtime) {
        result = {}
    }
    if result.kind == .Input_Box && result.id == uigif.GIF_PATH_INPUT_BOX_ID &&
        !uigif.gif_path_input_visible(runtime, capture_view) {
        result = {}
    }
    if result.kind == .Input_Box && result.id == uilibrary.LIBRARY_SEARCH_INPUT_ID &&
        !uilibrary.library_search_visible(runtime) {
        result = {}
    }
    if result.kind == .Input_Box &&
        result.id == uilibrary.TREE_ENTRY_NAME_INPUT_ID &&
        !uilibrary.library_entry_name_visible(runtime) {
        result = {}
    }
    if result.kind == .Input_Box &&
        result.id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID &&
        !runtime^.library.placement_edit.active {
        result = {}
    }
    if !ui_note_focus_is_valid(runtime, result) {
        result = {}
    }
    return result
}

// Synchronize logical focus when native view surfaces enter or leave Presentation.
ui_reconcile_surface_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    input: Ui_Interaction_Route_Input,
    focus: viewmodel.Ui_Focus_Target) -> viewmodel.Ui_Focus_Target {
    result := focus
    visible := uipresentation.ui_presentation_is_visible(&runtime^.presentation)
    if input.terminal_present && visible &&
        !runtime^.input.interaction.terminal_was_present {
        result = {
            kind = .Terminal,
        }
    } else if (!input.terminal_present || !visible) && result.kind == .Terminal {
        result = {}
    }
    if input.builder_present && visible &&
        !runtime^.input.interaction.builder_was_present {
        result = {
            kind = .Builder,
        }
    } else if (!input.builder_present || !visible) && result.kind == .Builder {
        result = {}
    }
    return result
}

// Retain note focus only while its editable presentation control is visible.
ui_note_focus_is_valid :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    focus: viewmodel.Ui_Focus_Target) -> bool {
    if focus.kind != .Input_Box ||
       focus.id != viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        return true
    }
    note := &runtime^.library.collection_note
    return note^.status == .Ready && note^.editing &&
        uipresentation.ui_presentation_is_visible(&runtime^.presentation)
}

// ui_valid_capture_owner releases input-box capture after its control disappears.
ui_valid_capture_owner :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    owner: viewmodel.Ui_Press_Owner_State,
    capture_view: capturemodel.Gif_Capture_View,
    header_scroll_valid := false) -> viewmodel.Ui_Press_Owner_State {
    if owner.kind == .Icon_Button &&
       !ui_board_edit_capture_is_current(runtime, owner.id) {
        runtime^.input.press_owner = {}
        return {}
    }
    if owner.kind == .Scrollbar &&
        owner.id == uianimation.EXERCISE_HEADER_SCROLLBAR_ID {
        if header_scroll_valid {
            return owner
        }
        runtime^.input.press_owner = {}
        return {}
    }
    if owner.kind != .Input_Box {
        return owner
    }
    if ui_valid_capture_input_owner(runtime, owner, capture_view) {
        return owner
    }
    runtime^.input.press_owner = {}
    return {}
}

// Resolve whether an input-box capture remains owned by a visible control.
ui_valid_capture_input_owner :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    owner: viewmodel.Ui_Press_Owner_State,
    capture_view: capturemodel.Gif_Capture_View) -> bool {
    if owner.kind != .Input_Box {
        return false
    }
    if owner.id == uisharing.PNG_PATH_INPUT_ID {
        return uisharing.png_path_input_visible(runtime)
    }
    if owner.id == uigif.GIF_PATH_INPUT_BOX_ID {
        return uigif.gif_path_input_visible(runtime, capture_view)
    }
    if owner.id == uilibrary.LIBRARY_SEARCH_INPUT_ID {
        return uilibrary.library_search_visible(runtime)
    }
    if owner.id == uilibrary.TREE_ENTRY_NAME_INPUT_ID {
        return uilibrary.library_entry_name_visible(runtime)
    }
    if owner.id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID {
        return runtime^.library.placement_edit.active
    }
    if owner.id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        note := &runtime^.library.collection_note
        return note^.status == .Ready && note^.editing &&
            note^.editor_rect.width > 0 &&
            uipresentation.ui_presentation_is_visible(&runtime^.presentation)
    }
    return false
}

// Drop cluster presses when their mode no longer owns the slot.
ui_board_edit_capture_is_current :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State, id: int) -> bool {
    active := runtime^.library.placement_edit.active
    switch id {
    case uianimation.ANIMATION_EDIT_BUTTON_ID, uianimation.ANIMATION_FAVORITE_BUTTON_ID,
         uianimation.ANIMATION_MEMBERSHIP_BUTTON_ID:
        return !active
    case uianimation.ANIMATION_EDIT_SAVE_BUTTON_ID,
         uianimation.ANIMATION_EDIT_CANCEL_BUTTON_ID:
        return active
    case:
        return true
    }
}


// Route wheel input to hover only when no pointer capture owns the frame.
ui_interaction_wheel_target :: #force_inline proc(
    delta: f32, capture, hover: viewmodel.Ui_Interaction_Target) ->
    viewmodel.Ui_Interaction_Target {
    if delta != 0 && capture.kind == .None {
        return hover
    }
    return {}
}

// Reconcile persistent logical focus and this frame's effective Terminal focus.
ui_route_interaction_frame :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    input: Ui_Interaction_Route_Input) -> viewmodel.Ui_Interaction_Frame {
    hover := ui_hover_target(runtime, input)
    header_scroll_valid := input.animation_controls.exercise_header_visible &&
        input.animation_controls.exercise_header.expanded &&
        input.animation_controls.exercise_header_scroll_dragging
    capture_owner := ui_valid_capture_owner(
        runtime, input.capture, input.capture_view, header_scroll_valid)
    capture := ui_capture_target(capture_owner)
    pointer_target := hover
    if capture.kind != .None {
        pointer_target = capture
    }
    logical_focus := ui_route_logical_focus(runtime, input, pointer_target)
    terminal_focused := uiterminal.ui_terminal_effectively_focused(
        logical_focus, input.frame.window_focused, input.terminal_present,
        uipresentation.ui_presentation_is_visible(&runtime^.presentation))
    wheel_target := ui_interaction_wheel_target(
        input.frame.mouse_wheel_delta, capture, hover)
    result: viewmodel.Ui_Interaction_Frame = {
        logical_focus = logical_focus,
        effective_focus = logical_focus if input.frame.window_focused else {},
        hover = hover,
        pointer_capture = capture,
        pointer_target = pointer_target,
        wheel_target = wheel_target,
        terminal_focus_changed = terminal_focused !=
            runtime^.input.interaction.terminal_effectively_focused,
        terminal_focused = terminal_focused,
    }
    viewmodel.ui_refresh_surface_interaction(&result)
    runtime^.input.interaction.logical_focus = logical_focus
    runtime^.input.interaction.terminal_was_present = input.terminal_present
    runtime^.input.interaction.builder_was_present = input.builder_present
    runtime^.input.interaction.terminal_effectively_focused = terminal_focused
    runtime^.input.interaction_frame = result
    return result
}

// ui_apply_semantic_focus updates transitional surface routing after key traversal.
ui_apply_semantic_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    frame: input.Input_Frame, terminal_present: bool) {
    target, present := uisemantics.semantic_legacy_focus(runtime^.semantic_focus)
    if !present {
        return
    }
    id := runtime^.semantic_focus^.logical_focus
    if target.kind == .Input_Box && id.domain == .Library_Action &&
        id.local_id == uilibrary.TREE_ENTRY_NAME_INPUT {
        target.id = uilibrary.TREE_ENTRY_NAME_INPUT_ID
    }
    routed := &runtime^.input.interaction_frame
    prior_terminal := runtime^.input.interaction.terminal_effectively_focused
    terminal_focused := uiterminal.ui_terminal_effectively_focused(
        target, frame.window_focused, terminal_present,
        uipresentation.ui_presentation_is_visible(&runtime^.presentation))
    routed^.logical_focus = target
    routed^.effective_focus = target if frame.window_focused else {}
    routed^.terminal_focus_changed = routed^.terminal_focus_changed ||
        terminal_focused != prior_terminal
    routed^.terminal_focused = terminal_focused
    runtime^.input.interaction.logical_focus = target
    runtime^.input.interaction.terminal_effectively_focused = terminal_focused
    viewmodel.ui_refresh_surface_interaction(routed)
}

// Route focus through the full interaction result for isolated callers and tests.
ui_reconcile_focus :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    frame: input.Input_Frame,
    terminal_present: bool,
    capture_view: capturemodel.Gif_Capture_View = {}) -> viewmodel.Ui_Interaction_Frame {
    return ui_route_interaction_frame(runtime, {
        frame = frame,
        terminal_present = terminal_present,
        builder_present = false,
        capture = runtime^.input.press_owner,
        capture_view = capture_view,
    })
}
