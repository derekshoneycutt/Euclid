#+test
package recording

import "core:testing"
import math "core:math"

// Preserve typed payloads and ordered identity roles through the explicit codec.
@(test)
recording_action_codec_round_trips_supported_data :: proc(t: ^testing.T) {
    actions: [20]Recording_Action
    basic := recording_codec_test_basic_actions()
    transforms := recording_codec_test_transform_actions()
    visibility := recording_codec_test_visibility_actions()
    controls := recording_codec_test_control_actions()
    multi_identity := recording_codec_test_multi_identity_actions()
    conics := recording_codec_test_label_conic_actions()
    highlights := recording_codec_test_highlight_actions()
    copy(actions[0:5], basic[:])
    copy(actions[5:8], transforms[:])
    copy(actions[8:10], visibility[:])
    copy(actions[10:13], controls[:])
    copy(actions[13:15], multi_identity[:])
    copy(actions[15:18], conics[:])
    copy(actions[18:20], highlights[:])
    for action in actions {
        encoded: [RECORDING_ACTION_ENCODED_BYTES]u8
        testing.expect(t, recording_action_encode(action, encoded[:]))
        decoded, valid := recording_action_decode(encoded[:])
        testing.expect(t, valid)
        testing.expect_value(t, decoded, action)
    }
    testing.expect_value(t, recording_actions_valid(actions[:]), Validation_Error.None)
}

// Build primitive and analytic construction actions for codec round-trip coverage.
recording_codec_test_basic_actions :: proc() -> [5]Recording_Action {
    return {
        recording_action_point(1, 11, Recording_Point_Payload{
            position = {0.25, 0.4, 0},
            duration = 1,
            brush = 5,
            color_packed = 0xff00ff00,
        }),
        recording_action_line(2, 21, 22, 23, Recording_Line_Payload{
            first_position = {0.1, 0.2, 0},
            second_position = {0.9, 0.2, 0},
            duration = 2,
            brush = 3,
            color_packed = 0xff112233,
        }),
        recording_action_circle(3, 31, Recording_Circle_Payload{
            center = {0.5, 0.5, 0},
            radius = 0.2,
            start_theta = 0.25,
            sweep_theta = -6.2831855,
            duration = 3,
            brush = 2,
            color_packed = 0xffabcdef,
            filled = true,
        }),
        recording_action_cycloid(4, 41, 42, 43, Recording_Cycloid_Payload{
            first_position = {0, 0, 0},
            second_position = {6, 0, 0},
            rolling_radius = 0.25,
            tracer_distance = 0.1,
            tracer_phase = 0.5,
            parameter_start = 0,
            parameter_finish = 12.566371,
            draw_parameter = 1.25,
            duration = 3,
            brush = 2,
            color_packed = 0xff123456,
        }),
        recording_action_trochoid(5, 51, Recording_Trochoid_Payload{
            center = {0.5, 0.5, 0},
            mode = .Internal,
            fixed_radius = 2,
            rolling_radius = 0.5,
            tracer_distance = 0.3,
            tracer_phase = 0.25,
            rotation = 0.4,
            parameter_start = 12.566371,
            parameter_finish = 0,
            draw_parameter = 6.2831855,
            duration = 4,
            brush = 3,
            color_packed = 0xffabcdef,
        }),
    }
}

// Build transforms for codec round-trip coverage.
recording_codec_test_transform_actions :: proc() -> [3]Recording_Action {
    return {
        recording_action_transform(6, {11}, {
            host_identity = 0,
            kind = .Translate,
            displacement = {0.1, -0.2, 0},
            duration = 1.5,
        }),
        recording_action_transform(7, {51}, {
            host_identity = 51,
            kind = .Rotate,
            oriented = true,
            axis_a = {0.5, 0.5, 0},
            axis_b = {0.5, 0.5, 1},
            angle = 6.2831855,
            duration = 2,
        }),
        recording_action_transform(8, {11, 21}, {
            host_identity = 0,
            kind = .Reflect,
            axis_a = {0, 0, 0},
            axis_b = {1, 0, 0},
            duration = 1,
        }),
    }
}

// Keep visibility separate from transforms in the bridge round-trip fixtures.
recording_codec_test_visibility_actions :: proc() -> [2]Recording_Action {
    return {
        recording_action_visibility(.Hide, 9, 11),
        recording_action_visibility(.Show, 10, 11),
    }
}

// Build payload-free controls for codec round-trip coverage.
recording_codec_test_control_actions :: proc() -> [3]Recording_Action {
    return {
        recording_action_clear(11),
        recording_action_wait(12, 0.5),
        recording_action_wait(13, 1.25),
    }
}

