package world

import native "../native"
import color "../../core/color"
import shapemodel "../../shapes/model"
import math "core:math"
import linalg "core:math/linalg"
import testing "core:testing"
import worldmodel "model"
import projection "projection"
import geometry "../../core/geometry"
import core "../../core"

TOOL_BRUSH_TEST_EPSILON :: f32(1e-4)

// Verify authored animation colors follow live user and platform preferences.
@(test)
animation_authored_ink_reads_live_preferences :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    original: color.Color_RGBA8 = {70, 130, 180, 91}
    testing.expect_value(t, resolve_animation_authored_ink(state, original), original)

    state^.ui_runtime.preferences.values.animation.monochrome = true
    testing.expect_value(t,
        resolve_animation_authored_ink(state, original), {185, 185, 185, 91})
    state^.ui_runtime.preferences.values.interface.increased_contrast = true
    testing.expect_value(t,
        resolve_animation_authored_ink(state, original), {212, 212, 212, 91})
    state^.ui_runtime.preferences.values.interface.increased_contrast = false
    state^.ui_runtime.platform_increased_contrast = true
    testing.expect_value(t,
        resolve_animation_authored_ink(state, original), {212, 212, 212, 91})
}

// Verify forming-label topology uses the same fitted font size as crisp labels.
@(test)
formation_label_signature_tracks_effective_font_size :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale
    projection.fit_iso_scale_to_viewport(
        &iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)
    reference_size := projection.effective_ink_size(20, iso)
    reference_signature := formation_label_signature("ABC", reference_size, 1)

    projection.fit_iso_scale_to_viewport(
        &iso, worldmodel.VIEW_WIDTH * 0.5, worldmodel.VIEW_HEIGHT)
    fitted_size := projection.effective_ink_size(20, iso)
    fitted_signature := formation_label_signature("ABC", fitted_size, 1)
    testing.expect_value(t, fitted_size, f32(10))
    testing.expect(t, fitted_signature != reference_signature)

    iso.x_offset += 40
    iso.y_offset -= 20
    testing.expect_value(t,
        formation_label_signature("ABC", projection.effective_ink_size(20, iso), 1),
        fitted_signature)
}

// Return one deterministic projection scale for visible curve run tests.
curve_visible_test_scale :: proc() -> worldmodel.Iso_Scale {
    return {
        half_scale = 1,
        quarter_scale = 0.5,
    }
}

