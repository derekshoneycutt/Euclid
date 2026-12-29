# After `julia tools/make.jl build --debug`, run with a graphical session:
# julia --project=tools/analysis tools/test/debug_mcp_tests.jl
module EuclidDebugMCPTests

using Base64
using JSON
using Test

const REPOSITORY_ROOT = normpath(joinpath(@__DIR__, "..", ".."))
const ADAPTER_PATH = joinpath(REPOSITORY_ROOT, ".build", "debug",
    Sys.iswindows() ? "euclid_mcp.exe" : "euclid_mcp")

"""Send one newline-delimited message without waiting for its reply."""
function send_rpc(io, method, params=Dict(); id=nothing)
    message = Dict{String,Any}("jsonrpc" => "2.0", "method" => method,
        "params" => params)
    id === nothing || (message["id"] = id)
    println(io, JSON.json(message))
    flush(io)
end

"""Read one complete JSON-RPC message with a bound and validate its envelope."""
function read_rpc_message(io, id; timeout=10.0)
    reading = @async readline(io)
    timedwait(() -> istaskdone(reading), timeout) == :ok ||
        error("Timed out waiting for MCP request $id")
    reply = JSON.parse(fetch(reading))
    @test reply["jsonrpc"] == "2.0"
    reply["id"] == id || error("Expected MCP response $id, got $(reply["id"])")
    return reply
end

"""Read one successful JSON-RPC result."""
read_rpc(io, id; timeout=10.0) = read_rpc_message(io, id; timeout)["result"]

"""Call a named tool through the wire, failing explicitly on a tool error."""
function call_tool(io, name, args=Dict(); id=name, allow_error=false, timeout=10.0)
    send_rpc(io, "tools/call", Dict("name" => name, "arguments" => args); id)
    result = read_rpc(io, id; timeout)
    if !allow_error && get(result, "isError", false)
        error("MCP tool $name failed: $result")
    end
    return result
end

"""Negotiate a protocol and validate the advertised tool surface."""
function handshake(io)
    send_rpc(io, "initialize", Dict("protocolVersion" => "2025-11-25"); id="init")
    @test read_rpc(io, "init")["protocolVersion"] == "2025-11-25"
    send_rpc(io, "notifications/initialized")
    send_rpc(io, "tools/list"; id="tools")
    @test length(read_rpc(io, "tools")["tools"]) == 18
end

"""Run an adapter with explicit or automatic discovery and join it on exit."""
function with_adapter(f, endpoint=nothing; environment=nothing)
    isfile(ADAPTER_PATH) || error("Build the debug adapter first: $ADAPTER_PATH")
    command = endpoint === nothing ?
        `$ADAPTER_PATH` : `$ADAPTER_PATH --endpoint=$endpoint`
    environment === nothing || (command = addenv(command, environment))
    adapter = open(command, "r+")
    try
        f(adapter)
    finally
        close(adapter.in)
        if timedwait(() -> process_exited(adapter), 3.0) != :ok
            kill(adapter)
            wait(adapter)
            error("MCP adapter did not exit after stdin closed")
        end
        close(adapter.out)
        success(adapter) || error("MCP adapter failed: $adapter")
    end
end

"""Extract the text of a successful inspection reply."""
reply_text(result) = only(result["content"])["text"]

"""Exercise local stdio during a bounded wait, cancel it without a reply, and queue."""
function check_cancellation(io)
    send_rpc(io, "tools/call", Dict("name" => "wait_event", "arguments" =>
        Dict("event" => "runtime_shutdown_complete", "timeout_ms" => 20_000)); id="wait")
    send_rpc(io, "ping"; id=723)
    @test isempty(read_rpc(io, 723; timeout=2.0))
    send_rpc(io, "tools/list"; id="during-wait")
    @test length(read_rpc(io, "during-wait"; timeout=2.0)["tools"]) == 18
    send_rpc(io, "tools/call", Dict("name" => "get_state"); id="queued")
    send_rpc(io, "notifications/cancelled", Dict("requestId" => "wait"))
    queued = read_rpc(io, "queued"; timeout=2.0)
    @test !get(queued, "isError", false)
    for id in ("parallel-1", "parallel-2", "parallel-3")
        send_rpc(io, "tools/call", Dict("name" => "get_state"); id)
    end
    for id in ("parallel-1", "parallel-2", "parallel-3")
        @test !get(read_rpc(io, id; timeout=2.0), "isError", false)
    end
