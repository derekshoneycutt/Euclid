#+test
package view

import core "../core"
import geometry "../core/geometry"
import input "input"
import uilibrary "ui/library"
import viewmodel "ui/model"
import uisemantics "ui/semantics"
import uiterminal "ui/terminal"
import termhist "../terminal/history"
import viewmagnifier "magnifier"
import testing "core:testing"
import uianimation "ui/animation"
import uioverlay "ui/overlay"
import ui "ui"
import bridge "../bridge/model"
import collections "../collections"
import userdata "../persistence/userdata"
import animation "../core/animation"
import taskpool "../taskpool"
import preferences "preferences"
import content "../core/content"
import viewscenario "scenario"

// Native collection-name eligibility uses qualified semantic focus, not a local-ID alias.
@(test)
sdl_text_input_collection_name_qualified_focus :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    editor: viewmodel.Ui_Node_Id = {
        domain = .Library_Action,
        local_id = uilibrary.TREE_ENTRY_NAME_INPUT,
        generation = 7,
    }
    editor.stable_id[0] = 42
    testing.expect(t, uisemantics.semantic_begin(semantic))
    for index in 0..<2 {
        id := editor
        id.stable_id[0] += u8(index)
        testing.expect_value(t, uisemantics.semantic_register_control(semantic, {
            id = id,
            role = .Input,
            states = {.Visible, .Enabled, .Focusable},
            bounds = {
                x = 0,
                y = 0,
                width = 200,
                height = 30,
            },
            clip_bounds = {
                x = 0,
                y = 0,
                width = 200,
                height = 30,
            },
            text_input_area = {
                x = f32(index + 10),
                y = 2,
                width = 1,
                height = 20,
            },
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t, uisemantics.semantic_publish(semantic),
        viewmodel.Ui_Semantic_Status.Ok)
    semantic^.logical_focus = editor
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uilibrary.TREE_ENTRY_NAME_INPUT_ID,
    }
    state^.ui_runtime.library.entry_name.active = true
    state^.ui_runtime.library.entry_name.entry_id = editor.stable_id
    sdl_text_input_test_name_target(t, state)
}

// Exercise the real frame pipeline rather than registering synthetic semantic nodes.
@(test)
board_edit_frame_publishes_and_routes_both_inputs :: proc(t: ^testing.T) {
    board_edit_test_run(t, false)
}

// Saved recording placements use the same frame and save paths as authored animations.
@(test)
board_edit_frame_publishes_and_routes_recording_inputs :: proc(t: ^testing.T) {
    board_edit_test_run(t, true)
}

// Run an isolated edit transaction with a selectable playback source.
board_edit_test_run :: proc(t: ^testing.T, recorded: bool) {
    path := settings_save_test_path(t)
    defer settings_save_test_path_destroy(path)
    store: userdata.Store
    if !testing.expect_value(t, userdata.store_open(&store, path.filename).kind, .None) {
        return
    }
    defer userdata.store_close(&store)
    state := settings_save_test_state()
    defer settings_save_test_destroy_state(state)
    service := new(content.Content_Service, context.allocator)
    defer free(service, context.allocator)
    service^.active_generation = content.content_message_test_generation(t)
    defer content.content_message_test_destroy(service^.active_generation)
    service^.running = true
    service^.index_generation = service^.active_generation^.generation
    state^.content_service = service
    identity := settings_save_test_initialize_note_owner(t, &store, state)
    defer animation.animation_memory_destroy(&state^.animation_memory)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    ji: bridge.Euclid_Julia_Interface
    selected: bridge.Euclid_Julia_Animation_Interface = {
        name = "Stock animation",
        node_kind = .Animation,
        stable_id = settings_save_test_id(12),
    }
    if recorded {
        identity = board_edit_test_recording(t, state, &store)
        if identity.entry_id == {} {
            return
        }
    }
    board_edit_test_setup(state, semantic, identity, &ji, &selected)
    if recorded {
        board_edit_test_select_recording(state, &ji, identity)
    }
    board_edit_test_exercise(t, state, &store, identity)
}

// Drive placement F2 and Escape through the Library, Board, and native input pipeline.
board_edit_test_library_f2 :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity, deferred: bool) {
    controls := new(ui.Ui_Control_Preparation, context.allocator)
    defer free(controls, context.allocator)
    runtime := &state^.ui_runtime
    row := board_edit_test_focus_library_row(t, state, controls, identity)
    defer runtime^.layout.active_accordion_section = .View
    idle: input.Input_Frame = {
        window_focused = true,
    }
    if deferred {
        runtime^.library.collection_note.status = .Loading
    }
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = .F2,
    }}
    frame := idle
    frame.events = events[:]
    state^.ui_runtime.sharing.collection_edit_locked = true
    _ = board_edit_test_frame(t, state, frame, controls)
    state^.ui_runtime.sharing.collection_edit_locked = false
    testing.expect(t, !runtime^.library.edit_intent.active &&
        !runtime^.library.placement_edit.active)
    _ = board_edit_test_frame(t, state, frame, controls)
    if deferred {
        testing.expect(t, runtime^.library.edit_intent.active)
        testing.expect(t, !runtime^.library.placement_edit.active)
        testing.expect_value(t, runtime^.semantic_focus^.logical_focus, row)
        runtime^.library.collection_note.status = .Ready
        uilibrary.library_collection_note_service(state, 0)
    }
    board_edit_test_library_name(t, state, controls, row)
    if !deferred {
        board_edit_test_library_menu(t, state, controls, row)
    }
}

