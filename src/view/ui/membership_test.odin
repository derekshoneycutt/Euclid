#+test
package ui

import collections "../../collections"
import bridgemodel "../../bridge/model"
import core "../../core"
import uuid "core:encoding/uuid"
import testing "core:testing"
import log "core:log"
import uioverlay "overlay"
import uianimation "animation"
import builderui "builder"
import uisemantics "semantics"
import viewmodel "model"
import viewpreferences "../preferences"
import input "../input"
import theme "theme"
import userdata "../../persistence/userdata"
import buildermodel "../../animation/builder"
import geometry "../../core/geometry"
import uilibrary "library"
import recording "../../animation/recording"

// Append a real durable destination through ordinary transactional display admission.
membership_test_head :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, number: u8) -> uuid.Identifier {
    id: uuid.Identifier
    id[0], id[15] = 91, number
    mutation, policy := collections.make_collection_create_mutation(
        &state.preferences_runtime.collections_state, id, "Duplicate destination")
    testing.expect_value(t, policy, collections.Policy_Error.None)
    testing.expect_value(t,
        viewpreferences.settings_save_collection_mutation(state, mutation),
        collections.Mutation_Error.None)
    return id
}

// Bind ordinary collection and semantic owners without a Julia/native runtime.
membership_test_fixture :: proc(t: ^testing.T, state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    nodes: ^[3]bridgemodel.Euclid_Julia_Animation_Interface) {
    _ = tree_collections_fixture(t, state, ji, nodes)
    state.julia_interface = ji
    ji.selected_animation = &nodes[1]
    state.ui_runtime.layout.ui_regions.world_rect = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
}

// Text-required rows keep their prior height until the independent target scale exceeds it.
@(test)
membership_row_height_preserves_text_geometry_and_scales_targets :: proc(t: ^testing.T) {
    testing.expect_value(t, uioverlay.membership_row_height(100, 100),
        uioverlay.MEMBERSHIP_ROW_HEIGHT)
    testing.expect_value(t, uioverlay.membership_row_height(175, 100),
        theme.ui_font_size(175) + 12)
    testing.expect_value(t, uioverlay.membership_row_height(100, 150),
        uioverlay.MEMBERSHIP_ROW_HEIGHT * 1.5)
    testing.expect_value(t, uioverlay.membership_row_height(175, 200),
        uioverlay.MEMBERSHIP_ROW_HEIGHT * 2)
}