end

"""Require an invalid tools/call to fail as a JSON-RPC invalid-params error."""
function check_invalid_arguments(io)
    send_rpc(io, "tools/call", Dict("name" => "control_playback",
        "arguments" => Dict("action" => "pause")); id="invalid")
    failure = read_rpc_message(io, "invalid")["error"]
    @test failure["code"] == -32602
    @test occursin("pause_construction", failure["message"])
end

"""Let the live event window wrap so correlated waits cannot rely on old events."""
function wait_for_window_wrap(io)
    for _ in 1:200
        state = call_tool(io, "get_state")["structuredContent"]
        state["observation_sequence"] > 2200 && return true
        sleep(0.1)
    end
    return false
end

"""Exercise set-style construction playback and its shared state predicate."""
function check_construction_playback(io)
    for action in ("pause_construction", "pause_construction")
        call_tool(io, "control_playback", Dict("action" => action))
    end
    paused = call_tool(io, "wait_state",
        Dict("state" => "construction_paused", "timeout_ms" => 1000))
    @test paused["structuredContent"]["status"] == "matched"
    call_tool(io, "control_playback", Dict("action" => "resume_construction"))
    playing = call_tool(io, "wait_state",
        Dict("state" => "construction_playing", "timeout_ms" => 1000))
    @test playing["structuredContent"]["status"] == "matched"
end

"""Require a decoded PNG of the requested bounded size."""
function check_png(result, header_dimensions)
    image = first(result["content"])
    @test image["mimeType"] == "image/png"
    png = base64decode(image["data"])
    @test length(png) > 33 && png[1:8] == hex2bytes("89504e470d0a1a0a")
    @test png[17:24] == hex2bytes(header_dimensions)
end

"""Select by exact name after the live window wrapped and match its correlated event."""
function check_correlated_selection(io)
    listing = reply_text(call_tool(io, "list_animations", Dict("query" => "Circle")))
    @test occursin("Circle", listing)
    ambiguous = call_tool(io, "select_animation", Dict("name" => "Circle");
        allow_error=true)
    @test ambiguous["structuredContent"]["error"] == "ambiguous_animation"
    selected = call_tool(io, "select_animation", Dict("name" => "Curves/Circle"))
    identity = selected["structuredContent"]["correlation"]
    @test identity["kind"] == "animation"
    @test identity["id"] > 0 && identity["generation"] > 0
    awaited = call_tool(io, "wait_event", Dict("event" => "animation_selected",
        "correlation_kind" => identity["kind"], "correlation_id" => identity["id"],
        "generation" => identity["generation"], "timeout_ms" => 3000))
    @test awaited["structuredContent"]["status"] == "matched"
    selected_events = reply_text(call_tool(io, "read_events",
        Dict("kinds" => ["animation.selected"], "limit" => 8)))
    @test occursin("kind=animation.selected", selected_events)
    @test !occursin(r"kind=(?!animation\.selected)", selected_events)
    @test call_tool(io, "get_state")["structuredContent"]["fixed_step"] > 0
end