// Activate the published menu command and use the Board Cancel button.
board_edit_test_library_menu :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation, row: viewmodel.Ui_Node_Id) {
    if !testing.expect(t, uioverlay.context_menu_open_at_focus(state, row)) {
        return
    }
    runtime := &state^.ui_runtime
    menu := &runtime^.context_menu
    for command, index in menu^.items[:menu^.count] {
        if command.command == .Library_Edit_Placement {
            uioverlay.context_menu_activate(menu, runtime^.semantic_focus, index)
            break
        }
    }
    board_edit_test_context_menu_pipeline(state, {
        window_focused = true,
    }, controls)
    target := board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect_value(t, target.id, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    _ = board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_cancel)
    testing.expect(t, !runtime^.library.placement_edit.active)
    testing.expect_value(t, runtime^.semantic_focus^.logical_focus, row)
}

// Run context-menu routing and control preparation before owner command execution.
board_edit_test_context_menu_pipeline :: proc(
    state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    controls: ^ui.Ui_Control_Preparation) {
    event_storage := make(
        []input.Input_Event, input.INPUT_EVENT_CAPACITY, context.allocator)
    defer delete(event_storage, context.allocator)
    routed := uioverlay.context_menu_route(state, frame, event_storage[:], false)
    ui.prepare_ui_static_interaction(state, routed, state^.ui_runtime.input.press_owner)
    ui.prepare_ui_controls(state, routed, {}, nil, controls)
    execute_context_menu_command(state, nil)
}

// Verify automatic Name ownership, text delivery, and explicit cancel focus return.
board_edit_test_library_name :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation, row: viewmodel.Ui_Node_Id) {
    target := board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect_value(t, target.id, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    runtime := &state^.ui_runtime
    draft := &runtime^.library.placement_edit
    testing.expect_value(t, draft^.entry_id, row.stable_id)
    testing.expect_value(t, runtime^.semantic_focus^.logical_focus,
        uianimation.animation_edit_name_id(&runtime^.library))
    board_edit_test_type(t, state, controls, target, "Discard this name")
    testing.expect_value(t, string(draft^.name_value[:draft^.name_length]),
        "Discard this name")
    events: [1]input.Input_Event = {{
        kind = .Press,
        key = .Escape,
    }}
    target = board_edit_test_frame(t, state, {
        window_focused = true,
        events = events[:],
    }, controls)
    testing.expect(t, !draft^.active)
    testing.expect(t, !state^.preferences_runtime.combined_save_pending)
    testing.expect_value(t, target.kind, input.Input_Text_Target_Kind.None)
    testing.expect_value(t, runtime^.semantic_focus^.logical_focus, row)
    testing.expect_value(t, runtime^.semantic_focus^.active_tree_item, row.stable_id)
}

// Reveal the durable placement and give its treeitem keyboard focus.
board_edit_test_focus_library_row :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation,
    identity: collections.Placement_Identity) -> viewmodel.Ui_Node_Id {
    runtime := &state^.ui_runtime
    runtime^.layout.active_accordion_section = .Library
    runtime^.preferences.values.interface.reduce_motion = true
    projection := &runtime^.library.tree.projection
    projection^.collections_expanded = true
    projection^.favorites_expanded = true
    frame: input.Input_Frame = {
        window_focused = true,
    }
    _ = board_edit_test_frame(t, state, frame, controls)
    parent := uilibrary.tree_projection_find(projection, identity.collection_id)
    if testing.expect(t, parent >= 0) {
        projection^.items[parent].expanded = true
    }
    _ = board_edit_test_frame(t, state, frame, controls)
    row: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = identity.entry_id,
    }
    runtime^.semantic_focus^.logical_focus = row
    runtime^.semantic_focus^.active_tree_item = identity.entry_id
    return row
}

