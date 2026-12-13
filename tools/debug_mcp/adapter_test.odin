#+test
package main

import "core:testing"
import "core:strings"
import "core:os"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:time"
import protocol "../../src/debug_mcp/protocol"
import endpoint "../../src/debug_mcp/endpoint"
import trace "../../src/evidence/trace"

// Verify initialization negotiates the two supported MCP protocol versions.
@(test)
adapter_initialize_is_local :: proc(t: ^testing.T) {
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace)
    request: Json_Rpc_Request
    input_text := `{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}`
    input := transmute([]u8)input_text
    testing.expect(t, jsonrpc_parse_request(input, &request))
    testing.expect(t, string(request.method[:request.method_length]) == "initialize")
    testing.expect(t, jsonrpc_copy_response(workspace,
        "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2025-11-25\"}}"))
    negotiated: Json_Rpc_Request
    negotiated_text := `{"jsonrpc":"2.0","id":"abc","method":"initialize","params":{"protocolVersion":"2024-11-05"}}`
    testing.expect(t, jsonrpc_parse_request(transmute([]u8)negotiated_text, &negotiated))
    testing.expect(t, negotiated.id_present)
    testing.expect(t, negotiated.id_is_string)
    testing.expect(t,
        string(negotiated.protocol[:negotiated.protocol_length]) == "2024-11-05")
}

// Verify ping and the compact expanded tools/list remain available without Euclid.
@(test)
adapter_ping_and_tools_list_are_local :: proc(t: ^testing.T) {
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace, context.allocator)
    ping: Json_Rpc_Request
    ping_text := `{"jsonrpc":"2.0","id":1,"method":"ping"}`
    testing.expect(t, jsonrpc_parse_request(transmute([]u8)ping_text, &ping))
    testing.expect(t, string(ping.method[:ping.method_length]) == "ping")
    written := 0
    testing.expect(t, append_tools_list(workspace, &written))
    listed := workspace.stdout_json[:written]
    testing.expect(t, json.is_valid(listed, .JSON, true))
    testing.expect(t, !strings.contains(string(listed), "\n"))
    testing.expect(t, !strings.contains(string(listed), "@"))
}

// Verify malformed JSON-RPC routing fields are rejected.
@(test)
adapter_rejects_malformed_and_unknown_methods :: proc(t: ^testing.T) {
    request: Json_Rpc_Request
    malformed_text := `{"method":`
    testing.expect(t, !jsonrpc_parse_request(transmute([]u8)malformed_text, &request))
    malformed_text_2 := `{"jsonrpc":"2.0","id":1}`
    testing.expect(t, !jsonrpc_parse_request(transmute([]u8)malformed_text_2, &request))
    line_text := "one\ntwo"
    testing.expect(t, bounded_stdin_line(transmute([]u8)line_text) == 3)
    unknown_text := `{"jsonrpc":"2.0","id":42,"method":"missing"}`
    unknown: Json_Rpc_Request
    testing.expect(t, jsonrpc_parse_request(transmute([]u8)unknown_text, &unknown))
    testing.expect(t, unknown.id_present)
    testing.expect(t, !unknown.id_is_string)
    testing.expect(t, unknown.id_length == 2)
}

// Verify every tool is advertised with the shared argument vocabularies.
@(test)
adapter_tools_have_all_annotations :: proc(t: ^testing.T) {
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace, context.allocator)
    written := 0
    testing.expect(t, append_tools_list(workspace, &written))
    listed := string(workspace.stdout_json[:written])
    names: []string = {
        "get_state", "list_animations", "read_events", "read_diagnostics",
        "wait_event", "wait_state", "select_animation", "control_playback",
        "set_viewport", "set_view_content", "search_library",
        "capture_screenshot", "inspect_builder", "control_builder",
        "builder_pointer", "control_dust", "inspect_scene", "reload_runtime",
    }
    for name in names {
        testing.expect(t, strings.contains(listed, name))
    }
    expected: []string = {
        `"enum":["pause_simulation","resume_simulation","pause_construction",`,
        `"enum":["oblique","top"]`,
        `"enum":["window","world"]`,
        `"enum":["warn","error","fatal"]`,
        `"construction_paused"`,
        `"animation.selected"`,
        `"enum":["lifecycle","domain","transport","presentation","scenario","diagnostic"]`,
        `"openWorldHint":false`,
    }
    for fragment in expected {
        testing.expect(t, strings.contains(listed, fragment))
    }
}

