#+test
package ui

import viewmodel "model"
import bridgemodel "../../bridge/model"
import collections "../../collections"
import userdata "../../persistence/userdata"
import geometry "../../core/geometry"
import color "../../core/color"
import app_core "../../core"
import exerciseheader "../../core/exercise_header"
import testing "core:testing"
import uianimation "animation"
import uisemantics "semantics"
import uiwidgets "widgets"
import theme "theme"
import uuid "core:encoding/uuid"
import native "../native"
import uilibrary "library"
import projection "../world/projection"
import buildermodel "../../animation/builder"
import animation_model "../../core/animation"
import juliahost "../../bridge/host"

Animation_Favorite_Test_Projection :: struct {
    node: ^viewmodel.Ui_Tree_Item,
    build_count: u64,
    selected_key: uuid.Identifier,
}

// Verify the Builder right-bottom recording controls right-align in 1- and 2-slot modes.
@(test)
builder_recording_overlay_layout_and_hit_test :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }

    slots := uianimation.animation_control_layout_slots(world, false)
    uianimation.animation_builder_layout_slots(world, false, 1, &slots)
    testing.expect(t,
        slots.builder_record.x + slots.builder_record.width ==
            slots.builder_panel.x + slots.builder_panel.width -
                theme.ANIMATION_CONTROL_PADDING)
    testing.expect_value(t, slots.builder_save, geometry.Rectangle{})

    uianimation.animation_builder_layout_slots(world, true, 1, &slots)
    testing.expect(t, slots.builder_save.x > slots.builder_record.x)
    testing.expect(t,
        slots.builder_save.x + slots.builder_save.width ==
            slots.builder_panel.x + slots.builder_panel.width -
                theme.ANIMATION_CONTROL_PADDING)

    id, hit := uianimation.animation_control_hit_test(
        world, .Idle, {slots.builder_record.x + 1, slots.builder_record.y + 1}, {
            builder_present = true,
            builder_save_visible = true,
        })
    testing.expect(t, hit)
    testing.expect_value(t, id, uianimation.BUILDER_RECORD_BUTTON_ID)
    id, hit = uianimation.animation_control_hit_test(
        world, .Idle, {slots.builder_save.x + 1, slots.builder_save.y + 1}, {
            builder_present = true,
            builder_save_visible = true,
        })
    testing.expect(t, hit)
    testing.expect_value(t, id, uianimation.BUILDER_SAVE_BUTTON_ID)
    id, hit = uianimation.animation_control_hit_test(
        world, .Idle, {
            slots.builder_panel.x + 1,
            slots.builder_panel.y + 1,
        }, {
            builder_present = true,
            builder_save_visible = true,
        })
    testing.expect(t, hit)
    testing.expect_value(t, id, uianimation.BUILDER_RECORD_BUTTON_ID)
}

// Verify the recording active tint uses the documented pale-violet-red color.
@(test)
builder_recording_active_palette :: proc(t: ^testing.T) {
    testing.expect_value(t, theme.BUILDER_RECORDING_ACTIVE_COLOR, {255, 130, 171, 255})
}

// Verify Builder Record and Save have stable semantic scenario focus names.
@(test)
builder_recording_focus_names :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    animation.node_kind = .Builder
    ji.selected_animation = &animation
    state^.builder.recording_phase = .Stopped
    state^.builder.stopped_take.shape_count = 1

    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)

    focus^.logical_focus = uisemantics.semantic_control_id(
        .Animation_Control, uianimation.BUILDER_RECORD_BUTTON_ID)
    testing.expect(t, semantic_focus_matches_name(focus, "builder_record"))
    focus^.logical_focus = uisemantics.semantic_control_id(
        .Animation_Control, uianimation.BUILDER_SAVE_BUTTON_ID)
    testing.expect(t, semantic_focus_matches_name(focus, "builder_save"))
}

// Verify Builder Refresh resets recording to Idle and a stopped take is hidden.
@(test)
builder_recording_refresh_and_empty_save :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    animation.node_kind = .Builder
    ji.selected_animation = &animation
    testing.expect(t,
        animation_model.animation_memory_init(&state^.animation_memory))
    defer animation_model.animation_memory_destroy(&state^.animation_memory)
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(&state^.animation_memory, 1),
        animation_model.Animation_Memory_Status.Ok)
    testing.expect_value(t, juliahost.builder_begin(state), juliahost.Builder_Status.Ok)
    testing.expect_value(t,
        juliahost.builder_start_recording(state), juliahost.Builder_Status.Ok)
    testing.expect_value(t,
        state^.builder.recording_phase, buildermodel.Recording_Phase.Recording)

    uianimation.apply_animation_control_hit(state, {
        refresh_requested = true,
    })
    testing.expect_value(t,
        state^.builder.recording_phase, buildermodel.Recording_Phase.Idle)
    testing.expect_value(t, len(state^.builder.stopped_take.actions), 0)
}

