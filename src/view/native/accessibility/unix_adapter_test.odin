#+build linux

package native_accessibility

import storage "../../../core/storage"

import accesskit "../../../../libs/accesskit"
import portable "../../../accessibility"

import "core:testing"

Unix_Text_Action_Fixture :: struct {
    owner_id: u64,
    text_run_id: u64,
    ok: bool,
}

// Verify native translation builds and transfers one complete root and child update.
@(test)
unix_tree_update_builds_complete_static_tree :: proc(t: ^testing.T) {
    publication: portable.Static_Publication
    testing.expect_value(t,
        portable.publication_build(&publication, 800, 600, true),
        portable.Publication_Status.Ok)
    update := accesskit_tree_update(&publication)
    testing.expect(t, update != nil)
    if update != nil {
       accesskit.accesskit_tree_update_free(update)
    }
}

// Verify native translation accepts a complete mixed ordinary-control tree.
@(test)
unix_control_tree_update_builds_mixed_tree :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [3]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Button,
            bounds = {
                x0 = 10,
                y0 = 10,
                x1 = 50,
                y1 = 34,
            },
            label = "Restart animation",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
            focused = true,
        },
        {
            native_id = 3,
            role = .Checkbox,
            bounds = {
                x0 = 10,
                y0 = 40,
                x1 = 160,
                y1 = 64,
            },
            label = "Limit frame rate",
            actions = {.Focus, .Toggle},
            enabled = true,
            focusable = true,
            checked = true,
        },
        {
            native_id = 4,
            role = .Slider,
            bounds = {
                x0 = 10,
                y0 = 70,
                x1 = 180,
                y1 = 94,
            },
            label = "Maximum dust",
            value = "50000",
            actions = {.Focus, .Increment, .Decrement},
            range = {
                minimum = 0,
                maximum = 100000,
                current = 50000,
                step = 1000,
                vertical = false,
                present = true,
            },
            enabled = true,
            focusable = true,
        },
    }
    publication: portable.Control_Tree_Publication
    testing.expect_value(t, portable.control_tree_build(&publication, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        window_focused = true,
        controls = controls[:],
    }, &memory), portable.Publication_Status.Ok)
    update := accesskit_control_tree_update(&publication)
    testing.expect(t, update != nil)
    if update != nil {
       accesskit.accesskit_tree_update_free(update)
    }
}

// Verify native translation accepts nested Search and Tree records.
@(test)
unix_control_tree_update_builds_search_tree_hierarchy :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [4]portable.Control_Publication_Input = {
        {
            native_id = 2,
            role = .Search_Input,
            bounds = {
                x0 = 10,
                y0 = 10,
                x1 = 220,
                y1 = 40,
            },
            label = "Search animations",
            enabled = true,
            focusable = true,
        },
        {
            native_id = 3,
            role = .Tree,
            bounds = {
                x0 = 10,
                y0 = 48,
                x1 = 280,
                y1 = 400,
            },
            label = "Animation library",
            active_descendant_native_id = 5,
            enabled = true,
            focusable = true,
        },
        {
            native_id = 4,
            parent_native_id = 3,
            role = .Tree_Item,
            bounds = {
                x0 = 10,
                y0 = 48,
                x1 = 280,
                y1 = 72,
            },
            label = "Elements",
            enabled = true,
        },
        {
            native_id = 5,
            parent_native_id = 4,
            role = .Tree_Item,
            bounds = {
                x0 = 26,
                y0 = 72,
                x1 = 280,
                y1 = 96,
            },
            label = "Proposition I",
            enabled = true,
            selected = true,
        },
    }
    publication: portable.Control_Tree_Publication
    testing.expect_value(t, portable.control_tree_build(&publication, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), portable.Publication_Status.Ok)
    update := accesskit_control_tree_update(&publication)
    testing.expect(t, update != nil)
    if update != nil {
       accesskit.accesskit_tree_update_free(update)
    }
}

