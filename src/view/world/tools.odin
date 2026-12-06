package world

import native "../native"
import color "../../core/color"
import geometry "../../core/geometry"
import shapemodel "../../shapes/model"
import math "core:math"
import projection "projection"
import core "../../core"

CONIC_MARKER_HEIGHT :: f32(0.06)

// encoded_stroke_pack_occluders copies bounded physical-pixel caster records.
encoded_stroke_pack_occluders :: proc(
    uniforms: ^native.Stroke_Fragment_Uniforms,
    encoder: ^native.Draw_Encoder,
    ctx: ^Tool_Brush_Occluder_Context) {
    if ctx == nil {
        return
    }
    scale_x := f32(encoder^.physical_extent.x) / encoder^.logical_extent.x
    scale_y := f32(encoder^.physical_extent.y) / encoder^.logical_extent.y
    average_scale := (scale_x + scale_y) * 0.5
    count := min(ctx^.count, len(uniforms^.occluder_p0_p1))
    uniforms^.occluder_count = u32(count)
    for index in 0..<count {
        caster := ctx^.occluders[index]
        uniforms^.occluder_p0_p1[index] = {caster.p0.x * scale_x,
            caster.p0.y * scale_y, caster.p1.x * scale_x,
            caster.p1.y * scale_y}
        uniforms^.occluder_radius_depths[index] = {
            caster.thickness * 0.5 * average_scale,
            caster.depth0, caster.depth1, 0}
        uniforms^.occluder_tangent[index] = {
            caster.tangent.x, caster.tangent.y, caster.tangent.z, 0}
    }
}

// encoded_stroke_strip_vertex packs tangent, side, depth, and parameter data.
encoded_stroke_strip_vertex :: #force_inline proc(
    position, auxiliary: geometry.Vector2,
    tangent: geometry.Vector3, side: f32) -> native.Stroke_Vertex {
    return {
        position = {position.x, position.y, 0},
        auxiliary = {auxiliary.x, auxiliary.y},
        color = {tangent.x * 0.5 + 0.5, tangent.y * 0.5 + 0.5,
            tangent.z * 0.5 + 0.5, side},
    }
}

// encoded_strip_color sets the normalized strip material color and alpha.
encoded_strip_color :: #force_inline proc(
    uniforms: ^native.Stroke_Fragment_Uniforms,
    draw_color: color.Color_RGBA8) {
    inverse_byte := f32(1.0 / 255.0)
    uniforms^.strip_color = {f32(draw_color.r) * inverse_byte,
        f32(draw_color.g) * inverse_byte, f32(draw_color.b) * inverse_byte}
    uniforms^.strip_alpha = f32(draw_color.a) * inverse_byte
}

// encoded_ring_fallback draws one projected ring with a closed colored polyline.
encoded_ring_fallback :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    draw: Tool_Ring_Draw) {
    projected: [TROCHOID_TOOL_RING_VECTORS]geometry.Vector2
    for index in 0..=TROCHOID_TOOL_RING_SEGMENTS {
        angle := 2 * math.PI * f32(index) / f32(TROCHOID_TOOL_RING_SEGMENTS)
        world := trochoid_tool_ring_point(draw.center, draw.radius, angle)
        projected[index] = geometry.Vector2(
            projection.iso_to_cartesian(world, state^.iso_scale))
    }
    style: native.Draw_Polyline_Style = {
        width = draw.thickness,
        miter_limit = COLORED_STROKE_MITER_LIMIT,
        color = draw.color,
        topology = .Closed,
        start_cap = .Butt,
        finish_cap = .Butt,
    }
    _ = native.draw_encoder_polyline(encoder, projected[:], nil, style)
}

// encoded_ring_vertices expands fixed projected samples into triangle vertices.
encoded_ring_vertices :: proc(
    samples: ^Trochoid_Tool_Ring_Samples,
    vertices: []native.Stroke_Vertex) {
    for index in 0..<TROCHOID_TOOL_RING_SEGMENTS {
        base := index * 6
        vertices[base + 0] = encoded_stroke_strip_vertex(samples^.left[index],
            samples^.auxiliary[index], samples^.tangents_view[index], 0)
        vertices[base + 1] = encoded_stroke_strip_vertex(samples^.right[index],
            samples^.auxiliary[index], samples^.tangents_view[index], 1)
        vertices[base + 2] = encoded_stroke_strip_vertex(samples^.left[index + 1],
            samples^.auxiliary[index + 1], samples^.tangents_view[index + 1], 0)
        vertices[base + 3] = vertices[base + 1]
        vertices[base + 4] = encoded_stroke_strip_vertex(samples^.right[index + 1],
            samples^.auxiliary[index + 1], samples^.tangents_view[index + 1], 1)
        vertices[base + 5] = vertices[base + 2]
    }
}

