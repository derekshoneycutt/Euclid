package shapemodel

import "core:unicode/utf8"
import "core:math"
import color "../../core/color"
import geometry "../../core/geometry"

Color :: color.Color_RGBA8
Vector3 :: geometry.Vector3

MAX_SHAPE_ENTITIES :: MAX_SHAPESPOINTS
MAX_SHAPE_VERTEX_REFERENCES :: MAX_SHAPE_ENTITIES
MAX_SHAPE_CONSTRAINTS :: MAX_SHAPESCONSTRAINTS
MAX_SHAPE_LABEL_SOURCE_BYTES :: 256
MAX_SHAPE_LABEL_TOTAL_BYTES :: 32 * 1024
SHAPE_ENTITY_INVALID_SLOT :: u32(0)
SHAPE_ENTITY_INVALID_GENERATION :: u32(0)

// Report bounded shape-world operation outcomes without bridge coupling.
Shape_World_Status :: enum {
    Ok,
    Invalid_Argument,
    Illegal_State,
    Not_Found,
    Already_Present,
    Out_Of_Capacity,
    Invalid_Utf8,
    Unsupported_Mime,
}

// Identify one entity slot across animation-suffix reuse.
Shape_Entity :: struct {
    slot: u32,
    generation: u32,
}

// Own append-only entity identities with one frozen baseline prefix.
Shape_Registry :: struct {
    generations: [MAX_SHAPE_ENTITIES]u32,
    entity_count: u32,
    animation_entity_start: u32,
    baseline_frozen: bool,
}

// Store one optional component densely with constant-time entity membership.
Shape_Component_Set :: struct($Value: typeid) {
    sparse: [MAX_SHAPE_ENTITIES]u16,
    entities: [MAX_SHAPE_ENTITIES]Shape_Entity,
    values: [MAX_SHAPE_ENTITIES]Value,
    count: u16,
    animation_start: u16,
    baseline_frozen: bool,
}

// Hold current and previous world positions for one transform-bearing entity.
Shape_Transform :: struct {
    position: Vector3,
    previous_position: Vector3,
}

// Hold unit local-to-world rotations; world rotations compose on the left.
// Identity is 1, not zero; the bridge transports explicit XYZW components.
Shape_Orientation :: struct {
    orientation: quaternion128,
    previous_orientation: quaternion128,
}

// Hold current and previous parameters for one mutable planar arc.
Shape_Arc :: struct {
    radius: f32,
    start_theta: f32,
    sweep_theta: f32,
    previous_radius: f32,
    previous_start_theta: f32,
    previous_sweep_theta: f32,
}

// Select the Boolean operation represented by one bounded two-circle region.
Shape_Circle_Region_Operation :: enum u8 {
    Intersection,
    Difference,
}

// Hold the immutable operation and radii for one two-circle filled region.
Shape_Circle_Region :: struct {
    operation: Shape_Circle_Region_Operation,
    first_radius: f32,
    second_radius: f32,
}

// Select whether the rolling circle travels outside or inside the fixed circle.
Shape_Trochoid_Mode :: enum u8 {
    External,
    Internal,
}

// Hold current and previous parameters for one mutable planar trochoid.
Shape_Trochoid :: struct {
    mode: Shape_Trochoid_Mode,
    fixed_radius: f32,
    rolling_radius: f32,
    tracer_distance: f32,
    tracer_phase: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    previous_fixed_radius: f32,
    previous_rolling_radius: f32,
    previous_tracer_distance: f32,
    previous_tracer_phase: f32,
    previous_rotation: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_draw_parameter: f32,
}

// Hold current and previous parameters for the permanent two-ring trochoid guide.
Shape_Trochoid_Tool :: struct {
    mode: Shape_Trochoid_Mode,
    fixed_radius: f32,
    rolling_radius: f32,
    parameter: f32,
    rotation: f32,
    orientation_phase: f32,
    previous_fixed_radius: f32,
    previous_rolling_radius: f32,
    previous_parameter: f32,
    previous_rotation: f32,
    previous_orientation_phase: f32,
}

// Hold current and previous parameters for one mutable line-rolling cycloid.
Shape_Cycloid :: struct {
    rolling_radius: f32,
    tracer_distance: f32,
    tracer_phase: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    previous_rolling_radius: f32,
    previous_tracer_distance: f32,
    previous_tracer_phase: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_draw_parameter: f32,
}

// Hold current and previous parameters for the permanent line-and-circle guide.
Shape_Cycloid_Tool :: struct {
    rolling_radius: f32,
    parameter_start: f32,
    parameter_finish: f32,
    parameter: f32,
    orientation_phase: f32,
    previous_rolling_radius: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_parameter: f32,
    previous_orientation_phase: f32,
}

// Hold current and previous parameters for one mutable analytic parabola.
Shape_Parabola :: struct {
    focal_distance: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    previous_focal_distance: f32,
    previous_rotation: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_draw_parameter: f32,
}

// Select intrinsic hyperbola branches; None is reserved for inactive tool contact.
Hyperbola_Branches :: enum i32 {
    None = -1,
    Both = 0,
    Positive = 1,
    Negative = 2,
}

// Hold immutable ink selection and mutable common geometry for one hyperbola.
Shape_Hyperbola :: struct {
    branches: Hyperbola_Branches,
    semimajor: f32,
    semiminor: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    draw_parameter: f32,
    previous_semimajor: f32,
    previous_semiminor: f32,
    previous_rotation: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_draw_parameter: f32,
}

// Hold the mutable pose and linkage dimensions for the permanent parabola tool.
Shape_Parabola_Tool :: struct {
    focal_distance: f32,
    link_length: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    parameter: f32,
    active: bool,
    previous_focal_distance: f32,
    previous_link_length: f32,
    previous_rotation: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_parameter: f32,
}

// Hold the mutable pose and finite rail extent for the permanent hyperbola tool.
Shape_Hyperbola_Tool :: struct {
    semimajor: f32,
    semiminor: f32,
    rotation: f32,
    parameter_start: f32,
    parameter_finish: f32,
    parameter: f32,
    rail_half_length: f32,
    active_branches: Hyperbola_Branches,
    previous_semimajor: f32,
    previous_semiminor: f32,
    previous_rotation: f32,
    previous_parameter_start: f32,
    previous_parameter_finish: f32,
    previous_parameter: f32,
    previous_rail_half_length: f32,
}

// Hold canonical presentation state for one renderable entity.
Shape_Render_Style :: struct {
    color: Color,
    active_color: Maybe(Color),
    brush_size: f32,
    visible: bool,
}

// Select one active subfeature only for entities whose behavior requires it.
Shape_Active_Feature :: struct {
    index: u16,
}

// Distinguish the immutable topology payload owned by one shape entity.
Shape_Geometry_Kind :: enum u8 {
    Point,
    Line,
    Arc,
    Filled_Arc,
    Circle_Region,
    Trochoid,
    Trochoid_Tool,
    Cycloid,
    Cycloid_Tool,
    Parabola,
    Hyperbola,
    Parabola_Tool,
    Hyperbola_Tool,
    Polygon,
    Pen,
    Compass,
}

// Name both transform entities required by one line.
Shape_Line_Geometry :: struct {
    first: Shape_Entity,
    second: Shape_Entity,
}

// Mark one host whose mutable parameters live in the arc component set.
Shape_Arc_Geometry :: struct {}

// Name both circle-center transforms required by one filled region.
Shape_Circle_Region_Geometry :: struct {
    first_center: Shape_Entity,
    second_center: Shape_Entity,
    value: Shape_Circle_Region,
}

// Mark one host whose mutable parameters live in the trochoid component set.
Shape_Trochoid_Geometry :: struct {}

// Mark one host whose mutable parameters live in the trochoid-tool component set.
Shape_Trochoid_Tool_Geometry :: struct {}

// Name both immutable endpoint references required by one cycloid rail.
Shape_Cycloid_Geometry :: struct {
    first: Shape_Entity,
    second: Shape_Entity,
}

// Name both immutable endpoint references required by one cycloid guide.
Shape_Cycloid_Tool_Geometry :: struct {
    first: Shape_Entity,
    second: Shape_Entity,
}

// Locate one immutable ordered polygon span in the world reference pool.
Shape_Polygon_Geometry :: struct {
    first_vertex: u16,
    vertex_count: u16,
}

// Name both transform entities required by one pen.
Shape_Pen_Geometry :: struct {
    joint1: Shape_Entity,
    joint2: Shape_Entity,
}

// Name all transform entities required by one compass.
Shape_Compass_Geometry :: struct {
    joint1: Shape_Entity,
    pivot: Shape_Entity,
    joint2: Shape_Entity,
}

// Store one immutable kind-valid geometry payload.
Shape_Geometry :: struct {
    kind: Shape_Geometry_Kind,
    payload: struct #raw_union {
        line: Shape_Line_Geometry,
        arc: Shape_Arc_Geometry,
        circle_region: Shape_Circle_Region_Geometry,
        trochoid: Shape_Trochoid_Geometry,
        trochoid_tool: Shape_Trochoid_Tool_Geometry,
        cycloid: Shape_Cycloid_Geometry,
        cycloid_tool: Shape_Cycloid_Tool_Geometry,
        parabola: struct {},
        hyperbola: struct {},
        parabola_tool: struct {},
        hyperbola_tool: struct {},
        polygon: Shape_Polygon_Geometry,
        pen: Shape_Pen_Geometry,
        compass: Shape_Compass_Geometry,
    },
}

