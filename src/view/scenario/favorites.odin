package viewscenario

import scenario "../../evidence/scenario"
import collections "../../collections"
import geometry "../../core/geometry"
import input "../input"
import viewmodel "../ui/model"
import uianimation "../ui/animation"
import uilibrary "../ui/library"
import uisemantics "../ui/semantics"
import uioverlay "../ui/overlay"
import ui "../ui"
import uiaccordion "../ui/layout/accordion"
import uuid "core:encoding/uuid"
import log "core:log"
import viewsharing "../sharing"
import sharingmodel "../sharing/model"
import sharing "../../sharing"

// One bounded placement and playback baseline for Favorites acceptance.
Scenario_Favorites_Memory :: struct {
    placement: uuid.Identifier,
    playback: uuid.Identifier,
    animation_generation: u64,
}

// Split a bounded operation or placement address without allocating.
scenario_favorites_split :: proc(text: string) -> (string, string) {
    for value, index in text {
        if value == ':' {
            return text[:index], text[index + 1:]
        }
    }
    return text, ""
}

// Compare one custom placement name using `address|expected` scenario syntax.
scenario_favorites_name_matches :: proc(
    runtime: ^Scenario_Runtime, text: string) -> bool {
    address, expected := scenario_favorites_split_on(text, '|')
    if address == text {
        return false
    }
    item := scenario_favorites_item(runtime, address)
    if item == nil {
        return false
    }
    set := &runtime^.state^.preferences_runtime.collections_state
    collection_index := collections.find_collection(set, item^.key)
    if collection_index >= 0 {
        head := set^.collections[collection_index]
        return string(head.name[:head.name_length]) == expected
    }
    entry_index := collections.find_entry(set, item^.key)
    if entry_index < 0 {
        return false
    }
    entry := &set^.entries[entry_index]
    actual := string(entry.custom_name[:entry.custom_name_length])
    return actual == expected
}

// Split one bounded scenario string at its first requested delimiter.
scenario_favorites_split_on :: proc(
    text: string, delimiter: rune) -> (string, string) {
    for value, index in text {
        if value == delimiter {
            return text[:index], text[index + 1:]
        }
    }
    return text, ""
}

// Confirm the published Favorite editor is the ordinary effective input owner.
scenario_favorites_name_editor_focused :: proc(
    ui: ^viewmodel.Euclid_Ui_Runtime_State) -> bool {
    focus := ui^.input.interaction_frame.effective_focus
    return uilibrary.library_entry_name_visible(ui) &&
        focus.kind == .Input_Box &&
        focus.id == uilibrary.TREE_ENTRY_NAME_INPUT_ID
}

// Override only scenario-authored pointer facts through the ordinary UI input path.
scenario_pointer_frame :: proc(
    runtime: ^Scenario_Runtime, frame: input.Input_Frame) -> input.Input_Frame {
    result := frame
    if runtime^.reorder_sample_active {
        result.sample_time_seconds = runtime^.reorder_sample_time
    } else {
        result.sample_time_seconds = max(
            result.sample_time_seconds, runtime^.reorder_sample_floor)
    }
    runtime^.reorder_frame_time = result.sample_time_seconds
    if runtime^.pointer_override {
        result.window_focused = true
        previous := result.mouse_position
        result.mouse_position = {
            x = runtime^.pointer_position.x,
            y = runtime^.pointer_position.y,
        }
        result.mouse_moved = result.mouse_moved ||
            previous.x != result.mouse_position.x ||
            previous.y != result.mouse_position.y
        result.mouse_down = {.Left} if runtime^.pointer_down else {}
        result.mouse_pressed = {.Left} if runtime^.pointer_pressed else {}
        result.mouse_released = {.Left} if runtime^.pointer_released else {}
        if runtime^.pointer_wheel_delta != 0 {
            result.mouse_wheel_delta = runtime^.pointer_wheel_delta
        }
        runtime^.pointer_pressed = false
        runtime^.pointer_released = false
        runtime^.pointer_wheel_delta = 0
    }
    return result
}

// Queue a control-addressed pointer sample for the next ordinary display frame.
scenario_favorites_pointer :: proc(
    runtime: ^Scenario_Runtime, bounds: geometry.Rectangle,
    operation: string) -> bool {
    if operation != "hover" && operation != "press" && operation != "release" {
        return false
    }
    if bounds.width <= 0 || bounds.height <= 0 {
        return false
    }
    runtime^.pointer_override = true
    runtime^.pointer_position = {
        bounds.x + bounds.width * 0.5,
        bounds.y + bounds.height * 0.5,
    }
    runtime^.pointer_pressed = operation == "press"
    runtime^.pointer_released = operation == "release"
    runtime^.pointer_down = operation == "press"
    return true
}

