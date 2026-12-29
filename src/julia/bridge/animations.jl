const ANIMATION_OPERATION_ENTER = Int32(1)
const ANIMATION_OPERATION_TICK = Int32(2)
const ANIMATION_OPERATION_EXIT = Int32(3)
const ANIMATION_OPERATION_PRESENTATION_SELECTION_CHANGED = Int32(4)
const ANIMATION_OPERATION_SHOW_COMPLETED = Int32(5)
"""Typed non-owning identity for one animation value stored by the native host."""
struct AnimationKey{T}
    value::UInt64
end

"""C-compatible animation key and deterministic schema identity."""
struct AnimationValueIdentityABI
    key::UInt64
    schema_low::UInt64
    schema_high::UInt64
end

"""C-compatible result metadata for native catalogue path copies."""
struct AnimationImplementationPathMetadata
    byte_count::Int32
    node_kind::Int32
end

const ANIMATION_VALUE_MAX_PAYLOAD_BYTES = 16 * 1024
const ANIMATION_IMPLEMENTATION_PATH_MAX_BYTES = 2 * 1024
const ANIMATION_SCHEMA_FNV_OFFSET = UInt128(0x6c62272e07bb014262b821756295c58d)
const ANIMATION_SCHEMA_FNV_PRIME = UInt128(0x0000000001000000000000000000013b)

"""Capture an authored label reveal for the current animation tick transaction."""
function reveal_label!(
    state_ptr::Ptr{Cvoid}, entity::Integer, duration::Real)
    return @ccall shape_reveal_label(
        state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        Cfloat(duration)::Cfloat)::Int32
end

"""Capture an authored filled-region reveal for the current animation tick."""
function reveal_region!(
    state_ptr::Ptr{Cvoid}, entity::Integer, duration::Real)
    return @ccall shape_reveal_region(
        state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        Cfloat(duration)::Cfloat)::Int32
end

"""Capture an authored compass-sector reveal that forms behind the swinging leg."""
function reveal_sweep!(
    state_ptr::Ptr{Cvoid}, entity::Integer, duration::Real)
    return @ccall shape_reveal_sweep(
        state_ptr::Ptr{Cvoid}, UInt64(entity)::UInt64,
        Cfloat(duration)::Cfloat)::Int32
end