// Build multi-identity constructions for codec round-trip coverage.
recording_codec_test_multi_identity_actions :: proc() -> [2]Recording_Action {
    polygon_ids: [5]u64 = {142, 143, 144, 145, 146}
    return {
        recording_action_polygon(14, 141, polygon_ids[:],
            Recording_Polygon_Payload{
                vertices = {
                    {0, 0, 0}, {2, 0, 0}, {3, 1, 0}, {1.5, 2, 0}, {0, 1, 0},
                },
                duration = 2,
                color_packed = 0xffabcdef,
            }),
        recording_action_circle_region(15, 151, 152, 153,
            Recording_Circle_Region_Payload{
                first_center = {0, 0, 0},
                second_center = {1.5, 0, 0},
                first_radius = 1,
                second_radius = 1,
                kind = .Lune,
                duration = 3,
                color_packed = 0xff123456,
            }),
    }
}

// Build label and conic actions, including a maximum-size UTF-8 source.
recording_codec_test_label_conic_actions :: proc() -> [3]Recording_Action {
    label_source: [RECORDING_LABEL_SOURCE_MAX_BYTES]u8
    for index in 0..<RECORDING_LABEL_SOURCE_MAX_BYTES / 2 {
        copy(label_source[index * 2:], "é")
    }
    return {
        recording_action_label(16, 161, Recording_Label_Payload{
            position = {0.25, 0.4, 0},
            source = label_source,
            source_length = RECORDING_LABEL_SOURCE_MAX_BYTES,
            duration = 1,
            brush = 2,
            color_packed = 0xffabcdef,
        }),
        recording_action_parabola(17, 171, Recording_Parabola_Payload{
            vertex = {0.4, 0.5, 0},
            focal_distance = 0.1,
            rotation = 0.3,
            parameter_start = 1,
            parameter_finish = -1,
            draw_parameter = -0.5,
            link_length = 0.2,
            duration = 2,
            brush = 2,
            color_packed = 0xff123456,
        }),
        recording_action_hyperbola(18, 181, Recording_Hyperbola_Payload{
            branches = .Negative,
            center = {0.4, 0.5, 0},
            semimajor = 0.12,
            semiminor = 0.08,
            rotation = 0.6,
            parameter_start = 1,
            parameter_finish = -1,
            draw_parameter = 0.5,
            rail_half_length = 0.3,
            duration = 2,
            brush = 2,
            color_packed = 0xff123456,
        }),
    }
}

// Build temporary tool highlight actions for codec round-trip coverage.
recording_codec_test_highlight_actions :: proc() -> [2]Recording_Action {
    return {
        recording_action_pen_highlight(19, Recording_Pen_Highlight_Payload{
            start_position = {0.2, 0.3, 0},
            end_position = {0.8, 0.3, 0},
            tool_length = 0.35,
            tool_angle = 0.4,
            duration = 1,
            color_packed = 0xffabcdef,
        }),
        recording_action_compass_highlight(20,
            Recording_Compass_Highlight_Payload{
                center = {0.5, 0.5, 0},
                start_position = {0.8, 0.5, 0},
                angle = -f32(math.PI / 2),
                radius = 0.3,
                duration = 1,
                color_packed = 0xff123456,
                filled = true,
            }),
    }
}

// Keep malformed label and parabola payloads out of valid recordings.
@(test)
recording_action_codec_rejects_invalid_label_and_parabola_fields :: proc(
    t: ^testing.T) {
    actions := recording_codec_test_label_conic_actions()
    invalid_parabola := actions[1]
    invalid_parabola_payload, parabola_valid :=
        invalid_parabola.payload.(Recording_Parabola_Payload)
    testing.expect(t, parabola_valid)
    invalid_parabola_payload.link_length = 0.14
    invalid_parabola.payload = invalid_parabola_payload
    testing.expect_value(t,
        recording_action_valid(invalid_parabola), Validation_Error.Invalid_Geometry)

    invalid_label := actions[0]
    invalid_label_payload, label_valid :=
        invalid_label.payload.(Recording_Label_Payload)
    testing.expect(t, label_valid)
    invalid_label_payload.source[0] = 0
    invalid_label.payload = invalid_label_payload
    testing.expect_value(t,
        recording_action_valid(invalid_label), Validation_Error.Invalid_Fields)
}