// Route star focus and pointer gestures through the existing UI owners.
scenario_favorite_control :: proc(
    runtime: ^Scenario_Runtime,
    operation: string) -> bool {
    state := runtime^.state
    if uianimation.animation_favorite_target(state^.julia_interface) == nil {
        return false
    }
    if operation == "leave" {
        runtime^.pointer_override = true
        runtime^.pointer_position = {-1, -1}
        runtime^.pointer_down = false
        return true
    }
    if operation == "focus" {
        return uisemantics.semantic_apply_external_action(
            state^.ui_runtime.semantic_focus,
            uisemantics.semantic_control_id(
                .Animation_Control, uianimation.ANIMATION_FAVORITE_BUTTON_ID),
            .Focus)
    }
    slots := uianimation.animation_control_layout_slots(
        geometry.Rectangle(state^.ui_runtime.layout.ui_regions.world_rect), true,
        uioverlay.membership_available(state))
    return scenario_favorites_pointer(runtime, slots.favorite, operation)
}

// Resolve canonical and Favorites occurrences separately using current stable identities.
scenario_favorites_item :: proc(
    runtime: ^Scenario_Runtime, address: string) -> ^viewmodel.Ui_Tree_Item {
    state := runtime^.state
    key: uuid.Identifier
    if address == "collections" {
        key = viewmodel.TREE_COLLECTIONS_ROOT_ID
    } else if address == "favorites" {
        key = collections.FAVORITES_COLLECTION_ID
    } else if address == "selected_collection" ||
        address == "first_collection" || address == "last_collection" {
        return scenario_custom_collection(runtime, address)
    } else {
        domain, name := scenario_favorites_split(address)
        resolved, found := scenario_animation_placement_key(runtime, domain, name)
        if !found {
            return nil
        }
        key = resolved
    }
    projection := &state^.ui_runtime.library.tree.projection
    index := uilibrary.tree_projection_find(projection, key)
    return projection^.items[index] if index >= 0 else nil
}

// Resolve canonical targets independently from occurrence identity and duplicate display labels.
scenario_animation_placement_key :: proc(
    runtime: ^Scenario_Runtime, domain, name: string) -> (uuid.Identifier, bool) {
    state := runtime.state
    if domain == "recording" {
        return scenario_recording_placement_key(
            &state.preferences_runtime.collections_state, name)
    }
    animation := scenario_find_animation(state.julia_interface, name)
    if animation == nil {
        return {}, false
    }
    if domain == "catalogue" {
        return animation.stable_id, true
    }
    set := &state.preferences_runtime.collections_state
    if domain == "favorite" {
        return uianimation.animation_favorite_entry(set, animation.stable_id)
    }
    if domain == "first_collection" || domain == "last_collection" {
        owner := scenario_collection_endpoint(set, domain == "first_collection")
        identity, failure := collections.collection_animation_identity(
            set, owner, animation.stable_id)
        return identity.entry_id, failure == .None
    }
    return {}, false
}

// Resolve a saved recording placement by its durable canonical title.
scenario_recording_placement_key :: proc(
    set: ^collections.Set, name: string) -> (uuid.Identifier, bool) {
    for entry in set^.entries[:set^.entry_count] {
        if entry.kind == .Recording &&
           string(entry.canonical_name[:entry.canonical_name_length]) == name {
            return entry.id, true
        }
    }
    return {}, false
}

// Resolve only a live custom collection head from the current Library selection.
scenario_custom_collection :: proc(
    runtime: ^Scenario_Runtime, address: string) -> ^viewmodel.Ui_Tree_Item {
    state := runtime^.state
    key := state^.ui_runtime.library.tree.selected_item_id
    set := &state^.preferences_runtime.collections_state
    if address != "selected_collection" {
        key = scenario_collection_endpoint(set, address == "first_collection")
    }
    index := collections.find_collection(set, key)
    if index < 0 || set^.collections[index].role != .User {
        return nil
    }
    projection := &state^.ui_runtime.library.tree.projection
    node := uilibrary.tree_projection_find(projection, key)
    return projection^.items[node] if node >= 0 else nil
}

// Address a published tree occurrence; hidden or disabled rows reject actions.
scenario_library_placement :: proc(
    runtime: ^Scenario_Runtime, text: string) -> bool {
    if text == "expand_all" {
        return scenario_favorites_expand_all(runtime)
    }
    if handled, accepted := scenario_exchange_control(runtime, text); handled {
        return accepted
    }
    if text == "scroll_top" {
        return scenario_library_queue_command(runtime, {
            target = uilibrary.tree_semantic_id(),
            kind = .Set_Scroll_Value,
        })
    }
    if text == "focus_library" {
        return uisemantics.semantic_apply_external_action(
            runtime^.state^.ui_runtime.semantic_focus,
            uisemantics.semantic_control_id(.Accordion,
                int(viewmodel.Ui_Accordion_Section.Library) + 1),
            .Focus)
    }
    operation, address := scenario_favorites_split(text)
    if handled, accepted := scenario_membership_control(runtime, operation, address);
       handled {
        return accepted
    }
    if operation == "select_recording" {
        return scenario_select_recording_placement(runtime, address)
    }
    if operation == "swap_sample" {
        return scenario_reorder_sample(runtime, address)
    }
    return scenario_library_addressed_action(runtime, operation, address)
}

// Dispatch an ordinary Library action only after resolving its published item.
scenario_library_addressed_action :: proc(
    runtime: ^Scenario_Runtime, operation, address: string) -> bool {
    item := scenario_favorites_item(runtime, address)
    if item == nil {
        return false
    }
    if handled, accepted := scenario_collection_control(
        runtime, item, operation); handled {
        return accepted
    }
    return scenario_library_item_action(runtime, item, operation)
}

