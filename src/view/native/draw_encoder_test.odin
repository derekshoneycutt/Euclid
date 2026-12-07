#+test
package native

import "core:math"
import "core:testing"

import color "../../core/color"
import geometry "../../core/geometry"

Draw_Ink_Sample_Test_State :: struct {
    count: int,
    position: geometry.Vector2,
    tint: color.Color_RGBA8,
    coverage: u8,
    low: geometry.Vector2,
    high: geometry.Vector2,
    authored: bool,
}

// Verify glyph-only capture ignores rectangles and samples hidden by foreground attachments.
@(test)
draw_encoder_glyph_sink_excludes_non_ink_and_occlusion :: proc(t: ^testing.T) {
    vertices: [4]Draw_Vertex
    indices: [6]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    state: Draw_Ink_Sample_Test_State
    excluded: [1]geometry.Rectangle = {{
        x = 10,
        y = 10,
        width = 10,
        height = 10,
    }}
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    draw_encoder_set_ink_sink(&encoder, {
        user_data = &state,
        record = draw_encoder_test_record_ink,
        glyphs_only = true,
        excluded = excluded[:],
    })
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 0,
        y = 0,
        width = 50,
        height = 50,
    }, color.WHITE))
    testing.expect_value(t, state.count, 0)
    draw_encoder_record_ink_sample(&encoder, {12, 12}, color.WHITE, 255)
    testing.expect_value(t, state.count, 0)
    draw_encoder_record_ink_sample(&encoder, {25, 25}, color.WHITE, 128)
    testing.expect_value(t, state.count, 1)
    testing.expect_value(t, state.coverage, u8(128))
    testing.expect(t, !state.authored)
}

// Verify even identical batch state cannot append UI indices to a sealed world prefix.
@(test)
draw_encoder_world_boundary_seals_compatible_batches :: proc(t: ^testing.T) {
    vertices: [12]Draw_Vertex
    indices: [18]u32
    batches: [3]Draw_Batch
    commands: [3]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {200, 200}))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 0,
        y = 0,
        width = 10,
        height = 10,
    }, {1, 2, 3, 255}))
    draw_encoder_seal_world(&encoder)
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 0,
        y = 0,
        width = 10,
        height = 10,
    }, {4, 5, 6, 255}))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 0,
        y = 0,
        width = 10,
        height = 10,
    }, {7, 8, 9, 255}))
    testing.expect_value(t, encoder.world_command_count, 1)
    testing.expect_value(t, encoder.command_count, 2)
    testing.expect_value(t, encoder.batch_count, 2)
    testing.expect_value(t, encoder.batches[0].index_count, u32(6))
    testing.expect_value(t, encoder.batches[1].index_count, u32(12))
}

// Retain one emitted sample for draw-encoder contract assertions.
draw_encoder_test_record_ink :: proc(
    user_data: rawptr, position: geometry.Vector2,
    tint: color.Color_RGBA8, coverage: u8, authored: bool) {
    state := cast(^Draw_Ink_Sample_Test_State)user_data
    if state^.count == 0 {
        state^.low, state^.high = position, position
    }
    state^.low = {min(state^.low.x, position.x), min(state^.low.y, position.y)}
    state^.high = {max(state^.high.x, position.x), max(state^.high.y, position.y)}
    state^.count += 1
    state^.position = position
    state^.tint = tint
    state^.coverage = coverage
    state^.authored = authored
}

// Verify colored geometry samples are snapped and clipped to the active pane.
@(test)
draw_encoder_test_ink_sink_captures_clipped_triangle :: proc(t: ^testing.T) {
    vertices: [3]Draw_Vertex
    indices: [3]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    state: Draw_Ink_Sample_Test_State = {}
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {200, 200}))
    testing.expect(t, draw_encoder_push_scissor(&encoder, {
        x = 10,
        y = 10,
        width = 20,
        height = 20,
    }))
    draw_encoder_set_ink_sink(&encoder, {
        user_data = &state,
        record = draw_encoder_test_record_ink,
    })

    tint: color.Color_RGBA8 = {120, 80, 40, 255}
    testing.expect(t, draw_encoder_triangle(
        &encoder, {10, 10}, {30, 10}, {10, 30}, tint))
    draw_encoder_record_ink_sample(&encoder, {5, 5}, tint, 255)

    testing.expect_value(t, state.count, draw_encoder_triangle_ink_count(
        {10, 10}, {30, 10}, {10, 30}))
    testing.expect(t, state.count > 1)
    testing.expect_value(t, state.tint, tint)
    testing.expect_value(t, state.coverage, u8(255))
    testing.expect(t, state.low.x >= 10 && state.low.y >= 10)
    testing.expect(t, state.high.x < 30 && state.high.y < 30)
    testing.expect(t, !state.authored)
    encoder.ink_sink.source_color = {70, 130, 180, 77}
    encoder.ink_sink.authored = true
    draw_encoder_record_ink_sample(&encoder, {15, 15}, {185, 185, 185, 77}, 128)
    testing.expect(t, state.authored)
    testing.expect_value(t, state.tint, encoder.ink_sink.source_color)
    testing.expect_value(t, state.coverage, u8(128))
}

