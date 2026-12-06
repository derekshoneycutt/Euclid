package accessibility

import "core:testing"
import storage "../core/storage"
import "base:runtime"

// publication_fail_allocate denies growth without touching existing TLSF pools.
publication_fail_allocate :: proc(
    data: rawptr, mode: runtime.Allocator_Mode, size, alignment: int,
    old_memory: rawptr, old_size: int,
    location: runtime.Source_Code_Location = #caller_location) -> (
        []byte, runtime.Allocator_Error) {
    return nil, .Out_Of_Memory
}

// Verify accepted native projections exceed every former control/text ceiling.
@(test)
control_tree_scales_owned_nodes_text_and_widths :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t, storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls := make([]Control_Publication_Input, 5000, context.allocator)
    defer delete(controls, context.allocator)
    label := make([]u8, 70000, context.allocator)
    defer delete(label, context.allocator)
    for &byte in label {
        byte = 'a'
    }
    for &control, index in controls {
        control = {
            native_id = u64(index + 2),
            label = "Library entry",
            enabled = true,
            role = .Tree_Item,
            position_in_set = u32(index + 1),
            set_size = 5000,
        }
    }
    controls[0].label = string(label)
    controls[1].value = string(label[:2048])
    controls[1].text_present = true
    controls[1].text_cursor_byte = 2048
    controls[4999].level = max(u32)
    value: Control_Tree_Publication
    testing.expect_value(t,
        control_tree_build(&value, {
            controls = controls,
        }, &memory),
        Publication_Status.Ok)
    testing.expect_value(t, value.control_count, 5000)
    testing.expect_value(t, value.controls[0].label_length, 70000)
    testing.expect(t, value.controls[1].label_offset > int(max(u16)))
    testing.expect_value(t, value.controls[1].character_count, 2048)
    testing.expect_value(t, value.controls[4999].level, max(u32))
    testing.expect_value(t, value.child_counts[0], 5000)
    testing.expect_value(t, value.children[4999], u64(5001))
    control_tree_destroy(&value)
    testing.expect_value(t, memory.live_allocation_count, uint(0))
}

// Verify overlapping immutable readers survive replacement and close until collection.
@(test)
protected_control_leases_retire_only_on_display_collection :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    protected: Protected_Control_Publication = {
        memory = &memory,
    }
    controls: [1]Control_Publication_Input = {{
        native_id = 2,
        label = "before",
    }}
    input: Tree_Publication_Input = {
        controls = controls[:],
    }
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Ok)
    first := protected_control_acquire(&protected)
    second := protected_control_acquire(&protected)
    testing.expect(t, first != nil && first == second)
    controls[0].label = "after"
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Ok)
    current := protected_control_acquire(&protected)
    testing.expect_value(t, control_publication_text(&first^.value, 0, 6), "before")
    testing.expect_value(t, control_publication_text(&current^.value, 0, 5), "after")
    allocations := memory.live_allocation_count
    protected_control_release(&protected, first)
    testing.expect_value(t, memory.live_allocation_count, allocations)
    testing.expect(t, !protected_control_collect(&protected))
    protected_control_close(&protected)
    testing.expect(t, protected_control_acquire(&protected) == nil)
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Invalid_Id)
    protected_control_release(&protected, second)
    testing.expect(t, !protected_control_collect(&protected))
    protected_control_release(&protected, current)
    testing.expect(t, protected_control_collect(&protected))
    testing.expect_value(t, memory.live_allocation_count, uint(0))
}

// Verify allocation failure preserves predecessor leases and unchanged reuse allocates nothing.
@(test)
protected_control_growth_failure_preserves_predecessor :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    protected: Protected_Control_Publication = {
        memory = &memory,
    }
    controls: [1]Control_Publication_Input = {{
        native_id = 2,
        label = "retained",
    }}
    input: Tree_Publication_Input = {
        controls = controls[:],
    }
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Ok)
    first := protected_control_acquire(&protected)
    original_backing := memory.backing_allocator
    memory.backing_allocator = {
        procedure = publication_fail_allocate,
    }
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Ok)
    testing.expect(t, first == protected.active)
    huge := make([]u8, 1024 * 1024, context.allocator)
    defer delete(huge, context.allocator)
    for &byte in huge {
        byte = 'z'
    }
    controls[0].label = string(huge)
    testing.expect_value(t,
        protected_publish_controls(&protected, input), Publication_Status.Capacity)
    testing.expect(t, first == protected.active)
    testing.expect_value(t, protected.current.generation, u64(1))
    testing.expect_value(t, control_publication_text(&first^.value, 0, 8), "retained")
    memory.backing_allocator = original_backing
    protected_control_release(&protected, first)
    protected_control_close(&protected)
    testing.expect(t, protected_control_collect(&protected))
    testing.expect_value(t, memory.live_allocation_count, uint(0))
}

