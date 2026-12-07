package ui_dynview

import native "../../native"
import dynviewmodel "../../../dynview/model"
import geometry "../../../core/geometry"
import fontmodel "../../font/model"
import core "../../../core"
import dyncore "../../../dynview/core"
import dynlayout "../../../dynview/layout"
import font "../../font"
import math "core:math"
import viewtext "../text"

//   Uniform handler shape for one flow command; the style is resolved by the caller.
//   Handlers that do not need the command buffer receive nil for it.
Flow_Command_Handler :: #type proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context)

//   Dispatch table mapping each dynview command kind to its flow handler.
//   Kinds with no flow behavior (blocks, copyable text, line-break) map to nil.
FLOW_COMMAND_HANDLERS :: [dynviewmodel.Dynview_Command_Kind]Flow_Command_Handler{
    .Begin_Block = nil,
    .End_Block = nil,
    .Line_Break = nil,
    .Divider = nil,
    .Text_Run = consume_text_based_command,
    .Math_Glyph_Run = consume_text_based_command,
    .Math_Block = consume_text_based_command,
    .Script_Attach = consume_text_based_command,
    .Frac = consume_text_based_command,
    .Stretch_Delimiter = consume_text_based_command,
    .Matrix = consume_text_based_command,
    .Style_Override = consume_text_based_command,
    .Stack = consume_text_based_command,
    .Large_Op = consume_large_op_command,
    .Accent_Bar = consume_text_based_command,
    .Radical_Bar = consume_text_based_command,
    .Inline_Line = flow_handle_inline_line,
    .Inline_Box = flow_handle_inline_box,
    .Inline_Circle = flow_handle_inline_circle,
    .Inline_Filled_Box = flow_handle_inline_filled_box,
    .Inline_Filled_Circle = flow_handle_inline_filled_circle,
    .Inline_Pie_Section = flow_handle_inline_pie_section,
    .Inline_Perpendicular = flow_handle_inline_perpendicular,
    .Inline_Triangle = flow_handle_inline_triangle,
    .Inline_Pentagon = flow_handle_inline_pentagon,
}

Dynview_Flow_State :: struct {
    row: int,
    col: int,
    had_visible: bool,
}

Dynview_Draw_Context :: struct {
    encoder: ^native.Draw_Encoder,
    enabled: bool,
    state: ^core.Euclid_General_State,
    panel: geometry.Rectangle,
    scroll_y: f32,
    text_padding: f32,
    text_row_height: f32,
    wrap_advance: f32,
    font_size: f32,
    fallback_font: font.Font_Face,
}

Perpendicular_Colors :: struct {
    top: dynviewmodel.Color,
    stem: dynviewmodel.Color,
}

Triangle_Colors :: struct {
    fill: dynviewmodel.Color,
    edge1: dynviewmodel.Color,
    edge2: dynviewmodel.Color,
    edge3: dynviewmodel.Color,
}

Pentagon_Colors :: struct {
    fill: dynviewmodel.Color,
    edge1: dynviewmodel.Color,
    edge2: dynviewmodel.Color,
    edge3: dynviewmodel.Color,
    edge4: dynviewmodel.Color,
    edge5: dynviewmodel.Color,
}

Inline_Shape_Frame :: struct {
    rect: geometry.Rectangle,
    cols: int,
    max_cols: int,
    visible: bool,
}

Pie_Section_Bounds :: struct {
    x_min: f32,
    x_max: f32,
    y_min: f32,
    y_max: f32,
}

//   Style inputs for one pie-section draw (stroke and color).
Pie_Section_Style :: struct {
    stroke: f32,
    color: dynviewmodel.Color,
}

// Pie_Section_Geometry locates one radial sweep in panel coordinates.
Pie_Section_Geometry :: struct {
    center: geometry.Vector2,
    radius: f32,
    start_degrees: f32,
    end_degrees: f32,
}

//   Vertical span scales for one inline-shape frame within its row.
Flow_Shape_Span :: struct {
    y_start_scale: f32,
    y_end_scale: f32,
}

//   Geometry of one inline atom in the current flow row, when visible.
Flow_Atom_Frame :: struct {
    atom_x: f32,
    atom_w: f32,
    row_y: f32,
    advance: f32,
    visible: bool,
}

