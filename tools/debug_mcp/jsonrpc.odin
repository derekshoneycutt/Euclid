package main

import "core:encoding/json"
import "core:mem"
import "core:strconv"
import "core:time"
import endpoint "../../src/debug_mcp/endpoint"
import protocol "../../src/debug_mcp/protocol"

ADAPTER_STDIN_CAPACITY :: 64 * 1024
ADAPTER_STDOUT_CAPACITY :: 12 * 1024 * 1024

Json_Rpc_Request :: struct {
    method: [128]u8,
    method_length: int,
    id_present: bool,
    id_is_string: bool,
    id: [128]u8,
    id_length: int,
    protocol: [32]u8,
    protocol_length: int,
    params: []u8,
}

ADAPTER_QUEUE_CAPACITY :: 8

// One validated tools/call awaiting the single in-flight IPC slot.
Queued_Call :: struct {
    rpc: Json_Rpc_Request,
    wire: protocol.Local_Request,
}

Adapter_Workspace :: struct {
    stdin_buffer: [ADAPTER_STDIN_CAPACITY]u8,
    ipc_rx: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REPLY_BYTES]u8,
    ipc_tx: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REQUEST_BYTES]u8,
    png_bytes: [protocol.MAX_CAPTURE_PNG_BYTES]u8,
    stdout_json: [ADAPTER_STDOUT_CAPACITY]u8,
    response_length: int,
    endpoint_path: [4096]u8,
    endpoint_path_length: int,
    endpoint_client: endpoint.Client,
    connected: bool,
    next_request_id: u64,
    active_request_id: u64,
    active_cancelled: bool,
    call_queue: [ADAPTER_QUEUE_CAPACITY]Queued_Call,
    queue_head: int,
    queue_count: int,
    pending_rpc: Json_Rpc_Request,
    pending_tool: protocol.Tool_Request_Kind,
    request_started: time.Tick,
}

// Parse and validate the envelope, keeping borrowed parameters only for this line.
jsonrpc_parse_request :: proc(input: []u8, request: ^Json_Rpc_Request) -> bool {
    if !json.is_valid(input, .JSON, true) {
        return false
    }
    request^ = {}
    version: [8]u8
    length, valid := jsonrpc_extract_string(input, "jsonrpc", version[:])
    if !valid || string(version[:length]) != "2.0" {
        return false
    }
    request.method_length, valid =
        jsonrpc_extract_string(input, "method", request.method[:])
    if !valid || request.method_length == 0 {
        return false
    }
    if id := jsonrpc_member(input, "id"); id.kind != .Invalid {
        request.id_length, valid = jsonrpc_decode_id(id, request.id[:])
        if !valid {
            return false
        }
        request.id_present = true
        request.id_is_string = id.kind == .String
    }
    request.params = jsonrpc_object(input, "params")
    request.protocol_length, _ =
        jsonrpc_extract_string(request.params, "protocolVersion", request.protocol[:])
    return true
}

// Find a direct object member, never searching strings or nested objects for keys.
jsonrpc_member :: proc(input: []u8, key: string) -> json.Token {
    tokenizer := json.make_tokenizer(string(input), .JSON, true)
    opening, err := json.get_token(&tokenizer)
    if err != nil || opening.kind != .Open_Brace {
        return {}
    }
    for {
        name, name_err := json.get_token(&tokenizer)
        colon, colon_err := json.get_token(&tokenizer)
        if name_err != nil || colon_err != nil ||
            name.kind != .String || colon.kind != .Colon {
            return {}
        }
        value, value_err := json.get_token(&tokenizer)
        if value_err != nil {
            return {}
        }
        if jsonrpc_key_matches(name, key) {
            return value
        }
        jsonrpc_skip_container(&tokenizer, value)
        separator, separator_err := json.get_token(&tokenizer)
        if separator_err != nil || separator.kind != .Comma {
            return {}
        }
    }
}

// Compare object keys after decoding JSON escapes.
jsonrpc_key_matches :: proc(token: json.Token, key: string) -> bool {
    buffer: [128]u8
    size, valid := jsonrpc_decode_string(token, buffer[:])
    return valid && string(buffer[:size]) == key
}

// Skip one nested container and return the byte position after its closing token.
jsonrpc_skip_container :: proc(tokenizer: ^json.Tokenizer, opening: json.Token) -> int {
    if opening.kind != .Open_Brace && opening.kind != .Open_Bracket {
        return opening.offset + len(opening.text)
    }
    depth := 1
    for depth > 0 {
        token, err := json.get_token(tokenizer)
        if err != nil || token.kind == .EOF {
            return 0
        }
        #partial switch token.kind {
        case .Open_Brace, .Open_Bracket:
            depth += 1
        case .Close_Brace, .Close_Bracket:
            depth -= 1
        }
        if depth == 0 {
            return token.offset + len(token.text)
        }
    }
    return 0
}