// unix_toggle_test_controls returns one button and checkbox fixture pair.
unix_toggle_test_controls :: proc(
    button_identity, checkbox_identity: portable.Qualified_Identity) ->
        [2]Adapter_Control_Input {
    return {
        {
            identity = button_identity,
            control = {
                role = .Button,
                bounds = {
                    x0 = 10,
                    y0 = 10,
                    x1 = 50,
                    y1 = 34,
                },
                label = "Restart animation",
                actions = {.Focus, .Activate},
                enabled = true,
                focusable = true,
            },
        },
        {
            identity = checkbox_identity,
            control = {
                role = .Checkbox,
                bounds = {
                    x0 = 10,
                    y0 = 40,
                    x1 = 160,
                    y1 = 64,
                },
                label = "Limit frame rate",
                actions = {.Focus, .Toggle},
                enabled = true,
                focusable = true,
            },
        },
    }
}

// Verify live controls route checkbox clicks into owner toggle actions.
@(test)
unix_control_publication_routes_toggle :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    button_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 1,
        local_id = 2101,
    }
    checkbox_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 6,
        local_id = 6202,
    }
    controls := unix_toggle_test_controls(button_identity, checkbox_identity)
    input: Adapter_Tree_Input = {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }
    testing.expect(t, unix_adapter_publish_controls(owner, input))
    defer unix_adapter_destroy(owner)
    checkbox_native_id := owner^.control_native_ids[1]
    request: portable.Queued_Action = {
        kind = u16(accesskit.Action.Click),
        target_native_id = checkbox_native_id,
        publication_generation = owner^.control_publication.current.generation,
    }
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Toggle)
    testing.expect_value(t, action.identity, checkbox_identity)
}

// Verify adapter staging resolves semantic hierarchy through monotonic native IDs.
@(test)
unix_control_publication_resolves_tree_hierarchy :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    tree_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 8,
        local_id = 1,
    }
    item_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 8,
        local_id = 2,
    }
    controls: [2]Adapter_Control_Input = {
        {
            identity = tree_identity,
            active_descendant_identity = item_identity,
            control = {
                role = .Tree,
                bounds = {
                    x0 = 10,
                    y0 = 10,
                    x1 = 280,
                    y1 = 400,
                },
                label = "Animation library",
                enabled = true,
                focusable = true,
            },
        },
        {
            identity = item_identity,
            parent_identity = tree_identity,
            control = {
                role = .Tree_Item,
                bounds = {
                    x0 = 10,
                    y0 = 10,
                    x1 = 280,
                    y1 = 34,
                },
                label = "Elements",
                enabled = true,
            },
        },
    }
    testing.expect(t, unix_adapter_publish_controls(owner, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }))
    defer unix_adapter_destroy(owner)
    publication := &owner^.control_publication.current
    testing.expect_value(t, publication.controls[1].parent_native_id,
        publication.controls[0].native_id)
    testing.expect_value(t, publication.controls[0].active_descendant_native_id,
        publication.controls[1].native_id)
}

// Verify removed controls retire IDs and reappearance allocates monotonically.
@(test)
unix_control_publication_reappearance_allocates_fresh_id :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    checkbox_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 6,
        local_id = 6202,
    }
    controls: [1]Adapter_Control_Input = {
        {
            identity = checkbox_identity,
            control = {
                role = .Checkbox,
                bounds = {
                    x0 = 10,
                    y0 = 40,
                    x1 = 160,
                    y1 = 64,
                },
                label = "Limit frame rate",
                actions = {.Focus, .Toggle},
                enabled = true,
                focusable = true,
            },
        },
    }
    input: Adapter_Tree_Input = {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }
    testing.expect(t, unix_adapter_publish_controls(owner, input))
    defer unix_adapter_destroy(owner)
    checkbox_native_id := owner^.control_native_ids[0]
    input.controls = controls[:0]
    testing.expect(t, unix_adapter_publish_controls(owner, input))
    _, found := portable.native_id_lookup(&owner^.native_ids, checkbox_native_id)
    testing.expect(t, !found)
    input.controls = controls[:]
    testing.expect(t, unix_adapter_publish_controls(owner, input))
    testing.expect(t, owner^.control_native_ids[0] > checkbox_native_id)
}

