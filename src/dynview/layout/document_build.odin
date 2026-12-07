package dynview_layout

import dynviewmodel "../model"

import dyncore "../core"
import fontmodel "../../view/font/model"

import storage "../../core/storage"

import dynmath "../math"

Document_Copy_Run :: struct {
    run: dynviewmodel.Dynview_Document_Shaped_Run,
    glyphs: []fontmodel.Shaped_Glyph,
    column_width: f32,
    text: string,
}

Document_Copy_Cluster :: struct {
    end: int,
}

Document_Display_Compose_Context :: struct {
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    block: dynviewmodel.Dynview_Document_Layout_Block,
    source: dynviewmodel.Dynview_Document_Block,
    rows: []dynviewmodel.Dynview_Document_Display_Row,
    block_index: int,
    available_width: f32,
}

Document_Display_Measurement :: struct {
    rows: []dynviewmodel.Dynview_Document_Display_Row,
    max_primary: f32,
    max_secondary: f32,
    numbered_width: f32,
    alignment_gap: f32,
    aligned_width: f32,
    align_numbers_below: bool,
}

// Document_Block_Compose_Context groups immutable inputs for per-block composition.
Document_Block_Compose_Context :: struct {
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    source_blocks: []dynviewmodel.Dynview_Document_Block,
    display_rows: []dynviewmodel.Dynview_Document_Display_Row,
    available_width: f32,
    label_columns: []f32,
}

// Clear every semantic document-layout alias without touching command layout.
document_layout_clear :: proc(cache: ^dynviewmodel.Dynview_Compile_Cache) {
    if cache == nil {
        return
    }
    cache^.document_layout_nodes = nil
    cache^.document_layout_blocks = nil
    cache^.document_layout_lines = nil
    cache^.document_layout_items = nil
    cache^.document_layout_copy_targets = nil
    cache^.document_layout_total_height = 0
    cache^.document_layout_is_valid = false
    cache^.document_layout_used_greedy_fallback = false
    cache^.document_layout_break_fallback_code = 0
    cache^.document_layout_overfull_line_count = 0
}

// Report whether every prose inline has the Phase 3 measurement required to lower it.
document_layout_inputs_ready :: proc(runtime: ^dynviewmodel.Dynview_System) -> bool {
    cache := &runtime^.compile_cache
    shaped_index := 0
    for item, inline_index in runtime^.content.document_inlines {
        if item.kind != .Text && item.kind != .Space {
            continue
        }
        if shaped_index >= len(cache^.document_shaped_runs) ||
            cache^.document_shaped_runs[shaped_index].inline_index != inline_index {
            return false
        }
        shaped_index += 1
    }
    return true
}

// Measure every document-owned math program before semantic layout consumes it.
document_measure_math_programs :: proc(runtime: ^dynviewmodel.Dynview_System) -> bool {
    cache := &runtime^.compile_cache
    measured: [dynviewmodel.DYNVIEW_MAX_MATH_PROGRAMS]bool
    for item in runtime^.content.document_inlines {
        if item.kind != .Math {
            continue
        }
        program_id := item.math_program_id
        if program_id < 0 || program_id >= cache^.math_program_count {
            return false
        }
        if measured[program_id] {
            continue
        }
        if cache^.math_programs[program_id].draw_width > 0 {
            measured[program_id] = true
            continue
        }
        if !dynmath.measure_math_program(cache, &runtime^.command_buffer,
            &cache^.math_programs[program_id], cache^.last_font_size, {
                level = dynmath.Math_Style_Level(item.root_style),
                cramped = false,
            }) {
            return false
        }
        measured[program_id] = true
    }
    return true
}

// Append one source-span target for a non-prose atomic item.
document_layout_append_atomic_copy_target :: proc(
    builders: ^Document_Layout_Builders,
    item: dynviewmodel.Dynview_Document_Layout_Item) -> storage.Bounded_Builder_Status {

    if item.source_count <= 0 {
        return .Ok
    }
    target: dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        line_index = item.line_index,
        item_index = builders^.items.count,
        offset = item.source_offset,
        count = item.source_count,
        x = item.x,
        width = item.width,
        link_id = item.link_id,
        link_target_offset = item.link_target_offset,
        link_target_count = item.link_target_count,
    }
    return storage.bounded_element_builder_append(
        &builders^.copy_targets,
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            target,
        })
}