// Build one selected animation with a live collection store for control tests.
animation_controls_test_state :: proc(
    t: ^testing.T,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) ->
    (state: ^app_core.Euclid_General_State, store: ^userdata.Store) {
    state = make_shell_test_state(t)
    store = new(userdata.Store, context.allocator)
    collections.initialize(&state^.preferences_runtime.collections_state)
    state^.preferences_runtime.settings_store = store
    animation^.stable_id[0] = 71
    animation^.node_kind = .Animation
    animation^.name = "Animation"
    ji^.selected_animation = animation
    state^.julia_interface = ji
    state^.ui_runtime.layout.ui_regions.world_rect = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    return
}

// Click and release the prepared Favorites slot through ordinary pointer input.
animation_controls_test_click_favorite :: proc(
    state: ^app_core.Euclid_General_State) {
    slots := uianimation.animation_control_layout_slots(
        state^.ui_runtime.layout.ui_regions.world_rect, true)
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = slots.favorite.x + slots.favorite.width * 0.5,
            y = slots.favorite.y + slots.favorite.height * 0.5,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = slots.favorite.x + slots.favorite.width * 0.5,
            y = slots.favorite.y + slots.favorite.height * 0.5,
        },
        mouse_released = {.Left},
    })
}

// Repeated star activation removes and re-appends with a fresh ordered placement.
@(test)
animation_controls_favorites_toggle_and_reappend :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    first, second: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &first)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    ji.animation_head = &first
    ji.animation_count = 1
    ji.content_generation = 1
    second.stable_id[0] = 72
    second.node_kind = .Animation
    stable := animation_controls_test_prepare_favorite_projection(t, state, &ji)
    animation_controls_test_click_favorite(state)
    first_entry_id := state^.preferences_runtime.collections_state.entries[0].id
    ji.selected_animation = &second
    animation_controls_test_click_favorite(state)
    ji.selected_animation = &first
    animation_controls_test_click_favorite(state)
    animation_controls_test_expect_reappend(
        t, state, first_entry_id, second.stable_id, first.stable_id)
    testing.expect_value(t, ji.selected_animation, &first)
    testing.expect(t, state^.ui_runtime.playback.simulation_paused)
    testing.expect(t, !ji.pending_animation_reset)
    testing.expect_value(t,
        state^.ui_runtime.library.tree.selected_item_id, stable.selected_key)
    projection := &state^.ui_runtime.library.tree.projection
    testing.expect_value(t, projection^.build_count, stable.build_count)
    testing.expect_value(t, projection^.items[0], stable.node)
}

// Prepare one Favorites projection and retain its identity expectations.
animation_controls_test_prepare_favorite_projection :: proc(
    t: ^testing.T,
    state: ^app_core.Euclid_General_State,
    ji: ^bridgemodel.Euclid_Julia_Interface) -> Animation_Favorite_Test_Projection {
    params: uilibrary.Tree_List_Params = {
        general_state = state,
        ji = ji,
        collections = &state^.preferences_runtime.collections_state,
        ui_runtime = &state^.ui_runtime,
    }
    testing.expect(t, uilibrary.tree_projection_prepare(params))
    projection := &state^.ui_runtime.library.tree.projection
    state^.ui_runtime.playback.simulation_paused = true
    selected_key: uuid.Identifier
    selected_key[0] = 99
    state^.ui_runtime.library.tree.selected_item_id = selected_key
    return {
        node = projection^.items[0],
        build_count = projection^.build_count,
        selected_key = selected_key,
    }
}

// Verify re-append ordering while preserving the selected animation and UI state.
animation_controls_test_expect_reappend :: proc(
    t: ^testing.T,
    state: ^app_core.Euclid_General_State,
    first_entry_id: uuid.Identifier,
    second_id, first_id: uuid.Identifier) {
    testing.expect_value(t,
        state^.preferences_runtime.collections_state.entry_count, 1)
    animation_controls_test_click_favorite(state)
    set := &state^.preferences_runtime.collections_state
    testing.expect_value(t, set^.entries[0].animation_id, second_id)
    testing.expect_value(t, set^.entries[1].animation_id, first_id)
    testing.expect(t, set^.entries[1].id != first_entry_id)
    testing.expect_value(t, state^.preferences_runtime.collection_mutation_count, 4)
    testing.expect_value(t, state^.preferences_runtime.collection_revision, u64(4))
}

// Keyboard activation uses the semantic button action and exposes checked focus state.
@(test)
animation_controls_favorite_semantics_and_keyboard_activation :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    _, accepted := uianimation.toggle_animation_favorite(state, &animation)
    testing.expect(t, accepted)
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_FAVORITE_BUTTON_ID)
    snapshot := uisemantics.semantic_snapshot(focus)
    index := uisemantics.semantic_node_index(snapshot, id)
    node := snapshot^.nodes[index]
    testing.expect(t, .Checked in node.states && .Tab_Stop in node.states)
    testing.expect_value(t, node.traversal_order, u32(3))
    testing.expect(t, .Activate in node.actions)
    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = id,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t,
        state^.preferences_runtime.collections_state.entry_count, 0)
    testing.expect_value(t, ji.selected_animation, &animation)
    testing.expect_value(t, ji.pending_animation_reset, false)
}

