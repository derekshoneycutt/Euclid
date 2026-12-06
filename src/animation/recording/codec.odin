package recording

import geometry "../../core/geometry"
import math "core:math"
import strings "core:strings"
import utf8 "core:unicode/utf8"

RECORDING_IDENTITY_BYTES :: 9
RECORDING_IDENTITIES_OFFSET :: 12
RECORDING_PAYLOAD_OFFSET :: RECORDING_IDENTITIES_OFFSET +
    RECORDING_MAX_IDENTITIES_PER_ACTION * RECORDING_IDENTITY_BYTES

// Build one resolved point action with its recording-local host identity.
recording_action_point :: proc(
    sequence, identity: u64,
    payload: Recording_Point_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build one resolved line action with its ordered host and endpoint identities.
recording_action_line :: proc(
    sequence, host, first, second: u64,
    payload: Recording_Line_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0], roles[1], roles[2] =
        .Host, .First_Defining_Point, .Second_Defining_Point
    identities[0], identities[1], identities[2] = host, first, second
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Line,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 3,
        payload = payload,
    }
}

// Build one resolved circle action with its signed sweep and filled state.
recording_action_circle :: proc(
    sequence, identity: u64,
    payload: Recording_Circle_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Circle,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build one cycloid action with its host and ordered rail identities.
recording_action_cycloid :: proc(
    sequence, host, first, second: u64,
    payload: Recording_Cycloid_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0], roles[1], roles[2] =
        .Host, .First_Defining_Point, .Second_Defining_Point
    identities[0], identities[1], identities[2] = host, first, second
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Cycloid,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 3,
        payload = payload,
    }
}

// Build one trochoid action with its analytic host identity.
recording_action_trochoid :: proc(
    sequence, host: u64,
    payload: Recording_Trochoid_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = host
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Trochoid,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build one polygon action with a host and three through five ordered vertices.
recording_action_polygon :: proc(
    sequence, host: u64, vertices: []u64,
    payload: Recording_Polygon_Payload) -> Recording_Action {
    assert(len(vertices) >= 3 && len(vertices) <= 5)
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = host
    for vertex, index in vertices {
        roles[index + 1] = .Polygon_Vertex
        identities[index + 1] = vertex
    }
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Polygon,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = u8(len(vertices) + 1),
        payload = payload,
    }
}

// Build one circle-region action with its ordered centers and operation kind.
recording_action_circle_region :: proc(
    sequence, host, first_center, second_center: u64,
    payload: Recording_Circle_Region_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0], roles[1], roles[2] =
        .Host, .First_Defining_Point, .Second_Defining_Point
    identities[0], identities[1], identities[2] =
        host, first_center, second_center
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Circle_Region,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 3,
        payload = payload,
    }
}

// Build one label action with its exact bounded UTF-8 source.
recording_action_label :: proc(
    sequence, identity: u64,
    payload: Recording_Label_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Label,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build one parabola action with its analytic host identity.
recording_action_parabola :: proc(
    sequence, identity: u64,
    payload: Recording_Parabola_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Parabola,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build one hyperbola action with its analytic host identity.
recording_action_hyperbola :: proc(
    sequence, identity: u64,
    payload: Recording_Hyperbola_Payload) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Host
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Hyperbola,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = payload,
    }
}

// Build a temporary pen highlight without persistent shape identities.
recording_action_pen_highlight :: proc(
    sequence: u64,
    payload: Recording_Pen_Highlight_Payload) -> Recording_Action {
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Pen_Highlight,
        sequence = sequence,
        payload = payload,
    }
}

// Build a temporary compass highlight without persistent shape identities.
recording_action_compass_highlight :: proc(
    sequence: u64,
    payload: Recording_Compass_Highlight_Payload) -> Recording_Action {
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Compass_Highlight,
        sequence = sequence,
        payload = payload,
    }
}

// Build one ordered transform referencing earlier recording-local identities.
recording_action_transform :: proc(
    sequence: u64, targets: []u64,
    payload: Recording_Transform_Payload) -> Recording_Action {
    assert(len(targets) <= RECORDING_MAX_IDENTITIES_PER_ACTION)
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    for target, index in targets {
        roles[index] = .Target
        identities[index] = target
    }
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Transform,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = u8(len(targets)),
        payload = payload,
    }
}

// Build one take-local visibility action for an earlier host.
recording_action_visibility :: proc(
    kind: Action_Kind, sequence, identity: u64) -> Recording_Action {
    roles: [RECORDING_MAX_IDENTITIES_PER_ACTION]Identity_Role
    identities: [RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    roles[0] = .Target
    identities[0] = identity
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = kind,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = Recording_Visibility_Payload{},
    }
}

// Build one field-free ordered clear action.
recording_action_clear :: proc(sequence: u64) -> Recording_Action {
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Clear,
        sequence = sequence,
        payload = Recording_Clear_Payload{},
    }
}

// Build one explicit nonnegative wait action.
recording_action_wait :: proc(sequence: u64, duration: f32) -> Recording_Action {
    return {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Wait,
        sequence = sequence,
        payload = Recording_Wait_Payload{
            duration = duration,
        },
    }
}

// Validate one action's version, fields, geometry, style, and identity shape.
recording_action_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.format_version != RECORDING_FORMAT_VERSION {
        return .Invalid_Version
    }
    if action.sequence == 0 {
        return .Invalid_Sequence
    }
    if int(action.identity_count) > RECORDING_MAX_IDENTITIES_PER_ACTION {
        return .Capacity
    }
    return recording_action_payload_valid(action)
}

// Dispatch validation to the payload type required by the action tag.
recording_action_payload_valid :: proc(action: Recording_Action) -> Validation_Error {
    switch payload in action.payload {
    case Recording_Point_Payload:
        return recording_point_valid(action, payload)
    case Recording_Line_Payload:
        return recording_line_valid(action, payload)
    case Recording_Circle_Payload:
        return recording_circle_valid(action, payload)
    case Recording_Cycloid_Payload:
        return recording_cycloid_valid(action, payload)
    case Recording_Trochoid_Payload:
        return recording_trochoid_valid(action, payload)
    case Recording_Polygon_Payload:
        return recording_polygon_valid(action, payload)
    case Recording_Circle_Region_Payload:
        return recording_circle_region_valid(action, payload)
    case Recording_Label_Payload:
        return recording_label_valid(action, payload)
    case Recording_Parabola_Payload:
        return recording_parabola_valid(action, payload)
    case Recording_Hyperbola_Payload:
        return recording_hyperbola_valid(action, payload)
    case Recording_Pen_Highlight_Payload:
        return recording_pen_highlight_valid(action, payload)
    case Recording_Compass_Highlight_Payload:
        return recording_compass_highlight_valid(action, payload)
    case Recording_Transform_Payload:
        return recording_transform_valid(action, payload)
    case Recording_Visibility_Payload:
        return recording_visibility_valid(action)
    case Recording_Clear_Payload:
        return recording_clear_valid(action)
    case Recording_Wait_Payload:
        return recording_wait_valid(action, payload)
    }
    return .Invalid_Kind
}

// Validate one point host and its resolved drawing values.
recording_point_valid :: proc(
    action: Recording_Action, payload: Recording_Point_Payload) -> Validation_Error {
    if action.kind != .Point {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) {
        return .Invalid_Identity
    }
    if !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Fields
    }
    if !recording_action_positions_finite(payload.position) ||
       !recording_duration_valid(payload.duration) {
        return .Invalid_Geometry
    }
    if !recording_style_valid(payload.brush) {
        return .Invalid_Style
    }
    return .None
}