// Borrow a complete container value from the current input line.
jsonrpc_container :: proc(input: []u8, key: string, kind: json.Token_Kind) -> []u8 {
    opening := jsonrpc_member(input, key)
    if opening.kind != kind {
        return nil
    }
    tokenizer := json.make_tokenizer(string(input[opening.offset:]), .JSON, true)
    first, _ := json.get_token(&tokenizer)
    length := jsonrpc_skip_container(&tokenizer, first)
    return input[opening.offset:opening.offset + length]
}

// Borrow the named object without copying its contents.
jsonrpc_object :: proc(input: []u8, key: string) -> []u8 {
    return jsonrpc_container(input, key, .Open_Brace)
}

// Return whether one immediate object member is present with any JSON value.
jsonrpc_present :: proc(input: []u8, key: string) -> bool {
    return jsonrpc_member(input, key).kind != .Invalid
}

// Visit each string element of one immediate array member in order.
// Returns false for a missing or non-array member, any non-string or overlong
// element, or the first element the visitor rejects.
jsonrpc_array_strings :: proc(
    input: []u8, key: string, data: rawptr,
    visit: proc(data: rawptr, value: string) -> bool) -> bool {
    array := jsonrpc_container(input, key, .Open_Bracket)
    tokenizer := json.make_tokenizer(string(array), .JSON, true)
    opening, err := json.get_token(&tokenizer)
    if err != nil || opening.kind != .Open_Bracket {
        return false
    }
    for {
        token, token_error := json.get_token(&tokenizer)
        if token_error != nil || token.kind == .EOF {
            return false
        }
        #partial switch token.kind {
        case .Close_Bracket:
            return true
        case .Comma:
            continue
        }
        buffer: [128]u8
        length, valid := jsonrpc_decode_string(token, buffer[:])
        if !valid || !visit(data, string(buffer[:length])) {
            return false
        }
    }
}

// Decode one bounded JSON string through a caller-stack-only arena.
jsonrpc_decode_string :: proc(token: json.Token, destination: []u8) -> (int, bool) {
    if token.kind != .String || len(token.text) > 6 * len(destination) + 2 {
        return 0, false
    }
    scratch: [8192]u8
    arena: mem.Arena
    mem.arena_init(&arena, scratch[:])
    value, err := json.unquote_string(token, .JSON, mem.arena_allocator(&arena))
    if err != nil || len(value) > len(destination) {
        return 0, false
    }
    return copy(destination, transmute([]u8)value), true
}

// Extract a bounded JSON string from the immediate object.
jsonrpc_extract_string :: proc(input: []u8, key: string, output: []u8) -> (int, bool) {
    return jsonrpc_decode_string(jsonrpc_member(input, key), output)
}

// Decode string IDs or retain the exact numeric/null JSON representation.
jsonrpc_decode_id :: proc(token: json.Token, output: []u8) -> (int, bool) {
    if token.kind == .String {
        return jsonrpc_decode_string(token, output)
    }
    if (token.kind != .Integer && token.kind != .Float && token.kind != .Null) ||
        len(token.text) > len(output) {
        return 0, false
    }
    return copy(output, transmute([]u8)token.text), true
}

// Parse exactly one JSON integer without truncating or wrapping.
jsonrpc_extract_u64 :: proc(input: []u8, key: string) -> (u64, bool) {
    token := jsonrpc_member(input, key)
    if token.kind != .Integer {
        return 0, false
    }
    return strconv.parse_u64_of_base(token.text, 10)
}

// Parse one integer only when it fits the smaller wire type.
jsonrpc_extract_u32 :: proc(input: []u8, key: string) -> (u32, bool) {
    value, valid := jsonrpc_extract_u64(input, key)
    if !valid || value > u64(max(u32)) {
        return 0, false
    }
    return u32(value), true
}

// Parse exactly one JSON boolean, rejecting numbers, strings and null.
jsonrpc_extract_bool :: proc(input: []u8, key: string) -> (bool, bool) {
    token := jsonrpc_member(input, key)
    #partial switch token.kind {
    case .True:
        return true, true
    case .False:
        return false, true
    }
    return false, false
}

// Parse a signed or fractional JSON number into the viewport wire type.
jsonrpc_extract_f32 :: proc(input: []u8, key: string) -> (f32, bool) {
    token := jsonrpc_member(input, key)
    if token.kind != .Float && token.kind != .Integer {
        return 0, false
    }
    return strconv.parse_f32(token.text)
}

// Copy a bounded constant payload into the fixed stdout workspace.
jsonrpc_copy_response :: proc(workspace: ^Adapter_Workspace, response: string) -> bool {
    if workspace == nil || len(response) == 0 ||
        len(response) > len(workspace.stdout_json) {
        return false
    }
    copy(workspace.stdout_json[:], transmute([]u8)response)
    return true
}
