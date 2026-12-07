package terminalview

import native "../native"
import viewterminalmodel "model"
import termgrid "../../terminal/grid"
import termemulator "../../terminal/emulator"
import termattachment "../../terminal/attachment"
import termhist "../../terminal/history"
import termmodel "../../terminal/model"
import termpalette "../../terminal/palette"
import termshellintegration "../../terminal/shell_integration"
import geometry "../../core/geometry"
import input "../input"
import font "../font"
import fmt "core:fmt"
import math "core:math"
import strings "core:strings"
import utf8 "core:unicode/utf8"
import viewtext "../ui/text"

Terminal_Shaped_Glyph_Quad :: struct {
    destination: geometry.Rectangle,
    uv: geometry.Rectangle,
    valid: bool,
}

//   Append streamed ANSI output through the bounded terminal interpreter.
//
// Notes:
//   - Supports reset, bold, italic, underline, normal/bright foreground
//     colors, and default foreground restoration.
//   - Consumes unsupported ANSI SGR parameters without exposing escape bytes.
//   - A bare `\r` (not part of `\r\n`) discards the runs written so far on
//     the current logical line, simulating progress-bar/spinner overwrite;
//     the current SGR style carries over across the reset.
//   - The active SGR style and any escape sequence left unterminated at the
//     end of `text` both persist on `term` across calls, since a streamed
//     evaluation delivers `text` in arbitrarily-cut chunks that can split a
//     sequence or leave a color open mid-chunk.
//
// Parameters:
//   - term: Terminal state owning the bounded output interpreter and grid.
//   - text: Arbitrarily chunked terminal byte stream to interpret.
//
// Side effects:
//   - Marks output started and mutates interpreter, grid, scrollback, title, and parser
//     diagnostics according to the received terminal stream.
terminal_append_ansi_output :: proc(
    term: ^viewterminalmodel.Terminal_State, text: string,
    producer: termmodel.Terminal_Producer = {}) {
    if term == nil || term.history == nil {
        return
    }
    termemulator.interpreter_write(&term.output_interpreter, text, producer)
    if producer.kind != .None {
        term.output_producer = producer
    }
    term.output_started = true
}

//   Append one line of plain text to the terminal's scrollback, splitting it on any
//   embedded newlines so each becomes its own logical line.
//
// Notes:
//   - Output-run grouping only splits on a run's own trailing newline, not
//     embedded ones, so a multi-line result must be appended one line at a
//     time to render and select correctly.
//
// Parameters:
//   - term: The terminal state field owned by the caller.
//   - text: The text to append; may contain `\n` for multiple lines.
//
// Side effects:
//   - Appends one white output run per line via termhist.
terminal_append_output_line :: proc(
    term: ^viewterminalmodel.Terminal_State, text: string) {
    if term == nil || term.history == nil {
        return
    }

    term.output_started = true
    termemulator.interpreter_write(&term.output_interpreter, text)
    termemulator.interpreter_write(&term.output_interpreter, "\n")
}

// Compute the initial vertical offset, following newly grown content to the bottom.
//
// Parameters:
//   - term: Terminal state carrying the prior frame's scroll metrics.
//   - padded_bounds: Visible scroll viewport after terminal padding.
//   - content_height: Current total terminal content height in pixels.
//
// Returns:
//   - Prior offset unless content height increased beyond the previous frame.
terminal_initial_scroll_offset :: proc(
    term: ^viewterminalmodel.Terminal_State, padded_bounds: geometry.Rectangle,
    content_height: f32) -> f32 {
    offset_y := term.scroll_offset_y
    if content_height > term.scroll_content_height {
        offset_y = content_height - padded_bounds.height
    }
    return offset_y
}

// Resolve the active or synchronized grid row containing an output cursor.
terminal_output_cursor_cells :: proc(
    term: ^viewterminalmodel.Terminal_State, cursor: termgrid.Cursor) ->
        ([]termgrid.Cell, bool) {
    if term.synchronized_output.active {
        return termgrid.display_checkpoint_grid_row(
            &term.synchronized_output.checkpoint, cursor.row)
    }
    if cursor.row < 0 || cursor.row >= len(term.output_grid.rows) {
        return nil, false
    }
    return term.output_grid.rows[cursor.row].cells, true
}

//   Resolve the active grid cursor into combined scrollback/output coordinates.
//
// Parameters:
//   - term: Terminal state carrying interpreter visibility and active-grid cursor state.
//   - terminal_focused: Whether the cursor should use its focused filled presentation.
//
// Returns:
//   - A visible cursor presentation with combined line, column, width, and style, or
//     an empty presentation when output cursor rendering is not applicable.
terminal_output_cursor_presentation :: proc(
    term: ^viewterminalmodel.Terminal_State,
    terminal_focused: bool = true) -> Terminal_Output_Cursor_Presentation {
    if term == nil || terminal_prompt_visible(term) {
        return {}
    }
    output_started := term.output_started
    cursor := term.output_grid.cursor
    cursor_visible := term.output_interpreter.cursor_visible
    if term.synchronized_output.active {
        output_started = term.synchronized_output.captured_output_started
        cursor = term.synchronized_output.checkpoint.grid_cursor
        cursor_visible = term.synchronized_output.captured_cursor_visible
    }
    if !output_started || !cursor_visible {
        return {}
    }
    cells, ok := terminal_output_cursor_cells(term, cursor)
    if !ok || cursor.column < 0 || cursor.column >= len(cells) {
        return {}
    }
    width := 1
    cell := &cells[cursor.column]
    if !cell.continuation && cell.grapheme_len > 0 {
        width = max(int(cell.width), 1)
    }
    return {
        visible = true,
        style = .Filled if terminal_focused else .Outline,
        line = terminal_visible_scrollback_count(term) + cursor.row,
        column = cursor.column,
        width = width,
    }
}

//   Resolve terminal geometry, font, and ordered selection for one frame.
//
// Parameters:
//   - term: Terminal state supplying geometry, content, cursor, and selection state.
//   - font_resolver: Borrowing capability for the regular terminal font.
//   - bounds: Full terminal panel bounds before semantic padding and geometry limits.
//
// Returns:
//   - Frame-local layout metrics and ordered selection used by terminal drawing.
terminal_draw_layout :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    bounds: geometry.Rectangle,
    theme: Terminal_Draw_Theme) -> Terminal_Draw_Layout {
    padded_bounds := terminal_accepted_padded_bounds(term, bounds)
    regular := terminal_font_resolve(font_resolver, .Regular)
    font_size := terminal_font_size(term.text_size_percent)
    column_width := terminal_column_width(regular, term.text_size_percent)
    line_height := font_size + terminal_line_spacing(term.text_size_percent)
    content := terminal_draw_content_state(term, column_width, line_height)
    selection_start, selection_end := terminal_selection_ordered(
        term.view_selection_anchor, term.view_selection_head)
    return {
        padded_bounds = padded_bounds,
        line_height = line_height,
        font_size = font_size,
        column_width = column_width,
        text_size_percent = term.text_size_percent,
        line_count = content.line_count,
        prompt_visible = content.prompt_visible,
        content_height = content.content_height,
        selection = {
            start = selection_start,
            end = selection_end,
            right_edge_x = padded_bounds.x + padded_bounds.width,
        },
        regular = regular,
        theme = theme,
    }
}

// Compute the row count and clipped height required by terminal content and cursor state.
terminal_draw_content_state :: proc(
    term: ^viewterminalmodel.Terminal_State,
    column_width, line_height: f32) -> Terminal_Draw_Content_State {
    line_count := terminal_line_count(term)
    prompt_visible := terminal_prompt_visible(term)
    prompt_line_count := 0
    if prompt_visible {
        prompt_line_count = terminal_live_input_line_count(term)
    }
    content_line_count := line_count + prompt_line_count
    output_cursor := terminal_output_cursor_presentation(term)
    if output_cursor.visible {
        content_line_count = max(content_line_count, output_cursor.line + 1)
    }
    content_height := f32(content_line_count) * line_height
    content_height = max(content_height, terminal_raster_content_height(
        term, column_width, line_height))
    return {
        line_count = line_count,
        prompt_visible = prompt_visible,
        content_height = content_height,
    }
}

// Draw the grapheme inverted inside one filled output cursor.
terminal_draw_output_cursor_glyph :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    presentation: Terminal_Output_Cursor_Presentation, position: geometry.Vector2,
    layout: Terminal_Draw_Layout) {
    cells, ok := terminal_output_row(term, presentation.line)
    if !ok || presentation.column >= len(cells) {
        return
    }
    cell := &cells[presentation.column]
    if cell.continuation || cell.grapheme_len == 0 {
        return
    }
    key := terminal_font_key_for_cell(cell.style)
    _ = terminal_draw_shaped_output_run({
        encoder = layout.encoder,
        resolver = font_resolver,
        cells = cells[presentation.column:presentation.column + 1],
        start_column = 0,
        position = position,
        column_width = layout.column_width,
        key = key,
        color = layout.theme.cursor_foreground,
    })
}

//   Draw the active ANSI output-grid cursor after its row and selection overlays.
//
// Parameters:
//   - term: Terminal state supplying the active cursor cell for filled rendering.
//   - font_resolver: Borrowing capability for regular and styled cursor-cell fonts.
//   - presentation: Resolved visibility, style, combined position, and semantic width.
//   - origin: Top-left draw origin of the combined terminal content.
//   - line_height: Pixel pitch between terminal rows.
//
// Side effects:
//   - Encodes a rectangle and optional inverted cursor glyph.
terminal_draw_output_cursor :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    presentation: Terminal_Output_Cursor_Presentation,
    layout: Terminal_Draw_Layout, origin: geometry.Vector2) {
    if !presentation.visible {
        return
    }
    previous := layout.encoder^.ink_sink
    native.draw_encoder_set_ink_sink(layout.encoder, {})
    defer native.draw_encoder_set_ink_sink(layout.encoder, previous)
    column_width := layout.column_width
    position: geometry.Vector2 = {
        origin.x + f32(presentation.column) * column_width,
        origin.y + f32(presentation.line) * layout.line_height,
    }
    cursor_color := terminal_packed_color(
        termpalette.terminal_palette_cursor_rgba(
            &term.output_interpreter.title_state.palette))
    if !term.output_interpreter.title_state.palette.cursor_overridden {
        cursor_color = layout.theme.default_foreground
    }
    if presentation.style == .Outline {
        _ = native.draw_encoder_rectangle_outline(layout.encoder, {
            x = position.x,
            y = position.y,
            width = f32(presentation.width) * column_width,
            height = layout.font_size,
        }, 1, cursor_color)
        return
    }
    _ = native.draw_encoder_rectangle(layout.encoder, {
        x = position.x,
        y = position.y,
        width = f32(presentation.width) * column_width,
        height = layout.font_size,
    }, cursor_color)
    terminal_draw_output_cursor_glyph(
        term, font_resolver, presentation, position, layout)
}

//   Draw every materialized output row and its selection overlay.
//
// Parameters:
//   - term: Terminal state supplying rows and active selection state.
//   - font_resolver: Borrowing capability for semantic output fonts.
//   - layout: Frame-local line, spacing, selection, and regular-font metrics.
//   - origin: Top-left draw origin of the combined terminal content.
//
// Side effects:
//   - Issues row glyph and active-selection draw commands in display order.
terminal_draw_output_rows :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    draw: Terminal_Draw_Content_Context) {

    for index in 0..<draw.layout.line_count {
        line_position: geometry.Vector2 = {
            draw.origin.x, draw.origin.y + f32(index) * draw.layout.line_height}
        if line_position.y + draw.layout.line_height < draw.layout.padded_bounds.y ||
            line_position.y >
                draw.layout.padded_bounds.y + draw.layout.padded_bounds.height {
            continue
        }
        if cells, ok := terminal_output_row(term, index); ok {
            shaping_allowed := terminal_output_row_shaping_allowed(
                term, index, draw.layout.selection)
            row: Terminal_Shaped_Output_Context = {
                encoder = draw.encoder,
                resolver = font_resolver,
                cells = cells,
                position = line_position,
                palette = &term.output_interpreter.title_state.palette,
                column_width = draw.layout.column_width,
                theme = draw.layout.theme,
            }
            if !terminal_draw_syntax_history_row(term, index, row, shaping_allowed) {
                terminal_draw_output_row(row, shaping_allowed)
            }
            if draw.hyperlink_hover.kind != .None &&
                draw.hyperlink_hover.line == index {
                terminal_draw_link_hover(row, draw.hyperlink_hover)
            }
        }
        terminal_draw_line_selection(
            term, font_resolver, index, draw.layout, line_position)
    }
}

