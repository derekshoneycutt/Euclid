package uianimation

import native "../../native"
import core "../../../core"
import color "../../../core/color"
import view_font "../../font"
import geometry "../../../core/geometry"
import math "core:math"
import capturemodel "../../capture/model"
import viewmodel "../model"
import viewmessages "../../messages"
import viewcapture "../../capture"
import uiwidgets "../widgets"
import theme "../theme"
import input "../../input"
import uisemantics "../semantics"
import uioverlay "../overlay"
import bridgemodel "../../../bridge/model"
import collections "../../../collections"
import uuid "core:encoding/uuid"
import crypto "core:crypto"
import viewpreferences "../../preferences"
import log "core:log"
import contentdata "../../../core/content"
import animationmodel "../../../core/animation"
import recording "../../../animation/recording"
import exerciseheader "../../../core/exercise_header"
import viewtext "../text"

ANIMATION_REFRESH_BUTTON_ID :: 2101
ANIMATION_PAUSE_BUTTON_ID :: 2102
ANIMATION_FAVORITE_BUTTON_ID :: 2103
ANIMATION_MEMBERSHIP_BUTTON_ID :: uioverlay.MEMBERSHIP_CONTROL_ID
ANIMATION_VISIBILITY_BUTTON_ID :: 2105
ANIMATION_SPEED_BUTTON_ID :: 2106
ANIMATION_INSPECTION_VIEW_BUTTON_ID :: 2107

// Fixed board-relative geometry for the animation controls.
Animation_Control_Slots :: struct {
    panel: geometry.Rectangle,
    favorite_panel: geometry.Rectangle,
    refresh: geometry.Rectangle,
    pause: geometry.Rectangle,
    favorite: geometry.Rectangle,
    membership: geometry.Rectangle,
    eye: geometry.Rectangle,
    inspection_view: geometry.Rectangle,
    speed: geometry.Rectangle,
}

// Prepared interaction state for the world animation controls.
Animation_Control_Preparation :: struct {
    visible: bool,
    overlay_visible: bool,
    exercise_header: Exercise_Header_Preparation,
    eye: uiwidgets.Icon_Button_Result,
    inspection_view: uiwidgets.Icon_Button_Result,
    inspection_view_status: viewmodel.Ui_Inspection_View_Control_Status,
    speed: uiwidgets.Icon_Button_Result,
    speed_locked: bool,
    slots: Animation_Control_Slots,
    refresh: uiwidgets.Icon_Button_Result,
    pause: uiwidgets.Icon_Button_Result,
    favorite_visible: bool,
    favorite_active: bool,
    favorite: uiwidgets.Icon_Button_Result,
    membership_visible: bool,
    membership: uiwidgets.Icon_Button_Result,
}

// Prepared board header layout and close-button interaction.
Exercise_Header_Preparation :: struct {
    visible: bool,
    layout: Exercise_Header_Layout,
    close_button: uiwidgets.Icon_Button_Result,
    disclosure_button: uiwidgets.Icon_Button_Result,
    scroll: uiwidgets.Scroll_Container_Update_Result,
}

// Actions emitted by one prepared animation-control frame.
Animation_Control_Hit :: struct {
    refresh_requested: bool,
    toggle_pause_requested: bool,
    cycle_speed_requested: bool,
}

// Overlay eligibility and session visibility shared by pointer routing.
Animation_Control_Visibility :: struct {
    favorite: bool,
    membership: bool,
    inspection_view: bool,
    hidden: bool,
    exercise_header_visible: bool,
    exercise_header: Exercise_Header_Layout,
}

ANIMATION_CONTROL_CORNER_SEGMENTS :: native.DRAW_CIRCLE_SEGMENTS / 4
ANIMATION_CONTROL_HOVER_POINTS :: 4 * (ANIMATION_CONTROL_CORNER_SEGMENTS + 1)

// Convex rounded hover boundary, independent from control hit bounds.
Animation_Control_Hover_Geometry :: struct {
    center: geometry.Vector2,
    boundary: [ANIMATION_CONTROL_HOVER_POINTS]geometry.Vector2,
    radius: f32,
}

// Animation_Control_Descriptor describes one overlay button instance.
Animation_Control_Descriptor :: struct {
    id: int,
    rect: geometry.Rectangle,
    icon_id: uiwidgets.Icon_Button_Id,
    toggle: bool,
    label: string,
    order: u32,
    expanded: bool,
    selected: bool,
}

// Report whether animation controls should be presented and interactive.
animation_controls_visible :: #force_inline proc(
    phase: capturemodel.Gif_Capture_Phase) -> bool {
    return phase != .Recording
}

// Resolve shared inspection-view eligibility for drawing and interaction routing.
animation_inspection_view_status :: proc(
    state: ^core.Euclid_General_State) -> viewmodel.Ui_Inspection_View_Control_Status {
    if state == nil {
        return {}
    }
    capture_locked := capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
    return viewmodel.inspection_view_control_status(
        &state^.ui_runtime.inspection_view, &state^.iso_scale,
        &state^.ui_runtime.playback, capture_locked)
}

// Resolve the selected canonical animation eligible for Favorites membership.
animation_favorite_target :: proc(
    ji: ^bridgemodel.Euclid_Julia_Interface) ->
        ^bridgemodel.Euclid_Julia_Animation_Interface {
    if ji == nil || ji^.selected_animation == nil {
        return nil
    }
    animation := ji^.selected_animation
    if animation^.node_kind != .Animation ||
        animation^.stable_id == (uuid.Identifier{}) {
        return nil
    }
    return animation
}

// Report whether the current selection can be placed in Favorites.
animation_favorite_eligible :: #force_inline proc(
    ji: ^bridgemodel.Euclid_Julia_Interface) -> bool {
    return animation_favorite_target(ji) != nil
}

// Anchor transport controls bottom-left and eligible Favorites bottom-right.
animation_control_layout_slots :: proc(
    world_rect: geometry.Rectangle,
    favorite_visible: bool, membership_visible := false,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) ->
        Animation_Control_Slots {
    scale := theme.ui_control_size_scale(control_size_percent)
    padding := theme.ANIMATION_CONTROL_PADDING * scale
    button_size := theme.ANIMATION_CONTROL_BUTTON_SIZE * scale
    button_gap := theme.ANIMATION_CONTROL_BUTTON_GAP * scale
    edge_inset := theme.ANIMATION_CONTROL_EDGE_INSET * scale
    panel_width := padding * 2 + button_size * 3 + button_gap * 2
    panel_height :=
        padding * 2 + button_size
    panel: geometry.Rectangle = {
        x = world_rect.x + edge_inset,
        y = world_rect.y + world_rect.height -
            edge_inset - panel_height,
        width = panel_width,
        height = panel_height,
    }
    button_y := panel.y + padding
    refresh: geometry.Rectangle = {
        x = panel.x + padding,
        y = button_y,
        width = button_size,
        height = button_size,
    }
    pause := refresh
    pause.x += button_size + button_gap
    result: Animation_Control_Slots = {
        panel = panel,
        refresh = refresh,
        pause = pause,
    }
    result.speed = pause
    result.speed.x +=
        button_size + button_gap
    result.eye = {
        x = world_rect.x + world_rect.width - edge_inset - button_size,
        y = world_rect.y + edge_inset,
        width = button_size,
        height = button_size,
    }
    result.inspection_view = {
        x = result.eye.x,
        y = result.eye.y + button_size + button_gap,
        width = button_size,
        height = button_size,
    }
    if favorite_visible {
        animation_collection_layout_slots(
            world_rect, membership_visible, scale, &result)
    }
    return result
}

// Reserve one or two bottom-right slots without changing legacy star-only geometry.
animation_collection_layout_slots :: proc(
    world: geometry.Rectangle, membership: bool, scale: f32,
    slots: ^Animation_Control_Slots) {
    height := slots.panel.height
    width := height
    extra := (theme.ANIMATION_CONTROL_BUTTON_SIZE +
        theme.ANIMATION_CONTROL_BUTTON_GAP) * scale
    if membership {
        width += extra
    }
    slots.favorite_panel = {
        x = world.x + world.width - theme.ANIMATION_CONTROL_EDGE_INSET * scale - width,
        y = slots.panel.y,
        width = width,
        height = height,
    }
    slots.favorite = {
        x = slots.favorite_panel.x + theme.ANIMATION_CONTROL_PADDING,
        y = slots.panel.y + theme.ANIMATION_CONTROL_PADDING,
        width = theme.ANIMATION_CONTROL_BUTTON_SIZE * scale,
        height = theme.ANIMATION_CONTROL_BUTTON_SIZE * scale,
    }
    if membership {
        slots.membership = slots.favorite
        slots.membership.x += extra
    }
}

