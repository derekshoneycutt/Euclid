package main

import bridge "../bridge/host"
import bridge_exports "../bridge"
import core "../core"
import evidence_session "../evidence/session"
import files "../files"
import particlemodel "../particles/model"
import view "../view"
import uuid "core:encoding/uuid"
import fmt "core:fmt"
import os "core:os"
import strconv "core:strconv"
import "core:thread"
import "core:time"
import viewsimulation "../view/simulation"
import simulationmodel "../view/simulation/model"

// Link the same exported ABI used by the desktop application.
_ :: bridge_exports

Harness_Options :: struct {
    asset_root: string,
    animation_id_text: string,
    trace_output: string,
    scenario_name: string,
    steps: int,
}

//   One `--name=value` harness option mapped to its setter.
Harness_Option :: struct {
    prefix: string,
    set: Harness_Option_Setter,
}

//   All recognized harness options, matched by prefix.
HARNESS_OPTIONS :: []Harness_Option{
    {
        prefix = "--asset-root=",
        set = set_asset_root_option,
    },
    {
        prefix = "--animation-id=",
        set = set_animation_id_option,
    },
    {
        prefix = "--trace-output=",
        set = set_trace_output_option,
    },
    {
        prefix = "--scenario=",
        set = set_scenario_option,
    },
    {
        prefix = "--steps=",
        set = set_steps_option,
    },
}

//   Print the supported headless harness options.
print_usage :: proc() {
    fmt.println(
        "Usage: euclid_harness --asset-root=PATH --animation-id=UUID --steps=N " +
        "--trace-output=PATH [--scenario=NAME]")
}

//   Parse one `--name=value` argument into its value payload.
parse_option_value :: proc(arg: string, prefix: string) -> (string, bool) {
    if len(arg) <= len(prefix) || arg[:len(prefix)] != prefix {
        return "", false
    }
    return arg[len(prefix):], true
}

//   Set one string-valued harness option field from a parsed --name=value pair.
Harness_Option_Setter :: proc(options: ^Harness_Options, value: string) -> bool

//   Store the asset root option.
set_asset_root_option :: proc(options: ^Harness_Options, value: string) -> bool {
    options.asset_root = value
    return true
}

//   Store the animation id option.
set_animation_id_option :: proc(options: ^Harness_Options, value: string) -> bool {
    options.animation_id_text = value
    return true
}

//   Store the trace output option.
set_trace_output_option :: proc(options: ^Harness_Options, value: string) -> bool {
    options.trace_output = value
    return true
}

//   Store the scenario name option.
set_scenario_option :: proc(options: ^Harness_Options, value: string) -> bool {
    options.scenario_name = value
    return true
}

//   Parse and store the positive step-count option.
set_steps_option :: proc(options: ^Harness_Options, value: string) -> bool {
    steps, parse_ok := strconv.parse_i64_of_base(value, 10)
    if !parse_ok || steps <= 0 {
        return false
    }
    options.steps = int(steps)
    return true
}

//   Apply one argument to the options block, returning false when unrecognized.
apply_harness_arg :: proc(options: ^Harness_Options, arg: string) -> bool {
    for option in HARNESS_OPTIONS {
        if value, ok := parse_option_value(arg, option.prefix); ok {
            return option.set(options, value)
        }
    }
    if arg == "--help" {
        print_usage()
        return false
    }
    return false
}

//   Parse harness arguments into a validated options block.
parse_args :: proc() -> (Harness_Options, bool) {
    options: Harness_Options = {}
    for index in 1..<len(os.args) {
        if !apply_harness_arg(&options, os.args[index]) {
            return {}, false
        }
    }

    return options, len(options.asset_root) > 0 && len(options.animation_id_text) > 0 &&
        len(options.trace_output) > 0 && options.steps > 0
}

//   Run one deterministic headless harness scenario.
main :: proc() {
    options, ok := parse_args()
    if !ok {
        print_usage()
        os.exit(1)
    }

    if !run_harness(options) {
        os.exit(1)
    }
}

