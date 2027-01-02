package ui

import input "../input"
import geometry "../../core/geometry"
import uuid "core:encoding/uuid"
import testing "core:testing"
import storage "../../core/storage"
import viewmodel "model"
import uisemantics "semantics"
import uiwidgets "widgets"
import accessibility "../../accessibility"

// Populate both reusable slots with widened facts and deterministic qualified IDs.
semantic_test_publish_scaled :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State) {
    testing.expect(t, uisemantics.semantic_begin(state))
    for index in 0..<2048 {
        node := semantic_test_node(semantic_test_id(.Animation_Tree, u64(index + 1)),
            {}, .Accordion_Content, u32(index + 70000))
        node.level = 70000
        node.position_in_set = 70000
        node.set_size = 80000
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = node,
            label = "Reusable semantic node",
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t, uisemantics.semantic_publish(state),
        viewmodel.Ui_Semantic_Status.Ok)
}

// Unchanged publication retains logical generation and warmed owner pressure.
@(test)
semantic_scaled_publication_reuses_storage_and_indexed_work :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Semantic_Focus_State
    defer viewmodel.ui_semantic_focus_destroy(&state)
    semantic_test_publish_scaled(t, &state)
    semantic_test_publish_scaled(t, &state)
    generation := uisemantics.semantic_snapshot(&state).generation
    before := storage.tlsf_owner_diagnostics(&state.snapshots[0].allocator)
    for _ in 0..<1000 {
        semantic_test_publish_scaled(t, &state)
    }
    after := storage.tlsf_owner_diagnostics(&state.snapshots[0].allocator)
    snapshot := uisemantics.semantic_snapshot(&state)
    testing.expect_value(t, snapshot.generation, generation)
    testing.expect_value(t, snapshot.nodes[2047].level, u32(70000))
    testing.expect_value(t, snapshot.nodes[2047].traversal_order, u32(72047))
    testing.expect(t, snapshot.lookup_probes < u64(snapshot.node_count * 20))
    testing.expect_value(t, after.retained_bytes, before.retained_bytes)
    testing.expect_value(t, after.live_allocation_count, before.live_allocation_count)
}

