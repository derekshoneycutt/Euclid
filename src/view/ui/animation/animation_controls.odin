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
import projection "../../world/projection"
import viewzoom "../../zoom"
import builderui "../builder"
import uilibrary "../library"
import juliahost "../../../bridge/host"

ANIMATION_REFRESH_BUTTON_ID :: 2101
ANIMATION_PAUSE_BUTTON_ID :: 2102
ANIMATION_FAVORITE_BUTTON_ID :: 2103
ANIMATION_MEMBERSHIP_BUTTON_ID :: uioverlay.MEMBERSHIP_CONTROL_ID
ANIMATION_VISIBILITY_BUTTON_ID :: 2105
ANIMATION_SPEED_BUTTON_ID :: 2106
ANIMATION_INSPECTION_VIEW_BUTTON_ID :: 2107
ANIMATION_ZOOM_SLIDER_ID :: 2111
ANIMATION_EDIT_BUTTON_ID :: 2114
ANIMATION_EDIT_SAVE_BUTTON_ID :: viewmodel.ANIMATION_EDIT_SAVE_BUTTON_ID
ANIMATION_EDIT_CANCEL_BUTTON_ID :: 2116
ANIMATION_EDIT_NAME_INPUT_ID :: viewmodel.ANIMATION_EDIT_NAME_INPUT_ID
ANIMATION_EDIT_NAME_TEXT_RUN_ID :: 2118
BUILDER_RECORD_BUTTON_ID :: viewmodel.BUILDER_RECORD_BUTTON_ID
BUILDER_SAVE_BUTTON_ID :: viewmodel.BUILDER_SAVE_BUTTON_ID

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
    zoom_panel: geometry.Rectangle,
    builder_panel: geometry.Rectangle,
    builder_record: geometry.Rectangle,
    builder_save: geometry.Rectangle,
    edit: geometry.Rectangle,
    edit_save: geometry.Rectangle,
    edit_cancel: geometry.Rectangle,
    edit_name: geometry.Rectangle,
    edit_name_clip: geometry.Rectangle,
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
    favorite_confirming: bool,
    favorite: uiwidgets.Icon_Button_Result,
    edit_visible: bool,
    edit: uiwidgets.Icon_Button_Result,
    edit_save: uiwidgets.Icon_Button_Result,
    edit_cancel: uiwidgets.Icon_Button_Result,
    edit_name_params: uiwidgets.Input_Box_Params,
    edit_name: uiwidgets.Input_Box_Result,
    membership_visible: bool,
    membership: uiwidgets.Icon_Button_Result,
    zoom_visible: bool,
    zoom: uiwidgets.Vertical_Integer_Slider_Result,
    builder_record_visible: bool,
    builder_save_visible: bool,
    builder_record: uiwidgets.Icon_Button_Result,
    builder_save: uiwidgets.Icon_Button_Result,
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
    builder_record_requested: bool,
    builder_save_requested: bool,
}

Animation_Overlay_Controls :: struct {
    refresh: uiwidgets.Icon_Button_Result,
    pause: uiwidgets.Icon_Button_Result,
    speed: uiwidgets.Icon_Button_Result,
    speed_locked: bool,
    favorite: uiwidgets.Icon_Button_Result,
    favorite_active: bool,
    edit: Prepared_Edit_Controls,
    membership: uiwidgets.Icon_Button_Result,
    zoom: uiwidgets.Vertical_Integer_Slider_Result,
    zoom_visible: bool,
    builder_record: uiwidgets.Icon_Button_Result,
    builder_save: uiwidgets.Icon_Button_Result,
}

Prepared_Edit_Controls :: struct {
    edit: uiwidgets.Icon_Button_Result,
    edit_save: uiwidgets.Icon_Button_Result,
    edit_cancel: uiwidgets.Icon_Button_Result,
    edit_name_params: uiwidgets.Input_Box_Params,
    edit_name: uiwidgets.Input_Box_Result,
}

// Overlay eligibility and session visibility shared by pointer routing.
Animation_Control_Visibility :: struct {
    favorite: bool,
    membership: bool,
    edit_visible: bool,
    edit_active: bool,
    inspection_view: bool,
    zoom: bool,
    hidden: bool,
    exercise_header_visible: bool,
    exercise_header: Exercise_Header_Layout,
    builder_present: bool,
    builder_save_visible: bool,
}

