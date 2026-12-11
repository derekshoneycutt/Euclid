"""
EuclidRepl

REPL-first typed geometry constructors, tool choreography, and queued motion.

Key behavior:
- one active draw job at a time,
- bounded FIFO actions run to natural completion without replacement,
- drawn geometry persists until Terminal session reset/restart.

`status().drained` waits for committed native completion for point, line, and
circle jobs; other jobs retain capture-oriented completion during migration.
Use ordinary animation pause/resume; the former finish-now `stop!` is removed.
Use `show_exercise!` and `hide_exercise!` to control the persistent plain-text
instruction header without resetting the Terminal session.

Use `?point!`, `?line!`, `?circle!`, `?label!`, `?triangle!`, `?cycloid!`,
`?trochoid!`, `?parabola!`, `?hyperbola!`, `?hide!`, `?show!`, `?clear!`, and
`?rotate_z!` in the Terminal for API details. See TerminalArchitecture.md for
the supported shape and motion boundary.
"""
module EuclidRepl

using ..OdinJuliaBridge
using ..EuclidAnimations
using Colors: Colorant
using UUIDs: UUID
using REPL: TerminalMenus, Terminals
import ..Terminal

export DEFAULT_POINT_DURATION, DEFAULT_LINE_DURATION, DEFAULT_CIRCLE_DURATION,
    DEFAULT_LABEL_DURATION, DEFAULT_REGION_DURATION, DEFAULT_POLYGON_DURATION,
    DEFAULT_CURVE_DURATION,
    DEFAULT_TRANSFORM_DURATION, DEFAULT_HIGHLIGHT_DURATION,
    DEFAULT_COLOR, DEFAULT_HIGHLIGHT_COLOR, DEFAULT_BRUSH,
    euclidcolors, hide!, show!, show_exercise!, hide_exercise!,
    exercises, resolve_exercise, load_exercise!, choose_exercise,
    create_user_exercise!, update_user_exercise!, delete_user_exercise!,
    point!, line!, circle!, label!, triangle!, square!,
    pentagon!, lens!, lune!, polygon_vertex_ids, line_endpoint_ids,
    circle_region_center_ids, cycloid!, ordinary_cycloid!,
    curtate_cycloid!, prolate_cycloid!, trochoid!, ellipse!, cardioid!,
    limacon!, convex_limacon!, dimpled_limacon!, epitrochoid!, hypotrochoid!,
    hypocycloid!, deltoid!, astroid!, five_hypocycloid!,
    eleven_half_hypocycloid!, nephroid!, three_dimple_epitrochoid!,
    five_point_hypotrochoid!, parabola!, hyperbola!,
    translate!, rotate!, rotate_x!, rotate_y!, rotate_z!, reflect!,
    highlight_pen!, highlight_compass!,
    translate_points!, rotate_points!, rotate_points_x!, rotate_points_y!,
    rotate_points_z!, reflect2d_points!, reflect2d_points_x_axis!,
    reflect2d_points_y_axis!, reflect2d_points_diag_pos!, reflect2d_points_diag_neg!,
    ACTION_QUEUE_CAPACITY, ACTIVE_OPERATION_OUTCOME_CAPACITY,
    TRANSFORM_POINT_CAPACITY, clear!, ingest_active_operation_outcome!,
    status, take_active_operation_outcome!, start_recording!, end_recording!,
    save_recording!, collection_uuid, recording_status, wait!

const ACTION_QUEUE_CAPACITY = 32
const TRANSFORM_POINT_CAPACITY = 16
const ACTIVE_OPERATION_OUTCOME_CAPACITY = 16
"""Native scene-command ceiling from bridge/model/model.odin for ordered clears."""
const CLEAR_COMMAND_CAPACITY = 256

"""Persistent native operation request identities shared across Terminal sessions."""
mutable struct ReplOperationRequestIds
    next::UInt64
end

"""Create a request identity source that survives generation-local REPL resets."""
create_operation_request_ids() = ReplOperationRequestIds(UInt64(1))

"""Reserve one nonzero request identity without wrapping into retained results."""
function next_operation_request_id!(ids::ReplOperationRequestIds)::UInt64
    ids.next > 0 && ids.next < typemax(UInt64) ||
        error("native operation request identity space is exhausted")
    request_id = ids.next
    ids.next += UInt64(1)
    return request_id
end

const DEFAULT_POINT_DURATION = 5.5f0
const DEFAULT_LINE_DURATION = 7.5f0
const DEFAULT_CIRCLE_DURATION = 8.0f0
const DEFAULT_TRANSFORM_DURATION = 2.5f0
const DEFAULT_HIGHLIGHT_DURATION = 3.2f0
const DEFAULT_LABEL_DURATION = DEFAULT_HIGHLIGHT_DURATION
const DEFAULT_REGION_DURATION = DEFAULT_HIGHLIGHT_DURATION
const DEFAULT_POLYGON_DURATION = DEFAULT_LINE_DURATION
const DEFAULT_CURVE_DURATION = DEFAULT_CIRCLE_DURATION
const DEFAULT_COLOR = :steelblue
const DEFAULT_HIGHLIGHT_COLOR = :lightgreen
const DEFAULT_BRUSH = 5f0
const HIGHLIGHT_TOOL_TOP_Z = 1.4f0
const HIGHLIGHT_DESCEND_SHARE = 0.2f0
const HIGHLIGHT_PASS_SHARE = 0.3f0
const CURVE_TOOL_TOP_Z = 1.4f0

const TWO_PI_F32 = Float32(2π)
const EUCLID_COLORS = (
    :steelblue,
    :palevioletred1,
    :khaki3,
    :grey60,
    :plum1,
    :lightgreen,
    :firebrick)

"""Return the curated Euclid color palette as Julia Colors objects."""
function euclidcolors()
    [parse(Colorant, String(name)) for name in EUCLID_COLORS]
end

abstract type ReplDrawPayload end

struct PointPayload <: ReplDrawPayload
    point_id::UInt64
    pos::Vector{Float32}
    color
    brush::Float32
end

struct LinePayload <: ReplDrawPayload
    host_id::UInt64
    start_id::UInt64
    end_id::UInt64
    start_pos::Vector{Float32}
    end_pos::Vector{Float32}
    color
    brush::Float32
end

struct CirclePayload <: ReplDrawPayload
    filled::Bool
    host_id::UInt64
    center::Vector{Float32}
    start_pos::Vector{Float32}
    radius::Float32
    start_theta::Float32
    sweep_theta::Float32
    color
    brush::Float32
end

struct LabelPayload <: ReplDrawPayload
    host_id::UInt64
    source::String
    position::Vector{Float32}
    color
    brush::Float32
    reveal_duration::Float32
end

struct RegionPayload <: ReplDrawPayload
    host_id::UInt64
    center_ids::NTuple{2,UInt64}
    first_center::Vector{Float32}
    second_center::Vector{Float32}
    first_radius::Float32
    second_radius::Float32
    kind::Symbol
    reveal_duration::Float32
    color
end

struct PolygonPayload <: ReplDrawPayload
    host_id::UInt64
    vertex_ids::Vector{UInt64}
    vertices::Vector{Vector{Float32}}
    color
end

struct CycloidPayload <: ReplDrawPayload
    host_id::UInt64
    endpoint_ids::NTuple{2,UInt64}
    first::Vector{Float32}
    second::Vector{Float32}
    rolling_radius::Float32
    tracer_distance::Float32
    tracer_phase::Float32
    parameter_start::Float32
    parameter_finish::Float32
    draw_parameter::Float32
    color
    brush::Float32
end

struct TrochoidPayload <: ReplDrawPayload
    host_id::UInt64
    center::Vector{Float32}
    mode::Int32
    fixed_radius::Float32
    rolling_radius::Float32
    tracer_distance::Float32
    tracer_phase::Float32
    rotation::Float32
    parameter_start::Float32
    parameter_finish::Float32
    draw_parameter::Float32
    color
    brush::Float32
end

struct ParabolaPayload <: ReplDrawPayload
    host_id::UInt64
    vertex::Vector{Float32}
    focal_distance::Float32
    rotation::Float32
    parameter_start::Float32
    parameter_finish::Float32
    draw_parameter::Float32
    link_length::Float32
    color
    brush::Float32
end

struct HyperbolaPayload <: ReplDrawPayload
    host_id::UInt64
    center::Vector{Float32}
    semimajor::Float32
    semiminor::Float32
    rotation::Float32
    parameter_start::Float32
    parameter_finish::Float32
    draw_parameter::Float32
    rail_half_length::Float32
    branches::Symbol
    color
    brush::Float32
end

struct PenHighlightPayload <: ReplDrawPayload
    start_pos::Vector{Float32}
    end_pos::Vector{Float32}
    color
end

struct CompassHighlightPayload <: ReplDrawPayload
    center::Vector{Float32}
    start_pos::Vector{Float32}
    end_pos::Vector{Float32}
    angle_theta::Float32
    radius::Float32
    color
    filled::Bool
end

abstract type TransformSpec end

struct TranslateSpec <: TransformSpec
    displacement::Vector{Float32}
end

struct RotateSpec <: TransformSpec
    axis_a::Vector{Float32}
    axis_b::Vector{Float32}
    theta::Float32
end

mutable struct TransformPayload <: ReplDrawPayload
    point_ids::Vector{UInt64}
    start_positions::Vector{Vector{Float32}}
    spec::TransformSpec
    host_id::UInt64
    expected_kinds::Tuple{Vararg{Int32}}
    oriented::Bool
    start_orientation::NTuple{4,Float32}
    reflection::Bool
end

"""Build an explicit defining-point edit without a separate shape pose."""
point_transform_payload(ids, starts, spec) = TransformPayload(
    ids, starts, spec, UInt64(0), (), false, (0f0, 0f0, 0f0, 1f0), false)

"""Copied visibility intent with bounded per-tick progress for large ordered clears."""
mutable struct VisibilityPayload <: ReplDrawPayload
    host_ids::Vector{UInt64}
    visible::Bool
    next_host::Int
end

struct WaitPayload <: ReplDrawPayload
end

"""Native playback request held at the head of the Terminal action FIFO."""
struct RecordingPlaybackPayload <: ReplDrawPayload
    request_id::UInt64
end

"""Typed recording metadata prepared before one Terminal action is admitted."""
struct RecordingActionDescriptor
    kind::UInt8
    identity_count::Int32
    reference_identity::UInt64
end

"""Start an ordered visibility action at its first copied host."""
function visibility_payload(host_ids, visible)
    return VisibilityPayload(host_ids, visible, 1)
end

"""One admitted action, with activation deferred until its first captured tick."""
mutable struct ReplDrawJob
    kind::Symbol
    duration::Float32
    elapsed::Float32
    payload::ReplDrawPayload
    activated::Bool
    native_request_id::UInt64
    native_session_generation::UInt64
    native_runtime_generation::UInt64
    native_animation_generation::UInt64
    native_elapsed::Float32
    native_submitted::Bool
    native_outcome_state::NativeActiveOperationOutcomeState
end

"""Construct an unactivated action without allocating per-tick state."""
ReplDrawJob(kind, duration, elapsed, payload) =
    ReplDrawJob(kind, duration, elapsed, payload, false,
        0, 0, 0, 0, 0f0, false,
        OdinJuliaBridge.NATIVE_OPERATION_OUTCOME_PENDING)

"""Generation-owned fixed FIFO slots and persistent managed geometry identities."""
mutable struct ReplDrawSession
    active_job::Union{Nothing, ReplDrawJob}
    managed_host_ids::Vector{UInt64}
    recording_local_ids::Vector{UInt64}
    pending::Vector{Union{Nothing,ReplDrawJob}}
    pending_head::Int
    pending_count::Int
    completed_count::Int
    failed::Bool
    awaiting_snapshot::Bool
end

"""Generation-local EuclidRepl state owned by one Terminal session."""
mutable struct EuclidReplRuntime
    session::ReplDrawSession
    active_operation_outcomes::Vector{NativeActiveOperationOutcome}
    active_operation_outcome_head::Int
    active_operation_outcome_count::Int
    operation_request_ids::ReplOperationRequestIds
    session_generation::UInt64
    runtime_generation::UInt64
    animation_generation::UInt64
    recording_generation::UInt64
    recording_open::Bool
    recording_save_admitted::Bool
    recording_save_completed::Bool
    recording_save_succeeded::Union{Nothing,Bool}
    recording_save_destination::Union{Nothing,String}
    collection_lookup_admitted::Bool
    collection_lookup_completed::Bool
    collection_lookup_succeeded::Union{Nothing,Bool}
    collection_lookup_destination::Union{Nothing,String}
    recording_playback_request_id::UInt64
end

"""Create empty EuclidRepl state for one Terminal session generation."""
function create_runtime(
    request_ids::ReplOperationRequestIds=create_operation_request_ids();
    session_generation::UInt64=UInt64(0))
    slots = Vector{Union{Nothing,ReplDrawJob}}(undef, ACTION_QUEUE_CAPACITY)
    fill!(slots, nothing)
    outcomes = Vector{NativeActiveOperationOutcome}(
        undef, ACTIVE_OPERATION_OUTCOME_CAPACITY)
    return EuclidReplRuntime(ReplDrawSession(
        nothing, UInt64[], UInt64[], slots, 1, 0, 0, false, false),
        outcomes, 1, 0, request_ids, session_generation, 0, 0,
        0, false, false, false, nothing, nothing, false, false,
        nothing, nothing, 0)
end

"""Refresh identities; built-in Terminal ticks use their animation generation as runtime identity."""
function set_active_operation_context!(
    runtime::EuclidReplRuntime, session_generation::UInt64,
    runtime_generation::UInt64, animation_generation::UInt64)::Nothing
    runtime.session_generation = session_generation
    runtime.runtime_generation =
        runtime_generation == 0 ? animation_generation : runtime_generation
    runtime.animation_generation = animation_generation
    return nothing
end

"""Advance an explicit wait without blocking Julia evaluation or the host thread."""
render_payload!(
    _state_ptr::Ptr{Cvoid}, _start::Real, _dt::Real, _payload::WaitPayload) = nothing

"""Retain one correlated operation outcome in the owning Terminal session."""
function ingest_active_operation_outcome!(
    runtime::EuclidReplRuntime, outcome::NativeActiveOperationOutcome)::Bool
    for offset in 0:(runtime.active_operation_outcome_count - 1)
        index = mod1(runtime.active_operation_outcome_head + offset,
            ACTIVE_OPERATION_OUTCOME_CAPACITY)
        retained = runtime.active_operation_outcomes[index]
        if retained.request_id == outcome.request_id &&
            retained.session_generation == outcome.session_generation &&
            retained.runtime_generation == outcome.runtime_generation &&
            retained.animation_generation == outcome.animation_generation &&
            retained.outcome_generation == outcome.outcome_generation
            retained.state == outcome.state || return false
            record_active_job_outcome!(runtime, outcome)
            return true
        end
    end
    runtime.active_operation_outcome_count < ACTIVE_OPERATION_OUTCOME_CAPACITY ||
        return false
    index = mod1(
        runtime.active_operation_outcome_head +
            runtime.active_operation_outcome_count,
        ACTIVE_OPERATION_OUTCOME_CAPACITY)
    runtime.active_operation_outcomes[index] = outcome
    runtime.active_operation_outcome_count += 1
    record_active_job_outcome!(runtime, outcome)
    return true
end

"""Record a result only when its operation and all owner generations match."""
function record_active_job_outcome!(
    runtime::EuclidReplRuntime, outcome::NativeActiveOperationOutcome)::Nothing
    job = runtime.session.active_job
    job === nothing && return nothing
    if job.native_submitted &&
        job.native_request_id == outcome.request_id &&
        job.native_session_generation == outcome.session_generation &&
        job.native_runtime_generation == outcome.runtime_generation &&
        job.native_animation_generation == outcome.animation_generation
        job.native_outcome_state = outcome.state
    end
    return nothing
end

"""Update only the active job matching one generation-qualified native sample."""
function ingest_active_operation_progress!(
    runtime::EuclidReplRuntime,
    progress::NativeActiveOperationProgress)::Bool
    active_operation_progress_valid(progress) || return false
    job = runtime.session.active_job
    job === nothing && return true
    active_operation_progress_matches(job, progress) || return true
    progress.duration == Float64(job.duration) || return false
    sample = Float32(progress.elapsed)
    if sample >= job.native_elapsed
        job.native_elapsed = sample
        job.elapsed = sample
    end
    return true
end

"""Validate identity and timing fields before routing native progress."""
function active_operation_progress_valid(
    progress::NativeActiveOperationProgress)::Bool
    return progress.request_id > 0 &&
        progress.session_generation > 0 &&
        progress.runtime_generation > 0 &&
        progress.animation_generation > 0 &&
        isfinite(progress.elapsed) && isfinite(progress.duration) &&
        progress.elapsed >= 0 && progress.duration > 0 &&
        progress.elapsed <= progress.duration
end

"""Match a native progress sample to the job that owns its full identity."""
function active_operation_progress_matches(
    job::ReplDrawJob, progress::NativeActiveOperationProgress)::Bool
    return job.native_submitted &&
        job.native_request_id == progress.request_id &&
        job.native_session_generation == progress.session_generation &&
        job.native_runtime_generation == progress.runtime_generation &&
        job.native_animation_generation == progress.animation_generation
end

"""Take the oldest result after the display owner admits its correlated receipt."""
function take_active_operation_outcome!(
    runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid})::Union{Nothing,NativeActiveOperationOutcome}
    return take_active_operation_outcome!(
        runtime, outcome ->
            OdinJuliaBridge.acknowledge_active_operation_outcome!(
                state_ptr, outcome))
end

"""Retire one queued result only after its receipt publisher succeeds."""
function take_active_operation_outcome!(
    runtime::EuclidReplRuntime,
    acknowledge::Function)::Union{Nothing,NativeActiveOperationOutcome}
    runtime.active_operation_outcome_count == 0 && return nothing
    index = runtime.active_operation_outcome_head
    outcome = runtime.active_operation_outcomes[index]
    acknowledge(outcome) === false &&
        throw(ErrorException("native operation outcome receipt mailbox is full"))
    record_active_job_outcome!(runtime, outcome)
    remove_active_operation_outcome!(runtime)
    return outcome
end

"""Acknowledge every queued result before its Terminal session is retired."""
function discard_active_operation_outcomes!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})::Bool
    return discard_active_operation_outcomes!(
        runtime, outcome ->
            OdinJuliaBridge.acknowledge_active_operation_outcome!(
                state_ptr, outcome))
end

"""Retire queued results until receipt publication reaches backpressure."""
function discard_active_operation_outcomes!(
    runtime::EuclidReplRuntime, acknowledge::Function)::Bool
    while runtime.active_operation_outcome_count > 0
        outcome = runtime.active_operation_outcomes[
            runtime.active_operation_outcome_head]
        acknowledge(outcome) === false && return false
        remove_active_operation_outcome!(runtime)
    end
    return true
end

"""Acknowledge stale-session results while preserving the live session's FIFO."""
function discard_stale_active_operation_outcomes!(
    runtime::EuclidReplRuntime, session_generation::UInt64,
    state_ptr::Ptr{Cvoid})::Bool
    return discard_stale_active_operation_outcomes!(
        runtime, session_generation, outcome ->
            OdinJuliaBridge.acknowledge_active_operation_outcome!(
                state_ptr, outcome))
end

"""Remove only mismatched session results, stopping safely at receipt backpressure."""
function discard_stale_active_operation_outcomes!(
    runtime::EuclidReplRuntime, session_generation::UInt64,
    acknowledge::Function)::Bool
    offset = 0
    while offset < runtime.active_operation_outcome_count
        index = mod1(
            runtime.active_operation_outcome_head + offset,
            ACTIVE_OPERATION_OUTCOME_CAPACITY)
        outcome = runtime.active_operation_outcomes[index]
        if outcome.session_generation == session_generation
            offset += 1
            continue
        end
        acknowledge(outcome) === false && return false
        remove_active_operation_outcome_at!(runtime, offset)
    end
    return true
end

"""Remove the current queue head after its receipt is safely published."""
function remove_active_operation_outcome!(runtime::EuclidReplRuntime)::Nothing
    runtime.active_operation_outcome_head =
        mod1(runtime.active_operation_outcome_head + 1,
            ACTIVE_OPERATION_OUTCOME_CAPACITY)
    runtime.active_operation_outcome_count -= 1
    return nothing
end

"""Remove one queue offset while retaining FIFO order for later outcomes."""
function remove_active_operation_outcome_at!(
    runtime::EuclidReplRuntime, offset::Int)::Nothing
    for shift in offset:(runtime.active_operation_outcome_count - 2)
        destination = mod1(
            runtime.active_operation_outcome_head + shift,
            ACTIVE_OPERATION_OUTCOME_CAPACITY)
        source = mod1(destination + 1, ACTIVE_OPERATION_OUTCOME_CAPACITY)
        runtime.active_operation_outcomes[destination] =
            runtime.active_operation_outcomes[source]
    end
    runtime.active_operation_outcome_count -= 1
    return nothing
end

"""Install shared bindings for one generation's fresh Terminal module."""
function install_repl_bindings!(
    context_module::Module, runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})
    repl_module = EuclidRepl
    Core.eval(context_module, quote
        const EuclidRepl = $repl_module
        const OdinJuliaBridge = EuclidRepl.OdinJuliaBridge
        const EuclidAnimations = EuclidRepl.EuclidAnimations
        const EUCLID_REPL_RUNTIME = $runtime
        const EUCLID_STATE_PTR = $state_ptr
        const state_ptr = $state_ptr
    end)
    return nothing
