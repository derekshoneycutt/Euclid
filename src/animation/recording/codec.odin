package recording

import geometry "../../core/geometry"
import math "core:math"

// Validate one action's version, fields, geometry, style, and identity shape.
recording_action_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.format_version != RECORDING_FORMAT_VERSION {
        return .Invalid_Version
    }
    if action.sequence == 0 {
        return .Invalid_Sequence
    }
    if !recording_action_positions_finite(action.position) ||
       !recording_action_positions_finite(action.second_position) {
        return .Invalid_Geometry
    }
    switch action.kind {
    case .Point:
        return recording_point_valid(action)
    case .Line:
        return recording_line_valid(action)
    case .Circle:
        return recording_circle_valid(action)
    case .Hide, .Show:
        return recording_visibility_valid(action)
    case .Clear:
        return recording_clear_valid(action)
    case .Wait:
        return recording_wait_valid(action)
    }
    return .Invalid_Kind
}

// Validate the primitive geometry and style for a point action.
recording_point_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.identity == 0 || action.first_identity != 0 ||
       action.second_identity != 0 {
        return .Invalid_Identity
    }
    if action.radius != 0 || action.start_theta != 0 ||
       action.sweep_theta != 0 || action.filled ||
       !recording_position_is_zero(action.second_position) {
        return .Invalid_Fields
    }
    if !recording_duration_valid(action.duration) {
        return .Invalid_Duration
    }
    return .None if recording_style_valid(action.brush) else .Invalid_Style
}

// Validate a line host and its two distinct defining-point identities.
recording_line_valid :: proc(action: Recording_Action) -> Validation_Error {
    if !recording_action_identities_valid(action) {
        return .Invalid_Identity
    }
    if action.radius != 0 || action.start_theta != 0 ||
       action.sweep_theta != 0 || action.filled {
        return .Invalid_Fields
    }
    if !recording_duration_valid(action.duration) {
        return .Invalid_Duration
    }
    return .None if recording_style_valid(action.brush) else .Invalid_Style
}

// Validate circle geometry, optional angles, and style.
recording_circle_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.identity == 0 || action.first_identity != 0 ||
       action.second_identity != 0 {
        return .Invalid_Identity
    }
    if !recording_duration_valid(action.duration) ||
       !recording_scalar_finite(action.radius) || action.radius <= 0 ||
       !recording_scalar_finite(action.start_theta) ||
       !recording_scalar_finite(action.sweep_theta) {
        return .Invalid_Geometry
    }
    if !recording_position_is_zero(action.second_position) {
        return .Invalid_Fields
    }
    return .None if recording_style_valid(action.brush) else .Invalid_Style
}

// Validate visibility identity and reject unrelated copied fields.
recording_visibility_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.identity == 0 {
        return .Invalid_Identity
    }
    if recording_action_unused_fields_zero(action, false) {
        return .None
    }
    return .Invalid_Fields
}

// Validate the field-free clear operation.
recording_clear_valid :: proc(action: Recording_Action) -> Validation_Error {
    if action.identity == 0 &&
       recording_action_unused_fields_zero(action, false) {
        return .None
    }
    return .Invalid_Fields
}

// Validate a wait duration and require every unrelated field to be zero.
recording_wait_valid :: proc(action: Recording_Action) -> Validation_Error {
    if !recording_duration_valid(action.duration) {
        return .Invalid_Duration
    }
    if action.identity != 0 ||
       !recording_action_unused_fields_zero(action, true) {
        return .Invalid_Fields
    }
    return .None
}

