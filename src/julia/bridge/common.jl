"""
Cache addresses of Odin bridge functions exported by the Euclid executable.

A normal Julia JIT session can resolve bare `@ccall` names from the host process,
but code restored from a PackageCompiler sysimage cannot do so reliably on Windows.
Host exports remain at fixed addresses for the lifetime of the process.
"""
HOST_SYMBOL_CACHE = Dict{Symbol, Ptr{Cvoid}}()

"""
Resolve an Odin bridge function exported by the Euclid executable.

Windows sysimage code must call bridge functions through explicit pointers because
the functions belong to the host executable rather than a DLL in Julia's loader path.
Resolved addresses are cached in `HOST_SYMBOL_CACHE`.
"""
function host_symbol(name::Symbol)
    get!(HOST_SYMBOL_CACHE, name) do
        # A null module name asks Windows for the module containing the process entry
        # point: euclid.exe. This must not be replaced with a libjulia module handle.
        module_handle = Base.@ccall "kernel32".GetModuleHandleW(
            C_NULL::Ptr{UInt16})::Ptr{Cvoid}
        module_handle == C_NULL && error("could not resolve Euclid executable module")

        pointer = Base.@ccall "kernel32".GetProcAddress(
            module_handle::Ptr{Cvoid}, String(name)::Cstring)::Ptr{Cvoid}
        pointer == C_NULL && error("could not resolve Euclid host symbol: $name")
        pointer
    end
end

"""
Call an Odin bridge export using Julia's typed `@ccall` syntax.

This module-local macro intentionally shadows `Base.@ccall` for the bridge wrapper
files. On Windows it rewrites the bare function name to a pointer resolved from the
Euclid executable, allowing calls compiled into a PackageCompiler sysimage to work.
Other platforms retain Julia's normal process-wide symbol lookup behavior.
"""
macro ccall(expression)
    if !Sys.iswindows()
        return esc(:(Base.@ccall $expression))
    end

    call_expression = expression.args[1]
    function_name = call_expression.args[1]
    function_name isa Symbol || error("Euclid bridge calls require a bare host symbol")

    # Base.@ccall represents a function-pointer callee as an interpolated AST node.
    # GlobalRef keeps the resolver bound to OdinJuliaBridge when this expansion is
    # compiled into a sysimage and later restored into an embedded Julia runtime.
    rewritten_call = copy(call_expression)
    resolver = GlobalRef(@__MODULE__, :host_symbol)
    rewritten_call.args[1] = Expr(:$, :($resolver($(QuoteNode(function_name)))))
    rewritten = Expr(:(::), rewritten_call, expression.args[2])
    return esc(:(Base.@ccall $rewritten))
end

struct BridgeColor
    r::UInt8
    g::UInt8
    b::UInt8
    a::UInt8
end

"""
Radius and arc angle bounds for one circle shape.

Mirrors the Odin `Bridge_Arc_Geometry` ABI struct field-for-field.
"""
struct BridgeArcGeometry
    radius::Cfloat
    start_theta::Cfloat
    sweep_theta::Cfloat
end

"""Two-circle region operation and radii matching the native ABI layout."""
struct BridgeCircleRegionGeometry
    operation::Int32
    first_radius::Cfloat
    second_radius::Cfloat
end

"""Complete mutable trochoid description matching the native ABI layout."""
struct BridgeTrochoidGeometry
    mode::Int32
    fixed_radius::Cfloat
    rolling_radius::Cfloat
    tracer_distance::Cfloat
    tracer_phase::Cfloat
    rotation::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    draw_parameter::Cfloat
end

"""Complete permanent-guide description matching the native ABI layout."""
struct BridgeTrochoidToolGeometry
    mode::Int32
    fixed_radius::Cfloat
    rolling_radius::Cfloat
    parameter::Cfloat
    rotation::Cfloat
    orientation_phase::Cfloat
end

"""Complete mutable literal-line cycloid description matching the native ABI."""
struct BridgeCycloidGeometry
    rolling_radius::Cfloat
    tracer_distance::Cfloat
    tracer_phase::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    draw_parameter::Cfloat
end

"""Complete permanent Cycloid-guide description matching the native ABI."""
struct BridgeCycloidToolGeometry
    rolling_radius::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    parameter::Cfloat
    orientation_phase::Cfloat
end

"""Finite directed parabola geometry matching the native ABI field-for-field."""
struct BridgeParabolaGeometry
    focal_distance::Cfloat
    rotation::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    draw_parameter::Cfloat
end