// Identify the canonical source language for one geometric annotation.
Shape_Text_Mime :: enum u8 {
    Text_Plain,
    Text_Latex,
}

// Locate one immutable label source span without retaining an internal pointer.
Shape_Label :: struct {
    mime: Shape_Text_Mime,
    byte_offset: u16,
    byte_count: u16,
    revision: u32,
}

// Own ordered variable-arity polygon topology in one fixed inline pool.
Shape_Vertex_Reference_Store :: struct {
    entities: [MAX_SHAPE_VERTEX_REFERENCES]Shape_Entity,
    count: u16,
    animation_start: u16,
    baseline_frozen: bool,
}

// Own canonical label source bytes in one fixed inline pool.
Shape_Label_Store :: struct {
    bytes: [MAX_SHAPE_LABEL_TOTAL_BYTES]u8,
    byte_count: u16,
    animation_byte_start: u16,
    baseline_frozen: bool,
}

// Select which distance or angle endpoints a correction may move.
Shape_Constraint_Movement_Policy :: enum u8 {
    Move_First,
    Move_Both,
    Move_Second,
}

// Distinguish direct-target constraint payloads without geometry coupling.
Shape_Constraint_Kind :: enum u8 {
    Distance,
    Floor,
    Snap_To_Floor,
    Snap_Point,
    Max_Angle,
    Min_Angle,
    Center_Pivot,
}

// Keep one transform at or above a floor height with optional bounce.
Shape_Floor_Constraint :: struct {
    point: Shape_Entity,
    height: f32,
    bounce: f32,
}

// Snap one transform to a floor height outside the allowed tolerance.
Shape_Snap_To_Floor_Constraint :: struct {
    point: Shape_Entity,
    height: f32,
    allowance: f32,
}

// Snap one transform to an explicit world position.
Shape_Snap_Point_Constraint :: struct {
    point: Shape_Entity,
    position: Vector3,
}

// Preserve one direct endpoint distance under an explicit movement policy.
Shape_Distance_Constraint :: struct {
    first: Shape_Entity,
    second: Shape_Entity,
    length: f32,
    movement: Shape_Constraint_Movement_Policy,
}

// Bound one direct three-transform angle under an explicit movement policy.
Shape_Angle_Constraint :: struct {
    first: Shape_Entity,
    pivot: Shape_Entity,
    second: Shape_Entity,
    limit: f32,
    movement: Shape_Constraint_Movement_Policy,
}

// Keep one pivot at the planar midpoint, optionally selecting an upper hinge.
Shape_Center_Pivot_Constraint :: struct {
    first: Shape_Entity,
    pivot: Shape_Entity,
    second: Shape_Entity,
    limb_length: f32,
}

// Store one kind-valid direct-target constraint payload.
Shape_Constraint :: struct {
    kind: Shape_Constraint_Kind,
    payload: struct #raw_union {
        distance: Shape_Distance_Constraint,
        floor: Shape_Floor_Constraint,
        snap_to_floor: Shape_Snap_To_Floor_Constraint,
        snap_point: Shape_Snap_Point_Constraint,
        angle: Shape_Angle_Constraint,
        center_pivot: Shape_Center_Pivot_Constraint,
    },
    enabled: bool,
}

// Own constraints in stable solver order with one rewindable animation suffix.
Shape_Constraint_Store :: struct {
    values: [MAX_SHAPE_CONSTRAINTS]Shape_Constraint,
    count: u16,
    animation_start: u16,
    baseline_frozen: bool,
}

// Describe all fixed capacities required by one transactional construction.
Shape_Construction_Needs :: struct {
    entities: int,
    transforms: int,
    arcs: int,
    trochoids: int,
    trochoid_tools: int,
    cycloids: int,
    cycloid_tools: int,
    parabolas: int,
    hyperbolas: int,
    parabola_tools: int,
    hyperbola_tools: int,
    render_styles: int,
    active_features: int,
    geometries: int,
    labels: int,
    label_bytes: int,
    vertex_references: int,
    constraints: int,
}

// Identify one standalone point entity.
Shape_Point_Handle :: struct {
    entity: Shape_Entity,
}

// Identify one standalone label entity.
Shape_Label_Handle :: struct {
    entity: Shape_Entity,
}

// Identify a line host and both endpoint transforms.
Shape_Line_Handle :: struct {
    shape: Shape_Entity,
    first: Shape_Entity,
    second: Shape_Entity,
}

// Identify one arc host whose transform is its center.
Shape_Arc_Handle :: struct {
    shape: Shape_Entity,
}

// Identify one region host and its two circle-center transforms.
Shape_Circle_Region_Handle :: struct {
    shape: Shape_Entity,
    first_center: Shape_Entity,
    second_center: Shape_Entity,
}

// Identify one trochoid host whose transform is its fixed center.
Shape_Trochoid_Handle :: struct {
    shape: Shape_Entity,
}

// Identify the permanent trochoid-guide host whose transform is its fixed center.
Shape_Trochoid_Tool_Handle :: struct {
    shape: Shape_Entity,
}

// Identify one cycloid host and its two literal rail endpoints.
Shape_Cycloid_Handle :: struct {
    shape: Shape_Entity,
    first: Shape_Entity,
    second: Shape_Entity,
}

// Identify the permanent cycloid guide and its two literal rail endpoints.
Shape_Cycloid_Tool_Handle :: struct {
    shape: Shape_Entity,
    first: Shape_Entity,
    second: Shape_Entity,
}

// Identify one variable-arity polygon host.
Shape_Polygon_Handle :: struct {
    shape: Shape_Entity,
}

// Identify one triangle host and its three ordered vertices.
Shape_Triangle_Handle :: struct {
    shape: Shape_Entity,
    first: Shape_Entity,
    second: Shape_Entity,
    third: Shape_Entity,
}

// Identify one square host and its four ordered vertices.
Shape_Square_Handle :: struct {
    shape: Shape_Entity,
    vertices: [4]Shape_Entity,
}

// Identify one pentagon host and its five ordered vertices.
Shape_Pentagon_Handle :: struct {
    shape: Shape_Entity,
    vertices: [5]Shape_Entity,
}

// Identify one pen host and its direct geometry references.
Shape_Pen_Handle :: struct {
    shape: Shape_Entity,
    joint1: Shape_Entity,
    joint2: Shape_Entity,
    length_constraint: u16,
    joint1_floor_constraint: u16,
    joint2_floor_constraint: u16,
    joint1_lock_constraint: u16,
    joint2_lock_constraint: u16,
}

// Identify one compass host and its direct geometry references.
Shape_Compass_Handle :: struct {
    shape: Shape_Entity,
    joint1: Shape_Entity,
    pivot: Shape_Entity,
    joint2: Shape_Entity,
    center_pivot_constraint: u16,
    limb1_length_constraint: u16,
    limb2_length_constraint: u16,
    joint1_floor_constraint: u16,
    pivot_floor_constraint: u16,
    joint2_floor_constraint: u16,
    joint1_lock_constraint: u16,
    joint2_lock_constraint: u16,
}

// Hold the first bounded canonical world slice during the shape migration.
Shape_World :: struct {
    draw_cache: Shapes_Draw_Cache,
    registry: Shape_Registry,
    transforms: Shape_Component_Set(Shape_Transform),
    orientations: Shape_Component_Set(Shape_Orientation),
    arcs: Shape_Component_Set(Shape_Arc),
    trochoids: Shape_Component_Set(Shape_Trochoid),
    trochoid_tools: Shape_Component_Set(Shape_Trochoid_Tool),
    cycloids: Shape_Component_Set(Shape_Cycloid),
    cycloid_tools: Shape_Component_Set(Shape_Cycloid_Tool),
    parabolas: Shape_Component_Set(Shape_Parabola),
    hyperbolas: Shape_Component_Set(Shape_Hyperbola),
    parabola_tools: Shape_Component_Set(Shape_Parabola_Tool),
    hyperbola_tools: Shape_Component_Set(Shape_Hyperbola_Tool),
    render_styles: Shape_Component_Set(Shape_Render_Style),
    active_features: Shape_Component_Set(Shape_Active_Feature),
    geometries: Shape_Component_Set(Shape_Geometry),
    labels: Shape_Component_Set(Shape_Label),
    vertex_references: Shape_Vertex_Reference_Store,
    label_store: Shape_Label_Store,
    constraints: Shape_Constraint_Store,
}

// Validate one complete mutable arc value before publication or mutation.
shape_arc_is_valid :: proc(arc: Shape_Arc) -> bool {
    return arc.radius >= 0 && !math.is_nan(arc.radius) && !math.is_inf(arc.radius) &&
        !math.is_nan(arc.start_theta) && !math.is_inf(arc.start_theta) &&
        !math.is_nan(arc.sweep_theta) && !math.is_inf(arc.sweep_theta)
}

// Validate one complete two-circle region value before publication or mutation.
shape_circle_region_is_valid :: proc(region: Shape_Circle_Region) -> bool {
    return region.first_radius > 0 && region.second_radius > 0 &&
        shape_scalar_is_finite(region.first_radius) &&
        shape_scalar_is_finite(region.second_radius)
}

// Return whether one scalar is finite.
shape_scalar_is_finite :: #force_inline proc(value: f32) -> bool {
    return !math.is_nan(value) && !math.is_inf(value)
}