end

"""Install point, line, circle, visibility, and palette helpers."""
function install_primitive_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Hide one Terminal-managed geometry target."""
        hide!(args...; kwargs...) = EuclidRepl.hide!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Show one Terminal-managed geometry target."""
        show!(args...; kwargs...) = EuclidRepl.show!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Return the curated Euclid drawing colors."""
        euclidcolors(args...; kwargs...) = EuclidRepl.euclidcolors(args...; kwargs...)
        """Draw one animated point."""
        point!(args...; kwargs...) = EuclidRepl.point!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Draw one animated line."""
        line!(args...; kwargs...) = EuclidRepl.line!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """circle!(center,radius; start_theta=0,sweep_theta=2pi,filled=false)."""
        circle!(args...; kwargs...) = EuclidRepl.circle!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install labels, filled polygons, circle regions, and defining-ID accessors."""
function install_region_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Reveal a text label."""
        label!(args...; kwargs...) = EuclidRepl.label!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """triangle!(first,second,third; color,duration); ordered coplanar XY vertices."""
        triangle!(args...; kwargs...) = EuclidRepl.triangle!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """square!(first,second,third,fourth; color,duration); ordered XY vertices."""
        square!(args...; kwargs...) = EuclidRepl.square!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """pentagon!(first,second,third,fourth,fifth; color,duration); ordered XY vertices."""
        pentagon!(args...; kwargs...) = EuclidRepl.pentagon!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and reveal the intersection of two circles."""
        lens!(args...; kwargs...) = EuclidRepl.lens!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and reveal the directional difference of two circles."""
        lune!(args...; kwargs...) = EuclidRepl.lune!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Return ordered polygon defining-point IDs."""
        polygon_vertex_ids(shape) = EuclidRepl.polygon_vertex_ids(shape)
        """Return ordered line endpoint IDs."""
        line_endpoint_ids(shape) = EuclidRepl.line_endpoint_ids(shape)
        """Return ordered lens/lune defining-center IDs."""
        circle_region_center_ids(shape) =
            EuclidRepl.circle_region_center_ids(shape)
    end)
    return nothing
end

"""Install the literal-rail Cycloid constructors."""
function install_cycloid_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Construct and animate a literal-rail Cycloid."""
        cycloid!(args...; kwargs...) = EuclidRepl.cycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct an ordinary Cycloid."""
        ordinary_cycloid!(args...; kwargs...) = EuclidRepl.ordinary_cycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct a curtate Cycloid."""
        curtate_cycloid!(args...; kwargs...) = EuclidRepl.curtate_cycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct a prolate Cycloid."""
        prolate_cycloid!(args...; kwargs...) = EuclidRepl.prolate_cycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install general rolling-circle and roulette constructors."""
function install_trochoid_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Construct an external or internal trochoid."""
        trochoid!(args...; kwargs...) = EuclidRepl.trochoid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate an ellipse."""
        ellipse!(args...; kwargs...) = EuclidRepl.ellipse!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a cardioid."""
        cardioid!(args...; kwargs...) = EuclidRepl.cardioid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a limacon."""
        limacon!(args...; kwargs...) = EuclidRepl.limacon!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a convex limacon."""
        convex_limacon!(args...; kwargs...) = EuclidRepl.convex_limacon!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a dimpled limacon."""
        dimpled_limacon!(args...; kwargs...) = EuclidRepl.dimpled_limacon!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate an epitrochoid."""
        epitrochoid!(args...; kwargs...) = EuclidRepl.epitrochoid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a hypotrochoid."""
        hypotrochoid!(args...; kwargs...) = EuclidRepl.hypotrochoid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install the named closed-roulette constructors."""
function install_named_roulette_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Construct and animate a hypocycloid."""
        hypocycloid!(args...; kwargs...) = EuclidRepl.hypocycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a deltoid."""
        deltoid!(args...; kwargs...) = EuclidRepl.deltoid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate an astroid."""
        astroid!(args...; kwargs...) = EuclidRepl.astroid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a five-cusped hypocycloid."""
        five_hypocycloid!(args...; kwargs...) = EuclidRepl.five_hypocycloid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate an eleven-halves hypocycloid."""
        eleven_half_hypocycloid!(args...; kwargs...) =
            EuclidRepl.eleven_half_hypocycloid!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a nephroid."""
        nephroid!(args...; kwargs...) = EuclidRepl.nephroid!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a three-dimple epitrochoid."""
        three_dimple_epitrochoid!(args...; kwargs...) =
            EuclidRepl.three_dimple_epitrochoid!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate the five-point hypotrochoid."""
        five_point_hypotrochoid!(args...; kwargs...) =
            EuclidRepl.five_point_hypotrochoid!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install conics, highlights, and queue controls."""
function install_conic_and_control_helpers!(context_module::Module)
    Core.eval(context_module, quote
        """Construct and animate a finite parabola."""
        parabola!(args...; kwargs...) = EuclidRepl.parabola!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Construct and animate a one-host hyperbola."""
        hyperbola!(args...; kwargs...) = EuclidRepl.hyperbola!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Animate a pen highlight."""
        highlight_pen!(args...; kwargs...) = EuclidRepl.highlight_pen!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Animate a compass highlight."""
        highlight_compass!(args...; kwargs...) = EuclidRepl.highlight_compass!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Queue hiding geometry admitted before this command."""
        clear!() = EuclidRepl.clear!(EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
        """Return Euclid drawing status for this Terminal generation."""
        status() = EuclidRepl.status(EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
    end)
    return nothing
end

"""Install the complete shape and queue API for a Terminal generation."""
function install_drawing_helpers!(
    context_module::Module, runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid})::Nothing
    install_repl_bindings!(context_module, runtime, state_ptr)
    install_primitive_helpers!(context_module)
    install_region_helpers!(context_module)
    install_cycloid_helpers!(context_module)
    install_trochoid_helpers!(context_module)
    install_named_roulette_helpers!(context_module)
    install_conic_and_control_helpers!(context_module)
    return nothing
end

"""Install user-facing rotation helpers bound to one Terminal generation."""
function install_rotation_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """Queue world-space translation of a typed geometry shape."""
        translate!(args...; kwargs...) = EuclidRepl.translate!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Queue rotation about a directed world-space axis line."""
        rotate!(args...; kwargs...) = EuclidRepl.rotate!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Queue right-handed world-X rotation through an explicit pivot."""
        rotate_x!(args...; kwargs...) = EuclidRepl.rotate_x!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Queue right-handed world-Y rotation through an explicit pivot."""
        rotate_y!(args...; kwargs...) = EuclidRepl.rotate_y!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Translate managed points."""
        translate_points!(args...; kwargs...) = EuclidRepl.translate_points!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Rotate managed points about an axis."""
        rotate_points!(args...; kwargs...) = EuclidRepl.rotate_points!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Rotate managed points about the x axis."""
        rotate_points_x!(args...; kwargs...) = EuclidRepl.rotate_points_x!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Rotate managed points about the y axis."""
        rotate_points_y!(args...; kwargs...) = EuclidRepl.rotate_points_y!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Rotate managed points about the z axis."""
        rotate_points_z!(args...; kwargs...) = EuclidRepl.rotate_points_z!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Queue right-handed world-Z rotation through an explicit pivot."""
        rotate_z!(args...; kwargs...) = EuclidRepl.rotate_z!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install user-facing reflection helpers bound to one Terminal generation."""
function install_reflection_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """Queue a planar reflection as one directed world-axis half-turn."""
        reflect!(args...; kwargs...) = EuclidRepl.reflect!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Reflect points across an arbitrary 2D line."""
        reflect2d_points!(args...; kwargs...) = EuclidRepl.reflect2d_points!(
            EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Reflect points across the x axis."""
        reflect2d_points_x_axis!(args...; kwargs...) =
            EuclidRepl.reflect2d_points_x_axis!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Reflect points across the y axis."""
        reflect2d_points_y_axis!(args...; kwargs...) =
            EuclidRepl.reflect2d_points_y_axis!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Reflect points across the positive diagonal."""
        reflect2d_points_diag_pos!(args...; kwargs...) =
            EuclidRepl.reflect2d_points_diag_pos!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
        """Reflect points across the negative diagonal."""
        reflect2d_points_diag_neg!(args...; kwargs...) =
            EuclidRepl.reflect2d_points_diag_neg!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, args...; kwargs...)
    end)
    return nothing
end

"""Install user-facing transform helpers bound to one Terminal generation."""
function install_transform_helpers!(context_module::Module)::Nothing
    install_rotation_helpers!(context_module)
    install_reflection_helpers!(context_module)
    return nothing
end

"""Install exercise-header helpers in the REPL evaluation module."""
function install_exercise_header_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """
        Show or replace plain-text exercise instructions without resetting Terminal.

        Accepts nonblank valid UTF-8 of at most 32 KiB, without NUL. Validation
        failures raise `ArgumentError`; rejected bridge admission raises an error.
        """
        show_exercise!(text) =
            EuclidRepl.show_exercise!(EUCLID_STATE_PTR, text)
        """Hide the current exercise header; rejected bridge admission raises an error."""
        hide_exercise!() = EuclidRepl.hide_exercise!(EUCLID_STATE_PTR)
    end)
    return nothing
end

"""Install exercise lookup and loading helpers in the REPL evaluation module."""
function install_exercise_query_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """
        List exercise namespaces or one bounded page of catalogue/exercise entries.

        Pages contain 1-16 rows with a nonnegative Int32 offset. User pages may
        list all records or filter by exact animation UUID; records are user-local.
        Invalid arguments raise `ArgumentError`; owner failures raise a typed query
        exception.
        """
        exercises(args...; kwargs...) =
            EuclidRepl.exercises(EUCLID_STATE_PTR, args...; kwargs...)
        """
        Resolve a `builtin:` or `user:` alias/UUID to a summary without loading it.

        Invalid references raise `ArgumentError`; missing, retired, or unavailable
        records raise a typed query exception.
        """
        resolve_exercise(reference) =
            EuclidRepl.resolve_exercise(EUCLID_STATE_PTR, reference)
        """
        Load stored instructions into the exercise header without resetting state.

        The explicit reference must use `builtin:` or `user:`. Invalid references
        raise `ArgumentError`; missing, retired, or unavailable records raise a
        typed query exception.
        """
        load_exercise!(reference) =
            EuclidRepl.load_exercise!(EUCLID_STATE_PTR, reference)
        """
        Browse built-in or user exercises; Enter loads and q/Ctrl-C cancels.

        Loading shows instructions without changing the current attempt. Cancellation
        returns to the REPL without loading. This browser opens only when called.
        """
        choose_exercise() = EuclidRepl.choose_exercise(EUCLID_STATE_PTR)
    end)
    return nothing
end

"""Install user exercise authoring helpers in the REPL evaluation module."""
function install_user_exercise_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """
        Create a user exercise attached to an exact animation UUID.

        Aliases are 1-16 lowercase ASCII letters, digits, hyphens, or underscores;
        titles are nonblank UTF-8 up to 256 bytes; instructions are nonblank UTF-8
        up to 32 KiB. NUL is rejected. Returns the stable UUID and `user:` reference.
        Invalid values raise `ArgumentError`; persistence failures raise
        `UserExerciseError`.
        """
        create_user_exercise!(animation_id, reference, title, instructions) =
            EuclidRepl.create_user_exercise!(
                EUCLID_STATE_PTR, animation_id, reference, title, instructions)
        """
        Update a user exercise by stable UUID without changing that identity.

        The new alias, title, instructions, and animation UUID follow the creation
        contract. The previous alias is retired and cannot be reused. Invalid values
        raise `ArgumentError`; persistence failures raise `UserExerciseError`.
        """
        update_user_exercise!(identity, animation_id, reference, title, instructions) =
            EuclidRepl.update_user_exercise!(
                EUCLID_STATE_PTR, identity, animation_id, reference, title, instructions)
        """
        Delete a user exercise by stable UUID and retire its identity and alias.

        Invalid UUIDs raise `ArgumentError`; missing, busy, or database failures
        raise `UserExerciseError`. Retired aliases and identities cannot be reused.
        """
        delete_user_exercise!(identity) =
            EuclidRepl.delete_user_exercise!(EUCLID_STATE_PTR, identity)
    end)
    return nothing
end

"""Install user-facing geometry and exercise helpers for one Terminal generation."""
function install_session_helpers!(
    context_module::Module, runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid})::Nothing
    install_drawing_helpers!(context_module, runtime, state_ptr)
    install_transform_helpers!(context_module)
    install_exercise_header_helpers!(context_module)
    install_exercise_query_helpers!(context_module)
    install_user_exercise_helpers!(context_module)
    install_active_operation_outcome_helpers!(context_module)
    install_recording_helpers!(context_module)
    return nothing
end

"""Install the session-scoped active-operation result consumer."""
function install_active_operation_outcome_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """Take and acknowledge the oldest native operation result, if present."""
        take_active_operation_outcome!() =
            EuclidRepl.take_active_operation_outcome!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
    end)
    return nothing
end

"""Install recording controls bound to one Terminal session generation."""
function install_recording_helpers!(context_module::Module)::Nothing
    Core.eval(context_module, quote
        """Begin a recording and queue an ordered clear of Terminal-managed shapes."""
        start_recording!() =
            EuclidRepl.start_recording!(EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
        """Close recording membership immediately without waiting for live actions."""
        end_recording!() =
            EuclidRepl.end_recording!(EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
        """Queue a named durable save or Collection save; poll `recording_status()`."""
        save_recording!(name::AbstractString; collection=nothing) =
            EuclidRepl.save_recording!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, name;
                collection=collection)
        """Resolve an exact Collection name occurrence to its UUID."""
        collection_uuid(name::AbstractString; occurrence::Integer=1) =
            EuclidRepl.collection_uuid(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, name;
                occurrence=occurrence)
        """Queue a named saved construction for native sequential playback."""
        play_recording!(name::AbstractString) =
            EuclidRepl.play_recording!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, name)
        """Return recording, live queue, journal, and save progress without blocking."""
        recording_status() =
            EuclidRepl.recording_status(EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR)
        """Queue a nonblocking delay in the Terminal animation FIFO."""
        wait!(duration::Real) =
            EuclidRepl.wait!(
                EUCLID_REPL_RUNTIME, EUCLID_STATE_PTR, duration)
    end)
    return nothing
end

"""
    show_exercise!(state_ptr, text)

Request the display-owned header to show plain-text instructions. Text must be valid
UTF-8, nonblank, NUL-free, and at most 32 KiB. Validation throws `ArgumentError`;
bridge admission failure throws an error. The request never resets the current attempt.
"""
function show_exercise!(state_ptr::Ptr{Cvoid}, text::AbstractString)
    OdinJuliaBridge.publish_exercise_header(state_ptr, text)
    return nothing
end

"""
    hide_exercise!(state_ptr)

Request dismissal of the current header without resetting Terminal or construction.
Bridge admission failure throws an error.
"""
function hide_exercise!(state_ptr::Ptr{Cvoid})
    OdinJuliaBridge.hide_exercise_header(state_ptr)
    return nothing
end

"""Return the separately owned `:builtin` and `:user` exercise namespaces."""
exercises(::Ptr{Cvoid}) = (:builtin, :user)

"""
    exercises(state_ptr, namespace; parent=nothing, offset=0, limit=16, all=false)

Page catalogue children or exercises in `builtin` or `user`. Pages are 1-16 rows
with a nonnegative Int32 offset; `all=true` is user-only and lists across animations.
An empty result is a successful page. Invalid arguments raise `ArgumentError`;
owner failures raise `ExerciseQueryError` or `UserExerciseError`.
"""
function exercises(
    state_ptr::Ptr{Cvoid}, namespace::AbstractString;
    parent=nothing, offset::Integer=0, limit::Integer=16, all::Bool=false)
    namespace in ("builtin", "user") ||
        throw(ArgumentError("unsupported exercise namespace"))
    start, count = OdinJuliaBridge.validate_exercise_page(offset, limit)
    if all
        namespace == "user" ||
            throw(ArgumentError(
                "all-record listing is available only in the user namespace"))
        reply = OdinJuliaBridge.user_exercise_operation(
            state_ptr, OdinJuliaBridge.USER_EXERCISE_LIST;
            offset=start, limit=count)
        rows = OdinJuliaBridge.user_exercise_query_summary.(reply.rows)
        return ExercisePage(rows, Int(start), Int(reply.metadata.total),
            reply.metadata.more != 0)
    end
    identity = isnothing(parent) ? "" : OdinJuliaBridge.canonical_exercise_uuid(parent)
    reply = OdinJuliaBridge.query_exercises(
        state_ptr, UInt32(4), identity; offset=start, limit=count)
    metadata, rows = reply.metadata, reply.rows
    entries = [ExerciseCatalogueNode(
        UUID(OdinJuliaBridge.exercise_query_text(row.identity)),
        OdinJuliaBridge.exercise_query_text(row.title)) for row in rows]
    return ExercisePage(entries, Int(start), Int(metadata.total), metadata.more != 0)
end

"""
    exercises(state_ptr, namespace, animation_id; offset=0, limit=16)

Page exercises attached to the exact animation UUID in one namespace. Results are
bounded to 1-16 rows; invalid UUIDs, namespaces, offsets, or limits raise
`ArgumentError`. Owner failures raise `ExerciseQueryError` or `UserExerciseError`.
"""
function exercises(
    state_ptr::Ptr{Cvoid}, namespace::AbstractString, animation_id;
    offset::Integer=0, limit::Integer=16)
    start, count = OdinJuliaBridge.validate_exercise_page(offset, limit)
    identity = OdinJuliaBridge.canonical_exercise_uuid(animation_id)
    if namespace == "user"
        reply = OdinJuliaBridge.user_exercise_operation(
            state_ptr, OdinJuliaBridge.USER_EXERCISE_LIST;
            animation_id=identity, offset=start, limit=count)
        rows = OdinJuliaBridge.user_exercise_query_summary.(reply.rows)
        return ExercisePage(rows, Int(start), Int(reply.metadata.total),
            reply.metadata.more != 0)
    end
    namespace == "builtin" || throw(ArgumentError("unsupported exercise namespace"))
    reply = OdinJuliaBridge.query_exercises(
        state_ptr, UInt32(0), identity; offset=start, limit=count)
    metadata, rows = reply.metadata, reply.rows
    return ExercisePage(OdinJuliaBridge.exercise_query_summary.(rows),
        Int(start), Int(metadata.total), metadata.more != 0)
end

"""
    resolve_exercise(state_ptr, reference)

Resolve a `builtin:` or `user:` alias/UUID to a summary without loading instructions.
Malformed or unqualified references raise `ArgumentError`; missing, retired, or
unavailable records raise `ExerciseQueryError` or `UserExerciseError`.
"""
function resolve_exercise(state_ptr::Ptr{Cvoid}, reference::AbstractString)
    namespace = OdinJuliaBridge.exercise_reference_namespace(reference)
    if namespace == :builtin
        kind, identity = OdinJuliaBridge.parse_exercise_reference(reference)
        reply = OdinJuliaBridge.query_exercises(state_ptr, kind, identity)
        return OdinJuliaBridge.exercise_query_summary(only(reply.rows))
    end
    operation, identity = OdinJuliaBridge.parse_user_exercise_reference(reference)
    return OdinJuliaBridge.user_exercise_summary(
        state_ptr, operation, identity; load=false)
end

"""
    load_exercise!(state_ptr, reference)

Load a namespaced instruction snapshot through display-owned acceptance. It updates
the exercise header without resetting the Terminal, drawing, variables, or output.
Malformed references raise `ArgumentError`; missing, retired, or unavailable records
raise `ExerciseQueryError` or `UserExerciseError`.
"""
function load_exercise!(state_ptr::Ptr{Cvoid}, reference::AbstractString)
    namespace = OdinJuliaBridge.exercise_reference_namespace(reference)
    if namespace == :builtin
        kind, identity = OdinJuliaBridge.parse_exercise_reference(reference)
        reply = OdinJuliaBridge.query_exercises(state_ptr, kind, identity; load=true)
        return OdinJuliaBridge.exercise_query_summary(only(reply.rows))
    end
    operation, identity = OdinJuliaBridge.parse_user_exercise_reference(reference)
    return OdinJuliaBridge.user_exercise_summary(
        state_ptr, operation, identity; load=true)
end

"""
    create_user_exercise!(state_ptr, animation_id, reference, title, instructions)

Create a user record and return its stable UUID and `user:` alias. The animation UUID
must identify an available animation. Alias syntax is 1-16 lowercase ASCII letters,
digits, hyphens, or underscores; title and instructions must be nonblank valid UTF-8,
without NUL, limited to 256 bytes and 32 KiB respectively. Invalid inputs raise
`ArgumentError`; collisions, missing animation, or storage errors raise
`UserExerciseError`.
"""
function create_user_exercise!(
    state_ptr::Ptr{Cvoid}, animation_id, reference::AbstractString,
    title::AbstractString, instructions::AbstractString)
    animation = OdinJuliaBridge.canonical_exercise_uuid(animation_id)
    alias = OdinJuliaBridge.validate_user_exercise_draft(reference, title, instructions)
    reply = OdinJuliaBridge.user_exercise_operation(
        state_ptr, OdinJuliaBridge.USER_EXERCISE_CREATE;
        animation_id=animation, reference=alias,
        title=String(title), instructions=String(instructions))
    return OdinJuliaBridge.user_exercise_query_summary(only(reply.rows))
