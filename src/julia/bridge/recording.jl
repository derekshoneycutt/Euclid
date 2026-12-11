const RECORDING_ACTION_POINT = UInt8(0)
const RECORDING_ACTION_LINE = UInt8(1)
const RECORDING_ACTION_CIRCLE = UInt8(2)
const RECORDING_ACTION_HIDE = UInt8(3)
const RECORDING_ACTION_SHOW = UInt8(4)
const RECORDING_ACTION_CLEAR = UInt8(5)
const RECORDING_ACTION_WAIT = UInt8(6)
const RECORDING_ACTION_CYCLOID = UInt8(7)
const RECORDING_ACTION_TROCHOID = UInt8(8)
const RECORDING_ACTION_TRANSFORM = UInt8(9)
const RECORDING_ACTION_POLYGON = UInt8(10)
const RECORDING_ACTION_CIRCLE_REGION = UInt8(11)
const RECORDING_ACTION_LABEL = UInt8(12)
const RECORDING_ACTION_PARABOLA = UInt8(13)
const RECORDING_ACTION_HYPERBOLA = UInt8(14)
const RECORDING_ACTION_PEN_HIGHLIGHT = UInt8(15)
const RECORDING_ACTION_COMPASS_HIGHLIGHT = UInt8(16)
const RECORDING_IDENTITY_HOST = UInt8(1)
const RECORDING_IDENTITY_FIRST_DEFINING_POINT = UInt8(2)
const RECORDING_IDENTITY_SECOND_DEFINING_POINT = UInt8(3)
const RECORDING_IDENTITY_TARGET = UInt8(4)
const RECORDING_IDENTITY_POLYGON_VERTEX = UInt8(5)
const RECORDING_TRANSFORM_TRANSLATE = UInt8(0)
const RECORDING_TRANSFORM_ROTATE = UInt8(1)
const RECORDING_TRANSFORM_REFLECT = UInt8(2)
const RECORDING_TROCHOID_EXTERNAL = UInt8(0)
const RECORDING_TROCHOID_INTERNAL = UInt8(1)
const RECORDING_CIRCLE_REGION_LENS = UInt8(0)
const RECORDING_CIRCLE_REGION_LUNE = UInt8(1)
const RECORDING_HYPERBOLA_BOTH = UInt8(0)
const RECORDING_HYPERBOLA_POSITIVE = UInt8(1)
const RECORDING_HYPERBOLA_NEGATIVE = UInt8(2)
const RECORDING_FORMAT_VERSION = UInt16(2)
const RECORDING_MAX_IDENTITIES_PER_ACTION = 16
const RECORDING_LABEL_SOURCE_MAX_BYTES = 256

const RECORDING_ADMISSION_ACCEPTED = Int32(0)
const RECORDING_ADMISSION_NOT_RECORDING = Int32(2)
const RECORDING_ADMISSION_CLOSED = Int32(3)
const RECORDING_ADMISSION_QUEUE_FULL = Int32(4)
const RECORDING_NAME_MAX_BYTES = 256
const RECORDING_PLAYBACK_STATUS_REQUESTED = UInt8(1)
const RECORDING_PLAYBACK_STATUS_LOADING = UInt8(2)
const RECORDING_PLAYBACK_STATUS_READY = UInt8(3)
const RECORDING_PLAYBACK_STATUS_PLAYING = UInt8(4)
const RECORDING_PLAYBACK_STATUS_COMPLETED = UInt8(5)
const RECORDING_PLAYBACK_STATUS_FAILED = UInt8(6)
const RECORDING_PLAYBACK_STATUS_CANCELLED = UInt8(7)
const RECORDING_PLAYBACK_CLEAR_CAPACITY = 4096

"""Typed recording action copied to the native journal at Terminal admission."""
struct BridgeRecordingAction
    format_version::UInt16
    kind::UInt8
    identity_count::UInt8
    sequence::UInt64
    identity_roles::NTuple{RECORDING_MAX_IDENTITIES_PER_ACTION,UInt8}
    identities::NTuple{RECORDING_MAX_IDENTITIES_PER_ACTION,UInt64}
    position::NTuple{3,Cfloat}
    second_position::NTuple{3,Cfloat}
    radius::Cfloat
    start_theta::Cfloat
    sweep_theta::Cfloat
    duration::Cfloat
    brush::Cfloat
    color_packed::UInt32
    filled::Bool
    axis_b::NTuple{3,Cfloat}
    data::NTuple{10,Cfloat}
    reference_identity::UInt64
    payload_flags::UInt8
    payload_mode::UInt8
    label_source::NTuple{RECORDING_LABEL_SOURCE_MAX_BYTES,UInt8}
    label_length::UInt16