// Verify one crossing creates an ordinary clipping endpoint and opens closure.
@(test)
curve_visible_runs_clip_one_crossing :: proc(t: ^testing.T) {
    scale := curve_visible_test_scale()
    points: [3]geometry.Vector3 = {{0, 0, 1}, {1, 0, 1}, {2, 0, -1}}
    kinds: [3]shapemodel.Curve_Point_Kind = {.Cusp, .Ordinary, .Cusp}
    output_points: [4]geometry.Vector2
    output_kinds: [4]shapemodel.Curve_Point_Kind
    runs: [2]Curve_Visible_Run
    input: Curve_Visible_Run_Input = {
        scale = scale,
        points = points[:],
        kinds = kinds[:],
        topology = .Cusp_Closed,
        keep_above = true,
        shadow = false,
    }
    result := build_projected_curve_visible_runs(input, {
        points = output_points[:],
        kinds = output_kinds[:],
        runs = runs[:],
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, result.point_count, 3)
    testing.expect_value(t, result.run_count, 1)
    testing.expect_value(t, runs[0].topology, shapemodel.Curve_Topology.Open)
    testing.expect_value(t, output_kinds[0], shapemodel.Curve_Point_Kind.Cusp)
    testing.expect_value(t, output_kinds[2], shapemodel.Curve_Point_Kind.Ordinary)
}

// Verify exit and re-entry produce independent open runs without a false cusp.
@(test)
curve_visible_runs_split_exit_and_reentry :: proc(t: ^testing.T) {
    scale := curve_visible_test_scale()
    points: [5]geometry.Vector3 = {{0, 0, 1}, {1, 0, 1}, {2, 0, -1},
        {3, 0, 1}, {4, 0, 1}}
    kinds: [5]shapemodel.Curve_Point_Kind = {
        .Ordinary, .Cusp, .Cusp, .Ordinary, .Ordinary}
    output_points: [8]geometry.Vector2
    output_kinds: [8]shapemodel.Curve_Point_Kind
    runs: [3]Curve_Visible_Run
    input: Curve_Visible_Run_Input = {
        scale = scale,
        points = points[:],
        kinds = kinds[:],
        topology = .Closed,
        keep_above = true,
        shadow = false,
    }
    result := build_projected_curve_visible_runs(input, {
        points = output_points[:],
        kinds = output_kinds[:],
        runs = runs[:],
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, result.point_count, 6)
    testing.expect_value(t, result.run_count, 2)
    testing.expect_value(t, runs[0].point_count, 3)
    testing.expect_value(t, runs[1].point_count, 3)
    testing.expect_value(t, output_kinds[1], shapemodel.Curve_Point_Kind.Cusp)
    testing.expect_value(t, output_kinds[2], shapemodel.Curve_Point_Kind.Ordinary)
    testing.expect_value(t, output_kinds[3], shapemodel.Curve_Point_Kind.Ordinary)
}

// Verify an untouched complete curve retains its explicit closure topology.
@(test)
curve_visible_runs_preserve_unclipped_closure :: proc(t: ^testing.T) {
    scale := curve_visible_test_scale()
    points: [4]geometry.Vector3 = {{0, 0, 1}, {1, 0, 1}, {0, 1, 1}, {0, 0, 1}}
    kinds: [4]shapemodel.Curve_Point_Kind = {.Cusp, .Ordinary, .Ordinary, .Cusp}
    output_points: [4]geometry.Vector2
    output_kinds: [4]shapemodel.Curve_Point_Kind
    runs: [1]Curve_Visible_Run
    input: Curve_Visible_Run_Input = {
        scale = scale,
        points = points[:],
        kinds = kinds[:],
        topology = .Cusp_Closed,
        keep_above = true,
        shadow = false,
    }
    result := build_projected_curve_visible_runs(input, {
        points = output_points[:],
        kinds = output_kinds[:],
        runs = runs[:],
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, result.run_count, 1)
    testing.expect_value(t, runs[0].topology, shapemodel.Curve_Topology.Cusp_Closed)
}

// Verify insufficient visible-run storage rejects the complete build atomically.
@(test)
curve_visible_runs_reject_insufficient_capacity :: proc(t: ^testing.T) {
    scale := curve_visible_test_scale()
    points: [3]geometry.Vector3 = {{0, 0, 1}, {1, 0, 1}, {2, 0, 1}}
    kinds: [3]shapemodel.Curve_Point_Kind = {}
    output_points: [2]geometry.Vector2
    output_kinds: [2]shapemodel.Curve_Point_Kind
    runs: [1]Curve_Visible_Run
    input: Curve_Visible_Run_Input = {
        scale = scale,
        points = points[:],
        kinds = kinds[:],
        topology = .Open,
        keep_above = true,
        shadow = false,
    }
    result := build_projected_curve_visible_runs(input, {
        points = output_points[:],
        kinds = output_kinds[:],
        runs = runs[:],
    })

    testing.expect(t, !result.ok)
    testing.expect_value(t, result.point_count, 0)
    testing.expect_value(t, result.run_count, 0)
}

// Verify centerline error uses the finite chord rather than its supporting line.
@(test)
curve_reduction_distance_uses_finite_chord :: proc(t: ^testing.T) {
    distance := curve_reduction_distance_to_chord({3, 0}, {0, 0}, {2, 0})
    testing.expect(t, math.abs(distance - 1) < TOOL_BRUSH_TEST_EPSILON)
}

// Verify straight candidates collapse while semantic cusp anchors survive.
@(test)
curve_reduction_retains_cusps :: proc(t: ^testing.T) {
    points: [5]geometry.Vector2 = {{0, 0}, {1, 0}, {2, 0}, {3, 0}, {4, 0}}
    kinds: [5]shapemodel.Curve_Point_Kind = {
        .Ordinary, .Ordinary, .Cusp, .Ordinary, .Ordinary}
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 5,
        topology = .Open,
    }}
    buffers: Curve_Visible_Run_Buffers = {
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }
    result := reduce_projected_curve_visible_runs(buffers, {
        point_count = 5,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 0.1,
        stroke_error = 0.1,
        miter_limit = 4,
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, result.candidate_count, 5)
    testing.expect_value(t, result.retained_count, 3)
    testing.expect_value(t, kinds[1], shapemodel.Curve_Point_Kind.Cusp)
    testing.expect_value(t, points[1], geometry.Vector2{2, 0})
}

// Verify stroke width can reject a join that centerline error alone admits.
@(test)
curve_reduction_thick_stroke_rejects_join :: proc(t: ^testing.T) {
    previous: geometry.Vector2 = {0, 0}
    current: geometry.Vector2 = {1, 0}
    next: geometry.Vector2 = {2, 0.3}
    budget: Curve_Reduction_Budget = {
        center_error = 1,
        stroke_error = 0.05,
        miter_limit = 4,
    }
    testing.expect(t, curve_reduction_join_passes(previous, current, next, 1, budget))
    testing.expect(t, !curve_reduction_join_passes(previous, current, next, 20, budget))
}

// Verify near reversal cannot become bevel fallback through reduction.
@(test)
curve_reduction_rejects_unbounded_miter :: proc(t: ^testing.T) {
    testing.expect(t, !curve_reduction_join_passes({0, 0}, {1, 0}, {0.01, 0.01}, 2, {
        center_error = 10,
        stroke_error = 10,
        miter_limit = 4,
    }))
}

// Verify extension changes only the prior frontier after a committed anchor.
@(test)
curve_reduction_reveal_prefix_is_stable :: proc(t: ^testing.T) {
    prefix_points: [5]geometry.Vector2 = {{0, 0}, {1, 0}, {2, 1}, {3, 1}, {4, 1}}
    prefix_kinds: [5]shapemodel.Curve_Point_Kind
    prefix_runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 5,
        topology = .Open,
    }}
    prefix_buffers: Curve_Visible_Run_Buffers = {
        points = prefix_points[:],
        kinds = prefix_kinds[:],
        runs = prefix_runs[:],
    }
    first := reduce_projected_curve_visible_runs(prefix_buffers, {
        point_count = 5,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 0.1,
        stroke_error = 1,
        miter_limit = 4,
    })

    extended_points: [6]geometry.Vector2 = {
        {0, 0}, {1, 0}, {2, 1}, {3, 1}, {4, 1}, {5, 1}}
    extended_kinds: [6]shapemodel.Curve_Point_Kind
    extended_runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 6,
        topology = .Open,
    }}
    extended_buffers: Curve_Visible_Run_Buffers = {
        points = extended_points[:],
        kinds = extended_kinds[:],
        runs = extended_runs[:],
    }
    second := reduce_projected_curve_visible_runs(extended_buffers, {
        point_count = 6,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 0.1,
        stroke_error = 1,
        miter_limit = 4,
    })

    testing.expect(t, first.ok && second.ok)
    testing.expect(t, first.retained_count >= 3 && second.retained_count >= 3)
    testing.expect_value(t, prefix_points[1], extended_points[1])
}