// Rejected cyclic hierarchy keeps the committed publication and focus alive.
@(test)
semantic_parent_cycles_reject_without_replacing_snapshot :: proc(t: ^testing.T) {
    state: viewmodel.Ui_Semantic_Focus_State
    defer viewmodel.ui_semantic_focus_destroy(&state)
    semantic_test_publish_scaled(t, &state)
    accepted := uisemantics.semantic_snapshot(&state)
    testing.expect(t, uisemantics.semantic_begin(&state))
    first := semantic_test_id(.Animation_Tree, 1)
    second := semantic_test_id(.Animation_Tree, 2)
    testing.expect_value(t, uisemantics.semantic_register_node(&state, {
        node = semantic_test_node(first, second),
        label = "first",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(&state, {
        node = semantic_test_node(second, first, .Accordion_Content, 1),
        label = "second",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(&state),
        viewmodel.Ui_Semantic_Status.Missing_Parent)
    testing.expect_value(t, uisemantics.semantic_snapshot(&state), accepted)
}

// semantic_test_id constructs one static domain-qualified test identity.
semantic_test_id :: proc(
    domain: viewmodel.Ui_Node_Domain, local_id: u64,
    generation: u64 = 0) -> viewmodel.Ui_Node_Id {
    return {
        domain = domain,
        local_id = local_id,
        generation = generation,
    }
}

// semantic_test_node constructs one visible and enabled focus candidate.
semantic_test_node :: proc(
    id: viewmodel.Ui_Node_Id, parent: viewmodel.Ui_Node_Id = {},
    region: viewmodel.Ui_Focus_Region = .Accordion_Content,
    order: u32 = 0) -> viewmodel.Ui_Semantic_Node {
    return {
        id = id,
        parent = parent,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Activate},
        region = region,
        traversal_order = order,
    }
}

// Build one test focus target with identical visible, hit, and clip bounds.
semantic_hover_test_node :: proc(
    id: viewmodel.Ui_Node_Id, bounds: geometry.Rectangle,
    role: viewmodel.Ui_Node_Role = .Button,
    region: viewmodel.Ui_Focus_Region = .Accordion_Content,
    order: u32 = 0) -> viewmodel.Ui_Semantic_Node {
    node := semantic_test_node(id, {}, region, order)
    node.role = role
    node.bounds = bounds
    node.clip_bounds = bounds
    return node
}

// Produce one eligible hover sample for synthetic semantic tests.
semantic_test_hover_input :: proc(
    target: viewmodel.Ui_Interaction_Target,
    position: geometry.Vector2) -> uisemantics.Semantic_Hover_Focus_Input {
    return {
        enabled = true,
        window_focused = true,
        pointer_moved = true,
        pointer_target = target,
        position = position,
    }
}

// Register and publish semantic nodes for one synthetic hover sample.
semantic_publish_hover_test_nodes :: proc(
    t: ^testing.T,
    state: ^viewmodel.Ui_Semantic_Focus_State,
    nodes: []viewmodel.Ui_Semantic_Node,
    labels: []string,
    hover: uisemantics.Semantic_Hover_Focus_Input) {
    testing.expect(t, uisemantics.semantic_begin(state))
    for node, index in nodes {
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = node,
            label = labels[index],
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t, uisemantics.semantic_publish(state, hover),
        viewmodel.Ui_Semantic_Status.Ok)
}

// Pointer focus is opt-in, focus-only, and does not change an input's caret.
@(test)
semantic_hover_focus_is_opt_in_and_preserves_input_caret :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    input_id := semantic_test_id(.Library_Control, 10)
    input_node := semantic_hover_test_node(input_id, {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Input, .Accordion_Content, 1)
    input_node.text_cursor_byte = 7
    input_node.text_anchor_byte = 3
    input_node.text_present = true
    button_node := semantic_hover_test_node(semantic_test_id(.Settings_Control, 11), {
        x = 70,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 2)
    nodes: [2]viewmodel.Ui_Semantic_Node = {
        input_node,
        button_node,
    }
    labels: [2]string = {
        "Search",
        "Other control",
    }
    target := viewmodel.ui_interaction_target(.Panel_Content, .Accordion)
    point: geometry.Vector2 = {20, 15}
    hover := semantic_test_hover_input(target, point)
    hover.enabled = false

    semantic_publish_hover_test_nodes(t, state, nodes[:], labels[:], hover)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})

    hover.enabled = true
    semantic_publish_hover_test_nodes(t, state, nodes[:], labels[:], hover)
    testing.expect_value(t, state^.logical_focus, input_id)
    testing.expect_value(t, state^.focus_origin, viewmodel.Ui_Focus_Origin.Pointer)
    snapshot := uisemantics.semantic_snapshot(state)
    testing.expect_value(t, snapshot^.nodes[0].text_cursor_byte, u32(7))
    testing.expect_value(t, snapshot^.nodes[0].text_anchor_byte, u32(3))
    testing.expect_value(t, state^.command_count, 0)
    runtime: viewmodel.Euclid_Ui_Runtime_State = {
        semantic_focus = state,
    }
    ui_apply_semantic_focus(&runtime, {
        window_focused = true,
    }, false)
    testing.expect_value(t, runtime.input.interaction_frame.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Input_Box)
    testing.expect_value(t, runtime.input.interaction_frame.logical_focus.id, 10)
}

// Stationary pointer frames preserve keyboard traversal until the pointer moves.
@(test)
semantic_hover_focus_waits_for_pointer_motion_after_keyboard_focus :: proc(
    t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    input_id := semantic_test_id(.Library_Control, 10)
    button_id := semantic_test_id(.Settings_Control, 11)
    input_node := semantic_hover_test_node(input_id, {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Input, .Accordion_Content, 1)
    button_node := semantic_hover_test_node(button_id, {
        x = 70,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 2)
    nodes: [2]viewmodel.Ui_Semantic_Node = {
        input_node,
        button_node,
    }
    labels: [2]string = {
        "Search",
        "Other control",
    }
    target := viewmodel.ui_interaction_target(.Panel_Content, .Accordion)
    hover := semantic_test_hover_input(target, {20, 15})
    hover.pointer_moved = false
    state^.logical_focus = button_id
    state^.focus_origin = .Keyboard
    semantic_publish_hover_test_nodes(t, state, nodes[:], labels[:], hover)
    testing.expect_value(t, state^.logical_focus, button_id)
    testing.expect_value(t, state^.focus_origin, viewmodel.Ui_Focus_Origin.Keyboard)

    hover.pointer_moved = true
    semantic_publish_hover_test_nodes(t, state, nodes[:], labels[:], hover)
    testing.expect_value(t, state^.logical_focus, input_id)
    testing.expect_value(t, state^.focus_origin, viewmodel.Ui_Focus_Origin.Pointer)
}

// Disabled, hidden, and clipped semantic targets never receive pointer focus.
@(test)
semantic_hover_focus_rejects_disabled_hidden_and_clipped_targets :: proc(
    t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    target := viewmodel.ui_interaction_target(.Panel_Content, .Accordion)
    enabled_id := semantic_test_id(.Library_Control, 20)
    disabled_id := semantic_test_id(.Library_Control, 21)
    enabled := semantic_hover_test_node(enabled_id, {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 1)
    disabled := semantic_hover_test_node(disabled_id, {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 2)
    disabled.states -= {.Enabled}
    hover := semantic_test_hover_input(target, {20, 15})
    nodes: [2]viewmodel.Ui_Semantic_Node = {
        enabled,
        disabled,
    }
    labels: [2]string = {
        "Underlying control",
        "Disabled topmost control",
    }
    semantic_publish_hover_test_nodes(t, state, nodes[:], labels[:], hover)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})

    clipped := semantic_hover_test_node(semantic_test_id(.Library_Control, 22), {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 3)
    clipped.clip_bounds = {
        x = 0,
        y = 0,
        width = 5,
        height = 5,
    }
    semantic_publish_hover_test_nodes(t, state, []viewmodel.Ui_Semantic_Node{clipped},
        []string{"Clipped control"}, hover)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})

    hidden := semantic_hover_test_node(semantic_test_id(.Library_Control, 23), {
        x = 10,
        y = 10,
        width = 50,
        height = 20,
    }, .Button, .Accordion_Content, 4)
    hidden.states -= {.Visible}
    semantic_publish_hover_test_nodes(t, state, []viewmodel.Ui_Semantic_Node{hidden},
        []string{"Hidden control"}, hover)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})
}

// Pointer focus respects capture, modal ownership, window focus, and splitter priority.
@(test)
semantic_hover_focus_respects_owner_guards_and_splitter_target :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    id := semantic_test_id(.Application, 6201)
    splitter := semantic_hover_test_node(id, {
        x = 10,
        y = 10,
        width = 8,
        height = 100,
    }, .Slider, .Pane_Layout, 0)
    target := viewmodel.ui_interaction_target(.Splitter, .None, 6201)

    for guard in 0..<4 {
        testing.expect(t, uisemantics.semantic_begin(state))
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = splitter,
            label = "Resize panes",
        }), viewmodel.Ui_Semantic_Status.Ok)
        hover: uisemantics.Semantic_Hover_Focus_Input = {
            enabled = true,
            window_focused = true,
            pointer_moved = true,
            pointer_target = target,
            position = {12, 20},
        }
        switch guard {
        case 0:
            hover.window_focused = false
        case 1:
            hover.pointer_captured = true
        case 2:
            hover.modal_routing = true
        case 3:
            hover.enabled = false
        }
        testing.expect_value(t, uisemantics.semantic_publish(state, hover),
            viewmodel.Ui_Semantic_Status.Ok)
        testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})
    }

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = splitter,
        label = "Resize panes",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(state, {
        enabled = true,
        window_focused = true,
        pointer_moved = true,
        pointer_target = target,
        position = {12, 20},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, id)
    testing.expect_value(t, state^.focus_origin, viewmodel.Ui_Focus_Origin.Pointer)
}