// Return the animation-control identity under one screen-space point.
animation_control_hit_test :: proc(
    world_rect: geometry.Rectangle,
    phase: capturemodel.Gif_Capture_Phase,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> (int, bool) {
    if !visibility.hidden && visibility.exercise_header_visible {
        header := visibility.exercise_header
        if header.slots.panel.width <= 0 {
            header.slots = exercise_header_layout_slots(
                world_rect, control_size_percent)
        }
        if geometry.rectangle_contains(header.slots.close, point) {
            return EXERCISE_HEADER_CLOSE_BUTTON_ID, true
        }
        if header.overflow &&
            geometry.rectangle_contains(header.slots.disclosure, point) {
            return EXERCISE_HEADER_DISCLOSURE_BUTTON_ID, true
        }
        if geometry.rectangle_contains(header.slots.panel, point) {
            return EXERCISE_HEADER_PANEL_ID, true
        }
    }
    if !animation_controls_visible(phase) {
        return 0, false
    }
    slots := animation_control_layout_slots(
        world_rect, visibility.favorite, visibility.membership,
        control_size_percent)
    if geometry.rectangle_contains(slots.eye, point) {
        return ANIMATION_VISIBILITY_BUTTON_ID, true
    }
    return animation_control_hit_test_remaining(slots, point, visibility)
}

// Resolve visible non-eye controls after visibility and layout have been established.
animation_control_hit_test_remaining :: proc(
    slots: Animation_Control_Slots,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility) -> (int, bool) {
    if visibility.inspection_view &&
        geometry.rectangle_contains(slots.inspection_view, point) {
        return ANIMATION_INSPECTION_VIEW_BUTTON_ID, true
    }
    if visibility.hidden {
        return 0, false
    }
    if geometry.rectangle_contains(slots.speed, point) {
        return ANIMATION_SPEED_BUTTON_ID, true
    }
    if visibility.membership && geometry.rectangle_contains(slots.membership, point) {
        return ANIMATION_MEMBERSHIP_BUTTON_ID, true
    }
    if geometry.rectangle_contains(
        geometry.Rectangle(slots.refresh), point) {
        return ANIMATION_REFRESH_BUTTON_ID, true
    }
    if geometry.rectangle_contains(
        geometry.Rectangle(slots.pause), point) {
        return ANIMATION_PAUSE_BUTTON_ID, true
    }
    if visibility.favorite && geometry.rectangle_contains(
        geometry.Rectangle(slots.favorite), point) {
        return ANIMATION_FAVORITE_BUTTON_ID, true
    }
    return 0, false
}

// Tessellate a clockwise rounded boundary for a non-overlapping triangle fan.
animation_control_hover_geometry :: proc(
    rectangle: geometry.Rectangle) -> Animation_Control_Hover_Geometry {
    radius := min(rectangle.width, rectangle.height) * 0.22
    shape: Animation_Control_Hover_Geometry = {
        center = {rectangle.x + rectangle.width * 0.5,
            rectangle.y + rectangle.height * 0.5},
        radius = radius,
    }
    corners: [4]geometry.Vector2 = {
        {rectangle.x + radius, rectangle.y + radius},
        {rectangle.x + rectangle.width - radius, rectangle.y + radius},
        {rectangle.x + rectangle.width - radius,
            rectangle.y + rectangle.height - radius},
        {rectangle.x + radius, rectangle.y + rectangle.height - radius},
    }
    for center, corner in corners {
        for step in 0..=ANIMATION_CONTROL_CORNER_SEGMENTS {
            angle := math.PI + f64(corner) * math.PI * 0.5 +
                f64(step) * math.PI / (2 * ANIMATION_CONTROL_CORNER_SEGMENTS)
            index := corner * (ANIMATION_CONTROL_CORNER_SEGMENTS + 1) + step
            shape.boundary[index] = center + geometry.Vector2{
                radius * f32(math.cos(angle)), radius * f32(math.sin(angle))}
        }
    }
    return shape
}

// Report whether one widget identity belongs to the animation overlay.
animation_control_id :: #force_inline proc(id: int) -> bool {
    return id == ANIMATION_REFRESH_BUTTON_ID || id == ANIMATION_PAUSE_BUTTON_ID ||
        id == ANIMATION_FAVORITE_BUTTON_ID || id == ANIMATION_MEMBERSHIP_BUTTON_ID ||
        id == ANIMATION_VISIBILITY_BUTTON_ID || id == ANIMATION_SPEED_BUTTON_ID ||
        id == ANIMATION_INSPECTION_VIEW_BUTTON_ID ||
        id == EXERCISE_HEADER_PANEL_ID ||
        id == EXERCISE_HEADER_CLOSE_BUTTON_ID ||
        id == EXERCISE_HEADER_DISCLOSURE_BUTTON_ID
}

// Build shared icon-button parameters for one animation control.
animation_control_button_params :: #force_inline proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    descriptor: Animation_Control_Descriptor,
    mouse_input: input.Input_Frame,
    clip: geometry.Rectangle, enabled := true) -> uiwidgets.Icon_Button_Params {
    states: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable, .Tab_Stop}
    if descriptor.toggle {
        states += {.Checked}
    }
    if descriptor.expanded {
        states += {.Expanded}
    }
    if descriptor.selected {
        states += {.Selected}
    }
    if !enabled {
        states -= {.Enabled}
    }
    return {
        id = descriptor.id,
        rect = descriptor.rect,
        icon_id = descriptor.icon_id,
        toggle = descriptor.toggle,
        mouse = mouse_input,
        interaction_space_rect = descriptor.rect,
        interaction_enabled = enabled,
        inset_scale = theme.ANIMATION_CONTROL_ICON_SCALE,
        semantics = {
            publish = true,
            focus = runtime^.semantic_focus,
            id = uisemantics.semantic_control_id(.Animation_Control, descriptor.id),
            role = .Button,
            states = states,
            region = .Animation_Overlay,
            traversal_order = descriptor.order,
            clip_bounds = geometry.Rectangle(clip),
            label = descriptor.label,
        },
    }
}

// Resolve one animation-control button and offer its label as the tooltip text.
//
// A pointer press dismisses the control's tooltip until the pointer leaves it.
prepare_animation_control_button :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    descriptor: Animation_Control_Descriptor,
    mouse_input: input.Input_Frame,
    clip: geometry.Rectangle, enabled := true) -> uiwidgets.Icon_Button_Result {
    result := uiwidgets.update_icon_button(
        animation_control_button_params(runtime, descriptor, mouse_input, clip, enabled),
        &runtime^.input.press_owner)
    owner := uisemantics.semantic_control_id(.Animation_Control, descriptor.id)
    if result.pressed || result.action.activated {
        uioverlay.tooltip_dismiss(&runtime^.tooltip, owner)
    }
    uioverlay.tooltip_offer(&runtime^.tooltip, {
        owner = owner,
        source = uioverlay.tooltip_control_source(
            &runtime^.input, runtime^.semantic_focus, owner, descriptor.id),
        anchor = descriptor.rect,
        prefer_above = true,
        text = descriptor.label,
    })
    return result
}

// Find one existing Favorites placement for the selected canonical animation.
animation_favorite_entry :: proc(
    set: ^collections.Set,
    animation_id: uuid.Identifier) -> (uuid.Identifier, bool) {
    if set == nil || animation_id == (uuid.Identifier{}) ||
        set^.entry_count < 0 || set^.entry_count > len(set^.entries) {
        return {}, false
    }
    for entry in set^.entries[:set^.entry_count] {
        if entry.collection_id == collections.FAVORITES_COLLECTION_ID &&
            entry.animation_id == animation_id {
            return entry.id, true
        }
    }
    return {}, false
}