const NATIVE_MODIFIER_IDENTITY = Int32(0)
const NATIVE_MODIFIER_SET_POINT_POSITION = Int32(1)
const NATIVE_MODIFIER_PEN_DESCEND = Int32(2)
const NATIVE_MODIFIER_PEN_RISE = Int32(3)
const NATIVE_MODIFIER_PEN_POSE = Int32(4)
const NATIVE_MODIFIER_COMPASS_DESCEND = Int32(5)
const NATIVE_MODIFIER_COMPASS_RISE = Int32(6)
const NATIVE_MODIFIER_DRAW_POINT = Int32(7)
const NATIVE_MODIFIER_DRAW_LINE = Int32(8)
const NATIVE_MODIFIER_DRAW_CIRCLE = Int32(9)
const NATIVE_MODIFIER_DRAW_FILLED_CIRCLE = Int32(10)
const NATIVE_MODIFIER_COMPLETE_POINT = Int32(11)
const NATIVE_MODIFIER_COMPLETE_LINE = Int32(12)
const NATIVE_MODIFIER_COMPLETE_CIRCLE = Int32(13)
const NATIVE_MODIFIER_TRANSLATE_POINT = Int32(14)
const NATIVE_MODIFIER_ROTATE_POINT = Int32(15)
const NATIVE_MODIFIER_REFLECT_POINT_XY_ABOVE = Int32(16)
const NATIVE_MODIFIER_REFLECT_POINT_XY_BELOW = Int32(17)
const NATIVE_MODIFIER_PEN_TILT = Int32(18)
const NATIVE_MODIFIER_PEN_CONE = Int32(19)
const NATIVE_MODIFIER_PEN_DRAG = Int32(20)
const NATIVE_MODIFIER_PEN_TRANSFER = Int32(21)
const NATIVE_MODIFIER_COMPASS_TRANSFER = Int32(22)
const NATIVE_MODIFIER_COMPASS_HIGHLIGHT = Int32(23)
const NATIVE_MODIFIER_LINE_SEGMENT = Int32(24)
const NATIVE_MODIFIER_REFLECT_ANGLE_MARKER = Int32(25)
const NATIVE_MODIFIER_PEN_HIGHLIGHT_POINT = Int32(26)
const NATIVE_MODIFIER_PEN_STROKE = Int32(27)
const NATIVE_MODIFIER_EXTEND_LINE = Int32(28)
const NATIVE_MODIFIER_TWO_SEGMENT_STROKE = Int32(29)
const NATIVE_MODIFIER_CYCLOID_PLACE = Int32(30)
const NATIVE_MODIFIER_CYCLOID_DESCEND = Int32(31)
const NATIVE_MODIFIER_CYCLOID_DRAW = Int32(32)
const NATIVE_MODIFIER_CYCLOID_RISE = Int32(33)
const NATIVE_MODIFIER_TROCHOID_PLACE = Int32(34)
const NATIVE_MODIFIER_TROCHOID_DESCEND = Int32(35)
const NATIVE_MODIFIER_TROCHOID_DRAW = Int32(36)
const NATIVE_MODIFIER_TROCHOID_RISE = Int32(37)
const NATIVE_MODIFIER_PARABOLA_PLACE = Int32(38)
const NATIVE_MODIFIER_PARABOLA_DESCEND = Int32(39)
const NATIVE_MODIFIER_PARABOLA_DRAW = Int32(40)
const NATIVE_MODIFIER_PARABOLA_RISE = Int32(41)
const NATIVE_MODIFIER_HYPERBOLA_PLACE = Int32(42)
const NATIVE_MODIFIER_HYPERBOLA_DESCEND = Int32(43)
const NATIVE_MODIFIER_HYPERBOLA_DRAW = Int32(44)
const NATIVE_MODIFIER_HYPERBOLA_RISE = Int32(45)
const NATIVE_MODIFIER_ROTATE_SHAPE_ORIENTATION = Int32(46)
const NATIVE_MODIFIER_CONSTRUCT_POINT = Int32(47)
const NATIVE_MODIFIER_CONSTRUCT_LINE = Int32(48)
const NATIVE_MODIFIER_CONSTRUCT_CIRCLE = Int32(49)
const NATIVE_MODIFIER_CONSTRUCT_FILLED_CIRCLE = Int32(50)
const NATIVE_MODIFIER_PEN_HIGHLIGHT_SEQUENCE = Int32(51)
const NATIVE_MODIFIER_COMPASS_HIGHLIGHT_SEQUENCE = Int32(52)
const NATIVE_ACTIVE_POLYGON_TRACE = Int32(53)
const NATIVE_MODIFIER_CYCLOID_SEQUENCE = Int32(54)
const NATIVE_MODIFIER_TROCHOID_SEQUENCE = Int32(55)
const NATIVE_MODIFIER_PARABOLA_SEQUENCE = Int32(56)
const NATIVE_MODIFIER_HYPERBOLA_SEQUENCE = Int32(57)

"""Capture one native explicit-time identity modifier in the current scene batch."""
function apply_native_identity(
    state_ptr::Ptr{Cvoid})
    request = BridgeNativeModifierRequest(
        NATIVE_MODIFIER_IDENTITY, UInt64(0), Cfloat(0), Cfloat(0),
        (Cfloat(0), Cfloat(0), Cfloat(0)),
        (Cfloat(0), Cfloat(0), Cfloat(0)))
    return @ccall apply_native_modifier(
        state_ptr::Ptr{Cvoid},
        request::BridgeNativeModifierRequest)::Int32
end

"""Capture one native explicit-point-position sample in the current scene batch."""
function apply_native_set_point_position(
    state_ptr::Ptr{Cvoid}, entity::Integer,
    elapsed::Real, duration::Real,
    start_position, displacement)
    start = (Cfloat(start_position[1]), Cfloat(start_position[2]),
        Cfloat(start_position[3]))
    delta = (Cfloat(displacement[1]), Cfloat(displacement[2]),
        Cfloat(displacement[3]))
    request = BridgeNativeModifierRequest(
        NATIVE_MODIFIER_SET_POINT_POSITION, UInt64(entity),
        Cfloat(elapsed), Cfloat(duration), start, delta)
    return @ccall apply_native_modifier(
        state_ptr::Ptr{Cvoid},
        request::BridgeNativeModifierRequest)::Int32
end

"""Capture a typed native modifier request in the current scene transaction."""
function apply_native_modifier_request(
    state_ptr::Ptr{Cvoid}, request::BridgeNativeModifierRequest)
    status = @ccall apply_native_modifier(
        state_ptr::Ptr{Cvoid},
        request::BridgeNativeModifierRequest)::Int32
    checked_bridge_status("apply_native_modifier_request", status)
    return nothing