// Resolve a command completion status to one restrained gutter-mark color.
terminal_command_status_color :: proc(status: i32) -> Color {
    return Color{0x38, 0x98, 0x26, 0xFF} if status == 0 else
        Color{0xCB, 0x3C, 0x33, 0xFF}
}

// Draw retained command completion outcomes without inserting terminal text.
terminal_draw_command_statuses :: proc(
    term: ^viewterminalmodel.Terminal_State, layout: Terminal_Draw_Layout,
    origin: geometry.Vector2) {
    count := termshellintegration.shell_command_block_count(term.shell_integration)
    for index in 0..<count {
        block, present := termshellintegration.shell_command_block(
            term.shell_integration, index)
        if !present || .Finished not_in block.present || !block.status_present {
            continue
        }
        position, found := terminal_semantic_view_position(term, block.finished)
        if !found {
            continue
        }
        _ = native.draw_encoder_rectangle(layout.encoder, {
            x = origin.x,
            y = origin.y + f32(position.line) * layout.line_height + 3,
            width = 2,
            height = layout.font_size - 6,
        }, terminal_command_status_color(block.status))
    }
}

// Draw the active local command-search query as a compact bottom status strip.
terminal_draw_command_search :: proc(
    term: ^viewterminalmodel.Terminal_State, resolver: font.Font_Resolver,
    encoder: ^native.Draw_Encoder,
    bounds: geometry.Rectangle, theme: Terminal_Draw_Theme) {
    shell := term.shell_integration
    if shell == nil || !shell.search_editing {
        return
    }
    query := string(shell.search_query[:shell.search_query_byte_count])
    font_size := terminal_font_size(encoder^.ui_text_size_percent)
    height := font_size + 6 * terminal_text_scale_factor(
        encoder^.ui_text_size_percent)
    position: geometry.Vector2 = {bounds.x + 4, bounds.y + bounds.height - height + 3}
    background := theme.cursor_foreground
    _ = native.draw_encoder_rectangle(encoder, {
        x = bounds.x,
        y = bounds.y + bounds.height - height,
        width = bounds.width,
        height = height,
    }, background)
    text := fmt.tprintf("find: %s", query)
    _ = terminal_draw_shaped_prompt_span({
        encoder = encoder,
        resolver = resolver,
        key = .Regular,
        text = text,
        position = position,
        color = theme.default_foreground,
    })
}

//   Find the combined presented line for one stable logical-row identity.
//
// Returns:
//   - Zero-based line and true, or zero and false when the row is not presented.
terminal_raster_line :: proc(
    term: ^viewterminalmodel.Terminal_State, logical_row: i64) -> (int, bool) {
    if term == nil {
        return 0, false
    }
    line_count := terminal_visible_scrollback_count(term)
    line_count += len(term.synchronized_output.checkpoint.grid_rows) if
        term.synchronized_output.active else len(term.output_grid.rows)
    for line in 0..<line_count {
        candidate, found := terminal_output_logical_row(term, line)
        if found && candidate == logical_row {
            return line, true
        }
    }
    return 0, false
}

//   Resolve and validate one placement's source rectangle against intrinsic metrics.
terminal_raster_source :: proc(
    geometry: termattachment.Placement_Geometry,
    metrics: termattachment.Intrinsic_Metrics) ->
    (termattachment.Pixel_Rectangle, bool) {
    source := geometry.source
    if source.width == 0 && source.height == 0 {
        source = {
            width = metrics.width,
            height = metrics.height,
        }
    }
    valid := source.x >= 0 && source.y >= 0 &&
        source.width > 0 && source.height > 0 &&
        source.x + source.width <= metrics.width &&
        source.y + source.height <= metrics.height
    return source, valid
}

//   Resolve one placement's positive pixel allocation from pixel, cell, or source size.
terminal_raster_allocation :: proc(
    placement_geometry: termattachment.Placement_Geometry,
    source: termattachment.Pixel_Rectangle,
    column_width, line_height: f32) -> geometry.Vector2 {
    width := f32(placement_geometry.pixel_width)
    height := f32(placement_geometry.pixel_height)
    if width <= 0 && placement_geometry.column_span > 0 {
        width = f32(placement_geometry.column_span) * column_width
    }
    if height <= 0 && placement_geometry.row_span > 0 {
        height = f32(placement_geometry.row_span) * line_height
    }
    if width <= 0 {
        width = f32(source.width)
    }
    if height <= 0 {
        height = f32(source.height)
    }
    return {width, height}
}

// Apply fit, centered, or fill sizing to mutable raster source and destination.
terminal_raster_apply_sizing :: proc(
    sizing: termattachment.Sizing_Mode, source: ^termattachment.Pixel_Rectangle,
    destination: ^termattachment.Render_Rectangle, allocation: geometry.Vector2) {
    source_ratio := f32(source.width) / f32(source.height)
    allocation_ratio := allocation.x / allocation.y
    if sizing == .Fit || sizing == .Intrinsic_Centered {
        scale := min(allocation.x / f32(source.width),
            allocation.y / f32(source.height))
        if sizing == .Intrinsic_Centered {
            scale = min(scale, 1)
        }
        destination.width = f32(source.width) * scale
        destination.height = f32(source.height) * scale
        destination.x += (allocation.x - destination.width) / 2
        destination.y += (allocation.y - destination.height) / 2
    } else if sizing == .Fill && source_ratio != allocation_ratio {
        if source_ratio > allocation_ratio {
            width := max(1, int(f32(source.height) * allocation_ratio))
            source.x += (source.width - width) / 2
            source.width = width
        } else {
            height := max(1, int(f32(source.width) / allocation_ratio))
            source.y += (source.height - height) / 2
            source.height = height
        }
    }
}

//   Resolve source crop and destination extent for one placement allocation.
//
// Returns:
//   - Complete positive geometry only when source and sizing policy are valid.
terminal_raster_geometry :: proc(
    placement: termattachment.Placement_Metadata,
    metrics: termattachment.Intrinsic_Metrics,
    anchor: geometry.Vector2,
    column_width, line_height: f32) -> Terminal_Raster_Geometry {
    geometry := placement.geometry
    source, source_valid := terminal_raster_source(geometry, metrics)
    if !source_valid {
        return {}
    }
    allocation := terminal_raster_allocation(
        geometry, source, column_width, line_height)
    destination: termattachment.Render_Rectangle = {
        x = anchor.x + f32(geometry.content_offset_x),
        y = anchor.y + f32(geometry.content_offset_y),
        width = allocation.x,
        height = allocation.y,
    }
    terminal_raster_apply_sizing(
        geometry.sizing, &source, &destination, allocation)
    return {
        source = source,
        destination = destination,
        valid = true,
    }
}

//   Report whether a placement belongs to one terminal raster layer.
terminal_raster_in_layer :: proc(z_index: i32, layer: Terminal_Raster_Layer) -> bool {
    return z_index < 0 if layer == .Behind_Text else z_index >= 0
}

// Collect the active live or synchronized placement snapshot for drawing.
terminal_collect_raster_placements :: proc(
    term: ^viewterminalmodel.Terminal_State,
    placements: []termattachment.Placement_Metadata) -> int {
    screen := termattachment.Screen_Identity.Alternate if
        term.output_interpreter.alternate_screen_active else .Primary
    if term.synchronized_output.active {
        screen = .Alternate if
            term.synchronized_output.captured_alternate_screen_active else .Primary
        return termattachment.placement_checkpoint_collect(
            &term.synchronized_output.checkpoint.placements, screen, placements)
    }
    return termattachment.placements_collect(
        term.synchronized_output.attachments, screen, placements)
}

// Draw one placement when its layer, row, metrics, and geometry resolve.
terminal_draw_raster :: proc(
    term: ^viewterminalmodel.Terminal_State, renderer: termattachment.Raster_Renderer,
    placement: termattachment.Placement_Metadata,
    draw: Terminal_Raster_Draw_Context) {
    if !terminal_raster_in_layer(placement.geometry.z_index, draw.layer) {
        return
    }
    line, found := terminal_raster_line(term, placement.geometry.logical_row)
    metrics, metrics_found := termattachment.attachment_metrics(
        term.synchronized_output.attachments, placement.attachment_id)
    if !found || !metrics_found {
        return
    }
    anchor: geometry.Vector2 = {
        draw.origin.x + f32(placement.geometry.column) * draw.column_width,
        draw.origin.y + f32(line) * draw.layout.line_height,
    }
    geometry := terminal_raster_geometry(
        placement, metrics, anchor, draw.column_width, draw.layout.line_height)
    if !geometry.valid {
        return
    }
    renderer.draw(renderer.user_data, {
        attachment_id = placement.attachment_id,
        source = geometry.source,
        destination = geometry.destination,
        clip = {
            x = draw.layout.padded_bounds.x,
            y = draw.layout.padded_bounds.y,
            width = draw.layout.padded_bounds.width,
            height = draw.layout.padded_bounds.height,
        },
        z_index = placement.geometry.z_index,
    })
}

// Return the lowest drawable raster edge in terminal content coordinates.
terminal_raster_content_height :: proc(
    term: ^viewterminalmodel.Terminal_State, column_width, line_height: f32) -> f32 {
    if term == nil {
        return 0
    }
    placements:
        [termattachment.DEFAULT_PLACEMENT_CAPACITY]termattachment.Placement_Metadata
    count := terminal_collect_raster_placements(term, placements[:])
    content_height: f32
    for placement in placements[:count] {
        line, found := terminal_raster_line(term, placement.geometry.logical_row)
        metrics, metrics_found := termattachment.attachment_metrics(
            term.synchronized_output.attachments, placement.attachment_id)
        if !found || !metrics_found {
            continue
        }
        geometry := terminal_raster_geometry(placement, metrics,
            {0, f32(line) * line_height}, column_width, line_height)
        if geometry.valid {
            content_height = max(content_height,
                geometry.destination.y + geometry.destination.height)
        }
    }
    return content_height
}

//   Draw one z-index partition of captured or live placements through a
//   display-owned renderer capability.
terminal_draw_rasters :: proc(
    term: ^viewterminalmodel.Terminal_State, renderer: termattachment.Raster_Renderer,
    layout: Terminal_Draw_Layout, origin: geometry.Vector2,
    layer: Terminal_Raster_Layer) {
    if renderer.draw == nil {
        return
    }
    placements:
        [termattachment.DEFAULT_PLACEMENT_CAPACITY]termattachment.Placement_Metadata
    count := terminal_collect_raster_placements(term, placements[:])
    column_width := layout.column_width
    draw: Terminal_Raster_Draw_Context = {
        layout = layout,
        origin = geometry.Vector2(origin),
        layer = layer,
        column_width = column_width,
    }
    for placement in placements[:count] {
        terminal_draw_raster(term, renderer, placement, draw)
    }
}

// Retain UI-owned scrolling results in terminal presentation state.
terminal_commit_scroll :: proc(
    term: ^viewterminalmodel.Terminal_State, offset_y, content_height: f32) {
    term.scroll_offset_y = offset_y
    term.scroll_content_height = content_height
}

