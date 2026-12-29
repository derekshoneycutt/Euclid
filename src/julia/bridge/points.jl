"""Convert any supported color input to its bridge representation."""
_shape_color(color::BridgeColor) = color
_shape_color(color) = bridge_color(color)

"""Query a host's native local-to-world unit XYZW orientation from the active snapshot."""
function get_shape_orientation(state_ptr::Ptr{Cvoid}, id::Integer)
    @ccall shape_get_orientation(
        state_ptr::Ptr{Cvoid}, UInt64(id)::UInt64)::BridgeShapeOrientationResult
end

"""Capture a host's complete unit XYZW orientation in the current scene transaction."""
function set_shape_orientation(
    state_ptr::Ptr{Cvoid}, id::Integer, orientation::NTuple{4,Cfloat})
    @ccall shape_set_orientation(state_ptr::Ptr{Cvoid}, UInt64(id)::UInt64,
        orientation::NTuple{4,Cfloat})::Int32
end

"""Build canonical shape style values for one native constructor."""
_shape_style(color, brush_size::Real) =
    BridgeShapeStyle(_shape_color(color), Cfloat(brush_size))

"""Build a positioned canonical shape input."""
function _positioned_shape_input(position, color, brush_size::Real)
    point = (Cfloat(position[1]), Cfloat(position[2]), Cfloat(position[3]))
    BridgePositionedShapeInput(point, _shape_style(color, brush_size))
end

"""Construct a new label from bounded UTF-8 and return its packed entity handle."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::AbstractString,
    position, color, brush_size::Real)
    input = _positioned_shape_input(position, color, brush_size)
    @ccall shape_create_label(state_ptr::Ptr{Cvoid}, source::Cstring,
        Int32(0)::Int32,
        input::BridgePositionedShapeInput)::BridgeShapeEntityResult
end

"""Create one UTF-8 label from explicit coordinates."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::AbstractString,
    x::Real, y::Real, z::Real, color, brush_size::Real)
    create_new_label(state_ptr, source, (x, y, z), color, brush_size)
end

"""Create one UTF-8 label from a character and vector position."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::Char,
    position, color, brush_size::Real)
    create_new_label(state_ptr, string(source), position, color, brush_size)
end

"""Create one UTF-8 label character from explicit coordinates."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::Char,
    x::Real, y::Real, z::Real, color, brush_size::Real)
    create_new_label(state_ptr, string(source), (x, y, z), color, brush_size)
end

"""Create one UTF-8 label from a Unicode scalar value and vector position."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::UInt32,
    position, color, brush_size::Real)
    create_new_label(state_ptr, Char(source), position, color, brush_size)
end

"""Create one UTF-8 label scalar from explicit coordinates."""
function create_new_label(state_ptr::Ptr{Cvoid}, source::UInt32,
    x::Real, y::Real, z::Real, color, brush_size::Real)
    create_new_label(state_ptr, Char(source), (x, y, z), color, brush_size)
end

"""Create one standalone point and return its packed entity handle."""
function create_new_point(state_ptr::Ptr{Cvoid}, position, color, brush_size::Real)
    input = _positioned_shape_input(position, color, brush_size)
    @ccall shape_create_point(state_ptr::Ptr{Cvoid},
        input::BridgePositionedShapeInput)::BridgeShapeEntityResult
end

"""Create one standalone point from explicit coordinates."""
function create_new_point(state_ptr::Ptr{Cvoid}, x::Real, y::Real, z::Real,
    color, brush_size::Real)
    create_new_point(state_ptr, (x, y, z), color, brush_size)
end

"""Create one line and return its direct packed entity handles."""
function create_new_line(state_ptr::Ptr{Cvoid},
    x1::Real, y1::Real, z1::Real, x2::Real, y2::Real, z2::Real;
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    first = (Cfloat(x1), Cfloat(y1), Cfloat(z1))
    second = (Cfloat(x2), Cfloat(y2), Cfloat(z2))
    style = _shape_style(color, brush_size)
    @ccall shape_create_line(state_ptr::Ptr{Cvoid}, first::NTuple{3, Cfloat},
        second::NTuple{3, Cfloat}, style::BridgeShapeStyle)::BridgeShapeLine
end

"""Create one line from two vector positions."""
function create_new_line(state_ptr::Ptr{Cvoid}, first, second,
    color, brush_size::Real)
    create_new_line(state_ptr, first[1], first[2], first[3],
        second[1], second[2], second[3]; color=color, brush_size=brush_size)
end

"""Create one arc variant through its native packed-handle constructor."""
function _create_arc(filled::Bool, state_ptr::Ptr{Cvoid}, center,
    radius::Real, start_theta::Real, sweep_theta::Real, color, brush_size::Real)
    position = (Cfloat(center[1]), Cfloat(center[2]), Cfloat(center[3]))
    arc = BridgeArcGeometry(Cfloat(radius), Cfloat(start_theta), Cfloat(sweep_theta))
    style = _shape_style(color, brush_size)
    if !filled
        result = @ccall shape_create_arc(state_ptr::Ptr{Cvoid},
            position::NTuple{3, Cfloat}, arc::BridgeArcGeometry,
            style::BridgeShapeStyle)::BridgeShapeCircle
        return checked_bridge_result("create_new_circle", result)
    end
    result = @ccall shape_create_filled_arc(state_ptr::Ptr{Cvoid},
        position::NTuple{3, Cfloat}, arc::BridgeArcGeometry,
        style::BridgeShapeStyle)::BridgeShapeFilledCircle
    return checked_bridge_result("create_new_circle", result)
end

"""Return one arc host's current radius, start angle, and signed sweep."""
function get_arc_geometry(state_ptr::Ptr{Cvoid}, entity::Integer)
    @ccall shape_get_arc(
        state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64)::BridgeShapeArcQueryResult
