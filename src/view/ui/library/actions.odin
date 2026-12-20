package uilibrary

import core "../../../core"
import collections "../../../collections"
import geometry "../../../core/geometry"
import native "../../native"
import theme "../theme"
import uiaccordion "../layout/accordion"
import uiwidgets "../widgets"
import viewmodel "../model"
import viewpreferences "../../preferences"
import viewtext "../text"
import viewmessages "../../messages"
import log "core:log"
import uuid "core:encoding/uuid"

TREE_ACTION_CONTROL_ID_BASE :: -100000
TREE_ACTION_CONTROL_ID_STRIDE :: 6
TREE_ENTRY_NAME_INPUT_ID :: 6411
TREE_ACTION_DRAWER_PADDING :: f32(4)
TREE_ACTION_BUTTON_GAP :: f32(4)
TREE_ACTION_BUTTON_HEIGHT :: f32(24)
TREE_ACTION_HORIZONTAL_MIN_WIDTH :: f32(190)
TREE_ACTION_TOGGLE_WIDTH :: f32(22)
TREE_ACTION_DRAWER_MIN_HEIGHT :: f32(32)

Tree_Action_Toggle_Style :: struct {
    open: bool,
    selected: bool,
    create: bool,
}

// Admit note actions only for eligible user collection placements.
tree_actions_notes_eligible :: proc(
    set: ^collections.Set, item: ^viewmodel.Ui_Tree_Item) -> bool {
    if set == nil || item == nil || item^.kind != .Placement {
        return false
    }
    identity, identity_error := collections.placement_identity_for_entry(
        set, item^.key)
    if identity_error != .None {
        return false
    }
    _, eligible := viewpreferences.settings_save_collection_note_placement(set, identity)
    return eligible && identity.collection_id != collections.FAVORITES_COLLECTION_ID
}

// Apply action hits in owner order and retire frame-borrowed pointers before topology refresh.
tree_actions_apply_hit :: proc(
    params: Tree_List_Params, hit: Tree_Hit,
    prepared: ^Tree_List_Preparation) -> Tree_Hit {
    result := hit
    if hit.actions_toggle_id != (uuid.Identifier{}) {
        tree_actions_toggle(params, hit.actions_toggle_id)
        tree_actions_refresh_projection(params)
    }
    if hit.actions_move_id != (uuid.Identifier{}) {
        _ = tree_actions_move(params, hit.actions_move_id, hit.actions_move_direction)
        tree_actions_refresh_projection(params)
    }
    if hit.actions_notes_id != (uuid.Identifier{}) {
        tree_actions_note_activate(params.general_state, hit.actions_notes_id)
    }
    tree_actions_reconcile(params)
    if hit.actions_delete_id != (uuid.Identifier{}) {
        _ = tree_collection_delete(params, hit.actions_delete_id,
            params.ui_runtime.library.actions.delete_pointer_clicks > 1)
        result.selected_node, result.toggled_node = nil, nil
        result.hovered_node, result.hovered_expander_node = nil, nil
        prepared.entry_name_prepared = false
        tree_actions_refresh_projection(params)
    }
    return result
}

// Open the same Board transaction from the retained Library action.
tree_actions_note_activate :: proc(
    state: ^core.Euclid_General_State, entry_id: uuid.Identifier) {
    if state == nil {
        return
    }
    _ = library_collection_note_enter_edit(state, entry_id)
}

// tree_actions_note_owner_matches qualifies active note state by placement and generation.
tree_actions_note_owner_matches :: proc(
    state: ^core.Euclid_General_State, item: ^viewmodel.Ui_Tree_Item) -> bool {
    if state == nil || item == nil {
        return false
    }
    note := state^.ui_runtime.library.collection_note
    identity, failure := collections.placement_identity_for_entry(
        &state^.preferences_runtime.collections_state, item^.key)
    return failure == .None && note.status != .Idle &&
        note.generation == state^.animation_memory.generation &&
        (note.status != .Ready || library_collection_note_matches_selection(state)) &&
        note.identity.collection_id == identity.collection_id &&
        note.identity.entry_id == identity.entry_id &&
        note.identity.parent_entry_id == identity.parent_entry_id
}

// tree_actions_note_button_label selects loading, failure, or edit-mode wording.
tree_actions_note_button_label :: proc(
    state: ^core.Euclid_General_State,
    status: viewmodel.Ui_Collection_Note_Status, editing: bool) -> string {
    if status == .Loading || status == .Idle {
        return viewmessages.shell_message(state, .Library_Notes_Loading)
    }
    if status == .Failed {
        return viewmessages.shell_message(state, .Library_Notes_Unavailable)
    }
    return viewmessages.shell_message(state, .Library_Edit_Notes)
}

// tree_actions_cancel_context_capture releases only action-widget press ownership.
tree_actions_cancel_context_capture :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State) {
    if runtime^.input.press_owner.active &&
        tree_actions_control_id_owned(runtime^.input.press_owner.id) {
        runtime^.input.press_owner = {}
    }
}

// tree_actions_close_context flushes an owned name before discarding drawer state.
tree_actions_close_context :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    state: ^core.Euclid_General_State = nil) -> bool {
    if runtime == nil {
        return true
    }
    runtime^.library.actions.delete_confirmation = {}
    if state != nil {
        if !library_entry_name_flush(state) {
            return false
        }
    } else if runtime^.library.entry_name.active &&
        runtime^.library.entry_name.dirty {
        log.error("library_actions_close_blocked_by_unflushed_name")
        return false
    }
    if runtime^.input.press_owner.active &&
        tree_actions_control_id_owned(runtime^.input.press_owner.id) {
        runtime^.input.press_owner = {}
    }
    tree_actions_repair_context_focus(runtime)
    runtime^.library.actions.drawer = {}
    runtime^.library.actions.reorder = {}
    runtime^.library.actions.delete_confirmation = {}
    runtime^.library.actions.press_entry = {}
    runtime^.library.entry_name = {}
    return true
}

