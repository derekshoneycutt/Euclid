package dynview_layout

import dynviewmodel "../model"

import storage "../../core/storage"


// Font-relative spacing inputs for pixel-native document vertical placement.
Document_Vertical_Style :: struct {
    baseline_skip: f32,
    line_skip_limit: f32,
    line_skip: f32,
    paragraph_spacing: f32,
    display_spacing: f32,
    list_spacing: f32,
}

Document_Vertical_Context :: struct {
    runtime: ^dynviewmodel.Dynview_System,
    builders: ^Document_Layout_Builders,
    style: Document_Vertical_Style,
    available_width: f32,
}

Document_Block_Placement_Result :: struct {
    next_row: int,
    status: storage.Bounded_Builder_Status,
}

Document_Vertical_Block_Preparation :: struct {
    reservation: Vertical_Reservation,
    lines: []dynviewmodel.Dynview_Document_Layout_Line,
    source_block: dynviewmodel.Dynview_Document_Block,
    spacing: f32,
}

// Document_Vertical_Block_Geometry_Input groups one block's placement inputs.
Document_Vertical_Block_Geometry_Input :: struct {
    ctx: Document_Vertical_Context,
    block: ^dynviewmodel.Dynview_Document_Layout_Block,
    block_index: int,
    row_cursor: int,
    spacing: f32,
    lines: []dynviewmodel.Dynview_Document_Layout_Line,
}

// Derive stable paragraph leading from the active semantic prose size.
document_vertical_style :: proc(font_size: f32) -> (Document_Vertical_Style, bool) {
    if font_size <= 0 {
        return {}, false
    }
    return {
        baseline_skip = font_size*1.2,
        line_skip_limit = 0,
        line_skip = max(1, font_size*0.1),
        paragraph_spacing = font_size*0.5,
        display_spacing = font_size*0.75,
        list_spacing = font_size*0.5,
    }, true
}

// Resolve TeX-inspired glue between adjacent measured line ink extents.
document_interline_glue :: #force_inline proc(
    previous_depth, next_ascent: f32,
    style: Document_Vertical_Style) -> f32 {

    candidate := style.baseline_skip-previous_depth-next_ascent
    return style.line_skip if candidate < style.line_skip_limit else candidate
}

// Place one block's lines from an exact pixel top without row quantization.
document_place_block_lines :: proc(
    lines: []dynviewmodel.Dynview_Document_Layout_Line,
    block_top: f32,
    style: Document_Vertical_Style) -> (f32, bool) {

    if len(lines) == 0 || block_top < 0 {
        return 0, false
    }
    previous_depth: f32
    previous_baseline: f32
    for &line, index in lines {
        if line.ascent < 0 || line.descent < 0 {
            return 0, false
        }
        if index == 0 {
            line.baseline = block_top+line.ascent
        } else {
            glue := document_interline_glue(previous_depth, line.ascent, style)
            line.baseline = previous_baseline+previous_depth+glue+line.ascent
        }
        line.top = line.baseline-line.ascent
        line.bottom = line.baseline+line.descent
        previous_depth = line.descent
        previous_baseline = line.baseline
    }
    return lines[len(lines)-1].bottom, true
}

// Report whether two blocks belong to the same semantic list item.
document_blocks_share_list_item :: #force_inline proc(
    previous, current: dynviewmodel.Dynview_Document_Block) -> bool {
    return previous.list_kind != .None &&
        previous.list_id == current.list_id &&
        previous.item_ordinal == current.item_ordinal
}

// Identify blocks that begin a fresh spacing context with no prior glue.
document_block_starts_spacing_group :: #force_inline proc(
    documents: []dynviewmodel.Dynview_Document, block_index: int) -> bool {
    if block_index == 0 {
        return true
    }
    for document in documents {
        if document.block_start == block_index {
            return !document.separated_body
        }
    }
    return false
}