// Verify a thin rule is sampled along its full length near glyph pitch.
@(test)
draw_encoder_test_ink_sink_spans_thin_line :: proc(t: ^testing.T) {
    vertices: [4]Draw_Vertex
    indices: [6]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    state: Draw_Ink_Sample_Test_State = {}
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    draw_encoder_set_ink_sink(&encoder, {
        user_data = &state,
        record = draw_encoder_test_record_ink,
    })

    testing.expect(t, draw_encoder_line(
        &encoder, {10, 50}, {90, 50}, 1, {200, 200, 200, 255}))

    testing.expect(t, f32(state.count) >= 2 * 80 / DRAW_INK_GEOMETRY_SPACING)
    testing.expect(t, state.low.x < 10 + DRAW_INK_GEOMETRY_SPACING)
    testing.expect(t, state.high.x > 90 - DRAW_INK_GEOMETRY_SPACING)
    testing.expect(t, state.low.y >= 49 && state.high.y <= 51)
}

// Verify adjacent colored rectangles share one ordered indexed batch.
@(test)
draw_encoder_test_rectangles_merge_adjacent_batch :: proc(t: ^testing.T) {
    vertices: [8]Draw_Vertex
    indices: [12]u32
    batches: [2]Draw_Batch
    commands: [2]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    draw_color: color.Color_RGBA8 = {10, 20, 30, 40}
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, draw_color))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }, draw_color))
    testing.expect_value(t, encoder.vertex_count, 8)
    testing.expect_value(t, encoder.index_count, 12)
    testing.expect_value(t, encoder.batch_count, 1)
    testing.expect_value(t, batches[0].index_count, u32(12))
    testing.expect_value(t, indices, [12]u32{0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7})
    testing.expect_value(t, vertices[0].position, {1, 2})
    testing.expect_value(t, vertices[2].position, {4, 6})
    testing.expect_value(t, vertices[0].color, draw_color)
}

// Verify a changed clip starts a batch and rounds outward in physical pixels.
@(test)
draw_encoder_test_scissor_intersects_and_scales_outward :: proc(t: ^testing.T) {
    vertices: [6]Draw_Vertex
    indices: [6]u32
    batches: [2]Draw_Batch
    commands: [2]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {150, 200}))
    draw_color := color.WHITE
    testing.expect(t, draw_encoder_triangle(
        &encoder, {0, 0}, {1, 0}, {0, 1}, draw_color))
    testing.expect(t, draw_encoder_push_scissor(&encoder, {
        x = 10.2,
        y = 20.2,
        width = 40.1,
        height = 30.1,
    }))
    testing.expect(t, draw_encoder_triangle(
        &encoder, {2, 2}, {3, 2}, {2, 3}, draw_color))
    testing.expect_value(t, encoder.batch_count, 2)
    testing.expect_value(t, batches[0].scissor, {
        x = 0,
        y = 0,
        width = 150,
        height = 200,
    })
    testing.expect_value(t, batches[1].scissor, {
        x = 15,
        y = 40,
        width = 61,
        height = 61,
    })
    testing.expect(t, draw_encoder_pop_scissor(&encoder))
}

// Verify rejected geometry leaves every publication count unchanged.
@(test)
draw_encoder_test_overflow_is_atomic :: proc(t: ^testing.T) {
    vertices: [3]Draw_Vertex
    indices: [5]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, !draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, color.WHITE))
    testing.expect_value(t, encoder.vertex_count, 0)
    testing.expect_value(t, encoder.index_count, 0)
    testing.expect_value(t, encoder.batch_count, 0)
    testing.expect_value(t, encoder.statistics.primitive_overflows, u32(1))
}