// Verify closed reduction retains one deterministic coincident anchor.
@(test)
curve_reduction_closed_anchor_is_stable :: proc(t: ^testing.T) {
    points: [9]geometry.Vector2 = {{0, 0}, {1, 0}, {2, 0}, {2, 1}, {2, 2},
        {1, 2}, {0, 2}, {0, 1}, {0, 0}}
    kinds: [9]shapemodel.Curve_Point_Kind
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 9,
        topology = .Closed,
    }}
    buffers: Curve_Visible_Run_Buffers = {
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }
    result := reduce_projected_curve_visible_runs(buffers, {
        point_count = 9,
        run_count = 1,
        ok = true,
    }, 1, {
        center_error = 0.1,
        stroke_error = 1,
        miter_limit = 4,
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, points[0], geometry.Vector2{0, 0})
    testing.expect_value(t, points[result.retained_count - 1], geometry.Vector2{0, 0})
    testing.expect_value(t, runs[0].topology, shapemodel.Curve_Topology.Closed)
}

// Verify fixed tier boundaries do not vary within one scale interval.
@(test)
curve_reduction_budget_uses_stable_scale_tiers :: proc(t: ^testing.T) {
    testing.expect_value(t,
        curve_reduction_budget(239).center_error, f32(0.20))
    testing.expect_value(t,
        curve_reduction_budget(240).center_error, f32(0.30))
    testing.expect_value(t,
        curve_reduction_budget(479).center_error, f32(0.30))
    testing.expect_value(t,
        curve_reduction_budget(480).center_error, f32(0.40))
}

// Verify mandatory points provide exact equivalence when every point is retained.
@(test)
curve_reduction_all_mandatory_is_identity :: proc(t: ^testing.T) {
    points: [4]geometry.Vector2 = {{0, 0}, {1, 0}, {2, 0}, {3, 0}}
    kinds: [4]shapemodel.Curve_Point_Kind = {
        .Ordinary, .Cusp, .Cusp, .Ordinary}
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 4,
        topology = .Open,
    }}
    buffers: Curve_Visible_Run_Buffers = {
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }
    result := reduce_projected_curve_visible_runs(buffers, {
        point_count = 4,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 1,
        stroke_error = 1,
        miter_limit = 4,
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, result.retained_count, 4)
    testing.expect_value(t, points[2], geometry.Vector2{2, 0})
}