// Verify every advertised enum value is accepted by its argument builder.
@(test)
adapter_advertised_values_build :: proc(t: ^testing.T) {
    request: protocol.Local_Request
    buffer: [256]u8
    for action in protocol.PLAYBACK_ACTION_NAMES {
        input := fmt.bprint(buffer[:], `{"name":"control_playback","arguments":{"action":"`, action, `"}}`, sep = "")
        adapter_test_expect_built(t, input, &request)
    }
    for section in protocol.STATE_SECTION_NAMES {
        input := fmt.bprint(buffer[:], `{"name":"get_state","arguments":{"sections":["`, section, `"]}}`, sep = "")
        adapter_test_expect_built(t, input, &request)
    }
    for target in protocol.CAPTURE_TARGET_NAMES {
        input := fmt.bprint(buffer[:], `{"name":"capture_screenshot","arguments":{"target":"`, target, `"}}`, sep = "")
        adapter_test_expect_built(t, input, &request)
    }
}

// Expect one tools/call params object to build, reporting the message otherwise.
adapter_test_expect_built :: proc(
    t: ^testing.T, input: string, request: ^protocol.Local_Request) {
    built := build_tool_request(transmute([]u8)input, request)
    testing.expectf(t, built.status == .Built, "%s: %s", input, built.message)
}

// Verify unknown tools and invalid values are rejected with actionable messages.
@(test)
adapter_rejects_invalid_arguments :: proc(t: ^testing.T) {
    cases: []struct {
        input: string,
        status: Tool_Build_Status,
        fragment: string,
    } = {
        {
            input = `{"name":"nope","arguments":{}}`,
            status = .Unknown_Tool,
            fragment = "",
        },
        {
            input = `{"name":"get_state","arguments":{"sections":["bogus"]}}`,
            status = .Invalid_Params,
            fragment = "summary, runtime",
        },
        {
            input = `{"name":"read_diagnostics","arguments":{"min_level":"info"}}`,
            status = .Invalid_Params,
            fragment = "warn, error, fatal",
        },
        {
            input = `{"name":"set_viewport","arguments":{"inspection_view":"x"}}`,
            status = .Invalid_Params,
            fragment = "oblique, top",
        },
        {
            input = `{"name":"set_viewport","arguments":{"view_scroll_y":-1}}`,
            status = .Invalid_Params,
            fragment = "non-negative",
        },
        {
            input = `{"name":"set_viewport","arguments":{}}`,
            status = .Invalid_Params,
            fragment = "at least one",
        },
        {
            input = `{"name":"capture_screenshot","arguments":{"target":"desk"}}`,
            status = .Invalid_Params,
            fragment = "window, world",
        },
        {
            input = `{"name":"capture_screenshot","arguments":{"max_dimension":32}}`,
            status = .Invalid_Params,
            fragment = "[64, 4096]",
        },
        {
            input = `{"name":"read_events","arguments":{"kinds":["no.such"]}}`,
            status = .Invalid_Params,
            fragment = "event kind names",
        },
        {
            input = `{"name":"read_events","arguments":{"kinds":["frame.presented"]}}`,
            status = .Invalid_Params,
            fragment = "event kind names",
        },
        {
            input = `{"name":"select_animation","arguments":{}}`,
            status = .Invalid_Params,
            fragment = "exactly one",
        },
        {
            input = `{"name":"wait_event","arguments":{"event":"frame_presented","timeout_ms":0}}`,
            status = .Invalid_Params,
            fragment = "timeout_ms",
        },
    }
    for test_case in cases {
        request: protocol.Local_Request
        built := build_tool_request(transmute([]u8)test_case.input, &request)
        testing.expect_value(t, built.status, test_case.status)
        testing.expect(t, strings.contains(built.message, test_case.fragment))
    }
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace, context.allocator)
    rpc: Json_Rpc_Request
    line := `{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"nope"}}`
    testing.expect(t, jsonrpc_parse_request(transmute([]u8)line, &rpc))
    testing.expect(t, handle_tools_call(workspace, &rpc))
    response := string(workspace.stdout_json[:workspace.response_length])
    testing.expect(t, strings.contains(response, `"code":-32602`))
    testing.expect(t, strings.contains(response, "Unknown tool: nope"))
}