// Return whether a frontier lies in one directed closed parameter interval.
shape_parameter_is_in_directed_domain :: proc(
    start, finish, parameter: f32) -> bool {
    if finish > start {
        return parameter >= start && parameter <= finish
    }
    return parameter <= start && parameter >= finish
}

// Validate one complete mutable trochoid value before publication or mutation.
shape_trochoid_is_valid :: proc(value: Shape_Trochoid) -> bool {
    finite := shape_scalar_is_finite(value.fixed_radius) &&
        shape_scalar_is_finite(value.rolling_radius) &&
        shape_scalar_is_finite(value.tracer_distance) &&
        shape_scalar_is_finite(value.tracer_phase) &&
        shape_scalar_is_finite(value.rotation) &&
        shape_scalar_is_finite(value.parameter_start) &&
        shape_scalar_is_finite(value.parameter_finish) &&
        shape_scalar_is_finite(value.draw_parameter)
    if !finite || value.fixed_radius <= 0 || value.rolling_radius <= 0 ||
        value.tracer_distance < 0 || value.parameter_start == value.parameter_finish {
        return false
    }
    if value.mode == .Internal && value.fixed_radius <= value.rolling_radius {
        return false
    }
    return shape_parameter_is_in_directed_domain(
        value.parameter_start, value.parameter_finish, value.draw_parameter)
}

// Validate one complete mutable two-ring guide value before publication or mutation.
shape_trochoid_tool_is_valid :: proc(value: Shape_Trochoid_Tool) -> bool {
    finite := shape_scalar_is_finite(value.fixed_radius) &&
        shape_scalar_is_finite(value.rolling_radius) &&
        shape_scalar_is_finite(value.parameter) &&
        shape_scalar_is_finite(value.rotation) &&
        shape_scalar_is_finite(value.orientation_phase)
    if !finite || value.fixed_radius <= 0 || value.rolling_radius <= 0 {
        return false
    }
    return value.mode != .Internal || value.fixed_radius > value.rolling_radius
}

// Validate one complete mutable cycloid scalar description.
shape_cycloid_is_valid :: proc(value: Shape_Cycloid) -> bool {
    finite := shape_scalar_is_finite(value.rolling_radius) &&
        shape_scalar_is_finite(value.tracer_distance) &&
        shape_scalar_is_finite(value.tracer_phase) &&
        shape_scalar_is_finite(value.parameter_start) &&
        shape_scalar_is_finite(value.parameter_finish) &&
        shape_scalar_is_finite(value.draw_parameter)
    return finite && value.rolling_radius > 0 && value.tracer_distance >= 0 &&
        value.parameter_start != value.parameter_finish &&
        shape_parameter_is_in_directed_domain(value.parameter_start,
            value.parameter_finish, value.draw_parameter)
}

// Validate one complete mutable cycloid-guide scalar description.
shape_cycloid_tool_is_valid :: proc(value: Shape_Cycloid_Tool) -> bool {
    finite := shape_scalar_is_finite(value.rolling_radius) &&
        shape_scalar_is_finite(value.parameter_start) &&
        shape_scalar_is_finite(value.parameter_finish) &&
        shape_scalar_is_finite(value.parameter) &&
        shape_scalar_is_finite(value.orientation_phase)
    return finite && value.rolling_radius > 0 &&
        value.parameter_start != value.parameter_finish &&
        shape_parameter_is_in_directed_domain(value.parameter_start,
            value.parameter_finish, value.parameter)
}

// Validate one parabola domain and frontier, including its nonflat diamond limit.
shape_parabola_is_valid :: proc(value: Shape_Parabola) -> bool {
    if value.focal_distance <= 0 ||
        !shape_scalar_is_finite(value.focal_distance) ||
        !shape_scalar_is_finite(value.rotation) ||
        !shape_scalar_is_finite(value.parameter_start) ||
        !shape_scalar_is_finite(value.parameter_finish) ||
        !shape_scalar_is_finite(value.draw_parameter) ||
        value.parameter_start == value.parameter_finish {
        return false
    }
    return shape_parameter_is_in_directed_domain(
        value.parameter_start, value.parameter_finish, value.draw_parameter)
}

// Reject unknown selection values and empty selections on constructed shapes.
hyperbola_branches_are_valid :: proc(
    value: Hyperbola_Branches, allow_none := false) -> bool {
    return value == .Both || value == .Positive || value == .Negative ||
        (allow_none && value == .None)
}

// Select one analytic sign without changing the paired apparatus geometry.
hyperbola_branch_is_selected :: proc(value: Hyperbola_Branches, branch: i32) -> bool {
    return value == .Both || (value == .Positive && branch == 1) ||
        (value == .Negative && branch == -1)
}

// Validate a complete hyperbola and its common finite directed frontier.
shape_hyperbola_is_valid :: proc(value: Shape_Hyperbola) -> bool {
    if !hyperbola_branches_are_valid(value.branches) ||
        value.semimajor <= 0 || value.semiminor <= 0 ||
        !shape_scalar_is_finite(value.semimajor) ||
        !shape_scalar_is_finite(value.semiminor) ||
        !shape_scalar_is_finite(value.rotation) ||
        !shape_scalar_is_finite(value.parameter_start) ||
        !shape_scalar_is_finite(value.parameter_finish) ||
        !shape_scalar_is_finite(value.draw_parameter) ||
        value.parameter_start == value.parameter_finish ||
        max(math.abs(value.parameter_start), math.abs(value.parameter_finish)) > 4 {
        return false
    }
    return shape_parameter_is_in_directed_domain(
        value.parameter_start, value.parameter_finish, value.draw_parameter)
}

// Validate an Inwards-inspired tool whose fixed links remain nondegenerate.
shape_parabola_tool_is_valid :: proc(value: Shape_Parabola_Tool) -> bool {
    if value.focal_distance <= 0 || value.link_length <= 0 ||
        !shape_scalar_is_finite(value.focal_distance) ||
        !shape_scalar_is_finite(value.link_length) ||
        !shape_scalar_is_finite(value.rotation) ||
        !shape_scalar_is_finite(value.parameter_start) ||
        !shape_scalar_is_finite(value.parameter_finish) ||
        !shape_scalar_is_finite(value.parameter) ||
        value.parameter_start == value.parameter_finish ||
        !shape_parameter_is_in_directed_domain(
            value.parameter_start, value.parameter_finish, value.parameter) {
        return false
    }
    extent := max(math.abs(value.parameter_start), math.abs(value.parameter_finish))
    half_diagonal := value.focal_distance * math.sqrt(1 + extent * extent)
    return value.link_length > half_diagonal * 1.01
}

// Validate one finite X-rail instrument and guarantee both carriages fit.
shape_hyperbola_tool_is_valid :: proc(value: Shape_Hyperbola_Tool) -> bool {
    if !hyperbola_branches_are_valid(value.active_branches, true) ||
        value.semimajor <= 0 || value.semiminor <= 0 ||
        value.rail_half_length <= 0 ||
        !shape_scalar_is_finite(value.semimajor) ||
        !shape_scalar_is_finite(value.semiminor) ||
        !shape_scalar_is_finite(value.rail_half_length) ||
        !shape_scalar_is_finite(value.rotation) ||
        !shape_scalar_is_finite(value.parameter_start) ||
        !shape_scalar_is_finite(value.parameter_finish) ||
        !shape_scalar_is_finite(value.parameter) ||
        value.parameter_start == value.parameter_finish ||
        !shape_parameter_is_in_directed_domain(
            value.parameter_start, value.parameter_finish, value.parameter) {
        return false
    }
    extent := max(math.abs(value.parameter_start), math.abs(value.parameter_finish))
    x := value.semimajor * math.cosh(extent)
    y := value.semiminor * math.sinh(extent)
    return x * x + y * y <= value.rail_half_length * value.rail_half_length
}

// Validate a literal two-point rail against one no-slip rolling interval.
shape_cycloid_line_is_valid :: proc(
    first, second: Vector3,
    rolling_radius, parameter_start, parameter_finish: f32) -> bool {
    finite := shape_scalar_is_finite(first.x) && shape_scalar_is_finite(first.y) &&
        shape_scalar_is_finite(first.z) && shape_scalar_is_finite(second.x) &&
        shape_scalar_is_finite(second.y) && shape_scalar_is_finite(second.z)
    if !finite || first.z != second.z {
        return false
    }
    delta_x := second.x - first.x
    delta_y := second.y - first.y
    length_squared := delta_x * delta_x + delta_y * delta_y
    travel := rolling_radius * math.abs(parameter_finish - parameter_start)
    return length_squared > 0 && travel * travel <= length_squared
}

// Invalidate every published packet frontier before canonical world mutation.
shape_world_invalidate_draw_cache :: proc(world: ^Shape_World) {
    if world == nil {
        return
    }
    world.draw_cache.item_count = 0
    world.draw_cache.label_byte_count = 0
    world.draw_cache.polygon_vertex_count = 0
    world.draw_cache.polygon_triangle_count = 0
    world.draw_cache.curve_vertex_count = 0
    world.draw_cache.draw_trochoid_tool = false
    world.draw_cache.draw_cycloid_tool = false
    world.draw_cache.draw_parabola_tool = false
    world.draw_cache.draw_hyperbola_tool = false
    world.draw_cache.draw_pen = false
    world.draw_cache.draw_compass = false
}