// Generate a collision-checked random identity for one new placement.
animation_favorite_new_entry_id :: proc(
    set: ^collections.Set) -> (uuid.Identifier, bool) {
    if !crypto.HAS_RAND_BYTES {
        return {}, false
    }
    for _ in 0..<4 {
        candidate: uuid.Identifier
        {
            context.random_generator = crypto.random_generator()
            candidate = uuid.generate_v4()
        }
        if candidate != (uuid.Identifier{}) &&
            collections.find_entry(set, candidate) < 0 {
            return candidate, true
        }
    }
    return {}, false
}

// Prepare the Favorites control only for a canonical eligible selection.
prepare_animation_favorite_control :: proc(
    state: ^core.Euclid_General_State,
    target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) ->
    (uiwidgets.Icon_Button_Result, bool) {
    if target == nil {
        return {}, false
    }
    _, active := animation_favorite_entry(
        &state^.preferences_runtime.collections_state, target^.stable_id)
    label_id := contentdata.Content_Message_Id.Animation_Add_Favorite
    if active {
        label_id = .Animation_Remove_Favorite
    }
    result := prepare_animation_control_button(&state^.ui_runtime, {
        id = ANIMATION_FAVORITE_BUTTON_ID,
        rect = slots.favorite,
        icon_id = .Star,
        toggle = true,
        label = viewmessages.shell_message(state, label_id),
        order = 3,
    }, mouse_input, slots.favorite_panel)
    return result, active
}

// Prepare refresh and pause while the animation overlay is expanded.
prepare_animation_transport_controls :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) ->
    (uiwidgets.Icon_Button_Result, uiwidgets.Icon_Button_Result) {
    runtime := &state^.ui_runtime
    pause_icon :=
        uiwidgets.Icon_Button_Id.Play if runtime^.playback.construction_paused else .Pause
    pause_label := viewmessages.shell_message(state, .Animation_Pause)
    if runtime^.playback.construction_paused {
        pause_label = viewmessages.shell_message(state, .Animation_Resume)
    }
    if runtime^.playback.completed {
        pause_label = viewmessages.shell_message(state, .Animation_Play_From_Beginning)
    }
    refresh := prepare_animation_control_button(runtime, {
        id = ANIMATION_REFRESH_BUTTON_ID,
        rect = slots.refresh,
        icon_id = .Refresh,
        label = viewmessages.shell_message(state, .Animation_Restart),
        order = 0,
    }, mouse_input, slots.panel)
    pause := prepare_animation_control_button(runtime, {
        id = ANIMATION_PAUSE_BUTTON_ID,
        rect = slots.pause,
        icon_id = pause_icon,
        toggle = runtime^.playback.construction_paused,
        label = pause_label,
        order = 1,
    }, mouse_input, slots.panel)
    return refresh, pause
}

// Toggle membership through the existing accepted-edit and ordered-save flow.
toggle_animation_favorite :: proc(
    state: ^core.Euclid_General_State,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) -> (bool, bool) {
    if state == nil || animation == nil ||
        animation^.node_kind != .Animation {
        return false, false
    }
    set := &state^.preferences_runtime.collections_state
    if collections.validate(set) != .None {
        log.error("animation_favorite_toggle_invalid_collection_state")
        return false, false
    }
    entry_id, active := animation_favorite_entry(set, animation^.stable_id)
    mutation, mutation_valid := animation_favorite_make_mutation(
        set, animation^.stable_id, entry_id, active)
    if !mutation_valid {
        return active, false
    }
    result := viewpreferences.settings_save_collection_mutation(
        state, mutation, animation^.name)
    if result != .None {
        log.errorf("animation_favorite_toggle_rejected error=%v", result)
        return active, false
    }
    return !active, true
}

// Build an identity-qualified mutation for the current favorite membership.
animation_favorite_make_mutation :: proc(
    set: ^collections.Set,
    animation_id: uuid.Identifier,
    entry_id: uuid.Identifier,
    active: bool) -> (collections.Mutation, bool) {
    mutation: collections.Mutation = {
        animation_id = animation_id,
    }
    if active {
        mutation.kind = .Remove_Favorite
        mutation.entry_id = entry_id
        identity, identity_error :=
            collections.placement_identity_for_entry(set, entry_id)
        if identity_error != .None {
            log.errorf("animation_favorite_identity_rejected policy=%v",
                identity_error)
            return {}, false
        }
        mutation.placement = identity
    } else {
        mutation.kind = .Add_Favorite
        new_entry_id, found := animation_favorite_new_entry_id(set)
        if !found {
            log.error("animation_favorite_identity_unavailable")
            return {}, false
        }
        mutation.entry_id = new_entry_id
        mutation.placement = {
            collection_id = collections.FAVORITES_COLLECTION_ID,
            entry_id = new_entry_id,
        }
    }
    return mutation, true
}

// Resolve animation-control interaction and commit its actions before simulation.
prepare_animation_controls :: proc(
    state: ^core.Euclid_General_State,
    mouse_input: input.Input_Frame) -> Animation_Control_Preparation {
    ui_runtime := &state^.ui_runtime
    inspection_status := animation_inspection_view_status(state)
    if !animation_controls_visible(state^.gif_capture_status.gif_capture_phase) {
        animation_inspection_view_retire(state, false)
        header_prepared: Exercise_Header_Preparation
        if !ui_runtime^.playback.controls_hidden {
            header_prepared = prepare_exercise_header(state, mouse_input)
        }
        return {
            exercise_header = header_prepared,
        }
    }
    favorite_target := animation_favorite_target(state^.julia_interface)
    favorite_visible := favorite_target != nil
    membership_visible := favorite_visible && uioverlay.membership_available(state)
    slots := animation_control_layout_slots(
        geometry.Rectangle(ui_runtime^.layout.ui_regions.world_rect),
        favorite_visible, membership_visible,
        ui_runtime^.preferences.values.interface.control_size_percent)
    eye := prepare_animation_visibility_control(state, slots, mouse_input)
    if !inspection_status.visible {
        animation_inspection_view_retire(state, true)
    }
    inspection_view := prepare_animation_inspection_view_control(
        state, slots, inspection_status, mouse_input)
    if ui_runtime^.playback.controls_hidden {
        return {
            visible = true,
            slots = slots,
            eye = eye,
            inspection_view = inspection_view,
            inspection_view_status = inspection_status,
        }
    }
    header_prepared := prepare_exercise_header(state, mouse_input)
    prepared: Animation_Control_Preparation = {
        visible = true,
        overlay_visible = true,
        exercise_header = header_prepared,
        slots = slots,
        eye = eye,
        inspection_view = inspection_view,
        inspection_view_status = inspection_status,
        favorite_visible = favorite_visible,
        membership_visible = membership_visible,
    }
    prepare_animation_overlay(state, mouse_input, favorite_target, &prepared)
    return prepared
}

// Prepare the persistent inspection control and queue its accepted target.
prepare_animation_inspection_view_control :: proc(
    state: ^core.Euclid_General_State, slots: Animation_Control_Slots,
    status: viewmodel.Ui_Inspection_View_Control_Status,
    mouse_input: input.Input_Frame) -> uiwidgets.Icon_Button_Result {
    if !status.visible {
        return {}
    }
    label_id := contentdata.Content_Message_Id.Animation_Inspection_View_Top
    if status.target_top {
        label_id = .Animation_Inspection_View_Isometric
    }
    if status.returning {
        label_id = .Animation_Inspection_View_Returning
    } else if status.capture_locked {
        label_id = .Animation_Inspection_View_Capture_Locked
    }
    button := prepare_animation_control_button(&state^.ui_runtime, {
        id = ANIMATION_INSPECTION_VIEW_BUTTON_ID,
        rect = slots.inspection_view,
        icon_id = .None,
        label = viewmessages.shell_message(state, label_id),
        order = 8,
        selected = status.target_top,
    }, mouse_input, slots.inspection_view, status.enabled)
    if button.action.activated {
        current := animation_inspection_view_status(state)
        capture_locked := current.capture_locked
        if !viewmodel.inspection_view_control_request(
            &state^.ui_runtime.inspection_view, &state^.iso_scale,
            &state^.ui_runtime.playback, capture_locked, !current.target_top) {
            log.error("inspection_view_control_request_rejected")
        }
    }
    return button
}