end

@enum NativeActiveOperationOutcomeState::UInt8 begin
    NATIVE_OPERATION_OUTCOME_PENDING = 0
    NATIVE_OPERATION_OUTCOME_COMMITTED = 1
    NATIVE_OPERATION_OUTCOME_REJECTED = 2
    NATIVE_OPERATION_OUTCOME_CANCELLED = 3
end

"""One completed active operation correlated to its owning generations."""
struct NativeActiveOperationOutcome
    request_id::UInt64
    session_generation::UInt64
    runtime_generation::UInt64
    animation_generation::UInt64
    outcome_generation::UInt64
    state::NativeActiveOperationOutcomeState
end

"""One accepted native elapsed-time sample correlated to its owning generations."""
struct NativeActiveOperationProgress
    request_id::UInt64
    session_generation::UInt64
    runtime_generation::UInt64
    animation_generation::UInt64
    elapsed::Float64
    duration::Float64
end

"""C-compatible identity for acknowledging one retained native outcome."""
struct NativeActiveOperationOutcomeIdentity
    request_id::UInt64
    session_generation::UInt64
    runtime_generation::UInt64
    animation_generation::UInt64
    outcome_generation::UInt64
end
"""Capture one caller-correlated native modifier operation in the current batch."""
function submit_active_modifier!(
    state_ptr::Ptr{Cvoid}, request_id::UInt64,
    request::BridgeNativeModifierRequest)::Int32
    request_id > 0 || throw(ArgumentError("request_id must be nonzero"))
    return @ccall submit_active_modifier(
        state_ptr::Ptr{Cvoid}, request_id::UInt64,
        request::BridgeNativeModifierRequest)::Int32
end

"""Capture one bounded group transform and activation-time starts in the Julia batch."""
function submit_active_group_transform!(
    state_ptr::Ptr{Cvoid}, request_id::UInt64,
    request::BridgeActiveGroupTransformRequest)::Int32
    request_id > 0 || throw(ArgumentError("request_id must be nonzero"))
    return @ccall submit_active_group_transform(
        state_ptr::Ptr{Cvoid}, request_id::UInt64,
        Ref(request)::Ref{BridgeActiveGroupTransformRequest})::Int32
end

"""Capture one bounded polygon trace in callback order within the Julia batch."""
function submit_active_polygon_trace!(
    state_ptr::Ptr{Cvoid}, request_id::UInt64,
    request::BridgeActivePolygonTraceRequest)::Int32
    request_id > 0 || throw(ArgumentError("request_id must be nonzero"))
    return @ccall submit_active_polygon_trace(
        state_ptr::Ptr{Cvoid}, request_id::UInt64,
        Ref(request)::Ref{BridgeActivePolygonTraceRequest})::Int32
end

"""Publish one receipt; return `false` only while the display mailbox is full."""
function acknowledge_active_operation_outcome!(
    state_ptr::Ptr{Cvoid}, outcome::NativeActiveOperationOutcome)::Bool
    identity = NativeActiveOperationOutcomeIdentity(
        outcome.request_id, outcome.session_generation,
        outcome.runtime_generation, outcome.animation_generation,
        outcome.outcome_generation)
    status = @ccall acknowledge_active_operation_outcome(
        state_ptr::Ptr{Cvoid},
        identity::NativeActiveOperationOutcomeIdentity)::Int32
    status == BRIDGE_STATUS_OK && return true
    status == BRIDGE_STATUS_OUT_OF_CAPACITY && return false
    throw(ErrorException(
        "native operation outcome acknowledgment failed with status $status"))
end

