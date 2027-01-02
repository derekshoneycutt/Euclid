package uioverlay

import core "../../../core"
import collections "../../../collections"
import geometry "../../../core/geometry"
import uuid "core:encoding/uuid"
import crypto "core:crypto"
import log "core:log"
import viewmodel "../model"
import viewpreferences "../../preferences"
import viewmessages "../../messages"
import buildermodel "../../../animation/builder"
import uilibrary "../library"
import theme "../theme"

MEMBERSHIP_CONTROL_ID :: 2104
MEMBERSHIP_ROW_HEIGHT :: f32(30)
MEMBERSHIP_PADDING :: f32(8)

// Keep existing text-required row geometry while independently enlarging its target.
membership_row_height :: #force_inline proc(
    text_size_percent, control_size_percent: int) -> f32 {
    text_required := max(MEMBERSHIP_ROW_HEIGHT,
        theme.ui_font_size(text_size_percent) + 12)
    control_target := MEMBERSHIP_ROW_HEIGHT *
        theme.ui_control_size_scale(control_size_percent)
    return max(text_required, control_target)
}

// Custom destinations include empty and read-only heads, but never Favorites.
membership_available :: proc(state: ^core.Euclid_General_State) -> bool {
    set := &state.preferences_runtime.collections_state
    for head in set.collections[:set.collection_count] {
        if head.role == .User {
            return true
        }
    }
    return false
}

// Popup identities capture their opening serial; checkboxes additionally capture owner UUIDs.
membership_id :: proc(
    menu: ^viewmodel.Ui_Collection_Membership_State,
    id: uuid.Identifier = {}) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Collection_Membership,
        stable_id = id,
        generation = menu.serial,
    }
}

// Sort reusable indexes in Library order only when the accepted collection revision changes.
membership_order :: proc(state: ^core.Euclid_General_State) -> bool {
    menu := &state.ui_runtime.membership
    set := &state.preferences_runtime.collections_state
    if menu.revision == state.preferences_runtime.collection_revision &&
       menu.count > 0 {
        return true
    }
    if !viewmodel.ui_membership_reserve(menu, set.collection_count) {
        log.error("collection_membership_workspace_failed")
        return false
    }
    count := 0
    for head, index in set.collections[:set.collection_count] {
        if head.role != .User {
            continue
        }
        position := count
        for position > 0 &&
            set.collections[menu.order[position - 1]].order > head.order {
            menu.order[position] = menu.order[position - 1]
            position -= 1
        }
        menu.order[position] = index
        count += 1
    }
    menu.count = count
    menu.revision = state.preferences_runtime.collection_revision
    return count > 0
}

// Discard popup transactions and optionally restore the star-adjacent trigger's focus.
membership_close :: proc(state: ^core.Euclid_General_State, restore: bool) {
    menu := &state.ui_runtime.membership
    if menu.target_kind == .Saved_Recording &&
        state.ui_runtime.recording_removal.placement.collection_id !=
            collections.FAVORITES_COLLECTION_ID {
        state.ui_runtime.recording_removal = {}
    }
    menu.active, menu.pending_valid = false, false
    menu.press_owner = {}
    menu.pressed = {}
    if state.ui_runtime.semantic_focus == nil {
        return
    }
    focus := state.ui_runtime.semantic_focus
    if restore {
        focus.logical_focus = {
            domain = .Animation_Control,
            local_id = u64(uianimation_membership_restore_id(menu)),
        }
        focus.focus_origin = .Keyboard
    } else if focus.logical_focus.domain == .Collection_Membership {
        focus.logical_focus = {}
    }
}

// Resolve the stable animation-overlay focus target restored by popup Escape.
uianimation_membership_restore_id :: proc(
    menu: ^viewmodel.Ui_Collection_Membership_State) -> int {
    if menu.target_kind == .Builder_Recording {
        return viewmodel.BUILDER_SAVE_BUTTON_ID
    }
    return MEMBERSHIP_CONTROL_ID
}

// Reset target-only popup fields before publishing a canonical animation selection.
membership_reset_target :: proc(
    menu: ^viewmodel.Ui_Collection_Membership_State) {
    menu.target_kind = .Canonical_Animation
    menu.recording_id = {}
    menu.builder_generation = 0
    menu.take_serial = 0
}