// Verify invalid frame extents and scissor stack misuse are rejected observably.
@(test)
draw_encoder_test_rejects_invalid_frame_and_scissor_misuse :: proc(t: ^testing.T) {
    vertices: [3]Draw_Vertex
    indices: [3]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    storage: Draw_Storage = {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }
    testing.expect(t, !draw_encoder_begin(
        &encoder, storage, {0, 100}, {100, 100}))
    testing.expect(t, draw_encoder_begin(
        &encoder, storage, {100, 100}, {100, 100}))
    testing.expect(t, !draw_encoder_pop_scissor(&encoder))
    for _ in 1..<DRAW_SCISSOR_STACK_CAPACITY {
        testing.expect(t, draw_encoder_push_scissor(&encoder, {
            x = 0,
            y = 0,
            width = 100,
            height = 100,
        }))
    }
    testing.expect(t, !draw_encoder_push_scissor(&encoder, {
        x = 0,
        y = 0,
        width = 100,
        height = 100,
    }))
    testing.expect_value(t, encoder.statistics.scissor_overflows, u32(2))
}

// Verify thick and curved colored primitives publish their fixed topology atomically.
@(test)
draw_encoder_test_line_circle_and_ring_topology :: proc(t: ^testing.T) {
    vertices: [4 + DRAW_CIRCLE_SEGMENTS * 3 + 1]Draw_Vertex
    indices: [6 + DRAW_CIRCLE_SEGMENTS * 9]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_line(&encoder, {10, 10}, {20, 10}, 4, color.WHITE))
    testing.expect_value(t, vertices[0].position, {8, 8})
    testing.expect_value(t, vertices[2].position, {22, 12})
    testing.expect(t, draw_encoder_circle(&encoder, {30, 30}, 5, color.WHITE))
    testing.expect(t, draw_encoder_ring(&encoder, {50, 50}, 3, 5, color.WHITE))
    testing.expect_value(t, encoder.vertex_count, len(vertices))
    testing.expect_value(t, encoder.index_count, len(indices))
    testing.expect_value(t, encoder.batch_count, 1)
}