// Admit selected creation, custom disclosure, Favorites, or writable custom placements.
tree_actions_eligible :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    set: ^collections.Set,
    selected_item_id: uuid.Identifier,
    search_active: bool,
    item: ^viewmodel.Ui_Tree_Item) -> bool {
    if item == nil || item^.key != selected_item_id || search_active {
        return false
    }
    if item^.kind == .Collections {
        return true
    }
    if item^.kind == .Collection {
        return item^.key != collections.FAVORITES_COLLECTION_ID &&
            tree_actions_ancestors_expanded(projection, item^.parent)
    }
    if item^.kind != .Placement {
        return false
    }
    return tree_actions_placement_eligible(projection, set, item)
}

// Resolve the owning head before admitting controls for a visible placement.
tree_actions_placement_eligible :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    set: ^collections.Set,
    item: ^viewmodel.Ui_Tree_Item) -> bool {
    collection := item^.parent
    for _ in 0..<projection^.count {
        if collection == TREE_NO_ITEM || collection < 0 ||
            collection >= projection^.count {
            return false
        }
        if projection^.items[collection].kind == .Collection {
            break
        }
        collection = projection^.items[collection].parent
    }
    if collection == TREE_NO_ITEM || collection < 0 ||
        collection >= projection^.count {
        return false
    }
    collection_item := projection^.items[collection]
    if collection_item.kind != .Collection ||
        !tree_actions_ancestors_expanded(projection, item^.parent) {
        return false
    }
    if collection_item.key == collections.FAVORITES_COLLECTION_ID {
        return item^.parent == collection
    }
    _, failure := collections.collection_edit_index(set, collection_item.key)
    return failure == .None
}

// tree_actions_ancestors_expanded rejects controls hidden by either collection branch.
tree_actions_ancestors_expanded :: proc(
    projection: ^viewmodel.Ui_Tree_Projection, index: int) -> bool {
    for parent, steps := index, 0;
        parent != TREE_NO_ITEM && steps < projection^.count;
        parent, steps = projection^.items[parent].parent, steps + 1 {
        if !projection^.items[parent].expanded {
            return false
        }
    }
    return true
}

// tree_actions_reconcile closes an owner that no longer matches current UI context.
tree_actions_reconcile :: proc(params: Tree_List_Params) {
    tree_collection_delete_reconcile(params)
    runtime := params.ui_runtime
    if runtime^.input.press_owner.active &&
        tree_actions_control_id_owned(runtime^.input.press_owner.id) &&
        runtime^.library.actions.press_entry != runtime^.library.tree.selected_item_id {
        tree_actions_cancel_context_capture(runtime)
    }
    motion := &runtime^.library.actions.drawer
    if motion^.entry_id == (uuid.Identifier{}) {
        return
    }
    owner := tree_projection_find(&runtime^.library.tree.projection, motion^.entry_id)
    if owner == TREE_NO_ITEM ||
        !tree_actions_eligible(
            &runtime^.library.tree.projection,
            params.collections,
            runtime^.library.tree.selected_item_id,
            params.visibility.search != nil && params.visibility.search^.active,
            runtime^.library.tree.projection.items[owner]) {
        _ = tree_actions_close_context(runtime, params.general_state)
        return
    }
    if params.general_state != nil &&
        params.general_state^.ui_runtime.layout.active_accordion_section != .Library {
        _ = tree_actions_close_context(runtime, params.general_state)
    }
}

// tree_actions_full_height chooses one bounded button arrangement for this pane width.
tree_actions_full_height :: proc(
    panel_width: f32, depth: int, scale := f32(1),
    include_notes := false) -> f32 {
    label_x := (f32(depth) * theme.TREE_INDENT +
        theme.TREE_ROW_LABEL_OFFSET_X) * scale
    available := max(panel_width - label_x - TREE_ACTION_DRAWER_PADDING * scale, 0)
    if available >= TREE_ACTION_HORIZONTAL_MIN_WIDTH * scale {
        rows := 1 if !include_notes else 2
        return (TREE_ACTION_BUTTON_HEIGHT * f32(rows) +
            TREE_ACTION_BUTTON_GAP * f32(rows - 1) +
            TREE_ACTION_DRAWER_PADDING * 2) * scale
    }
    rows := 2 if !include_notes else 3
    return (TREE_ACTION_BUTTON_HEIGHT * f32(rows) +
        TREE_ACTION_BUTTON_GAP * f32(rows - 1) +
        TREE_ACTION_DRAWER_PADDING * 2) * scale
}

// tree_actions_current_height returns sampled drawer extent for one owner identity.
tree_actions_current_height :: proc(
    motion: ^viewmodel.Ui_Tree_Actions_Motion,
    key: uuid.Identifier) -> f32 {
    if motion^.entry_id == key {
        return motion^.height
    }
    return 0
}