// draw_encoded_tool_ring emits one shader-lit closed strip or line fallback.
draw_encoded_tool_ring :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    draw: Tool_Ring_Draw) {
    scale_x := f32(encoder^.physical_extent.x) / encoder^.logical_extent.x
    scale_y := f32(encoder^.physical_extent.y) / encoder^.logical_extent.y
    coverage_radius := draw.thickness * 0.5 + 1 / min(scale_x, scale_y)
    samples: Trochoid_Tool_Ring_Samples
    if !encoder^.strokes_enabled || !build_trochoid_tool_ring_samples(
        state, draw.center, draw.radius, coverage_radius, &samples) {
        encoded_ring_fallback(state, encoder, draw)
        return
    }
    vertices: [TROCHOID_TOOL_RING_SEGMENTS * 6]native.Stroke_Vertex
    encoded_ring_vertices(&samples, vertices[:])
    uniforms := encoded_stroke_fragment_uniforms(
        state, encoder, {}, {}, draw.thickness)
    uniforms.stroke_mode = 1
    uniforms.strip_side_extent = coverage_radius / max(draw.thickness * 0.5, 0.0001)
    encoded_strip_color(&uniforms, draw.color)
    if !native.draw_encoder_append_stroke(encoder, vertices[:],
        encoded_stroke_vertex_uniforms(encoder), uniforms) {
        encoded_ring_fallback(state, encoder, draw)
    }
}

// draw_encoded_trochoid_tool emits both rings and the orientation handle.
draw_encoded_trochoid_tool :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Trochoid_Tool_Draw) {
    brush_size := projection.effective_ink_size(tool^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_tool_ring(state, encoder, {
        center = tool^.fixed_center,
        radius = tool^.fixed_radius,
        thickness = brush_size,
        color = tool^.color,
    })
    draw_encoded_tool_ring(state, encoder, {
        center = tool^.rolling_center,
        radius = tool^.rolling_radius,
        thickness = brush_size,
        color = tool^.color,
    })
    first := projection.iso_to_cartesian(tool^.handle_start, state^.iso_scale)
    second := projection.iso_to_cartesian(tool^.handle_finish, state^.iso_scale)
    draw_encoded_tool_segment(state, encoder, {
        first = first,
        second = second,
        thickness = brush_size,
        color = tool^.color,
        occluders = nil,
    })
}

// draw_encoded_cycloid_tool emits its rail, rolling ring, and orientation handle.
draw_encoded_cycloid_tool :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Cycloid_Tool_Draw) {
    brush_size := projection.effective_ink_size(tool^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    baseline_start := projection.iso_to_cartesian(
        tool^.baseline_start, state^.iso_scale)
    baseline_finish := projection.iso_to_cartesian(
        tool^.baseline_finish, state^.iso_scale)
    draw_encoded_tool_segment(state, encoder, {
        first = baseline_start,
        second = baseline_finish,
        thickness = brush_size,
        color = tool^.color,
        occluders = nil,
    })
    draw_encoded_tool_ring(state, encoder, {
        center = tool^.rolling_center,
        radius = tool^.rolling_radius,
        thickness = brush_size,
        color = tool^.color,
    })
    handle_start := projection.iso_to_cartesian(tool^.handle_start, state^.iso_scale)
    handle_finish := projection.iso_to_cartesian(tool^.handle_finish, state^.iso_scale)
    draw_encoded_tool_segment(state, encoder, {
        first = handle_start,
        second = handle_finish,
        thickness = brush_size,
        color = tool^.color,
        occluders = nil,
    })
}

// Project a physical instrument rail through the shared lit segment renderer.
draw_encoded_tool_world_segment :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    endpoints: [2]geometry.Vector3, brush: f32, material: color.Color_RGBA8) {
    first := projection.iso_to_cartesian(endpoints[0], state^.iso_scale)
    finish := projection.iso_to_cartesian(endpoints[1], state^.iso_scale)
    draw_encoded_tool_segment(state, encoder, {
        first = first,
        second = finish,
        thickness = brush,
        color = material,
        occluders = nil,
    })
}

// Draw fixed and moving parabola guides separately from the articulated linkage.
draw_encoded_parabola_guides :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Parabola_Tool_Draw, brush: f32) {
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.directrix_rail_start, tool^.directrix_rail_finish}, brush, tool^.color)
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.guide_start, tool^.guide_finish}, brush, tool^.color)
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.directrix_contact, tool^.nib}, brush * 0.6, tool^.color)
}

// Draw the equal-link diamond with plain shared joints and an upright tracing pen.
draw_encoded_parabola_tool :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Parabola_Tool_Draw) {
    brush := projection.effective_ink_size(tool^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_parabola_guides(state, encoder, tool, brush)
    points: [5]geometry.Vector3 = {tool^.directrix_contact, tool^.diamond_first,
        tool^.focus, tool^.diamond_second, tool^.directrix_contact}
    for index in 0..<(len(points) - 1) {
        draw_encoded_tool_world_segment(state, encoder,
            {points[index], points[index + 1]}, brush, tool^.color)
    }
    nib_color := tool^.color
    if tool^.has_active_color {
        nib_color = resolve_animation_authored_ink(
            state, color.Color_RGBA8(tool^.active_color))
    }
    if tool^.active {
        center := projection.iso_to_cartesian(tool^.nib, state^.iso_scale)
        _ = native.draw_encoder_circle(
            encoder, geometry.Vector2(center), brush, nib_color)
    }
    top := tool^.nib + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}
    draw_encoded_tool_world_segment(
        state, encoder, {tool^.nib, top}, brush, tool^.color)
}