"""Build a native modifier request from one explicit typed field set."""
function native_modifier_request(
    kind::Integer;
    entity::Integer=0,
    second_entity::Integer=0,
    third_entity::Integer=0,
    elapsed::Real=0,
    duration::Real=0,
    start_position=(0f0, 0f0, 0f0),
    second_position=(0f0, 0f0, 0f0),
    third_position=(0f0, 0f0, 0f0),
    displacement=(0f0, 0f0, 0f0),
    axis_a=(0f0, 0f0, 0f0),
    axis_b=(0f0, 0f0, 1f0),
    angle::Real=0,
    radius::Real=0,
    brush::Real=0,
    color::BridgeColor=BridgeColor(0, 0, 0, 0),
    scalar::Real=0,
    integer::Integer=0,
    flag::Bool=false)
    packed_color = UInt32(color.r) |
        (UInt32(color.g) << 8) |
        (UInt32(color.b) << 16) |
        (UInt32(color.a) << 24)
    return BridgeNativeModifierRequest(
        Int32(kind), UInt64(entity), UInt64(second_entity),
        UInt64(third_entity), Cfloat(elapsed), Cfloat(duration),
        (Cfloat(start_position[1]), Cfloat(start_position[2]),
            Cfloat(start_position[3])),
        (Cfloat(second_position[1]), Cfloat(second_position[2]),
            Cfloat(second_position[3])),
        (Cfloat(third_position[1]), Cfloat(third_position[2]),
            Cfloat(third_position[3])),
        (Cfloat(displacement[1]), Cfloat(displacement[2]),
            Cfloat(displacement[3])),
        (Cfloat(axis_a[1]), Cfloat(axis_a[2]), Cfloat(axis_a[3])),
        (Cfloat(axis_b[1]), Cfloat(axis_b[2]), Cfloat(axis_b[3])),
        Cfloat(angle), Cfloat(radius), Cfloat(brush), packed_color,
        Cfloat(scalar), Int32(integer), flag)
end


"""Write one unsigned integer in fixed-width little-endian form."""
function _animation_schema_write_uint(io::IO, value::Unsigned, width::Int)
    for shift in 0:8:(width - 1) * 8
        write(io, UInt8((value >> shift) & 0xff))
    end
end

"""Write one UTF-8 string with an unsigned 32-bit byte length prefix."""
function _animation_schema_write_string(io::IO, value::AbstractString)
    bytes = codeunits(value)
    _animation_schema_write_uint(io, UInt32(length(bytes)), 4)
    write(io, bytes)
end

"""Write one deterministic type-parameter description."""
function _animation_schema_write_parameter(io::IO, parameter)
    if parameter isa Type
        write(io, UInt8(1))
        _animation_schema_write_type(io, parameter)
        return
    end
    write(io, UInt8(2))
    _animation_schema_write_type(io, typeof(parameter))
    _animation_schema_write_string(io, sprint(show, parameter; context=:compact => true))
end

"""Write the recursive canonical identity and memory layout of one concrete type."""
function _animation_schema_write_type(io::IO, type::Type)
    type isa DataType || throw(ArgumentError("animation state type must be concrete"))
    write(io, UInt8(1))
    module_path = Base.fullname(parentmodule(type))
    _animation_schema_write_uint(io, UInt32(length(module_path)), 4)
    for component in module_path
        _animation_schema_write_string(io, String(component))
    end
    _animation_schema_write_string(io, String(nameof(type)))
    has_layout = isbitstype(type)
    write(io, UInt8(has_layout))
    _animation_schema_write_uint(io, has_layout ? UInt64(sizeof(type)) : UInt64(0), 8)
    alignment = has_layout ? UInt64(Base.datatype_alignment(type)) : UInt64(0)
    _animation_schema_write_uint(io, alignment, 8)
    _animation_schema_write_uint(io, UInt32(length(type.parameters)), 4)
    for parameter in type.parameters
        _animation_schema_write_parameter(io, parameter)
    end
    names = has_layout ? fieldnames(type) : ()
    _animation_schema_write_uint(io, UInt32(length(names)), 4)
    for (index, name) in pairs(names)
        _animation_schema_write_string(io, string(name))
        _animation_schema_write_uint(io, UInt64(fieldoffset(type, index)), 8)
        _animation_schema_write_type(io, fieldtype(type, index))
    end
end

"""Return the fixed FNV-1a-128 fingerprint of canonical schema bytes."""
function _animation_schema_fingerprint(bytes)::Tuple{UInt64,UInt64}
    fingerprint = ANIMATION_SCHEMA_FNV_OFFSET
    for byte in bytes
        fingerprint = (fingerprint ⊻ UInt128(byte)) * ANIMATION_SCHEMA_FNV_PRIME
    end
    low = UInt64(fingerprint & UInt128(typemax(UInt64)))
    high = UInt64(fingerprint >> 64)
    return low, high
end

"""Return the deterministic 128-bit schema identity for one concrete isbits type."""
function animation_schema_id(::Type{T})::Tuple{UInt64,UInt64} where {T}
    isbitstype(T) || throw(ArgumentError("animation state type must be isbits"))
    io = IOBuffer()
    _animation_schema_write_string(io, "euclid.animation-state.schema.v1")
    _animation_schema_write_type(io, T)
    return _animation_schema_fingerprint(take!(io))
