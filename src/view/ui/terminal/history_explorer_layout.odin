package uiterminal

import geometry "../../../core/geometry"
import coretext "../../../core/text"
import terminalview "../../terminal"
import viewterminalmodel "../../terminal/model"
import "core:math"

// Prepared regions shared by explorer drawing, hit testing, and accessibility.
Terminal_Explorer_Layout :: struct {
    bounds: geometry.Rectangle,
    query: geometry.Rectangle,
    query_text: geometry.Rectangle,
    list: geometry.Rectangle,
    preview: geometry.Rectangle,
    preview_text: geometry.Rectangle,
    status: geometry.Rectangle,
    hints: geometry.Rectangle,
    source_width: f32,
    mode_x: f32,
    age_x: f32,
    row_capacity: int,
    preview_rows: int,
    preview_columns: int,
    query_start: int,
    compact: bool,
}

// Explorer UI uses the full padded panel, not the VT grid's whole-cell viewport.
terminal_explorer_draw_layout :: proc(
    draw: terminalview.Terminal_Draw_Layout,
    bounds: geometry.Rectangle) -> terminalview.Terminal_Draw_Layout {
    result := draw
    result.padded_bounds = terminalview.terminal_padded_bounds(bounds)
    return result
}

// Prepare the query and candidate-list bands for one noncompact explorer.
terminal_explorer_prepare_query_and_list :: proc(
    result: ^Terminal_Explorer_Layout, pitch, cell: f32, rows: int,
    query_label: string) {
    bounds := result^.bounds
    result^.query = {
        x = bounds.x,
        y = bounds.y,
        width = bounds.width,
        height = pitch,
    }
    label_width := min(f32(coretext.text_grapheme_column(
        query_label, len(query_label))) * cell, bounds.width / 2)
    result^.query_text = {
        x = bounds.x + label_width,
        y = bounds.y,
        width = bounds.width - label_width,
        height = pitch,
    }
    result^.list = {
        x = bounds.x,
        y = bounds.y + 2*pitch,
        width = bounds.width,
        height = f32(rows)*pitch,
    }
}

// Prepare the status, preview, and hint bands below the candidate list.
terminal_explorer_prepare_lower_regions :: proc(
    result: ^Terminal_Explorer_Layout, pitch, cell: f32, preview_lines: int) {
    bounds := result^.bounds
    result^.status = {
        x = bounds.x,
        y = result^.list.y + result^.list.height,
        width = bounds.width,
        height = pitch,
    }
    result^.preview = {
        x = bounds.x,
        y = result^.status.y + pitch,
        width = bounds.width,
        height = bounds.y + bounds.height - pitch / 2 - (result^.status.y + pitch),
    }
    result^.preview_text = {
        x = bounds.x + cell,
        y = result^.preview.y + pitch / 2,
        width = bounds.width - 2*cell,
        height = f32(preview_lines - 1)*pitch,
    }
    result^.hints = {
        x = bounds.x + cell,
        y = bounds.y + bounds.height - pitch,
        width = bounds.width - 2*cell,
        height = pitch,
    }
}

// Reserve stable whole-line regions without changing the Terminal's native geometry.
terminal_explorer_layout :: proc(
    draw: terminalview.Terminal_Draw_Layout,
    query_label: string) -> Terminal_Explorer_Layout {
    bounds := draw.padded_bounds
    pitch := max(f32(1), draw.line_height)
    cell := max(f32(1), draw.column_width)
    lines := int(bounds.height / pitch)
    result: Terminal_Explorer_Layout = {
        bounds = bounds,
        compact = lines < 9 || bounds.width < 36*cell,
    }
    if result.compact {
        return result
    }
    preview_lines := max(3, lines / 3)
    rows := lines - preview_lines - 4
    terminal_explorer_prepare_query_and_list(
        &result, pitch, cell, rows, query_label)
    terminal_explorer_prepare_lower_regions(
        &result, pitch, cell, preview_lines)
    result.row_capacity = rows
    result.preview_rows = preview_lines - 1
    result.preview_columns = max(1, int(result.preview_text.width / cell) - 7)
    result.age_x = bounds.x + bounds.width - 7*cell
    result.mode_x = result.age_x - 8*cell
    result.source_width = result.mode_x - bounds.x - 3*cell
    return result
}

// Keep the selected row visible only when selection changes, not on independent wheels.
terminal_explorer_reveal_selection :: proc(
    explorer: ^viewterminalmodel.History_Explorer_State,
    layout: Terminal_Explorer_Layout) {
    if explorer.help != .None {
        return
    }
    maximum := max(0, explorer^.row_count - layout.row_capacity)
    if explorer^.selected_index != explorer^.list_visible_selection {
        if explorer^.selected_index < explorer^.list_scroll_rows {
            explorer^.list_scroll_rows = explorer^.selected_index
        } else if explorer^.selected_index >=
            explorer^.list_scroll_rows + layout.row_capacity {
            explorer^.list_scroll_rows =
                explorer^.selected_index - layout.row_capacity + 1
        }
        explorer^.list_visible_selection = explorer^.selected_index
    }
    explorer^.list_scroll_rows = clamp(explorer^.list_scroll_rows, 0, maximum)
}

// Return the exact prepared rectangle for a visible candidate row.
terminal_explorer_row_rect :: proc(
    layout: Terminal_Explorer_Layout, visible_index: int,
    line_height: f32) -> geometry.Rectangle {
    return {
        x = layout.list.x,
        y = layout.list.y + f32(visible_index)*line_height,
        width = layout.list.width,
        height = line_height,
    }
}

// Map a list hit through its independent working-page scroll offset.
terminal_explorer_hit_row :: proc(
    layout: Terminal_Explorer_Layout, point: geometry.Vector2,
    scroll_rows, row_count: int, pitch: f32) -> int {
    if layout.compact || !geometry.rectangle_contains(layout.list, point) ||
       point.y >= layout.list.y + layout.list.height ||
       point.x >= layout.list.x + layout.list.width {
        return -1
    }
    index := scroll_rows + int(math.floor((point.y - layout.list.y) / pitch))
    return index if index >= 0 && index < row_count else -1
}

// Scroll the unboxed query horizontally just enough to expose its committed caret.
terminal_explorer_query_start :: proc(
    text: string, cursor, columns: int) -> int {
    column := coretext.text_grapheme_column(text, cursor)
    target := max(0, column - max(1, columns) + 1)
    return coretext.text_grapheme_boundary_for_column(text, target)
}