// Validate a line host and its ordered defining points.
recording_line_valid :: proc(
    action: Recording_Action, payload: Recording_Line_Payload) -> Validation_Error {
    if action.kind != .Line {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(
        action, {.Host, .First_Defining_Point, .Second_Defining_Point}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    if !recording_action_positions_finite(payload.first_position) ||
       !recording_action_positions_finite(payload.second_position) ||
       !recording_duration_valid(payload.duration) {
        return .Invalid_Geometry
    }
    if !recording_style_valid(payload.brush) {
        return .Invalid_Style
    }
    return .None
}

// Validate circle geometry, optional angles, and style.
recording_circle_valid :: proc(
    action: Recording_Action, payload: Recording_Circle_Payload) -> Validation_Error {
    if action.kind != .Circle {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    if !recording_action_positions_finite(payload.center) ||
       !recording_duration_valid(payload.duration) ||
       !recording_scalar_finite(payload.radius) || payload.radius <= 0 ||
       !recording_scalar_finite(payload.start_theta) ||
       !recording_scalar_finite(payload.sweep_theta) {
        return .Invalid_Geometry
    }
    if !recording_style_valid(payload.brush) {
        return .Invalid_Style
    }
    return .None
}

// Validate a finite rolling-circle curve and its directed final frontier.
recording_cycloid_valid :: proc(
    action: Recording_Action,
    payload: Recording_Cycloid_Payload) -> Validation_Error {
    if action.kind != .Cycloid {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(
        action, {.Host, .First_Defining_Point, .Second_Defining_Point}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    dx := f64(payload.second_position[0]) - f64(payload.first_position[0])
    dy := f64(payload.second_position[1]) - f64(payload.first_position[1])
    rail_length := math.sqrt(dx * dx + dy * dy)
    travel := f64(payload.rolling_radius) *
        math.abs(f64(payload.parameter_finish) - f64(payload.parameter_start))
    if !recording_action_positions_finite(payload.first_position) ||
       !recording_action_positions_finite(payload.second_position) ||
       payload.first_position[2] != payload.second_position[2] ||
       rail_length <= 0 || !recording_scalar_finite(payload.rolling_radius) ||
       payload.rolling_radius <= 0 ||
       !recording_scalar_finite(payload.tracer_distance) ||
       payload.tracer_distance < 0 ||
       !recording_scalar_finite(payload.tracer_phase) ||
       !recording_curve_domain_valid(
           payload.parameter_start, payload.parameter_finish,
           payload.draw_parameter) || travel > rail_length ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None if recording_style_valid(payload.brush) else .Invalid_Style
}

// Validate one analytic trochoid's resolved geometry and directed frontier.
recording_trochoid_valid :: proc(
    action: Recording_Action,
    payload: Recording_Trochoid_Payload) -> Validation_Error {
    if action.kind != .Trochoid {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    if !recording_action_positions_finite(payload.center) ||
       (payload.mode != .External && payload.mode != .Internal) ||
       !recording_scalar_finite(payload.fixed_radius) ||
       payload.fixed_radius <= 0 ||
       !recording_scalar_finite(payload.rolling_radius) ||
       payload.rolling_radius <= 0 ||
       (payload.mode == .Internal &&
        payload.fixed_radius <= payload.rolling_radius) ||
       !recording_scalar_finite(payload.tracer_distance) ||
       payload.tracer_distance < 0 ||
       !recording_scalar_finite(payload.tracer_phase) ||
       !recording_scalar_finite(payload.rotation) ||
       !recording_curve_domain_valid(
           payload.parameter_start, payload.parameter_finish,
           payload.draw_parameter) ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None if recording_style_valid(payload.brush) else .Invalid_Style
}

// Validate ordered polygon geometry and its complete take-local identity set.
recording_polygon_valid :: proc(
    action: Recording_Action,
    payload: Recording_Polygon_Payload) -> Validation_Error {
    if action.kind != .Polygon {
        return .Invalid_Kind
    }
    identity_error := recording_polygon_identity_valid(action)
    if identity_error != .None {
        return identity_error
    }
    vertex_count := int(action.identity_count) - 1
    vertices := payload.vertices
    if !recording_polygon_geometry_valid(vertices[:vertex_count]) {
        return .Invalid_Geometry
    }
    if !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Duration
    }
    for index in vertex_count..<len(payload.vertices) {
        if !recording_position_is_zero(payload.vertices[index]) {
            return .Invalid_Fields
        }
    }
    return .None
}

// Validate the ordered host and vertex identity set for a polygon action.
recording_polygon_identity_valid :: proc(action: Recording_Action) -> Validation_Error {
    count := int(action.identity_count)
    if count < 4 || count > 6 ||
       action.identity_roles[0] != .Host || action.identities[0] == 0 {
        return .Invalid_Identity
    }
    for index in 1..<count {
        if action.identity_roles[index] != .Polygon_Vertex ||
           action.identities[index] == 0 {
            return .Invalid_Identity
        }
        for earlier in 0..<index {
            if action.identities[earlier] == action.identities[index] {
                return .Duplicate_Identity
            }
        }
    }
    if !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Fields
    }
    return .None
}

// Validate polygon plane, unique vertices, nonzero area, and noncrossing edges.
recording_polygon_geometry_valid :: proc(vertices: []geometry.Vector3) -> bool {
    return recording_polygon_vertices_valid(vertices) &&
        recording_polygon_area_valid(vertices) &&
        recording_polygon_edges_valid(vertices)
}

// Require finite, coplanar vertices with no repeated positions.
recording_polygon_vertices_valid :: proc(vertices: []geometry.Vector3) -> bool {
    if len(vertices) < 3 || len(vertices) > 5 {
        return false
    }
    for vertex, index in vertices {
        if !recording_action_positions_finite(vertex) || vertex[2] != vertices[0][2] {
            return false
        }
        for earlier in 0..<index {
            if vertex == vertices[earlier] {
                return false
            }
        }
    }
    return true
}

// Reject zero-area polygons using the ordered XY shoelace sum.
recording_polygon_area_valid :: proc(vertices: []geometry.Vector3) -> bool {
    twice_area := f64(0)
    for vertex, index in vertices {
        next := vertices[(index + 1) % len(vertices)]
        twice_area += f64(vertex[0]) * f64(next[1]) -
            f64(next[0]) * f64(vertex[1])
    }
    return !math.is_nan(twice_area) && !math.is_inf(twice_area) && twice_area != 0
}

// Reject intersections between nonadjacent edges in the ordered polygon.
recording_polygon_edges_valid :: proc(vertices: []geometry.Vector3) -> bool {
    for first in 0..<len(vertices) {
        first_next := (first + 1) % len(vertices)
        for second in first + 1..<len(vertices) {
            second_next := (second + 1) % len(vertices)
            if first_next == second || second_next == first {
                continue
            }
            if recording_polygon_segments_intersect(
                vertices[first], vertices[first_next],
                vertices[second], vertices[second_next]) {
                return false
            }
        }
    }
    return true
}

// Match the live Terminal's tolerant XY segment-intersection rule.
recording_polygon_segments_intersect :: proc(
    a1, a2, b1, b2: geometry.Vector3) -> bool {
    eps := f32(1e-5)
    o1 := recording_polygon_xy_cross(a1, a2, b1)
    o2 := recording_polygon_xy_cross(a1, a2, b2)
    o3 := recording_polygon_xy_cross(b1, b2, a1)
    o4 := recording_polygon_xy_cross(b1, b2, a2)
    if recording_polygon_orientations_straddle(o1, o2, eps) &&
       recording_polygon_orientations_straddle(o3, o4, eps) {
        return true
    }
    return recording_polygon_collinear_on_segment(o1, a1, a2, b1, eps) ||
        recording_polygon_collinear_on_segment(o2, a1, a2, b2, eps) ||
        recording_polygon_collinear_on_segment(o3, b1, b2, a1, eps) ||
        recording_polygon_collinear_on_segment(o4, b1, b2, a2, eps)
}

// Compute the signed two-dimensional orientation used by polygon validation.
recording_polygon_xy_cross :: proc(
    origin, first, second: geometry.Vector3) -> f32 {
    return (first[0] - origin[0]) * (second[1] - origin[1]) -
        (first[1] - origin[1]) * (second[0] - origin[0])
}

// Detect orientations on opposite sides of zero outside the shared tolerance.
recording_polygon_orientations_straddle :: proc(p, q, eps: f32) -> bool {
    return (p > eps && q < -eps) || (p < -eps && q > eps)
}

// Check collinear segment membership using the live Terminal's XY bounds.
recording_polygon_collinear_on_segment :: proc(
    orientation: f32, first, second, point: geometry.Vector3, eps: f32) -> bool {
    return math.abs(orientation) <= eps &&
        point[0] >= min(first[0], second[0]) - eps &&
        point[0] <= max(first[0], second[0]) + eps &&
        point[1] >= min(first[1], second[1]) - eps &&
        point[1] <= max(first[1], second[1]) + eps
}

// Validate a lens or directional lune and preserve ordered circle centers.
recording_circle_region_valid :: proc(
    action: Recording_Action,
    payload: Recording_Circle_Region_Payload) -> Validation_Error {
    if action.kind != .Circle_Region {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(
        action, {.Host, .First_Defining_Point, .Second_Defining_Point}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    dx := f64(payload.second_center[0]) - f64(payload.first_center[0])
    dy := f64(payload.second_center[1]) - f64(payload.first_center[1])
    distance := math.sqrt(dx * dx + dy * dy)
    radii_valid := recording_scalar_finite(payload.first_radius) &&
        recording_scalar_finite(payload.second_radius) &&
        payload.first_radius > 0 && payload.second_radius > 0
    overlap_valid := math.abs(f64(payload.first_radius) -
        f64(payload.second_radius)) < distance &&
        distance < f64(payload.first_radius) + f64(payload.second_radius)
    if !recording_action_positions_finite(payload.first_center) ||
       !recording_action_positions_finite(payload.second_center) ||
       payload.first_center[2] != payload.second_center[2] ||
       !radii_valid || !overlap_valid ||
       (payload.kind != .Lens && payload.kind != .Lune) {
        return .Invalid_Geometry
    }
    if !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Duration
    }
    return .None
}

// Validate a plain-text label without storing Julia-owned source references.
recording_label_valid :: proc(
    action: Recording_Action,
    payload: Recording_Label_Payload) -> Validation_Error {
    if action.kind != .Label {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    length := int(payload.source_length)
    if !recording_action_positions_finite(payload.position) ||
       length == 0 || length > RECORDING_LABEL_SOURCE_MAX_BYTES ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 ||
       !recording_style_valid(payload.brush) {
        return .Invalid_Fields
    }
    source_bytes := payload.source
    source := string(source_bytes[:length])
    if !utf8.valid_string(source) || strings.contains(source, "\x00") {
        return .Invalid_Fields
    }
    offset := 0
    for offset < len(source) {
        codepoint, width := utf8.decode_rune(source[offset:])
        if codepoint < 0x20 || codepoint >= 0x7f && codepoint <= 0x9f {
            return .Invalid_Fields
        }
        offset += width
    }
    if !recording_zero_bytes(source_bytes[length:]) {
        return .Invalid_Fields
    }
    return .None
}

// Validate the full effective parabola geometry and instrument dimensions.
recording_parabola_valid :: proc(
    action: Recording_Action,
    payload: Recording_Parabola_Payload) -> Validation_Error {
    if action.kind != .Parabola {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    extent := max(math.abs(f64(payload.parameter_start)),
        math.abs(f64(payload.parameter_finish)))
    required_link := 1.01 * f64(payload.focal_distance) *
        math.sqrt(1 + extent * extent)
    if !recording_action_positions_finite(payload.vertex) ||
       !recording_scalar_finite(payload.focal_distance) ||
       payload.focal_distance <= 0 ||
       !recording_scalar_finite(payload.rotation) ||
       !recording_curve_domain_valid(payload.parameter_start,
           payload.parameter_finish, payload.draw_parameter) ||
       !recording_scalar_finite(payload.link_length) ||
       f64(payload.link_length) <= required_link ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None if recording_style_valid(payload.brush) else .Invalid_Style
}

// Validate hyperbola branches, directed domain, and effective carriage rail.
recording_hyperbola_valid :: proc(
    action: Recording_Action,
    payload: Recording_Hyperbola_Payload) -> Validation_Error {
    if action.kind != .Hyperbola {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Host}) ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    extent := max(math.abs(f64(payload.parameter_start)),
        math.abs(f64(payload.parameter_finish)))
    required_rail := math.hypot(
        f64(payload.semimajor) * math.cosh(extent),
        f64(payload.semiminor) * math.sinh(extent))
    if !recording_action_positions_finite(payload.center) ||
       (payload.branches != .Both && payload.branches != .Positive &&
        payload.branches != .Negative) ||
       !recording_scalar_finite(payload.semimajor) ||
       payload.semimajor <= 0 ||
       !recording_scalar_finite(payload.semiminor) ||
       payload.semiminor <= 0 ||
       !recording_scalar_finite(payload.rotation) ||
       !recording_curve_domain_valid(payload.parameter_start,
           payload.parameter_finish, payload.draw_parameter) ||
       extent > 4 ||
       !recording_scalar_finite(payload.rail_half_length) ||
       f64(payload.rail_half_length) < required_rail ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None if recording_style_valid(payload.brush) else .Invalid_Style
}

// Validate one temporary pen highlight and its directed two-pass path.
recording_pen_highlight_valid :: proc(
    action: Recording_Action,
    payload: Recording_Pen_Highlight_Payload) -> Validation_Error {
    if action.kind != .Pen_Highlight {
        return .Invalid_Kind
    }
    if action.identity_count != 0 ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    if !recording_action_positions_finite(payload.start_position) ||
       !recording_action_positions_finite(payload.end_position) ||
       !recording_scalar_finite(payload.tool_length) ||
       payload.tool_length <= 0 ||
       !recording_scalar_finite(payload.tool_angle) ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None
}

// Validate one temporary compass highlight and preserve its signed sweep.
recording_compass_highlight_valid :: proc(
    action: Recording_Action,
    payload: Recording_Compass_Highlight_Payload) -> Validation_Error {
    if action.kind != .Compass_Highlight {
        return .Invalid_Kind
    }
    if action.identity_count != 0 ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Identity
    }
    if !recording_action_positions_finite(payload.center) ||
       !recording_action_positions_finite(payload.start_position) ||
       !recording_scalar_finite(payload.angle) ||
       !recording_scalar_finite(payload.radius) || payload.radius <= 0 ||
       !recording_duration_valid(payload.duration) || payload.duration == 0 {
        return .Invalid_Geometry
    }
    return .None
}

// Validate one transform's ordered local targets and stored motion intent.
recording_transform_valid :: proc(
    action: Recording_Action,
    payload: Recording_Transform_Payload) -> Validation_Error {
    if action.kind != .Transform {
        return .Invalid_Kind
    }
    if action.identity_count == 0 ||
       !recording_action_target_roles_valid(action) ||
       !recording_action_unused_identity_slots_zero(action) ||
       (payload.oriented && payload.host_identity == 0) {
        return .Invalid_Identity
    }
    if !recording_duration_valid(payload.duration) {
        return .Invalid_Duration
    }
    if payload.kind == .Translate {
        return recording_transform_translation_valid(payload)
    }
    if payload.kind != .Rotate && payload.kind != .Reflect {
        return .Invalid_Kind
    }
    return recording_transform_rotation_valid(payload)
}

// Require translations to carry no rotation-only fields.
recording_transform_translation_valid :: proc(
    payload: Recording_Transform_Payload) -> Validation_Error {
    if !recording_action_positions_finite(payload.displacement) ||
       !recording_position_is_zero(payload.axis_a) ||
       !recording_position_is_zero(payload.axis_b) ||
       payload.angle != 0 {
        return .Invalid_Fields
    }
    return .None
}

// Require rotations and reflections to carry a finite directed axis.
recording_transform_rotation_valid :: proc(
    payload: Recording_Transform_Payload) -> Validation_Error {
    axis_x := payload.axis_b[0] - payload.axis_a[0]
    axis_y := payload.axis_b[1] - payload.axis_a[1]
    axis_z := payload.axis_b[2] - payload.axis_a[2]
    if !recording_position_is_zero(payload.displacement) ||
       !recording_action_positions_finite(payload.axis_a) ||
       !recording_action_positions_finite(payload.axis_b) ||
       axis_x * axis_x + axis_y * axis_y + axis_z * axis_z <= 0 ||
       !recording_scalar_finite(payload.angle) ||
       (payload.kind == .Reflect && payload.angle != 0) {
        return .Invalid_Geometry
    }
    return .None
}

// Validate a nonempty ordered set whose members all have the Target role.
recording_action_target_roles_valid :: proc(action: Recording_Action) -> bool {
    for index in 0..<int(action.identity_count) {
        if action.identity_roles[index] != .Target ||
           action.identities[index] == 0 {
            return false
        }
        for earlier in 0..<index {
            if action.identities[earlier] == action.identities[index] {
                return false
            }
        }
    }
    return true
}

// Require a finite directed parameter interval and a frontier on that interval.
recording_curve_domain_valid :: proc(start, finish, frontier: f32) -> bool {
    if !recording_scalar_finite(start) || !recording_scalar_finite(finish) ||
       !recording_scalar_finite(frontier) {
        return false
    }
    if finish >= start {
        return frontier >= start && frontier <= finish
    }
    return frontier <= start && frontier >= finish
}

// Validate one take-local visibility target.
recording_visibility_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.kind != .Hide && action.kind != .Show {
        return .Invalid_Kind
    }
    if !recording_action_roles_valid(action, {.Target}) {
        return .Invalid_Identity
    }
    return .None if
        recording_action_unused_identity_slots_zero(action) else .Invalid_Fields
}

// Validate the field-free clear operation.
recording_clear_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.kind != .Clear {
        return .Invalid_Kind
    }
    if action.identity_count != 0 {
        return .Invalid_Identity
    }
    return .None if
        recording_action_unused_identity_slots_zero(action) else .Invalid_Fields
}

// Validate a wait duration without accepting unrelated identity values.
recording_wait_valid :: proc(
    action: Recording_Action, payload: Recording_Wait_Payload) -> Validation_Error {
    if action.kind != .Wait {
        return .Invalid_Kind
    }
    if action.identity_count != 0 ||
       !recording_action_unused_identity_slots_zero(action) {
        return .Invalid_Fields
    }
    return .None if recording_duration_valid(payload.duration) else .Invalid_Duration
}

// Require the ordered identity roles and nonzero unique values for one action.
recording_action_roles_valid :: proc(
    action: Recording_Action, roles: []Identity_Role) -> bool {
    if int(action.identity_count) != len(roles) {
        return false
    }
    for role, index in roles {
        identity := action.identities[index]
        if action.identity_roles[index] != role || identity == 0 {
            return false
        }
        for earlier in 0..<index {
            if action.identities[earlier] == identity {
                return false
            }
        }
    }
    return true
}

// Require unused fixed identity capacity to retain its canonical zero values.
recording_action_unused_identity_slots_zero :: proc(action: Recording_Action) -> bool {
    for index in int(action.identity_count)..<RECORDING_MAX_IDENTITIES_PER_ACTION {
        if action.identity_roles[index] != .None ||
           action.identities[index] != 0 {
            return false
        }
    }
    return true
}

// Validate every recording-local reference and require a contiguous action sequence.
recording_actions_valid :: proc(actions: []Recording_Action) -> Validation_Error {
    if len(actions) > RECORDING_MAX_ACTIONS {
        return .Capacity
    }
    identities: [RECORDING_MAX_ENTITIES]u64
    identity_count := 0
    hosts: [RECORDING_MAX_ENTITIES]u64
    host_count := 0
    for action, index in actions {
        if action.sequence != u64(index + 1) {
            return .Invalid_Order
        }
        failure := recording_action_valid(action)
        if failure != .None {
            return failure
        }
        reference_failure := recording_actions_register_identities(
            action, identities[:], &identity_count, hosts[:], &host_count)
        if reference_failure != .None {
            return reference_failure
        }
    }
    return .None
}

// Track introduced identities and resolve visibility references in order.
recording_actions_register_identities :: proc(
    action: Recording_Action, identities: []u64, identity_count: ^int,
    hosts: []u64, host_count: ^int) -> Validation_Error {
    switch action.kind {
    case .Hide, .Show:
        return recording_actions_register_visibility(action, hosts, host_count^)
    case .Transform:
        return recording_actions_validate_transform_references(
            action, identities, identity_count^, hosts, host_count^)
    case .Point, .Line, .Circle, .Cycloid, .Trochoid, .Polygon,
         .Circle_Region, .Label, .Parabola, .Hyperbola:
        return recording_actions_register_construction(
            action, identities, identity_count, hosts, host_count)
    case .Pen_Highlight, .Compass_Highlight:
        return .None
    case .Clear, .Wait:
        return .None
    }
    return .None
}

// Require visibility actions to target an introduced host identity.
recording_actions_register_visibility :: proc(
    action: Recording_Action, hosts: []u64, host_count: int) -> Validation_Error {
    target := action.identities[0]
    return .None if
        recording_identity_contains(hosts[:host_count], target) else
        .Missing_Reference
}

// Require ordered transforms to target identities introduced earlier in the take.
recording_actions_validate_transform_references :: proc(
    action: Recording_Action, identities: []u64, identity_count: int,
    hosts: []u64, host_count: int) -> Validation_Error {
    payload, valid := action.payload.(Recording_Transform_Payload)
    if !valid {
        return .Invalid_Kind
    }
    if payload.host_identity != 0 &&
       !recording_identity_contains(hosts[:host_count], payload.host_identity) {
        return .Missing_Reference
    }
    for index in 0..<int(action.identity_count) {
        if !recording_identity_contains(
            identities[:identity_count], action.identities[index]) {
            return .Missing_Reference
        }
    }
    return .None
}

// Add fresh construction identities and their host in FIFO order.
recording_actions_register_construction :: proc(
    action: Recording_Action, identities: []u64, identity_count: ^int,
    hosts: []u64, host_count: ^int) -> Validation_Error {
    added := int(action.identity_count)
    if identity_count^ + added > len(identities) ||
       host_count^ >= len(hosts) {
        return .Capacity
    }
    for index in 0..<added {
        identity := action.identities[index]
        if recording_identity_contains(identities[:identity_count^], identity) {
            return .Duplicate_Identity
        }
        identities[identity_count^] = identity
        identity_count^ += 1
    }
    hosts[host_count^] = action.identities[0]
    host_count^ += 1
    return .None
}

// Encode one validated action in the versioned 256-byte little-endian format.
recording_action_encode :: proc(action: Recording_Action, destination: []u8) -> bool {
    if len(destination) != RECORDING_ACTION_ENCODED_BYTES ||
       recording_action_valid(action) != .None {
        return false
    }
    for index in 0..<len(destination) {
        destination[index] = 0
    }
    recording_write_u16(destination, 0, action.format_version)
    destination[2] = u8(action.kind)
    destination[3] = action.identity_count
    recording_write_u64(destination, 4, action.sequence)
    recording_action_encode_identities(action, destination)
    return recording_action_encode_payload(action, destination)
}

// Encode ordered identity roles and values into explicit wire bytes.
recording_action_encode_identities :: proc(
    action: Recording_Action, destination: []u8) {
    for index in 0..<int(action.identity_count) {
        offset := RECORDING_IDENTITIES_OFFSET + index * RECORDING_IDENTITY_BYTES
        destination[offset] = u8(action.identity_roles[index])
        recording_write_u64(destination, offset + 1, action.identities[index])
    }
}

// Encode exactly the active tagged payload and leave all other bytes canonical zero.
recording_action_encode_payload :: proc(
    action: Recording_Action, destination: []u8) -> bool {
    offset := RECORDING_PAYLOAD_OFFSET
    switch payload in action.payload {
    case Recording_Point_Payload:
        return recording_encode_point_payload(payload, destination, offset)
    case Recording_Line_Payload:
        return recording_encode_line_payload(payload, destination, offset)
    case Recording_Circle_Payload:
        return recording_encode_circle_payload(payload, destination, offset)
    case Recording_Cycloid_Payload:
        return recording_encode_cycloid_payload(payload, destination, offset)
    case Recording_Trochoid_Payload:
        return recording_encode_trochoid_payload(payload, destination, offset)
    case Recording_Polygon_Payload:
        return recording_encode_polygon_payload(payload, destination, offset)
    case Recording_Circle_Region_Payload:
        return recording_encode_circle_region_payload(payload, destination, offset)
    case Recording_Label_Payload:
        return recording_encode_label_payload(payload, destination, offset)
    case Recording_Parabola_Payload:
        return recording_encode_parabola_payload(payload, destination, offset)
    case Recording_Hyperbola_Payload:
        return recording_encode_hyperbola_payload(payload, destination, offset)
    case Recording_Pen_Highlight_Payload:
        return recording_encode_pen_highlight_payload(payload, destination, offset)
    case Recording_Compass_Highlight_Payload:
        return recording_encode_compass_highlight_payload(payload, destination, offset)
    case Recording_Transform_Payload:
        return recording_encode_transform_payload(payload, destination, offset)
    case Recording_Visibility_Payload, Recording_Clear_Payload:
        return true
    case Recording_Wait_Payload:
        return recording_encode_wait_payload(payload, destination, offset)
    }
    return false
}

// Encode the fixed point payload fields.
recording_encode_point_payload :: proc(
    payload: Recording_Point_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.position)
    recording_write_f32(destination, offset + 12, payload.duration)
    recording_write_f32(destination, offset + 16, payload.brush)
    recording_write_u32(destination, offset + 20, payload.color_packed)
    return true
}

// Encode the ordered line endpoints and drawing style.
recording_encode_line_payload :: proc(
    payload: Recording_Line_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.first_position)
    recording_write_vector(destination, offset + 12, payload.second_position)
    recording_write_f32(destination, offset + 24, payload.duration)
    recording_write_f32(destination, offset + 28, payload.brush)
    recording_write_u32(destination, offset + 32, payload.color_packed)
    return true
}

// Encode the circle geometry, sweep, style, and canonical filled flag.
recording_encode_circle_payload :: proc(
    payload: Recording_Circle_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.center)
    recording_write_f32(destination, offset + 12, payload.radius)
    recording_write_f32(destination, offset + 16, payload.start_theta)
    recording_write_f32(destination, offset + 20, payload.sweep_theta)
    recording_write_f32(destination, offset + 24, payload.duration)
    recording_write_f32(destination, offset + 28, payload.brush)
    recording_write_u32(destination, offset + 32, payload.color_packed)
    destination[offset + 36] = 1 if payload.filled else 0
    return true
}

