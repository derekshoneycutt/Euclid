using Test

if !isdefined(Main, :EuclidVerification)
    include(joinpath(@__DIR__, "..", "verify.jl"))
end

@testset "Julia input fingerprint coverage" begin
    runner = Main.EuclidVerification.EuclidTestRunner
    cache = runner.EuclidTestCache
    source = runner.REPOSITORY_ROOT
    mktempdir() do root
        for path in cache.julia_test_input_paths(source)
            destination = joinpath(root, relpath(path, source))
            mkpath(dirname(destination))
            cp(path, destination)
        end
        suite = runner.SuiteDefinition("julia", "Julia")
        calls = Ref(0)
        execute = suite -> begin
            calls[] += 1
            runner.SuiteResult(suite.name, suite.language, 5, UInt64(1),
                "PASS", "", runner.TestResult[])
        end
        withenv("CI" => nothing) do
            run = () -> runner.run_julia_suite(suite; root, execute)
            @test run().status == "PASS"
            odin = joinpath(root, "src", "example.odin")
            write(odin, "changed")
            @test run().status == "CACHED"
            for relative in ("src/julia/test/geometry_tests.jl",
                    "src/content/nullanimation.jl", "tools/code_wiki.jl")
                path = joinpath(root, relative)
                open(io -> write(io, "\n# test input change\n"), path, "a")
                @test run().status == "PASS"
                @test run().status == "CACHED"
            end
            @test calls[] == 4
        end
    end
end
if !isdefined(Main, :SYSIMAGE_STABLE_INPUTS)
    include(joinpath(@__DIR__, "..", "make.jl"))
end

@testset "Julia test cache and verification integration" begin
    runner = Main.EuclidVerification.EuclidTestRunner
    verification = Main.EuclidVerification
    suite = runner.SuiteDefinition("julia", "Julia")
    @test runner.parse_options(["--force"]).force
    @test !runner.parse_options(String[]).force
    @test verification.parse_options(["--force"]).force
    @test !verification.parse_options(String[]).force
    @test_throws ErrorException parse_build_command(
        parse_driver_invocation(["vet", "--force"]))
    @test parse_build_command(parse_driver_invocation(["test", "--force"])).strict
    @test unit_command_runs_odin(["--force"])
    @test !unit_command_runs_odin(["julia", "--force"])

    mktempdir() do root
        stamp = joinpath(root, ".build", "test-cache", "julia.toml")
        input = joinpath(root, "input")
        write(input, "first")
        fingerprint = _ -> read(input, String)
        calls = Ref(0)
        success = suite -> begin
            calls[] += 1
            runner.SuiteResult(suite.name, suite.language, 5, UInt64(1),
                "PASS", "", runner.TestResult[])
        end
        failure = suite -> runner.SuiteResult(suite.name, suite.language, 0,
            UInt64(1), "FAIL", "failed", runner.TestResult[])
        changed = suite -> begin
            write(input, "during run")
            success(suite)
        end
        withenv("CI" => nothing) do
            run = (; force=false, execute=success) -> runner.run_julia_suite(suite;
                root, fingerprint, force, execute)
            @test run().status == "PASS"
            @test isfile(stamp)
            hit = run()
            @test hit.status == "CACHED"
            @test hit.tests == 5 && isempty(hit.records) && calls[] == 1
            output = IOBuffer()
            runner.write_json_report(output, [hit])
            report = runner.JSON.parse(String(take!(output)))
            @test report.passed && report.suites[1].status == "cached"
            @test isempty(report.tests)
            runner.write_text_report(output, [hit], :never)
            @test occursin("0 executed, 5 cached", String(take!(output)))
            @test run(; force=true).status == "PASS" && calls[] == 2
            withenv("CI" => "true") do
                @test run().status == "PASS" && calls[] == 3
            end
            write(input, "second")
            @test run().status == "PASS" && calls[] == 4
            write(stamp, "not = [valid")
            @test run().status == "PASS" && calls[] == 5
            write(stamp, "schema = 999\nfingerprint = \"second\"\ntests = 5\n")
            @test run().status == "PASS" && calls[] == 6
            @test run(; force=true, execute=failure).status == "FAIL"
            @test !isfile(stamp)
            @test run(; execute=changed).status == "PASS"
            @test !isfile(stamp)
            @test run().status == "PASS"
        end
    end
    policy = verification.parse_options(String[])
    full = first.(verification.selected_phase_specs(
        :full, policy, nothing, nothing, nothing))
    tests = first.(verification.selected_phase_specs(
        :tests, policy, nothing, nothing, nothing))
    analysis = first.(verification.selected_phase_specs(
        :analysis, policy, nothing, nothing, nothing))
    @test full[1:3] == ["Run application tests", "Validate Guides and bridge",
        "Analyze the Euclid repository"]
    @test !("Validate Guides and bridge" in tests)
    @test !("Validate Guides and bridge" in analysis)
end
