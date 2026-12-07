package shapes

import shapemodel "model"
import curve "curve"

import "core:math"
import "core:testing"

import test_helpers "../test_helpers"

// Mark one constructed entity visible in the canonical render-style set.
world_render_test_show :: proc(
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    style, found := shapemodel.shape_component_get_mut(
        &world.render_styles, &world.registry, entity)
    assert(found)
    style.visible = true
}

// Resolve one mutable transform used by render interpolation tests.
world_render_test_transform :: proc(
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) -> ^shapemodel.Shape_Transform {
    transform, found := shapemodel.shape_component_get_mut(
        &world.transforms, &world.registry, entity)
    assert(found)
    return transform
}

// Verify dense transform snapshots feed packet interpolation without topology scans.
@(test)
world_render_snapshots_dense_transforms_for_interpolation :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    point, status := world_create_point(world, {2, 0, 0}, {})
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, point.entity)
    shape_world_update_previous_values(world)
    world_render_test_transform(world, point.entity).position = {6, 0, 0}

    build_shape_world_draw_cache(world, 0.25)

    testing.expect_value(t, world.draw_cache.item_count, 1)
    item := world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Point_Draw:
        test_helpers.expect_vec3_close(t, typed.point1, {3, 0, 0},
            "world point should interpolate previous and current transforms")
    case:
        testing.expect(t, false, "expected point draw item")
    }
}

// Verify empty reservations reveal only the first draw increment at every render alpha.
@(test)
world_render_empty_arcs_reveal_without_completed_sweep_history :: proc(t: ^testing.T) {
    kinds: [2]shapemodel.Shape_Geometry_Kind = {.Arc, .Filled_Arc}
    for kind in kinds {
        for sweep in ([2]f32{0.05, -0.05}) {
            world := new(shapemodel.Shape_World, context.allocator)
            defer free(world, context.allocator)
            handle, status := world_create_arc_kind(world, {
                center = {0.5, 0.5, 0},
                radius = 0.25,
                start_theta = 0.75,
            }, kind)
            testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
            shape_world_update_previous_values(world)
            arc, found := shapemodel.shape_component_get_mut(
                &world.arcs, &world.registry, handle.shape)
            testing.expect(t, found)
            testing.expect_value(t, arc.previous_sweep_theta, f32(0))
            arc.sweep_theta = sweep
            world_render_test_show(world, handle.shape)
            for alpha in ([5]f32{0, 0.25, 0.5, 0.75, 1}) {
                build_shape_world_draw_cache(world, alpha)
                testing.expect_value(t, world.draw_cache.item_count, 1)
                item := world.draw_cache.items[0]
                #partial switch typed in item {
                case Shapes_Circle_Draw:
                    testing.expect_value(t, typed.sweep_theta, sweep * alpha)
                case Shapes_Filled_Circle_Draw:
                    testing.expect_value(t, typed.sweep_theta, sweep * alpha)
                case:
                    testing.expect(t, false, "expected outlined or filled arc draw item")
                }
            }
        }
    }
}

// Verify fixed-arity geometry resolves direct entities into the existing draw union.
@(test)
world_render_builds_direct_line_and_arc_items :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    line, line_status := world_create_line(
        world, {0, 0, 0}, {2, 0, 0}, {})
    arc, arc_status := world_create_arc(world, {
        center = {4, 0, 0},
        radius = 2,
        start_theta = 0,
        sweep_theta = 1,
        style = Shape_Style{},
    })
    testing.expect_value(t, line_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, arc_status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, line.shape)
    world_render_test_show(world, arc.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 2)
    line_found := false
    arc_found := false
    for item in world.draw_cache.items[:world.draw_cache.item_count] {
        #partial switch typed in item {
        case Shapes_Line_Draw:
            line_found = typed.point1 == {} && typed.point2 == {2, 0, 0}
        case Shapes_Circle_Draw:
            arc_found = typed.center == {4, 0, 0}
        case:
        }
    }
    testing.expect(t, line_found)
    testing.expect(t, arc_found)
}

