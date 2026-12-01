package dynview_layout

import dynviewmodel "../model"

import storage "../../core/storage"

import "core:mem"
import "core:testing"

// Initialize bounded line storage for measured greedy tests.
document_greedy_test_lines :: proc(
    t: ^testing.T,
    arena: ^storage.Arena_Owner) ->
        storage.Bounded_Element_Builder(dynviewmodel.Dynview_Document_Layout_Line) {

    testing.expect(t, storage.arena_owner_init(arena, 64*uint(mem.Kilobyte)))
    builder: storage.Bounded_Element_Builder(
        dynviewmodel.Dynview_Document_Layout_Line)
    testing.expect_value(t, storage.bounded_element_builder_init(
        &builder, dynviewmodel.DYNVIEW_MAX_DOCUMENT_LAYOUT_LINES, arena),
        storage.Bounded_Builder_Status.Ok)
    return builder
}

// Verify shaped widths choose the last legal breakpoint that fits.
@(test)
document_greedy_breaks_at_last_fitting_glue :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [5]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 40,
        },
        {
            kind = .Glue,
            width = 5,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 70,
        },
        {
            kind = .Glue,
            width = 5,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 20,
        },
    }

    status := document_greedy_break(nodes[:], 3, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 2)
    testing.expect_value(t, lines.storage[0].node_start, 0)
    testing.expect_value(t, lines.storage[0].node_count, 1)
    testing.expect_value(t, lines.storage[0].width, f32(40))
    testing.expect_value(t, lines.storage[1].node_start, 2)
    testing.expect_value(t, lines.storage[1].width, f32(95))
}

// Keep a fitting word when its following space would exceed the measure.
@(test)
document_greedy_breaks_after_fitting_word :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [5]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 30,
        },
        {
            kind = .Glue,
            width = 10,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 60,
        },
        {
            kind = .Glue,
            width = 10,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 20,
        },
    }

    status := document_greedy_break(nodes[:], 0, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 2)
    testing.expect_value(t, lines.storage[0].width, f32(100))
    testing.expect_value(t, lines.storage[0].node_count, 3)
    testing.expect_value(t, lines.storage[1].width, f32(20))
    testing.expect_value(t, lines.storage[0].adjustment_ratio, f32(0))
}

// An oversized unbreakable word does not consume subsequent words.
@(test)
document_greedy_breaks_after_oversized_word :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [3]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 120,
        },
        {
            kind = .Glue,
            width = 10,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 20,
        },
    }

    status := document_greedy_break(nodes[:], 0, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 2)
    testing.expect(t, lines.storage[0].overfull)
    testing.expect_value(t, lines.storage[0].width, f32(120))
    testing.expect_value(t, lines.storage[1].width, f32(20))
}

// Trailing glue before an explicit break must not create an extra empty line.
@(test)
document_greedy_forced_break_after_overflowing_glue :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [4]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 100,
        },
        {
            kind = .Glue,
            width = 10,
            break_allowed = true,
        },
        {
            kind = .Forced_Break,
        },
        {
            kind = .Box,
            width = 20,
        },
    }

    status := document_greedy_break(nodes[:], 0, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 2)
    testing.expect_value(t, lines.storage[0].width, f32(100))
    testing.expect_value(t, lines.storage[1].width, f32(20))
}

// A leading optional break must not publish an empty line before an oversized box.
@(test)
document_greedy_ignores_leading_penalty_break :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [2]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Penalty,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 120,
        },
    }

    status := document_greedy_break(nodes[:], 0, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 1)
    testing.expect(t, lines.storage[0].overfull)
}

// Verify one atomic box wider than the measure becomes an explicit overfull line.
@(test)
document_greedy_marks_oversized_box_overfull :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [1]dynviewmodel.Dynview_Document_Layout_Node = {{
        kind = .Box,
        width = 140,
    }}

    status := document_greedy_break(nodes[:], 0, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 1)
    testing.expect(t, lines.storage[0].overfull)
    testing.expect_value(t, lines.storage[0].width, f32(140))
}

// Verify nonbreaking glue keeps adjacent boxes together on one overfull line.
@(test)
document_greedy_preserves_nonbreaking_sequences :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [3]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 40,
        },
        {
            kind = .Glue,
            width = 10,
            break_allowed = false,
        },
        {
            kind = .Box,
            width = 40,
        },
    }

    status := document_greedy_break(nodes[:], 0, 70, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 1)
    testing.expect_value(t, lines.storage[0].node_count, 3)
    testing.expect_value(t, lines.storage[0].width, f32(90))
    testing.expect(t, lines.storage[0].overfull)
}

// Verify an explicit forced break terminates the current measured line.
@(test)
document_greedy_honors_forced_breaks :: proc(t: ^testing.T) {
    arena: storage.Arena_Owner
    lines := document_greedy_test_lines(t, &arena)
    defer storage.arena_owner_destroy(&arena)
    nodes: [3]dynviewmodel.Dynview_Document_Layout_Node = {
        {
            kind = .Box,
            width = 20,
        },
        {
            kind = .Forced_Break,
            break_allowed = true,
        },
        {
            kind = .Box,
            width = 30,
        },
    }

    status := document_greedy_break(nodes[:], 3, 100, &lines)

    testing.expect_value(t, status, storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, lines.count, 2)
    testing.expect_value(t, lines.storage[0].node_count, 1)
    testing.expect_value(t, lines.storage[1].node_start, 2)
    testing.expect_value(t, lines.storage[1].block_index, 3)
}