Animation_Edit_Layout_Params :: struct {
    favorite_visible: bool,
    membership_visible: bool,
    edit_active: bool,
    scale: f32,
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
    help: string,
    stable_id: uuid.Identifier,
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

// Share target eligibility between input routing and painted controls.
animation_favorite_available :: proc(state: ^core.Euclid_General_State) -> bool {
    return animation_favorite_target(state^.julia_interface) != nil ||
        uioverlay.saved_recording_selection(state) != nil
}

// Resolve whether the exact open placement supports Board name-and-note editing.
animation_edit_available :: proc(state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked ||
        state^.preferences_runtime.combined_save_pending {
        return false
    }
    entry_id := state^.ui_runtime.library.tree.selected_item_id
    if state^.ui_runtime.playback.recording_placement_id != {} {
        entry_id = state^.ui_runtime.playback.recording_placement_id
    }
    if entry_id == {} {
        return false
    }
    set := &state^.preferences_runtime.collections_state
    identity, failure := collections.placement_identity_for_entry(set, entry_id)
    if failure != .None {
        return false
    }
    placement, placement_failure := collections.placement_resolve(set, identity)
    collection_index := collections.find_collection(set, identity.collection_id)
    note := &state^.ui_runtime.library.collection_note
    note_ready := note^.status == .Ready &&
        note^.identity.collection_id == identity.collection_id &&
        note^.identity.entry_id == identity.entry_id &&
        note^.identity.parent_entry_id == identity.parent_entry_id &&
        note^.generation == state^.animation_memory.generation
    return placement_failure == .None &&
        collection_index >= 0 &&
        uilibrary.library_collection_note_matches_selection(state) &&
        !set^.collections[collection_index].is_read_only && note_ready &&
        ((placement.kind == .Animation && placement.animation_id != {}) ||
         (placement.kind == .Recording && placement.recording_id != {}))
}

// Anchor top-right inspection slots from the shared world-control edge metrics.
animation_layout_corner_slots :: proc(
    world_rect: geometry.Rectangle, edge_inset, button_size, button_gap: f32,
    result: ^Animation_Control_Slots) {
    result^.eye = {
        x = world_rect.x + world_rect.width - edge_inset - button_size,
        y = world_rect.y + edge_inset,
        width = button_size,
        height = button_size,
    }
    result^.inspection_view = {
        x = result^.eye.x,
        y = result^.eye.y + button_size + button_gap,
        width = button_size,
        height = button_size,
    }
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
    result.speed.x += button_size + button_gap
    zoom_height := min(140*scale, max(button_size*2, world_rect.height*0.5))
    result.zoom_panel = {
        x = panel.x,
        y = panel.y-button_gap-zoom_height,
        width = padding*2+button_size,
        height = zoom_height,
    }
    animation_layout_corner_slots(
        world_rect, edge_inset, button_size, button_gap, &result)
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
    slots.edit = slots.favorite
    if membership {
        slots.membership = slots.favorite
        slots.membership.x += extra
    }
}

// Reserve the Pen/Edit cluster and edit-mode Save/Cancel slots in the Board corner.
animation_edit_layout_slots :: proc(
    world: geometry.Rectangle, params: Animation_Edit_Layout_Params,
    slots: ^Animation_Control_Slots) {
    animation_edit_layout_panel(world, params, slots)
    animation_edit_layout_name(world, params, slots)
}

// Reserve the bottom-right Pen/Edit or Save/Cancel slots.
animation_edit_layout_panel :: proc(
    world: geometry.Rectangle, params: Animation_Edit_Layout_Params,
    slots: ^Animation_Control_Slots) {
    button_size := theme.ANIMATION_CONTROL_BUTTON_SIZE * params.scale
    padding := theme.ANIMATION_CONTROL_PADDING * params.scale
    gap := theme.ANIMATION_CONTROL_BUTTON_GAP * params.scale
    slot_count := 2
    if params.edit_active == false && params.favorite_visible {
        slot_count = 1
        if params.membership_visible {
            slot_count = 3
        } else {
            slot_count = 2
        }
    }
    panel_width := padding * 2 + button_size * f32(slot_count) +
        gap * f32(slot_count - 1)
    panel_height := padding * 2 + button_size
    slots.favorite_panel = {
        x = world.x + world.width -
            theme.ANIMATION_CONTROL_EDGE_INSET * params.scale - panel_width,
        y = slots.panel.y,
        width = panel_width,
        height = panel_height,
    }
    if params.edit_active {
        animation_edit_layout_active_slots(
            padding, button_size, gap, slots)
    } else {
        animation_edit_layout_view_slots(
            params, padding, button_size, gap, slots)
    }
}

// Reserve the active Save and Cancel slots in the Board corner.
animation_edit_layout_active_slots :: proc(
    padding, button_size, gap: f32,
    slots: ^Animation_Control_Slots) {
    slots.edit_save = {
        x = slots.favorite_panel.x + padding,
        y = slots.panel.y + padding,
        width = button_size,
        height = button_size,
    }
    slots.edit_cancel = slots.edit_save
    slots.edit_cancel.x += button_size + gap
}

// Reserve Pen, Star, and Ellipsis slots in the Board corner.
animation_edit_layout_view_slots :: proc(
    params: Animation_Edit_Layout_Params,
    padding, button_size, gap: f32,
    slots: ^Animation_Control_Slots) {
    slots.edit = {
        x = slots.favorite_panel.x + padding,
        y = slots.panel.y + padding,
        width = button_size,
        height = button_size,
    }
    if params.favorite_visible {
        slots.favorite = slots.edit
        slots.favorite.x += button_size + gap
    }
    if params.membership_visible {
        slots.membership = slots.favorite
        slots.membership.x += button_size + gap
    }
}

// Reserve the compact Board Name input directly above the edit cluster.
animation_edit_layout_name :: proc(
    world: geometry.Rectangle, params: Animation_Edit_Layout_Params,
    slots: ^Animation_Control_Slots) {
    gap := theme.ANIMATION_CONTROL_BUTTON_GAP * params.scale
    name_width := min(f32(240) * params.scale,
        world.width - theme.ANIMATION_CONTROL_EDGE_INSET * params.scale)
    name_height := theme.ANIMATION_CONTROL_BUTTON_SIZE * params.scale * 0.75
    slots.edit_name = {
        x = slots.favorite_panel.x + slots.favorite_panel.width - name_width,
        y = slots.favorite_panel.y - gap - name_height,
        width = name_width,
        height = name_height,
    }
    slots.edit_name_clip = slots.edit_name
}

// Reuse the bottom-right collection panel geometry for Builder record/save slots.
animation_builder_layout_slots :: proc(
    world: geometry.Rectangle, save_visible: bool, scale: f32,
    slots: ^Animation_Control_Slots) {
    height := slots.panel.height
    extra :=
        (theme.ANIMATION_CONTROL_BUTTON_SIZE + theme.ANIMATION_CONTROL_BUTTON_GAP) * scale
    width := height
    if save_visible {
        width += extra
    }
    slots.builder_panel = {
        x = world.x + world.width - theme.ANIMATION_CONTROL_EDGE_INSET * scale - width,
        y = slots.panel.y,
        width = width,
        height = height,
    }
    slots.builder_record = {
        x = slots.builder_panel.x + theme.ANIMATION_CONTROL_PADDING,
        y = slots.panel.y + theme.ANIMATION_CONTROL_PADDING,
        width = theme.ANIMATION_CONTROL_BUTTON_SIZE * scale,
        height = theme.ANIMATION_CONTROL_BUTTON_SIZE * scale,
    }
    if save_visible {
        slots.builder_save = slots.builder_record
        slots.builder_save.x += extra
    }
}

// Return the animation-control identity under one screen-space point.
animation_control_hit_test :: proc(
    world_rect: geometry.Rectangle,
    phase: capturemodel.Gif_Capture_Phase,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility,
    control_size_percent := theme.CONTROL_SIZE_DEFAULT_PERCENT) -> (int, bool) {
    if id, hit := animation_control_hit_test_exercise_header(
        world_rect, point, visibility, control_size_percent); hit {
        return id, true
    }
    if !animation_controls_visible(phase) {
        return 0, false
    }
    slots := animation_control_layout_slots(
        world_rect, visibility.favorite, visibility.membership,
        control_size_percent)
    if visibility.edit_visible || visibility.edit_active {
        animation_edit_layout_slots(world_rect, {
            favorite_visible = visibility.favorite,
            membership_visible = visibility.membership,
            edit_active = visibility.edit_active,
            scale = theme.ui_control_size_scale(control_size_percent),
        }, &slots)
    }
    if visibility.builder_present {
        animation_builder_layout_slots(world_rect, visibility.builder_save_visible,
            theme.ui_control_size_scale(control_size_percent), &slots)
    }
    if geometry.rectangle_contains(slots.eye, point) {
        return ANIMATION_VISIBILITY_BUTTON_ID, true
    }
    return animation_control_hit_test_remaining(slots, point, visibility)
}

// Resolve exercise-header overlay hits before ordinary animation controls.
animation_control_hit_test_exercise_header :: proc(
    world_rect: geometry.Rectangle,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility,
    control_size_percent: int) -> (int, bool) {
    if visibility.hidden || !visibility.exercise_header_visible {
        return 0, false
    }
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
    return 0, false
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
    if id, hit := animation_control_hit_test_builder(slots, point, visibility); hit {
        return id, true
    }
    if visibility.zoom && geometry.rectangle_contains(slots.zoom_panel, point) {
        return ANIMATION_ZOOM_SLIDER_ID, true
    }
    if geometry.rectangle_contains(slots.speed, point) {
        return ANIMATION_SPEED_BUTTON_ID, true
    }
    if id, hit := animation_control_hit_test_collection(slots, point, visibility); hit {
        return id, true
    }
    if geometry.rectangle_contains(slots.refresh, point) {
        return ANIMATION_REFRESH_BUTTON_ID, true
    }
    if geometry.rectangle_contains(slots.pause, point) {
        return ANIMATION_PAUSE_BUTTON_ID, true
    }
    return 0, false
}

// Resolve Star, Ellipsis, Pen, Save, Cancel and Board Name bottom-right hits.
animation_control_hit_test_collection :: proc(
    slots: Animation_Control_Slots,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility) -> (int, bool) {
    if visibility.membership && !visibility.edit_active &&
        geometry.rectangle_contains(slots.membership, point) {
        return ANIMATION_MEMBERSHIP_BUTTON_ID, true
    }
    if visibility.favorite && !visibility.edit_active &&
        geometry.rectangle_contains(slots.favorite, point) {
        return ANIMATION_FAVORITE_BUTTON_ID, true
    }
    if visibility.edit_active &&
        geometry.rectangle_contains(slots.edit_save, point) {
        return ANIMATION_EDIT_SAVE_BUTTON_ID, true
    }
    if visibility.edit_active &&
        geometry.rectangle_contains(slots.edit_cancel, point) {
        return ANIMATION_EDIT_CANCEL_BUTTON_ID, true
    }
    if visibility.edit_visible && !visibility.edit_active &&
        geometry.rectangle_contains(slots.edit, point) {
        return ANIMATION_EDIT_BUTTON_ID, true
    }
    if visibility.edit_active &&
        geometry.rectangle_contains(slots.edit_name, point) {
        return ANIMATION_EDIT_NAME_INPUT_ID, true
    }
    return 0, false
}

// Resolve bottom-right Builder record/save/panel hits.
animation_control_hit_test_builder :: proc(
    slots: Animation_Control_Slots,
    point: geometry.Vector2,
    visibility: Animation_Control_Visibility) -> (int, bool) {
    if !visibility.builder_present {
        return 0, false
    }
    if geometry.rectangle_contains(slots.builder_record, point) {
        return BUILDER_RECORD_BUTTON_ID, true
    }
    if visibility.builder_save_visible &&
        geometry.rectangle_contains(slots.builder_save, point) {
        return BUILDER_SAVE_BUTTON_ID, true
    }
    if geometry.rectangle_contains(slots.builder_panel, point) {
        return BUILDER_RECORD_BUTTON_ID, true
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
        id == ANIMATION_EDIT_BUTTON_ID || id == ANIMATION_EDIT_SAVE_BUTTON_ID ||
        id == ANIMATION_EDIT_CANCEL_BUTTON_ID || id == ANIMATION_EDIT_NAME_INPUT_ID ||
        id == ANIMATION_FAVORITE_BUTTON_ID || id == ANIMATION_MEMBERSHIP_BUTTON_ID ||
        id == ANIMATION_VISIBILITY_BUTTON_ID || id == ANIMATION_SPEED_BUTTON_ID ||
        id == ANIMATION_INSPECTION_VIEW_BUTTON_ID ||
        id == ANIMATION_ZOOM_SLIDER_ID ||
        id == BUILDER_RECORD_BUTTON_ID || id == BUILDER_SAVE_BUTTON_ID ||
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
    id := uisemantics.semantic_control_id(.Animation_Control, descriptor.id)
    id.stable_id = descriptor.stable_id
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
            id = id,
            role = .Button,
            states = states,
            region = .Animation_Overlay,
            traversal_order = descriptor.order,
            clip_bounds = clip,
            label = descriptor.label,
            help = descriptor.help,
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
    owner.stable_id = descriptor.stable_id
    if result.pressed || result.action.activated {
        uioverlay.tooltip_dismiss(&runtime^.tooltip, owner)
    }
    uioverlay.tooltip_offer(&runtime^.tooltip, {
        owner = owner,
        source = uioverlay.tooltip_control_source(
            &runtime^.input, runtime^.semantic_focus, owner, descriptor.id),
        anchor = descriptor.rect,
        prefer_above = true,
        text = descriptor.help if descriptor.help != "" else descriptor.label,
    })
    return result
}

// Find one existing Favorites placement for the selected canonical animation.
animation_favorite_entry :: proc(
    set: ^collections.Set,
    animation_id: uuid.Identifier) -> (uuid.Identifier, bool) {
    if set == nil || animation_id == {} ||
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
        if candidate != {} && collections.find_entry(set, candidate) < 0 {
            return candidate, true
        }
    }
    return {}, false
}

// Prepare the Favorites control for an eligible canonical animation or recording.
prepare_animation_favorite_control :: proc(
    state: ^core.Euclid_General_State,
    target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> (uiwidgets.Icon_Button_Result, bool) {
    saved := uioverlay.saved_recording_selection(state)
    if target == nil && saved == nil {
        return {}, false
    }
    active := animation_favorite_is_active(state, target, saved)
    label_id := contentdata.Content_Message_Id.Animation_Add_Favorite
    if active {
        label_id = .Animation_Remove_Favorite
    }
    if animation_favorite_confirming(state) {
        label_id = .Animation_Confirm_Recording_Delete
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

// Resolve checked state by definition identity, not the current placement ID.
animation_favorite_is_active :: proc(
    state: ^core.Euclid_General_State,
    target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    saved: ^collections.Entry) -> bool {
    set := &state^.preferences_runtime.collections_state
    if saved != nil {
        _, policy := collections.collection_recording_identity(
            set, collections.FAVORITES_COLLECTION_ID, saved^.recording_id)
        return policy == .None
    }
    _, active := animation_favorite_entry(set, target^.stable_id)
    return active
}

// Expose destructive intent only when it belongs to the Favorites control.
animation_favorite_confirming :: proc(state: ^core.Euclid_General_State) -> bool {
    favorites := collections.FAVORITES_COLLECTION_ID
    return state^.ui_runtime.recording_removal.placement.collection_id == favorites &&
        uioverlay.saved_recording_confirmation(state).collection_id == favorites
}

// Apply the same Star action to a stored recording without accessing Builder state.
toggle_saved_recording_favorite :: proc(
    state: ^core.Euclid_General_State, id: uuid.Identifier,
    frame: input.Input_Frame) -> (bool, bool) {
    set := &state^.preferences_runtime.collections_state
    favorites := collections.FAVORITES_COLLECTION_ID
    identity, policy := collections.collection_recording_identity(set, favorites, id)
    result: collections.Mutation_Error
    if policy == .Not_In_Collection {
        result = uioverlay.saved_recording_add(state, favorites)
    } else if policy == .None {
        if !uioverlay.saved_recording_confirm_removal(
            state, identity, id, frame.sample_time_seconds, frame.mouse_left_clicks > 1) {
            return true, false
        }
        result = uioverlay.saved_recording_remove(state, identity)
    } else {
        log.warnf("saved_recording_favorite_query_rejected policy=%v", policy)
        return false, false
    }
    if result != .None {
        log.warnf("saved_recording_favorite_rejected error=%v", result)
    }
    return policy == .Not_In_Collection, result == .None
}

// Prepare refresh and pause while the animation overlay is expanded.
prepare_animation_transport_controls :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> (
        uiwidgets.Icon_Button_Result, uiwidgets.Icon_Button_Result) {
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

// Toggle an addressed canonical animation without borrowing current playback.
toggle_animation_favorite_id :: proc(
    state: ^core.Euclid_General_State,
    animation_id: uuid.Identifier) -> (bool, bool) {
    if state == nil || animation_id == {} {
        return false, false
    }
    set := &state^.preferences_runtime.collections_state
    if collections.validate(set) != .None {
        return false, false
    }
    entry_id, active := animation_favorite_entry(set, animation_id)
    mutation, mutation_valid := animation_favorite_make_mutation(
        set, animation_id, entry_id, active)
    if !mutation_valid {
        return active, false
    }
    result := viewpreferences.settings_save_collection_mutation(state, mutation)
    if result != .None {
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
prepare_animation_builder_layout :: proc(
    state: ^core.Euclid_General_State,
    ui_runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    slots: ^Animation_Control_Slots) -> (bool, bool) {
    builder_present := builderui.is_builder_selected(state)
    builder_save_visible := builder_present &&
        state^.builder.recording_phase == .Stopped &&
        state^.builder.stopped_take.shape_count > 0
    if builder_present {
        scale := theme.ui_control_size_scale(
            ui_runtime^.preferences.values.interface.control_size_percent)
        animation_builder_layout_slots(ui_runtime^.layout.ui_regions.world_rect,
            builder_save_visible, scale, slots)
    }
    return builder_present, builder_save_visible
}

// Compute one bottom-right and overlay slot table for interaction and drawing.
prepare_animation_control_slots :: proc(
    state: ^core.Euclid_General_State,
    favorite_visible, membership_visible: bool) -> Animation_Control_Slots {
    ui_runtime := &state^.ui_runtime
    slots := animation_control_layout_slots(ui_runtime^.layout.ui_regions.world_rect,
        favorite_visible, membership_visible,
        ui_runtime^.preferences.values.interface.control_size_percent)
    if animation_edit_available(state) || ui_runtime^.library.placement_edit.active {
        animation_edit_layout_slots(ui_runtime^.layout.ui_regions.world_rect, {
            favorite_visible = favorite_visible,
            membership_visible = membership_visible,
            edit_active = ui_runtime^.library.placement_edit.active,
            scale = theme.ui_control_size_scale(
                ui_runtime^.preferences.values.interface.control_size_percent),
        }, &slots)
    }
    return slots
}

// Retire hidden controls and prepare only the surviving exercise header.
prepare_animation_controls_hidden :: proc(
    state: ^core.Euclid_General_State,
    ui_runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    mouse_input: input.Input_Frame) -> Animation_Control_Preparation {
    animation_inspection_view_retire(state, false)
    header_prepared: Exercise_Header_Preparation
    if !ui_runtime^.playback.controls_hidden {
        header_prepared = prepare_exercise_header(state, mouse_input)
    }
    return {
        exercise_header = header_prepared,
    }
}

// Resolve animation-control interaction and commit its actions before simulation.
prepare_animation_controls :: proc(
    state: ^core.Euclid_General_State,
    mouse_input: input.Input_Frame) -> Animation_Control_Preparation {
    ui_runtime := &state^.ui_runtime
    inspection_status := animation_inspection_view_status(state)
    if !animation_controls_visible(state^.gif_capture_status.gif_capture_phase) {
        return prepare_animation_controls_hidden(state, ui_runtime, mouse_input)
    }
    favorite_target := animation_favorite_target(state^.julia_interface)
    favorite_visible := animation_favorite_available(state)
    membership_visible := favorite_visible && uioverlay.membership_available(state)
    edit_visible := animation_edit_available(state)
    slots := prepare_animation_control_slots(state, favorite_visible, membership_visible)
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
    builder_present, builder_save_visible :=
        prepare_animation_builder_layout(state, ui_runtime, &slots)
    header_prepared := prepare_exercise_header(state, mouse_input)
    prepared: Animation_Control_Preparation = {
        visible = true,
        overlay_visible = true,
        exercise_header = header_prepared,
        slots = slots,
        eye = eye,
        inspection_view = inspection_view,
        inspection_view_status = inspection_status,
        favorite_visible = favorite_visible && !ui_runtime^.library.placement_edit.active,
        edit_visible = edit_visible || ui_runtime^.library.placement_edit.active,
        membership_visible = membership_visible &&
            !ui_runtime^.library.placement_edit.active,
        builder_record_visible = builder_present,
        builder_save_visible = builder_save_visible,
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
            clip_bounds = state^.ui_runtime.layout.ui_regions.world_rect,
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

// Build the fixed vertical track and range contract for the world zoom overlay.
prepare_animation_zoom_params :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots, mouse_input: input.Input_Frame,
    locked: bool) -> uiwidgets.Vertical_Integer_Slider_Params {
    scale := theme.ui_control_size_scale(
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    padding := theme.ANIMATION_CONTROL_PADDING*scale
    track_width := theme.SETTINGS_TRACK_HEIGHT*scale
    track: geometry.Rectangle = {
        x = slots.zoom_panel.x+slots.zoom_panel.width*0.5-track_width*0.5,
        y = slots.zoom_panel.y+padding,
        width = track_width,
        height = slots.zoom_panel.height-padding*2,
    }
    return {
        panel = slots.zoom_panel,
        track = track,
        mouse_input = mouse_input,
        press_owner = &state^.ui_runtime.input.press_owner,
        semantic_focus = state^.ui_runtime.semantic_focus,
        press_id = ANIMATION_ZOOM_SLIDER_ID,
        label = viewmessages.shell_message(state, .Animation_Zoom),
        value = int(state^.iso_scale.zoom*f32(100)),
        min_value = 0,
        max_value = 100,
        drag_step = 1,
        key_wheel_step = 5,
        value_suffix = "%",
        control_size_percent =
            state^.ui_runtime.preferences.values.interface.control_size_percent,
        enabled = !locked,
        semantic_domain = .Animation_Control,
        semantic_region = .Animation_Overlay,
        semantic_order = 20,
    }
}

// Offer the localized zoom tooltip through the shared overlay tooltip owner.
offer_animation_zoom_tooltip :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots) {
    owner := uisemantics.semantic_control_id(
        .Animation_Control, ANIMATION_ZOOM_SLIDER_ID)
    uioverlay.tooltip_offer(&state^.ui_runtime.tooltip, {
        owner = owner,
        source = uioverlay.tooltip_control_source(
            &state^.ui_runtime.input, state^.ui_runtime.semantic_focus,
            owner, ANIMATION_ZOOM_SLIDER_ID),
        anchor = slots.zoom_panel,
        prefer_above = true,
        text = viewmessages.shell_message(state, .Animation_Zoom),
    })
}

// Prepare the live zoom slider and commit only admitted normalized changes.
prepare_animation_zoom_control :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> (uiwidgets.Vertical_Integer_Slider_Result, bool) {
    if !state^.ui_runtime.preferences.values.interface.enable_zoom {
        return {}, false
    }
    locked := capturemodel.inspection_view_change_locked(
        &state^.png_capture_status, &state^.gif_capture_status)
    params := prepare_animation_zoom_params(state, slots, mouse_input, locked)
    result := uiwidgets.prepare_vertical_integer_slider(params, true)
    if result.changed && !locked {
        viewzoom.world_zoom_cancel_transition(state)
        projection.set_world_zoom_and_focus(&state^.iso_scale, f32(result.value)*0.01,
            projection.world_zoom_effective_focus(state^.iso_scale))
    }
    offer_animation_zoom_tooltip(state, slots)
    return result, true
}

// Prepare bottom-right Builder record/save controls.
prepare_builder_recording_controls :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    mouse_input: input.Input_Frame) -> (
        uiwidgets.Icon_Button_Result, uiwidgets.Icon_Button_Result) {
    if !builderui.is_builder_selected(state) {
        return {}, {}
    }
    recording := state^.builder.recording_phase == .Recording
    record_icon := uiwidgets.Icon_Button_Id.Video
    record_label := contentdata.Content_Message_Id.Builder_Record_Start
    if recording {
        record_icon = .Video_Off
        record_label = .Builder_Record_Stop
    }
    record := prepare_animation_control_button(&state^.ui_runtime, {
        id = BUILDER_RECORD_BUTTON_ID,
        rect = slots.builder_record,
        icon_id = record_icon,
        toggle = true,
        label = viewmessages.shell_message(state, record_label),
        order = 3,
    }, mouse_input, slots.builder_panel)
    save: uiwidgets.Icon_Button_Result = {}
    if state^.builder.recording_phase == .Stopped &&
        state^.builder.stopped_take.shape_count > 0 {
        save = prepare_animation_control_button(&state^.ui_runtime, {
            id = BUILDER_SAVE_BUTTON_ID,
            rect = slots.builder_save,
            icon_id = .Save,
            label = viewmessages.shell_message(state, .Builder_Record_Save),
            order = 4,
        }, mouse_input, slots.builder_panel)
    }
    return record, save
}

// Prepare one Board Edit cluster for viewing or active draft state.
prepare_animation_edit_controls :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    frame: input.Input_Frame,
    edit_visible: bool) -> Prepared_Edit_Controls {
    draft := &state^.ui_runtime.library.placement_edit
    if draft^.active {
        return prepare_animation_edit_active(state, slots, frame)
    }
    if edit_visible {
        return prepare_animation_edit_view(state, slots, frame)
    }
    return {}
}

// Prepare Save, Cancel, and the Board Name input for an active draft.
prepare_animation_edit_active :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    frame: input.Input_Frame) -> Prepared_Edit_Controls {
    for event in frame.events {
        if event.kind == .Press && event.key == .Escape {
            uilibrary.library_collection_note_cancel_edit_from_input(state)
            return {}
        }
    }
    save := prepare_animation_control_button(&state^.ui_runtime, {
        id = ANIMATION_EDIT_SAVE_BUTTON_ID,
        rect = slots.edit_save,
        icon_id = .Save,
        label = viewmessages.shell_message(state, .Board_Save),
        help = viewmessages.shell_message(state, .Board_Save_Help),
        stable_id = state^.ui_runtime.library.placement_edit.entry_id,
        order = 10,
    }, frame, slots.favorite_panel)
    cancel := prepare_animation_control_button(&state^.ui_runtime, {
        id = ANIMATION_EDIT_CANCEL_BUTTON_ID,
        rect = slots.edit_cancel,
        icon_id = .X,
        label = viewmessages.shell_message(state, .Board_Cancel),
        order = 11,
    }, frame, slots.favorite_panel)
    if save.action.activated {
        if uilibrary.library_collection_note_save_edit(state) {
            return {}
        }
    }
    if cancel.action.activated {
        uilibrary.library_collection_note_cancel_edit_from_input(state)
        return {}
    }
    params := prepare_animation_edit_name_params(state, slots, frame)
    name := uiwidgets.input_box_prepare(
        params, &state^.ui_runtime.input.press_owner)
    params.descriptor = name.descriptor
    return {
        edit_save = save,
        edit_cancel = cancel,
        edit_name_params = params,
        edit_name = name,
    }
}

// Resolve the generation-qualified semantic identity of the current Board Name input.
animation_edit_name_id :: proc(
    library: ^viewmodel.Ui_Library_State) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Animation_Control,
        local_id = ANIMATION_EDIT_NAME_INPUT_ID,
        stable_id = library^.placement_edit.entry_id,
        generation = library^.placement_edit_serial,
    }
}

// Build the bounded semantic and keyboard parameters for Board Name.
prepare_animation_edit_name_params :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    frame: input.Input_Frame) -> uiwidgets.Input_Box_Params {
    draft := &state^.ui_runtime.library.placement_edit
    draft^.name_rect = slots.edit_name
    draft^.name_clip_rect = slots.edit_name_clip
    id := animation_edit_name_id(&state^.ui_runtime.library)
    text_id := id
    text_id.local_id = ANIMATION_EDIT_NAME_TEXT_RUN_ID
    return {
        rect = slots.edit_name,
        clip_rect = slots.edit_name_clip,
        descriptor = {
            id = id,
            text_run_id = text_id,
            region = .Animation_Overlay,
            traversal_order = 9,
            label = viewmessages.shell_message(state, .Library_Entry_Name),
            help = viewmessages.shell_message(state, .Board_Save_Help),
            text = string(draft^.name_value[:draft^.name_length]),
            mode = .Editable if
                !state^.ui_runtime.sharing.edit_admission_blocked &&
                !state^.ui_runtime.sharing.collection_edit_locked else .Read_Only,
            content_revision = u64(1),
        },
        semantic_focus = state^.ui_runtime.semantic_focus,
        state = &draft^.name_input,
        frame = frame,
        text_input_id = ANIMATION_EDIT_NAME_INPUT_ID,
        focused = state^.ui_runtime.semantic_focus^.logical_focus == id,
        pointer_routed = true,
        padding = .Compact,
        column_advance = theme.ui_scaled_metric(theme.TEXT_WRAP_ADVANCE,
            state^.ui_runtime.preferences.values.interface.text_size_percent),
        font_size = theme.ui_font_size(
            state^.ui_runtime.preferences.values.interface.text_size_percent),
        font = view_font.cache_borrow(&state^.font_cache, .Regular),
        resolver = view_font.cache_terminal_resolver(&state^.font_cache),
        edit_target = {
            bytes = draft^.name_value[:],
            length = &draft^.name_length,
        },
    }
}

// Prepare one Pen action for an exact editable placement.
prepare_animation_edit_view :: proc(
    state: ^core.Euclid_General_State,
    slots: Animation_Control_Slots,
    frame: input.Input_Frame) -> Prepared_Edit_Controls {
    edit := prepare_animation_control_button(&state^.ui_runtime, {
        id = ANIMATION_EDIT_BUTTON_ID,
        rect = slots.edit,
        icon_id = .Pen,
        label = viewmessages.shell_message(state, .Board_Edit),
        order = 9,
    }, frame, slots.favorite_panel)
    if edit.action.activated {
        entry_id := state^.ui_runtime.playback.recording_placement_id
        if entry_id == {} {
            entry_id = state^.ui_runtime.library.tree.selected_item_id
        }
        _ = uilibrary.library_collection_note_enter_edit(state, entry_id)
    }
    return {
        edit = edit,
    }
}

// Prepare and publish one frame of the expanded animation overlay.
prepare_animation_overlay :: proc(
    state: ^core.Euclid_General_State, mouse_input: input.Input_Frame,
    favorite_target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    prepared: ^Animation_Control_Preparation) {
    slots := prepared.slots
    refresh, pause := prepare_animation_transport_controls(
        state, slots, mouse_input)
    speed, speed_locked := prepare_animation_speed_control(state, slots, mouse_input)
    favorite: uiwidgets.Icon_Button_Result
    favorite_active := false
    if prepared.favorite_visible {
        favorite, favorite_active = prepare_animation_favorite_control(
            state, favorite_target, slots, mouse_input)
    }
    edit_controls := prepare_animation_edit_controls(
        state, slots, mouse_input, prepared.edit_visible)
    membership := prepare_animation_membership_control(
        state, slots, mouse_input, prepared.membership_visible)
    zoom, zoom_visible := prepare_animation_zoom_control(state, slots, mouse_input)
    builder_record, builder_save :=
        prepare_builder_recording_controls(state, slots, mouse_input)
    hit: Animation_Control_Hit = {
        refresh_requested = refresh.action.activated,
        toggle_pause_requested = pause.action.activated,
        cycle_speed_requested = speed.action.activated,
        builder_record_requested = builder_record.action.activated,
        builder_save_requested = builder_save.action.activated,
    }
    apply_animation_control_hit(state, hit)
    favorite_active = update_animation_favorite(
        state, favorite_target, mouse_input, favorite, favorite_active)
    prepared_controls: Animation_Overlay_Controls = {
        refresh = refresh,
        pause = pause,
        speed = speed,
        speed_locked = speed_locked,
        favorite = favorite,
        favorite_active = favorite_active,
        edit = edit_controls,
        membership = membership,
        zoom = zoom,
        zoom_visible = zoom_visible,
        builder_record = builder_record,
        builder_save = builder_save,
    }
    prepare_animation_overlay_publish(state, prepared, prepared_controls)
}

// Publish prepared overlay controls into the frame-owned result.
prepare_animation_overlay_publish :: proc(
    state: ^core.Euclid_General_State,
    prepared: ^Animation_Control_Preparation,
    controls: Animation_Overlay_Controls) {
    prepared.refresh = controls.refresh
    prepared.pause = controls.pause
    prepared.speed = controls.speed
    prepared.speed_locked = controls.speed_locked
    prepared.favorite_active = controls.favorite_active
    prepared.favorite_confirming = animation_favorite_confirming(state)
    prepared.favorite = controls.favorite
    prepared.edit = controls.edit.edit
    prepared.edit_save = controls.edit.edit_save
    prepared.edit_cancel = controls.edit.edit_cancel
    prepared.edit_name_params = controls.edit.edit_name_params
    prepared.edit_name = controls.edit.edit_name
    prepared.edit_visible = prepared.edit_visible || animation_edit_available(state)
    prepared.membership = controls.membership
    prepared.zoom = controls.zoom
    prepared.zoom_visible = controls.zoom_visible
    prepared.builder_record = controls.builder_record
    prepared.builder_save = controls.builder_save
}

// Preserve the click count from press until release, as for collection deletion.
update_animation_favorite :: proc(
    state: ^core.Euclid_General_State,
    target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    frame: input.Input_Frame, button: uiwidgets.Icon_Button_Result,
    active: bool) -> bool {
    if button.pressed && uiwidgets.input_frame_left_pressed(frame) {
        state^.ui_runtime.favorite_pointer_clicks = frame.mouse_left_clicks
    }
    if !button.action.activated {
        return active
    }
    activation := frame
    activation.mouse_left_clicks = state^.ui_runtime.favorite_pointer_clicks if
        button.clicked else 0
    updated, accepted := apply_animation_favorite(state, target, activation)
    return updated if accepted else active
}

// Use the active playback source at activation, after transport actions are applied.
apply_animation_favorite :: proc(
    state: ^core.Euclid_General_State,
    target: ^bridgemodel.Euclid_Julia_Animation_Interface,
    frame: input.Input_Frame) -> (bool, bool) {
    if saved := uioverlay.saved_recording_selection(state); saved != nil {
        return toggle_saved_recording_favorite(state, saved^.recording_id, frame)
    }
    return toggle_animation_favorite(state, target)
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
    apply_builder_recording_control_hit(state, hit)
    if hit.refresh_requested && builderui.is_builder_selected(state) {
        _ = juliahost.builder_reset_all_and_recording(state)
        return
    }
    if !animation_control_admit_continuation(state, hit) {
        return
    }
    apply_animation_control_hit_continuation(state, hit)
}

// Apply Builder recording actions before ordinary animation controls.
apply_builder_recording_control_hit :: proc(
    state: ^core.Euclid_General_State,
    hit: Animation_Control_Hit) {
    if hit.builder_record_requested {
        if state^.builder.recording_phase == .Recording {
            _ = juliahost.builder_stop_recording(state)
        } else {
            _ = juliahost.builder_start_recording(state)
        }
    }
    if hit.builder_save_requested &&
        state^.builder.recording_phase == .Stopped &&
        state^.builder.stopped_take.shape_count > 0 {
        slots := animation_control_layout_slots(
            state^.ui_runtime.layout.ui_regions.world_rect, false, false,
            state^.ui_runtime.preferences.values.interface.control_size_percent)
        scale := theme.ui_control_size_scale(
            state^.ui_runtime.preferences.values.interface.control_size_percent)
        animation_builder_layout_slots(
            state^.ui_runtime.layout.ui_regions.world_rect, true, scale, &slots)
        _ = uioverlay.membership_open_builder_recording(state, slots.builder_save)
    }
}

// Apply refresh, pause, and speed actions for ordinary animations.
apply_animation_control_hit_continuation :: proc(
    state: ^core.Euclid_General_State,
    hit: Animation_Control_Hit) {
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

// Draw favorite and membership slots from an already prepared animation overlay.
draw_encoded_animation_favorites :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation, atlas: native.Ui_Icon_Atlas,
    control_scale: f32) {
    if prepared.favorite_visible || prepared.edit_visible {
        draw_encoded_animation_control_panel(
            encoder, prepared.slots.favorite_panel, control_scale)
    }
    if prepared.favorite_visible && !state^.ui_runtime.library.placement_edit.active {
        _ = draw_encoded_animation_control_backing(
            encoder, prepared.slots.favorite, prepared.favorite.hovered,
            prepared.favorite.pressed && !prepared.favorite_confirming, false)
        favorite_icon := animation_favorite_icon(prepared.favorite_active)
        favorite_tint := theme.draw_color(encoder, .Text)
        if prepared.favorite_active {
            favorite_tint = theme.ANIMATION_FAVORITE_COLOR
        }
        if prepared.favorite_confirming {
            favorite_tint = theme.draw_color(encoder, .Recording_Delete_Star)
        }
        _ = native.draw_encoder_ui_icon(
            encoder, atlas, favorite_icon, prepared.favorite.icon_drawn_rect,
            favorite_tint)
    }
    if prepared.membership_visible {
        draw_encoded_membership_control(encoder, prepared, atlas)
    }
    if prepared.edit_visible {
        draw_encoded_animation_edit(
            state, encoder, prepared, atlas)
    }
}

// Draw active Save/Cancel/Name or the viewing Pen glyph.
draw_encoded_animation_edit :: proc(
    state: ^core.Euclid_General_State,
    encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    draft := &state^.ui_runtime.library.placement_edit
    if draft^.active {
        draw_encoded_animation_edit_active(encoder, prepared, atlas)
        return
    }
    tint := draw_encoded_animation_control_backing(
        encoder, prepared.slots.edit, prepared.edit.hovered,
        prepared.edit.pressed, false)
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, .Pen, prepared.edit.icon_drawn_rect, tint)
}

// Draw one active Board edit button pair and Name input.
draw_encoded_animation_edit_active :: proc(
    encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    for index in 0..<2 {
        rect := prepared.slots.edit_save if index == 0 else
            prepared.slots.edit_cancel
        result := prepared.edit_save if index == 0 else prepared.edit_cancel
        tint := draw_encoded_animation_control_backing(
            encoder, rect, result.hovered, result.pressed, false)
        icon := native.Ui_Icon.Save if index == 0 else .X
        _ = native.draw_encoder_ui_icon(
            encoder, atlas, icon, result.icon_drawn_rect, tint)
    }
    uiwidgets.draw_encoded_input_box(
        encoder, prepared.edit_name_params, prepared.edit_name)
}

// Encode the prepared overlay with packaged transport and visibility glyphs.
draw_encoded_animation_controls :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation, atlas: native.Ui_Icon_Atlas) {
    if !prepared.visible {
        draw_encoded_exercise_header(state, encoder, prepared.exercise_header)
        return
    }
    control_scale := theme.ui_control_size_scale(
        state.ui_runtime.preferences.values.interface.control_size_percent)
    draw_encoded_animation_eye(encoder, atlas, prepared.eye,
        state.ui_runtime.playback.controls_hidden)
    draw_encoded_animation_inspection_view(state, encoder, prepared)
    if !prepared.overlay_visible {
        draw_encoded_exercise_header(state, encoder, prepared.exercise_header)
        return
    }
    if prepared.zoom_visible {
        draw_encoded_animation_control_panel(
            encoder, prepared.slots.zoom_panel, control_scale)
        locked := capturemodel.inspection_view_change_locked(
            &state^.png_capture_status, &state^.gif_capture_status)
        uiwidgets.draw_encoded_vertical_slider(encoder, prepared.zoom, !locked,
            state^.ui_runtime.preferences.values.interface.control_size_percent)
    }
    draw_encoded_animation_transport(state, encoder, prepared, atlas)
    draw_encoded_builder_recording_controls(state, encoder, prepared, atlas)
    draw_encoded_animation_favorites(
        state, encoder, prepared, atlas, control_scale)
    draw_encoded_exercise_header(state, encoder, prepared.exercise_header)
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
    diamond_half_height := rectangle.height * 0.14
    square_half_height := rectangle.height * 0.28
    diamond: [4]geometry.Vector2 = {
        {center.x, center.y - diamond_half_height},
        {center.x + half_width, center.y},
        {center.x, center.y + diamond_half_height},
        {center.x - half_width, center.y},
    }
    square: [4]geometry.Vector2 = {
        {center.x - half_width, center.y - square_half_height},
        {center.x + half_width, center.y - square_half_height},
        {center.x + half_width, center.y + square_half_height},
        {center.x - half_width, center.y + square_half_height},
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
    prepared: Animation_Control_Preparation, atlas: native.Ui_Icon_Atlas) {
    draw_encoded_animation_control_panel(
        encoder, prepared.slots.panel,
        theme.ui_control_size_scale(
            state^.ui_runtime.preferences.values.interface.control_size_percent))
    results: [2]uiwidgets.Icon_Button_Result = {prepared.refresh, prepared.pause}
    icons: [2]native.Ui_Icon = {
        .Refresh_Cw,
        animation_transport_toggle_icon(state^.ui_runtime.playback.construction_paused),
    }
    slots: [2]geometry.Rectangle = {prepared.slots.refresh, prepared.slots.pause}
    for index in 0..<2 {
        toggle_active := index == 1 && state^.ui_runtime.playback.construction_paused
        draw_color := draw_encoded_animation_control_backing(
            encoder, slots[index], results[index].hovered,
            results[index].pressed, toggle_active)
        _ = native.draw_encoder_ui_icon(
            encoder, atlas, icons[index], results[index].icon_drawn_rect, draw_color)
    }
    draw_encoded_animation_speed(state, encoder, prepared, atlas)
}

// Draw one compact speed button using the same slot size as restart and pause.
draw_encoded_animation_speed :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation, atlas: native.Ui_Icon_Atlas) {
    rect := prepared.slots.speed
    tint := draw_encoded_animation_control_backing(encoder, rect,
        prepared.speed.hovered, prepared.speed.pressed, false)
    if prepared.speed_locked {
        tint = theme.draw_color(encoder, .Disabled_Text)
    }
    rate := capturemodel.gif_capture_playback_rate(state.ui_runtime.playback.rate,
        state.gif_capture_status.gif_capture_phase,
        state.gif_capture_status.save_gif_requested)
    if state.ui_runtime.playback.construction_paused {
        draw_encoded_completed_glyph(
            encoder, atlas, prepared.speed.icon_drawn_rect, tint)
    } else {
        draw_encoded_speed_glyph(
            encoder, atlas, prepared.speed.icon_drawn_rect, tint, rate)
    }
}