// A tree action wins over its row, while motion over the row focuses the item itself.
@(test)
semantic_hover_focus_targets_tree_items_and_actions :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    item_id := semantic_test_id(.Animation_Tree, 30)
    action_id := semantic_test_id(.Library_Action, 31)
    item := semantic_hover_test_node(item_id, {
        x = 10,
        y = 10,
        width = 100,
        height = 24,
    }, .Tree_Item, .Accordion_Content, 1)
    item.actions = {.Focus, .Select, .Expand}
    action := semantic_hover_test_node(action_id, {
        x = 82,
        y = 10,
        width = 24,
        height = 24,
    }, .Button, .Accordion_Content, 2)
    target := viewmodel.ui_interaction_target(.Panel_Content, .Accordion)

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = item,
        label = "Collection",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = action,
        label = "Actions for Collection",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(state, {
        enabled = true,
        window_focused = true,
        pointer_moved = true,
        pointer_target = target,
        position = {90, 20},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, action_id)
    testing.expect_value(t, state^.command_count, 0)

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = item,
        label = "Collection",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = action,
        label = "Actions for Collection",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(state, {
        enabled = true,
        window_focused = true,
        pointer_moved = true,
        pointer_target = target,
        position = {30, 20},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, item_id)
    testing.expect_value(t, state^.command_count, 0)
}

// Verify complete domain, UUID, and generation identity prevents aliases.
@(test)
semantic_identity_is_domain_and_generation_qualified :: proc(t: ^testing.T) {
    stable_id, read_error := uuid.read("11111111-1111-4111-8111-111111111111")
    testing.expect(t, read_error == nil)
    base: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        stable_id = stable_id,
        generation = 1,
    }
    other_domain := base
    other_domain.domain = .Presentation
    other_generation := base
    other_generation.generation = 2

    testing.expect(t, base != other_domain)
    testing.expect(t, base != other_generation)
    testing.expect(t, base == base)
}