// Verify centerline admission includes the exact configured error boundary.
@(test)
curve_reduction_center_error_boundary_is_inclusive :: proc(t: ^testing.T) {
    accepted_points: [3]geometry.Vector2 = {{0, 0}, {1, 1}, {2, 0}}
    accepted_kinds: [3]shapemodel.Curve_Point_Kind
    accepted_runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 3,
        topology = .Open,
    }}
    accepted := reduce_projected_curve_visible_runs({
        points = accepted_points[:],
        kinds = accepted_kinds[:],
        runs = accepted_runs[:],
    }, {
        point_count = 3,
        run_count = 1,
        ok = true,
    }, 1, {
        center_error = 1,
        stroke_error = 1,
        miter_limit = 4,
    })
    testing.expect_value(t, accepted.retained_count, 2)

    rejected_points: [3]geometry.Vector2 = {{0, 0}, {1, 1}, {2, 0}}
    rejected_kinds: [3]shapemodel.Curve_Point_Kind
    rejected_runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 3,
        topology = .Open,
    }}
    rejected := reduce_projected_curve_visible_runs({
        points = rejected_points[:],
        kinds = rejected_kinds[:],
        runs = rejected_runs[:],
    }, {
        point_count = 3,
        run_count = 1,
        ok = true,
    }, 1, {
        center_error = 0.99,
        stroke_error = 1,
        miter_limit = 4,
    })
    testing.expect_value(t, rejected.retained_count, 3)
}

// Verify reversed traversal retains the same semantic cusp partition.
@(test)
curve_reduction_reverse_domain_retains_cusp :: proc(t: ^testing.T) {
    points: [5]geometry.Vector2 = {{4, 0}, {3, 0}, {2, 0}, {1, 0}, {0, 0}}
    kinds: [5]shapemodel.Curve_Point_Kind = {
        .Ordinary, .Ordinary, .Cusp, .Ordinary, .Ordinary}
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 5,
        topology = .Open,
    }}
    result := reduce_projected_curve_visible_runs({
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }, {
        point_count = 5,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 0.1,
        stroke_error = 0.1,
        miter_limit = 4,
    })
    testing.expect_value(t, result.retained_count, 3)
    testing.expect_value(t, points[1], geometry.Vector2{2, 0})
    testing.expect_value(t, kinds[1], shapemodel.Curve_Point_Kind.Cusp)
}

// Verify clipped re-entry runs reduce independently and retain run boundaries.
@(test)
curve_reduction_clipped_reentry_stays_partitioned :: proc(t: ^testing.T) {
    scale := curve_visible_test_scale()
    world: [5]geometry.Vector3 = {
        {0, 0, 1}, {1, 0, 1}, {2, 0, -1},
        {3, 0, 1}, {4, 0, 1},
    }
    source_kinds: [5]shapemodel.Curve_Point_Kind
    points: [8]geometry.Vector2
    kinds: [8]shapemodel.Curve_Point_Kind
    runs: [3]Curve_Visible_Run
    buffers: Curve_Visible_Run_Buffers = {
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }
    visible := build_projected_curve_visible_runs({
        scale = scale,
        points = world[:],
        kinds = source_kinds[:],
        topology = .Closed,
        keep_above = true,
        shadow = false,
    }, buffers)
    result := reduce_projected_curve_visible_runs(buffers, visible, 2, {
        center_error = 1,
        stroke_error = 1,
        miter_limit = 4,
    })

    testing.expect(t, result.ok)
    testing.expect_value(t, visible.run_count, 2)
    testing.expect_value(t, runs[0].topology, shapemodel.Curve_Topology.Open)
    testing.expect_value(t, runs[1].topology, shapemodel.Curve_Topology.Open)
    testing.expect_value(t, runs[1].first_point, runs[0].point_count)
}

// Verify duplicate projected samples preserve the stronger cusp semantic.
@(test)
curve_reduction_duplicate_projected_cusp_survives :: proc(t: ^testing.T) {
    points: [4]geometry.Vector2 = {{0, 0}, {1, 0}, {1, 0}, {2, 0}}
    kinds: [4]shapemodel.Curve_Point_Kind = {
        .Ordinary, .Ordinary, .Cusp, .Ordinary}
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 4,
        topology = .Open,
    }}
    result := reduce_projected_curve_visible_runs({
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }, {
        point_count = 4,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 1,
        stroke_error = 1,
        miter_limit = 4,
    })
    testing.expect(t, result.ok)
    cusp_retained := false
    for kind in kinds[:result.retained_count] {
        cusp_retained = cusp_retained || kind == .Cusp
    }
    testing.expect(t, cusp_retained)
}