// Verify queued calls run in order and a cancelled call never receives a response.
// Runs inside the single stub-endpoint test because endpoint paths are per process.
adapter_queue_and_cancellation :: proc(t: ^testing.T) {
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace, context.allocator)
    defer client_close(workspace)
    server: endpoint.Server
    testing.expect_value(t, endpoint.server_start(&server), endpoint.Endpoint_Error.None)
    defer endpoint.server_close(&server)
    workspace.endpoint_path_length = int(server.path_length)
    copy(workspace.endpoint_path[:], server.path[:workspace.endpoint_path_length])
    adapter_test_queue_three_calls(t, workspace)
    _, accept_error := endpoint.server_accept(&server, 1000)
    testing.expect_value(t, accept_error, endpoint.Endpoint_Error.None)
    first := adapter_test_receive(t, &server)
    testing.expect_value(t, first.kind, protocol.Tool_Request_Kind.Wait_State)
    adapter_test_cancel_queued_and_active(t, workspace, &server)
    adapter_test_reply_cancelled(t, workspace, &server, first.request_id)
    testing.expect(t, service_ipc_reply(workspace))
    testing.expect_value(t, workspace.response_length, 0)
    testing.expect_value(t, workspace.queue_count, 0)
    second := adapter_test_receive(t, &server)
    testing.expect_value(t, second.kind, protocol.Tool_Request_Kind.Get_State)
    testing.expect_value(t, workspace.active_request_id, second.request_id)
}

// Admit one in-flight call and queue two more behind it without any stdout reply.
adapter_test_queue_three_calls :: proc(t: ^testing.T, workspace: ^Adapter_Workspace) {
    lines: []string = {
        `{"jsonrpc":"2.0","id":"a","method":"tools/call",` +
        `"params":{"name":"wait_state","arguments":{"state":"runtime_ready"}}}`,
        `{"jsonrpc":"2.0","id":"b","method":"tools/call","params":{"name":"get_state"}}`,
        `{"jsonrpc":"2.0","id":"c","method":"tools/call",` +
        `"params":{"name":"list_animations"}}`,
    }
    for line in lines {
        rpc: Json_Rpc_Request
        testing.expect(t, jsonrpc_parse_request(transmute([]u8)line, &rpc))
        testing.expect(t, handle_tools_call(workspace, &rpc))
        testing.expect_value(t, workspace.response_length, 0)
    }
    testing.expect_value(t, workspace.queue_count, 2)
}

// Cancel queued call c locally and forward cancellation of in-flight call a.
adapter_test_cancel_queued_and_active :: proc(
    t: ^testing.T, workspace: ^Adapter_Workspace, server: ^endpoint.Server) {
    queued := `{"requestId":"c"}`
    testing.expect(t, handle_cancel_notification(workspace, transmute([]u8)queued))
    testing.expect_value(t, workspace.queue_count, 1)
    active := `{"requestId":"a"}`
    testing.expect(t, handle_cancel_notification(workspace, transmute([]u8)active))
    testing.expect(t, workspace.active_cancelled)
    frame: [protocol.WIRE_HEADER_BYTES]u8
    size, receive_error := endpoint.recv_frame(server.active_fd, frame[:])
    testing.expect_value(t, receive_error, endpoint.Endpoint_Error.None)
    header, _ := protocol.decode_header(frame[:size])
    testing.expect_value(t, header.kind, protocol.Frame_Kind.Cancel_Request)
}