// Draw upright paired pens with the same flat active contacts as pen and compass.
draw_encoded_hyperbola_pens :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Hyperbola_Tool_Draw, brush: f32) {
    nib_color := tool^.color
    if tool^.has_active_color {
        nib_color = resolve_animation_authored_ink(
            state, color.Color_RGBA8(tool^.active_color))
    }
    tips: [2]geometry.Vector3 = {tool^.carriage_positive, tool^.carriage_negative}
    for tip, index in tips {
        branch: i32 = 1
        if index == 1 {
            branch = -1
        }
        if shapemodel.hyperbola_branch_is_selected(tool^.active_branches, branch) {
            center := projection.iso_to_cartesian(tip, state^.iso_scale)
            _ = native.draw_encoder_circle(
                encoder, geometry.Vector2(center), brush, nib_color)
        }
        top := tip + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}
        draw_encoded_tool_world_segment(
            state, encoder, {tip, top}, brush, tool^.color)
    }
}

// Draw three equal-width rails, a straight pivot, reference ticks, and upright pens.
draw_encoded_hyperbola_tool :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Hyperbola_Tool_Draw) {
    brush := projection.effective_ink_size(tool^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.asymptote_first_start, tool^.asymptote_first_finish}, brush, tool^.color)
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.asymptote_second_start, tool^.asymptote_second_finish}, brush, tool^.color)
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.moving_rail_start, tool^.moving_rail_finish}, brush, tool^.color)
    tick_endpoints: [2][2]geometry.Vector3 = {
        {tool^.tick_first_start, tool^.tick_first_finish},
        {tool^.tick_second_start, tool^.tick_second_finish},
    }
    for endpoints in tick_endpoints {
        draw_encoded_tool_world_segment(
            state, encoder, endpoints, brush * 1.2, tool^.color)
    }
    pivot_top := tool^.center + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}
    draw_encoded_tool_world_segment(state, encoder,
        {tool^.center, pivot_top}, brush, tool^.color)
    draw_encoded_hyperbola_pens(state, encoder, tool, brush)
}

// encoded_compass_arc_fallback draws one butt-ended sampled outside arc.
encoded_compass_arc_fallback :: proc(
    encoder: ^native.Draw_Encoder, center: geometry.Vector3,
    basis: Compass_Top_Circle_Basis, draw: Compass_Arc_Draw,
    draw_color: color.Color_RGBA8) {
    projected: [COMPASS_TOPCIRCLE_VECTORS]geometry.Vector2
    step := basis.theta_out / f32(COMPASS_TOPCIRCLE_SEGMENTS)
    for index in 0..=COMPASS_TOPCIRCLE_SEGMENTS {
        angle := step * f32(index)
        direction := basis.u * math.cos(angle) + basis.v * math.sin(angle)
        current := projection.iso_to_cartesian(
            center + direction * basis.radius, draw.state^.iso_scale)
        projected[index] = geometry.Vector2(current)
    }
    style: native.Draw_Polyline_Style = {
        width = draw.brush_size,
        miter_limit = COLORED_STROKE_MITER_LIMIT,
        color = draw_color,
        topology = .Open,
        start_cap = .Butt,
        finish_cap = .Butt,
    }
    _ = native.draw_encoder_polyline(encoder, projected[:], nil, style)
}

// encoded_compass_arc_vertices expands fixed arc samples into strip triangles.
encoded_compass_arc_vertices :: proc(
    samples: ^Compass_Arc_Samples, vertices: []native.Stroke_Vertex) {
    for index in 0..<COMPASS_TOPCIRCLE_SEGMENTS {
        base := index * 6
        vertices[base + 0] = encoded_stroke_strip_vertex(samples^.left[index],
            samples^.auxiliary[index], samples^.tangents_view[index], 0)
        vertices[base + 1] = encoded_stroke_strip_vertex(samples^.right[index],
            samples^.auxiliary[index], samples^.tangents_view[index], 1)
        vertices[base + 2] = encoded_stroke_strip_vertex(samples^.left[index + 1],
            samples^.auxiliary[index + 1], samples^.tangents_view[index + 1], 0)
        vertices[base + 3] = vertices[base + 1]
        vertices[base + 4] = encoded_stroke_strip_vertex(samples^.right[index + 1],
            samples^.auxiliary[index + 1], samples^.tangents_view[index + 1], 1)
        vertices[base + 5] = vertices[base + 2]
    }
}