// phase_two_control_fixture returns representative ordinary-control facts.
phase_two_control_fixture :: proc() -> [6]Control_Publication_Input {
    return {
        {
            native_id = 2,
            role = .Button,
            bounds = {
                x0 = 10,
                y0 = 10,
                x1 = 40,
                y1 = 30,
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
            actions = {.Focus, .Increment, .Decrement, .Set_To_Bound},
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
        {
            native_id = 5,
            controls_native_id = 6,
            role = .Accordion_Header,
            bounds = {
                x0 = 200,
                y0 = 10,
                x1 = 360,
                y1 = 34,
            },
            label = "Save GIF",
            actions = {.Focus, .Activate},
            enabled = true,
            focusable = true,
            expanded = true,
        },
        {
            native_id = 6,
            role = .Panel,
            bounds = {
                x0 = 200,
                y0 = 40,
                x1 = 360,
                y1 = 120,
            },
            label = "GIF capture settings",
            enabled = true,
        },
        {
            native_id = 7,
            parent_native_id = 6,
            role = .Status,
            bounds = {
                x0 = 210,
                y0 = 80,
                x1 = 350,
                y1 = 104,
            },
            label = "GIF capture saving",
            enabled = true,
            busy = true,
        },
    }
}

// Verify Phase 2 controls retain complete native-ready semantic facts.
@(test)
control_tree_builds_mixed_ordinary_controls :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls := phase_two_control_fixture()
    value: Control_Tree_Publication
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        window_focused = true,
        controls = controls[:],
    }, &memory), Publication_Status.Ok)
    testing.expect_value(t, value.control_count, 6)
    testing.expect_value(t, value.controls[0].role, Publication_Role.Button)
    testing.expect(t, value.controls[1].checked)
    testing.expect_value(t, value.controls[2].range.current, f64(50000))
    testing.expect_value(t, control_publication_text(&value,
        value.controls[2].value_offset, value.controls[2].value_length), "50000")
    testing.expect_value(t, value.controls[3].controls_native_id, u64(6))
    testing.expect(t, value.controls[3].expanded)
    testing.expect(t, value.controls[5].busy)
}

// Verify nested Phase 4 controls retain hierarchy and active descendant identity.
@(test)
control_tree_builds_search_and_tree_hierarchy :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [5]Control_Publication_Input = {
        {
            native_id = 2,
            controls_native_id = 3,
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
            text_present = true,
        },
        {
            native_id = 6,
            parent_native_id = 2,
            role = .Text_Run,
            bounds = {
                x0 = 14,
                y0 = 14,
                x1 = 216,
                y1 = 36,
            },
            value = "axiom",
            enabled = true,
            text_present = true,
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
    value: Control_Tree_Publication
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Ok)
    testing.expect_value(t, value.controls[0].parent_native_id, value.root_id)
    testing.expect_value(t, value.controls[4].parent_native_id, u64(4))
    testing.expect_value(t, value.controls[2].active_descendant_native_id, u64(5))
    testing.expect_value(t, value.controls[0].controls_native_id, u64(3))
    testing.expect_value(t, value.controls[1].parent_native_id, u64(2))
    testing.expect_value(t, value.controls[1].role, Publication_Role.Text_Run)
}

// Verify editable text copies UTF-8 widths and byte selections as characters.
@(test)
control_tree_builds_utf8_editable_text :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [1]Control_Publication_Input = {{
        native_id = 2,
        role = .Search_Input,
        bounds = {
            x0 = 10,
            y0 = 10,
            x1 = 220,
            y1 = 40,
        },
        label = "Search animations",
        value = "aβc",
        placeholder = "Search",
        enabled = true,
        focusable = true,
        text_present = true,
        text_cursor_byte = 3,
        text_anchor_byte = 1,
    }}
    value: Control_Tree_Publication
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Ok)
    text := value.controls[0]
    testing.expect_value(t, text.character_count, int(3))
    testing.expect_value(t, value.character_lengths[0], u8(1))
    testing.expect_value(t, value.character_lengths[1], u8(2))
    testing.expect_value(t, value.character_lengths[2], u8(1))
    testing.expect_value(t, text.cursor_character, int(2))
    testing.expect_value(t, text.anchor_character, int(1))
    testing.expect_value(t, text.word_start_count, int(1))
    testing.expect_value(t, value.word_starts[text.word_start_offset], u8(0))
    testing.expect_value(t, control_publication_text(&value,
        text.placeholder_offset, text.placeholder_length), "Search")
}