// Pointer opening stays visually quiet; keyboard navigation restores visible row focus.
@(test)
membership_popup_preserves_focus_modality :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    _ = membership_test_head(t, state, 1)
    focus := state.ui_runtime.semantic_focus
    focus.focus_origin = .Pointer
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    testing.expect_value(t, focus.focus_origin, viewmodel.Ui_Focus_Origin.Pointer)
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Down,
    })
    testing.expect_value(t, focus.focus_origin, viewmodel.Ui_Focus_Origin.Keyboard)
    row := uioverlay.membership_row(&state.ui_runtime.membership, 0)
    uioverlay.membership_pointer(state, {
        window_focused = true,
        mouse_position = {
            x = row.x + 50,
            y = row.y + row.height * 0.5,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    testing.expect_value(t, focus.focus_origin, viewmodel.Ui_Focus_Origin.Pointer)
    uioverlay.membership_close(state, true)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    testing.expect_value(t, focus.focus_origin, viewmodel.Ui_Focus_Origin.Keyboard)
}

// Opening preserves duplicate-name identities, empty destinations, Library order and star parity.
@(test)
membership_popup_uses_custom_heads_and_retains_accepted_membership :: proc(
    t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    testing.expect(t, !uioverlay.membership_available(state))
    first := membership_test_head(t, state, 1)
    second := membership_test_head(t, state, 2)
    slots := uianimation.animation_control_layout_slots({
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }, true, true)
    testing.expect(t, uioverlay.membership_open(state, slots.membership))
    menu := &state.ui_runtime.membership
    testing.expect_value(t, menu.count, 2)
    testing.expect_value(t, menu.focused, first)
    uioverlay.membership_request(state, second)
    uioverlay.membership_commit(state)
    set := &state.preferences_runtime.collections_state
    identity, policy := collections.collection_animation_identity(
        set, second, nodes[1].stable_id)
    testing.expect_value(t, policy, collections.Policy_Error.None)
    testing.expect_value(t, identity.collection_id, second)
    testing.expect(t, menu.active)
    _, policy = collections.collection_animation_identity(set, first, nodes[1].stable_id)
    testing.expect_value(t, policy, collections.Policy_Error.Not_In_Collection)
    testing.expect_value(t, set.entry_count, 1)
    uioverlay.membership_request(state, first)
    uioverlay.membership_commit(state)
    testing.expect_value(t, set.entry_count, 2)
    testing.expect(t, menu.active)
}

// Rejected queue admission never turns a checkbox on, and retry remains ordinary input.
@(test)
membership_popup_rejection_does_not_publish_optimistic_checks :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    store: userdata.Store
    state.preferences_runtime.settings_store = &store
    defer state.preferences_runtime.settings_store = nil
    state.preferences_runtime.collection_mutation_count = collections.MUTATION_CAPACITY
    uioverlay.membership_request(state, id)
    previous_logger := context.logger
    context.logger = log.nil_logger()
    uioverlay.membership_commit(state)
    context.logger = previous_logger
    testing.expect(t, !uioverlay.membership_checkbox(state, 0, {}).checked)
    state.preferences_runtime.collection_mutation_count = 0
    uioverlay.membership_request(state, id)
    uioverlay.membership_commit(state)
    testing.expect(t, uioverlay.membership_checkbox(state, 0, {}).checked)
}

// Real checkbox pointer release and UUID-qualified native toggle preserve independent values.
@(test)
membership_popup_pointer_and_semantic_routes_share_accepted_checkboxes :: proc(
    t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    row := uioverlay.membership_row(&state.ui_runtime.membership, 0)
    point: input.Input_Position = {
        x = row.x + 50,
        y = row.y + row.height*0.5,
    }
    storage: [input.INPUT_EVENT_CAPACITY]input.Input_Event
    routed := uioverlay.membership_route(state, {
        window_focused = true,
        mouse_position = point,
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }, storage[:])
    testing.expect_value(t, card(routed.mouse_pressed), 0)
    _ = uioverlay.membership_route(state, {
        window_focused = true,
        mouse_position = point,
        mouse_released = {.Left},
    }, storage[:])
    uioverlay.membership_commit(state)
    testing.expect(t, uioverlay.membership_checkbox(state, 0, {}).checked)
    membership_test_native_toggle(t, state, id)
}

// Prepare one stopped Builder take in the real shell fixture.
membership_test_prepare_builder_take :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) {
    state.julia_interface = ji
    ji.selected_animation = animation
    animation.node_kind = .Builder
    state.animation_memory.generation = 7
    state.builder.recording_phase = .Stopped
    recording_id: uuid.Identifier = {0x51, 0, 0, 0, 0, 0, 0x40,
        0, 0, 0, 0, 0, 0, 0, 0, 0x01}
    state.builder.stopped_take = {
        recording_id = recording_id,
        memory_generation = 7,
        builder_generation = 3,
        serial = 4,
        shape_count = 1,
        actions = make([]buildermodel.Compact_Recorded_Action, 1, context.allocator),
    }
    state.builder.stopped_take.actions[0].kind = .Point
}

// Seed a selected, renamed saved recording with no dependency on Builder's stopped take.
membership_test_saved_selection :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    id: uuid.Identifier) -> uuid.Identifier {
    set := &state^.preferences_runtime.collections_state
    entry_id, recording_id := id, id
    entry_id[1], recording_id[1] = 1, 2
    title, alias := "Original take", "Renamed take"
    testing.expect_value(t, collections.append_entry(set, {
        id = entry_id,
        collection_id = id,
        kind = .Recording,
        recording_id = recording_id,
        canonical_name = transmute([]u8)title,
        canonical_name_length = len(title),
        custom_name = transmute([]u8)alias,
        custom_name_length = len(alias),
    }), collections.Policy_Error.None)
    state^.julia_interface^.selected_animation = &state^.julia_interface^.null_animation
    state^.ui_runtime.playback.recording_placement_id = entry_id
    state^.ui_runtime.library.tree.selected_item_id = entry_id
    return recording_id
}