// Encode both literal rail endpoints and all effective cycloid parameters.
recording_encode_cycloid_payload :: proc(
    payload: Recording_Cycloid_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.first_position)
    recording_write_vector(destination, offset + 12, payload.second_position)
    recording_write_f32(destination, offset + 24, payload.rolling_radius)
    recording_write_f32(destination, offset + 28, payload.tracer_distance)
    recording_write_f32(destination, offset + 32, payload.tracer_phase)
    recording_write_f32(destination, offset + 36, payload.parameter_start)
    recording_write_f32(destination, offset + 40, payload.parameter_finish)
    recording_write_f32(destination, offset + 44, payload.draw_parameter)
    recording_write_f32(destination, offset + 48, payload.duration)
    recording_write_f32(destination, offset + 52, payload.brush)
    recording_write_u32(destination, offset + 56, payload.color_packed)
    return true
}

// Encode the trochoid mode, analytic geometry, final frontier, and style.
recording_encode_trochoid_payload :: proc(
    payload: Recording_Trochoid_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.center)
    destination[offset + 12] = u8(payload.mode)
    recording_write_f32(destination, offset + 16, payload.fixed_radius)
    recording_write_f32(destination, offset + 20, payload.rolling_radius)
    recording_write_f32(destination, offset + 24, payload.tracer_distance)
    recording_write_f32(destination, offset + 28, payload.tracer_phase)
    recording_write_f32(destination, offset + 32, payload.rotation)
    recording_write_f32(destination, offset + 36, payload.parameter_start)
    recording_write_f32(destination, offset + 40, payload.parameter_finish)
    recording_write_f32(destination, offset + 44, payload.draw_parameter)
    recording_write_f32(destination, offset + 48, payload.duration)
    recording_write_f32(destination, offset + 52, payload.brush)
    recording_write_u32(destination, offset + 56, payload.color_packed)
    return true
}