// Persist a real recorded take under Favorites before opening the Board.
board_edit_test_recording :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    store: ^userdata.Store) -> collections.Placement_Identity {
    pool: taskpool.Task_Pool
    if !testing.expect(t, taskpool.task_pool_init(&pool, 1, 3)) {
        return {}
    }
    defer taskpool.task_pool_destroy(&pool)
    status, _ := settings_save_test_queue_point_recording_save(t, state)
    testing.expect_value(t, status, .Accepted)
    testing.expect(t, settings_save_test_wait_terminal(state, &pool))
    result := userdata.store_user_recording_collection_save(
        store, 601, "Recording", settings_save_test_id(10))
    if !testing.expect_value(t, result.failure.kind, .None) {
        return {}
    }
    set := &state^.preferences_runtime.collections_state
    testing.expect_value(t, userdata.store_load_collections(store, set).kind, .None)
    return board_edit_test_recording_favorite(t, store, set, result)
}

// Add a Favorites placement for the same durable recording.
board_edit_test_recording_favorite :: proc(
    t: ^testing.T, store: ^userdata.Store, set: ^collections.Set,
    result: userdata.User_Recording_Collection_Save_Result) ->
        collections.Placement_Identity {
    entry_id := settings_save_test_id(13)
    mutation, policy := collections.make_collection_recording_add_mutation(set,
        collections.FAVORITES_COLLECTION_ID, entry_id, result.recording_id, "Recording")
    testing.expect_value(t, policy, .None)
    committed := userdata.store_commit_user_data(
        store, {}, []collections.Mutation{mutation})
    testing.expect_value(t, committed.outcome, .Committed)
    testing.expect_value(t, userdata.store_load_collections(store, set).kind, .None)
    identity, failure := collections.placement_identity_for_entry(set, entry_id)
    testing.expect_value(t, failure, .None)
    return identity
}

// Use the saved occurrence rather than the canonical animation selection.
board_edit_test_select_recording :: proc(
    state: ^core.Euclid_General_State, ji: ^bridge.Euclid_Julia_Interface,
    identity: collections.Placement_Identity) {
    ji^.selected_animation = &ji^.null_animation
    ji^.current_animation = &ji^.null_animation
    state^.ui_runtime.playback.recording_placement_id = identity.entry_id
    placement, _ := collections.placement_resolve(
        &state^.preferences_runtime.collections_state, identity)
    state^.ui_runtime.library.collection_note.recording_id = placement.recording_id
    state^.ui_runtime.library.collection_note.animation_id = {}
}