// Resolve a recording address to its published placement before selecting it.
scenario_select_recording_placement :: proc(
    runtime: ^Scenario_Runtime, address: string) -> bool {
    key, found := scenario_recording_placement_key(
        &runtime^.state^.preferences_runtime.collections_state, address)
    if !found {
        return false
    }
    projection := &runtime^.state^.ui_runtime.library.tree.projection
    index := uilibrary.tree_projection_find(projection, key)
    if index == uilibrary.TREE_NO_ITEM {
        return false
    }
    return scenario_recording_semantic_select(runtime, projection^.items[index])
}

// Select an off-screen recording through the ordinary semantic tree owner command.
scenario_recording_semantic_select :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item) -> bool {
    state := runtime^.state
    params: uilibrary.Tree_List_Params = {
        general_state = state,
        collections = &state^.preferences_runtime.collections_state,
        ji = state^.julia_interface,
        ui_runtime = &state^.ui_runtime,
        scroll_y = &state^.ui_runtime.library.tree.scroll_y,
        visibility = {
            search = &state^.ui_runtime.library.search,
        },
        reduce_motion =
            state^.ui_runtime.preferences.values.interface.reduce_motion ||
            state^.ui_runtime.platform_reduce_motion,
    }
    _ = uilibrary.tree_apply_semantic_command(params, item, {
        target = uilibrary.tree_placement_semantic_id(item),
        kind = .Select,
    })
    return true
}

// Route debug exchange requests through the normal display-owned exchange service.
scenario_exchange_control :: proc(
    runtime: ^Scenario_Runtime, text: string) -> (bool, bool) {
    operation, argument := scenario_favorites_split(text)
    if operation == "exchange_export" {
        address, path := scenario_favorites_split_on(argument, '|')
        item := scenario_favorites_item(runtime, address)
        if item == nil || item^.kind != .Collection {
            return true, false
        }
        selected: [1]uuid.Identifier = {item^.key}
        return true, viewsharing.exchange_runtime_request_export(
            runtime^.state, selected[:], path) == .Started
    }
    if operation == "exchange_import" {
        return true, viewsharing.exchange_runtime_request_import(
            runtime^.state, argument) == .Started
    }
    if operation == "exchange_confirm" {
        exchange := viewsharing.exchange_runtime_get(runtime^.state)
        if exchange == nil || exchange.phase != sharing.Exchange_Phase.Staged {
            return true, false
        }
        selected: [sharingmodel.EXCHANGE_SELECTION_CAPACITY]bool
        for index in 0..<exchange.resolved_collection_count {
            selected[index] = true
        }
        return true, viewsharing.exchange_runtime_confirm_import(
            runtime^.state, selected[:exchange.resolved_collection_count]) == .Started
    }
    return false, false
}

// Resolve placement editor and sibling-order actions through their published controls.
scenario_library_item_action :: proc(
    runtime: ^Scenario_Runtime,
    item: ^viewmodel.Ui_Tree_Item, operation: string) -> bool {
    if operation == "name_press" || operation == "name_release" {
        return scenario_library_name_pointer(runtime, item, operation)
    }
    if operation == "actions_focus" || operation == "actions_open" ||
        operation == "move_up" || operation == "move_down" {
        return scenario_reorder_control(runtime, item, operation)
    }
    if operation == "notes_focus" || operation == "notes_activate" ||
        operation == "notes_press" || operation == "notes_release" ||
        operation == "notes_on_top" {
        return scenario_library_note_control(runtime, item, operation)
    }
    if operation == "note_input_press" || operation == "note_input_release" {
        return scenario_library_note_input_pointer(runtime, item, operation)
    }
    if operation == "note_order_press" || operation == "note_order_release" {
        return scenario_library_note_footer_pointer(runtime, item, operation)
    }
    if operation == "presentation_link_focus" {
        return scenario_presentation_link_focus(runtime)
    }
    if operation == "board_save_press" || operation == "board_save_release" {
        return scenario_library_board_save_pointer(runtime, item, operation)
    }
    if operation == "board_edit_press" || operation == "board_edit_release" ||
        operation == "board_cancel_press" || operation == "board_cancel_release" ||
        operation == "board_name_press" || operation == "board_name_release" {
        return scenario_library_board_input_pointer(runtime, item, operation)
    }
    return scenario_library_published_action(runtime, item, operation)
}

// Route Board Edit, Name, and Cancel through their published control geometry.
scenario_library_board_input_pointer :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    if operation == "board_edit_press" || operation == "board_edit_release" {
        return scenario_library_board_control_pointer(
            runtime, uianimation.ANIMATION_EDIT_BUTTON_ID, operation)
    }
    if operation == "board_name_press" || operation == "board_name_release" {
        return scenario_library_board_name_action(runtime, item, operation)
    }
    if operation == "board_cancel_press" || operation == "board_cancel_release" {
        return scenario_library_board_control_pointer(
            runtime, uianimation.ANIMATION_EDIT_CANCEL_BUTTON_ID, operation)
    }
    return false
}