"""Enter Builder and verify placement, preview, and committed drag over MCP."""
function check_builder_live_loop(io)
    selected = call_tool(io, "select_animation", Dict("name" => "Builder"))
    identity = selected["structuredContent"]["correlation"]
    selected_wait = call_tool(io, "wait_event",
        Dict("event" => "animation_selected",
            "correlation_kind" => identity["kind"],
            "correlation_id" => identity["id"],
            "generation" => identity["generation"],
            "timeout_ms" => 3000))
    @test selected_wait["structuredContent"]["status"] == "matched"
    builder_wait = call_tool(io, "wait_state",
        Dict("state" => "builder_idle", "timeout_ms" => 3000))
    @test builder_wait["structuredContent"]["status"] == "matched"
    builder_state = reply_text(call_tool(io, "get_state",
        Dict("sections" => ["animation"])))
    @test occursin("builder_selected=true", builder_state)
    builder_mcp_start_recording(io)
    origin, destination = (0.25, 0.35), (0.55, 0.35)
    call_tool(io, "control_builder", Dict("action" => "arm_tool", "tool" => "point"))
    builder_pointer(io, "click", origin)
    check_committed_point(io, origin)
    preview = start_builder_drag(io, origin, destination)
    @test preview["preview_active"] == "true"
    @test row_position(preview, "position") ≈ [origin..., 0.0] atol=1e-4
    @test row_position(preview, "preview_position") ≈ [destination..., 0.0] atol=1e-4
    call_tool(io, "control_builder", Dict("action" => "cancel_gesture"))
    check_committed_point(io, origin)
    preview = start_builder_drag(io, origin, destination)
    @test preview["preview_active"] == "true"
    builder_pointer(io, "release", destination)
    check_committed_point(io, destination)
    builder_mcp_stop_recording(io)
end

"""Start a Builder take and verify recording summary fields."""
function builder_mcp_start_recording(io)
    call_tool(io, "control_builder",
        Dict("action" => "start_recording"))
    recording_summary = reply_text(call_tool(io, "inspect_builder",
        Dict("sections" => ["summary"])))
    @test occursin("recording_phase=recording", recording_summary)
    @test occursin("take_step_count=0", recording_summary)
end

"""Stop a Builder take and verify the sealed summary fields."""
function builder_mcp_stop_recording(io)
    call_tool(io, "control_builder",
        Dict("action" => "stop_recording"))
    recording_summary = reply_text(call_tool(io, "inspect_builder",
        Dict("sections" => ["summary"])))
    @test occursin("recording_phase=stopped", recording_summary)
    @test occursin("recorded_shape_count=1", recording_summary)
    @test occursin("save_available=true", recording_summary)
end

"""Read exact named rows from a tool's line-oriented result."""
function inspection_rows(text, section)
    prefix = "[$section] "
    return [inspection_fields(chopprefix(line, prefix))
        for line in split(text, '\n') if startswith(line, prefix)]
end

"""Parse the scalar fields of one inspection or event row."""
inspection_fields(line) =
    Dict(Tuple(split(field, '='; limit=2)) for field in split(line))

"""Read a position from a structured inspection row."""
row_position(row, prefix) = [parse(Float64, row["$(prefix)_$axis"]) for axis in ("x", "y", "z")]

"""Send one board-coordinate sample (or a full click) to the live Builder."""
function builder_pointer(io, action, point)
    call_tool(io, "builder_pointer", Dict("action" => action,
        "point" => Dict("x" => point[1], "y" => point[2])))
end

"""Leave a drag open across presented frames and an independent inspection call."""
function start_builder_drag(io, origin, destination)
    builder_pointer(io, "press", origin)
    rendered = call_tool(io, "wait_event", Dict("event" => "frame_presented"))
    @test rendered["structuredContent"]["status"] == "matched"
    builder_pointer(io, "hold", destination)
    return only(inspection_rows(reply_text(call_tool(io, "inspect_builder",
        Dict("sections" => ["points"]))), "point"))
end

"""Wait for FIFO retirement, then compare Builder and native scene coordinates."""
function check_committed_point(io, position)
    ready = call_tool(io, "wait_state", Dict("state" => "builder_idle", "timeout_ms" => 15000);
        timeout=17.0)
    @test ready["structuredContent"]["status"] == "matched"
    point = only(inspection_rows(reply_text(call_tool(io, "inspect_builder",
        Dict("sections" => ["points"]))), "point"))
    @test point["state"] == "ready"
    @test point["preview_active"] == "false"
    expected = [position..., 0.0]
    @test row_position(point, "position") ≈ expected atol=1e-4
    scene = reply_text(call_tool(io, "inspect_scene", Dict("sections" => ["entities"])))
    entity = only(filter(row -> row["kind"] == "point", inspection_rows(scene, "entity")))
    @test row_position(entity, "position") ≈ expected atol=1e-4
