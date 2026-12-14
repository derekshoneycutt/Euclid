#+test
package debugmcpprotocol

import "core:testing"

// Verify the fixed header layout and each header-only frame kind.
@(test)
protocol_header_round_trips_and_validates :: proc(t: ^testing.T) {
    buffer: [WIRE_HEADER_BYTES]u8
    header: Wire_Header = {
        magic = WIRE_MAGIC,
        version = WIRE_VERSION,
        kind = .Cancel_Request,
        flags = 0,
        payload_bytes = 0,
        request_id = 44,
    }
    written, ok := encode_header(buffer[:], header)
    testing.expect(t, ok)
    testing.expect_value(t, written, WIRE_HEADER_BYTES)
    decoded, valid := decode_header(buffer[:])
    testing.expect(t, valid)
    testing.expect_value(t, decoded.kind, Frame_Kind.Cancel_Request)
    testing.expect_value(t, decoded.request_id, u64(44))

    bad_magic := buffer
    bad_magic[0] = 'X'
    _, valid = decode_header(bad_magic[:])
    testing.expect(t, !valid)

    bad_version := buffer
    write_u16(bad_version[4:6], 2)
    _, valid = decode_header(bad_version[:])
    testing.expect(t, !valid)

    _, valid = decode_header(buffer[:19])
    testing.expect(t, !valid)
}

// Verify every tool request kind survives fixed little-endian encoding.
@(test)
protocol_request_round_trips_every_tool_kind :: proc(t: ^testing.T) {
    for kind in Tool_Request_Kind {
        request: Local_Request = {
            request_id = u64(kind) + 100,
            kind = kind,
            sections = 0x2a,
            cursor = {
                instance_id = 7,
                sequence = 9,
            },
            correlation = {
                kind = .Animation,
                id = 11,
                generation = 13,
            },
            after_cursor = {
                instance_id = 17,
                sequence = 19,
            },
            query_length = 5,
            text_length = 7,
            state_text_length = 4,
            offset = 21,
            limit = 64,
            lane_mask = 0x35,
            kind_count = 2,
            since_sequence = 23,
            timeout_ms = 250,
            playback_action = .Pause_Simulation,
            viewport = .Oblique,
            viewport_fields = {.Inspection_View, .Vertical_Split},
            view_scroll_y = 1.25,
            vertical_split_x = 640,
            horizontal_split_y = 360,
            mime = .Text_Latex,
            search_action = .Search,
            capture_target = .World,
            max_dimension = 1280,
        }
        copy(request.query[:5], []u8{'q', 'u', 'e', 'r', 'y'})
        copy(request.text[:7], []u8{'s', 'o', 'u', 'r', 'c', 'e', '!'})
        copy(request.state_text[:4], []u8{'r', 'u', 'n', 'n'})
        request.kinds[0] = u16(1)
        request.kinds[1] = u16(64)
        buffer: [WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES]u8
        written, ok := encode_request(buffer[:], request)
        testing.expect(t, ok)
        testing.expect_value(t, written, WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES)
        decoded, valid := decode_request(buffer[:])
        testing.expect(t, valid)
        testing.expect_value(t, decoded.kind, kind)
        testing.expect_value(t, decoded.request_id, request.request_id)
        testing.expect_value(t, decoded.cursor.instance_id, u64(7))
        testing.expect_value(t, decoded.query_length, u16(5))
        testing.expect_value(t, decoded.text_length, u16(7))
        testing.expect_value(t, decoded.limit, u32(64))
        testing.expect_value(t, decoded.view_scroll_y, f32(1.25))
        testing.expect(t, decoded.viewport_fields == {.Inspection_View, .Vertical_Split})
    }
}

// Verify reply metadata and bounded payload data survive encoding.
@(test)
protocol_reply_round_trip_preserves_payload :: proc(t: ^testing.T) {
    reply: Local_Reply = {
        request_id = 91,
        tool = .Get_State,
        error = .Unavailable,
        detail = .Scroll_Unavailable,
        status = .Matched,
        cursor = {
            instance_id = 4,
            sequence = 8,
        },
        correlation = {
            kind = .Animation,
            id = 12,
            generation = 16,
        },
        fixed_step = 32,
        observation_sequence = 64,
        presented_frame = 128,
        width = 1920,
        height = 1080,
        capture_byte_count = 12345,
        dropped_count = 2,
        next_sequence = 9,
        text_length = 3,
    }
    copy(reply.text[:3], []u8{'O', 'K', '!'})
    buffer: [WIRE_HEADER_BYTES + LOCAL_REPLY_METADATA_BYTES + 3]u8
    written, ok := encode_reply(buffer[:], reply)
    testing.expect(t, ok)
    testing.expect_value(t, written, WIRE_HEADER_BYTES + LOCAL_REPLY_METADATA_BYTES + 3)
    decoded, valid := decode_reply(buffer[:])
    testing.expect(t, valid)
    testing.expect_value(t, decoded.request_id, u64(91))
    testing.expect_value(t, decoded.tool, Tool_Request_Kind.Get_State)
    testing.expect_value(t, decoded.status, Reply_Status.Matched)
    testing.expect_value(t, decoded.detail, Error_Detail.Scroll_Unavailable)
    testing.expect_value(t, decoded.fixed_step, u64(32))
    testing.expect_value(t, decoded.capture_byte_count, u32(12345))
    testing.expect_value(t, decoded.text_length, u32(3))
    testing.expect(t, decoded.text[0] == 'O' &&
        decoded.text[1] == 'K' && decoded.text[2] == '!')
}