// Bind a popup to one exact stopped Builder take and its opening geometry.
membership_configure_builder_target :: proc(
    menu: ^viewmodel.Ui_Collection_Membership_State,
    state: ^core.Euclid_General_State,
    take: ^buildermodel.Finalized_Take,
    anchor: geometry.Rectangle) {
    menu.target_kind = .Builder_Recording
    menu.recording_id = take^.recording_id
    menu.builder_generation = take^.builder_generation
    menu.take_serial = take^.serial
    menu.animation_id = {}
    menu.generation = 0
    menu.anchor = anchor
    menu.viewport = state^.ui_runtime.layout.ui_regions.world_rect
    menu.window = state^.ui_runtime.layout.window
}

// Opening captures selection, generation and anchor; no collection data is copied into the popup.
membership_open :: proc(
    state: ^core.Euclid_General_State, anchor: geometry.Rectangle) -> bool {
    if state.julia_interface == nil {
        return false
    }
    target := state.julia_interface.selected_animation
    saved := saved_recording_selection(state)
    if (saved == nil && (target == nil || target.node_kind != .Animation)) ||
        !membership_order(state) {
        log.warn("collection_membership_open_rejected")
        return false
    }
    menu := &state.ui_runtime.membership
    context_menu_close(&state.ui_runtime.context_menu,
        state.ui_runtime.semantic_focus, false)
    menu.serial += 1
    menu.active = true
    membership_reset_target(menu)
    if saved != nil {
        menu.target_kind = .Saved_Recording
        menu.recording_id = saved^.recording_id
        menu.animation_id = {}
    } else {
        menu.animation_id = target.stable_id
    }
    menu.generation = state.julia_interface.content_generation
    menu.anchor = anchor
    menu.viewport = state.ui_runtime.layout.ui_regions.world_rect
    menu.window = state.ui_runtime.layout.window
    membership_finish_open(state,
        state.preferences_runtime.collections_state.collections[menu.order[0]].id)
    return true
}

// Initialize shared popup geometry and focus after its exact target is captured.
membership_finish_open :: proc(
    state: ^core.Euclid_General_State, focus: uuid.Identifier) {
    menu := &state^.ui_runtime.membership
    menu.text_size_percent =
        state.ui_runtime.preferences.values.interface.text_size_percent
    menu.control_size_percent =
        state.ui_runtime.preferences.values.interface.control_size_percent
    scale := theme.ui_control_size_scale(menu.control_size_percent)
    menu.row_height = membership_row_height(
        menu.text_size_percent, menu.control_size_percent)
    menu.header_height = menu.row_height + MEMBERSHIP_PADDING * scale
    menu.scroll_y, menu.drag_offset = 0, 0
    menu.focused = focus
    menu.pending_valid, menu.dragging = false, false
    membership_place(state)
    membership_set_initial_focus(state, menu.focused)
}

// Open the membership popup for the exact stopped Builder take.
membership_open_builder_recording :: proc(
    state: ^core.Euclid_General_State,
    anchor: geometry.Rectangle) -> bool {
    if state == nil {
        return false
    }
    take := &state^.builder.stopped_take
    if state^.builder.recording_phase != .Stopped ||
        take^.shape_count == 0 || take^.recording_id == {} ||
        take^.memory_generation != state^.animation_memory.generation ||
        len(take^.actions) == 0 {
        return false
    }
    set := &state^.preferences_runtime.collections_state
    has_writable := false
    for head in set.collections[:set.collection_count] {
        if head.role == .User && !head.is_read_only {
            has_writable = true
            break
        }
    }
    auto_collection_id: uuid.Identifier
    if !has_writable {
        created_id, created := membership_auto_create_builder_collection(state)
        if !created {
            return false
        }
        auto_collection_id = created_id
    }
    if !membership_order(state) {
        return false
    }
    return membership_initialize_builder_popup(
        state, take, anchor, auto_collection_id, has_writable)
}

// Initialize one exact stopped-take popup without copying collection data.
membership_initialize_builder_popup :: proc(
    state: ^core.Euclid_General_State,
    take: ^buildermodel.Finalized_Take,
    anchor: geometry.Rectangle,
    auto_collection_id: uuid.Identifier,
    has_writable: bool) -> bool {
    menu := &state^.ui_runtime.membership
    context_menu_close(&state^.ui_runtime.context_menu,
        state.ui_runtime.semantic_focus, false)
    menu.serial += 1
    menu.active = true
    membership_configure_builder_target(menu, state, take, anchor)
    focus := auto_collection_id
    if has_writable {
        focus = state^.preferences_runtime.collections_state.collections[menu.order[0]].id
    }
    membership_finish_open(state, focus)
    return true
}