// Terminal and missing selections do not create or route a Favorites control.
@(test)
animation_controls_exclude_ineligible_favorite_targets :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    animation.node_kind = .Terminal
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !prepared.favorite_visible)
    slots := uianimation.animation_control_layout_slots(
        state^.ui_runtime.layout.ui_regions.world_rect, false)
    id, hit := uianimation.animation_control_hit_test(
        state^.ui_runtime.layout.ui_regions.world_rect,
        state^.gif_capture_status.gif_capture_phase,
        {slots.favorite.x + 1, slots.favorite.y + 1}, {})
    testing.expect(t, !hit)
    testing.expect_value(t, id, 0)
    ji.selected_animation = nil
    testing.expect(t, uianimation.animation_favorite_target(&ji) == nil)
}

// Expose the persistent view action only for a committed, paused completed figure.
@(test)
animation_controls_inspection_view_eligibility_and_geometry :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    state^.ui_runtime.playback.construction_paused = true
    before := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !before.inspection_view_status.visible)

    state^.ui_runtime.playback.completed = true
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, prepared.inspection_view_status.visible)
    testing.expect(t, prepared.inspection_view_status.enabled)
    testing.expect_value(t, prepared.slots.inspection_view.x, prepared.slots.eye.x)
    testing.expect(t, prepared.slots.inspection_view.y > prepared.slots.eye.y +
        prepared.slots.eye.height)
    testing.expect_value(t, prepared.inspection_view.control_geometry.bounds,
        prepared.slots.inspection_view)
}

// Keyboard activation queues the inspection owner request.
@(test)
animation_controls_inspection_view_semantics_and_activation :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID)

    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    index := uisemantics.semantic_node_index(uisemantics.semantic_snapshot(focus), id)
    testing.expect(t, index >= 0)
    node := uisemantics.semantic_snapshot(focus)^.nodes[index]
    testing.expect(t, .Focusable in node.states && .Tab_Stop in node.states)
    testing.expect(t, .Activate in node.actions)
    testing.expect_value(t, node.traversal_order, u32(8))

    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = id,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, state^.ui_runtime.inspection_view.control_request_pending)
    testing.expect(t, state^.ui_runtime.inspection_view.control_request_top)
}

// Capture locks keep the control visible but reject activation and tab traversal.
@(test)
animation_controls_inspection_view_capture_lock :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    state^.png_capture_status.phase = .Pending
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus

    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID)
    index := uisemantics.semantic_node_index(
        uisemantics.semantic_snapshot(focus), id)
    testing.expect(t, index >= 0)
    node := uisemantics.semantic_snapshot(focus)^.nodes[index]
    testing.expect(t, .Visible in node.states && .Focusable in node.states)
    testing.expect(t, .Enabled not_in node.states && .Tab_Stop in node.states)
    testing.expect(t, !uisemantics.semantic_node_is_tab_stop(node))

    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = id,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !state^.ui_runtime.inspection_view.control_request_pending)
}

// Eligibility loss releases view-control press, tooltip, and logical focus.
@(test)
animation_controls_inspection_view_retires_stale_ownership :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    state^.ui_runtime.playback.construction_paused = true
    state^.ui_runtime.playback.completed = true
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    view_id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID)
    eye_id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_VISIBILITY_BUTTON_ID)
    focus.logical_focus = view_id
    state^.ui_runtime.input.press_owner = {
        active = true,
        kind = .Icon_Button,
        id = uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID,
    }
    state^.ui_runtime.tooltip.visible = true
    state^.ui_runtime.tooltip.shown.owner = view_id

    state^.ui_runtime.playback.completed = false
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
    testing.expect(t, !state^.ui_runtime.tooltip.visible)
    testing.expect_value(t, focus.logical_focus, eye_id)
}

// The control outline morphs from a 2:1 isometric board to the top-view square.
@(test)
animation_inspection_view_glyph_morphs_between_projection_endpoints :: proc(
    t: ^testing.T) {
    rectangle: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 40,
        height = 40,
    }
    diamond := uianimation.animation_inspection_view_glyph_points(rectangle, 0)
    halfway := uianimation.animation_inspection_view_glyph_points(rectangle, 0.5)
    square := uianimation.animation_inspection_view_glyph_points(rectangle, 1)
    testing.expect_value(t, diamond[0].x, f32(30))
    testing.expect_value(t, diamond[0].y,
        rectangle.y + rectangle.height * 0.5 - rectangle.height * 0.14)
    testing.expect_value(t, diamond[2].y,
        rectangle.y + rectangle.height * 0.5 + rectangle.height * 0.14)
    run_to_rise := (diamond[1].x - diamond[3].x) /
        (diamond[2].y - diamond[0].y)
    testing.expect(t, run_to_rise > 1.99 && run_to_rise < 2.01)
    testing.expect_value(t, halfway[0].y,
        rectangle.y + rectangle.height * 0.5 - rectangle.height * 0.21)
    testing.expect_value(t, square[0].x, f32(18.8))
    testing.expect_value(t, square[0].y,
        rectangle.y + rectangle.height * 0.5 - rectangle.height * 0.28)
    testing.expect_value(t, square[2].x, f32(41.2))
    testing.expect_value(t, square[2].y, f32(51.2))
}