//   Resolve the style-specific font for a draw context, falling back when state is nil.
style_font_key :: #force_inline proc(style: dyncore.Dynview_Text_Style) -> font.Font_Key {
    flags := style.font_flags
    if flags == .None {
        flags = fontmodel.Font_Variant_Flags.Regular
        if style.bold {
            flags = .Bold
        }
        if style.italic {
            flags = fontmodel.Font_Variant_Flags(
                u32(flags) | u32(fontmodel.Font_Variant_Flags.Italic))
        }
    }
    return font.font_key_from_flags(flags)
}

//   Resolve the style-specific font for a draw context, falling back when state is nil.
style_font :: #force_inline proc(
    draw_ctx: ^Dynview_Draw_Context,
    style: dyncore.Dynview_Text_Style) -> font.Font_Face {
    if draw_ctx == nil || draw_ctx^.state == nil {
        return draw_ctx^.fallback_font
    }

    return font.cache_resolve(
        &draw_ctx^.state^.font_cache, style_font_key(style))
}

//   Advance flow cursor to the next row when no columns remain in current row.
wrap_if_full :: #force_inline proc(flow: ^Dynview_Flow_State, max_cols: int) {
    if max_cols <= 0 {
        return
    }

    if flow^.col >= max_cols {
        flow^.row += 1
        flow^.col = 0
    }
}

//   Resolve draw color using command brush override with style fallback.
command_draw_color :: #force_inline proc(
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style) -> dynviewmodel.Color {

    if cmd.has_brush_color {
        return cmd.brush_color
    }
    return style.color
}

//   Return edge_color unless it is fully transparent zero, else the fallback.
shape_edge_color_or :: #force_inline proc(
    edge_color: dynviewmodel.Color, fallback: dynviewmodel.Color) -> dynviewmodel.Color {
    if edge_color.r == 0 && edge_color.g == 0 && edge_color.b == 0 && edge_color.a == 0 {
        return fallback
    }
    return edge_color
}

//   Normalize one degree angle into the [0, 360) range.
normalize_angle_degrees :: #force_inline proc(angle: f32) -> f32 {
    normalized := angle
    for normalized < 0 {
        normalized += 360
    }
    for normalized >= 360 {
        normalized -= 360
    }
    return normalized
}

//   Compute positive sweep degrees from start to end with wraparound.
positive_sweep_degrees :: #force_inline proc(start_degrees, end_degrees: f32) -> f32 {
    start_n := normalize_angle_degrees(start_degrees)
    end_n := normalize_angle_degrees(end_degrees)
    sweep := end_n - start_n
    if sweep < 0 {
        sweep += 360
    }
    return sweep
}

//   Compute one point on a circle from center/radius and degree angle.
pie_point :: #force_inline proc(
    center: geometry.Vector2, radius, angle_degrees: f32) -> geometry.Vector2 {
    radians := angle_degrees * math.PI / 180.0
    return geometry.Vector2{
        center.x + radius * f32(math.cos(f64(radians))),
        center.y - radius * f32(math.sin(f64(radians))),
    }
}

//   Return true when angle lies inside the inclusive start->end positive sweep.
pie_angle_in_sweep :: #force_inline proc(
    angle_degrees,
    start_degrees,
    sweep_degrees: f32) -> bool {

    delta := normalize_angle_degrees(angle_degrees - start_degrees)
    return delta <= sweep_degrees + 0.0001
}

//   Compute tight wedge bounds including center and cardinal sweep crossings.
pie_section_bounds :: #force_inline proc(
    radius,
    start_degrees,
    end_degrees: f32) -> Pie_Section_Bounds {

    start_n := normalize_angle_degrees(start_degrees)
    end_n := normalize_angle_degrees(end_degrees)
    sweep := positive_sweep_degrees(start_n, end_n)

    // Expand the running bounds to include the point at one degree angle.
    include_bound_angle :: #force_inline proc(
        angle_degrees: f32, radius: f32, bounds: ^Pie_Section_Bounds) {
        radians := angle_degrees * math.PI / 180.0
        x := radius * f32(math.cos(f64(radians)))
        y := -radius * f32(math.sin(f64(radians)))
        bounds.x_min = min(bounds.x_min, x)
        bounds.x_max = max(bounds.x_max, x)
        bounds.y_min = min(bounds.y_min, y)
        bounds.y_max = max(bounds.y_max, y)
    }

    bounds: Pie_Section_Bounds = {}
    include_bound_angle(start_n, radius, &bounds)
    include_bound_angle(end_n, radius, &bounds)

    cardinals := [?]f32{0, 90, 180, 270}
    for i in 0..<len(cardinals) {
        angle := cardinals[i]
        if pie_angle_in_sweep(angle, start_n, sweep) {
            include_bound_angle(angle, radius, &bounds)
        }
    }

    return bounds
}