// Create New Collection and New Animation recording placement when none exist.
membership_auto_create_builder_collection :: proc(
    state: ^core.Euclid_General_State) -> (uuid.Identifier, bool) {
    set := &state^.preferences_runtime.collections_state
    collection_id, collection_ok := membership_new_id(set)
    if !collection_ok {
        return {}, false
    }
    entry_id, entry_ok := membership_new_id(set)
    if !entry_ok {
        return {}, false
    }
    take := &state^.builder.stopped_take
    if !membership_auto_create_head(state, set, collection_id) ||
       !membership_auto_create_recording(state, set, collection_id, entry_id, take^) {
        membership_auto_create_rollback(state, set, collection_id)
        return {}, false
    }
    return collection_id, true
}

// Create the localized New Collection head as one display-owned mutation.
membership_auto_create_head :: proc(
    state: ^core.Euclid_General_State,
    set: ^collections.Set,
    collection_id: uuid.Identifier) -> bool {
    name := viewmessages.shell_message(state, .Library_New_Collection)
    mutation, failure := collections.make_collection_create_mutation(
        set, collection_id, name)
    if failure != .None {
        return false
    }
    return viewpreferences.settings_save_collection_mutation(state, mutation, name) ==
        .None
}

// Add the exact stopped take beneath the newly created Collection.
membership_auto_create_recording :: proc(
    state: ^core.Euclid_General_State,
    set: ^collections.Set,
    collection_id, entry_id: uuid.Identifier,
    take: buildermodel.Finalized_Take) -> bool {
    name := viewmessages.shell_message(state, .Library_New_Animation)
    mutation, failure := collections.make_collection_recording_add_mutation(
        set, collection_id, entry_id, take.recording_id, name)
    if failure != .None {
        log.errorf("builder_recording_auto_collection_add_mutation_failed policy=%v",
            failure)
        return false
    }
    result := viewpreferences.settings_save_collection_recording_add(
        state, mutation, take, name)
    if result != .None {
        log.errorf("builder_recording_auto_collection_add_failed error=%v", result)
        return false
    }
    return true
}

// Remove a partially admitted auto-created Collection after recording failure.
membership_auto_create_rollback :: proc(
    state: ^core.Euclid_General_State,
    set: ^collections.Set,
    collection_id: uuid.Identifier) {
    mutation, failure := collections.make_collection_delete_mutation(
        set, collection_id)
    if failure == .None {
        _ = viewpreferences.settings_save_collection_mutation(state, mutation)
    }
}

// Focus the initial collection row without changing the caller's focus origin.
membership_set_initial_focus :: proc(
    state: ^core.Euclid_General_State, id: uuid.Identifier) {
    origin := state.ui_runtime.semantic_focus.focus_origin
    membership_focus(state, id)
    state.ui_runtime.semantic_focus.focus_origin = origin
}

// Anchor loss, recording, target changes and generation replacement invalidate opening intent.
membership_valid :: proc(state: ^core.Euclid_General_State) -> bool {
    menu := &state.ui_runtime.membership
    if menu.target_kind == .Builder_Recording {
        return membership_builder_recording_valid(state)
    }
    if state.julia_interface == nil {
        return false
    }
    return membership_selection_matches(state) &&
        state.julia_interface.content_generation == menu.generation &&
        state.gif_capture_status.gif_capture_phase != .Recording &&
        menu.window == state.ui_runtime.layout.window &&
        menu.text_size_percent ==
            state.ui_runtime.preferences.values.interface.text_size_percent &&
        menu.control_size_percent ==
            state.ui_runtime.preferences.values.interface.control_size_percent &&
        collections.find_collection(
            &state.preferences_runtime.collections_state, menu.focused) >= 0 &&
        menu.viewport == state.ui_runtime.layout.ui_regions.world_rect &&
        membership_available(state)
}

// Saved popup identity follows the definition across surviving occurrences.
membership_selection_matches :: proc(state: ^core.Euclid_General_State) -> bool {
    menu := &state^.ui_runtime.membership
    if menu^.target_kind == .Saved_Recording {
        selected := saved_recording_selection(state)
        return selected != nil && selected^.recording_id == menu^.recording_id
    }
    target := state^.julia_interface^.selected_animation
    return target != nil && target^.node_kind == .Animation &&
        target^.stable_id == menu^.animation_id
}

