package native_accessibility

import accesskit "../../../../libs/accesskit"
import portable "../../../accessibility"
import "core:testing"
import storage "../../../core/storage"

// Verify large native control trees preserve hierarchy and unchanged owner storage.
@(test)
native_publication_scales_and_reuses_unchanged_updates :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls := make([]Adapter_Control_Input, 5000, context.allocator)
    defer delete(controls, context.allocator)
    native_publication_fill_large_tree(controls)
    input: Adapter_Tree_Input = {
        controls = controls,
    }
    testing.expect(t, adapter_publish_controls(owner, input))
    lease := portable.protected_control_acquire(&owner^.control_publication)
    testing.expect_value(t, lease^.value.control_count, 5000)
    testing.expect_value(t, lease^.value.child_counts[1], 4999)
    testing.expect_value(t, lease^.value.controls[4999].parent_native_id,
        lease^.value.controls[0].native_id)
    testing.expect_value(t, lease^.value.controls[0].active_descendant_native_id,
        lease^.value.controls[4999].native_id)
    testing.expect(t, lease^.value.controls[4999].selected)
    update := accesskit_activation_callback(owner)
    testing.expect(t, update != nil)
    accesskit.accesskit_tree_update_free(update)
    constructions := adapter_diagnostics_snapshot(owner)
    testing.expect_value(t, constructions.control_tree_updates, u64(1))
    testing.expect_value(t, constructions.control_tree_nodes, u64(5001))
    peak := owner^.memory.peak_allocation_count
    for _ in 0..<1000 {
        testing.expect(t, adapter_publish_controls(owner, input))
    }
    testing.expect(t, lease == owner^.control_publication.active)
    testing.expect_value(t, owner^.memory.peak_allocation_count, peak)
    testing.expect_value(t, adapter_diagnostics_snapshot(owner).control_tree_updates,
        constructions.control_tree_updates)
    portable.protected_control_release(&owner^.control_publication, lease)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
    testing.expect(t, !owner^.memory.initialized)
}

// Populate a large sibling set with an offscreen selected active descendant.
native_publication_fill_large_tree :: proc(controls: []Adapter_Control_Input) {
    controls[0] = {
        identity = {
            domain = .Ui,
            local_id = 1,
            generation = 1,
        },
        control = {
            role = .Tree,
            label = "Library",
            enabled = true,
        },
    }
    last := len(controls) - 1
    for index in 1..<len(controls) {
        controls[index] = {
            identity = {
                domain = .Ui,
                local_id = u64(index + 1),
                generation = 1,
            },
            parent_identity = controls[0].identity,
            control = {
                role = .Tree_Item,
                label = "Committed Library item",
                enabled = true,
                selected = index == last,
                actions = {.Select},
                level = 2,
                position_in_set = u32(index),
                set_size = u32(last),
            },
        }
    }
    controls[0].active_descendant_identity = controls[last].identity
}

// Two publication batches retain current IDs and reclaim all retired descriptor bytes.
@(test)
native_publication_two_thousand_edits_reuse_live_pressure :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    native_publication_edit_batch(t, owner)
    before := storage.tlsf_owner_diagnostics(&owner^.memory)
    identity := owner^.control_native_ids[0]
    native_publication_edit_batch(t, owner)
    after := storage.tlsf_owner_diagnostics(&owner^.memory)
    testing.expect_value(t, owner^.control_native_ids[0], identity)
    testing.expect_value(t, after.retained_bytes, before.retained_bytes)
    testing.expect_value(t, after.current_live_bytes, before.current_live_bytes)
    testing.expect_value(t, after.live_allocation_count, before.live_allocation_count)
    testing.expect_value(t, after.peak_live_bytes, before.peak_live_bytes)
    testing.expect_value(t, after.peak_allocation_count, before.peak_allocation_count)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Publish alternating labels at fixed live identity and text demand.
native_publication_edit_batch :: proc(t: ^testing.T, owner: ^Adapter) {
    control: [1]Adapter_Control_Input = {{
        identity = {
            domain = .Ui,
            local_id = 1,
            generation = 1,
        },
        control = {
            role = .Button,
            enabled = true,
        },
    }}
    for index in 0..<1000 {
        control[0].control.label = "Edited one" if index % 2 == 0 else "Edited two"
        testing.expect(t, adapter_publish_controls(owner, {
            controls = control[:],
        }))
    }
}