// Verify registration owns UTF-8 and committed publication survives source mutation.
@(test)
semantic_registration_owns_utf8_and_publishes_atomically :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    label: [6]u8 = {'R', 'e', 's', 'u', 'm', 'e'}
    testing.expect(t, uisemantics.semantic_begin(state))
    status := uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Animation_Control, 1)),
        label = string(label[:]),
        value = "Ready",
    })
    label[0] = 'X'

    testing.expect_value(t, status, viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    snapshot := uisemantics.semantic_snapshot(state)
    node := snapshot^.nodes[0]
    testing.expect_value(t,
        uisemantics.semantic_node_text(snapshot, node.label_offset, node.label_length),
        "Resume")
    testing.expect_value(t,
        uisemantics.semantic_node_text(snapshot, node.value_offset, node.value_length),
        "Ready")
    testing.expect_value(t, snapshot^.generation, u64(1))
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})
}

// Verify duplicate identity rejects the whole staging tree and retains the commit.
@(test)
semantic_duplicate_rejects_publication :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    id := semantic_test_id(.Settings_Control, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state,
        {
            node = semantic_test_node(id),
            label = "First",
        }),
        viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    committed := state^.committed_index

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state,
        {
            node = semantic_test_node(id),
            label = "First",
        }),
        viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state,
        {
            node = semantic_test_node(id),
            label = "Duplicate",
        }),
        viewmodel.Ui_Semantic_Status.Duplicate_Id)
    testing.expect_value(t, uisemantics.semantic_publish(state),
        viewmodel.Ui_Semantic_Status.Duplicate_Id)
    testing.expect_value(t, state^.committed_index, committed)
    testing.expect_value(t, uisemantics.semantic_snapshot(state)^.node_count, 1)
}

// Verify missing parents and colliding focus order reject complete publication.
@(test)
semantic_validation_rejects_invalid_relations :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    missing := semantic_test_id(.Accordion, 9)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Library_Control, 1), missing),
        label = "Search",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(state),
        viewmodel.Ui_Semantic_Status.Missing_Parent)

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Settings_Control, 1), {},
            .Accordion_Content, 4),
        label = "First",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Settings_Control, 2), {},
            .Accordion_Content, 4),
        label = "Second",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_publish(state),
        viewmodel.Ui_Semantic_Status.Traversal_Collision)
}

// Verify malformed UTF-8 and text overflow leave node and text counts unchanged.
@(test)
semantic_registration_rejects_text_atomically :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    invalid: [1]u8 = {0xff}
    testing.expect(t, uisemantics.semantic_begin(state))
    staging := uisemantics.semantic_staging_snapshot(state)
    staging^.text_count = int(max(u32)) - 1
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Gif_Control, 1)),
        label = "Too long",
    }), viewmodel.Ui_Semantic_Status.Text_Capacity)
    testing.expect_value(t, staging^.node_count, 0)
    testing.expect_value(t, staging^.text_count, int(max(u32)) - 1)

    testing.expect(t, uisemantics.semantic_begin(state))
    staging = uisemantics.semantic_staging_snapshot(state)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Gif_Control, 2)),
        label = string(invalid[:]),
    }), viewmodel.Ui_Semantic_Status.Invalid_Utf8)
    testing.expect_value(t, staging^.node_count, 0)
    testing.expect_value(t, staging^.text_count, 0)
}