// Verify malformed bounded input rejects atomically without touching storage.
@(test)
curve_reduction_invalid_capacity_is_atomic :: proc(t: ^testing.T) {
    points: [2]geometry.Vector2 = {{3, 4}, {5, 6}}
    kinds: [2]shapemodel.Curve_Point_Kind
    runs: [1]Curve_Visible_Run = {{
        first_point = 0,
        point_count = 3,
        topology = .Open,
    }}
    result := reduce_projected_curve_visible_runs({
        points = points[:],
        kinds = kinds[:],
        runs = runs[:],
    }, {
        point_count = 3,
        run_count = 1,
        ok = true,
    }, 2, {
        center_error = 1,
        stroke_error = 1,
        miter_limit = 4,
    })
    testing.expect(t, !result.ok)
    testing.expect_value(t, points[0], geometry.Vector2{3, 4})
    testing.expect_value(t, points[1], geometry.Vector2{5, 6})
}

// Verify one enabled tool segment emits a complete ordered stroke command.
@(test)
encoded_tool_segment_emits_native_stroke :: proc(t: ^testing.T) {
    draw_vertices: [4]native.Draw_Vertex
    indices: [6]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    stroke_vertices: [6]native.Stroke_Vertex
    stroke_draws: [1]native.Stroke_Draw
    custom: native.Draw_Custom_Storage = {
        stroke_vertices = stroke_vertices[:],
        stroke_draws = stroke_draws[:],
    }
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = draw_vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = &custom,
    }, {100, 50}, {200, 100}))
    native.draw_encoder_enable_strokes(&encoder, true)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    iso_scale: worldmodel.Iso_Scale = {
        main_light_dir = {0, 0, -1},
    }
    state.iso_scale = iso_scale
    draw_encoded_tool_segment(state, &encoder, {
        first = {10, 20},
        second = {30, 20},
        thickness = 4,
        color = {255, 0, 0, 255},
    })
    testing.expect_value(t, encoder.stroke_vertex_count, 6)
    testing.expect_value(t, encoder.stroke_draw_count, 1)
    testing.expect_value(t, commands[0], {
        kind = .Tool,
        index = 0,
    })
    testing.expect_value(t, stroke_draws[0].fragment_uniforms.segment_p0,
        [2]f32{20, 40})
    testing.expect_value(t, stroke_draws[0].fragment_uniforms.radius, f32(4))
}

// Verify the parabola uses one moving guide, plain diamond joints, and a flat nib.
@(test)
parabola_tool_uses_straight_rods_and_flat_contact :: proc(t: ^testing.T) {
    vertices: [256]native.Draw_Vertex
    indices: [768]u32
    batches: [16]native.Draw_Batch
    commands: [16]native.Draw_Command
    stroke_vertices: [48]native.Stroke_Vertex
    stroke_draws: [8]native.Stroke_Draw
    custom: native.Draw_Custom_Storage = {
        stroke_vertices = stroke_vertices[:],
        stroke_draws = stroke_draws[:],
    }
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = &custom,
    }, {1280, 720}, {1280, 720}))
    native.draw_encoder_enable_strokes(&encoder, true)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state.iso_scale, 1280, 720)
    state.ui_runtime.preferences.values.animation.scale_percent = 100
    tool: shapemodel.Shapes_Parabola_Tool_Draw = {
        vertex = {0.4, 0.5, 0},
        focus = {0.5, 0.5, 0},
        directrix_contact = {0.3, 0.5, 0},
        directrix_rail_start = {0.3, 0.2, 0},
        directrix_rail_finish = {0.3, 0.8, 0},
        diamond_first = {0.4, 0.6, 0},
        diamond_second = {0.4, 0.4, 0},
        guide_start = {0.4, 0.2, 0},
        guide_finish = {0.4, 0.8, 0},
        nib = {0.4, 0.5, 0},
        brush_size = 3,
        active = true,
        has_active_color = true,
        active_color = {70, 130, 180, 255},
        color = {255, 255, 255, 255},
    }
    draw_encoded_parabola_tool(state, &encoder, &tool)
    testing.expect_value(t, encoder.stroke_draw_count, 8)
    testing.expect(t, encoder.vertex_count > 0)
    testing.expect_value(t, vertices[0].color, {70, 130, 180, 255})
    expected_top := projection.iso_to_cartesian(
        tool.nib + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}, state.iso_scale)
    testing.expect_value(t, stroke_draws[7].fragment_uniforms.segment_p1,
        [2]f32{expected_top.x, expected_top.y})
}