// Seed the exact selected placement and a ready accepted note.
board_edit_test_setup :: proc(
    state: ^core.Euclid_General_State, semantic: ^viewmodel.Ui_Semantic_Focus_State,
    identity: collections.Placement_Identity, ji: ^bridge.Euclid_Julia_Interface,
    selected: ^bridge.Euclid_Julia_Animation_Interface) {
    ji^.selected_animation = selected
    ji^.current_animation = selected
    ji^.animation_head = selected
    ji^.animation_count = 1
    state^.julia_interface = ji
    runtime := &state^.ui_runtime
    runtime^.semantic_focus = semantic
    runtime^.layout.active_accordion_section = .View
    runtime^.layout.window = {
        width = 1280,
        height = 720,
    }
    runtime^.preferences.values.interface.control_size_percent = 100
    runtime^.preferences.values.interface.text_size_percent = 100
    runtime^.layout.ui_regions.world_rect = {
        x = 0,
        y = 0,
        width = 800,
        height = 480,
    }
    runtime^.layout.ui_regions.text_rect = {
        x = 0,
        y = 480,
        width = 800,
        height = 240,
    }
    runtime^.layout.ui_regions.accordion_rect = {
        x = 800,
        y = 0,
        width = 480,
        height = 720,
    }
    runtime^.presentation.visible = true
    runtime^.library.tree.selected_item_id = identity.entry_id
    runtime^.library.collection_note = {
        identity = identity,
        animation_id = selected^.stable_id,
        status = .Ready,
        generation = 1,
        request_id = 1,
        split_ratio = 0.5,
    }
    _, _ = animation.animation_memory_note_buffer(&state^.animation_memory)
}

// Run a frame through routing, preparation, publication, and native target resolution.
board_edit_test_frame :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    frame: input.Input_Frame,
    controls: ^ui.Ui_Control_Preparation) -> Sdl_Text_Input_Target {
    event_storage := make(
        []input.Input_Event, input.INPUT_EVENT_CAPACITY, context.allocator)
    defer delete(event_storage, context.allocator)
    ui.prepare_ui_static_interaction(state, frame, state^.ui_runtime.input.press_owner)
    routed := route_ui_keyboard_frame(state, frame, event_storage[:])
    ui.prepare_ui_controls(state, routed, {}, nil, controls)
    _ = ui.prepare_and_finish_ui_layout(state, routed, {})
    semantic := state^.ui_runtime.semantic_focus
    if semantic^.staging_rejected {
        testing.expect_value(t, semantic^.diagnostics.last_rejection, .Ok)
        testing.expect_value(t, semantic^.diagnostics.offending_id, {})
    }
    return sdl_frame_resolve_text_input_target(state, true, {})
}

// Press and release at the same Board or Presentation slot.
board_edit_test_click :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation,
    rect: geometry.Rectangle) -> Sdl_Text_Input_Target {
    frame: input.Input_Frame = {
        window_focused = true,
        mouse_position = {
            x = rect.x + rect.width * 0.5,
            y = rect.y + rect.height * 0.5,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }
    _ = board_edit_test_frame(t, state, frame, controls)
    frame.mouse_pressed = {}
    frame.mouse_down = {}
    frame.mouse_released = {.Left}
    return board_edit_test_frame(t, state, frame, controls)
}

// Deliver a text payload to the target resolved by the preceding frame.
board_edit_test_type :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation, target: Sdl_Text_Input_Target, text: string) {
    event := make([]input.Input_Event, 2, context.allocator)
    defer delete(event, context.allocator)
    event[0] = {
        kind = .Press,
        key = .A,
        modifiers = {.Control},
    }
    event[1].kind = .Text_Commit
    event[1].text_length = u8(copy(event[1].text[:], text))
    event[1].text_target.kind = target.kind
    event[1].text_target.id = target.id
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
        events = event[:],
    }, controls)
}

// Verify both routed text owners, then save and discard through the painted controls.
board_edit_test_exercise :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, store: ^userdata.Store,
    identity: collections.Placement_Identity) {
    library := &state^.ui_runtime.library
    board_edit_test_library_f2(t,
        state, identity, library^.collection_note.recording_id == {})
    controls := new(ui.Ui_Control_Preparation, context.allocator)
    defer free(controls, context.allocator)
    board_edit_test_open(t, state, controls)
    testing.expect(t, library^.placement_edit.active)
    board_edit_test_assert_prefill(t, state, identity)
    target := board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_name)
    testing.expect_value(t, target.id, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    testing.expect(t, target.area.width > 0 && target.area.height > 0)
    board_edit_test_type(t, state, controls, target, "Board name")
    board_edit_test_tab_to_notes(t, state, controls)
    target = board_edit_test_click(
        t, state, controls, library^.collection_note.editor_rect)
    testing.expect_value(t, target.id, viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID)
    testing.expect(t, target.area.width > 0 && target.area.height > 0)
    board_edit_test_type(t, state, controls, target, "Board note")
    testing.expect_value(t, library^.placement_edit.note_length, len("Board note"))
    testing.expect_value(t, library^.collection_note.text_length, 0)
    _ = board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_save)
    testing.expect(t, !library^.placement_edit.active)
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect(t, library^.placement_edit_return_board)
    board_edit_test_expect_commit(t, state, store, identity)
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect(t, ui.semantic_focus_matches_name(
        state^.ui_runtime.semantic_focus, "animation_edit"))
    board_edit_test_discard(t, state, controls)
}