// Draw the bottom-right Builder record/save panel and glyphs.
draw_encoded_builder_recording_controls :: proc(
    state: ^core.Euclid_General_State,
    encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    if !prepared.builder_record_visible {
        return
    }
    control_scale := theme.ui_control_size_scale(
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    draw_encoded_animation_control_panel(
        encoder, prepared.slots.builder_panel, control_scale)
    draw_encoded_builder_record_control(state, encoder, prepared, atlas)
    if prepared.builder_save_visible {
        draw_encoded_builder_save_control(encoder, prepared, atlas)
    }
}

// Draw one Builder record glyph in idle or active recording tint.
draw_encoded_builder_record_control :: proc(
    state: ^core.Euclid_General_State,
    encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    tint := draw_encoded_animation_control_backing(
        encoder, prepared.slots.builder_record,
        prepared.builder_record.hovered, prepared.builder_record.pressed, false)
    icon := native.Ui_Icon.Video
    if state^.builder.recording_phase == .Recording {
        tint = theme.BUILDER_RECORDING_ACTIVE_COLOR
        icon = .Video_Off
    } else {
        tint = theme.draw_color(encoder, .Text)
    }
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, icon,
        prepared.builder_record.icon_drawn_rect, tint)
}

// Draw the stopped-take Builder save glyph.
draw_encoded_builder_save_control :: proc(
    encoder: ^native.Draw_Encoder,
    prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    _ = draw_encoded_animation_control_backing(encoder, prepared.slots.builder_save,
        prepared.builder_save.hovered, prepared.builder_save.pressed, false)
    _ = native.draw_encoder_ui_icon(encoder, atlas, .Save,
        prepared.builder_save.icon_drawn_rect, theme.draw_color(encoder, .Text))
}

