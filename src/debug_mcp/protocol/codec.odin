package debugmcpprotocol

import evidence_trace "../../evidence/trace"
import "core:math"

WIRE_MAGIC :: [4]u8{'E', 'M', 'C', 'P'}
WIRE_VERSION :: u16(1)

// Write a 20-byte fixed little-endian Euclid MCP header.
encode_header :: proc(dst: []u8, header: Wire_Header) -> (int, bool) {
    if len(dst) < WIRE_HEADER_BYTES {
        return 0, false
    }
    dst[0] = WIRE_MAGIC[0]
    dst[1] = WIRE_MAGIC[1]
    dst[2] = WIRE_MAGIC[2]
    dst[3] = WIRE_MAGIC[3]
    write_u16(dst[4:6], header.version)
    dst[6] = u8(header.kind)
    dst[7] = header.flags
    write_u32(dst[8:12], header.payload_bytes)
    write_u64(dst[12:20], header.request_id)
    return WIRE_HEADER_BYTES, true
}

// Decode and validate a fixed little-endian Euclid MCP header.
decode_header :: proc(src: []u8) -> (Wire_Header, bool) {
    header: Wire_Header
    if len(src) < WIRE_HEADER_BYTES {
        return header, false
    }
    if src[0] != 'E' || src[1] != 'M' ||
        src[2] != 'C' || src[3] != 'P' {
        return header, false
    }
    header.magic = WIRE_MAGIC
    header.version = read_u16(src[4:6])
    if header.version != WIRE_VERSION {
        return header, false
    }
    kind_value := src[6]
    if kind_value > u8(Frame_Kind.Endpoint_Busy) {
        return header, false
    }
    header.kind = Frame_Kind(kind_value)
    header.flags = src[7]
    if header.flags != 0 {
        return header, false
    }
    header.payload_bytes = read_u32(src[8:12])
    header.request_id = read_u64(src[12:20])
    if header_payload_valid(header) {
        return header, true
    }
    return {}, false
}

// Encode one complete request frame into caller-provided storage.
encode_request :: proc(dst: []u8, request: Local_Request) -> (int, bool) {
    payload: [LOCAL_REQUEST_BYTES]u8 = {}
    payload_ok := encode_request_payload(payload[:], request)
    if !payload_ok {
        return 0, false
    }
    header: Wire_Header = {
        magic = WIRE_MAGIC,
        version = WIRE_VERSION,
        kind = .Request,
        flags = 0,
        payload_bytes = LOCAL_REQUEST_BYTES,
        request_id = request.request_id,
    }
    if len(dst) < WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES {
        return 0, false
    }
    written, ok := encode_header(dst, header)
    if !ok {
        return 0, false
    }
    copy(dst[written:], payload[:])
    return written + LOCAL_REQUEST_BYTES, true
}

// Decode one complete request frame from caller-provided storage.
decode_request :: proc(src: []u8) -> (Local_Request, bool) {
    request: Local_Request
    header, ok := decode_header(src)
    if !ok || header.kind != .Request {
        return request, false
    }
    if header.payload_bytes != LOCAL_REQUEST_BYTES ||
        len(src) < WIRE_HEADER_BYTES + LOCAL_REQUEST_BYTES {
        return request, false
    }
    request_ok := decode_request_payload(src[WIRE_HEADER_BYTES:], &request)
    if request_ok {
        request.request_id = header.request_id
    }
    return request, request_ok
}

// Encode one complete reply frame into caller-provided storage.
encode_reply :: proc(dst: []u8, reply: Local_Reply) -> (int, bool) {
    if reply.text_length > u32(MAX_LOCAL_REPLY_PAYLOAD_BYTES) {
        return 0, false
    }
    payload_bytes := LOCAL_REPLY_METADATA_BYTES + int(reply.text_length)
    if len(dst) < WIRE_HEADER_BYTES + payload_bytes {
        return 0, false
    }
    header: Wire_Header = {
        magic = WIRE_MAGIC,
        version = WIRE_VERSION,
        kind = .Reply,
        flags = 0,
        payload_bytes = u32(payload_bytes),
        request_id = reply.request_id,
    }
    written, ok := encode_header(dst, header)
    if !ok {
        return 0, false
    }
    payload := dst[written:written + payload_bytes]
    encode_reply_metadata(payload, reply)
    payload_length := int(reply.text_length)
    for index in 0..<payload_length {
        payload[LOCAL_REPLY_METADATA_BYTES + index] = reply.text[index]
    }
    return written + payload_bytes, true
}

