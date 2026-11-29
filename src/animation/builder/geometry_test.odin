package buildermodel

import coregeometry "../../core/geometry"
import testing "core:testing"
import math "core:math"

// Clamp one shared translation independently at every edge and corner.
@(test)
line_translation_clamps_delta_and_slides :: proc(t: ^testing.T) {
    line: Line_Geometry = {{0.25, 0.75, 0}, {0.75, 0.25, 0}}
    requests := [?]coregeometry.Vector3{
        {-2, 0.1, 0}, {2, -0.1, 0}, {0.1, -2, 0},
        {-0.1, 2, 0}, {2, 2, 0}, {-2, -2, 0},
    }
    expected := [?]coregeometry.Vector3{
        {-0.25, 0.1, 0}, {0.25, -0.1, 0}, {0.1, -0.25, 0},
        {-0.1, 0.25, 0}, {0.25, 0.25, 0}, {-0.25, -0.25, 0},
    }
    for request, index in requests {
        actual, ok := line_resolve_translation(line, request)
        testing.expect(t, ok)
        testing.expect_value(t, actual.first, line.first + expected[index])
        testing.expect_value(t, actual.second, line.second + expected[index])
    }
    _, nan_ok := line_resolve_translation(line, {math.nan_f32(), 0, 0})
    _, plane_ok := line_resolve_translation(line, {0, 0, 1})
    testing.expect(t, !nan_ok && !plane_ok)
}

// Preserve a valid minimum-length line when float rounding shortens a translation.
@(test)
line_translation_keeps_minimum_after_rounding :: proc(t: ^testing.T) {
    line: Line_Geometry = {{0.0012152016, 0.4, 0}, {0.026215201, 0.4, 0}}
    translated, ok := line_resolve_translation(line, {0.067023635, 0, 0})
    testing.expect(t, line_geometry_is_valid(line))
    testing.expect(t, ok && line_geometry_is_valid(translated))
    testing.expect(t, math.abs((translated.second.x - line.second.x) -
        (translated.first.x - line.first.x)) < 0.000001)
}

// Preserve a board-valid requested endpoint when its distance meets the minimum.
@(test)
line_geometry_preserves_long_creation_gesture :: proc(t: ^testing.T) {
    first: coregeometry.Vector3 = {0.2, 0.3, 0}
    second: coregeometry.Vector3 = {0.8, 0.7, 0}
    resolved, ok := line_resolve_creation(first, second)

    testing.expect(t, ok)
    testing.expect_value(t, resolved.first, first)
    testing.expect_value(t, resolved.second, second)
}

// Resolve an exact click to the documented positive-X minimum direction.
@(test)
line_geometry_exact_click_uses_positive_x :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.5, 0.5, 0}
    resolved, ok := line_resolve_creation(anchor, anchor)

    testing.expect(t, ok)
    testing.expect(t, line_geometry_is_valid(resolved))
    testing.expect(t, resolved.second.x > anchor.x)
    testing.expect_value(t, resolved.second.y, anchor.y)
}

// Extend short drags in their direction and preserve exact-or-long targets.
@(test)
line_geometry_enforces_minimum_around_threshold :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.5, 0.5, 0}
    below: coregeometry.Vector3 = {
        anchor.x + BUILDER_LINE_MIN_LENGTH - 0.001,
        anchor.y,
        0,
    }
    exact: coregeometry.Vector3 = {
        anchor.x + BUILDER_LINE_MIN_LENGTH,
        anchor.y,
        0,
    }
    above: coregeometry.Vector3 = {
        anchor.x + BUILDER_LINE_MIN_LENGTH + 0.001,
        anchor.y,
        0,
    }
    below_result, below_ok := line_resolve_creation(anchor, below)
    exact_result, exact_ok := line_resolve_creation(anchor, exact)
    above_result, above_ok := line_resolve_creation(anchor, above)

    testing.expect(t, below_ok && line_geometry_is_valid(below_result))
    testing.expect(t, below_result.second.x > below.x)
    testing.expect(t, exact_ok && line_geometry_is_valid(exact_result))
    testing.expect(t, above_ok && line_geometry_is_valid(above_result))
    testing.expect_value(t, above_result.second, above)
}

// Extend a short nonzero gesture without changing its requested direction.
@(test)
line_geometry_extends_short_gesture_directionally :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.4, 0.4, 0}
    requested: coregeometry.Vector3 = {0.41, 0.41, 0}
    resolved, ok := line_resolve_creation(anchor, requested)

    testing.expect(t, ok)
    testing.expect(t, line_geometry_is_valid(resolved))
    testing.expect(t, resolved.second.x > requested.x)
    testing.expect(t, resolved.second.y > requested.y)
}

// Reverse a short gesture when its requested extension exits the board.
@(test)
line_geometry_reverses_at_board_edge :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.01, 0.5, 0}
    requested: coregeometry.Vector3 = {0, 0.5, 0}
    resolved, ok := line_resolve_creation(anchor, requested)

    testing.expect(t, ok)
    testing.expect(t, line_geometry_is_valid(resolved))
    testing.expect(t, resolved.second.x > anchor.x)
}

// Choose the closest feasible edge direction with the stable corner fallback.
@(test)
line_geometry_uses_nearest_feasible_corner_direction :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.01, 0.99, 0}
    requested: coregeometry.Vector3 = {0.02, 1, 0}
    resolved, ok := line_resolve_creation(anchor, requested)

    testing.expect(t, ok)
    testing.expect(t, line_geometry_is_valid(resolved))
    testing.expect_value(t, resolved.second.y, f32(1))
    testing.expect(t, resolved.second.x > anchor.x)
}