// Draw terminal foreground overlays after output rows and rasters.
terminal_draw_foreground :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    layout: Terminal_Draw_Layout, origin: geometry.Vector2) {
    terminal_draw_output_cursor(
        term, font_resolver,
        terminal_output_cursor_presentation(term, layout.terminal_focused),
        layout, origin)
    if layout.prompt_visible {
        terminal_draw_prompt(
            term, font_resolver, layout,
            geometry.Vector2{origin.x,
                origin.y + f32(layout.line_count) * layout.line_height})
    }
    if term.view_selection_active {
        terminal_draw_virtual_selection_rows(
            font_resolver, layout, origin)
    }
}

// Draw terminal content at an origin established by the owning UI container.
//
// Parameters:
//   - term: The terminal state field owned by the caller.
//   - font_resolver: The borrowing capability for semantic font variants.
//   - raster_renderer: Display-owned raster rendering capability.
//   - draw: Prepared layout, UI-owned origin, bounds, and input frame.
//
// Side effects:
//   - Issues terminal raster, text, cursor, prompt, and search draw commands.
terminal_draw_content :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    raster_renderer: termattachment.Raster_Renderer,
    draw: Terminal_Draw_Content_Context) {
    origin := geometry.Vector2(draw.origin)
    terminal_draw_rasters(
        term, raster_renderer, draw.layout, origin, .Behind_Text)
    exclusions: []geometry.Rectangle = make([]geometry.Rectangle,
        termattachment.DEFAULT_PLACEMENT_CAPACITY, context.temp_allocator)
    previous := draw.encoder^.ink_sink
    excluded_count := terminal_foreground_raster_bounds(
        term, draw.layout, origin, raster_renderer, exclusions[:])
    draw.encoder^.ink_sink.excluded = exclusions[:excluded_count]
    terminal_draw_output_rows(term, font_resolver, draw)
    draw.encoder^.ink_sink = previous
    terminal_draw_command_statuses(term, draw.layout, origin)
    terminal_draw_rasters(
        term, raster_renderer, draw.layout, origin, .In_Front_Of_Text)
    terminal_draw_foreground(
        term, font_resolver, draw.layout, origin)
}

// terminal_foreground_raster_bounds excludes glyph samples covered by foreground attachments.
terminal_foreground_raster_bounds :: proc(
    term: ^viewterminalmodel.Terminal_State, layout: Terminal_Draw_Layout,
    origin: geometry.Vector2, renderer: termattachment.Raster_Renderer,
    output: []geometry.Rectangle) -> int {
    if renderer.draw == nil || layout.encoder^.ink_sink.record == nil {
        return 0
    }
    placements:
        [termattachment.DEFAULT_PLACEMENT_CAPACITY]termattachment.Placement_Metadata
    count := terminal_collect_raster_placements(term, placements[:])
    retained := 0
    for placement in placements[:count] {
        if !terminal_raster_in_layer(placement.geometry.z_index, .In_Front_Of_Text) {
            continue
        }
        line, found := terminal_raster_line(term, placement.geometry.logical_row)
        metrics, available := termattachment.attachment_metrics(
            term.synchronized_output.attachments, placement.attachment_id)
        if !found || !available {
            continue
        }
        anchor: geometry.Vector2 = {
            origin.x + f32(placement.geometry.column)*layout.column_width,
            origin.y + f32(line)*layout.line_height,
        }
        resolved := terminal_raster_geometry(
            placement, metrics, anchor, layout.column_width, layout.line_height)
        if resolved.valid && retained < len(output) {
            output[retained] = geometry.Rectangle(resolved.destination)
            retained += 1
        }
    }
    return retained
}

// Draw terminal overlays after the owning UI container closes its scissor region.
terminal_draw_overlays :: proc(
    term: ^viewterminalmodel.Terminal_State, resolver: font.Font_Resolver,
    layout: Terminal_Draw_Layout) {
    terminal_draw_command_search(
        term, resolver, layout.encoder,
        geometry.Rectangle(layout.padded_bounds), layout.theme)
}

//   Return wheel input reserved for local scrolling under current mouse modes.
//
// Parameters:
//   - term: Terminal state supplying negotiated mouse reporting mode.
//   - frame: Polled input frame containing wheel delta and mouse modifiers.
//
// Returns:
//   - Zero while the foreground session owns unshifted mouse reporting; otherwise the
//     frame's wheel delta for local scroll handling.
//   Shrink a rectangle by the terminal's edge padding on all sides.
//
// Parameters:
//   - bounds: The full rectangle the terminal is drawn within.
//
// Returns:
//   - The padded rectangle content is laid out and hit-tested within.
terminal_padded_bounds :: proc(
    bounds: geometry.Rectangle) -> geometry.Rectangle {
    return {
        x = bounds.x + TERMINAL_PADDING,
        y = bounds.y + TERMINAL_PADDING,
        width = bounds.width - TERMINAL_PADDING * 2,
        height = bounds.height - TERMINAL_PADDING * 2,
    }
}

//   Resolve the semantic cell rectangle within the padded terminal panel.
//
// Parameters:
//   - term: Terminal state carrying accepted cell dimensions and measured pitch.
//   - bounds: Full terminal panel bounds before padding and semantic clamping.
//
// Returns:
//   - Padded bounds clamped to accepted grid dimensions when geometry is measurable.
terminal_accepted_padded_bounds :: proc(
    term: ^viewterminalmodel.Terminal_State,
    bounds: geometry.Rectangle) -> geometry.Rectangle {
    padded := terminal_padded_bounds(bounds)
    if term.geometry.column_width <= 0 || term.geometry.line_height <= 0 {
        return padded
    }
    padded.width = min(padded.width,
        f32(term.geometry.dimensions.columns) * term.geometry.column_width)
    padded.height = min(padded.height,
        f32(term.geometry.dimensions.rows) * term.geometry.line_height)
    return padded
}

//   Resolve screen space into one-based coordinates of the live visible grid.
//
// Parameters:
//   - term: Terminal state carrying accepted dimensions and measured cell pitch.
//   - frame: Polled input frame whose screen-space pointer fields are preserved.
//   - bounds: Full terminal panel bounds used to resolve the semantic grid rectangle.
//
// Returns:
//   - A copy of the frame enriched with clamped one-based terminal coordinates,
//     inside-state, validity, and Shift-based foreground ownership.
terminal_resolve_mouse_frame :: proc(
    term: ^viewterminalmodel.Terminal_State, frame: input.Input_Frame,
    bounds: geometry.Rectangle) -> input.Input_Frame {
    result := frame
    if term == nil || term.geometry.column_width <= 0 ||
        term.geometry.line_height <= 0 ||
        term.geometry.dimensions.columns == 0 ||
        term.geometry.dimensions.rows == 0 {
        return result
    }
    padded := terminal_accepted_padded_bounds(term, bounds)
    mouse: geometry.Vector2 = {result.mouse_position.x, result.mouse_position.y}
    result.terminal_mouse_inside = geometry.rectangle_contains(padded, mouse)
    relative_x := math.clamp(mouse.x - padded.x, f32(0),
        math.max(padded.width - 1, f32(0)))
    relative_y := math.clamp(mouse.y - padded.y, f32(0),
        math.max(padded.height - 1, f32(0)))
    result.terminal_mouse_position = {
        column = int(relative_x / term.geometry.column_width) + 1,
        row = int(relative_y / term.geometry.line_height) + 1,
    }
    result.terminal_mouse_pixel_position = {
        column = int(relative_x) + 1,
        row = int(relative_y) + 1,
    }
    result.terminal_mouse_position_valid = true
    result.terminal_mouse_owned = .Shift not_in result.mouse_modifiers
    return result
}

//   Draw one scrollback line's selection highlight, if the selection covers it.
//
// Parameters:
//   - term: The terminal state field owned by the caller.
//   - font: The monospace font used for terminal text.
//   - line: The scrollback run's combined line index.
//   - selection: The selection's ordered start/end positions.
//   - line_position: The top-left screen position of the line.
//
// Side effects:
//   - May encode highlight and inverted-text commands for the selected span.
terminal_draw_line_selection :: proc(
    term: ^viewterminalmodel.Terminal_State, resolver: font.Font_Resolver, line: int,
    layout: Terminal_Draw_Layout, line_position: geometry.Vector2) {
    if !term.view_selection_active {
        return
    }

    line_text := terminal_line_text(term, line)
    span := terminal_selection_span_for_line(
        layout.selection.start, layout.selection.end, line, len(line_text))
    if span.has_selection {
        terminal_draw_inverted_span({
            encoder = layout.encoder,
            resolver = resolver,
            font = layout.regular,
            text = line_text,
            position = line_position,
            theme = layout.theme,
        }, span, layout.selection.right_edge_x)
    }
}

//   Draw selection highlight for any virtual blank rows the active selection
//   reaches below the live prompt line.
//
// Notes:
//   - Reuses the same per-line span computation and rendering as real lines
//     with an empty line text, so a partial start/end column within a blank
//     row (rather than always the row's full width) renders correctly.
//   - Callers must only invoke this while the view selection is active.
//
// Parameters:
//   - font: The monospace font used for measuring virtual columns.
//   - line_count: The prompt line's combined line index; the last real line.
//   - selection: The selection's ordered start/end positions and right edge.
//   - origin: The scrollback viewport's drawing origin.
//   - line_height: The pixel height of one terminal row.
//
// Side effects:
//   - Encodes highlights for selected blank rows below real content.
terminal_draw_virtual_selection_rows :: proc(
    resolver: font.Font_Resolver, layout: Terminal_Draw_Layout,
    origin: geometry.Vector2) {
    if layout.selection.end.line <= layout.line_count {
        return
    }

    for line := layout.line_count + 1;
        line <= layout.selection.end.line; line += 1 {
        span := terminal_selection_span_for_line(
            layout.selection.start, layout.selection.end, line, 0)
        if !span.has_selection {
            continue
        }

        row_position: geometry.Vector2 = {
            origin.x, origin.y + f32(line) * layout.line_height}
        terminal_draw_inverted_span({
            encoder = layout.encoder,
            resolver = resolver,
            font = layout.regular,
            text = "",
            position = row_position,
            theme = layout.theme,
        }, span, layout.selection.right_edge_x)
    }
}

//   Resolve the active selection span for one single-line prompt.
//
// Parameters:
//   - term: Terminal state indicating whether view selection is active.
//   - selection: Ordered combined-content selection bounds and viewport edge.
//   - line_count: Combined line index occupied by the single-line prompt.
//   - prompt_length: Prompt-prefixed line length in bytes.
//
// Returns:
//   - Prompt-local selection bounds, or an empty span when selection is inactive.
terminal_prompt_selection :: proc(
    term: ^viewterminalmodel.Terminal_State, selection: Terminal_Selection_Bounds,
    line_count, prompt_length: int) -> Terminal_Line_Selection {

    if !term.view_selection_active {
        return {}
    }
    result := terminal_selection_span_for_line(
        selection.start, selection.end, line_count, prompt_length)
    result.right_edge_x = selection.right_edge_x
    return result
}

//   Convert prompt overlay byte ranges into current-text-local shaping exclusions.
//
// Parameters:
//   - current_text: Editable text without its prompt prefix.
//   - prompt_prefix: Prefix prepended to the editable text for display.
//   - cursor_position: Cursor byte offset in prompt-prefixed coordinates.
//   - selection: Selection span in prompt-prefixed coordinates.
//
// Returns:
//   - Cursor and selection ranges clamped to the editable text byte interval.
terminal_prompt_shape_exclusions :: proc(
    current_text, prompt_prefix: string, cursor_position: int,
    selection: Terminal_Line_Selection) -> Terminal_Prompt_Shape_Exclusions {

    cursor_start := cursor_position - len(prompt_prefix)
    return {
        cursor_start = cursor_start,
        cursor_end = terminal_codepoint_end(current_text, cursor_start),
        selection_start = math.clamp(
            selection.start - len(prompt_prefix), 0, len(current_text)),
        selection_end = math.clamp(
            selection.end - len(prompt_prefix), 0, len(current_text)),
    }
}