// Activate and commit one accepted checkbox at an explicit monotonic sample.
membership_test_saved_toggle :: proc(
    state: ^core.Euclid_General_State, destination: uuid.Identifier, now: f64) {
    uioverlay.membership_request(state, destination)
    uioverlay.membership_commit(state, now)
}

// Last membership stays checked through a double-click; adding elsewhere disarms deletion.
@(test)
membership_saved_recording_confirms_only_last_removal :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    first := membership_test_head(t, state, 1)
    second := membership_test_head(t, state, 2)
    id := membership_test_saved_selection(t, state, first)
    store: userdata.Store
    state^.preferences_runtime.settings_store = &store
    state^.animation_memory.generation = 1
    defer state^.preferences_runtime.settings_store = nil
    playback := &state^.animation_recording_playback
    testing.expect(t, recording.playback_stage_recording_load(
        playback, id, state^.ui_runtime.playback.recording_placement_id))
    testing.expect(t, uioverlay.membership_open(state, {}))
    testing.expect(t, uianimation.animation_favorite_available(state))
    membership_test_saved_toggle(state, first, 1)
    testing.expect(t, uioverlay.membership_confirming(state, first))
    membership_test_saved_toggle(state, first, 1.25)
    membership_test_saved_toggle(state, first, 1.75)
    testing.expect(t, uioverlay.membership_checkbox(state, 0, {}).checked)
    membership_test_saved_toggle(state, second, 1.8)
    testing.expect(t, !uioverlay.membership_confirming(state, first))
    membership_test_saved_toggle(state, first, 1.9)
    membership_test_expect_saved_rebind(t, state, id, second)
    nodes[1].node_kind = .Builder
    membership_test_saved_toggle(state, second, 2)
    membership_test_saved_toggle(state, second, 2.51)
    testing.expect(t, !state^.ui_runtime.membership.active)
    testing.expect(t, ji.selected_animation == &nodes[1])
    testing.expect_value(t, playback^.staged_recording_id, uuid.Identifier{})
}

// Verify rebinding preserved the definition, alias and pending native load.
membership_test_expect_saved_rebind :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, id, destination: uuid.Identifier) {
    active := uioverlay.saved_recording_selection(state)
    if !testing.expect(t, active != nil, "removal did not rebind selection") {
        return
    }
    testing.expect_value(t, active^.collection_id, destination)
    testing.expect_value(t, string(active^.custom_name), "Renamed take")
    testing.expect_value(t, string(active^.canonical_name), "Original take")
    testing.expect_value(t, active^.recording_id, id)
    testing.expect_value(t,
        state^.animation_recording_playback.staged_recording_selection_id, active^.id)
}

// A recording Favorite projects as a playable placement and the last Star is guarded.
@(test)
membership_saved_recording_favorite_projects_and_confirms :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_collections_fixture(t, state, &ji, &nodes)
    first := membership_test_head(t, state, 1)
    id := membership_test_saved_selection(t, state, first)
    testing.expect(t, uilibrary.tree_projection_prepare(params))
    active, added := uianimation.toggle_saved_recording_favorite(state, id, {})
    testing.expect(t, active && added)
    membership_test_expect_saved_favorite(t, state, id)
    set := &state^.preferences_runtime.collections_state
    source := uioverlay.saved_recording_selection(state)
    if !testing.expect(t, source != nil) {
        return
    }
    store: userdata.Store
    state^.preferences_runtime.settings_store = &store
    state^.animation_memory.generation = 1
    defer state^.preferences_runtime.settings_store = nil
    identity, _ := collections.placement_identity_for_entry(set, source^.id)
    testing.expect_value(t, uioverlay.saved_recording_remove(state, identity),
        collections.Mutation_Error.None)
    _, removed := uianimation.toggle_saved_recording_favorite(state, id, {})
    testing.expect(t, !removed && uianimation.animation_favorite_confirming(state))
    _, removed = uianimation.toggle_saved_recording_favorite(state, id, {
        sample_time_seconds = 0.51,
    })
    testing.expect(t, removed && set^.entry_count == 0)
}