// Decode one complete reply frame from caller-provided storage.
decode_reply :: proc(src: []u8) -> (Local_Reply, bool) {
    reply: Local_Reply
    header, ok := decode_header(src)
    if !ok || header.kind != .Reply {
        return reply, false
    }
    if header.payload_bytes < LOCAL_REPLY_METADATA_BYTES ||
        header.payload_bytes > MAX_WIRE_REPLY_BYTES ||
        len(src) < WIRE_HEADER_BYTES + int(header.payload_bytes) {
        return reply, false
    }
    payload := src[WIRE_HEADER_BYTES:WIRE_HEADER_BYTES + int(header.payload_bytes)]
    decode_reply_metadata(payload, &reply)
    reply.request_id = header.request_id
    payload_length := int(reply.text_length)
    if payload_length > MAX_LOCAL_REPLY_PAYLOAD_BYTES ||
        payload_length != len(payload) - LOCAL_REPLY_METADATA_BYTES {
        return Local_Reply{}, false
    }
    copy(reply.text[:payload_length], payload[LOCAL_REPLY_METADATA_BYTES:])
    return reply, true
}

// Return whether one header's payload follows the frame-kind bounds.
header_payload_valid :: proc(header: Wire_Header) -> bool {
    if header.kind == .Cancel_Request || header.kind == .Endpoint_Busy {
        return header.payload_bytes == 0
    }
    if header.kind == .Request {
        return header.payload_bytes <= MAX_WIRE_REQUEST_BYTES
    }
    return header.payload_bytes <= MAX_WIRE_REPLY_BYTES
}

// Read an unsigned 16-bit value in little-endian wire order.
read_u16 :: proc(src: []u8) -> u16 {
    return u16(src[0]) | u16(src[1]) << 8
}

// Read an unsigned 32-bit value in little-endian wire order.
read_u32 :: proc(src: []u8) -> u32 {
    return u32(src[0]) | u32(src[1]) << 8 |
        u32(src[2]) << 16 | u32(src[3]) << 24
}

// Read an unsigned 64-bit value in little-endian wire order.
read_u64 :: proc(src: []u8) -> u64 {
    low := u64(read_u32(src[0:4]))
    high := u64(read_u32(src[4:8]))
    return low | high << 32
}

// Write an unsigned 16-bit value in little-endian wire order.
write_u16 :: proc(dst: []u8, value: u16) {
    dst[0] = u8(value)
    dst[1] = u8(value >> 8)
}

// Write an unsigned 32-bit value in little-endian wire order.
write_u32 :: proc(dst: []u8, value: u32) {
    dst[0] = u8(value)
    dst[1] = u8(value >> 8)
    dst[2] = u8(value >> 16)
    dst[3] = u8(value >> 24)
}

// Write an unsigned 64-bit value in little-endian wire order.
write_u64 :: proc(dst: []u8, value: u64) {
    write_u32(dst[0:4], u32(value))
    write_u32(dst[4:8], u32(value >> 32))
}

// Encode a fixed request payload without allocating or retaining pointers.
encode_request_payload :: proc(dst: []u8, request: Local_Request) -> bool {
    if len(dst) < LOCAL_REQUEST_BYTES ||
        request.query_length > u16(MAX_QUERY_BYTES) ||
        request.text_length > u16(MAX_VIEW_SOURCE_BYTES) ||
        request.state_text_length > 64 ||
        request.kind_count > u16(MAX_EVENT_PAGE) ||
        request.limit > u32(MAX_ANIMATION_PAGE) ||
        request.max_dimension > 4096 ||
        u8(request.kind) > u8(Tool_Request_Kind.Reload_Runtime) ||
        u8(request.playback_action) > u8(Playback_Action.Show_Completed) ||
        u8(request.viewport) > u8(Viewport_Kind.Top) ||
        u8(request.mime) > u8(View_Content_Mime.Text_Plain) ||
        u8(request.search_action) > u8(Search_Action.Clear) ||
        u8(request.capture_target) > u8(Capture_Target.World) ||
        u8(request.min_level) > u8(Diagnostic_Level.Fatal) ||
        u8(request.builder_control_action) > u8(Builder_Control_Action.Stop_Recording) ||
        u8(request.builder_mode) > u8(Builder_Mode.Circle) ||
        u8(request.builder_tool) > u8(Builder_Mode.Circle) ||
        u8(request.builder_pointer_action) > u8(Builder_Pointer_Action.Drag) ||
        u8(request.dust_action) > u8(Dust_Action.Kick) ||
        u8(request.dust_distribution) > u8(Dust_Distribution.Grid) {
        return false
    }
    if !request_new_fields_valid(request) {
        return false
    }
    for index in 0..<LOCAL_REQUEST_BYTES {
        dst[index] = 0
    }
    encode_request_identity(dst, request)
    encode_request_inline(dst, request)
    encode_request_tail(dst, request)
    encode_request_expansion(dst, request)
    return true
}

