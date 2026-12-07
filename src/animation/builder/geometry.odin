package buildermodel

import coregeometry "../../core/geometry"
import math "core:math"

Circle_Geometry :: struct {
    center: coregeometry.Vector3,
    radius: f32,
}

Line_Geometry :: struct {
    first: coregeometry.Vector3,
    second: coregeometry.Vector3,
}

Line_Candidate_Selection :: struct {
    geometry: Line_Geometry,
    direction_dot: f32,
    found: bool,
}

// Resolve a placement to a positive in-board circle, clamping its radius.
circle_resolve_creation :: proc(
    center, requested_point: coregeometry.Vector3) -> (Circle_Geometry, bool) {
    if !circle_point_is_in_board(center) ||
        !circle_point_is_in_board(requested_point) {
        return {}, false
    }
    maximum := circle_max_radius(center)
    if maximum < BUILDER_CIRCLE_MIN_RADIUS {
        return {}, false
    }
    radius := clamp(
        circle_distance_xy(center, requested_point),
        BUILDER_CIRCLE_MIN_RADIUS, maximum)
    result: Circle_Geometry = {
        center = center,
        radius = radius,
    }
    return result, circle_geometry_is_valid(result)
}

// Resolve one radius edit without changing the fixed center.
circle_resolve_radius :: proc(
    circle: Circle_Geometry, requested_radius: f32) -> (Circle_Geometry, bool) {
    if !circle_geometry_is_valid(circle) ||
        !circle_scalar_is_finite(requested_radius) {
        return {}, false
    }
    result := circle
    result.radius = clamp(
        requested_radius, BUILDER_CIRCLE_MIN_RADIUS,
        circle_max_radius(circle.center))
    return result, circle_geometry_is_valid(result)
}

// Translate a circle within its radius-dependent feasible center rectangle.
circle_resolve_translation :: proc(
    circle: Circle_Geometry,
    requested_center: coregeometry.Vector3) -> (Circle_Geometry, bool) {
    if !circle_geometry_is_valid(circle) ||
        !circle_vector_is_finite(requested_center) || requested_center.z != 0 {
        return {}, false
    }
    result := circle
    result.center = {
        clamp(requested_center.x, circle.radius, 1 - circle.radius),
        clamp(requested_center.y, circle.radius, 1 - circle.radius),
        0,
    }
    if !circle_geometry_is_valid(result) {
        result = circle_translation_repair_rounding(result)
    }
    return result, circle_geometry_is_valid(result)
}

// Nudge a clamped boundary inward when subtraction rounded its clearance short.
circle_translation_repair_rounding :: proc(circle: Circle_Geometry) -> Circle_Geometry {
    result := circle
    for _ in 0..<8 {
        if circle_geometry_is_valid(result) {
            break
        }
        if result.center.x < result.radius {
            result.center.x = math.nextafter_f32(result.center.x, 1)
        } else if 1 - result.center.x < result.radius {
            result.center.x = math.nextafter_f32(result.center.x, 0)
        }
        if result.center.y < result.radius {
            result.center.y = math.nextafter_f32(result.center.y, 1)
        } else if 1 - result.center.y < result.radius {
            result.center.y = math.nextafter_f32(result.center.y, 0)
        }
    }
    return result
}

// Validate the rounded, stored center and radius against the whole board.
circle_geometry_is_valid :: proc(circle: Circle_Geometry) -> bool {
    return circle_point_is_in_board(circle.center) &&
        circle_scalar_is_finite(circle.radius) &&
        circle.radius >= BUILDER_CIRCLE_MIN_RADIUS &&
        circle.radius <= circle_max_radius(circle.center)
}

// Return the largest radius that keeps a circle wholly inside the board.
circle_max_radius :: #force_inline proc(center: coregeometry.Vector3) -> f32 {
    return min(center.x, 1 - center.x, center.y, 1 - center.y)
}

// Validate one finite center on the normalized Builder board plane.
circle_point_is_in_board :: proc(point: coregeometry.Vector3) -> bool {
    return circle_vector_is_finite(point) && point.x >= 0 && point.x <= 1 &&
        point.y >= 0 && point.y <= 1 && point.z == 0
}

// Reject every non-finite center coordinate before geometry calculations.
circle_vector_is_finite :: proc(value: coregeometry.Vector3) -> bool {
    return circle_scalar_is_finite(value.x) && circle_scalar_is_finite(value.y) &&
        circle_scalar_is_finite(value.z)
}

// Reject NaN and infinity in stored or requested radius values.
circle_scalar_is_finite :: proc(value: f32) -> bool {
    return !math.is_nan(value) && !math.is_inf(value)
}

// Measure center-to-pointer distance in board-plane units.
circle_distance_xy :: proc(
    first, second: coregeometry.Vector3) -> f32 {
    delta := second - first
    return math.sqrt(delta.x * delta.x + delta.y * delta.y)
}