// Packaged glyph selection follows the visible control state and action.
@(test)
animation_control_glyphs_follow_current_state :: proc(t: ^testing.T) {
    testing.expect_value(
        t, uianimation.animation_visibility_icon(false), native.Ui_Icon.Eye)
    testing.expect_value(t,
        uianimation.animation_visibility_icon(true), native.Ui_Icon.Eye_Off)
    testing.expect_value(t,
        uianimation.animation_transport_toggle_icon(false), native.Ui_Icon.Pause)
    testing.expect_value(t,
        uianimation.animation_transport_toggle_icon(true), native.Ui_Icon.Play)
    testing.expect_value(t,
        uianimation.animation_speed_icon(false), native.Ui_Icon.Fast_Forward)
    testing.expect_value(t,
        uianimation.animation_speed_icon(true), native.Ui_Icon.Skip_Forward)
    testing.expect_value(t,
        uianimation.animation_favorite_icon(false), native.Ui_Icon.Star)
    testing.expect_value(t,
        uianimation.animation_favorite_icon(true), native.Ui_Icon.Star_Filled)
}

// Favorites publishes bounds and clipping from its right-side box rather than transport.
@(test)
animation_controls_favorite_semantics_use_separate_panel :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    testing.expect(t, uisemantics.semantic_begin(focus))
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(focus)
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.ANIMATION_FAVORITE_BUTTON_ID)
    index := uisemantics.semantic_node_index(snapshot, id)
    testing.expect(t, index >= 0)
    node := snapshot^.nodes[index]
    testing.expect_value(t, node.bounds, prepared.slots.favorite)
    testing.expect_value(t, node.clip_bounds, prepared.slots.favorite_panel)
}

// Offset and resized worlds keep matching control boxes apart and equally inset.
@(test)
animation_controls_separate_panels_follow_world_bounds :: proc(t: ^testing.T) {
    worlds: [3]geometry.Rectangle = {
        {
            x = 40,
            y = 70,
            width = 640,
            height = 480,
        },
        {
            x = 20,
            y = 30,
            width = 360,
            height = 640,
        },
        {
            x = 5,
            y = 10,
            width = 320,
            height = 240,
        },
    }
    for world in worlds {
        slots := uianimation.animation_control_layout_slots(world, true)
        hidden := uianimation.animation_control_layout_slots(world, false)
        testing.expect_value(t, slots.panel, hidden.panel)
        testing.expect_value(t, hidden.favorite_panel, {})
        testing.expect_value(t, hidden.favorite, {})
        testing.expect_value(t, slots.panel.x,
            world.x + theme.ANIMATION_CONTROL_EDGE_INSET)
        testing.expect_value(t, slots.favorite_panel.x + slots.favorite_panel.width,
            world.x + world.width - theme.ANIMATION_CONTROL_EDGE_INSET)
        testing.expect_value(t, slots.favorite_panel.y + slots.favorite_panel.height,
            world.y + world.height - theme.ANIMATION_CONTROL_EDGE_INSET)
        testing.expect(t, slots.panel.x + slots.panel.width < slots.favorite_panel.x)
        testing.expect_value(t, slots.favorite_panel.height, slots.panel.height)
        testing.expect_value(t, slots.favorite.x - slots.favorite_panel.x,
            slots.refresh.x - slots.panel.x)
        id, hit := uianimation.animation_control_hit_test(world, .Idle, {
            slots.panel.x + slots.panel.width + 10,
            slots.favorite.y + 1,
        }, {
            favorite = true,
        })
        testing.expect(t, !hit)
        testing.expect_value(t, id, 0)
    }
}

// Both control groups encode the same panel chrome; ineligible selections omit Favorites.
@(test)
animation_controls_draw_separate_matching_panels :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    eligibility: [2]bool = {true, false}
    for eligible in eligibility {
        animation_controls_test_draw_case(t, state, &animation, eligible)
    }
}

// Encode and verify one eligible animation-control chrome ownership case.
animation_controls_test_draw_case :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface, eligible: bool) {
    vertices: [1024]native.Draw_Vertex
    indices: [2048]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    animation^.node_kind = .Animation if eligible else .Terminal
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {640, 480}, {640, 480}))
    uianimation.draw_encoded_animation_controls(state, &encoder, prepared, {})
    panels := 0
    for vertex in vertices[:encoder.vertex_count] {
        if vertex.color == theme.UI_COMPONENT_BACKGROUND_COLOR {
            panels += 1
        }
    }
    testing.expect_value(t, panels, int(8 if eligible else 4))
    testing.expect_value(t,
        animation_controls_shadow_vertex_count(vertices[:encoder.vertex_count]),
        int(40 if eligible else 20))
    testing.expect(t, animation_controls_shadow_origin_present(
        vertices[:encoder.vertex_count], prepared.slots.panel))
    testing.expect_value(t, animation_controls_shadow_origin_present(
        vertices[:encoder.vertex_count], prepared.slots.favorite_panel), eligible)
}