// tree_actions_sample advances the selected drawer using the shared disclosure policy.
tree_actions_sample :: proc(
    ctx: Tree_Geometry_Context, item: ^viewmodel.Ui_Tree_Item) -> f32 {
    motion := ctx.drawer
    if motion^.entry_id != item^.key {
        return 0
    }
    scale := ctx.row_height / f32(theme.TREE_ROW_HEIGHT)
    target := TREE_ACTION_DRAWER_MIN_HEIGHT * scale
    if item^.kind == .Placement || item^.kind == .Collection {
        target = tree_actions_full_height(
            ctx.panel.width, tree_item_depth(ctx.projection, item), scale,
            tree_actions_notes_eligible(ctx.collections, item))
        if item^.kind == .Collection {
            target += (TREE_ACTION_BUTTON_HEIGHT + TREE_ACTION_BUTTON_GAP) * scale
        }
    }
    if !motion^.open {
        target = 0
    }
    tree_actions_sample_motion(motion, target, ctx.now_seconds)
    if !motion^.open && !motion^.running && motion^.height <= 0 {
        motion^ = {}
        return 0
    }
    return motion^.height
}

// Sample a disclosure transition while retaining its starting and target extents.
tree_actions_sample_motion :: proc(
    motion: ^viewmodel.Ui_Tree_Actions_Motion, target: f32, now_seconds: f64) {
    if !motion^.running {
        motion^.height = target
        return
    }
    ease := uiaccordion.interface_motion_ease(motion^.start_seconds, now_seconds)
    motion^.height = clamp(motion^.start_height +
        (target - motion^.start_height) * ease, 0, max(target, motion^.start_height))
    if now_seconds >= motion^.start_seconds + uiaccordion.INTERFACE_TRANSITION_SECONDS {
        motion^.height = target
        motion^.running = false
    }
}

// tree_item_depth resolves one bounded item's indentation from its projection chain.
tree_item_depth :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    item: ^viewmodel.Ui_Tree_Item) -> int {
    depth := 0
    for parent, steps := item^.parent, 0;
        parent != TREE_NO_ITEM && steps < projection^.count;
        parent, steps = projection^.items[parent].parent,
            steps + 1 {
        depth += 1
    }
    return depth
}

// tree_actions_toggle starts or reverses motion only for the current selected entry.
tree_actions_toggle :: proc(params: Tree_List_Params, entry_id: uuid.Identifier) {
    index := tree_projection_find(&params.ui_runtime^.library.tree.projection, entry_id)
    if index == TREE_NO_ITEM ||
        !tree_actions_eligible(
            &params.ui_runtime^.library.tree.projection,
            params.collections,
            params.ui_runtime^.library.tree.selected_item_id,
            params.visibility.search != nil && params.visibility.search^.active,
            params.ui_runtime^.library.tree.projection.items[index]) {
        return
    }
    item := params.ui_runtime^.library.tree.projection.items[index]
    if item^.kind == .Collections {
        _ = tree_collection_create(params)
        return
    }
    tree_actions_toggle_drawer(params, item)
}

// Transition an admitted drawer and synchronize its editor and focus lifetime.
tree_actions_toggle_drawer :: proc(
    params: Tree_List_Params, item: ^viewmodel.Ui_Tree_Item) {
    entry_id := item^.key
    motion := &params.ui_runtime^.library.actions.drawer
    if motion^.entry_id != entry_id {
        motion^ = {
            entry_id = entry_id,
        }
    }
    opening := !motion^.open
    if !opening {
        params.ui_runtime^.library.actions.delete_confirmation = {}
    }
    if !opening && !library_entry_name_flush(params.general_state, entry_id) {
        return
    }
    motion^.open = opening
    motion^.start_height = motion^.height
    motion^.start_seconds = params.mouse_input.sample_time_seconds
    motion^.running = !params.reduce_motion
    if !motion^.open {
        params.ui_runtime^.library.actions.reorder = {}
        tree_actions_focus_toggle(params, entry_id)
        params.ui_runtime^.library.entry_name = {}
    }
}

// tree_actions_layout prepares shared content-space geometry for every consumer.
tree_actions_layout :: proc(
    ctx: Tree_Geometry_Context, item: ^viewmodel.Ui_Tree_Item,
    depth: int, content_y: f32) -> viewmodel.Ui_Tree_Actions_Layout {
    result: viewmodel.Ui_Tree_Actions_Layout
    if !tree_actions_eligible(
        ctx.projection, ctx.collections, ctx.selected_item_id,
        ctx.search_active, item) {
        return result
    }
    result.eligible = true
    item_index := tree_projection_find(ctx.projection, item^.key)
    result.toggle_id = tree_actions_control_id(item_index, 0)
    scale := ctx.row_height / f32(theme.TREE_ROW_HEIGHT)
    result.toggle_rect = {
        x = ctx.panel.width - TREE_ACTION_TOGGLE_WIDTH * scale,
        y = content_y,
        width = TREE_ACTION_TOGGLE_WIDTH * scale,
        height = ctx.row_height,
    }
    label_x := (f32(depth) * theme.TREE_INDENT +
        theme.TREE_ROW_LABEL_OFFSET_X) * scale
    result.label_clip = {
        x = label_x,
        y = content_y,
        width = max(result.toggle_rect.x - label_x, 0),
        height = ctx.row_height,
    }
    if ctx.drawer.entry_id != item^.key || ctx.drawer.height <= 0 {
        return result
    }
    result.open = ctx.drawer.open
    result.height = ctx.drawer.height
    result.drawer_rect = {
        x = 0,
        y = content_y + ctx.row_height,
        width = ctx.panel.width,
        height = ctx.drawer.height,
    }
    if item^.kind == .Placement || item^.kind == .Collection {
        tree_actions_layout_buttons(ctx.collections, ctx.projection, item, &result)
    }
    return result
}

