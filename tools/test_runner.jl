#!/usr/bin/env julia

module EuclidTestRunner

include("build_config.jl")
using .EuclidBuildConfiguration: native_linker_flags, native_runtime_environment,
    native_test_linker_flags
using Serialization
include("test_cache.jl")
using .EuclidTestCache

pushfirst!(LOAD_PATH, joinpath(@__DIR__, "analysis"))
using JSON

const REPOSITORY_ROOT = normpath(joinpath(@__DIR__, ".."))
const JULIA_EXE = Base.julia_cmd().exec[1]
const JULIA_TEST_RUNNER = joinpath(
    REPOSITORY_ROOT, "src", "julia", "test", "runtests.jl")
const JULIA_TEST_REPORTER = joinpath(REPOSITORY_ROOT, "tools", "julia_test_reporter.jl")
const JULIA_TEST_PROJECT = joinpath(REPOSITORY_ROOT, "src", "julia")
const HISTORY_SEARCH_ORACLE_SCRIPT = joinpath(
    REPOSITORY_ROOT, "tools", "test", "history_search_oracle.jl")
const ODIN_SOURCE_ROOT = joinpath(REPOSITORY_ROOT, "src")
const ODIN_TEST_BINARY = joinpath(
    REPOSITORY_ROOT, "bin", Sys.iswindows() ? "euclid_tests.exe" : "euclid_tests")
const DEBUG_MCP_TEST_BINARY = joinpath(
    REPOSITORY_ROOT, "bin",
    Sys.iswindows() ? "debug_mcp_tests.exe" : "debug_mcp_tests")
const ANSI_RESET = "\e[0m"
const ANSI_BOLD = "\e[1m"
const ANSI_BOLD_GREEN = "\e[1;32m"
const ANSI_BOLD_RED = "\e[1;31m"
const ANSI_YELLOW = "\e[33m"

struct SuiteDefinition
    name::String
    language::String
end

struct TestResult
    name::String
    language::String
    package::String
    file::String
    line::Int
    status::String
    elapsed_ns::Union{Nothing, UInt64}
    message::Union{Nothing, String}
end

struct TestLocation
    file::String
    line::Int
end

mutable struct RunnerOptions
    selected_suite::Union{Nothing,String}
    format::String
    color::Symbol
    selected_test::Union{Nothing,String}
    selected_package::Union{Nothing,String}
    force::Bool
end

const RUNNER_OPTION_FIELDS = Dict(
    "--format" => :format,
    "--color" => :color,
    "--test" => :selected_test,
    "--package" => :selected_package)

struct SuiteResult
    name::String
    language::String
    tests::Union{Nothing, Int}
    elapsed_ns::UInt64
    status::String
    output::String
    records::Vector{TestResult}
end

"""Return all application test suite definitions."""
function suite_definitions()
    return [
        SuiteDefinition("julia", "Julia"),
        SuiteDefinition("odin", "Odin"),
    ]
end

"""Assemble the Odin test command with native linkage and reporting controls."""
function odin_test_command(linker_flags::String; source_path::String=ODIN_SOURCE_ROOT,
    report_path::String="", selected_test=nothing)
    odin_command = [
        "odin",
        "test",
        source_path,
        "-all-packages",
        "-out:$ODIN_TEST_BINARY",
        "-define:EUCLID_ENABLE_HARNESS=true",
        "-define:EUCLID_ENABLE_SCENARIOS=true",
    ]
    !isempty(report_path) && push!(odin_command,
        "-define:ODIN_TEST_JSON_REPORT=$report_path")
    selected_test !== nothing && push!(odin_command,
        "-define:ODIN_TEST_NAMES=$selected_test")
    linker_flags = native_test_linker_flags(linker_flags)
    if !isempty(linker_flags)
        push!(odin_command, "-extra-linker-flags:$linker_flags")
    end
    return odin_command
end

"""Resolve a selected package beneath src without permitting traversal."""
function odin_source_path(selected_package)
    selected_package === nothing && return ODIN_SOURCE_ROOT
    isabspath(selected_package) && return nothing
    components = splitpath(normpath(selected_package))
    any(component -> component == "..", components) && return nothing
    path = normpath(joinpath(ODIN_SOURCE_ROOT, components...))
    return isdir(path) ? path : nothing