// Focus the exact open Board Name input for scenario text routing.
scenario_library_board_name_action :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    ui := &runtime^.state^.ui_runtime
    draft := &ui^.library.placement_edit
    if !draft^.active || draft^.entry_id != item^.key {
        return false
    }
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    id.stable_id = draft^.entry_id
    id.generation = ui^.library.placement_edit_serial
    ui^.semantic_focus^.logical_focus = id
    ui^.semantic_focus^.focus_origin = .Pointer
    ui^.input.interaction_frame.logical_focus = {
        kind = .Input_Box,
        id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    }
    ui^.input.interaction_frame.effective_focus =
        ui^.input.interaction_frame.logical_focus
    ui^.input.press_owner = {} if operation == "board_name_release" else {
        active = true,
        kind = .Input_Box,
        id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    }
    return true
}

// Route one published Board Edit or Cancel control through the ordinary pointer frame.
scenario_library_board_control_pointer :: proc(
    runtime: ^Scenario_Runtime, control_id: int,
    operation: string) -> bool {
    ui := &runtime^.state^.ui_runtime
    snapshot := uisemantics.semantic_snapshot(ui^.semantic_focus)
    index := uisemantics.semantic_node_index(snapshot,
        uisemantics.semantic_control_id(.Animation_Control, control_id))
    if index < 0 {
        return false
    }
    pointer := "press" if operation == "board_edit_press" ||
        operation == "board_cancel_press" else "release"
    return scenario_favorites_pointer(
        runtime, snapshot^.nodes[index].bounds, pointer)
}

// Click the published Board Save button for the exact open edit draft.
scenario_library_board_save_pointer :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    ui := &runtime^.state^.ui_runtime
    draft := &ui^.library.placement_edit
    if operation == "board_save_release" && !draft^.active {
        runtime^.pointer_override = true
        runtime^.pointer_pressed = false
        runtime^.pointer_released = true
        runtime^.pointer_down = false
        return true
    }
    if !draft^.active || draft^.entry_id != item^.key {
        return false
    }
    snapshot := uisemantics.semantic_snapshot(ui^.semantic_focus)
    index := uisemantics.semantic_node_index(snapshot,
        uisemantics.semantic_control_id(.Animation_Control,
            uianimation.ANIMATION_EDIT_SAVE_BUTTON_ID))
    if index < 0 {
        return false
    }
    return scenario_favorites_pointer(runtime, snapshot^.nodes[index].bounds,
        "press" if operation == "board_save_press" else "release")
}

// Click published editor footer bounds through the ordinary pointer routing path.
scenario_library_note_footer_pointer :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    note := &runtime^.state^.ui_runtime.library.collection_note
    if !note^.editing || note^.status != .Ready ||
        note^.identity.entry_id != item^.key {
        return false
    }
    order := operation == "note_order_press" || operation == "note_order_release"
    id: viewmodel.Ui_Node_Id = {
        domain = .Presentation,
        local_id = viewmodel.LIBRARY_COLLECTION_NOTE_ORDER_ID,
        stable_id = item^.key,
        generation = note^.request_id,
    }
    snapshot := uisemantics.semantic_snapshot(runtime^.state^.ui_runtime.semantic_focus)
    index := uisemantics.semantic_node_index(snapshot, id)
    if index < 0 {
        return false
    }
    bounds := snapshot^.nodes[index].bounds
    if order {
        bounds.x += bounds.width*0.5
        bounds.width *= 0.5
    }
    pointer := "press" if operation == "note_order_press" else "release"
    return scenario_favorites_pointer(runtime, bounds, pointer)
}

// Focus the live published presentation link through its semantic control.
scenario_presentation_link_focus :: proc(runtime: ^Scenario_Runtime) -> bool {
    if runtime == nil || runtime.state == nil {
        return false
    }
    snapshot := uisemantics.semantic_snapshot(
        runtime^.state^.ui_runtime.semantic_focus)
    if snapshot == nil {
        return false
    }
    for node in snapshot^.nodes[:snapshot^.node_count] {
        if node.id.domain == .Presentation &&
            node.parent.domain == .Presentation &&
            node.parent.local_id == 0 &&
            node.role == .Button && .Activate in node.actions {
            return uisemantics.semantic_apply_external_action(
                runtime^.state^.ui_runtime.semantic_focus,
                node.id, .Focus)
        }
    }
    return false
}

// Route note-editor focus through its ordinary display pointer target.
scenario_library_note_input_pointer :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    note := &runtime^.state^.ui_runtime.library.collection_note
    if !note^.editing || note^.status != .Ready ||
        note^.identity.entry_id != item^.key ||
        note^.editor_rect.width <= 0 || note^.editor_rect.height <= 0 {
        return false
    }
    if operation == "note_input_release" {
        ui := &runtime^.state^.ui_runtime
        ui^.semantic_focus^.logical_focus = {
            domain = .Presentation,
            local_id = viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID,
            stable_id = note^.identity.entry_id,
            generation = note^.request_id,
        }
        ui^.input.interaction_frame.logical_focus = {
            kind = .Input_Box,
            id = viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID,
        }
        ui^.input.interaction_frame.effective_focus =
            ui^.input.interaction_frame.logical_focus
        ui^.input.press_owner = {}
    }
    pointer := "press" if operation == "note_input_press" else "release"
    return scenario_favorites_pointer(runtime, note^.editor_rect, pointer)
}

