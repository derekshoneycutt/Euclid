#+test
package terminalview

import viewterminalmodel "model"
import native "../native"

import "core:testing"

// Verify anchor/head ordering picks the earlier position first, either order.
@(test)
terminal_test_selection_ordered :: proc(t: ^testing.T) {
    a: viewterminalmodel.Terminal_View_Position = {
        line = 1,
        byte_offset = 3,
    }
    b: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 0,
    }

    start, end := terminal_selection_ordered(a, b)
    testing.expect_value(t, start, a)
    testing.expect_value(t, end, b)

    start, end = terminal_selection_ordered(b, a)
    testing.expect_value(t, start, a)
    testing.expect_value(t, end, b)
}

// Verify same-line ordering compares byte offsets when lines are equal.
@(test)
terminal_test_selection_ordered_same_line :: proc(t: ^testing.T) {
    a: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 5,
    }
    b: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 2,
    }

    start, end := terminal_selection_ordered(a, b)
    testing.expect_value(t, start, b)
    testing.expect_value(t, end, a)
}

// Verify a single-line selection composes the exact byte sub-range.
@(test)
terminal_test_compose_selection_text_single_line :: proc(t: ^testing.T) {
    lines: []string = {"hello world"}
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 6,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 11,
    }

    testing.expect_value(t, terminal_compose_selection_text(lines, start, end), "world")
}

// Verify a multi-line selection joins partial first/last lines and full middle lines.
@(test)
terminal_test_compose_selection_text_multi_line :: proc(t: ^testing.T) {
    lines: []string = {"first line", "middle", "last line"}
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 6,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 4,
    }

    testing.expect_value(
        t, terminal_compose_selection_text(lines, start, end), "line\nmiddle\nlast")
}

// Verify out-of-range byte offsets clamp instead of producing invalid slices.
@(test)
terminal_test_compose_selection_text_clamps_offsets :: proc(t: ^testing.T) {
    lines: []string = {"abc"}
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = -5,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 99,
    }

    testing.expect_value(t, terminal_compose_selection_text(lines, start, end), "abc")
}

// Verify leading blank/virtual lines are skipped so copied text starts at
// the first real content, rather than including empty leading lines.
@(test)
terminal_test_compose_selection_text_skips_leading_blank :: proc(t: ^testing.T) {
    lines: []string = {"", "", "hello", "world"}
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 0,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 3,
        byte_offset = 5,
    }

    testing.expect_value(
        t, terminal_compose_selection_text(lines, start, end), "hello\nworld")
}

// Verify a selection made entirely of blank/virtual lines composes to empty text.
@(test)
terminal_test_compose_selection_text_entirely_blank :: proc(t: ^testing.T) {
    lines: []string = {"real", "", ""}
    start: viewterminalmodel.Terminal_View_Position = {
        line = 1,
        byte_offset = 0,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 0,
    }

    testing.expect_value(t, terminal_compose_selection_text(lines, start, end), "")
}

// Verify a partial last-line span does not reach that line's end.
@(test)
terminal_test_selection_span_for_line_partial :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 0,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 3,
    }

    span := terminal_selection_span_for_line(start, end, 0, 11)
    testing.expect(t, span.has_selection)
    testing.expect(t, !span.covers_trailing_gap)
}

// Verify a middle line spanning a multi-line selection reaches its own end.
@(test)
terminal_test_selection_span_for_line_middle_reaches_end :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 3,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 2,
    }

    span := terminal_selection_span_for_line(start, end, 1, 6)
    testing.expect(t, span.has_selection)
    testing.expect(t, span.covers_trailing_gap)
    testing.expect_value(t, span.start, 0)
    testing.expect_value(t, span.end, 6)
}

// Verify a fully-covered blank interior line still highlights as selected.
@(test)
terminal_test_selection_span_for_line_blank_interior :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 3,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 2,
    }

    span := terminal_selection_span_for_line(start, end, 1, 0)
    testing.expect(t, span.has_selection)
    testing.expect(t, span.covers_trailing_gap)
}

// Verify a non-last line whose own start is past its real end (virtual
// blank space) still selects and extends onward, rather than collapsing.
@(test)
terminal_test_selection_span_for_line_virtual_start_non_last :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 10,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 5,
        byte_offset = 3,
    }

    span := terminal_selection_span_for_line(start, end, 2, 5)
    testing.expect(t, span.has_selection)
    testing.expect(t, span.covers_trailing_gap)
    testing.expect_value(t, span.start, 10)
}

// Verify the final line stops exactly at its own end offset, even virtual,
// rather than being forced to the full viewport width.
@(test)
terminal_test_selection_span_for_line_virtual_end_last_line :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 10,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 5,
        byte_offset = 12,
    }

    span := terminal_selection_span_for_line(start, end, 5, 8)
    testing.expect(t, span.has_selection)
    testing.expect(t, !span.covers_trailing_gap)
    testing.expect_value(t, span.end, 12)
}

// Verify a line entirely outside the selection's line range is unselected.
@(test)
terminal_test_selection_span_for_line_outside_range :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 1,
        byte_offset = 0,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 2,
    }

    span := terminal_selection_span_for_line(start, end, 0, 5)
    testing.expect(t, !span.has_selection)
}

// Verify the selection's final line never covers the trailing gap below it.
@(test)
terminal_test_selection_span_for_line_last_line_no_gap :: proc(t: ^testing.T) {
    start: viewterminalmodel.Terminal_View_Position = {
        line = 0,
        byte_offset = 3,
    }
    end: viewterminalmodel.Terminal_View_Position = {
        line = 2,
        byte_offset = 2,
    }

    span := terminal_selection_span_for_line(start, end, 2, 6)
    testing.expect(t, span.has_selection)
    testing.expect(t, !span.covers_trailing_gap)
}

// Verify virtual-row selection forwards the live encoder into its highlight draw.
@(test)
terminal_test_virtual_selection_draw_uses_layout_encoder :: proc(t: ^testing.T) {
    vertices: [4]native.Draw_Vertex
    indices: [6]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    layout: Terminal_Draw_Layout = {
        encoder = &encoder,
        line_height = 20,
        line_count = 0,
        selection = {
            start = {
                line = 0,
                byte_offset = 0,
            },
            end = {
                line = 2,
                byte_offset = 0,
            },
            right_edge_x = 80,
        },
        theme = {
            selection_background = {10, 20, 30, 255},
        },
    }

    terminal_draw_virtual_selection_rows({}, layout, {5, 5})

    testing.expect_value(t, encoder.vertex_count, 4)
    testing.expect_value(t, encoder.index_count, 6)
    testing.expect_value(t, vertices[0].position.x, f32(5))
    testing.expect_value(t, vertices[2].position.x, f32(80))
}