// Show the forward-to-completion glyph while the control offers completion.
draw_encoded_completed_glyph :: proc(
    encoder: ^native.Draw_Encoder, atlas: native.Ui_Icon_Atlas,
    rect: geometry.Rectangle, tint: color.Color_RGBA8) {
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, animation_speed_icon(true), rect, tint)
}

// Show fast-forward at every rate; active rates add their existing drawn badge.
draw_encoded_speed_glyph :: proc(
    encoder: ^native.Draw_Encoder, atlas: native.Ui_Icon_Atlas,
    rect: geometry.Rectangle, tint: color.Color_RGBA8,
    rate: animationmodel.Playback_Rate) {
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, animation_speed_icon(false), rect, tint)
    if rate != .Normal {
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

// Draw the eye glyph that reflects current visibility and its existing backing.
draw_encoded_animation_eye :: proc(
    encoder: ^native.Draw_Encoder, atlas: native.Ui_Icon_Atlas,
    result: uiwidgets.Icon_Button_Result, hidden: bool) {
    tint := draw_encoded_animation_control_backing(encoder,
        result.control_geometry.bounds, result.hovered, result.pressed, false)
    icon := animation_visibility_icon(hidden)
    _ = native.draw_encoder_ui_icon(encoder, atlas, icon, result.icon_drawn_rect, tint)
}

// animation_visibility_icon selects the visible state indicator for its action.
animation_visibility_icon :: proc(hidden: bool) -> native.Ui_Icon {
    return .Eye_Off if hidden else .Eye
}

// animation_transport_toggle_icon selects the action opposite current playback.
animation_transport_toggle_icon :: proc(paused: bool) -> native.Ui_Icon {
    return .Play if paused else .Pause
}

// animation_speed_icon selects the fast-forward or paused completion action.
animation_speed_icon :: proc(paused: bool) -> native.Ui_Icon {
    return .Skip_Forward if paused else .Fast_Forward
}

// animation_favorite_icon selects the fill state without changing the star path.
animation_favorite_icon :: proc(active: bool) -> native.Ui_Icon {
    return .Star_Filled if active else .Star
}

// Draw the packaged vertical ellipsis while preserving button behavior.
draw_encoded_membership_control :: proc(
    encoder: ^native.Draw_Encoder, prepared: Animation_Control_Preparation,
    atlas: native.Ui_Icon_Atlas) {
    tint := draw_encoded_animation_control_backing(encoder, prepared.slots.membership,
        prepared.membership.hovered, prepared.membership.pressed, false)
    _ = native.draw_encoder_ui_icon(
        encoder, atlas, .Ellipsis_Vertical,
        prepared.membership.icon_drawn_rect, tint)
}