// animation_controls_shadow_vertex_count counts vertices owned by shadow tint.
animation_controls_shadow_vertex_count :: proc(vertices: []native.Draw_Vertex) -> int {
    count := 0
    for vertex in vertices {
        if vertex.color[0] == theme.UI_SHADOW_TINT[0] &&
            vertex.color[1] == theme.UI_SHADOW_TINT[1] &&
            vertex.color[2] == theme.UI_SHADOW_TINT[2] {
            count += 1
        }
    }
    return count
}

// animation_controls_shadow_origin_present locates the shadow's contact ring.
animation_controls_shadow_origin_present :: proc(
    vertices: []native.Draw_Vertex, panel: geometry.Rectangle) -> bool {
    origin: geometry.Vector2 = {panel.x, panel.y}
    for vertex in vertices {
        if vertex.color[0] == theme.UI_SHADOW_TINT[0] &&
            vertex.color[1] == theme.UI_SHADOW_TINT[1] &&
            vertex.color[2] == theme.UI_SHADOW_TINT[2] &&
            vertex.color[3] == 0 &&
            vertex.position == origin {
            return true
        }
    }
    return false
}

// Hidden controls and Favorites do not publish their backing shadows.
@(test)
animation_controls_shadows_follow_independent_visibility :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    vertices: [1024]native.Draw_Vertex
    indices: [2048]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    prepared := uianimation.prepare_animation_controls(state, {})

    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {640, 480}, {640, 480}))
    prepared.visible = false
    uianimation.draw_encoded_animation_controls(state, &encoder, prepared, {})
    testing.expect_value(t, encoder.vertex_count, 0)

    prepared = uianimation.prepare_animation_controls(state, {})
    prepared.favorite_visible = false
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {640, 480}, {640, 480}))
    uianimation.draw_encoded_animation_controls(state, &encoder, prepared, {})
    testing.expect_value(t,
        animation_controls_shadow_vertex_count(vertices[:encoder.vertex_count]), 20)
}

// Animation-control chrome scales only with the independent control-size setting.
@(test)
animation_controls_scale_geometry_without_scaling_animation_content :: proc(
    t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    baseline := uianimation.animation_control_layout_slots(world, true, true, 100)
    enlarged := uianimation.animation_control_layout_slots(world, true, true, 200)
    testing.expect_value(t, baseline.refresh.width, theme.ANIMATION_CONTROL_BUTTON_SIZE)
    testing.expect_value(t,
        enlarged.refresh.width, theme.ANIMATION_CONTROL_BUTTON_SIZE * 2)
    testing.expect_value(t, enlarged.panel.width, baseline.panel.width * 2)
    testing.expect_value(t, enlarged.favorite.width, baseline.favorite.width * 2)
}

// Zoom panel sits above the transport strip and owns a stable overlay hit.
@(test)
animation_zoom_panel_layout_and_hit_test :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    slots := uianimation.animation_control_layout_slots(world, false)
    testing.expect_value(t, slots.zoom_panel.x, slots.panel.x)
    testing.expect(t, slots.zoom_panel.y+slots.zoom_panel.height < slots.panel.y)
    testing.expect(t, slots.zoom_panel.height >= theme.ANIMATION_CONTROL_BUTTON_SIZE*2)
    point: geometry.Vector2 = {
        slots.zoom_panel.x+slots.zoom_panel.width*0.5,
        slots.zoom_panel.y+slots.zoom_panel.height*0.5,
    }
    id, hit := uianimation.animation_control_hit_test(
        world, .Idle, point, {
            zoom = true,
        })
    testing.expect(t, hit)
    testing.expect_value(t, id, uianimation.ANIMATION_ZOOM_SLIDER_ID)
}

// Enable zoom prepares and persists a live world zoom value.
@(test)
animation_zoom_control_updates_iso_scale :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    projection.fit_iso_scale_to_viewport(&state^.iso_scale, 640, 480)
    slots := uianimation.animation_control_layout_slots(
        state^.ui_runtime.layout.ui_regions.world_rect, false)
    point: geometry.Vector2 = {
        slots.zoom_panel.x+slots.zoom_panel.width*0.5,
        slots.zoom_panel.y+theme.ANIMATION_CONTROL_PADDING,
    }
    prepared := uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = point.x,
            y = point.y,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    testing.expect(t, prepared.zoom_visible)
    testing.expect(t, prepared.zoom.value > 0)
    testing.expect(t, state^.iso_scale.zoom > 0)
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = point.x,
            y = point.y,
        },
        mouse_released = {.Left},
    })
}

// Zoom visibility follows enable, Eye hiding, and GIF recording independently.
@(test)
animation_zoom_visibility_gates :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !prepared.zoom_visible)

    state^.ui_runtime.preferences.values.interface.enable_zoom = true
    prepared = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, prepared.zoom_visible)

    state^.ui_runtime.playback.controls_hidden = true
    prepared = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !prepared.zoom_visible)

    state^.ui_runtime.playback.controls_hidden = false
    state^.gif_capture_status.gif_capture_phase = .Recording
    prepared = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !prepared.zoom_visible)
}