// Pack one pointer-free entity identity for bridge and snapshot storage.
shape_entity_pack :: proc(entity: Shape_Entity) -> u64 {
    return u64(entity.generation)<<32 | u64(entity.slot)
}

// Unpack one pointer-free entity identity without asserting its liveness.
shape_entity_unpack :: proc(value: u64) -> Shape_Entity {
    return {
        slot = u32(value & 0xffff_ffff),
        generation = u32(value >> 32),
    }
}

// Return whether one nonzero entity identity resolves in the live registry prefix.
shape_registry_resolves :: proc(
    registry: ^Shape_Registry,
    entity: Shape_Entity) -> bool {
    if registry == nil || entity.slot == SHAPE_ENTITY_INVALID_SLOT ||
        entity.generation == SHAPE_ENTITY_INVALID_GENERATION ||
        entity.slot > registry.entity_count {
        return false
    }
    slot_index := entity.slot - 1
    return registry.generations[slot_index] == entity.generation
}

// Append one entity to the current lifetime suffix.
shape_registry_create :: proc(
    registry: ^Shape_Registry,
    entity: ^Shape_Entity) -> Shape_World_Status {
    if registry == nil || entity == nil {
        return .Invalid_Argument
    }
    if registry.entity_count >= MAX_SHAPE_ENTITIES {
        return .Out_Of_Capacity
    }
    slot_index := registry.entity_count
    generation := registry.generations[slot_index]
    if generation == SHAPE_ENTITY_INVALID_GENERATION {
        generation = 1
        registry.generations[slot_index] = generation
    }
    entity^ = {
        slot = slot_index + 1,
        generation = generation,
    }
    registry.entity_count += 1
    return .Ok
}

// Predict the entity identity that the next append will publish.
shape_registry_next_entity :: proc(
    registry: ^Shape_Registry) -> (Shape_Entity, bool) {
    if registry == nil || registry.entity_count >= MAX_SHAPE_ENTITIES {
        return {}, false
    }
    index := registry.entity_count
    generation := registry.generations[index]
    if generation == SHAPE_ENTITY_INVALID_GENERATION {
        generation = 1
    }
    return {
        slot = index + 1,
        generation = generation,
    }, true
}

// Freeze the current registry prefix as process-lifetime baseline entities.
shape_registry_freeze_baseline :: proc(
    registry: ^Shape_Registry) -> Shape_World_Status {
    if registry == nil {
        return .Invalid_Argument
    }
    if registry.baseline_frozen {
        return .Illegal_State
    }
    registry.animation_entity_start = registry.entity_count
    registry.baseline_frozen = true
    return .Ok
}

// Retire the complete animation suffix and invalidate every retired identity.
shape_registry_rewind_animation :: proc(
    registry: ^Shape_Registry) -> Shape_World_Status {
    if registry == nil {
        return .Invalid_Argument
    }
    if !registry.baseline_frozen {
        return .Illegal_State
    }
    for slot_index in registry.animation_entity_start..<registry.entity_count {
        generation := registry.generations[slot_index] + 1
        if generation == SHAPE_ENTITY_INVALID_GENERATION {
            generation = 1
        }
        registry.generations[slot_index] = generation
    }
    registry.entity_count = registry.animation_entity_start
    return .Ok
}

// Return whether one validated entity owns a value in this component set.
shape_component_contains :: proc(
    set: ^Shape_Component_Set($Value),
    registry: ^Shape_Registry,
    entity: Shape_Entity) -> bool {
    if set == nil || !shape_registry_resolves(registry, entity) {
        return false
    }
    slot_index := entity.slot - 1
    sparse_value := set.sparse[slot_index]
    if sparse_value == 0 {
        return false
    }
    dense_index := int(sparse_value - 1)
    return dense_index < int(set.count) && set.entities[dense_index] == entity
}

// Insert one component while preserving entity construction order.
shape_component_insert :: proc(
    set: ^Shape_Component_Set($Value),
    registry: ^Shape_Registry,
    entity: Shape_Entity,
    value: Value) -> Shape_World_Status {
    if set == nil || registry == nil {
        return .Invalid_Argument
    }
    if !shape_registry_resolves(registry, entity) {
        return .Not_Found
    }
    if shape_component_contains(set, registry, entity) {
        return .Already_Present
    }
    if set.count > 0 && set.entities[set.count - 1].slot > entity.slot {
        return .Illegal_State
    }
    if set.baseline_frozen && entity.slot <= registry.animation_entity_start {
        return .Illegal_State
    }
    if set.count >= MAX_SHAPE_ENTITIES {
        return .Out_Of_Capacity
    }
    dense_index := set.count
    set.entities[dense_index] = entity
    set.values[dense_index] = value
    slot_index := entity.slot - 1
    set.sparse[slot_index] = dense_index + 1
    set.count += 1
    return .Ok
}

// Resolve one immutable component after validating entity identity and membership.
shape_component_get :: proc(
    set: ^Shape_Component_Set($Value),
    registry: ^Shape_Registry,
    entity: Shape_Entity) -> (^Value, bool) {
    if !shape_component_contains(set, registry, entity) {
        return nil, false
    }
    slot_index := entity.slot - 1
    dense_index := set.sparse[slot_index] - 1
    return &set.values[dense_index], true
}

// Resolve one mutable component after validating entity identity and membership.
shape_component_get_mut :: proc(
    set: ^Shape_Component_Set($Value),
    registry: ^Shape_Registry,
    entity: Shape_Entity) -> (^Value, bool) {
    return shape_component_get(set, registry, entity)
}

// Freeze the current dense prefix as baseline component membership.
shape_component_freeze_baseline :: proc(
    set: ^Shape_Component_Set($Value)) -> Shape_World_Status {
    if set == nil {
        return .Invalid_Argument
    }
    if set.baseline_frozen {
        return .Illegal_State
    }
    set.animation_start = set.count
    set.baseline_frozen = true
    return .Ok
}

// Retire the complete dense animation suffix and clear its sparse membership.
shape_component_rewind_animation :: proc(
    set: ^Shape_Component_Set($Value)) -> Shape_World_Status {
    if set == nil {
        return .Invalid_Argument
    }
    if !set.baseline_frozen {
        return .Illegal_State
    }
    for dense_index in set.animation_start..<set.count {
        entity := set.entities[dense_index]
        slot_index := entity.slot - 1
        set.sparse[slot_index] = 0
        set.entities[dense_index] = {}
        set.values[dense_index] = {}
    }
    set.count = set.animation_start
    return .Ok
}

// Return whether one entity is a live transform target in the canonical world.
shape_constraint_target_resolves :: proc(
    world: ^Shape_World,
    entity: Shape_Entity) -> bool {
    return world != nil && shape_component_contains(
        &world.transforms, &world.registry, entity)
}

// Validate every direct target required by one kind-specific constraint payload.
shape_constraint_targets_resolve :: proc(
    world: ^Shape_World,
    constraint: Shape_Constraint) -> bool {
    if world == nil {
        return false
    }
    switch constraint.kind {
    case .Floor:
        return shape_constraint_target_resolves(world, constraint.payload.floor.point)
    case .Snap_To_Floor:
        return shape_constraint_target_resolves(
            world, constraint.payload.snap_to_floor.point)
    case .Snap_Point:
        return shape_constraint_target_resolves(
            world, constraint.payload.snap_point.point)
    case .Distance:
        payload := constraint.payload.distance
        return shape_constraint_target_resolves(world, payload.first) &&
            shape_constraint_target_resolves(world, payload.second)
    case .Max_Angle, .Min_Angle:
        payload := constraint.payload.angle
        return shape_constraint_target_resolves(world, payload.first) &&
            shape_constraint_target_resolves(world, payload.pivot) &&
            shape_constraint_target_resolves(world, payload.second)
    case .Center_Pivot:
        payload := constraint.payload.center_pivot
        return shape_constraint_target_resolves(world, payload.first) &&
            shape_constraint_target_resolves(world, payload.pivot) &&
            shape_constraint_target_resolves(world, payload.second)
    }
    return false
}

// Append one fully validated constraint without partially advancing its store.
shape_constraint_append :: proc(
    world: ^Shape_World,
    constraint: Shape_Constraint,
    index: ^u16 = nil) -> Shape_World_Status {
    if world == nil {
        return .Invalid_Argument
    }
    if !shape_constraint_targets_resolve(world, constraint) {
        return .Not_Found
    }
    if world.constraints.count >= MAX_SHAPE_CONSTRAINTS {
        return .Out_Of_Capacity
    }
    constraint_index := world.constraints.count
    world.constraints.values[constraint_index] = constraint
    world.constraints.count += 1
    if index != nil {
        index^ = constraint_index
    }
    return .Ok
}