// Verify actual-sized snapshots grow beyond the former fixed node capacity.
@(test)
semantic_registration_enforces_node_capacity :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    testing.expect(t, uisemantics.semantic_begin(state))
    count := 2048
    for index in 0..<count {
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = semantic_test_node(semantic_test_id(.Application, u64(index + 1)),
                {}, .Animation_Overlay, u32(index)),
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_snapshot(state)^.node_count, count)
    testing.expect_value(t, state^.diagnostics.node_high_water, count)

    testing.expect(t, uisemantics.semantic_begin(state))
    staging := uisemantics.semantic_staging_snapshot(state)
    staging^.node_count = max(int)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Application, 9999)),
        label = "Overflow",
    }), viewmodel.Ui_Semantic_Status.Node_Capacity)
    testing.expect_value(t, staging^.node_count, max(int))
    testing.expect_value(t, staging^.text_count, 0)
}

// Verify the complete owned-text capacity is accepted and tracked as a high water.
@(test)
semantic_registration_accepts_maximum_text_capacity :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    half := 70000
    text := make([]u8, half, context.allocator)
    defer delete(text, context.allocator)
    for &byte in text {
        byte = 'a'
    }
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Application, 1), {},
            .Animation_Overlay, 0),
        label = string(text),
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(semantic_test_id(.Application, 2), {},
            .Animation_Overlay, 1),
        label = string(text),
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_snapshot(state)^.text_count, half * 2)
    testing.expect_value(t, state^.diagnostics.text_high_water, half * 2)
}

// Publish an ordered set of enabled controls for focus-repair tests.
semantic_test_publish_controls :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State,
    ids: []viewmodel.Ui_Node_Id) {
    testing.expect(t, uisemantics.semantic_begin(state))
    for id, index in ids {
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = semantic_test_node(id, {}, .Accordion_Content, u32(index)),
            label = "Control",
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
}

// Verify retired and disabled focus repairs by prior region order, then clears on empty.
@(test)
semantic_focus_repairs_deterministically :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    first := semantic_test_id(.Settings_Control, 1)
    middle := semantic_test_id(.Settings_Control, 2)
    last := semantic_test_id(.Settings_Control, 3)
    ids: [3]viewmodel.Ui_Node_Id = {first, middle, last}
    semantic_test_publish_controls(t, state, ids[:])
    state^.logical_focus = middle
    state^.focus_origin = .Keyboard

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(first, {}, .Accordion_Content, 0),
        label = "First",
    }), viewmodel.Ui_Semantic_Status.Ok)
    disabled_middle := semantic_test_node(middle, {}, .Accordion_Content, 1)
    disabled_middle.states -= {.Enabled}
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = disabled_middle,
        label = "Disabled",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(last, {}, .Accordion_Content, 2),
        label = "Last",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, last)
    testing.expect_value(t, state^.focus_origin, viewmodel.Ui_Focus_Origin.Keyboard)

    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})
}

// Verify a retired focused child repairs to its nearest sibling before its parent.
@(test)
semantic_focus_repairs_within_composite_first :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    parent := semantic_test_id(.Animation_Tree, 1)
    first := semantic_test_id(.Animation_Tree, 2)
    middle := semantic_test_id(.Animation_Tree, 3)
    last := semantic_test_id(.Animation_Tree, 4)
    testing.expect(t, uisemantics.semantic_begin(state))
    ids: [4]viewmodel.Ui_Node_Id = {parent, first, middle, last}
    for id, index in ids {
        node_parent := index == 0 ? viewmodel.Ui_Node_Id{} : parent
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = semantic_test_node(id, node_parent, .Accordion_Content,
                u32(index)),
            label = "Tree node",
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = middle

    testing.expect(t, uisemantics.semantic_begin(state))
    remaining: [3]viewmodel.Ui_Node_Id = {parent, first, last}
    orders: [3]u32 = {0, 1, 3}
    for id, index in remaining {
        node_parent := index == 0 ? viewmodel.Ui_Node_Id{} : parent
        testing.expect_value(t, uisemantics.semantic_register_node(state, {
            node = semantic_test_node(id, node_parent, .Accordion_Content,
                orders[index]),
            label = "Tree node",
        }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, state^.logical_focus, last)
}

// Verify global traversal follows explicit region order, reverses, and wraps.
@(test)
semantic_keyboard_traversal_is_ordered_and_bounded :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    first := semantic_test_id(.Animation_Control, 1)
    second := semantic_test_id(.Accordion, 1)
    third := semantic_test_id(.Settings_Control, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    nodes: [3]viewmodel.Ui_Semantic_Node = {
        semantic_test_node(third, {}, .Accordion_Content, 0),
        semantic_test_node(first, {}, .Animation_Overlay, 4),
        semantic_test_node(second, {}, .Accordion_Headers, 2),
    }
    for node in nodes {
        testing.expect_value(t, uisemantics.semantic_register_node(state,
            {
                node = node,
                label = "Control",
            }), viewmodel.Ui_Semantic_Status.Ok)
    }
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, claims.claimed[0])
    testing.expect_value(t, state^.logical_focus, first)
    _ = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect_value(t, state^.logical_focus, second)
    events[0].modifiers = {.Shift}
    _ = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect_value(t, state^.logical_focus, first)
    _ = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect_value(t, state^.logical_focus, third)
}

// Verify tree descendants anchor traversal at their containing global stop.
@(test)
semantic_keyboard_traversal_uses_composite_anchor :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    tree := semantic_test_id(.Animation_Tree, 1)
    item := semantic_test_id(.Animation_Tree, 2)
    after := semantic_test_id(.Settings_Control, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(tree, {}, .Accordion_Content, 1),
        label = "Animations",
    }), viewmodel.Ui_Semantic_Status.Ok)
    item_node := semantic_test_node(item, tree, .Accordion_Content, 1)
    item_node.states -= {.Tab_Stop}
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = item_node,
        label = "Item",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(after, {}, .Accordion_Content, 2),
        label = "After",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = item
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
        },
    }

    _ = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect_value(t, state^.logical_focus, after)
}