// Send the owner's cancelled reply and wait until the adapter can read it.
adapter_test_reply_cancelled :: proc(
    t: ^testing.T, workspace: ^Adapter_Workspace, server: ^endpoint.Server,
    request_id: u64) {
    frame: [protocol.WIRE_HEADER_BYTES + protocol.LOCAL_REPLY_METADATA_BYTES]u8
    written, _ := protocol.encode_reply(frame[:], {
        request_id = request_id,
        tool = .Wait_State,
        error = .Cancelled,
    })
    testing.expect_value(t, endpoint.send_frame(server.active_fd, frame[:written]),
        endpoint.Endpoint_Error.None)
    client := workspace.endpoint_client.fd
    for attempt := 0; attempt < 1000 && !endpoint.read_ready(client); attempt += 1 {
        time.sleep(time.Millisecond)
    }
}

// Receive and decode one request frame on the stub server.
adapter_test_receive :: proc(
    t: ^testing.T, server: ^endpoint.Server) -> protocol.Local_Request {
    frame: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REQUEST_BYTES]u8
    size, err := endpoint.recv_frame(server.active_fd, frame[:])
    testing.expect_value(t, err, endpoint.Endpoint_Error.None)
    request, decoded := protocol.decode_request(frame[:size])
    testing.expect(t, decoded)
    return request
}

// Verify all six Task 1B builders produce fixed payload fields and reject invalid types.
@(test)
adapter_builds_expanded_request_vocabulary :: proc(t: ^testing.T) {
    cases: []string = {
        `{"name":"inspect_builder","arguments":{"sections":["summary","lines"],"offset":0,"limit":16}}`,
        `{"name":"control_builder","arguments":{"action":"set_palette","palette":0}}`,
        `{"name":"control_builder","arguments":{"action":"set_visibility","visibility":false}}`,
        `{"name":"builder_pointer","arguments":{"action":"drag","from":{"x":-0.25,"y":0},"to":{"x":1.25,"y":0.5},"steps":32}}`,
        `{"name":"control_dust","arguments":{"action":"emit","distribution":"disc","count":20000,"x":0.5,"y":0.5,"radius":0.04,"seed":0}}`,
        `{"name":"inspect_scene","arguments":{"sections":["entities","constraints"],"include_baseline":false,"offset":0,"limit":16}}`,
        `{"name":"reload_runtime","arguments":{}}`,
    }
    for input in cases {
        request: protocol.Local_Request
        adapter_test_expect_built(t, input, &request)
    }

    invalid: []string = {
        `{"name":"control_builder","arguments":{"action":"set_palette","palette":4}}`,
        `{"name":"control_builder","arguments":{"action":"set_visibility","visibility":0}}`,
        `{"name":"builder_pointer","arguments":{"action":"drag","from":{"x":-1,"y":0},"to":{"x":1,"y":1},"steps":4}}`,
        `{"name":"builder_pointer","arguments":{"action":"drag","from":{"x":0,"y":0},"to":{"x":1,"y":1},"steps":33}}`,
        `{"name":"control_dust","arguments":{"action":"emit","distribution":"disc","count":0,"x":0.5,"y":0.5,"radius":0.04}}`,
        `{"name":"control_dust","arguments":{"action":"contact","x":0.5,"y":2}}`,
        `{"name":"inspect_scene","arguments":{"include_baseline":0}}`,
        `{"name":"reload_runtime","arguments":{"fault":"x"}}`,
    }
    for input in invalid {
        request: protocol.Local_Request
        built := build_tool_request(transmute([]u8)input, &request)
        testing.expect(t, built.status == .Invalid_Params)
    }
}

