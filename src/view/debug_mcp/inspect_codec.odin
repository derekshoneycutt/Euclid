package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import trace "../../evidence/trace"
import live_events "../../debug_mcp/live_events"
import diagnostics "../../diagnostics"
import bridgemodel "../../bridge/model"
import uuid "core:encoding/uuid"
import log "core:log"

// Resolve a positive page limit against one fixed MCP maximum.
inspect_page_limit :: proc(limit: u32, maximum: int) -> int {
    resolved := int(limit)
    if resolved <= 0 || resolved > maximum {
        return maximum
    }
    return resolved
}

// Append UTF-8 text without exceeding fixed Local_Reply text storage.
inspect_text_append :: proc(reply: ^protocol.Local_Reply, text: string) {
    remaining := len(reply.text) - int(reply.text_length)
    length := len(text)
    if length > remaining {
        length = remaining
    }
    copy(reply.text[int(reply.text_length):], transmute([]u8)text[:length])
    reply.text_length += u32(length)
}

// Append fixed bytes after a label without exceeding reply storage.
inspect_bytes_append :: proc(
    reply: ^protocol.Local_Reply, label: string, bytes: []u8) {
    inspect_text_append(reply, label)
    remaining := len(reply.text) - int(reply.text_length)
    length := len(bytes)
    if length > remaining {
        length = remaining
    }
    copy(reply.text[int(reply.text_length):], bytes[:length])
    reply.text_length += u32(length)
}

// Append one unsigned decimal integer to fixed reply text.
inspect_u64_append :: proc(
    reply: ^protocol.Local_Reply, label: string, value: u64) {
    inspect_text_append(reply, label)
    digits: [20]u8
    count := 0
    remaining := value
    if remaining == 0 {
        digits[0] = '0'
        count = 1
    } else {
        for remaining > 0 {
            digits[count] = u8('0' + remaining % 10)
            remaining /= 10
            count += 1
        }
    }
    for index in 0..<count {
        if int(reply.text_length) >= len(reply.text) {
            break
        }
        reply.text[int(reply.text_length)] = digits[count - index - 1]
        reply.text_length += 1
    }
}

// Append one signed integer to fixed reply text.
inspect_int_append :: proc(
    reply: ^protocol.Local_Reply, label: string, value: int) {
    inspect_text_append(reply, label)
    if value < 0 {
        inspect_text_append(reply, "-")
        inspect_u64_append(reply, "", u64(-value))
    } else {
        inspect_u64_append(reply, "", u64(value))
    }
}

// Append one signed 64-bit integer to fixed reply text.
inspect_i64_append :: proc(
    reply: ^protocol.Local_Reply, label: string, value: i64) {
    inspect_text_append(reply, label)
    if value < 0 {
        inspect_text_append(reply, "-")
        inspect_u64_append(reply, "", u64(-value))
    } else {
        inspect_u64_append(reply, "", u64(value))
    }
}

// Append textual true or false to fixed reply text.
inspect_bool_append :: proc(
    reply: ^protocol.Local_Reply, label: string, value: bool) {
    inspect_text_append(reply, label)
    if value {
        inspect_text_append(reply, "true")
    } else {
        inspect_text_append(reply, "false")
    }
}

// Copy an offset-limited authored animation page into fixed reply text.
inspect_copy_animation_page :: proc(
    reply: ^protocol.Local_Reply,
    interface: ^bridgemodel.Euclid_Julia_Interface,
    offset: int,
    limit: int,
    query: []u8) -> int {
    admitted := 0
    copied := 0
    node := interface.animation_head
    for node != nil {
        if inspect_animation_matches(node, query) {
            if admitted >= offset && copied < limit {
                inspect_append_animation(reply, node)
                copied += 1
            }
            admitted += 1
        }
        node = node.next_in_registry
    }
    return copied
}

// Match one animation name against an ASCII case-insensitive substring.
inspect_animation_matches :: proc(
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface,
    query: []u8) -> bool {
    if animation == nil {
        return false
    }
    if len(query) == 0 {
        return true
    }
    name := animation.name
    if len(query) > len(name) {
        return false
    }
    for start in 0..=len(name) - len(query) {
        matched := true
        for index in 0..<len(query) {
            if inspect_ascii_lower(name[start + index]) !=
               inspect_ascii_lower(query[index]) {
                matched = false
                break
            }
        }
        if matched {
            return true
        }
    }
    return false
}

// Lowercase one ASCII byte for bounded query matching.
inspect_ascii_lower :: proc(byte: u8) -> u8 {
    if byte >= 'A' && byte <= 'Z' {
        return byte + ('a' - 'A')
    }
    return byte
}

