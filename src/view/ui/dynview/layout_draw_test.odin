package ui_dynview

import dynviewmodel "../../../dynview/model"
import native "../../native"
import font "../../font"

import "core:testing"

import core "../../../core"
import dynmath "../../../dynview/math"
import dyncore "../../../dynview/core"
import theme "../theme"

// Verify explicit text/math ink maps while default document text retains its policy.
@(test)
layout_draw_test_monochrome_maps_explicit_text_and_math_ink :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.animation.monochrome = true
    ctx: Layout_Draw_Context = {
        state = state,
    }

    testing.expect_value(t,
        layout_draw_style(ctx, dyncore.DYNVIEW_STYLE_DEFAULT).color,
        dyncore.STYLE_DEFAULT.color)
    ctx.has_authored_ink = true
    ctx.authored_ink = {70, 130, 180, 77}
    testing.expect_value(t,
        layout_draw_style(ctx, dyncore.DYNVIEW_STYLE_DEFAULT).color, {185, 185, 185, 77})
    testing.expect_value(t, document_selected_draw_color(ctx, {
        present = true,
        value = {255, 130, 171, 33},
    }), {230, 230, 230, 33})
    item: dynviewmodel.Dynview_Layout_Item = {
        has_brush_color = true,
        brush_color = {70, 130, 180, 77},
    }
    params := text_run_draw_params(ctx,
        layout_draw_style(ctx, dyncore.DYNVIEW_STYLE_DEFAULT), item, {}, 0)
    testing.expect_value(t, params.text_color, {185, 185, 185, 77})
}

// Verify all explicit fill, outline, and edge colors resolve without touching absent sentinels.
@(test)
layout_draw_test_monochrome_maps_independent_shape_inks :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.animation.monochrome = true
    ctx: Layout_Draw_Context = {
        state = state,
    }
    shape: dynviewmodel.Dynview_Document_Shape = {
        present = true,
        kind = .Pentagon,
        color = {
            present = true,
            value = {70, 130, 180, 255},
        },
        width = 4,
        height = 4,
        thickness = 1,
        fill_color = {
            present = true,
            value = {255, 130, 171, 200},
        },
        arc_color = {
            present = true,
            value = {205, 198, 115, 180},
        },
        edge_colors = {
            {
                present = true,
                value = {153, 153, 153, 170},
            },
            {
                present = true,
                value = {255, 187, 255, 160},
            },
            {
                present = true,
                value = {144, 238, 144, 150},
            },
            {
                present = true,
                value = {178, 34, 34, 140},
            },
            {},
        },
    }
    item, ok := document_shape_draw_item({}, shape, 8)
    testing.expect(t, ok)
    resolved := document_shape_resolve_ink(ctx, item, shape, {})
    testing.expect_value(t, resolved.brush_color,
        dynviewmodel.Color{230, 230, 230, 200})
    testing.expect_value(t, resolved.outline_color,
        dynviewmodel.Color{210, 210, 210, 180})
    testing.expect_value(t, resolved.shape_edge_color_1,
        dynviewmodel.Color{165, 165, 165, 170})
    testing.expect_value(t, resolved.shape_edge_color_2,
        dynviewmodel.Color{245, 245, 245, 160})
    testing.expect_value(t, resolved.shape_edge_color_3,
        dynviewmodel.Color{220, 220, 220, 150})
    testing.expect_value(t, resolved.shape_edge_color_4,
        dynviewmodel.Color{190, 190, 190, 140})
    testing.expect_value(t, resolved.shape_edge_color_5, dynviewmodel.Color{})
}

