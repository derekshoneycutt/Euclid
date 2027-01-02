package uiaccessibility

import "core:testing"
import portable "../../../accessibility"
import native "../../native/accessibility"
import platform "../../native"
import viewmodel "../model"
import semantics "../semantics"
import widgets "../widgets"

// Verify shell facts remain portable and content-free while preserving owner actions.
@(test)
accessibility_shell_projection_preserves_expansion_live_and_panes :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    owner := new(native.Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect(t, semantics.semantic_begin(state))
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = {
            domain = .Accordion,
            local_id = 1,
        },
        role = .Tab,
        region = .Accordion_Headers,
        states = {.Visible, .Selected},
        actions = {.Focus, .Activate},
        label = "Library",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = {
            domain = .Gif_Control,
            local_id = 2,
        },
        role = .Status,
        states = {.Visible},
        label = "Recording",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = {
            domain = .Presentation,
            local_id = 3,
        },
        role = .Document,
        states = {.Visible},
        label = "Presentation",
        value = "private content",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = {
            domain = .Terminal,
            local_id = 4,
        },
        role = .Terminal,
        states = {.Visible},
        label = "Terminal",
        value = "private content",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        semantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    controls, ready := accessibility_project_controls(state, owner)
    testing.expect(t, ready && len(controls) == 4)
    testing.expect(t, controls[0].control.expanded)
    testing.expect_value(t, controls[1].control.facts.live, portable.Live_Kind.Polite)
    testing.expect_value(t, controls[2].control.value, "")
    testing.expect_value(t, controls[3].control.value, "")
    native.adapter_close_admission(owner)
    testing.expect(t, native.adapter_drain_memory(owner))
}

// Verify synthetic root focus is immediate only when the display already owns focus.
@(test)
accessibility_synthetic_root_focus_preserves_window_state :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    action: native.Adapter_Action = {
        kind = .Focus,
        identity = {
            domain = .Synthetic,
            local_id = portable.SYNTHETIC_ROOT_ID,
        },
    }
    testing.expect_value(t, apply_accessibility_action(state, &action),
        portable.Action_Outcome.Rejected)
    state^.window_focused = true
    testing.expect_value(t, apply_accessibility_action(state, &action),
        portable.Action_Outcome.Applied)
}

// Verify semantic facts and typed identities project without native-provider imports.
@(test)
accessibility_projects_portable_facts_and_relations :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    owner := new(native.Adapter, context.allocator)
    defer free(owner, context.allocator)
    search: viewmodel.Ui_Node_Id = {
        domain = .Library_Control,
        local_id = 1,
    }

    tree: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        local_id = 2,
    }
    testing.expect(t, semantics.semantic_begin(state))
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = search,
        controls = tree,
        role = .Input,
        states = {.Visible, .Enabled, .Focusable, .Read_Only},
        actions = {.Focus},
        description = "Description",
        help = "Help",
        shortcut = "Ctrl+F",
        modal = true,
        live = .Polite,
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = tree,
        role = .Tree,
        states = {.Visible, .Enabled},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        semantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
    controls, ready := accessibility_project_controls(state, owner)
    testing.expect(t, ready)
    facts := controls[0].control.facts
    testing.expect_value(t, portable.action_text_value(&facts.description), "Description")
    testing.expect_value(t, portable.action_text_value(&facts.help), "Help")
    testing.expect_value(t, portable.action_text_value(&facts.menu.shortcut), "Ctrl+F")
    testing.expect(t, facts.read_only && facts.modal)
    testing.expect_value(t, facts.live, portable.Live_Kind.Polite)
    testing.expect_value(t,
        facts.relations[0].kind, portable.Relation_Kind.Controller_For)
    testing.expect_value(t,
        controls[0].relation_targets[0], accessibility_ui_identity(tree))
    testing.expect_value(t, controls[1].control.facts.relations[0].kind,
        portable.Relation_Kind.Controlled_By)
    native.adapter_close_admission(owner)
    testing.expect(t, native.adapter_drain_memory(owner))
}