// Verify malformed, truncated, and oversized frames are rejected.
@(test)
protocol_frames_reject_malformed_and_oversize_input :: proc(t: ^testing.T) {
    request: Local_Request = {
        request_id = 1,
        kind = .Get_State,
    }
    small: [WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES - 1]u8
    _, small_ok := encode_request(small[:], request)
    testing.expect(t, !small_ok)

    request_buffer: [WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES]u8
    written, ok := encode_request(request_buffer[:], request)
    testing.expect(t, ok)
    request_buffer[28] = 0xff
    _, valid := decode_request(request_buffer[:])
    testing.expect(t, !valid)

    oversized: Local_Reply = {
        request_id = 2,
        text_length = u32(MAX_LOCAL_REPLY_PAYLOAD_BYTES + 1),
    }
    reply_buffer: [MAX_WIRE_REPLY_BYTES]u8
    _, ok = encode_reply(reply_buffer[:], oversized)
    testing.expect(t, !ok)

    header_buffer: [WIRE_HEADER_BYTES]u8
    header: Wire_Header = {
        magic = WIRE_MAGIC,
        version = WIRE_VERSION,
        kind = .Endpoint_Busy,
        payload_bytes = 1,
        request_id = 3,
    }
    _, ok = encode_header(header_buffer[:], header)
    testing.expect(t, ok)
    _, valid = decode_header(header_buffer[:])
    testing.expect(t, !valid)
}

// Verify additive request kinds preserve signed coordinates and optional zero values.
@(test)
protocol_expansion_round_trips_and_rejects_invalid_wire_values :: proc(t: ^testing.T) {
    request: Local_Request = {
        request_id = 501,
        kind = .Builder_Pointer,
        builder_sections = BUILDER_SECTION_SUMMARY | BUILDER_SECTION_LINES,
        scene_sections = SCENE_SECTION_SUMMARY | SCENE_SECTION_CONSTRAINTS,
        include_baseline = false,
        builder_control_action = .Set_Palette,
        builder_control_fields = {.Palette},
        builder_mode = .Line,
        builder_tool = .Line,
        builder_palette = 0,
        builder_brush_size = 1,
        builder_visibility = false,
        builder_pointer_action = .Drag,
        builder_pointer_fields = {.From, .To, .Steps},
        pointer_from_x = -0.25,
        pointer_from_y = 0.0,
        pointer_to_x = 1.25,
        pointer_to_y = 0.5,
        pointer_steps = 32,
        dust_action = .Emit,
        dust_fields = {.Distribution, .Count, .Position, .Radius, .Seed},
        dust_distribution = .Disc,
        dust_count = 20000,
        dust_seed = 0,
        dust_x = 0.5,
        dust_y = 0.5,
        dust_radius = 0.04,
    }
    buffer: [WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES]u8
    written, ok := encode_request(buffer[:], request)
    testing.expect(t, ok)
    testing.expect_value(t, written, WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES)
    decoded, valid := decode_request(buffer[:])
    testing.expect(t, valid)
    testing.expect_value(t, decoded.kind, Tool_Request_Kind.Builder_Pointer)
    testing.expect_value(t, decoded.pointer_from_x, f32(-0.25))
    testing.expect_value(t, decoded.pointer_from_y, f32(0))
    testing.expect_value(t, decoded.pointer_to_x, f32(1.25))
    testing.expect_value(t, decoded.pointer_steps, u32(32))
    testing.expect_value(t, decoded.builder_palette, u32(0))
    testing.expect_value(t, decoded.builder_brush_size, u32(1))
    testing.expect(t, !decoded.include_baseline)
    testing.expect(t, !decoded.builder_visibility)
    testing.expect(t, decoded.dust_count == 20000)
    testing.expect(t, decoded.dust_seed == 0)

    bad_kind := buffer
    bad_kind[WIRE_HEADER_BYTES + 1492] = 0xff
    _, valid = decode_request(bad_kind[:])
    testing.expect(t, !valid)

    bad_coordinate := buffer
    write_f32(bad_coordinate[WIRE_HEADER_BYTES + 1507:
        WIRE_HEADER_BYTES + 1511], 2)
    _, valid = decode_request(bad_coordinate[:])
    testing.expect(t, !valid)

    bad_steps := buffer
    write_u32(bad_steps[WIRE_HEADER_BYTES + 1523:
        WIRE_HEADER_BYTES + 1527], 33)
    _, valid = decode_request(bad_steps[:])
    testing.expect(t, !valid)
}