// Prepare the persistent header while the animation-control eye is showing it.
prepare_exercise_header :: proc(
    state: ^core.Euclid_General_State,
    mouse_input: input.Input_Frame) -> Exercise_Header_Preparation {
    header := &state^.exercise_header
    if !header.visible {
        return {}
    }
    source := string(header.text[:header.count])
    layout := prepare_exercise_header_layout(state, source)
    disclosure := prepare_exercise_header_disclosure(
        state, source, mouse_input, &layout)
    close := prepare_exercise_header_close(state, layout, mouse_input)
    if close.action.activated {
        exercise_header_release_close_press(state)
        if state^.julia_runtime_service != nil {
            bridgemodel.exercise_header_invalidate_requests(
                &state^.julia_runtime_service^.exercise_header_request_sequence,
                &state^.exercise_header.last_request_id)
        }
        exerciseheader.hide(header)
    }
    scroll: uiwidgets.Scroll_Container_Update_Result
    if header^.visible {
        scroll = exercise_header_prepare_scroll(state, layout, mouse_input)
        exercise_header_register_prompt(state, layout, source, scroll)
    }
    return {
        visible = true,
        layout = layout,
        close_button = close,
        disclosure_button = disclosure,
        scroll = scroll,
    }
}

// Release the close button's capture before hiding the widget that owns it.
exercise_header_release_close_press :: proc(state: ^core.Euclid_General_State) {
    owner := &state^.ui_runtime.input.press_owner
    if owner^.active && owner^.kind == .Icon_Button &&
        owner^.id == EXERCISE_HEADER_CLOSE_BUTTON_ID {
        owner^ = {}
    }
}

// Resolve the current header geometry and retire scroll capture if expansion no longer fits.
prepare_exercise_header_layout :: proc(
    state: ^core.Euclid_General_State, source: string) -> Exercise_Header_Layout {
    header := &state^.exercise_header
    world := geometry.Rectangle(state^.ui_runtime.layout.ui_regions.world_rect)
    preferences := state^.ui_runtime.preferences.values.interface
    layout := exercise_header_layout(world, source, header.expanded,
        preferences.control_size_percent, preferences.text_size_percent)
    if header.expanded && !layout.expanded {
        exercise_header_release_scroll(state)
        layout = exercise_header_layout(world, source, false,
            preferences.control_size_percent, preferences.text_size_percent)
    }
    header^.scroll_max = max(
        f32(0), layout.content_height-layout.slots.scroll.height)
    return layout
}

// Register and apply disclosure activation before preparing the body viewport.
prepare_exercise_header_disclosure :: proc(
    state: ^core.Euclid_General_State, source: string,
    mouse_input: input.Input_Frame,
    layout: ^Exercise_Header_Layout) -> uiwidgets.Icon_Button_Result {
    header := &state^.exercise_header
    if !layout^.overflow {
        return {}
    }
    label := "Show full exercise instructions"
    if header.expanded {
        label = "Collapse exercise instructions"
    }
    result := prepare_animation_control_button(&state^.ui_runtime, {
        id = EXERCISE_HEADER_DISCLOSURE_BUTTON_ID,
        rect = layout^.slots.disclosure,
        icon_id = .None,
        toggle = true,
        label = label,
        order = 6,
        expanded = header.expanded,
    }, mouse_input, layout^.slots.panel)
    if result.action.activated {
        header.expanded = !header.expanded
        if !header.expanded {
            exercise_header_release_scroll(state)
        }
        layout^ = prepare_exercise_header_layout(state, source)
    }
    return result
}

// Register the independent close button and return its pointer result.
prepare_exercise_header_close :: proc(
    state: ^core.Euclid_General_State, layout: Exercise_Header_Layout,
    mouse_input: input.Input_Frame) -> uiwidgets.Icon_Button_Result {
    return prepare_animation_control_button(&state^.ui_runtime, {
        id = EXERCISE_HEADER_CLOSE_BUTTON_ID,
        rect = layout.slots.close,
        icon_id = .None,
        label = "Close exercise instructions",
        order = 7,
    }, mouse_input, layout.slots.panel, layout.slots.close.width > 0)
}

// Release the shared scrollbar capture when the header collapses or becomes hidden.
exercise_header_release_scroll :: proc(state: ^core.Euclid_General_State) {
    header := &state^.exercise_header
    uiwidgets.scroll_container_release_press(
        &state^.ui_runtime.input.press_owner, EXERCISE_HEADER_SCROLLBAR_ID,
        &header^.scroll_dragging, &header^.scroll_drag_off)
    header^.scroll_y = 0
}

// Prepare bounded header scrolling through the shared UI scroll-container owner.
exercise_header_prepare_scroll :: proc(
    state: ^core.Euclid_General_State, layout: Exercise_Header_Layout,
    mouse_input: input.Input_Frame) -> uiwidgets.Scroll_Container_Update_Result {
    if !layout.expanded {
        return {}
    }
    header := &state^.exercise_header
    ui := &state^.ui_runtime
    text_percent := ui^.preferences.values.interface.text_size_percent
    result := uiwidgets.scroll_container_update({
        id = EXERCISE_HEADER_SCROLLBAR_ID,
        rect = layout.slots.scroll,
        scroll_y_in = header^.scroll_y,
        content_height = layout.content_height,
        mouse_input = mouse_input,
        interaction_space_rect = layout.slots.scroll,
        wheel_step = theme.ui_scaled_metric(theme.TEXT_ROW_HEIGHT, text_percent) *
            theme.WHEEL_SCROLL_MULTIPLIER,
        control_size_percent =
            ui^.preferences.values.interface.control_size_percent,
        press_owner = &ui^.input.press_owner,
        state_in = {
            is_dragging_thumb = header^.scroll_dragging,
            drag_offset_y = header^.scroll_drag_off,
        },
        semantic_focus = ui^.semantic_focus,
        semantic_id = uisemantics.semantic_control_id(
            .Animation_Control, EXERCISE_HEADER_PROMPT_ID),
    })
    header^.scroll_y = result.scroll_y_out
    header^.scroll_max = result.maximum
    header^.scroll_dragging = result.state_out.is_dragging_thumb
    header^.scroll_drag_off = result.state_out.drag_offset_y
    exercise_header_refine_scroll_route(ui, result, mouse_input)
    return result
}

// Refine pointer and wheel ownership after the prepared scrollbar geometry is known.
exercise_header_refine_scroll_route :: proc(
    ui: ^viewmodel.Euclid_Ui_Runtime_State,
    scroll: uiwidgets.Scroll_Container_Update_Result,
    mouse_input: input.Input_Frame) {
    interaction := &ui^.input.interaction_frame
    point := uiwidgets.input_frame_mouse_position(mouse_input)
    over_track := scroll.scrollbar.has_scrollbar &&
        geometry.rectangle_contains(scroll.scrollbar.track_rect, point)
    target := viewmodel.ui_interaction_target(
        .Scrollbar, .None, EXERCISE_HEADER_SCROLLBAR_ID)
    if over_track {
        interaction^.hover = target
    }
    capture := interaction^.pointer_capture
    capture_allows := capture.kind == .None ||
        capture.kind == .Scrollbar && capture.id == EXERCISE_HEADER_SCROLLBAR_ID
    if scroll.pointer_reserved && capture_allows {
        interaction^.pointer_target = target
    }
    if over_track && mouse_input.mouse_wheel_delta != 0 &&
        capture.kind == .None {
        interaction^.wheel_target = target
    }
    viewmodel.ui_refresh_surface_interaction(interaction)
}

// Publish the full plain-text prompt and its current scroll range to accessibility.
exercise_header_register_prompt :: proc(
    state: ^core.Euclid_General_State, layout: Exercise_Header_Layout,
    source: string, scroll: uiwidgets.Scroll_Container_Update_Result) {
    actions: viewmodel.Ui_Node_Action_Set = {.Focus}
    if layout.expanded {
        actions += {.Scroll}
    }
    _ = uisemantics.semantic_register_control(
        state^.ui_runtime.semantic_focus, {
            id = uisemantics.semantic_control_id(
                .Animation_Control, EXERCISE_HEADER_PROMPT_ID),
            role = .Document,
            states = {.Visible, .Enabled, .Focusable},
            actions = actions,
            region = .Animation_Overlay,
            bounds = layout.slots.panel,
            clip_bounds = geometry.Rectangle(
                state^.ui_runtime.layout.ui_regions.world_rect),
            numeric_range = {
                minimum = f64(scroll.minimum),
                maximum = f64(scroll.maximum),
                current = f64(scroll.scroll_y_out),
                step = f64(scroll.step),
                orientation = .Vertical,
                present = layout.expanded,
            },
            label = "Exercise instructions",
            value = source,
        })
}