// Encode all ordered polygon vertices and its reveal timing and effective color.
recording_encode_polygon_payload :: proc(
    payload: Recording_Polygon_Payload, destination: []u8, offset: int) -> bool {
    for vertex, index in payload.vertices {
        recording_write_vector(destination, offset + index * 12, vertex)
    }
    recording_write_f32(destination, offset + 60, payload.duration)
    recording_write_u32(destination, offset + 64, payload.color_packed)
    return true
}

// Encode both circle centers, radii, directional operation, and reveal style.
recording_encode_circle_region_payload :: proc(
    payload: Recording_Circle_Region_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.first_center)
    recording_write_vector(destination, offset + 12, payload.second_center)
    recording_write_f32(destination, offset + 24, payload.first_radius)
    recording_write_f32(destination, offset + 28, payload.second_radius)
    destination[offset + 32] = u8(payload.kind)
    recording_write_f32(destination, offset + 36, payload.duration)
    recording_write_u32(destination, offset + 40, payload.color_packed)
    return true
}

// Encode the bounded label source and its effective reveal style.
recording_encode_label_payload :: proc(
    payload: Recording_Label_Payload, destination: []u8, offset: int) -> bool {
    length := int(payload.source_length)
    if length <= 0 || length > RECORDING_LABEL_SOURCE_MAX_BYTES {
        return false
    }
    source_bytes := payload.source
    recording_write_vector(destination, offset, payload.position)
    recording_write_f32(destination, offset + 12, payload.duration)
    recording_write_f32(destination, offset + 16, payload.brush)
    recording_write_u32(destination, offset + 20, payload.color_packed)
    recording_write_u16(destination, offset + 24, payload.source_length)
    copy(destination[offset + 26:offset + 26 + length], source_bytes[:length])
    return true
}

// Encode the effective parabola geometry and instrument link length.
recording_encode_parabola_payload :: proc(
    payload: Recording_Parabola_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.vertex)
    recording_write_f32(destination, offset + 12, payload.focal_distance)
    recording_write_f32(destination, offset + 16, payload.rotation)
    recording_write_f32(destination, offset + 20, payload.parameter_start)
    recording_write_f32(destination, offset + 24, payload.parameter_finish)
    recording_write_f32(destination, offset + 28, payload.draw_parameter)
    recording_write_f32(destination, offset + 32, payload.link_length)
    recording_write_f32(destination, offset + 36, payload.duration)
    recording_write_f32(destination, offset + 40, payload.brush)
    recording_write_u32(destination, offset + 44, payload.color_packed)
    return true
}

