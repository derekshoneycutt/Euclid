#+test
package recording

import "core:testing"

// Preserve all copied primitive inputs through the fixed versioned format.
@(test)
recording_action_codec_round_trips_supported_data :: proc(t: ^testing.T) {
    actions: [7]Recording_Action = {
        {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Point,
            sequence = 1,
            identity = 11,
            position = {0.25, 0.4, 0},
            duration = 1,
            brush = 5,
            color_packed = 0xff00ff00,
        },
        {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Line,
            sequence = 2,
            identity = 21,
            first_identity = 22,
            second_identity = 23,
            position = {0.1, 0.2, 0},
            second_position = {0.9, 0.2, 0},
            duration = 2,
            brush = 3,
            color_packed = 0xff112233,
        },
        {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Circle,
            sequence = 3,
            identity = 31,
            position = {0.5, 0.5, 0},
            radius = 0.2,
            start_theta = 0.25,
            sweep_theta = -6.2831855,
            duration = 3,
            brush = 2,
            color_packed = 0xffabcdef,
            filled = true,
        },
        {
            format_version = 1,
            kind = .Hide,
            sequence = 4,
            identity = 11,
        },
        {
            format_version = 1,
            kind = .Show,
            sequence = 5,
            identity = 11,
        },
        {
            format_version = 1,
            kind = .Clear,
            sequence = 6,
        },
        {
            format_version = 1,
            kind = .Wait,
            sequence = 7,
            duration = 0.5,
        },
    }
    for action in actions {
        encoded: [RECORDING_ACTION_ENCODED_BYTES]u8
        testing.expect(t, recording_action_encode(action, encoded[:]))
        decoded, valid := recording_action_decode(encoded[:])
        testing.expect(t, valid)
        testing.expect_value(t, decoded, action)
    }
    testing.expect_value(t, recording_actions_valid(actions[:]), Validation_Error.None)
}

// Reject malformed encodings, invalid local references, and a bad action version.
@(test)
recording_action_codec_rejects_malformed_and_unresolved_data :: proc(t: ^testing.T) {
    action: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = 1,
        identity = 1,
        position = {0.2, 0.3, 0},
        duration = 1,
        brush = 5,
    }
    encoded: [RECORDING_ACTION_ENCODED_BYTES]u8
    testing.expect(t, recording_action_encode(action, encoded[:]))
    encoded[84] = 1
    _, valid := recording_action_decode(encoded[:])
    testing.expect(t, !valid)

    encoded[84] = 0
    encoded[0] = 2
    _, valid = recording_action_decode(encoded[:])
    testing.expect(t, !valid)

    unresolved_hide: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Hide,
        sequence = 2,
        identity = 99,
    }
    invalid_actions: [2]Recording_Action = {
        action,
        unresolved_hide,
    }
    testing.expect_value(t,
        recording_actions_valid(invalid_actions[:]), Validation_Error.Missing_Reference)

    line: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Line,
        sequence = 1,
        identity = 10,
        first_identity = 11,
        second_identity = 12,
        position = {0, 0, 0},
        second_position = {1, 0, 0},
        duration = 1,
        brush = 1,
    }
    hide_point: Recording_Action = {
        format_version = RECORDING_FORMAT_VERSION,
        kind = .Hide,
        sequence = 2,
        identity = 11,
    }
    visibility_actions: [2]Recording_Action = {line, hide_point}
    testing.expect_value(t, recording_actions_valid(visibility_actions[:]),
        Validation_Error.Missing_Reference)
}

// Enforce bounded local identity storage and exact sequence order.
@(test)
recording_action_validation_rejects_duplicate_and_unordered_identities :: proc(
    t: ^testing.T) {
    actions: [2]Recording_Action = {
        {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Point,
            sequence = 1,
            identity = 7,
            position = {0, 0, 0},
            duration = 0,
            brush = 1,
        },
        {
            format_version = RECORDING_FORMAT_VERSION,
            kind = .Line,
            sequence = 2,
            identity = 7,
            first_identity = 8,
            second_identity = 9,
            position = {0, 0, 0},
            second_position = {1, 0, 0},
            duration = 0,
            brush = 1,
        },
    }
    testing.expect_value(t,
        recording_actions_valid(actions[:]), Validation_Error.Duplicate_Identity)
    actions[1].sequence = 3
    actions[1].identity = 10
    testing.expect_value(t,
        recording_actions_valid(actions[:]), Validation_Error.Invalid_Order)
}