// Verify copied native numeric values are range-validated before owner delivery.
@(test)
unix_control_publication_routes_numeric_value :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 6,
        local_id = 6101,
    }
    controls: [1]Adapter_Control_Input = {
        {
            identity = identity,
            control = {
                role = .Slider,
                bounds = {
                    x0 = 10,
                    y0 = 10,
                    x1 = 180,
                    y1 = 34,
                },
                label = "Maximum Dust particles",
                actions = {.Focus, .Set_Value},
                range = {
                    minimum = 0,
                    maximum = 100,
                    current = 25,
                    step = 1,
                    vertical = false,
                    present = true,
                },
                enabled = true,
                focusable = true,
            },
        },
    }
    testing.expect(t, unix_adapter_publish_controls(owner, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }))
    defer unix_adapter_destroy(owner)
    request: portable.Queued_Action = {
        kind = u16(accesskit.Action.Set_Value),
        target_native_id = owner^.control_native_ids[0],
        publication_generation = owner^.control_publication.current.generation,
        numeric_value = 42,
        has_numeric_value = true,
    }
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Set_Value)
    testing.expect_value(t, action.numeric_value, f64(42))
    request.numeric_value = 101
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Invalid_Value)
}

// unix_text_action_fixture publishes one editable owner with its TextRun child.
unix_text_action_fixture :: proc(owner: ^Adapter) -> Unix_Text_Action_Fixture {
    identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 7,
        local_id = 6401,
    }
    text_identity: portable.Qualified_Identity = {
        domain = .Ui,
        owner_domain = 7,
        local_id = 6410,
    }
    controls: [2]Adapter_Control_Input = {
        {
            identity = identity,
            control = {
                role = .Search_Input,
                bounds = {
                    x0 = 10,
                    y0 = 10,
                    x1 = 220,
                    y1 = 40,
                },
                value = "aβc",
                actions = {.Replace_Selected_Text, .Set_Text_Selection},
                enabled = true,
                focusable = true,
                text_present = true,
                text_cursor_byte = 4,
                text_anchor_byte = 4,
            },
        },
        {
            identity = text_identity,
            parent_identity = identity,
            control = {
                role = .Text_Run,
                bounds = {
                    x0 = 14,
                    y0 = 14,
                    x1 = 216,
                    y1 = 36,
                },
                value = "aβc",
                enabled = true,
                text_present = true,
            },
        },
    }
    ok := unix_adapter_publish_controls(owner, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    })
    return {
        owner_id = owner^.control_native_ids[0],
        text_run_id = owner^.control_native_ids[1],
        ok = ok,
    }
}

// Verify selected-text replacement retains one copied UTF-8 payload.
@(test)
unix_control_publication_routes_selected_text :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    fixture := unix_text_action_fixture(owner)
    testing.expect(t, fixture.ok)
    defer unix_adapter_destroy(owner)
    replacement := "x"
    request: accesskit.Action_Request = {
        action = .Replace_Selected_Text,
        target_node = accesskit.Node_Id(fixture.owner_id),
        data = {
            has_value = true,
            value = {
                tag = .Value,
            },
        },
    }
    request.data.value.payload.value = cast(cstring)raw_data(replacement)
    testing.expect_value(t, accesskit_copy_action_request(owner, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Replace_Selected_Text)
    testing.expect_value(t, string(action.payload[:action.payload_length]), "x")
}