// Encode hyperbola branch selection and its effective carriage geometry.
recording_encode_hyperbola_payload :: proc(
    payload: Recording_Hyperbola_Payload, destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.center)
    destination[offset + 12] = u8(payload.branches)
    recording_write_f32(destination, offset + 16, payload.semimajor)
    recording_write_f32(destination, offset + 20, payload.semiminor)
    recording_write_f32(destination, offset + 24, payload.rotation)
    recording_write_f32(destination, offset + 28, payload.parameter_start)
    recording_write_f32(destination, offset + 32, payload.parameter_finish)
    recording_write_f32(destination, offset + 36, payload.draw_parameter)
    recording_write_f32(destination, offset + 40, payload.rail_half_length)
    recording_write_f32(destination, offset + 44, payload.duration)
    recording_write_f32(destination, offset + 48, payload.brush)
    recording_write_u32(destination, offset + 52, payload.color_packed)
    return true
}

// Encode temporary pen highlight motion without persistent shape identities.
recording_encode_pen_highlight_payload :: proc(
    payload: Recording_Pen_Highlight_Payload,
    destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.start_position)
    recording_write_vector(destination, offset + 12, payload.end_position)
    recording_write_f32(destination, offset + 24, payload.tool_length)
    recording_write_f32(destination, offset + 28, payload.tool_angle)
    recording_write_f32(destination, offset + 32, payload.duration)
    recording_write_u32(destination, offset + 36, payload.color_packed)
    return true
}

// Encode a compass highlight's center, signed sweep, fill, and style.
recording_encode_compass_highlight_payload :: proc(
    payload: Recording_Compass_Highlight_Payload,
    destination: []u8, offset: int) -> bool {
    recording_write_vector(destination, offset, payload.center)
    recording_write_vector(destination, offset + 12, payload.start_position)
    recording_write_f32(destination, offset + 24, payload.angle)
    recording_write_f32(destination, offset + 28, payload.radius)
    recording_write_f32(destination, offset + 32, payload.duration)
    recording_write_u32(destination, offset + 36, payload.color_packed)
    destination[offset + 40] = 1 if payload.filled else 0
    return true
}

// Encode ordered transform intent without activation-time poses.
recording_encode_transform_payload :: proc(
    payload: Recording_Transform_Payload, destination: []u8, offset: int) -> bool {
    recording_write_u64(destination, offset, payload.host_identity)
    destination[offset + 8] = u8(payload.kind)
    destination[offset + 9] = 1 if payload.oriented else 0
    recording_write_vector(destination, offset + 12, payload.displacement)
    recording_write_vector(destination, offset + 24, payload.axis_a)
    recording_write_vector(destination, offset + 36, payload.axis_b)
    recording_write_f32(destination, offset + 48, payload.angle)
    recording_write_f32(destination, offset + 52, payload.duration)
    return true
}

// Encode the only timed control payload.
recording_encode_wait_payload :: proc(
    payload: Recording_Wait_Payload, destination: []u8, offset: int) -> bool {
    recording_write_f32(destination, offset, payload.duration)
    return true
}

// Decode one exact-size encoded action, rejecting unknown tags and nonzero padding.
recording_action_decode :: proc(source: []u8) -> (Recording_Action, bool) {
    if len(source) != RECORDING_ACTION_ENCODED_BYTES ||
       source[3] > u8(RECORDING_MAX_IDENTITIES_PER_ACTION) {
        return {}, false
    }
    action: Recording_Action = {
        format_version = recording_read_u16(source, 0),
        kind = Action_Kind(source[2]),
        sequence = recording_read_u64(source, 4),
        identity_count = source[3],
    }
    if !recording_action_decode_identities(source, &action) ||
       !recording_action_decode_payload(source, &action) ||
       recording_action_valid(action) != .None {
        return {}, false
    }
    return action, true
}

// Decode each ordered identity and reject bytes outside the declared list.
recording_action_decode_identities :: proc(
    source: []u8, action: ^Recording_Action) -> bool {
    for index in 0..<RECORDING_MAX_IDENTITIES_PER_ACTION {
        offset := RECORDING_IDENTITIES_OFFSET + index * RECORDING_IDENTITY_BYTES
        role := source[offset]
        identity := recording_read_u64(source, offset + 1)
        if index < int(action^.identity_count) {
            action^.identity_roles[index] = Identity_Role(role)
            action^.identities[index] = identity
        } else if role != 0 || identity != 0 {
            return false
        }
    }
    return true
}

// Decode only the payload selected by the action tag and require canonical padding.
recording_action_decode_payload :: proc(
    source: []u8, action: ^Recording_Action) -> bool {
    offset := RECORDING_PAYLOAD_OFFSET
    switch action^.kind {
    case .Point:
        return recording_decode_point_payload(source, offset, action)
    case .Line:
        return recording_decode_line_payload(source, offset, action)
    case .Circle:
        return recording_decode_circle_payload(source, offset, action)
    case .Cycloid:
        return recording_decode_cycloid_payload(source, offset, action)
    case .Trochoid:
        return recording_decode_trochoid_payload(source, offset, action)
    case .Polygon:
        return recording_decode_polygon_payload(source, offset, action)
    case .Circle_Region:
        return recording_decode_circle_region_payload(source, offset, action)
    case .Label:
        return recording_decode_label_payload(source, offset, action)
    case .Parabola:
        return recording_decode_parabola_payload(source, offset, action)
    case .Hyperbola:
        return recording_decode_hyperbola_payload(source, offset, action)
    case .Pen_Highlight:
        return recording_decode_pen_highlight_payload(source, offset, action)
    case .Compass_Highlight:
        return recording_decode_compass_highlight_payload(source, offset, action)
    case .Transform:
        return recording_decode_transform_payload(source, offset, action)
    case .Hide, .Show:
        return recording_decode_visibility_payload(source, offset, action)
    case .Clear:
        return recording_decode_clear_payload(source, offset, action)
    case .Wait:
        return recording_decode_wait_payload(source, offset, action)
    }
    return false
}

// Decode payload-free visibility controls and check canonical padding.
recording_decode_visibility_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Visibility_Payload{}
    return recording_zero_bytes(source[offset:])
}

// Decode the payload-free clear control and check canonical padding.
recording_decode_clear_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Clear_Payload{}
    return recording_zero_bytes(source[offset:])
}

// Decode the duration control and check canonical padding.
recording_decode_wait_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Wait_Payload{
        duration = recording_read_f32(source, offset),
    }
    return recording_zero_bytes(source[offset + 4:])
}

// Decode point fields and reject noncanonical payload padding.
recording_decode_point_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Point_Payload{
        position = recording_read_vector(source, offset),
        duration = recording_read_f32(source, offset + 12),
        brush = recording_read_f32(source, offset + 16),
        color_packed = recording_read_u32(source, offset + 20),
    }
    return recording_zero_bytes(source[offset + 24:])
}

// Decode ordered line endpoints and reject noncanonical payload padding.
recording_decode_line_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Line_Payload{
        first_position = recording_read_vector(source, offset),
        second_position = recording_read_vector(source, offset + 12),
        duration = recording_read_f32(source, offset + 24),
        brush = recording_read_f32(source, offset + 28),
        color_packed = recording_read_u32(source, offset + 32),
    }
    return recording_zero_bytes(source[offset + 36:])
}

// Decode circle fields and reject invalid flags or noncanonical padding.
recording_decode_circle_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    filled := source[offset + 36]
    if filled > 1 {
        return false
    }
    action^.payload = Recording_Circle_Payload{
        center = recording_read_vector(source, offset),
        radius = recording_read_f32(source, offset + 12),
        start_theta = recording_read_f32(source, offset + 16),
        sweep_theta = recording_read_f32(source, offset + 20),
        duration = recording_read_f32(source, offset + 24),
        brush = recording_read_f32(source, offset + 28),
        color_packed = recording_read_u32(source, offset + 32),
        filled = filled == 1,
    }
    return recording_zero_bytes(source[offset + 37:])
}

// Decode all resolved cycloid geometry and reject noncanonical padding.
recording_decode_cycloid_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Cycloid_Payload{
        first_position = recording_read_vector(source, offset),
        second_position = recording_read_vector(source, offset + 12),
        rolling_radius = recording_read_f32(source, offset + 24),
        tracer_distance = recording_read_f32(source, offset + 28),
        tracer_phase = recording_read_f32(source, offset + 32),
        parameter_start = recording_read_f32(source, offset + 36),
        parameter_finish = recording_read_f32(source, offset + 40),
        draw_parameter = recording_read_f32(source, offset + 44),
        duration = recording_read_f32(source, offset + 48),
        brush = recording_read_f32(source, offset + 52),
        color_packed = recording_read_u32(source, offset + 56),
    }
    return recording_zero_bytes(source[offset + 60:])
}

// Decode a trochoid and require zero mode padding and unused payload bytes.
recording_decode_trochoid_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    mode := source[offset + 12]
    if mode > u8(Trochoid_Mode.Internal) ||
       !recording_zero_bytes(source[offset + 13:offset + 16]) {
        return false
    }
    action^.payload = Recording_Trochoid_Payload{
        center = recording_read_vector(source, offset),
        mode = Trochoid_Mode(mode),
        fixed_radius = recording_read_f32(source, offset + 16),
        rolling_radius = recording_read_f32(source, offset + 20),
        tracer_distance = recording_read_f32(source, offset + 24),
        tracer_phase = recording_read_f32(source, offset + 28),
        rotation = recording_read_f32(source, offset + 32),
        parameter_start = recording_read_f32(source, offset + 36),
        parameter_finish = recording_read_f32(source, offset + 40),
        draw_parameter = recording_read_f32(source, offset + 44),
        duration = recording_read_f32(source, offset + 48),
        brush = recording_read_f32(source, offset + 52),
        color_packed = recording_read_u32(source, offset + 56),
    }
    return recording_zero_bytes(source[offset + 60:])
}