// Expanded Exercise Header retains top hit priority over the zoom panel.
@(test)
exercise_header_hit_priority_over_zoom_panel :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    zoom_slots := uianimation.animation_control_layout_slots(world, false)
    header := uianimation.exercise_header_layout(world, "Task!", true)
    header.slots.panel = zoom_slots.zoom_panel
    point: geometry.Vector2 = {
        zoom_slots.zoom_panel.x+zoom_slots.zoom_panel.width*0.5,
        zoom_slots.zoom_panel.y,
    }
    id, hit := uianimation.animation_control_hit_test(world, .Idle, point, {
        zoom = true,
        exercise_header_visible = true,
        exercise_header = header,
    })
    testing.expect(t, hit)
    testing.expect_value(t, id, uianimation.EXERCISE_HEADER_PANEL_ID)
}

// Rounded hover backing stays inside the existing control hit rectangle.
@(test)
animation_controls_hover_geometry_preserves_hit_bounds :: proc(t: ^testing.T) {
    slots := uianimation.animation_control_layout_slots({
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }, true)
    rectangles: [3]geometry.Rectangle = {
        slots.refresh, slots.pause, slots.favorite,
    }
    for rectangle, index in rectangles {
        shape := uianimation.animation_control_hover_geometry(rectangle)
        testing.expect(t, shape.radius > 0)
        for point in shape.boundary {
            testing.expect(t, point.x >= rectangle.x)
            testing.expect(t, point.x <= rectangle.x + rectangle.width)
            testing.expect(t, point.y >= rectangle.y)
            testing.expect(t, point.y <= rectangle.y + rectangle.height)
        }
        id, hit := uianimation.animation_control_hit_test({
            x = 0,
            y = 0,
            width = 640,
            height = 480,
        }, .Idle, {
            rectangle.x + rectangle.width * 0.5,
            rectangle.y + rectangle.height * 0.5,
        }, {
            favorite = true,
        })
        testing.expect(t, hit)
        expected_id := uianimation.ANIMATION_REFRESH_BUTTON_ID
        if index == 1 {
            expected_id = uianimation.ANIMATION_PAUSE_BUTTON_ID
        } else if index == 2 {
            expected_id = uianimation.ANIMATION_FAVORITE_BUTTON_ID
        }
        testing.expect_value(t, id, expected_id)
    }
}

// Hover draws a uniform low-alpha rounded fill without overlapping triangles.
@(test)
animation_controls_hover_draws_rounded_light_highlight :: proc(t: ^testing.T) {
    vertices: [uianimation.ANIMATION_CONTROL_HOVER_POINTS + 1]native.Draw_Vertex
    indices: [uianimation.ANIMATION_CONTROL_HOVER_POINTS * 3]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {640, 480}, {640, 480}))
    rectangle: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 30,
        height = 30,
    }
    draw_color := uianimation.draw_encoded_animation_control_backing(
        &encoder, rectangle, true, false, false)
    highlight := theme.UI_HOVER_COLOR
    testing.expect_value(t, encoder.vertex_count, len(vertices))
    testing.expect_value(t, encoder.index_count, len(indices))
    testing.expect_value(t, encoder.batch_count, 1)
    testing.expect_value(t, vertices[0].position,
        geometry.Vector2{rectangle.x + rectangle.width * 0.5,
            rectangle.y + rectangle.height * 0.5})
    for vertex in vertices {
        testing.expect_value(t, vertex.color, highlight)
    }
    animation_controls_expect_uniform_coverage(t, vertices[:], indices[:], rectangle)
    testing.expect_value(t, draw_color, theme.UI_TEXT_COLOR)
}

// Verify pressed and toggled glyphs invert together with their backing, independently of hover.
@(test)
animation_controls_active_backing_uses_contrasting_pair :: proc(t: ^testing.T) {
    vertices: [128]native.Draw_Vertex
    indices: [256]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    loop_flags: [3][3]bool = {
        {false, true, false}, {false, false, true}, {true, true, true},
    }

    for flags in loop_flags {
        testing.expect(t, native.draw_encoder_begin(&encoder, {
            vertices = vertices[:],
            indices = indices[:],
            batches = batches[:],
            commands = commands[:],
            custom = nil,
        }, {100, 100}, {100, 100}))
        tint := uianimation.draw_encoded_animation_control_backing(&encoder, {
            x = 10,
            y = 20,
            width = 30,
            height = 30,
        }, flags[0], flags[1], flags[2])
        testing.expect_value(t, tint, theme.UI_SELECTION_TEXT_COLOR)
        testing.expect(t, encoder.vertex_count >= 4)
        testing.expect_value(t, vertices[encoder.vertex_count - 1].color,
            theme.UI_SELECTION_BACKGROUND_COLOR)
    }
}