// Verify one Board draft prefills the resolved stock, custom, or recording title.
board_edit_test_assert_prefill :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    identity: collections.Placement_Identity) {
    placement, placement_error := collections.placement_resolve(
        &state^.preferences_runtime.collections_state, identity)
    testing.expect_value(t, placement_error, collections.Policy_Error.None)
    expected_name := string(placement.canonical_name[:placement.canonical_name_length])
    if placement.custom_name_length > 0 {
        expected_name = string(placement.custom_name[:placement.custom_name_length])
    } else if placement.kind == collections.Entry_Kind.Animation {
        target := state^.julia_interface^.animation_head
        if target != nil && target^.name != "" {
            expected_name = target^.name
        }
    }
    library := &state^.ui_runtime.library
    testing.expect_value(t,
        string(library^.placement_edit.name_value[:library^.placement_edit.name_length]),
        expected_name)
}

// Verify Tab routes Name to Notes and then to Save with localized transaction help.
board_edit_test_tab_to_notes :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation) {
    events := make([]input.Input_Event, 1, context.allocator)
    defer delete(events, context.allocator)
    events[0] = {
        kind = .Press,
        key = .Tab,
    }
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
        events = events,
    }, controls)
    testing.expect_value(t, state^.ui_runtime.semantic_focus^.logical_focus.local_id,
        u64(viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID))
    notes := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    note_index := uisemantics.semantic_node_index(
        notes, state^.ui_runtime.semantic_focus^.logical_focus)
    testing.expect(t, note_index >= 0)
    if note_index >= 0 {
        help := notes^.nodes[note_index].facts.help
        testing.expect_value(t, string(help.bytes[:help.length]),
            "Save applies to both Name and Notes.")
    }
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
        events = events,
    }, controls)
    testing.expect(t, ui.semantic_focus_matches_name(
        state^.ui_runtime.semantic_focus, "animation_edit_save"))
    snapshot := uisemantics.semantic_snapshot(state^.ui_runtime.semantic_focus)
    index := uisemantics.semantic_node_index(
        snapshot, state^.ui_runtime.semantic_focus^.logical_focus)
    testing.expect(t, index >= 0)
    if index >= 0 {
        help := snapshot^.nodes[index].facts.help
        testing.expect_value(t, string(help.bytes[:help.length]),
            "Save applies to both Name and Notes.")
    }
}

// Open the editor using the Pen slot published by the preceding frame.
board_edit_test_open :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation) {
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    _ = board_edit_test_click(t, state, controls, controls^.animation_controls.slots.edit)
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect(t, ui.semantic_focus_matches_name(
        state^.ui_runtime.semantic_focus, "animation_edit_name"))
}

// Verify Escape and a selection change retire the placement draft.
board_edit_test_escape_discard :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation) {
    escape := make([]input.Input_Event, 1, context.allocator)
    defer delete(escape, context.allocator)
    escape[0] = {
        kind = .Press,
        key = .Escape,
    }
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
        events = escape,
    }, controls)
    testing.expect(t, !state^.ui_runtime.library.placement_edit.active)
}