// Verify Terminal keeps plain Tab while Ctrl+Tab escapes without an action leak.
@(test)
semantic_terminal_escape_preserves_plain_tab :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    terminal := semantic_test_id(.Terminal, 1)
    after := semantic_test_id(.Accordion, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    terminal_node := semantic_test_node(terminal, {}, .Presentation, 1)
    terminal_node.role = .Terminal
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = terminal_node,
        label = "Terminal",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(after, {}, .Animation_Overlay, 1),
        label = "After",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = terminal
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, !claims.claimed[0])
    testing.expect_value(t, state^.logical_focus, terminal)
    events[0].modifiers = {.Control}
    claims = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, claims.claimed[0])
    testing.expect_value(t, state^.logical_focus, after)
}

// Verify role commands claim one event and remain addressed to current focus.
@(test)
semantic_keyboard_routes_role_commands :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    slider := semantic_test_id(.Settings_Control, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    node := semantic_test_node(slider)
    node.role = .Slider
    node.actions = {.Focus, .Increment, .Decrement, .Set_To_Bound}
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = node,
        label = "Maximum particles",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = slider
    events: [2]input.Input_Event = {
        {
            kind = .Repeat,
            key = .Right,
        },
        {
            kind = .Press,
            key = .Page_Down,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, claims.claimed[0] && claims.claimed[1])
    testing.expect_value(t, state^.command_count, 2)
    testing.expect_value(t, state^.commands[0].kind,
        viewmodel.Ui_Focus_Command_Kind.Increment)
    testing.expect_value(t, state^.commands[1].kind,
        viewmodel.Ui_Focus_Command_Kind.Page_Step)
    testing.expect_value(t, state^.commands[1].amount, i32(-1))
    testing.expect_value(t, state^.commands[1].target, slider)
}

// Verify tree keyboard use reveals roving focus after pointer entry.
@(test)
semantic_tree_keyboard_entry_reveals_focus_origin :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    tree := semantic_test_id(.Animation_Tree, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    node := semantic_test_node(tree)
    node.role = .Tree
    node.actions = {.Focus, .Select, .Expand, .Collapse, .Scroll}
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = node,
        label = "Library",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = tree
    state^.focus_origin = .Pointer
    events: [2]input.Input_Event = {
        {
            kind = .Press,
            key = .Down,
        },
        {
            kind = .Press,
            key = .Down,
            modifiers = {.Alt},
        },
    }
    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
        window_focused = true,
    })
    testing.expect(t, claims.claimed[0] && claims.claimed[1])
    testing.expect_value(t, state^.focus_origin,
        viewmodel.Ui_Focus_Origin.Keyboard)
    testing.expect_value(t, state^.command_count, 2)
    testing.expect_value(t, state^.commands[0].kind,
        viewmodel.Ui_Focus_Command_Kind.Tree_Next)
    testing.expect_value(t, state^.commands[1].kind,
        viewmodel.Ui_Focus_Command_Kind.Tree_Move_Down)
}