// Verify both rolling modes interpolate the first frontier from an undrawn domain.
@(test)
world_render_trochoids_begin_at_the_reserved_start_parameter :: proc(t: ^testing.T) {
    modes: [2]shapemodel.Shape_Trochoid_Mode = {.External, .Internal}
    for mode in modes {
        for finish in ([2]f32{-1, 3}) {
            world := new(shapemodel.Shape_World, context.allocator)
            defer free(world, context.allocator)
            handle, status := world_create_trochoid(world, {
                mode = mode,
                fixed_radius = 0.1,
                rolling_radius = 0.05,
                tracer_distance = 0.02,
                parameter_start = 1,
                parameter_finish = finish,
                draw_parameter = 1,
            })
            testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
            shape_world_update_previous_values(world)
            value, found := shapemodel.shape_component_get_mut(
                &world.trochoids, &world.registry, handle.shape)
            testing.expect(t, found)
            increment := (finish - 1) * 0.01
            value.draw_parameter = 1 + increment
            for alpha in ([5]f32{0, 0.25, 0.5, 0.75, 1}) {
                lerped, valid := world_lerped_trochoid(world, handle.shape, alpha)
                testing.expect(t, valid)
                testing.expect(t, math.abs(
                    lerped.value.draw_parameter - (1 + increment * alpha)) < 0.000001)
            }
        }
    }
}

// Verify a revealed trochoid compiles once into the dedicated curve vertex pool.
@(test)
world_render_builds_trochoid_curve_packet :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    trochoid, status := world_create_trochoid(world, {
        center = {1, 2, 0},
        mode = .External,
        fixed_radius = 0.2,
        rolling_radius = 0.2,
        tracer_distance = 0.2,
        parameter_start = 0,
        parameter_finish = 6.28,
        draw_parameter = 3.14,
        style = {},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, trochoid.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 1)
    testing.expect(t, world.draw_cache.curve_vertex_count > 1)
    item := world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Curve_Draw:
        testing.expect_value(t, typed.first_vertex, 0)
        testing.expect_value(t, typed.vertex_count, world.draw_cache.curve_vertex_count)
        testing.expect_value(t, typed.topology, shapemodel.Curve_Topology.Open)
        kinds := world.draw_cache.curve_vertex_kinds[
            typed.first_vertex:typed.first_vertex + typed.vertex_count]
        testing.expect_value(t, kinds[0], shapemodel.Curve_Point_Kind.Cusp)
    case:
        testing.expect(t, false, "expected curve draw item")
    }
}

// Verify shared curve publication preserves prior storage on invalid or full output.
@(test)
world_render_curve_publication_is_transactional :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    results := [?]curve.Curve_Explication_Result{
        {
            vertex_count = 1,
            status = .Complete,
            topology = .Open,
        },
        {
            vertex_count = 2,
            status = .Invalid_Input,
            topology = .Open,
        },
        {
            vertex_count = 2,
            status = .Complete,
            topology = .Closed,
        },
        {
            vertex_count = 2,
            status = .Capacity_Limited,
            topology = .Open,
        },
    }
    full_cases := [?]bool{false, true}
    for result in results {
        for full in full_cases {
            world.draw_cache.curve_vertex_count = 2
            previous_items := 3
            if full {
                previous_items = len(world.draw_cache.items)
            }
            world.draw_cache.item_count = previous_items
            first, reserved := draw_cache_reserve_curve_vertices_storage(
                &world.draw_cache, 4)
            testing.expect(t, reserved)
            world_cache_commit_curve(world, {}, first, 4, result)
            accepted := !full && result.vertex_count >= 2 &&
                result.status != .Invalid_Input
            expected_vertices := 2
            expected_items := previous_items
            if accepted {
                expected_vertices += result.vertex_count
                expected_items += 1
            }
            testing.expect_value(t,
                world.draw_cache.curve_vertex_count, expected_vertices)
            testing.expect_value(t, world.draw_cache.item_count, expected_items)
        }
    }
}

// Verify curve storage rollback leaves one aligned frontier for points and kinds.
@(test)
world_render_curve_storage_rollback_preserves_alignment :: proc(t: ^testing.T) {
    cache: shapemodel.Shapes_Draw_Cache
    first, reserved := draw_cache_reserve_curve_vertices_storage(&cache, 4)
    testing.expect(t, reserved)
    cache.curve_vertices[first] = {1, 2, 3}
    cache.curve_vertex_kinds[first] = .Cusp
    draw_cache_finalize_curve_vertices_storage(&cache, first, 4, 1)
    testing.expect_value(t, cache.curve_vertex_count, 1)

    draw_cache_rollback_curve_vertices_storage(&cache, first, 1)
    testing.expect_value(t, cache.curve_vertex_count, 0)
}