// Verify Cancel, Escape, and selection changes discard the placement draft.
// Verify Cancel and selection-discard behavior preserve only the original values.
board_edit_test_discard :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    controls: ^ui.Ui_Control_Preparation) {
    library := &state^.ui_runtime.library
    board_edit_test_open(t, state, controls)
    name_target := board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_name)
    board_edit_test_type(t, state, controls, name_target, "Discarded name")
    target := board_edit_test_click(
        t, state, controls, library^.collection_note.editor_rect)
    board_edit_test_type(t, state, controls, target, "Not persisted")
    _ = board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_cancel)
    testing.expect(t, !library^.placement_edit.active)
    testing.expect(t, !state^.ui_runtime.membership.active)
    board_edit_test_open(t, state, controls)
    testing.expect_value(t,
        string(library^.placement_edit.name_value[:library^.placement_edit.name_length]),
        "Board name")
    testing.expect_value(t,
        string(library^.placement_edit.note_value[:library^.placement_edit.note_length]),
        "Board note")
    board_edit_test_escape_discard(t, state, controls)
    board_edit_test_open(t, state, controls)
    name_target = board_edit_test_click(
        t, state, controls, controls^.animation_controls.slots.edit_name)
    board_edit_test_type(t, state, controls, name_target, "Selection discard")
    state^.ui_runtime.playback.recording_placement_id = {}
    library^.tree.selected_item_id = {}
    _ = board_edit_test_frame(t, state, {
        window_focused = true,
    }, controls)
    testing.expect(t, !library^.placement_edit.active)
    testing.expect(t, !state^.preferences_runtime.combined_save_pending)
}

// Drain the real Save worker, then read the committed placement from SQLite.
board_edit_test_expect_commit :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, store: ^userdata.Store,
    identity: collections.Placement_Identity) {
    pool: taskpool.Task_Pool
    if !testing.expect(t, taskpool.task_pool_init(&pool, 1, 3)) {
        return
    }
    defer taskpool.task_pool_destroy(&pool)
    preferences.settings_save_shutdown(state, &pool)
    bytes: [userdata.COLLECTION_NOTE_MAX_BYTES]u8
    note, failure := userdata.store_read_collection_note(store, identity, bytes[:])
    testing.expect_value(t, failure.kind, .None)
    testing.expect_value(t, string(bytes[:note.text_length]), "Board note")
    persisted := new(collections.Set, context.allocator)
    defer free(persisted, context.allocator)
    if !testing.expect(t, collections.initialize(persisted)) {
        return
    }
    defer collections.destroy(persisted)
    testing.expect_value(t, userdata.store_load_collections(store, persisted).kind, .None)
    placement, policy := collections.placement_resolve(persisted, identity)
    testing.expect_value(t, policy, .None)
    testing.expect_value(t, string(placement.custom_name), "Board name")
}

// Context-menu delete arms, rejects fast/queue admission, then confirms through one owner.
context_menu_delete_test_attempt :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State, sample_time: f64) -> bool {
    menu^.library_activation_sample_time_seconds = sample_time
    accepted := execute_context_menu_library_confirm_delete(
        state, menu, menu^.library_entry_id)
    testing.expect(t, !accepted)
    testing.expect(t, menu^.library_delete_armed)
    return menu^.library_delete_armed
}

// Verify queued capacity rejection and final quiet confirmation.
context_menu_delete_test_capacity_retry :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    menu: ^viewmodel.Ui_Context_Menu_State,
    set: ^collections.Set) {
    state^.preferences_runtime.collection_mutation_count =
        collections.MUTATION_CAPACITY
    _ = context_menu_delete_test_attempt(t, state, menu, 2.25)
    testing.expect_value(t, state^.preferences_runtime.collection_mutation_count,
        collections.MUTATION_CAPACITY)
    state^.preferences_runtime.collection_mutation_count = 0
    menu^.library_activation_sample_time_seconds = 3.25
    testing.expect(t,
        execute_context_menu_library_confirm_delete(state, menu, menu^.library_entry_id))
    testing.expect(t, !menu^.library_delete_armed)
    testing.expect(t, collections.find_collection(set, menu^.library_entry_id) < 0)
}