"""One finite hyperbola with common geometry and frontier for both branches."""
struct BridgeHyperbolaGeometry
    semimajor::Cfloat
    semiminor::Cfloat
    rotation::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    draw_parameter::Cfloat
end

"""Inwards-inspired guide configuration matching the native ABI."""
struct BridgeParabolaToolGeometry
    focal_distance::Cfloat
    link_length::Cfloat
    rotation::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    parameter::Cfloat
end

"""Three-rail paired-tracer configuration matching the native ABI."""
struct BridgeHyperbolaToolGeometry
    semimajor::Cfloat
    semiminor::Cfloat
    rotation::Cfloat
    parameter_start::Cfloat
    parameter_finish::Cfloat
    parameter::Cfloat
    rail_half_length::Cfloat
end

"""
Four vertices for one square shape.

Mirrors the Odin `Bridge_Square_Vertices` ABI struct field-for-field.
"""
struct BridgeSquareVertices
    vertices::NTuple{4, NTuple{3, Cfloat}}
end

"""
Five vertices for one pentagon shape.

Mirrors the Odin `Bridge_Pentagon_Vertices` ABI struct field-for-field.
"""
struct BridgePentagonVertices
    vertices::NTuple{5, NTuple{3, Cfloat}}
end

"""Canonical presentation values passed to shape constructors."""
struct BridgeShapeStyle
    color::BridgeColor
    brush_size::Cfloat
end

"""Position and presentation values passed to standalone shape constructors."""
struct BridgePositionedShapeInput
    position::NTuple{3, Cfloat}
    style::BridgeShapeStyle
end

"""Direct targets and policy for one distance constraint."""
struct BridgeDistanceConstraintInput
    first::UInt64
    second::UInt64
    length::Cfloat
    movement::Int32
    enabled::UInt8
end

"""Direct targets and policy for one angle constraint."""
struct BridgeAngleConstraintInput
    first::UInt64
    pivot::UInt64
    second::UInt64
    limit::Cfloat
    movement::Int32
    enabled::UInt8
end

"""Result of constructing one standalone entity."""
struct BridgeShapeEntityResult
    status::Int32
    index::UInt64
end

"""Pointer-free component projection for one packed entity."""
struct BridgePointView
    status::Int32
    index::UInt64
    point_type::Int32
    do_draw::UInt8
    has_position::UInt8
    has_color::UInt8
    has_active_feature::UInt8
    pos::NTuple{3, Cfloat}
    color::BridgeColor
    active_color::BridgeColor
    has_active_color::UInt8
    brush_size::Cfloat
    active_child::UInt16
end

struct BridgeSolveResult
    status::Int32
    iterations::Int32
    initial_error::Cfloat
    final_error::Cfloat
    converged::UInt8
end

struct BridgeShapeLine
    status::Int32
    host_id::UInt64
    joint1_id::UInt64
    joint2_id::UInt64
end

struct BridgeShapeCircle
    status::Int32
    host_id::UInt64
end

const BridgeShapeFilledCircle = BridgeShapeCircle

"""Result of constructing one circle region and its direct centers."""
struct BridgeShapeCircleRegion
    status::Int32
    host_id::UInt64
    first_center_id::UInt64
    second_center_id::UInt64
end

"""Pointer-free result of querying one arc host's mutable geometry."""
struct BridgeShapeArcQueryResult
    status::Int32
    host_id::UInt64
    arc::BridgeArcGeometry
end

"""Pointer-free plane orientation query; quaternion components are local-to-world XYZW."""
struct BridgeShapeOrientationResult
    status::Int32
    orientation::NTuple{4,Cfloat}
end

"""Result of constructing one animation-owned trochoid."""
struct BridgeShapeTrochoidResult
    status::Int32
    host_id::UInt64
end

"""Pointer-free result of querying one trochoid's mutable geometry."""
struct BridgeShapeTrochoidQueryResult
    status::Int32
    host_id::UInt64
    geometry::BridgeTrochoidGeometry
end

"""Result of constructing one animation-owned conic curve host."""
struct BridgeShapeConicResult
    status::Int32
    host_id::UInt64
end

"""Pointer-free query of one parabola's complete analytic description."""
struct BridgeShapeParabolaQueryResult
    status::Int32
    host_id::UInt64
    geometry::BridgeParabolaGeometry
end

"""Pointer-free query of one complete hyperbola's analytic description."""
struct BridgeShapeHyperbolaQueryResult
    status::Int32
    host_id::UInt64
    geometry::BridgeHyperbolaGeometry
    branches::Int32
end

"""Result of constructing one literal-line Cycloid and both endpoints."""
struct BridgeShapeCycloidResult
    status::Int32
    host_id::UInt64
    first_id::UInt64
    second_id::UInt64