// Verify name filters and present-zero viewport fields reach the wire request.
@(test)
adapter_builds_filters_and_viewport_presence :: proc(t: ^testing.T) {
    request: protocol.Local_Request
    events := `{"name":"read_events","arguments":{"lanes":["domain"],` +
        `"kinds":["animation.selected","constraint.solve_completed"]}}`
    testing.expect_value(t, build_tool_request(transmute([]u8)events, &request).status,
        Tool_Build_Status.Built)
    testing.expect_value(t, request.lane_mask, u8(2))
    testing.expect_value(t, request.kind_count, u16(2))
    testing.expect_value(t, trace.Kind(request.kinds[0]), trace.Kind.Animation_Selected)
    wait := `{"name":"wait_event","arguments":{"event":"animation_selected",` +
        `"correlation":{"kind":"animation","id":4,"generation":5}}}`
    testing.expect_value(t, build_tool_request(transmute([]u8)wait, &request).status,
        Tool_Build_Status.Built)
    testing.expect_value(t, request.correlation.kind, trace.Correlation_Kind.Animation)
    testing.expect_value(t, request.correlation.id, u64(4))
    testing.expect_value(t, request.correlation.generation, u64(5))
    viewport := `{"name":"set_viewport","arguments":{"vertical_split_x":0}}`
    testing.expect_value(t, build_tool_request(transmute([]u8)viewport, &request).status,
        Tool_Build_Status.Built)
    testing.expect(t, request.viewport_fields == {.Vertical_Split})
    testing.expect_value(t, request.vertical_split_x, f32(0))
}

// Verify fixed text requests, reconnect and private files against one local stub.
@(test)
adapter_builds_text_tool_requests :: proc(t: ^testing.T) {
    adapter_queue_and_cancellation(t)
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace, context.allocator)
    defer client_close(workspace)
    server: endpoint.Server
    testing.expect_value(t, endpoint.server_start(&server), endpoint.Endpoint_Error.None)
    defer endpoint.server_close(&server)
    workspace.endpoint_path_length = int(server.path_length)
    copy(workspace.endpoint_path[:], server.path[:workspace.endpoint_path_length])
    adapter_stub_text_tools(t, workspace, &server)
    endpoint.server_close(&server)
    testing.expect_value(t, endpoint.server_start(&server), endpoint.Endpoint_Error.None)
    reconnect: protocol.Local_Request = {
        kind = .Get_State,
    }
    adapter_stub_exchange(t, workspace, &server, &reconnect)
    adapter_capture_valid_png_round_trip(t, workspace)
}

// Round-trip each supported text-tool kind through the fixed wire codec.
adapter_stub_text_tools :: proc(t: ^testing.T, workspace: ^Adapter_Workspace,
    server: ^endpoint.Server) {
    cases: []struct {
        input: string,
        kind: protocol.Tool_Request_Kind,
    } = {
        {
            input = `{"name":"get_state","arguments":{"sections":["summary"]}}`,
            kind = .Get_State,
        },
        {
            input = `{"name":"list_animations","arguments":{"limit":16}}`,
            kind = .List_Animations,
        },
        {
            input = `{"name":"read_events","arguments":{"limit":32}}`,
            kind = .Read_Events,
        },
        {
            input = `{"name":"read_diagnostics","arguments":{"limit":64}}`,
            kind = .Read_Diagnostics,
        },
        {
            input = `{"name":"wait_event","arguments":{"event":"animation_loaded","timeout_ms":1000}}`,
            kind = .Wait_Event,
        },
        {
            input = `{"name":"wait_state","arguments":{"state":"runtime_ready","timeout_ms":1000}}`,
            kind = .Wait_State,
        },
        {
            input = `{"arguments":{"name":"PARENT/\u004ceaf"},"name":"select_animation"}`,
            kind = .Select_Animation,
        },
        {
            input = `{"name":"control_playback","arguments":{"action":"pause_simulation"}}`,
            kind = .Control_Playback,
        },
        {
            input = `{"name":"set_viewport","arguments":{"view_scroll_y":0.25}}`,
            kind = .Set_Viewport,
        },
        {
            input = `{"name":"set_view_content","arguments":{"mime":"text/plain","source":"hello"}}`,
            kind = .Set_View_Content,
        },
        {
            input = `{"name":"search_library","arguments":{"action":"search","query":"triangle"}}`,
            kind = .Search_Library,
        },
    }
    for test_case in cases {
        request: protocol.Local_Request
        built := build_tool_request(transmute([]u8)test_case.input, &request)
        testing.expect_value(t, built.status, Tool_Build_Status.Built)
        testing.expect_value(t, request.kind, test_case.kind)
        adapter_stub_exchange(t, workspace, server, &request)
    }
}