// Resolve a short creation gesture to a valid in-board line of minimum length.
line_resolve_creation :: proc(
    first, requested_second: coregeometry.Vector3) -> (Line_Geometry, bool) {
    if !line_point_is_in_board(first) || !line_point_is_in_board(requested_second) {
        return {}, false
    }
    if line_distance_xy(first, requested_second) >= BUILDER_LINE_MIN_LENGTH {
        return {
            first = first,
            second = requested_second,
        }, true
    }
    direction: coregeometry.Vector3 = {1, 0, 0}
    delta := requested_second - first
    distance := line_distance_xy(first, requested_second)
    if distance > 0 {
        direction.x = delta.x / distance
        direction.y = delta.y / distance
    }
    return line_resolve_minimum_direction(first, direction)
}

// Resolve one endpoint resize while leaving its opposite endpoint unchanged.
line_resolve_endpoint_move :: proc(
    line: Line_Geometry,
    endpoint: Line_Endpoint_Kind,
    requested: coregeometry.Vector3) -> (Line_Geometry, bool) {
    if !line_geometry_is_valid(line) || !line_point_is_in_board(requested) {
        return {}, false
    }
    fixed, previous := line_fixed_and_moving_positions(line, endpoint)
    distance := line_distance_xy(fixed, requested)
    if distance >= BUILDER_LINE_MIN_LENGTH {
        return line_replace_endpoint(line, endpoint, requested), true
    }
    direction := requested - fixed
    if distance == 0 {
        direction = previous - fixed
    }
    if line_distance_xy({}, direction) == 0 {
        direction = {1, 0, 0}
    }
    resolved, ok := line_resolve_minimum_direction(fixed, direction)
    if !ok {
        return {}, false
    }
    resolved = line_replace_endpoint(line, endpoint, resolved.second)
    return resolved, line_geometry_is_valid(resolved)
}

// Translate a line rigidly within the board, allowing motion along its edges.
line_resolve_translation :: proc(
    line: Line_Geometry, requested: coregeometry.Vector3) -> (Line_Geometry, bool) {
    if !line_geometry_is_valid(line) || !line_vector_is_finite(requested) ||
        requested.z != 0 {
        return {}, false
    }
    delta: coregeometry.Vector3 = {
        clamp(requested.x, max(-line.first.x, -line.second.x),
            min(1 - line.first.x, 1 - line.second.x)),
        clamp(requested.y, max(-line.first.y, -line.second.y),
            min(1 - line.first.y, 1 - line.second.y)),
        0,
    }
    resolved: Line_Geometry = {
        first = line.first + delta,
        second = line.second + delta,
    }
    if !line_geometry_is_valid(resolved) {
        resolved = line_translation_repair_rounding(resolved)
    }
    return resolved, line_geometry_is_valid(resolved)
}

// Correct representational shortening of a minimum-length translated line.
line_translation_repair_rounding :: proc(line: Line_Geometry) -> Line_Geometry {
    result := line
    axis := 0
    if math.abs(line.second.y - line.first.y) >
        math.abs(line.second.x - line.first.x) {
        axis = 1
    }
    increasing := result.second[axis] >= result.first[axis]
    for _ in 0..<8 {
        if line_geometry_is_valid(result) {
            break
        }
        target: f32 = 0
        if increasing {
            target = 1
        }
        next := math.nextafter_f32(result.second[axis], target)
        if next != result.second[axis] {
            result.second[axis] = next
        } else {
            result.first[axis] = math.nextafter_f32(result.first[axis], 1 - target)
        }
    }
    return result
}

// Resolve fixed and moving endpoint positions for one typed endpoint identity.
line_fixed_and_moving_positions :: proc(
    line: Line_Geometry,
    endpoint: Line_Endpoint_Kind) -> (coregeometry.Vector3, coregeometry.Vector3) {
    if endpoint == .First {
        return line.second, line.first
    }
    return line.first, line.second
}

// Replace only the endpoint selected by an explicit endpoint kind.
line_replace_endpoint :: proc(
    line: Line_Geometry,
    endpoint: Line_Endpoint_Kind,
    position: coregeometry.Vector3) -> Line_Geometry {
    resolved := line
    if endpoint == .First {
        resolved.first = position
    } else {
        resolved.second = position
    }
    return resolved
}

// Validate finite board-space endpoints and the actual stored minimum distance.
line_geometry_is_valid :: proc(line: Line_Geometry) -> bool {
    return line_point_is_in_board(line.first) &&
        line_point_is_in_board(line.second) &&
        line_distance_xy(line.first, line.second) >= BUILDER_LINE_MIN_LENGTH
}

