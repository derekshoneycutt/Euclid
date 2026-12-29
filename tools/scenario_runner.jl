#!/usr/bin/env julia

module EuclidScenarioRunner

using Dates
using JSON
using UUIDs
using SHA
using TOML

include(joinpath(@__DIR__, "evidence.jl"))
using .EuclidEvidence

const SCENARIO_SCHEMA_VERSION = "1.0.0"
const REPOSITORY_ROOT = abspath(joinpath(@__DIR__, ".."))
const SCENARIO_ROOT = joinpath(REPOSITORY_ROOT, "tools", "scenarios")
const ARTIFACT_ROOT = joinpath(REPOSITORY_ROOT, ".build", "scenarios")

"""Selection and presentation requested for one scenario invocation."""
struct ScenarioOptions
    names::Vector{String}
    format::Symbol
    listing::Bool
end

"""Captured process outcome for one application invocation."""
struct ProcessResult
    exit_code::Int
    stdout::String
    stderr::String
end

"""Validate one catalog entry's relative JSONL path and require its source to exist."""
function validate_scenario_source(root::AbstractString, name::String, source)
    source isa String || error("Scenario source must be a string: $name")
    components = split(source, '/')
    !isabspath(source) && !occursin('\\', source) &&
        all(part -> !(part in ("", ".", "..")), components) &&
        endswith(source, ".jsonl") ||
        error("Scenario source must be a safe relative JSONL path: $name")
    isfile(joinpath(root, components...)) ||
        error("Scenario source is missing: $name ($source)")
    return source
end

"""Resolve public names to existing sources without exposing workflow-only phases."""
function scenario_sources(root::AbstractString=SCENARIO_ROOT)
    isdir(root) || error("Scenario directory is missing: $root")
    catalog = TOML.parsefile(joinpath(root, "catalog.toml"))
    entries = get(catalog, "scenarios", nothing)
    entries isa AbstractDict || error("Scenario catalog requires a scenarios table")
    isempty(entries) && error("Scenario catalog is empty: $root")
    sources = Dict{String,String}(name => validate_scenario_source(root, name, source)
        for (name, source) in entries)
    allunique(values(sources)) || error("Scenario catalog contains duplicate sources")
    return sources
end

"""Return sorted public CLI names independently of source directory placement."""
scenario_names(root::AbstractString=SCENARIO_ROOT) =
    sort!(collect(keys(scenario_sources(root))))

"""Return the repository-relative source path for one public scenario."""
scenario_source(name::String) =
    joinpath("tools", "scenarios", split(scenario_sources()[name], '/')...)

"""Parse one public scenario, the complete corpus, or a build-free listing."""
function parse_scenario_options(arguments::Vector{String}; root=SCENARIO_ROOT)
    format = :text
    selectors = String[]
    for argument in arguments
        if startswith(argument, "--format=")
            value = split(argument, "="; limit=2)[2]
            value in ("text", "json") || error("Unsupported scenario format: $value")
            format = Symbol(value)
        else
            push!(selectors, argument)
        end
    end
    length(selectors) == 1 || error("scenario requires one NAME, --all, or --list")
    available = scenario_names(root)
    listing = only(selectors) == "--list"
    names = only(selectors) in ("--all", "--list") ? available : [only(selectors)]
    all(name -> name in available, names) || error(
        "Unknown scenario: $(only(selectors))")
    return ScenarioOptions(names, format, listing)
end

"""Create a collision-resistant repository-relative artifact path for one run."""
function fresh_artifact_path(name::String; root=ARTIFACT_ROOT)
    timestamp = Dates.format(now(UTC), "yyyymmdd-HHMMSS")
    identity = first(string(uuid4()), 8)
    path = joinpath(root, "$name-$timestamp-$identity")
    ispath(path) && error("Scenario artifact path already exists: $path")
    return path
end

"""Run one command while retaining output needed for concise failure reporting."""
function capture_process(command::Cmd;
    cwd::AbstractString=REPOSITORY_ROOT, input::IO=stdin)
    output = IOBuffer()
    errors = IOBuffer()
    exit_code = 0
    try
        cd(cwd) do
            run(pipeline(command; stdin=input, stdout=output, stderr=errors))
        end
    catch error_object
        error_object isa Base.ProcessFailedException || rethrow()
        exit_code = error_object.procs[1].exitcode
    end
    return ProcessResult(exit_code, String(take!(output)), String(take!(errors)))
end

"""Validate a produced bundle and preserve child output when production failed."""
function inspect_scenario_bundle(path::String, process::ProcessResult)
    try
        return EuclidEvidence.inspect_bundle(path)
    catch error_object
        output = isempty(strip(process.stderr)) ? process.stdout : process.stderr
        detail = isempty(strip(output)) ? "" : "\n" * strip(output)
        error("Scenario did not produce a valid bundle: " *
            sprint(showerror, error_object) * detail)
    end
end

"""Run one scenario and return its validated manifest-derived result record."""
function run_scenario_launch(binary::String, name::String, source::String,
    artifact_path::String, arguments::Vector{String};
    environment::Vector{Pair{String,String}}=Pair{String,String}[],
    diagnostics::Bool=false)
    artifact_argument = replace(relpath(artifact_path, REPOSITORY_ROOT), '\\' => '/')
    mkpath(artifact_path)
    diagnostic_arguments = diagnostics ?
        ["--diagnostics=$artifact_argument.diagnostics.log"] : String[]
    command = addenv(Cmd([binary, arguments..., diagnostic_arguments...,
        "--scenario=$source",
        "--scenario-artifacts=$artifact_argument"]), environment...)
    process = capture_process(command)
    write(joinpath(artifact_path, "process.stdout.log"), process.stdout)
    write(joinpath(artifact_path, "process.stderr.log"), process.stderr)
    bundle = inspect_scenario_bundle(artifact_path, process)
    manifest = bundle.manifest
    return (name=name, file=replace(source, '\\' => '/'),
        artifacts=artifact_argument, result=String(manifest.result),
        reason=String(manifest.reason), failed_step=Int(manifest.failed_step),
        trace_complete=Bool(manifest.trace_complete), exit_code=process.exit_code)
