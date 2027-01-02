#!/usr/bin/env julia

const GIO_PROTOCOL_ROOT = normpath(joinpath(@__DIR__, "..", ".."))
const GIO_PROTOCOL_EVIDENCE = joinpath(
    GIO_PROTOCOL_ROOT, ".build", "accessibility", "gio-protocol.log")

"""Run the Linux GIO package on private buses and retain reproducible evidence."""
function run_gio_protocol()
    Sys.islinux() || error("accessibility-gio is supported only on Linux.")
    Sys.which("odin") === nothing && error("accessibility-gio requires Odin.")
    Sys.which("python3") === nothing && error("accessibility-gio requires python3.")
    Sys.which("dbus-daemon") === nothing && error("accessibility-gio requires dbus-daemon.")
    registry = any(isfile, ("/usr/libexec/at-spi2-registryd",
        "/usr/lib/at-spi2-core/at-spi2-registryd"))
    registry || error("accessibility-gio requires at-spi2-registryd.")
    mkpath(dirname(GIO_PROTOCOL_EVIDENCE))
    command = Cmd(Cmd([Base.julia_cmd().exec[1],
        joinpath(GIO_PROTOCOL_ROOT, "tools", "test_runner.jl"), "odin",
        "--package=view/native/accessibility/linux_gio"]); dir=GIO_PROTOCOL_ROOT)
    command = addenv(command, "EUCLID_GIO_PROTOCOL_PROBE" => "1")
    open(GIO_PROTOCOL_EVIDENCE, "w") do output
        process = run(pipeline(ignorestatus(command), stdout=output, stderr=output);
            wait=true)
        success(process) && return 0
        print(stderr, read(GIO_PROTOCOL_EVIDENCE, String))
        return 1
    end
end

"""Print the retained evidence path and the focused native package result."""
function main()
    result = run_gio_protocol()
    result == 0 && print(read(GIO_PROTOCOL_EVIDENCE, String))
    println("GIO protocol evidence: $GIO_PROTOCOL_EVIDENCE")
    return result
end

if abspath(PROGRAM_FILE) == @__FILE__
    exit(main())
end