// draw_encoder_test_polyline_round_caps verifies one continuous capped body.
@(test)
draw_encoder_test_polyline_round_caps :: proc(t: ^testing.T) {
    vertices: [32]Draw_Vertex
    indices: [78]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [2]geometry.Vector2 = {{10, 10}, {20, 10}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
        start_cap = .Round,
        finish_cap = .Round,
    }

    testing.expect(t, draw_encoder_polyline(&encoder, points[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 32)
    testing.expect_value(t, encoder.index_count, 78)
    testing.expect_value(t, vertices[0].position, {10, 12})
    testing.expect_value(t, vertices[1].position, {10, 8})
}

// draw_encoder_test_polyline_diagonal_round_caps verifies rotated cap geometry.
@(test)
draw_encoder_test_polyline_diagonal_round_caps :: proc(t: ^testing.T) {
    vertices: [32]Draw_Vertex
    indices: [78]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [2]geometry.Vector2 = {{10, 10}, {20, 20}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
        start_cap = .Round,
        finish_cap = .Round,
    }

    testing.expect(t, draw_encoder_polyline(&encoder, points[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 32)
    testing.expect_value(t, encoder.index_count, 78)
    for vertex in vertices {
        testing.expect(t, draw_polyline_finite_point(vertex.position))
    }
}

// draw_encoder_test_polyline_miter_shares_boundary verifies welded join topology.
@(test)
draw_encoder_test_polyline_miter_shares_boundary :: proc(t: ^testing.T) {
    vertices: [6]Draw_Vertex
    indices: [12]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [3]geometry.Vector2 = {{10, 10}, {20, 10}, {20, 20}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
    }

    testing.expect(t, draw_encoder_polyline(&encoder, points[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 6)
    testing.expect_value(t, encoder.index_count, 12)
    testing.expect_value(t, vertices[2].position, {18, 12})
    testing.expect_value(t, vertices[3].position, {22, 8})
    testing.expect_value(t, indices, [12]u32{0, 1, 3, 0, 3, 2, 2, 3, 5, 2, 5, 4})
}

// draw_encoder_test_polyline_miter_limit verifies exact bounded classification.
@(test)
draw_encoder_test_polyline_miter_limit :: proc(t: ^testing.T) {
    origin: geometry.Vector2 = {0, 0}
    current: geometry.Vector2 = {1, 0}
    below_angle := f64(119) * math.PI / 180
    above_angle := f64(121) * math.PI / 180
    below: geometry.Vector2 = {1 + f32(math.cos(below_angle)),
        f32(math.sin(below_angle))}
    above: geometry.Vector2 = {1 + f32(math.cos(above_angle)),
        f32(math.sin(above_angle))}
    testing.expect_value(t, draw_polyline_join(
        origin, current, below, .Ordinary, 2), Draw_Polyline_Join.Miter)
    testing.expect_value(t, draw_polyline_join(
        origin, current, above, .Ordinary, 2), Draw_Polyline_Join.Bevel)
    testing.expect_value(t, draw_polyline_join(origin, current,
        {0.0001, 0}, .Ordinary, 4), Draw_Polyline_Join.Bevel)
}

// draw_encoder_test_polyline_bevel_is_finite verifies emitted reversal fallback.
@(test)
draw_encoder_test_polyline_bevel_is_finite :: proc(t: ^testing.T) {
    vertices: [8]Draw_Vertex
    indices: [15]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [3]geometry.Vector2 = {{0, 0}, {10, 0}, {0.1, 0.1}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
    }

    testing.expect(t, draw_encoder_polyline(&encoder, points[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 8)
    testing.expect_value(t, encoder.index_count, 15)
    for vertex in vertices {
        testing.expect(t, draw_polyline_finite_point(vertex.position))
    }
}

// draw_encoder_test_polyline_cusp_emits_one_fan verifies semantic cusp topology.
@(test)
draw_encoder_test_polyline_cusp_emits_one_fan :: proc(t: ^testing.T) {
    vertices: [22]Draw_Vertex
    indices: [48]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [3]geometry.Vector2 = {{10, 10}, {20, 10}, {10, 10.001}}
    kinds: [3]Draw_Polyline_Point_Kind = {.Ordinary, .Cusp, .Ordinary}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
    }

    testing.expect(t, draw_encoder_polyline(&encoder, points[:], kinds[:], style))
    testing.expect_value(t, encoder.vertex_count, 22)
    testing.expect_value(t, encoder.index_count, 48)
}

// draw_encoder_test_polyline_closure verifies wrapped joins and cusp deduplication.
@(test)
draw_encoder_test_polyline_closure :: proc(t: ^testing.T) {
    smooth_vertices: [6]Draw_Vertex
    smooth_indices: [18]u32
    cusp_vertices: [22]Draw_Vertex
    cusp_indices: [54]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    triangle: [4]geometry.Vector2 = {{10, 10}, {30, 10}, {20, 30}, {10, 10}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Closed,
    }
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = smooth_vertices[:],
        indices = smooth_indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_polyline(&encoder, triangle[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 6)
    testing.expect_value(t, encoder.index_count, 18)

    kinds: [4]Draw_Polyline_Point_Kind = {.Ordinary, .Ordinary, .Ordinary, .Cusp}
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = cusp_vertices[:],
        indices = cusp_indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_polyline(&encoder, triangle[:], kinds[:], style))
    testing.expect_value(t, encoder.vertex_count, 22)
    testing.expect_value(t, encoder.index_count, 54)
}

// draw_encoder_test_polyline_compaction preserves a cusp on duplicate samples.
@(test)
draw_encoder_test_polyline_compaction :: proc(t: ^testing.T) {
    points: [4]geometry.Vector2 = {{0, 0}, {10, 0}, {10, 0}, {0, 0.001}}
    kinds: [4]Draw_Polyline_Point_Kind = {.Ordinary, .Ordinary, .Cusp, .Ordinary}
    style: Draw_Polyline_Style = {
        width = 2,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
    }
    summary, valid := draw_polyline_preflight(points[:], kinds[:], style)
    testing.expect(t, valid)
    testing.expect_value(t, summary.group_count, 3)
    testing.expect_value(t, summary.vertices, 22)
    testing.expect_value(t, summary.indices, 48)

    degenerate: [3]geometry.Vector2 = {{1, 1}, {1, 1}, {1, 1}}
    _, valid = draw_polyline_preflight(degenerate[:], nil, style)
    testing.expect(t, !valid)
}

// draw_encoder_test_polyline_overflow_is_atomic verifies exact preflight rejection.
@(test)
draw_encoder_test_polyline_overflow_is_atomic :: proc(t: ^testing.T) {
    vertices: [5]Draw_Vertex
    indices: [12]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    points: [3]geometry.Vector2 = {{10, 10}, {20, 10}, {20, 20}}
    style: Draw_Polyline_Style = {
        width = 4,
        miter_limit = 4,
        color = color.WHITE,
        topology = .Open,
    }

    testing.expect(t, !draw_encoder_polyline(&encoder, points[:], nil, style))
    testing.expect_value(t, encoder.vertex_count, 0)
    testing.expect_value(t, encoder.index_count, 0)
    testing.expect_value(t, encoder.batch_count, 0)
    testing.expect_value(t, encoder.command_count, 0)
    testing.expect_value(t, encoder.statistics.primitive_overflows, u32(1))
}

// Verify textured quads preserve UVs and split ordered pipeline batches.
@(test)
draw_encoder_test_textured_quad_records_state_and_uvs :: proc(t: ^testing.T) {
    vertices: [8]Draw_Vertex
    indices: [12]u32
    batches: [2]Draw_Batch
    commands: [2]Draw_Command
    encoder: Draw_Encoder
    texture := rawptr(uintptr(1))
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 0,
        y = 0,
        width = 5,
        height = 5,
    }, color.WHITE))
    testing.expect(t, draw_encoder_texture_quad(&encoder, {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }, {
        x = 0.25,
        y = 0.5,
        width = 0.5,
        height = 0.25,
    }, color.WHITE, {
        texture = texture,
        sampler = .Linear,
    }))
    testing.expect_value(t, encoder.batch_count, 2)
    testing.expect_value(t, batches[1].pipeline, Draw_Pipeline.Textured)
    testing.expect_value(t, batches[1].texture, texture)
    testing.expect_value(t, batches[1].sampler, Draw_Sampler.Linear)
    testing.expect_value(t, vertices[4].texcoord, {0.25, 0.5})
    testing.expect_value(t, vertices[6].texcoord, {0.75, 0.75})
}

// Verify non-font texture callers can retain nearest-neighbor sampling.
@(test)
draw_encoder_test_nearest_sampler_remains_available :: proc(t: ^testing.T) {
    vertices: [4]Draw_Vertex
    indices: [6]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    texture := rawptr(uintptr(1))
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))

    testing.expect(t, draw_encoder_texture_quad(&encoder, {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }, {
        x = 0,
        y = 0,
        width = 1,
        height = 1,
    }, color.WHITE, {
        texture = texture,
        sampler = .Nearest,
    }))

    testing.expect_value(t, encoder.batch_count, 1)
    testing.expect_value(t, batches[0].sampler, Draw_Sampler.Nearest)
}

// sdl_draw_expect_accumulated_statistics checks totals and capacity high waters.
sdl_draw_expect_accumulated_statistics :: proc(
    t: ^testing.T, runtime: ^Sdl_Draw_Runtime) {
    testing.expect_value(t, runtime^.statistics.submitted_frames, u64(2))
    testing.expect_value(t, runtime^.statistics.vertices, u64(12))
    testing.expect_value(t, runtime^.statistics.indices, u64(18))
    testing.expect_value(t, runtime^.statistics.curve_candidate_points, u64(20))
    testing.expect_value(t, runtime^.statistics.curve_retained_points, u64(8))
    testing.expect_value(t, runtime^.statistics.primitive_overflows, u64(4))
    testing.expect_value(t, runtime^.statistics.scissor_overflows, u64(1))
    testing.expect_value(t, runtime^.statistics.dust_instances, u64(3))
    testing.expect_value(t, runtime^.statistics.dust_draws, u64(2))
    testing.expect_value(t, runtime^.statistics.dust_expanded_vertices, u64(6))
    testing.expect_value(t, runtime^.statistics.dust_upload_operations, u64(3))
    testing.expect_value(t, runtime^.statistics.dust_upload_bytes, u64(336))
    testing.expect_value(t, runtime^.statistics.dust_overflows, u64(2))
    testing.expect_value(t, runtime^.statistics.max_vertices, u32(8))
    testing.expect_value(t, runtime^.statistics.max_curve_candidate_points, u32(10))
    testing.expect_value(t, runtime^.statistics.max_curve_retained_points, u32(4))
    testing.expect_value(t, runtime^.statistics.max_dust_instances, u32(3))
    testing.expect_value(t, runtime^.statistics.max_dust_expanded_vertices, u32(6))
    testing.expect_value(t, runtime^.statistics.max_dust_upload_bytes, u32(192))
    testing.expect_value(t, runtime^.statistics.max_upload_bytes, u32(384))
}

// Verify successful frame observations accumulate totals and capacity high waters.
@(test)
sdl_draw_test_statistics_accumulate_and_track_high_water :: proc(t: ^testing.T) {
    vertices: [8]Draw_Vertex
    indices: [12]u32
    batches: [2]Draw_Batch
    commands: [2]Draw_Command
    encoder: Draw_Encoder
    runtime: Sdl_Draw_Runtime
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, color.WHITE))
    encoder.dust_instance_count = 3
    encoder.dust_draw_count = 1
    encoder.statistics.primitive_overflows = 2
    encoder.statistics.dust_overflows = 1
    draw_encoder_record_curve_reduction(&encoder, 10, 4)
    sdl_draw_record_statistics(&runtime, &encoder, 1, 96, 24)
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 5,
        y = 6,
        width = 7,
        height = 8,
    }, color.WHITE))
    encoder.dust_instance_count = 0
    encoder.dust_draw_count = 0
    encoder.dust_expanded_vertex_count = 6
    encoder.dust_expanded_draw_count = 1
    encoder.statistics.scissor_overflows = 1
    sdl_draw_record_statistics(&runtime, &encoder, 1, 192, 48)
    sdl_draw_expect_accumulated_statistics(t, &runtime)
}