//   Draw a filled pie section using a deterministic triangle fan.
draw_filled_pie_section :: proc(
    encoder: ^native.Draw_Encoder, shape: Pie_Section_Geometry,
    color: dynviewmodel.Color) {

    sweep := positive_sweep_degrees(shape.start_degrees, shape.end_degrees)
    if sweep <= 0 {
        return
    }

    segments := max(1, int(math.ceil(f64(sweep / 8.0))))
    for i in 0..<segments {
        t0 := f32(i) / f32(segments)
        t1 := f32(i + 1) / f32(segments)
        a0 := normalize_angle_degrees(shape.start_degrees + sweep * t0)
        a1 := normalize_angle_degrees(shape.start_degrees + sweep * t1)
        p0 := pie_point(shape.center, shape.radius, a0)
        p1 := pie_point(shape.center, shape.radius, a1)
        _ = native.draw_encoder_triangle(encoder, shape.center, p0, p1, color)
    }
}

//   Draw one pie-section outline with arc and radial edges.
draw_pie_section_outline :: proc(
    encoder: ^native.Draw_Encoder, shape: Pie_Section_Geometry,
    style: Pie_Section_Style) {

    stroke := style.stroke
    color := style.color
    sweep := positive_sweep_degrees(shape.start_degrees, shape.end_degrees)
    if sweep <= 0 {
        return
    }

    segments := max(1, int(math.ceil(f64(sweep / 8.0))))
    prev := pie_point(shape.center, shape.radius, shape.start_degrees)
    for i in 0..<segments {
        t := f32(i + 1) / f32(segments)
        angle := normalize_angle_degrees(shape.start_degrees + sweep * t)
        next_point := pie_point(shape.center, shape.radius, angle)
        _ = native.draw_encoder_line(encoder, prev, next_point, stroke, color)
        prev = next_point
    }

    start_point := pie_point(shape.center, shape.radius, shape.start_degrees)
    end_point := pie_point(shape.center, shape.radius, shape.end_degrees)
    _ = native.draw_encoder_line(encoder, shape.center, start_point, stroke, color)
    _ = native.draw_encoder_line(encoder, shape.center, end_point, stroke, color)
}

//   Draw one perpendicular shape with the primary line on the bottom edge.
draw_perpendicular_shape :: proc(
    encoder: ^native.Draw_Encoder,
    rect: geometry.Rectangle,
    stroke: f32,
    colors: Perpendicular_Colors) {

    bottom_y := rect.y + rect.height
    bottom_left: geometry.Vector2 = {rect.x, bottom_y}
    bottom_right: geometry.Vector2 = {rect.x + rect.width, bottom_y}
    stem_x := rect.x + rect.width * 0.5
    _ = native.draw_encoder_line(
        encoder, bottom_left, bottom_right, stroke, colors.top)
    _ = native.draw_encoder_line(encoder, {stem_x, rect.y},
        {stem_x, bottom_y}, stroke, colors.stem)
}

//   Draw one triangle shape with optional fill and per-edge colors.
draw_triangle_shape :: proc(
    encoder: ^native.Draw_Encoder,
    rect: geometry.Rectangle,
    filled: bool,
    colors: Triangle_Colors,
    stroke: f32) {

    apex: geometry.Vector2 = {rect.x + rect.width * 0.5, rect.y}
    base_left: geometry.Vector2 = {rect.x, rect.y + rect.height}
    base_right: geometry.Vector2 = {rect.x + rect.width, rect.y + rect.height}
    if filled {
        _ = native.draw_encoder_triangle(
            encoder, apex, base_left, base_right, colors.fill)
    }
    if stroke <= 0 {
        return
    }
    _ = native.draw_encoder_line(encoder, apex, base_left, stroke, colors.edge1)
    _ = native.draw_encoder_line(
        encoder, base_left, base_right, stroke, colors.edge2)
    _ = native.draw_encoder_line(encoder, base_right, apex, stroke, colors.edge3)
}