end

"""Discover Odin test procedure locations beneath one source path."""
function discover_odin_locations(source_path::String)
    locations = Dict{String,TestLocation}()
    for (directory, _, filenames) in walkdir(source_path)
        for filename in filter(name -> endswith(name, ".odin"), filenames)
            path = joinpath(directory, filename)
            content = read(path, String)
            package_match = match(
                r"(?m)^package\s+([A-Za-z_][A-Za-z0-9_]*)", content)
            package_match === nothing && continue
            package = package_match[1]
            pattern = Regex(
                raw"(?m)^\s*@\(test\)\s*\n\s*" *
                raw"([A-Za-z_][A-Za-z0-9_]*)\s*::\s*proc\b")
            for test_match in eachmatch(pattern, content)
                offset = test_match.offsets[1]
                prefix = SubString(content, 1, prevind(content, offset))
                line = count(==('\n'), prefix) + 1
                name = test_match[1]
                relative_path = replace(relpath(path, REPOSITORY_ROOT), '\\' => '/')
                locations["$package.$name"] = TestLocation(relative_path, line)
            end
        end
    end
    return locations
end

"""Apply one recognized named command-line option to mutable parser state."""
function apply_named_option!(options::RunnerOptions, argument::String)
    if argument == "--force"
        options.force = true
        return true
    end
    parts = split(argument, "="; limit=2)
    length(parts) == 2 || return false
    field = get(RUNNER_OPTION_FIELDS, parts[1], nothing)
    field === nothing && return false
    value = field == :color ? Symbol(parts[2]) : parts[2]
    setproperty!(options, field, value)
    return true
end

"""Return exact test names declared directly in one Odin package directory."""
function odin_package_test_names(source_path::String, locations)
    relative_directory = replace(relpath(source_path, REPOSITORY_ROOT), '\\' => '/')
    return sort([name for (name, location) in locations
        if dirname(location.file) == relative_directory])
end

"""Resolve the exact Odin selection for a package and optional test name."""
function odin_selection(source_path::String, selected_package, selected_test,
    locations)
    selected_test !== nothing && return selected_test
    selected_package === nothing && return nothing
    names = odin_package_test_names(source_path, locations)
    return isempty(names) ? "" : join(names, ',')
end

"""Write test-runner command-line usage information."""
function usage(io::IO=stdout)
    println(io, "Usage: julia tools/test_runner.jl [SUITE] [OPTIONS]")
    println(io)
    println(io, "Run Euclid application test suites.")
    println(io)
    println(io, "Options:")
    println(io, "  --format=text|json         Select human or machine output")
    println(io, "  --color=auto|always|never  Control text report colors")
    println(io, "  --test=NAME                Run one named Odin test")
    println(io, "  --package=PATH             Run one Odin package beneath src/")
    println(io, "  --force                    Run Julia tests even on a cache hit")
    println(io, "  -h, --help                 Show this help")
    println(io)
    println(io, "Suites:")
    for suite in suite_definitions()
        println(io, "  $(suite.name)  $(suite.language) tests")
    end
end

"""Parse test-runner suite and output options."""
function parse_options(arguments::Vector{String})
    options = RunnerOptions(nothing, "text", :auto, nothing, nothing, false)

    for argument in arguments
        if argument in ("-h", "--help")
            return :help
        elseif apply_named_option!(options, argument)
            continue
        elseif startswith(argument, "-")
            return "unknown option: $argument"
        elseif options.selected_suite !== nothing
            return "only one suite may be selected"
        else
            options.selected_suite = argument
        end
    end

    options.format in ("text", "json") ||
        return "unsupported format: $(options.format)"
    options.color in (:auto, :always, :never) ||
        return "unsupported color mode: $(options.color)"
    options.selected_test == "" && return "test name must not be empty"
    options.selected_package == "" && return "package path must not be empty"
    return options
end

"""Select one requested suite or all available suites."""
function select_suites(selected_suite)
    suites = suite_definitions()
    selected_suite === nothing && return suites
    selected = filter(suite -> suite.name == selected_suite, suites)
    isempty(selected) && return nothing
    return selected
end