// Return whether one construction fits every fixed world store without mutation.
shape_world_has_capacity :: proc(
    world: ^Shape_World,
    needs: Shape_Construction_Needs) -> bool {
    if world == nil || needs.entities < 0 || needs.transforms < 0 ||
        needs.render_styles < 0 || needs.active_features < 0 ||
        needs.geometries < 0 || needs.labels < 0 || needs.label_bytes < 0 ||
        needs.parabolas < 0 || needs.hyperbolas < 0 ||
        needs.parabola_tools < 0 || needs.hyperbola_tools < 0 ||
        needs.vertex_references < 0 || needs.constraints < 0 {
        return false
    }
    component_capacity := MAX_SHAPE_ENTITIES
    return int(world.registry.entity_count) + needs.entities <= MAX_SHAPE_ENTITIES &&
        int(world.transforms.count) + needs.transforms <= component_capacity &&
        int(world.arcs.count) + needs.arcs <= component_capacity &&
        int(world.trochoids.count) + needs.trochoids <= component_capacity &&
        int(world.trochoid_tools.count) + needs.trochoid_tools <= component_capacity &&
        int(world.cycloids.count) + needs.cycloids <= component_capacity &&
        int(world.cycloid_tools.count) + needs.cycloid_tools <= component_capacity &&
        int(world.parabolas.count) + needs.parabolas <= component_capacity &&
        int(world.hyperbolas.count) + needs.hyperbolas <= component_capacity &&
        int(world.parabola_tools.count) + needs.parabola_tools <= component_capacity &&
        int(world.hyperbola_tools.count) + needs.hyperbola_tools <= component_capacity &&
        int(world.render_styles.count) + needs.render_styles <= component_capacity &&
        int(world.active_features.count) + needs.active_features <= component_capacity &&
        int(world.geometries.count) + needs.geometries <= component_capacity &&
        int(world.labels.count) + needs.labels <= component_capacity &&
        int(world.label_store.byte_count) + needs.label_bytes <=
            MAX_SHAPE_LABEL_TOTAL_BYTES &&
        int(world.vertex_references.count) + needs.vertex_references <=
            MAX_SHAPE_VERTEX_REFERENCES &&
        int(world.constraints.count) + needs.constraints <= MAX_SHAPE_CONSTRAINTS
}

// Validate one immutable, single-line plain-text label source.
shape_label_validate_source :: proc(
    mime: Shape_Text_Mime,
    source: string) -> Shape_World_Status {
    if mime != .Text_Plain {
        return .Unsupported_Mime
    }
    if len(source) == 0 || len(source) > MAX_SHAPE_LABEL_SOURCE_BYTES {
        return .Invalid_Argument
    }
    if !utf8.valid_string(source) {
        return .Invalid_Utf8
    }
    offset := 0
    for offset < len(source) {
        codepoint, width := utf8.decode_rune(source[offset:])
        if codepoint < 0x20 || codepoint >= 0x7f && codepoint <= 0x9f {
            return .Invalid_Argument
        }
        offset += width
    }
    return .Ok
}

// Append validated label bytes and return their pointer-free descriptor.
shape_label_store_append :: proc(
    store: ^Shape_Label_Store,
    mime: Shape_Text_Mime,
    source: string,
    label: ^Shape_Label) -> Shape_World_Status {
    if store == nil || label == nil {
        return .Invalid_Argument
    }
    status := shape_label_validate_source(mime, source)
    if status != .Ok {
        return status
    }
    if int(store.byte_count) + len(source) > MAX_SHAPE_LABEL_TOTAL_BYTES {
        return .Out_Of_Capacity
    }
    offset := store.byte_count
    end := int(offset) + len(source)
    copy(store.bytes[offset:end], transmute([]u8)source)
    label^ = {
        mime = mime,
        byte_offset = offset,
        byte_count = u16(len(source)),
        revision = 1,
    }
    store.byte_count = u16(end)
    return .Ok
}

// Resolve one validated immutable label descriptor into borrowed world bytes.
shape_label_source :: proc(
    store: ^Shape_Label_Store,
    label: Shape_Label) -> (string, bool) {
    if store == nil || label.byte_count == 0 {
        return "", false
    }
    start := int(label.byte_offset)
    end := start + int(label.byte_count)
    if start < 0 || end > int(store.byte_count) || end < start {
        return "", false
    }
    return string(store.bytes[start:end]), true
}

// Append one immutable ordered polygon reference span.
shape_vertex_references_append :: proc(
    world: ^Shape_World,
    entities: []Shape_Entity,
    geometry: ^Shape_Polygon_Geometry) -> Shape_World_Status {
    if world == nil || geometry == nil || len(entities) < 3 {
        return .Invalid_Argument
    }
    if int(world.vertex_references.count) + len(entities) >
        MAX_SHAPE_VERTEX_REFERENCES {
        return .Out_Of_Capacity
    }
    for entity in entities {
        if !shape_component_contains(&world.transforms, &world.registry, entity) {
            return .Not_Found
        }
    }
    store := &world.vertex_references
    first := store.count
    end := int(first) + len(entities)
    copy(store.entities[first:end], entities)
    store.count = u16(end)
    geometry^ = {
        first_vertex = first,
        vertex_count = u16(len(entities)),
    }
    return .Ok
}

// Resolve one polygon span after validating bounds and every entity identity.
shape_polygon_vertices :: proc(
    world: ^Shape_World,
    geometry: Shape_Polygon_Geometry) -> ([]Shape_Entity, bool) {
    if world == nil || geometry.vertex_count < 3 {
        return nil, false
    }
    start := int(geometry.first_vertex)
    end := start + int(geometry.vertex_count)
    if start < 0 || end > int(world.vertex_references.count) || end < start {
        return nil, false
    }
    vertices := world.vertex_references.entities[start:end]
    for entity in vertices {
        if !shape_component_contains(&world.transforms, &world.registry, entity) {
            return nil, false
        }
    }
    return vertices, true
}

// Append one entity through the canonical world's registry.
shape_world_create_entity :: proc(
    world: ^Shape_World,
    entity: ^Shape_Entity) -> Shape_World_Status {
    if world == nil {
        return .Invalid_Argument
    }
    return shape_registry_create(&world.registry, entity)
}

// Detect any frozen store before baseline publication can mutate world membership.
shape_world_has_frozen_baseline_storage :: proc(world: ^Shape_World) -> bool {
    return world.registry.baseline_frozen || world.transforms.baseline_frozen ||
        world.orientations.baseline_frozen ||
        world.arcs.baseline_frozen || world.trochoids.baseline_frozen ||
        world.trochoid_tools.baseline_frozen ||
        world.cycloids.baseline_frozen || world.cycloid_tools.baseline_frozen ||
        world.parabolas.baseline_frozen || world.hyperbolas.baseline_frozen ||
        world.parabola_tools.baseline_frozen || world.hyperbola_tools.baseline_frozen ||
        world.render_styles.baseline_frozen || world.active_features.baseline_frozen ||
        world.geometries.baseline_frozen || world.labels.baseline_frozen ||
        world.vertex_references.baseline_frozen || world.label_store.baseline_frozen ||
        world.constraints.baseline_frozen
}

// Freeze every current world frontier as baseline membership.
shape_world_freeze_baseline :: proc(world: ^Shape_World) -> Shape_World_Status {
    if world == nil {
        return .Invalid_Argument
    }
    if shape_world_has_frozen_baseline_storage(world) {
        return .Illegal_State
    }
    _ = shape_registry_freeze_baseline(&world.registry)
    _ = shape_component_freeze_baseline(&world.transforms)
    _ = shape_component_freeze_baseline(&world.orientations)
    _ = shape_component_freeze_baseline(&world.arcs)
    _ = shape_component_freeze_baseline(&world.trochoids)
    _ = shape_component_freeze_baseline(&world.trochoid_tools)
    _ = shape_component_freeze_baseline(&world.cycloids)
    _ = shape_component_freeze_baseline(&world.cycloid_tools)
    _ = shape_component_freeze_baseline(&world.parabolas)
    _ = shape_component_freeze_baseline(&world.hyperbolas)
    _ = shape_component_freeze_baseline(&world.parabola_tools)
    _ = shape_component_freeze_baseline(&world.hyperbola_tools)
    _ = shape_component_freeze_baseline(&world.render_styles)
    _ = shape_component_freeze_baseline(&world.active_features)
    _ = shape_component_freeze_baseline(&world.geometries)
    _ = shape_component_freeze_baseline(&world.labels)
    world.vertex_references.animation_start = world.vertex_references.count
    world.vertex_references.baseline_frozen = true
    world.label_store.animation_byte_start = world.label_store.byte_count
    world.label_store.baseline_frozen = true
    world.constraints.animation_start = world.constraints.count
    world.constraints.baseline_frozen = true
    return .Ok
}

// Remove only a newly appended standalone point, preserving every other entity identity.
shape_world_remove_last_point :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if world == nil || !world.registry.baseline_frozen ||
        entity.slot == 0 || entity.slot != world.registry.entity_count ||
        entity.slot <= world.registry.animation_entity_start ||
        !shape_registry_resolves(&world.registry, entity) {
        return .Illegal_State
    }
    geometry, found := shape_component_get(
        &world.geometries, &world.registry, entity)
    if !found || geometry.kind != .Point ||
        !shape_component_contains(&world.transforms, &world.registry, entity) ||
        !shape_component_contains(&world.render_styles, &world.registry, entity) ||
        shape_component_contains(&world.active_features, &world.registry, entity) ||
        shape_component_contains(&world.labels, &world.registry, entity) ||
        !shape_component_is_last(&world.geometries, &world.registry, entity) ||
        !shape_component_is_last(&world.render_styles, &world.registry, entity) ||
        !shape_component_is_last(&world.transforms, &world.registry, entity) ||
        shape_world_entity_is_referenced(world, entity) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    shape_world_invalidate_draw_cache(world)
    slot_index := entity.slot - 1
    generation := world.registry.generations[slot_index] + 1
    if generation == SHAPE_ENTITY_INVALID_GENERATION {
        generation = 1
    }
    world.registry.generations[slot_index] = generation
    world.registry.entity_count -= 1
    return .Ok
}