// The eye toggle hides and restores the exercise header without discarding it.
@(test)
exercise_header_obeys_animation_control_visibility :: proc(t: ^testing.T) {
    ji: bridgemodel.Euclid_Julia_Interface
    animation: bridgemodel.Euclid_Julia_Animation_Interface
    state, store := animation_controls_test_state(t, &ji, &animation)
    defer {
        free(store, context.allocator)
        destroy_shell_test_state(state)
    }
    header_text: [5]u8 = "Task!"
    testing.expect(t, exerciseheader.show(&state^.exercise_header, header_text[:]))
    exercise_header_eye_toggle_preserves_prompt(t, state, len(header_text))
    slots := uianimation.exercise_header_layout_slots(
        state^.ui_runtime.layout.ui_regions.world_rect)
    close_point: geometry.Vector2 = {
        slots.close.x + slots.close.width * 0.5,
        slots.close.y + slots.close.height * 0.5,
    }
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = close_point.x,
            y = close_point.y,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    testing.expect(t, !state^.exercise_header.visible)
    testing.expect_value(t, state^.exercise_header.count, 0)
    testing.expect(t, !state^.ui_runtime.input.press_owner.active)
    close_release := uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = close_point.x,
            y = close_point.y,
        },
    })
    testing.expect(t, !close_release.exercise_header.visible)
    eye_point: geometry.Vector2 = {
        close_release.slots.eye.x + close_release.slots.eye.width * 0.5,
        close_release.slots.eye.y + close_release.slots.eye.height * 0.5,
    }
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = eye_point.x,
            y = eye_point.y,
        },
        mouse_pressed = {.Left},
        mouse_down = {.Left},
    })
    testing.expect(t, state^.ui_runtime.playback.controls_hidden)
}

// Verify eye toggling hides and restores the retained prompt and disclosure state.
exercise_header_eye_toggle_preserves_prompt :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State, text_length: int) {
    prepared := uianimation.prepare_animation_controls(state, {})
    testing.expect(t, prepared.exercise_header.visible)
    eye_point: geometry.Vector2 = {
        prepared.slots.eye.x + prepared.slots.eye.width * 0.5,
        prepared.slots.eye.y + prepared.slots.eye.height * 0.5,
    }

    prepared = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = eye_point.x,
            y = eye_point.y,
        },
        mouse_pressed = {.Left},
    })
    testing.expect(t, state^.ui_runtime.playback.controls_hidden)
    testing.expect(t, state^.exercise_header.visible)
    testing.expect_value(t, state^.exercise_header.count, text_length)
    testing.expect(t, !prepared.exercise_header.visible)

    exercise_header_hidden_pointer_routes_to_world(t, state)
    prepared = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !prepared.exercise_header.visible)
    _ = uianimation.prepare_animation_controls(state, {
        mouse_position = {
            x = eye_point.x,
            y = eye_point.y,
        },
        mouse_pressed = {.Left},
    })
    testing.expect(t, !state^.ui_runtime.playback.controls_hidden)
    testing.expect(t, state^.exercise_header.visible)
    prepared = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, prepared.exercise_header.visible)
}

// Verify a hidden header yields pointer routing to the underlying world.
exercise_header_hidden_pointer_routes_to_world :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State) {
    slots := uianimation.exercise_header_layout_slots(
        geometry.Rectangle(state^.ui_runtime.layout.ui_regions.world_rect))
    close_point: geometry.Vector2 = {
        slots.close.x + slots.close.width * 0.5,
        slots.close.y + slots.close.height * 0.5,
    }
    hit_id, hit := uianimation.animation_control_hit_test(
        state^.ui_runtime.layout.ui_regions.world_rect, .Idle, close_point, {
            hidden = true,
            exercise_header_visible = true,
        })
    testing.expect(t, !hit)
    testing.expect_value(t, hit_id, 0)
    body_point: geometry.Vector2 = {
        slots.text.x + slots.text.width * 0.5,
        slots.text.y + slots.text.height * 0.5,
    }
    target := ui_world_hover_target(&state^.ui_runtime, body_point, .Recording, {
        exercise_header_visible = true,
    })
    testing.expect_value(t, target.kind, viewmodel.Ui_Interaction_Target_Kind.World)
}

// Exact-fit text stays collapsed; the first wrapped row exposes disclosure.
@(test)
exercise_header_disclosure_uses_measured_overflow :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    baseline := uianimation.exercise_header_layout(world, "x", false)
    maximum := int(baseline.slots.text.width /
        theme.ui_scaled_metric(theme.TEXT_WRAP_ADVANCE, 100))
    text: [512]u8
    for index in 0..<maximum+1 {
        text[index] = 'x'
    }
    exact := uianimation.exercise_header_layout(world, string(text[:maximum]), false)
    overflow := uianimation.exercise_header_layout(world, string(text[:maximum+1]), false)
    testing.expect(t, !exact.overflow)
    testing.expect_value(t, exact.preview_rows, 1)
    testing.expect(t, overflow.overflow)
    testing.expect_value(t, overflow.preview_rows, 2)
    testing.expect(t, overflow.slots.disclosure.width > 0)
    testing.expect(t, overflow.preview_length < maximum+1)
}