// Resolve collapsed vertical glue before one block from adjacent block kinds.
document_block_spacing_before :: proc(
    documents: []dynviewmodel.Dynview_Document,
    blocks: []dynviewmodel.Dynview_Document_Block,
    block_index: int,
    style: Document_Vertical_Style) -> (f32, bool) {

    if block_index < 0 || block_index >= len(blocks) {
        return 0, false
    }
    if document_block_starts_spacing_group(documents, block_index) {
        return 0, true
    }
    previous_block := blocks[block_index-1]
    current_block := blocks[block_index]
    previous := previous_block.kind
    current := current_block.kind
    if current == .List_Item {
        if previous_block.list_kind != .None &&
            previous_block.list_id == current_block.list_id {
            return 0, true
        }
        return style.list_spacing, true
    }
    if previous == .List_Item &&
        document_blocks_share_list_item(previous_block, current_block) {
        return document_block_spacing_before(
            documents, blocks, block_index-1, style)
    }
    if previous_block.list_kind != .None &&
        previous_block.list_id != current_block.list_id {
        return style.list_spacing, true
    }
    if previous == .Display || current == .Display {
        return style.display_spacing, true
    }
    return style.paragraph_spacing, true
}

// Resolve a stable visual center from non-shape content on one line.
document_line_shape_center :: proc(
    builders: ^Document_Layout_Builders,
    line: dynviewmodel.Dynview_Document_Layout_Line) -> (f32, bool) {

    ascent, descent: f32
    found := false
    for item_index in line.item_start..<line.item_start+line.item_count {
        if item_index < 0 || item_index >= builders^.items.count {
            return 0, false
        }
        item := builders^.items.storage[item_index]
        if item.box_kind == .Shape {
            continue
        }
        ascent = max(ascent, item.ascent)
        descent = max(descent, item.descent)
        found = true
    }
    if found {
        return line.baseline+(descent-ascent)*0.5, true
    }
    return (line.top+line.bottom)*0.5, true
}

// Apply one line's final document-space origin to items and copy targets.
document_place_line_contents :: proc(
    builders: ^Document_Layout_Builders,
    line_index: int,
    line: dynviewmodel.Dynview_Document_Layout_Line) -> bool {

    shape_center, center_ok := document_line_shape_center(builders, line)
    if !center_ok {
        return false
    }
    for item_index in line.item_start..<line.item_start+line.item_count {
        if item_index < 0 || item_index >= builders^.items.count {
            return false
        }
        item := &builders^.items.storage[item_index]
        item^.x += line.x
        item^.baseline = line.baseline
        if item^.box_kind == .Shape {
            item^.top = shape_center-(item^.ascent+item^.descent)*0.5
        } else {
            item^.top = line.baseline-item^.ascent
        }
    }
    for &target in builders^.copy_targets.storage[:builders^.copy_targets.count] {
        if target.line_index != line_index {
            continue
        }
        if target.item_index < 0 || target.item_index >= builders^.items.count {
            return false
        }
        target.x += line.x
        target.y = line.top
        target.height = line.bottom-line.top
    }
    return true
}

// Publish one completed block's exact and outward-rounded vertical extents.
document_publish_block_reservation :: proc(
    block: ^dynviewmodel.Dynview_Document_Layout_Block,
    spacing: f32,
    reservation: Vertical_Reservation) {

    block^.height = block^.bottom-block^.top
    block^.spacing_before = spacing
    block^.reserved_top = reservation.top
    block^.reserved_bottom = reservation.bottom
    block^.trailing_padding = reservation.trailing_padding
    block^.row_start = reservation.row_start
    block^.row_count = reservation.row_count
}

// Report whether one layout block references complete source and line ranges.
document_vertical_block_ranges_valid :: #force_inline proc(
    block: dynviewmodel.Dynview_Document_Layout_Block,
    source_block_count, line_count: int) -> bool {

    return block.source_block_index >= 0 &&
        block.source_block_index < source_block_count &&
        block.line_start >= 0 && block.line_count > 0 &&
        block.line_count <= line_count-block.line_start
}