// Verify the projected leaf is keyed by placement but plays the shared recording UUID.
membership_test_expect_saved_favorite :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, id: uuid.Identifier) {
    set := &state^.preferences_runtime.collections_state
    favorite, policy := collections.collection_recording_identity(
        set, collections.FAVORITES_COLLECTION_ID, id)
    testing.expect_value(t, policy, collections.Policy_Error.None)
    projection := &state^.ui_runtime.library.tree.projection
    index := viewmodel.ui_tree_projection_find(projection, favorite.entry_id)
    if testing.expect(t, index >= 0, "recording Favorite is missing from projection") {
        testing.expect_value(t, projection^.items[index].target_animation_id, id)
    }
    testing.expect_value(t, collections.validate(set), collections.Validation_Error.None)
}

// Empty and read-only-only stores auto-create one writable New Collection.
@(test)
membership_popup_builder_recording_auto_creates_collection :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    animation := &nodes[1]
    membership_test_prepare_builder_take(t, state, &ji, animation)
    defer delete(state.builder.stopped_take.actions, context.allocator)

    anchor: geometry.Rectangle = {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }
    testing.expect(t, uioverlay.membership_open_builder_recording(state, anchor))
    menu := &state.ui_runtime.membership
    testing.expect_value(t, menu.target_kind,
        viewmodel.Ui_Collection_Membership_Target_Kind.Builder_Recording)
    testing.expect_value(t, menu.take_serial, u64(4))
    set := &state.preferences_runtime.collections_state
    found_writable := false
    for head in set.collections[:set.collection_count] {
        if head.role == .User && !head.is_read_only {
            found_writable = true
            break
        }
    }
    testing.expect(t, found_writable)
    testing.expect_value(t, set.entry_count, 1)
    if set.entry_count == 1 {
        testing.expect_value(t, set.entries[0].kind, collections.Entry_Kind.Recording)
        testing.expect_value(t,
            set.entries[0].recording_id, state.builder.stopped_take.recording_id)
    }

    uioverlay.membership_close(state, true)
    testing.expect_value(t,
        state.semantic_focus.logical_focus, uisemantics.semantic_control_id(
            .Animation_Control, uianimation.BUILDER_SAVE_BUTTON_ID))
}