// Reject malformed polygon geometry while preserving ordered circle-region fields.
@(test)
recording_action_validates_polygon_and_circle_region_geometry :: proc(
    t: ^testing.T) {
    polygon_ids: [5]u64 = {11, 12, 13, 14, 15}
    polygon := recording_action_polygon(1, 10, polygon_ids[:],
        Recording_Polygon_Payload{
            vertices = {
                {0, 0, 0}, {2, 0, 0}, {3, 1, 0}, {1.5, 2, 0}, {0, 1, 0},
            },
            duration = 1,
            color_packed = 0xffabcdef,
        })
    testing.expect_value(t, recording_action_valid(polygon), Validation_Error.None)
    invalid_polygon := polygon
    invalid_polygon_payload, _ := invalid_polygon.payload.(Recording_Polygon_Payload)
    invalid_polygon_payload.vertices = {
        {0, 0, 0}, {2, 2, 0}, {0, 2, 0}, {2, 0, 0}, {3, 3, 0},
    }
    invalid_polygon.payload = invalid_polygon_payload
    testing.expect_value(
        t, recording_action_valid(invalid_polygon), Validation_Error.Invalid_Geometry)

    region := recording_action_circle_region(2, 20, 21, 22,
        Recording_Circle_Region_Payload{
            first_center = {0, 0, 0},
            second_center = {1.5, 0, 0},
            first_radius = 1,
            second_radius = 1,
            kind = .Lens,
            duration = 1,
            color_packed = 0xffabcdef,
        })
    testing.expect_value(t, recording_action_valid(region), Validation_Error.None)
    invalid_region := region
    invalid_region_payload, _ :=
        invalid_region.payload.(Recording_Circle_Region_Payload)
    invalid_region_payload.kind = Circle_Region_Kind(2)
    invalid_region.payload = invalid_region_payload
    testing.expect_value(
        t, recording_action_valid(invalid_region), Validation_Error.Invalid_Geometry)
}

// Reject malformed encodings, mismatched payload tags, and invalid references.
@(test)
recording_action_codec_rejects_malformed_and_unresolved_data :: proc(
    t: ^testing.T) {
    point := recording_action_point(1, 1, Recording_Point_Payload{
        position = {0.2, 0.3, 0},
        duration = 1,
        brush = 5,
        color_packed = 0,
    })
    encoded: [RECORDING_ACTION_ENCODED_BYTES]u8
    testing.expect(t, recording_action_encode(point, encoded[:]))
    encoded[RECORDING_PAYLOAD_OFFSET + 24] = 1
    _, valid := recording_action_decode(encoded[:])
    testing.expect(t, !valid)

    testing.expect(t, recording_action_encode(point, encoded[:]))
    encoded[RECORDING_IDENTITIES_OFFSET] = 255
    _, valid = recording_action_decode(encoded[:])
    testing.expect(t, !valid)

    testing.expect(t, recording_action_encode(point, encoded[:]))
    encoded[0] = 1
    _, valid = recording_action_decode(encoded[:])
    testing.expect(t, !valid)

    unresolved_hide := recording_action_visibility(.Hide, 2, 99)
    invalid_actions: [2]Recording_Action = {point, unresolved_hide}
    testing.expect_value(t,
        recording_actions_valid(invalid_actions[:]), Validation_Error.Missing_Reference)

    mismatched := point
    mismatched.payload = Recording_Clear_Payload{}
    testing.expect_value(
        t, recording_action_valid(mismatched), Validation_Error.Invalid_Kind)
}

// Enforce identity-role order, uniqueness, action order, and bounded target slots.
@(test)
recording_action_validation_rejects_invalid_identity_shapes :: proc(
    t: ^testing.T) {
    line := recording_action_line(1, 10, 11, 12, Recording_Line_Payload{
        first_position = {0, 0, 0},
        second_position = {1, 0, 0},
        duration = 1,
        brush = 1,
        color_packed = 0,
    })
    wrong_role := line
    wrong_role.identity_roles[1] = .Target
    testing.expect_value(t,
        recording_action_valid(wrong_role), Validation_Error.Invalid_Identity)

    duplicate := line
    duplicate.identities[2] = 11
    testing.expect_value(t,
        recording_action_valid(duplicate), Validation_Error.Invalid_Identity)

    too_many := recording_action_point(1, 20, Recording_Point_Payload{
        position = {0, 0, 0},
        duration = 0,
        brush = 1,
        color_packed = 0,
    })
    too_many.identity_count = u8(RECORDING_MAX_IDENTITIES_PER_ACTION + 1)
    testing.expect_value(t, recording_action_valid(too_many), Validation_Error.Capacity)

    actions: [2]Recording_Action = {
        recording_action_point(1, 7, Recording_Point_Payload{
            position = {0, 0, 0},
            duration = 0,
            brush = 1,
            color_packed = 0,
        }),
        recording_action_line(2, 7, 8, 9, Recording_Line_Payload{
            first_position = {0, 0, 0},
            second_position = {1, 0, 0},
            duration = 1,
            brush = 1,
            color_packed = 0,
        }),
    }
    testing.expect_value(t,
        recording_actions_valid(actions[:]), Validation_Error.Duplicate_Identity)
    actions[1].sequence = 3
    actions[1].identities[0] = 10
    testing.expect_value(t,
        recording_actions_valid(actions[:]), Validation_Error.Invalid_Order)
}