// Decode five canonical vertex slots and reject nonzero polygon padding.
recording_decode_polygon_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    payload: Recording_Polygon_Payload
    for index in 0..<len(payload.vertices) {
        payload.vertices[index] = recording_read_vector(source, offset + index * 12)
    }
    payload.duration = recording_read_f32(source, offset + 60)
    payload.color_packed = recording_read_u32(source, offset + 64)
    if !recording_zero_bytes(source[offset + 68:]) {
        return false
    }
    action^.payload = payload
    return true
}

// Decode ordered circle geometry and reject unknown operation or padding.
recording_decode_circle_region_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    kind := source[offset + 32]
    if kind > u8(Circle_Region_Kind.Lune) ||
       !recording_zero_bytes(source[offset + 33:offset + 36]) ||
       !recording_zero_bytes(source[offset + 44:]) {
        return false
    }
    action^.payload = Recording_Circle_Region_Payload{
        first_center = recording_read_vector(source, offset),
        second_center = recording_read_vector(source, offset + 12),
        first_radius = recording_read_f32(source, offset + 24),
        second_radius = recording_read_f32(source, offset + 28),
        kind = Circle_Region_Kind(kind),
        duration = recording_read_f32(source, offset + 36),
        color_packed = recording_read_u32(source, offset + 40),
    }
    return true
}

// Decode a UTF-8 label source and require canonical unused payload bytes.
recording_decode_label_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    length := int(recording_read_u16(source, offset + 24))
    if length <= 0 || length > RECORDING_LABEL_SOURCE_MAX_BYTES {
        return false
    }
    payload: Recording_Label_Payload = {
        position = recording_read_vector(source, offset),
        duration = recording_read_f32(source, offset + 12),
        brush = recording_read_f32(source, offset + 16),
        color_packed = recording_read_u32(source, offset + 20),
        source_length = u16(length),
    }
    copy(payload.source[:length], source[offset + 26:offset + 26 + length])
    action^.payload = payload
    return recording_zero_bytes(source[offset + 26 + length:])
}

// Decode parabola geometry and reject noncanonical trailing fields.
recording_decode_parabola_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Parabola_Payload{
        vertex = recording_read_vector(source, offset),
        focal_distance = recording_read_f32(source, offset + 12),
        rotation = recording_read_f32(source, offset + 16),
        parameter_start = recording_read_f32(source, offset + 20),
        parameter_finish = recording_read_f32(source, offset + 24),
        draw_parameter = recording_read_f32(source, offset + 28),
        link_length = recording_read_f32(source, offset + 32),
        duration = recording_read_f32(source, offset + 36),
        brush = recording_read_f32(source, offset + 40),
        color_packed = recording_read_u32(source, offset + 44),
    }
    return recording_zero_bytes(source[offset + 48:])
}

// Decode hyperbola geometry, branch selection, and canonical padding.
recording_decode_hyperbola_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Hyperbola_Payload{
        center = recording_read_vector(source, offset),
        branches = Hyperbola_Branches(source[offset + 12]),
        semimajor = recording_read_f32(source, offset + 16),
        semiminor = recording_read_f32(source, offset + 20),
        rotation = recording_read_f32(source, offset + 24),
        parameter_start = recording_read_f32(source, offset + 28),
        parameter_finish = recording_read_f32(source, offset + 32),
        draw_parameter = recording_read_f32(source, offset + 36),
        rail_half_length = recording_read_f32(source, offset + 40),
        duration = recording_read_f32(source, offset + 44),
        brush = recording_read_f32(source, offset + 48),
        color_packed = recording_read_u32(source, offset + 52),
    }
    return source[offset + 13] == 0 &&
        source[offset + 14] == 0 && source[offset + 15] == 0 &&
        recording_zero_bytes(source[offset + 56:])
}

// Decode a temporary pen highlight and require canonical padding.
recording_decode_pen_highlight_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Pen_Highlight_Payload{
        start_position = recording_read_vector(source, offset),
        end_position = recording_read_vector(source, offset + 12),
        tool_length = recording_read_f32(source, offset + 24),
        tool_angle = recording_read_f32(source, offset + 28),
        duration = recording_read_f32(source, offset + 32),
        color_packed = recording_read_u32(source, offset + 36),
    }
    return recording_zero_bytes(source[offset + 40:])
}

// Decode a temporary compass highlight and reject invalid flag or padding.
recording_decode_compass_highlight_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    filled := source[offset + 40]
    if filled > 1 {
        return false
    }
    action^.payload = Recording_Compass_Highlight_Payload{
        center = recording_read_vector(source, offset),
        start_position = recording_read_vector(source, offset + 12),
        angle = recording_read_f32(source, offset + 24),
        radius = recording_read_f32(source, offset + 28),
        duration = recording_read_f32(source, offset + 32),
        color_packed = recording_read_u32(source, offset + 36),
        filled = filled == 1,
    }
    return recording_zero_bytes(source[offset + 41:])
}

// Decode stored transform intent without retaining any start pose.
recording_decode_transform_payload :: proc(
    source: []u8, offset: int, action: ^Recording_Action) -> bool {
    kind := source[offset + 8]
    oriented := source[offset + 9]
    if kind > u8(Transform_Kind.Reflect) || oriented > 1 ||
       !recording_zero_bytes(source[offset + 10:offset + 12]) {
        return false
    }
    action^.payload = Recording_Transform_Payload{
        host_identity = recording_read_u64(source, offset),
        kind = Transform_Kind(kind),
        oriented = oriented == 1,
        displacement = recording_read_vector(source, offset + 12),
        axis_a = recording_read_vector(source, offset + 24),
        axis_b = recording_read_vector(source, offset + 36),
        angle = recording_read_f32(source, offset + 48),
        duration = recording_read_f32(source, offset + 52),
    }
    return recording_zero_bytes(source[offset + 56:])
}

// Convert a flat ABI transfer into the validated internal tagged action model.
recording_action_from_bridge :: proc(
    bridge: Recording_Action_Bridge) -> (Recording_Action, bool) {
    if bridge.identity_count > u8(RECORDING_MAX_IDENTITIES_PER_ACTION) {
        return {}, false
    }
    action: Recording_Action = {
        format_version = bridge.format_version,
        kind = Action_Kind(bridge.kind),
        sequence = bridge.sequence,
        identity_count = bridge.identity_count,
    }
    for index in 0..<RECORDING_MAX_IDENTITIES_PER_ACTION {
        if index < int(bridge.identity_count) {
            action.identity_roles[index] = Identity_Role(bridge.identity_roles[index])
            action.identities[index] = bridge.identities[index]
        } else if bridge.identity_roles[index] != 0 || bridge.identities[index] != 0 {
            return {}, false
        }
    }
    if !recording_bridge_payload_copy(bridge, &action) ||
       recording_action_valid(action) != .None {
        return {}, false
    }
    return action, true
}

// Copy exactly the bridge fields that belong to the selected action kind.
recording_bridge_payload_copy :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    switch action^.kind {
    case .Point:
        return recording_bridge_copy_point(bridge, action)
    case .Line:
        return recording_bridge_copy_line(bridge, action)
    case .Circle:
        return recording_bridge_copy_circle(bridge, action)
    case .Cycloid:
        return recording_bridge_copy_cycloid(bridge, action)
    case .Trochoid:
        return recording_bridge_copy_trochoid(bridge, action)
    case .Polygon:
        return recording_bridge_copy_polygon(bridge, action)
    case .Circle_Region:
        return recording_bridge_copy_circle_region(bridge, action)
    case .Label:
        return recording_bridge_copy_label(bridge, action)
    case .Parabola:
        return recording_bridge_copy_parabola(bridge, action)
    case .Hyperbola:
        return recording_bridge_copy_hyperbola(bridge, action)
    case .Pen_Highlight:
        return recording_bridge_copy_pen_highlight(bridge, action)
    case .Compass_Highlight:
        return recording_bridge_copy_compass_highlight(bridge, action)
    case .Transform:
        return recording_bridge_copy_transform(bridge, action)
    case .Hide, .Show:
        return recording_bridge_copy_visibility(bridge, action)
    case .Clear:
        return recording_bridge_copy_clear(bridge, action)
    case .Wait:
        return recording_bridge_copy_wait(bridge, action)
    }
    return false
}

// Copy one point payload from the flat bridge transfer.
recording_bridge_copy_point :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Point_Payload{
        position = bridge.position,
        duration = bridge.duration,
        brush = bridge.brush,
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Point)
}

// Copy one line payload from the flat bridge transfer.
recording_bridge_copy_line :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Line_Payload{
        first_position = bridge.position,
        second_position = bridge.second_position,
        duration = bridge.duration,
        brush = bridge.brush,
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Line)
}

// Copy one circle payload from the flat bridge transfer.
recording_bridge_copy_circle :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Circle_Payload{
        center = bridge.position,
        radius = bridge.radius,
        start_theta = bridge.start_theta,
        sweep_theta = bridge.sweep_theta,
        duration = bridge.duration,
        brush = bridge.brush,
        color_packed = bridge.color_packed,
        filled = bridge.filled,
    }
    return recording_bridge_unused_fields_zero(bridge, .Circle)
}

// Copy one cycloid payload from the flat bridge transfer.
recording_bridge_copy_cycloid :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Cycloid_Payload{
        first_position = bridge.position,
        second_position = bridge.second_position,
        rolling_radius = bridge.data[0],
        tracer_distance = bridge.data[1],
        tracer_phase = bridge.data[2],
        parameter_start = bridge.data[3],
        parameter_finish = bridge.data[4],
        draw_parameter = bridge.data[5],
        duration = bridge.data[6],
        brush = bridge.data[7],
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Cycloid)
}