//   Draw one pentagon shape with optional fill and per-edge colors.
draw_pentagon_shape :: proc(
    encoder: ^native.Draw_Encoder,
    rect: geometry.Rectangle,
    filled: bool,
    colors: Pentagon_Colors,
    stroke: f32) {

    center_x := rect.x + rect.width * 0.5
    center_y := rect.y + rect.height * 0.5
    radius_x := max(1.0, rect.width * 0.5)
    radius_y := max(1.0, rect.height * 0.5)
    start_angle: f32 = -90.0

    points: [5]geometry.Vector2
    for i in 0..<5 {
        angle := start_angle + f32(i) * 72.0
        radians := angle * f32(math.PI) / 180.0
        points[i] = geometry.Vector2{
            center_x + radius_x * math.cos_f32(radians),
            center_y + radius_y * math.sin_f32(radians),
        }
    }

    if filled {
        for i in 1..<4 {
            _ = native.draw_encoder_triangle(
                encoder, points[i], points[0], points[i + 1], colors.fill)
        }
    }

    if stroke <= 0 {
        return
    }

    _ = native.draw_encoder_line(encoder, points[0], points[1], stroke, colors.edge1)
    _ = native.draw_encoder_line(encoder, points[1], points[2], stroke, colors.edge2)
    _ = native.draw_encoder_line(encoder, points[2], points[3], stroke, colors.edge3)
    _ = native.draw_encoder_line(encoder, points[3], points[4], stroke, colors.edge4)
    _ = native.draw_encoder_line(encoder, points[4], points[0], stroke, colors.edge5)
}

//   Prepare one inline-shape frame using the current flow cursor and row height.
flow_inline_shape_frame :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context,
    span: Flow_Shape_Span) -> Inline_Shape_Frame {

    y_start_scale := span.y_start_scale
    y_end_scale := span.y_end_scale
    max_cols := dynlayout.chars_per_row_for_style(
        draw_ctx^.panel.width, draw_ctx^.text_padding, draw_ctx^.wrap_advance, style)
    if max_cols <= 0 {
        max_cols = 1
    }

    cols := dynlayout.inline_box_cols(cmd, style, draw_ctx^.wrap_advance, max_cols)
    if flow^.col > 0 && flow^.col + cols > max_cols {
        flow^.row += 1
        flow^.col = 0
    }

    if draw_ctx^.enabled {
        row_y := draw_ctx^.panel.y + draw_ctx^.text_padding + f32(flow^.row) *
            draw_ctx^.text_row_height - draw_ctx^.scroll_y
        if row_y + draw_ctx^.text_row_height >= draw_ctx^.panel.y &&
            row_y <= draw_ctx^.panel.y + draw_ctx^.panel.height {

            effective_advance := dyncore.effective_advance(style, draw_ctx^.wrap_advance)
            atom_x := draw_ctx^.panel.x + draw_ctx^.text_padding +
                f32(flow^.col) * effective_advance
            atom_w := f32(cols) * effective_advance
            top_y := row_y + draw_ctx^.text_row_height * y_start_scale
            bottom_y := row_y + draw_ctx^.text_row_height * y_end_scale
            return {
                rect = {
                    x = atom_x,
                    y = top_y,
                    width = atom_w,
                    height = max(1.0, bottom_y - top_y),
                },
                cols = cols,
                max_cols = max_cols,
                visible = true,
            }
        }
    }

    return Inline_Shape_Frame{
        rect = {},
        cols = cols,
        max_cols = max_cols,
        visible = false,
    }
}

//   Consume one text run in flow layout, optionally drawing each wrapped segment.
flow_consume_text_run :: proc(
    flow: ^Dynview_Flow_State,
    text: string,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    max_cols := flow_max_cols(style, draw_ctx)

    start := 0
    for start < len(text) {
        wrap_if_full(flow, max_cols)

        available := max_cols - flow^.col
        if available <= 0 {
            flow^.row += 1
            flow^.col = 0
            continue
        }

        span := dyncore.next_wrapped_text_span(text, start, available)
        if !flow_consume_text_span(flow, text, span, style, draw_ctx) {
            break
        }
        start = span.next_start
    }
}

//   Draw one wrapped text span and advance the flow cursor; false stops iteration.
flow_consume_text_span :: proc(
    flow: ^Dynview_Flow_State,
    text: string,
    span: dyncore.Wrapped_Text_Span,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) -> bool {

    line_text := text[span.line_start:span.line_end]
    line_len := dyncore.text_codepoint_count_span(line_text, 0, len(line_text))
    if line_len <= 0 || span.next_start <= span.line_start {
        return false
    }

    flow_draw_text_line(flow, line_text, line_len, style, draw_ctx)

    flow^.had_visible = true
    flow^.col += line_len

    if span.next_start < len(text) {
        flow^.row += 1
        flow^.col = 0
    }
    return true
}