// Verify scratch staging remains valid when renderer candidate ownership moves.
@(test)
sdl_draw_shadow_storage_survives_candidate_move :: proc(t: ^testing.T) {
    candidate: Sdl_Draw_Runtime
    ready := sdl_draw_runtime_allocate_storage(&candidate)
    testing.expect(t, ready)
    if !ready {
        sdl_draw_runtime_destroy(&candidate, nil)
        return
    }
    runtime := candidate
    candidate = {}
    defer sdl_draw_runtime_destroy(&runtime, nil)
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, runtime.shadow_storage,
        {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, color.WHITE))
    testing.expect_value(t, encoder.batch_count, 1)
    testing.expect_value(t, runtime.shadow_storage.batches[0].index_count, u32(6))
}

// Verify custom markers split otherwise compatible 2D batches in authored order.
@(test)
draw_encoder_test_custom_commands_preserve_batch_order :: proc(t: ^testing.T) {
    vertices: [8]Draw_Vertex
    indices: [12]u32
    batches: [2]Draw_Batch
    commands: [3]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))

    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, color.WHITE))
    testing.expect(t, draw_encoder_append_custom_command(&encoder, .Tool, 7))
    testing.expect(t, draw_encoder_rectangle(&encoder, {
        x = 10,
        y = 20,
        width = 30,
        height = 40,
    }, color.WHITE))

    testing.expect_value(t, encoder.batch_count, 2)
    testing.expect_value(t, encoder.command_count, 3)
    testing.expect_value(t, commands, [3]Draw_Command{
        {
            kind = .Batch,
            index = 0,
        },
        {
            kind = .Tool,
            index = 7,
        },
        {
            kind = .Batch,
            index = 1,
        },
    })
}