// Copy one trochoid payload after validating its explicit mode.
recording_bridge_copy_trochoid :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    if bridge.payload_mode > u8(Trochoid_Mode.Internal) {
        return false
    }
    action^.payload = Recording_Trochoid_Payload{
        center = bridge.position,
        mode = Trochoid_Mode(bridge.payload_mode),
        fixed_radius = bridge.data[0],
        rolling_radius = bridge.data[1],
        tracer_distance = bridge.data[2],
        tracer_phase = bridge.data[3],
        rotation = bridge.data[4],
        parameter_start = bridge.data[5],
        parameter_finish = bridge.data[6],
        draw_parameter = bridge.data[7],
        duration = bridge.data[8],
        brush = bridge.data[9],
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Trochoid)
}

// Copy vertex positions from fixed bridge vectors and packed data slots.
recording_bridge_copy_polygon :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    payload: Recording_Polygon_Payload
    payload.vertices[0], payload.vertices[1], payload.vertices[2] =
        bridge.position, bridge.second_position, bridge.axis_b
    for component in 0..<3 {
        payload.vertices[3][component] = bridge.data[component]
        payload.vertices[4][component] = bridge.data[component + 3]
    }
    payload.duration = bridge.data[6]
    payload.color_packed = bridge.color_packed
    action^.payload = payload
    return recording_bridge_unused_fields_zero(bridge, .Polygon)
}

// Copy ordered circle centers and the explicit lens/lune discriminator.
recording_bridge_copy_circle_region :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    if bridge.payload_mode > u8(Circle_Region_Kind.Lune) {
        return false
    }
    action^.payload = Recording_Circle_Region_Payload{
        first_center = bridge.position,
        second_center = bridge.second_position,
        first_radius = bridge.radius,
        second_radius = bridge.data[0],
        kind = Circle_Region_Kind(bridge.payload_mode),
        duration = bridge.duration,
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Circle_Region)
}

// Copy a validated bounded label source from the Julia transfer value.
recording_bridge_copy_label :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Label_Payload{
        position = bridge.position,
        source = bridge.label_source,
        source_length = bridge.label_length,
        duration = bridge.duration,
        brush = bridge.brush,
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Label)
}

// Copy the complete resolved parabola and integrated instrument geometry.
recording_bridge_copy_parabola :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Parabola_Payload{
        vertex = bridge.position,
        focal_distance = bridge.data[0],
        rotation = bridge.data[1],
        parameter_start = bridge.data[2],
        parameter_finish = bridge.data[3],
        draw_parameter = bridge.data[4],
        link_length = bridge.data[5],
        duration = bridge.data[6],
        brush = bridge.data[7],
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Parabola)
}

// Copy branch selection and the exact hyperbola carriage rail.
recording_bridge_copy_hyperbola :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    if bridge.payload_mode > u8(Hyperbola_Branches.Negative) {
        return false
    }
    action^.payload = Recording_Hyperbola_Payload{
        branches = Hyperbola_Branches(bridge.payload_mode),
        center = bridge.position,
        semimajor = bridge.data[0],
        semiminor = bridge.data[1],
        rotation = bridge.data[2],
        parameter_start = bridge.data[3],
        parameter_finish = bridge.data[4],
        draw_parameter = bridge.data[5],
        rail_half_length = bridge.data[6],
        duration = bridge.data[7],
        brush = bridge.data[8],
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Hyperbola)
}

// Copy a temporary pen highlight's effective endpoints and timing.
recording_bridge_copy_pen_highlight :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Pen_Highlight_Payload{
        start_position = bridge.position,
        end_position = bridge.second_position,
        tool_length = bridge.radius,
        tool_angle = bridge.start_theta,
        duration = bridge.duration,
        color_packed = bridge.color_packed,
    }
    return recording_bridge_unused_fields_zero(bridge, .Pen_Highlight)
}

// Copy the compass highlight's resolved start point, signed angle, and fill.
recording_bridge_copy_compass_highlight :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Compass_Highlight_Payload{
        center = bridge.position,
        start_position = bridge.second_position,
        angle = bridge.sweep_theta,
        radius = bridge.radius,
        duration = bridge.duration,
        color_packed = bridge.color_packed,
        filled = bridge.filled,
    }
    return recording_bridge_unused_fields_zero(bridge, .Compass_Highlight)
}

// Copy one transform payload after validating kind and orientation flags.
recording_bridge_copy_transform :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    if bridge.payload_mode > u8(Transform_Kind.Reflect) ||
       bridge.payload_flags > 1 {
        return false
    }
    action^.payload = Recording_Transform_Payload{
        host_identity = bridge.reference_identity,
        kind = Transform_Kind(bridge.payload_mode),
        oriented = bridge.payload_flags == 1,
        displacement = bridge.position,
        axis_a = bridge.second_position,
        axis_b = bridge.axis_b,
        angle = bridge.data[0],
        duration = bridge.data[1],
    }
    return recording_bridge_unused_fields_zero(bridge, .Transform)
}

// Copy one visibility control action from the flat bridge transfer.
recording_bridge_copy_visibility :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Visibility_Payload{}
    return recording_bridge_unused_fields_zero(bridge, action^.kind)
}

// Copy one clear control action from the flat bridge transfer.
recording_bridge_copy_clear :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Clear_Payload{}
    return recording_bridge_unused_fields_zero(bridge, .Clear)
}

// Copy one wait control action from the flat bridge transfer.
recording_bridge_copy_wait :: proc(
    bridge: Recording_Action_Bridge, action: ^Recording_Action) -> bool {
    action^.payload = Recording_Wait_Payload{
        duration = bridge.duration,
    }
    return recording_bridge_unused_fields_zero(bridge, .Wait)
}

// Reject every flat-transfer field not assigned to its selected payload type.
recording_bridge_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    return recording_bridge_common_unused_fields_zero(bridge, kind) &&
        recording_bridge_kind_unused_fields_zero(bridge, kind)
}

// Reject flat fields unused by every payload kind.
recording_bridge_common_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    return recording_bridge_label_fields_zero(bridge, kind) &&
        recording_bridge_position_fields_zero(bridge, kind) &&
        recording_bridge_geometry_fields_zero(bridge, kind) &&
        recording_bridge_style_fields_zero(bridge, kind)
}

// Require the source bytes and length to be used only by a valid label payload.
recording_bridge_label_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    label_source := bridge.label_source
    if kind != .Label {
        return bridge.label_length == 0 &&
            recording_zero_bytes(label_source[:])
    }
    return bridge.label_length > 0 &&
        bridge.label_length <= RECORDING_LABEL_SOURCE_MAX_BYTES &&
        recording_zero_bytes(label_source[int(bridge.label_length):])
}

// Reject position fields that are not consumed by the selected action kind.
recording_bridge_position_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    position_used := kind == .Point || kind == .Line || kind == .Circle ||
        kind == .Cycloid || kind == .Trochoid || kind == .Polygon ||
        kind == .Circle_Region || kind == .Transform || kind == .Label ||
        kind == .Parabola || kind == .Hyperbola ||
        kind == .Pen_Highlight || kind == .Compass_Highlight
    second_used := kind == .Line || kind == .Cycloid || kind == .Polygon ||
        kind == .Circle_Region || kind == .Transform ||
        kind == .Pen_Highlight || kind == .Compass_Highlight
    return (position_used ||
        recording_position_is_zero(bridge.position)) &&
        (second_used ||
        recording_position_is_zero(bridge.second_position))
}

// Reject radii and angles that are unused by the selected action kind.
recording_bridge_geometry_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    if kind != .Circle && kind != .Circle_Region &&
       kind != .Compass_Highlight && kind != .Pen_Highlight &&
       bridge.radius != 0 {
        return false
    }
    if kind != .Circle && kind != .Pen_Highlight && bridge.start_theta != 0 {
        return false
    }
    if kind != .Circle && kind != .Compass_Highlight &&
       (bridge.sweep_theta != 0 || bridge.filled) {
        return false
    }
    return true
}

// Reject style and duration fields that are unused by the selected action kind.
recording_bridge_style_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    if kind != .Point && kind != .Line && kind != .Circle &&
       kind != .Cycloid && kind != .Trochoid && kind != .Polygon &&
       kind != .Circle_Region && kind != .Label &&
       kind != .Parabola && kind != .Hyperbola &&
       kind != .Pen_Highlight && kind != .Compass_Highlight &&
       (bridge.brush != 0 || bridge.color_packed != 0) {
        return false
    }
    if kind != .Point && kind != .Line && kind != .Circle &&
       kind != .Circle_Region && kind != .Label &&
       kind != .Pen_Highlight && kind != .Compass_Highlight &&
       kind != .Wait && bridge.duration != 0 {
        return false
    }
    return true
}

// Reject fields unused by the selected curve, transform, or primitive payload.
recording_bridge_kind_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge, kind: Action_Kind) -> bool {
    switch kind {
    case .Cycloid:
        return recording_bridge_cycloid_unused_fields_zero(bridge)
    case .Trochoid:
        return recording_bridge_trochoid_unused_fields_zero(bridge)
    case .Polygon:
        return recording_bridge_polygon_unused_fields_zero(bridge)
    case .Circle_Region:
        return recording_bridge_circle_region_unused_fields_zero(bridge)
    case .Label:
        return recording_bridge_label_unused_fields_zero(bridge)
    case .Parabola:
        return recording_bridge_parabola_unused_fields_zero(bridge)
    case .Hyperbola:
        return recording_bridge_hyperbola_unused_fields_zero(bridge)
    case .Pen_Highlight:
        return recording_bridge_pen_highlight_unused_fields_zero(bridge)
    case .Compass_Highlight:
        return recording_bridge_compass_highlight_unused_fields_zero(bridge)
    case .Transform:
        return recording_bridge_transform_unused_fields_zero(bridge)
    case .Point, .Line, .Circle:
        return recording_bridge_noncurve_data_zero(bridge)
    case .Hide, .Show, .Clear, .Wait:
        return recording_bridge_noncurve_data_zero(bridge)
    }
    return false
}