// Builder recordings remain valid until Stop/Refresh/navigation invalidates the take.
membership_builder_recording_valid :: proc(
    state: ^core.Euclid_General_State) -> bool {
    menu := &state.ui_runtime.membership
    runtime := &state^.builder
    builder_selected := state^.julia_interface != nil &&
        state^.julia_interface.selected_animation != nil &&
        state^.julia_interface.selected_animation.node_kind == .Builder
    return builder_selected &&
        buildermodel_builder_recording_popup_valid(
        runtime, menu.recording_id, menu.builder_generation,
        menu.take_serial) &&
        state.gif_capture_status.gif_capture_phase != .Recording &&
        menu.window == state.ui_runtime.layout.window &&
        menu.text_size_percent ==
            state.ui_runtime.preferences.values.interface.text_size_percent &&
        menu.control_size_percent ==
            state.ui_runtime.preferences.values.interface.control_size_percent &&
        collections.find_collection(
            &state.preferences_runtime.collections_state, menu.focused) >= 0 &&
        menu.viewport == state.ui_runtime.layout.ui_regions.world_rect &&
        membership_available(state)
}

// Match one Builder popup to the exact stopped take identity.
buildermodel_builder_recording_popup_valid :: proc(
    runtime: ^buildermodel.Runtime,
    recording_id: uuid.Identifier,
    builder_generation, take_serial: u64) -> bool {
    return runtime.recording_phase == .Stopped &&
        runtime.stopped_take.recording_id == recording_id &&
        runtime.stopped_take.builder_generation == builder_generation &&
        runtime.stopped_take.serial == take_serial &&
        runtime.stopped_take.shape_count > 0 &&
        len(runtime.stopped_take.actions) > 0
}

// Bound the header and scroll viewport to the current world pane.
membership_place :: proc(state: ^core.Euclid_General_State) {
    menu := &state.ui_runtime.membership
    pane := menu.viewport
    scale := theme.ui_control_size_scale(menu.control_size_percent)
    padding := MEMBERSHIP_PADDING * scale
    width := min(f32(360) * scale, max(pane.width - 2*padding, 0))
    height := min(f32(menu.count)*menu.row_height + menu.header_height + padding,
        max(pane.height - 2*padding, 0))
    menu.bounds = {
        x = clamp(menu.anchor.x + menu.anchor.width - width,
            pane.x + padding, pane.x + max(padding, pane.width - width - padding)),
        y = max(pane.y + padding, menu.anchor.y - height - 4*scale),
        width = width,
        height = height,
    }
    menu.clip = {
        x = menu.bounds.x + padding,
        y = menu.bounds.y + menu.header_height,
        width = max(width - 2*padding, 0),
        height = max(height - menu.header_height - padding, 0),
    }
    menu.scroll_y = clamp(menu.scroll_y, 0,
        max(f32(menu.count)*menu.row_height - menu.clip.height, 0))
}

// Capture the exact accepted placement at activation so later stale removal cannot retarget.
membership_request :: proc(
    state: ^core.Euclid_General_State, id: uuid.Identifier,
    multiple_click := false) -> bool {
    menu := &state.ui_runtime.membership
    index, failure := collections.collection_edit_index(
        &state.preferences_runtime.collections_state, id)
    if !menu.active || !membership_valid(state) || failure != .None || index < 0 ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked {
        log.warn("collection_membership_stale_action")
        return false
    }
    if menu.pending_valid {
        log.warn("collection_membership_pending_action_rejected")
        return false
    }
    menu.pending_multiple_click = multiple_click
    if menu.target_kind != .Canonical_Animation {
        membership_recording_request(state, id)
        return menu.pending_valid
    }
    identity, policy := collections.collection_animation_identity(
        &state.preferences_runtime.collections_state, id, menu.animation_id)
    if policy != .None && policy != .Not_In_Collection {
        log.warnf("collection_membership_query_rejected policy=%v", policy)
        return false
    }
    menu.pending, menu.pending_placement = id, identity
    menu.pending_checked, menu.pending_valid = policy == .None, true
    return true
}

// Capture exact Builder recording membership for one collection checkbox.
membership_recording_request :: proc(
    state: ^core.Euclid_General_State, id: uuid.Identifier) {
    menu := &state^.ui_runtime.membership
    identity, policy := collections.collection_recording_identity(
        &state^.preferences_runtime.collections_state, id, menu.recording_id)
    if policy != .None && policy != .Not_In_Collection {
        log.warnf("builder_recording_membership_query_rejected policy=%v", policy)
        return
    }
    menu.pending, menu.pending_placement = id, identity
    menu.pending_checked, menu.pending_valid = policy == .None, true
}

// Generate a fresh collision-checked identity without reviving removed aliases or positions.
membership_new_id :: proc(set: ^collections.Set) -> (uuid.Identifier, bool) {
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
           collections.find_entry(set, candidate) < 0 &&
            collections.find_collection(set, candidate) < 0 {
            return candidate, true
        }
    }
    return {}, false
}