// Encode request identity, cursor, and inline text fields.
encode_request_identity :: proc(dst: []u8, request: Local_Request) {
    write_u64(dst[0:8], request.request_id)
    dst[8] = u8(request.kind)
    write_u32(dst[9:13], request.sections)
    encode_cursor(dst[13:29], request.cursor)
    encode_correlation(dst[29:53], request.correlation)
    encode_cursor(dst[53:69], request.after_cursor)
    for index in 0..<int(request.query_length) {
        dst[69 + index] = request.query[index]
    }
    write_u16(dst[325:327], request.query_length)
    for index in 0..<int(request.text_length) {
        dst[327 + index] = request.text[index]
    }
    write_u16(dst[1095:1097], request.text_length)
    for index in 0..<int(request.state_text_length) {
        dst[1097 + index] = request.state_text[index]
    }
    write_u16(dst[1161:1163], request.state_text_length)
}

// Encode fixed inline IDs and bounded event-kind filters.
encode_request_inline :: proc(dst: []u8, request: Local_Request) {
    for index in 0..<16 {
        dst[1163 + index] = request.stable_id[index]
    }
    write_u32(dst[1179:1183], request.offset)
    write_u32(dst[1183:1187], request.limit)
    dst[1187] = request.lane_mask
    write_u16(dst[1188:1190], request.kind_count)
    encode_kind_list(dst[1190:1446], request)
}

// Encode scalar, playback, viewport, and capture tail fields.
encode_request_tail :: proc(dst: []u8, request: Local_Request) {
    write_u64(dst[1446:1454], request.since_sequence)
    dst[1454] = u8(request.min_level)
    write_u16(dst[1455:1457], u16(request.event_kind))
    write_u32(dst[1457:1461], request.timeout_ms)
    dst[1461] = u8(request.playback_action)
    dst[1462] = u8(request.viewport)
    write_f32(dst[1463:1467], request.view_scroll_y)
    write_f32(dst[1467:1471], request.vertical_split_x)
    write_f32(dst[1471:1475], request.horizontal_split_y)
    dst[1475] = u8(request.mime)
    dst[1476] = u8(request.search_action)
    dst[1477] = u8(request.capture_target)
    write_u32(dst[1478:1482], request.max_dimension)
    dst[1482] = transmute(u8)request.viewport_fields
}

// Encode additive Builder, dust, and scene fields after the stable request tail.
encode_request_expansion :: proc(dst: []u8, request: Local_Request) {
    write_u32(dst[1483:1487], request.builder_sections)
    write_u32(dst[1487:1491], request.scene_sections)
    dst[1491] = u8(request.include_baseline)
    dst[1492] = u8(request.builder_control_action)
    dst[1493] = transmute(u8)request.builder_control_fields
    dst[1494] = u8(request.builder_mode)
    dst[1495] = u8(request.builder_tool)
    write_u32(dst[1496:1500], request.builder_palette)
    write_u32(dst[1500:1504], request.builder_brush_size)
    dst[1504] = u8(request.builder_visibility)
    dst[1505] = u8(request.builder_pointer_action)
    dst[1506] = transmute(u8)request.builder_pointer_fields
    write_f32(dst[1507:1511], request.pointer_from_x)
    write_f32(dst[1511:1515], request.pointer_from_y)
    write_f32(dst[1515:1519], request.pointer_to_x)
    write_f32(dst[1519:1523], request.pointer_to_y)
    write_u32(dst[1523:1527], request.pointer_steps)
    dst[1527] = u8(request.dust_action)
    dst[1528] = transmute(u8)request.dust_fields
    dst[1529] = u8(request.dust_distribution)
    write_u32(dst[1530:1534], request.dust_count)
    write_u64(dst[1534:1542], request.dust_seed)
    write_f32(dst[1542:1546], request.dust_x)
    write_f32(dst[1546:1550], request.dust_y)
    write_f32(dst[1550:1554], request.dust_radius)
}