// Renaming and sibling movement retain native identity while updating published facts.
@(test)
native_publication_rename_and_move_keep_mapping_identity :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls := native_publication_sibling_controls()
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    identity := owner^.control_native_ids[1]
    controls[1].control.label = "After"
    controls[1], controls[2] = controls[2], controls[1]
    controls[1].control.position_in_set = 1
    controls[2].control.position_in_set = 2
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect_value(t, owner^.control_native_ids[2], identity)
    lease := portable.protected_control_acquire(&owner^.control_publication)
    testing.expect_value(t, lease^.value.controls[2].native_id, identity)
    testing.expect_value(t, lease^.value.controls[2].position_in_set, u32(2))
    testing.expect_value(t, portable.control_publication_text(
        &lease^.value, lease^.value.controls[2].label_offset,
        lease^.value.controls[2].label_length), "After")
    portable.protected_control_release(&owner^.control_publication, lease)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Describe two committed siblings under one Library root before local edits.
native_publication_sibling_controls :: proc() -> [3]Adapter_Control_Input {
    return {
        {
            identity = {
                domain = .Ui,
                local_id = 1,
            },
            control = {
                role = .Tree,
                label = "Library",
            },
        },
        {
            identity = {
                domain = .Ui,
                local_id = 2,
            },
            parent_identity = {
                domain = .Ui,
                local_id = 1,
            },
            control = {
                role = .Tree_Item,
                label = "Before",
                position_in_set = 1,
                set_size = 2,
            },
        },
        {
            identity = {
                domain = .Ui,
                local_id = 3,
            },
            parent_identity = {
                domain = .Ui,
                local_id = 1,
            },
            control = {
                role = .Tree_Item,
                label = "Other",
                position_in_set = 2,
                set_size = 2,
            },
        },
    }
}

// Verify mapping slots recycle while stale native IDs never target replacement records.
@(test)
native_publication_mapping_churn_and_close_preserve_leases :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls: [1]Adapter_Control_Input = {{
        identity = {
            domain = .Ui,
            local_id = 1,
            generation = 1,
        },
        control = {
            role = .Button,
            label = "Item",
            enabled = true,
            actions = {.Activate},
        },
    }}
    input: Adapter_Tree_Input = {
        controls = controls[:],
    }
    testing.expect(t, adapter_publish_controls(owner, input))
    old_id := owner^.control_native_ids[0]
    previous := old_id
    for generation in 2..=5000 {
        controls[0].identity.generation = u64(generation)
        testing.expect(t, adapter_publish_controls(owner, input))
        testing.expect(t, owner^.control_native_ids[0] > previous)
        previous = owner^.control_native_ids[0]
    }
    testing.expect(t, owner^.native_ids.count <= 3)
    request: portable.Queued_Action = {
        kind = u16(accesskit.Action.Click),
        target_native_id = old_id,
        publication_generation = owner^.control_publication.current.generation,
    }
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t,
        adapter_drain_action(owner, &action), Adapter_Action_Status.Unknown_Target)
    lease := portable.protected_control_acquire(&owner^.control_publication)
    adapter_close_admission(owner)
    testing.expect(t, !adapter_drain_memory(owner))
    testing.expect(t, owner^.memory.initialized)
    testing.expect(t, accesskit_activation_callback(owner) == nil)
    portable.protected_control_release(&owner^.control_publication, lease)
    testing.expect(t, adapter_drain_memory(owner))
}

// Verify native leases retain predecessor backing while registry slots recycle.
@(test)
native_publication_reports_lease_and_mapping_pressure :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls := native_publication_sibling_controls()
    testing.expect(t, portable.action_text_set(&controls[1].control.facts.description,
        "Description"))
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    first := portable.protected_control_acquire(&owner^.control_publication)
    old_id := owner^.control_native_ids[1]
    initial := portable.protected_control_diagnostics(&owner^.control_publication)
    controls[1].identity.generation = 1
    controls[1].control.label = "Replacement"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    replacement := owner^.control_native_ids[1]
    testing.expect(t, replacement > old_id)
    _, old_found := portable.native_id_lookup(&owner^.native_ids, old_id)
    testing.expect(t, !old_found)
    pressure := portable.protected_control_diagnostics(&owner^.control_publication)
    native_publication_expect_pressure(t, owner, initial, pressure)
    controls[1].parent_identity.local_id = 99
    testing.expect(t, !adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect_value(t, owner^.control_native_ids[1], replacement)
    testing.expect_value(t, portable.protected_control_diagnostics(
        &owner^.control_publication).retained_bytes, pressure.retained_bytes)
    portable.protected_control_release(&owner^.control_publication, first)
    testing.expect(t, portable.protected_control_collect(&owner^.control_publication))
    testing.expect_value(t, portable.protected_control_diagnostics(
        &owner^.control_publication).retained_bytes, pressure.active_bytes)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
    testing.expect(t, !owner^.memory.initialized)
}