// Receive the real request and return a bounded fixture reply over the same stream.
adapter_stub_exchange :: proc(
    t: ^testing.T, workspace: ^Adapter_Workspace, server: ^endpoint.Server,
    request: ^protocol.Local_Request) {
    testing.expect(t, client_begin_request(workspace, request))
    if server.active_fd == nil {
        _, err := endpoint.server_accept(server, 1000)
        testing.expect_value(t, err, endpoint.Endpoint_Error.None)
    }
    frame: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REPLY_BYTES]u8
    size, err := endpoint.recv_frame(server.active_fd, frame[:])
    testing.expect_value(t, err, endpoint.Endpoint_Error.None)
    received, decoded := protocol.decode_request(frame[:size])
    testing.expect(t, decoded)
    testing.expect_value(t, received, request^)
    reply: protocol.Local_Reply = {
        request_id = received.request_id,
        tool = received.kind,
        status = .Matched,
    }
    written, encoded := protocol.encode_reply(frame[:], reply)
    testing.expect(t, encoded)
    testing.expect_value(t,
        endpoint.send_frame(server.active_fd, frame[:written]),
        endpoint.Endpoint_Error.None)
    response, exchanged := client_receive_reply(workspace, request.request_id)
    testing.expect(t, exchanged)
    testing.expect_value(t, response, reply)
    workspace.active_request_id = 0
}

// Verify fixed replay formatting preserves text, status, and isError metadata.
@(test)
adapter_formats_binary_reply :: proc(t: ^testing.T) {
    workspace := new(Adapter_Workspace, context.allocator)
    defer free(workspace)
    rpc: Json_Rpc_Request
    rpc.id_present = true
    rpc.id_is_string = false
    rpc_id: string = "9"
    copy(rpc.id[:], transmute([]u8)rpc_id)
    rpc.id_length = 1
    reply: protocol.Local_Reply = {
        error = .Invalid_Argument,
        status = .None,
        fixed_step = 12,
        text_length = 4,
    }
    reply_text: string = "bad!"
    copy(reply.text[:4], transmute([]u8)reply_text)
    testing.expect(t, format_tool_reply(workspace, &rpc, reply))
    testing.expect(t,
        strings.contains(string(workspace.stdout_json[:workspace.response_length]),
        "\"isError\":true"))
    testing.expect(t,
        strings.contains(string(workspace.stdout_json[:workspace.response_length]),
        "bad!"))
    detailed: protocol.Local_Reply = {
        error = .Unavailable,
        detail = .Inspection_View_Not_Admissible,
        cursor = {
            instance_id = 7,
            sequence = 40,
        },
    }
    testing.expect(t, format_tool_reply(workspace, &rpc, detailed))
    formatted := string(workspace.stdout_json[:workspace.response_length])
    testing.expect(t, strings.contains(formatted, "requires a paused, completed figure"))
    testing.expect(t, strings.contains(formatted,
        `"cursor":{"instance_id":7,"sequence":40}`))
    selected: protocol.Local_Reply = {
        correlation = {
            kind = .Animation,
            id = 2,
            generation = 2,
        },
        cursor = {
            instance_id = 7,
            sequence = 41,
        },
    }
    testing.expect(t, format_tool_reply(workspace, &rpc, selected))
    summary := string(workspace.stdout_json[:workspace.response_length])
    testing.expect(t,
        strings.contains(summary, "status=none correlation=animation:2:2 cursor=7:41"))
}