end

"""
    update_user_exercise!(state_ptr, identity, animation_id, reference, title, instructions)

Update a user record by stable UUID. The UUID is immutable and the former alias is
retired. The new alias, title, instructions, and animation UUID follow the create
contract. Invalid inputs raise `ArgumentError`; retired/colliding aliases, missing
records/animations, or storage errors raise `UserExerciseError`.
"""
function update_user_exercise!(
    state_ptr::Ptr{Cvoid}, identity, animation_id, reference::AbstractString,
    title::AbstractString, instructions::AbstractString)
    id = OdinJuliaBridge.canonical_exercise_uuid(identity)
    animation = OdinJuliaBridge.canonical_exercise_uuid(animation_id)
    alias = OdinJuliaBridge.validate_user_exercise_draft(reference, title, instructions)
    reply = OdinJuliaBridge.user_exercise_operation(
        state_ptr, OdinJuliaBridge.USER_EXERCISE_UPDATE;
        identity=id, animation_id=animation, reference=alias,
        title=String(title), instructions=String(instructions))
    return OdinJuliaBridge.user_exercise_query_summary(only(reply.rows))
end

"""
    delete_user_exercise!(state_ptr, identity)

Delete by stable UUID and permanently retire the UUID and current alias. Invalid UUIDs
raise `ArgumentError`; missing, busy, or storage failures raise `UserExerciseError`.
"""
function delete_user_exercise!(state_ptr::Ptr{Cvoid}, identity)
    id = OdinJuliaBridge.canonical_exercise_uuid(identity)
    OdinJuliaBridge.user_exercise_operation(
        state_ptr, OdinJuliaBridge.USER_EXERCISE_DELETE; identity=id)
    return nothing
end

include("repl_exercises.jl")

struct ReplStatus
    active::Bool
    kind::Union{Nothing,Symbol}
    elapsed::Union{Nothing,Float32}
    duration::Union{Nothing,Float32}
    subscription_id::Union{Nothing,Int}
    managed_shape_count::Int
    pending_count::Int
    completed_count::Int
    failed::Bool
    drained::Bool
end

"""Return the Terminal-generation-owned EuclidRepl session."""
ensure_session!(runtime::EuclidReplRuntime) = runtime.session

"""Return `value` as `Float32` and fail when duration is non-positive or non-finite."""
function validated_duration(value::Real)::Float32
    duration = Float32(value)
    if !isfinite(duration) || duration <= 0f0
        throw(ArgumentError("duration must be finite and > 0f0"))
    end

    return duration
end

"""Return `value` as `Float32` and fail when brush is non-positive or non-finite."""
function validated_brush(value::Real)::Float32
    brush = Float32(value)
    if !isfinite(brush) || brush <= 0f0
        throw(ArgumentError("brush must be finite and > 0f0"))
    end

    return brush
end

"""Validate that start theta is finite and return it as `Float32`."""
function validated_start_theta(value::Real)::Float32
    theta = Float32(value)
    if !isfinite(theta)
        throw(ArgumentError("start_theta must be finite"))
    end

    return theta
end

"""Validate highlight angle theta as a finite Float32 value."""
function validated_angle_theta(value::Real)::Float32
    theta = Float32(value)
    if !isfinite(theta)
        throw(ArgumentError("angle_theta must be finite"))
    end

    return theta
end

"""Validate highlight radius as finite and positive Float32."""
function validated_radius(value::Real)::Float32
    radius = Float32(value)
    if !isfinite(radius) || radius <= 0f0
        throw(ArgumentError("radius must be finite and > 0f0"))
    end

    return radius
end

"""Validate a positive finite analytic parameter and return Float32."""
function validated_positive_parameter(name::AbstractString, value::Real)::Float32
    result = Float32(value)
    isfinite(result) && result > 0f0 ||
        throw(ArgumentError("$(name) must be finite and > 0f0"))
    return result
end

"""Validate a finite nonnegative analytic parameter and return Float32."""
function validated_nonnegative_parameter(name::AbstractString, value::Real)::Float32
    result = Float32(value)
    isfinite(result) && result >= 0f0 ||
        throw(ArgumentError("$(name) must be finite and >= 0f0"))
    return result
end

"""Validate a directed finite curve domain and one frontier within it."""
function validated_curve_domain(parameter_start::Real, parameter_finish::Real,
    draw_parameter::Real)
    first = validated_angle_theta(parameter_start)
    finish = validated_angle_theta(parameter_finish)
    frontier = validated_angle_theta(draw_parameter)
    first != finish || throw(ArgumentError("curve parameter endpoints must differ"))
    inside = first < finish ? first <= frontier <= finish :
        first >= frontier >= finish
    inside || throw(ArgumentError("draw_parameter must lie in the directed curve interval"))
    return Float32[first, finish, frontier]
end

"""Convert one public trochoid mode symbol to its bridge enum value."""
function validated_trochoid_mode(mode::Symbol)::Int32
    mode === :external && return OdinJuliaBridge.TROCHOID_EXTERNAL
    mode === :internal && return OdinJuliaBridge.TROCHOID_INTERNAL
    throw(ArgumentError("trochoid mode must be :external or :internal"))
end

"""Fail the active Terminal action when a native operation rejects a command."""
function checked_terminal_status(status::Int32, operation::AbstractString)
    status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("Terminal $(operation) failed with status $status")
    return nothing
end

"""Return a copied 3D Float32 vector, failing when length is below 3."""
function vec3(name::AbstractString, value::AbstractVector{<:Real})
    if length(value) < 3
        throw(ArgumentError("$(name) must have at least 3 Float32 components"))
    end

    first_value = Float32(value[1])
    second_value = Float32(value[2])
    third_value = Float32(value[3])
    if !isfinite(first_value) || !isfinite(second_value) || !isfinite(third_value)
        throw(ArgumentError("$(name) components must be finite"))
    end

    return Float32[first_value, second_value, third_value]
end

"""Return validated non-empty point ids as packed `UInt64` entities."""
function validated_point_ids(point_ids)
    ids = UInt64[UInt64(id) for id in point_ids]
    if isempty(ids)
        throw(ArgumentError("point_ids must contain at least one id"))
    end
    length(ids) <= TRANSFORM_POINT_CAPACITY ||
        throw(ArgumentError("point batch exceeds TRANSFORM_POINT_CAPACITY"))
    allunique(ids) || throw(ArgumentError("point_ids must be distinct"))
    return ids
end

"""Return validated start positions, one 3D position per point id."""
function validated_start_positions(start_positions)
    positions = Vector{Vector{Float32}}()

    # Accept flat xyz-packed input (e.g. [x1, y1, z1, x2, y2, z2]) for convenience.
    if start_positions isa AbstractVector{<:Real}
        length(start_positions) <= 3 * TRANSFORM_POINT_CAPACITY ||
            throw(ArgumentError("start_positions exceeds TRANSFORM_POINT_CAPACITY"))
        if length(start_positions) % 3 != 0
            throw(ArgumentError(
                "flat start_positions must contain a multiple of 3 values (x, y, z per point)"))
        end

        point_count = Int(length(start_positions) ÷ 3)
        for idx in 1:point_count
            base = (idx - 1) * 3
            push!(positions, vec3("start_positions[$(idx)]", @view start_positions[(base + 1):(base + 3)]))
        end
        return positions
    end

    for (idx, pos) in enumerate(start_positions)
        idx <= TRANSFORM_POINT_CAPACITY ||
            throw(ArgumentError("start_positions exceeds TRANSFORM_POINT_CAPACITY"))
        push!(positions, vec3("start_positions[$(idx)]", pos))
    end
    return positions
end

"""Rotate a point about the world-Z line through a pivot without changing z."""
function rotated_xy_position(
    position::AbstractVector{<:Real}, pivot::AbstractVector{<:Real}, theta::Real)
    sine, cosine = sincos(Float32(theta))
    dx = Float32(position[1] - pivot[1])
    dy = Float32(position[2] - pivot[2])
    return Float32[
        pivot[1] + dx * cosine - dy * sine,
        pivot[2] + dx * sine + dy * cosine,
        position[3]]
end

"""Compute a point on the XY circle at `theta`, keeping center z."""
function point_on_circle(center::AbstractVector{<:Real}, radius::Real, theta::Real)
    center_vec = vec3("center", center)
    radius32 = Float32(radius)
    theta32 = Float32(theta)
    return Float32[
        center_vec[1] + radius32 * Float32(cos(theta32)),
        center_vec[2] + radius32 * Float32(sin(theta32)),
        center_vec[3],
    ]
end

"""Return XY polar angle from center to point as Float32."""
function theta_from_center(center::AbstractVector{<:Real}, point::AbstractVector{<:Real})
    center_vec = vec3("center", center)
    point_vec = vec3("point", point)
    return Float32(atan(point_vec[2] - center_vec[2], point_vec[1] - center_vec[1]))
end

"""Validate an ordered polygon in the native XY fill plane."""
function validated_polygon_vertices(vertices)
    3 <= length(vertices) <= 5 ||
        throw(ArgumentError("polygons require between 3 and 5 vertices"))
    points = [vec3("vertex[$index]", vertex) for (index, vertex) in pairs(vertices)]
    all(point -> point[3] == points[1][3], points) ||
        throw(ArgumentError("polygon vertices must share one z coordinate"))
    length(unique(Tuple.(points))) == length(points) ||
        throw(ArgumentError("polygon vertices must be distinct"))
    twice_area = sum(
        Float64(points[index][1]) * Float64(points[mod1(index + 1, length(points))][2]) -
        Float64(points[mod1(index + 1, length(points))][1]) * Float64(points[index][2])
        for index in eachindex(points))
    isfinite(twice_area) && !iszero(twice_area) ||
        throw(ArgumentError("polygon vertices must enclose nonzero area"))
    validate_polygon_edge_intersections(points)
    return points
end

"""Reject crossings between nonadjacent edges of an ordered polygon."""
function validate_polygon_edge_intersections(points)
    for first_edge in eachindex(points)
        first_next = mod1(first_edge + 1, length(points))
        for second_edge in (first_edge + 1):length(points)
            second_next = mod1(second_edge + 1, length(points))
            (first_edge == second_edge || first_next == second_edge ||
                second_next == first_edge) && continue
            EuclidAnimations.segments_intersect_xy(points[first_edge],
                points[first_next], points[second_edge], points[second_next]) &&
                throw(ArgumentError("polygon edges must not intersect"))
        end
    end
    return nothing
end

"""Return a circle-region constructor's validated planar geometry."""
function validated_circle_region(first_center, first_radius, second_center, second_radius)
    first = vec3("first_center", first_center)
    second = vec3("second_center", second_center)
    first[3] == second[3] ||
        throw(ArgumentError("circle centers must share one z coordinate"))
    r1 = validated_radius(first_radius)
    r2 = validated_radius(second_radius)
    distance = hypot(Float64(second[1] - first[1]), Float64(second[2] - first[2]))
    abs(Float64(r1) - Float64(r2)) < distance < Float64(r1) + Float64(r2) ||
        throw(ArgumentError("circle radii must have a strict two-intersection overlap"))
    return (center=first, radius=r1), (center=second, radius=r2)
end

"""Apply final visible state for a point payload."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::PointPayload)
    checked_terminal_status(EuclidAnimations.complete_point(
        state_ptr, payload.pos, payload.brush, payload.color, payload.point_id),
        "point completion")
end

"""Apply final visible state for a line payload."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::LinePayload)
    checked_terminal_status(EuclidAnimations.complete_line(
        state_ptr, payload.start_pos, payload.end_pos;
        penbrush=payload.brush, pencolor=payload.color, line_host_id=payload.host_id,
        line_joint1_id=payload.start_id, line_joint2_id=payload.end_id),
        "line completion")
end

"""Apply final visible state for a circle payload."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::CirclePayload)
    checked_terminal_status(EuclidAnimations.complete_circle(
        state_ptr, payload.center, payload.start_pos, payload.sweep_theta, payload.radius;
        brush=payload.brush, color=payload.color, marker_host_id=payload.host_id),
        "circle completion")
end

"""Finalize a label after its native reveal interval."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::LabelPayload)
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "label completion")
end

"""Finalize a filled region after its native reveal interval."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::RegionPayload)
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "region completion")
end

"""Commit a Cycloid's exact frontier even when a tick skipped its last draw frame."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::CycloidPayload)
    checked_terminal_status(OdinJuliaBridge.set_cycloid_frontier(
        state_ptr, payload.host_id, payload.draw_parameter), "Cycloid completion")
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "curve completion")
end

"""Commit a trochoid's exact frontier before any queued motion snapshots it."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::TrochoidPayload)
    checked_terminal_status(OdinJuliaBridge.set_trochoid_frontier(
        state_ptr, payload.host_id, payload.draw_parameter), "trochoid completion")
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "curve completion")
end

"""Commit the requested parabola frontier independently of draw-phase sampling."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::ParabolaPayload)
    checked_terminal_status(OdinJuliaBridge.set_parabola_frontier(
        state_ptr, payload.host_id, payload.draw_parameter), "parabola completion")
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "curve completion")
end

"""Commit the shared hyperbola frontier without changing branch selection."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::HyperbolaPayload)
    checked_terminal_status(OdinJuliaBridge.set_hyperbola_frontier(
        state_ptr, payload.host_id, payload.draw_parameter), "hyperbola completion")
    checked_terminal_status(OdinJuliaBridge.show_point(state_ptr, payload.host_id),
        "curve completion")
end

"""Apply final visible state for a transform payload at completed progress."""
function finalize_payload!(state_ptr::Ptr{Cvoid}, payload::TransformPayload)
    render_rigid_transform!(state_ptr, 1f0, 1f0, payload, payload.spec)
end

"""Render one frame of the active payload animation at elapsed draw time."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::PointPayload)
    EuclidAnimations.animate_repl_draw_point(
        state_ptr,
        Float32(elapsed),
        Float32(duration),
        payload.pos,
        payload.brush,
        payload.color,
        payload.point_id)
end

"""Render one frame of the active payload animation at elapsed draw time."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::LinePayload)
    EuclidAnimations.animate_repl_draw_line(
        state_ptr,
        Float32(elapsed),
        Float32(duration),
        payload.start_pos,
        payload.end_pos;
        penbrush=payload.brush,
        pencolor=payload.color,
        line_host_id=payload.host_id,
        line_joint1_id=payload.start_id,
        line_joint2_id=payload.end_id)
end

"""Render one frame of the active payload animation at elapsed draw time."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::CirclePayload)
    if payload.filled
        EuclidAnimations.animate_repl_draw_filledcircle(
            state_ptr,
            Float32(elapsed),
            Float32(duration),
            payload.center,
            payload.start_pos,
            payload.sweep_theta,
            payload.radius;
            brush=payload.brush,
            color=payload.color,
            marker_host_id=payload.host_id)
    else
        EuclidAnimations.animate_repl_draw_circle(
            state_ptr,
            Float32(elapsed),
            Float32(duration),
            payload.center,
            payload.start_pos,
            payload.sweep_theta,
            payload.radius;
            brush=payload.brush,
            color=payload.color,
            marker_host_id=payload.host_id)
    end
end

"""Wait for the label reveal started when this action was activated."""
render_payload!(_state::Ptr{Cvoid}, _elapsed::Real, _duration::Real,
    _payload::LabelPayload) = nothing

"""Wait for the region reveal started when this action was activated."""
render_payload!(_state::Ptr{Cvoid}, _elapsed::Real, _duration::Real,
    _payload::RegionPayload) = nothing

"""Animate one literal-rail Cycloid through descent, frontier, and tool retirement."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::CycloidPayload)
    descend = duration * 0.2f0
    draw = duration * 0.6f0
    rise_start = descend + draw
    if elapsed < descend
        EuclidAnimations.animate_cycloid_descend(state_ptr, elapsed, descend,
            CURVE_TOOL_TOP_Z, payload.first, payload.second, payload.rolling_radius;
            tracer_distance=payload.tracer_distance,
            parameter_start=payload.parameter_start,
            parameter_finish=payload.parameter_finish,
            tracer_phase=payload.tracer_phase)
    elseif elapsed < rise_start
        EuclidAnimations.animate_draw_cycloid(state_ptr, elapsed - descend, draw,
            payload.first, payload.second, payload.rolling_radius;
            tracer_distance=payload.tracer_distance,
            parameter_start=payload.parameter_start,
            parameter_finish=payload.parameter_finish,
            draw_parameter=payload.draw_parameter,
            curve_id=payload.host_id, color=payload.color, brush=payload.brush,
            tracer_phase=payload.tracer_phase)
    else
        EuclidAnimations.animate_cycloid_rise(state_ptr, elapsed - rise_start,
            duration - rise_start, CURVE_TOOL_TOP_Z, payload.first, payload.second,
            payload.rolling_radius; tracer_distance=payload.tracer_distance,
            parameter_start=payload.parameter_start,
            parameter_finish=payload.parameter_finish,
            draw_parameter=payload.draw_parameter,
            tracer_phase=payload.tracer_phase)
    end
end

"""Animate one analytic Trochoid with its guide and compass."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::TrochoidPayload)
    descend = duration * 0.2f0
    draw = duration * 0.6f0
    rise_start = descend + draw
    if elapsed < descend
        EuclidAnimations.animate_trochoid_descend(state_ptr, elapsed, descend,
            CURVE_TOOL_TOP_Z, payload.center, payload.parameter_start;
            mode=payload.mode, fixed_radius=payload.fixed_radius,
            rolling_radius=payload.rolling_radius,
            tracer_distance=payload.tracer_distance, rotation=payload.rotation,
            tracer_phase=payload.tracer_phase)
    elseif elapsed < rise_start
        EuclidAnimations.animate_draw_trochoid(state_ptr, elapsed - descend, draw,
            payload.center, payload.parameter_start, payload.parameter_finish;
            mode=payload.mode, fixed_radius=payload.fixed_radius,
            rolling_radius=payload.rolling_radius,
            tracer_distance=payload.tracer_distance, curve_id=payload.host_id,
            color=payload.color, brush=payload.brush, rotation=payload.rotation,
            tracer_phase=payload.tracer_phase,
            draw_parameter=payload.draw_parameter)
    else
        EuclidAnimations.animate_trochoid_rise(state_ptr, elapsed - rise_start,
            duration - rise_start, CURVE_TOOL_TOP_Z, payload.center,
            payload.draw_parameter;
            mode=payload.mode, fixed_radius=payload.fixed_radius,
            rolling_radius=payload.rolling_radius,
            tracer_distance=payload.tracer_distance, rotation=payload.rotation,
            tracer_phase=payload.tracer_phase)
    end
end

"""Animate a finite parabola with its integrated articulated instrument."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::ParabolaPayload)
    descend = duration * 0.2f0
    draw = duration * 0.6f0
    rise_start = descend + draw
    if elapsed < descend
        EuclidAnimations.animate_parabola_descend(state_ptr, elapsed, descend,
            CURVE_TOOL_TOP_Z, payload.vertex, payload.parameter_start;
            color=payload.color)
    elseif elapsed < rise_start
        EuclidAnimations.animate_draw_parabola(state_ptr, elapsed - descend, draw,
            payload.vertex, payload.focal_distance, payload.parameter_start,
            payload.draw_parameter; curve_id=payload.host_id, color=payload.color,
            rotation=payload.rotation)
    else
        EuclidAnimations.animate_parabola_rise(state_ptr, elapsed - rise_start,
            duration - rise_start, CURVE_TOOL_TOP_Z, payload.vertex,
            payload.draw_parameter; color=payload.color)
    end
end

"""Animate one selected branch set on the shared hyperbola frontier."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::HyperbolaPayload)
    descend = duration * 0.2f0
    draw = duration * 0.6f0
    rise_start = descend + draw
    if elapsed < descend
        EuclidAnimations.animate_hyperbola_descend(state_ptr, elapsed, descend,
            CURVE_TOOL_TOP_Z, payload.center, payload.parameter_start;
            color=payload.color)
    elseif elapsed < rise_start
        EuclidAnimations.animate_draw_hyperbola(state_ptr, elapsed - descend, draw,
            payload.center, payload.semimajor, payload.semiminor,
            payload.parameter_start, payload.draw_parameter; curve_id=payload.host_id,
            color=payload.color, rotation=payload.rotation, branches=payload.branches)
    else
        EuclidAnimations.animate_hyperbola_rise(state_ptr, elapsed - rise_start,
            duration - rise_start, CURVE_TOOL_TOP_Z, payload.center,
            payload.draw_parameter; color=payload.color)
    end
end