end

"""Build one field-for-field trochoid ABI value from named analytic parameters."""
function _trochoid_geometry(mode; fixed_radius::Real, rolling_radius::Real,
    tracer_distance::Real, tracer_phase::Real, rotation::Real,
    parameter_start::Real, parameter_finish::Real, draw_parameter::Real)
    BridgeTrochoidGeometry(Int32(mode), Cfloat(fixed_radius), Cfloat(rolling_radius),
        Cfloat(tracer_distance), Cfloat(tracer_phase), Cfloat(rotation),
        Cfloat(parameter_start), Cfloat(parameter_finish), Cfloat(draw_parameter))
end

"""Create one animation-owned planar trochoid from its general description."""
function create_new_trochoid(state_ptr::Ptr{Cvoid}, center;
    mode=TROCHOID_EXTERNAL, fixed_radius::Real, rolling_radius::Real,
    tracer_distance::Real, tracer_phase::Real=0f0, rotation::Real=0f0,
    parameter_start::Real=0f0, parameter_finish::Real=2f0 * Float32(pi),
    draw_parameter::Real=parameter_finish,
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    position = (Cfloat(center[1]), Cfloat(center[2]), Cfloat(center[3]))
    geometry = _trochoid_geometry(mode; fixed_radius, rolling_radius,
        tracer_distance, tracer_phase, rotation, parameter_start,
        parameter_finish, draw_parameter)
    style = _shape_style(color, brush_size)
    result = @ccall shape_create_trochoid(state_ptr::Ptr{Cvoid},
        position::NTuple{3, Cfloat}, geometry::BridgeTrochoidGeometry,
        style::BridgeShapeStyle)::BridgeShapeTrochoidResult
    return checked_bridge_result("create_new_trochoid", result)
end

"""Return one trochoid host's complete current analytic description."""
function get_trochoid_geometry(state_ptr::Ptr{Cvoid}, entity::Integer)
    @ccall shape_get_trochoid(state_ptr::Ptr{Cvoid},
        UInt64(entity)::UInt64)::BridgeShapeTrochoidQueryResult
end

"""Atomically replace one trochoid host's complete analytic description."""
function set_trochoid_geometry(state_ptr::Ptr{Cvoid}, entity::Integer;
    mode, fixed_radius::Real, rolling_radius::Real, tracer_distance::Real,
    tracer_phase::Real=0f0, rotation::Real=0f0, parameter_start::Real,
    parameter_finish::Real, draw_parameter::Real)
    geometry = _trochoid_geometry(mode; fixed_radius, rolling_radius,
        tracer_distance, tracer_phase, rotation, parameter_start,
        parameter_finish, draw_parameter)
    status = @ccall shape_set_trochoid(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        geometry::BridgeTrochoidGeometry)::Int32
    checked_bridge_status("set_trochoid_geometry", status)
    return nothing
end

"""Advance one trochoid's reveal frontier within its directed domain."""
function set_trochoid_frontier(
    state_ptr::Ptr{Cvoid}, entity::Integer, frontier::Real)
    status = @ccall shape_set_trochoid_frontier(state_ptr::Ptr{Cvoid},
        UInt64(entity)::UInt64, Cfloat(frontier)::Cfloat)::Int32
    checked_bridge_status("set_trochoid_frontier", status)
    return nothing
end

"""Build one field-for-field Cycloid ABI value from named scalar parameters."""
function _cycloid_geometry(; rolling_radius::Real, tracer_distance::Real,
    tracer_phase::Real, parameter_start::Real, parameter_finish::Real,
    draw_parameter::Real)
    BridgeCycloidGeometry(Cfloat(rolling_radius), Cfloat(tracer_distance),
        Cfloat(tracer_phase), Cfloat(parameter_start), Cfloat(parameter_finish),
        Cfloat(draw_parameter))
end

"""Create one animation-owned Cycloid from a literal two-point rail."""
function create_new_cycloid(state_ptr::Ptr{Cvoid}, first, second;
    rolling_radius::Real, tracer_distance::Real, tracer_phase::Real=0f0,
    parameter_start::Real=0f0, parameter_finish::Real=4f0 * Float32(pi),
    draw_parameter::Real=parameter_finish,
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    first_value = (Cfloat(first[1]), Cfloat(first[2]), Cfloat(first[3]))
    second_value = (Cfloat(second[1]), Cfloat(second[2]), Cfloat(second[3]))
    geometry = _cycloid_geometry(; rolling_radius, tracer_distance, tracer_phase,
        parameter_start, parameter_finish, draw_parameter)
    style = _shape_style(color, brush_size)
    result = @ccall shape_create_cycloid(state_ptr::Ptr{Cvoid},
        first_value::NTuple{3, Cfloat}, second_value::NTuple{3, Cfloat},
        geometry::BridgeCycloidGeometry,
        style::BridgeShapeStyle)::BridgeShapeCycloidResult
    return checked_bridge_result("create_new_cycloid", result)
end

"""Return one Cycloid host's literal endpoint positions and scalar geometry."""
function get_cycloid_geometry(state_ptr::Ptr{Cvoid}, entity::Integer)
    @ccall shape_get_cycloid(state_ptr::Ptr{Cvoid},
        UInt64(entity)::UInt64)::BridgeShapeCycloidQueryResult
end

"""Atomically replace one Cycloid host's complete scalar description."""
function set_cycloid_geometry(state_ptr::Ptr{Cvoid}, entity::Integer;
    rolling_radius::Real, tracer_distance::Real, tracer_phase::Real=0f0,
    parameter_start::Real, parameter_finish::Real, draw_parameter::Real)
    geometry = _cycloid_geometry(; rolling_radius, tracer_distance, tracer_phase,
        parameter_start, parameter_finish, draw_parameter)
    status = @ccall shape_set_cycloid(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        geometry::BridgeCycloidGeometry)::Int32
    checked_bridge_status("set_cycloid_geometry", status)
    return nothing
end

"""Advance one Cycloid's reveal frontier within its directed domain."""
function set_cycloid_frontier(
    state_ptr::Ptr{Cvoid}, entity::Integer, frontier::Real)
    status = @ccall shape_set_cycloid_frontier(state_ptr::Ptr{Cvoid},
        UInt64(entity)::UInt64, Cfloat(frontier)::Cfloat)::Int32
    checked_bridge_status("set_cycloid_frontier", status)
    return nothing
end

"""Create an ordinary Cycloid whose tracer lies on the rolling circle."""
function create_new_ordinary_cycloid(state_ptr::Ptr{Cvoid}, first, second,
    radius::Real; kwargs...)
    radius > 0 || throw(ArgumentError("Cycloid radius must be positive"))
    create_new_cycloid(state_ptr, first, second; rolling_radius=radius,
        tracer_distance=radius, kwargs...)
end

"""Create a curtate Cycloid with its tracer strictly inside the rolling circle."""
function create_new_curtate_cycloid(state_ptr::Ptr{Cvoid}, first, second,
    radius::Real, tracer_distance::Real; kwargs...)
    0 <= tracer_distance < radius ||
        throw(ArgumentError("curtate Cycloid requires 0 <= tracer distance < radius"))
    create_new_cycloid(state_ptr, first, second; rolling_radius=radius,
        tracer_distance=tracer_distance, kwargs...)
end

"""Create a prolate Cycloid with its tracer strictly outside the rolling circle."""
function create_new_prolate_cycloid(state_ptr::Ptr{Cvoid}, first, second,
    radius::Real, tracer_distance::Real; kwargs...)
    tracer_distance > radius > 0 ||
        throw(ArgumentError("prolate Cycloid requires tracer distance > radius > 0"))
    create_new_cycloid(state_ptr, first, second; rolling_radius=radius,
        tracer_distance=tracer_distance, kwargs...)
end

"""Create the internal-trochoid representation of an ellipse with semiaxes `a ≥ b`."""
function create_new_ellipse(state_ptr::Ptr{Cvoid}, center, a::Real, b::Real;
    draw_parameter::Real=2f0 * Float32(pi),
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    a >= b > 0 || throw(ArgumentError("ellipse semiaxes require a >= b > 0"))
    create_new_trochoid(state_ptr, center; mode=TROCHOID_INTERNAL,
        fixed_radius=a + b, rolling_radius=(a + b) / 2,
        tracer_distance=(a - b) / 2, draw_parameter=draw_parameter,
        color=color, brush_size=brush_size)
end

"""Create one external equal-radius cardioid."""
function create_new_cardioid(state_ptr::Ptr{Cvoid}, center, radius::Real;
    draw_parameter::Real=2f0 * Float32(pi),
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    radius > 0 || throw(ArgumentError("cardioid radius must be positive"))
    create_new_trochoid(state_ptr, center; fixed_radius=radius,
        rolling_radius=radius, tracer_distance=radius,
        draw_parameter=draw_parameter, color=color, brush_size=brush_size)
end

"""Create one equal-radius external limacon with explicit tracer distance."""
function create_new_limacon(state_ptr::Ptr{Cvoid}, center, radius::Real,
    tracer_distance::Real; draw_parameter::Real=2f0 * Float32(pi),
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    radius > 0 || throw(ArgumentError("limacon radius must be positive"))
    tracer_distance >= 0 ||
        throw(ArgumentError("limacon tracer distance must be nonnegative"))
    create_new_trochoid(state_ptr, center; fixed_radius=radius,
        rolling_radius=radius, tracer_distance=tracer_distance,
        draw_parameter=draw_parameter, color=color, brush_size=brush_size)
end

"""Derive one rational Trochoid's rolling radius and minimal closure period."""
function _rational_trochoid_parameters(fixed_radius::Real, k::Rational)
    isfinite(fixed_radius) && fixed_radius > 0 ||
        throw(ArgumentError("trochoid fixed radius must be finite and positive"))
    k > 0 || throw(ArgumentError("trochoid k must be positive"))
    rolling_radius = Float32(fixed_radius / k)
    period = 2f0 * Float32(pi) * Float32(denominator(k))
    isfinite(rolling_radius) && rolling_radius > 0 && isfinite(period) ||
        throw(ArgumentError("trochoid parameters must be finite"))
    return (; rolling_radius, period)
end

"""Create one rational Trochoid after validating mode and tracer geometry."""
function _create_rational_trochoid(state_ptr::Ptr{Cvoid}, center,
    mode, fixed_radius::Real, k::Rational, tracer_distance::Real;
    parameter_start::Real=0f0, parameter_finish::Union{Nothing,Real}=nothing,
    draw_parameter::Union{Nothing,Real}=nothing,
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    parameters = _rational_trochoid_parameters(fixed_radius, k)
    mode == TROCHOID_INTERNAL && k <= 1 &&
        throw(ArgumentError("internal trochoid k must be greater than one"))
    isfinite(tracer_distance) && tracer_distance >= 0 ||
        throw(ArgumentError("trochoid tracer distance must be finite and nonnegative"))
    finish = parameter_finish === nothing ?
        parameter_start + parameters.period : parameter_finish
    frontier = draw_parameter === nothing ? finish : draw_parameter
    create_new_trochoid(state_ptr, center; mode, fixed_radius,
        rolling_radius=parameters.rolling_radius, tracer_distance,
        parameter_start, parameter_finish=finish, draw_parameter=frontier,
        color, brush_size)
end

"""Create one closed external Trochoid with exact rational ratio `k = R/r`."""
function create_new_epitrochoid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational, tracer_distance::Real; kwargs...)
    _create_rational_trochoid(state_ptr, center, TROCHOID_EXTERNAL,
        fixed_radius, k, tracer_distance; kwargs...)
end

"""Create one closed internal Trochoid with exact rational ratio `k = R/r`."""
function create_new_hypotrochoid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational, tracer_distance::Real; kwargs...)
    _create_rational_trochoid(state_ptr, center, TROCHOID_INTERNAL,
        fixed_radius, k, tracer_distance; kwargs...)
end

"""Create one closed hypocycloid with exact rational ratio `k = R/r`."""
function create_new_hypocycloid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational; kwargs...)
    parameters = _rational_trochoid_parameters(fixed_radius, k)
    create_new_hypotrochoid(state_ptr, center, fixed_radius, k,
        parameters.rolling_radius; kwargs...)
end

"""Create the three-cusped hypocycloid known as a deltoid."""
function create_new_deltoid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real; kwargs...)
    create_new_hypocycloid(state_ptr, center, fixed_radius, 3 // 1; kwargs...)
end

"""Create the four-cusped hypocycloid known as an astroid."""
function create_new_astroid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real; kwargs...)
    create_new_hypocycloid(state_ptr, center, fixed_radius, 4 // 1; kwargs...)
end

"""Create the two-cusped epicycloid known as a Nephroid."""
function create_new_nephroid(state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real; kwargs...)
    parameters = _rational_trochoid_parameters(fixed_radius, 2 // 1)
    create_new_epitrochoid(state_ptr, center, fixed_radius, 2 // 1,
        parameters.rolling_radius; kwargs...)
end

"""Create one outlined arc from explicit coordinates."""
function create_new_circle(state_ptr::Ptr{Cvoid}, x::Real, y::Real, z::Real,
    radius::Real, start_theta::Real, sweep_theta::Real;
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    _create_arc(false, state_ptr, (x, y, z), radius,
        start_theta, sweep_theta, color, brush_size)
end

"""Create one outlined arc from a center vector."""
function create_new_circle(state_ptr::Ptr{Cvoid}, center,
    radius::Real, start_theta::Real, sweep_theta::Real, color, brush_size::Real)
    _create_arc(false, state_ptr, center, radius,
        start_theta, sweep_theta, color, brush_size)
end

"""Create one filled arc from explicit coordinates."""
function create_new_filledcircle(state_ptr::Ptr{Cvoid}, x::Real, y::Real, z::Real,
    radius::Real, start_theta::Real, sweep_theta::Real;
    color=BridgeColor(0, 0, 0, 0), brush_size::Real=0f0)
    _create_arc(true, state_ptr, (x, y, z), radius,
        start_theta, sweep_theta, color, brush_size)
end

"""Create one filled arc from a center vector."""
function create_new_filledcircle(state_ptr::Ptr{Cvoid}, center,
    radius::Real, start_theta::Real, sweep_theta::Real, color, brush_size::Real)
    _create_arc(true, state_ptr, center, radius,
        start_theta, sweep_theta, color, brush_size)
end

"""Create one native two-circle region through its generic ABI constructor."""
function _create_circle_region(operation::Integer, state_ptr::Ptr{Cvoid},
    first_center, first_radius::Real, second_center, second_radius::Real, color)
    first = (Cfloat(first_center[1]), Cfloat(first_center[2]), Cfloat(first_center[3]))
    second = (Cfloat(second_center[1]), Cfloat(second_center[2]),
        Cfloat(second_center[3]))
    geometry = BridgeCircleRegionGeometry(
        Int32(operation), Cfloat(first_radius), Cfloat(second_radius))
    style = _shape_style(color, 0f0)
    @ccall shape_create_circle_region(state_ptr::Ptr{Cvoid},
        first::NTuple{3, Cfloat}, second::NTuple{3, Cfloat},
        geometry::BridgeCircleRegionGeometry,
        style::BridgeShapeStyle)::BridgeShapeCircleRegion
end

"""Create the filled intersection of two properly overlapping circles."""
function create_new_lens(state_ptr::Ptr{Cvoid}, first_center, first_radius::Real,
    second_center, second_radius::Real; color=BridgeColor(0, 0, 0, 0))
    _create_circle_region(0, state_ptr, first_center, first_radius,
        second_center, second_radius, color)
end

"""Create the filled directional difference of the first circle minus the second."""
function create_new_lune(state_ptr::Ptr{Cvoid}, first_center, first_radius::Real,
    second_center, second_radius::Real; color=BridgeColor(0, 0, 0, 0))
    _create_circle_region(1, state_ptr, first_center, first_radius,
        second_center, second_radius, color)
end

"""Create one triangle from keyword vertex coordinates."""
function create_new_triangle(state_ptr::Ptr{Cvoid};
    x1::Real=0f0, y1::Real=0f0, z1::Real=0f0,
    x2::Real=0f0, y2::Real=0f0, z2::Real=0f0,
    x3::Real=0f0, y3::Real=0f0, z3::Real=0f0,
    color=BridgeColor(0, 0, 0, 0))
    vertices = ((Cfloat(x1), Cfloat(y1), Cfloat(z1)),
        (Cfloat(x2), Cfloat(y2), Cfloat(z2)),
        (Cfloat(x3), Cfloat(y3), Cfloat(z3)))
    style = _shape_style(color, 0f0)
    @ccall shape_create_triangle(state_ptr::Ptr{Cvoid},
        vertices::NTuple{3, NTuple{3, Cfloat}},
        style::BridgeShapeStyle)::BridgeShapeTriangle
end

"""Create one triangle from vector positions."""
function create_new_triangle(state_ptr::Ptr{Cvoid}, first, second, third, color)
    create_new_triangle(state_ptr; x1=first[1], y1=first[2], z1=first[3],
        x2=second[1], y2=second[2], z2=second[3],
        x3=third[1], y3=third[2], z3=third[3], color=color)
end

"""Create one square from keyword vertex coordinates."""
function create_new_square(state_ptr::Ptr{Cvoid};
    x1::Real=0f0, y1::Real=0f0, z1::Real=0f0,
    x2::Real=0f0, y2::Real=0f0, z2::Real=0f0,
    x3::Real=0f0, y3::Real=0f0, z3::Real=0f0,
    x4::Real=0f0, y4::Real=0f0, z4::Real=0f0,
    color=BridgeColor(0, 0, 0, 0))
    vertices = BridgeSquareVertices(((Cfloat(x1), Cfloat(y1), Cfloat(z1)),
        (Cfloat(x2), Cfloat(y2), Cfloat(z2)),
        (Cfloat(x3), Cfloat(y3), Cfloat(z3)),
        (Cfloat(x4), Cfloat(y4), Cfloat(z4))))
    style = _shape_style(color, 0f0)
    @ccall shape_create_square(state_ptr::Ptr{Cvoid},
        vertices::BridgeSquareVertices,
        style::BridgeShapeStyle)::BridgeShapeSquare
end

"""Create one square from vector positions."""
function create_new_square(state_ptr::Ptr{Cvoid}, first, second, third, fourth, color)
    create_new_square(state_ptr; x1=first[1], y1=first[2], z1=first[3],
        x2=second[1], y2=second[2], z2=second[3],
        x3=third[1], y3=third[2], z3=third[3],
        x4=fourth[1], y4=fourth[2], z4=fourth[3], color=color)
end

"""Create one pentagon from keyword vertex coordinates."""
function create_new_pentagon(state_ptr::Ptr{Cvoid};
    x1::Real=0f0, y1::Real=0f0, z1::Real=0f0,
    x2::Real=0f0, y2::Real=0f0, z2::Real=0f0,
    x3::Real=0f0, y3::Real=0f0, z3::Real=0f0,
    x4::Real=0f0, y4::Real=0f0, z4::Real=0f0,
    x5::Real=0f0, y5::Real=0f0, z5::Real=0f0,
    color=BridgeColor(0, 0, 0, 0))
    vertices = BridgePentagonVertices(((Cfloat(x1), Cfloat(y1), Cfloat(z1)),
        (Cfloat(x2), Cfloat(y2), Cfloat(z2)),
        (Cfloat(x3), Cfloat(y3), Cfloat(z3)),
        (Cfloat(x4), Cfloat(y4), Cfloat(z4)),
        (Cfloat(x5), Cfloat(y5), Cfloat(z5))))
    style = _shape_style(color, 0f0)
    @ccall shape_create_pentagon(state_ptr::Ptr{Cvoid},
        vertices::BridgePentagonVertices,
        style::BridgeShapeStyle)::BridgeShapePentagon
end

"""Create one pentagon from vector positions."""
function create_new_pentagon(state_ptr::Ptr{Cvoid}, first, second, third,
    fourth, fifth, color)
    create_new_pentagon(state_ptr; x1=first[1], y1=first[2], z1=first[3],
        x2=second[1], y2=second[2], z2=second[3],
        x3=third[1], y3=third[2], z3=third[3],
        x4=fourth[1], y4=fourth[2], z4=fourth[3],
        x5=fifth[1], y5=fifth[2], z5=fifth[3], color=color)
end

"""Read one packed entity's immutable query projection."""
function get_point(state_ptr::Ptr{Cvoid}, entity::Integer)
    @ccall shape_get_view(state_ptr::Ptr{Cvoid},
        UInt64(entity)::UInt64)::BridgePointView
end

"""Set one packed entity visible."""
function show_point(state_ptr::Ptr{Cvoid}, entity::Integer)
    status = @ccall shape_set_visible(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        UInt8(1)::UInt8)::Int32
    checked_bridge_status("show_point", status)
    return nothing
end

"""Set one packed entity hidden."""
function hide_point(state_ptr::Ptr{Cvoid}, entity::Integer)
    status = @ccall shape_set_visible(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        UInt8(0)::UInt8)::Int32
    checked_bridge_status("hide_point", status)
    return nothing
end

"""Hide each packed entity in one bounded collection."""
function hide_point_batch(state_ptr::Ptr{Cvoid}, entities)
    for entity in entities
        hide_point(state_ptr, entity)
    end
    return nothing
end

"""Set one packed entity's transform position."""
function set_point_position(state_ptr::Ptr{Cvoid}, entity::Integer,
    x::Real, y::Real, z::Real)
    position = (Cfloat(x), Cfloat(y), Cfloat(z))
    status = @ccall shape_set_position(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        position::NTuple{3, Cfloat})::Int32
    checked_bridge_status("set_point_position", status)
    return nothing
end

"""Set one packed entity's transform position from a vector."""
function set_point_position(state_ptr::Ptr{Cvoid}, entity::Integer, position)
    set_point_position(state_ptr, entity, position[1], position[2], position[3])
end

"""Set one packed entity's transform position and return status."""
set_point_position_status(state_ptr::Ptr{Cvoid}, entity::Integer, position) =
    set_point_position(state_ptr, entity, position)

"""Set one packed entity's transform position from coordinates and return status."""
set_point_position_status(state_ptr::Ptr{Cvoid}, entity::Integer,
    x::Real, y::Real, z::Real) = set_point_position(state_ptr, entity, x, y, z)

"""Set one packed entity's render color."""
function set_point_color(state_ptr::Ptr{Cvoid}, entity::Integer, color)
    value = _shape_color(color)
    status = @ccall shape_set_color(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        value::BridgeColor)::Int32
    checked_bridge_status("set_point_color", status)
    return nothing
end

"""Set one packed entity's active render color."""
function set_point_active_color(state_ptr::Ptr{Cvoid}, entity::Integer, color)
    value = _shape_color(color)
    @ccall shape_set_active_color(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        value::BridgeColor)::Int32
end

"""Set one packed entity's brush size."""
function set_point_brush(state_ptr::Ptr{Cvoid}, entity::Integer, brush_size::Real)
    status = @ccall shape_set_brush_size(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        Cfloat(brush_size)::Cfloat)::Int32
    checked_bridge_status("set_point_brush", status)
    return nothing
end

"""Set one packed entity's brush size and return status."""
set_point_brush_size(state_ptr::Ptr{Cvoid}, entity::Integer, brush_size::Real) =
    set_point_brush(state_ptr, entity, brush_size)

"""Atomically set one arc host's radius, start angle, and signed sweep."""
function set_arc_geometry(state_ptr::Ptr{Cvoid}, entity::Integer,
    radius::Real, start_theta::Real, sweep_theta::Real)
    arc = BridgeArcGeometry(
        Cfloat(radius), Cfloat(start_theta), Cfloat(sweep_theta))
    status = @ccall shape_set_arc(state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        arc::BridgeArcGeometry)::Int32
    checked_bridge_status("set_arc_geometry", status)
    return nothing
end