// Verify absent semantic stops never intercept ordinary or legacy Terminal Tab.
@(test)
semantic_keyboard_leaves_tab_unclaimed_without_target :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, !claims.claimed[0])
    claims = uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    }, true)
    testing.expect(t, !claims.claimed[0])
}

// Verify Terminal ownership suppresses commands addressed to stale control focus.
@(test)
semantic_terminal_ownership_suppresses_control_commands :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Accordion, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(button),
        label = "Library",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = button
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Enter,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    }, true)
    testing.expect(t, !claims.claimed[0])
    testing.expect_value(t, state^.command_count, 0)
}

// Verify publication marks only effective keyboard-origin focus as visible.
@(test)
semantic_publication_marks_keyboard_focus_visible :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Animation_Control, 1)
    state^.logical_focus = button
    state^.focus_origin = .Keyboard
    state^.window_focused = true
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = button,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Activate},
        region = .Animation_Overlay,
        label = "Restart animation",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t,
        .Focus_Visible in uisemantics.semantic_snapshot(state)^.nodes[0].states)

    state^.focus_origin = .Pointer
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = button,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Activate},
        region = .Animation_Overlay,
        label = "Restart animation",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t,
        .Focus_Visible not_in uisemantics.semantic_snapshot(state)^.nodes[0].states)
}

// Verify native-style focus and activation converge through current semantic facts.
@(test)
semantic_external_button_actions_validate_and_coalesce :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Animation_Control, 2101)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = button,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Activate},
        region = .Animation_Overlay,
        label = "Restart animation",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t, uisemantics.semantic_apply_external_action(state, button, .Focus))
    testing.expect_value(t, state.logical_focus, button)
    testing.expect(t,
        uisemantics.semantic_apply_external_action(state, button, .Activate))
    testing.expect(t,
        uisemantics.semantic_apply_external_action(state, button, .Activate))
    testing.expect(t, uisemantics.semantic_command_requested(state, button, .Activate))
    action := uiwidgets.button_resolve_action({
        semantics = {
            focus = state,
            id = button,
            states = {.Visible, .Enabled, .Focusable},
        },
        pointer_activated = true,
    })
    testing.expect(t, action.activated)
    testing.expect(t, .Pointer in action.sources && .Semantic in action.sources)
}

// Verify native focus commits immediately while ordinary owner consumption commits later.
@(test)
semantic_external_completion_tracks_exact_owner_tokens :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Animation_Control, 2101)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = button,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable},
        actions = {.Focus, .Activate},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    request: accessibility.Action_Request = {
        token = {
            session_generation = 1,
            value = 10,
        },
        target = {
            native_id = 2,
            publication_generation = 1,
        },
        kind = .Focus,
        completion = .Commit,
        deadline_ns = 100,
    }
    testing.expect_value(t, uisemantics.semantic_external_action_result(
        state, button, .Focus, 0, request), accessibility.Action_Outcome.Applied)
    request.token.value += 1
    request.kind = .Activate
    testing.expect_value(t, uisemantics.semantic_external_action_result(
        state, button, .Activate, 0, request), accessibility.Action_Outcome.Accepted)
    receipt: accessibility.Action_Receipt
    testing.expect(t, !uisemantics.semantic_accessibility_commit(state, &receipt))
    testing.expect(t, uisemantics.semantic_command_requested(state, button, .Activate))
    testing.expect(t, uisemantics.semantic_accessibility_commit(state, &receipt))
    testing.expect_value(t, receipt.token, request.token)
    testing.expect_value(t, receipt.outcome, accessibility.Action_Outcome.Applied)
    testing.expect(t, !uisemantics.semantic_accessibility_commit(state, &receipt))
    request.token.value += 1
    testing.expect_value(t, uisemantics.semantic_external_action_result(
        state, button, .Toggle, 0, request), accessibility.Action_Outcome.Rejected)
}

// Verify native ranged values retain their exact payload for the current owner.
@(test)
semantic_external_slider_value_retains_payload :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    slider := semantic_test_id(.Settings_Control, 6101)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = slider,
        role = .Slider,
        states = {.Visible, .Enabled, .Focusable, .Tab_Stop},
        actions = {.Focus, .Increment, .Decrement, .Set_Value},
        numeric_range = {
            minimum = 0,
            maximum = 100,
            current = 25,
            step = 1,
            orientation = .Horizontal,
            present = true,
        },
        label = "Maximum Dust particles",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t,
        uisemantics.semantic_apply_external_action(state, slider, .Set_Value, 42))
    testing.expect_value(t, state^.command_count, 1)
    testing.expect_value(t, state^.commands[0].numeric_value, f64(42))
}