// Resolve and validate the sealed shaping span used by one prose layout item.
document_layout_copy_run :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    text: []u8,
    item: dynviewmodel.Dynview_Document_Layout_Item) -> (Document_Copy_Run, bool) {

    if item.shaped_run_index < 0 ||
        item.shaped_run_index >= len(cache^.document_shaped_runs) {
        return {}, false
    }
    run := cache^.document_shaped_runs[item.shaped_run_index]
    if run.base_pixel_size <= 0 || run.column_advance <= 0 ||
        run.text_offset < 0 || run.text_count <= 0 ||
        run.text_count > len(text)-run.text_offset ||
        run.glyph_start < 0 || run.glyph_count <= 0 ||
        run.glyph_count > len(cache^.document_shaped_glyphs)-run.glyph_start {
        return {}, false
    }
    return {
        run = run,
        glyphs = cache^.document_shaped_glyphs[
            run.glyph_start:run.glyph_start+run.glyph_count],
        column_width = cache^.last_font_size/run.base_pixel_size*run.column_advance,
        text = string(text[run.text_offset:run.text_offset+run.text_count]),
    }, true
}

// Aggregate adjacent glyphs that map to the same canonical UTF-8 cluster.
document_layout_copy_cluster :: proc(
    glyphs: []fontmodel.Shaped_Glyph,
    start: int) -> Document_Copy_Cluster {

    result: Document_Copy_Cluster = {
        end = start+1,
    }
    for result.end < len(glyphs) &&
        glyphs[result.end].cluster == glyphs[start].cluster {
        result.end += 1
    }
    return result
}

// Append canonical UTF-8 spans from one shaped run's ordered glyph clusters.
document_layout_append_prose_copy_targets :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    item: dynviewmodel.Dynview_Document_Layout_Item) -> storage.Bounded_Builder_Status {

    shaped, ok := document_layout_copy_run(cache, builders^.text, item)
    if !ok {
        return .Invalid_Argument
    }
    column := dyncore.text_codepoint_count_span(
        shaped.text, 0, int(shaped.glyphs[0].cluster))
    for start := 0; start < len(shaped.glyphs); {
        cluster := document_layout_copy_cluster(shaped.glyphs, start)
        span_end := shaped.run.text_count
        if cluster.end < len(shaped.glyphs) {
            span_end = int(shaped.glyphs[cluster.end].cluster)
        }
        columns := dyncore.text_codepoint_count_span(
            shaped.text, int(shaped.glyphs[start].cluster), span_end)
        target: dynviewmodel.Dynview_Document_Layout_Copy_Target = {
            line_index = item.line_index,
            item_index = builders^.items.count,
            offset = shaped.run.text_offset + int(shaped.glyphs[start].cluster),
            count = span_end - int(shaped.glyphs[start].cluster),
            x = item.x + f32(column)*shaped.column_width,
            width = f32(columns)*shaped.column_width,
            link_id = item.link_id,
            link_target_offset = item.link_target_offset,
            link_target_count = item.link_target_count,
            canonical_text = true,
        }
        status := storage.bounded_element_builder_append(
            &builders^.copy_targets,
            []dynviewmodel.Dynview_Document_Layout_Copy_Target{
                target,
            })
        if status != .Ok {
            return status
        }
        column += columns
        start = cluster.end
    }
    return .Ok
}

// Append copy geometry using shaped clusters for prose and source spans for atoms.
document_layout_append_copy_targets :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    item: dynviewmodel.Dynview_Document_Layout_Item) -> storage.Bounded_Builder_Status {

    if item.box_kind == .Prose {
        return document_layout_append_prose_copy_targets(cache, builders, item)
    }
    return document_layout_append_atomic_copy_target(builders, item)
}

// Resolve one node's horizontal extent under its line's glue adjustment.
document_layout_node_width :: proc(
    node: dynviewmodel.Dynview_Document_Layout_Node,
    adjustment_ratio: f32) -> f32 {

    if node.kind != .Glue {
        return node.width
    }
    if adjustment_ratio >= 0 {
        return node.width+adjustment_ratio*node.stretch
    }
    return node.width+max(adjustment_ratio, -1)*node.shrink
}

// Resolve authored separation before the first selectable target on one line.
document_layout_line_selection_separator :: proc(
    builders: ^Document_Layout_Builders,
    line_index: int,
    line: dynviewmodel.Dynview_Document_Layout_Line) ->
        dynviewmodel.Dynview_Document_Selection_Separator {

    if line_index > 0 && builders^.lines.storage[line_index-1].block_index !=
        line.block_index {
        return .Block
    }
    if line_index > 0 {
        previous := builders^.lines.storage[line_index-1]
        start := previous.node_start+previous.node_count
        has_space := false
        for node in builders^.nodes.storage[start:line.node_start] {
            if node.kind == .Forced_Break {
                return .Line
            }
            if node.kind == .Glue && node.inline_index >= 0 && node.text_count > 0 {
                has_space = true
            }
        }
        if has_space {
            return .Space
        }
    }
    return .None
}