// Verify AT-SPI string SetValue retains explicit whole-text replacement intent.
@(test)
unix_control_publication_routes_full_text :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    fixture := unix_text_action_fixture(owner)
    testing.expect(t, fixture.ok)
    defer unix_adapter_destroy(owner)
    replacement := "Elements"
    request: accesskit.Action_Request = {
        action = .Set_Value,
        target_node = accesskit.Node_Id(fixture.owner_id),
        data = {
            has_value = true,
            value = {
                tag = .Value,
            },
        },
    }
    request.data.value.payload.value = cast(cstring)raw_data(replacement)
    testing.expect_value(t, accesskit_copy_action_request(owner, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Replace_Text)
    testing.expect_value(t,
        string(action.payload[:action.payload_length]), "Elements")
}

// Verify TextRun positions route character selection to the editable owner.
@(test)
unix_control_publication_routes_text_selection :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    fixture := unix_text_action_fixture(owner)
    testing.expect(t, fixture.ok)
    defer unix_adapter_destroy(owner)
    request: accesskit.Action_Request = {
        action = .Set_Text_Selection,
        target_node = accesskit.Node_Id(fixture.owner_id),
        data = {
            has_value = true,
            value = {
                tag = .Set_Text_Selection,
            },
        },
    }
    request.data.value.payload.set_text_selection = {
        anchor = {
            node = accesskit.Node_Id(fixture.text_run_id),
            character_index = 1,
        },
        focus = {
            node = accesskit.Node_Id(fixture.text_run_id),
            character_index = 2,
        },
    }
    testing.expect_value(t, accesskit_copy_action_request(owner, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Set_Text_Selection)
    testing.expect_value(t, action.selection_anchor, u16(1))
    testing.expect_value(t, action.selection_focus, u16(2))
}

// Verify TreeItem clicks toggle branches, select leaves, and retain explicit actions.
@(test)
unix_control_publication_routes_tree_item_actions :: proc(t: ^testing.T) {
    branch: portable.Control_Publication = {
        role = .Tree_Item,
        enabled = true,
        actions = {.Select, .Expand, .Collapse, .Toggle},
    }
    action: Adapter_Action
    testing.expect_value(t, adapter_map_control_action(&branch,
        {
            kind = u16(accesskit.Action.Click),
        }, &action), Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Toggle)
    testing.expect_value(t, adapter_map_control_action(&branch,
        {
            kind = u16(accesskit.Action.Expand),
        }, &action), Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Expand)
    leaf: portable.Control_Publication = {
        role = .Tree_Item,
        enabled = true,
        actions = {.Select},
    }
    testing.expect_value(t, adapter_map_control_action(&leaf,
        {
            kind = u16(accesskit.Action.Click),
        }, &action), Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Select)
}

// Verify native requests copy target, kind, and observed publication generation.
@(test)
unix_action_request_copies_into_bounded_queue :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    defer adapter_close_admission(owner)
    testing.expect_value(t, portable.publication_build_button(
        &owner^.publication.current, {
            present = true,
            child_id = 2,
            root_bounds = {
                x0 = 0,
                y0 = 0,
                x1 = 800,
                y1 = 600,
            },
            child_bounds = {
                x0 = 16,
                y0 = 520,
                x1 = 48,
                y1 = 552,
            },
            label = "Restart animation",
            window_focused = true,
            child_enabled = true,
        }),
        portable.Publication_Status.Ok)
    request: accesskit.Action_Request = {
        action = .Click,
        target_node = accesskit.Node_Id(2),
    }
    testing.expect_value(t, accesskit_copy_action_request(owner, &request),
        portable.Action_Queue_Status.Ok)
    copied: portable.Queued_Action
    testing.expect(t, portable.action_queue_pop(&owner^.actions, &copied))
    testing.expect_value(t, copied.kind, u16(accesskit.Action.Click))
    testing.expect_value(t, copied.target_native_id, u64(2))
    testing.expect_value(t, copied.publication_generation, u64(1))
}