// Verify enhanced appearance changes only defaults, with selected and authored provenance intact.
@(test)
layout_draw_test_increased_defaults_preserve_authored_color :: proc(t: ^testing.T) {
    encoder: native.Draw_Encoder
    theme.prepare_draw_colors(&encoder, true)
    ctx: Layout_Draw_Context = {
        encoder = &encoder,
    }
    testing.expect_value(t, document_selected_draw_color(ctx, {}),
        theme.appearance_color(true, .Text))
    authored: dynviewmodel.Dynview_Document_Color = {
        present = true,
        value = dyncore.UI_TEXT_COLOR,
    }
    testing.expect_value(t, document_selected_draw_color(ctx, authored), authored.value)
    for entry in dyncore.STYLE_TABLE {
        style := layout_draw_style(ctx, entry.id)
        style.color = entry.style.color
        testing.expect_value(t, style, entry.style)
    }
    ctx.selected_text = true
    testing.expect_value(t, document_selected_draw_color(ctx, {}),
        theme.appearance_color(true, .Text_Selection_Foreground))
    testing.expect_value(t, document_selected_draw_color(ctx, authored), authored.value)
}

// Verify selection changes only the foreground of stock styles, not typography or authored colors.
@(test)
layout_draw_test_selection_preserves_style_and_authored_colors :: proc(t: ^testing.T) {
    ctx: Layout_Draw_Context = {
        selected_text = true,
    }
    for entry in dyncore.STYLE_TABLE {
        selected := layout_draw_style(ctx, entry.id)
        testing.expect_value(t, selected.color, theme.UI_TEXT_SELECTION_FOREGROUND_COLOR)
        selected.color = entry.style.color
        testing.expect_value(t, selected, entry.style)
    }
    testing.expect_value(t, document_selected_draw_color(ctx, {}),
        theme.UI_TEXT_SELECTION_FOREGROUND_COLOR)
    colors := [?]dynviewmodel.Color{dyncore.UI_TEXT_COLOR, {120, 200, 90, 255}}
    for authored in colors {
        testing.expect_value(t, document_selected_draw_color(ctx, {
            present = true,
            value = authored,
        }), authored)
    }
    testing.expect_value(t, document_selected_draw_color({}, {}), dyncore.UI_TEXT_COLOR)
    item: dynviewmodel.Dynview_Layout_Item = {
        has_brush_color = true,
        brush_color = dyncore.UI_TEXT_COLOR,
    }
    selected_style := layout_draw_style(ctx, dyncore.DYNVIEW_STYLE_DEFAULT)
    params := text_run_draw_params(ctx, selected_style, item, {}, 0)
    testing.expect_value(t, params.text_color, item.brush_color)
    item.has_brush_color = false
    params = text_run_draw_params(ctx, selected_style, item, {}, 0)
    testing.expect_value(t, params.text_color, theme.UI_TEXT_SELECTION_FOREGROUND_COLOR)
}

// Verify selected fraction rules brighten without changing geometry, including accent style overrides.
@(test)
layout_draw_test_selected_fraction_rule_keeps_geometry :: proc(t: ^testing.T) {
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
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
    item: dynviewmodel.Dynview_Layout_Item = {
        fraction_rule_left = 0,
        fraction_rule_right = 30,
        fraction_rule_center = 0,
        fraction_rule_thickness = 2,
        accent_style_id = dyncore.DYNVIEW_STYLE_DEFAULT,
    }
    states: [2]bool = {false, true}
    for selected in states {
        ctx: Layout_Draw_Context = {
            encoder = &encoder,
            selected_text = selected,
        }
        style := layout_draw_style(ctx, dyncore.DYNVIEW_STYLE_DEFAULT)
        draw_fraction_divider(ctx, style, item, 10, 20)
    }
    testing.expect_value(t, encoder.vertex_count, 8)
    for index in 0..<4 {
        testing.expect_value(t, vertices[index].position, vertices[index+4].position)
        testing.expect_value(t, vertices[index].color, dyncore.STYLE_DEFAULT.color)
        testing.expect_value(t,
            vertices[index+4].color, theme.UI_TEXT_SELECTION_FOREGROUND_COLOR)
    }
}