// Check both physical pen segments remain at their carriages regardless of contact.
hyperbola_test_pen_bodies :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    tool: ^shapemodel.Shapes_Hyperbola_Tool_Draw, draws: []native.Stroke_Draw) {
    for index in 6..<8 {
        tip := tool.carriage_positive
        if index == 7 {
            tip = tool.carriage_negative
        }
        expected := projection.iso_to_cartesian(tip, state.iso_scale)
        testing.expect_value(t, draws[index].fragment_uniforms.segment_p0,
            [2]f32{expected.x, expected.y})
    }
}

// Compare contact geometry for selected tips while retaining the entire apparatus.
hyperbola_test_selected_contacts :: proc(
    t: ^testing.T, state: ^core.Euclid_General_State,
    tool: ^shapemodel.Shapes_Hyperbola_Tool_Draw,
    storage: native.Draw_Storage, paired_vertices: int) {
    encoder: native.Draw_Encoder
    selections := [?]shapemodel.Hyperbola_Branches{.Positive, .Negative, .None}
    for selection in selections {
        testing.expect(t, native.draw_encoder_begin(&encoder, storage,
            {1280, 720}, {1280, 720}))
        native.draw_encoder_enable_strokes(&encoder, true)
        tool.active_branches = selection
        draw_encoded_hyperbola_tool(state, &encoder, tool)
        testing.expect_value(t, encoder.stroke_draw_count, 8)
        if selection == .None {
            testing.expect_value(t, encoder.vertex_count, 0)
        } else {
            testing.expect_value(t, encoder.vertex_count * 2, paired_vertices)
            tip := tool.carriage_positive
            if selection == .Negative {
                tip = tool.carriage_negative
            }
            expected := projection.iso_to_cartesian(tip, state.iso_scale)
            testing.expect_value(t, encoder.vertices[0].position,
                geometry.Vector2(expected))
        }
        hyperbola_test_pen_bodies(t, state, tool, storage.custom.stroke_draws)
    }
}

// Verify the hyperbola uses eight rods and flat contacts instead of ring strokes.
@(test)
hyperbola_tool_uses_straight_rods_and_flat_contacts :: proc(t: ^testing.T) {
    vertices: [512]native.Draw_Vertex
    indices: [1536]u32
    batches: [16]native.Draw_Batch
    commands: [16]native.Draw_Command
    stroke_vertices: [48]native.Stroke_Vertex
    stroke_draws: [8]native.Stroke_Draw
    custom: native.Draw_Custom_Storage = {
        stroke_vertices = stroke_vertices[:],
        stroke_draws = stroke_draws[:],
    }
    storage: native.Draw_Storage = {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = &custom,
    }
    encoder: native.Draw_Encoder
    testing.expect(t,
        native.draw_encoder_begin(&encoder, storage, {1280, 720}, {1280, 720}))
    native.draw_encoder_enable_strokes(&encoder, true)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    projection.fit_iso_scale_to_viewport(&state.iso_scale, 1280, 720)
    state.ui_runtime.preferences.values.animation.scale_percent = 100
    tool: shapemodel.Shapes_Hyperbola_Tool_Draw = {
        center = {0.5, 0.5, 0},
        asymptote_first_start = {0.2, 0.2, 0},
        asymptote_first_finish = {0.8, 0.8, 0},
        asymptote_second_start = {0.2, 0.8, 0},
        asymptote_second_finish = {0.8, 0.2, 0},
        moving_rail_start = {0.1, 0.5, 0},
        moving_rail_finish = {0.9, 0.5, 0},
        carriage_positive = {0.7, 0.5, 0},
        carriage_negative = {0.3, 0.5, 0},
        tick_first_start = {0.6, 0.49, 0},
        tick_first_finish = {0.6, 0.51, 0},
        tick_second_start = {0.4, 0.49, 0},
        tick_second_finish = {0.4, 0.51, 0},
        brush_size = 3,
        active_branches = .Both,
        color = {255, 255, 255, 255},
    }
    draw_encoded_hyperbola_tool(state, &encoder, &tool)
    testing.expect_value(t, encoder.stroke_draw_count, 8)
    for index in 0..<3 {
        testing.expect_value(t, stroke_draws[index].fragment_uniforms.radius,
            stroke_draws[0].fragment_uniforms.radius)
    }
    testing.expect(t, encoder.vertex_count > 0)
    hyperbola_test_selected_contacts(t, state, &tool, storage, encoder.vertex_count)
}