//   Build the fixed headless runtime settings used by every harness scenario.
harness_runtime_settings :: proc(options: Harness_Options) -> core.Euclid_Run_Settings {
    return {
        do_run = true,
        do_antialiasing = false,
        do_vsync = false,
        dust_particle_max = particlemodel.MAX_LOW_PARTICLES,
        limit_fps = false,
        use_simd_batch_projection = false,
        use_gpu_dust_instancing = false,
        evidence = {
            enabled = true,
            strict = true,
            output_mode = .Binary_File,
            lanes = evidence_session.ALL_LANES,
            output_path = options.trace_output,
        },
    }
}

//   Refresh packaged assets using the root supplied by the harness invocation.
initialize_harness_assets :: proc(
    asset_root_config: ^files.Asset_Root_Config) -> bool {
    if files.reload_packaged_assets_root_with_config(asset_root_config) {
        return true
    }
    fmt.eprintln("Failed to refresh packaged assets for harness run.")
    return false
}

//   Initialize one runtime session and execute the configured harness scenario.
run_harness :: proc(options: Harness_Options) -> bool {
    asset_root_config := files.make_asset_root_config(
        options.asset_root, context.allocator)
    defer files.destroy_asset_root_config(&asset_root_config, context.allocator)
    if !initialize_harness_assets(&asset_root_config) {
        return false
    }

    settings := harness_runtime_settings(options)
    session, session_ok := view.create_runtime_session(
        &settings, &asset_root_config)
    if !session_ok {
        fmt.eprintln("Failed to initialize headless runtime session.")
        return false
    }
    defer view.shutdown_runtime_session(session)

    return execute_harness_case(session, options)
}

//   Select and execute one configured harness case on an initialized session.
execute_harness_case :: proc(
    session: view.Euclid_Runtime_Session, options: Harness_Options) -> bool {
    stable_id, read_error := uuid.read(options.animation_id_text)
    if read_error != .None {
        fmt.eprintln("Invalid animation UUID: ", options.animation_id_text)
        return false
    }
    if !bridge.select_animation_by_stable_id(session.state, stable_id) {
        fmt.eprintln("Animation UUID not found: ", options.animation_id_text)
        return false
    }

    if !run_harness_fixed_steps(session, options.steps) {
        fmt.eprintln("Deterministic fixed-step execution failed.")
        return false
    }

    if len(options.scenario_name) > 0 && !invoke_configured_harness_scenario(
        session, options.scenario_name, options.steps) {
        fmt.eprintln("Harness scenario failed: ", options.scenario_name)
        return false
    }

    if session.julia_service^.animation_ticks_stale != 0 {
        fmt.eprintln("Harness observed rejected animation ticks.")
        return false
    }

    return true
}

//   Invoke one harness-only Julia scenario when the bridge export is compiled.
invoke_configured_harness_scenario :: proc(
    session: view.Euclid_Runtime_Session,
    scenario_name: string, steps: int) -> bool {
    when core.HARNESS_ENABLED {
        return bridge.invoke_harness_scenario(
            session.state, scenario_name, steps)
    }
    return false
}

// Wait for the scheduled scene batch to commit before the next deterministic harness step.
wait_harness_animation_tick :: proc(session: view.Euclid_Runtime_Session) -> bool {
    started := time.tick_now()
    for session.julia_service.animation_tick_pending {
        _ = bridge.publish_available_animation_tick(session.state)
        if time.duration_seconds(time.tick_since(started)) >= 10 {
            fmt.eprintln("Harness animation tick commit timed out.")
            return false
        }
        thread.yield()
    }
    return true
}

// Run N fixed steps with joined animation commits, returning false on the first failure.
run_harness_fixed_steps :: proc(
    session: view.Euclid_Runtime_Session, steps: int) -> bool {
    for _ in 0..<steps {
        if !viewsimulation.run_deterministic_fixed_step(
           session.state, simulationmodel.FIXED_DT) ||
           !wait_harness_animation_tick(session) {
            return false
        }
    }
    return true
}