"""Render one frame of pen highlight with descend-pass-pass-rise sequencing."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::PenHighlightPayload)

    descend_duration = duration * HIGHLIGHT_DESCEND_SHARE
    pass_duration = duration * HIGHLIGHT_PASS_SHARE
    first_pass_start = descend_duration
    second_pass_start = first_pass_start + pass_duration
    rise_start = second_pass_start + pass_duration
    rise_duration = max(duration - rise_start, 1f-5)

    if elapsed < first_pass_start
        EuclidAnimations.animate_pen_descend(state_ptr, elapsed, descend_duration,
            HIGHLIGHT_TOOL_TOP_Z, payload.start_pos[1], payload.start_pos[2])
        return
    end

    if elapsed < second_pass_start
        EuclidAnimations.animate_pen_tilt_and_drag(state_ptr, elapsed - first_pass_start,
            pass_duration, payload.start_pos, payload.end_pos, payload.color)
        return
    end

    if elapsed < rise_start
        EuclidAnimations.animate_pen_tilt_and_drag(state_ptr, elapsed - second_pass_start,
            pass_duration, payload.end_pos, payload.start_pos, payload.color)
        return
    end

    EuclidAnimations.animate_pen_rise(state_ptr, elapsed - rise_start,
        rise_duration, HIGHLIGHT_TOOL_TOP_Z, payload.start_pos[1], payload.start_pos[2])
end

"""Render one frame of compass highlight with descend-pass-pass-rise sequencing."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real,
    duration::Real, payload::CompassHighlightPayload)

    descend_duration = duration * HIGHLIGHT_DESCEND_SHARE
    pass_duration = duration * HIGHLIGHT_PASS_SHARE
    first_pass_start = descend_duration
    second_pass_start = first_pass_start + pass_duration
    rise_start = second_pass_start + pass_duration
    rise_duration = max(duration - rise_start, 1f-5)

    if elapsed < first_pass_start
        EuclidAnimations.animate_compass_descend(state_ptr, elapsed, descend_duration,
            HIGHLIGHT_TOOL_TOP_Z, payload.center[1], payload.center[2],
            payload.start_pos[1], payload.start_pos[2])
        return
    end

    if elapsed < second_pass_start
        render_compass_highlight_pass!(state_ptr, elapsed - first_pass_start,
            pass_duration, payload, payload.start_pos, payload.angle_theta)
        return
    end

    if elapsed < rise_start
        render_compass_highlight_pass!(state_ptr, elapsed - second_pass_start,
            pass_duration, payload, payload.end_pos, -payload.angle_theta)
        return
    end

    EuclidAnimations.animate_compass_rise(state_ptr, elapsed - rise_start,
        rise_duration, HIGHLIGHT_TOOL_TOP_Z, payload.center[1], payload.center[2],
        payload.start_pos[1], payload.start_pos[2])
end

"""Render one compass highlight pass using filled or unfilled trail styling."""
function render_compass_highlight_pass!(
    state_ptr::Ptr{Cvoid},
    elapsed::Real,
    duration::Real,
    payload::CompassHighlightPayload,
    start_pos::AbstractVector{<:Real},
    angle_theta::Real)

    if payload.filled
        EuclidAnimations.animate_compass_fill_arc_highlight(state_ptr, elapsed, duration,
            payload.center, start_pos, angle_theta, payload.radius, payload.color)
        return
    end

    EuclidAnimations.animate_compass_arc_highlight(state_ptr, elapsed, duration,
        payload.center, start_pos, angle_theta, payload.radius, payload.color)
end

"""Render one frame of the active payload animation at elapsed draw time."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, elapsed::Real, duration::Real, payload::TransformPayload)
    render_rigid_transform!(state_ptr, elapsed, duration, payload, payload.spec)
end

"""Finalize active job visibility and hide the tool used for that job."""
function finalize_job!(state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    if state_ptr == Ptr{Cvoid}(0)
        return
    end

    finalize_payload!(state_ptr, job.payload)
    retire_job_tool!(state_ptr, job)
end

"""Retire the active apparatus without completing interrupted geometry."""
function retire_job_tool!(state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    state_ptr == C_NULL && return nothing
    if job.kind in (:point, :line, :polygon, :highlight_pen)
        OdinJuliaBridge.hide_pen(state_ptr)
    elseif job.kind in (:circle, :highlight_compass)
        OdinJuliaBridge.hide_compass(state_ptr)
    elseif job.kind == :cycloid
        checked_terminal_status(OdinJuliaBridge.hide_cycloid_tool(state_ptr),
            "Cycloid tool retirement")
        OdinJuliaBridge.hide_compass(state_ptr)
    elseif job.kind == :trochoid
        checked_terminal_status(OdinJuliaBridge.hide_trochoid_tool(state_ptr),
            "trochoid tool retirement")
        OdinJuliaBridge.hide_compass(state_ptr)
    elseif job.kind == :parabola
        checked_terminal_status(OdinJuliaBridge.hide_parabola_tool(state_ptr),
            "parabola tool retirement")
    elseif job.kind == :hyperbola
        checked_terminal_status(OdinJuliaBridge.hide_hyperbola_tool(state_ptr),
            "hyperbola tool retirement")
    end
end

"""Highlights leave no persistent shape to finalize."""
finalize_payload!(
    _::Ptr{Cvoid}, _::Union{PenHighlightPayload,CompassHighlightPayload}) =
    nothing

"""Visibility has already been emitted by its bounded execution frames."""
finalize_payload!(_::Ptr{Cvoid}, _::VisibilityPayload) = nothing
finalize_payload!(_::Ptr{Cvoid}, _::WaitPayload) = nothing

"""Apply ordered visibility changes in bounded captured batches."""
function render_payload!(
    state_ptr::Ptr{Cvoid}, _::Real, _::Real, payload::VisibilityPayload)
    last_host = min(length(payload.host_ids),
        payload.next_host + CLEAR_COMMAND_CAPACITY - 1)
    for index in payload.next_host:last_host
        id = payload.host_ids[index]
        status = payload.visible ?
            OdinJuliaBridge.show_point(state_ptr, id) :
            OdinJuliaBridge.hide_point(state_ptr, id)
        status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
            error("Terminal visibility execution failed for entity $id")
    end
    payload.next_host = last_host + 1
    return nothing
end

"""Validate a target against the bridge's current immutable projection."""
function validated_target(state_ptr::Ptr{Cvoid}, id::UInt64)
    view = OdinJuliaBridge.get_point(state_ptr, id)
    view.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("invalid or stale Terminal entity $id"))
    return view
end

"""Recognize transform identities reserved by a queued construction."""
construction_target(payload::PointPayload, id::UInt64) = payload.point_id == id
construction_target(payload::LinePayload, id::UInt64) =
    id == payload.host_id || id == payload.start_id || id == payload.end_id
construction_target(payload::CirclePayload, id::UInt64) = payload.host_id == id
construction_target(payload::LabelPayload, id::UInt64) = payload.host_id == id
construction_target(payload::RegionPayload, id::UInt64) =
    id == payload.host_id || id in payload.center_ids
construction_target(payload::PolygonPayload, id::UInt64) =
    id == payload.host_id || id in payload.vertex_ids
construction_target(payload::CycloidPayload, id::UInt64) =
    id == payload.host_id || id in payload.endpoint_ids
construction_target(payload::Union{TrochoidPayload,ParabolaPayload,HyperbolaPayload},
    id::UInt64) = payload.host_id == id
construction_target(_::ReplDrawPayload, _::UInt64) = false

"""Recognize admitted native reservations that may not exist in this tick's older snapshot."""
function queued_construction_target(session::ReplDrawSession, id::UInt64)::Bool
    job = session.active_job
    if job !== nothing && construction_target(job.payload, id)
        return true
    end
    for offset in 0:(session.pending_count - 1)
        index = mod1(session.pending_head + offset, ACTION_QUEUE_CAPACITY)
        job = session.pending[index]
        if job !== nothing && construction_target(job.payload, id)
            return true
        end
    end
    return false
end

"""Validate snapshot targets or successful queued reservations; activation revalidates both."""
function validate_transform_targets(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, ids::Vector{UInt64})
    for id in ids
        queued_construction_target(runtime.session, id) && continue
        validated_target(state_ptr, id).has_position != 0 ||
            throw(ArgumentError("Terminal motion target $id has no position"))
    end
end

"""Revalidate native targets and sample motion starts once, at activation."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::TransformPayload)
    if payload.host_id != 0
        view = validated_target(state_ptr, payload.host_id)
        view.point_type in payload.expected_kinds ||
            throw(ArgumentError("Terminal transform target has the wrong geometry kind"))
    end
    for (index, id) in pairs(payload.point_ids)
        view = validated_target(state_ptr, id)
        view.has_position != 0 || error("Terminal motion target $id lost its position")
        for component in 1:3
            payload.start_positions[index][component] = view.pos[component]
        end
    end
    if payload.oriented
        query = OdinJuliaBridge.get_shape_orientation(state_ptr, payload.host_id)
        checked_terminal_status(query.status, "shape orientation query")
        payload.start_orientation = query.orientation
    end
    payload.reflection && validate_reflection_plane(payload)
end

"""Revalidate a construction host immediately before its first frame."""
activate_payload!(state_ptr::Ptr{Cvoid}, payload::PointPayload) =
    validated_target(state_ptr, payload.point_id)
activate_payload!(state_ptr::Ptr{Cvoid}, payload::Union{LinePayload,CirclePayload}) =
    validated_target(state_ptr, payload.host_id)

"""Start a typed native label reveal when its queued action reaches the head."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::LabelPayload)
    validated_target(state_ptr, payload.host_id)
    result = OdinJuliaBridge.reveal_label!(state_ptr, payload.host_id,
        payload.reveal_duration)
    checked_terminal_status(result, "label reveal")
end

"""Start a typed native region reveal when its queued action reaches the head."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::RegionPayload)
    validated_target(state_ptr, payload.host_id)
    for center_id in payload.center_ids
        validated_target(state_ptr, center_id)
    end
    result = OdinJuliaBridge.reveal_region!(state_ptr, payload.host_id,
        payload.reveal_duration)
    checked_terminal_status(result, "region reveal")
end

"""Validate a polygon host and each ordered defining point at activation."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::PolygonPayload)
    validated_target(state_ptr, payload.host_id)
    for point_id in payload.vertex_ids
        validated_target(state_ptr, point_id)
    end
end

"""Configure and validate a literal Cycloid's queued guide before descent."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::CycloidPayload)
    validated_target(state_ptr, payload.host_id)
    for endpoint_id in payload.endpoint_ids
        validated_target(state_ptr, endpoint_id)
    end
    status = OdinJuliaBridge.set_cycloid_tool_geometry(state_ptr;
        rolling_radius=payload.rolling_radius,
        parameter_start=payload.parameter_start,
        parameter_finish=payload.parameter_finish,
        parameter=payload.parameter_start,
        orientation_phase=payload.tracer_phase)
    checked_terminal_status(status, "Cycloid tool setup")
end

"""Configure and validate a trochoid's queued guide before descent."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::TrochoidPayload)
    validated_target(state_ptr, payload.host_id)
    status = OdinJuliaBridge.set_trochoid_tool_geometry(state_ptr;
        mode=payload.mode, fixed_radius=payload.fixed_radius,
        rolling_radius=payload.rolling_radius,
        parameter=payload.parameter_start, rotation=payload.rotation,
        orientation_phase=payload.tracer_phase)
    checked_terminal_status(status, "trochoid tool setup")
end

"""Configure and validate a parabola's integrated guide before descent."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::ParabolaPayload)
    validated_target(state_ptr, payload.host_id)
    status = OdinJuliaBridge.set_parabola_tool_geometry(state_ptr;
        focal_distance=payload.focal_distance, link_length=payload.link_length,
        rotation=payload.rotation, parameter_start=payload.parameter_start,
        parameter_finish=payload.parameter_finish,
        parameter=payload.parameter_start)
    checked_terminal_status(status, "parabola tool setup")
end

"""Configure and validate a hyperbola's paired guide before descent."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::HyperbolaPayload)
    validated_target(state_ptr, payload.host_id)
    status = OdinJuliaBridge.set_hyperbola_tool_geometry(state_ptr;
        semimajor=payload.semimajor, semiminor=payload.semiminor,
        rotation=payload.rotation, parameter_start=payload.parameter_start,
        parameter_finish=payload.parameter_finish,
        parameter=payload.parameter_start,
        rail_half_length=payload.rail_half_length)
    checked_terminal_status(status, "hyperbola tool setup")
end

"""Revalidate every visibility target before emitting any commands."""
function activate_payload!(state_ptr::Ptr{Cvoid}, payload::VisibilityPayload)
    for id in payload.host_ids
        validated_target(state_ptr, id)
    end
end

"""Payloads without native identities need no activation query."""
activate_payload!(::Ptr{Cvoid}, _::ReplDrawPayload) = nothing

"""Clear the generation-local job without changing managed geometry."""
function clear_active_job!(
    runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    session::ReplDrawSession)

    job = session.active_job
    if job === nothing
        return
    end

    session.active_job = nothing
end

"""Track a host point id as managed EuclidRepl geometry."""
function track_managed_host!(session::ReplDrawSession, host_id::UInt64)
    if !(host_id in session.managed_host_ids)
        push!(session.managed_host_ids, host_id)
    end
end

"""Hide all EuclidRepl-managed geometry and clear the host-id registry."""
function clear_managed_geometry!(state_ptr::Ptr{Cvoid}, session::ReplDrawSession)
    if state_ptr != Ptr{Cvoid}(0)
        for host_id in session.managed_host_ids
            OdinJuliaBridge.hide_point(state_ptr, host_id)
        end
    end

    empty!(session.managed_host_ids)
end

"""Advance one draw job inside the native animation tick's scene-command capture."""
function run_active_job_frame!(
    runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    dt::Real)

    session = ensure_session!(runtime)
    resolve_native_job_outcome!(runtime, state_ptr, session)
    session.failed && return nothing
    if session.awaiting_snapshot
        session.awaiting_snapshot = false
        return nothing
    end
    job = session.active_job
    if job === nothing
        session.pending_count == 0 && return nothing
        job = session.pending[session.pending_head]
        session.pending[session.pending_head] = nothing
        session.pending_head = mod1(session.pending_head + 1, ACTION_QUEUE_CAPACITY)
        session.pending_count -= 1
        session.active_job = job
    end

    succeeded = false
    try
        execute_job_frame!(runtime, state_ptr, session, job, dt)
        succeeded = true
    finally
        if !succeeded
            session.failed = true
        @warn "Terminal live action failed; admitted recording actions remain available" action=job.kind
        end
    end
end

"""Resolve the active native job only after its correlated receipt is acknowledged."""
function resolve_native_job_outcome!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    session::ReplDrawSession)::Nothing
    job = session.active_job
    job === nothing && return nothing
    state = job.native_outcome_state
    if state == OdinJuliaBridge.NATIVE_OPERATION_OUTCOME_COMMITTED
        acknowledge_active_job_outcomes!(runtime, state_ptr, job) || return nothing
        job.payload isa Union{
            CycloidPayload,TrochoidPayload,ParabolaPayload,HyperbolaPayload} &&
            retire_job_tool!(state_ptr, job)
        job.elapsed = job.duration
        job.native_elapsed = job.duration
        session.completed_count += 1
        session.active_job = nothing
        session.awaiting_snapshot = true
    elseif state == OdinJuliaBridge.NATIVE_OPERATION_OUTCOME_REJECTED ||
        state == OdinJuliaBridge.NATIVE_OPERATION_OUTCOME_CANCELLED
        acknowledge_active_job_outcomes!(runtime, state_ptr, job) || return nothing
        job.payload isa Union{
            CycloidPayload,TrochoidPayload,ParabolaPayload,HyperbolaPayload} &&
            retire_job_tool!(state_ptr, job)
        session.failed = true
        @warn "Terminal native action failed; admitted recording actions remain available" request_id=job.native_request_id
    end
    return nothing
end

"""Build the native pen recipe for one reserved point."""
function native_construction_request(
    job::ReplDrawJob, payload::PointPayload)
    return OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_MODIFIER_CONSTRUCT_POINT;
        entity=payload.point_id, duration=job.duration,
        start_position=payload.pos, radius=EuclidAnimations.PenLength,
        brush=payload.brush, color=payload.color)
end

"""Build the native pen recipe for one reserved line."""
function native_construction_request(
    job::ReplDrawJob, payload::LinePayload)
    return OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_MODIFIER_CONSTRUCT_LINE;
        entity=payload.host_id, second_entity=payload.start_id,
        third_entity=payload.end_id, duration=job.duration,
        start_position=payload.start_pos, second_position=payload.end_pos,
        radius=EuclidAnimations.PenLength, brush=payload.brush,
        color=payload.color)
end

"""Build the native compass recipe for one reserved circle or sector."""
function native_construction_request(
    job::ReplDrawJob, payload::CirclePayload)
    kind = payload.filled ?
        OdinJuliaBridge.NATIVE_MODIFIER_CONSTRUCT_FILLED_CIRCLE :
        OdinJuliaBridge.NATIVE_MODIFIER_CONSTRUCT_CIRCLE
    return OdinJuliaBridge.native_modifier_request(
        kind; entity=payload.host_id, second_entity=2, third_entity=3,
        duration=job.duration, start_position=payload.center,
        second_position=payload.start_pos, angle=payload.sweep_theta,
        radius=payload.radius, brush=payload.brush, color=payload.color,
        flag=payload.filled)
end

"""Build one bounded group-transform submission from activation-time starts."""
native_active_operation_request(
    job::ReplDrawJob, payload::TransformPayload) =
        native_group_transform_request(payload, job.duration)

"""Build the native full-duration pen highlight recipe."""
native_active_operation_request(
    job::ReplDrawJob, payload::PenHighlightPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_PEN_HIGHLIGHT_SEQUENCE;
            entity=0, second_entity=1, duration=job.duration,
            start_position=payload.start_pos, second_position=payload.end_pos,
            radius=EuclidAnimations.PenLength,
            angle=EuclidAnimations.PenDrawLineAngle, color=payload.color)

"""Build the native full-duration compass highlight recipe."""
native_active_operation_request(
    job::ReplDrawJob, payload::CompassHighlightPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_COMPASS_HIGHLIGHT_SEQUENCE;
            entity=2, second_entity=3, duration=job.duration,
            start_position=payload.center, second_position=payload.start_pos,
            angle=payload.angle_theta, radius=payload.radius,
            color=payload.color, flag=payload.filled)

"""Build one bounded native full-duration request for a Cycloid job."""
native_active_operation_request(
    job::ReplDrawJob, payload::CycloidPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_CYCLOID_SEQUENCE;
            entity=payload.host_id, second_entity=payload.endpoint_ids[1],
            third_entity=payload.endpoint_ids[2], duration=job.duration,
            start_position=payload.first, second_position=payload.second,
            third_position=(payload.parameter_start, payload.parameter_finish,
                payload.draw_parameter),
            displacement=(payload.tracer_distance, payload.tracer_phase, 0f0),
            radius=payload.rolling_radius, scalar=CURVE_TOOL_TOP_Z,
            brush=payload.brush, color=payload.color)

"""Build one bounded native full-duration request for a Trochoid job."""
native_active_operation_request(
    job::ReplDrawJob, payload::TrochoidPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_TROCHOID_SEQUENCE;
            entity=payload.host_id, duration=job.duration,
            start_position=payload.center,
            third_position=(payload.parameter_start, payload.parameter_finish,
                payload.draw_parameter),
            displacement=(payload.fixed_radius, payload.tracer_distance,
                payload.tracer_phase),
            angle=payload.rotation, radius=payload.rolling_radius,
            scalar=CURVE_TOOL_TOP_Z, integer=payload.mode,
            brush=payload.brush, color=payload.color)

"""Build one bounded native full-duration request for a Parabola job."""
native_active_operation_request(
    job::ReplDrawJob, payload::ParabolaPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_PARABOLA_SEQUENCE;
            entity=payload.host_id, duration=job.duration,
            start_position=payload.vertex,
            third_position=(payload.parameter_start, payload.parameter_finish,
                payload.draw_parameter),
            angle=payload.rotation, radius=payload.focal_distance,
            scalar=CURVE_TOOL_TOP_Z, brush=payload.brush,
            color=payload.color)

"""Build one bounded native full-duration request for a Hyperbola job."""
native_active_operation_request(
    job::ReplDrawJob, payload::HyperbolaPayload) =
        OdinJuliaBridge.native_modifier_request(
            OdinJuliaBridge.NATIVE_MODIFIER_HYPERBOLA_SEQUENCE;
            entity=payload.host_id, duration=job.duration,
            start_position=payload.center,
            third_position=(payload.parameter_start, payload.parameter_finish,
                payload.draw_parameter),
            displacement=(payload.semiminor, 0f0, 0f0),
            angle=payload.rotation, radius=payload.semimajor,
            scalar=CURVE_TOOL_TOP_Z,
            integer=OdinJuliaBridge.hyperbola_branches(payload.branches),
            brush=payload.brush, color=payload.color)

"""Capture one construction submission and retain its full matching identity."""
function submit_native_construction_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    runtime.session_generation > 0 && runtime.runtime_generation > 0 &&
        runtime.animation_generation > 0 ||
        error("native construction has no active generation context")
    request_id = next_operation_request_id!(runtime.operation_request_ids)
    request = native_construction_request(job, job.payload)
    status = OdinJuliaBridge.submit_active_modifier!(
        state_ptr, request_id, request)
    status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("native construction submission failed with status $status")
    job.native_request_id = request_id
    job.native_session_generation = runtime.session_generation
    job.native_runtime_generation = runtime.runtime_generation
    job.native_animation_generation = runtime.animation_generation
    job.native_elapsed = 0f0
    job.native_submitted = true
    return nothing
end