// Mark the first target added for one line with its authored separator.
document_layout_mark_line_selection_separator :: proc(
    builders: ^Document_Layout_Builders,
    first_target: int,
    separator: dynviewmodel.Dynview_Document_Selection_Separator) {

    if first_target < builders^.copy_targets.count {
        builders^.copy_targets.storage[first_target].separator_before = separator
    }
}

// Resolve visual list transitions to canonical copied-text separators.
document_layout_block_selection_separator :: proc(
    source_blocks: []dynviewmodel.Dynview_Document_Block,
    source_index: int) -> (
        dynviewmodel.Dynview_Document_Selection_Separator, bool) {

    if source_index <= 0 || source_index >= len(source_blocks) {
        return .None, false
    }
    previous := source_blocks[source_index-1]
    current := source_blocks[source_index]
    if current.kind == .List_Item {
        if previous.list_kind != .None &&
            previous.list_id == current.list_id {
            return .Item, true
        }
        return .Block, true
    }
    if previous.kind == .List_Item && previous.list_id == current.list_id &&
        previous.item_ordinal == current.item_ordinal {
        return .Space, true
    }
    return .None, false
}

// Initialize one line's item range and authored selection separator.
document_layout_begin_line :: proc(
    builders: ^Document_Layout_Builders,
    line_index: int,
    line: ^dynviewmodel.Dynview_Document_Layout_Line) -> (
        first_target: int,
        separator: dynviewmodel.Dynview_Document_Selection_Separator) {

    line^.item_start = builders^.items.count
    return builders^.copy_targets.count,
        document_layout_line_selection_separator(builders, line_index, line^)
}

// Append positioned boxes from one broken node range into final item storage.
document_layout_place_line :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    line_index: int,
    line: ^dynviewmodel.Dynview_Document_Layout_Line) -> storage.Bounded_Builder_Status {

    first_target, separator := document_layout_begin_line(builders, line_index, line)
    x: f32
    for node in builders^.nodes.storage[
        line^.node_start:line^.node_start+line^.node_count] {
        node_width := document_layout_node_width(node, line^.adjustment_ratio)
        if node.kind == .Box || node.kind == .Glue {
            item: dynviewmodel.Dynview_Document_Layout_Item = {
                box_kind = node.box_kind,
                inline_index = node.inline_index,
                shaped_run_index = node.shaped_run_index,
                line_index = line_index,
                source_offset = node.source_offset,
                source_count = node.source_count,
                text_offset = node.text_offset,
                text_count = node.text_count,
                link_id = node.link_id,
                link_target_offset = node.link_target_offset,
                link_target_count = node.link_target_count,
                x = x,
                width = node_width,
                ascent = node.ascent,
                descent = node.descent,
            }
            status := document_layout_append_copy_targets(cache, builders, item)
            if status != .Ok {
                return status
            }
            status = storage.bounded_element_builder_append(
                &builders^.items, []dynviewmodel.Dynview_Document_Layout_Item{item})
            if status != .Ok {
                return status
            }
            line^.ascent = max(line^.ascent, node.ascent)
            line^.descent = max(line^.descent, node.descent)
        }
        x += node_width
    }
    line^.item_count = builders^.items.count-line^.item_start
    document_layout_mark_line_selection_separator(builders, first_target, separator)
    return .Ok
}

// Position and summarize every newly broken line for one semantic block.
document_layout_finish_block :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    block_index, node_start, line_start: int) -> storage.Bounded_Builder_Status {

    for line_index in line_start..<builders^.lines.count {
        line := &builders^.lines.storage[line_index]
        line^.node_start += node_start
        if line^.overfull {
            cache^.document_layout_overfull_line_count += 1
        }
        status := document_layout_place_line(cache, builders, line_index, line)
        if status != .Ok {
            return status
        }
        if line^.display_number > 0 {
            number_ascent := cache^.last_font_size*0.8
            number_descent := cache^.last_font_size*0.2
            if line^.display_number_baseline_offset > 0 {
                line^.descent = max(line^.descent,
                    line^.display_number_baseline_offset+number_descent)
            } else {
                line^.ascent = max(line^.ascent, number_ascent)
                line^.descent = max(line^.descent, number_descent)
            }
        }
    }
    record := &builders^.blocks.storage[block_index]
    record^.line_start = line_start
    record^.line_count = builders^.lines.count-line_start
    for line in builders^.lines.storage[line_start:builders^.lines.count] {
        record^.width = max(record^.width, line.width)
    }
    return .Ok
}