// Remove only a newly appended standalone arc whose complete suffix is owned.
shape_world_remove_last_arc :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if !shape_world_arc_removal_is_safe(world, entity) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.arcs, &world.registry, entity))
    assert(shape_component_remove_last(&world.orientations, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    shape_world_invalidate_draw_cache(world)
    slot_index := entity.slot - 1
    generation := world.registry.generations[slot_index] + 1
    if generation == SHAPE_ENTITY_INVALID_GENERATION {
        generation = 1
    }
    world.registry.generations[slot_index] = generation
    world.registry.entity_count -= 1
    return .Ok
}

// Preflight every identity, component, and reference before suffix retirement.
shape_world_arc_removal_is_safe :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
        entity.slot == 0 || entity.slot != world.registry.entity_count ||
        entity.slot <= world.registry.animation_entity_start ||
        !shape_registry_resolves(&world.registry, entity) {
        return false
    }
    geometry, has_geometry := shape_component_get(
        &world.geometries, &world.registry, entity)
    return has_geometry && geometry.kind == .Arc &&
        shape_component_contains(&world.arcs, &world.registry, entity) &&
        shape_component_contains(&world.render_styles, &world.registry, entity) &&
        shape_component_contains(&world.transforms, &world.registry, entity) &&
        shape_component_contains(&world.orientations, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity) &&
        shape_world_arc_host_is_exclusive(world, entity) &&
        shape_component_is_last(&world.geometries, &world.registry, entity) &&
        shape_component_is_last(&world.arcs, &world.registry, entity) &&
        shape_component_is_last(&world.orientations, &world.registry, entity) &&
        shape_component_is_last(&world.render_styles, &world.registry, entity) &&
        shape_component_is_last(&world.transforms, &world.registry, entity) &&
        !shape_world_entity_is_referenced(world, entity)
}

// Reject extra components that a standalone arc rollback does not own.
shape_world_arc_host_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity)
}

// Remove a newly appended trochoid only when its complete host suffix is owned.
shape_world_remove_last_trochoid :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if !shape_world_trochoid_removal_is_safe(world, entity) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.trochoids, &world.registry, entity))
    assert(shape_component_remove_last(&world.orientations, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    shape_world_invalidate_draw_cache(world)
    shape_world_advance_removed_generation(world, entity)
    return .Ok
}

// Remove a newly appended parabola only when its complete host suffix is owned.
shape_world_remove_last_parabola :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if !shape_world_conic_removal_is_safe(world, entity, .Parabola) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.parabolas, &world.registry, entity))
    assert(shape_component_remove_last(&world.orientations, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    shape_world_invalidate_draw_cache(world)
    shape_world_advance_removed_generation(world, entity)
    return .Ok
}

// Remove a newly appended hyperbola only when its complete host suffix is owned.
shape_world_remove_last_hyperbola :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if !shape_world_conic_removal_is_safe(world, entity, .Hyperbola) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.hyperbolas, &world.registry, entity))
    assert(shape_component_remove_last(&world.orientations, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    shape_world_invalidate_draw_cache(world)
    shape_world_advance_removed_generation(world, entity)
    return .Ok
}

// Preflight every conic component and reference before suffix retirement.
shape_world_conic_removal_is_safe :: proc(
    world: ^Shape_World,
    entity: Shape_Entity,
    kind: Shape_Geometry_Kind) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
       entity.slot == 0 || entity.slot != world.registry.entity_count ||
       entity.slot <= world.registry.animation_entity_start ||
       !shape_registry_resolves(&world.registry, entity) {
        return false
    }
    geometry, found := shape_component_get(&world.geometries, &world.registry, entity)
    if !found || geometry.kind != kind ||
       !shape_component_contains(&world.render_styles, &world.registry, entity) ||
       !shape_component_contains(&world.orientations, &world.registry, entity) ||
       !shape_component_contains(&world.transforms, &world.registry, entity) ||
       !shape_world_conic_host_is_exclusive(world, entity, kind) ||
       !shape_component_is_last(&world.geometries, &world.registry, entity) ||
       !shape_component_is_last(&world.render_styles, &world.registry, entity) ||
       !shape_component_is_last(&world.orientations, &world.registry, entity) ||
       !shape_component_is_last(&world.transforms, &world.registry, entity) ||
       shape_world_entity_is_referenced(world, entity) {
        return false
    }
    if kind == .Parabola {
        return shape_component_contains(&world.parabolas, &world.registry, entity) &&
            shape_component_is_last(&world.parabolas, &world.registry, entity)
    }
    return kind == .Hyperbola &&
        shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        shape_component_is_last(&world.hyperbolas, &world.registry, entity)
}

// Reject every extra component that a standalone conic rollback does not own.
shape_world_conic_host_is_exclusive :: proc(
    world: ^Shape_World,
    entity: Shape_Entity,
    kind: Shape_Geometry_Kind) -> bool {
    return (kind == .Parabola ||
        !shape_component_contains(&world.parabolas, &world.registry, entity)) &&
        (kind == .Hyperbola ||
        !shape_component_contains(&world.hyperbolas, &world.registry, entity)) &&
        !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Remove a newly appended label and reclaim its exact source-byte suffix.
shape_world_remove_last_label :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> Shape_World_Status {
    if !shape_world_label_removal_is_safe(world, entity) {
        return .Illegal_State
    }
    label, _ := shape_component_get(&world.labels, &world.registry, entity)
    start := int(label.byte_offset)
    end := start + int(label.byte_count)
    assert(shape_component_remove_last(&world.geometries, &world.registry, entity))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, entity))
    assert(shape_component_remove_last(&world.labels, &world.registry, entity))
    assert(shape_component_remove_last(&world.transforms, &world.registry, entity))
    for index in start..<end {
        world.label_store.bytes[index] = 0
    }
    world.label_store.byte_count = u16(start)
    shape_world_invalidate_draw_cache(world)
    shape_world_advance_removed_generation(world, entity)
    return .Ok
}

// Preflight the label descriptor and all owned suffixes before source reclamation.
shape_world_label_removal_is_safe :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
       entity.slot == 0 || entity.slot != world.registry.entity_count ||
       entity.slot <= world.registry.animation_entity_start ||
       !shape_registry_resolves(&world.registry, entity) {
        return false
    }
    geometry, has_geometry := shape_component_get(
        &world.geometries, &world.registry, entity)
    label, has_label := shape_component_get(&world.labels, &world.registry, entity)
    end := int(label.byte_offset) + int(label.byte_count)
    return has_geometry && geometry.kind == .Point && has_label &&
        label.byte_count > 0 && end == int(world.label_store.byte_count) &&
        shape_component_contains(&world.render_styles, &world.registry, entity) &&
        shape_component_contains(&world.transforms, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        shape_component_is_last(&world.geometries, &world.registry, entity) &&
        shape_component_is_last(&world.render_styles, &world.registry, entity) &&
        shape_component_is_last(&world.labels, &world.registry, entity) &&
        shape_component_is_last(&world.transforms, &world.registry, entity) &&
        !shape_world_entity_is_referenced(world, entity)
}

// Preflight every trochoid component and reference before suffix retirement.
shape_world_trochoid_removal_is_safe :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
        entity.slot == 0 || entity.slot != world.registry.entity_count ||
        entity.slot <= world.registry.animation_entity_start ||
        !shape_registry_resolves(&world.registry, entity) {
        return false
    }
    geometry, found := shape_component_get(
        &world.geometries, &world.registry, entity)
    return found && geometry.kind == .Trochoid &&
        shape_component_contains(&world.trochoids, &world.registry, entity) &&
        shape_component_contains(&world.render_styles, &world.registry, entity) &&
        shape_component_contains(&world.transforms, &world.registry, entity) &&
        shape_component_contains(&world.orientations, &world.registry, entity) &&
        shape_world_trochoid_host_is_exclusive(world, entity) &&
        shape_component_is_last(&world.geometries, &world.registry, entity) &&
        shape_component_is_last(&world.trochoids, &world.registry, entity) &&
        shape_component_is_last(&world.orientations, &world.registry, entity) &&
        shape_component_is_last(&world.render_styles, &world.registry, entity) &&
        shape_component_is_last(&world.transforms, &world.registry, entity) &&
        !shape_world_entity_is_referenced(world, entity)
}

// Reject every component not owned by a standalone trochoid.
shape_world_trochoid_host_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Remove a newly appended cycloid and its two owned rail-point transforms.
shape_world_remove_last_cycloid :: proc(
    world: ^Shape_World, handle: Shape_Cycloid_Handle) -> Shape_World_Status {
    if !shape_world_cycloid_removal_is_safe(world, handle) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, handle.shape))
    assert(shape_component_remove_last(
        &world.render_styles, &world.registry, handle.shape))
    assert(shape_component_remove_last(&world.cycloids, &world.registry, handle.shape))
    assert(shape_component_remove_last(
        &world.orientations, &world.registry, handle.shape))
    assert(shape_component_remove_last(&world.transforms, &world.registry, handle.second))
    assert(shape_component_remove_last(&world.transforms, &world.registry, handle.first))
    shape_world_invalidate_draw_cache(world)
    shape_world_advance_removed_suffix(world, {
        handle.second, handle.first, handle.shape,
    })
    return .Ok
}