// Route note controls through their published placement-qualified semantic nodes.
scenario_library_note_control :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    state := runtime^.state
    action := uilibrary.TREE_ACTION_NOTES
    kind := viewmodel.Ui_Focus_Command_Kind.Activate
    if operation == "notes_on_top" {
        note := state^.ui_runtime.library.collection_note
        return scenario_library_queue_command(runtime, {
            target = {
                domain = .Presentation,
                local_id = viewmodel.LIBRARY_COLLECTION_NOTE_ORDER_ID,
                stable_id = item^.key,
                generation = note.request_id,
            },
            kind = .Toggle,
        })
    } else if operation == "notes_focus" {
        kind = .Focus
    }
    id: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = action,
        stable_id = item^.key,
        generation = state^.julia_interface^.content_generation,
    }
    if operation == "notes_focus" || operation == "notes_activate" ||
        operation == "notes_on_top" {
        return scenario_library_queue_command(runtime, {
            target = id,
            kind = kind,
        })
    }
    snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    index := uisemantics.semantic_node_index(snapshot, id)
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    if .Visible not_in node.states || .Enabled not_in node.states {
        return false
    }
    pointer := "press" if operation == "notes_press" else "release"
    return scenario_favorites_pointer(runtime, node.bounds, pointer)
}

// Route pointer focus to the published placement-owned name input.
scenario_library_name_pointer :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    draft := &runtime^.state^.ui_runtime.library.entry_name
    if !draft^.active || draft^.entry_id != item^.key ||
        draft^.rect.width <= 0 || draft^.rect.height <= 0 {
        return false
    }
    pointer_operation := "press" if operation == "name_press" else "release"
    return scenario_favorites_pointer(
        runtime, draft^.rect, pointer_operation)
}

// scenario_library_published_action admits pointer and semantic actions on published tree rows.
scenario_library_published_action :: proc(
    runtime: ^Scenario_Runtime,
    item: ^viewmodel.Ui_Tree_Item, operation: string) -> bool {
    focus := runtime^.state^.ui_runtime.semantic_focus
    id := uilibrary.tree_placement_semantic_id(item)
    snapshot := uisemantics.semantic_snapshot(focus)
    if snapshot == nil {
         return false
    }
    index := uisemantics.semantic_node_index(snapshot, id)
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    if .Visible not_in node.states || .Enabled not_in node.states {
        return false
    }
    if operation == "press" || operation == "release" || operation == "hover" {
        return scenario_favorites_pointer(runtime, node.bounds, operation)
    }
    return scenario_library_apply(runtime, item, operation, node.clip_bounds)
}

// scenario_reorder_control addresses ordinary published disclosure and move controls.
scenario_reorder_control :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string) -> bool {
    state := runtime^.state
    action := uilibrary.TREE_ACTION_TOGGLE
    if operation == "move_up" {
        action = uilibrary.TREE_ACTION_UP
    } else if operation == "move_down" {
        action = uilibrary.TREE_ACTION_DOWN
    }
    id: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = action,
        stable_id = item^.key,
        generation = state^.julia_interface^.content_generation,
    }
    kind := viewmodel.Ui_Focus_Command_Kind.Activate
    if operation == "actions_focus" {
        kind = .Focus
    } else if operation == "actions_open" {
        kind = .Expand
    }
    return scenario_library_queue_command(runtime, {
        target = id,
        kind = kind,
    })
}

// scenario_library_queue_command validates now and defers mutations to the ordinary owner phase.
scenario_library_queue_command :: proc(
    runtime: ^Scenario_Runtime, command: viewmodel.Ui_Focus_Command) -> bool {
    accepted := uisemantics.semantic_apply_external_action(
        runtime^.state^.ui_runtime.semantic_focus,
        command.target, command.kind, command.numeric_value)
    if accepted && command.kind != .Focus {
        runtime^.pending_reorder_command = command
    }
    return accepted
}

// scenario_reorder_drain delivers addressed actions after keyboard resets the command buffer.
scenario_reorder_drain :: proc(runtime: ^Scenario_Runtime) {
    command := runtime^.pending_reorder_command
    runtime^.pending_reorder_command = {}
    if command.kind == .None {
        return
    }
    if !uisemantics.semantic_apply_external_action(
        runtime^.state^.ui_runtime.semantic_focus,
        command.target, command.kind, command.numeric_value) {
        log.error("scenario_reorder_command_rejected")
        runtime^.runner.status = .Failed
        runtime^.runner.failure_count += 1
    }
}