// Convert a bridge transfer only when its typed fields and ordered roles agree.
@(test)
recording_action_bridge_copies_typed_values_and_rejects_malformed_roles :: proc(
    t: ^testing.T) {
    bridge: Recording_Action_Bridge
    bridge.format_version = RECORDING_FORMAT_VERSION
    bridge.kind = u8(Action_Kind.Line)
    bridge.identity_count = 3
    bridge.sequence = 1
    bridge.identity_roles[0] = u8(Identity_Role.Host)
    bridge.identity_roles[1] = u8(Identity_Role.First_Defining_Point)
    bridge.identity_roles[2] = u8(Identity_Role.Second_Defining_Point)
    bridge.identities[0], bridge.identities[1], bridge.identities[2] = 31, 32, 33
    bridge.position = {0.1, 0.2, 0}
    bridge.second_position = {0.8, 0.2, 0}
    bridge.duration = 2
    bridge.brush = 3
    bridge.color_packed = 0xffabcdef
    action, valid := recording_action_from_bridge(bridge)
    testing.expect(t, valid)
    expected := recording_action_line(1, 31, 32, 33, Recording_Line_Payload{
        first_position = {0.1, 0.2, 0},
        second_position = {0.8, 0.2, 0},
        duration = 2,
        brush = 3,
        color_packed = 0xffabcdef,
    })
    testing.expect_value(t, action, expected)

    bridge.identity_roles[1] = u8(Identity_Role.Target)
    _, valid = recording_action_from_bridge(bridge)
    testing.expect(t, !valid)
}

// Preserve a trochoid's resolved preset parameters in the bridge transfer.
@(test)
recording_action_bridge_copies_trochoid_payload :: proc(t: ^testing.T) {
    bridge: Recording_Action_Bridge
    bridge.format_version = RECORDING_FORMAT_VERSION
    bridge.kind = u8(Action_Kind.Trochoid)
    bridge.identity_count = 1
    bridge.sequence = 1
    bridge.identity_roles[0] = u8(Identity_Role.Host)
    bridge.identities[0] = 51
    bridge.position = {0.5, 0.5, 0}
    bridge.data = {
        0.44, 0.08, 0.08, 0, 0, 0, 12.566371, 12.566371, 1, 2,
    }
    bridge.color_packed = 0xffabcdef
    bridge.payload_mode = u8(Trochoid_Mode.Internal)
    action, valid := recording_action_from_bridge(bridge)
    testing.expect(t, valid)
    expected := recording_action_trochoid(1, 51,
        Recording_Trochoid_Payload{
            center = {0.5, 0.5, 0},
            mode = .Internal,
            fixed_radius = 0.44,
            rolling_radius = 0.08,
            tracer_distance = 0.08,
            parameter_start = 0,
            parameter_finish = 12.566371,
            draw_parameter = 12.566371,
            duration = 1,
            brush = 2,
            color_packed = 0xffabcdef,
        })
    testing.expect_value(t, action, expected)
}

// Preserve the transform's directed axis, angle, and host reference.
@(test)
recording_action_bridge_copies_transform_payload :: proc(t: ^testing.T) {
    bridge: Recording_Action_Bridge
    bridge.format_version = RECORDING_FORMAT_VERSION
    bridge.kind = u8(Action_Kind.Transform)
    bridge.identity_count = 1
    bridge.sequence = 2
    bridge.identity_roles[0] = u8(Identity_Role.Target)
    bridge.identities[0] = 51
    bridge.second_position = {0.5, 0.5, 0}
    bridge.axis_b = {0.5, 0.5, 1}
    bridge.data[0], bridge.data[1] = 6.2831855, 2
    bridge.reference_identity = 51
    bridge.payload_flags = 1
    bridge.payload_mode = u8(Transform_Kind.Rotate)
    action, valid := recording_action_from_bridge(bridge)
    testing.expect(t, valid)
    payload, payload_valid := action.payload.(Recording_Transform_Payload)
    testing.expect(t, payload_valid)
    testing.expect_value(t, payload.kind, Transform_Kind.Rotate)
    testing.expect_value(t, payload.host_identity, u64(51))
    testing.expect_value(t, payload.axis_a, {0.5, 0.5, 0})
    testing.expect_value(t, payload.axis_b, {0.5, 0.5, 1})
    testing.expect_value(t, payload.angle, f32(6.2831855))
    testing.expect(t, payload.oriented)
}