//   Verify stacked limits remain inside the large operator's measured box.
@(test)
layout_draw_test_large_op_limit_tops_match_measured_stack :: proc(t: ^testing.T) {
    metrics: Large_Op_Metrics = {
        glyph_ascent = 20,
        glyph_descent = 8,
        sup_height = 6,
        limit_gap = 2,
        sup_cols = 1,
    }

    sup_top := large_op_limit_top(metrics, 10, .Superscript)
    sub_top := large_op_limit_top(metrics, 10, .Subscript)

    testing.expect_value(t, sup_top, f32(10))
    testing.expect_value(t, sub_top, f32(48))
}

//   Verify delimiter children retain scoped text style during recursive drawing.
@(test)
layout_draw_test_stretch_delimiter_preserves_child_style :: proc(t: ^testing.T) {
    item: dynviewmodel.Dynview_Layout_Item = {
        math_style_level = u8(dynmath.Math_Style_Level.Text),
        math_style_cramped = true,
    }
    testing.expect_value(t, stretch_delimiter_child_style(item), {
        level = .Text,
        cramped = true,
    })
}

// Verify a mathematical construction cannot combine different raster instances.
@(test)
layout_draw_test_stretch_glyphs_require_same_raster_identity :: proc(
    t: ^testing.T) {

    first: font.Resolved_Glyph = {
        raster_slot_index = 3,
        raster_slot_incarnation = 12,
        raster_pixel_height = 18,
    }
    same_instance := first
    different_slot: font.Resolved_Glyph = {
        raster_slot_index = 4,
        raster_slot_incarnation = 12,
        raster_pixel_height = 18,
    }
    recycled_slot: font.Resolved_Glyph = {
        raster_slot_index = 3,
        raster_slot_incarnation = 13,
        raster_pixel_height = 18,
    }

    testing.expect(t, stretch_glyphs_share_raster(first, same_instance))
    testing.expect(t, !stretch_glyphs_share_raster(first, different_slot))
    testing.expect(t, !stretch_glyphs_share_raster(first, recycled_slot))
}

// Verify authoritative document shapes append to the active native encoder.
@(test)
layout_draw_test_document_shape_uses_native_encoder :: proc(t: ^testing.T) {
    inlines: [1]dynviewmodel.Dynview_Document_Inline = {{
        kind = .Shape,
        shape = {
            present = true,
            kind = .Line,
            width = 4,
            thickness = 2,
        },
    }}
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    runtime^.content.document_inlines = inlines[:]
    runtime^.compile_cache.last_cell_width = 8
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

    draw_document_item({
        encoder = &encoder,
        runtime = runtime,
    }, {
        box_kind = .Shape,
        inline_index = 0,
    }, {10, 20})

    testing.expect_value(t, encoder.vertex_count, 4)
    testing.expect_value(t, encoder.index_count, 6)
}

// Verify document box edges retain explicit colors and inherit only when absent.
@(test)
layout_draw_test_document_box_encodes_independent_edge_colors :: proc(t: ^testing.T) {
    fallback: dynviewmodel.Color = {10, 20, 30, 255}
    edge_1: dynviewmodel.Color = {200, 10, 20, 255}
    edge_2: dynviewmodel.Color = {20, 200, 30, 255}
    edge_3: dynviewmodel.Color = {30, 40, 200, 255}
    shape: dynviewmodel.Dynview_Document_Shape = {
        present = true,
        kind = .Box,
        color = {
            present = true,
            value = fallback,
        },
        width = 4,
        height = 3,
        thickness = 2,
        edge_colors = {
            {
                present = true,
                value = edge_1,
            },
            {
                present = true,
                value = edge_2,
            },
            {
                present = true,
                value = edge_3,
            },
            {}, {},
        },
    }
    item, ok := document_shape_draw_item({}, shape, 8)
    testing.expect(t, ok)
    testing.expect_value(t, item.shape_edge_color_4, dynviewmodel.Color{})
    vertices: [16]native.Draw_Vertex
    indices: [24]u32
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

    encode_inline_item(&encoder, item, 10, 20)

    testing.expect_value(t, encoder.vertex_count, 16)
    testing.expect_value(t, vertices[0].color, edge_1)
    testing.expect_value(t, vertices[4].color, edge_2)
    testing.expect_value(t, vertices[8].color, edge_3)
    testing.expect_value(t, vertices[12].color, fallback)
}