// Assert registry reuse and retired lease bytes remain independently observable.
native_publication_expect_pressure :: proc(
    t: ^testing.T, owner: ^Adapter,
    initial, pressure: portable.Control_Publication_Diagnostics) {
    testing.expect_value(t, initial.reader_leases, 1)
    testing.expect_value(t, initial.active_generations, 1)
    testing.expect_value(t, pressure.live_generations, 2)
    testing.expect_value(t, pressure.retired_generations, 1)
    testing.expect_value(t, pressure.retired_reader_leases, 1)
    testing.expect_value(t,
        pressure.retained_bytes, initial.retained_bytes + pressure.active_bytes)
    testing.expect_value(t, owner^.native_ids.active_count, 4)
    testing.expect_value(t, owner^.native_ids.count, 5)
    testing.expect_value(t, owner^.native_ids.diagnostics.retired, u64(1))
}

// Verify direct portable native requests use publication validation and exact receipts.
@(test)
native_publication_routes_qualified_actions :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls := native_publication_sibling_controls()
    controls[0].control.actions = {.Focus}
    controls[0].control.enabled = true
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    request: portable.Queued_Action = {
        qualified = true,
        target_native_id = owner^.control_native_ids[0],
        publication_generation = owner^.control_publication.current.generation,
        request = {
            token = {
                session_generation = 1,
                value = 3,
            },
            target = {
                native_id = owner^.control_native_ids[0],
                publication_generation = owner^.control_publication.current.generation,
            },
            kind = .Focus,
            completion = .Commit,
            deadline_ns = 100,
        },
    }
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    action: Adapter_Action
    testing.expect_value(t,
        adapter_drain_action(owner, &action), Adapter_Action_Status.Ok)
    testing.expect(t, action.qualified)
    testing.expect_value(t, action.kind, Adapter_Action_Kind.Focus)
    testing.expect(t, adapter_complete_action(owner, action, .Applied))
    receipt: portable.Action_Receipt
    testing.expect(t, portable.action_queue_pop_receipt(&owner^.actions, &receipt))
    testing.expect_value(t, receipt.token, request.request.token)
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Applied)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Verify owner intents are ordered, distinct, and absent on unchanged redraws.
@(test)
native_publication_orders_owner_events_without_redraws :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls := native_publication_sibling_controls()
    controls[1].control.enabled = true
    controls[1].control.text_present = true
    controls[1].control.value = "old"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    event: portable.Event_Intent
    for adapter_event_pop(owner, &event) {
    }
    controls[1].control.label = "renamed"
    controls[1].control.value = "new"
    controls[1].control.selected = true
    controls[1].control.focused = true
    controls[1].control.checked = true
    controls[1].control.text_cursor_byte = 1
    controls[2].parent_identity = controls[1].identity
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    expected := [?]portable.Event_Kind{
        .Hierarchy, .Name, .State, .Text, .Selection, .Focus, .Caret,
    }
    for kind in expected {
        testing.expect(t, adapter_event_pop(owner, &event))
        testing.expect_value(t, event.kind, kind)
        testing.expect(t, portable.event_intent_valid(event))
    }
    testing.expect(t, !adapter_event_pop(owner, &event))
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, !adapter_event_pop(owner, &event))
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Verify menu confirmation emits a name event without conflating shortcut metadata.
@(test)
native_publication_menu_label_change_is_one_name_intent :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls: [2]Adapter_Control_Input = {
        {
            identity = {
                domain = .Ui,
                local_id = 1,
                generation = 1,
            },
            control = {
                role = .Menu,
                label = "Menu",
                enabled = true,
            },
        },
        {
            identity = {
                domain = .Ui,
                local_id = 2,
                generation = 1,
            },
            parent_identity = {
                domain = .Ui,
                local_id = 1,
                generation = 1,
            },
            control = {
                role = .Menu_Item,
                label = "Delete",
                value = "not the name",
                actions = {.Focus, .Activate},
                enabled = true,
            },
        },
    }

    testing.expect(t, portable.action_text_set(
        &controls[1].control.facts.menu.shortcut, "F2"))
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    event: portable.Event_Intent
    for adapter_event_pop(owner, &event) {
    }
    controls[1].control.label = "Confirm Delete?"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, adapter_event_pop(owner, &event))
    testing.expect_value(t, event.kind, portable.Event_Kind.Name)
    testing.expect_value(t, event.target.native_id, owner^.control_native_ids[1])
    testing.expect(t, !adapter_event_pop(owner, &event))
    lease := portable.protected_control_acquire(&owner^.control_publication)
    testing.expect(t, lease != nil)
    node := &lease^.value.controls[1]
    testing.expect_value(t, portable.action_text_value(&node^.facts.menu.shortcut), "F2")
    portable.protected_control_release(&owner^.control_publication, lease)
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Status labels are copied once; progress and redraws cannot repeat a live announcement.
@(test)
native_publication_live_status_completion_error_and_redraw :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    controls: [1]Adapter_Control_Input = {
        {
            identity = {
                domain = .Ui,
                local_id = 9,
                generation = 1,
            },
            control = {
                role = .Status,
                label = "Recording",
                value = "1 frame",
                busy = true,
                facts = {
                    live = .Polite,
                    live_progress = true,
                },
            },
        },
    }
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    event: portable.Event_Intent
    for adapter_event_pop(owner, &event) {
    }
    controls[0].control.value = "2 frames"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, !adapter_event_pop(owner, &event))
    controls[0].control.label = "Saved"
    controls[0].control.value = ""
    controls[0].control.busy = false
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    native_publication_status_event(t, owner, "Saved")
    controls[0].control.label = "Error"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    native_publication_status_event(t, owner, "Error")
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, !adapter_event_pop(owner, &event))
    controls[0].control.facts.live_progress = false
    controls[0].control.value = "Error detail"
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, adapter_event_pop(owner, &event))
    testing.expect_value(t, event.kind, portable.Event_Kind.Live_Status)
    testing.expect_value(t, portable.action_text_value(&event.live_text), "Error detail")
    testing.expect(t, !adapter_event_pop(owner, &event))
    adapter_close_admission(owner)
    testing.expect(t, adapter_drain_memory(owner))
}