// Clamp a near-coincident resize along the endpoint's last valid side.
@(test)
line_geometry_resize_coincidence_keeps_last_side :: proc(t: ^testing.T) {
    line: Line_Geometry = {
        first = {0.4, 0.5, 0},
        second = {0.5, 0.5, 0},
    }
    resolved, ok := line_resolve_endpoint_move(line, .Second, line.first)

    testing.expect(t, ok)
    testing.expect_value(t, resolved.first, line.first)
    testing.expect(t, resolved.second.x > line.first.x)
    testing.expect(t, line_geometry_is_valid(resolved))
}

// Clamp undersized resize requests while retaining valid boundary targets.
@(test)
line_geometry_resize_enforces_minimum_around_threshold :: proc(t: ^testing.T) {
    line: Line_Geometry = {
        first = {0.4, 0.5, 0},
        second = {0.5, 0.5, 0},
    }
    below: coregeometry.Vector3 = {
        line.first.x + BUILDER_LINE_MIN_LENGTH - 0.001,
        line.first.y,
        0,
    }
    exact: coregeometry.Vector3 = {
        line.first.x + BUILDER_LINE_MIN_LENGTH,
        line.first.y,
        0,
    }
    above: coregeometry.Vector3 = {
        line.first.x + BUILDER_LINE_MIN_LENGTH + 0.001,
        line.first.y,
        0,
    }
    below_result, below_ok := line_resolve_endpoint_move(line, .Second, below)
    exact_result, exact_ok := line_resolve_endpoint_move(line, .Second, exact)
    above_result, above_ok := line_resolve_endpoint_move(line, .Second, above)

    testing.expect(t, below_ok && line_geometry_is_valid(below_result))
    testing.expect(t, line_distance_xy(below_result.first, below_result.second) >=
        BUILDER_LINE_MIN_LENGTH)
    testing.expect(t, exact_ok && line_geometry_is_valid(exact_result))
    testing.expect(t, above_ok && line_geometry_is_valid(above_result))
    testing.expect_value(t, above_result.second, above)
}

// Allow an endpoint to cross to the other side when the requested distance is valid.
@(test)
line_geometry_resize_allows_reversal :: proc(t: ^testing.T) {
    line: Line_Geometry = {
        first = {0.4, 0.5, 0},
        second = {0.5, 0.5, 0},
    }
    requested: coregeometry.Vector3 = {0.35, 0.5, 0}
    resolved, ok := line_resolve_endpoint_move(line, .Second, requested)

    testing.expect(t, ok)
    testing.expect_value(t, resolved.first, line.first)
    testing.expect_value(t, resolved.second, requested)
}

// Clamp the first endpoint while preserving its fixed second endpoint.
@(test)
line_geometry_first_endpoint_clamps_minimum_and_corner_resize :: proc(
    t: ^testing.T) {
    line: Line_Geometry = {
        first = {0.4, 0.5, 0},
        second = {0.6, 0.5, 0},
    }
    fixed := line.second
    below: coregeometry.Vector3 = {
        fixed.x - BUILDER_LINE_MIN_LENGTH + 0.001,
        fixed.y,
        0,
    }
    exact: coregeometry.Vector3 = {
        fixed.x - BUILDER_LINE_MIN_LENGTH,
        fixed.y,
        0,
    }
    above: coregeometry.Vector3 = {
        fixed.x - BUILDER_LINE_MIN_LENGTH - 0.001,
        fixed.y,
        0,
    }
    below_result, below_ok := line_resolve_endpoint_move(line, .First, below)
    exact_result, exact_ok := line_resolve_endpoint_move(line, .First, exact)
    above_result, above_ok := line_resolve_endpoint_move(line, .First, above)
    testing.expect(t, below_ok && line_geometry_is_valid(below_result))
    testing.expect(t, line_distance_xy(below_result.first, fixed) >=
        BUILDER_LINE_MIN_LENGTH)
    testing.expect(t, exact_ok && line_geometry_is_valid(exact_result))
    testing.expect(t, above_ok && line_geometry_is_valid(above_result))
    testing.expect_value(t, above_result.first, above)
    testing.expect_value(t, above_result.second, fixed)

    corner_line: Line_Geometry = {
        first = {0.15, 0.02, 0},
        second = {0.02, 0.02, 0},
    }
    corner_result, corner_ok := line_resolve_endpoint_move(
        corner_line, .First, corner_line.second)
    testing.expect(t, corner_ok && line_geometry_is_valid(corner_result))
    testing.expect_value(t, corner_result.second, corner_line.second)
}

// Reject non-finite, out-of-board, and nonzero-plane endpoints explicitly.
@(test)
line_geometry_rejects_invalid_endpoints :: proc(t: ^testing.T) {
    anchor: coregeometry.Vector3 = {0.2, 0.3, 0}
    _, nan_ok := line_resolve_creation(
        anchor, {math.nan_f32(), 0.3, 0})
    _, bounds_ok := line_resolve_creation(anchor, {1.1, 0.3, 0})
    _, plane_ok := line_resolve_creation(anchor, {0.3, 0.3, 1})

    testing.expect(t, !nan_ok)
    testing.expect(t, !bounds_ok)
    testing.expect(t, !plane_ok)
}