// draw_encoded_compass_arc emits the welded outside arc and leg intersections.
draw_encoded_compass_arc :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    compass: ^shapemodel.Shapes_Compass_Draw,
    occluders: ^Tool_Brush_Occluder_Context) {
    basis, ok := compass_top_circle_basis(
        compass^.joint1, compass^.pivot, compass^.joint2)
    if !ok {
        return
    }
    brush_size := projection.effective_ink_size(compass^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw: Compass_Arc_Draw = {
        state = state,
        brush_size = brush_size,
    }
    scale_x := f32(encoder^.physical_extent.x) / encoder^.logical_extent.x
    scale_y := f32(encoder^.physical_extent.y) / encoder^.logical_extent.y
    radius := brush_size * 0.5
    coverage_radius := radius + 1 / min(scale_x, scale_y)
    samples: Compass_Arc_Samples
    if !encoder^.strokes_enabled || !build_compass_arc_samples(
        compass^.pivot, basis, draw, coverage_radius, &samples) {
        encoded_compass_arc_fallback(encoder, compass^.pivot, basis, draw, compass^.color)
        return
    }
    encoded_compass_arc_submit(state, encoder, {
        compass = compass,
        basis = basis,
        samples = &samples,
        coverage_radius = coverage_radius,
        occluders = occluders,
    })
}

// encoded_compass_arc_submit records one complete arc or its atomic fallback.
encoded_compass_arc_submit :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    submission: Compass_Arc_Submission) {
    compass := submission.compass
    brush_size := projection.effective_ink_size(compass^.brush_size, state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw: Compass_Arc_Draw = {
        state = state,
        brush_size = brush_size,
    }
    vertices: [COMPASS_TOPCIRCLE_SEGMENTS * 6]native.Stroke_Vertex
    encoded_compass_arc_vertices(submission.samples, vertices[:])
    uniforms := encoded_stroke_fragment_uniforms(
        state, encoder, {}, {}, brush_size)
    uniforms.stroke_mode = 1
    uniforms.strip_side_extent = submission.coverage_radius /
        max(brush_size * 0.5, 0.0001)
    uniforms.arc_intersections_enabled = 1
    uniforms.intersection_depth_width = brush_size /
        max(state^.iso_scale.effective_projection_size, 0.0001)
    uniforms.attachment_extent = compass_arc_attachment_extent(brush_size,
        submission.basis.radius, submission.basis.theta_out,
        state^.iso_scale.effective_projection_size)
    encoded_strip_color(&uniforms, compass^.color)
    encoded_stroke_pack_occluders(&uniforms, encoder, submission.occluders)
    if !native.draw_encoder_append_stroke(encoder, vertices[:],
        encoded_stroke_vertex_uniforms(encoder), uniforms) {
        encoded_compass_arc_fallback(
            encoder, compass^.pivot, submission.basis, draw, compass^.color)
    }
}

// encoded_compass_active_dot emits the selected endpoint indicator.
encoded_compass_active_dot :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    compass: ^shapemodel.Shapes_Compass_Draw) {
    if compass^.active_child != 1 && compass^.active_child != 3 {
        return
    }
    active := compass^.color
    if compass^.has_active_color {
        active = compass^.active_color
    }
    point := compass^.joint1
    if compass^.active_child == 3 {
        point = compass^.joint2
    }
    center := projection.iso_to_cartesian(point, state^.iso_scale)
    _ = native.draw_encoder_circle(encoder, geometry.Vector2(center),
        projection.effective_ink_size(compass^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent),
        resolve_animation_authored_ink(state, color.Color_RGBA8(active)))
}

// encoded_compass_leg emits one ordered leg with relevant bounded casters.
encoded_compass_leg :: proc(
    encoder: ^native.Draw_Encoder, ctx: ^Compass_Leg_Draw_Context,
    joint1_leg, sibling_occludes: bool) {
    start, finish := ctx^.c1, ctx^.c2
    receiver, sibling := ctx^.leg2, ctx^.leg1
    if joint1_leg {
        start, finish = ctx^.c0, ctx^.c1
        receiver, sibling = ctx^.leg1, ctx^.leg2
    }
    occluders: Tool_Brush_Occluder_Context
    if sibling_occludes {
        append_tool_brush_occluder(&occluders, receiver, sibling)
    }
    if ctx^.has_pen_occluder {
        append_tool_brush_occluder(&occluders, receiver, ctx^.pen_occluder)
    }
    draw_encoded_tool_segment(ctx^.state, encoder, {
        first = start,
        second = finish,
        thickness = projection.effective_ink_size(ctx^.comp^.brush_size,
            ctx^.state^.iso_scale,
            ctx^.state^.ui_runtime.preferences.values.animation.scale_percent),
        color = ctx^.comp^.color,
        occluders = &occluders,
    })
}