// A read-only-only user store auto-creates a writable New Collection.
@(test)
membership_popup_builder_read_only_only_auto_creates :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    read_only_id := membership_test_head(t, state, 1)
    set := &state.preferences_runtime.collections_state
    set.collections[collections.find_collection(set, read_only_id)].is_read_only = true
    animation := &nodes[1]
    membership_test_prepare_builder_take(t, state, &ji, animation)
    defer delete(state.builder.stopped_take.actions, context.allocator)

    testing.expect(t, uioverlay.membership_open_builder_recording(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    found_writable := false
    for head in set.collections[:set.collection_count] {
        if head.role == .User && !head.is_read_only {
            found_writable = true
        }
    }
    testing.expect(t, found_writable)
    identity, policy := collections.collection_recording_identity(
        set, state.ui_runtime.membership.focused,
        state.builder.stopped_take.recording_id)
    testing.expect_value(t, policy, collections.Policy_Error.None)
    testing.expect_value(t, identity.entry_id,
        set.entries[set.entry_count - 1].id)
}

// Builder recordings can be placed in and removed from multiple Collections.
@(test)
membership_popup_builder_recording_multi_collection_check_uncheck :: proc(
    t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    first := membership_test_head(t, state, 1)
    second := membership_test_head(t, state, 2)
    animation := &nodes[1]
    membership_test_prepare_builder_take(t, state, &ji, animation)
    defer delete(state.builder.stopped_take.actions, context.allocator)

    testing.expect(t, uioverlay.membership_open_builder_recording(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_request(state, first)
    uioverlay.membership_commit(state)
    uioverlay.membership_request(state, second)
    uioverlay.membership_commit(state)
    set := &state.preferences_runtime.collections_state
    _, first_policy := collections.collection_recording_identity(
        set, first, state.builder.stopped_take.recording_id)
    _, second_policy := collections.collection_recording_identity(
        set, second, state.builder.stopped_take.recording_id)
    testing.expect_value(t, first_policy, collections.Policy_Error.None)
    testing.expect_value(t, second_policy, collections.Policy_Error.None)
    uioverlay.membership_request(state, first)
    uioverlay.membership_commit(state)
    _, first_policy = collections.collection_recording_identity(
        set, first, state.builder.stopped_take.recording_id)
    testing.expect_value(t, first_policy, collections.Policy_Error.Not_In_Collection)
}

// Escape on a Builder recording popup restores Save control focus.
@(test)
membership_popup_builder_escape_restores_save_focus :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    _ = membership_test_head(t, state, 1)
    animation := &nodes[1]
    membership_test_prepare_builder_take(t, state, &ji, animation)
    defer delete(state.builder.stopped_take.actions, context.allocator)

    testing.expect(t, uioverlay.membership_open_builder_recording(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Escape,
    })
    testing.expect(t, !state.ui_runtime.membership.active)
    testing.expect_value(t,
        state.semantic_focus.logical_focus, uisemantics.semantic_control_id(
            .Animation_Control, uianimation.BUILDER_SAVE_BUTTON_ID))
}

// Save semantic activation opens the same Builder recording popup as pointer activation.
@(test)
membership_popup_builder_recording_semantic_activation :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    animation := &nodes[1]
    membership_test_prepare_builder_take(t, state, &ji, animation)
    defer delete(state.builder.stopped_take.actions, context.allocator)

    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.BUILDER_SAVE_BUTTON_ID)
    state.ui_runtime.presentation.visible = true
    state.ui_runtime.layout.ui_regions.text_rect = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    testing.expect(t, uisemantics.semantic_begin(state.ui_runtime.semantic_focus))
    _ = uianimation.prepare_animation_controls(state, {})
    _ = builderui.prepare_builder_surface(state, {
        window_focused = true,
    })
    testing.expect_value(t,
        uisemantics.semantic_publish(state.ui_runtime.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(state.ui_runtime.semantic_focus)
    index := viewmodel.ui_semantic_snapshot_find(snapshot, id)
    testing.expect(t, index >= 0)
    if index < 0 {
        return
    }
    testing.expect(t, uisemantics.semantic_apply_external_action(
        state.ui_runtime.semantic_focus, id, .Activate))
    testing.expect(t, uisemantics.semantic_begin(state.ui_runtime.semantic_focus))
    _ = uianimation.prepare_animation_controls(state, {})
    _ = builderui.prepare_builder_surface(state, {
        window_focused = true,
    })
    testing.expect_value(t,
        uisemantics.semantic_publish(state.ui_runtime.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t, state.ui_runtime.membership.active)
}

// Verify native publication exposes accepted state before issuing its qualified toggle.
membership_test_native_toggle :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State, id: uuid.Identifier) {
    testing.expect(t, uisemantics.semantic_begin(state.ui_runtime.semantic_focus))
    _ = uianimation.prepare_animation_controls(state, {})
    uioverlay.membership_prepare(state)
    testing.expect_value(t,
        uisemantics.semantic_publish(state.ui_runtime.semantic_focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(state.ui_runtime.semantic_focus)
    index := viewmodel.ui_semantic_snapshot_find(snapshot,
        uioverlay.membership_id(&state.ui_runtime.membership, id))
    testing.expect(t, index >= 0)
    if index < 0 {
        return
    }
    testing.expect_value(t, snapshot.nodes[index].role, viewmodel.Ui_Node_Role.Checkbox)
    testing.expect(t, .Checked in snapshot.nodes[index].states)
    state.semantic_focus.commands[0] = {
        kind = .Toggle,
        target = snapshot.nodes[index].id,
    }
    state.semantic_focus.command_count = 1
    uioverlay.membership_commands(state)
    uioverlay.membership_commit(state)
    testing.expect(t, !uioverlay.membership_checkbox(state, 0, {}).checked)
}

// Unbounded destinations use reusable capacity and keyboard reveal rather than a fixed menu array.
@(test)
membership_popup_scrolls_and_reuses_workspace :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    last: uuid.Identifier
    for index in 1..=40 {
        last = membership_test_head(t, state, u8(index))
    }
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    menu := &state.ui_runtime.membership
    address := raw_data(menu.order)
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .End,
    })
    testing.expect_value(t, menu.focused, last)
    testing.expect(t, menu.scroll_y > 0)
    row := uioverlay.membership_row(menu, menu.count - 1)
    testing.expect(t, row.y + row.height <= menu.clip.y + menu.clip.height)
    testing.expect(t, uioverlay.membership_order(state))
    testing.expect_value(t, raw_data(menu.order), address)
    uioverlay.membership_close(state, true)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    testing.expect_value(t, raw_data(menu.order), address)
}

// A pending action is not silently retargeted by selection, reload, layout or recording.
@(test)
membership_popup_invalidates_opening_context :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_request(state, id)
    ji.selected_animation = &nodes[2]
    uioverlay.membership_commit(state)
    testing.expect_value(t, state.preferences_runtime.collections_state.entry_count, 0)
    uioverlay.membership_prepare(state)
    testing.expect(t, !state.ui_runtime.membership.active)
    for reason in 0..<3 {
        testing.expect(t, uioverlay.membership_open(state, {
            x = 580,
            y = 430,
            width = 30,
            height = 30,
        }))
        if reason == 0 {
            ji.content_generation += 1
        }
        if reason == 1 {
            state.ui_runtime.layout.ui_regions.world_rect.width += 1
        }
        if reason == 2 {
            state.gif_capture_status.gif_capture_phase = .Recording
        }
        uioverlay.membership_prepare(state)
        testing.expect(t, !state.ui_runtime.membership.active)
    }
}