end

"""Preserve one isbits source value while a synchronous consumer reads its pointer."""
function _with_animation_value_source(consume, value::T) where {T}
    source = Ref{T}(value)
    GC.@preserve source begin
        pointer = Base.unsafe_convert(Ptr{Cvoid}, source)
        return consume(pointer)
    end
end

"""Preserve destination storage and return its value only after a successful copy."""
function _with_animation_value_destination(copy_to, ::Type{T}) where {T}
    destination = Ref{T}()
    status = GC.@preserve destination begin
        pointer = Base.unsafe_convert(Ptr{Cvoid}, destination)
        copy_to(pointer)
    end
    return status == BRIDGE_STATUS_OK ? destination[] : nothing, status
end

"""Copy one typed isbits value synchronously into native animation storage."""
function set_animation_value!(
    state_ptr::Ptr{Cvoid}, key::AnimationKey{T}, value::T) where {T}
    isbitstype(T) ||
        throw(ArgumentError("animation state type must be isbits"))
    byte_count = sizeof(T)
    0 < byte_count <= ANIMATION_VALUE_MAX_PAYLOAD_BYTES ||
        throw(ArgumentError("animation state payload is out of bounds"))
    schema_low, schema_high = animation_schema_id(T)
    identity = AnimationValueIdentityABI(key.value, schema_low, schema_high)
    status = _with_animation_value_source(value) do source
        @ccall set_animation_value(
            state_ptr::Ptr{Cvoid}, identity::AnimationValueIdentityABI,
            source::Ptr{UInt8}, Int32(byte_count)::Int32)::Int32
    end
    checked_bridge_status("set_animation_value!", status)
    return nothing
end

"""Copy one typed value from native animation storage into Julia-owned memory."""
function get_animation_value(
    state_ptr::Ptr{Cvoid}, key::AnimationKey{T}) where {T}
    isbitstype(T) ||
        throw(ArgumentError("animation state type must be isbits"))
    byte_count = sizeof(T)
    0 < byte_count <= ANIMATION_VALUE_MAX_PAYLOAD_BYTES ||
        throw(ArgumentError("animation state payload is out of bounds"))
    schema_low, schema_high = animation_schema_id(T)
    identity = AnimationValueIdentityABI(key.value, schema_low, schema_high)
    value, status = _with_animation_value_destination(T) do destination
        @ccall get_animation_value(
            state_ptr::Ptr{Cvoid}, identity::AnimationValueIdentityABI,
            destination::Ptr{UInt8}, Int32(byte_count)::Int32)::Int32
    end
    checked_bridge_status("get_animation_value", status)
    return value
end

"""
Set the null animation for the application

---------

Parameters:

- `state_ptr` : The state of the Euclid application to pass to the API
- `entry` : The module-owned `(state_ptr, operation, dt) -> Bool` lifecycle entry
"""
function set_null_animations(
    state_ptr::Ptr{Cvoid}, entry)

    GC.@preserve entry begin
    @ccall set_null_animations(state_ptr::Ptr{Cvoid},
        entry::Any)::Cvoid
    end
end

"""Copy one active native catalogue path into Julia-owned bytes."""
function copy_animation_implementation_path(
    state_ptr::Ptr{Cvoid}, stable_id::String, destination::Vector{UInt8})

    metadata = Ref(AnimationImplementationPathMetadata(0, 0))
    status = GC.@preserve destination metadata begin
        @ccall copy_animation_implementation_path(
            state_ptr::Ptr{Cvoid}, stable_id::Cstring,
            destination::Ptr{UInt8}, Int32(length(destination))::Int32,
            metadata::Ref{AnimationImplementationPathMetadata})::Int32
    end
    return status, metadata[]
end

"""
Notify the native host that the current animation has reached a cycle boundary.

------

Parameters:

- `state_ptr` : The Euclid application state pointer passed to the native API
"""
function notify_animation_cycle_boundary(state_ptr::Ptr{Cvoid})
    @ccall notify_animation_cycle_boundary(state_ptr::Ptr{Cvoid})::Cvoid
end

"""
Get the native bridge version number.

------

Returns: `Int32` bridge API version
"""
function get_bridge_version()
    @ccall get_bridge_version()::Int32
end

"""
Get the native bridge feature flags bitmask.

------

Returns: `Int32` feature flags
"""
function get_bridge_feature_flags()
    @ccall get_bridge_feature_flags()::Int32
end