// Check copied owner status facts separately from name and state events.
native_publication_status_event :: proc(t: ^testing.T, owner: ^Adapter, text: string) {
    event: portable.Event_Intent
    testing.expect(t, adapter_event_pop(owner, &event))
    testing.expect_value(t, event.kind, portable.Event_Kind.Name)
    testing.expect(t, adapter_event_pop(owner, &event))
    if event.kind == .State {
        testing.expect(t, adapter_event_pop(owner, &event))
    }
    testing.expect_value(t, event.kind, portable.Event_Kind.Live_Status)
    testing.expect_value(t, event.live, portable.Live_Kind.Polite)
    testing.expect_value(t, portable.action_text_value(&event.live_text), text)
    testing.expect(t, portable.event_intent_valid(event))
    testing.expect(t, !adapter_event_pop(owner, &event))
}

// Live payload pressure cannot block ordinary owner facts and releases exact slots.
@(test)
native_publication_live_event_pressure_reuses_bounded_slots :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    event: portable.Event_Intent = {
        kind = .Live_Status,
        change = .Changed,
        target = {
            native_id = 2,
            publication_generation = 1,
        },
        live = .Polite,
    }
    testing.expect(t, portable.action_text_set(&event.live_text, "Status"))
    for index in 0..<ADAPTER_LIVE_EVENT_CAPACITY {
        event.target.publication_generation = u64(index + 1)
        adapter_event_emit(owner, event)
    }
    event.target.publication_generation = u64(ADAPTER_LIVE_EVENT_CAPACITY + 1)
    adapter_event_emit(owner, event)
    testing.expect_value(t, adapter_event_diagnostics(owner).dropped, u64(1))
    event.kind = .Focus
    adapter_event_emit(owner, event)
    popped: portable.Event_Intent
    testing.expect(t, adapter_event_pop(owner, &popped))
    testing.expect_value(t, popped.kind, portable.Event_Kind.Live_Status)
    event.kind = .Live_Status
    adapter_event_emit(owner, event)
    testing.expect_value(t, adapter_event_diagnostics(owner).count,
        ADAPTER_LIVE_EVENT_CAPACITY + 1)
}