// Verify command-capacity rejection does not mutate prior ordered state.
@(test)
draw_encoder_test_custom_command_overflow_is_atomic :: proc(t: ^testing.T) {
    vertices: [4]Draw_Vertex
    indices: [6]u32
    batches: [1]Draw_Batch
    commands: [1]Draw_Command
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    testing.expect(t, draw_encoder_append_custom_command(
        &encoder, .Dust_Instanced, 3))

    testing.expect(t, !draw_encoder_rectangle(&encoder, {
        x = 1,
        y = 2,
        width = 3,
        height = 4,
    }, color.WHITE))
    testing.expect_value(t, encoder.vertex_count, 0)
    testing.expect_value(t, encoder.batch_count, 0)
    testing.expect_value(t, encoder.command_count, 1)
    testing.expect_value(t, commands[0], {
        kind = .Dust_Instanced,
        index = 3,
    })
}

// Verify custom GPU-facing records retain their reflected byte contracts.
@(test)
draw_encoder_test_custom_record_layouts_match_shaders :: proc(t: ^testing.T) {
    instance: Dust_Instance
    base := uintptr(&instance)
    testing.expect_value(t, size_of(Stroke_Vertex), 36)
    testing.expect_value(t, size_of(Stroke_Vertex_Uniforms), 64)
    testing.expect_value(t, size_of(Stroke_Fragment_Uniforms), 192)
    testing.expect_value(t, size_of(Dust_Quad_Vertex), 16)
    testing.expect_value(t, size_of(Dust_Instance), 32)
    testing.expect_value(t, uintptr(&instance.color) - base, uintptr(12))
    testing.expect_value(t, uintptr(&instance.sprite_index) - base, uintptr(28))
}