//   Draw one visible dynview text line at resolved coordinates.
flow_draw_text_line_content :: proc(
    line_text: string, line_x, row_y: f32,
    style: dyncore.Dynview_Text_Style, draw_ctx: ^Dynview_Draw_Context) {
    text_font: viewtext.Ui_Text_Font = {
        font = style_font(draw_ctx, style),
        font_size = draw_ctx^.font_size,
    }
    if draw_ctx^.state != nil {
        resolver := font.cache_terminal_resolver(&draw_ctx^.state^.font_cache)
        viewtext.ui_text_shaped({
            encoder = draw_ctx.encoder,
            resolver = resolver,
            key = style_font_key(style),
            text = line_text,
            position = {line_x, row_y},
            color = style.color,
            font = text_font,
        })
    }
}

//   Draw one wrapped text line at the current flow position when it is visible.
flow_draw_text_line :: proc(
    flow: ^Dynview_Flow_State,
    line_text: string,
    line_len: int,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    if !draw_ctx^.enabled {
        return
    }
    row_y := draw_ctx^.panel.y + draw_ctx^.text_padding +
        f32(flow^.row) * draw_ctx^.text_row_height - draw_ctx^.scroll_y
    if row_y + draw_ctx^.text_row_height < draw_ctx^.panel.y ||
        row_y > draw_ctx^.panel.y + draw_ctx^.panel.height {
        return
    }

    advance := dyncore.effective_advance(style, draw_ctx^.wrap_advance)
    line_x := draw_ctx^.panel.x + draw_ctx^.text_padding +
        f32(flow^.col)*advance
    if style.alignment == .Center && flow^.col == 0 {
        line_x = draw_ctx^.panel.x +
            (draw_ctx^.panel.width - f32(line_len)*advance)*0.5
    }

    flow_draw_text_line_content(line_text, line_x, row_y, style, draw_ctx)
    if style.underline {
        underline_y := row_y + draw_ctx^.font_size + 1
        _ = native.draw_encoder_line(draw_ctx^.encoder,
            {line_x, underline_y},
            {line_x + f32(line_len)*advance, underline_y}, 1, style.color)
    }
}

//   Resolve the clamped max columns for one style in the current panel.
flow_max_cols :: #force_inline proc(
    style: dyncore.Dynview_Text_Style, draw_ctx: ^Dynview_Draw_Context) -> int {

    max_cols := dynlayout.chars_per_row_for_style(
        draw_ctx^.panel.width,
        draw_ctx^.text_padding,
        draw_ctx^.wrap_advance,
        style)
    if max_cols <= 0 {
        max_cols = 1
    }
    return max_cols
}

//   Advance the flow cursor to a fresh row when the atom does not fit.
flow_wrap_for_cols :: #force_inline proc(
    flow: ^Dynview_Flow_State, cols, max_cols: int) {

    if flow^.col > 0 && flow^.col + cols > max_cols {
        flow^.row += 1
        flow^.col = 0
    }
}

//   Compute the current row's top y and whether it is visible in the panel.
//
// Returns:
//   - row_y: Top y of the current flow row.
//   - visible: true when the row intersects the panel.
flow_row_position :: #force_inline proc(
    flow: ^Dynview_Flow_State,
    draw_ctx: ^Dynview_Draw_Context) -> (f32, bool) {

    row_y := draw_ctx^.panel.y + draw_ctx^.text_padding +
        f32(flow^.row) * draw_ctx^.text_row_height - draw_ctx^.scroll_y
    visible := draw_ctx^.enabled &&
        row_y + draw_ctx^.text_row_height >= draw_ctx^.panel.y &&
        row_y <= draw_ctx^.panel.y + draw_ctx^.panel.height
    return row_y, visible
}

//   Consume one inline-line atom in flow layout, optionally drawing it.
flow_consume_inline_line :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_line_cols(cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)

    row_y, visible := flow_row_position(flow, draw_ctx)
    if visible {
        effective_advance := dyncore.effective_advance(style, draw_ctx^.wrap_advance)
        line_x := draw_ctx^.panel.x + draw_ctx^.text_padding +
            f32(flow^.col) * effective_advance
        line_w := f32(cols) * effective_advance
        baseline_y := row_y + draw_ctx^.text_row_height * 0.62
        thickness := max(1.0, cmd.inline_atom_stroke)
        start_pos: geometry.Vector2 = {line_x, baseline_y}
        end_pos: geometry.Vector2 = {line_x + line_w, baseline_y}
        _ = native.draw_encoder_line(draw_ctx^.encoder,
            start_pos, end_pos, thickness, command_draw_color(cmd, style))
    }

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