// Return the fixed-width number box needed for a parenthesized positive integer.
document_display_number_width :: proc(
    number: int, cell_width: f32) -> f32 {

    if number <= 0 {
        return 0
    }
    digits := 1
    for remaining := number; remaining >= 10; remaining /= 10 {
        digits += 1
    }
    return f32(digits+2)*cell_width
}

// Measure shared columns and numbering space for one technical display block.
document_layout_measure_display :: proc(
    ctx: Document_Display_Compose_Context) -> (
        Document_Display_Measurement, storage.Bounded_Builder_Status) {

    source, block := ctx.source, ctx.block
    if source.display_row_count <= 0 || source.display_row_start < 0 ||
        source.display_row_count > len(ctx.rows)-source.display_row_start {
        return {}, .Invalid_Argument
    }
    result_end := source.display_row_start + source.display_row_count
    result: Document_Display_Measurement = {
        rows = ctx.rows[source.display_row_start:result_end],
    }
    cursor := block.node_start
    number_column: f32
    for row in result.rows {
        node_count := 3 if row.secondary_program_id >= 0 else 1
        if cursor < block.node_start || node_count >
            block.node_start+block.node_count-cursor {
            return {}, .Invalid_Argument
        }
        result.max_primary = max(
            result.max_primary, ctx.builders^.nodes.storage[cursor].width)
        if node_count == 3 {
            result.max_secondary = max(
                result.max_secondary, ctx.builders^.nodes.storage[cursor+2].width)
        }
        number_column = max(number_column,
            document_display_number_width(row.number, ctx.cache^.last_cell_width))
        cursor += node_count
    }
    if cursor != block.node_start+block.node_count {
        return {}, .Invalid_Argument
    }
    document_layout_finalize_display_measurement(ctx, &result, number_column)
    return result, .Ok
}

// Derive final display widths and number placement after the row scan succeeds.
document_layout_finalize_display_measurement :: proc(
    ctx: Document_Display_Compose_Context, result: ^Document_Display_Measurement,
    number_column: f32) {
    result^.numbered_width = max(
        1, ctx.available_width-number_column-ctx.cache^.last_font_size)
    result^.alignment_gap = ctx.cache^.last_font_size*0.5
    result^.aligned_width = result^.max_primary+
        result^.alignment_gap+result^.max_secondary
    result^.align_numbers_below = ctx.source.display_kind == .Align &&
        number_column > 0 && result^.aligned_width > result^.numbered_width
}

// Emit one measured technical-display row and return its next node cursor.
document_layout_append_display_row :: proc(
    ctx: Document_Display_Compose_Context,
    measured: Document_Display_Measurement,
    row: dynviewmodel.Dynview_Document_Display_Row,
    relative_index, cursor: int) -> (int, storage.Bounded_Builder_Status) {

    node_count := 3 if row.secondary_program_id >= 0 else 1
    width := ctx.builders^.nodes.storage[cursor].width
    if node_count == 3 {
        spacer := &ctx.builders^.nodes.storage[cursor+1]
        spacer^.width = measured.max_primary-width+measured.alignment_gap
        width = measured.aligned_width
    }
    number_width := document_display_number_width(
        row.number, ctx.cache^.last_cell_width)
    number_below := row.number > 0 &&
        (width > measured.numbered_width || measured.align_numbers_below)
    content_width := ctx.available_width
    if ctx.source.display_kind == .Align && !measured.align_numbers_below ||
        ctx.source.display_kind != .Align && row.number > 0 && !number_below {
        content_width = measured.numbered_width
    }
    line: dynviewmodel.Dynview_Document_Layout_Line = {
        node_start = cursor - ctx.block.node_start,
        node_count = node_count,
        block_index = ctx.block_index,
        natural_width = width,
        width = width,
        overfull = width > content_width || number_below,
        display_row_index = ctx.source.display_row_start + relative_index,
        display_number = row.number,
        display_number_x = ctx.available_width - number_width,
        display_number_width = number_width,
        display_number_baseline_offset =
            ctx.cache^.last_font_size * 1.2 if number_below else 0,
        display_content_width = content_width,
    }
    status := storage.bounded_element_builder_append(
        &ctx.builders^.lines, []dynviewmodel.Dynview_Document_Layout_Line{line})
    return cursor+node_count, status
}