// encoded_compass_context builds projected legs and the optional pen caster.
encoded_compass_context :: proc(
    state: ^core.Euclid_General_State, compass: ^shapemodel.Shapes_Compass_Draw,
    pen_caster: ^shapemodel.Shapes_Pen_Draw) -> Compass_Leg_Draw_Context {
    result: Compass_Leg_Draw_Context = {
        state = state,
        comp = compass,
        c0 = projection.iso_to_cartesian(compass^.joint1, state^.iso_scale),
        c1 = projection.iso_to_cartesian(compass^.pivot, state^.iso_scale),
        c2 = projection.iso_to_cartesian(compass^.joint2, state^.iso_scale),
        leg1 = make_tool_brush_occluder(state, compass^.joint1,
            compass^.pivot, projection.effective_ink_size(
                compass^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent)),
        leg2 = make_tool_brush_occluder(state, compass^.pivot,
            compass^.joint2, projection.effective_ink_size(
                compass^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent)),
        has_pen_occluder = pen_caster != nil,
    }
    if pen_caster != nil {
        result.pen_occluder = make_tool_brush_occluder(state,
            pen_caster^.joint1, pen_caster^.joint2,
            projection.effective_ink_size(
                pen_caster^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent))
    }
    return result
}

// draw_encoded_compass emits active dot, ordered legs, and welded outside arc.
draw_encoded_compass :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    compass: ^shapemodel.Shapes_Compass_Draw,
    pen_caster: ^shapemodel.Shapes_Pen_Draw = nil) {
    encoded_compass_active_dot(state, encoder, compass)
    ctx := encoded_compass_context(state, compass, pen_caster)
    joint1_last := compass_draw_joint1_leg_last(
        compass, ctx.c0, ctx.c1, ctx.c2, state^.iso_scale.view_forward)
    if joint1_last {
        encoded_compass_leg(encoder, &ctx, false, true)
        encoded_compass_leg(encoder, &ctx, true, false)
    } else {
        encoded_compass_leg(encoder, &ctx, true, true)
        encoded_compass_leg(encoder, &ctx, false, false)
    }
    arc_occluders := make_compass_arc_occluders(ctx.leg1, ctx.leg2)
    draw_encoded_compass_arc(state, encoder, compass, &arc_occluders)
}

// draw_encoded_pen_crossing preserves back, polygon, and front painter order.
draw_encoded_pen_crossing :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    crossing: ^Pen_Polygon_Crossing,
    compass_caster: ^shapemodel.Shapes_Compass_Draw) {
    pen := &crossing^.pen
    if crossing^.has_back {
        first := projection.iso_to_cartesian(crossing^.back0, state^.iso_scale)
        second := projection.iso_to_cartesian(crossing^.back1, state^.iso_scale)
        draw_encoded_pen_fragment(state, encoder, {
            pen = pen,
            first = first,
            second = second,
            compass = compass_caster,
        })
    }
    draw_encoded_cached_polygon(state, encoder, &crossing^.polygon, false)
    draw_encoded_cached_polygon(state, encoder, &crossing^.polygon, true)
    if crossing^.has_front {
        first := projection.iso_to_cartesian(crossing^.front0, state^.iso_scale)
        second := projection.iso_to_cartesian(crossing^.front1, state^.iso_scale)
        draw_encoded_pen_fragment(state, encoder, {
            pen = pen,
            first = first,
            second = second,
            compass = compass_caster,
        })
    }
}

// draw_encoded_pen_fragment emits one crossing fragment with compass casters.
draw_encoded_pen_fragment :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    draw: Pen_Fragment_Draw) {
    occluders: Tool_Brush_Occluder_Context
    if draw.compass != nil {
        receiver := make_tool_brush_occluder(state, draw.pen^.joint1, draw.pen^.joint2,
            projection.effective_ink_size(draw.pen^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent))
        leg1 := make_tool_brush_occluder(state, draw.compass^.joint1, draw.compass^.pivot,
            projection.effective_ink_size(draw.compass^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent))
        leg2 := make_tool_brush_occluder(state, draw.compass^.pivot, draw.compass^.joint2,
            projection.effective_ink_size(draw.compass^.brush_size, state^.iso_scale,
                state^.ui_runtime.preferences.values.animation.scale_percent))
        append_tool_brush_occluder(&occluders, receiver, leg1)
        append_tool_brush_occluder(&occluders, receiver, leg2)
    }
    draw_encoded_tool_segment(state, encoder, {
        first = draw.first,
        second = draw.second,
        thickness = projection.effective_ink_size(draw.pen^.brush_size, state^.iso_scale,
            state^.ui_runtime.preferences.values.animation.scale_percent),
        color = draw.pen^.color,
        occluders = &occluders,
    })
}

// draw_encoded_high_regular emits one non-tool item in the elevated layer.
draw_encoded_high_regular :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    item: ^shapemodel.Shapes_Draw_Cache_Item) {
    draw_encoded_cached_basic_item(state, encoder, item, true)
}