// Verify disabled and stale external targets cannot focus or activate.
@(test)
semantic_external_button_actions_reject_invalid_targets :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Animation_Control, 2101)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_control(state, {
        id = button,
        role = .Button,
        states = {.Visible, .Focusable},
        actions = {.Focus, .Activate},
        label = "Restart animation",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect(t,
        !uisemantics.semantic_apply_external_action(state, button, .Focus))
    testing.expect(t,
        !uisemantics.semantic_apply_external_action(state, button, .Activate))
    stale := button
    stale.generation += 1
    testing.expect(t,
        !uisemantics.semantic_apply_external_action(state, stale, .Activate))
}

// Verify unsupported role actions remain available to later input consumers.
@(test)
semantic_keyboard_rejects_unadvertised_action :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    button := semantic_test_id(.Gif_Control, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    node := semantic_test_node(button)
    node.actions = {.Focus}
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = node,
        label = "Save",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = button
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Enter,
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, !claims.claimed[0])
    testing.expect_value(t, state^.command_count, 0)
}

// Verify Ctrl+Shift+Tab leaves Terminal in reverse global order.
@(test)
semantic_terminal_reverse_escape_wraps_backward :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    first := semantic_test_id(.Animation_Control, 1)
    terminal := semantic_test_id(.Terminal, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(first, {}, .Animation_Overlay, 1),
        label = "First",
    }), viewmodel.Ui_Semantic_Status.Ok)
    terminal_node := semantic_test_node(terminal, {}, .Presentation, 1)
    terminal_node.role = .Terminal
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = terminal_node,
        label = "Terminal",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = terminal
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
            modifiers = {.Control, .Shift},
        },
    }

    claims := uisemantics.semantic_route_keyboard(state, {
        events = events[:],
    })
    testing.expect(t, claims.claimed[0])
    testing.expect_value(t, state^.logical_focus, first)
}

// Verify semantic traversal updates transitional Terminal and accordion eligibility.
// Build the two-node semantic snapshot used by the surface-focus transition test.
semantic_traversal_test_state :: proc(
    t: ^testing.T) -> ^viewmodel.Ui_Semantic_Focus_State {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    settings := semantic_test_id(.Settings_Control, 1)
    terminal := semantic_test_id(.Terminal, 1)
    testing.expect(t, uisemantics.semantic_begin(state))
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = semantic_test_node(settings, {}, .Accordion_Content, 1),
        label = "Settings",
    }), viewmodel.Ui_Semantic_Status.Ok)
    terminal_node := semantic_test_node(terminal, {}, .Presentation, 1)
    terminal_node.role = .Terminal
    testing.expect_value(t, uisemantics.semantic_register_node(state, {
        node = terminal_node,
        label = "Terminal",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        uisemantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = terminal
    return state
}

// Seed transitional UI focus to match the semantic snapshot's Terminal focus.
semantic_traversal_test_runtime :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State) -> viewmodel.Euclid_Ui_Runtime_State {
    return viewmodel.Euclid_Ui_Runtime_State{
        semantic_focus = state,
        presentation = {
            visible = true,
        },
        input = {
            interaction = {
                logical_focus = {
                    kind = .Terminal,
                },
                terminal_effectively_focused = true,
            },
            interaction_frame = {
                terminal_focused = true,
            },
        },
    }
}

// Verify semantic traversal updates transitional Terminal and accordion eligibility.
@(test)
semantic_traversal_updates_surface_focus_same_frame :: proc(t: ^testing.T) {
    state := semantic_traversal_test_state(t)
    defer free(state, context.allocator)
    runtime := semantic_traversal_test_runtime(state)
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Tab,
            modifiers = {.Control},
        },
    }
    frame: input.Input_Frame = {
        events = events[:],
        window_focused = true,
    }

    _ = uisemantics.semantic_route_keyboard(state, frame, true)
    ui_apply_semantic_focus(&runtime, frame, true)
    testing.expect_value(t, runtime.input.interaction_frame.logical_focus.kind,
        viewmodel.Ui_Focus_Kind.Accordion)
    testing.expect(t, runtime.input.interaction_frame.accordion.keyboard)
    testing.expect(t, !runtime.input.interaction_frame.terminal_focused)
    testing.expect(t, runtime.input.interaction_frame.terminal_focus_changed)
}