// flow_draw_inline_box draws one visible inline box frame.
flow_draw_inline_box :: proc(
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context, frame: Flow_Atom_Frame) {
    if frame.visible {
        raw_h := cmd.inline_box_height * frame.advance
        box_h := max(4.0, min(draw_ctx^.text_row_height - 3, raw_h))
        box_y := frame.row_y + (draw_ctx^.text_row_height - box_h) * 0.5
        stroke := max(1.0, cmd.inline_atom_stroke)
        top_left: geometry.Vector2 = {frame.atom_x, box_y}
        top_right: geometry.Vector2 = {frame.atom_x + frame.atom_w, box_y}
        bottom_left: geometry.Vector2 = {frame.atom_x, box_y + box_h}
        bottom_right: geometry.Vector2 = {
            frame.atom_x + frame.atom_w, box_y + box_h}
        base_color := command_draw_color(cmd, style)
        edge1 := shape_edge_color_or(cmd.shape_edge_color_1, base_color)
        edge2 := shape_edge_color_or(cmd.shape_edge_color_2, base_color)
        edge3 := shape_edge_color_or(cmd.shape_edge_color_3, base_color)
        edge4 := shape_edge_color_or(cmd.shape_edge_color_4, base_color)
        _ = native.draw_encoder_line(
            draw_ctx^.encoder, top_left, top_right, stroke, edge1)
        _ = native.draw_encoder_line(
            draw_ctx^.encoder, top_right, bottom_right, stroke, edge2)
        _ = native.draw_encoder_line(
            draw_ctx^.encoder, bottom_right, bottom_left, stroke, edge3)
        _ = native.draw_encoder_line(
            draw_ctx^.encoder, bottom_left, top_left, stroke, edge4)
    }
}

//   Consume one inline-box atom in flow layout, optionally drawing it.
flow_consume_inline_box :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_box_cols(cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)
    flow_draw_inline_box(
        cmd, style, draw_ctx, flow_inline_atom_frame(flow, style, draw_ctx, cols))

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

//   Compute the current inline atom's geometry, advancing the cursor on wrap.
//
// Returns:
//   - frame: Atom geometry; visible is false when the row is off-panel.
flow_inline_atom_frame :: proc(
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context,
    cols: int) -> Flow_Atom_Frame {

    frame: Flow_Atom_Frame = {}
    row_y, visible := flow_row_position(flow, draw_ctx)
    frame.row_y = row_y
    frame.visible = visible
    if !visible {
        return frame
    }
    frame.advance = dyncore.effective_advance(style, draw_ctx^.wrap_advance)
    frame.atom_x = draw_ctx^.panel.x + draw_ctx^.text_padding +
        f32(flow^.col) * frame.advance
    frame.atom_w = f32(cols) * frame.advance
    return frame
}

//   Draw one inline circle outline within an atom frame.
draw_flow_inline_circle :: #force_inline proc(
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context,
    frame: Flow_Atom_Frame) {

    radius := max(2.0, min(frame.atom_w * 0.5, draw_ctx^.text_row_height * 0.45))
    center: geometry.Vector2 = {frame.atom_x + frame.atom_w * 0.5,
        frame.row_y + draw_ctx^.text_row_height * 0.58}
    color := command_draw_color(cmd, style)
    stroke := max(1.0, cmd.inline_atom_stroke)
    _ = native.draw_encoder_ring(
        draw_ctx^.encoder, center, max(0, radius - stroke), radius, color)
}

//   Compute the inline box rect within an atom frame.
flow_inline_box_rect :: #force_inline proc(
    cmd: dynviewmodel.Dynview_Command,
    draw_ctx: ^Dynview_Draw_Context,
    frame: Flow_Atom_Frame) -> geometry.Rectangle {

    raw_h := cmd.inline_box_height * frame.advance
    box_h := max(4.0, min(draw_ctx^.text_row_height - 3, raw_h))
    box_y := frame.row_y + (draw_ctx^.text_row_height - box_h) * 0.5
    return {
        x = frame.atom_x,
        y = box_y,
        width = frame.atom_w,
        height = box_h,
    }
}