// scenario_reorder_sample freezes only the test input clock at an accepted swap's sample.
scenario_reorder_sample :: proc(runtime: ^Scenario_Runtime, sample: string) -> bool {
    if sample == "resume" {
        runtime^.reorder_sample_active = false
        return true
    }
    if sample == "hold" {
        runtime^.reorder_sample_time = runtime^.reorder_frame_time
        runtime^.reorder_sample_floor = runtime^.reorder_frame_time
        runtime^.reorder_sample_active = true
        return true
    }
    motion := &runtime^.state^.ui_runtime.library.actions.reorder
    if !motion^.active {
        return false
    }
    fraction: f64
    switch sample {
    case "start":
        fraction = 0
    case "middle":
        fraction = 0.5
    case:
        return false
    }
    sampled_at := motion^.start_seconds +
        fraction * uiaccordion.INTERFACE_TRANSITION_SECONDS
    if sampled_at < runtime^.reorder_sample_floor {
        return false
    }
    runtime^.reorder_sample_time = sampled_at
    runtime^.reorder_sample_floor = runtime^.reorder_sample_time
    runtime^.reorder_sample_active = true
    return true
}

// Resolve the supported action word to its semantic tree command.
scenario_library_command :: proc(
    operation: string) -> (viewmodel.Ui_Focus_Command_Kind, bool) {
    switch operation {
    case "focus":
        return .Focus, true
    case "select":
        return .Select, true
    case "expand":
        return .Expand, true
    case "collapse":
        return .Collapse, true
    }
    return {}, false
}

// Apply an admitted semantic tree action while preserving occurrence-specific keyboard focus.
scenario_library_apply :: proc(
    runtime: ^Scenario_Runtime, item: ^viewmodel.Ui_Tree_Item,
    operation: string, clip: geometry.Rectangle) -> bool {
    focus := runtime^.state^.ui_runtime.semantic_focus
    id := uilibrary.tree_placement_semantic_id(item)
    kind, valid := scenario_library_command(operation)
    if !valid {
        return false
    }
    if !uisemantics.semantic_apply_external_action(focus, id, .Focus) {
        return false
    }
    if kind == .Focus {
        uilibrary.tree_set_active_item(&runtime^.state^.ui_runtime, item, true)
        return uisemantics.semantic_apply_external_action(focus, id, .Focus)
    }
    params: uilibrary.Tree_List_Params = {
        general_state = runtime^.state,
        collections = &runtime^.state^.preferences_runtime.collections_state,
        ji = runtime^.state^.julia_interface,
        ui_runtime = &runtime^.state^.ui_runtime,
        scroll_y = &runtime^.state^.ui_runtime.library.tree.scroll_y,
        list_panel = clip,
        visibility = {
            search = &runtime^.state^.ui_runtime.library.search,
        },
        reduce_motion =
            runtime^.state^.ui_runtime.preferences.values.interface.reduce_motion ||
                runtime^.state^.ui_runtime.platform_reduce_motion,
    }
    _ = uilibrary.tree_apply_semantic_command(params, item, {
        target = id,
        kind = kind,
    })
    return true
}

// Expand all existing branches through the tree owner for maximum-row acceptance.
scenario_favorites_expand_all :: proc(runtime: ^Scenario_Runtime) -> bool {
    state := runtime^.state
    snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    if snapshot == nil {
        return false
    }
    index := uisemantics.semantic_node_index(snapshot, uilibrary.tree_semantic_id())
    if index < 0 {
        return false
    }
    params: uilibrary.Tree_List_Params = {
        ji = state^.julia_interface,
        ui_runtime = &state^.ui_runtime,
        scroll_y = &state^.ui_runtime.library.tree.scroll_y,
        list_panel = snapshot^.nodes[index].bounds,
        visibility = {
            search = &state^.ui_runtime.library.search,
        },
        reduce_motion = state^.ui_runtime.preferences.values.interface.reduce_motion ||
            state^.ui_runtime.platform_reduce_motion,
    }
    projection := &state^.ui_runtime.library.tree.projection
    for item in projection^.items[:projection^.count] {
        if item.first_child != uilibrary.TREE_NO_ITEM {
            item_index := uilibrary.tree_projection_find(projection, item.key)
            target := projection^.items[item_index]
            _ = uilibrary.tree_apply_structure_command(params, target, .Expand)
        }
    }
    return true
}

// Prove every eligible canonical animation fits the projection, motion and semantic registry.
scenario_favorites_capacity :: proc(runtime: ^Scenario_Runtime) -> bool {
    state := runtime^.state
    ji := state^.julia_interface
    eligible := 0
    for node, steps := ji^.animation_head, 0;
        node != nil && steps < ji^.animation_count;
        node, steps = node^.next_in_registry, steps + 1 {
        if node^.node_kind == .Animation {
            _, found := uianimation.animation_favorite_entry(
                &state^.preferences_runtime.collections_state, node^.stable_id)
            if !found {
                return false
            }
            eligible += 1
        }
    }
    projection := &state^.ui_runtime.library.tree.projection
    set := &state^.preferences_runtime.collections_state
    snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    if !projection^.valid ||
        projection^.count !=
            ji^.animation_count + set^.entry_count + set^.collection_count + 1 ||
        projection^.count != state^.ui_runtime.library.motion.count ||
        snapshot == nil {
        return false
    }
    for item in projection^.items[:projection^.count] {
        if !scenario_favorites_semantic_item(runtime, snapshot, item) {
            return false
        }
    }
    log.infof(
        "favorites_capacity_verified eligible=%d nodes=%d",
        eligible, projection^.count)
    return true
}