// Prepare expanded controls and commit their transport and collection actions.
prepare_animation_overlay :: proc(
    state: ^core.Euclid_General_State, mouse_input: input.Input_Frame,
    favorite_target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    prepared: ^Animation_Control_Preparation) {
    slots := prepared.slots
    refresh, pause := prepare_animation_transport_controls(
        state, slots, mouse_input)
    speed, speed_locked := prepare_animation_speed_control(state, slots, mouse_input)
    favorite, favorite_active := prepare_animation_favorite_control(
        state, favorite_target, slots, mouse_input)
    membership := prepare_animation_membership_control(
        state, slots, mouse_input, prepared.membership_visible)
    hit: Animation_Control_Hit = {
        refresh_requested = refresh.action.activated,
        toggle_pause_requested = pause.action.activated,
        cycle_speed_requested = speed.action.activated,
    }
    apply_animation_control_hit(state, hit)
    if favorite.action.activated {
        if updated, accepted := toggle_animation_favorite(state, favorite_target);
            accepted {
            favorite_active = updated
        }
    }
    prepared.refresh = refresh
    prepared.pause = pause
    prepared.speed = speed
    prepared.speed_locked = speed_locked
    prepared.favorite_active = favorite_active
    prepared.favorite = favorite
    prepared.membership = membership
}