// draw_encoded_high_instrument emits one tool with resolved interaction casters.
draw_encoded_high_instrument :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    item: ^shapemodel.Shapes_Draw_Cache_Item,
    pen_receives_compass, compass_receives_pen: bool) -> bool {
    cache := &state^.shape_world.draw_cache
    switch &typed in item {
    case shapemodel.Shapes_Trochoid_Tool_Draw:
        draw_encoded_trochoid_tool(state, encoder, &typed)
    case shapemodel.Shapes_Cycloid_Tool_Draw:
        draw_encoded_cycloid_tool(state, encoder, &typed)
    case shapemodel.Shapes_Parabola_Tool_Draw:
        draw_encoded_parabola_tool(state, encoder, &typed)
    case shapemodel.Shapes_Hyperbola_Tool_Draw:
        draw_encoded_hyperbola_tool(state, encoder, &typed)
    case shapemodel.Shapes_Pen_Draw:
        caster: ^shapemodel.Shapes_Compass_Draw
        if pen_receives_compass {
            caster = &cache^.compass
        }
        draw_encoded_cached_pen(state, encoder, &typed, caster)
    case shapemodel.Shapes_Compass_Draw:
        caster: ^shapemodel.Shapes_Pen_Draw
        if compass_receives_pen {
            caster = &cache^.pen
        }
        draw_encoded_compass(state, encoder, &typed, caster)
    case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
        shapemodel.Shapes_Line_Draw, shapemodel.Shapes_Circle_Draw,
        shapemodel.Shapes_Filled_Circle_Draw, shapemodel.Shapes_Curve_Draw,
        shapemodel.Shapes_Polygon_Draw:
        return false
    }
    return true
}

// draw_encoded_high_merged_item resolves guide deferral and polygon crossing.
draw_encoded_high_merged_item :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    cache: ^shapemodel.Shapes_Draw_Cache, index: int,
    ctx: ^High_Merged_Draw_Context) {
    if ctx^.defer_guide && index == ctx^.guide_index {
        return
    }
    if ctx^.defer_guide && index == ctx^.compass_index {
        draw_encoded_trochoid_tool(state, encoder, &cache^.trochoid_tool)
    }
    if ctx^.has_crossing && index == ctx^.crossing.polygon_index {
        caster: ^shapemodel.Shapes_Compass_Draw
        if ctx^.pen_receives_compass {
            caster = &cache^.compass
        }
        draw_encoded_pen_crossing(
            state, encoder, &ctx^.crossing, caster)
        return
    }
    if ctx^.has_crossing && index == ctx^.crossing.pen_index {
        return
    }
    if !draw_encoded_high_instrument(state, encoder, &cache^.items[index],
        ctx^.pen_receives_compass, ctx^.compass_receives_pen) {
        draw_encoded_high_regular(state, encoder, &cache^.items[index])
    }
}

// draw_encoded_shapes_high_merged_cached preserves legacy elevated painter order.
draw_encoded_shapes_high_merged_cached :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    ctx: High_Merged_Draw_Context = {}
    ctx.crossing.pen_index = -1
    ctx.crossing.polygon_index = -1
    ctx.has_crossing = find_pen_polygon_crossing(state, &ctx.crossing)
    cache := &state^.shape_world.draw_cache
    _, pen_index := find_cached_pen_item(cache)
    _, compass_index := find_cached_compass_item(cache)
    _, guide_index := find_cached_trochoid_tool_item(cache)
    pen_draw_index := pen_index
    if ctx.has_crossing {
        pen_draw_index = ctx.crossing.polygon_index
    }
    ctx.pen_receives_compass, ctx.compass_receives_pen =
        tool_brush_interaction_receivers(pen_draw_index, compass_index)
    ctx.defer_guide = trochoid_tool_defers_to_compass(
        guide_index, compass_index)
    ctx.guide_index = guide_index
    ctx.compass_index = compass_index
    for index in 0..<cache^.item_count {
        draw_encoded_high_merged_item(state, encoder, cache, index, &ctx)
    }
}

// encoded_shadow_color returns legacy height-attenuated black.
encoded_shadow_color :: #force_inline proc(avg_height: f32) -> color.Color_RGBA8 {
    return {0, 0, 0, shadow_alpha_from_height(avg_height)}
}

// draw_encoded_tool_shadow_line emits one projected floor-shadow segment.
draw_encoded_tool_shadow_line :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    draw: Tool_Shadow_Line_Draw) {
    screen_first := shadow_to_screen(draw.first, state)
    screen_second := shadow_to_screen(draw.second, state)
    points: [2]geometry.Vector2 = {screen_first, screen_second}
    style: native.Draw_Polyline_Style = {
        width = draw.thickness,
        miter_limit = COLORED_STROKE_MITER_LIMIT,
        color = encoded_shadow_color(draw.average_height),
        topology = .Open,
        start_cap = .Round,
        finish_cap = .Round,
    }
    _ = native.draw_encoder_polyline(encoder, points[:], nil, style)
}