end

"""Pointer-free result of querying one Cycloid's line and scalar geometry."""
struct BridgeShapeCycloidQueryResult
    status::Int32
    host_id::UInt64
    first::NTuple{3,Cfloat}
    second::NTuple{3,Cfloat}
    geometry::BridgeCycloidGeometry
end

struct BridgeShapeTriangle
    status::Int32
    host_id::UInt64
    joint1_id::UInt64
    joint2_id::UInt64
    joint3_id::UInt64
end

struct BridgeShapeSquare
    status::Int32
    host_id::UInt64
    joint1_id::UInt64
    joint2_id::UInt64
    joint3_id::UInt64
    joint4_id::UInt64
end

struct BridgeShapePentagon
    status::Int32
    host_id::UInt64
    joint1_id::UInt64
    joint2_id::UInt64
    joint3_id::UInt64
    joint4_id::UInt64
    joint5_id::UInt64
end

const BRIDGE_STATUS_OK = Int32(0)
const BRIDGE_STATUS_INVALID_INDEX = Int32(1)
const BRIDGE_STATUS_INVALID_ARGUMENT = Int32(2)
const BRIDGE_STATUS_INVALID_GRAPH = Int32(3)
const BRIDGE_STATUS_INVALID_CONSTRAINT = Int32(4)
const BRIDGE_STATUS_OUT_OF_CAPACITY = Int32(5)
const BRIDGE_STATUS_ILLEGAL_STATE = Int32(6)
const BRIDGE_STATUS_NON_CONVERGED = Int32(7)
const BRIDGE_STATUS_NOT_FOUND = Int32(8)
const BRIDGE_STATUS_SCHEMA_MISMATCH = Int32(9)

"""Report one rejected or illegal Julia-to-native bridge operation."""
struct BridgeError <: Exception
    operation::String
    status::Int32
end

"""Throw with native operation context when a bridge status is not successful."""
function checked_bridge_status(operation::AbstractString, status::Int32)
    status == BRIDGE_STATUS_OK ||
        throw(BridgeError(String(operation), status))
    return nothing
end

"""Return a successful native constructor/query result or throw with context."""
function checked_bridge_result(operation::AbstractString, result)
    checked_bridge_status(operation, result.status)
    return result
end

"""Return a textual native status for diagnostics and actor failure reporting."""
function Base.showerror(io::IO, error::BridgeError)
    print(io, "Euclid bridge operation ", error.operation,
        " failed with status ", error.status)
end

"""Canonical shape-view kinds; these are not renderer packet discriminants."""
const SHAPE_KIND_POINT = Int32(0)
const SHAPE_KIND_LINE = Int32(1)
const SHAPE_KIND_ARC = Int32(2)
const SHAPE_KIND_FILLED_ARC = Int32(3)
const SHAPE_KIND_CIRCLE_REGION = Int32(4)
const SHAPE_KIND_TROCHOID = Int32(5)
const SHAPE_KIND_CYCLOID = Int32(7)
const SHAPE_KIND_PARABOLA = Int32(9)
const SHAPE_KIND_HYPERBOLA = Int32(10)
const SHAPE_KIND_POLYGON = Int32(13)

const BRIDGE_VERSION = Int32(21)

const HYPERBOLA_POSITIVE = Int32(1)
const HYPERBOLA_NEGATIVE = Int32(2)
const HYPERBOLA_BOTH = Int32(0)
const BRIDGE_FEATURE_TYPED_ANIMATION_STATE = Int32(1 << 4)
const BRIDGE_FEATURE_ANIMATION_METADATA_CATALOG = Int32(1 << 5)
const BRIDGE_FEATURE_MIME_PRESENTATION = Int32(1 << 6)
const BRIDGE_FEATURE_TROCHOIDS = Int32(1 << 7)
const BRIDGE_FEATURE_CYCLOIDS = Int32(1 << 8)
const BRIDGE_FEATURE_CIRCLE_REGIONS = Int32(1 << 9)
const BRIDGE_FEATURE_ANIMATION_CONTENT_SPECIFICATION = Int32(1 << 10)
const BRIDGE_FEATURE_SETTLING_FORMATION = Int32(1 << 11)
const BRIDGE_FEATURE_CONICS = Int32(1 << 12)
const BRIDGE_FEATURE_NATIVE_MODIFIERS = Int32(1 << 13)
const BRIDGE_FEATURE_ACTIVE_OPERATIONS = Int32(1 << 14)
const BRIDGE_FEATURE_ACTIVE_GROUP_TRANSFORMS = Int32(1 << 15)
const BRIDGE_FEATURE_ACTIVE_POLYGON_TRACES = Int32(1 << 16)
const BRIDGE_FEATURE_NATIVE_ROLLING_OPERATIONS = Int32(1 << 17)
const BRIDGE_FEATURE_NATIVE_CONIC_OPERATIONS = Int32(1 << 18)
const POLYGON_TRACE_VERTEX_CAPACITY = 5