end

"""Exercise dust and verify the correlated worker commit."""
function check_dust_live_loop(io)
    result = call_tool(io, "control_dust",
        Dict("action" => "emit", "distribution" => "disc",
            "count" => 32, "x" => 0.5, "y" => 0.5, "radius" => 0.04, "seed" => 7))
    @test !get(result, "isError", false)
    identity = result["structuredContent"]["correlation"]
    awaited = call_tool(io, "wait_event",
        Dict("event" => "dust_emission_committed",
            "correlation_kind" => identity["kind"],
            "correlation_id" => identity["id"],
            "generation" => identity["generation"],
            "timeout_ms" => 3000))
    @test awaited["structuredContent"]["status"] == "matched"
    events = reply_text(call_tool(io, "read_events",
        Dict("cursor" => result["structuredContent"]["cursor"],
            "kinds" => ["particle.dust_emission_committed"], "limit" => 8)))
    sequence = string(awaited["structuredContent"]["cursor"]["sequence"] - 1)
    committed = only(inspection_fields(line) for line in split(events, '\n')
        if startswith(line, "sequence=$sequence "))
    @test committed["kind"] == "particle.dust_emission_committed"
    @test committed["requested"] == committed["emitted"] == "32"
end

"""Request an ordinary reload and require its correlated commit or evidence."""
function check_reload_live_loop(io)
    result = call_tool(io, "reload_runtime", Dict(); allow_error=true)
    for _ in 1:100
        get(result, "isError", false) || break
        sleep(0.1)
        result = call_tool(io, "reload_runtime", Dict(); allow_error=true)
    end
    @test !get(result, "isError", false)
    identity = result["structuredContent"]["correlation"]
    awaited = call_tool(io, "wait_event",
        Dict("event" => "runtime_reload_committed",
            "correlation_kind" => identity["kind"],
            "correlation_id" => identity["id"],
            "generation" => identity["generation"],
            "timeout_ms" => 30000); timeout=35.0)
    @test awaited["structuredContent"]["status"] == "matched"
end

"""Read native scene pages and named memory fields through the live adapter."""
function check_scene_and_memory(io)
    suffix = reply_text(call_tool(io, "inspect_scene",
        Dict("sections" => ["summary", "entities"],
            "include_baseline" => false, "offset" => 0, "limit" => 16)))
    summary = only(inspection_rows(suffix, "summary"))
    @test summary["include_baseline"] == "false"
    start = parse(Int, summary["baseline_count"])
    suffix_rows = inspection_rows(suffix, "entity")
    @test !isempty(suffix_rows)
    @test all(row -> parse(Int, row["slot"]) > start, suffix_rows)
    both = reply_text(call_tool(io, "inspect_scene",
        Dict("sections" => ["summary", "entities", "labels", "constraints"],
            "include_baseline" => true, "offset" => 0, "limit" => 128)))
    @test only(inspection_rows(both, "summary"))["include_baseline"] == "true"
    both_rows = inspection_rows(both, "entity")
    @test filter(row -> parse(Int, row["slot"]) > start, both_rows) == suffix_rows

    memory = reply_text(call_tool(io, "get_state",
        Dict("sections" => ["memory"])))
    @test occursin("live_allocations=", memory)
    @test Set(row["name"] for row in inspection_rows(memory, "arena")) ==
        Set(("animation", "snapshot_slots", "display_cache", "sharing_exchange"))
    @test only(inspection_rows(memory, "ui_tlsf"))["available"] == "true"
end