"""Execute a command, retaining combined output and elapsed time."""
function capture_command(command::Cmd)
    output = IOBuffer()
    started = time_ns()
    process = run(pipeline(ignorestatus(command), stdout=output, stderr=output))
    return (
        exit_code=process.exitcode,
        elapsed_ns=UInt64(time_ns() - started),
        output=String(take!(output)))
end

"""Convert serialized Julia reporter values into public test records."""
function julia_test_records(values)
    return [TestResult(
        value.name, "Julia", value.package, value.file, value.line,
        value.status, value.elapsed_ns, value.message) for value in values]
end

"""Execute the Julia application test suite with structured leaf reporting."""
function execute_julia_suite(suite::SuiteDefinition)
    return mktempdir() do directory
        report_path = joinpath(directory, "julia-tests.bin")
        command = Cmd(Cmd([
            JULIA_EXE,
            "--depwarn=error",
            "--project=" * JULIA_TEST_PROJECT,
            JULIA_TEST_REPORTER,
        ]); dir=REPOSITORY_ROOT)
        result = capture_command(addenv(
            command, "EUCLID_JULIA_TEST_REPORT" => report_path))
        values = isfile(report_path) ? deserialize(report_path) : NamedTuple[]
        records = julia_test_records(values)
        status = result.exit_code == 0 && !isempty(records) ? "PASS" : "FAIL"
        return SuiteResult(suite.name, suite.language, length(records),
            result.elapsed_ns, status, result.output, records)
    end
end

"""Reuse a complete matching Julia pass or execute and publish a fresh one."""
function run_julia_suite(suite::SuiteDefinition; force::Bool=false,
    root::String=REPOSITORY_ROOT, execute=execute_julia_suite,
    fingerprint=EuclidTestCache.julia_test_fingerprint)
    stamp = joinpath(root, ".build", "test-cache", "julia.toml")
    before = fingerprint(root)
    count = EuclidTestCache.bypass_cache(force) ? nothing :
        EuclidTestCache.cached_test_count(stamp, before)
    if count !== nothing
        return SuiteResult(suite.name, suite.language, count, 0,
            "CACHED", "", TestResult[])
    end
    rm(stamp; force=true)
    result = execute(suite)
    if result.status == "PASS" && result.tests !== nothing &&
            result.tests > 0 && fingerprint(root) == before
        EuclidTestCache.write_test_stamp(stamp, before, result.tests)
    end
    return result
end

"""Convert one Odin JSON report into source-located public test records."""
function odin_test_records(report, locations, output::String)
    records = TestResult[]
    for (package_value, tests) in pairs(report.packages)
        package = String(package_value)
        for test in tests
            name = "$package.$(test.name)"
            location = get(locations, name, TestLocation("", 0))
            status = test.success ? "passed" : "failed"
            message = test.success ? nothing : output
            push!(records, TestResult(name, "Odin", package, location.file,
                location.line, status, nothing, message))
        end
    end
    return records
end

"""Generate the test-only history corpus using the selected Julia runtime."""
function generate_history_search_oracle(path::String)
    command = Cmd(Cmd([
        JULIA_EXE, "--project=" * JULIA_TEST_PROJECT,
        HISTORY_SEARCH_ORACLE_SCRIPT, path]); dir=REPOSITORY_ROOT)
    return capture_command(command)
end

"""Run the standalone Odin adapter tests and retain their command diagnostics."""
function run_debug_mcp_adapter_tests(directory::String, locations)
    report_path = joinpath(directory, "debug-mcp-tests.json")
    command = Cmd(Cmd([
        "odin", "test",
        joinpath(REPOSITORY_ROOT, "tools", "debug_mcp"),
        "-all-packages",
        "-out:$DEBUG_MCP_TEST_BINARY",
        "-define:ODIN_TEST_JSON_REPORT=$report_path",
    ]); dir=REPOSITORY_ROOT)
    result = capture_command(command)
    report = isfile(report_path) ?
        JSON.parse(read(report_path, String)) : nothing
    records = report === nothing ? TestResult[] :
        odin_test_records(report, locations, result.output)
    return records, result
end