// Preserve a cycloid's ordered rail positions and directed frontier in bridge conversion.
@(test)
recording_action_bridge_copies_cycloid_rail_fields :: proc(t: ^testing.T) {
    bridge: Recording_Action_Bridge
    bridge.format_version = RECORDING_FORMAT_VERSION
    bridge.kind = u8(Action_Kind.Cycloid)
    bridge.identity_count = 3
    bridge.sequence = 1
    bridge.identity_roles[0] = u8(Identity_Role.Host)
    bridge.identity_roles[1] = u8(Identity_Role.First_Defining_Point)
    bridge.identity_roles[2] = u8(Identity_Role.Second_Defining_Point)
    bridge.identities[0], bridge.identities[1], bridge.identities[2] = 61, 62, 63
    bridge.position = {0, 0, 0}
    bridge.second_position = {8, 0, 0}
    bridge.data = {
        0.1, 0.08, 0.2, 12.566371, 0, 6.2831855, 1, 2, 0, 0,
    }

    bridge.color_packed = 0xffabcdef
    action, valid := recording_action_from_bridge(bridge)
    testing.expect(t, valid)
    payload, payload_valid := action.payload.(Recording_Cycloid_Payload)
    testing.expect(t, payload_valid)
    testing.expect_value(t, payload.first_position, {0, 0, 0})
    testing.expect_value(t, payload.second_position, {8, 0, 0})
    testing.expect_value(t, payload.parameter_start, f32(12.566371))
    testing.expect_value(t, payload.parameter_finish, f32(0))
    testing.expect_value(t, payload.draw_parameter, f32(6.2831855))
}

// Copy all ordered pentagon fields from their fixed bridge slots.
@(test)
recording_action_bridge_copies_polygon :: proc(t: ^testing.T) {
    polygon: Recording_Action_Bridge
    polygon.format_version = RECORDING_FORMAT_VERSION
    polygon.kind = u8(Action_Kind.Polygon)
    polygon.identity_count = 6
    polygon.sequence = 1
    polygon.identity_roles[0] = u8(Identity_Role.Host)
    polygon.identities[0] = 51
    for index in 1..<6 {
        polygon.identity_roles[index] = u8(Identity_Role.Polygon_Vertex)
        polygon.identities[index] = u64(51 + index)
    }
    polygon.position = {0, 0, 0}
    polygon.second_position = {2, 0, 0}
    polygon.axis_b = {3, 1, 0}
    polygon.data = {1.5, 2, 0, 0, 1, 0, 2, 0, 0, 0}
    polygon.color_packed = 0xffabcdef
    action, valid := recording_action_from_bridge(polygon)
    testing.expect(t, valid)
    payload, payload_valid := action.payload.(Recording_Polygon_Payload)
    testing.expect(t, payload_valid)
    testing.expect_value(t, payload.vertices[4], {0, 1, 0})
    testing.expect_value(t, payload.duration, f32(2))
    testing.expect_value(t, payload.color_packed, u32(0xffabcdef))
}

// Copy ordered circle centers and the directional lune mode from bridge slots.
@(test)
recording_action_bridge_copies_circle_region :: proc(t: ^testing.T) {
    region: Recording_Action_Bridge
    region.format_version = RECORDING_FORMAT_VERSION
    region.kind = u8(Action_Kind.Circle_Region)
    region.identity_count = 3
    region.sequence = 2
    region.identity_roles[0] = u8(Identity_Role.Host)
    region.identity_roles[1] = u8(Identity_Role.First_Defining_Point)
    region.identity_roles[2] = u8(Identity_Role.Second_Defining_Point)
    region.identities[0], region.identities[1], region.identities[2] = 61, 62, 63
    region.position = {0, 0, 0}
    region.second_position = {1.5, 0, 0}
    region.radius = 1
    region.data[0] = 1
    region.duration = 2
    region.color_packed = 0xff123456
    region.payload_mode = u8(Circle_Region_Kind.Lune)
    region_action, region_valid := recording_action_from_bridge(region)
    testing.expect(t, region_valid)
    region_payload, region_payload_valid :=
        region_action.payload.(Recording_Circle_Region_Payload)
    testing.expect(t, region_payload_valid)
    testing.expect_value(t, region_payload.kind, Circle_Region_Kind.Lune)
    testing.expect_value(t, region_payload.first_radius, f32(1))
    testing.expect_value(t, region_payload.second_radius, f32(1))
}