// tree_actions_layout_buttons prepares responsive action rectangles and endpoint states.
tree_actions_layout_buttons :: proc(
    set: ^collections.Set,
    projection: ^viewmodel.Ui_Tree_Projection,
    item: ^viewmodel.Ui_Tree_Item,
    layout: ^viewmodel.Ui_Tree_Actions_Layout) {
    scale := layout^.toggle_rect.width / TREE_ACTION_TOGGLE_WIDTH
    padding := TREE_ACTION_DRAWER_PADDING * scale
    button_height := TREE_ACTION_BUTTON_HEIGHT * scale
    available := max(layout^.drawer_rect.width - layout^.label_clip.x - padding, 0)
    inner: geometry.Rectangle = {
        x = layout^.label_clip.x + padding,
        y = layout^.drawer_rect.y + padding,
        width = max(available - padding * 2, 0),
        height = button_height,
    }
    tree_actions_layout_move_rectangles(layout, inner, available, scale)
    layout^.move_up_enabled = tree_actions_neighbor_exists(
        set, item^.key, .Up)
    layout^.move_down_enabled = tree_actions_neighbor_exists(
        set, item^.key, .Down)
    item_index := tree_projection_find(projection, item^.key)
    layout^.move_up_id = tree_actions_control_id(item_index, 1)
    layout^.move_down_id = tree_actions_control_id(item_index, 2)
    layout^.notes_eligible = tree_actions_notes_eligible(set, item)
    if layout^.notes_eligible {
        tree_actions_layout_note_buttons(projection, item, layout, inner, available)
    }
    if item^.kind == .Collection {
        _, failure := collections.collection_edit_index(set, item.key)
        layout.delete_enabled = failure == .None
        tree_collection_delete_layout(layout, inner, item_index, scale)
    }
}

// Arrange sibling move buttons horizontally or vertically for the available width.
tree_actions_layout_move_rectangles :: proc(
    layout: ^viewmodel.Ui_Tree_Actions_Layout,
    inner: geometry.Rectangle, available, scale: f32) {
    button_gap := TREE_ACTION_BUTTON_GAP * scale
    button_height := TREE_ACTION_BUTTON_HEIGHT * scale
    if available >= TREE_ACTION_HORIZONTAL_MIN_WIDTH * scale {
        width := (inner.width - button_gap) * 0.5
        layout^.move_up_rect = {
            x = inner.x,
            y = inner.y,
            width = width,
            height = inner.height,
        }
        layout^.move_down_rect = {
            x = inner.x + width + button_gap,
            y = inner.y,
            width = width,
            height = inner.height,
        }
    } else {
        layout^.move_up_rect = inner
        layout^.move_down_rect = {
            x = inner.x,
            y = inner.y + button_height + button_gap,
            width = inner.width,
            height = button_height,
        }
    }
}

// Place the note authoring action in the drawer's responsive row arrangement.
tree_actions_layout_note_buttons :: proc(
    projection: ^viewmodel.Ui_Tree_Projection,
    item: ^viewmodel.Ui_Tree_Item,
    layout: ^viewmodel.Ui_Tree_Actions_Layout,
    inner: geometry.Rectangle,
    available: f32) {
    scale := layout^.toggle_rect.width / TREE_ACTION_TOGGLE_WIDTH
    button_gap := TREE_ACTION_BUTTON_GAP * scale
    button_height := TREE_ACTION_BUTTON_HEIGHT * scale
    item_index := tree_projection_find(projection, item^.key)
    layout^.notes_id = tree_actions_control_id(item_index, 4)
    notes_row := inner.y + button_height + button_gap
    if available < TREE_ACTION_HORIZONTAL_MIN_WIDTH * scale {
        notes_row = inner.y + (button_height + button_gap) * 2
    }
    layout^.notes_rect = {
        x = inner.x,
        y = notes_row,
        width = inner.width,
        height = button_height,
    }
}

// tree_actions_neighbor_exists derives disabled state from the authoritative sibling model.
tree_actions_neighbor_exists :: proc(
    set: ^collections.Set, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    if set == nil {
        return false
    }
    if collections.find_collection(set, entry_id) >= 0 {
        _, failure := collections.collection_neighbor(set, entry_id, direction)
        return failure == .None
    }
    identity, identity_failure := collections.placement_identity_for_entry(set, entry_id)
    if identity_failure != .None {
        return false
    }
    _, failure := collections.placement_sibling_neighbor(set, identity, direction)
    return failure == .None
}

// tree_actions_control_id assigns each current projection slot a distinct gesture identity.
tree_actions_control_id :: #force_inline proc(index, action: int) -> int {
    return TREE_ACTION_CONTROL_ID_BASE - index * TREE_ACTION_CONTROL_ID_STRIDE - action
}

// tree_actions_control_id_owned identifies the bounded ID band reserved for this drawer.
tree_actions_control_id_owned :: #force_inline proc(id: int) -> bool {
    return id <= TREE_ACTION_CONTROL_ID_BASE &&
        id >= TREE_ACTION_CONTROL_ID_BASE -
            viewmodel.UI_TREE_NODE_CAPACITY * TREE_ACTION_CONTROL_ID_STRIDE - 5
}

// tree_actions_label_clip returns the reserved-name area in screen coordinates.
tree_actions_label_clip :: proc(
    layout: viewmodel.Ui_Tree_Actions_Layout, bounds,
    clip: geometry.Rectangle) -> geometry.Rectangle {
    if !layout.eligible {
        return bounds
    }
    return tree_reveal_intersection({
        x = bounds.x + layout.label_clip.x,
        y = bounds.y,
        width = layout.label_clip.width,
        height = bounds.height,
    }, clip)
}

// tree_actions_screen_rect translates content-space control geometry after scrolling.
tree_actions_screen_rect :: #force_inline proc(
    rect, panel: geometry.Rectangle, scroll_y: f32) -> geometry.Rectangle {
    return {
        x = panel.x + rect.x,
        y = panel.y + rect.y - scroll_y,
        width = rect.width,
        height = rect.height,
    }
}