// Toggle overlay visibility without changing playback or collection membership.
prepare_animation_visibility_control :: proc(
    state: ^core.Euclid_General_State, slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> uiwidgets.Icon_Button_Result {
    label := contentdata.Content_Message_Id.Animation_Hide_Controls
    if state.ui_runtime.playback.controls_hidden {
        label = .Animation_Show_Controls
    }
    result := prepare_animation_control_button(&state.ui_runtime, {
        id = ANIMATION_VISIBILITY_BUTTON_ID,
        rect = slots.eye,
        icon_id = .None,
        label = viewmessages.shell_message(state, label),
        order = 5,
    }, mouse_input, slots.eye)
    if result.action.activated {
        state.ui_runtime.playback.controls_hidden =
            !state.ui_runtime.playback.controls_hidden
        if state.ui_runtime.playback.controls_hidden {
            animation_controls_retire_overlay(state)
        }
    }
    return result
}

// Retire ownership when the completed-only control is no longer eligible.
animation_inspection_view_retire :: proc(
    state: ^core.Euclid_General_State, eye_available: bool) {
    runtime := &state^.ui_runtime
    owner_id := uisemantics.semantic_control_id(
        .Animation_Control, ANIMATION_INSPECTION_VIEW_BUTTON_ID)
    press := &runtime^.input.press_owner
    if press^.active && press^.kind == .Icon_Button &&
        press^.id == ANIMATION_INSPECTION_VIEW_BUTTON_ID {
        press^ = {}
    }
    if runtime^.tooltip.shown.owner == owner_id {
        runtime^.tooltip.visible = false
        uioverlay.tooltip_dismiss(&runtime^.tooltip, owner_id)
    }
    focus := runtime^.semantic_focus
    if focus == nil || focus^.logical_focus != owner_id {
        return
    }
    focus^.logical_focus = {}
    if eye_available {
        focus^.logical_focus = uisemantics.semantic_control_id(
            .Animation_Control, ANIMATION_VISIBILITY_BUTTON_ID)
    }
}

// Retire hidden popup, press and tooltip owners before their controls are prepared.
animation_controls_retire_overlay :: proc(state: ^core.Euclid_General_State) {
    runtime := &state.ui_runtime
    focus := runtime.semantic_focus
    transfer := focus != nil &&
        (focus.logical_focus.domain == .Animation_Control ||
            focus.logical_focus.domain == .Collection_Membership)
    uioverlay.membership_close(state, false)
    owner := &runtime.input.press_owner
    header := &state.exercise_header
    if owner.active && owner.kind == .Scrollbar &&
        owner.id == EXERCISE_HEADER_SCROLLBAR_ID {
        uiwidgets.scroll_container_release_press(
            owner, EXERCISE_HEADER_SCROLLBAR_ID,
            &header.scroll_dragging, &header.scroll_drag_off)
    }
    if owner.active && animation_control_id(owner.id) {
        owner^ = {}
    }
    if runtime.tooltip.shown.owner.domain == .Animation_Control {
        runtime.tooltip.visible = false
        uioverlay.tooltip_dismiss(&runtime.tooltip, runtime.tooltip.shown.owner)
    }
    if transfer {
        focus.logical_focus = uisemantics.semantic_control_id(
            .Animation_Control, ANIMATION_VISIBILITY_BUTTON_ID)
    }
}

// Open a selection-bound destination popup from the star-adjacent ellipsis.
prepare_animation_membership_control :: proc(
    state: ^core.Euclid_General_State, slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame,
    visible: bool) -> uiwidgets.Icon_Button_Result {
    if !visible {
        return {}
    }
    result := prepare_animation_control_button(&state.ui_runtime, {
        id = ANIMATION_MEMBERSHIP_BUTTON_ID,
        rect = slots.membership,
        icon_id = .None,
        label = viewmessages.shell_message(state, .Animation_Add_Collections),
        order = 4,
    }, mouse_input, slots.favorite_panel)
    if result.action.activated {
        _ = uioverlay.membership_open(state, slots.membership)
    }
    return result
}

// Publish current rate and disable all speed activation routes during GIF capture.
prepare_animation_speed_control :: proc(
    state: ^core.Euclid_General_State, slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> (uiwidgets.Icon_Button_Result, bool) {
    locked := capturemodel.gif_capture_locks_playback_rate(
        state.gif_capture_status.gif_capture_phase,
        state.gif_capture_status.save_gif_requested)
    label := contentdata.Content_Message_Id.Animation_Speed_Normal
    if locked {
        label = .Animation_Speed_Capture
    } else if state.ui_runtime.playback.completed {
        label = .Animation_Completed
    } else if state.ui_runtime.playback.construction_paused {
        label = .Animation_Show_Completed
        if state.ui_runtime.playback.completion_failed {
            label = .Animation_Completion_Failed
        }
    } else {
        switch state.ui_runtime.playback.rate {
        case .Normal:
        case .Double:
            label = .Animation_Speed_Double
        case .Quadruple:
            label = .Animation_Speed_Quadruple
        }
    }
    result := prepare_animation_control_button(&state.ui_runtime, {
        id = ANIMATION_SPEED_BUTTON_ID,
        rect = slots.speed,
        icon_id = .None,
        label = viewmessages.shell_message(state, label),
        order = 2,
    }, mouse_input, slots.panel,
        !locked && !state.ui_runtime.playback.completed &&
            !state.ui_runtime.playback.completion_requested)
    return result, locked
}

// Admit transport intent before it mutates the selected animation lifecycle.
animation_control_admit_continuation :: proc(
    state: ^core.Euclid_General_State, hit: Animation_Control_Hit) -> bool {
    ui_runtime := &state^.ui_runtime
    continuation: viewmodel.Ui_Inspection_View_Continuation
    if hit.refresh_requested {
        continuation.kind = .Restart
    } else if hit.toggle_pause_requested {
        continuation.kind = .Play
    }
    if continuation.kind == .None {
        return true
    }
    admission := viewmodel.inspection_view_admit_action(
        &ui_runtime^.inspection_view, &state^.iso_scale,
        &ui_runtime^.playback, continuation)
    if admission == .Deferred {
        ui_runtime^.playback.completion_failed = false
        return false
    }
    if admission == .Rejected {
        ui_runtime^.playback.completion_failed = true
        log.warn("animation_transport_rejected_during_inspection_return")
        return false
    }
    return true
}

// Apply reset and pause requests to their display-owned animation state.
apply_animation_control_hit :: proc(
    state: ^core.Euclid_General_State,
    hit: Animation_Control_Hit) {
    if !animation_control_admit_continuation(state, hit) {
        return
    }
    ui_runtime := &state^.ui_runtime
    if hit.refresh_requested {
        cancel_gif_capture_if_paused_mid_capture(state, ui_runtime)
    }
    if hit.refresh_requested || (hit.toggle_pause_requested &&
        (ui_runtime^.playback.completed || ui_runtime^.playback.completion_requested ||
         ui_runtime^.playback.completion_initial)) {
        if !recording.playback_request_recording_restart(
            &state^.animation_recording_playback,
            ui_runtime^.playback.recording_placement_id) {
            state^.julia_interface^.pending_animation_reset = true
        }
        ui_runtime^.playback.completed = false
        ui_runtime^.playback.completion_requested = false
        ui_runtime^.playback.completion_failed = false
        ui_runtime^.playback.completion_initial = false
    }
    if hit.refresh_requested {
        ui_runtime^.playback.construction_paused = false
    }
    if hit.toggle_pause_requested {
        ui_runtime^.playback.construction_paused =
            !ui_runtime^.playback.construction_paused
        ui_runtime^.playback.completion_failed = false
    }
    if hit.cycle_speed_requested {
        apply_animation_fast_forward(state)
    }
}

// Cycle remembered speed during playback or request the held completed figure.
apply_animation_fast_forward :: proc(state: ^core.Euclid_General_State) {
    playback := &state^.ui_runtime.playback
    if capturemodel.gif_capture_locks_playback_rate(
        state.gif_capture_status.gif_capture_phase,
        state.gif_capture_status.save_gif_requested) {
        log.warn("animation_speed_change_rejected_during_capture")
    } else if playback.construction_paused {
        if !playback.completed {
            playback.completion_requested = true
            playback.completion_failed = false
        }
    } else {
        playback.rate = animationmodel.playback_rate_next(playback.rate)
    }
}

// Cancel an in-flight GIF capture when refresh interrupts a paused capture.
cancel_gif_capture_if_paused_mid_capture :: proc(
    state: ^core.Euclid_General_State,
    ui_runtime: ^viewmodel.Euclid_Ui_Runtime_State) {
    if !ui_runtime^.playback.construction_paused {
        return
    }
    phase := state^.gif_capture_status.gif_capture_phase
    if phase == .Armed || phase == .Recording || phase == .Finalizing {
        viewcapture.cancel_gif_capture_with_note(state,
            viewmessages.shell_message(state, .Gif_Cancelled_During_Pause))
    }
}

// draw_encoded_refresh_glyph encodes the two-arrow refresh symbol.
draw_encoded_refresh_glyph :: proc(
    encoder: ^native.Draw_Encoder, rectangle: geometry.Rectangle,
    draw_color: color.Color_RGBA8) {
    center: geometry.Vector2 = {rectangle.x + rectangle.width * 0.5,
        rectangle.y + rectangle.height * 0.5}
    radius := min(rectangle.width, rectangle.height) * 0.34
    starts: [2]f32 = {math.PI / 3.0, math.PI * (4.0 / 3.0)}
    ends: [2]f32 = {math.PI * (10.0 / 9.0), math.PI * (19.0 / 9.0)}
    for arc_index in 0..<2 {
        previous := center +
            geometry.Vector2{
                radius * f32(math.cos(f64(starts[arc_index]))),
                radius * f32(math.sin(f64(starts[arc_index]))),
            }
        for segment in 1..=10 {
            angle := starts[arc_index] +
                (ends[arc_index] - starts[arc_index]) * f32(segment) / 10
            current := center + geometry.Vector2{radius * f32(math.cos(f64(angle))),
                radius * f32(math.sin(f64(angle)))}
            _ = native.draw_encoder_line(encoder, previous, current, 1.6, draw_color)
            previous = current
        }
        radial: geometry.Vector2 = {f32(math.cos(f64(ends[arc_index]))),
            f32(math.sin(f64(ends[arc_index])))}
        tangent: geometry.Vector2 = {-radial.y, radial.x}
        head_base := previous - tangent * (radius * 0.32)
        head_wing := radial * (radius * 0.24)
        _ = native.draw_encoder_line(
            encoder, head_base + head_wing, previous, 1.6, draw_color)
        _ = native.draw_encoder_line(
            encoder, head_base - head_wing, previous, 1.6, draw_color)
    }
}

// draw_encoded_control_glyph encodes one refresh, pause, or play symbol.
draw_encoded_control_glyph :: proc(
    encoder: ^native.Draw_Encoder, icon: uiwidgets.Icon_Button_Id,
    rectangle: geometry.Rectangle, draw_color: color.Color_RGBA8,
    favorite_active := false) {
    if icon == .Star {
        draw_encoded_favorite_star(encoder, rectangle, draw_color, favorite_active)
        return
    }
    if icon == .Refresh {
        draw_encoded_refresh_glyph(encoder, rectangle, draw_color)
        return
    }
    if icon == .Pause {
        width := max(f32(2), rectangle.width * 0.18)
        gap := max(f32(2), rectangle.width * 0.14)
        left := rectangle.x + (rectangle.width - width * 2 - gap) * 0.5
        top := rectangle.y + rectangle.height * 0.24
        height := rectangle.height * 0.52
        _ = native.draw_encoder_rectangle(encoder, {
            x = left,
            y = top,
            width = width,
            height = height,
        }, draw_color)
        _ = native.draw_encoder_rectangle(encoder, {
            x = left + width + gap,
            y = top,
            width = width,
            height = height,
        }, draw_color)
        return
    }
    if icon == .Play {
        _ = native.draw_encoder_triangle(encoder,
            {rectangle.x + rectangle.width * 0.34, rectangle.y + rectangle.height * 0.24},
            {rectangle.x + rectangle.width * 0.34, rectangle.y + rectangle.height * 0.76},
            {rectangle.x + rectangle.width * 0.72, rectangle.y + rectangle.height * 0.5},
            draw_color)
    }
}

// Draw one outlined or filled five-point Favorites star.
draw_encoded_favorite_star :: proc(
    encoder: ^native.Draw_Encoder,
    rectangle: geometry.Rectangle,
    outline_color: color.Color_RGBA8,
    active: bool) {
    center: geometry.Vector2 = {
        rectangle.x + rectangle.width * 0.5,
        rectangle.y + rectangle.height * 0.5,
    }
    outer_radius := min(rectangle.width, rectangle.height) * 0.38
    inner_radius := outer_radius * 0.44
    vertices: [10]geometry.Vector2
    for index in 0..<len(vertices) {
        angle := -math.PI * 0.5 + math.PI * f64(index) / 5
        radius := outer_radius
        if index % 2 != 0 {
            radius = inner_radius
        }
        vertices[index] = center + geometry.Vector2{
            radius * f32(math.cos(angle)), radius * f32(math.sin(angle))}
    }
    if active {
        for index in 0..<len(vertices) {
            next := (index + 1) % len(vertices)
            _ = native.draw_encoder_triangle(
                encoder, center, vertices[index], vertices[next],
                theme.ANIMATION_FAVORITE_COLOR)
        }
        return
    }
    line_width := max(f32(1), min(rectangle.width, rectangle.height) * 0.055)
    for index in 0..<len(vertices) {
        next := (index + 1) % len(vertices)
        _ = native.draw_encoder_line(
            encoder, vertices[index], vertices[next], line_width, outline_color)
    }
}

// Encode one atomic rounded fill; disjoint fan triangles keep alpha uniform.
draw_encoded_animation_control_hover :: proc(
    encoder: ^native.Draw_Encoder,
    rectangle: geometry.Rectangle,
    draw_color: color.Color_RGBA8) {
    shape := animation_control_hover_geometry(rectangle)
    if shape.radius <= 0 {
        return
    }
    positions: [ANIMATION_CONTROL_HOVER_POINTS + 1]geometry.Vector2
    indices: [ANIMATION_CONTROL_HOVER_POINTS * 3]u32
    positions[0] = shape.center
    for point, index in shape.boundary {
        positions[index + 1] = point
        indices[index * 3] = 0
        indices[index * 3 + 1] = u32(index + 1)
        indices[index * 3 + 2] = u32((index + 1) % len(shape.boundary) + 1)
    }
    _ = native.draw_encoder_commit(
        encoder, positions[:], indices[:], draw_color, {
            pipeline = .Colored,
        })
}

// Draw the animation-control backing state below its existing glyph.
draw_encoded_animation_control_backing :: proc(
    encoder: ^native.Draw_Encoder,
    rectangle: geometry.Rectangle,
    hovered, pressed: bool,
    toggle_active: bool) -> color.Color_RGBA8 {
    draw_color := theme.draw_color(encoder, .Text)
    if hovered {
        draw_encoded_animation_control_hover(encoder, rectangle, theme.UI_HOVER_COLOR)
    }
    if pressed || toggle_active {
        _ = native.draw_encoder_rectangle(
            encoder, rectangle, theme.draw_color(encoder, .Selection_Background))
        draw_color = theme.draw_color(encoder, .Selection_Text)
    }
    return draw_color
}

// Draw matching background and border chrome for either animation-control group.
draw_encoded_animation_control_panel :: proc(
    encoder: ^native.Draw_Encoder, panel: geometry.Rectangle,
    scale := f32(1)) {
    _ = uiwidgets.surface_shadow_draw(encoder, panel, .Medium)
    _ = native.draw_encoder_rectangle(encoder, panel, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, panel, scale, theme.UI_BORDER_COLOR)
}

// Encode the prepared overlay with font-independent transport and visibility glyphs.
draw_encoded_animation_controls :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation) {
    draw_encoded_exercise_header(state, encoder, prepared.exercise_header)
    if !prepared.visible {
        return
    }
    control_scale := theme.ui_control_size_scale(
        state.ui_runtime.preferences.values.interface.control_size_percent)
    draw_encoded_animation_eye(encoder, prepared.eye,
        state.ui_runtime.playback.controls_hidden)
    draw_encoded_animation_inspection_view(state, encoder, prepared)
    if !prepared.overlay_visible {
        return
    }
    draw_encoded_animation_transport(state, encoder, prepared)
    if prepared.favorite_visible {
        draw_encoded_animation_control_panel(
            encoder, prepared.slots.favorite_panel, control_scale)
        _ = draw_encoded_animation_control_backing(
            encoder, prepared.slots.favorite, prepared.favorite.hovered,
            prepared.favorite.pressed, false)
        draw_encoded_control_glyph(
            encoder, .Star, prepared.favorite.icon_drawn_rect,
            theme.draw_color(encoder, .Text), prepared.favorite_active)
    }
    if prepared.membership_visible {
        draw_encoded_membership_control(encoder, prepared)
    }
}

// Draw the completed-figure view control before any hidden-overlay return.
draw_encoded_animation_inspection_view :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation) {
    status := prepared.inspection_view_status
    if !status.visible {
        return
    }
    tint := draw_encoded_animation_control_backing(
        encoder, prepared.slots.inspection_view,
        prepared.inspection_view.hovered, prepared.inspection_view.pressed,
        status.target_top)
    if !status.enabled {
        tint = theme.draw_color(encoder, .Disabled_Text)
    }
    points := animation_inspection_view_glyph_points(
        prepared.inspection_view.icon_drawn_rect, state.iso_scale.view_progress)
    weight := max(f32(1.5), min(
        prepared.inspection_view.icon_drawn_rect.width,
        prepared.inspection_view.icon_drawn_rect.height) * 0.07)
    for index in 0..<4 {
        next := (index + 1) % 4
        _ = native.draw_encoder_line(
            encoder, points[index], points[next], weight, tint)
    }
}