// Compare the published occurrence's name and sibling facts with its drawing source.
scenario_favorites_semantic_item :: proc(
    runtime: ^Scenario_Runtime, snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    item: ^viewmodel.Ui_Tree_Item) -> bool {
    index := uisemantics.semantic_node_index(
        snapshot, uilibrary.tree_placement_semantic_id(item))
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    label := uilibrary.tree_item_label(runtime^.state^.julia_interface, item,
        &runtime^.state^.preferences_runtime.collections_state)
    return uisemantics.semantic_node_text(
        snapshot, node.label_offset, node.label_length) == label &&
        node.position_in_set == item^.semantic_position &&
        node.set_size == item^.semantic_set_size
}

// Require exact ordered Favorites membership by unambiguous canonical animation names.
scenario_favorites_order :: proc(
    runtime: ^Scenario_Runtime, text: string) -> bool {
    set := &runtime^.state^.preferences_runtime.collections_state
    indexes: [collections.ENTRY_INDEX_BUFFER_CAPACITY]int
    count, failure := collections.ordered_siblings(
        set, collections.FAVORITES_COLLECTION_ID, {}, indexes[:])
    if failure != .None {
        log.errorf("scenario_favorites_order_rejected policy=%v", failure)
        return false
    }
    remaining := text
    for index in indexes[:count] {
        entry := set^.entries[index]
        name, suffix := scenario_favorites_split(remaining)
        animation := scenario_find_animation(runtime^.state^.julia_interface, name)
        if animation == nil || entry.animation_id != animation^.stable_id {
            return false
        }
        remaining = suffix
    }
    return len(remaining) == 0
}

// Compare the current placement with an explicitly remembered identity.
scenario_favorites_remember_placement :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    item := scenario_favorites_item(runtime, argument)
    if item == nil {
        return false
    }
    if operation == "remember" {
        runtime^.favorites_memory.placement = item^.key
        return true
    }
    remembered := runtime^.favorites_memory.placement
    if remembered == (uuid.Identifier{}) {
        return false
    }
    return (remembered == item^.key) == (operation == "same_placement")
}

// Check the addressed drawer's open choice without mistaking a closing tail for controls.
scenario_favorites_drawer :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    item := scenario_favorites_item(runtime, argument)
    if item == nil {
        return false
    }
    motion := runtime^.state^.ui_runtime.library.actions.drawer
    opened := motion.open && motion.entry_id == item^.key
    return opened if operation == "actions_open" else !motion.open
}

// Check placement selection, disclosure and visibility against the published tree.
scenario_favorites_placement_assertion :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    state := runtime^.state
    switch operation {
    case "absent", "present":
        return (scenario_favorites_item(runtime, argument) != nil) ==
            (operation == "present")
    case "remember", "replaced", "same_placement":
        return scenario_favorites_remember_placement(runtime, operation, argument)
    case "actions_open", "actions_closed":
        return scenario_favorites_drawer(runtime, operation, argument)
    case "selected":
        item := scenario_favorites_item(runtime, argument)
        return item != nil && state^.ui_runtime.library.tree.selected_item_id == item^.key
    case "exact_focus":
        item := scenario_favorites_item(runtime, argument)
        if item == nil || state^.ui_runtime.semantic_focus == nil {
            return false
        }
        return state^.ui_runtime.semantic_focus^.logical_focus ==
            uilibrary.tree_placement_semantic_id(item)
    case "hidden":
        item := scenario_favorites_item(runtime, argument)
        snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
        if item == nil || snapshot == nil {
            return false
        }
        index := uisemantics.semantic_node_index(
            snapshot, uilibrary.tree_placement_semantic_id(item))
        return index < 0 || .Visible not_in snapshot^.nodes[index].states
    case "selection_cleared":
        return state^.ui_runtime.library.tree.selected_item_id == (uuid.Identifier{})
    case "collapsed", "expanded":
        item := scenario_favorites_item(runtime, argument)
        return item != nil && item^.expanded == (operation == "expanded")
    case:
        return false
    }
}

// Remember or require an unchanged playback generation across placement removal.
scenario_favorites_playback :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    state := runtime^.state
    target := scenario_find_animation(state^.julia_interface, argument)
    if target == nil || state^.julia_interface^.selected_animation != target ||
        state^.julia_interface^.pending_animation_reset {
        return false
    }
    generation := state^.julia_runtime_service^.animation_generation
    if operation == "remember_playback" {
        runtime^.favorites_memory.playback = target^.stable_id
        runtime^.favorites_memory.animation_generation = generation
        return true
    }
    return runtime^.favorites_memory.playback == target^.stable_id &&
        runtime^.favorites_memory.animation_generation == generation
}

// Require truthful retained-failure feedback or its successful acknowledgement.
scenario_favorites_save_feedback :: proc(
    runtime: ^Scenario_Runtime, recovered: bool) -> bool {
    state := runtime^.state
    sections := ui.accordion_sections_for_layout(
        state^.ui_runtime.layout.current_layout_mode, "", state)
    indicator := false
    for section in sections.items[:sections.count] {
        indicator = indicator || section.error_indicator &&
            len(section.accessible_value) > 0
    }
    failed := state^.preferences_runtime.user_data_failure_unresolved
    if recovered {
        return !failed && !indicator
    }
    return failed && indicator &&
        state^.preferences_runtime.collection_mutation_count > 0
}