"""Merge one application Odin report with optional adapter records."""
function merge_odin_records(report_path, locations, output,
    adapter_records::Vector{TestResult}=TestResult[])
    report = isfile(report_path) ?
        JSON.parse(read(report_path, String)) : nothing
    records = report === nothing ? TestResult[] :
        odin_test_records(report, locations, output)
    append!(records, adapter_records)
    return records
end

"""Run one strict application Odin vet build and return its result."""
function run_application_vet_build(directory::String, started::UInt64)
    output = joinpath(directory,
        Sys.iswindows() ? "euclid-vet.exe" : "euclid-vet")
    arguments = [
        "odin", "build", "main.odin", "-file", "-out:$output",
        "-vet", "-strict-style", "-disallow-do", "-warnings-as-errors",
    ]
    linker_flags = native_linker_flags()
    !isempty(linker_flags) &&
        push!(arguments, "-extra-linker-flags:$linker_flags")
    result = capture_command(Cmd(Cmd(arguments); dir=ODIN_SOURCE_ROOT))
    return (
        exit_code=result.exit_code,
        elapsed_ns=UInt64(time_ns() - started),
        output=result.exit_code == 0 ? "" : "Application vet:\n" * result.output)
end

"""Run one strict debug MCP Odin vet build and return its result."""
function run_debug_mcp_vet_build(directory::String, started::UInt64)
    output = joinpath(directory,
        Sys.iswindows() ? "euclid-mcp-vet.exe" : "euclid-mcp-vet")
    arguments = [
        "odin", "build", joinpath(REPOSITORY_ROOT, "tools", "debug_mcp"),
        "-out:$output", "-vet", "-strict-style", "-disallow-do",
        "-warnings-as-errors",
    ]
    result = capture_command(Cmd(Cmd(arguments); dir=REPOSITORY_ROOT))
    return (
        exit_code=result.exit_code,
        elapsed_ns=UInt64(time_ns() - started),
        output=result.exit_code == 0 ? "" : "Debug MCP vet:\n" * result.output)
end

"""Run strict Odin vet builds before application unit tests."""
function run_odin_vet_build(include_debug_mcp::Bool)
    mktempdir() do directory
        started = time_ns()
        application = run_application_vet_build(directory, started)
        application.exit_code == 0 || return application
        include_debug_mcp || return (
            exit_code=0, elapsed_ns=UInt64(time_ns() - started), output="")
        return run_debug_mcp_vet_build(directory, started)
    end
end

"""Discover application and standalone adapter Odin test locations."""
function discover_all_odin_locations()
    locations = discover_odin_locations(ODIN_SOURCE_ROOT)
    adapter_locations = discover_odin_locations(
        joinpath(REPOSITORY_ROOT, "tools", "debug_mcp"))
    for (name, location) in adapter_locations
        locations[name] = location
    end
    return locations
end

"""Execute one prepared Odin suite directory and return its suite result."""
function execute_odin_suite(directory::String, suite::SuiteDefinition,
    source_path::String, report_path::String, selection,
    locations, selected_package, selected_test)
    oracle_path = joinpath(directory, "history-search-oracle.tsv")
    oracle_result = generate_history_search_oracle(oracle_path)
    if oracle_result.exit_code != 0 || !isfile(oracle_path)
        return SuiteResult(suite.name, suite.language, 0,
            oracle_result.elapsed_ns, "FAIL", oracle_result.output, TestResult[])
    end
    arguments = odin_test_command(native_linker_flags(); source_path,
        report_path, selected_test=selection)
    command = addenv(Cmd(Cmd(arguments); dir=REPOSITORY_ROOT),
        "EUCLID_HISTORY_SEARCH_ORACLE" => oracle_path)
    runtime_environment = native_runtime_environment()
    runtime_environment !== nothing &&
        (command = addenv(command, runtime_environment))
    result = capture_command(command)
    return finalize_odin_suite(result, directory, report_path,
        locations, selected_package, selected_test)
end