// Verify the guide packet derives its rolling center and inward orientation handle.
@(test)
world_render_builds_trochoid_tool_packet :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    tool, status := world_create_trochoid_tool(world, {
        center = {1, 2, 0},
        mode = .External,
        fixed_radius = 2,
        rolling_radius = 1,
        style = Shape_Style{},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, tool.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect(t, world.draw_cache.draw_trochoid_tool)
    draw := world.draw_cache.trochoid_tool
    test_helpers.expect_vec3_close(t, draw.fixed_center, {1, 2, 0},
        "guide fixed center should follow its host transform")
    test_helpers.expect_vec3_close(t, draw.rolling_center, {4, 2, 0},
        "external rolling center should use the summed radii")
    test_helpers.expect_vec3_close(t, draw.handle_start, {3, 2, 0},
        "orientation handle should begin on the contact-facing rolling rim")
    test_helpers.expect_vec3_close(t, draw.handle_finish, {3.3, 2, 0},
        "orientation handle should extend inward from the rolling rim")
}

// Verify filled arcs and direct-reference tools publish existing draw variants and flags.
@(test)
world_render_builds_filled_arc_pen_and_compass_items :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    filled, filled_status := world_create_filled_arc(world, {
        center = {0, 0, 0},
        radius = 1,
        start_theta = 0,
        sweep_theta = 1,
        style = {},
    })
    pen, pen_status := world_create_pen(world, {
        joint1 = {2, 0, 0},
        joint2 = {3, 0, 0},
        length = 1,
        style = {},
    })
    compass, compass_status := world_create_compass(world, {
        joint1 = {4, 0, 0},
        pivot = {5, 0, 0},
        joint2 = {6, 0, 0},
        limb_length = 1,
        style = {},
    })
    testing.expect_value(t, filled_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, pen_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, compass_status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, filled.shape)
    world_render_test_show(world, pen.shape)
    world_render_test_show(world, compass.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 3)
    testing.expect(t, world.draw_cache.draw_pen)
    testing.expect(t, world.draw_cache.draw_compass)
    testing.expect_value(t, world.draw_cache.pen.joint1, {2, 0, 0})
    testing.expect_value(t, world.draw_cache.compass.pivot, {5, 0, 0})
    filled_found := false
    for item in world.draw_cache.items[:world.draw_cache.item_count] {
        #partial switch typed in item {
        case Shapes_Filled_Circle_Draw:
            filled_found = typed.center == {}
        case:
        }
    }
    testing.expect(t, filled_found)
}

// Verify ordered world polygon references feed shared packet triangulation storage.
@(test)
world_render_triangulates_ordered_polygon_references :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    positions: [4]Vector3 = {{0, 0, 0}, {2, 0, 0}, {2, 2, 0}, {0, 2, 0}}
    square, status := world_create_square(world, positions, Shape_Style{})
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, square.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 1)
    testing.expect_value(t, world.draw_cache.polygon_vertex_count, 4)
    testing.expect_value(t, world.draw_cache.polygon_triangle_count, 2)
    for position, index in positions {
        testing.expect_value(t, world.draw_cache.polygon_vertices[index], position)
    }
}

// Verify Lens and Lune analytic boundaries compile into triangulated polygon packets.
@(test)
world_render_triangulates_circle_regions :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    input: Circle_Region_Input = {
        first_center = {0, 0, 0},
        second_center = {1, 0, 0},
        first_radius = 1,
        second_radius = 1,
    }
    lens, lens_status := world_create_lens(world, input)
    lune, lune_status := world_create_lune(world, input)
    testing.expect_value(t, lens_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, lune_status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, lens.shape)
    world_render_test_show(world, lune.shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 2)
    testing.expect_value(t, world.draw_cache.polygon_vertex_count,
        CIRCLE_REGION_VERTEX_COUNT * 2)
    testing.expect(t, world.draw_cache.polygon_triangle_count > 0)
    lens_found := false
    lune_found := false
    for item in world.draw_cache.items[:world.draw_cache.item_count] {
        #partial switch typed in item {
        case Shapes_Polygon_Draw:
            lens_found = lens_found || typed.kind == .Lens
            lune_found = lune_found || typed.kind == .Lune
        case:
        }
    }
    testing.expect(t, lens_found && lune_found)
}