// Dispatch explicit local tree, playback, capacity and retained-failure assertions.
scenario_assert_favorites :: proc(
    runtime: ^Scenario_Runtime, text: string) -> bool {
    operation, argument := scenario_favorites_split(text)
    switch operation {
    case "capacity":
        return scenario_favorites_capacity(runtime)
    case "large_store":
        return scenario_favorites_large_store(runtime)
    case "order":
        return scenario_favorites_order(runtime, argument)
    case "empty":
        return runtime^.state^.preferences_runtime.collections_state.entry_count == 0
    case "one_custom_empty", "two_custom_empty", "delete_armed", "delete_disarmed",
        "membership_open", "membership_closed", "context_menu_open",
        "context_menu_closed", "context_menu_delete_focused",
        "context_menu_delete_armed", "context_menu_delete_disarmed":
        return scenario_collection_assertion(runtime, operation, argument)
    case "remember_playback", "playing":
        return scenario_favorites_playback(runtime, operation, argument)
    case "failure_retained", "recovered":
        return scenario_favorites_save_feedback(runtime, operation == "recovered")
    case "note_failure_retained":
        return scenario_note_failure_retained(runtime)
    case:
        return scenario_favorites_named_or_placement_assertion(
            runtime, operation, argument)
    }
}

// Resolve name-editor assertions before delegating the remaining placement vocabulary.
scenario_favorites_named_or_placement_assertion :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> bool {
    if handled, accepted := scenario_favorites_name_assertion(
        runtime, operation, argument); handled {
        return accepted
    }
    return scenario_favorites_placement_assertion(runtime, operation, argument)
}

// Verify a large tree exceeds both placement and semantic text fixture thresholds.
scenario_favorites_large_store :: proc(runtime: ^Scenario_Runtime) -> bool {
    set := &runtime^.state^.preferences_runtime.collections_state
    snapshot := uisemantics.semantic_snapshot(runtime^.state^.ui_runtime.semantic_focus)
    return scenario_favorites_capacity(runtime) && set^.entry_count >= 1024 &&
        set^.collection_count > 512 && snapshot != nil && snapshot^.text_count > 65536
}

// Report retained editable bytes before the recovery harness removes its SQLite fault.
scenario_note_failure_retained :: proc(runtime: ^Scenario_Runtime) -> bool {
    note := &runtime^.state^.ui_runtime.library.collection_note
    retained := note^.status == .Ready && note^.editing &&
        note^.dirty && note^.save_failed &&
        note^.identity.entry_id ==
            runtime^.state^.ui_runtime.library.tree.selected_item_id
    if retained {
        log.info("collection_note_failure_observed")
    }
    return retained
}

// Evaluate persisted-name, draft, and inline name-editor focus assertions.
scenario_favorites_name_assertion :: proc(
    runtime: ^Scenario_Runtime, operation, argument: string) -> (bool, bool) {
    ui := &runtime^.state^.ui_runtime
    draft := &ui^.library.entry_name
    board := &ui^.library.placement_edit
    switch operation {
    case "name":
        return true, scenario_favorites_name_matches(runtime, argument)
    case "draft":
        return true, draft^.active &&
            string(draft^.value[:draft^.value_length]) == argument
    case "board_name_draft":
        return true, board^.active &&
            string(board^.name_value[:board^.name_length]) == argument
    case "board_name_active":
        return true, board^.active == (argument != "false")
    case "name_editor_focused":
        return true, scenario_favorites_name_editor_focused(
            ui)
    case "board_name_editor_input_focus":
        focus := ui^.input.interaction_frame.effective_focus
        return true, board^.active &&
            focus.kind == .Input_Box &&
            focus.id == uianimation.ANIMATION_EDIT_NAME_INPUT_ID &&
            ui^.semantic_focus^.logical_focus.local_id ==
                u64(uianimation.ANIMATION_EDIT_NAME_INPUT_ID) &&
            ui^.semantic_focus^.logical_focus.stable_id == board^.entry_id &&
            ui^.semantic_focus^.logical_focus.generation ==
                ui^.library.placement_edit_serial
    case "name_editor_active":
        return true, draft^.active
    case "name_editor_input_focus":
        focus := runtime^.state^.ui_runtime.input.interaction_frame.effective_focus
        return true, focus.kind == .Input_Box &&
            focus.id == uilibrary.TREE_ENTRY_NAME_INPUT_ID
    case:
        return false, false
    }
}

// Dispatch the bounded Favorites acceptance vocabulary without exposing SQL or model mutation.
scenario_issue_favorites_action :: proc(
    runtime: ^Scenario_Runtime, command: ^scenario.Command) -> (bool, bool) {
    text := scenario.text_string(&command^.text)
    #partial switch command^.kind {
    case .Favorite_Control:
        return true, scenario_favorite_control(runtime, text)
    case .Library_Placement:
        return true, scenario_library_placement(runtime, text)
    case .Assert_Favorites:
        accepted := scenario_assert_favorites(runtime, text)
        if accepted && text == "failure_retained" {
            log.info("favorites_failure_observed")
        }
        return true, accepted
    case:
        return false, false
    }
}