//   Consume one inline-circle atom in flow layout, optionally drawing it.
flow_consume_inline_circle :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_pie_section_cols(
        cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)

    frame := flow_inline_atom_frame(flow, style, draw_ctx, cols)
    if frame.visible {
        draw_flow_inline_circle(cmd, style, draw_ctx, frame)
    }

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

//   Consume one filled inline-box atom in flow layout, optionally drawing it.
flow_consume_inline_filled_box :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_box_cols(cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)

    frame := flow_inline_atom_frame(flow, style, draw_ctx, cols)
    if frame.visible {
        rect := flow_inline_box_rect(cmd, draw_ctx, frame)
        _ = native.draw_encoder_rectangle(
            draw_ctx^.encoder, rect, command_draw_color(cmd, style))
        if cmd.inline_outline_stroke > 0 {
            _ = native.draw_encoder_rectangle_outline(draw_ctx^.encoder,
                rect, max(1.0, cmd.inline_outline_stroke), style.color)
        }
    }

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

//   Draw one filled inline circle within an atom frame, with optional outline.
draw_flow_inline_filled_circle :: #force_inline proc(
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context,
    frame: Flow_Atom_Frame) {

    radius := max(2.0, min(frame.atom_w * 0.5, draw_ctx^.text_row_height * 0.45))
    center: geometry.Vector2 = {frame.atom_x + frame.atom_w * 0.5,
        frame.row_y + draw_ctx^.text_row_height * 0.58}
    _ = native.draw_encoder_circle(
        draw_ctx^.encoder, center, radius, command_draw_color(cmd, style))

    if cmd.inline_outline_stroke > 0 {
        stroke := max(1.0, cmd.inline_outline_stroke)
        _ = native.draw_encoder_ring(draw_ctx^.encoder, center,
            max(0, radius - stroke), radius, style.color)
    }
}

//   Consume one filled inline-circle atom in flow layout, optionally drawing it.
flow_consume_inline_filled_circle :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_circle_cols(
        cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)

    frame := flow_inline_atom_frame(flow, style, draw_ctx, cols)
    if frame.visible {
        draw_flow_inline_filled_circle(cmd, style, draw_ctx, frame)
    }

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

//   Draw one inline pie-section wedge within an atom frame.
draw_flow_inline_pie_section :: #force_inline proc(
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context,
    frame: Flow_Atom_Frame) {

    radius := max(2.0, cmd.inline_atom_dimension * frame.advance)
    bounds := pie_section_bounds(
        radius,
        cmd.pie_start_angle_degrees,
        cmd.pie_end_angle_degrees)
    wedge_height := max(1.0, bounds.y_max - bounds.y_min)
    center: geometry.Vector2 = {
        frame.atom_x + (-bounds.x_min),
        frame.row_y + draw_ctx^.text_row_height * 0.58 -
            wedge_height * 0.5 + (-bounds.y_min),
    }
    fill_color := command_draw_color(cmd, style)
    outline_color := cmd.has_outline_color ? cmd.outline_color : style.color
    stroke := max(1.0, cmd.inline_outline_stroke)
    shape: Pie_Section_Geometry = {
        center = center,
        radius = radius,
        start_degrees = cmd.pie_start_angle_degrees,
        end_degrees = cmd.pie_end_angle_degrees,
    }
    if cmd.pie_is_filled {
        draw_filled_pie_section(draw_ctx^.encoder, shape, fill_color)
    }
    if !cmd.pie_is_filled || cmd.inline_outline_stroke > 0 {
        draw_pie_section_outline(draw_ctx^.encoder, shape, Pie_Section_Style{
            stroke = stroke,
            color = outline_color,
        })
    }
}

//   Consume one inline pie-section atom in flow layout, optionally drawing it.
flow_consume_inline_pie_section :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    max_cols := flow_max_cols(style, draw_ctx)
    cols := dynlayout.inline_circle_cols(
        cmd, style, draw_ctx^.wrap_advance, max_cols)
    flow_wrap_for_cols(flow, cols, max_cols)

    frame := flow_inline_atom_frame(flow, style, draw_ctx, cols)
    if frame.visible {
        draw_flow_inline_pie_section(cmd, style, draw_ctx, frame)
    }

    flow^.had_visible = true
    flow^.col += cols
    wrap_if_full(flow, max_cols)
}