"""Submit one native transform or highlight exactly once from the Terminal FIFO."""
function submit_native_motion_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    runtime.session_generation > 0 && runtime.runtime_generation > 0 &&
        runtime.animation_generation > 0 ||
        error("native motion has no active generation context")
    request_id = next_operation_request_id!(runtime.operation_request_ids)
    request = native_active_operation_request(job, job.payload)
    status = job.payload isa TransformPayload ?
        OdinJuliaBridge.submit_active_group_transform!(
            state_ptr, request_id, request) :
        OdinJuliaBridge.submit_active_modifier!(state_ptr, request_id, request)
    status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("native motion submission failed with status $status")
    job.native_request_id = request_id
    job.native_session_generation = runtime.session_generation
    job.native_runtime_generation = runtime.runtime_generation
    job.native_animation_generation = runtime.animation_generation
    job.native_elapsed = 0f0
    job.native_submitted = true
    return nothing
end

"""Acknowledge and remove retained outcomes owned by one active REPL construction."""
function acknowledge_active_job_outcomes!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    job::ReplDrawJob)::Bool
    offset = 0
    while offset < runtime.active_operation_outcome_count
        index = mod1(runtime.active_operation_outcome_head + offset,
            ACTIVE_OPERATION_OUTCOME_CAPACITY)
        outcome = runtime.active_operation_outcomes[index]
        if outcome.request_id != job.native_request_id ||
            outcome.session_generation != job.native_session_generation ||
            outcome.runtime_generation != job.native_runtime_generation ||
            outcome.animation_generation != job.native_animation_generation
            offset += 1
            continue
        end
        acknowledged = OdinJuliaBridge.acknowledge_active_operation_outcome!(
            state_ptr, outcome)
        acknowledged || return false
        remove_active_operation_outcome_at!(runtime, offset)
    end
    return true
end

"""Submit a migrated job using the appropriate native request adapter."""
function submit_native_operation_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    if job.payload isa PolygonPayload
        submit_native_polygon_trace_job!(runtime, state_ptr, job)
    elseif job.payload isa Union{PointPayload,LinePayload,CirclePayload}
        submit_native_construction_job!(runtime, state_ptr, job)
    else
        submit_native_motion_job!(runtime, state_ptr, job)
    end
end

"""Build a fixed-size ABI request from the polygon's ordered reserved vertices."""
function native_polygon_trace_request(job::ReplDrawJob, payload::PolygonPayload)
    modifier = OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_ACTIVE_POLYGON_TRACE;
        entity=payload.host_id, duration=job.duration,
        radius=EuclidAnimations.PenLength, color=payload.color)
    empty_position = (Cfloat(0), Cfloat(0), Cfloat(0))
    vertices = ntuple(OdinJuliaBridge.POLYGON_TRACE_VERTEX_CAPACITY) do index
        if index > length(payload.vertex_ids)
            return OdinJuliaBridge.BridgeActivePolygonTraceTarget(UInt64(0),
                empty_position)
        end
        position = payload.vertices[index]
        OdinJuliaBridge.BridgeActivePolygonTraceTarget(
            payload.vertex_ids[index],
            (Cfloat(position[1]), Cfloat(position[2]), Cfloat(position[3])))
    end
    return OdinJuliaBridge.BridgeActivePolygonTraceRequest(
        modifier, Int32(length(payload.vertex_ids)), vertices)
end

"""Submit one native polygon trace exactly once from the Terminal FIFO."""
function submit_native_polygon_trace_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob)
    runtime.session_generation > 0 && runtime.runtime_generation > 0 &&
        runtime.animation_generation > 0 ||
        error("native polygon trace has no active generation context")
    request_id = next_operation_request_id!(runtime.operation_request_ids)
    request = native_polygon_trace_request(job, job.payload)
    status = OdinJuliaBridge.submit_active_polygon_trace!(
        state_ptr, request_id, request)
    status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("native polygon trace submission failed with status $status")
    job.native_request_id = request_id
    job.native_session_generation = runtime.session_generation
    job.native_runtime_generation = runtime.runtime_generation
    job.native_animation_generation = runtime.animation_generation
    job.native_elapsed = 0f0
    job.native_submitted = true
    return nothing
end

"""Advance sampled actions normally; migrated constructions submit once and wait."""
function execute_job_frame!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    session::ReplDrawSession, job::ReplDrawJob, dt::Real)
    if job.payload isa RecordingPlaybackPayload
        execute_recording_playback_segment!(runtime, state_ptr, session, job)
        return
    end
    if !job.activated
        activate_payload!(state_ptr, job.payload)
        job.activated = true
    end
    if job.payload isa Union{
        PointPayload,LinePayload,CirclePayload,TransformPayload,
        PenHighlightPayload,CompassHighlightPayload,PolygonPayload,
        CycloidPayload,TrochoidPayload,ParabolaPayload,HyperbolaPayload}
        job.native_submitted || submit_native_operation_job!(runtime, state_ptr, job)
        return
    end
    job.elapsed = min(job.duration, job.elapsed + max(0f0, Float32(dt)))
    render_payload!(state_ptr, job.elapsed, job.duration, job.payload)
    visibility_complete = !(job.payload isa VisibilityPayload) ||
        job.payload.next_host > length(job.payload.host_ids)
    if job.elapsed >= job.duration && visibility_complete
        finalize_job!(state_ptr, job)
        session.completed_count += 1
        session.active_job = nothing
    end
end

"""Wait for the native load, then activate playback at this FIFO boundary."""
function execute_recording_playback_segment!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    session::ReplDrawSession, job::ReplDrawJob)
    payload = job.payload::RecordingPlaybackPayload
    snapshot = OdinJuliaBridge.recording_playback_status(state_ptr)
    snapshot.request_id == payload.request_id ||
        error("native recording playback identity changed")
    if snapshot.status == OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_READY
        OdinJuliaBridge.activate_recording_playback!(
            state_ptr, payload.request_id) ||
            error("native recording playback activation was rejected")
    elseif snapshot.status == OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_COMPLETED
        session.completed_count += 1
        session.active_job = nothing
        session.awaiting_snapshot = true
        runtime.recording_playback_request_id = 0
    elseif snapshot.status == OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_FAILED
        @warn "Native recording playback failed" request_id=payload.request_id failure=snapshot.failure
        error("native recording playback failed (failure $(snapshot.failure))")
    elseif snapshot.status == OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_CANCELLED
        error("native recording playback was cancelled")
    end
    return nothing
end

"""Reject overflow or a failed generation before reserving native identities."""
function require_action_capacity(session::ReplDrawSession)
    session.failed && error("Terminal action execution failed; reset the Terminal")
    outstanding = session.pending_count + Int(session.active_job !== nothing)
    outstanding < ACTION_QUEUE_CAPACITY ||
        throw(ArgumentError("Terminal action queue is full (capacity $ACTION_QUEUE_CAPACITY)"))
end

"""Return the supported recording action kind and target for one Terminal job."""
function recording_action_descriptor(job::ReplDrawJob)
    descriptor = recording_payload_descriptor(job.payload)
    descriptor === nothing || return descriptor
    if job.kind === :clear
        return RecordingActionDescriptor(
            OdinJuliaBridge.RECORDING_ACTION_CLEAR, Int32(0), UInt64(0))
    elseif job.payload isa VisibilityPayload &&
        (job.kind === :hide || job.kind === :show)
        kind = job.kind === :hide ?
            OdinJuliaBridge.RECORDING_ACTION_HIDE :
            OdinJuliaBridge.RECORDING_ACTION_SHOW
        identity = only(job.payload.host_ids)
        return RecordingActionDescriptor(kind, Int32(0), identity)
    end
    return nothing
end

"""Describe the recording identity count and target reference for one payload."""
recording_payload_descriptor(_payload::ReplDrawPayload) = nothing

"""Describe a point payload's single host identity."""
recording_payload_descriptor(_payload::PointPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_POINT, Int32(1), UInt64(0))

"""Describe a line payload's host and ordered defining identities."""
recording_payload_descriptor(_payload::LinePayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_LINE, Int32(3), UInt64(0))

"""Describe a circle payload's host identity."""
recording_payload_descriptor(_payload::CirclePayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_CIRCLE, Int32(1), UInt64(0))

"""Describe a cycloid payload's host and ordered rail identities."""
recording_payload_descriptor(_payload::CycloidPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_CYCLOID, Int32(3), UInt64(0))

"""Describe a trochoid payload's single host identity."""
recording_payload_descriptor(_payload::TrochoidPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_TROCHOID, Int32(1), UInt64(0))

"""Describe a polygon host and its ordered three-to-five vertex identities."""
recording_payload_descriptor(payload::PolygonPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_POLYGON,
    Int32(length(payload.vertex_ids) + 1), UInt64(0))

"""Describe a circle-region host and its two ordered center identities."""
recording_payload_descriptor(_payload::RegionPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_CIRCLE_REGION, Int32(3), UInt64(0))

"""Describe a label host whose exact source is copied into the action."""
recording_payload_descriptor(_payload::LabelPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_LABEL, Int32(1), UInt64(0))

"""Describe one analytic parabola host."""
recording_payload_descriptor(_payload::ParabolaPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_PARABOLA, Int32(1), UInt64(0))

"""Describe one analytic hyperbola host."""
recording_payload_descriptor(_payload::HyperbolaPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_HYPERBOLA, Int32(1), UInt64(0))

"""Describe a temporary pen highlight without persistent identities."""
recording_payload_descriptor(_payload::PenHighlightPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_PEN_HIGHLIGHT, Int32(0), UInt64(0))

"""Describe a temporary compass highlight without persistent identities."""
recording_payload_descriptor(_payload::CompassHighlightPayload) =
    RecordingActionDescriptor(
        OdinJuliaBridge.RECORDING_ACTION_COMPASS_HIGHLIGHT, Int32(0), UInt64(0))

"""Describe a transform payload with its ordered targets captured separately."""
recording_payload_descriptor(_payload::TransformPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_TRANSFORM, Int32(0), UInt64(0))

"""Describe a wait payload's duration-only action."""
recording_payload_descriptor(_payload::WaitPayload) = RecordingActionDescriptor(
    OdinJuliaBridge.RECORDING_ACTION_WAIT, Int32(0), UInt64(0))

"""Reserve one recording action before any native identity can be allocated."""
function prepare_recording_action!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    kind::UInt8, identity_count::Int32=Int32(0),
    reference_identity::UInt64=UInt64(0))
    runtime.recording_open || return nothing
    reservation = OdinJuliaBridge.prepare_recording_action!(
        state_ptr, runtime.recording_generation, kind,
        identity_count, reference_identity)
    reservation.status == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED &&
        return reservation
    if reservation.status == OdinJuliaBridge.RECORDING_ADMISSION_NOT_RECORDING &&
       reference_identity != 0
        return nothing
    end
    if reservation.status == OdinJuliaBridge.RECORDING_ADMISSION_QUEUE_FULL
        throw(ArgumentError("animation recording journal is full"))
    end
    error("animation recording admission failed with status $(reservation.status)")
end

"""Pack one effective Julia bridge color into the recording action format."""
function recording_color_packed(color::OdinJuliaBridge.BridgeColor)::UInt32
    return UInt32(color.r) | (UInt32(color.g) << 8) |
        (UInt32(color.b) << 16) | (UInt32(color.a) << 24)
end

"""Build the fixed C-transfer value with ordered role-qualified identities."""
function recording_bridge_action(
    kind::UInt8, sequence::UInt64;
    identities::Tuple=(),
    position::NTuple{3,Float32}=(0f0, 0f0, 0f0),
    second_position::NTuple{3,Float32}=(0f0, 0f0, 0f0),
    radius::Float32=0f0,
    start_theta::Float32=0f0,
    sweep_theta::Float32=0f0,
    duration::Float32=0f0,
    brush::Float32=0f0,
    color_packed::UInt32=UInt32(0),
    filled::Bool=false,
    axis_b::NTuple{3,Float32}=(0f0, 0f0, 0f0),
    data::NTuple{10,Float32}=ntuple(_ -> 0f0, 10),
    reference_identity::UInt64=UInt64(0),
    payload_flags::UInt8=UInt8(0),
    payload_mode::UInt8=UInt8(0),
    label_source::String="")
    count = length(identities)
    count <= OdinJuliaBridge.RECORDING_MAX_IDENTITIES_PER_ACTION ||
        throw(ArgumentError("too many recording identities"))
    label_length = ncodeunits(label_source)
    label_length <= OdinJuliaBridge.RECORDING_LABEL_SOURCE_MAX_BYTES ||
        throw(ArgumentError("recording label source is too long"))
    roles = ntuple(index -> index <= count ?
        identities[index][1] : UInt8(0),
        OdinJuliaBridge.RECORDING_MAX_IDENTITIES_PER_ACTION)
    values = ntuple(index -> index <= count ?
        identities[index][2] : UInt64(0),
        OdinJuliaBridge.RECORDING_MAX_IDENTITIES_PER_ACTION)
    source = ntuple(index -> index <= label_length ?
        codeunit(label_source, index) : UInt8(0),
        OdinJuliaBridge.RECORDING_LABEL_SOURCE_MAX_BYTES)
    return OdinJuliaBridge.BridgeRecordingAction(
        OdinJuliaBridge.RECORDING_FORMAT_VERSION, kind, UInt8(count), sequence,
        roles, values, position, second_position, radius, start_theta,
        sweep_theta, duration, brush, color_packed, filled, axis_b, data,
        reference_identity, payload_flags, payload_mode, source,
        UInt16(label_length))
end

"""Copy the complete supported action payload using its reserved sequence."""
function recording_action_for_job(
    job::ReplDrawJob, sequence::UInt64)
    shape_action = recording_shape_action(
        job.payload, job.duration, sequence)
    shape_action === nothing || return shape_action
    return recording_control_action(job, sequence)
end

"""Return no recording action for unsupported live Terminal payloads."""
recording_shape_action(
    _payload::ReplDrawPayload, _duration::Float32, _sequence::UInt64) = nothing

"""Copy a point action from its effective live payload."""
recording_shape_action(
    payload::PointPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_POINT, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.point_id),),
        position=(payload.pos[1], payload.pos[2], payload.pos[3]),
        duration, brush=payload.brush,
        color_packed=recording_color_packed(payload.color))

"""Copy a line action with its ordered endpoints and resolved style."""
recording_shape_action(
    payload::LinePayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_LINE, sequence;
        identities=(
            (OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),
            (OdinJuliaBridge.RECORDING_IDENTITY_FIRST_DEFINING_POINT, payload.start_id),
            (OdinJuliaBridge.RECORDING_IDENTITY_SECOND_DEFINING_POINT, payload.end_id)),
        position=(payload.start_pos[1], payload.start_pos[2], payload.start_pos[3]),
        second_position=(payload.end_pos[1], payload.end_pos[2], payload.end_pos[3]),
        duration, brush=payload.brush,
        color_packed=recording_color_packed(payload.color))

"""Copy a circle action with its effective signed sweep and fill mode."""
recording_shape_action(
    payload::CirclePayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_CIRCLE, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),),
        position=(payload.center[1], payload.center[2], payload.center[3]),
        radius=payload.radius, start_theta=payload.start_theta,
        sweep_theta=payload.sweep_theta, duration, brush=payload.brush,
        color_packed=recording_color_packed(payload.color), filled=payload.filled)

"""Copy a cycloid action with its complete resolved rail and domain."""
recording_shape_action(
    payload::CycloidPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_CYCLOID, sequence;
        identities=(
            (OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),
            (OdinJuliaBridge.RECORDING_IDENTITY_FIRST_DEFINING_POINT,
                payload.endpoint_ids[1]),
            (OdinJuliaBridge.RECORDING_IDENTITY_SECOND_DEFINING_POINT,
                payload.endpoint_ids[2])),
        position=(payload.first[1], payload.first[2], payload.first[3]),
        second_position=(payload.second[1], payload.second[2], payload.second[3]),
        data=(payload.rolling_radius, payload.tracer_distance,
            payload.tracer_phase, payload.parameter_start,
            payload.parameter_finish, payload.draw_parameter, duration,
            payload.brush, 0f0, 0f0),
        color_packed=recording_color_packed(payload.color))

"""Copy a trochoid action with its exact mode, geometry, and directed domain."""
function recording_shape_action(
    payload::TrochoidPayload, duration::Float32, sequence::UInt64)
    mode = payload.mode == OdinJuliaBridge.TROCHOID_INTERNAL ?
        OdinJuliaBridge.RECORDING_TROCHOID_INTERNAL :
        OdinJuliaBridge.RECORDING_TROCHOID_EXTERNAL
    return recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_TROCHOID, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),),
        position=(payload.center[1], payload.center[2], payload.center[3]),
        data=(payload.fixed_radius, payload.rolling_radius,
            payload.tracer_distance, payload.tracer_phase, payload.rotation,
            payload.parameter_start, payload.parameter_finish,
            payload.draw_parameter, duration, payload.brush),
        color_packed=recording_color_packed(payload.color),
        payload_mode=mode)
end

"""Copy a polygon's ordered vertices, reveal duration, and effective color."""
function recording_shape_action(
    payload::PolygonPayload, duration::Float32, sequence::UInt64)
    identities = (
        (OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),
        ((OdinJuliaBridge.RECORDING_IDENTITY_POLYGON_VERTEX, id)
            for id in payload.vertex_ids)...)
    fourth = length(payload.vertices) >= 4 ? payload.vertices[4] : (0f0, 0f0, 0f0)
    fifth = length(payload.vertices) >= 5 ? payload.vertices[5] : (0f0, 0f0, 0f0)
    return recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_POLYGON, sequence;
        identities,
        position=Tuple(payload.vertices[1]),
        second_position=Tuple(payload.vertices[2]),
        axis_b=Tuple(payload.vertices[3]),
        data=(fourth[1], fourth[2], fourth[3], fifth[1], fifth[2], fifth[3],
            duration, 0f0, 0f0, 0f0),
        color_packed=recording_color_packed(payload.color))
end

"""Copy both ordered circle centers, radii, operation, and effective color."""
function recording_shape_action(
    payload::RegionPayload, duration::Float32, sequence::UInt64)
    kind = if payload.kind === :lens
        OdinJuliaBridge.RECORDING_CIRCLE_REGION_LENS
    elseif payload.kind === :lune
        OdinJuliaBridge.RECORDING_CIRCLE_REGION_LUNE
    else
        throw(ArgumentError("unsupported circle-region recording kind"))
    end
    return recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_CIRCLE_REGION, sequence;
        identities=(
            (OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),
            (OdinJuliaBridge.RECORDING_IDENTITY_FIRST_DEFINING_POINT,
                payload.center_ids[1]),
            (OdinJuliaBridge.RECORDING_IDENTITY_SECOND_DEFINING_POINT,
                payload.center_ids[2])),
        position=Tuple(payload.first_center),
        second_position=Tuple(payload.second_center),
        radius=payload.first_radius,
        duration,
        color_packed=recording_color_packed(payload.color),
        data=(payload.second_radius, 0f0, 0f0, 0f0, 0f0,
            0f0, 0f0, 0f0, 0f0, 0f0),
        payload_mode=kind)
end

"""Copy a label's exact plain-text source and effective style."""
recording_shape_action(
    payload::LabelPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_LABEL, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),),
        position=Tuple(payload.position), duration,
        brush=payload.brush,
        color_packed=recording_color_packed(payload.color),
        label_source=payload.source)

"""Copy a parabola's effective instrument geometry and directed frontier."""
recording_shape_action(
    payload::ParabolaPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_PARABOLA, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),),
        position=Tuple(payload.vertex),
        data=(payload.focal_distance, payload.rotation,
            payload.parameter_start, payload.parameter_finish,
            payload.draw_parameter, payload.link_length, duration,
            payload.brush, 0f0, 0f0),
        color_packed=recording_color_packed(payload.color))

"""Copy a hyperbola's branch selection and exact carriage rail."""
function recording_shape_action(
    payload::HyperbolaPayload, duration::Float32, sequence::UInt64)
    branches = UInt8(OdinJuliaBridge.hyperbola_branches(payload.branches))
    return recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_HYPERBOLA, sequence;
        identities=((OdinJuliaBridge.RECORDING_IDENTITY_HOST, payload.host_id),),
        position=Tuple(payload.center),
        data=(payload.semimajor, payload.semiminor, payload.rotation,
            payload.parameter_start, payload.parameter_finish,
            payload.draw_parameter, payload.rail_half_length, duration,
            payload.brush, 0f0),
        color_packed=recording_color_packed(payload.color),
        payload_mode=branches)
end

"""Copy the temporary pen highlight's effective endpoints and timing."""
recording_shape_action(
    payload::PenHighlightPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_PEN_HIGHLIGHT, sequence;
        position=Tuple(payload.start_pos),
        second_position=Tuple(payload.end_pos),
        radius=EuclidAnimations.PenLength,
        start_theta=EuclidAnimations.PenDrawLineAngle,
        duration,
        color_packed=recording_color_packed(payload.color))

"""Copy the compass highlight's resolved start point, sweep, fill, and style."""
recording_shape_action(
    payload::CompassHighlightPayload, duration::Float32, sequence::UInt64) =
    recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_COMPASS_HIGHLIGHT, sequence;
        position=Tuple(payload.center),
        second_position=Tuple(payload.start_pos),
        radius=payload.radius,
        sweep_theta=payload.angle_theta,
        duration,
        color_packed=recording_color_packed(payload.color),
        filled=payload.filled)