end

"""One typed admission reservation returned by the native recording journal."""
struct BridgeRecordingReservation
    status::UInt8
    token::UInt64
    sequence::UInt64
end

"""Snapshot of recording lifecycle state and bounded journal occupancy."""
struct BridgeRecordingStatus
    take_generation::UInt64
    next_sequence::UInt64
    request_count::UInt32
    result_count::UInt32
    recording::Bool
    closed::Bool
    failed::Bool
    retiring::Bool
    save_requested::Bool
    request_active::Bool
end

"""One joined recording worker result copied from native storage."""
struct BridgeRecordingResult
    request_id::UInt64
    take_generation::UInt64
    sequence::UInt64
    kind::UInt8
    succeeded::Bool
    destination_uuid::NTuple{37,UInt8}
    destination_uuid_length::UInt16
end

"""Snapshot of native saved-playback progress and terminal failure state."""
struct BridgeRecordingPlaybackStatus
    request_id::UInt64
    action_count::UInt32
    cursor::UInt32
    status::UInt8
    failure::UInt8
end

"""Generation-qualified identity passed to native saved-playback admission."""
struct BridgeRecordingPlaybackIdentity
    request_id::UInt64
    session_generation::UInt64
    runtime_generation::UInt64
    animation_generation::UInt64
end

"""Atomically begin a take and record its initial clear boundary."""
function begin_recording!(state_ptr::Ptr{Cvoid}, generation::UInt64, action)
    return @ccall animation_recording_begin(
        state_ptr::Ptr{Cvoid}, generation::UInt64,
        action::BridgeRecordingAction)::Int32
end

"""Reserve one journal slot before native shape identities are created."""
function prepare_recording_action!(
    state_ptr::Ptr{Cvoid}, generation::UInt64, kind::UInt8,
    identity_count::Int32, reference_identity::UInt64)
    return @ccall animation_recording_prepare(
        state_ptr::Ptr{Cvoid}, generation::UInt64, kind::UInt8,
        identity_count::Int32, reference_identity::UInt64)::BridgeRecordingReservation
end

"""Commit a typed action using its prior capacity reservation."""
function commit_recording_action!(
    state_ptr::Ptr{Cvoid}, token::UInt64, action::BridgeRecordingAction)
    return @ccall animation_recording_commit(
        state_ptr::Ptr{Cvoid}, token::UInt64,
        action::BridgeRecordingAction)::Int32
end

"""Release a journal reservation when native construction is rejected."""
function cancel_recording_action!(
    state_ptr::Ptr{Cvoid}, token::UInt64)::Bool
    return @ccall animation_recording_cancel(
        state_ptr::Ptr{Cvoid}, token::UInt64)::Bool
end

"""Roll back a just-reserved native shape when its recording admission fails."""
function rollback_recording_shape!(
    state_ptr::Ptr{Cvoid}, kind::UInt8,
    host_identity::UInt64, first_identity::UInt64, second_identity::UInt64)::Bool
    return @ccall animation_recording_rollback_shape(
        state_ptr::Ptr{Cvoid}, kind::UInt8, host_identity::UInt64,
        first_identity::UInt64, second_identity::UInt64)::Bool
end

"""Close recording membership immediately and queue ordered finalization."""
function close_recording!(state_ptr::Ptr{Cvoid}, generation::UInt64)
    return @ccall animation_recording_close(
        state_ptr::Ptr{Cvoid}, generation::UInt64)::Int32
end

"""Queue a copied exact-name save after the take's earlier journal writes."""
function save_recording!(
    state_ptr::Ptr{Cvoid}, generation::UInt64, name::String)
    return @ccall animation_recording_save(
        state_ptr::Ptr{Cvoid}, generation::UInt64, name::Cstring)::Int32
end

"""Queue a save to the exact first Collection name match."""
function save_recording_collection_name!(
    state_ptr::Ptr{Cvoid}, generation::UInt64, title::String,
    collection_name::String)
    GC.@preserve title collection_name begin
        return @ccall animation_recording_save_collection_name(
            state_ptr::Ptr{Cvoid}, generation::UInt64,
            title::Cstring, collection_name::Cstring)::Int32
    end