//   Consume one inline-perpendicular atom in flow layout, optionally drawing it.
flow_consume_inline_perpendicular :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    frame := flow_inline_shape_frame(flow, cmd, style, draw_ctx, Flow_Shape_Span{
        y_start_scale = 0.34,
        y_end_scale = 0.74,
    })
    if frame.visible {
        draw_perpendicular_shape(draw_ctx^.encoder, frame.rect,
            max(1.0, cmd.inline_atom_stroke), Perpendicular_Colors{
                top = command_draw_color(cmd, style),
                stem = cmd.shape_edge_color_1,
            })
    }

    flow^.had_visible = true
    flow^.col += frame.cols
    wrap_if_full(flow, frame.max_cols)
}

//   Consume one inline-triangle atom in flow layout, optionally drawing it.
flow_consume_inline_triangle :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    frame := flow_inline_shape_frame(flow, cmd, style, draw_ctx, Flow_Shape_Span{
        y_start_scale = 0.30,
        y_end_scale = 0.78,
    })
    if frame.visible {
        base_color := command_draw_color(cmd, style)
        draw_triangle_shape(draw_ctx^.encoder, frame.rect, cmd.shape_is_filled,
            Triangle_Colors{
                fill = base_color,
                edge1 = shape_edge_color_or(cmd.shape_edge_color_1, base_color),
                edge2 = shape_edge_color_or(cmd.shape_edge_color_2, base_color),
                edge3 = shape_edge_color_or(cmd.shape_edge_color_3, base_color),
            }, max(1.0, cmd.inline_atom_stroke))
    }

    flow^.had_visible = true
    flow^.col += frame.cols
    wrap_if_full(flow, frame.max_cols)
}

//   Consume one inline-pentagon atom in flow layout, optionally drawing it.
flow_consume_inline_pentagon :: proc(
    flow: ^Dynview_Flow_State,
    cmd: dynviewmodel.Dynview_Command,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    frame := flow_inline_shape_frame(flow, cmd, style, draw_ctx, Flow_Shape_Span{
        y_start_scale = 0.30,
        y_end_scale = 0.78,
    })
    if frame.visible {
        base_color := command_draw_color(cmd, style)
        draw_pentagon_shape(draw_ctx^.encoder, frame.rect,
            cmd.shape_is_filled, Pentagon_Colors{
                fill = base_color,
                edge1 = shape_edge_color_or(cmd.shape_edge_color_1, base_color),
                edge2 = shape_edge_color_or(cmd.shape_edge_color_2, base_color),
                edge3 = shape_edge_color_or(cmd.shape_edge_color_3, base_color),
                edge4 = shape_edge_color_or(cmd.shape_edge_color_4, base_color),
                edge5 = shape_edge_color_or(cmd.shape_edge_color_5, base_color),
            }, max(1.0, cmd.inline_atom_stroke))
    }

    flow^.had_visible = true
    flow^.col += frame.cols
    wrap_if_full(flow, frame.max_cols)
}

//  Consume a text based command for the given flow
consume_text_based_command :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    text := dyncore.text_for_command(buffer, cmd)
    text_style := style
    if cmd.has_brush_color {
        text_style.color = cmd.brush_color
    }
    flow_consume_text_run(flow, text, text_style, draw_ctx)
}

//  Consume a large op command for the given flow
consume_large_op_command :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {

    text := dynlayout.large_op_visible_text(buffer, cmd)
    flow_consume_text_run(flow, text, style, draw_ctx)
}

//   Adapt flow_consume_inline_line to the uniform table handler shape.
flow_handle_inline_line :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_line(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_box to the uniform table handler shape.
flow_handle_inline_box :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_box(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_circle to the uniform table handler shape.
flow_handle_inline_circle :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_circle(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_filled_box to the uniform table handler shape.
flow_handle_inline_filled_box :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_filled_box(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_filled_circle to the uniform table handler shape.
flow_handle_inline_filled_circle :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_filled_circle(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_pie_section to the uniform table handler shape.
flow_handle_inline_pie_section :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_pie_section(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_perpendicular to the uniform table handler shape.
flow_handle_inline_perpendicular :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_perpendicular(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_triangle to the uniform table handler shape.
flow_handle_inline_triangle :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_triangle(flow, cmd, style, draw_ctx)
}

//   Adapt flow_consume_inline_pentagon to the uniform table handler shape.
flow_handle_inline_pentagon :: proc(
    cmd: dynviewmodel.Dynview_Command,
    buffer: ^dynviewmodel.Dynview_Command_Buffer,
    flow: ^Dynview_Flow_State,
    style: dyncore.Dynview_Text_Style,
    draw_ctx: ^Dynview_Draw_Context) {
    flow_consume_inline_pentagon(flow, cmd, style, draw_ctx)
}