// Verify Unicode label metadata resolves immutable source while the packet is live.
@(test)
world_render_resolves_unicode_label_source_metadata :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    label, status := world_create_label(world, {
        source = "∠A′",
        mime = .Text_Plain,
        position = {1, 2, 0},
        style = Shape_Style{},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, label.entity)

    build_shape_world_draw_cache(world, 1)

    item := world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Label_Draw:
        source, found := shape_world_draw_label_source(world, typed)
        testing.expect(t, found)
        testing.expect_value(t, source, "∠A′")
        testing.expect_value(t, typed.mime, shapemodel.Shape_Text_Mime.Text_Plain)
        testing.expect_value(t, typed.source_revision, u32(1))
    case:
        testing.expect(t, false, "expected label draw item")
    }
}

// Verify world packet sorting retains the existing representative-depth strategy.
@(test)
world_render_sorts_nonflat_items_by_visual_depth :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    lower, _ := world_create_point(world, {0, 0, 2}, {})
    higher, _ := world_create_point(world, {4, 0, 1}, {})
    world_render_test_show(world, lower.entity)
    world_render_test_show(world, higher.entity)

    build_shape_world_draw_cache(world, 1)

    first := world.draw_cache.items[0]
    #partial switch typed in first {
    case Shapes_Point_Draw:
        testing.expect_value(t, typed.source_index, int(higher.entity.slot) - 1)
    case:
        testing.expect(t, false, "expected sorted point draw item")
    }
}

// A copied camera basis changes representative ordering for spatial items.
@(test)
world_render_sort_uses_view_forward_for_spatial_items :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    first, _ := world_create_point(world, {1.8, 0, 1}, {})
    second, _ := world_create_point(world, {0, 0, 0}, {})
    world_render_test_show(world, first.entity)
    world_render_test_show(world, second.entity)

    build_shape_world_draw_cache(world, 1, {-0.57735027, -0.57735027, 0.57735027})
    item := world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Point_Draw:
        testing.expect_value(t, typed.source_index, int(first.entity.slot)-1)
    case:
        testing.expect(t, false, "expected isometric spatial ordering")
    }

    build_shape_world_draw_cache(world, 1, {0, 0, 1})
    item = world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Point_Draw:
        testing.expect_value(t, typed.source_index, int(second.entity.slot)-1)
    case:
        testing.expect(t, false, "expected top-view spatial ordering")
    }
}

// Two flat items preserve their authored order under a different camera basis.
@(test)
world_render_sort_preserves_authored_flat_order :: proc(t: ^testing.T) {
    flat_world := new(shapemodel.Shape_World, context.allocator)
    defer free(flat_world, context.allocator)
    flat_first, _ := world_create_point(flat_world, {0.8, 0.8, 0}, {})
    flat_second, _ := world_create_point(flat_world, {0.1, 0.1, 0}, {})
    world_render_test_show(flat_world, flat_first.entity)
    world_render_test_show(flat_world, flat_second.entity)
    build_shape_world_draw_cache(flat_world, 1, {0, 0, 1})
    item := flat_world.draw_cache.items[0]
    #partial switch typed in item {
    case Shapes_Point_Draw:
        testing.expect_value(t, typed.source_index, int(flat_first.entity.slot)-1)
    case:
        testing.expect(t, false, "expected authored order for flat points")
    }
}