// Expanded geometry stays within one third of compact boards and clamps scroll.
@(test)
exercise_header_expansion_caps_height_and_clamps_scroll :: proc(t: ^testing.T) {
    world: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 320,
        height = 240,
    }
    text: [512]u8
    for index in 0..<256 {
        text[index] = 'x'
    }
    layout := uianimation.exercise_header_layout(
        world, string(text[:256]), true, 100, 175)
    testing.expect(t, layout.expanded && layout.overflow)
    testing.expect(t, layout.slots.panel.height <= world.height/3)
    testing.expect(t, layout.content_height > layout.slots.scroll.height)
    owner: viewmodel.Ui_Press_Owner_State
    result := uiwidgets.scroll_container_update({
        id = uianimation.EXERCISE_HEADER_SCROLLBAR_ID,
        rect = layout.slots.scroll,
        scroll_y_in = 100000,
        content_height = layout.content_height,
        interaction_space_rect = layout.slots.scroll,
        wheel_step = 20,
        control_size_percent = 100,
        press_owner = &owner,
    })
    testing.expect_value(t, result.scroll_y_out, result.maximum)
}

// Semantic disclosure and close commands control the header and expose its text.
@(test)
exercise_header_keyboard_and_accessibility_actions :: proc(t: ^testing.T) {
    state := make_shell_test_state(t)
    defer destroy_shell_test_state(state)
    state^.ui_runtime.layout.ui_regions.world_rect = {
        x = 0,
        y = 0,
        width = 640,
        height = 480,
    }
    source_text: string = "Construct an equilateral triangle on a given finite straight line, then verify the construction by comparing all three side lengths."
    source := transmute([]u8)source_text
    testing.expect(t, exerciseheader.show(&state^.exercise_header, source))
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(focus)
    state^.ui_runtime.semantic_focus = focus
    exercise_header_publish_controls(t, state, focus)
    disclosure := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.EXERCISE_HEADER_DISCLOSURE_BUTTON_ID)
    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = disclosure,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, state^.exercise_header.expanded)
    focus^.command_count = 0
    exercise_header_publish_controls(t, state, focus)
    exercise_header_accessible_prompt_has_scroll(t, focus, source)
    close := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.EXERCISE_HEADER_CLOSE_BUTTON_ID)
    testing.expect(t, uisemantics.semantic_append_command(focus, {
        target = close,
        kind = .Activate,
    }))
    testing.expect(t, uisemantics.semantic_begin(focus))
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect(t, !state^.exercise_header.visible)
}

// Re-publish one header semantic tree after a display-side action.
exercise_header_publish_controls :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    focus: ^viewmodel.Ui_Semantic_Focus_State) {
    testing.expect_value(t, uisemantics.semantic_begin(focus), true)
    _ = uianimation.prepare_animation_controls(state, {})
    testing.expect_value(t, uisemantics.semantic_publish(focus),
        viewmodel.Ui_Semantic_Status.Ok)
}

// The accessible prompt retains the full UTF-8 value and current scroll action.
exercise_header_accessible_prompt_has_scroll :: proc(
    t: ^testing.T, focus: ^viewmodel.Ui_Semantic_Focus_State, source: []u8) {
    id := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.EXERCISE_HEADER_PROMPT_ID)
    snapshot := uisemantics.semantic_snapshot(focus)
    index := uisemantics.semantic_node_index(snapshot, id)
    testing.expect(t, index >= 0)
    node := snapshot^.nodes[index]
    testing.expect(t, .Scroll in node.actions)
    testing.expect_value(t, uisemantics.semantic_node_text(
        snapshot, node.value_offset, node.value_length), string(source))
    disclosure := uisemantics.semantic_control_id(
        .Animation_Control, uianimation.EXERCISE_HEADER_DISCLOSURE_BUTTON_ID)
    disclosure_index := uisemantics.semantic_node_index(snapshot, disclosure)
    testing.expect(t, disclosure_index >= 0)
    testing.expect(t, .Expanded in snapshot^.nodes[disclosure_index].states)
}

// Return the oriented edge area used to test encoded triangle coverage.
animation_controls_triangle_edge :: proc(
    first, second, point: geometry.Vector2) -> f32 {
    return (second.x - first.x) * (point.y - first.y) -
        (second.y - first.y) * (point.x - first.x)
}

// Sample encoded triangles to reject alpha overdraw, missing interiors, and square corners.
animation_controls_expect_uniform_coverage :: proc(
    t: ^testing.T, vertices: []native.Draw_Vertex, indices: []u32,
    rectangle: geometry.Rectangle) {
    for y in 0..<30 {
        for x in 0..<30 {
            point: geometry.Vector2 = {
                rectangle.x + f32(x) + 0.37,
                rectangle.y + f32(y) + 0.61,
            }
            coverage := 0
            for index := 0; index < len(indices); index += 3 {
                first := vertices[indices[index]].position
                second := vertices[indices[index + 1]].position
                third := vertices[indices[index + 2]].position
                if animation_controls_triangle_edge(first, second, point) > 0 &&
                    animation_controls_triangle_edge(second, third, point) > 0 &&
                    animation_controls_triangle_edge(third, first, point) > 0 {
                    coverage += 1
                }
            }
            testing.expect(t, coverage <= 1)
            if x >= 7 && x < 23 || y >= 7 && y < 23 {
                testing.expect_value(t, coverage, 1)
            }
            if (x == 0 || x == 29) && (y == 0 || y == 29) {
                testing.expect_value(t, coverage, 0)
            }
        }
    }
}