// Reject duplicate or zero host and defining-point identities on a line.
recording_action_identities_valid :: proc(action: Recording_Action) -> bool {
    return action.identity != 0 && action.first_identity != 0 &&
        action.second_identity != 0 && action.identity != action.first_identity &&
        action.identity != action.second_identity &&
        action.first_identity != action.second_identity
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
    action: Recording_Action,
    identities: []u64,
    identity_count: ^int,
    hosts: []u64,
    host_count: ^int) -> Validation_Error {
    if action.kind == .Hide || action.kind == .Show {
        return .None if recording_identity_contains(
            hosts[:host_count^], action.identity) else .Missing_Reference
    }
    if action.kind != .Point && action.kind != .Line && action.kind != .Circle {
        return .None
    }
    added := 1
    if action.kind == .Line {
        added = 3
    }
    if identity_count^ + added > len(identities) {
        return .Capacity
    }
    new_identities: [3]u64 = {
        action.identity,
        action.first_identity,
        action.second_identity,
    }
    for identity in new_identities[:added] {
        if recording_identity_contains(identities[:identity_count^], identity) {
            return .Duplicate_Identity
        }
        identities[identity_count^] = identity
        identity_count^ += 1
    }
    hosts[host_count^] = action.identity
    host_count^ += 1
    return .None
}

// Encode one validated action in the versioned little-endian 88-byte format.
recording_action_encode :: proc(
    action: Recording_Action,
    destination: []u8) -> bool {
    if len(destination) != RECORDING_ACTION_ENCODED_BYTES ||
       recording_action_valid(action) != .None {
        return false
    }
    for index in 0..<len(destination) {
        destination[index] = 0
    }
    recording_write_u16(destination, 0, action.format_version)
    destination[2] = u8(action.kind)
    destination[3] = 1 if action.filled else 0
    recording_write_u64(destination, 4, action.sequence)
    recording_write_u64(destination, 12, action.identity)
    recording_write_u64(destination, 20, action.first_identity)
    recording_write_u64(destination, 28, action.second_identity)
    recording_write_vector(destination, 36, action.position)
    recording_write_vector(destination, 48, action.second_position)
    recording_write_f32(destination, 60, action.radius)
    recording_write_f32(destination, 64, action.start_theta)
    recording_write_f32(destination, 68, action.sweep_theta)
    recording_write_f32(destination, 72, action.duration)
    recording_write_f32(destination, 76, action.brush)
    recording_write_u32(destination, 80, action.color_packed)
    return true
}

// Decode and validate one exact-size encoded action, rejecting unknown flag bits.
recording_action_decode :: proc(source: []u8) -> (Recording_Action, bool) {
    if len(source) != RECORDING_ACTION_ENCODED_BYTES ||
       source[3] & 0xfe != 0 || recording_read_u32(source, 84) != 0 {
        return {}, false
    }
    action: Recording_Action = {
        format_version = recording_read_u16(source, 0),
        kind = Action_Kind(source[2]),
        sequence = recording_read_u64(source, 4),
        identity = recording_read_u64(source, 12),
        first_identity = recording_read_u64(source, 20),
        second_identity = recording_read_u64(source, 28),
        position = recording_read_vector(source, 36),
        second_position = recording_read_vector(source, 48),
        radius = recording_read_f32(source, 60),
        start_theta = recording_read_f32(source, 64),
        sweep_theta = recording_read_f32(source, 68),
        duration = recording_read_f32(source, 72),
        brush = recording_read_f32(source, 76),
        color_packed = recording_read_u32(source, 80),
        filled = source[3] == 1,
    }
    return action, recording_action_valid(action) == .None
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

// Require finite coordinates in both stored positions.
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

// Require every non-identity unused payload field to have its canonical zero representation.
recording_action_unused_fields_zero :: proc(
    action: Recording_Action, allow_duration: bool) -> bool {
    return action.first_identity == 0 && action.second_identity == 0 &&
        recording_position_is_zero(action.position) &&
        recording_position_is_zero(action.second_position) &&
        action.radius == 0 && action.start_theta == 0 &&
        action.sweep_theta == 0 &&
        (allow_duration || action.duration == 0) && action.brush == 0 &&
        action.color_packed == 0 && !action.filled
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