// tree_actions_screen_clip clips controls to drawer extent, ancestry, and viewport.
tree_actions_screen_clip :: proc(
    row: viewmodel.Ui_Tree_Prepared_Row, panel: geometry.Rectangle, scroll_y: f32) ->
        geometry.Rectangle {
    drawer := tree_actions_screen_rect(row.actions.drawer_rect, panel, scroll_y)
    reveal := row.reveal
    reveal.x += panel.x
    reveal.y += panel.y - scroll_y
    reveal = tree_reveal_intersection(reveal, panel)
    return tree_reveal_intersection(drawer, reveal)
}

// tree_actions_prepare_controls resolves owned pointer gestures against prepared clips.
tree_actions_prepare_controls :: proc(
    params: Tree_List_Params, row: ^viewmodel.Ui_Tree_Prepared_Row,
    prepared: ^Tree_List_Preparation, ctx: Tree_Walk_Context, hit: ^Tree_Hit) {
    if !row^.actions.eligible {
        return
    }
    row_geometry := tree_row_screen_geometry(row^, ctx.panel, ctx.scroll_y)
    toggle_clip := geometry.Rectangle(row_geometry.clip_bounds)
    toggle := tree_actions_screen_rect(row^.actions.toggle_rect, ctx.panel, ctx.scroll_y)
    prepared^.actions_toggle = uiwidgets.update_icon_button({
        id = row^.actions.toggle_id,
        rect = toggle,
        icon_id = .None,
        toggle = row^.actions.open,
        mouse = params.mouse_input,
        interaction_space_rect = toggle_clip,
        interaction_enabled = ctx.allow_clicks &&
            !params.ui_runtime^.library.tree.scroll_dragging,
        inset_scale = 1,
        semantics = {
            clip_bounds = toggle_clip,
        },
    }, &params.ui_runtime^.input.press_owner)
    if prepared^.actions_toggle.clicked {
        hit^.actions_toggle_id = row^.item^.key
    }
    if params.ui_runtime^.input.press_owner.active &&
        params.ui_runtime^.input.press_owner.id == row^.actions.toggle_id {
        params.ui_runtime^.library.actions.press_entry = row^.item^.key
    }
    if !row^.actions.open {
        tree_actions_cancel_closed_capture(params.ui_runtime, row^.actions)
        return
    }
    if row^.item^.kind == .Placement || row^.item^.kind == .Collection {
        tree_actions_prepare_move_buttons(params, row, prepared, ctx, hit)
        if row^.actions.notes_eligible {
            tree_actions_prepare_note_controls(params, row, prepared, ctx, hit)
        }
        tree_collection_delete_prepare(params, row, prepared, ctx, hit)
    }
}

// Prepare placement-specific note actions without borrowing note text into the tree.
tree_actions_prepare_note_controls :: proc(
    params: Tree_List_Params, row: ^viewmodel.Ui_Tree_Prepared_Row,
    prepared: ^Tree_List_Preparation, ctx: Tree_Walk_Context, hit: ^Tree_Hit) {
    if params.general_state == nil {
        return
    }
    clip := tree_actions_screen_clip(row^, ctx.panel, ctx.scroll_y)
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    note := &params.ui_runtime^.library.collection_note
    current := tree_actions_note_owner_matches(params.general_state, row^.item)
    ready := current && note.status == .Ready
    available := ready || current && note.status == .Failed && !note.dirty
    button := tree_actions_screen_rect(row^.actions.notes_rect, ctx.panel, ctx.scroll_y)
    prepared^.actions_notes = uiwidgets.update_text_button(tree_actions_button_params(
        params, row^.actions.notes_id, {
            bounds = button,
            clip_bounds = clip,
        }, available, ctx.allow_clicks), &params.ui_runtime^.input.press_owner)
    if prepared^.actions_notes.clicked {
        hit^.actions_notes_id = row^.item^.key
    }
}

// tree_actions_prepare_move_buttons hit tests the drawer's two ordinary text controls.
tree_actions_prepare_move_buttons :: proc(
    params: Tree_List_Params, row: ^viewmodel.Ui_Tree_Prepared_Row,
    prepared: ^Tree_List_Preparation, ctx: Tree_Walk_Context, hit: ^Tree_Hit) {
    clip := tree_actions_screen_clip(row^, ctx.panel, ctx.scroll_y)
    tree_actions_cancel_clipped_capture(params.ui_runtime, row^.actions, clip)
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    up := tree_actions_screen_rect(row^.actions.move_up_rect, ctx.panel, ctx.scroll_y)
    down := tree_actions_screen_rect(row^.actions.move_down_rect, ctx.panel, ctx.scroll_y)
    prepared^.actions_up = uiwidgets.update_text_button(tree_actions_button_params(
        params, row^.actions.move_up_id, {
            bounds = up,
            clip_bounds = clip,
        }, row^.actions.move_up_enabled, ctx.allow_clicks),
            &params.ui_runtime^.input.press_owner)
    prepared^.actions_down = uiwidgets.update_text_button(tree_actions_button_params(
        params, row^.actions.move_down_id, {
            bounds = down,
            clip_bounds = clip,
        }, row^.actions.move_down_enabled, ctx.allow_clicks),
            &params.ui_runtime^.input.press_owner)
    if params.ui_runtime^.input.press_owner.active &&
        (params.ui_runtime^.input.press_owner.id == row^.actions.move_up_id ||
         params.ui_runtime^.input.press_owner.id == row^.actions.move_down_id) {
        params.ui_runtime^.library.actions.press_entry = row^.item^.key
    }
    if prepared^.actions_up.clicked {
        tree_actions_record_move(hit, row^.item^.key, .Up)
    } else if prepared^.actions_down.clicked {
        tree_actions_record_move(hit, row^.item^.key, .Down)
    }
}