// Resolve the requested direction, its exact reverse, then the nearest feasible direction.
line_resolve_minimum_direction :: proc(
    anchor, direction: coregeometry.Vector3) -> (Line_Geometry, bool) {
    normalized, ok := line_normalize_direction(direction)
    if !ok {
        return {}, false
    }
    endpoint, fits := line_minimum_endpoint(anchor, normalized)
    if fits {
        return {
            first = anchor,
            second = endpoint,
        }, true
    }
    endpoint, fits = line_minimum_endpoint(anchor, -normalized)
    if fits {
        return {
            first = anchor,
            second = endpoint,
        }, true
    }
    return line_nearest_feasible_direction(anchor, normalized)
}

// Find the feasible board-edge direction with the smallest angular change.
line_nearest_feasible_direction :: proc(
    anchor, requested: coregeometry.Vector3) -> (Line_Geometry, bool) {
    selection: Line_Candidate_Selection
    radius := BUILDER_LINE_MIN_LENGTH + BUILDER_LINE_MIN_LENGTH_GUARD
    for boundary_x in ([2]f32{0, 1}) {
        offset_x := boundary_x - anchor.x
        if math.abs(offset_x) <= radius {
            offset_y := math.sqrt(max(0, radius * radius - offset_x * offset_x))
            line_consider_candidate(
                anchor, {boundary_x, anchor.y + offset_y, 0}, requested, &selection)
            line_consider_candidate(
                anchor, {boundary_x, anchor.y - offset_y, 0}, requested, &selection)
        }
    }
    for boundary_y in ([2]f32{0, 1}) {
        offset_y := boundary_y - anchor.y
        if math.abs(offset_y) <= radius {
            offset_x := math.sqrt(max(0, radius * radius - offset_y * offset_y))
            line_consider_candidate(
                anchor, {anchor.x + offset_x, boundary_y, 0}, requested, &selection)
            line_consider_candidate(
                anchor, {anchor.x - offset_x, boundary_y, 0}, requested, &selection)
        }
    }
    return selection.geometry, selection.found
}

// Keep a feasible candidate with deterministic endpoint-coordinate tie breaking.
line_consider_candidate :: proc(
    anchor, candidate, requested: coregeometry.Vector3,
    selection: ^Line_Candidate_Selection) {
    if !line_point_is_in_board(candidate) ||
        line_distance_xy(anchor, candidate) < BUILDER_LINE_MIN_LENGTH {
        return
    }
    direction := candidate - anchor
    distance := line_distance_xy(anchor, candidate)
    dot := (direction.x * requested.x + direction.y * requested.y) / distance
    if !selection^.found || dot > selection^.direction_dot ||
        (dot == selection^.direction_dot &&
            line_point_precedes(candidate, selection^.geometry.second)) {
        selection^.geometry = {
            first = anchor,
            second = candidate,
        }
        selection^.direction_dot = dot
        selection^.found = true
    }
}

// Prefer lower x, then lower y, to make equal-angle boundary choices stable.
line_point_precedes :: proc(
    left, right: coregeometry.Vector3) -> bool {
    return left.x < right.x || (left.x == right.x && left.y < right.y)
}

// Return the exact requested minimum endpoint only when it remains valid after rounding.
line_minimum_endpoint :: proc(
    anchor, direction: coregeometry.Vector3) -> (coregeometry.Vector3, bool) {
    candidate: coregeometry.Vector3 = {
        anchor.x + direction.x *
            (BUILDER_LINE_MIN_LENGTH + BUILDER_LINE_MIN_LENGTH_GUARD),
        anchor.y + direction.y *
            (BUILDER_LINE_MIN_LENGTH + BUILDER_LINE_MIN_LENGTH_GUARD),
        0,
    }
    if line_point_is_in_board(candidate) &&
        line_distance_xy(anchor, candidate) >= BUILDER_LINE_MIN_LENGTH {
        return candidate, true
    }
    return {}, false
}

// Normalize a finite, nonzero direction in the board plane.
line_normalize_direction :: proc(
    direction: coregeometry.Vector3) -> (coregeometry.Vector3, bool) {
    if !line_vector_is_finite(direction) {
        return {}, false
    }
    length := line_distance_xy({}, direction)
    if length == 0 {
        return {}, false
    }
    return {direction.x / length, direction.y / length, 0}, true
}

// Validate one finite board-space point at the Builder's z plane.
line_point_is_in_board :: proc(point: coregeometry.Vector3) -> bool {
    return line_vector_is_finite(point) && point.x >= 0 && point.x <= 1 &&
        point.y >= 0 && point.y <= 1 && point.z == 0
}

// Reject every non-finite coordinate before geometry calculations.
line_vector_is_finite :: proc(value: coregeometry.Vector3) -> bool {
    return !math.is_nan(value.x) && !math.is_inf(value.x) &&
        !math.is_nan(value.y) && !math.is_inf(value.y) &&
        !math.is_nan(value.z) && !math.is_inf(value.z)
}

// Measure defining-center separation in board-plane units.
line_distance_xy :: proc(
    first, second: coregeometry.Vector3) -> f32 {
    delta := second - first
    return math.sqrt(delta.x * delta.x + delta.y * delta.y)
}