end

"""Queue a save to a pinned Collection UUID text."""
function save_recording_collection_uuid!(
    state_ptr::Ptr{Cvoid}, generation::UInt64, title::String,
    collection_uuid::String)
    GC.@preserve title collection_uuid begin
        return @ccall animation_recording_save_collection_uuid(
            state_ptr::Ptr{Cvoid}, generation::UInt64,
            title::Cstring, collection_uuid::Cstring)::Int32
    end
end

"""Queue exact-name Collection occurrence lookup through the worker lane."""
function collection_lookup!(
    state_ptr::Ptr{Cvoid}, name::String, occurrence::UInt32)
    GC.@preserve name begin
        return @ccall animation_recording_collection_lookup(
            state_ptr::Ptr{Cvoid}, name::Cstring,
            occurrence::UInt32)::Int32
    end
end

"""Read a consistent recording status snapshot without blocking for persistence."""
function recording_status(state_ptr::Ptr{Cvoid})::BridgeRecordingStatus
    snapshot = Ref{BridgeRecordingStatus}()
    succeeded = @ccall animation_recording_status(
        state_ptr::Ptr{Cvoid},
        snapshot::Ref{BridgeRecordingStatus})::Bool
    succeeded || error("recording status query failed")
    return snapshot[]
end

"""Take one completed journal-worker result, if one is available."""
function take_recording_result!(
    state_ptr::Ptr{Cvoid})::Union{Nothing,BridgeRecordingResult}
    result = Ref{BridgeRecordingResult}()
    available = @ccall animation_recording_take_result(
        state_ptr::Ptr{Cvoid}, result::Ref{BridgeRecordingResult})::Bool
    return available ? result[] : nothing
end

"""Retire the current take while preserving an already-admitted named save."""
function retire_recording!(state_ptr::Ptr{Cvoid})
    return @ccall animation_recording_retire(state_ptr::Ptr{Cvoid})::Int32
end

"""Queue a named saved take and a copied clear boundary for native playback."""
function request_recording_playback!(
    state_ptr::Ptr{Cvoid},
    request_id::UInt64,
    session_generation::UInt64,
    runtime_generation::UInt64,
    animation_generation::UInt64,
    name::String,
    clear_host_ids::Vector{UInt64})::Int32
    length(clear_host_ids) <= RECORDING_PLAYBACK_CLEAR_CAPACITY ||
        throw(ArgumentError("too many Terminal-managed shapes to clear"))
    identity = Ref(BridgeRecordingPlaybackIdentity(
        request_id, session_generation, runtime_generation,
        animation_generation))
    clear_pointer = isempty(clear_host_ids) ?
        Ptr{UInt64}(C_NULL) : pointer(clear_host_ids)
    return GC.@preserve identity name clear_host_ids begin
        @ccall animation_recording_playback_request(
            state_ptr::Ptr{Cvoid},
            identity::Ref{BridgeRecordingPlaybackIdentity},
            name::Cstring,
            clear_pointer::Ptr{UInt64},
            length(clear_host_ids)::Int32)::Int32
    end
end

"""Read a consistent native playback status snapshot."""
function recording_playback_status(
    state_ptr::Ptr{Cvoid})::BridgeRecordingPlaybackStatus
    snapshot = Ref{BridgeRecordingPlaybackStatus}()
    succeeded = @ccall animation_recording_playback_status(
        state_ptr::Ptr{Cvoid},
        snapshot::Ref{BridgeRecordingPlaybackStatus})::Bool
    succeeded || error("recording playback status query failed")
    return snapshot[]
end

"""Activate native playback at the segment's ordered Terminal boundary."""
function activate_recording_playback!(
    state_ptr::Ptr{Cvoid}, request_id::UInt64)::Bool
    return @ccall animation_recording_playback_activate(
        state_ptr::Ptr{Cvoid}, request_id::UInt64)::Bool
end

"""Request cancellation of one generation-qualified native playback."""
function cancel_recording_playback!(
    state_ptr::Ptr{Cvoid}, request_id::UInt64)::Bool
    return @ccall animation_recording_playback_cancel(
        state_ptr::Ptr{Cvoid}, request_id::UInt64)::Bool
end