"""Copy a transform action from its activation-independent motion intent."""
recording_shape_action(
    payload::TransformPayload, duration::Float32, sequence::UInt64) =
    recording_transform_action(payload, duration, sequence)

"""Encode one ordered transform using only its motion intent and local targets."""
function recording_transform_action(
    payload::TransformPayload, duration::Float32, sequence::UInt64)
    targets = Tuple(
        (OdinJuliaBridge.RECORDING_IDENTITY_TARGET, id)
        for id in payload.point_ids)
    if payload.spec isa TranslateSpec
        return recording_bridge_action(
            OdinJuliaBridge.RECORDING_ACTION_TRANSFORM, sequence;
            identities=targets,
            position=(payload.spec.displacement[1], payload.spec.displacement[2],
                payload.spec.displacement[3]),
            data=(0f0, duration, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0),
            reference_identity=payload.host_id,
            payload_flags=payload.oriented ? UInt8(1) : UInt8(0),
            payload_mode=OdinJuliaBridge.RECORDING_TRANSFORM_TRANSLATE)
    end
    spec = payload.spec::RotateSpec
    mode = payload.reflection ?
        OdinJuliaBridge.RECORDING_TRANSFORM_REFLECT :
        OdinJuliaBridge.RECORDING_TRANSFORM_ROTATE
    return recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_TRANSFORM, sequence;
        identities=targets,
        second_position=(spec.axis_a[1], spec.axis_a[2], spec.axis_a[3]),
        axis_b=(spec.axis_b[1], spec.axis_b[2], spec.axis_b[3]),
        data=(payload.reflection ? 0f0 : spec.theta, duration,
            0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0),
        reference_identity=payload.host_id,
        payload_flags=payload.oriented ? UInt8(1) : UInt8(0),
        payload_mode=mode)
end

"""Copy clear, wait, or visibility semantics for a supported Terminal job."""
function recording_control_action(job::ReplDrawJob, sequence::UInt64)
    if job.kind === :clear
        return recording_bridge_action(
            OdinJuliaBridge.RECORDING_ACTION_CLEAR, sequence)
    elseif job.payload isa WaitPayload
        return recording_bridge_action(
            OdinJuliaBridge.RECORDING_ACTION_WAIT, sequence;
            duration=job.duration)
    elseif job.payload isa VisibilityPayload &&
        (job.kind === :hide || job.kind === :show)
        payload = job.payload
        kind = job.kind === :hide ?
            OdinJuliaBridge.RECORDING_ACTION_HIDE :
            OdinJuliaBridge.RECORDING_ACTION_SHOW
        return recording_bridge_action(
            kind, sequence;
            identities=((OdinJuliaBridge.RECORDING_IDENTITY_TARGET,
                only(payload.host_ids)),))
    end
    return nothing
end

"""Cancel a reserved recording slot when a native shape constructor fails."""
function cancel_recording_reservation!(
    state_ptr::Ptr{Cvoid}, reservation)::Nothing
    reservation === nothing && return nothing
    OdinJuliaBridge.cancel_recording_action!(state_ptr, reservation.token) ||
        error("animation recording reservation cancellation failed")
    return nothing
end

"""Describe the native shape suffix owned by one recordable construction."""
recording_rollback_info(_payload::ReplDrawPayload) = nothing

"""Describe a point suffix for recording-admission rollback."""
recording_rollback_info(payload::PointPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_POINT,
        (payload.point_id, UInt64(0), UInt64(0)))

"""Describe a line suffix for recording-admission rollback."""
recording_rollback_info(payload::LinePayload) =
    (OdinJuliaBridge.RECORDING_ACTION_LINE,
        (payload.host_id, payload.start_id, payload.end_id))

"""Describe a circle suffix for recording-admission rollback."""
recording_rollback_info(payload::CirclePayload) =
    (OdinJuliaBridge.RECORDING_ACTION_CIRCLE,
        (payload.host_id, UInt64(0), UInt64(0)))

"""Describe one appended label host for recording rollback."""
recording_rollback_info(payload::LabelPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_LABEL,
        (payload.host_id, UInt64(0), UInt64(0)))

"""Describe a cycloid suffix for recording-admission rollback."""
recording_rollback_info(payload::CycloidPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_CYCLOID,
        (payload.host_id, payload.endpoint_ids[1], payload.endpoint_ids[2]))

"""Describe a trochoid suffix for recording-admission rollback."""
recording_rollback_info(payload::TrochoidPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_TROCHOID,
        (payload.host_id, UInt64(0), UInt64(0)))

"""Describe one appended parabola host for recording rollback."""
recording_rollback_info(payload::ParabolaPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_PARABOLA,
        (payload.host_id, UInt64(0), UInt64(0)))

"""Describe one appended hyperbola host for recording rollback."""
recording_rollback_info(payload::HyperbolaPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_HYPERBOLA,
        (payload.host_id, UInt64(0), UInt64(0)))

"""Describe the complete polygon suffix for recording-admission rollback."""
recording_rollback_info(payload::PolygonPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_POLYGON,
        (payload.host_id, payload.vertex_ids[1], payload.vertex_ids[2]))

"""Describe ordered circle centers for recording-admission rollback."""
recording_rollback_info(payload::RegionPayload) =
    (OdinJuliaBridge.RECORDING_ACTION_CIRCLE_REGION,
        (payload.host_id, payload.center_ids[1], payload.center_ids[2]))

"""Undo one successful shape reservation if its journal commit is rejected."""
function rollback_recording_job!(
    state_ptr::Ptr{Cvoid}, job::ReplDrawJob)::Nothing
    info = recording_rollback_info(job.payload)
    info === nothing && return nothing
    kind, identities = info
    host, first, second = identities
    OdinJuliaBridge.rollback_recording_shape!(
        state_ptr, kind, host, first, second) ||
        error("native shape rollback failed after recording rejection")
    return nothing
end

"""Commit one supported action to the recording before its live FIFO insertion."""
function admit_recording_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob,
    reservation)
    runtime.recording_open || return nothing
    if job.payload isa TransformPayload &&
       !recording_transform_targets_member(runtime, job.payload)
        @warn "Accepted Terminal transform references geometry created before recording" action=job.kind
        return nothing
    end
    descriptor = recording_action_descriptor(job)
    if descriptor === nothing
        @warn "Accepted Terminal action is not recorded" action=job.kind
        return nothing
    end
    admission = reservation === nothing ?
        prepare_recording_action!(
            runtime, state_ptr, descriptor.kind, descriptor.identity_count,
            descriptor.reference_identity) : reservation
    if admission === nothing
        @warn "Accepted visibility action targets geometry created before recording" action=job.kind
        return nothing
    end
    action = recording_action_for_job(job, admission.sequence)
    outcome = OdinJuliaBridge.commit_recording_action!(
        state_ptr, admission.token, action)
    if outcome != OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED
        _ = OdinJuliaBridge.cancel_recording_action!(state_ptr, admission.token)
        rollback_recording_job!(state_ptr, job)
        error("animation recording commit failed with status $outcome")
    end
    append!(runtime.session.recording_local_ids,
        recording_introduced_identities(job.payload))
    return nothing
end

"""Check all transform identities against the active take's introduction set."""
function recording_transform_targets_member(
    runtime::EuclidReplRuntime, payload::TransformPayload)::Bool
    local_ids = runtime.session.recording_local_ids
    payload.host_id == 0 || payload.host_id in local_ids || return false
    return all(id -> id in local_ids, payload.point_ids)
end

"""Return identities introduced by a successfully recorded construction."""
recording_introduced_identities(payload::ReplDrawPayload) = UInt64[]
recording_introduced_identities(payload::PointPayload) = UInt64[payload.point_id]
recording_introduced_identities(payload::LinePayload) =
    UInt64[payload.host_id, payload.start_id, payload.end_id]
recording_introduced_identities(payload::CirclePayload) = UInt64[payload.host_id]
recording_introduced_identities(payload::CycloidPayload) =
    UInt64[payload.host_id, payload.endpoint_ids...]
recording_introduced_identities(payload::TrochoidPayload) = UInt64[payload.host_id]
recording_introduced_identities(payload::LabelPayload) = UInt64[payload.host_id]
recording_introduced_identities(payload::ParabolaPayload) = UInt64[payload.host_id]
recording_introduced_identities(payload::HyperbolaPayload) = UInt64[payload.host_id]
recording_introduced_identities(payload::PolygonPayload) =
    UInt64[payload.host_id, payload.vertex_ids...]
recording_introduced_identities(payload::RegionPayload) =
    UInt64[payload.host_id, payload.center_ids...]

"""Append without changing earlier work; the next action starts on a later tick."""
function start_job!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, job::ReplDrawJob;
    reservation=nothing, capture_recording::Bool=true)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    capture_recording &&
        admit_recording_job!(runtime, state_ptr, job, reservation)
    if session.active_job === nothing && session.pending_count == 0
        session.active_job = job
        session.awaiting_snapshot = true
    else
        index = mod1(session.pending_head + session.pending_count, ACTION_QUEUE_CAPACITY)
        session.pending[index] = job
        session.pending_count += 1
    end
    return nothing
end

"""Stop animation and clear managed state before a Terminal session closes."""
function reset_session!(runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})
    session = ensure_session!(runtime)
    if runtime.recording_playback_request_id != 0
        OdinJuliaBridge.cancel_recording_playback!(
            state_ptr, runtime.recording_playback_request_id)
        runtime.recording_playback_request_id = 0
    end
    if runtime.recording_generation != 0
        outcome = OdinJuliaBridge.retire_recording!(state_ptr)
        if outcome != OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED &&
           outcome != OdinJuliaBridge.RECORDING_ADMISSION_NOT_RECORDING &&
           outcome != OdinJuliaBridge.RECORDING_ADMISSION_CLOSED
            @warn "Terminal recording retirement was not admitted" status=outcome
        end
    end
    runtime.recording_generation = 0
    runtime.recording_open = false
    empty!(session.recording_local_ids)
    session.active_job === nothing || retire_job_tool!(state_ptr, session.active_job)
    clear_active_job!(runtime, state_ptr, session)
    fill!(session.pending, nothing)
    session.pending_head = 1
    session.pending_count = 0
    session.completed_count = 0
    session.failed = false
    session.awaiting_snapshot = false
    clear_managed_geometry!(state_ptr, session)
    return nothing
end

"""Begin a recording and queue a clear at the current Terminal FIFO boundary."""
function start_recording!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})::Nothing
    session = ensure_session!(runtime)
    require_action_capacity(session)
    runtime.recording_generation == 0 ||
        throw(ArgumentError("a Terminal recording is already active or saving"))
    generation = next_operation_request_id!(runtime.operation_request_ids)
    zero_position = (0f0, 0f0, 0f0)
    clear_action = recording_bridge_action(
        OdinJuliaBridge.RECORDING_ACTION_CLEAR, UInt64(1))
    outcome = OdinJuliaBridge.begin_recording!(
        state_ptr, generation, clear_action)
    outcome == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED ||
        error("Terminal recording start failed with status $outcome")
    runtime.recording_generation = generation
    runtime.recording_open = true
    runtime.recording_save_admitted = false
    runtime.recording_save_completed = false
    runtime.recording_save_succeeded = nothing
    runtime.recording_save_destination = nothing
    empty!(session.recording_local_ids)
    payload = visibility_payload(copy(session.managed_host_ids), false)
    start_job!(runtime, state_ptr,
        ReplDrawJob(:clear, eps(Float32), 0f0, payload);
        capture_recording=false)
    return nothing
end

"""Close recording membership immediately without waiting for queued live work."""
function end_recording!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})::Nothing
    runtime.recording_open ||
        throw(ArgumentError("there is no open Terminal recording"))
    outcome = OdinJuliaBridge.close_recording!(
        state_ptr, runtime.recording_generation)
    outcome == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED ||
        error("Terminal recording close failed with status $outcome")
    runtime.recording_open = false
    return nothing
end

"""Queue a named durable save; completion is reported later by `recording_status`."""
function save_recording!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    name::AbstractString;
    collection=nothing)::Nothing
    runtime.recording_open &&
        throw(ArgumentError("end the Terminal recording before saving it"))
    runtime.recording_generation != 0 ||
        throw(ArgumentError("there is no Terminal recording to save"))
    copied_name = validated_recording_name(name)
    outcome = if collection === nothing
        OdinJuliaBridge.save_recording!(
            state_ptr, runtime.recording_generation, copied_name)
    elseif collection isa AbstractString
        copied_collection = validated_recording_name(String(collection))
        if ncodeunits(copied_collection) == 36
            OdinJuliaBridge.save_recording_collection_uuid!(
                state_ptr, runtime.recording_generation,
                copied_name, copied_collection)
        else
            OdinJuliaBridge.save_recording_collection_name!(
                state_ptr, runtime.recording_generation,
                copied_name, copied_collection)
        end
    else
        throw(ArgumentError("collection destination must be a name or UUID text"))
    end
    outcome == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED ||
        error("Terminal recording save admission failed with status $outcome")
    runtime.recording_save_admitted = true
    runtime.recording_save_completed = false
    runtime.recording_save_succeeded = nothing
    runtime.recording_save_destination = nothing
    return nothing
end

"""Resolve a Collection exact-name occurrence through the worker lane."""
function collection_uuid(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    name::AbstractString; occurrence::Integer=1)::String
    occurrence isa Integer && occurrence > 0 ||
        throw(ArgumentError("collection occurrence must be a positive integer"))
    copied_name = validated_recording_name(name)
    outcome = OdinJuliaBridge.collection_lookup!(
        state_ptr, copied_name, UInt32(occurrence))
    outcome == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED ||
        error("Terminal Collection lookup admission failed with status $outcome")
    runtime.collection_lookup_admitted = true
    runtime.collection_lookup_completed = false
    runtime.collection_lookup_succeeded = nothing
    runtime.collection_lookup_destination = nothing
    for _ in 1:5000
        update_recording_results!(runtime, state_ptr)
        if runtime.collection_lookup_completed
            runtime.collection_lookup_succeeded === true ||
                error("Collection name has no requested exact-name match")
            destination = runtime.collection_lookup_destination
            destination !== nothing ||
                error("Collection lookup completed without a destination UUID")
            return destination
        end
        sleep(0.001)
    end
    error("Collection lookup did not complete")
end

"""Copy and validate an exact recording name for the native byte-oriented API."""
function validated_recording_name(name::AbstractString)::String
    copied_name = String(name)
    isvalid(copied_name) ||
        throw(ArgumentError("recording name must be valid UTF-8"))
    ncodeunits(copied_name) in 1:OdinJuliaBridge.RECORDING_NAME_MAX_BYTES ||
        throw(ArgumentError("recording name must be 1-256 UTF-8 bytes"))
    isempty(strip(copied_name)) &&
        throw(ArgumentError("recording name must not be blank"))
    occursin('\0', copied_name) &&
        throw(ArgumentError("recording name must not contain NUL"))
    return copied_name
end

"""Reject a new play request while the prior native playback is still active."""
function ensure_recording_playback_inactive!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})::Nothing
    if runtime.recording_playback_request_id != 0
        snapshot = OdinJuliaBridge.recording_playback_status(state_ptr)
        if snapshot.status in (
            OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_REQUESTED,
            OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_LOADING,
            OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_READY,
            OdinJuliaBridge.RECORDING_PLAYBACK_STATUS_PLAYING)
            throw(ArgumentError("Terminal recording playback is already active"))
        end
        runtime.recording_playback_request_id = 0
    end
    return nothing
end

"""Queue a saved recording as one native-owned, non-interleaving FIFO segment."""
function play_recording!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    name::AbstractString)::Nothing
    runtime.recording_open &&
        throw(ArgumentError("end the Terminal recording before playback"))
    session = ensure_session!(runtime)
    require_action_capacity(session)
    ensure_recording_playback_inactive!(runtime, state_ptr)
    runtime.session_generation > 0 && runtime.runtime_generation > 0 &&
        runtime.animation_generation > 0 ||
        error("native recording playback has no active generation context")
    copied_name = validated_recording_name(name)
    request_id = next_operation_request_id!(runtime.operation_request_ids)
    outcome = OdinJuliaBridge.request_recording_playback!(
        state_ptr, request_id, runtime.session_generation,
        runtime.runtime_generation, runtime.animation_generation,
        copied_name, copy(session.managed_host_ids))
    outcome == OdinJuliaBridge.RECORDING_ADMISSION_ACCEPTED ||
        error("native recording playback request failed with status $outcome")
    runtime.recording_playback_request_id = request_id
    start_job!(runtime, state_ptr,
        ReplDrawJob(:recording_playback, eps(Float32), 0f0,
            RecordingPlaybackPayload(request_id));
        capture_recording=false)
    return nothing
end

"""Consume joined journal results and retain durable save completion in the session."""
function update_recording_results!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})::Nothing
    while true
        result = OdinJuliaBridge.take_recording_result!(state_ptr)
        result === nothing && break
        if result.kind == UInt8(4)
            runtime.recording_save_completed = true
            runtime.recording_save_succeeded = result.succeeded
            if result.succeeded
                runtime.recording_save_destination =
                    recording_result_destination(result)
            end
        elseif result.kind == UInt8(5)
            runtime.collection_lookup_completed = true
            runtime.collection_lookup_succeeded = result.succeeded
            if result.succeeded
                runtime.collection_lookup_destination =
                    recording_result_destination(result)
            end
        end
    end
    return nothing
end

"""Copy a UUID text from one joined recording worker result."""
function recording_result_destination(result)::Union{Nothing,String}
    length = Int(result.destination_uuid_length)
    length in 36:36 || return nothing
    bytes = UInt8[
        result.destination_uuid[index] for index in 1:length
    ]
    return String(bytes)
end

"""Return a nonblocking status snapshot after consuming joined journal results."""
function recording_status(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})
    update_recording_results!(runtime, state_ptr)
    snapshot = OdinJuliaBridge.recording_status(state_ptr)
    return (
        recording=snapshot.recording,
        closed=snapshot.closed,
        journal_failed=snapshot.failed,
        journal_retiring=snapshot.retiring,
        pending_requests=Int(snapshot.request_count),
        pending_results=Int(snapshot.result_count),
        worker_active=snapshot.request_active,
        live_failed=runtime.session.failed,
        save_admitted=runtime.recording_save_admitted,
        save_completed=runtime.recording_save_completed,
        save_succeeded=runtime.recording_save_succeeded,
        save_destination=runtime.recording_save_destination,
        collection_lookup_admitted=runtime.collection_lookup_admitted,
        collection_lookup_completed=runtime.collection_lookup_completed,
        collection_lookup_succeeded=runtime.collection_lookup_succeeded,
        collection_lookup_destination=runtime.collection_lookup_destination,
        playback_request_id=runtime.recording_playback_request_id,
        playback=runtime.recording_playback_request_id == 0 ? nothing :
            OdinJuliaBridge.recording_playback_status(state_ptr),)
end

"""Queue an explicit nonblocking delay in the Terminal FIFO."""
function wait!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    duration::Real)::Nothing
    wait_duration = validated_duration(duration)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    start_job!(runtime, state_ptr,
        ReplDrawJob(:wait, wait_duration, 0f0, WaitPayload()))
    return nothing
end

"""
Queue hiding hosts currently managed by this Terminal session.

Hosts remain managed, so `show!` can reveal them later in the same session.
Returns `true` when admitted. Large clears use the native 256-command tick capacity.
"""
function clear!(
    host_runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})

    session = ensure_session!(host_runtime)
    require_action_capacity(session)
    payload = visibility_payload(copy(session.managed_host_ids), false)
    start_job!(host_runtime, state_ptr, ReplDrawJob(:clear, eps(Float32), 0f0, payload))
    return true
end

"""Queue one visibility change for a valid managed host."""
function _set_bridge_visibility(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, id::UInt64, visible::Bool)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    id in session.managed_host_ids ||
        throw(ArgumentError("visibility changes require a Terminal-managed geometry host"))
    queued_construction_target(session, id) || validated_target(state_ptr, id)
    payload = visibility_payload(UInt64[id], visible)
    kind = visible ? :show : :hide
    start_job!(runtime, state_ptr, ReplDrawJob(kind, eps(Float32), 0f0, payload))
    return nothing
end

"""Hide a Terminal-managed geometry target by its packed host identity."""
function hide!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    index::Integer)

    _ = host_runtime
    _set_bridge_visibility(host_runtime, state_ptr, UInt64(index), false)
    return nothing
end

"""Hide a standalone entity returned by `point!` using its packed index."""
function hide!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point::OdinJuliaBridge.BridgeShapeEntityResult)

    _ = host_runtime
    _set_bridge_visibility(host_runtime, state_ptr, point.index, false)
    return nothing
end

"""Hide a point-view target by its packed host identity."""
function hide!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    view::OdinJuliaBridge.BridgePointView)

    _ = host_runtime
    _set_bridge_visibility(host_runtime, state_ptr, view.index, false)
    return nothing
end

"""Hide a line target by its managed host identity."""
function hide!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    shape::OdinJuliaBridge.BridgeShapeLine)

    _ = host_runtime
    _set_bridge_visibility(host_runtime, state_ptr, shape.host_id, false)
    return nothing
end