// Verify canonical suffix rewind invalidates all packet-owned derived state first.
@(test)
world_render_packet_does_not_survive_animation_rewind :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    testing.expect_value(t, shapemodel.shape_world_freeze_baseline(
        world), shapemodel.Shape_World_Status.Ok)
    label, status := world_create_label(world, {
        source = "α",
        mime = .Text_Plain,
        style = Shape_Style{},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, label.entity)
    build_shape_world_draw_cache(world, 1)
    testing.expect_value(t, world.draw_cache.item_count, 1)
    testing.expect_value(t, world.draw_cache.label_byte_count, u16(0))

    testing.expect_value(t, shapemodel.shape_world_rewind_animation(
        world), shapemodel.Shape_World_Status.Ok)

    testing.expect_value(t, world.draw_cache.item_count, 0)
    testing.expect_value(t, world.draw_cache.label_byte_count, u16(0))
    testing.expect_value(t, world.draw_cache.polygon_vertex_count, 0)
}

// Verify the interpolated parabola nib and curve frontier remain analytically coincident.
@(test)
world_render_interpolates_parabola_frontier_and_tool_together :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    start: Vector3 = {0.37, 0.5, 0}
    parabola, parabola_status := world_create_parabola(world, {
        vertex = start,
        focal_distance = 0.075,
        parameter_start = -1.6,
        parameter_finish = 1.6,
        draw_parameter = -0.5,
        style = Shape_Style{},
    })
    tool, tool_status := world_create_parabola_tool(world, {
        vertex = start,
        focal_distance = 0.075,
        link_length = 0.16,
        parameter_start = -1.6,
        parameter_finish = 1.6,
        parameter = -0.5,
        style = Shape_Style{},
    })
    testing.expect_value(t, parabola_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, tool_status, shapemodel.Shape_World_Status.Ok)
    world_render_test_transform(world, parabola).position = {0.4, 0.55, 0}
    world_render_test_transform(world, tool).position = {0.4, 0.55, 0}
    parabola_value, parabola_found := shapemodel.shape_component_get_mut(
        &world.parabolas, &world.registry, parabola)
    tool_value, tool_found := shapemodel.shape_component_get_mut(
        &world.parabola_tools, &world.registry, tool)
    testing.expect(t, parabola_found && tool_found)
    parabola_value.draw_parameter = 0.9
    tool_value.parameter = 0.9

    curve_sample, curve_found := world_lerped_parabola(world, parabola, 0.4)
    tool_sample, tool_sample_found := world_lerped_parabola_tool(world, tool, 0.4)
    testing.expect(t, curve_found && tool_sample_found)
    point := curve.parabola_point(
        curve_sample.vertex, curve_sample.value, curve_sample.value.draw_parameter)
    pose := curve.parabola_tool_pose(tool_sample.vertex, tool_sample.value)
    test_helpers.expect_vec3_close(t, pose.vertex, point,
        "interpolated tool nib should match the interpolated curve frontier")
}

// Verify one hyperbola host produces two disconnected packets with one identity.
@(test)
world_render_keeps_hyperbola_branch_packets_separate :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    shape, status := world_create_hyperbola(world, {
        center = {0.5, 0.5, 0},
        semimajor = 0.12,
        semiminor = 0.1,
        parameter_start = -1.35,
        parameter_finish = 1.35,
        draw_parameter = 1.35,
        style = Shape_Style{},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, world.registry.entity_count, u32(1))
    testing.expect_value(t, world.transforms.count, u16(1))
    testing.expect_value(t, world.hyperbolas.count, u16(1))
    testing.expect_value(t, world.geometries.count, u16(1))
    testing.expect_value(t, world.render_styles.count, u16(1))
    world_render_test_show(world, shape)

    build_shape_world_draw_cache(world, 1)

    testing.expect_value(t, world.draw_cache.item_count, 2)
    world_render_test_assert_separate_branches(t, &world.draw_cache)
}