// tree_actions_button_params keeps interaction geometry and disabled policy aligned.
tree_actions_button_params :: proc(
    params: Tree_List_Params, id: int,
    bounds: viewmodel.Ui_Control_Geometry, enabled: bool,
    allow_clicks: bool) -> uiwidgets.Text_Button_Params {
    return {
        id = id,
        rect = bounds.bounds,
        enabled = enabled,
        mouse = params.mouse_input,
        interaction_space_rect = bounds.clip_bounds,
        interaction_enabled = allow_clicks &&
            !params.ui_runtime^.library.tree.scroll_dragging && enabled,
        font = params.font,
        font_resolver = params.font_resolver,
        semantics = {
            clip_bounds = bounds.clip_bounds,
        },
    }
}

// tree_actions_record_move captures only the stable owner and typed direction.
tree_actions_record_move :: proc(
    hit: ^Tree_Hit, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) {
    hit^.actions_move_id = entry_id
    hit^.actions_move_direction = direction
}

// tree_actions_cancel_closed_capture cancels controls as soon as closing begins.
tree_actions_cancel_closed_capture :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    layout: viewmodel.Ui_Tree_Actions_Layout) {
    owner := runtime^.input.press_owner
    if owner.active && owner.kind == .Text_Button &&
        (owner.id == layout.move_up_id || owner.id == layout.move_down_id ||
            owner.id == layout.notes_id || owner.id == layout.delete_id) {
        runtime^.input.press_owner = {}
    }
}

// tree_actions_cancel_clipped_capture prevents releases through a hidden drawer tail.
tree_actions_cancel_clipped_capture :: proc(
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    layout: viewmodel.Ui_Tree_Actions_Layout, clip: geometry.Rectangle) {
    owner := runtime^.input.press_owner
    if owner.active && owner.kind == .Text_Button &&
        (owner.id == layout.move_up_id || owner.id == layout.move_down_id ||
            owner.id == layout.notes_id || owner.id == layout.delete_id) &&
        (clip.width <= 0 || clip.height <= 0) {
        runtime^.input.press_owner = {}
    }
}

// tree_actions_cancel_hidden_capture drops a gesture whose control left shared geometry.
tree_actions_cancel_hidden_capture :: proc(
    params: Tree_List_Params, prepared: ^Tree_List_Preparation) {
    runtime := params.ui_runtime
    owner := runtime^.input.press_owner
    if !owner.active || owner.kind != .Icon_Button && owner.kind != .Text_Button {
        return
    }
    if prepared^.scroll.changed || prepared^.scroll.pointer_reserved ||
        prepared^.scroll.wheel_consumed {
        tree_actions_cancel_context_capture(runtime)
        return
    }
    for row in prepared^.layout.rows[:prepared^.layout.count] {
        if !tree_actions_capture_matches(owner, row.actions) {
            continue
        }
        if tree_actions_capture_visible(
            owner, row, prepared^.scroll.view_rect, prepared^.scroll.scroll_y_out) {
            return
        }
        runtime^.input.press_owner = {}
        return
    }
    tree_actions_cancel_context_capture(runtime)
}

// tree_actions_capture_matches recognizes only this row's three transient controls.
tree_actions_capture_matches :: #force_inline proc(
    owner: viewmodel.Ui_Press_Owner_State,
    layout: viewmodel.Ui_Tree_Actions_Layout) -> bool {
    return owner.id == layout.toggle_id || owner.id == layout.move_up_id ||
        owner.id == layout.move_down_id || owner.id == layout.notes_id ||
        owner.id == layout.delete_id
}

// tree_actions_capture_visible admits only the clipped rectangle owning a gesture.
tree_actions_capture_visible :: proc(
    owner: viewmodel.Ui_Press_Owner_State, row: viewmodel.Ui_Tree_Prepared_Row,
    panel: geometry.Rectangle, scroll_y: f32) -> bool {
    if !row.logical || !row.actions.eligible {
        return false
    }
    if owner.kind == .Icon_Button {
        bounds := tree_actions_screen_rect(row.actions.toggle_rect, panel, scroll_y)
        clip := tree_row_screen_geometry(row, panel, scroll_y).clip_bounds
        return geometry.rectangles_intersect(bounds, clip)
    }
    if !row.actions.open {
        return false
    }
    clip := tree_actions_screen_clip(row, panel, scroll_y)
    button := row.actions.move_up_rect if owner.id == row.actions.move_up_id else
        row.actions.move_down_rect
    if owner.id == row.actions.notes_id {
        button = row.actions.notes_rect
    } else if owner.id == row.actions.delete_id {
        button = row.actions.delete_rect
    }
    bounds := tree_actions_screen_rect(button, panel, scroll_y)
    return geometry.rectangles_intersect(bounds, clip)
}

// tree_actions_move_is_admitted checks the selected, open writable placement.
tree_actions_move_is_admitted :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier) -> bool {
    state := params.general_state
    if state == nil {
        log.error("library_tree_actions_move_without_current_owner")
        return false
    }
    index := tree_projection_find(&params.ui_runtime^.library.tree.projection, entry_id)
    if index == TREE_NO_ITEM ||
        !tree_actions_eligible(
            &params.ui_runtime^.library.tree.projection,
            params.collections,
            params.ui_runtime^.library.tree.selected_item_id,
            params.visibility.search != nil && params.visibility.search^.active,
            params.ui_runtime^.library.tree.projection.items[index]) ||
        state^.ui_runtime.layout.active_accordion_section != .Library ||
        entry_id != state^.ui_runtime.library.tree.selected_item_id {
        log.error("library_tree_actions_move_without_current_owner")
        return false
    }
    return true
}