"""Exercise the live inspection, mutation, correlation and screenshot workflow."""
function check_live_tools(io)
    handshake(io)
    initial = reply_text(call_tool(io, "get_state"))
    @test occursin("phase=ready", initial)
    @test occursin("drawable_unavailable=false", initial)
    check_invalid_arguments(io)
    @test wait_for_window_wrap(io)
    check_correlated_selection(io)
    check_construction_playback(io)
    check_reload_live_loop(io)
    check_builder_live_loop(io)
    check_dust_live_loop(io)
    check_scene_and_memory(io)
    call_tool(io, "control_playback", Dict("action" => "pause_simulation"))
    paused = call_tool(io, "wait_state",
        Dict("state" => "simulation_paused", "timeout_ms" => 1000))
    @test paused["structuredContent"]["status"] == "matched"
    expired = call_tool(io, "wait_event",
        Dict("event" => "runtime_shutdown_complete", "timeout_ms" => 30))
    @test expired["structuredContent"]["status"] == "timed_out"
    @test occursin("next_sequence=", reply_text(call_tool(io, "read_diagnostics")))
    check_png(call_tool(io, "capture_screenshot",
        Dict("target" => "window", "max_dimension" => 128)), "0000008000000048")
    world = call_tool(io, "capture_screenshot",
        Dict("target" => "world", "max_dimension" => 128))
    @test first(world["content"])["mimeType"] == "image/png"
    check_cancellation(io)
    call_tool(io, "control_playback", Dict("action" => "resume_simulation"))
    check_scene_and_memory(io)
    return initial
end

"""Wait for the launched process to publish both its endpoint and display readiness."""
function live_endpoint(process, diagnostics)
    initialized = () -> process_exited(process) || display_ready(diagnostics)
    timedwait(initialized, 30.0) == :ok || error("Euclid never became ready")
    process_exited(process) && error("Euclid exited before the MCP test")
    endpoint = match(r"debug_mcp_endpoint path=([^\r\n]+)", read(diagnostics, String))
    endpoint === nothing && error("Euclid did not publish its MCP endpoint")
    return endpoint.captures[1]
end

"""Read the display owner's readiness marker from the synchronized log."""
function display_ready(diagnostics)
    return isfile(diagnostics) &&
        occursin("display_runtime_ready", read(diagnostics, String))
end

"""Read the summary through a fresh adapter connection."""
reconnected_summary(endpoint) = with_adapter(endpoint) do io
    handshake(io)
    reply_text(call_tool(io, "get_state"))
end

"""Read one integer summary field."""
summary_field(text, name) = parse(Int, match(Regex("$(name)=(-?\\d+)"), text).captures[1])

"""Check reconnect and allocation invariants against the same live application.
The application also allocates periodically on its own, so back-to-back reconnects
are retried until one pair is free of that unrelated allocation."""
function check_reconnect(endpoint, initial)
    final = reconnected_summary(endpoint)
    @test summary_field(initial, "process_bad_frees") == 0
    @test occursin("process_bad_frees=0", final)
    @test occursin("active_animation=", final)
    fields = ("process_total_allocations", "process_current_bytes")
    stable = false
    for _ in 1:3
        before = reconnected_summary(endpoint)
        after = reconnected_summary(endpoint)
        stable = all(fields) do name
            summary_field(before, name) == summary_field(after, name)
        end
        stable && break
    end
    @test stable
end

"""Launch a headed debug application and require orderly process and endpoint teardown."""
function run_headed_live_smoke(binary, runtime_environment)
    isfile(binary) || error("Build the debug application first: $binary")
    directory = mktempdir(joinpath(REPOSITORY_ROOT, ".build"))
    try
        if Sys.islinux()
            check_restart_discovery(binary, runtime_environment, directory)
        else
            with_live_app(check_explicit_clients, binary, runtime_environment, directory)
        end
    finally
        rm(directory; recursive=true)
    end
end