// Preflight all cycloid identities, components, and references before removal.
shape_world_cycloid_removal_is_safe :: proc(
    world: ^Shape_World, handle: Shape_Cycloid_Handle) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
        handle.shape.slot == 0 ||
        handle.shape.slot <= world.registry.animation_entity_start ||
        handle.first.slot != handle.shape.slot + 1 ||
        handle.second.slot != handle.first.slot + 1 ||
        handle.second.slot != world.registry.entity_count ||
        !shape_registry_resolves(&world.registry, handle.shape) ||
        !shape_registry_resolves(&world.registry, handle.first) ||
        !shape_registry_resolves(&world.registry, handle.second) {
        return false
    }
    geometry, found := shape_component_get(
        &world.geometries, &world.registry, handle.shape)
    return found && geometry.kind == .Cycloid &&
        geometry.payload.cycloid.first == handle.first &&
        geometry.payload.cycloid.second == handle.second &&
        shape_component_contains(&world.cycloids, &world.registry, handle.shape) &&
        shape_component_contains(&world.render_styles, &world.registry, handle.shape) &&
        shape_component_contains(&world.orientations, &world.registry, handle.shape) &&
        shape_component_contains(&world.transforms, &world.registry, handle.first) &&
        shape_component_contains(&world.transforms, &world.registry, handle.second) &&
        shape_world_cycloid_host_is_exclusive(world, handle.shape) &&
        shape_world_line_endpoint_is_exclusive(world, handle.first) &&
        shape_world_line_endpoint_is_exclusive(world, handle.second) &&
        shape_component_is_last(&world.geometries, &world.registry, handle.shape) &&
        shape_component_is_last(&world.render_styles, &world.registry, handle.shape) &&
        shape_component_is_last(&world.cycloids, &world.registry, handle.shape) &&
        shape_component_is_last(&world.orientations, &world.registry, handle.shape) &&
        int(world.transforms.count) >= 2 &&
        world.transforms.entities[int(world.transforms.count) - 2] == handle.first &&
        shape_component_is_last(&world.transforms, &world.registry, handle.second) &&
        !shape_world_entity_is_referenced(world, handle.shape) &&
        !shape_world_entity_is_referenced(world, handle.first) &&
        !shape_world_entity_is_referenced(world, handle.second)
}

// Reject every component not owned by a standalone cycloid host.
shape_world_cycloid_host_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.transforms, &world.registry, entity) &&
        !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Advance one removed entity generation after its owned components are released.
shape_world_advance_removed_generation :: proc(
    world: ^Shape_World, entity: Shape_Entity) {
    slot := entity.slot - 1
    generation := world.registry.generations[slot] + 1
    if generation == SHAPE_ENTITY_INVALID_GENERATION {
        generation = 1
    }
    world.registry.generations[slot] = generation
    world.registry.entity_count -= 1
}

// Advance each generation in one already-preflighted suffix.
shape_world_advance_removed_suffix :: proc(
    world: ^Shape_World, entities: [3]Shape_Entity) {
    for entity in entities {
        shape_world_advance_removed_generation(world, entity)
    }
}

// Remove a newly appended polygon and its ordered three-to-five transform suffix.
shape_world_remove_last_polygon :: proc(
    world: ^Shape_World, shape, first, second: Shape_Entity) -> Shape_World_Status {
    if !shape_world_polygon_removal_is_safe(world, shape, first, second) {
        return .Illegal_State
    }
    geometry, _ := shape_component_get(&world.geometries, &world.registry, shape)
    polygon := geometry.payload.polygon
    vertices, _ := shape_polygon_vertices(world, polygon)
    assert(shape_component_remove_last(&world.geometries, &world.registry, shape))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, shape))
    for offset in 0..<len(vertices) {
        vertex := vertices[len(vertices) - offset - 1]
        assert(shape_component_remove_last(&world.transforms, &world.registry, vertex))
    }
    world.vertex_references.count = polygon.first_vertex
    shape_world_invalidate_draw_cache(world)
    for offset in 0..<(len(vertices) + 1) {
        entity := shape
        if offset < len(vertices) {
            entity = vertices[len(vertices) - offset - 1]
        }
        shape_world_advance_removed_generation(world, entity)
    }
    return .Ok
}

// Preflight the polygon host, ordered vertices, and reference-pool tail.
shape_world_polygon_removal_is_safe :: proc(
    world: ^Shape_World, shape, first, second: Shape_Entity) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
       shape.slot == 0 || !shape_registry_resolves(&world.registry, shape) {
        return false
    }
    geometry, found := shape_component_get(&world.geometries, &world.registry, shape)
    if !found || geometry.kind != .Polygon ||
       !shape_component_contains(&world.render_styles, &world.registry, shape) ||
       !shape_world_line_host_is_exclusive(world, shape) {
        return false
    }
    polygon := geometry.payload.polygon
    vertices, valid := shape_polygon_vertices(world, polygon)
    return valid && polygon.vertex_count >= 3 && polygon.vertex_count <= 5 &&
        int(polygon.first_vertex) + len(vertices) == int(world.vertex_references.count) &&
        shape.slot + u32(len(vertices)) == world.registry.entity_count &&
        vertices[0] == first && vertices[1] == second &&
        !shape_world_entity_is_referenced(world, shape) &&
        shape_component_is_last(&world.geometries, &world.registry, shape) &&
        shape_component_is_last(&world.render_styles, &world.registry, shape) &&
        shape_world_polygon_vertices_removal_is_safe(world, shape, vertices)
}

// Check each polygon vertex's owned transform and exact reverse suffix order.
shape_world_polygon_vertices_removal_is_safe :: proc(
    world: ^Shape_World, shape: Shape_Entity, vertices: []Shape_Entity) -> bool {
    for vertex, index in vertices {
        dense := int(world.transforms.sparse[vertex.slot - 1] - 1)
        expected_dense := int(world.transforms.count) - len(vertices) + index
        if vertex.slot != shape.slot + u32(index) + 1 ||
           !shape_component_contains(&world.transforms, &world.registry, vertex) ||
           !shape_world_line_endpoint_is_exclusive(world, vertex) ||
           shape_world_entity_has_constraint_reference(world, vertex) ||
           dense != expected_dense ||
           world.transforms.entities[dense] != vertex {
            return false
        }
    }
    return true
}

// Remove a newly appended circle region and its ordered center transforms.
shape_world_remove_last_circle_region :: proc(
    world: ^Shape_World, shape, first, second: Shape_Entity) -> Shape_World_Status {
    if !shape_world_circle_region_removal_is_safe(world, shape, first, second) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, shape))
    assert(shape_component_remove_last(&world.render_styles, &world.registry, shape))
    assert(shape_component_remove_last(&world.orientations, &world.registry, shape))
    assert(shape_component_remove_last(&world.transforms, &world.registry, second))
    assert(shape_component_remove_last(&world.transforms, &world.registry, first))
    shape_world_invalidate_draw_cache(world)
    for entity in ([3]Shape_Entity{second, first, shape}) {
        shape_world_advance_removed_generation(world, entity)
    }
    return .Ok
}

// Preflight the region host and both ordered center transforms before rollback.
shape_world_circle_region_removal_is_safe :: proc(
    world: ^Shape_World, shape, first, second: Shape_Entity) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
       shape.slot == 0 || shape.slot + 2 != world.registry.entity_count ||
       first.slot != shape.slot + 1 || second.slot != shape.slot + 2 ||
       !shape_registry_resolves(&world.registry, shape) ||
       !shape_registry_resolves(&world.registry, first) ||
       !shape_registry_resolves(&world.registry, second) {
        return false
    }
    geometry, found := shape_component_get(&world.geometries, &world.registry, shape)
    return found && geometry.kind == .Circle_Region &&
        geometry.payload.circle_region.first_center == first &&
        geometry.payload.circle_region.second_center == second &&
        shape_component_contains(&world.render_styles, &world.registry, shape) &&
        shape_component_contains(&world.orientations, &world.registry, shape) &&
        shape_world_circle_region_host_is_exclusive(world, shape) &&
        shape_component_contains(&world.transforms, &world.registry, first) &&
        shape_component_contains(&world.transforms, &world.registry, second) &&
        shape_world_line_endpoint_is_exclusive(world, first) &&
        shape_world_line_endpoint_is_exclusive(world, second) &&
        !shape_world_entity_is_referenced(world, shape) &&
        !shape_world_entity_is_referenced(world, first) &&
        !shape_world_entity_is_referenced(world, second) &&
        !shape_world_entity_has_constraint_reference(world, shape) &&
        shape_component_is_last(&world.geometries, &world.registry, shape) &&
        shape_component_is_last(&world.render_styles, &world.registry, shape) &&
        shape_component_is_last(&world.orientations, &world.registry, shape) &&
        shape_world_circle_region_transforms_removal_is_safe(world, first, second)
}

// Verify the ordered center transforms occupy the final two dense slots.
shape_world_circle_region_transforms_removal_is_safe :: proc(
    world: ^Shape_World, first, second: Shape_Entity) -> bool {
    first_dense := int(world.transforms.sparse[first.slot - 1] - 1)
    second_dense := int(world.transforms.sparse[second.slot - 1] - 1)
    return second_dense == int(world.transforms.count) - 1 &&
        first_dense == second_dense - 1 &&
        world.transforms.entities[first_dense] == first &&
        world.transforms.entities[second_dense] == second
}

// Reject unrelated components on a circle-region host before suffix removal.
shape_world_circle_region_host_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.transforms, &world.registry, entity) &&
        !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Remove only a newly appended standalone line and its two owned transforms.