"""Hide a circle target by its managed host identity."""
function hide!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    shape::OdinJuliaBridge.BridgeShapeCircle)

    _ = host_runtime
    _set_bridge_visibility(host_runtime, state_ptr, shape.host_id, false)
    return nothing
end

"""Hide any newly supported typed shape result by its single host identity."""
function hide!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    shape::Union{
        OdinJuliaBridge.BridgeShapeCircleRegion,
        OdinJuliaBridge.BridgeShapeTrochoidResult,
        OdinJuliaBridge.BridgeShapeCycloidResult,
        OdinJuliaBridge.BridgeShapeConicResult,
        OdinJuliaBridge.BridgeShapeTriangle,
        OdinJuliaBridge.BridgeShapeSquare,
        OdinJuliaBridge.BridgeShapePentagon})
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("hide! requires a successful typed shape result"))
    _set_bridge_visibility(runtime, state_ptr, shape.host_id, false)
    return nothing
end

"""Show a Terminal-managed geometry target by its packed host identity."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, index::Integer)
    _set_bridge_visibility(runtime, state_ptr, UInt64(index), true)
    return nothing
end

"""Show a standalone entity returned by `point!` using its packed index."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    point::OdinJuliaBridge.BridgeShapeEntityResult)
    _set_bridge_visibility(runtime, state_ptr, point.index, true)
    return nothing
end

"""Show a point-view target by its packed host identity."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    view::OdinJuliaBridge.BridgePointView)
    _set_bridge_visibility(runtime, state_ptr, view.index, true)
    return nothing
end

"""Show a line target by its managed host identity."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    shape::OdinJuliaBridge.BridgeShapeLine)
    _set_bridge_visibility(runtime, state_ptr, shape.host_id, true)
    return nothing
end

"""Show a circle target by its managed host identity."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    shape::OdinJuliaBridge.BridgeShapeCircle)
    _set_bridge_visibility(runtime, state_ptr, shape.host_id, true)
    return nothing
end

"""Show any newly supported typed shape result by its single host identity."""
function show!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    shape::Union{
        OdinJuliaBridge.BridgeShapeCircleRegion,
        OdinJuliaBridge.BridgeShapeTrochoidResult,
        OdinJuliaBridge.BridgeShapeCycloidResult,
        OdinJuliaBridge.BridgeShapeConicResult,
        OdinJuliaBridge.BridgeShapeTriangle,
        OdinJuliaBridge.BridgeShapeSquare,
        OdinJuliaBridge.BridgeShapePentagon})
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("show! requires a successful typed shape result"))
    _set_bridge_visibility(runtime, state_ptr, shape.host_id, true)
    return nothing
end

"""Inspect FIFO progress; migrated constructors drain only after native commit."""
function status(
    host_runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid})

    _ = state_ptr
    session = ensure_session!(host_runtime)
    job = session.active_job

    if job === nothing
        return ReplStatus(
            false,
            nothing,
            nothing,
            nothing,
            nothing,
            length(session.managed_host_ids),
            session.pending_count, session.completed_count, session.failed,
            session.pending_count == 0 && !session.failed)
    end

    return ReplStatus(
        true,
        job.kind,
        job.native_submitted ? job.native_elapsed : job.elapsed,
        job.duration,
        nothing,
        length(session.managed_host_ids),
        session.pending_count, session.completed_count, session.failed, false)
end

"""
Draw a point with pen animation and return a `BridgeShapeEntityResult` handle.

Append to the bounded FIFO without interrupting earlier actions. The reserved
host remains hidden until activation; duration includes descent, drawing, and ascent.
Pass the returned handle to `hide!` to hide the completed point.

Keywords:
- `color=:steelblue`
- `brush=5f0`
- `duration=DEFAULT_POINT_DURATION` (full tool sequence)
"""
function point!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    pos::AbstractVector{<:Real};
    color=DEFAULT_COLOR, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_POINT_DURATION)
    pos3 = vec3("pos", pos)
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)

    color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(host_runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        host_runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_POINT,
        Int32(1))
    point = try
        OdinJuliaBridge.create_new_point(state_ptr, pos3, color, brush_value)
    catch exception
        cancel_recording_reservation!(state_ptr, reservation)
        @debug "Terminal point reservation was cancelled after construction threw" exception
        rethrow()
    end
    if point.status != OdinJuliaBridge.BRIDGE_STATUS_OK
        cancel_recording_reservation!(state_ptr, reservation)
    end
    point.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("Terminal point reservation failed with status $(point.status)")
    payload = PointPayload(point.index, pos3, color, brush_value)
    job = ReplDrawJob(:point, draw_duration, Float32(0f0), payload)

    start_job!(host_runtime, state_ptr, job; reservation)
    track_managed_host!(session, point.index)
    return point
end

"""
Draw a line with pen animation and return a `BridgeShapeLine` handle.

Append to the bounded FIFO; the hidden host starts with both endpoints at
`start_pos` so its first visible frame interpolates from an undrawn line.
Keywords:
- `color=:steelblue`
- `brush=5f0`
- `duration=DEFAULT_LINE_DURATION` (full tool sequence)
"""
function line!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    start_pos::AbstractVector{<:Real}, end_pos::AbstractVector{<:Real};
    color=DEFAULT_COLOR, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_LINE_DURATION)
    start_pos3 = vec3("start_pos", start_pos)
    end_pos3 = vec3("end_pos", end_pos)
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)

    color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(host_runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        host_runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_LINE,
        Int32(3))
    line_shape = try
        OdinJuliaBridge.create_new_line(
            state_ptr, start_pos3, start_pos3, color, brush_value)
    catch exception
        cancel_recording_reservation!(state_ptr, reservation)
        @debug "Terminal line reservation was cancelled after construction threw" exception
        rethrow()
    end
    if line_shape.status != OdinJuliaBridge.BRIDGE_STATUS_OK
        cancel_recording_reservation!(state_ptr, reservation)
    end
    line_shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("Terminal line reservation failed with status $(line_shape.status)")

    payload = LinePayload(
        line_shape.host_id,
        line_shape.joint1_id,
        line_shape.joint2_id,
        start_pos3,
        end_pos3,
        color,
        brush_value)

    job = ReplDrawJob(:line, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job; reservation)
    track_managed_host!(session, line_shape.host_id)
    return line_shape
end

"""Reserve the undrawn native circle or filled-circle host for a Terminal job."""
function create_terminal_circle!(
    state_ptr::Ptr{Cvoid}, center::Vector{Float32}, radius::Float32,
    start_theta::Float32, filled::Bool,
    color::OdinJuliaBridge.BridgeColor, brush::Float32)
    if filled
        return OdinJuliaBridge.create_new_filledcircle(
            state_ptr, center, radius, start_theta, 0f0, color, brush)
    end
    return OdinJuliaBridge.create_new_circle(
        state_ptr, center, radius, start_theta, 0f0, color, brush)
end

"""
Draw a circle, arc, or sector with compass animation and return a circle handle.

Append to the bounded FIFO; the reserved host is hidden with an empty sweep until
its action draws, so interpolation starts from undrawn geometry.
Keywords:
- `start_theta=0f0`
- `sweep_theta=2pi`
- `filled=false`
- `color=:steelblue`
- `brush=5f0`
- `duration=DEFAULT_CIRCLE_DURATION` (full tool sequence)

Positive sweeps increase theta and negative sweeps decrease theta. Full turns are
represented explicitly by positive or negative `2pi` sweeps.
"""
function circle!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid}, center::AbstractVector{<:Real}, radius::Real;
    start_theta::Real=0f0, sweep_theta::Real=TWO_PI_F32, filled::Bool=false,
    color=DEFAULT_COLOR, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_CIRCLE_DURATION)
    center3 = vec3("center", center)
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)
    start_theta_valid = validated_start_theta(start_theta)
    sweep_theta_valid = validated_start_theta(sweep_theta)
    radius_valid = validated_radius(radius)

    start_pos = point_on_circle(center3, radius_valid, start_theta_valid)

    color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(host_runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        host_runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_CIRCLE,
        Int32(1))
    shape = try
        create_terminal_circle!(
            state_ptr, center3, radius_valid, start_theta_valid,
            filled, color, brush_value)
    catch exception
        cancel_recording_reservation!(state_ptr, reservation)
        @debug "Terminal circle reservation was cancelled after construction threw" exception
        rethrow()
    end

    if shape.status != OdinJuliaBridge.BRIDGE_STATUS_OK
        cancel_recording_reservation!(state_ptr, reservation)
    end
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("Terminal circle reservation failed with status $(shape.status)")
    payload = CirclePayload(filled, shape.host_id, center3, start_pos,
        radius_valid, start_theta_valid, sweep_theta_valid,
        color, brush_value)

    job = ReplDrawJob(:circle, draw_duration, Float32(0.0), payload)
    start_job!(host_runtime, state_ptr, job; reservation)
    track_managed_host!(session, shape.host_id)
    return shape
end

"""Require a successful native constructor result before admitting its action."""
function checked_constructor_result(result, family::AbstractString)
    result.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        error("Terminal $(family) reservation failed with status $(result.status)")
    return result
end

"""Copy a label's plain text after enforcing the native UTF-8 source limit."""
function validated_label_source(text::AbstractString)::String
    source = String(text)
    ncodeunits(source) <= 256 ||
        throw(ArgumentError("label text must not exceed 256 UTF-8 bytes"))
    occursin('\0', source) && throw(ArgumentError("label text must not contain NUL"))
    return source
end

"""
Reveal a bounded plain-text label and return its typed entity result.

The UTF-8 source may contain at most 256 bytes. The queued reveal begins only
when this action reaches the FIFO head.
"""
function label!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, text::AbstractString,
    position::AbstractVector{<:Real}; color=:plum1, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_LABEL_DURATION)
    source = validated_label_source(text)
    position3 = vec3("position", position)
    brush_value = validated_brush(brush)
    reveal_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_LABEL, Int32(1))
    label = try
        checked_constructor_result(OdinJuliaBridge.create_new_label(
            state_ptr, source, position3, shape_color, brush_value), "label")
    catch error
        cancel_recording_reservation!(state_ptr, reservation)
        rethrow(error)
    end
    start_job!(runtime, state_ptr, ReplDrawJob(:label, reveal_duration, 0f0,
        LabelPayload(label.index, source, position3, shape_color, brush_value,
            reveal_duration)); reservation)
    track_managed_host!(session, label.index)
    return label
end

"""Return a successful polygon result's vertex identities in construction order."""
function polygon_vertex_ids(shape::OdinJuliaBridge.BridgeShapeTriangle)
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("polygon result is not successful"))
    return UInt64[shape.joint1_id, shape.joint2_id, shape.joint3_id]
end

"""Return a successful quadrilateral's vertex identities in construction order."""
function polygon_vertex_ids(shape::OdinJuliaBridge.BridgeShapeSquare)
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("polygon result is not successful"))
    return UInt64[shape.joint1_id, shape.joint2_id, shape.joint3_id, shape.joint4_id]
end

"""Return a successful pentagon's vertex identities in construction order."""
function polygon_vertex_ids(shape::OdinJuliaBridge.BridgeShapePentagon)
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("polygon result is not successful"))
    return UInt64[shape.joint1_id, shape.joint2_id, shape.joint3_id, shape.joint4_id,
        shape.joint5_id]
end

"""Return a successful line result's ordered endpoint identities."""
function line_endpoint_ids(shape::OdinJuliaBridge.BridgeShapeLine)
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("line result is not successful"))
    return (shape.joint1_id, shape.joint2_id)
end

"""Return a successful lens/lune result's ordered defining-center identities."""
function circle_region_center_ids(shape::OdinJuliaBridge.BridgeShapeCircleRegion)
    shape.status == OdinJuliaBridge.BRIDGE_STATUS_OK ||
        throw(ArgumentError("circle-region result is not successful"))
    return (shape.first_center_id, shape.second_center_id)
end

"""Queue a polygon's ordered pen path and filled-region reveal."""
function queue_polygon!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, vertices, color,
    duration::Real, kind::Symbol, constructor)
    points = validated_polygon_vertices(vertices)
    draw_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_POLYGON,
        Int32(length(points) + 1))
    shape = try
        checked_constructor_result(constructor(points, shape_color), String(kind))
    catch error
        cancel_recording_reservation!(state_ptr, reservation)
        @warn "Polygon recording construction failed; reservation cancelled" exception=(error, catch_backtrace())
        rethrow()
    end
    ids = polygon_vertex_ids(shape)
    payload = PolygonPayload(shape.host_id, ids, points, shape_color)
    start_job!(runtime, state_ptr, ReplDrawJob(:polygon, draw_duration, 0f0, payload);
        reservation)
    track_managed_host!(session, shape.host_id)
    return shape
end

"""Construct and animate an ordered, filled triangle."""
function triangle!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first::AbstractVector{<:Real}, second::AbstractVector{<:Real},
    third::AbstractVector{<:Real}; color=DEFAULT_COLOR,
    duration::Real=DEFAULT_POLYGON_DURATION)
    vertices = (first, second, third)
    queue_polygon!(runtime, state_ptr, vertices, color, duration, :triangle,
        (points, shape_color) -> OdinJuliaBridge.create_new_triangle(
            state_ptr, points..., shape_color))
end

"""Construct and animate an ordered, filled square."""
function square!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first::AbstractVector{<:Real}, second::AbstractVector{<:Real},
    third::AbstractVector{<:Real}, fourth::AbstractVector{<:Real};
    color=DEFAULT_COLOR, duration::Real=DEFAULT_POLYGON_DURATION)
    vertices = (first, second, third, fourth)
    queue_polygon!(runtime, state_ptr, vertices, color, duration, :square,
        (points, shape_color) -> OdinJuliaBridge.create_new_square(
            state_ptr, points..., shape_color))
end

"""Construct and animate an ordered, filled pentagon."""
function pentagon!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first::AbstractVector{<:Real}, second::AbstractVector{<:Real},
    third::AbstractVector{<:Real}, fourth::AbstractVector{<:Real},
    fifth::AbstractVector{<:Real}; color=DEFAULT_COLOR,
    duration::Real=DEFAULT_POLYGON_DURATION)
    vertices = (first, second, third, fourth, fifth)
    queue_polygon!(runtime, state_ptr, vertices, color, duration, :pentagon,
        (points, shape_color) -> OdinJuliaBridge.create_new_pentagon(
            state_ptr, points..., shape_color))
end

"""Queue a native filled-region reveal and track its one host."""
function queue_circle_region!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, first_center,
    first_radius::Real, second_center, second_radius::Real,
    kind::Symbol, constructor;
    color=DEFAULT_COLOR, duration::Real=DEFAULT_REGION_DURATION)
    kind in (:lens, :lune) ||
        throw(ArgumentError("circle-region kind must be :lens or :lune"))
    first, second = validated_circle_region(
        first_center, first_radius, second_center, second_radius)
    reveal_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_CIRCLE_REGION, Int32(3))
    region = try
        checked_constructor_result(constructor(
            state_ptr, first.center, first.radius, second.center, second.radius;
            color=shape_color), String(kind))
    catch error
        cancel_recording_reservation!(state_ptr, reservation)
        @warn "Circle-region recording construction failed; reservation cancelled" exception=(error, catch_backtrace())
        rethrow()
    end
    start_job!(runtime, state_ptr, ReplDrawJob(:region, reveal_duration, 0f0,
        RegionPayload(region.host_id,
            (region.first_center_id, region.second_center_id),
            first.center, second.center, first.radius, second.radius,
            kind, reveal_duration, shape_color)); reservation)
    track_managed_host!(session, region.host_id)
    return region
end

"""Construct the filled intersection of two overlapping circles."""
function lens!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first_center::AbstractVector{<:Real}, first_radius::Real,
    second_center::AbstractVector{<:Real}, second_radius::Real;
    color=DEFAULT_COLOR, duration::Real=DEFAULT_REGION_DURATION)
    queue_circle_region!(runtime, state_ptr, first_center, first_radius,
        second_center, second_radius, :lens,
        OdinJuliaBridge.create_new_lens; color, duration)
end

"""Construct the directional difference of the first circle minus the second."""
function lune!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first_center::AbstractVector{<:Real}, first_radius::Real,
    second_center::AbstractVector{<:Real}, second_radius::Real;
    color=DEFAULT_COLOR, duration::Real=DEFAULT_REGION_DURATION)
    queue_circle_region!(runtime, state_ptr, first_center, first_radius,
        second_center, second_radius, :lune,
        OdinJuliaBridge.create_new_lune; color, duration)
end

"""
Construct a finite literal-rail Cycloid and animate its guide and compass.

The rolling distance may not exceed the rail length. `draw_parameter` selects
the final animated frontier within the directed parameter domain. The hidden
reservation starts at `parameter_start` so interpolation begins undrawn.
"""
function cycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    first::AbstractVector{<:Real}, second::AbstractVector{<:Real};
    rolling_radius::Real, tracer_distance::Real=rolling_radius,
    tracer_phase::Real=0f0, parameter_start::Real=0f0,
    parameter_finish::Real=4f0 * Float32(pi),
    draw_parameter::Real=parameter_finish, color=DEFAULT_COLOR,
    brush::Real=DEFAULT_BRUSH, duration::Real=DEFAULT_CURVE_DURATION)
    first3 = vec3("first", first)
    second3 = vec3("second", second)
    first3[3] == second3[3] ||
        throw(ArgumentError("Cycloid rail endpoints must share one z coordinate"))
    rail_length = hypot(Float64(second3[1] - first3[1]),
        Float64(second3[2] - first3[2]))
    rail_length > 0 || throw(ArgumentError("Cycloid rail must have nonzero XY length"))
    radius = validated_positive_parameter("rolling_radius", rolling_radius)
    distance = validated_nonnegative_parameter("tracer_distance", tracer_distance)
    phase = validated_angle_theta(tracer_phase)
    start, finish, frontier = validated_curve_domain(
        parameter_start, parameter_finish, draw_parameter)
    Float64(radius) * abs(Float64(finish - start)) <= rail_length ||
        throw(ArgumentError("Cycloid rolling travel must fit within its rail"))
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_CYCLOID, Int32(3))
    result = create_reserved_cycloid!(
        state_ptr, first3, second3; rolling_radius=radius,
        tracer_distance=distance, tracer_phase=phase,
        parameter_start=start, parameter_finish=finish,
        color=shape_color, brush_size=brush_value, reservation)
    payload = CycloidPayload(result.host_id, (result.first_id, result.second_id),
        first3, second3, radius, distance, phase, start, finish, frontier,
        shape_color, brush_value)
    finish_recorded_curve!(
        runtime, state_ptr, session, reservation; status=result.status,
        host_id=result.host_id, duration=draw_duration, kind=:cycloid, payload)
    return result
end

"""Create a cycloid after admission and cancel that reservation on exceptions."""
function create_reserved_cycloid!(
    state_ptr::Ptr{Cvoid}, first3::Vector{Float32}, second3::Vector{Float32};
    rolling_radius::Float32, tracer_distance::Float32, tracer_phase::Float32,
    parameter_start::Float32, parameter_finish::Float32, color,
    brush_size::Float32, reservation)
    try
        return OdinJuliaBridge.create_new_cycloid(
            state_ptr, first3, second3; rolling_radius, tracer_distance,
            tracer_phase, parameter_start, parameter_finish,
            draw_parameter=parameter_start, color, brush_size)
    catch exception
        cancel_recording_reservation!(state_ptr, reservation)
        @debug "Terminal cycloid reservation was cancelled after construction threw" exception
        rethrow()
    end
end

"""Construct an ordinary Cycloid whose tracer lies on the rolling circle."""
function ordinary_cycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, first, second,
    radius::Real; kwargs...)
    rolling = validated_positive_parameter("radius", radius)
    cycloid!(runtime, state_ptr, first, second;
        rolling_radius=rolling, tracer_distance=rolling, kwargs...)
end

"""Construct a curtate Cycloid with its tracer strictly inside the rolling circle."""
function curtate_cycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, first, second,
    radius::Real, tracer_distance::Real; kwargs...)
    rolling = validated_positive_parameter("radius", radius)
    distance = validated_nonnegative_parameter("tracer_distance", tracer_distance)
    distance < rolling ||
        throw(ArgumentError("curtate Cycloid requires tracer_distance < radius"))
    cycloid!(runtime, state_ptr, first, second;
        rolling_radius=rolling, tracer_distance=distance, kwargs...)
end

"""Construct a prolate Cycloid with its tracer outside the rolling circle."""
function prolate_cycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, first, second,
    radius::Real, tracer_distance::Real; kwargs...)
    rolling = validated_positive_parameter("radius", radius)
    distance = validated_positive_parameter("tracer_distance", tracer_distance)
    distance > rolling ||
        throw(ArgumentError("prolate Cycloid requires tracer_distance > radius"))
    cycloid!(runtime, state_ptr, first, second;
        rolling_radius=rolling, tracer_distance=distance, kwargs...)
end