// Compose one technical display as exactly one immutable line per semantic row.
document_layout_compose_display :: proc(
    ctx: Document_Display_Compose_Context) -> storage.Bounded_Builder_Status {

    measured, status := document_layout_measure_display(ctx)
    if status != .Ok {
        return status
    }
    cursor := ctx.block.node_start
    for row, relative_index in measured.rows {
        cursor, status = document_layout_append_display_row(
            ctx, measured, row, relative_index, cursor)
        if status != .Ok {
            return status
        }
    }
    return .Ok
}

// Break and position every lowered semantic block against the real content width.
document_layout_compose_blocks :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders,
    source_blocks: []dynviewmodel.Dynview_Document_Block,
    display_rows: []dynviewmodel.Dynview_Document_Display_Row,
    available_width: f32) -> storage.Bounded_Builder_Status {

    label_columns: [dynviewmodel.DYNVIEW_MAX_DOCUMENT_BLOCKS+1]f32
    if !document_layout_measure_list_columns(
        builders, source_blocks, available_width, cache^.last_font_size,
        label_columns[:]) {
        return .Invalid_Argument
    }
    ctx: Document_Block_Compose_Context = {
        cache = cache,
        builders = builders,
        source_blocks = source_blocks,
        display_rows = display_rows,
        available_width = available_width,
        label_columns = label_columns[:],
    }
    for _, block_index in builders^.blocks.storage[:builders^.blocks.count] {
        status := document_layout_compose_block(ctx, block_index)
        if status != .Ok {
            return status
        }
    }
    return .Ok
}

// Measure one bounded shared label column for every semantic list identity.
document_layout_measure_list_columns :: proc(
    builders: ^Document_Layout_Builders,
    source_blocks: []dynviewmodel.Dynview_Document_Block,
    available_width, font_size: f32,
    columns: []f32) -> bool {

    for block in builders^.blocks.storage[:builders^.blocks.count] {
        if block.source_block_index < 0 ||
            block.source_block_index >= len(source_blocks) {
            return false
        }
        source := source_blocks[block.source_block_index]
        if source.kind != .List_Item {
            continue
        }
        list_id := int(source.list_id)
        if list_id <= 0 || list_id >= len(columns) {
            return false
        }
        width: f32
        for node in builders^.nodes.storage[
            block.node_start:block.node_start+block.node_count] {
            width += node.width
        }
        if source.list_kind == .Description {
            list_origin := f32(max(0, int(source.left_margin_levels)-1))*font_size*2
            list_measure := max(1, available_width-list_origin-
                f32(source.right_margin_levels)*font_size*2)
            width = min(width, min(font_size*12, list_measure*0.4))
        }
        columns[list_id] = max(columns[list_id], width)
    }
    return true
}

// Resolve one block's label column and final content geometry.
document_layout_resolve_block_measure :: proc(
    ctx: Document_Block_Compose_Context,
    block: dynviewmodel.Dynview_Document_Layout_Block,
    source: dynviewmodel.Dynview_Document_Block) -> (Document_Block_Measure, bool) {

    label_column: f32
    if source.list_kind != .None {
        list_id := int(source.list_id)
        if list_id <= 0 || list_id >= len(ctx.label_columns) {
            return {}, false
    }
        label_column = ctx.label_columns[list_id]
    }
    label_width: f32
    if source.kind == .List_Item {
        for node in ctx.builders^.nodes.storage[
            block.node_start:block.node_start+block.node_count] {
            label_width += node.width
        }
    }
    return document_block_measure(source, ctx.available_width,
        ctx.cache^.last_font_size, label_column, label_width), true
}

// Compose one block's technical-display rows or optimally broken prose lines.
document_layout_compose_block_lines :: proc(
    ctx: Document_Block_Compose_Context,
    block: dynviewmodel.Dynview_Document_Layout_Block,
    source: dynviewmodel.Dynview_Document_Block,
    block_index: int,
    content_width: f32) -> storage.Bounded_Builder_Status {

    if source.kind == .Display && source.display_kind != .Plain {
        return document_layout_compose_display({
            cache = ctx.cache,
            builders = ctx.builders,
            block = block,
            source = source,
            rows = ctx.display_rows,
            block_index = block_index,
            available_width = content_width,
        })
    }
    indent := document_block_first_line_indent(source, ctx.cache^.last_font_size)
    return document_greedy_break(ctx.builders^.nodes.storage[
        block.node_start:block.node_start+block.node_count], block_index,
        content_width, &ctx.builders^.lines, indent)
}