// Verify editable text rejects selection offsets inside a UTF-8 sequence.
@(test)
control_tree_rejects_non_boundary_text_selection :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [1]Control_Publication_Input = {{
        native_id = 2,
        role = .Search_Input,
        bounds = {
            x0 = 10,
            y0 = 10,
            x1 = 220,
            y1 = 40,
        },
        value = "aβc",
        text_present = true,
        text_cursor_byte = 2,
        text_anchor_byte = 0,
    }}
    value: Control_Tree_Publication
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Invalid_Utf8)
}

// Verify malformed Phase 4 hierarchy cannot replace a complete publication.
@(test)
control_tree_rejects_dangling_cycles_and_unrelated_active_descendants :: proc(
    t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [2]Control_Publication_Input = {
        {
            native_id = 2,
            role = .Tree,
            bounds = {
                x0 = 0,
                y0 = 0,
                x1 = 200,
                y1 = 200,
            },
            label = "Library",
            enabled = true,
        },
        {
            native_id = 3,
            parent_native_id = 2,
            role = .Tree_Item,
            bounds = {
                x0 = 0,
                y0 = 0,
                x1 = 200,
                y1 = 24,
            },
            label = "Item",
            enabled = true,
        },
    }
    value: Control_Tree_Publication
    controls[1].parent_native_id = 99
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Missing_Parent)
    controls[0].parent_native_id = 3
    controls[1].parent_native_id = 2
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Cycle)
    controls[0].parent_native_id = 0
    controls[0].active_descendant_native_id = 3
    controls[1].parent_native_id = 0
    testing.expect_value(t, control_tree_build(&value, {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }, &memory), Publication_Status.Unreachable_Node)
}

// Verify identical trees suppress generations and invalid ranges preserve state.
@(test)
protected_control_tree_suppresses_and_preserves :: proc(t: ^testing.T) {
    memory: storage.Tlsf_Owner
    testing.expect_value(t,
        storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    controls: [1]Control_Publication_Input = {{
        native_id = 2,
        role = .Slider,
        bounds = {
            x0 = 10,
            y0 = 10,
            x1 = 180,
            y1 = 34,
        },
        label = "Output scale",
        actions = {.Focus, .Increment, .Decrement},
        range = {
            minimum = 1,
            maximum = 8,
            current = 2,
            step = 1,
            vertical = false,
            present = true,
        },
        enabled = true,
        focusable = true,
    }}
    protected: Protected_Control_Publication = {
        memory = &memory,
    }
    input: Tree_Publication_Input = {
        root_bounds = {
            x0 = 0,
            y0 = 0,
            x1 = 800,
            y1 = 600,
        },
        controls = controls[:],
    }
    testing.expect_value(t, protected_publish_controls(&protected, input),
        Publication_Status.Ok)
    testing.expect_value(t, protected_publish_controls(&protected, input),
        Publication_Status.Ok)
    testing.expect_value(t, protected.current.generation, u64(1))
    controls[0].range.current = 9
    testing.expect_value(t, protected_publish_controls(&protected, input),
        Publication_Status.Invalid_Bounds)
    testing.expect_value(t, protected.current.generation, u64(1))
}

// Verify the Phase 1 fixture is complete, stable, and snapshot-owned.
@(test)
publication_builds_static_root_and_child :: proc(t: ^testing.T) {
    value: Static_Publication
    testing.expect_value(t, publication_build(&value, 800, 600, true),
        Publication_Status.Ok)
    testing.expect_value(t, value.root_id, SYNTHETIC_ROOT_ID)
    testing.expect(t, value.child_present)
    testing.expect_value(t, value.child_parent_id, value.root_id)
    testing.expect_value(t, value.generation, 1)
    testing.expect(t, value.window_focused)
    testing.expect_value(t,
        string(value.label[:value.label_length]), "Euclid workspace")
}

// Verify identical button frames are suppressed and removal publishes a root-only tree.
@(test)
protected_button_publication_differences_complete_records :: proc(t: ^testing.T) {
    protected: Protected_Publication
    input: Button_Publication_Input = {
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
        child_focusable = true,
        child_supports_focus = true,
        child_supports_activate = true,
    }
    testing.expect_value(t, protected_publish_button(&protected, input),
        Publication_Status.Ok)
    testing.expect_value(t, protected.current.generation, u64(1))
    testing.expect_value(t, protected_publish_button(&protected, input),
        Publication_Status.Ok)
    testing.expect_value(t, protected.current.generation, u64(1))
    input.present = false
    testing.expect_value(t, protected_publish_button(&protected, input),
        Publication_Status.Ok)
    testing.expect_value(t, protected.current.generation, u64(2))
    testing.expect(t, !protected.current.child_present)
    testing.expect_value(t, publication_validate(&protected.current),
        Publication_Status.Ok)
}

// Verify the Phase 2 fixture retains exact real-button role, state, and actions.
@(test)
publication_builds_real_button :: proc(t: ^testing.T) {
    value: Static_Publication
    status := publication_build_button(&value, {
        present = true,
        child_id = 12,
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
        child_focused = true,
    })
    testing.expect_value(t, status, Publication_Status.Ok)
    testing.expect_value(t, value.child_role, Publication_Role.Button)
    testing.expect_value(t, value.child_id, u64(12))
    testing.expect(t, value.window_focused)
    testing.expect(t, value.child_enabled)
    testing.expect(t, value.child_focusable)
    testing.expect(t, value.child_focused)
    testing.expect(t, value.child_supports_focus)
    testing.expect(t, value.child_supports_activate)
    testing.expect_value(t,
        string(value.label[:value.label_length]), "Restart animation")
}

// Verify each malformed static-tree class is rejected before native translation.
@(test)
publication_rejects_malformed_tree_facts :: proc(t: ^testing.T) {
    valid: Static_Publication
    testing.expect_value(t, publication_build(&valid, 800, 600, true),
        Publication_Status.Ok)
    candidate := valid
    candidate.child_id = candidate.root_id
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Duplicate_Id)
    candidate = valid
    candidate.child_parent_id = 0
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Missing_Parent)
    candidate = valid
    candidate.child_parent_id = candidate.child_id
    testing.expect_value(t, publication_validate(&candidate), Publication_Status.Cycle)
    candidate = valid
    candidate.child_parent_id = 99
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Unreachable_Node)
    candidate = valid
    candidate.label[0] = 0xff
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Invalid_Utf8)
    candidate = valid
    candidate.label_length = STATIC_LABEL_CAPACITY + 1
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Capacity)
    candidate = valid
    candidate.child_bounds.x0 = 2
    candidate.child_bounds.x1 = 1
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Invalid_Bounds)
    candidate = valid
    candidate.root_bounds.x0 = transmute(f64)u64(0x7ff8000000000000)
    testing.expect_value(t, publication_validate(&candidate),
        Publication_Status.Invalid_Bounds)
}