// draw_encoded_ring_shadow emits one segmented projected guide shadow.
draw_encoded_ring_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    center: geometry.Vector3, radius, thickness: f32) {
    projected: [TROCHOID_TOOL_RING_VECTORS]geometry.Vector2
    for index in 0..=TROCHOID_TOOL_RING_SEGMENTS {
        angle := 2 * math.PI * f32(index) / f32(TROCHOID_TOOL_RING_SEGMENTS)
        world := trochoid_tool_ring_point(center, radius, angle)
        projected[index] = geometry.Vector2(shadow_to_screen(world, state))
    }
    style: native.Draw_Polyline_Style = {
        width = thickness,
        miter_limit = COLORED_STROKE_MITER_LIMIT,
        color = encoded_shadow_color(center.z),
        topology = .Closed,
        start_cap = .Butt,
        finish_cap = .Butt,
    }
    _ = native.draw_encoder_polyline(encoder, projected[:], nil, style)
}

// draw_encoded_pen_shadow emits the pen's ordinary floor shadow.
draw_encoded_pen_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    pen: ^shapemodel.Shapes_Pen_Draw) {
    height := (pen^.joint1.z + pen^.joint2.z) * 0.5
    thickness := projection.effective_ink_size(
        max(pen^.brush_size * 0.8, SHADOW_MIN_THICKNESS), state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_tool_shadow_line(state, encoder, {
        first = pen^.joint1,
        second = pen^.joint2,
        thickness = thickness,
        average_height = height,
    })
}

// draw_encoded_compass_shadow_arc emits the sampled outside-arc shadow.
draw_encoded_compass_shadow_arc :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    compass: ^shapemodel.Shapes_Compass_Draw, thickness, height: f32) {
    basis, ok := compass_top_circle_basis(
        compass^.joint1, compass^.pivot, compass^.joint2)
    if !ok {
        return
    }
    projected: [COMPASS_TOPCIRCLE_VECTORS]geometry.Vector2
    step := basis.theta_out / f32(COMPASS_TOPCIRCLE_SEGMENTS)
    for index in 0..=COMPASS_TOPCIRCLE_SEGMENTS {
        angle := step * f32(index)
        direction := basis.u * math.cos(angle) + basis.v * math.sin(angle)
        world := compass^.pivot + direction * basis.radius
        projected[index] = geometry.Vector2(shadow_to_screen(world, state))
    }
    style: native.Draw_Polyline_Style = {
        width = thickness,
        miter_limit = COLORED_STROKE_MITER_LIMIT,
        color = encoded_shadow_color(height),
        topology = .Open,
        start_cap = .Butt,
        finish_cap = .Butt,
    }
    _ = native.draw_encoder_polyline(encoder, projected[:], nil, style)
}

// draw_encoded_compass_shadow preserves hinge ordering and outside-arc shadow.
draw_encoded_compass_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    compass: ^shapemodel.Shapes_Compass_Draw) {
    first := shadow_to_screen(compass^.joint1, state)
    pivot := shadow_to_screen(compass^.pivot, state)
    second := shadow_to_screen(compass^.joint2, state)
    height := (compass^.joint1.z + compass^.pivot.z + compass^.joint2.z) / 3
    thickness := projection.effective_ink_size(
        max(compass^.brush_size * 0.8, SHADOW_MIN_THICKNESS), state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    if compass_draw_joint1_leg_last(
        compass, first, pivot, second, state^.iso_scale.view_forward) {
        draw_encoded_tool_shadow_line(state, encoder, {
            first = compass^.pivot,
            second = compass^.joint2,
            thickness = thickness,
            average_height = height,
        })
        draw_encoded_tool_shadow_line(state, encoder, {
            first = compass^.joint1,
            second = compass^.pivot,
            thickness = thickness,
            average_height = height,
        })
    } else {
        draw_encoded_tool_shadow_line(state, encoder, {
            first = compass^.joint1,
            second = compass^.pivot,
            thickness = thickness,
            average_height = height,
        })
        draw_encoded_tool_shadow_line(state, encoder, {
            first = compass^.pivot,
            second = compass^.joint2,
            thickness = thickness,
            average_height = height,
        })
    }
    draw_encoded_compass_shadow_arc(state, encoder, compass, thickness, height)
}

// draw_encoded_trochoid_shadow emits both rings and handle shadows.
draw_encoded_trochoid_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Trochoid_Tool_Draw) {
    thickness := projection.effective_ink_size(
        max(tool^.brush_size * 0.8, SHADOW_MIN_THICKNESS), state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_ring_shadow(
        state, encoder, tool^.fixed_center, tool^.fixed_radius, thickness)
    draw_encoded_ring_shadow(
        state, encoder, tool^.rolling_center, tool^.rolling_radius, thickness)
    height := (tool^.handle_start.z + tool^.handle_finish.z) * 0.5
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.handle_start,
        second = tool^.handle_finish,
        thickness = thickness,
        average_height = height,
    })
}