// Interpolate the inspection glyph from an isometric diamond to a square.
animation_inspection_view_glyph_points :: proc(
    rectangle: geometry.Rectangle, progress: f32) -> [4]geometry.Vector2 {
    center: geometry.Vector2 = {
        rectangle.x + rectangle.width * 0.5,
        rectangle.y + rectangle.height * 0.5,
    }
    half_width := rectangle.width * 0.28
    half_height := rectangle.height * 0.28
    diamond: [4]geometry.Vector2 = {
        {center.x, center.y - half_height},
        {center.x + half_width, center.y},
        {center.x, center.y + half_height},
        {center.x - half_width, center.y},
    }
    square: [4]geometry.Vector2 = {
        {center.x - half_width, center.y - half_height},
        {center.x + half_width, center.y - half_height},
        {center.x + half_width, center.y + half_height},
        {center.x - half_width, center.y + half_height},
    }
    amount := max(f32(0), min(f32(1), progress))
    result: [4]geometry.Vector2
    for index in 0..<4 {
        result[index] = diamond[index] +
            (square[index] - diamond[index]) * amount
    }
    return result
}

// Draw a bounded one-line preview and close control in the shared board-control style.
draw_encoded_exercise_header :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Exercise_Header_Preparation) {
    if !prepared.visible {
        return
    }
    scale := theme.ui_control_size_scale(
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    _ = native.draw_encoder_push_scissor(encoder,
        geometry.Rectangle(state^.ui_runtime.layout.ui_regions.world_rect))
    draw_encoded_animation_control_panel(
        encoder, prepared.layout.slots.panel, scale)
    draw_encoded_exercise_header_row(state, encoder, prepared)
    draw_encoded_exercise_header_content(state, encoder, prepared)
    _ = native.draw_encoder_pop_scissor(encoder)
}

// Draw a one-line preview or expanded title and the two accessible controls.
draw_encoded_exercise_header_row :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Exercise_Header_Preparation) {
    slots := prepared.layout.slots
    percent := state^.ui_runtime.preferences.values.interface.text_size_percent
    if slots.text.width > 0 {
        _ = native.draw_encoder_push_scissor(encoder, slots.text)
        text := "Exercise instructions"
        if !prepared.layout.expanded {
            count := min(state^.exercise_header.count, prepared.layout.preview_length)
            text = string(state^.exercise_header.text[:count])
        }
        viewtext.draw_encoded_label(&state^.font_cache, encoder, text,
            slots.text.x,
            slots.panel.y + (slots.panel.height-theme.ui_font_size(percent))*0.5)
        _ = native.draw_encoder_pop_scissor(encoder)
    }
    if prepared.layout.overflow {
        draw_encoded_exercise_header_disclosure(
            encoder, slots.disclosure, prepared.disclosure_button,
            prepared.layout.expanded)
    }
    draw_encoded_exercise_header_close(
        encoder, prepared.close_button.icon_drawn_rect,
        prepared.close_button, slots.close)
}

// Draw the wrapped body, its bounded viewport, and its shared scrollbar.
draw_encoded_exercise_header_content :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Exercise_Header_Preparation) {
    if !prepared.layout.expanded || prepared.layout.slots.content.height <= 0 {
        return
    }
    slots := prepared.layout.slots
    percent := state^.ui_runtime.preferences.values.interface.text_size_percent
    source := string(state^.exercise_header.text[:state^.exercise_header.count])
    _ = native.draw_encoder_push_scissor(encoder, slots.content)
    viewtext.draw_wrapped_text_content(source, {
        encoder = encoder,
        panel = slots.content,
        scroll_y = prepared.scroll.scroll_y_out,
        font = view_font.cache_borrow(&state^.font_cache, .Regular),
        text_padding = theme.ui_scaled_metric(theme.TEXT_PADDING, percent),
        text_row_height = theme.ui_scaled_metric(theme.TEXT_ROW_HEIGHT, percent),
        text_color = theme.draw_color(encoder, .Text),
        wrap_advance = theme.ui_scaled_metric(theme.TEXT_WRAP_ADVANCE, percent),
        font_size = theme.ui_font_size(percent),
        font_cache = &state^.font_cache,
        font_key = .Regular,
    })
    _ = native.draw_encoder_pop_scissor(encoder)
    uiwidgets.draw_encoded_scrollbar(encoder, prepared.scroll.scrollbar)
}

// Draw the directional chevron while preserving the registered button state.
draw_encoded_exercise_header_disclosure :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    button: uiwidgets.Icon_Button_Result, expanded: bool) {
    tint := draw_encoded_animation_control_backing(
        encoder, rect, button.hovered, button.pressed, expanded)
    glyph := button.icon_drawn_rect
    inset := min(glyph.width, glyph.height)*0.3
    center: geometry.Vector2 = {
        glyph.x+glyph.width*0.5, glyph.y+glyph.height*0.5}
    first, second, third: geometry.Vector2
    if expanded {
        first = {center.x-inset, center.y-inset*0.5}
        second = center
        third = {center.x+inset, center.y-inset*0.5}
        _ = native.draw_encoder_line(encoder, first, second, 2, tint)
        _ = native.draw_encoder_line(encoder, second, third, 2, tint)
        return
    }
    first = {center.x-inset*0.5, center.y-inset}
    second = center
    third = {center.x-inset*0.5, center.y+inset}
    _ = native.draw_encoder_line(encoder, first, second, 2, tint)
    _ = native.draw_encoder_line(encoder, second, third, 2, tint)
}