"""Merge Odin reports, optional adapter tests, and final suite status."""
function finalize_odin_suite(result, directory, report_path,
    locations, selected_package, selected_test)
    exit_codes = [result.exit_code]
    adapter_records = TestResult[]
    output = result.output
    if selected_package === nothing && selected_test === nothing
        adapter_records, adapter_result =
            run_debug_mcp_adapter_tests(directory, locations)
        push!(exit_codes, adapter_result.exit_code)
        if adapter_result.exit_code != 0
            output = "Standalone adapter tests failed:\n" * adapter_result.output * "\n" *
                output
        end
    end
    records = merge_odin_records(
        report_path, locations, result.output, adapter_records)
    status = odin_suite_status(
        all(code -> code == 0, exit_codes) ? 0 : 1,
        length(records))
    return SuiteResult("odin", "Odin", length(records),
        result.elapsed_ns, status, output, records)
end

"""Run the Odin suite with optional package and exact-name selection."""
function run_odin_suite(suite::SuiteDefinition; selected_package=nothing,
    selected_test=nothing)
    vet_result = run_odin_vet_build(
        selected_package === nothing && selected_test === nothing)
    if vet_result.exit_code != 0
        output = "Odin vet build failed:\n" * vet_result.output
        isempty(vet_result.output) && (output *= "(No captured output.)\n")
        print(stderr, output)
        endswith(output, '\n') || println(stderr)
        return SuiteResult(suite.name, suite.language, 0,
            vet_result.elapsed_ns, "FAIL", output, TestResult[])
    end
    source_path = odin_source_path(selected_package)
    source_path === nothing && return SuiteResult(suite.name, suite.language,
        0, 0, "FAIL", "Invalid Odin package path: $selected_package\n", TestResult[])
    locations = discover_all_odin_locations()
    selection = odin_selection(
        source_path, selected_package, selected_test, locations)
    selection == "" && return SuiteResult(suite.name, suite.language, 0, 0,
        "FAIL", "No Odin tests declared in package: $selected_package\n", TestResult[])
    mkpath(dirname(ODIN_TEST_BINARY))
    return mktempdir() do directory
        report_path = joinpath(directory, "odin-tests.json")
        return execute_odin_suite(directory, suite, source_path,
            report_path, selection, locations, selected_package, selected_test)
    end
end

"""Run the requested language suite with optional Odin selection."""
function run_suite(suite::SuiteDefinition; selected_package=nothing,
    selected_test=nothing, force::Bool=false)
    suite.language == "Julia" && return run_julia_suite(suite; force)
    return run_odin_suite(suite; selected_package, selected_test)
end

"""Return whether a suite either passed now or has a valid cached pass."""
suite_succeeded(result::SuiteResult) = result.status in ("PASS", "CACHED")

"""Return whether selection options are valid for one explicit Odin suite."""
function selection_valid(options)
    selection_requested = options.selected_test !== nothing ||
        options.selected_package !== nothing
    return !selection_requested || options.selected_suite == "odin"
end

"""Return the Julia test count from runner output, when present."""
function reported_julia_count(output)
    count_match = match(
        r"EuclidApp Julia Tests\s*\|\s*(\d+)\s+(\d+)", output)
    count_match === nothing && return nothing
    return parse(Int, count_match[2])
end

"""Return the Odin test count from runner output, when present."""
function reported_odin_count(output)
    count_match = match(r"Finished (\d+) tests? in", output)
    return count_match === nothing ? nothing : parse(Int, count_match[1])
end

"""Return Odin suite status, requiring its terminal completion summary."""
function odin_suite_status(exit_code, test_count)
    return exit_code == 0 && test_count !== nothing && test_count > 0 ?
        "PASS" : "FAIL"
end

"""Return whether ANSI styling is enabled for test output."""
function color_enabled(io::IO, color::Symbol)
    color == :always && return true
    color == :never && return false
    return !haskey(ENV, "NO_COLOR") && get(io, :color, false)
end

"""Wrap test output text in an ANSI style when enabled."""
function styled(text::AbstractString, style::AbstractString, enabled::Bool)
    return enabled ? style * text * ANSI_RESET : text
end

"""Return the ANSI style for a test result status."""
function status_style(status::String)
    status == "PASS" && return ANSI_BOLD_GREEN
    status == "FAIL" && return ANSI_BOLD_RED
    return ANSI_YELLOW
end

"""Format a nanosecond duration for human-readable output."""
function format_duration(elapsed_ns::UInt64)
    elapsed_ms = elapsed_ns / 1_000_000
    elapsed_ms < 1 && return "<1 ms"
    elapsed_ms < 1_000 && return "$(round(Int, elapsed_ms)) ms"
    return "$(round(elapsed_ms / 1_000; digits=2)) s"