// Verify invalid replacement preserves the last good protected generation.
@(test)
protected_publication_preserves_last_good_value :: proc(t: ^testing.T) {
    protected: Protected_Publication
    testing.expect_value(t, protected_publish(&protected, 800, 600, false),
        Publication_Status.Ok)
    testing.expect_value(t,
        protected_publish(&protected,
            transmute(f64)u64(0x7ff8000000000000), 600, true),
        Publication_Status.Invalid_Bounds)
    snapshot: Static_Publication
    testing.expect(t, protected_snapshot(&protected, &snapshot))
    testing.expect_value(t, snapshot.generation, 1)
    testing.expect(t, !snapshot.window_focused)
    testing.expect_value(t, protected_publish(&protected, 800, 600, false),
        Publication_Status.Ok)
    testing.expect(t, protected_snapshot(&protected, &snapshot))
    testing.expect_value(t, snapshot.generation, 1)
    protected_close(&protected)
    testing.expect(t, !protected_snapshot(&protected, &snapshot))
}

// Verify meaningful host bounds and focus changes advance publication generations.
@(test)
protected_publication_tracks_bounds_and_host_focus :: proc(t: ^testing.T) {
    protected: Protected_Publication
    testing.expect_value(t, protected_publish(&protected, 800, 600, false),
        Publication_Status.Ok)
    snapshot: Static_Publication
    testing.expect(t, protected_snapshot(&protected, &snapshot))
    testing.expect_value(t, snapshot.generation, 1)
    testing.expect_value(t, protected_publish(&protected, 1024, 768, false),
        Publication_Status.Ok)
    testing.expect(t, protected_snapshot(&protected, &snapshot))
    testing.expect_value(t, snapshot.generation, 2)
    testing.expect_value(t, snapshot.root_bounds.x1, f64(1024))
    testing.expect_value(t, protected_publish(&protected, 1024, 768, true),
        Publication_Status.Ok)
    testing.expect(t, protected_snapshot(&protected, &snapshot))
    testing.expect_value(t, snapshot.generation, 3)
    testing.expect(t, snapshot.window_focused)
}