// draw_encoded_cycloid_shadow emits rail, ring, and handle shadows.
draw_encoded_cycloid_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Cycloid_Tool_Draw) {
    thickness := projection.effective_ink_size(
        max(tool^.brush_size * 0.8, SHADOW_MIN_THICKNESS),
        state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    rail_height := (tool^.baseline_start.z + tool^.baseline_finish.z) * 0.5
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.baseline_start,
        second = tool^.baseline_finish,
        thickness = thickness,
        average_height = rail_height,
    })
    draw_encoded_ring_shadow(
        state, encoder, tool^.rolling_center, tool^.rolling_radius, thickness)
    handle_height := (tool^.handle_start.z + tool^.handle_finish.z) * 0.5
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.handle_start,
        second = tool^.handle_finish,
        thickness = thickness,
        average_height = handle_height,
    })
}

// Cast shadows for every physical member of the parabola instrument.
draw_encoded_parabola_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Parabola_Tool_Draw) {
    thickness := projection.effective_ink_size(
        max(tool^.brush_size * 0.8, SHADOW_MIN_THICKNESS), state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.directrix_rail_start,
        second = tool^.directrix_rail_finish,
        thickness = thickness,
        average_height = tool^.directrix_contact.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.guide_start,
        second = tool^.guide_finish,
        thickness = thickness,
        average_height = tool^.vertex.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.directrix_contact,
        second = tool^.nib,
        thickness = thickness * 0.6,
        average_height = tool^.vertex.z,
    })
    top := tool^.nib + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.nib,
        second = top,
        thickness = thickness,
        average_height = (tool^.nib.z + top.z) * 0.5,
    })
    joints: [5]geometry.Vector3 = {
        tool^.directrix_contact, tool^.diamond_first,
        tool^.focus, tool^.diamond_second, tool^.directrix_contact,
    }
    for index in 0..<(len(joints) - 1) {
        draw_encoded_tool_shadow_line(state, encoder, {
            first = joints[index],
            second = joints[index + 1],
            thickness = thickness,
            average_height = (joints[index].z + joints[index + 1].z) * 0.5,
        })
    }
}

// Cast shadows for the hyperbola's fixed and moving rails and both carriages.
draw_encoded_hyperbola_shadow :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    tool: ^shapemodel.Shapes_Hyperbola_Tool_Draw) {
    thickness := projection.effective_ink_size(
        max(tool^.brush_size * 0.8, SHADOW_MIN_THICKNESS), state^.iso_scale,
        state^.ui_runtime.preferences.values.animation.scale_percent)
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.asymptote_first_start,
        second = tool^.asymptote_first_finish,
        thickness = thickness,
        average_height = tool^.center.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.asymptote_second_start,
        second = tool^.asymptote_second_finish,
        thickness = thickness,
        average_height = tool^.center.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.moving_rail_start,
        second = tool^.moving_rail_finish,
        thickness = thickness,
        average_height = tool^.center.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.tick_first_start,
        second = tool^.tick_first_finish,
        thickness = thickness,
        average_height = tool^.center.z,
    })
    draw_encoded_tool_shadow_line(state, encoder, {
        first = tool^.tick_second_start,
        second = tool^.tick_second_finish,
        thickness = thickness,
        average_height = tool^.center.z,
    })
    bases: [3]geometry.Vector3 = {
        tool^.center, tool^.carriage_positive, tool^.carriage_negative,
    }
    for base in bases {
        top := base + geometry.Vector3{0, 0, CONIC_MARKER_HEIGHT}
        draw_encoded_tool_shadow_line(state, encoder, {
            first = base,
            second = top,
            thickness = thickness,
            average_height = (base.z + top.z) * 0.5,
        })
    }
}

// draw_encoded_cached_tool_shadow_pass restores tool shadows in cache order.
draw_encoded_cached_tool_shadow_pass :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    cache := &state^.shape_world.draw_cache
    for index in 0..<cache^.item_count {
        switch &typed in &cache^.items[index] {
        case shapemodel.Shapes_Trochoid_Tool_Draw:
            draw_encoded_trochoid_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Cycloid_Tool_Draw:
            draw_encoded_cycloid_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Parabola_Tool_Draw:
            draw_encoded_parabola_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Hyperbola_Tool_Draw:
            draw_encoded_hyperbola_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Pen_Draw:
            draw_encoded_pen_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Compass_Draw:
            draw_encoded_compass_shadow(state, encoder, &typed)
        case shapemodel.Shapes_Label_Draw, shapemodel.Shapes_Point_Draw,
            shapemodel.Shapes_Line_Draw, shapemodel.Shapes_Circle_Draw,
            shapemodel.Shapes_Filled_Circle_Draw, shapemodel.Shapes_Curve_Draw,
            shapemodel.Shapes_Polygon_Draw:
        }
    }
}