shape_world_remove_last_line :: proc(
    world: ^Shape_World, handle: Shape_Line_Handle) -> Shape_World_Status {
    if !shape_world_line_removal_is_safe(world, handle) {
        return .Illegal_State
    }
    assert(shape_component_remove_last(&world.geometries, &world.registry, handle.shape))
    assert(shape_component_remove_last(
        &world.render_styles, &world.registry, handle.shape))
    assert(shape_component_remove_last(
        &world.transforms, &world.registry, handle.second))
    assert(shape_component_remove_last(&world.transforms, &world.registry, handle.first))
    shape_world_invalidate_draw_cache(world)
    for entity in ([3]Shape_Entity{handle.second, handle.first, handle.shape}) {
        slot := entity.slot - 1
        generation := world.registry.generations[slot] + 1
        if generation == SHAPE_ENTITY_INVALID_GENERATION {
            generation = 1
        }
        world.registry.generations[slot] = generation
        world.registry.entity_count -= 1
    }
    return .Ok
}

// Preflight every identity, reference, and component before line suffix removal.
shape_world_line_removal_is_safe :: proc(
    world: ^Shape_World, handle: Shape_Line_Handle) -> bool {
    if world == nil || !world.registry.baseline_frozen ||
        handle.shape.slot == 0 ||
        handle.shape.slot <= world.registry.animation_entity_start ||
        handle.first.slot != handle.shape.slot + 1 ||
        handle.second.slot != handle.first.slot + 1 ||
        handle.second.slot != world.registry.entity_count ||
        !shape_registry_resolves(&world.registry, handle.shape) ||
        !shape_registry_resolves(&world.registry, handle.first) ||
        !shape_registry_resolves(&world.registry, handle.second) {
        return false
    }
    geometry, has_geometry := shape_component_get(
        &world.geometries, &world.registry, handle.shape)
    if !has_geometry || geometry.kind != .Line ||
        geometry.payload.line.first != handle.first ||
        geometry.payload.line.second != handle.second {
        return false
    }
    return shape_component_contains(
        &world.render_styles, &world.registry, handle.shape) &&
        shape_component_contains(&world.transforms, &world.registry, handle.first) &&
        shape_component_contains(&world.transforms, &world.registry, handle.second) &&
        shape_world_line_host_is_exclusive(world, handle.shape) &&
        shape_world_line_endpoint_is_exclusive(world, handle.first) &&
        shape_world_line_endpoint_is_exclusive(world, handle.second) &&
        !shape_world_entity_is_referenced(world, handle.shape) &&
        !shape_world_entity_is_referenced(world, handle.first) &&
        !shape_world_entity_is_referenced(world, handle.second) &&
        shape_component_is_last(&world.geometries, &world.registry, handle.shape) &&
        shape_component_is_last(&world.render_styles, &world.registry, handle.shape) &&
        int(world.transforms.count) >= 2 &&
        world.transforms.entities[int(world.transforms.count) - 2] == handle.first &&
        shape_component_is_last(&world.transforms, &world.registry, handle.second)
}

// Reject extra components that a standalone line rollback does not own.
shape_world_line_host_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.transforms, &world.registry, entity) &&
        !shape_component_contains(&world.orientations, &world.registry, entity) &&
        !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Reject extra components that a line endpoint-transform rollback does not own.
shape_world_line_endpoint_is_exclusive :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    return !shape_component_contains(&world.orientations, &world.registry, entity) &&
        !shape_component_contains(&world.arcs, &world.registry, entity) &&
        !shape_component_contains(&world.trochoids, &world.registry, entity) &&
        !shape_component_contains(&world.trochoid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.cycloids, &world.registry, entity) &&
        !shape_component_contains(&world.cycloid_tools, &world.registry, entity) &&
        !shape_component_contains(&world.parabolas, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbolas, &world.registry, entity) &&
        !shape_component_contains(&world.parabola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.hyperbola_tools, &world.registry, entity) &&
        !shape_component_contains(&world.render_styles, &world.registry, entity) &&
        !shape_component_contains(&world.active_features, &world.registry, entity) &&
        !shape_component_contains(&world.geometries, &world.registry, entity) &&
        !shape_component_contains(&world.labels, &world.registry, entity)
}

// Reject point retirement while any topology or constraint retains its identity.
shape_world_entity_is_referenced :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    for reference in world.vertex_references.entities[:world.vertex_references.count] {
        if reference == entity {
            return true
        }
    }
    for constraint in world.constraints.values[:world.constraints.count] {
        if shape_constraint_references_entity(constraint, entity) {
            return true
        }
    }
    return false
}

// Check direct constraint references without treating owned polygon topology as external.
shape_world_entity_has_constraint_reference :: proc(
    world: ^Shape_World, entity: Shape_Entity) -> bool {
    for constraint in world.constraints.values[:world.constraints.count] {
        if shape_constraint_references_entity(constraint, entity) {
            return true
        }
    }
    return false
}

// Match one direct target across every fixed constraint payload variant.
shape_constraint_references_entity :: proc(
    constraint: Shape_Constraint, entity: Shape_Entity) -> bool {
    #partial switch constraint.kind {
    case .Distance:
        return constraint.payload.distance.first == entity ||
            constraint.payload.distance.second == entity
    case .Floor:
        return constraint.payload.floor.point == entity
    case .Snap_To_Floor:
        return constraint.payload.snap_to_floor.point == entity
    case .Snap_Point:
        return constraint.payload.snap_point.point == entity
    case .Max_Angle, .Min_Angle:
        return constraint.payload.angle.first == entity ||
            constraint.payload.angle.pivot == entity ||
            constraint.payload.angle.second == entity
    case .Center_Pivot:
        return constraint.payload.center_pivot.first == entity ||
            constraint.payload.center_pivot.pivot == entity ||
            constraint.payload.center_pivot.second == entity
    }
    return false
}

// Remove an entity only when it is the final dense member of its component store.
shape_component_remove_last :: proc(
    set: ^Shape_Component_Set($Value), registry: ^Shape_Registry,
    entity: Shape_Entity) -> bool {
    if set == nil || registry == nil ||
        !shape_component_contains(set, registry, entity) {
        return false
    }
    if !shape_component_is_last(set, registry, entity) {
        return false
    }
    dense := int(set.sparse[entity.slot - 1] - 1)
    set.sparse[entity.slot - 1] = 0
    set.entities[dense] = {}
    set.values[dense] = {}
    set.count -= 1
    return true
}

// Check that one validated entity is the final dense component entry.
shape_component_is_last :: proc(
    set: ^Shape_Component_Set($Value), registry: ^Shape_Registry,
    entity: Shape_Entity) -> bool {
    if set == nil || registry == nil ||
        !shape_component_contains(set, registry, entity) {
        return false
    }
    dense := int(set.sparse[entity.slot - 1] - 1)
    return dense == int(set.count) - 1 && set.entities[dense] == entity
}

// Require every owning store to have a baseline before retiring animation suffixes.
shape_world_baseline_is_frozen :: proc(world: ^Shape_World) -> bool {
    return world.registry.baseline_frozen && world.transforms.baseline_frozen &&
        world.orientations.baseline_frozen &&
        world.arcs.baseline_frozen && world.trochoids.baseline_frozen &&
        world.trochoid_tools.baseline_frozen &&
        world.cycloids.baseline_frozen && world.cycloid_tools.baseline_frozen &&
        world.parabolas.baseline_frozen && world.hyperbolas.baseline_frozen &&
        world.parabola_tools.baseline_frozen && world.hyperbola_tools.baseline_frozen &&
        world.render_styles.baseline_frozen && world.active_features.baseline_frozen &&
        world.geometries.baseline_frozen && world.labels.baseline_frozen &&
        world.vertex_references.baseline_frozen && world.label_store.baseline_frozen &&
        world.constraints.baseline_frozen
}

// Retire every component suffix before invalidating animation entity identities.
shape_world_rewind_animation :: proc(world: ^Shape_World) -> Shape_World_Status {
    if world == nil {
        return .Invalid_Argument
    }
    if !shape_world_baseline_is_frozen(world) {
        return .Illegal_State
    }
    shape_world_invalidate_draw_cache(world)
    _ = shape_component_rewind_animation(&world.transforms)
    _ = shape_component_rewind_animation(&world.orientations)
    _ = shape_component_rewind_animation(&world.arcs)
    _ = shape_component_rewind_animation(&world.trochoids)
    _ = shape_component_rewind_animation(&world.trochoid_tools)
    _ = shape_component_rewind_animation(&world.cycloids)
    _ = shape_component_rewind_animation(&world.cycloid_tools)
    _ = shape_component_rewind_animation(&world.parabolas)
    _ = shape_component_rewind_animation(&world.hyperbolas)
    _ = shape_component_rewind_animation(&world.parabola_tools)
    _ = shape_component_rewind_animation(&world.hyperbola_tools)
    _ = shape_component_rewind_animation(&world.render_styles)
    _ = shape_component_rewind_animation(&world.active_features)
    _ = shape_component_rewind_animation(&world.geometries)
    _ = shape_component_rewind_animation(&world.labels)
    world.vertex_references.count = world.vertex_references.animation_start
    world.label_store.byte_count = world.label_store.animation_byte_start
    world.constraints.count = world.constraints.animation_start
    return shape_registry_rewind_animation(&world.registry)
}
