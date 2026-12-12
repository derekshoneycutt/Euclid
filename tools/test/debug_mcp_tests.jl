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
function call_tool(io, name, args=Dict(); id=name, allow_error=false)
    send_rpc(io, "tools/call", Dict("name" => name, "arguments" => args); id)
    result = read_rpc(io, id)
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
    @test length(read_rpc(io, "tools")["tools"]) == 12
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
    @test length(read_rpc(io, "during-wait"; timeout=2.0)["tools"]) == 12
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
    @test occursin("active_animation=", final) && occursin("Circle", final)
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
    initial = with_adapter(check_live_tools, endpoint)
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