// tree_actions_move submits a fresh immutable swap through the durable mutation queue.
tree_actions_move :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    state := params.general_state
    if !tree_actions_move_is_admitted(params, entry_id) {
        return false
    }
    if !library_entry_name_flush(state, entry_id) {
        return false
    }
    return tree_actions_submit_move(params, entry_id, direction)
}

// Submit one admitted immutable reorder without requiring the drawer interaction owner.
tree_actions_submit_move :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    if !tree_actions_submit_move_exact(params, entry_id, direction) {
        return false
    }
    state := params.general_state
    if state == nil {
        return false
    }
    params.ui_runtime^.library.tree.selected_item_id = entry_id
    if params.ui_runtime^.semantic_focus != nil {
        params.ui_runtime^.semantic_focus^.active_tree_item = entry_id
    }
    tree_actions_repair_move_focus(params, entry_id, direction)
    return true
}

// Submit an exact reorder without changing playback or roving selection.
tree_actions_submit_move_exact :: proc(
    params: Tree_List_Params, entry_id: uuid.Identifier,
    direction: collections.Move_Direction) -> bool {
    state := params.general_state
    if state == nil {
        return false
    }
    set := &state^.preferences_runtime.collections_state
    mutation, failure := tree_actions_move_mutation(set, entry_id, direction)
    if failure != .None {
        log.errorf("library_tree_actions_move_rejected policy=%v", failure)
        return false
    }
    sampled: viewmodel.Ui_Tree_Reorder_Motion
    tree_reorder_capture(params, &sampled)
    result := viewpreferences.settings_save_collection_mutation(state, mutation)
    if result != .None {
        log.errorf("library_tree_actions_move_rejected error=%v", result)
        return false
    }
    tree_actions_refresh_projection(params)
    sampled.topology_revision =
        params.ui_runtime^.library.tree.projection.topology_revision
    params.ui_runtime^.library.actions.reorder = sampled
    return true
}

// draw_encoded_tree_actions_geometry renders disclosure and attached button surfaces.
draw_encoded_tree_actions_geometry :: proc(
    ctx: Encoded_Tree_Walk_Context, row: viewmodel.Ui_Tree_Prepared_Row) {
    if !row.actions.eligible || !row.logical {
        return
    }
    row_geometry := tree_row_screen_geometry(row, ctx.panel, ctx.scroll_y)
    clip := geometry.Rectangle(row_geometry.clip_bounds)
    toggle := tree_actions_screen_rect(
        row.actions.toggle_rect, ctx.panel, ctx.scroll_y)
    if geometry.rectangles_intersect(toggle, clip) {
        _ = native.draw_encoder_push_scissor(ctx.encoder, clip)
        draw_tree_actions_toggle(
            ctx.encoder, toggle, ctx.actions_toggle, {
                open = row.actions.open,
                selected = ctx.state^.ui_runtime.library.tree.selected_item_id ==
                    row.item^.key,
                create = row.item^.kind == .Collections,
            })
        _ = native.draw_encoder_pop_scissor(ctx.encoder)
    }
    draw_tree_actions_drawer_surfaces(ctx, row)
}

// draw_tree_actions_drawer_surfaces extends the selected row's fill through its drawer.
draw_tree_actions_drawer_surfaces :: proc(
    ctx: Encoded_Tree_Walk_Context, row: viewmodel.Ui_Tree_Prepared_Row) {
    if row.actions.height <= 0 {
        return
    }
    drawer_clip := tree_actions_screen_clip(row, ctx.panel, ctx.scroll_y)
    if drawer_clip.width <= 0 || drawer_clip.height <= 0 {
        return
    }
    _ = native.draw_encoder_push_scissor(ctx.encoder, drawer_clip)
    drawer := tree_actions_screen_rect(
        row.actions.drawer_rect, ctx.panel, ctx.scroll_y)
    _ = native.draw_encoder_rectangle(
        ctx.encoder, drawer, theme.UI_BORDER_COLOR)
    if row.actions.open {
        draw_tree_actions_button_surface(
            ctx.encoder,
            tree_actions_screen_rect(
                row.actions.move_up_rect, ctx.panel, ctx.scroll_y),
            ctx.actions_up, row.actions.move_up_enabled)
        draw_tree_actions_button_surface(
            ctx.encoder,
            tree_actions_screen_rect(
                row.actions.move_down_rect, ctx.panel, ctx.scroll_y),
            ctx.actions_down, row.actions.move_down_enabled)
        if row.actions.notes_eligible {
            draw_tree_actions_note_surfaces(ctx, row)
        }
    }
    tree_collection_delete_draw(ctx, row)
    _ = native.draw_encoder_pop_scissor(ctx.encoder)
}

// Encode note-mode emphasis and the prepared reading-order checkbox.
draw_tree_actions_note_surfaces :: proc(
    ctx: Encoded_Tree_Walk_Context, row: viewmodel.Ui_Tree_Prepared_Row) {
    note := ctx.state^.ui_runtime.library.collection_note
    editing := tree_actions_note_owner_matches(ctx.state, row.item) &&
        note.status == .Ready && note.editing
    notes_rect := tree_actions_screen_rect(
        row.actions.notes_rect, ctx.panel, ctx.scroll_y)
    draw_tree_actions_button_surface(ctx.encoder, notes_rect, ctx.actions_notes, true)
    if editing {
        _ = native.draw_encoder_rectangle_outline(
            ctx.encoder, notes_rect, 1,
            theme.draw_color(ctx.encoder, .Control_Border))
    }
}