// Require the bounded label bytes to be the only nonzero payload extension.
recording_bridge_label_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data == [10]f32{} && bridge.reference_identity == 0 &&
        bridge.payload_flags == 0 && bridge.payload_mode == 0 &&
        recording_position_is_zero(bridge.second_position) &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.radius == 0 && bridge.start_theta == 0 &&
        bridge.sweep_theta == 0 && !bridge.filled
}

// Require only the eight defined parabola payload values.
recording_bridge_parabola_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data[8] == 0 && bridge.data[9] == 0 &&
        bridge.reference_identity == 0 && bridge.payload_flags == 0 &&
        bridge.payload_mode == 0 &&
        recording_position_is_zero(bridge.second_position) &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.radius == 0 && bridge.start_theta == 0 &&
        bridge.sweep_theta == 0 && !bridge.filled
}

// Require only the nine defined hyperbola payload values and branch enum.
recording_bridge_hyperbola_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data[9] == 0 && bridge.reference_identity == 0 &&
        bridge.payload_flags == 0 &&
        recording_position_is_zero(bridge.second_position) &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.radius == 0 && bridge.start_theta == 0 &&
        bridge.sweep_theta == 0 && !bridge.filled
}

// Require only the two positions and style needed by a pen highlight.
recording_bridge_pen_highlight_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data == [10]f32{} && bridge.reference_identity == 0 &&
        bridge.payload_flags == 0 && bridge.payload_mode == 0 &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.sweep_theta == 0 && bridge.brush == 0 && !bridge.filled
}

// Require only the compass highlight's radius, signed sweep, and fill flag.
recording_bridge_compass_highlight_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data == [10]f32{} && bridge.reference_identity == 0 &&
        bridge.payload_flags == 0 && bridge.payload_mode == 0 &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.start_theta == 0 && bridge.brush == 0
}

// Require only the eight defined cycloid data slots and rail fields.
recording_bridge_cycloid_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data[8] == 0 && bridge.data[9] == 0 &&
        bridge.reference_identity == 0 && bridge.payload_flags == 0 &&
        bridge.payload_mode == 0 && recording_position_is_zero(bridge.axis_b) &&
        bridge.radius == 0 && bridge.start_theta == 0 &&
        bridge.sweep_theta == 0 && bridge.duration == 0 &&
        bridge.brush == 0 && !bridge.filled
}

// Require only the defined trochoid data slots and center fields.
recording_bridge_trochoid_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.reference_identity == 0 && bridge.payload_flags == 0 &&
        recording_position_is_zero(bridge.second_position) &&
        recording_position_is_zero(bridge.axis_b) && bridge.radius == 0 &&
        bridge.start_theta == 0 && bridge.sweep_theta == 0 &&
        bridge.duration == 0 && bridge.brush == 0 && !bridge.filled
}

// Require only polygon vertex slots, duration, and color in the bridge payload.
recording_bridge_polygon_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    for index in 7..<len(bridge.data) {
        if bridge.data[index] != 0 {
            return false
        }
    }
    return bridge.reference_identity == 0 && bridge.payload_flags == 0 &&
        bridge.payload_mode == 0 && bridge.radius == 0 &&
        bridge.start_theta == 0 && bridge.sweep_theta == 0 &&
        bridge.brush == 0 && !bridge.filled
}

// Require only the two radii, operation mode, and ordered centers for a region.
recording_bridge_circle_region_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    for index in 1..<len(bridge.data) {
        if bridge.data[index] != 0 {
            return false
        }
    }
    return bridge.reference_identity == 0 && bridge.payload_flags == 0 &&
        recording_position_is_zero(bridge.axis_b) &&
        bridge.start_theta == 0 && bridge.sweep_theta == 0 &&
        bridge.brush == 0 && !bridge.filled
}

// Require only the first two transform data slots and stored motion fields.
recording_bridge_transform_unused_fields_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    for index in 2..<len(bridge.data) {
        if bridge.data[index] != 0 {
            return false
        }
    }
    return bridge.radius == 0 && bridge.start_theta == 0 &&
        bridge.sweep_theta == 0 && bridge.duration == 0 &&
        bridge.brush == 0 && bridge.color_packed == 0 && !bridge.filled
}

// Require primitive and control actions to leave curve and transform fields zero.
recording_bridge_noncurve_data_zero :: proc(
    bridge: Recording_Action_Bridge) -> bool {
    return bridge.data == [10]f32{} && bridge.reference_identity == 0 &&
        bridge.payload_flags == 0 && bridge.payload_mode == 0 &&
        recording_position_is_zero(bridge.axis_b)
}

// Copy duration and visual style from the active typed payload.
recording_action_values :: proc(
    action: Recording_Action) -> Recording_Action_Values {
    switch payload in action.payload {
    case Recording_Point_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Line_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Circle_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Cycloid_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Trochoid_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Polygon_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Circle_Region_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Label_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Parabola_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Hyperbola_Payload:
        return {
            duration = payload.duration,
            brush = payload.brush,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Pen_Highlight_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Compass_Highlight_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = payload.color_packed,
            valid = true,
        }
    case Recording_Transform_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = 0,
            valid = true,
        }
    case Recording_Wait_Payload:
        return {
            duration = payload.duration,
            brush = 0,
            color_packed = 0,
            valid = true,
        }
    case Recording_Visibility_Payload, Recording_Clear_Payload:
        return {
            duration = 0,
            brush = 0,
            color_packed = 0,
            valid = true,
        }
    }
    return {
        duration = 0,
        brush = 0,
        color_packed = 0,
        valid = false,
    }
}

// Test that all bytes in one unused encoded suffix are canonical zero.
recording_zero_bytes :: proc(bytes: []u8) -> bool {
    for value in bytes {
        if value != 0 {
            return false
        }
    }
    return true
}

// Check identity membership without retaining native entity IDs.
recording_identity_contains :: proc(identities: []u64, identity: u64) -> bool {
    for candidate in identities {
        if candidate == identity {
            return true
        }
    }
    return false
}

// Require finite coordinates in one stored position.
recording_action_positions_finite :: proc(position: geometry.Vector3) -> bool {
    return recording_scalar_finite(position[0]) &&
        recording_scalar_finite(position[1]) &&
        recording_scalar_finite(position[2])
}

// Check the zero position used for unused geometry fields.
recording_position_is_zero :: proc(position: geometry.Vector3) -> bool {
    return position[0] == 0 && position[1] == 0 && position[2] == 0
}

// Restrict durations to finite nonnegative seconds.
recording_duration_valid :: proc(duration: f32) -> bool {
    return recording_scalar_finite(duration) && duration >= 0
}

// Require a finite positive effective brush value.
recording_style_valid :: proc(brush: f32) -> bool {
    return recording_scalar_finite(brush) && brush > 0
}

// Check one finite scalar used by copied action geometry.
recording_scalar_finite :: proc(value: f32) -> bool {
    return !math.is_nan(value) && !math.is_inf(value)
}

// Store one unsigned 16-bit value in little-endian order.
recording_write_u16 :: proc(destination: []u8, offset: int, value: u16) {
    destination[offset] = u8(value)
    destination[offset + 1] = u8(value >> 8)
}

// Store one unsigned 32-bit value in little-endian order.
recording_write_u32 :: proc(destination: []u8, offset: int, value: u32) {
    for index in 0..<4 {
        destination[offset + index] = u8(value >> u32(index * 8))
    }
}

// Store one unsigned 64-bit value in little-endian order.
recording_write_u64 :: proc(destination: []u8, offset: int, value: u64) {
    for index in 0..<8 {
        destination[offset + index] = u8(value >> u64(index * 8))
    }
}

// Store one IEEE-754 value by its exact 32-bit representation.
recording_write_f32 :: proc(destination: []u8, offset: int, value: f32) {
    recording_write_u32(destination, offset, transmute(u32)value)
}

// Store one three-component geometry value.
recording_write_vector :: proc(
    destination: []u8, offset: int, value: geometry.Vector3) {
    recording_write_f32(destination, offset, value[0])
    recording_write_f32(destination, offset + 4, value[1])
    recording_write_f32(destination, offset + 8, value[2])
}

// Read one unsigned 16-bit value in little-endian order.
recording_read_u16 :: proc(source: []u8, offset: int) -> u16 {
    return u16(source[offset]) | u16(source[offset + 1]) << 8
}

// Read one unsigned 32-bit value in little-endian order.
recording_read_u32 :: proc(source: []u8, offset: int) -> u32 {
    value := u32(0)
    for index in 0..<4 {
        value |= u32(source[offset + index]) << u32(index * 8)
    }
    return value
}

// Read one unsigned 64-bit value in little-endian order.
recording_read_u64 :: proc(source: []u8, offset: int) -> u64 {
    value := u64(0)
    for index in 0..<8 {
        value |= u64(source[offset + index]) << u64(index * 8)
    }
    return value
}

// Read one IEEE-754 value from its exact 32-bit representation.
recording_read_f32 :: proc(source: []u8, offset: int) -> f32 {
    return transmute(f32)recording_read_u32(source, offset)
}

// Read one three-component geometry value.
recording_read_vector :: proc(source: []u8, offset: int) -> geometry.Vector3 {
    return {
        recording_read_f32(source, offset),
        recording_read_f32(source, offset + 4),
        recording_read_f32(source, offset + 8),
    }
}