// Decode a fixed request payload and reject truncated or oversize values.
decode_request_payload :: proc(src: []u8, request: ^Local_Request) -> bool {
    if len(src) < LOCAL_REQUEST_BYTES {
        return false
    }
    request^ = {}
    request.request_id = read_u64(src[0:8])
    kind_value := src[8]
    if kind_value > u8(Tool_Request_Kind.Reload_Runtime) {
        return false
    }
    request.kind = Tool_Request_Kind(kind_value)
    request.sections = read_u32(src[9:13])
    decode_cursor(src[13:29], &request.cursor)
    decode_correlation(src[29:53], &request.correlation)
    decode_cursor(src[53:69], &request.after_cursor)
    request.query_length = read_u16(src[325:327])
    if request.query_length > u16(MAX_QUERY_BYTES) {
        return false
    }
    copy(request.query[:int(request.query_length)],
        src[69:69 + int(request.query_length)])
    request.text_length = read_u16(src[1095:1097])
    if request.text_length > u16(MAX_VIEW_SOURCE_BYTES) {
        return false
    }
    copy(request.text[:int(request.text_length)],
        src[327:327 + int(request.text_length)])
    decode_request_tail(src, request)
    if !decode_request_expansion(src, request) {
        return false
    }
    return request_new_fields_valid(request^)
}

// Decode the bounded scalar and enum tail of a fixed request payload.
decode_request_tail :: proc(src: []u8, request: ^Local_Request) {
    request.state_text_length = read_u16(src[1161:1163])
    if request.state_text_length > 64 {
        request.state_text_length = 64
    }
    copy(request.state_text[:int(request.state_text_length)],
        src[1097:1097 + int(request.state_text_length)])
    copy(request.stable_id[:], src[1163:1179])
    request.offset = read_u32(src[1179:1183])
    request.limit = read_u32(src[1183:1187])
    request.lane_mask = src[1187]
    request.kind_count = read_u16(src[1188:1190])
    if request.kind_count > u16(MAX_EVENT_PAGE) {
        request.kind_count = u16(MAX_EVENT_PAGE)
    }
    decode_kind_list(src[1190:1446], request)
    request.since_sequence = read_u64(src[1446:1454])
    level_value := src[1454]
    if level_value <= u8(Diagnostic_Level.Fatal) {
        request.min_level = Diagnostic_Level(level_value)
    }
    kind_value := read_u16(src[1455:1457])
    request.event_kind = evidence_trace.Kind(kind_value)
    request.timeout_ms = read_u32(src[1457:1461])
    decode_request_actions(src, request)
}

// Decode bounded action, viewport, and capture enums from a request.
decode_request_actions :: proc(src: []u8, request: ^Local_Request) {
    playback_value := src[1461]
    if playback_value <= u8(Playback_Action.Show_Completed) {
        request.playback_action = Playback_Action(playback_value)
    }
    viewport_value := src[1462]
    if viewport_value <= u8(Viewport_Kind.Top) {
        request.viewport = Viewport_Kind(viewport_value)
    }
    request.view_scroll_y = read_f32(src[1463:1467])
    request.vertical_split_x = read_f32(src[1467:1471])
    request.horizontal_split_y = read_f32(src[1471:1475])
    mime_value := src[1475]
    if mime_value <= u8(View_Content_Mime.Text_Plain) {
        request.mime = View_Content_Mime(mime_value)
    }
    search_value := src[1476]
    if search_value <= u8(Search_Action.Clear) {
        request.search_action = Search_Action(search_value)
    }
    target_value := src[1477]
    if target_value <= u8(Capture_Target.World) {
        request.capture_target = Capture_Target(target_value)
    }
    request.max_dimension = read_u32(src[1478:1482])
    request.viewport_fields = transmute(Viewport_Fields)(src[1482] & 0x0f)
}

// Decode additive Builder, dust, and scene fields from their stable offsets.
decode_request_expansion :: proc(src: []u8, request: ^Local_Request) -> bool {
    request.builder_sections = read_u32(src[1483:1487])
    request.scene_sections = read_u32(src[1487:1491])
    request.include_baseline = src[1491] != 0
    if !decode_builder_expansion(src, request) ||
        !decode_pointer_expansion(src, request) ||
        !decode_dust_expansion(src, request) {
        return false
    }
    return true
}