// Draw the shared close control as an X inside its captured button geometry.
draw_encoded_exercise_header_close :: proc(
    encoder: ^native.Draw_Encoder,
    rect: geometry.Rectangle,
    button: uiwidgets.Icon_Button_Result,
    slot: geometry.Rectangle) {
    if slot.width <= 0 || slot.height <= 0 {
        return
    }
    tint := draw_encoded_animation_control_backing(
        encoder, slot, button.hovered, button.pressed, false)
    inset := min(rect.width, rect.height) * 0.28
    weight := max(f32(1), min(rect.width, rect.height) * 0.07)
    first: geometry.Vector2 = {rect.x + inset, rect.y + inset}
    second: geometry.Vector2 = {
        rect.x + rect.width - inset, rect.y + rect.height - inset,
    }
    third: geometry.Vector2 = {rect.x + rect.width - inset, rect.y + inset}
    fourth: geometry.Vector2 = {rect.x + inset, rect.y + rect.height - inset}
    _ = native.draw_encoder_line(encoder, first, second, weight, tint)
    _ = native.draw_encoder_line(encoder, third, fourth, weight, tint)
}

// Encode the transport panel and its restart, pause and speed controls.
draw_encoded_animation_transport :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation) {
    draw_encoded_animation_control_panel(
        encoder, prepared.slots.panel,
        theme.ui_control_size_scale(
            state^.ui_runtime.preferences.values.interface.control_size_percent))
    results: [2]uiwidgets.Icon_Button_Result = {prepared.refresh, prepared.pause}
    icons: [2]uiwidgets.Icon_Button_Id = {.Refresh,
        state^.ui_runtime.playback.construction_paused ? .Play : .Pause}
    slots: [2]geometry.Rectangle = {prepared.slots.refresh, prepared.slots.pause}
    for index in 0..<2 {
        toggle_active := index == 1 && state^.ui_runtime.playback.construction_paused
        draw_color := draw_encoded_animation_control_backing(
            encoder, slots[index], results[index].hovered,
            results[index].pressed, toggle_active)
        draw_encoded_control_glyph(
            encoder, icons[index], results[index].icon_drawn_rect, draw_color)
    }
    draw_encoded_animation_speed(state, encoder, prepared)
}

// Draw one compact speed button using the same slot size as restart and pause.
draw_encoded_animation_speed :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation) {
    rect := prepared.slots.speed
    tint := draw_encoded_animation_control_backing(encoder, rect,
        prepared.speed.hovered, prepared.speed.pressed, false)
    if prepared.speed_locked {
        tint = theme.draw_color(encoder, .Disabled_Text)
    }
    rate := capturemodel.gif_capture_playback_rate(state.ui_runtime.playback.rate,
        state.gif_capture_status.gif_capture_phase,
        state.gif_capture_status.save_gif_requested)
    scale := prepared.slots.speed.width / theme.ANIMATION_CONTROL_BUTTON_SIZE
    if state.ui_runtime.playback.construction_paused {
        draw_encoded_completed_glyph(
            encoder, prepared.speed.icon_drawn_rect, tint, scale)
    } else {
        draw_encoded_speed_glyph(
            encoder, prepared.speed.icon_drawn_rect, tint, rate, scale)
    }
}

// Show fast-forward with an end stop while the control means completed form.
draw_encoded_completed_glyph :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    tint: color.Color_RGBA8, scale: f32) {
    for index in 0..<2 {
        x := rect.x + rect.width*(0.08 + f32(index)*0.30)
        _ = native.draw_encoder_triangle(encoder,
            {x, rect.y + rect.height*0.20}, {x, rect.y + rect.height*0.78},
            {x + rect.width*0.29, rect.y + rect.height*0.49}, tint)
    }
    _ = native.draw_encoder_line(encoder,
        {rect.x + rect.width*0.85, rect.y + rect.height*0.20},
        {rect.x + rect.width*0.85, rect.y + rect.height*0.78}, 2*scale, tint)
}

// Encode crossed-out fast-forward at normal speed, otherwise an inset circular rate badge.
draw_encoded_speed_glyph :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    tint: color.Color_RGBA8, rate: animationmodel.Playback_Rate,
    scale := f32(1)) {
    for index in 0..<2 {
        x := rect.x + rect.width*(0.12 + f32(index)*0.36)
        _ = native.draw_encoder_triangle(encoder,
            {x, rect.y + rect.height*0.20},
            {x, rect.y + rect.height*0.72},
            {x + rect.width*0.34, rect.y + rect.height*0.46}, tint)
    }
    if rate == .Normal {
        _ = native.draw_encoder_line(encoder,
            {rect.x + rect.width*0.18, rect.y + rect.height*0.12},
            {rect.x + rect.width*0.86, rect.y + rect.height*0.84}, 1.8*scale, tint)
    } else {
        draw_encoded_playback_badge(encoder, rect, tint, rate)
    }
}

// Draw a contrasting 2 or 4 inside the glyph's bottom-right circle without font residency.
draw_encoded_playback_badge :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    tint: color.Color_RGBA8, rate: animationmodel.Playback_Rate) {
    radius := min(rect.width, rect.height)*0.25
    center: geometry.Vector2 = {rect.x + rect.width*0.75, rect.y + rect.height*0.75}
    ink := theme.UI_COMPONENT_BACKGROUND_COLOR
    _ = native.draw_encoder_circle(encoder, center, radius + 1, ink)
    _ = native.draw_encoder_circle(encoder, center, radius, tint)
    points: [6]geometry.Vector2 = {
        {-0.32, -0.48}, {0.32, -0.48}, {0.32, 0},
        {-0.32, 0}, {-0.32, 0.48}, {0.32, 0.48},
    }
    if rate == .Quadruple {
        points = {{-0.32, -0.48}, {-0.32, 0}, {0.32, 0},
            {0.32, -0.48}, {0.32, 0.48}, {0.32, 0.48}}
    }
    for index in 0..<len(points)-1 {
        if points[index] != points[index + 1] {
            _ = native.draw_encoder_line(encoder, center + points[index]*radius,
                center + points[index + 1]*radius, max(f32(1), radius*0.18), ink)
        }
    }
}

// Encode a borderless eye with a diagonal slash only while controls are hidden.
draw_encoded_animation_eye :: proc(
    encoder: ^native.Draw_Encoder,
    result: uiwidgets.Icon_Button_Result, hidden: bool) {
    scale := result.control_geometry.bounds.width /
        theme.ANIMATION_CONTROL_BUTTON_SIZE
    tint := draw_encoded_animation_control_backing(encoder,
        result.control_geometry.bounds, result.hovered, result.pressed, false)
    rect := result.icon_drawn_rect
    center: geometry.Vector2 = {rect.x + rect.width*0.5, rect.y + rect.height*0.5}
    for side in 0..<2 {
        previous: geometry.Vector2 = {rect.x + rect.width*0.12, center.y}
        for step in 1..=16 {
            t := f32(step)/16
            sign := f32(-1) if side == 0 else f32(1)
            current: geometry.Vector2 = {
                rect.x + rect.width*(0.12 + 0.76*t),
                center.y + sign*rect.height*0.25*f32(math.sin(f64(t)*math.PI)),
            }
            _ = native.draw_encoder_line(encoder, previous, current, 1.6*scale, tint)
            previous = current
        }
    }
    _ = native.draw_encoder_circle(encoder, center, rect.width*0.10, tint)
    if hidden {
        _ = native.draw_encoder_line(encoder,
            {rect.x + rect.width*0.16, rect.y + rect.height*0.16},
            {rect.x + rect.width*0.84, rect.y + rect.height*0.84}, 2*scale, tint)
    }
}

// Draw a vertical ellipsis, preserving the same backing, hit geometry and focus as other controls.
draw_encoded_membership_control :: proc(
    encoder: ^native.Draw_Encoder, prepared: Animation_Control_Preparation) {
    tint := draw_encoded_animation_control_backing(encoder, prepared.slots.membership,
        prepared.membership.hovered, prepared.membership.pressed, false)
    rect := prepared.membership.icon_drawn_rect
    for index in 0..<3 {
        _ = native.draw_encoder_rectangle(encoder, {
            x = rect.x + rect.width*0.5 - 1.5,
            y = rect.y + rect.height*(0.25 + f32(index)*0.25) - 1.5,
            width = 3,
            height = 3,
        }, tint)
    }
}