"""
Construct and animate an analytic external or internal trochoid.

Use `mode=:external` or `:internal`; the returned typed result contains the
single curve host. All finite frontier and geometry parameters are validated
before reserving native identities. The hidden reservation starts at
`parameter_start`; `draw_parameter` remains the final animated frontier.
"""
function trochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center::AbstractVector{<:Real}; mode::Symbol=:external,
    fixed_radius::Real, rolling_radius::Real, tracer_distance::Real,
    tracer_phase::Real=0f0, rotation::Real=0f0,
    parameter_start::Real=0f0, parameter_finish::Real=2f0 * Float32(pi),
    draw_parameter::Real=parameter_finish, color=DEFAULT_COLOR,
    brush::Real=DEFAULT_BRUSH, duration::Real=DEFAULT_CURVE_DURATION)
    center3 = vec3("center", center)
    mode_value = validated_trochoid_mode(mode)
    fixed = validated_positive_parameter("fixed_radius", fixed_radius)
    rolling = validated_positive_parameter("rolling_radius", rolling_radius)
    if mode_value == OdinJuliaBridge.TROCHOID_INTERNAL && fixed <= rolling
        throw(ArgumentError("internal trochoid requires fixed_radius > rolling_radius"))
    end
    distance = validated_nonnegative_parameter("tracer_distance", tracer_distance)
    phase = validated_angle_theta(tracer_phase)
    rotation_value = validated_angle_theta(rotation)
    start, finish, frontier = validated_curve_domain(
        parameter_start, parameter_finish, draw_parameter)
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_TROCHOID, Int32(1))
    result = create_reserved_trochoid!(
        state_ptr, center3; mode=mode_value, fixed_radius=fixed,
        rolling_radius=rolling, tracer_distance=distance,
        tracer_phase=phase, rotation=rotation_value,
        parameter_start=start, parameter_finish=finish,
        color=shape_color, brush_size=brush_value, reservation)
    payload = TrochoidPayload(result.host_id, center3, mode_value, fixed,
        rolling, distance, phase, rotation_value, start, finish, frontier,
        shape_color, brush_value)
    finish_recorded_curve!(
        runtime, state_ptr, session, reservation; status=result.status,
        host_id=result.host_id, duration=draw_duration, kind=:trochoid, payload)
    return result
end

"""Create a trochoid after admission and cancel that reservation on exceptions."""
function create_reserved_trochoid!(
    state_ptr::Ptr{Cvoid}, center3::Vector{Float32};
    mode::Int32, fixed_radius::Float32, rolling_radius::Float32,
    tracer_distance::Float32, tracer_phase::Float32, rotation::Float32,
    parameter_start::Float32, parameter_finish::Float32, color,
    brush_size::Float32, reservation)
    try
        return OdinJuliaBridge.create_new_trochoid(
            state_ptr, center3; mode, fixed_radius, rolling_radius,
            tracer_distance, tracer_phase, rotation, parameter_start,
            parameter_finish, draw_parameter=parameter_start, color, brush_size)
    catch exception
        cancel_recording_reservation!(state_ptr, reservation)
        @debug "Terminal trochoid reservation was cancelled after construction threw" exception
        rethrow()
    end
end

"""Publish a successfully constructed curve into the Terminal FIFO."""
function finish_recorded_curve!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    session::ReplDrawSession, reservation; status::Int32,
    host_id::UInt64, duration::Float32, kind::Symbol,
    payload::ReplDrawPayload)
    if status != OdinJuliaBridge.BRIDGE_STATUS_OK
        cancel_recording_reservation!(state_ptr, reservation)
        error("Terminal $(kind) reservation failed with status $status")
    end
    start_job!(runtime, state_ptr,
        ReplDrawJob(kind, duration, 0f0, payload); reservation)
    track_managed_host!(session, host_id)
    return nothing
end

"""Construct an ellipse using the internal rolling-circle representation."""
function ellipse!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    a::Real, b::Real; draw_parameter::Real=2f0 * Float32(pi), kwargs...)
    semimajor = validated_positive_parameter("a", a)
    semiminor = validated_positive_parameter("b", b)
    semimajor >= semiminor ||
        throw(ArgumentError("ellipse semiaxes require a >= b"))
    trochoid!(runtime, state_ptr, center; mode=:internal,
        fixed_radius=semimajor + semiminor,
        rolling_radius=(semimajor + semiminor) / 2f0,
        tracer_distance=(semimajor - semiminor) / 2f0,
        draw_parameter, kwargs...)
end

"""Construct an equal-radius external trochoid cardioid."""
function cardioid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    radius::Real; draw_parameter::Real=2f0 * Float32(pi), kwargs...)
    value = validated_positive_parameter("radius", radius)
    trochoid!(runtime, state_ptr, center; mode=:external,
        fixed_radius=value, rolling_radius=value, tracer_distance=value,
        draw_parameter, kwargs...)
end

"""Construct an equal-radius external trochoid limacon."""
function limacon!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    radius::Real, tracer_distance::Real;
    draw_parameter::Real=2f0 * Float32(pi), kwargs...)
    value = validated_positive_parameter("radius", radius)
    distance = validated_nonnegative_parameter("tracer_distance", tracer_distance)
    trochoid!(runtime, state_ptr, center; mode=:external,
        fixed_radius=value, rolling_radius=value, tracer_distance=distance,
        draw_parameter, kwargs...)
end

"""Construct a limacon with the fixed convex tracer ratio of 0.4."""
function convex_limacon!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    radius::Real; kwargs...)
    value = validated_positive_parameter("radius", radius)
    limacon!(runtime, state_ptr, center, value, 0.4f0 * value; kwargs...)
end

"""Construct a limacon with the fixed dimpled tracer ratio of 0.75."""
function dimpled_limacon!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    radius::Real; kwargs...)
    value = validated_positive_parameter("radius", radius)
    limacon!(runtime, state_ptr, center, value, 0.75f0 * value; kwargs...)
end

"""Construct a rational-ratio roulette with its minimal closure interval."""
function rational_trochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    mode::Symbol, fixed_radius::Real, k::Rational, tracer_distance::Real;
    parameter_start::Real=0f0,
    parameter_finish::Union{Nothing,Real}=nothing,
    draw_parameter::Union{Nothing,Real}=nothing, tracer_phase::Real=0f0,
    rotation::Real=0f0, color=DEFAULT_COLOR, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_CURVE_DURATION)
    k > 0 || throw(ArgumentError("trochoid ratio k must be positive"))
    mode === :internal && k <= 1 &&
        throw(ArgumentError("internal trochoid ratio k must be greater than one"))
    radius = validated_positive_parameter("fixed_radius", fixed_radius)
    start = validated_angle_theta(parameter_start)
    period = 2f0 * Float32(pi) * Float32(denominator(k))
    isfinite(period) || throw(ArgumentError("trochoid closure period must be finite"))
    finish = parameter_finish === nothing ? start + period :
        validated_angle_theta(parameter_finish)
    frontier = draw_parameter === nothing ? finish :
        validated_angle_theta(draw_parameter)
    trochoid!(runtime, state_ptr, center; mode, fixed_radius=radius,
        rolling_radius=radius / Float32(k), tracer_distance, tracer_phase,
        rotation, parameter_start=start, parameter_finish=finish,
        draw_parameter=frontier, color, brush, duration)
end

"""Construct a closed external trochoid with exact rational radius ratio."""
function epitrochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational, tracer_distance::Real; kwargs...)
    rational_trochoid!(runtime, state_ptr, center, :external,
        fixed_radius, k, tracer_distance; kwargs...)
end

"""Construct a closed internal trochoid with exact rational radius ratio."""
function hypotrochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational, tracer_distance::Real; kwargs...)
    rational_trochoid!(runtime, state_ptr, center, :internal,
        fixed_radius, k, tracer_distance; kwargs...)
end

"""Construct a closed hypocycloid whose tracer lies on the rolling circle."""
function hypocycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, k::Rational; kwargs...)
    k > 1 || throw(ArgumentError("hypocycloid ratio k must be greater than one"))
    radius = validated_positive_parameter("fixed_radius", fixed_radius)
    tracer = radius / Float32(k)
    rational_trochoid!(runtime, state_ptr, center, :internal,
        radius, k, tracer; kwargs...)
end

"""Construct the three-cusped deltoid hypocycloid."""
function deltoid!(runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center, fixed_radius::Real; kwargs...)
    hypocycloid!(runtime, state_ptr, center, fixed_radius, 3 // 1; kwargs...)
end

"""Construct the four-cusped astroid hypocycloid."""
function astroid!(runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center, fixed_radius::Real; kwargs...)
    hypocycloid!(runtime, state_ptr, center, fixed_radius, 4 // 1; kwargs...)
end

"""Construct the five-cusped hypocycloid."""
function five_hypocycloid!(runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center, fixed_radius::Real; kwargs...)
    hypocycloid!(runtime, state_ptr, center, fixed_radius, 5 // 1; kwargs...)
end

"""Construct the eleven-halves-ratio hypocycloid."""
function eleven_half_hypocycloid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center, fixed_radius::Real; kwargs...)
    hypocycloid!(runtime, state_ptr, center, fixed_radius, 11 // 2; kwargs...)
end

"""Construct the two-cusped external nephroid."""
function nephroid!(runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center, fixed_radius::Real; kwargs...)
    radius = validated_positive_parameter("fixed_radius", fixed_radius)
    rational_trochoid!(runtime, state_ptr, center, :external,
        radius, 2 // 1, radius / 2f0; kwargs...)
end

"""Construct the external three-dimple epicycloid family."""
function three_dimple_epitrochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real, tracer_distance::Real; kwargs...)
    rational_trochoid!(runtime, state_ptr, center, :external,
        fixed_radius, 3 // 1, tracer_distance; kwargs...)
end

"""Construct the five-point hypotrochoid with the authored tracer distance."""
function five_point_hypotrochoid!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid}, center,
    fixed_radius::Real; kwargs...)
    rational_trochoid!(runtime, state_ptr, center, :internal,
        fixed_radius, 5 // 3, fixed_radius; kwargs...)
end

"""Construct a finite open parabola and animate its integrated instrument."""
function parabola!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    vertex::AbstractVector{<:Real}; focal_distance::Real,
    rotation::Real=0f0, parameter_start::Real=-1f0,
    parameter_finish::Real=1f0, draw_parameter::Real=parameter_finish,
    color=DEFAULT_COLOR, brush::Real=DEFAULT_BRUSH,
    duration::Real=DEFAULT_CURVE_DURATION)
    vertex3 = vec3("vertex", vertex)
    focal = validated_positive_parameter("focal_distance", focal_distance)
    rotation_value = validated_angle_theta(rotation)
    start, finish, frontier = validated_curve_domain(
        parameter_start, parameter_finish, draw_parameter)
    extent = max(abs(Float64(start)), abs(Float64(finish)))
    link_length = Float32(1.02 * Float64(focal) * sqrt(1 + extent^2))
    isfinite(link_length) && link_length > 0f0 ||
        throw(ArgumentError("parabola link length is not finite"))
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_PARABOLA, Int32(1))
    result = try
        checked_constructor_result(OdinJuliaBridge.create_new_parabola(
            state_ptr, vertex3; focal_distance=focal, rotation=rotation_value,
            parameter_start=start, parameter_finish=finish,
            draw_parameter=start, color=shape_color, brush_size=brush_value),
            "parabola")
    catch error
        cancel_recording_reservation!(state_ptr, reservation)
        rethrow(error)
    end
    payload = ParabolaPayload(result.host_id, vertex3, focal, rotation_value,
        start, finish, frontier, link_length, shape_color, brush_value)
    start_job!(runtime, state_ptr,
        ReplDrawJob(:parabola, draw_duration, 0f0, payload); reservation)
    track_managed_host!(session, result.host_id)
    return result
end

"""Construct a one-host hyperbola with immutable branch selection."""
function hyperbola!(
    runtime::EuclidReplRuntime, state_ptr::Ptr{Cvoid},
    center::AbstractVector{<:Real}; semimajor::Real, semiminor::Real,
    branches::Symbol=:both, rotation::Real=0f0,
    parameter_start::Real=-1f0, parameter_finish::Real=1f0,
    draw_parameter::Real=parameter_finish,
    rail_half_length::Union{Nothing,Real}=nothing, color=DEFAULT_COLOR,
    brush::Real=DEFAULT_BRUSH, duration::Real=DEFAULT_CURVE_DURATION)
    center3 = vec3("center", center)
    major = validated_positive_parameter("semimajor", semimajor)
    minor = validated_positive_parameter("semiminor", semiminor)
    rotation_value = validated_angle_theta(rotation)
    start, finish, frontier = validated_curve_domain(
        parameter_start, parameter_finish, draw_parameter)
    rail = validated_hyperbola_rail(major, minor, start, finish, rail_half_length)
    OdinJuliaBridge.hyperbola_branches(branches)
    brush_value = validated_brush(brush)
    draw_duration = validated_duration(duration)
    shape_color = OdinJuliaBridge._shape_color(color)
    session = ensure_session!(runtime)
    require_action_capacity(session)
    reservation = prepare_recording_action!(
        runtime, state_ptr, OdinJuliaBridge.RECORDING_ACTION_HYPERBOLA, Int32(1))
    result = try
        checked_constructor_result(OdinJuliaBridge.create_new_hyperbola(
            state_ptr, center3; semimajor=major, semiminor=minor,
            rotation=rotation_value, parameter_start=start,
            parameter_finish=finish, draw_parameter=start,
            color=shape_color, brush_size=brush_value, branches),
            "hyperbola")
    catch error
        cancel_recording_reservation!(state_ptr, reservation)
        rethrow(error)
    end
    payload = HyperbolaPayload(result.host_id, center3, major, minor,
        rotation_value, start, finish, frontier, rail, branches,
        shape_color, brush_value)
    start_job!(runtime, state_ptr,
        ReplDrawJob(:hyperbola, draw_duration, 0f0, payload); reservation)
    track_managed_host!(session, result.host_id)
    return result
end

"""Return a finite rail that contains both hyperbola carriages."""
function validated_hyperbola_rail(
    major::Float32, minor::Float32, start::Float32, finish::Float32,
    rail_half_length::Union{Nothing,Real})
    extent = max(abs(Float64(start)), abs(Float64(finish)))
    extent <= 4 ||
        throw(ArgumentError("hyperbola parameter magnitude must not exceed 4"))
    required_rail = hypot(Float64(major) * cosh(extent),
        Float64(minor) * sinh(extent))
    isfinite(required_rail) ||
        throw(ArgumentError("hyperbola carriage extent is not finite"))
    rail = rail_half_length === nothing ? Float32(1.01 * required_rail) :
        validated_positive_parameter("rail_half_length", rail_half_length)
    Float64(rail) >= required_rail ||
        throw(ArgumentError("rail_half_length must contain both hyperbola carriages"))
    return rail
end

"""
Highlight one segment with pen motion and a return pass.

Sequence:
- descend at start,
- drag start->end,
- drag end->start,
- rise at start.

Keywords:
- `color=:lightgreen`
- `duration=DEFAULT_HIGHLIGHT_DURATION`
"""
function highlight_pen!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    start_pos::AbstractVector{<:Real},
    end_pos::AbstractVector{<:Real};
    color=DEFAULT_HIGHLIGHT_COLOR,
    duration::Real=DEFAULT_HIGHLIGHT_DURATION)

    start_pos3 = vec3("start_pos", start_pos)
    end_pos3 = vec3("end_pos", end_pos)
    draw_duration = validated_duration(duration)

    payload = PenHighlightPayload(
        start_pos3, end_pos3, OdinJuliaBridge._shape_color(color))
    job = ReplDrawJob(:highlight_pen, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job)
    return nothing
end

"""
Highlight one compass arc with a return sweep.

Sequence:
- descend at pivot/start,
- sweep start->end,
- sweep end->start,
- rise at start.

Keywords:
- `color=:lightgreen`
- `filled=false`
- `duration=DEFAULT_HIGHLIGHT_DURATION`
"""
function highlight_compass!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    center::AbstractVector{<:Real},
    start_pos::AbstractVector{<:Real},
    angle_theta::Real,
    radius::Real;
    color=DEFAULT_HIGHLIGHT_COLOR,
    filled::Bool=false,
    duration::Real=DEFAULT_HIGHLIGHT_DURATION)

    center3 = vec3("center", center)
    start_pos3 = vec3("start_pos", start_pos)
    angle_theta32 = validated_angle_theta(angle_theta)
    radius32 = validated_radius(radius)
    draw_duration = validated_duration(duration)

    start_theta = theta_from_center(center3, start_pos3)
    start_on_arc = point_on_circle(center3, radius32, start_theta)
    end_on_arc = point_on_circle(center3, radius32, start_theta + angle_theta32)

    payload = CompassHighlightPayload(
        center3,
        start_on_arc,
        end_on_arc,
        angle_theta32,
        radius32,
        OdinJuliaBridge._shape_color(color),
        filled)
    job = ReplDrawJob(:highlight_compass, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job)
    return nothing
end

"""
Queue translation of at most 16 distinct points from their activation-time positions.

Actual starts are sampled after preceding actions finish.
Returned IDs do not alias queued inputs.

Keywords:
- `duration=DEFAULT_TRANSFORM_DURATION`
"""
function translate_points!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    displacement::AbstractVector{<:Real};
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    ids = validated_point_ids(point_ids)
    starts = [Float32[0, 0, 0] for _ in ids]
    displacement3 = vec3("displacement", displacement)
    draw_duration = validated_duration(duration)
    validate_transform_targets(host_runtime, state_ptr, ids)

    payload = point_transform_payload(ids, starts, TranslateSpec(displacement3))
    job = ReplDrawJob(:transform, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job)
    return copy(ids)
end

"""
Animate rotation of multiple points around a shared 3D axis line.

Queue at most 16 distinct targets; actual starts are sampled at activation.
Keywords:
- `duration=DEFAULT_TRANSFORM_DURATION`
"""
function rotate_points!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    axis_point_a::AbstractVector{<:Real},
    axis_point_b::AbstractVector{<:Real},
    theta::Real;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    ids = validated_point_ids(point_ids)
    starts = [Float32[0, 0, 0] for _ in ids]
    axis_a = vec3("axis_point_a", axis_point_a)
    axis_b = vec3("axis_point_b", axis_point_b)
    draw_duration = validated_duration(duration)
    theta32 = validated_angle_theta(theta)
    sum(abs2, axis_b - axis_a) > EuclidAnimations.TransformEps^2 ||
        throw(ArgumentError("rotation axis must have distinct endpoints"))
    validate_transform_targets(host_runtime, state_ptr, ids)

    payload = point_transform_payload(
        ids,
        starts,
        RotateSpec(axis_a, axis_b, theta32))
    job = ReplDrawJob(:transform, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job)
    return copy(ids)
end

"""Rotate points around world X axis through origin."""
function rotate_points_x!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    theta::Real;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return rotate_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[1f0, 0f0, 0f0],
        theta;
        duration=duration)
end

"""Rotate points around world Y axis through origin."""
function rotate_points_y!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    theta::Real;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return rotate_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[0f0, 1f0, 0f0],
        theta;
        duration=duration)
end

"""Rotate points around world Z axis through origin."""
function rotate_points_z!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    theta::Real;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return rotate_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[0f0, 0f0, 1f0],
        theta;
        duration=duration)
end

include("repl_transforms.jl")

"""
Animate 2D reflection of multiple points across one XY line (`z=0`).

Queue at most 16 distinct targets, sampling their starts at activation.
All points share the directed line's right-handed +pi rotation path.
Keywords:
- `duration=DEFAULT_TRANSFORM_DURATION`
"""
function reflect2d_points!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids,
    line_point_a::AbstractVector{<:Real},
    line_point_b::AbstractVector{<:Real};
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    ids = validated_point_ids(point_ids)
    starts = [Float32[0, 0, 0] for _ in ids]
    line_a = vec3("line_point_a", line_point_a)
    line_b = vec3("line_point_b", line_point_b)
    draw_duration = validated_duration(duration)
    abs(line_a[3]) <= EuclidAnimations.TransformEps &&
        abs(line_b[3]) <= EuclidAnimations.TransformEps ||
        throw(ArgumentError("reflection line must lie in the XY plane"))
    sum(abs2, line_b[1:2] - line_a[1:2]) > EuclidAnimations.TransformEps^2 ||
        throw(ArgumentError("reflection line must have distinct XY endpoints"))
    validate_transform_targets(host_runtime, state_ptr, ids)

    payload = point_transform_payload(
        ids, starts, RotateSpec(line_a, line_b, Float32(pi)))
    payload.reflection = true
    job = ReplDrawJob(:transform, draw_duration, Float32(0f0), payload)
    start_job!(host_runtime, state_ptr, job)
    return copy(ids)
end

"""Reflect points across world X axis (`y=0`) on XY plane."""
function reflect2d_points_x_axis!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return reflect2d_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[1f0, 0f0, 0f0];
        duration=duration)
end

"""Reflect points across world Y axis (`x=0`) on XY plane."""
function reflect2d_points_y_axis!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return reflect2d_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[0f0, 1f0, 0f0];
        duration=duration)
end

"""Reflect points across diagonal `y=x` on XY plane."""
function reflect2d_points_diag_pos!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return reflect2d_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[1f0, 1f0, 0f0];
        duration=duration)
end

"""Reflect points across diagonal `y=-x` on XY plane."""
function reflect2d_points_diag_neg!(
    host_runtime::EuclidReplRuntime,
    state_ptr::Ptr{Cvoid},
    point_ids;
    duration::Real=DEFAULT_TRANSFORM_DURATION)

    return reflect2d_points!(
        host_runtime,
        state_ptr,
        point_ids,
        Float32[0f0, 0f0, 0f0],
        Float32[1f0, -1f0, 0f0];
        duration=duration)
end

end