// Resolve an exact top for adjacent list rows instead of retaining grid padding.
document_list_block_top :: proc(
    builders: ^Document_Layout_Builders,
    sources: []dynviewmodel.Dynview_Document_Block,
    style: Document_Vertical_Style,
    block_index: int,
    default_top: f32) -> f32 {

    if block_index <= 0 {
        return default_top
    }
    blocks := builders^.blocks.storage[:builders^.blocks.count]
    current := blocks[block_index]
    previous := blocks[block_index-1]
    current_source := sources[current.source_block_index]
    previous_source := sources[previous.source_block_index]
    same_item := previous_source.kind == .List_Item &&
        previous_source.list_id == current_source.list_id &&
        previous_source.item_ordinal == current_source.item_ordinal
    new_item := current_source.kind == .List_Item &&
        previous_source.list_id == current_source.list_id &&
        previous_source.item_ordinal != current_source.item_ordinal
    if same_item && !previous.list_label_above {
        return previous.top
    }
    if !same_item && !new_item {
        return default_top
    }
    previous_line := builders^.lines.storage[
        previous.line_start+previous.line_count-1]
    current_line := builders^.lines.storage[current.line_start]
    glue := document_interline_glue(
        previous_line.descent, current_line.ascent, style)
    return previous_line.bottom+glue
}

// Reserve an exact block extent outward on the shared row grid.
document_reserve_block_extent :: proc(
    block_top, block_bottom, cell_height: f32) -> (Vertical_Reservation, bool) {

    if block_top < 0 || block_bottom <= block_top || cell_height <= 0 {
        return {}, false
    }
    row_start := int(block_top/cell_height)
    reserved_top := f32(row_start)*cell_height
    return reserve_vertical_extent(
        row_start, block_bottom-reserved_top, cell_height)
}

// Remove spacing between a raised list label and its matching body block.
document_adjust_label_body_spacing :: #force_inline proc(
    builders: ^Document_Layout_Builders,
    sources: []dynviewmodel.Dynview_Document_Block,
    block_index: int,
    spacing: f32) -> f32 {
    if block_index <= 0 ||
        !builders^.blocks.storage[block_index-1].list_label_above {
        return spacing
    }
    previous_index := builders^.blocks.storage[block_index-1].source_block_index
    current_index := builders^.blocks.storage[block_index].source_block_index
    return 0 if document_blocks_share_list_item(
        sources[previous_index], sources[current_index]) else spacing
}

// Place measured lines and reserve one block within the shared row grid.
document_prepare_vertical_block_geometry :: proc(
    input: Document_Vertical_Block_Geometry_Input) -> (Vertical_Reservation, bool) {

    cache := &input.ctx.runtime^.compile_cache
    reservation_top := f32(input.row_cursor)*cache^.last_cell_height
    input.block.top = document_list_block_top(
        input.ctx.builders, input.ctx.runtime^.content.document_blocks,
        input.ctx.style, input.block_index, reservation_top+input.spacing)
    ok: bool
    input.block.bottom, ok = document_place_block_lines(
        input.lines, input.block.top, input.ctx.style)
    if !ok {
        return {}, false
    }
    reservation, reserved := document_reserve_block_extent(
        input.block.top, input.block.bottom, cache^.last_cell_height)
    return reservation, reserved
}

// Prepare one semantic block's exact lines, spacing, and row reservation.
document_prepare_vertical_block :: proc(
    ctx: Document_Vertical_Context,
    block_index, row_cursor: int) -> (Document_Vertical_Block_Preparation, bool) {
    builders := ctx.builders
    block := &builders^.blocks.storage[block_index]
    content := &ctx.runtime^.content
    if !document_vertical_block_ranges_valid(
        block^, len(content^.document_blocks), builders^.lines.count) {
        return {}, false
    }
    spacing, spacing_ok := document_block_spacing_before(
        content^.documents, content^.document_blocks,
        block.source_block_index, ctx.style)
    if !spacing_ok {
        return {}, false
    }
    spacing = document_adjust_label_body_spacing(
        builders, content^.document_blocks, block_index, spacing)
    lines := builders^.lines.storage[block.line_start:block.line_start+block.line_count]
    reservation, reservation_ok := document_prepare_vertical_block_geometry({
        ctx = ctx,
        block = block,
        block_index = block_index,
        row_cursor = row_cursor,
        spacing = spacing,
        lines = lines,
    })
    if !reservation_ok {
        return {}, false
    }
    source_block := content^.document_blocks[block.source_block_index]
    return {
        reservation = reservation,
        lines = lines,
        source_block = source_block,
        spacing = spacing,
    }, true
}