// Verify stale requests reject and current clicks resolve the complete UI identity.
@(test)
unix_action_drain_validates_publication_generation :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    identity: portable.Qualified_Identity = {
        domain = .Ui,
        local_id = 2101,
        generation = 4,
    }
    input: portable.Button_Publication_Input = {
        present = true,
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        child_bounds = {
            x0 = 16,
            y0 = 520,
            x1 = 48,
            y1 = 552,
        },
        label = "Restart animation",
        window_focused = true,
        child_enabled = true,
        child_focusable = true,
        child_supports_focus = true,
        child_supports_activate = true,
    }
    testing.expect(t, unix_adapter_create_button(owner, input, identity))
    defer unix_adapter_destroy(owner)
    stale: portable.Queued_Action = {
        kind = u16(accesskit.Action.Click),
        target_native_id = owner^.child_native_id,
        publication_generation = 0,
    }
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &stale),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Stale_Generation)
    current := stale
    current.publication_generation = owner^.publication.current.generation
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &current),
        portable.Action_Queue_Status.Ok)
    testing.expect_value(t, unix_adapter_drain_action(owner, &action),
        Adapter_Action_Status.Ok)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Activate)
    testing.expect_value(t, action.identity, identity)
}

// Verify removal retires the native ID and publishes a valid root-only tree.
@(test)
unix_button_removal_retires_identity :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    identity: portable.Qualified_Identity = {
        domain = .Ui,
        local_id = 2101,
    }
    input: portable.Button_Publication_Input = {
        present = true,
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        child_bounds = {
            x0 = 16,
            y0 = 520,
            x1 = 48,
            y1 = 552,
        },
        label = "Restart animation",
        child_enabled = true,
        child_focusable = true,
        child_supports_focus = true,
        child_supports_activate = true,
    }
    testing.expect(t, unix_adapter_create_button(owner, input, identity))
    defer unix_adapter_destroy(owner)
    retired_id := owner^.child_native_id
    input.present = false
    testing.expect(t, unix_adapter_publish_button(owner, input, {}))
    _, found := portable.native_id_lookup(&owner^.native_ids, retired_id)
    testing.expect(t, !found)
    testing.expect(t, !owner^.publication.current.child_present)
    update := accesskit_tree_update(&owner^.publication.current)
    testing.expect(t, update != nil)
    if update != nil {
       accesskit.accesskit_tree_update_free(update)
    }
}

// Verify closing publication storage prevents a late activation callback.
@(test)
unix_activation_rejects_callback_after_close :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    defer adapter_close_admission(owner)
    testing.expect_value(t,
        portable.protected_publish(&owner^.publication, 800, 600, true),
        portable.Publication_Status.Ok)
    portable.protected_close(&owner^.publication)
    testing.expect(t, accesskit_activation_callback(owner) == nil)
    diagnostics := adapter_diagnostics_snapshot(owner)
    testing.expect_value(t, diagnostics.activations, 1)
    testing.expect_value(t, diagnostics.rejected_callbacks, 1)
}

// Verify injected partial construction unwinds callback-visible publication.
@(test)
unix_adapter_unwinds_injected_construction_failure :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect(t, !unix_adapter_create(
        owner, 800, 600, true, .After_Publication))
    testing.expect(t, owner^.native == nil)
    testing.expect(t, accesskit_activation_callback(owner) == nil)
    request: portable.Queued_Action = {
        target_native_id = 2,
    }
    testing.expect_value(t,
        portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Closing)
    unix_adapter_destroy(owner)
    diagnostics := adapter_diagnostics_snapshot(owner)
    testing.expect_value(t, diagnostics.rejected_callbacks, 1)
    testing.expect_value(t, diagnostics.destroys, 1)
}

// Verify service deactivation remains observable without touching publication state.
@(test)
unix_adapter_records_service_deactivation :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect_value(t,
        portable.protected_publish(&owner^.publication, 800, 600, true),
        portable.Publication_Status.Ok)
    accesskit_deactivation_callback(owner)
    publication: portable.Static_Publication
    testing.expect(t,
        portable.protected_snapshot(&owner^.publication, &publication))
    diagnostics := adapter_diagnostics_snapshot(owner)
    testing.expect_value(t, diagnostics.deactivations, 1)
}