//   Draw one single-line prompt through its base, completion, and overlay layers.
terminal_draw_single_line_prompt :: proc(
    request: Terminal_Single_Line_Prompt_Draw) {

    prompt_text := fmt.tprintf(
        "%s%s", request.prompt_prefix, request.current_text)
    selection := terminal_prompt_selection(
        request.term, request.layout.selection,
        request.layout.line_count, len(prompt_text))
    cursor := termhist.termhist_cursor(request.term.history) +
        len(request.prompt_prefix)
    terminal_draw_prompt_base({
        encoder = request.layout.encoder,
        resolver = request.resolver,
        current_text = request.current_text,
        prompt_prefix = request.prompt_prefix,
        position = request.position,
        prompt_color = terminal_prompt_draw_color(
            request.term.input_mode, request.layout.theme),
        exclusions = terminal_prompt_shape_exclusions(
            request.current_text, request.prompt_prefix, cursor, selection),
        theme = request.layout.theme,
        highlights = terminal_live_highlight_runs(request.term),
        palette = &request.term.output_interpreter.title_state.palette,
    })
    terminal_draw_completion_preview(request.term, {
        encoder = request.layout.encoder,
        resolver = request.resolver,
        font = request.regular,
        position = request.position,
        theme = request.layout.theme,
    })
    terminal_draw_prompt_overlay({
        encoder = request.layout.encoder,
        resolver = request.resolver,
        font = request.regular,
        text = prompt_text,
        position = request.position,
        theme = request.layout.theme,
    }, cursor, selection, request.layout.terminal_focused)
}

//   Draw the live prompt line, including its selection highlight and cursor.
//
// Parameters:
//   - term: The terminal state field owned by the caller.
//   - font_resolver: The borrowing capability for semantic font variants.
//   - line_count: The prompt line's combined line index.
//   - selection: The selection's ordered start/end positions.
//   - prompt_position: The top-left screen position of the prompt line.
//
// Side effects:
//   - Encodes prompt text, completion preview, selection, and cursor commands.
terminal_draw_prompt :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    layout: Terminal_Draw_Layout, prompt_position: geometry.Vector2) {

    regular := terminal_font_resolve(font_resolver, .Regular)
    current_text := termhist.termhist_current_text(term.history)
    prompt_prefix := terminal_prompt_prefix(term)

    if terminal_live_input_line_count(term) > 1 {
        terminal_draw_prompt_lines(
            term, font_resolver, layout.encoder, prompt_position, layout.theme)
        for line in 0..<terminal_live_input_line_count(term) {
            terminal_draw_line_selection(term, font_resolver,
                layout.line_count + line, layout,
                {prompt_position.x, prompt_position.y + f32(line)*layout.line_height})
        }
        terminal_draw_prompt_preedit(
            term, font_resolver, layout, prompt_position)
        terminal_draw_multiline_prompt_cursor(
            term, font_resolver, regular, prompt_position, layout)
        return
    }
    terminal_draw_single_line_prompt({
        term = term,
        resolver = font_resolver,
        layout = layout,
        position = prompt_position,
        regular = regular,
        current_text = current_text,
        prompt_prefix = prompt_prefix,
    })
    terminal_draw_prompt_preedit(term, font_resolver, layout, prompt_position)
}

// terminal_draw_prompt_preedit overlays uncommitted text at the captured cursor.
terminal_draw_prompt_preedit :: proc(
    term: ^viewterminalmodel.Terminal_State, resolver: font.Font_Resolver,
    layout: Terminal_Draw_Layout, position: geometry.Vector2) {
    history := term.history
    if history == nil || !history.preedit_active || history.preedit_length <= 0 {
        return
    }
    preedit, preedit_position := terminal_prompt_preedit_position(
        term, layout, position)
    _ = terminal_draw_shaped_prompt_span({
        encoder = layout.encoder,
        resolver = resolver,
        key = .Regular,
        text = preedit,
        position = preedit_position,
        color = layout.theme.default_foreground,
    })
    terminal_draw_prompt_preedit_selection(
        history, resolver, layout, preedit, preedit_position)
    preedit_width := terminal_text_column_width(
        layout.regular, preedit, layout.text_size_percent)
    _ = native.draw_encoder_rectangle(layout.encoder, {
        x = preedit_position.x,
        y = preedit_position.y + layout.font_size - 1,
        width = preedit_width,
        height = 1,
    }, layout.theme.default_foreground)
}

// terminal_prompt_preedit_position resolves the transient text's prompt coordinates.
terminal_prompt_preedit_position :: proc(
    term: ^viewterminalmodel.Terminal_State, layout: Terminal_Draw_Layout,
    position: geometry.Vector2) -> (string, geometry.Vector2) {
    history := term.history
    text := termhist.termhist_current_text(history)
    cursor := termhist.termhist_cursor(history)
    columns := terminal_live_input_wrap_columns(term, text)
    line, _ := termhist.termhist_visual_cursor_row(text, cursor, columns)
    bounds := terminal_live_input_visual_row_bounds(term, text, line)
    if !bounds.found {
        return "", position
    }
    prefix := TERMINAL_CONTINUATION_PROMPT
    if line == 0 {
        prefix = terminal_primary_prompt_prefix(term)
    }
    line_prefix := text[bounds.start:min(cursor, bounds.end)]
    x := position.x + terminal_text_column_width(
        layout.regular, prefix, layout.text_size_percent) +
        terminal_text_column_width(
            layout.regular, line_prefix, layout.text_size_percent)
    preedit := string(history.preedit[:history.preedit_length])
    return preedit, {x, position.y + f32(line) * layout.line_height}
}

// terminal_draw_prompt_preedit_selection overlays the selected candidate segment.
terminal_draw_prompt_preedit_selection :: proc(
    history: ^termhist.Termhist_State, resolver: font.Font_Resolver,
    layout: Terminal_Draw_Layout, preedit: string,
    position: geometry.Vector2) {
    start := history.preedit_selection_start
    end := history.preedit_selection_end
    if end <= start {
        return
    }
    previous := layout.encoder^.ink_sink
    native.draw_encoder_set_ink_sink(layout.encoder, {})
    defer native.draw_encoder_set_ink_sink(layout.encoder, previous)
    prefix_text := preedit[:start]
    selected_text := preedit[start:end]
    selection_x := position.x + terminal_text_column_width(
        layout.regular, prefix_text, layout.text_size_percent)
    selection_width := terminal_text_column_width(
        layout.regular, selected_text, layout.text_size_percent)
    selection_bounds: geometry.Rectangle = {
        x = selection_x,
        y = position.y,
        width = selection_width,
        height = layout.line_height,
    }
    _ = native.draw_encoder_rectangle(
        layout.encoder, selection_bounds, layout.theme.selection_background)
    _ = native.draw_encoder_push_scissor(layout.encoder, selection_bounds)
    _ = terminal_draw_shaped_prompt_span({
        encoder = layout.encoder,
        resolver = resolver,
        key = .Regular,
        text = selected_text,
        position = {
            selection_x,
            position.y,
        },
        color = layout.theme.selection_foreground,
    })
    _ = native.draw_encoder_pop_scissor(layout.encoder)
}

//   Draw one physical multiline prompt row and return the next source byte offset.
//
// Parameters:
//   - request: Terminal, source, row, cursor, style, resolver, and draw-position inputs.
//
// Returns:
//   - The global source byte offset immediately after this row's newline delimiter.
//
// Side effects:
//   - Draws the row prefix and text with cursor and selection shaping exclusions.
terminal_draw_prompt_line :: proc(
    request: Terminal_Multiline_Prompt_Row_Draw) {
    bounds := terminal_live_input_visual_row_bounds(
        request.term, request.text, request.line)
    if !bounds.found {
        return
    }
    line_text := request.text[bounds.start:bounds.end]
    prefix := TERMINAL_CONTINUATION_PROMPT
    if request.line == 0 {
        prefix = terminal_primary_prompt_prefix(request.term)
    }
    terminal_draw_prompt_base({
        encoder = request.encoder,
        resolver = request.resolver,
        current_text = line_text,
        prompt_prefix = prefix,
        prompt_color = request.prompt_color,
        position = request.position,
        exclusions = terminal_prompt_line_exclusions(
            request, bounds, line_text),
        theme = request.theme,
        highlights = terminal_live_highlight_runs(request.term),
        source_offset = bounds.start,
        palette = &request.term.output_interpreter.title_state.palette,
    })
}

// Resolve cursor and selection exclusions relative to one displayed prompt row.
terminal_prompt_line_exclusions :: proc(
    request: Terminal_Multiline_Prompt_Row_Draw,
    bounds: termhist.Termhist_Visual_Row_Bounds,
    line_text: string) -> Terminal_Prompt_Shape_Exclusions {
    cursor_start, cursor_end := -1, -1
    cursor_row, _ := termhist.termhist_visual_cursor_row(
        request.text, request.cursor,
        terminal_live_input_wrap_columns(request.term, request.text))
    if cursor_row == request.line &&
        request.cursor >= bounds.start && request.cursor <= bounds.end {
        cursor_start = request.cursor - bounds.start
        cursor_end = terminal_codepoint_end(line_text, cursor_start)
    }
    selection_start, selection_end := -1, -1
    history := request.term.history
    if history != nil && history.cursor != history.anchor {
        selected_start := min(history.cursor, history.anchor)
        selected_end := max(history.cursor, history.anchor)
        selection_start = max(selected_start, bounds.start) - bounds.start
        selection_end = min(selected_end, bounds.end) - bounds.start
        if selection_end <= selection_start {
            selection_start, selection_end = -1, -1
        }
    }
    return {
        cursor_start = cursor_start,
        cursor_end = cursor_end,
        selection_start = selection_start,
        selection_end = selection_end,
    }
}

//   Draw every physical row of the editable multiline prompt.
//
// Parameters:
//   - term: Terminal state supplying live cursor and selection state.
//   - font_resolver: Borrowing capability for prompt fonts.
//   - text: Complete editable source containing one or more physical rows.
//   - prompt_color: Draw color for mode-specific row prefixes.
//   - position: Top-left screen position of the first physical row.
//
// Side effects:
//   - Draws the mode-specific primary prefix on row zero and aligned continuation
//     prefixes on subsequent rows without mutating terminal state.
terminal_draw_prompt_lines :: proc(
    term: ^viewterminalmodel.Terminal_State, font_resolver: font.Font_Resolver,
    encoder: ^native.Draw_Encoder, position: geometry.Vector2,
    theme: Terminal_Draw_Theme) {
    text := termhist.termhist_current_text(term.history)
    prompt_color := terminal_prompt_draw_color(term.input_mode, theme)
    line_height := terminal_font_size(term.text_size_percent) +
        terminal_line_spacing(term.text_size_percent)
    cursor := termhist.termhist_cursor(term.history)
    for line := 0; line < terminal_live_input_line_count(term); line += 1 {
        line_position: geometry.Vector2 =
            {position.x, position.y + f32(line) * line_height}
        terminal_draw_prompt_line({
            encoder = encoder,
            term = term,
            resolver = font_resolver,
            text = text,
            prompt_color = prompt_color,
            position = line_position,
            line = line,
            cursor = cursor,
            theme = theme,
        })
    }
}