// Decode Builder control values and reject invalid action or mode enums.
decode_builder_expansion :: proc(
    src: []u8, request: ^Local_Request) -> bool {
    control_value := src[1492]
    mode_value := src[1494]
    tool_value := src[1495]
    if control_value > u8(Builder_Control_Action.Stop_Recording) ||
        mode_value > u8(Builder_Mode.Circle) ||
        tool_value > u8(Builder_Mode.Circle) {
        return false
    }
    request.builder_control_action = Builder_Control_Action(control_value)
    request.builder_control_fields =
        transmute(Builder_Control_Fields)(src[1493] & 0x1f)
    request.builder_mode = Builder_Mode(mode_value)
    request.builder_tool = Builder_Mode(tool_value)
    request.builder_palette = read_u32(src[1496:1500])
    request.builder_brush_size = read_u32(src[1500:1504])
    request.builder_visibility = src[1504] != 0
    return true
}

// Decode one bounded board-pointer payload.
decode_pointer_expansion :: proc(
    src: []u8, request: ^Local_Request) -> bool {
    pointer_value := src[1505]
    if pointer_value > u8(Builder_Pointer_Action.Drag) {
        return false
    }
    request.builder_pointer_action = Builder_Pointer_Action(pointer_value)
    request.builder_pointer_fields = transmute(Builder_Pointer_Fields)(src[1506] & 0x07)
    request.pointer_from_x = read_f32(src[1507:1511])
    request.pointer_from_y = read_f32(src[1511:1515])
    request.pointer_to_x = read_f32(src[1515:1519])
    request.pointer_to_y = read_f32(src[1519:1523])
    request.pointer_steps = read_u32(src[1523:1527])
    return true
}

// Decode one bounded dust payload and reject invalid action enums.
decode_dust_expansion :: proc(
    src: []u8, request: ^Local_Request) -> bool {
    dust_action_value := src[1527]
    distribution_value := src[1529]
    if dust_action_value > u8(Dust_Action.Kick) ||
        distribution_value > u8(Dust_Distribution.Grid) {
        return false
    }
    request.dust_action = Dust_Action(dust_action_value)
    request.dust_fields = transmute(Dust_Fields)(src[1528] & 0x1f)
    request.dust_distribution = Dust_Distribution(distribution_value)
    request.dust_count = read_u32(src[1530:1534])
    request.dust_seed = read_u64(src[1534:1542])
    request.dust_x = read_f32(src[1542:1546])
    request.dust_y = read_f32(src[1546:1550])
    request.dust_radius = read_f32(src[1550:1554])
    return true
}

// Validate additive payload bounds without allocating or changing wire offsets.
request_new_fields_valid :: proc(request: Local_Request) -> bool {
    if request.builder_sections & ~u32(127) != 0 ||
        request.scene_sections & ~u32(15) != 0 ||
        request.builder_palette > 3 ||
        (request.builder_brush_size != 0 &&
            (request.builder_brush_size < 1 || request.builder_brush_size > 20)) ||
        (request.pointer_steps != 0 &&
            (request.pointer_steps < 1 || request.pointer_steps > 32)) ||
        request.dust_count > 1 * 1024 * 1024 {
        return false
    }
    if !finite_f32(request.pointer_from_x) ||
        !finite_f32(request.pointer_from_y) ||
        !finite_f32(request.pointer_to_x) ||
        !finite_f32(request.pointer_to_y) ||
        !finite_f32(request.dust_x) ||
        !finite_f32(request.dust_y) ||
        !finite_f32(request.dust_radius) {
        return false
    }
    if request.pointer_from_x < -0.25 || request.pointer_from_x > 1.25 ||
        request.pointer_from_y < -0.25 || request.pointer_from_y > 1.25 ||
        request.pointer_to_x < -0.25 || request.pointer_to_x > 1.25 ||
        request.pointer_to_y < -0.25 || request.pointer_to_y > 1.25 ||
        request.dust_x < 0 || request.dust_x > 1 ||
        request.dust_y < 0 || request.dust_y > 1 ||
        request.dust_radius < 0 || request.dust_radius > 1 {
        return false
    }
    return true
}

// Return whether one float is finite and representable in protocol state.
finite_f32 :: proc(value: f32) -> bool {
    return !math.is_nan(value) && !math.is_inf(value)
}

// Encode cursor identity fields in their fixed 16-byte wire layout.
encode_cursor :: proc(dst: []u8, cursor: Cursor) {
    write_u64(dst[0:8], cursor.instance_id)
    write_u64(dst[8:16], cursor.sequence)
}