// Escape consumes its correlated input and restores the opening trigger; held Space never repeats.
@(test)
membership_popup_keyboard_dismissal_and_held_activation :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    _ = membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Space,
    })
    uioverlay.membership_commit(state)
    uioverlay.membership_key(state, {
        kind = .Repeat,
        key = .Space,
    })
    testing.expect(t, !state.ui_runtime.membership.pending_valid)
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Escape,
    })
    testing.expect(t, !state.ui_runtime.membership.active)
    testing.expect_value(t, state.semantic_focus.logical_focus,
        uisemantics.semantic_control_id(
            .Animation_Control, uioverlay.MEMBERSHIP_CONTROL_ID))
}

// A held Space captures its correlated repeat text, not unrelated text for the next editor.
@(test)
membership_popup_dismissal_preserves_unrelated_text :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    _ = membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Space,
    })
    uioverlay.membership_close(state, true)
    events: [4]input.Input_Event = {
        {
            kind = .Text,
            codepoint = 'T',
        },
        {
            kind = .Repeat,
            key = .Space,
            correlation = {
                partner_index = 2,
                valid = true,
            },
        },
        {
            kind = .Text,
            codepoint = ' ',
            correlation = {
                partner_index = 1,
                valid = true,
            },
        },
        {
            kind = .Release,
            key = .Space,
        },
    }
    storage: [input.INPUT_EVENT_CAPACITY]input.Input_Event
    routed := uioverlay.membership_route(state, {
        window_focused = true,
        events = events[:],
    }, storage[:])
    testing.expect_value(t, len(routed.events), 1)
    if len(routed.events) == 1 {
        testing.expect_value(t, routed.events[0].codepoint, rune('T'))
    }
    testing.expect_value(t, state.ui_runtime.membership.swallowed_keys, u8(0))
}

// Focus loss dismisses; an outside press remains available to the newly clicked ordinary target.
@(test)
membership_popup_focus_loss_and_outside_press_dismiss :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    _ = membership_test_head(t, state, 1)
    storage: [input.INPUT_EVENT_CAPACITY]input.Input_Event
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    _ = uioverlay.membership_route(state, {
        window_focused = true,
    }, storage[:])
    testing.expect(t, state.ui_runtime.membership.active)
    _ = uioverlay.membership_route(state, {
        window_focused = false,
    }, storage[:])
    testing.expect(t, !state.ui_runtime.membership.active)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    routed := uioverlay.membership_route(state, {
        window_focused = true,
        mouse_position = {
            x = -1,
            y = -1,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    }, storage[:])
    testing.expect(t, !state.ui_runtime.membership.active)
    testing.expect(t, .Left in routed.mouse_pressed)
}