// Place and reserve one validated semantic block from the current outer row.
document_place_vertical_block :: proc(
    ctx: Document_Vertical_Context,
    block_index, row_cursor: int) -> Document_Block_Placement_Result {

    builders := ctx.builders
    block := &builders^.blocks.storage[block_index]
    preparation, ok :=
        document_prepare_vertical_block(ctx, block_index, row_cursor)
    if !ok {
        return {
            next_row = row_cursor,
            status = .Invalid_Argument,
        }
    }
    if !document_place_block_contents(
        ctx, block^, preparation.source_block, preparation.lines) {
        return {
            next_row = row_cursor,
            status = .Invalid_Argument,
        }
    }
    document_publish_block_reservation(
        block, preparation.spacing, preparation.reservation)
    return {
        next_row = max(row_cursor,
            preparation.reservation.row_start+preparation.reservation.row_count),
        status = .Ok,
    }
}

// Position one block horizontally and publish every line's child contents.
document_place_block_contents :: proc(
    ctx: Document_Vertical_Context,
    block: dynviewmodel.Dynview_Document_Layout_Block,
    source_block: dynviewmodel.Dynview_Document_Block,
    lines: []dynviewmodel.Dynview_Document_Layout_Line) -> bool {

    font_size := ctx.runtime^.compile_cache.last_font_size
    first_line_indent := document_block_first_line_indent(source_block, font_size)
    document_place_block_horizontally(source_block, lines,
        ctx.runtime^.content.document_display_rows, {
            available_width = block.content_width,
            first_line_indent = first_line_indent,
            content_origin = block.content_origin,
        })
    for line, relative_index in lines {
        if !document_place_line_contents(
            ctx.builders, block.line_start+relative_index, line) {
            return false
        }
    }
    return true
}

// Report whether one label is immediately followed by its first body block.
document_list_label_has_adjacent_body :: proc(
    blocks: []dynviewmodel.Dynview_Document_Block,
    source_index: int) -> bool {

    if source_index < 0 || source_index >= len(blocks)-1 ||
        blocks[source_index].kind != .List_Item {
        return false
    }
    label := blocks[source_index]
    body := blocks[source_index+1]
    return body.kind != .List_Item && body.item_first_block &&
        body.list_id == label.list_id && body.item_ordinal == label.item_ordinal
}

// Place all semantic blocks and reserve each completed extent on the outer grid.
document_place_vertical_layout :: proc(
    runtime: ^dynviewmodel.Dynview_System,
    builders: ^Document_Layout_Builders,
    available_width: f32) -> storage.Bounded_Builder_Status {

    cache := &runtime^.compile_cache
    style, style_ok := document_vertical_style(cache^.last_font_size)
    if !style_ok || cache^.last_cell_height <= 0 {
        return .Invalid_Argument
    }
    ctx: Document_Vertical_Context = {
        runtime = runtime,
        builders = builders,
        style = style,
        available_width = available_width,
    }
    row_cursor := 0
    for block_index in 0..<builders^.blocks.count {
        result := document_place_vertical_block(ctx, block_index, row_cursor)
        if result.status != .Ok {
            return result.status
        }
        source_index := builders^.blocks.storage[block_index].source_block_index
        source := runtime^.content.document_blocks[source_index]
        layout_block := builders^.blocks.storage[block_index]
        if source.kind != .List_Item || layout_block.list_label_above ||
            !document_list_label_has_adjacent_body(
                runtime^.content.document_blocks, source_index) {
            row_cursor = result.next_row
        }
    }
    cache^.document_layout_total_height = f32(row_cursor)*cache^.last_cell_height
    return .Ok
}