// Verify guide ring sampling closes exactly at one full turn.
@(test)
trochoid_tool_ring_sampling_is_closed :: proc(t: ^testing.T) {
    center: geometry.Vector3 = {1, 2, 3}
    first := trochoid_tool_ring_point(center, 0.25, 0)
    last := trochoid_tool_ring_point(center, 0.25, 2 * math.PI)

    testing.expectf(t, math.abs(first.x - last.x) <= TOOL_BRUSH_TEST_EPSILON,
        "guide ring should close in x")
    testing.expectf(t, math.abs(first.y - last.y) <= TOOL_BRUSH_TEST_EPSILON,
        "guide ring should close in y")
    testing.expect_value(t, first.z, last.z)
}


//   Verify nearby and distant tool segments are classified by expanded bounds.
@(test)
tool_brush_occluder_overlap_respects_expanded_bounds :: proc(t: ^testing.T) {
    receiver: Tool_Brush_Occluder = {
        p0 = {0, 0},
        p1 = {10, 0},
        thickness = 2,
    }
    nearby: Tool_Brush_Occluder = {
        p0 = {5, 4},
        p1 = {5, 8},
        thickness = 2,
    }
    distant: Tool_Brush_Occluder = {
        p0 = {5, 20},
        p1 = {5, 24},
        thickness = 2,
    }

    testing.expect(t, tool_brush_occluder_overlaps(receiver, nearby))
    testing.expect(t, !tool_brush_occluder_overlaps(receiver, distant))
}


//   Verify caster thickness expands the interaction reach conservatively.
@(test)
tool_brush_occluder_overlap_accounts_for_caster_thickness :: proc(t: ^testing.T) {
    receiver: Tool_Brush_Occluder = {
        p0 = {0, 0},
        p1 = {10, 0},
        thickness = 2,
    }
    thin: Tool_Brush_Occluder = {
        p0 = {5, 8},
        p1 = {5, 12},
        thickness = 1,
    }
    thick: Tool_Brush_Occluder = {
        p0 = {5, 8},
        p1 = {5, 12},
        thickness = 4,
    }

    testing.expect(t, !tool_brush_occluder_overlaps(receiver, thin))
    testing.expect(t, tool_brush_occluder_overlaps(receiver, thick))
}


//   Verify context insertion rejects distant casters and respects fixed capacity.
@(test)
append_tool_brush_occluder_filters_and_caps_context :: proc(t: ^testing.T) {
    receiver: Tool_Brush_Occluder = {
        p0 = {0, 0},
        p1 = {10, 0},
        thickness = 2,
    }
    nearby1: Tool_Brush_Occluder = {
        p0 = {2, 1},
        p1 = {2, 3},
        thickness = 2,
    }
    nearby2: Tool_Brush_Occluder = {
        p0 = {5, 1},
        p1 = {5, 3},
        thickness = 2,
    }
    nearby3: Tool_Brush_Occluder = {
        p0 = {8, 1},
        p1 = {8, 3},
        thickness = 2,
    }
    distant: Tool_Brush_Occluder = {
        p0 = {30, 30},
        p1 = {35, 35},
        thickness = 2,
    }
    ctx: Tool_Brush_Occluder_Context = {}

    append_tool_brush_occluder(&ctx, receiver, distant)
    testing.expect_value(t, ctx.count, 0)

    append_tool_brush_occluder(&ctx, receiver, nearby1)
    append_tool_brush_occluder(&ctx, receiver, nearby2)
    append_tool_brush_occluder(&ctx, receiver, nearby3)

    testing.expect_value(t, ctx.count, worldmodel.MAX_TOOL_BRUSH_OCCLUDERS)
    testing.expect_value(t, ctx.occluders[0].p0, nearby1.p0)
    testing.expect_value(t, ctx.occluders[1].p0, nearby2.p0)
}


//   Verify only the earlier cached tool receives shadows from the later tool.
@(test)
tool_brush_interaction_receivers_follow_cache_order :: proc(t: ^testing.T) {
    pen_receives, compass_receives := tool_brush_interaction_receivers(2, 5)
    testing.expect(t, pen_receives)
    testing.expect(t, !compass_receives)

    pen_receives, compass_receives = tool_brush_interaction_receivers(7, 3)
    testing.expect(t, !pen_receives)
    testing.expect(t, compass_receives)

    pen_receives, compass_receives = tool_brush_interaction_receivers(-1, 3)
    testing.expect(t, !pen_receives)
    testing.expect(t, !compass_receives)
}