// Verify one-sided ink needs one slot while retaining the same shared host pose.
@(test)
world_render_hyperbola_selection_uses_one_packet :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    entity, status := world_create_hyperbola(world, {
        semimajor = 0.12,
        semiminor = 0.1,
        parameter_start = -1.35,
        parameter_finish = 1.35,
        draw_parameter = 0.4,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    value, found := shapemodel.shape_component_get_mut(
        &world.hyperbolas, &world.registry, entity)
    testing.expect(t, found)
    source: World_Draw_Source = {
        entity = entity,
    }
    selections := [?]shapemodel.Hyperbola_Branches{.Positive, .Negative}
    for selection in selections {
        value.branches = selection
        world.draw_cache.item_count = len(world.draw_cache.items) - 1
        world.draw_cache.curve_vertex_count =
            len(world.draw_cache.curve_vertices) - curve.CONIC_MAX_VERTICES
        first := world.draw_cache.curve_vertex_count
        world_cache_push_hyperbola(world, source, 1)
        testing.expect_value(t, world.draw_cache.item_count, len(world.draw_cache.items))
        testing.expect(t, world.draw_cache.curve_vertex_count > first)
        first_point := world.draw_cache.curve_vertices[first]
        testing.expect_value(t, first_point.x > 0, selection == .Positive)
    }
}

// Check partial reverse-domain ink uses the selected local sign after rotation.
@(test)
world_render_hyperbola_selected_rotated_reverse_frontier :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    center: Vector3 = {0.4, 0.6, 0.2}
    selections := [?]shapemodel.Hyperbola_Branches{.Positive, .Negative}
    for selection in selections {
        entity, status := world_create_hyperbola(world, {
            center = center,
            branches = selection,
            semimajor = 0.12,
            semiminor = 0.1,
            rotation = 0.8,
            parameter_start = 1.25,
            parameter_finish = -0.75,
            draw_parameter = 0.25,
        })
        testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
        value, found := shapemodel.shape_component_get(
            &world.hyperbolas, &world.registry, entity)
        testing.expect(t, found)
        world.draw_cache.item_count = 0
        world.draw_cache.curve_vertex_count = 0
        source: World_Draw_Source = {
            entity = entity,
        }
        world_cache_push_hyperbola(world, source, 0.5)
        testing.expect_value(t, world.draw_cache.item_count, 1)
        branch: i32 = 1
        if selection == .Negative {
            branch = -1
        }
        count := world.draw_cache.curve_vertex_count
        testing.expect(t, count > 1)
        test_helpers.expect_vec3_close(t, world.draw_cache.curve_vertices[0],
            curve.hyperbola_point(center, value^, 1.25, branch),
            "reverse-domain ink must start at the selected analytic endpoint")
        test_helpers.expect_vec3_close(t, world.draw_cache.curve_vertices[count - 1],
            curve.hyperbola_point(center, value^, 0.25, branch),
            "partial ink must end exactly at the selected rotated frontier")
        world.draw_cache.item_count = 0
        world.draw_cache.curve_vertex_count = len(world.draw_cache.curve_vertices)
        world_cache_push_hyperbola(world, source, 1)
        testing.expect_value(t, world.draw_cache.item_count, 0)
        testing.expect_value(t, world.draw_cache.curve_vertex_count,
            len(world.draw_cache.curve_vertices))
    }
}

// Verify a failed second branch reservation rolls back both packets and vertices.
@(test)
world_render_hyperbola_capacity_failure_keeps_prior_packets :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    entity, status := world_create_hyperbola(world, {
        semimajor = 0.12,
        semiminor = 0.1,
        parameter_start = -1.35,
        parameter_finish = 1.35,
        draw_parameter = 1.35,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    source: World_Draw_Source = {
        entity = entity,
    }
    world.draw_cache.item_count = len(world.draw_cache.items) - 1
    sentinel := world.draw_cache.items[0]
    world_cache_push_hyperbola(world, source, 1)
    testing.expect_value(t, world.draw_cache.item_count, len(world.draw_cache.items) - 1)
    testing.expect_value(t, world.draw_cache.curve_vertex_count, 0)
    testing.expect_value(t, world.draw_cache.items[0], sentinel)
    world.draw_cache.item_count = 1
    world.draw_cache.curve_vertex_count =
        len(world.draw_cache.curve_vertices) - curve.CONIC_MAX_VERTICES
    first_vertex := world.draw_cache.curve_vertex_count
    world.draw_cache.curve_vertices[0] = {3, 4, 5}
    world_cache_push_hyperbola(world, source, 1)
    testing.expect_value(t, world.draw_cache.item_count, 1)
    testing.expect_value(t, world.draw_cache.curve_vertex_count, first_vertex)
    testing.expect_value(t, world.draw_cache.items[0], sentinel)
    test_helpers.expect_vec3_close(t, world.draw_cache.curve_vertices[0], {3, 4, 5},
        "failed preparation must preserve prior vertex spans")
}

// Verify both branch frontiers use the same interpolated center and geometry.
@(test)
world_render_hyperbola_interpolates_one_shared_pose :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    entity, status := world_create_hyperbola(world, {
        center = {0.3, 0.4, 0},
        semimajor = 0.12,
        semiminor = 0.1,
        parameter_start = -1,
        parameter_finish = 1,
        draw_parameter = -0.5,
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, entity)
    shape_world_update_previous_values(world)
    world_render_test_transform(world, entity).position = {0.5, 0.6, 0.2}
    value, found := shapemodel.shape_component_get_mut(
        &world.hyperbolas, &world.registry, entity)
    testing.expect(t, found)
    value.rotation = 0.8
    value.draw_parameter = 0.5
    build_shape_world_draw_cache(world, 0.5)
    testing.expect_value(t, world.draw_cache.item_count, 2)
    expected: shapemodel.Shape_Hyperbola = {
        semimajor = 0.12,
        semiminor = 0.1,
        rotation = 0.4,
    }
    for item, index in world.draw_cache.items[:world.draw_cache.item_count] {
        #partial switch draw in item {
        case Shapes_Curve_Draw:
            branch: i32 = 1
            if index == 1 {
                branch = -1
            }
            last := draw.first_vertex + draw.vertex_count - 1
            test_helpers.expect_vec3_close(t, world.draw_cache.curve_vertices[last],
                curve.hyperbola_point({0.4, 0.5, 0.1}, expected, 0, branch),
                "both strokes must use the same interpolated host and frontier")
        case:
            testing.expect(t, false, "expected an open curve packet")
        }
    }
}