// Verify filtering updates polite Search status without moving the Search focus.
@(test)
accessibility_search_status_keeps_focus_and_tree_relation :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    owner := new(native.Adapter, context.allocator)
    defer free(owner, context.allocator)
    search: viewmodel.Ui_Node_Id = {
        domain = .Library_Control,
        local_id = 6401,
    }
    tree: viewmodel.Ui_Node_Id = {
        domain = .Animation_Tree,
        local_id = 1,
    }
    testing.expect(t, semantics.semantic_begin(state))
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = search,
        controls = tree,
        role = .Input,
        states = {.Visible, .Enabled, .Focusable},
        actions = {.Focus, .Replace_Selected_Text},
        label = "Search",
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = tree,
        role = .Tree,
        states = {.Visible, .Enabled, .Focusable},
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = {
            domain = .Library_Control,
            local_id = 6404,
        },
        role = .Status,
        states = {.Visible, .Enabled},
        label = "Search status",
        value = "1 match",
        live = .Polite,
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t, semantics.semantic_publish(state),
        viewmodel.Ui_Semantic_Status.Ok)
    state^.logical_focus = search
    controls, ready := accessibility_project_controls(state, owner)
    testing.expect(t, ready && len(controls) == 3)
    testing.expect_value(t, controls[0].control.facts.relations[0].kind,
        portable.Relation_Kind.Controller_For)
    testing.expect_value(t, controls[1].control.facts.relations[0].kind,
        portable.Relation_Kind.Controlled_By)
    testing.expect_value(t, controls[2].control.facts.live, portable.Live_Kind.Polite)
    testing.expect(t, controls[0].control.focused)
    testing.expect_value(t, state^.logical_focus, search)
    native.adapter_close_admission(owner)
    testing.expect(t, native.adapter_drain_memory(owner))
}

// Register one ordinary button with stable identity and mutable localized label.
accessibility_test_button :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State,
    id: viewmodel.Ui_Node_Id, label: string) {
    testing.expect(t, semantics.semantic_begin(state))
    testing.expect_value(t, semantics.semantic_register_control(state, {
        id = id,
        role = .Button,
        states = {.Visible, .Enabled, .Focusable},
        actions = {.Focus, .Activate},
        label = label,
    }), viewmodel.Ui_Semantic_Status.Ok)
    testing.expect_value(t,
        semantics.semantic_publish(state), viewmodel.Ui_Semantic_Status.Ok)
}

// Publish semantic controls through the owner without creating a native platform handle.
accessibility_test_publish :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State, owner: ^native.Adapter) {
    controls, ready := accessibility_project_controls(state, owner)
    testing.expect(t, ready)
    testing.expect(t, native.adapter_publish_controls(owner, {
        controls = controls,
    }))
}

// Build a qualified native action for one exact observed publication.
accessibility_test_request :: proc(
    owner: ^native.Adapter, token: u64) -> portable.Queued_Action {
    target: portable.Action_Target = {
        native_id = owner^.control_native_ids[0],
        publication_generation = owner^.control_publication.current.generation,
    }
    return {
        qualified = true,
        target_native_id = target.native_id,
        publication_generation = target.publication_generation,
        request = {
            token = {
                session_generation = 1,
                value = token,
            },
            target = target,
            kind = .Activate,
            completion = .Commit,
            deadline_ns = 100,
        },
    }
}

// Verify supersession rejects old requests, while a newer token commits at its UI owner.
@(test)
accessibility_generation_race_preserves_exact_owner_receipts :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    host := new(platform.Sdl_Platform, context.allocator)
    defer free(host, context.allocator)
    owner := &host^.accessibility
    id: viewmodel.Ui_Node_Id = {
        domain = .Animation_Control,
        local_id = 9,
    }
    accessibility_test_button(t, state, id, "Before")
    accessibility_test_publish(t, state, owner)
    lease := portable.protected_control_acquire(&owner^.control_publication)
    old := accessibility_test_request(owner, 1)
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &old),
        portable.Action_Queue_Status.Ok)
    testing.expect_value(t, state^.command_count, 0)
    testing.expect_value(t, state^.logical_focus, viewmodel.Ui_Node_Id{})
    accessibility_test_button(t, state, id, "After")
    accessibility_test_publish(t, state, owner)
    accessibility_test_stale(t, state, host, old, lease)
    current := accessibility_test_request(owner, 2)
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &current),
        portable.Action_Queue_Status.Ok)
    drain_accessibility_actions(state, host)
    receipt: portable.Action_Receipt
    testing.expect(t, !portable.action_queue_pop_receipt(&owner^.actions, &receipt))
    accessibility_test_owner_commit(t, state, host, id)
    testing.expect(t, portable.action_queue_pop_receipt(&owner^.actions, &receipt))
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Applied)
    testing.expect_value(t, receipt.token, current.request.token)
    testing.expect(t, !native.adapter_complete_action(owner, {
        qualified = true,
        request = old.request,
    }, .Applied))
    portable.protected_control_release(&owner^.control_publication, lease)
    native.adapter_close_admission(owner)
    testing.expect(t, native.adapter_drain_memory(owner))
}