end

"""Convert test results into formatted table rows."""
function table_rows(results::Vector{SuiteResult})
    return [[
        result.name,
        result.language,
        something(result.tests, "?"),
        format_duration(result.elapsed_ns),
        result.status,
    ] for result in results]
end

"""Format one fixed-width test result table line."""
function table_line(values, widths)
    cells = (rpad(string(value), width) for (value, width) in zip(values, widths))
    return "| " * join(cells, " | ") * " |"
end

"""Write a formatted table of test suite results."""
function write_table(io::IO, results::Vector{SuiteResult}, use_color::Bool)
    headers = ["Suite", "Language", "Tests", "Time", "Status"]
    rows = table_rows(results)
    widths = [maximum(textwidth(string(row[column])) for row in vcat([headers], rows))
        for column in eachindex(headers)]
    separator = "+" * join((repeat("-", width + 2) for width in widths), "+") * "+"

    println(io, separator)
    println(io, table_line(headers, widths))
    println(io, separator)
    for (result, row) in zip(results, rows)
        prefix = table_line(row[1:end - 1], widths[1:end - 1])
        status = rpad(row[end], widths[end])
        styled_status = styled(status, status_style(result.status), use_color)
        println(io, prefix, " ", styled_status, " |")
    end
    println(io, separator)
end

"""Write human-readable test results and failure details."""
function write_text_report(io::IO, results::Vector{SuiteResult}, color::Symbol)
    use_color = color_enabled(io, color)
    println(io, styled("APPLICATION TESTS", ANSI_BOLD, use_color))
    println(io)
    write_table(io, results, use_color)

    failed = filter(result -> !suite_succeeded(result), results)
    for result in failed
        println(io)
        println(io, styled("FAILURE: $(result.name)", ANSI_BOLD_RED, use_color))
        print(io, result.output)
        endswith(result.output, '\n') || println(io)
    end

    executed = sum(something(result.tests, 0) for result in results
        if result.status != "CACHED"; init=0)
    cached = sum(something(result.tests, 0) for result in results
        if result.status == "CACHED"; init=0)
    passed_suites = count(suite_succeeded, results)
    println(io)
    println(io, "Suites: $passed_suites/$(length(results)) passed")
    println(io, "Tests:  $executed executed, $cached cached")
    overall = isempty(failed) ? "PASS" : "FAIL"
    println(io, styled(overall, status_style(overall), use_color))
end

"""Return one machine-readable suite summary."""
function suite_record(result::SuiteResult)
    return (
        name=result.name,
        language=result.language,
        tests=result.tests,
        elapsed_ns=result.elapsed_ns,
        status=lowercase(result.status))
end

"""Write per-test records and suite summaries as JSON."""
function write_json_report(io::IO, results::Vector{SuiteResult})
    passed = all(suite_succeeded, results)
    records = reduce(vcat, (result.records for result in results); init=TestResult[])
    JSON.print(io, (
        schema_version="2.0.0",
        passed,
        tests=records,
        suites=suite_record.(results)), 4)
    println(io)
end

"""Run selected test suites and write the requested report format."""
function main(arguments::Vector{String})
    options = parse_options(arguments)
    if options === :help
        usage()
        return 0
    elseif options isa String
        println(stderr, "test_runner.jl: $options")
        return 2
    end

    suites = select_suites(options.selected_suite)
    if suites === nothing
        println(stderr, "test_runner.jl: unknown suite: $(options.selected_suite)")
        return 2
    end
    if !selection_valid(options)
        println(stderr, "test_runner.jl: --test and --package require the odin suite")
        return 2
    end

    results = SuiteResult[]
    for suite in suites
        result = run_suite(suite;
            selected_package=options.selected_package,
            selected_test=options.selected_test, force=options.force)
        push!(results, result)
        suite_succeeded(result) || break
    end
    if options.format == "json"
        write_json_report(stdout, results)
    else
        write_text_report(stdout, results, options.color)
    end
    return all(suite_succeeded, results) ? 0 : 1
end

end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(EuclidTestRunner.main(ARGS))
end