end

"""Run ordinary scenarios without ever opening the developer's preferences."""
function run_scenario(binary::String, name::String)
    arguments = ["--no-user-db"]
    artifacts = fresh_artifact_path(name)
    if name in ("presentation-surface-dust-acceptance",
        "presentation-surface-motion-acceptance",
        "terminal-recording-reentry-acceptance",
        "builder-recording-collections-acceptance")
        arguments = ["--user-db=$(joinpath(artifacts, "user.sqlite3"))"]
    end
    if name == "terminal-recording-reentry-acceptance"
        push!(arguments, "--semantic-trace-events=runtime,domain,scenario")
    end
    if name == "accordion-portrait-acceptance"
        append!(arguments, ["--layout=portrait", "--window-size=640x900"])
    end
    return run_scenario_launch(binary, name,
        scenario_source(name),
        artifacts, arguments)
end

"""Read canonical committed scalar rows through a separate read-only SQLite process."""
function settings_database_rows(path::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("Settings acceptance requires the sqlite3 CLI")
    query = "SELECT namespace,key,value_type,integer_value,text_value " *
        "FROM user_setting ORDER BY namespace,key"
    process = capture_process(Cmd([sqlite, "-readonly", "-json", path, query]))
    process.exit_code == 0 || error("Settings inspection failed: $(process.stderr)")
    return isempty(strip(process.stdout)) ? Any[] : JSON.parse(process.stdout)
end

"""Reject incomplete manifests, bad frees, unjoined saves and owner execution."""
function validate_settings_launch(record)
    scenario_passed(record) || error("Settings launch failed: $(record.name)")
    bundle = EuclidEvidence.inspect_bundle(joinpath(REPOSITORY_ROOT, record.artifacts))
    settings = bundle.state.settings
    !settings.active || error("Settings save remained active after shutdown")
    settings.owner_execution_count == 0 ||
        error("Settings save executed on display owner")
    bundle.allocations.bad_frees == 0 || error("Settings launch reported bad frees")
    path = joinpath(REPOSITORY_ROOT, record.artifacts)
    validate_settings_process(read(joinpath(path, "process.stdout.log"), String))
    validate_settings_trace(path, settings)
    return bundle
end

"""Require the post-teardown debug allocator report, not an earlier live-state sample."""
function validate_settings_process(output::String)
    pattern = Regex("== allocation evidence: live=(\\d+) current_bytes=(\\d+) " *
        "peak_bytes=\\d+ total=\\d+ bad_frees=(\\d+) ==")
    summary = match(pattern, output)
    summary === nothing && error("Settings launch lacks final debug allocation evidence")
    all(value -> parse(Int, value) == 0, summary.captures) ||
        error("Settings launch retained allocations or reported bad frees")
    return nothing
end

"""Require every joined outcome to match an earlier submitted task identity and batch."""
function validate_settings_trace(path::String, settings)
    trace_path = joinpath(path, "evidence.bin")
    submitted = EuclidEvidence.query_trace(trace_path;
        kind="settings_save_submitted", limit=1_000)
    committed = EuclidEvidence.query_trace(trace_path;
        kind="settings_save_committed", limit=1_000)
    failed = EuclidEvidence.query_trace(trace_path;
        kind="settings_save_failed", limit=1_000)
    length(committed) == settings.commit_count ||
        error("Commit trace disagrees with state")
    length(failed) == settings.failure_count ||
        error("Failure trace disagrees with state")
    length(submitted) == length(committed) + length(failed) ||
        error("Settings trace contains unjoined tasks")
    for event in vcat(committed, failed)
        validate_settings_outcome(event, submitted)
    end
end

"""Check owner, task generation, ordering, immutable batch size and commit executor."""
function validate_settings_outcome(event, submitted)
    event.correlation_kind == "task" && event.producer == "display" ||
        error("Settings outcome has the wrong owner or identity domain")
    matching = filter(candidate -> candidate.correlation == event.correlation &&
        candidate.generation == event.generation &&
        candidate.correlation_kind == event.correlation_kind, submitted)
    length(matching) == 1 || error("Settings outcome lacks a unique submission")
    only(matching).sequence < event.sequence || error("Outcome preceded submission")
    only(matching).payload.first == event.payload.first ||
        error("Settings batch changed during execution")
    event.kind != "settings_save_committed" || event.payload.second == 0 ||
        error("Commit trace reports owner execution")
    return nothing
end

"""Check the full persisted startup and control intent through independent row reads."""
function validate_settings_committed_rows(database::String)
    rows = settings_database_rows(database)
    for (namespace, key, value) in [
        ("window", "width", 900), ("window", "height", 650),
        ("window", "mode", "fixed"), ("window", "layout", "landscape"),
        ("drawing", "dust_limit", 1400), ("drawing", "sound_enabled", 1),
        ("interface", "display_fps", 1), ("rendering", "limit_fps", 0),
        ("rendering", "simd", 0), ("rendering", "gpu_dust_instancing", 0)]
        require_setting_row(rows, namespace, key, value)
    end
    return rows
end

"""Require an exact committed preference value, not merely an in-memory observation."""
function require_setting_row(rows, namespace::String, key::String, expected)
    matching = filter(row -> row["namespace"] == namespace && row["key"] == key, rows)
    length(matching) == 1 || error("Missing or duplicate setting: $namespace.$key")
    row = only(matching)
    column = expected isa String ? "text_value" : "integer_value"
    row[column] == expected || error("Unexpected committed setting: $namespace.$key")
    return nothing
end

"""Prove restore, temporary overrides, disabled storage, final flush and failed writes."""
function run_settings_acceptance(binary::String)
    root = fresh_artifact_path("settings-persistence")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    records = NamedTuple[]
    fake_home = joinpath(root, "data-home")
    isolated_environment = ["XDG_DATA_HOME" => fake_home,
        "LOCALAPPDATA" => fake_home, "APPDATA" => fake_home]
    launch = (name, source, arguments; environment=Pair{String,String}[]) -> begin
        record = run_scenario_launch(binary, "settings-$name", source,
            joinpath(root, name), arguments;
            environment=vcat(isolated_environment, environment))
        push!(records, record)
        return validate_settings_launch(record)
    end
    source = name -> joinpath("tools", "scenarios", "settings", "$name.jsonl")
    first = launch("first", scenario_source("settings-persistence-acceptance"),
        ["--user-db=$database", "--persist",
        "--window-size=900x650", "--window-mode=fixed", "--layout=landscape",
        "--no-simd", "--no-gpu-dust-instancing"])
    first.state.settings.commit_count == 1 ||
        error("Settings edits did not form one batch")
    ispath(fake_home) && error("Custom database launch touched the default data directory")
    rows = validate_settings_committed_rows(database)
    restored = launch("restore", source("restore"), ["--user-db=$database"])
    restored.state.settings.window_width == 900 || error("Restored window width differs")
    restored.state.settings.window_height == 650 ||
        error("Restored window height differs")
    baseline = sha256(read(database))
    launch("override", source("override"),
        ["--user-db=$database", "--window-size=800x600"])
    sha256(read(database)) == baseline || error("Temporary CLI override changed database")
    settings_database_rows(database) == rows || error("CLI override changed saved rows")
    run_settings_storage_edges(launch, source, root, database, baseline)
    validate_settings_persist_rejection(binary, database, root, isolated_environment)
    return records
end

"""Verify completed-first and particle policy through committed rows and a fresh process."""
function run_completed_preferences_acceptance(binary::String)
    root = fresh_artifact_path("completed-preferences")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    records = NamedTuple[]
    for (name, source) in (
        ("save", "settings/completed-preferences-persistence-acceptance.jsonl"),
        ("restore", "settings/completed-restore.jsonl"))
        record = run_scenario_launch(binary, "completed-preferences-$name",
            joinpath("tools", "scenarios", source),
            joinpath(root, name), ["--user-db=$database"])
        validate_settings_launch(record)
        push!(records, record)
    end
    rows = settings_database_rows(database)
    require_setting_row(rows, "interface", "enable_particle_effects", 0)
    require_setting_row(rows, "animation", "open_completed", 1)
    return records
end

"""Require explicit startup persistence failure to exit nonzero without changing rows."""
function validate_settings_persist_rejection(binary, database, root, environment)
    baseline = sha256(read(database))
    process = capture_process(addenv(Cmd([binary, "--user-db=$database",
        "--persist", "--window-size=800x600"]), environment...))
    write(joinpath(root, "persist-rejected.stdout.log"), process.stdout)
    write(joinpath(root, "persist-rejected.stderr.log"), process.stderr)
    process.exit_code != 0 || error("Rejected explicit persistence exited successfully")
    occursin("Unable to persist explicit settings", process.stderr) ||
        error("Explicit persistence failed for an unexpected reason")
    sha256(read(database)) == baseline || error("Rejected persistence changed saved rows")
    validate_settings_process(process.stdout)
end

"""Exercise isolated no-store, shutdown-flush and genuine SQLite transaction failure."""
function run_settings_storage_edges(launch, source, root, database, baseline)
    fake_home = joinpath(root, "data-home")
    fake_default = joinpath(fake_home, "Euclid", "user.sqlite3")
    mkpath(dirname(fake_default))
    cp(database, fake_default)
    disabled = launch("no-database", source("no-database"), ["--no-user-db"];
        environment=["XDG_DATA_HOME" => fake_home, "LOCALAPPDATA" => fake_home,
            "APPDATA" => fake_home])
    disabled.state.settings.commit_count == 0 || error("Disabled storage submitted saves")
    sha256(read(fake_default)) == baseline ||
        error("Disabled storage changed default rows")
    sha256(read(database)) == baseline ||
        error("Disabled storage changed custom database")
    readdir(dirname(fake_default)) == ["user.sqlite3"] ||
        error("Disabled storage created database side files")
    flushed = launch("shutdown", source("shutdown"), ["--user-db=$database"])
    flushed.state.settings.pending_count == 0 || error("Shutdown left unsaved edits")
    require_setting_row(settings_database_rows(database), "drawing", "dust_limit", 1500)
    sqlite = Sys.which("sqlite3")
    fault = capture_process(Cmd([sqlite, database,
        "CREATE TRIGGER settings_acceptance_failure BEFORE INSERT ON user_setting " *
        "BEGIN SELECT RAISE(ABORT,'settings acceptance fault'); END"]))
    fault.exit_code == 0 ||
        error("Cannot create isolated failure fixture: $(fault.stderr)")
    degraded = launch("degraded", source("degraded"), ["--user-db=$database"])
    degraded.state.settings.failure_count == 3 ||
        error("Retries were not capped at three")
    degraded.state.settings.pending_count == 1 || error("Failed edit was not retained")
    require_setting_row(settings_database_rows(database), "drawing", "dust_limit", 1500)
end

"""Read durable Terminal history independently through SQLite's read-only CLI."""
function terminal_history_database_rows(path::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("Terminal history acceptance requires the sqlite3 CLI")
    query = "SELECT entry_id,source,mode,submitted_at_unix_ms," *
        "terminal_generation,source_revision FROM user_terminal_history ORDER BY entry_id"
    process = capture_process(Cmd([sqlite, "-readonly", "-json", path, query]))
    process.exit_code == 0 ||
        error("Terminal history inspection failed: $(process.stderr)")
    return isempty(strip(process.stdout)) ? Any[] : JSON.parse(process.stdout)
end

"""Require a successful debug scenario and its final allocator evidence."""
function validate_history_launch(record)
    scenario_passed(record) || error("Terminal history launch failed: $(record.name)")
    bundle = EuclidEvidence.inspect_bundle(joinpath(REPOSITORY_ROOT, record.artifacts))
    bundle.allocations.bad_frees == 0 ||
        error("Terminal history launch reported bad frees")
    path = joinpath(REPOSITORY_ROOT, record.artifacts)
    validate_settings_process(read(joinpath(path, "process.stdout.log"), String))
    return bundle
end

"""Run one history phase against the isolated database and fake home."""
function launch_history_phase(binary::String, root::String, database::String,
    fake_home::String, phase::String, source::String)
    record = run_scenario_launch(binary, "terminal-history-$phase", source,
        joinpath(root, phase), ["--user-db=$database"];
        environment=["XDG_DATA_HOME" => fake_home,
            "LOCALAPPDATA" => fake_home, "APPDATA" => fake_home],
        diagnostics=true)
    validate_history_launch(record)
    return record
end

"""Run user-exercise browsing, mutation, and restart checks on isolated SQLite data."""
function run_user_exercise_persistence_acceptance(binary::String)
    root = fresh_artifact_path("user-exercise-persistence")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    fake_home = joinpath(root, "data-home")
    records = NamedTuple[]
    seed = launch_user_exercise_phase(binary, root, database, fake_home,
        "seed", joinpath("tools", "scenarios", "exercises", "user-exercises",
            "seed.jsonl"))
    push!(records, seed)
    validate_user_exercise_seed(database)
    workflow = launch_user_exercise_phase(binary, root, database, fake_home,
        "workflow", scenario_source("user-exercise-persistence-acceptance"))
    push!(records, workflow)
    identity = validate_user_exercise_retirement(database)
    restart = launch_user_exercise_phase(binary, root, database, fake_home,
        "restart", joinpath("tools", "scenarios", "exercises", "user-exercises",
            "restart.jsonl");
        identity)
    push!(records, restart)
    persisted_identity = validate_user_exercise_retirement(database)
    persisted_identity == identity ||
        error("User exercise UUID tombstone changed across the final restart")
    ispath(fake_home) && error("User exercise acceptance touched the default data home")
    return records
end

"""Launch one isolated user-exercise phase and require complete semantic evidence."""
function launch_user_exercise_phase(binary, root, database, fake_home, phase, source;
    identity=nothing)
    environment = Pair{String,String}[
        "XDG_DATA_HOME" => fake_home,
        "LOCALAPPDATA" => fake_home,
        "APPDATA" => fake_home,
    ]
    isnothing(identity) || push!(
        environment, "EUCLID_ACCEPTANCE_EXERCISE_ID" => identity)
    record = run_scenario_launch(binary, "user-exercise-$phase", source,
        joinpath(root, phase), ["--user-db=$database"]; environment, diagnostics=true)
    validate_user_exercise_launch(record)
    return record
end

"""Reject incomplete exercise scenarios and any reported native bad frees."""
function validate_user_exercise_launch(record)
    scenario_passed(record) ||
        error("User exercise launch failed: $(record.name)")
    bundle = EuclidEvidence.inspect_bundle(
        joinpath(REPOSITORY_ROOT, record.artifacts))
    bundle.allocations.bad_frees == 0 ||
        error("User exercise launch reported bad frees: $(record.name)")
    return bundle
end

"""Require the seed process to leave the renamed exercise durably available."""
function validate_user_exercise_seed(database)
    rows = user_exercise_database_query(database,
        "SELECT reference,title,instructions FROM user_exercise")
    length(rows) == 1 || error("User exercise seed did not persist one active record")
    row = only(rows)
    row["reference"] == "phase33-renamed" ||
        error("User exercise rename was not persisted")
    row["instructions"] == "Instructions after rename." ||
        error("User exercise instructions were not persisted")
end

"""Require deletion to preserve the UUID tombstone and all retired aliases."""
function validate_user_exercise_retirement(database)
    active = user_exercise_database_query(database,
        "SELECT exercise_id FROM user_exercise")
    isempty(active) || error("Deleted user exercise remains active")
    retired = user_exercise_database_query(database,
        "SELECT reference FROM user_exercise_retired_reference " *
        "ORDER BY reference")
    references = Set(row["reference"] for row in retired)
    references == Set(["phase33-original", "phase33-renamed", "phase33-final"]) ||
        error("User exercise aliases did not all remain retired")
    identities = user_exercise_database_query(database,
        "SELECT DISTINCT lower(hex(exercise_id)) AS identity " *
        "FROM user_exercise_retired_reference WHERE identity_retired=1")
    length(identities) == 1 || error("User exercise UUID tombstone was not persisted")
    hex = only(identities)["identity"]
    length(hex) == 32 || error("Persisted user exercise UUID has an invalid length")
    return string(hex[1:8], "-", hex[9:12], "-", hex[13:16], "-",
        hex[17:20], "-", hex[21:32])
end

"""Query the isolated acceptance database through a separate read-only SQLite process."""
function user_exercise_database_query(path::String, query::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("User exercise acceptance requires the sqlite3 CLI")
    process = capture_process(Cmd([sqlite, "-readonly", "-json", path, query]))
    process.exit_code == 0 ||
        error("User exercise database inspection failed: $(process.stderr)")
    return isempty(strip(process.stdout)) ? Any[] : JSON.parse(process.stdout)
end

"""Create a genuine isolated SQLite failure for the next durable history insert."""
function inject_terminal_history_insert_failure(database::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("Terminal history acceptance requires the sqlite3 CLI")
    statement = "CREATE TRIGGER terminal_history_acceptance_reject_insert " *
        "BEFORE INSERT ON user_terminal_history BEGIN " *
        "SELECT RAISE(ABORT,'terminal history acceptance fault'); END"
    process = capture_process(Cmd([sqlite, database, statement]))
    process.exit_code == 0 ||
        error("Cannot create isolated history failure fixture: $(process.stderr)")
end

"""Create a genuine isolated SQLite failure for a durable history delete."""
function inject_terminal_history_clear_failure(database::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("Terminal history acceptance requires the sqlite3 CLI")
    statement = "CREATE TRIGGER terminal_history_acceptance_reject_delete " *
        "BEFORE DELETE ON user_terminal_history BEGIN " *
        "SELECT RAISE(ABORT,'terminal history clear acceptance fault'); END"
    process = capture_process(Cmd([sqlite, database, statement]))
    process.exit_code == 0 ||
        error("Cannot create isolated clear failure fixture: $(process.stderr)")
end

"""Prove session-only defaults, cross-launch retention, visibility, and failure reporting."""
function run_terminal_history_acceptance(binary::String)
    root = fresh_artifact_path("terminal-history-persistence")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    fake_home = joinpath(root, "data-home")
    records = NamedTuple[]
    first = launch_history_phase(binary, root, database, fake_home,
        "session-only", scenario_source("terminal-history-persistence-acceptance"))
    push!(records, first)
    isempty(terminal_history_database_rows(database)) ||
        error("Default-off submission created durable history")
    isempty(filter(row -> row["namespace"] == "terminal" &&
        row["key"] == "persist_history", settings_database_rows(database))) ||
        error("Default-off preference was unexpectedly stored")
    run_terminal_history_durable_phases(binary, root, database, fake_home, records)
    run_terminal_history_delete_phases(binary, root, database, fake_home, records)
    inject_terminal_history_insert_failure(database)
    failure_source = joinpath("tools", "scenarios", "terminal", "history",
        "write-failure.jsonl")
    failed = launch_history_phase(binary, root, database, fake_home,
        "write-failure", failure_source)
    push!(records, failed)
    length(terminal_history_database_rows(database)) == 1 ||
        error("Failed durable write changed retained history")
    ispath(fake_home) && error("Custom database acceptance touched the default data home")
    return records
end

"""Record a named take, reopen its database in a new process, and replay it."""
function run_terminal_recording_acceptance(binary::String)
    root = fresh_artifact_path("terminal-recording")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    fake_home = joinpath(root, "data-home")
    environment = ["XDG_DATA_HOME" => fake_home,
        "LOCALAPPDATA" => fake_home, "APPDATA" => fake_home]
    records = NamedTuple[]
    save = launch_terminal_recording_phase(binary, root, database, environment,
        "save", scenario_source("terminal-recording-acceptance"))
    push!(records, save)
    validate_terminal_recording_rows(database)
    playback_source = joinpath("tools", "scenarios", "terminal", "recording",
        "playback-after-restart.jsonl")
    playback = launch_terminal_recording_phase(binary, root, database, environment,
        "playback", playback_source)
    push!(records, playback)
    validate_terminal_recording_trace(playback)
    ispath(fake_home) && error("Custom database acceptance touched the default data home")
    return records
end

"""Launch one isolated Terminal recording phase and require clean allocation evidence."""
function launch_terminal_recording_phase(
    binary::String, root::String, database::String, environment, phase::String,
    source::String)
    record = run_scenario_launch(binary, "terminal-recording-$phase", source,
        joinpath(root, phase), ["--user-db=$database"];
        environment, diagnostics=true)
    scenario_passed(record) ||
        error("Terminal recording phase failed: $(record.name)")
    artifact_path = joinpath(REPOSITORY_ROOT, record.artifacts)
    bundle = EuclidEvidence.inspect_bundle(artifact_path)
    bundle.allocations.bad_frees == 0 ||
        error("Terminal recording phase reported bad frees: $(record.name)")
    process_output = read(joinpath(artifact_path, "process.stdout.log"), String) *
        read(joinpath(artifact_path, "process.stderr.log"), String)
    !occursin("Accepted Terminal action is not recorded", process_output) ||
        error("Terminal recording phase accepted an unrecorded animation action")
    validate_settings_process(read(joinpath(artifact_path, "process.stdout.log"), String))
    return record
end

"""Read a recording query from the acceptance-only database through SQLite JSON."""
function terminal_recording_query(database::String, query::String)
    sqlite = Sys.which("sqlite3")
    sqlite === nothing && error("Terminal recording acceptance requires sqlite3")
    process = capture_process(Cmd([sqlite, "-readonly", "-json", database, query]))
    process.exit_code == 0 ||
        error("Terminal recording database query failed: $(process.stderr)")
    return isempty(strip(process.stdout)) ? Any[] : JSON.parse(process.stdout)
end

"""Require complete saved metadata and ordered fixed-width action rows."""
function validate_terminal_recording_rows(database::String)
    definitions = terminal_recording_query(database,
        "SELECT name,format_version,action_count FROM user_recording " *
        "WHERE name='Phase 4 Take'")
    length(definitions) == 1 || error("Saved Terminal recording is missing")
    definition = only(definitions)
    definition["format_version"] == 2 && definition["action_count"] == 15 ||
        error("Saved Terminal recording metadata changed")
    actions = terminal_recording_query(database,
        "SELECT sequence,format_version,length(payload) AS payload_bytes " *
        "FROM user_recording_action WHERE name='Phase 4 Take' ORDER BY sequence")
    [row["sequence"] for row in actions] == collect(1:15) ||
        error("Saved Terminal recording action order is incomplete")
    all(row -> row["format_version"] == 2 && row["payload_bytes"] == 512, actions) ||
        error("Saved Terminal recording action encoding is invalid")
    return actions
end

"""Require correlated action events in sequence followed by terminal completion."""
function validate_terminal_recording_trace(record)
    trace_path = joinpath(REPOSITORY_ROOT, record.artifacts, "evidence.bin")
    actions = EuclidEvidence.query_trace(trace_path;
        kind="recording_playback_action_completed", limit=32)
    completions = EuclidEvidence.query_trace(trace_path;
        kind="recording_playback_completed", limit=4)
    expected_kinds = UInt32[5, 0, 1, 2, 6, 3, 4, 5, 0, 12, 13, 14, 9, 15, 16]
    identity = validate_terminal_recording_actions(actions, expected_kinds)
    validate_terminal_recording_completion(completions, identity, actions)
    return nothing
end

"""Prove a recording exchange round trip across isolated source and destination stores."""
function run_collection_recording_roundtrip(binary::String)
    root = fresh_artifact_path("collection-recording-roundtrip")
    mkpath(root)
    source_database = joinpath(root, "source.sqlite3")
    imported_database = joinpath(root, "imported.sqlite3")
    fake_home = joinpath(root, "data-home")
    export_path = joinpath(REPOSITORY_ROOT, ".build", "recording-roundtrip.euclid")
    mkpath(dirname(export_path))
    isfile(export_path) && rm(export_path)
    environment = ["XDG_DATA_HOME" => fake_home,
        "LOCALAPPDATA" => fake_home, "APPDATA" => fake_home]
    source_record = run_collection_recording_phase(
        binary, root, "source", source_database; environment)
    validate_collection_recording_trace(source_record)
    isfile(export_path) || error("Collection recording export was not published")

    imported = run_collection_recording_phase(
        binary, root, "import", imported_database; environment)
    validate_collection_recording_trace(imported; verify_replay=true)
    source_ids = collection_recording_rows(source_database)
    imported_ids = collection_recording_rows(imported_database)
    validate_collection_recording_import(source_ids, imported_ids)

    reimported = run_collection_recording_phase(
        binary, root, "reimport", imported_database; environment)
    reimported_ids = collection_recording_rows(imported_database)
    validate_collection_recording_reimport(
        only(source_ids), only(imported_ids), reimported_ids)
    validate_collection_recording_completion_figure(source_record, imported)
    ispath(fake_home) && error("Recording round trip touched the default data home")
    isfile(export_path) && rm(export_path)
    return NamedTuple[source_record, imported, reimported]
end

"""Run one round-trip phase in its isolated store and require complete evidence."""
function run_collection_recording_phase(binary, root, phase, database; environment)
    script = joinpath("tools", "scenarios", "terminal", "recording",
        "collection-roundtrip-$phase.jsonl")
    record = run_scenario_launch(binary,
        "collection-recording-roundtrip-$phase", script, joinpath(root, phase),
        ["--user-db=$database", "--semantic-trace-events=runtime,domain,scenario"];
        environment, diagnostics=true)
    scenario_passed(record) || error("Collection recording $phase phase failed")
    return record
end

"""Require two independent copies without replacing the first import."""
function validate_collection_recording_reimport(source, imported, rows)
    length(rows) == 2 ||
        error("Reimport did not create a second independent collection")
    collection_recording_rows_distinct(rows[1], rows[2]) ||
        error("Reimport reused a Collection, recording, or placement identity")
    imported in rows ||
        error("Reimport replaced the first imported recording")
    all(row -> collection_recording_payloads_equal(source, row), rows) ||
        error("Reimport changed recording actions or placement notes")
    return nothing
end

"""Verify that the first import preserves one recording and note under fresh IDs."""
function validate_collection_recording_import(source_rows, imported_rows)
    length(source_rows) == 1 && length(imported_rows) == 1 ||
        error("Round trip did not preserve exactly one collection recording")
    source, imported = only(source_rows), only(imported_rows)
    source["note_text"] == "\\textbf{Recorded construction}\n\nThe line crosses the circle." &&
        source["notes_on_top"] == 1 ||
        error("The recording placement note was not saved")
    collection_recording_rows_distinct(source, imported) ||
        error("Import reused a source recording, entry, or collection identity")
    collection_recording_payloads_equal(source, imported) ||
        error("Imported recording actions or placement notes changed")
    return nothing
end

"""Read durable exchange identities, placement notes, and exact action payloads."""
function collection_recording_rows(database::String)
    query = "SELECT hex(r.recording_id) AS recording_id,hex(e.entry_id) AS entry_id," *
        "hex(e.collection_id) AS collection_id,r.title,r.action_count,n.note_text,n.notes_on_top," *
        "group_concat(hex(a.payload),'|' ORDER BY a.sequence) AS payloads " *
        "FROM user_recording r " *
        "JOIN user_collection_entry e ON e.recording_id=r.recording_id " *
        "JOIN user_recording_action a ON a.recording_id=r.recording_id " *
        "LEFT JOIN user_collection_note n ON n.collection_id=e.collection_id AND n.entry_id=e.entry_id " *
        "GROUP BY r.recording_id,e.entry_id,e.collection_id"
    return terminal_recording_query(database, query)
end

"""Require fresh IDs across one source and imported recording row."""
function collection_recording_rows_distinct(first, second)
    all(key -> first[key] != second[key],
        ("recording_id", "entry_id", "collection_id"))
end

"""Require recording actions and placement notes to survive export and import."""
collection_recording_payloads_equal(first, second) =
    first["title"] == second["title"] &&
    first["action_count"] == second["action_count"] &&
    first["payloads"] == second["payloads"] &&
    first["note_text"] == second["note_text"] &&
    first["notes_on_top"] == second["notes_on_top"]

"""Prove ordered playback and optionally both restart paths on the imported take."""
function validate_collection_recording_trace(record; verify_replay::Bool=false)
    trace_path = joinpath(REPOSITORY_ROOT, record.artifacts, "evidence.bin")
    actions = EuclidEvidence.query_trace(trace_path;
        kind="recording_playback_action_completed", limit=16)
    completions = EuclidEvidence.query_trace(trace_path;
        kind="recording_playback_completed", limit=4)
    kinds = UInt32[5, 2, 1]
    if !verify_replay
        identity = validate_terminal_recording_actions(actions, kinds)
        validate_terminal_recording_completion(completions, identity, actions)
        return nothing
    end
    validate_collection_recording_replays(actions, completions, kinds)
    return nothing
end

"""Check the interrupted prefix, full Play restart, and timed loop of one request."""
function validate_collection_recording_replays(actions, completions, kinds)
    prefix_count = length(actions) - length(kinds) - 1
    1 <= prefix_count < length(kinds) ||
        error("Show Completed did not interrupt a timed recording in progress")
    identity = validate_terminal_recording_actions(
        actions[1:prefix_count], kinds[1:prefix_count])
    run = actions[prefix_count+1:end-1]
    validate_terminal_recording_actions(run, kinds)
    validate_terminal_recording_completion(completions, identity, run)
    loop_start = validate_terminal_recording_actions(actions[end:end], kinds[1:1])
    loop_start.correlation == identity.correlation &&
        loop_start.generation == identity.generation ||
        error("Collection playback did not loop the retained take")
    loop_start.sequence > first(completions).sequence &&
        59 <= loop_start.tick - first(completions).tick <= 62 ||
        error("Collection playback did not hold the final frame for one second")
    return nothing
end

"""Compare the source playback figure with the imported completed figure."""
function validate_collection_recording_completion_figure(source, imported)
    source_bundle = EuclidEvidence.inspect_bundle(
        joinpath(REPOSITORY_ROOT, source.artifacts))
    imported_bundle = EuclidEvidence.inspect_bundle(
        joinpath(REPOSITORY_ROOT, imported.artifacts))
    source_state = source_bundle.state
    imported_state = imported_bundle.state
    imported_state["transform_count"] == source_state["transform_count"] &&
        imported_state["arc_count"] == source_state["arc_count"] ||
        error("Imported completed figure differs from the source figure")
end

"""Check every completed action's sequence, kind, cursor, and shared identity."""
function validate_terminal_recording_actions(actions, expected_kinds)
    length(actions) == length(expected_kinds) ||
        error("Playback did not emit one completion event per saved action")
    identity = first(actions)
    identity.correlation != 0 && identity.generation != 0 ||
        error("Playback action evidence lacks request identity")
    [event.revision for event in actions] == UInt64.(1:length(expected_kinds)) ||
        error("Playback action evidence is out of order")
    [event.payload.first for event in actions] == expected_kinds ||
        error("Playback action evidence changed action kinds")
    for (index, event) in enumerate(actions)
        event.correlation == identity.correlation &&
            event.generation == identity.generation &&
            event.payload.second == UInt32(index) ||
            error("Playback action evidence changed request or cursor identity")
    end
    return identity
end

"""Require one terminal event for the same run after its last action."""
function validate_terminal_recording_completion(completions, identity, actions)
    length(completions) == 1 || error("Playback completion evidence is missing")
    completed = only(completions)
    completed.correlation == identity.correlation &&
        completed.generation == identity.generation &&
        completed.payload.first == length(actions) &&
        completed.payload.second == length(actions) &&
        completed.sequence > last(actions).sequence ||
        error("Playback completion does not follow the complete ordered take")
    return nothing
end

"""Prove all-scope clear succeeds off-preference and failed clear retains both scopes."""
function run_terminal_history_delete_phases(binary, root, database, fake_home, records)
    clear_source = joinpath("tools", "scenarios", "terminal", "history",
        "clear-success.jsonl")
    cleared = launch_history_phase(binary, root, database, fake_home,
        "clear-success", clear_source)
    push!(records, cleared)
    isempty(terminal_history_database_rows(database)) ||
        error("Confirmed clear retained durable history while persistence was off")
    require_setting_row(settings_database_rows(database), "terminal",
        "persist_history", 0)
    seeded = launch_history_phase(binary, root, database, fake_home,
        "clear-failure-seed", joinpath("tools", "scenarios", "terminal", "history",
            "persist-and-submit.jsonl"))
    push!(records, seeded)
    validate_terminal_history_rows("clear-failure-seed",
        terminal_history_database_rows(database))
    inject_terminal_history_clear_failure(database)
    failed_clear = launch_history_phase(binary, root, database, fake_home,
        "clear-failure", joinpath("tools", "scenarios", "terminal", "history",
            "clear-failure.jsonl"))
    push!(records, failed_clear)
    validate_terminal_history_rows("failed clear", terminal_history_database_rows(database))
    require_setting_row(settings_database_rows(database), "terminal",
        "persist_history", 0)
end

"""Prove opt-in writes survive launches and disabling only hides saved rows."""
function run_terminal_history_durable_phases(binary, root, database, fake_home, records)
    source = name -> joinpath("tools", "scenarios", "terminal", "history", "$name.jsonl")
    for (phase, filename) in [
        ("persist-and-submit", "persist-and-submit"),
        ("persist-off-hides", "persist-off-hides"),
        ("persist-on-recalls", "persist-on-recalls"),
    ]
        record = launch_history_phase(binary, root, database, fake_home, phase,
            source(filename))
        push!(records, record)
        validate_terminal_history_rows(phase, terminal_history_database_rows(database))
        expected_setting = phase == "persist-off-hides" ? 0 : 1
        require_setting_row(settings_database_rows(database), "terminal",
            "persist_history", expected_setting)
    end
end

"""Check durable row retention at each lifecycle boundary."""
function validate_terminal_history_rows(phase::String, rows)
    expected_count = phase == "persist-on-recalls" ? 2 : 1
    length(rows) == expected_count ||
        error("Unexpected durable history row count after $phase")
    all(row -> row["source"] == "2001 + 7", rows) ||
        error("Durable Terminal history source changed after $phase")
end

"""Return whether a scenario record represents an unqualified successful run."""
scenario_passed(record) = record.result == "passed" && record.trace_complete &&
    record.exit_code == 0

include(joinpath(@__DIR__, "favorites_scenarios.jl"))

"""Prove a user exercise linked from a persisted collection note loads fresh instructions."""
function run_dynview_exercise_links_acceptance(binary::String)
    root = fresh_artifact_path("dynview-exercise-links")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    fake_home = joinpath(root, "data-home")
    records = NamedTuple[]
    push!(records, launch_user_exercise_phase(binary, root, database, fake_home,
        "seed", joinpath("tools", "scenarios", "exercises", "user-exercises",
            "seed.jsonl")))
    push!(records, favorites_launch(binary, root, database, "collections",
        scenario_source("empty-collections-acceptance")))
    push!(records, favorites_launch(binary, root, database, "membership",
        scenario_source("collection-membership-acceptance")))
    push!(records, favorites_launch(binary, root, database, "note-link",
        scenario_source("dynview-exercise-links-acceptance")))
    notes = collection_note_database_rows(database)
    length(notes) == 1 || error("Dynview exercise-link note was not persisted")
    notes[1]["note_text"] ==
        "\\href{euclid:exercise/user/phase33-renamed}{Open the user exercise instructions from this saved collection note. Open the user exercise instructions from this saved collection note. Open the user exercise instructions from this saved collection note.}" ||
        error("Dynview exercise-link note changed before it was read")
    ispath(fake_home) && error("Exercise-link acceptance touched the default data home")
    return records
end

"""Exercise explorer grammar, help, recall, and scaled layouts with isolated data."""
function run_terminal_history_explorer_acceptance(binary::String)
    root = fresh_artifact_path("terminal-history-explorer")
    mkpath(root)
    database = joinpath(root, "user.sqlite3")
    fake_home = joinpath(root, "data-home")
    records = NamedTuple[]
    for (phase, source) in [
        ("interaction", scenario_source("terminal-history-explorer-acceptance")),
        ("layouts", joinpath("tools", "scenarios", "terminal", "history",
            "explorer-layouts.jsonl")),
        ("search", joinpath("tools", "scenarios", "terminal", "history",
            "explorer-search.jsonl")),
    ]
        phase_database = phase == "search" ? joinpath(root, "search.sqlite3") : database
        record = run_scenario_launch(binary, "terminal-history-explorer-$phase",
            source, joinpath(root, phase),
            ["--user-db=$phase_database", "--window-size=1280x1000", "--layout=landscape"];
            environment=["XDG_DATA_HOME" => fake_home,
                "LOCALAPPDATA" => fake_home, "APPDATA" => fake_home],
            diagnostics=true)
        validate_history_launch(record)
        push!(records, record)
    end
    ispath(fake_home) && error("Explorer acceptance touched the default data home")
    return records
end

"""Identify orchestrated workflows independently of their source file locations."""
function scenario_workflows()
    return [
        "terminal-history-explorer-acceptance" =>
            run_terminal_history_explorer_acceptance,
        "terminal-history-persistence-acceptance" => run_terminal_history_acceptance,
        "terminal-recording-acceptance" => run_terminal_recording_acceptance,
        "collection-recording-roundtrip-acceptance" =>
            run_collection_recording_roundtrip,
        "user-exercise-persistence-acceptance" =>
            run_user_exercise_persistence_acceptance,
        "dynview-exercise-links-acceptance" =>
            run_dynview_exercise_links_acceptance,
        "settings-persistence-acceptance" => run_settings_acceptance,
        "completed-preferences-persistence-acceptance" =>
            run_completed_preferences_acceptance,
        "collections-favorites-acceptance" => run_favorites_acceptance,
        "favorite-name-editing-acceptance" =>
            run_favorite_name_editing_acceptance,
        "empty-collections-acceptance" => run_empty_collections_acceptance,
        "collection-heads-acceptance" => run_collection_heads_acceptance,
        "collection-delete-acceptance" => run_collection_delete_acceptance,
        "collection-membership-acceptance" => run_collection_membership_acceptance,
        "collection-notes-acceptance" => run_collection_notes_acceptance]
end

"""Dispatch acceptance workflows explicitly, otherwise launch one ordinary scenario."""
function run_named_scenario(binary::String, name::String)
    for (workflow_name, launch) in scenario_workflows()
        name == workflow_name && return launch(binary)
    end
    return [run_scenario(binary, name)]
end

"""List public names, feature categories, launch kinds, and source paths without running."""
function write_scenario_listing(io::IO, format::Symbol; root=SCENARIO_ROOT)
    sources = scenario_sources(root)
    workflows = first.(scenario_workflows())
    records = [(name=name, category=replace(dirname(sources[name]), '\\' => '/'),
        kind=name in workflows ? "workflow" : "scenario", file=sources[name])
        for name in sort!(collect(keys(sources)))]
    if format == :json
        println(io, JSON.json((schema_version=SCENARIO_SCHEMA_VERSION,
            scenarios=records)))
    else
        println(io, "NAME  CATEGORY  KIND  SOURCE")
        for record in records
            println(io,
                "$(record.name)  $(record.category)  $(record.kind)  $(record.file)")
        end
    end
    return nothing
end

"""Write scenario records as stable machine-readable JSON."""
function write_json_report(io::IO, records)
    report = (schema_version=SCENARIO_SCHEMA_VERSION,
        passed=all(scenario_passed, records), scenarios=records)
    println(io, JSON.json(report))
end

"""Write concise human-readable scenario outcomes and artifact locations."""
function write_text_report(io::IO, records)
    for record in records
        status = uppercase(record.result)
        println(io, "$status  $(record.name)  $(record.artifacts)")
        if !scenario_passed(record)
            println(io, "       reason=$(record.reason) failed_step=$(record.failed_step)")
        end
    end
end

"""Run the selected scenario set and return a process-style status."""
function run_selected(binary::String, options::ScenarioOptions; io::IO=stdout)
    records = NamedTuple[]
    for name in options.names
        append!(records, run_named_scenario(binary, name))
    end
    options.format == :json ? write_json_report(io, records) :
        write_text_report(io, records)
    return all(scenario_passed, records) ? 0 : 1
end

"""Run the standalone scenario boundary used by the repository driver."""
function main(arguments::Vector{String}=collect(ARGS))
    binaries = filter(startswith("--binary="), arguments)
    length(binaries) <= 1 || error("scenario runner accepts only one --binary=PATH")
    options = parse_scenario_options(filter(
        argument -> !startswith(argument, "--binary="), arguments))
    if options.listing
        write_scenario_listing(stdout, options.format)
        return 0
    end
    isempty(binaries) && error("scenario runner requires --binary=PATH")
    binary = String(split(only(binaries), "="; limit=2)[2])
    isfile(binary) || error("Scenario binary is missing: $binary")
    return run_selected(binary, options)
end

end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(EuclidScenarioRunner.main())
end