// Verify one stroke copies its complete record and orders its tool command.
@(test)
draw_encoder_test_append_stroke_is_atomic_and_ordered :: proc(t: ^testing.T) {
    vertices: [4]Draw_Vertex
    indices: [6]u32
    batches: [1]Draw_Batch
    commands: [2]Draw_Command
    stroke_vertices: [3]Stroke_Vertex
    stroke_draws: [1]Stroke_Draw
    custom: Draw_Custom_Storage = {
        stroke_vertices = stroke_vertices[:],
        stroke_draws = stroke_draws[:],
    }
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder, Draw_Storage{
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = &custom,
    }, {100, 100}, {200, 200}))
    source: [3]Stroke_Vertex = {
        {
            position = {1, 2, 0},
        },
        {
            position = {3, 4, 0},
        },
        {
            position = {5, 6, 0},
        },
    }
    vertex_uniforms: Stroke_Vertex_Uniforms
    vertex_uniforms.clip_from_model[0] = 1
    fragment_uniforms: Stroke_Fragment_Uniforms = {
        ambient = 0.4,
    }

    testing.expect(t, draw_encoder_append_stroke(
        &encoder, source[:], vertex_uniforms, fragment_uniforms))
    testing.expect(t, !draw_encoder_append_stroke(
        &encoder, source[:], vertex_uniforms, fragment_uniforms))
    testing.expect_value(t, encoder.stroke_vertex_count, 3)
    testing.expect_value(t, encoder.stroke_draw_count, 1)
    testing.expect_value(t, encoder.command_count, 1)
    testing.expect_value(t, commands[0], {
        kind = .Tool,
        index = 0,
    })
    testing.expect_value(t, stroke_vertices, source)
    testing.expect_value(t, stroke_draws[0].scissor, {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    })
    testing.expect_value(t, stroke_draws[0].fragment_uniforms.ambient, f32(0.4))
}

// Verify full configured dust capacity selects one instanced ordered command.
@(test)
draw_encoder_test_dust_capacity_is_one_instanced_draw :: proc(t: ^testing.T) {
    commands: [1]Draw_Command
    instances := make([]Dust_Instance, DUST_INSTANCE_CAPACITY, context.allocator)
    defer delete(instances, context.allocator)
    draws: [1]Dust_Draw
    custom: Draw_Custom_Storage = {
        dust_instances = instances,
        dust_draws = draws[:],
    }
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder,
        {
            commands = commands[:],
            custom = &custom,
        }, {100, 100}, {200, 200}))
    draw_encoder_enable_dust_instancing(&encoder, true)

    testing.expect(t, draw_encoder_commit_dust(
        &encoder, DUST_INSTANCE_CAPACITY, rawptr(uintptr(1))))
    testing.expect_value(t, encoder.dust_instance_count, DUST_INSTANCE_CAPACITY)
    testing.expect_value(t, commands[0], {
        kind = .Dust_Instanced,
        index = 0,
    })
    testing.expect_value(t, draws[0].count, u32(DUST_INSTANCE_CAPACITY))
    testing.expect_value(t, draws[0].viewport_extent, [2]f32{100, 100})
}