// Verify popup delete arms, rejects fast/queued retries, then confirms once.
@(test)
context_menu_delete_queue_rejection_and_retry :: proc(t: ^testing.T) {
    state := settings_save_test_state()
    defer settings_save_test_destroy_state(state)
    service := new(content.Content_Service, context.allocator)
    defer free(service, context.allocator)
    service^.active_generation = content.content_message_test_generation(t)
    defer content.content_message_test_destroy(service^.active_generation)
    service^.running = true
    service^.index_generation = service^.active_generation^.generation
    state^.content_service = service
    store: userdata.Store
    state^.preferences_runtime.settings_store = &store
    defer state^.preferences_runtime.settings_store = nil
    set := &state^.preferences_runtime.collections_state
    testing.expect(t, collections.initialize(set))
    id := settings_save_test_id(31)
    mutation, policy := collections.make_collection_create_mutation(set, id, "Delete me")
    testing.expect_value(t, policy, collections.Policy_Error.None)
    testing.expect_value(t, collections.apply_mutation(set, mutation),
        collections.Mutation_Error.None)
    menu := &state^.ui_runtime.context_menu
    menu^.active = true
    menu^.generation = 11
    menu^.library_activation_popup_generation = menu^.generation
    menu^.library_entry_id = id
    menu^.count = 1
    menu^.items[0] = {
        command = viewmodel.Ui_Context_Command.Library_Delete_Collection,
        enabled = true,
    }
    state^.dynview.content.revision = 1
    _ = context_menu_delete_test_attempt(t, state, menu, 1.25)
    testing.expect_value(t, menu^.library_delete_collection_id, id)
    _ = context_menu_delete_test_attempt(t, state, menu, 1.26)
    testing.expect(t, collections.find_collection(set, id) >= 0)
    context_menu_delete_test_capacity_retry(t, state, menu, set)
}

// Scenario and SDL routing require the same exact placement-qualified Board Name owner.
@(test)
scenario_board_name_owner_rejects_stale_focus :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.semantic_focus = new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(runtime.semantic_focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(runtime.semantic_focus)
    draft := &runtime.library.placement_edit
    draft^.active = true
    draft^.entry_id = settings_save_test_id(21)
    runtime.library.placement_edit_serial = 1
    runtime.semantic_focus^.logical_focus = uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    runtime.semantic_focus^.logical_focus.stable_id = draft^.entry_id
    runtime.semantic_focus^.logical_focus.generation = 1
    testing.expect(t, viewscenario.scenario_board_name_owner_current(&runtime, draft))
    runtime.semantic_focus^.logical_focus.generation = 2
    testing.expect(t, !viewscenario.scenario_board_name_owner_current(&runtime, draft))
}