//   Draw the cursor on the physical row containing the current editor cursor.
//
// Notes:
//   - Converts the editor's global UTF-8 byte offset into row-local prompt coordinates.
//
// Parameters:
//   - term: Terminal state supplying editable text, cursor, and prompt mode.
//   - font: Monospace font used to measure and draw the cursor cell.
//   - position: Top-left screen position of the multiline prompt.
//
// Side effects:
//   - Encodes the block cursor and inverted cursor glyph.
terminal_draw_multiline_prompt_cursor :: proc(
    term: ^viewterminalmodel.Terminal_State, resolver: font.Font_Resolver,
    font: font.Font_Face, position: geometry.Vector2,
    layout: Terminal_Draw_Layout) {
    text := termhist.termhist_current_text(term.history)
    cursor := termhist.termhist_cursor(term.history)
    columns := terminal_live_input_wrap_columns(term, text)
    line, _ := termhist.termhist_visual_cursor_row(text, cursor, columns)
    bounds := terminal_live_input_visual_row_bounds(term, text, line)
    if !bounds.found {
        return
    }
    line_text := text[bounds.start:bounds.end]
    prefix := TERMINAL_CONTINUATION_PROMPT
    if line == 0 {
        prefix = terminal_primary_prompt_prefix(term)
    }
    prompt_text := fmt.tprintf("%s%s", prefix, line_text)
    cursor_position := cursor - bounds.start + len(prefix)
    line_height := layout.line_height
    cursor_position_y := position
    cursor_position_y.y += f32(line) * line_height
    terminal_draw_cursor({
        encoder = layout.encoder,
        resolver = resolver,
        font = font,
        text = prompt_text,
        position = cursor_position_y,
        theme = layout.theme,
    }, cursor_position, false, layout.terminal_focused)
}

//   Draw a muted completion insertion without mutating the live input text.
//
// Notes:
//   - Clears the source replacement range first, so Unicode replacements such
//     as `\alpha` preview as `α` rather than appearing beside their source.
//
// Parameters:
//   - term: Terminal state supplying correlated preview and input snapshot state.
//   - font: Monospace font used to measure and draw preview text.
//   - current_text: Current editable input without its prompt prefix.
//   - prompt_prefix: Prefix prepended to current input for display.
//   - position: Top-left screen position of the prompt line.
//
// Side effects:
//   - Encodes replacement-mask and muted preview-text commands when current.
terminal_draw_completion_preview :: proc(
    term: ^viewterminalmodel.Terminal_State,
    draw: Terminal_Text_Overlay_Draw) {
    current_text := termhist.termhist_current_text(term.history)
    prompt_prefix := terminal_prompt_prefix(term)
    if len(term.completion_preview_insertion) == 0 ||
        termhist.termhist_cursor(term.history) != term.pending_completion_cursor ||
        termhist.termhist_current_text(term.history) != term.pending_completion_source {
        return
    }

    preview := terminal_completion_display_span(term, current_text)
    start, end := preview.replacement_start, preview.replacement_end
    text_percent := draw.encoder^.ui_text_size_percent
    prefix_width := terminal_text_column_width(draw.font, prompt_prefix, text_percent)
    start_x := draw.position.x + prefix_width +
        terminal_position_x(draw.font, current_text, start, text_percent)
    end_x := draw.position.x + prefix_width +
        terminal_position_x(draw.font, current_text, end, text_percent)
    preview_position: geometry.Vector2 = {start_x, draw.position.y}

    if end > start {
        _ = native.draw_encoder_rectangle(draw.encoder, {
            x = preview_position.x,
            y = preview_position.y,
            width = end_x - start_x,
            height = terminal_font_size(draw.encoder^.ui_text_size_percent),
        }, draw.theme.cursor_foreground)
    }
    preview_color := draw.theme.completion_preview
    if preview_color.a == 0 {
        preview_color = TERMINAL_COMPLETION_PREVIEW_COLOR
    }
    _ = terminal_draw_shaped_prompt_span({
        encoder = draw.encoder,
        resolver = draw.resolver,
        key = .Regular,
        text = preview.insertion,
        position = preview_position,
        color = preview_color,
    })
    terminal_syntax_underline(draw.encoder, {
        underline = .Dotted,
        underline_color = preview_color,
    }, preview_position,
        terminal_text_column_width(draw.font, preview.insertion, text_percent))
}

// Extension hints borrow only the untyped suffix; transformed replacements keep their mask.
terminal_completion_display_span :: proc(
    term: ^viewterminalmodel.Terminal_State,
    source: string) -> Terminal_Completion_Preview {
    start := math.clamp(term.completion_preview_start, 0, len(source))
    end := math.clamp(term.completion_preview_end, start, len(source))
    insertion := term.completion_preview_insertion
    replaced := source[start:end]
    if strings.has_prefix(insertion, replaced) {
        insertion = insertion[len(replaced):]
        start = end
    }
    return {
        found = true,
        replacement_start = start,
        replacement_end = end,
        insertion = insertion,
    }
}

//   Draw the live input line's base text: a bold prompt (green for `julia>`,
//   yellow for `help?>`) followed by the plain white typed text.
//
// Parameters:
//   - request: Prompt prefix, editable text, colors, shaping exclusions, resolver, and
//     screen position required to draw one prompt row.
//
// Side effects:
//   - Encodes the bold mode prefix and shaped or fallback input text.
terminal_draw_prompt_base :: proc(request: Terminal_Prompt_Draw) {
    bold := terminal_font_resolve(request.resolver, .Bold)
    regular := terminal_font_resolve(request.resolver, .Regular)
    if terminal_text_has_visible_bytes(request.prompt_prefix) {
        _ = terminal_draw_shaped_prompt_span({
            encoder = request.encoder,
            resolver = request.resolver,
            key = .Bold,
            text = request.prompt_prefix,
            position = request.position,
            color = request.prompt_color,
        })
    }

    text_percent := request.encoder^.ui_text_size_percent
    prompt_width := terminal_text_column_width(
        bold, request.prompt_prefix, text_percent)
    terminal_draw_prompt_text({
        encoder = request.encoder,
        resolver = request.resolver,
        current_text = request.current_text,
        regular = regular,
        position = {
            request.position.x + prompt_width, request.position.y},
        exclusions = request.exclusions,
        color = request.theme.default_foreground,
        highlights = request.highlights,
        source_offset = request.source_offset,
        palette = request.palette,
        theme = request.theme,
    })
}

// Return whether terminal text contains a byte with visible ink potential.
terminal_text_has_visible_bytes :: proc(text: string) -> bool {
    for byte in transmute([]u8)text {
        if byte > ' ' {
            return true
        }
    }
    return false
}

// Report whether one text span contains only ASCII bytes.
terminal_text_is_ascii :: proc(text: string) -> bool {
    for byte in transmute([]u8)text {
        if byte >= 0x80 {
            return false
        }
    }
    return true
}

//   Report whether one prompt byte is excluded from its surrounding shaped run.
//
// Parameters:
//   - text: Editable prompt text whose byte is classified.
//   - offset: Byte offset to test.
//   - exclusions: Cursor and selection ranges that must remain independently drawable.
//
// Returns:
//   - True when the byte belongs to the cursor or selected source range.
terminal_prompt_byte_excluded :: proc(
    offset: int,
    exclusions: Terminal_Prompt_Shape_Exclusions) -> bool {

    cursor_excluded := offset >= exclusions.cursor_start &&
        offset < exclusions.cursor_end
    selection_excluded := offset >= exclusions.selection_start &&
        offset < exclusions.selection_end
    return cursor_excluded || selection_excluded
}

// terminal_draw_prompt_segment draws one overlay-safe prompt fragment.
terminal_draw_prompt_segment :: proc(
    request: Terminal_Prompt_Text_Draw, segment_start, segment_end: int) {
    segment := request.current_text[segment_start:segment_end]
    segment_position: geometry.Vector2 = {
        request.position.x + terminal_text_column_width(
            request.regular, request.current_text[:segment_start],
            request.encoder^.ui_text_size_percent),
        request.position.y,
    }
    shaped := terminal_draw_shaped_prompt_span({
        encoder = request.encoder,
        resolver = request.resolver,
        key = .Regular,
        text = segment,
        position = segment_position,
        color = request.color,
    })
    if !shaped && terminal_text_is_ascii(segment) {
        _ = viewtext.ui_text_unshaped_paged({
            encoder = request.encoder,
            resolver = request.resolver,
            key = .Regular,
            text = segment,
            position = segment_position,
            color = request.color,
            font = {
                font = request.regular,
                font_size = terminal_font_size(request.encoder^.ui_text_size_percent),
            },
        })
    }
}

//   Draw prompt text in bounded UTF-8 fragments split at cursor and selection overlays.
//
// Parameters:
//   - request: Prompt text, regular font, resolver, exclusions, and screen position.
//
// Side effects:
//   - Issues page-aware shaped glyph commands without crossing overlay boundaries.
terminal_draw_prompt_text :: proc(request: Terminal_Prompt_Text_Draw) {

    segment_start := 0
    for segment_start < len(request.current_text) {
        if len(request.highlights) > 0 {
            segment_end := terminal_syntax_segment_end(request, segment_start)
            terminal_draw_syntax_segment(request, segment_start, segment_end)
            segment_start = segment_end
            continue
        }
        excluded := terminal_prompt_byte_excluded(
            segment_start, request.exclusions)
        segment_end := terminal_codepoint_end(
            request.current_text, segment_start)
        cell_count := 1
        for segment_end < len(request.current_text) &&
            terminal_prompt_byte_excluded(
                segment_end, request.exclusions) == excluded &&
            cell_count < TERMINAL_SHAPING_RUN_COLUMNS {
            segment_end = terminal_codepoint_end(
                request.current_text, segment_end)
            cell_count += 1
        }
        terminal_draw_prompt_segment(request, segment_start, segment_end)
        segment_start = segment_end
    }
}

//   Draw one output cell through the resolved semantic font variant.
//
// Parameters:
//   - font_resolver: Borrowing capability for the cell's semantic font variant.
//   - cell: Leading semantic grid cell to draw.
//   - glyph_position: Authoritative top-left screen position of the cell.
//   - column_width: Measured monospace pixel pitch.
//   - palette: Display-owned palette snapshot used to resolve cell colors.
//
// Side effects:
//   - Issues the fallback cell draw at its authoritative grid-column position.
terminal_draw_output_cell :: proc(
    draw: Terminal_Shaped_Output_Context, cell: ^termgrid.Cell,
    glyph_position: geometry.Vector2) {
    key := terminal_font_key_for_cell(cell.style)
    resolved_font := terminal_font_resolve(draw.resolver, key)
    cells: [1]termgrid.Cell = {cell^}
    shaped := terminal_draw_shaped_output_run({
        encoder = draw.encoder,
        resolver = draw.resolver,
        cells = cells[:],
        start_column = 0,
        position = glyph_position,
        column_width = draw.column_width,
        key = key,
        color = terminal_cell_foreground(draw, cell.style),
    })
    if !shaped && cell.grapheme_len == 1 && cell.grapheme[0] < 0x80 {
        terminal_draw_cell(draw, resolved_font, cell, glyph_position)
    }
}

// Draw explicit cell underlines independently of glyph shaping success.
terminal_draw_output_underlines :: proc(draw: Terminal_Shaped_Output_Context) {
    underline_y := draw.position.y + terminal_font_size(
        draw.encoder^.ui_text_size_percent) - 1
    for &cell, column in draw.cells {
        if cell.continuation || !cell.style.underline {
            continue
        }
        color := terminal_cell_foreground(draw, cell.style)
        start_x := draw.position.x + f32(column)*draw.column_width
        end_x := start_x + f32(max(int(cell.width), 1))*draw.column_width
        _ = native.draw_encoder_line(draw.encoder,
            {start_x, underline_y}, {end_x, underline_y}, 1,
            color)
    }
}

// Try one contextual shaping chunk and return its next source column.
terminal_draw_output_shaped_chunk :: proc(
    ctx: Terminal_Shaped_Output_Context,
    column: int) -> (int, bool) {
    cell := &ctx.cells[column]
    run_end := terminal_shape_run_end(ctx.cells, column)
    chunk_end := terminal_shape_chunk_end(column, run_end)
    key := terminal_font_key_for_cell(cell.style)
    color := terminal_cell_foreground(ctx, cell.style)
    if chunk_end - column <= 1 {
        return column, false
    }
    drawn := terminal_draw_shaped_output_run({
        encoder = ctx.encoder,
        resolver = ctx.resolver,
        cells = ctx.cells[column:chunk_end],
        start_column = column,
        position = ctx.position,
        column_width = ctx.column_width,
        key = key,
        color = color,
    })
    return chunk_end, drawn
}