// Assert each cached hyperbola packet stays on one side and both sides are represented.
world_render_test_assert_separate_branches :: proc(
    t: ^testing.T, cache: ^shapemodel.Shapes_Draw_Cache) {
    packet_count := 0
    positive_packets := 0
    negative_packets := 0
    for item in cache.items[:cache.item_count] {
        #partial switch draw in item {
        case Shapes_Curve_Draw:
            packet_count += 1
            testing.expect_value(t, draw.source_index, 0)
            testing.expect_value(t, draw.topology, shapemodel.Curve_Topology.Open)
            first := cache.curve_vertices[draw.first_vertex]
            sign := f32(-1)
            if first.x > 0.5 {
                sign = 1
                positive_packets += 1
            } else {
                negative_packets += 1
            }
            for point in cache.curve_vertices[
                draw.first_vertex:draw.first_vertex + draw.vertex_count] {
                testing.expectf(t, sign * (point.x - 0.5) > 0,
                    "each branch packet should remain on its own side of center")
            }
        case:
            testing.expect(t, false, "expected separate curve draw packets")
        }
    }
    testing.expect_value(t, packet_count, 2)
    testing.expect_value(t, positive_packets, 1)
    testing.expect_value(t, negative_packets, 1)
}

// Verify the parabola slot extends the diamond diagonal rather than the directrix contact.
@(test)
world_render_parabola_guide_contains_analytic_nib :: proc(t: ^testing.T) {
    world := new(shapemodel.Shape_World, context.allocator)
    defer free(world, context.allocator)
    tool, status := world_create_parabola_tool(world, {
        vertex = {0.37, 0.5, 0},
        focal_distance = 0.075,
        link_length = 0.16,
        rotation = 0.3,
        parameter_start = -1.6,
        parameter_finish = 1.6,
        parameter = 1.2,
        style = {},
    })
    testing.expect_value(t, status, shapemodel.Shape_World_Status.Ok)
    world_render_test_show(world, tool)
    build_shape_world_draw_cache(world, 1)
    draw := world.draw_cache.parabola_tool
    guide_start := draw.guide_start
    guide_finish := draw.guide_finish
    diagonal_center := (draw.diamond_first + draw.diamond_second) * 0.5
    test_helpers.expect_vec3_close(t, (guide_start + guide_finish) * 0.5,
        diagonal_center, "guide should be centered on the diamond diagonal")
    axis := guide_finish - guide_start
    delta := draw.nib - guide_start
    testing.expectf(t, math.abs(axis.x * delta.y - axis.y * delta.x) < 1e-5,
        "analytic nib must lie on the extended diamond diagonal")
}