// Opening serials prevent a retired native checkbox from modifying a newly opened popup.
@(test)
membership_popup_rejects_retired_native_identity :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    stale := uioverlay.membership_id(&state.ui_runtime.membership, id)
    uioverlay.membership_close(state, true)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    state.semantic_focus.commands[0] = {
        kind = .Toggle,
        target = stale,
    }
    state.semantic_focus.command_count = 1
    uioverlay.membership_commands(state)
    uioverlay.membership_prepare(state)
    testing.expect(t, !state.ui_runtime.membership.pending_valid)
    testing.expect(t, !uioverlay.membership_checkbox(state, 0, {}).checked)
}

// A destination becoming read-only disables its checkbox without hiding accepted membership.
@(test)
membership_popup_revalidates_writable_destination :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    uioverlay.membership_request(state, id)
    uioverlay.membership_commit(state)
    set := &state.preferences_runtime.collections_state
    set.collections[collections.find_collection(set, id)].is_read_only = true
    params := uioverlay.membership_checkbox(state, 0, {})
    testing.expect(t, params.checked)
    testing.expect(t, !params.enabled)
}

// Modal native focus stays inside the popup and global edit locks publish read-only rows.
@(test)
membership_native_modal_focus_and_edit_locks :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [3]bridgemodel.Euclid_Julia_Animation_Interface
    membership_test_fixture(t, state, &ji, &nodes)
    id := membership_test_head(t, state, 1)
    testing.expect(t, uioverlay.membership_open(state, {
        x = 580,
        y = 430,
        width = 30,
        height = 30,
    }))
    focus := state^.ui_runtime.semantic_focus
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    uioverlay.membership_prepare(state)
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(focus)
    panel := uioverlay.membership_id(&state^.ui_runtime.membership)
    row := uioverlay.membership_id(&state^.ui_runtime.membership, id)
    membership_native_modal_facts(t, state, panel, row)
    outside := uisemantics.semantic_control_id(
        .Animation_Control, uioverlay.MEMBERSHIP_CONTROL_ID)
    state^.ui_runtime.sharing.collection_edit_locked = true
    testing.expect(t, uisemantics.semantic_begin(focus))
    uioverlay.membership_prepare(state)
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot = uisemantics.semantic_snapshot(focus)
    row_index := uisemantics.semantic_node_index(snapshot, row)
    testing.expect(t, row_index >= 0)
    if row_index >= 0 {
        testing.expect(t, snapshot^.nodes[row_index].facts.read_only)
        testing.expect(t, .Enabled not_in snapshot^.nodes[row_index].states)
    }
    testing.expect(t, !uioverlay.membership_request(state, id))
    uioverlay.membership_key(state, {
        kind = .Press,
        key = .Escape,
    })
    testing.expect(t, !state^.ui_runtime.membership.active)
    testing.expect_value(t, focus^.logical_focus, outside)
}

// Check native modal ancestry and immediate focus admission without crossing the popup.
membership_native_modal_facts :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    panel, row: viewmodel.Ui_Node_Id) {
    focus := state^.ui_runtime.semantic_focus
    snapshot := uisemantics.semantic_snapshot(focus)
    panel_index := uisemantics.semantic_node_index(snapshot, panel)
    row_index := uisemantics.semantic_node_index(snapshot, row)
    testing.expect(t, panel_index >= 0 && row_index >= 0)
    if panel_index < 0 || row_index < 0 {
        return
    }
    testing.expect(t, snapshot^.nodes[panel_index].facts.modal)
    testing.expect_value(t, snapshot^.nodes[row_index].parent, panel)
    testing.expect_value(t, focus^.logical_focus, row)
    outside := uisemantics.semantic_control_id(
        .Animation_Control, uioverlay.MEMBERSHIP_CONTROL_ID)
    testing.expect(t, !uisemantics.semantic_apply_external_action(focus, outside, .Focus))
    testing.expect_value(t, focus^.logical_focus, row)
    testing.expect(t, uisemantics.semantic_apply_external_action(focus, row, .Focus))
}