// Append one PARENT/NAME stable-ID animation row.
inspect_append_animation :: proc(
    reply: ^protocol.Local_Reply,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) {
    if reply.text_length > 0 {
        inspect_text_append(reply, "\n")
    }
    if animation.parent != nil {
        inspect_text_append(reply, animation.parent.name)
        inspect_text_append(reply, "/")
    }
    inspect_text_append(reply, animation.name)
    uuid_buffer: [36]u8
    id_text := uuid.to_string(animation.stable_id, uuid_buffer[:])
    inspect_text_append(reply, " id=")
    inspect_bytes_append(reply, "", transmute([]u8)id_text)
    if animation.is_selected {
        inspect_text_append(reply, " selected=true")
    } else {
        inspect_text_append(reply, " selected=false")
    }
}

// Map one protocol lane mask to the live-event lane set.
inspect_lane_set :: proc(mask: u8) -> live_events.Lane_Set {
    if mask == 0 {
        return live_events.ALL_LANES
    }
    lanes: live_events.Lane_Set
    if mask & 1 != 0 {
        lanes += {.Lifecycle}
    }
    if mask & 2 != 0 {
        lanes += {.Domain}
    }
    if mask & 4 != 0 {
        lanes += {.Transport}
    }
    if mask & 8 != 0 {
        lanes += {.Presentation}
    }
    if mask & 16 != 0 {
        lanes += {.Scenario}
    }
    if mask & 32 != 0 {
        lanes += {.Diagnostic}
    }
    return lanes
}

// Copy fixed kind filters from a Local_Request.
inspect_copy_kinds :: proc(
    destination: []trace.Kind,
    request: protocol.Local_Request) {
    for index in 0..<len(destination) {
        destination[index] = trace.Kind(request.kinds[index])
    }
}

// Map one protocol diagnostic minimum to a logger level.
inspect_min_level :: proc(level: protocol.Diagnostic_Level) -> log.Level {
    switch level {
    case .Warn:
        return .Warning
    case .Error:
        return .Error
    case .Fatal:
        return .Fatal
    }
    return .Warning
}

// Append one compact live-event line to fixed reply text.
inspect_append_event :: proc(
    reply: ^protocol.Local_Reply,
    event: trace.Event) {
    inspect_text_append(reply, "\nsequence=")
    inspect_u64_append(reply, "", event.sequence)
    inspect_text_append(reply, " kind=")
    inspect_text_append(reply, trace.kind_name(event.kind))
    inspect_text_append(reply, " lane=")
    inspect_text_append(reply, trace.lane_name(event.lane))
    if event.correlation_kind != .None {
        names := trace.CORRELATION_KIND_NAMES
        inspect_text_append(reply, " correlation=")
        inspect_text_append(reply, names[event.correlation_kind])
        inspect_u64_append(reply, ":", event.correlation)
        inspect_u64_append(reply, ":", event.generation)
    }
    inspect_u64_append(reply, " tick=", event.tick)
    if event.kind == .Dust_Emission_Committed {
        inspect_u64_append(reply, " requested=", u64(event.payload.counts.first))
        inspect_u64_append(reply, " emitted=", u64(event.payload.counts.second))
    }
}

// Return the MCP min_level spelling for one logger level.
inspect_level_name :: proc(level: log.Level) -> string {
    switch level {
    case .Debug:
        return "debug"
    case .Info:
        return "info"
    case .Warning:
        return "warn"
    case .Error:
        return "error"
    case .Fatal:
        return "fatal"
    }
    return "unknown"
}

// Append one compact UTF-8 diagnostic record to fixed reply text.
inspect_append_diagnostic :: proc(
    reply: ^protocol.Local_Reply,
    record: diagnostics.Diagnostic_Record) {
    inspect_text_append(reply, "\nsequence=")
    inspect_u64_append(reply, "", record.sequence)
    inspect_text_append(reply, " level=")
    inspect_text_append(reply, inspect_level_name(record.level))
    inspect_u64_append(reply, " thread=", u64(record.thread_id))
    inspect_int_append(reply, " line=", record.line)
    file: [diagnostics.DIAGNOSTIC_FILE_CAPACITY]u8
    file_length := record.file_length
    if file_length > len(file) {
        file_length = len(file)
    }
    for index in 0..<file_length {
        file[index] = record.file[index]
    }
    inspect_bytes_append(reply, " file=", file[:file_length])
    inspect_text_append(reply, " message=")
    message: [diagnostics.DIAGNOSTIC_TEXT_CAPACITY]u8
    message_length := record.message_length
    if message_length > len(message) {
        message_length = len(message)
    }
    for index in 0..<message_length {
        message[index] = record.message[index]
    }
    inspect_bytes_append(reply, "", message[:message_length])
}