// Verify expanded dust has dedicated full-prefix geometry and atlas UVs.
@(test)
draw_encoder_test_dust_expanded_fallback_is_capacity_safe :: proc(t: ^testing.T) {
    commands: [1]Draw_Command
    instances: [2]Dust_Instance
    vertices: [12]Draw_Vertex
    draws: [1]Dust_Draw
    custom: Draw_Custom_Storage = {
        dust_instances = instances[:],
        dust_expanded_vertices = vertices[:],
        dust_expanded_draws = draws[:],
    }
    encoder: Draw_Encoder
    testing.expect(t, draw_encoder_begin(&encoder,
        {
            commands = commands[:],
            custom = &custom,
        }, {100, 100}, {100, 100}))
    instances[0] = {
        center_diameter = {10, 20, 4},
        color = {1, 0.5, 0, 1},
        sprite_index = 4,
    }
    instances[1] = {
        center_diameter = {30, 40, 2},
        color = {0, 1, 1, 0.5},
        sprite_index = 8,
    }

    testing.expect(t, draw_encoder_commit_dust(
        &encoder, len(instances), rawptr(uintptr(1))))
    testing.expect_value(t, commands[0], {
        kind = .Dust_Expanded,
        index = 0,
    })
    testing.expect_value(t, encoder.dust_expanded_vertex_count, 12)
    testing.expect_value(t, vertices[0].position, {8, 18})
    testing.expect_value(t, vertices[0].texcoord, {f32(1.0 / 3.0), f32(1.0 / 3.0)})
}

// Fill two ordered dust batches and verify a third commit cannot exceed capacity.
draw_encoder_test_append_dust_batches :: proc(t: ^testing.T, encoder: ^Draw_Encoder) {
    staging := draw_encoder_dust_staging(encoder)
    staging[0] = {
        center_diameter = {10, 20, 4},
        color = {1, 1, 1, 1},
    }
    staging[1] = {
        center_diameter = {30, 40, 4},
        color = {1, 1, 1, 1},
    }
    testing.expect(t, draw_encoder_commit_dust(encoder, 2, rawptr(uintptr(1))))
    staging = draw_encoder_dust_staging(encoder)
    staging[0] = {
        center_diameter = {50, 60, 2},
        color = {1, 1, 1, 1},
    }
    testing.expect(t, draw_encoder_commit_dust(encoder, 1, rawptr(uintptr(1))))
    testing.expect(t, !draw_encoder_commit_dust(encoder, 1, rawptr(uintptr(1))))
}

// Verify world and pane dust batches append into disjoint instance or vertex ranges.
// Expanded mode consumes staging immediately, so its bound is vertex capacity.
@(test)
draw_encoder_test_dust_batches_append_in_both_modes :: proc(t: ^testing.T) {
    for instanced in ([2]bool{true, false}) {
        commands: [2]Draw_Command
        instances: [3]Dust_Instance
        vertices: [18]Draw_Vertex
        draws: [2]Dust_Draw
        custom: Draw_Custom_Storage = {
            dust_instances = instances[:],
            dust_draws = draws[:],
            dust_expanded_vertices = vertices[:],
            dust_expanded_draws = draws[:],
        }
        encoder: Draw_Encoder
        testing.expect(t, draw_encoder_begin(&encoder,
            {
                commands = commands[:],
                custom = &custom,
            }, {100, 100}, {100, 100}))
        draw_encoder_enable_dust_instancing(&encoder, instanced)
        draw_encoder_test_append_dust_batches(t, &encoder)
        if instanced {
            testing.expect_value(t, len(draw_encoder_dust_staging(&encoder)), 0)
            testing.expect_value(t, instances[0].center_diameter.x, f32(10))
            testing.expect_value(t, instances[2].center_diameter.x, f32(50))
            testing.expect_value(t, commands[1], {
                kind = .Dust_Instanced,
                index = 1,
            })
            testing.expect_value(t, draws[1].first, u32(2))
            testing.expect_value(t, draws[1].count, u32(1))
        } else {
            testing.expect_value(t, commands[1], {
                kind = .Dust_Expanded,
                index = 1,
            })
            testing.expect_value(t, encoder.dust_expanded_vertex_count, 18)
            testing.expect_value(t, draws[1].first, u32(12))
            testing.expect_value(t, vertices[12].position, {49, 59})
        }
    }
}