// Board Name resolves as an enabled native text target only for its exact active node.
@(test)
sdl_text_input_board_name_qualified_focus :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    semantic := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(semantic, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(semantic)
    state^.ui_runtime.semantic_focus = semantic
    state^.ui_runtime.library.placement_edit.active = true
    board_id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    board_id.stable_id = settings_save_test_id(21)
    board_id.generation = 1
    state^.ui_runtime.library.placement_edit.entry_id = board_id.stable_id
    state^.ui_runtime.library.placement_edit_serial = board_id.generation
    testing.expect(t, uisemantics.semantic_begin(semantic))
    testing.expect_value(t, uisemantics.semantic_register_control(semantic, {
        id = board_id,
        role = .Input,
        states = {.Visible, .Enabled, .Focusable},
        bounds = {
            x = 900,
            y = 600,
            width = 240,
            height = 30,
        },
        clip_bounds = {
            x = 900,
            y = 600,
            width = 240,
            height = 30,
        },
        text_input_area = {
            x = 905,
            y = 610,
            width = 1,
            height = 20,
        },
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(semantic),
        viewmodel.Ui_Semantic_Status.Ok)
    semantic^.logical_focus = board_id
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Input_Box,
        id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    }
    target := sdl_frame_resolve_text_input_target(state, true, {})
    testing.expect_value(t, target.kind, input.Input_Text_Target_Kind.Input_Box)
    testing.expect_value(t, target.id, uianimation.ANIMATION_EDIT_NAME_INPUT_ID)
    testing.expect_value(t, target.area, {
        x = 905,
        y = 610,
        width = 1,
        height = 20,
    })
    sdl_text_input_board_name_rejection_assertions(t, state, semantic, board_id)
}

// Verify read-only, stale-generation, and inactive Board name targets are rejected.
sdl_text_input_board_name_rejection_assertions :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    board_id: viewmodel.Ui_Node_Id) {
    snapshot := uisemantics.semantic_snapshot(semantic)
    snapshot^.nodes[0].states += {.Read_Only}
    testing.expect_value(t,
        sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
    snapshot^.nodes[0].states -= {.Read_Only}
    state^.ui_runtime.library.placement_edit_serial += 1
    testing.expect_value(t,
        sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
    state^.ui_runtime.library.placement_edit_serial = board_id.generation
    state^.ui_runtime.library.placement_edit.active = false
    testing.expect_value(t,
        sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
}

// Terminal lock uses the current editable caret and its prepared visible clip.
@(test)
sdl_text_input_terminal_caret_target :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    history: termhist.Termhist_State
    state^.terminal.history = &history
    state^.ui_runtime.input.interaction_frame.effective_focus = {
        kind = .Terminal,
        id = 1,
    }
    terminal_frame: uiterminal.Terminal_Prepared_Frame = {
        available = true,
        editable_descriptor = {
            mode = .Editable,
        },
        editable_geometry = {
            control = {
                clip_bounds = {
                    x = 20,
                    y = 30,
                    width = 200,
                    height = 120,
                },
            },
            caret = {
                x = 80,
                y = 90,
                width = 2,
                height = 20,
            },
        },
    }
    target := sdl_frame_resolve_text_input_target(state, true, terminal_frame)
    testing.expect_value(t, target.kind, input.Input_Text_Target_Kind.Terminal)
    testing.expect_value(t, target.area, {
        x = 80,
        y = 90,
        width = 2,
        height = 20,
    })
    testing.expect_value(t, target.clip_bounds, {
        x = 20,
        y = 30,
        width = 200,
        height = 120,
    })

    locked := viewmagnifier.magnifier_prepare(&state^.ui_runtime.magnifier, {
        enabled = true,
        input_lock = true,
        caret_anchor = target.area,
        caret_clip = target.clip_bounds,
        caret_valid = target.kind != .None,
        window_focused = true,
        width = 320,
        height = 240,
    })
    testing.expect(t, locked.visible)
    testing.expect_value(t, locked.source, geometry.Vector2{81, 100})
}

// Resolve only the focused enabled mutable node and stop native input on blur or retirement.
sdl_text_input_test_name_target :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State) {
    semantic := state^.ui_runtime.semantic_focus
    target := sdl_frame_resolve_text_input_target(state, true, {})
    testing.expect_value(t, target.kind, input.Input_Text_Target_Kind.Input_Box)
    testing.expect_value(t, target.id, uilibrary.TREE_ENTRY_NAME_INPUT_ID)
    testing.expect_value(t, target.area, {
        x = 10,
        y = 2,
        width = 1,
        height = 20,
    })
    testing.expect_value(t, target.clip_bounds, {
        x = 0,
        y = 0,
        width = 200,
        height = 30,
    })
    locked := viewmagnifier.magnifier_prepare(&state^.ui_runtime.magnifier, {
        enabled = true,
        input_lock = true,
        caret_anchor = target.area,
        caret_clip = target.clip_bounds,
        caret_valid = target.kind != .None,
        window_focused = true,
        width = 320,
        height = 240,
    })
    testing.expect(t, locked.visible)
    testing.expect_value(t, locked.source, {10.5, 12})
    semantic^.logical_focus.stable_id[0] += 1
    state^.ui_runtime.library.entry_name.entry_id = semantic^.logical_focus.stable_id
    target = sdl_frame_resolve_text_input_target(state, true, {})
    testing.expect_value(t, target.area, {
        x = 11,
        y = 2,
        width = 1,
        height = 20,
    })
    snapshot := uisemantics.semantic_snapshot(semantic)
    snapshot^.nodes[1].states += {.Read_Only}
    testing.expect_value(t, sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
    snapshot^.nodes[1].states -= {.Read_Only, .Enabled}
    testing.expect_value(t, sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
    snapshot^.nodes[1].states += {.Enabled}
    testing.expect_value(t, sdl_frame_resolve_text_input_target(state, false, {}).kind,
        input.Input_Text_Target_Kind.None)
    semantic^.logical_focus.generation += 1
    testing.expect_value(t, sdl_frame_resolve_text_input_target(state, true, {}).kind,
        input.Input_Text_Target_Kind.None)
}