//   Draw one logical scrollback line's run segments left-to-right, each in its
//   own style's font and color.
//
// Parameters:
//   - font_resolver: The borrowing capability for semantic font variants.
//   - cells: The exact semantic cells in one output row.
//   - position: The top-left screen position of the line.
//   - palette: Display-owned palette snapshot used to resolve retained references.
//   - shaping_allowed: Whether eligible same-style runs may use contextual shaping.
//
// Side effects:
//   - Issues background, shaped-run, fallback-cell, and decoration draw commands in
//     authoritative grid-column order; may record bounded shaping fallback diagnostics.
terminal_draw_output_row :: proc(
    draw: Terminal_Shaped_Output_Context,
    shaping_allowed := true) {
    terminal_draw_output_backgrounds(
        draw.encoder, draw.cells, draw.position, draw.column_width, draw.palette)
    column := 0
    for column < len(draw.cells) {
        cell := &draw.cells[column]
        if cell.continuation || cell.grapheme_len == 0 {
            column += 1
            continue
        }
        if shaping_allowed && terminal_cell_shape_eligible(cell) {
            next_column, drawn := terminal_draw_output_shaped_chunk(
                draw, column)
            if drawn {
                column = next_column
                continue
            }
        }
        terminal_draw_output_cell(draw, cell, geometry.Vector2{
            draw.position.x + f32(column) * draw.column_width,
            draw.position.y,
        })
        column += max(int(cell.width), 1)
    }
    terminal_draw_output_underlines(draw)
}

// Draw one run of equal foreground color and return the next leading column.
terminal_draw_link_hover_run :: proc(
    draw: Terminal_Shaped_Output_Context, run_start, limit: int,
    underline_y: f32) -> int {
    cell := &draw.cells[run_start]
    color := terminal_cell_foreground(draw, cell.style)
    column := run_start + max(int(cell.width), 1)
    for column < limit {
        next := &draw.cells[column]
        if next.continuation {
            column += 1
            continue
        }
        next_color := terminal_cell_foreground(draw, next.style)
        if next_color != color {
            break
        }
        column += max(int(next.width), 1)
    }
    _ = native.draw_encoder_line(draw.encoder,
        {draw.position.x + f32(run_start) * draw.column_width, underline_y},
        {draw.position.x + f32(min(column, limit)) * draw.column_width, underline_y},
        1, color)
    return column
}

// Draw one transient link underline split where resolved foreground color changes.
terminal_draw_link_hover :: proc(
    draw: Terminal_Shaped_Output_Context, hit: Terminal_Link_Hit) {
    column := clamp(hit.column_start, 0, len(draw.cells))
    limit := clamp(hit.column_end, column, len(draw.cells))
    underline_y := draw.position.y + terminal_font_size(
        draw.encoder^.ui_text_size_percent) - 1
    for column < limit {
        if draw.cells[column].continuation {
            column += 1
            continue
        }
        column = terminal_draw_link_hover_run(draw, column, limit, underline_y)
    }
}

//   Paint explicit cell backgrounds before glyph shaping and decoration.
//
// Parameters:
//   - cells: Semantic cells whose non-default backgrounds are painted.
//   - position: Top-left screen position of the output row.
//   - column_width: Measured monospace pixel pitch.
//   - palette: Display-owned palette snapshot used to resolve backgrounds.
//
// Side effects:
//   - Encodes rectangles for leading cells with explicit backgrounds.
terminal_draw_output_backgrounds :: proc(
    encoder: ^native.Draw_Encoder,
    cells: []termgrid.Cell, position: geometry.Vector2, column_width: f32,
    palette: ^termpalette.Terminal_Palette_State) {
    for &cell, column in cells {
        background := termpalette.terminal_color_resolve_background(
            palette, cell.style.background)
        if cell.continuation ||
            background == termpalette.TERMINAL_DEFAULT_BACKGROUND_RGBA {
            continue
        }
        width := column_width * f32(max(int(cell.width), 1))
        cell_position: geometry.Vector2 = {
            position.x + f32(column) * column_width,
            position.y,
        }
        _ = native.draw_encoder_rectangle(encoder, {
            x = cell_position.x,
            y = cell_position.y,
            width = width,
            height = terminal_font_size(encoder^.ui_text_size_percent) +
                terminal_line_spacing(encoder^.ui_text_size_percent),
        }, terminal_packed_color(background))
    }
}

//   Report whether one leading cell may participate in a shaped output run.
//
// Parameters:
//   - cell: Semantic grid cell to classify; nil is ineligible.
//
// Returns:
//   - True for every nonempty leading cell; width and decoration remain grid-owned.
terminal_cell_shape_eligible :: proc(cell: ^termgrid.Cell) -> bool {
    return cell != nil && !cell.continuation && cell.width > 0 &&
        cell.grapheme_len > 0
}

//   Find the exclusive end of one contiguous same-style shapeable run.
//
// Parameters:
//   - cells: Semantic row cells containing the run.
//   - start: Index of the first eligible leading cell.
//
// Returns:
//   - Exclusive index after contiguous eligible cells sharing the starting style.
terminal_shape_run_end :: proc(cells: []termgrid.Cell, start: int) -> int {
    style := cells[start].style
    result := start
    for result < len(cells) && terminal_cell_shape_eligible(&cells[result]) &&
        cells[result].style == style {
        result += 1
    }
    return result
}

//   Bound one shapeable run segment to the fixed stack workspace capacity.
//
// Parameters:
//   - start: Inclusive starting cell index of this chunk.
//   - run_end: Exclusive end of the full same-style run.
//
// Returns:
//   - The lesser of the run end and one fixed-capacity chunk past start.
terminal_shape_chunk_end :: proc(start, run_end: int) -> int {
    return min(start + TERMINAL_SHAPING_RUN_COLUMNS, run_end)
}

//   Flatten one semantic-cell run and retain each cell's starting UTF-8 byte offset.
//
// Parameters:
//   - cells: Eligible semantic cells to flatten in source order.
//   - storage: Caller-owned byte workspace receiving concatenated graphemes.
//   - cell_offsets: Caller-owned workspace receiving each cell boundary.
//
// Returns:
//   - A borrowed view into populated byte storage and true, or empty and false when
//     either workspace is too small or the resulting run has no bytes.
//
// Side effects:
//   - Writes concatenated grapheme bytes and source-cell boundaries into the workspaces.
terminal_shape_run_text :: proc(
    cells: []termgrid.Cell, storage: []u8,
    cell_offsets: []int) -> (string, bool) {

    if len(cell_offsets) < len(cells) + 1 {
        return "", false
    }
    byte_count := 0
    for &cell, index in cells {
        grapheme_length := int(cell.grapheme_len)
        if byte_count + grapheme_length > len(storage) {
            return "", false
        }
        cell_offsets[index] = byte_count
        copy(storage[byte_count:], cell.grapheme[:grapheme_length])
        byte_count += grapheme_length
    }
    cell_offsets[len(cells)] = byte_count
    return string(storage[:byte_count]), byte_count > 0
}

//   Resolve a HarfBuzz byte cluster to its authoritative source-cell column.
//
// Parameters:
//   - cluster: HarfBuzz byte cluster offset in the flattened run text.
//   - cell_offsets: Ordered source-cell byte boundaries including the final sentinel.
//
// Returns:
//   - The zero-based source-cell column and true, or zero and false when invalid.
terminal_shape_cluster_column :: proc(
    cluster: u32, cell_offsets: []int) -> (int, bool) {

    if len(cell_offsets) < 2 || int(cluster) >= cell_offsets[len(cell_offsets) - 1] {
        return 0, false
    }
    for index in 0..<len(cell_offsets) - 1 {
        if int(cluster) >= cell_offsets[index] &&
            int(cluster) < cell_offsets[index + 1] {
            return index, true
        }
    }
    return 0, false
}

//   Validate horizontal monospace output against the semantic source-cell span.
//
// Parameters:
//   - glyphs: Caller-owned shaped-glyph workspace containing the candidate prefix.
//   - cell_count: Number of authoritative semantic source cells in the run.
//   - glyph_count: Number of shaped glyphs reported by the shaping callback.
// Returns:
//   - True when shaping remains horizontal with a positive total advance.
terminal_shaped_run_is_valid :: proc(
    glyphs: []font.Shaped_Glyph, cell_count, glyph_count: int) -> bool {

    if glyph_count <= 0 || glyph_count > len(glyphs) || cell_count <= 0 {
        return false
    }
    total_advance := i64(0)
    for glyph in glyphs[:glyph_count] {
        if glyph.y_advance != 0 || glyph.x_advance < 0 {
            return false
        }
        total_advance += i64(glyph.x_advance)
    }
    return total_advance > 0
}

//   Draw one shaped glyph directly from its complete glyph-ID atlas rectangle.
//
// Parameters:
//   - resolved: Shared cache glyph record containing texture and metrics.
//   - glyph: Shaped glyph ID plus HarfBuzz positioning offsets.
//   - cell_position: Authoritative top-left source-cell position.
//   - color: Foreground tint applied to the atlas texture.
//
// Side effects:
//   - Encodes one textured quad.
terminal_draw_shaped_glyph :: proc(
    encoder: ^native.Draw_Encoder,
    resolved: font.Resolved_Glyph, glyph: font.Shaped_Glyph,
    cell_position: geometry.Vector2, color: Color) {

    quad := terminal_shaped_glyph_quad(encoder, resolved, glyph, cell_position)
    if !quad.valid {
        return
    }
    scale := terminal_font_size(encoder^.ui_text_size_percent) /
        f32(resolved.raster_pixel_height)
    viewtext.ui_text_draw_glyph_ink(
        encoder, resolved, {
            destination = quad.destination,
            uv = quad.uv,
            valid = quad.valid,
        }, color, scale)
}

// Prepare atlas and destination geometry for one terminal shaped glyph.
terminal_shaped_glyph_quad :: proc(
    encoder: ^native.Draw_Encoder, resolved: font.Resolved_Glyph,
    glyph: font.Shaped_Glyph,
    cell_position: geometry.Vector2) -> Terminal_Shaped_Glyph_Quad {

    if !terminal_shaped_source_has_ink(resolved.source) ||
        resolved.raster_pixel_height <= 0 {
        return {}
    }
    destination, positioned := terminal_shaped_glyph_destination(
        encoder, resolved, glyph, cell_position)
    if !positioned {
        return {}
    }
    return {
        destination = destination,
        uv = terminal_shaped_glyph_uv(resolved),
        valid = true,
    }
}

// Convert glyph bearings and shaped offsets to a snapped terminal position.
terminal_shaped_glyph_destination :: proc(
    encoder: ^native.Draw_Encoder, resolved: font.Resolved_Glyph,
    glyph: font.Shaped_Glyph, cell_position: geometry.Vector2) -> (
    geometry.Rectangle, bool) {

    font_size := terminal_font_size(encoder^.ui_text_size_percent)
    scale := font_size/f32(resolved.raster_pixel_height)
    offset_scale := font_size/f32(font.JULIA_MONO_FONT_SIZE)/64
    bitmap_top, valid_top := font.font_raster_bitmap_top_logical(
        {
            line_top = cell_position.y,
            logical_size = font_size,
            canonical_pixel_height = resolved.canonical_pixel_height,
            canonical_ascent = resolved.canonical_raster_ascent,
            bitmap_offset_y = resolved.offset_y,
            raster_pixel_height = u32(resolved.raster_pixel_height),
            raster_ascent = resolved.raster_ascent,
        })
    if !valid_top {
        return {}, false
    }
    destination: geometry.Rectangle = {
        x = cell_position.x + f32(resolved.offset_x)*scale +
            f32(glyph.x_offset)*offset_scale,
        y = bitmap_top + f32(glyph.y_offset)*offset_scale,
        width = resolved.source.width*scale,
        height = resolved.source.height*scale,
    }
    destination_origin := viewtext.ui_text_snap_glyph_origin(
        encoder, {destination.x, destination.y})
    destination.x = destination_origin.x
    destination.y = destination_origin.y
    return destination, true
}