// Verify the guide is deferred only when depth sorting placed it above the compass.
@(test)
trochoid_tool_always_draws_below_compass :: proc(t: ^testing.T) {
    testing.expect(t, trochoid_tool_defers_to_compass(5, 2))
    testing.expect(t, !trochoid_tool_defers_to_compass(2, 5))
    testing.expect(t, !trochoid_tool_defers_to_compass(-1, 2))
    testing.expect(t, !trochoid_tool_defers_to_compass(2, -1))
}


//   Verify the orthonormal view transform maps its basis and preserves length.
@(test)
tool_brush_light_to_view_preserves_basis_and_length :: proc(t: ^testing.T) {
    right_view := tool_brush_light_to_view(
        STROKE3D_VIEW_RIGHT, STROKE3D_VIEW_RIGHT,
        STROKE3D_VIEW_UP, STROKE3D_VIEW_FORWARD)
    testing.expectf(t, math.abs(right_view.x - 1.0) <= TOOL_BRUSH_TEST_EPSILON,
        "view-right x | expected=1 got=%v", right_view.x)
    testing.expectf(t, math.abs(right_view.y) <= TOOL_BRUSH_TEST_EPSILON,
        "view-right y | expected=0 got=%v", right_view.y)
    testing.expectf(t, math.abs(right_view.z) <= TOOL_BRUSH_TEST_EPSILON,
        "view-right z | expected=0 got=%v", right_view.z)

    direction := linalg.normalize(geometry.Vector3{1, 2, 3})
    direction_view := tool_brush_light_to_view(
        direction, STROKE3D_VIEW_RIGHT, STROKE3D_VIEW_UP,
        STROKE3D_VIEW_FORWARD)
    testing.expectf(t,
        math.abs(linalg.length(direction_view) - 1.0) <= TOOL_BRUSH_TEST_EPSILON,
        "view transform length | expected=1 got=%v", linalg.length(direction_view))

    top_right: geometry.Vector3 = {1, 0, 0}
    top_up: geometry.Vector3 = {0, 1, 0}
    top_forward: geometry.Vector3 = {0, 0, 1}
    top_light := tool_brush_light_to_view(
        top_forward, top_right, top_up, top_forward)
    testing.expect_value(t, top_light, {0, 0, 1})
    testing.expect_value(t, tool_brush_view_depth(top_forward, top_forward), f32(1))
}


//   Verify canonical depth increases toward the camera and opposes the old sort key.
@(test)
tool_brush_view_depth_uses_larger_as_closer :: proc(t: ^testing.T) {
    origin: geometry.Vector3 = {}
    closer := STROKE3D_VIEW_FORWARD

    testing.expect(t,
        tool_brush_view_depth(closer, STROKE3D_VIEW_FORWARD) >
            tool_brush_view_depth(origin, STROKE3D_VIEW_FORWARD))
    old_origin_depth := origin.x + origin.y - origin.z
    old_closer_depth := closer.x + closer.y - closer.z
    testing.expect(t, old_closer_depth < old_origin_depth)
}


//   Verify fixed arc samples span the complete normalized parameter interval.
@(test)
compass_arc_parameter_includes_both_endpoints :: proc(t: ^testing.T) {
    testing.expect_value(t, compass_arc_parameter(0), f32(0))
    testing.expect_value(t,
        compass_arc_parameter(COMPASS_TOPCIRCLE_SEGMENTS), f32(1))
}


//   Verify welded attachment length scales with brush size and remains bounded.
@(test)
compass_arc_attachment_extent_is_scaled_and_bounded :: proc(t: ^testing.T) {
    thin := compass_arc_attachment_extent(2, 0.25, math.PI, 400)
    thick := compass_arc_attachment_extent(8, 0.25, math.PI, 400)
    minimum := f32(1.0 / f32(COMPASS_TOPCIRCLE_SEGMENTS))

    testing.expect(t, thick > thin)
    testing.expect(t, thin >= minimum)
    testing.expect(t, thick <= 0.18)
}


//   Verify each physical leg retains its corresponding arc endpoint slot.
@(test)
make_compass_arc_occluders_preserves_attachment_slots :: proc(t: ^testing.T) {
    leg1: Tool_Brush_Occluder = {
        depth0 = 1,
        depth1 = 2,
    }
    leg2: Tool_Brush_Occluder = {
        depth0 = 3,
        depth1 = 4,
    }

    ctx := make_compass_arc_occluders(leg1, leg2)

    testing.expect_value(t, ctx.count, worldmodel.MAX_TOOL_BRUSH_OCCLUDERS)
    testing.expect_value(t, ctx.occluders[0].depth0, leg1.depth0)
    testing.expect_value(t, ctx.occluders[1].depth0, leg2.depth0)
}