// Verify owned PNGs round-trip and unsafe paths never get consumed or deleted.
adapter_capture_valid_png_round_trip :: proc(
    t: ^testing.T, workspace: ^Adapter_Workspace) {
    client := &workspace.endpoint_client
    path_buffer: [512]u8
    path_len := endpoint.capture_path(path_buffer[:],
        client.path[:int(client.path_length)], 17)
    testing.expect(t, path_len > 0)
    path := cast(cstring)raw_data(path_buffer[:])
    encoded_png := "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8A" +
        "AwMCAO+jP1sAAAAASUVORK5CYII="
    png, decode_error := base64.decode(encoded_png, allocator = context.allocator)
    defer delete(png, context.allocator)
    testing.expect(t, decode_error == nil)
    reply := capture_test_reply(path_buffer[:path_len], u32(len(png)))
    capture_test_fixture(t, path, png, i64(len(png)))
    capture_test_expect(t, workspace, reply, encoded_png)
    testing.expect(t, !os.exists(string(path)))
    capture_test_expect(t, workspace, reply, "missing, unreadable or not owned")
    capture_test_fixture(t, path, png, i64(len(png) - 1))
    capture_test_expect(t, workspace, reply, "truncated")
    testing.expect(t, !os.exists(string(path)))
    capture_test_fixture(t, path, nil, protocol.MAX_CAPTURE_PNG_BYTES + 1)
    capture_test_expect(t, workspace, reply, "size limit")
    testing.expect(t, !os.exists(string(path)))
    capture_test_fixture(t, path, nil, 8)
    mismatched := reply
    mismatched.request_id += 1
    capture_test_expect(t, workspace, mismatched, "owner-mismatched")
    testing.expect(t, os.exists(string(path)))
    reply.capture_byte_count = 8
    capture_test_expect(t, workspace, reply, "bad PNG header")
    testing.expect(t, !os.exists(string(path)))
}

// Form a real wire reply with its expected request-scoped path.
capture_test_reply :: proc(path: []u8, byte_count: u32) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Capture_Screenshot,
        status = .Matched,
        request_id = 17,
        presented_frame = 3,
        fixed_step = 4,
        width = 1,
        height = 1,
        capture_byte_count = byte_count,
        text_length = u32(len(path)),
    }
    copy(reply.text[:], path)
    return reply
}

// Create a uniquely reserved file, then write and size it for one assertion.
capture_test_fixture :: proc(t: ^testing.T, path: cstring, bytes: []u8, size: i64) {
    testing.expect(t, endpoint.capture_reserve(path))
    file, err := os.open(string(path), {.Write})
    testing.expect(t, err == nil)
    if err != nil {
        return
    }
    defer os.close(file)
    if len(bytes) > 0 {
        written, write_error := os.write(file, bytes)
        testing.expect(t, write_error == nil && written == len(bytes))
    }
    testing.expect(t, os.truncate(file, size) == nil)
}

// Assert a formatted reply contains the exact PNG payload or expected error.
capture_test_expect :: proc(
    t: ^testing.T, workspace: ^Adapter_Workspace,
    reply: protocol.Local_Reply, text: string) {
    request: Json_Rpc_Request
    capture := reply
    testing.expect(t, format_capture_reply(workspace, &request, &capture))
    testing.expect(t, strings.contains(
        string(workspace.stdout_json[:workspace.response_length]), text))
}