// Normalize the glyph source rectangle against its owning atlas dimensions.
terminal_shaped_glyph_uv :: proc(
    resolved: font.Resolved_Glyph) -> geometry.Rectangle {

    texture_width := f32(resolved.texture.width)
    texture_height := f32(resolved.texture.height)
    return {
        x = resolved.source.x/texture_width,
        y = resolved.source.y/texture_height,
        width = resolved.source.width/texture_width,
        height = resolved.source.height/texture_height,
    }
}

// Return whether one shaped glyph atlas rectangle contains drawable ink.
terminal_shaped_source_has_ink :: proc(source: geometry.Rectangle) -> bool {
    return source.width > 0 && source.height > 0
}

//   Record one bounded shaped-run fallback through an available resolver callback.
//
// Parameters:
//   - resolver: Font capability optionally exposing fallback diagnostics.
//   - reason: Stable reason the shaped path could not be used.
//
// Side effects:
//   - Invokes the resolver's diagnostic callback when available.
terminal_record_shape_fallback :: proc(
    resolver: font.Font_Resolver, reason: font.Shape_Fallback_Reason) {

    if resolver.record_shape_fallback != nil {
        resolver.record_shape_fallback(resolver.user_data, reason)
    }
}

//   Resolve every shaped byte cluster to an authoritative source-cell column.
//
// Parameters:
//   - resolver: Font capability used to record invalid-cluster diagnostics.
//   - workspace: Shaping workspace supplying glyph clusters and receiving columns.
//   - cell_count: Number of source cells represented by workspace offsets.
//   - glyph_count: Number of shaped glyphs whose clusters must be mapped.
//
// Returns:
//   - True after populating the shaped-glyph prefix of `source_columns`.
//   - False after recording the first invalid cluster.
terminal_map_shape_clusters :: proc(
    resolver: font.Font_Resolver, workspace: ^Terminal_Shaped_Run_Workspace,
    cell_count, glyph_count: int) -> bool {

    for glyph, index in workspace.shaped_glyphs[:glyph_count] {
        source_column, cluster_valid := terminal_shape_cluster_column(
            glyph.cluster, workspace.cell_offsets[:cell_count + 1])
        if !cluster_valid {
            terminal_record_shape_fallback(resolver, .Invalid_Cluster)
            return false
        }
        workspace.source_columns[index] = source_column
    }
    return true
}

//   Build source-cell to terminal-column boundaries for one shaped run.
terminal_map_shape_cell_columns :: proc(
    cells: []termgrid.Cell, workspace: ^Terminal_Shaped_Run_Workspace) {

    workspace.cell_columns[0] = 0
    for cell, index in cells {
        workspace.cell_columns[index + 1] = workspace.cell_columns[index] +
            max(int(cell.width), 1)
    }
}

//   Resolve every shaped glyph before permitting any draw command.
terminal_shaped_glyphs_resident :: proc(
    request: Terminal_Shaped_Run_Draw,
    workspace: ^Terminal_Shaped_Run_Workspace, glyph_count: int) -> bool {

    selection, resident := viewtext.ui_text_shape_glyphs_are_resident(
        request.resolver, request.key,
        workspace.shaped_glyphs[:glyph_count], workspace.raster_request)
    if !resident {
        terminal_record_shape_fallback(request.resolver, .Pending_Glyph)
        return false
    }
    workspace.raster_selection = selection
    return true
}

// Shape flattened terminal text and validate its horizontal glyph output.
terminal_shape_validated_glyphs :: proc(
    request: Terminal_Shaped_Run_Draw,
    workspace: ^Terminal_Shaped_Run_Workspace,
    text: string) -> (int, bool) {

    glyph_count, shaped := request.resolver.shape(
        request.resolver.user_data, request.key, text,
        workspace.shaped_glyphs[:])
    if !shaped || !terminal_shaped_run_is_valid(
        workspace.shaped_glyphs[:], len(request.cells), glyph_count) {
        terminal_record_shape_fallback(request.resolver, .Invalid_Result)
        return 0, false
    }
    return glyph_count, true
}

//   Prepare and validate one eligible run without issuing partial draw commands.
//
// Parameters:
//   - request: Eligible cells, font capability, style, placement, and draw color.
//   - workspace: Stack workspace receiving flattened text, offsets, glyphs, and atlas.
//
// Returns:
//   - True when the entire run is shaped, validated, and mapped for drawing.
//
// Side effects:
//   - Populates the workspace and may record one bounded fallback reason; issues no
//     draw commands, preserving all-or-fallback rendering.
terminal_prepare_shaped_run :: proc(
    request: Terminal_Shaped_Run_Draw,
    workspace: ^Terminal_Shaped_Run_Workspace) -> bool {
    if request.resolver.shape == nil || request.resolver.resolve_glyph == nil ||
        len(request.cells) > TERMINAL_SHAPING_RUN_COLUMNS {
        terminal_record_shape_fallback(
            request.resolver, .Workspace_Overflow)
        return false
    }
    text, built := terminal_shape_run_text(
        request.cells, workspace.text_storage[:],
        workspace.cell_offsets[:len(request.cells) + 1])
    if !built {
        return false
    }
    glyph_count, valid_shape := terminal_shape_validated_glyphs(
        request, workspace, text)
    if !valid_shape {
        return false
    }
    if !terminal_map_shape_clusters(
        request.resolver, workspace, len(request.cells), glyph_count) {
        return false
    }
    terminal_map_shape_cell_columns(request.cells, workspace)
    if !terminal_prepare_shaped_raster(request, workspace, glyph_count) {
        return false
    }
    return true
}

// Prepare the scaled atlas request and verify every shaped glyph is resident.
terminal_prepare_shaped_raster :: proc(
    request: Terminal_Shaped_Run_Draw,
    workspace: ^Terminal_Shaped_Run_Workspace,
    glyph_count: int) -> bool {
    text_size_percent := 100
    if request.encoder != nil {
        text_size_percent = request.encoder^.ui_text_size_percent
    }
    raster_request, request_valid := viewtext.ui_text_raster_request(
        request.resolver, request.key, terminal_font_size(text_size_percent),
        request.encoder)
    if !request_valid {
        return false
    }
    workspace.raster_request = raster_request
    if !terminal_shaped_glyphs_resident(request, workspace, glyph_count) {
        return false
    }
    workspace.glyph_count = glyph_count
    return true
}

//   Shape and draw one eligible output run without mutating semantic cells.
//
// Parameters:
//   - request: Semantic cells, font capability, style, placement, and draw color.
//
// Returns:
//   - True after the complete run is validated and drawn; false before any run glyph is
//     drawn when shaping cannot preserve authoritative cell semantics.
//
// Side effects:
//   - May record fallback diagnostics and issues one textured glyph command per valid
//     shaped glyph.
terminal_draw_shaped_output_run :: proc(
    request: Terminal_Shaped_Run_Draw) -> bool {

    workspace: Terminal_Shaped_Run_Workspace
    if !terminal_prepare_shaped_run(request, &workspace) {
        return false
    }
    for glyph, index in workspace.shaped_glyphs[:workspace.glyph_count] {
        source_column := workspace.source_columns[index]
        if terminal_cell_is_ascii_space(&request.cells[source_column]) {
            continue
        }
        cell_position: geometry.Vector2 = {
            request.position.x + f32(
                request.start_column + workspace.cell_columns[source_column])*
                request.column_width,
            request.position.y,
        }
        resolved, resident := viewtext.ui_text_resolve_selected_glyph(
            request.resolver, request.key, glyph.glyph_id,
            workspace.raster_request, workspace.raster_selection)
        assert(resident)
        terminal_draw_shaped_glyph(
            request.encoder, resolved, glyph, cell_position, request.color)
    }
    return true
}

// Append one decoded scalar to bounded prompt cells using terminal cluster policy.
terminal_prompt_cell_append :: proc(
    cells: []termgrid.Cell, count: ^int, codepoint: rune,
    encoded: []u8) -> bool {

    width := termgrid.grid_rune_width(codepoint)
    previous := &cells[count^ - 1] if count^ > 0 else nil
    attaches_flag := previous != nil && previous.regional_indicator &&
        termgrid.unicode_is_regional_indicator(codepoint)
    attaches_join := previous != nil && previous.join_next && width > 0
    if previous != nil && (width == 0 || attaches_flag || attaches_join) {
        if int(previous.grapheme_len) + len(encoded) > len(previous.grapheme) {
            return false
        }
        copy(previous.grapheme[int(previous.grapheme_len):], encoded)
        previous.grapheme_len += u8(len(encoded))
        previous.regional_indicator = previous.regional_indicator && !attaches_flag
        previous.join_next = codepoint == 0x200d
        if (codepoint == 0xfe0f || codepoint == 0x20e3) &&
            previous.emoji_candidate && previous.width == 1 {
            previous.width = 2
        }
        return true
    }
    if count^ >= len(cells) || len(encoded) > len(cells[count^].grapheme) {
        return false
    }
    cell := &cells[count^]
    copy(cell.grapheme[:], encoded)
    cell.grapheme_len = u8(len(encoded))
    cell.width = max(width, 1)
    cell.regional_indicator = termgrid.unicode_is_regional_indicator(codepoint)
    cell.emoji_candidate = termgrid.unicode_is_emoji(codepoint)
    count^ += 1
    return true
}

// Build bounded semantic cells for one UTF-8 prompt span.
terminal_prompt_cells :: proc(
    text: string, cells: []termgrid.Cell) -> (int, bool) {

    count := 0
    offset := 0
    for offset < len(text) {
        codepoint, byte_width := utf8.decode_rune(text[offset:])
        if byte_width <= 0 || offset + byte_width > len(text) ||
            !terminal_prompt_cell_append(
                cells, &count, codepoint,
                transmute([]u8)text[offset:offset + byte_width]) {
            return 0, false
        }
        offset += byte_width
    }
    return count, count > 0
}

// Shape one bounded UTF-8 prompt span through shared regular-font pages.
terminal_draw_shaped_prompt_span :: proc(
    draw: Terminal_Prompt_Span_Draw) -> bool {

    cells: [TERMINAL_SHAPING_RUN_COLUMNS]termgrid.Cell
    cell_count, built := terminal_prompt_cells(draw.text, cells[:])
    if !built {
        return false
    }
    regular := terminal_font_resolve(draw.resolver, .Regular)
    return terminal_draw_shaped_output_run({
        encoder = draw.encoder,
        resolver = draw.resolver,
        cells = cells[:cell_count],
        position = draw.position,
        column_width = terminal_column_width(
            regular, draw.encoder^.ui_text_size_percent),
        key = draw.key,
        color = draw.color,
    })
}

//   Draw one semantic grid cell using stack-backed null-terminated grapheme text.
//
// Parameters:
//   - font: Resolved semantic font for the cell style.
//   - cell: Leading semantic grid cell supplying grapheme, style, and width.
//   - position: Authoritative top-left screen position of the cell.
//   - column_width: Measured monospace pixel pitch used for underline width.
//   - palette: Display-owned palette snapshot used to resolve the foreground.
//
// Side effects:
//   - Draws the grapheme in captured foreground/style font and, when requested, an
//     underline spanning at least one column or the cell's semantic width.
terminal_draw_cell :: proc(
    draw: Terminal_Shaped_Output_Context, font: font.Font_Face,
    cell: ^termgrid.Cell, position: geometry.Vector2) {

    if terminal_cell_is_ascii_space(cell) {
        return
    }
    text := string(cell.grapheme[:cell.grapheme_len])
    color := terminal_cell_foreground(draw, cell.style)
    _ = viewtext.ui_text_unshaped_paged({
        encoder = draw.encoder,
        resolver = draw.resolver,
        key = terminal_font_key_for_cell(cell.style),
        text = text,
        position = position,
        color = color,
        font = {
            font = font,
            font_size = terminal_font_size(draw.encoder^.ui_text_size_percent),
        },
    })
}