// Break and finalize one validated semantic document block.
document_layout_compose_block :: proc(
    ctx: Document_Block_Compose_Context,
    block_index: int) -> storage.Bounded_Builder_Status {

    block := ctx.builders^.blocks.storage[block_index]
    if block.source_block_index < 0 ||
        block.source_block_index >= len(ctx.source_blocks) {
        return .Invalid_Argument
    }
    source := ctx.source_blocks[block.source_block_index]
    measure, measure_ok := document_layout_resolve_block_measure(ctx, block, source)
    if !measure_ok {
        return .Invalid_Argument
    }
    record := &ctx.builders^.blocks.storage[block_index]
    record^.content_origin = measure.origin
    record^.content_width = measure.width
    record^.list_label_above = measure.label_above
    line_start := ctx.builders^.lines.count
    target_start := ctx.builders^.copy_targets.count
    status := document_layout_compose_block_lines(
        ctx, block, source, block_index, measure.width)
    if status != .Ok {
        return status
    }
    status = document_layout_finish_block(
        ctx.cache, ctx.builders, block_index, block.node_start, line_start)
    if status != .Ok {
        return status
    }
    separator, replace := document_layout_block_selection_separator(
        ctx.source_blocks, block.source_block_index)
    if replace && target_start < ctx.builders^.copy_targets.count {
        ctx.builders^.copy_targets.storage[target_start].separator_before = separator
    }
    return .Ok
}

// Seal all semantic layout families and publish one complete document cache.
document_layout_seal :: proc(
    cache: ^dynviewmodel.Dynview_Compile_Cache,
    builders: ^Document_Layout_Builders) -> storage.Bounded_Builder_Status {

    nodes, node_status := storage.bounded_element_builder_seal(&builders^.nodes)
    blocks, block_status := storage.bounded_element_builder_seal(&builders^.blocks)
    lines, line_status := storage.bounded_element_builder_seal(&builders^.lines)
    items, item_status := storage.bounded_element_builder_seal(&builders^.items)
    copy_targets, copy_status := storage.bounded_element_builder_seal(
        &builders^.copy_targets)
    if node_status != .Ok {
        return node_status
    }
    if block_status != .Ok {
        return block_status
    }
    if line_status != .Ok {
        return line_status
    }
    if item_status != .Ok {
        return item_status
    }
    if copy_status != .Ok {
        return copy_status
    }
    cache^.document_layout_nodes = nodes
    cache^.document_layout_blocks = blocks
    cache^.document_layout_lines = lines
    cache^.document_layout_items = items
    cache^.document_layout_copy_targets = copy_targets
    cache^.document_layout_is_valid = true
    return .Ok
}

// Compose horizontal blocks and place them vertically at the current panel width.
document_layout_compose_and_place :: proc(
    runtime: ^dynviewmodel.Dynview_System,
    builders: ^Document_Layout_Builders) -> storage.Bounded_Builder_Status {

    cache := &runtime^.compile_cache
    available_width := max(1, cache^.last_panel_width-16)
    status := document_layout_compose_blocks(cache, builders,
        runtime^.content.document_blocks,
        runtime^.content.document_display_rows, available_width)
    if status != .Ok {
        return status
    }
    return document_place_vertical_layout(runtime, builders, available_width)
}

// Build the authoritative measured semantic document layout.
rebuild_document_layout_cache :: proc(
    runtime: ^dynviewmodel.Dynview_System,
    arena: ^storage.Arena_Owner) -> storage.Bounded_Builder_Status {

    cache := &runtime^.compile_cache
    document_layout_clear(cache)
    if len(runtime^.content.document_blocks) == 0 {
        cache^.document_layout_is_valid = true
        return .Ok
    }
    if !document_layout_inputs_ready(runtime) {
        return .Ok
    }
    if !document_measure_math_programs(runtime) {
        return .Invalid_Argument
    }
    builders: Document_Layout_Builders = {
        text = runtime^.content.document_text,
    }
    status := document_layout_builders_init(&builders, arena)
    if status == .Ok {
        status = document_lower_all_blocks(runtime, &builders)
    }
    if status == .Ok {
        status = document_layout_compose_and_place(runtime, &builders)
    }
    if status == .Ok {
        status = document_layout_seal(cache, &builders)
    }
    if status != .Ok {
        document_layout_clear(cache)
    }
    return status
}