// Assert an old lease survives supersession while its action is rejected without UI work.
accessibility_test_stale :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State,
    host: ^platform.Sdl_Platform, old: portable.Queued_Action,
    lease: ^portable.Control_Publication_Lease) {
    owner := &host^.accessibility
    testing.expect_value(t, lease^.value.generation, old.publication_generation)
    testing.expect(t,
        owner^.control_publication.current.generation > lease^.value.generation)
    drain_accessibility_actions(state, host)
    receipt: portable.Action_Receipt
    testing.expect(t, portable.action_queue_pop_receipt(&owner^.actions, &receipt))
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Stale)
    testing.expect_value(t, receipt.token, old.request.token)
    testing.expect_value(t, state^.command_count, 0)
}

// Execute the ordinary button owner, then publish its exact completion at frame end.
accessibility_test_owner_commit :: proc(
    t: ^testing.T, state: ^viewmodel.Ui_Semantic_Focus_State,
    host: ^platform.Sdl_Platform, id: viewmodel.Ui_Node_Id) {
    result := widgets.button_resolve_action({
        semantics = {
            focus = state,
            id = id,
            states = {.Visible, .Enabled, .Focusable},
        },
    })
    testing.expect(t, result.activated)
    finish_accessibility_actions(state, host)
    finish_accessibility_actions(state, host)
}

// Verify rollback and shutdown preserve predecessor leases and reject pending work.
@(test)
accessibility_rollback_and_shutdown_retain_owner_boundaries :: proc(t: ^testing.T) {
    state := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(state, context.allocator)
    defer viewmodel.ui_semantic_focus_destroy(state)
    host := new(platform.Sdl_Platform, context.allocator)
    defer free(host, context.allocator)
    owner := &host^.accessibility
    id: viewmodel.Ui_Node_Id = {
        domain = .Animation_Control,
        local_id = 9,
    }
    accessibility_test_button(t, state, id, "Before")
    accessibility_test_publish(t, state, owner)
    lease := portable.protected_control_acquire(&owner^.control_publication)
    initial := portable.protected_control_diagnostics(&owner^.control_publication)
    controls, ready := accessibility_project_controls(state, owner)
    testing.expect(t, ready)
    controls[0].parent_identity = {
        domain = .Ui,
        local_id = 99,
    }
    testing.expect(t, !native.adapter_publish_controls(owner, {
        controls = controls,
    }))
    after := portable.protected_control_diagnostics(&owner^.control_publication)
    testing.expect_value(t, after.retained_bytes, initial.retained_bytes)
    testing.expect(t, lease == owner^.control_publication.active)
    request := accessibility_test_request(owner, 3)
    testing.expect_value(t, portable.action_queue_push(&owner^.actions, &request),
        portable.Action_Queue_Status.Ok)
    native.adapter_close_admission(owner)
    testing.expect(t, !native.adapter_drain_memory(owner))
    receipt: portable.Action_Receipt
    testing.expect(t, portable.action_queue_pop_receipt(&owner^.actions, &receipt))
    testing.expect_value(t, receipt.outcome, portable.Action_Outcome.Closing)
    testing.expect_value(t, receipt.token, request.request.token)
    portable.protected_control_release(&owner^.control_publication, lease)
    testing.expect(t, native.adapter_drain_memory(owner))
    testing.expect(t, !owner^.memory.initialized)
}