// Verify triangle edge colors follow the documented left, base, right order.
@(test)
layout_draw_test_triangle_encodes_independent_edge_colors :: proc(t: ^testing.T) {
    edge_1: dynviewmodel.Color = {200, 10, 20, 255}
    edge_2: dynviewmodel.Color = {20, 200, 30, 255}
    edge_3: dynviewmodel.Color = {30, 40, 200, 255}
    vertices: [12]native.Draw_Vertex
    indices: [18]u32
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
    item: dynviewmodel.Dynview_Layout_Item = {
        kind = .Inline_Triangle,
        draw_width = 20,
        draw_height = 20,
        inline_atom_stroke = 2,
        shape_edge_color_1 = edge_1,
        shape_edge_color_2 = edge_2,
        shape_edge_color_3 = edge_3,
    }

    encode_inline_item(&encoder, item, 10, 20)

    testing.expect_value(t, encoder.vertex_count, 12)
    testing.expect_value(t, vertices[0].color, edge_1)
    testing.expect_value(t, vertices[4].color, edge_2)
    testing.expect_value(t, vertices[8].color, edge_3)
}

// Verify perpendicular geometry centers its stem and preserves both line colors.
@(test)
layout_draw_test_document_perpendicular_encodes_centered_colored_stem :: proc(
    t: ^testing.T) {
    base_color: dynviewmodel.Color = {220, 40, 30, 255}
    stem_color: dynviewmodel.Color = {30, 90, 220, 255}
    shape: dynviewmodel.Dynview_Document_Shape = {
        present = true,
        kind = .Perpendicular,
        fill_color = {
            present = true,
            value = base_color,
        },
        width = 2,
        height = 2,
        thickness = 2,
        edge_colors = {{
            present = true,
            value = stem_color,
        }, {}, {}, {}, {}},
    }
    item, ok := document_shape_draw_item({}, shape, 10)
    testing.expect(t, ok)
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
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

    encode_inline_item(&encoder, item, 10, 20)

    testing.expect_value(t, encoder.vertex_count, 8)
    testing.expect_value(t, vertices[0].color, base_color)
    testing.expect_value(t, vertices[4].color, stem_color)
    stem_center_x := (vertices[4].position.x + vertices[6].position.x) * 0.5
    testing.expect_value(t, stem_center_x, 10 + item.draw_width * 0.5)
}

// Verify outlined and filled document arcs append native geometry with their colors.
@(test)
layout_draw_test_document_arcs_encode_outline_and_fill :: proc(t: ^testing.T) {
    fill: dynviewmodel.Color = {15, 120, 220, 255}
    outline: dynviewmodel.Color = {230, 80, 25, 255}
    vertices: [128]native.Draw_Vertex
    indices: [256]u32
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
    item: dynviewmodel.Dynview_Layout_Item = {
        kind = .Inline_Pie_Section,
        draw_width = 24,
        draw_height = 24,
        inline_atom_stroke = 2,
        inline_outline_stroke = 2,
        pie_start_angle_degrees = 0,
        pie_end_angle_degrees = 90,
        pie_center_offset_x = 2,
        pie_center_offset_y = 22,
        has_brush_color = true,
        brush_color = fill,
        has_outline_color = true,
        outline_color = outline,
    }

    encode_inline_item(&encoder, item, 10, 20)
    outline_vertex_count := encoder.vertex_count
    testing.expect(t, outline_vertex_count > 0)
    testing.expect_value(t, vertices[0].color, outline)
    item.pie_is_filled = true
    item.inline_outline_stroke = 0
    encode_inline_item(&encoder, item, 40, 20)

    testing.expect(t, encoder.vertex_count > outline_vertex_count)
    testing.expect_value(t, vertices[outline_vertex_count].color, fill)
}