// Resolve pending intent after flushing a destructive target's dirty name in queue order.
membership_pending_mutation :: proc(
    state: ^core.Euclid_General_State) -> (collections.Mutation, bool) {
    menu := &state.ui_runtime.membership
    set := &state.preferences_runtime.collections_state
    mutation: collections.Mutation
    failure: collections.Policy_Error
    if menu.target_kind == .Builder_Recording {
        return membership_pending_recording_mutation(state)
    }
    if menu.pending_checked {
        if !uilibrary.library_entry_name_flush(state, menu.pending_placement.entry_id) {
            log.warn("collection_membership_name_flush_rejected")
            return {}, false
        }
        mutation, failure = collections.make_collection_animation_remove_mutation(
            set, menu.pending_placement)
    } else {
        id, ok := membership_new_id(set)
        if !ok {
            log.error("collection_membership_identity_failed")
            return {}, false
        }
        mutation, failure = collections.make_collection_animation_add_mutation(
            set, menu.pending, id, menu.animation_id)
    }
    if failure != .None {
        log.warnf("collection_membership_rejected policy=%v", failure)
        return {}, false
    }
    return mutation, true
}

// Build one exact add/remove mutation for a Builder recording checkbox.
membership_pending_recording_mutation :: proc(
    state: ^core.Euclid_General_State) -> (collections.Mutation, bool) {
    menu := &state^.ui_runtime.membership
    set := &state^.preferences_runtime.collections_state
    if menu.pending_checked {
        if !uilibrary.library_entry_name_flush(
            state, menu.pending_placement.entry_id) {
            log.warn("builder_recording_name_flush_rejected")
            return {}, false
        }
        mutation, failure := collections.make_collection_recording_remove_mutation(
            set, menu.pending_placement)
        if failure != .None {
            log.warnf("builder_recording_membership_rejected policy=%v", failure)
            return {}, false
        }
        return mutation, true
    }
    id, ok := membership_new_id(set)
    if !ok {
        log.error("builder_recording_identity_failed")
        return {}, false
    }
    mutation, failure := collections.make_collection_recording_add_mutation(
        set, menu.pending, id, menu.recording_id,
        viewmessages.shell_message(state, .Library_New_Animation))
    if failure != .None {
        log.warnf("builder_recording_membership_rejected policy=%v", failure)
        return {}, false
    }
    return mutation, true
}

// Apply accepted membership before Library borrows projection rows for this frame.
membership_commit :: proc(state: ^core.Euclid_General_State, now: f64 = 0) {
    menu := &state.ui_runtime.membership
    if !menu.pending_valid {
        return
    }
    menu.pending_valid = false
    if !menu.active || !membership_valid(state) {
        log.warn("collection_membership_stale_commit")
        return
    }
    if menu.target_kind == .Saved_Recording {
        membership_commit_saved_recording(state, now)
        return
    }
    mutation, ok := membership_pending_mutation(state)
    if !ok {
        return
    }

    if menu.target_kind == .Builder_Recording {
        membership_commit_builder_recording(state, mutation)
        return
    }
    result := viewpreferences.settings_save_collection_mutation(
        state, mutation, state.julia_interface.selected_animation.name)
    if result != .None {
        log.errorf("collection_membership_rejected error=%v", result)
    }
}

// Builder adds stage their action payload; removals edit only the placement.
membership_commit_builder_recording :: proc(
    state: ^core.Euclid_General_State, mutation: collections.Mutation) {
    name := viewmessages.shell_message(state, .Library_New_Animation)
    result: collections.Mutation_Error
    if mutation.kind == .Add_Collection_Recording {
        result = viewpreferences.settings_save_collection_recording_add(
            state, mutation, state^.builder.stopped_take, name)
    } else {
        result = viewpreferences.settings_save_collection_mutation(state, mutation, name)
    }
    if result != .None {
        log.errorf("builder_recording_membership_rejected error=%v", result)
    }
}

// Edit a saved occurrence without borrowing a Builder take or rewriting its definition.
membership_commit_saved_recording :: proc(
    state: ^core.Euclid_General_State, now: f64) {
    menu := &state^.ui_runtime.membership
    result: collections.Mutation_Error
    if menu^.pending_checked {
        if !saved_recording_confirm_removal(
            state, menu^.pending_placement, menu^.recording_id, now,
            menu^.pending_multiple_click) {
            return
        }
        result = saved_recording_remove(state, menu^.pending_placement)
    } else {
        result = saved_recording_add(state, menu^.pending)
    }
    if result != .None {
        log.warnf("saved_recording_membership_rejected error=%v", result)
    }
}