// Decode cursor identity fields from their fixed wire layout.
decode_cursor :: proc(src: []u8, cursor: ^Cursor) {
    cursor.instance_id = read_u64(src[0:8])
    cursor.sequence = read_u64(src[8:16])
}

// Encode exact correlation identity in its fixed 24-byte wire layout.
encode_correlation :: proc(dst: []u8, correlation: Correlation_Identity) {
    dst[0] = u8(correlation.kind)
    for index in 1..<8 {
        dst[index] = 0
    }
    write_u64(dst[8:16], correlation.id)
    write_u64(dst[16:24], correlation.generation)
}

// Decode exact correlation identity from its fixed wire layout.
decode_correlation :: proc(src: []u8, correlation: ^Correlation_Identity) {
    correlation.kind = evidence_trace.Correlation_Kind(src[0])
    correlation.id = read_u64(src[8:16])
    correlation.generation = read_u64(src[16:24])
}

// Encode bounded trace-kind filters with zero-filled unused entries.
encode_kind_list :: proc(dst: []u8, request: Local_Request) {
    for index in 0..<MAX_EVENT_PAGE {
        start := index * 2
        if index < int(request.kind_count) {
            write_u16(dst[start:start + 2], u16(request.kinds[index]))
        } else {
            dst[start] = 0
            dst[start + 1] = 0
        }
    }
}

// Decode a bounded trace-kind filter list.
decode_kind_list :: proc(src: []u8, request: ^Local_Request) {
    for index in 0..<int(request.kind_count) {
        start := index * 2
        request.kinds[index] = read_u16(src[start:start + 2])
    }
}

// Write one 32-bit IEEE float in little-endian wire order.
write_f32 :: proc(dst: []u8, value: f32) {
    write_u32(dst, transmute(u32)value)
}

// Read one 32-bit IEEE float in little-endian wire order.
read_f32 :: proc(src: []u8) -> f32 {
    return transmute(f32)read_u32(src)
}

// Encode reply metadata into the fixed prefix of a reply payload.
encode_reply_metadata :: proc(dst: []u8, reply: Local_Reply) {
    for index in 0..<LOCAL_REPLY_METADATA_BYTES {
        dst[index] = 0
    }
    write_u64(dst[0:8], reply.request_id)
    dst[8] = u8(reply.tool)
    dst[9] = u8(reply.error)
    dst[10] = u8(reply.status)
    encode_cursor(dst[11:27], reply.cursor)
    encode_correlation(dst[27:51], reply.correlation)
    write_u64(dst[51:59], reply.fixed_step)
    write_u64(dst[59:67], reply.observation_sequence)
    write_u64(dst[67:75], reply.presented_frame)
    write_u32(dst[75:79], reply.width)
    write_u32(dst[79:83], reply.height)
    write_u32(dst[83:87], reply.dropped_count)
    write_u64(dst[87:95], reply.next_sequence)
    write_u32(dst[95:99], reply.text_length)
    write_u32(dst[99:103], reply.capture_byte_count)
    dst[103] = u8(reply.detail)
}

// Decode reply metadata from the fixed prefix of a reply payload.
decode_reply_metadata :: proc(src: []u8, reply: ^Local_Reply) {
    reply^ = {}
    reply.request_id = read_u64(src[0:8])
    tool_value := src[8]
    if tool_value <= u8(Tool_Request_Kind.Reload_Runtime) {
        reply.tool = Tool_Request_Kind(tool_value)
    }
    error_value := src[9]
    if error_value <= u8(Error_Code.Internal_Failure) {
        reply.error = Error_Code(error_value)
    }
    status_value := src[10]
    if status_value <= u8(Reply_Status.Evidence_Gap) {
        reply.status = Reply_Status(status_value)
    }
    decode_cursor(src[11:27], &reply.cursor)
    decode_correlation(src[27:51], &reply.correlation)
    reply.fixed_step = read_u64(src[51:59])
    reply.observation_sequence = read_u64(src[59:67])
    reply.presented_frame = read_u64(src[67:75])
    reply.width = read_u32(src[75:79])
    reply.height = read_u32(src[79:83])
    reply.dropped_count = read_u32(src[83:87])
    reply.next_sequence = read_u64(src[87:95])
    reply.text_length = read_u32(src[95:99])
    reply.capture_byte_count = read_u32(src[99:103])
    detail_value := src[103]
    if detail_value <= u8(Error_Detail.Reload_In_Progress) {
        reply.detail = Error_Detail(detail_value)
    }
}