// Return whether one semantic cell is an ordinary spacing column with no ink.
terminal_cell_is_ascii_space :: proc(cell: ^termgrid.Cell) -> bool {
    return cell != nil && !cell.continuation && cell.grapheme_len == 1 &&
        cell.grapheme[0] == ' '
}

//   Select a semantic font variant for one grid cell style.
//
// Parameters:
//   - style: Grid-cell style carrying weight, legacy bold, and italic attributes.
//
// Returns:
//   - Weight/italic variant, with legacy bold promoting Regular weight to Bold.
terminal_font_key_for_cell :: proc(style: termgrid.Cell_Style) -> font.Font_Key {
    italic := style.italic
    weight := style.font_weight
    if style.bold && weight == .Regular {
        weight = .Bold
    }
    switch weight {
    case .Light:
        return .Light_Italic if italic else .Light
    case .Medium:
        return .Medium_Italic if italic else .Medium
    case .Semi_Bold:
        return .Semi_Bold_Italic if italic else .Semi_Bold
    case .Bold:
        return .Bold_Italic if italic else .Bold
    case .Extra_Bold:
        return .Extra_Bold_Italic if italic else .Extra_Bold
    case .Black:
        return .Black_Italic if italic else .Black
    case .Regular:
        return .Regular_Italic if italic else .Regular
    }
    return .Regular
}

//   Unpack big-endian RGBA8888 channels into a portable color.
//
// Parameters:
//   - packed: Big-endian RGBA8888 color value.
//
// Returns:
//   - Color with red in bits 31-24 through alpha in bits 7-0.
terminal_packed_color :: proc(packed: u32) -> Color {
    return Color{
        u8(packed >> 24 & 0xff),
        u8(packed >> 16 & 0xff),
        u8(packed >> 8 & 0xff),
        u8(packed & 0xff),
    }
}

// Resolve a cell foreground while preserving explicit ANSI palette references.
terminal_resolve_foreground :: proc(
    palette: ^termpalette.Terminal_Palette_State,
    color: termmodel.Terminal_Color_Reference,
    default_foreground: Color) -> Color {
    if termpalette.terminal_color_kind(color) == .Default &&
        (palette == nil || !palette.foreground_overridden) {
        return default_foreground
    }

    return terminal_packed_color(
        termpalette.terminal_color_resolve_foreground(palette, color))
}

// terminal_cell_foreground themes only marked application prefixes, never arbitrary output.
terminal_cell_foreground :: proc(
    draw: Terminal_Shaped_Output_Context, style: termgrid.Cell_Style) -> Color {
    if style.application_prompt != .None {
        tint := draw.theme.prompt_colors[style.application_prompt]
        if tint.a > 0 {
            return tint
        }
    }
    return terminal_resolve_foreground(
        draw.palette, style.foreground, draw.theme.default_foreground)
}

//   Draw the live input line's selection highlight and block cursor, over
//   already-drawn base text.
//
// Parameters:
//   - font: The monospace font used for the highlight and cursor overlay.
//   - prompt_text: The "> "-prefixed live line text.
//   - cursor_position: The cursor's byte offset into prompt_text.
//   - selection: The line's selected byte sub-range and highlight-extension
//     edge, in prompt_text coordinates.
//   - position: The top-left screen position for the prompt line.
//
// Side effects:
//   - Encodes the optional selection overlay and block cursor.
terminal_draw_prompt_overlay :: proc(
    draw: Terminal_Text_Overlay_Draw, cursor_position: int,
    selection: Terminal_Line_Selection, terminal_focused: bool) {
    previous := draw.encoder^.ink_sink
    native.draw_encoder_set_ink_sink(draw.encoder, {})
    defer native.draw_encoder_set_ink_sink(draw.encoder, previous)
    if selection.has_selection {
        terminal_draw_inverted_span(
            draw, selection, selection.right_edge_x)
    }

    cursor_on_selection := selection.has_selection &&
        cursor_position >= selection.start && cursor_position < selection.end
    terminal_draw_cursor(
        draw, cursor_position, cursor_on_selection, terminal_focused)
}

//   Draw a solid rect plus inverted glyphs over one line's selected byte
//   sub-range, extending into virtual blank columns past the line's real text
//   (or all the way to the viewport's right edge when the selection reaches
//   the line's true end and continues onward), so consecutive full lines and
//   blank space form one contiguous block.
//
// Parameters:
//   - font: The monospace font used for terminal text.
//   - line_text: The full line text the sub-range indexes into.
//   - span: The line's selected byte sub-range and whether it reaches the
//     line's end; start/end may exceed len(line_text).
//   - position: The top-left screen position of the line.
//   - right_edge_x: The viewport's right edge, for full-line highlight extension.
//
// Side effects:
//   - Encodes the selection rectangle and inverted selected glyphs.
terminal_draw_inverted_span :: proc(
    draw: Terminal_Text_Overlay_Draw, span: Terminal_Line_Selection,
    right_edge_x: f32) {
    previous := draw.encoder^.ink_sink
    native.draw_encoder_set_ink_sink(draw.encoder, {})
    defer native.draw_encoder_set_ink_sink(draw.encoder, previous)
    span_position: geometry.Vector2 = {
        draw.position.x + terminal_position_x(
            draw.font, draw.text, span.start,
            draw.encoder^.ui_text_size_percent),
        draw.position.y,
    }
    span_end_x := draw.position.x +
        terminal_position_x(draw.font, draw.text, span.end,
            draw.encoder^.ui_text_size_percent)

    text_start := math.clamp(span.start, 0, len(draw.text))
    text_end := math.clamp(span.end, text_start, len(draw.text))
    span_text := draw.text[text_start:text_end]

    rect_width := span_end_x - span_position.x
    if span.covers_trailing_gap {
        rect_width = math.max(rect_width, right_edge_x - span_position.x)
    }

    rect_height := terminal_font_size(draw.encoder^.ui_text_size_percent)
    if span.covers_trailing_gap {
        rect_height += terminal_line_spacing(draw.encoder^.ui_text_size_percent)
    }

    _ = native.draw_encoder_rectangle(draw.encoder, {
        x = span_position.x,
        y = span_position.y,
        width = rect_width,
        height = rect_height,
    }, draw.theme.selection_background)
    if text_start < text_end {
        _ = terminal_draw_shaped_prompt_span({
            encoder = draw.encoder,
            resolver = draw.resolver,
            key = .Regular,
            text = span_text,
            position = span_position,
            color = draw.theme.selection_foreground,
        })
    }
}

//   Draw the block cursor over its codepoint, inverted from whatever sits
//   beneath it so it stays visible whether or not a selection covers it.
//
// Parameters:
//   - font: The monospace font used for terminal text.
//   - line_text: The full line text the cursor indexes into.
//   - cursor_position: The cursor's byte offset into line_text.
//   - on_selection: true when the cursor's cell falls inside an active
//     selection highlight, so its colors are inverted a second time.
//   - position: The top-left screen position of the line.
//
// Side effects:
//   - Encodes the cursor rectangle and inverted codepoint glyph.
terminal_draw_cursor :: proc(
    draw: Terminal_Text_Overlay_Draw, cursor_position: int,
    on_selection: bool, terminal_focused: bool) {
    cursor_end := terminal_codepoint_end(draw.text, cursor_position)

    prefix_width := terminal_text_column_width(
        draw.font, draw.text[:cursor_position],
        draw.encoder^.ui_text_size_percent)
    cursor_screen_position: geometry.Vector2 = {
        draw.position.x + prefix_width, draw.position.y}

    glyph_text :=
        cursor_position < cursor_end ? draw.text[cursor_position:cursor_end] : " "
    glyph_width := terminal_text_column_width(
        draw.font, glyph_text, draw.encoder^.ui_text_size_percent)

    rect_color := draw.theme.selection_foreground if
        on_selection else draw.theme.default_foreground
    glyph_color := draw.theme.selection_background if
        on_selection else draw.theme.cursor_foreground

    if !terminal_focused {
        _ = native.draw_encoder_rectangle_outline(draw.encoder, {
            x = cursor_screen_position.x,
            y = cursor_screen_position.y,
            width = glyph_width,
            height = terminal_font_size(draw.encoder^.ui_text_size_percent),
        }, 1, rect_color)
        if !on_selection {
            _ = terminal_draw_shaped_prompt_span({
                encoder = draw.encoder,
                resolver = draw.resolver,
                key = .Regular,
                text = glyph_text,
                position = cursor_screen_position,
                color = draw.theme.default_foreground,
            })
        }
        return
    }

    _ = native.draw_encoder_rectangle(draw.encoder, {
        x = cursor_screen_position.x,
        y = cursor_screen_position.y,
        width = glyph_width,
        height = terminal_font_size(draw.encoder^.ui_text_size_percent),
    }, rect_color)
    _ = terminal_draw_shaped_prompt_span({
        encoder = draw.encoder,
        resolver = draw.resolver,
        key = .Regular,
        text = glyph_text,
        position = cursor_screen_position,
        color = glyph_color,
    })
}

//   Return the byte offset just past the UTF-8 codepoint at offset, if any.
//
// Parameters:
//   - text: The line text the offset indexes into.
//   - offset: The starting byte offset.
//
// Returns:
//   - offset plus that codepoint's width, or offset unchanged at line end.
terminal_codepoint_end :: proc(text: string, offset: int) -> int {
    if offset >= len(text) {
        return offset
    }

    _, width := utf8.decode_rune(text[offset:])
    return offset + width
}

//   Measure one monospace character cell's pixel pitch, including spacing.
//
// Parameters:
//   - font: The monospace font used for measuring.
//
// Returns:
//   - The pixel width of one virtual blank column.
terminal_column_width :: proc(
    font: font.Font_Face, text_size_percent := 100) -> f32 {
    advance, _ := viewtext.ui_text_column_advance(
        font, terminal_font_size(text_size_percent))
    return advance + TERMINAL_TEXT_SPACING *
        terminal_text_scale_factor(text_size_percent)
}

//   Resolve the pixel x-offset for a byte offset that may exceed a line's
//   real text, extrapolating into virtual blank columns past its end.
//
// Parameters:
//   - font: The monospace font used for measuring.
//   - line_text: The line's real text.
//   - offset: A real byte offset into line_text, or a value past
//     len(line_text) representing virtual blank columns beyond it.
//
// Returns:
//   - The pixel x-offset from the line's left edge.
terminal_position_x :: proc(
    font: font.Font_Face, line_text: string, offset: int,
    text_size_percent := 100) -> f32 {
    if offset <= len(line_text) {
        return terminal_text_column_width(
            font, line_text[:math.max(offset, 0)], text_size_percent)
    }

    real_width := terminal_text_column_width(font, line_text, text_size_percent)
    virtual_columns := offset - len(line_text)
    return real_width + f32(virtual_columns) *
        terminal_column_width(font, text_size_percent)
}

// Count terminal columns in one UTF-8 span without retaining grapheme storage.
terminal_text_column_count :: proc(text: string) -> int {
    columns := 0
    previous_regional := false
    join_next := false
    for codepoint in text {
        width := int(termgrid.grid_rune_width(codepoint))
        regional := termgrid.unicode_is_regional_indicator(codepoint)
        attaches_flag := previous_regional && regional
        attaches_join := join_next && width > 0
        if width > 0 && !attaches_flag && !attaches_join {
            columns += width
        }
        previous_regional = regional && !attaches_flag
        join_next = codepoint == 0x200d
    }
    return columns
}

// Measure one UTF-8 prefix using terminal Unicode column widths.
terminal_text_column_width :: proc(
    font: font.Font_Face, text: string, text_size_percent := 100) -> f32 {
    return f32(terminal_text_column_count(text)) *
        terminal_column_width(font, text_size_percent)
}