// draw_tree_actions_toggle contrasts the row action with its selected or open backing.
draw_tree_actions_toggle :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    result: uiwidgets.Icon_Button_Result, style: Tree_Action_Toggle_Style) {
    dot_color := theme.draw_color(encoder, .Tree_Text) if
        style.selected else theme.draw_color(encoder, .Text)
    if style.open {
        _ = native.draw_encoder_rectangle( encoder, rect,
            theme.UI_TREE_SELECTION_BACKGROUND_COLOR)
        dot_color = theme.draw_color(encoder, .Tree_Text)
    } else if result.hovered || result.pressed || result.action.activated {
        highlight := theme.UI_SELECTED_HOVER_COLOR if style.selected else
            theme.UI_HOVER_COLOR
        _ = native.draw_encoder_rectangle(encoder, rect, highlight)
    }
    center: geometry.Vector2 = {
        rect.x + rect.width * 0.5,
        rect.y + rect.height * 0.5,
    }
    if style.create {
        _ = native.draw_encoder_rectangle(encoder, {
            x = center.x - 5,
            y = center.y - 1,
            width = 10,
            height = 2,
        }, dot_color)
        _ = native.draw_encoder_rectangle(encoder, {
            x = center.x - 1,
            y = center.y - 5,
            width = 2,
            height = 10,
        }, dot_color)
        return
    }
    radius := f32(1.5)
    spacing := f32(4)
    for dot in -1..=1 {
        _ = native.draw_encoder_circle(encoder,
            center + geometry.Vector2{0, f32(dot) * spacing}, radius, dot_color)
    }
}

// draw_tree_actions_button_surface preserves borderless button fills and enabled feedback.
draw_tree_actions_button_surface :: proc(
    encoder: ^native.Draw_Encoder, rect: geometry.Rectangle,
    result: uiwidgets.Text_Button_Result, enabled: bool) {
    fill := theme.UI_COMPONENT_BACKGROUND_COLOR
    if !enabled {
        fill.a = 150
    }
    _ = native.draw_encoder_rectangle(encoder, rect, fill)
    if enabled && (result.hovered || result.pressed || result.action.activated) {
        _ = native.draw_encoder_rectangle(encoder, rect, theme.UI_HOVER_COLOR)
    }
}

// draw_encoded_tree_actions_text emits labels only while the drawer accepts actions.
draw_encoded_tree_actions_text :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    row: viewmodel.Ui_Tree_Prepared_Row,
    panel: geometry.Rectangle, scroll_y: f32) {
    if !row.actions.open || !row.logical {
        return
    }
    clip := tree_actions_screen_clip(row, panel, scroll_y)
    if clip.width <= 0 || clip.height <= 0 {
        return
    }
    _ = native.draw_encoder_push_scissor(encoder, clip)
    draw_tree_actions_button_label(state, encoder, {
        bounds = tree_actions_screen_rect(row.actions.move_up_rect, panel, scroll_y),
        clip_bounds = clip,
    }, viewmessages.shell_message(state, .Library_Move_Up), row.actions.move_up_enabled)
    draw_tree_actions_button_label(state, encoder, {
        bounds = tree_actions_screen_rect(row.actions.move_down_rect, panel, scroll_y),
        clip_bounds = clip,
    }, viewmessages.shell_message(state, .Library_Move_Down),
        row.actions.move_down_enabled)
    if row.actions.notes_eligible {
        draw_tree_actions_note_labels(
            state, encoder, row, panel, scroll_y)
    }
    if row.item^.kind == .Collection {
        draw_tree_actions_button_label(state, encoder, {
            bounds = tree_actions_screen_rect(row.actions.delete_rect, panel, scroll_y),
            clip_bounds = clip,
        }, viewmessages.shell_message(state,
            tree_collection_delete_message(&state^.ui_runtime, row.item^.key)),
            row.actions.delete_enabled)
    }
    _ = native.draw_encoder_pop_scissor(encoder)
}

// Draw the placement-specific note authoring label.
draw_tree_actions_note_labels :: proc(
    state: ^core.Euclid_General_State,
    encoder: ^native.Draw_Encoder,
    row: viewmodel.Ui_Tree_Prepared_Row,
    panel: geometry.Rectangle,
    scroll_y: f32) {
    clip := tree_actions_screen_clip(row, panel, scroll_y)
    note := state^.ui_runtime.library.collection_note
    current := tree_actions_note_owner_matches(state, row.item)
    ready := current && note.status == .Ready
    draw_tree_actions_button_label(state, encoder, {
        bounds = tree_actions_screen_rect(row.actions.notes_rect, panel, scroll_y),
        clip_bounds = clip,
    }, tree_actions_note_button_label(state,
        note.status if current else .Loading, ready && note.editing), ready)
}

// draw_tree_actions_button_label centers one bounded label and dims disabled actions.
draw_tree_actions_button_label :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    bounds: viewmodel.Ui_Control_Geometry, label: string, enabled: bool) {
    rect := bounds.bounds
    clip := tree_reveal_intersection(rect, bounds.clip_bounds)
    if !geometry.rectangles_intersect(rect, clip) {
        return
    }
    text_color := theme.draw_color(encoder, .Text)
    if !enabled {
        text_color = theme.draw_color(encoder, .Disabled_Text)
    }
    _ = native.draw_encoder_push_scissor(encoder, clip)
    viewtext.draw_encoded_colored_label(&state^.font_cache, encoder, label,
        {rect.x + TREE_ACTION_DRAWER_PADDING,
         rect.y + (rect.height - theme.ui_font_size(
            encoder^.ui_text_size_percent)) * 0.5}, text_color)
    _ = native.draw_encoder_pop_scissor(encoder)
}