"""C-compatible native explicit-time modifier request."""
struct BridgeNativeModifierRequest
    kind::Int32
    entity::UInt64
    second_entity::UInt64
    third_entity::UInt64
    elapsed::Cfloat
    duration::Cfloat
    start::NTuple{3,Cfloat}
    second::NTuple{3,Cfloat}
    third::NTuple{3,Cfloat}
    displacement::NTuple{3,Cfloat}
    axis_a::NTuple{3,Cfloat}
    axis_b::NTuple{3,Cfloat}
    angle::Cfloat
    radius::Cfloat
    brush::Cfloat
    color_packed::UInt32
    scalar::Cfloat
    integer::Int32
    flag::Bool
end

"""One activation-time point in a native bounded group transform."""
struct BridgeActiveGroupTransformTarget
    entity::UInt64
    start::NTuple{3,Cfloat}
end

"""C-compatible bounded activation snapshot for one rigid group transform."""
struct BridgeActiveGroupTransformRequest
    modifier::BridgeNativeModifierRequest
    target_count::Int32
    targets::NTuple{16,BridgeActiveGroupTransformTarget}
    orientation_entity::UInt64
    orientation::NTuple{4,Cfloat}
    oriented::Bool
end

"""One activation-time vertex in a native bounded polygon trace."""
struct BridgeActivePolygonTraceTarget
    entity::UInt64
    start::NTuple{3,Cfloat}
end

"""C-compatible ordered vertex snapshot for one native polygon trace."""
struct BridgeActivePolygonTraceRequest
    modifier::BridgeNativeModifierRequest
    vertex_count::Int32
    vertices::NTuple{5,BridgeActivePolygonTraceTarget}
end

"""Construct a native modifier request with zeroed optional payload fields."""
function BridgeNativeModifierRequest(
    kind::Integer, entity::Integer, elapsed::Real, duration::Real,
    start, displacement)
    zero3 = (Cfloat(0), Cfloat(0), Cfloat(0))
    return BridgeNativeModifierRequest(
        Int32(kind), UInt64(entity), UInt64(0), UInt64(0),
        Cfloat(elapsed), Cfloat(duration),
        (Cfloat(start[1]), Cfloat(start[2]), Cfloat(start[3])), zero3, zero3,
        (Cfloat(displacement[1]), Cfloat(displacement[2]), Cfloat(displacement[3])),
        zero3, zero3,
        Cfloat(0), Cfloat(0), Cfloat(0), UInt32(0), Cfloat(0), Int32(0), false)
end

const TROCHOID_EXTERNAL = Int32(0)
const TROCHOID_INTERNAL = Int32(1)

"""
Construct a new BridgeColor from standard Julia color types

--------

Takes in a Julia color and returns `BridgeColor`
"""
function bridge_color(c::Colorant)
    rgba = RGBA(c)
    BridgeColor(
        UInt8(round(Int, rgba.r * 255.0)),
        UInt8(round(Int, rgba.g * 255.0)),
        UInt8(round(Int, rgba.b * 255.0)),
        UInt8(round(Int, rgba.alpha * 255.0)))
end

"""Preserve an already-packed bridge color without conversion or rounding."""
bridge_color(color::BridgeColor) = color

"""Return one named Julia logo color, or `nothing` for other color names."""
function julia_palette_color(name::AbstractString)
    if name == "julia_blue"
        return BridgeColor(0x40, 0x63, 0xd8, 0xff)
    elseif name == "julia_green"
        return BridgeColor(0x38, 0x98, 0x26, 0xff)
    elseif name == "julia_purple"
        return BridgeColor(0x95, 0x58, 0xb2, 0xff)
    elseif name == "julia_red"
        return BridgeColor(0xcb, 0x3c, 0x33, 0xff)
    end
    return nothing
end

function bridge_color(name::Symbol)
    text = String(name)
    palette_color = julia_palette_color(text)
    return palette_color === nothing ? bridge_color(parse(Colorant, text)) : palette_color
end
function bridge_color(name::AbstractString)
    palette_color = julia_palette_color(name)
    return palette_color === nothing ? bridge_color(parse(Colorant, name)) : palette_color
end