"""Keep discovery isolated without changing the socket used by the Wayland client."""
function check_restart_discovery(binary, runtime_environment, directory)
    mkdir(joinpath(directory, "euclid-debug"); mode=0o700)
    environment = Dict(
        "XDG_RUNTIME_DIR" => directory,
        "XDG_CACHE_HOME" => joinpath(directory, "cache"))
    wayland_display = get(ENV, "WAYLAND_DISPLAY", "wayland-0")
    if !isabspath(wayland_display) && haskey(ENV, "XDG_RUNTIME_DIR")
        environment["WAYLAND_DISPLAY"] = joinpath(ENV["XDG_RUNTIME_DIR"], wayland_display)
    end
    overrides = runtime_environment === nothing ? environment :
        merge(Dict(runtime_environment), environment)
    with_adapter(; environment) do io
        handshake(io)
        first = with_live_app(binary, overrides, directory) do endpoint
            check_explicit_clients(endpoint)
            @test occursin("phase=ready", reply_text(call_tool(io, "get_state")))
            endpoint
        end
        with_live_app(binary, overrides, directory) do endpoint
            @test endpoint != first
            @test occursin("phase=ready", reply_text(call_tool(io, "get_state")))
        end
    end
end

"""Verify a second explicit adapter retains the first client's application state."""
function check_explicit_clients(endpoint)
    initial = with_adapter(endpoint) do io
        initial = check_live_tools(io)
        preview = start_builder_drag(io, (0.55, 0.35), (0.70, 0.35))
        @test preview["preview_active"] == "true"
        initial
    end
    with_adapter(endpoint) do io
        handshake(io)
        check_committed_point(io, (0.55, 0.35))
    end
    check_reconnect(endpoint, initial)
end

"""Launch one live fixture, run its checks, and require endpoint cleanup."""
function with_live_app(f, binary, runtime_environment, directory)
    logs = mktempdir(directory)
    diagnostics = joinpath(logs, "diagnostics.log")
    output = joinpath(logs, "process.log")
    arguments = [binary, "--debug-mcp", "--no-user-db", "--window-size=1280x720",
        "--diagnostics=$diagnostics"]
    command = Cmd(Cmd(arguments); dir=REPOSITORY_ROOT)
    runtime_environment === nothing || (command = addenv(command, runtime_environment))
    process = run(pipeline(command; stdout=output, stderr=output); wait=false)
    local endpoint, result
    try
        endpoint = live_endpoint(process, diagnostics)
        result = f(endpoint)
    finally
        close_live_process(process, output)
    end
    Sys.isunix() && @test !ispath(endpoint)
    return result
end

"""Use a native close event on Windows and SDL's normal signal handling on Unix."""
function request_window_close(process)
    if !Sys.iswindows()
        kill(process, Base.SIGTERM)
        return
    end
    window = ccall((:GetTopWindow, "user32"), stdcall, Ptr{Cvoid}, (Ptr{Cvoid},), C_NULL)
    pid = Ref{UInt32}(0)
    while window != C_NULL
        ccall((:GetWindowThreadProcessId, "user32"), stdcall, UInt32,
            (Ptr{Cvoid}, Ref{UInt32}), window, pid)
        if pid[] == getpid(process)
            ccall((:PostMessageW, "user32"), stdcall, Cint,
                (Ptr{Cvoid}, UInt32, UInt, Int), window, 0x0010, 0, 0)
        end
        window = ccall((:GetWindow, "user32"), stdcall, Ptr{Cvoid},
            (Ptr{Cvoid}, UInt32), window, 2)
    end
end

"""Close the display normally and check final allocation evidence."""
function close_live_process(process, output)
    process_running(process) && request_window_close(process)
    if timedwait(() -> process_exited(process), 15.0) != :ok
        kill(process, Base.SIGKILL)
        wait(process)
        error("Euclid did not shut down normally:\n$(read(output, String))")
    end
    success(process) || error("Euclid exited unsuccessfully:\n$(read(output, String))")
    @test occursin(r"allocation evidence: live=0 current_bytes=0 .*bad_frees=0",
        read(output, String))
end

end

using Test

if abspath(PROGRAM_FILE) == (@__FILE__)
    include(joinpath(@__DIR__, "..", "make.jl"))

    @testset "Debug MCP headed integration" begin
        environment = native_runtime_environment(native_runtime_dirs())
        EuclidDebugMCPTests.run_headed_live_smoke(app_binary_path(true), environment)
    end
end
