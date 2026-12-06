#+test
package artifact

import allocation "../allocation"
import trace "../trace"
import observe "../observe"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"

// Playback fields remain top-level scalars, including distinct selected and effective rates.
@(test)
artifact_playback_preserves_top_level_json_contract :: proc(t: ^testing.T) {
    state: observe.Display = {
        simulation_paused = true,
        animation_policy_paused = true,
        animation_controls_hidden = true,
        animation_playback_rate = .Quadruple,
        animation_effective_rate = .Normal,
    }
    text := artifact_state_json(state, {}, {})
    decoded: struct {
        simulation_paused, animation_policy_paused, animation_controls_hidden: bool,
        animation_playback_rate, animation_effective_rate: int,
    }
    testing.expect(t,
        json.unmarshal_string(text, &decoded, allocator = context.allocator) == nil)
    testing.expect(t, decoded.simulation_paused)
    testing.expect(t, decoded.animation_policy_paused)
    testing.expect(t, decoded.animation_controls_hidden)
    testing.expect_value(t, decoded.animation_playback_rate,
        int(state.animation_playback_rate))
    testing.expect_value(t, decoded.animation_effective_rate,
        int(state.animation_effective_rate))
}

// Reclamation evidence preserves scalar counts, policy, and logical completion time.
@(test)
artifact_reclamation_preserves_json_contract :: proc(t: ^testing.T) {
    effects: observe.Presentation_Effects = {
        transition = .Independent,
        airborne_count = 3,
        resting_count = 4,
        reclaimed_count = 5,
        fresh_count = 6,
        live_count = 18,
        eviction_count = 7,
        formation_reclaimed = 8,
        formation_fresh = 9,
        arrival_elapsed = 0.12,
        arrival_duration = 0.30,
        arrival_completed_count = 10,
        arrival_cancelled_count = 11,
        arrival_completed_duration = 0.30,
    }
    text := artifact_state_json({
        presentation_effects = effects,
    }, {}, {})
    decoded: struct {
        presentation_effects: observe.Presentation_Effects,
    }
    testing.expect(t,
        json.unmarshal_string(text, &decoded, allocator = context.allocator) == nil)
    testing.expect_value(t, decoded.presentation_effects, effects)
}

// TLSF domains stay typed and distinct from arena-reset and outer heap evidence.
@(test)
artifact_library_storage_preserves_domain_diagnostics :: proc(t: ^testing.T) {
    text := artifact_allocations_json({
        library_storage = {
            display = {
                initialized = true,
                current_live_bytes = 13,
                retained_bytes = 4096,
            },
            replay = {
                initialized = true,
                current_live_bytes = 17,
            },
            native = {
                initialized = true,
                current_live_bytes = 19,
            },
            placement_count = 1024,
            collection_count = 601,
            replay_joined = true,
        },
    })
    decoded: struct {library: observe.Library_Storage}
    testing.expect(t,
        json.unmarshal_string(text, &decoded, allocator = context.allocator) == nil)
    testing.expect_value(t, decoded.library.display.current_live_bytes, uint(13))
    testing.expect_value(t, decoded.library.display.retained_bytes, uint(4096))
    testing.expect_value(t, decoded.library.replay.current_live_bytes, uint(17))
    testing.expect_value(t, decoded.library.native.current_live_bytes, uint(19))
    testing.expect_value(t, decoded.library.placement_count, 1024)
    testing.expect_value(t, decoded.library.collection_count, 601)
    testing.expect(t, decoded.library.replay_joined)
}

// Tree facts retain their numeric types and remain separate from accordion state.
@(test)
artifact_tree_state_preserves_json_contract :: proc(t: ^testing.T) {
    state: observe.Display = {
        tree_transition_count = 2,
        tree_visual_height = 130.5,
        tree_scroll_y = 10.25,
        collection_note_ready = true,
        collection_note_editing = true,
        collection_note_dirty = true,
        collection_note_notes_on_top = true,
    }
    text := artifact_state_json(state, {}, {})
    decoded: struct {
        tree: struct {
            transition_count: int,
            visual_height: f32,
            scroll_y: f32,
            collection_note: struct {
                ready, editing, dirty, notes_on_top: bool,
            },
        },
    }
    testing.expect(t, json.unmarshal_string(
        text, &decoded, allocator = context.allocator) == nil)
    testing.expect_value(t, decoded.tree.transition_count, 2)
    testing.expect_value(t, decoded.tree.visual_height, f32(130.5))
    testing.expect_value(t, decoded.tree.scroll_y, f32(10.25))
    testing.expect(t, decoded.tree.collection_note.ready)
    testing.expect(t, decoded.tree.collection_note.editing)
    testing.expect(t, decoded.tree.collection_note.dirty)
    testing.expect(t, decoded.tree.collection_note.notes_on_top)
}

// Host JSON remains valid and keeps lifecycle and trace facts at the snapshot root.
@(test)
artifact_host_state_preserves_top_level_json_contract :: proc(t: ^testing.T) {
    host: observe.Julia_Host = {
        active_request_id = 17,
        failed_request_count = 3,
        trace = {
            event_count = 5,
            evidence_complete = true,
        },
    }
    text := artifact_state_json({}, host, {})
    decoded: struct {
        lifecycle: int `json:"julia_lifecycle"`,
        active_request_id: u64 `json:"julia_active_request_id"`,
        failed_requests: u64 `json:"julia_failed_requests"`,
        event_count: int `json:"julia_event_count"`,
        evidence_complete: bool `json:"julia_evidence_complete"`,
    }
    testing.expect(t, json.unmarshal_string(
        text, &decoded, allocator = context.allocator) == nil)
    testing.expect_value(t, decoded.lifecycle, int(host.lifecycle))
    testing.expect_value(t, decoded.active_request_id, host.active_request_id)
    testing.expect_value(t, decoded.failed_requests, host.failed_request_count)
    testing.expect_value(t, decoded.event_count, host.trace.event_count)
    testing.expect_value(t, decoded.evidence_complete, host.trace.evidence_complete)
}

// Verify the serialized failure manifest contains the canonical result.
artifact_test_expect_failure_manifest :: proc(t: ^testing.T, directory: string) {
    manifest, read_error := os.read_entire_file(
        fmt.tprintf("%s/manifest.json", directory), context.allocator)
    defer delete(manifest)
    testing.expect(t, read_error == nil)
    testing.expect(t, strings.contains(string(manifest), "\"result\":\"failed\""))
}

// Verify the serialized trace has the canonical header and two fixed events.
artifact_test_expect_failure_trace :: proc(t: ^testing.T, directory: string) {
    trace_data, read_error := os.read_entire_file(
        fmt.tprintf("%s/evidence.bin", directory), context.allocator)
    defer delete(trace_data)
    testing.expect(t, read_error == nil)
    testing.expect_value(t, len(trace_data),
        size_of(Trace_Header) + 2 * trace.TRACE_EVENT_SIZE_BYTES)
    testing.expect_value(t, string(trace_data[:4]), "EUCL")
}

// Verify standalone and bundle writers produce identical canonical trace bytes.
artifact_test_expect_standalone_trace :: proc(
    t: ^testing.T, directory: string, events: []trace.Event) {
    standalone_path := fmt.tprintf("%s/standalone.bin", directory)
    testing.expect(t, write_trace(standalone_path, events))
    standalone, standalone_error := os.read_entire_file(
        standalone_path, context.allocator)
    defer delete(standalone)
    bundled, bundled_error := os.read_entire_file(
        fmt.tprintf("%s/evidence.bin", directory), context.allocator)
    defer delete(bundled)
    testing.expect(t, standalone_error == nil)
    testing.expect(t, bundled_error == nil)
    testing.expect_value(t, len(standalone), len(bundled))
    testing.expect(t, mem.compare(standalone, bundled) == 0)
}

// Verify all named arena domains and the retained assertion result are serialized.
artifact_test_expect_arena_allocations :: proc(t: ^testing.T, directory: string) {
    data, read_error := os.read_entire_file(
        fmt.tprintf("%s/allocations.json", directory), context.allocator)
    defer delete(data)
    text := string(data)
    testing.expect(t, read_error == nil)
    testing.expect(t, strings.contains(text, "\"animation\""))
    testing.expect(t, strings.contains(text, "\"snapshot_slots\""))
    testing.expect(t, strings.contains(text, "\"display_cache\""))
    testing.expect(t, strings.contains(text, "\"sharing_exchange\""))
    testing.expect(t, strings.contains(text, "\"assertion_present\":true"))
    testing.expect(t, strings.contains(text, "\"matched\":true"))
}

// Verify final state artifacts retain effective presentation viewport values.
artifact_test_expect_viewport_state :: proc(t: ^testing.T, directory: string) {
    data, read_error := os.read_entire_file(
        fmt.tprintf("%s/state.json", directory), context.allocator)
    defer delete(data)
    text := string(data)
    testing.expect(t, read_error == nil)
    testing.expect(t, strings.contains(text, "\"view_text_scroll_y\":90.5"))
    testing.expect(t, strings.contains(text, "\"view_text_scroll_max\":120"))
    testing.expect(t, strings.contains(text, "\"vertical_split_x\":640"))
    testing.expect(t, strings.contains(text, "\"horizontal_split_y\":360"))
    testing.expect(t, strings.contains(text, "\"animation_policy_paused\":true"))
    testing.expect(t, strings.contains(text, "\"colored_draw\""))
    testing.expect(t, strings.contains(text, "\"curve_candidate_points\":100"))
    testing.expect(t, strings.contains(text, "\"curve_retained_points\":25"))
    testing.expect(t, strings.contains(text, "\"curve_retention_ratio\":0.25"))
    testing.expect(t, strings.contains(text, "\"primitive_overflows\":0"))
    testing.expect(t, strings.contains(text, "\"terminal_graphics\""))
    testing.expect(t, strings.contains(text, "\"decode_count\":11"))
    testing.expect(t, strings.contains(text, "\"gpu_byte_count\":4096"))
    testing.expect(t, strings.contains(text, "\"simulation_workers\""))
    testing.expect(t, strings.contains(text, "\"particle\":{"))
    testing.expect(t, strings.contains(text, "\"next_sequence\":7"))
}

// Build the canonical failed bundle payload used by the artifact integration test.
artifact_test_failure_bundle_data :: proc(
    events: []trace.Event, arenas: allocation.Arena_Baselines) -> Bundle {
    return {
        manifest = {
            result = .Failed,
            reason = .Wait_Timeout,
            failed_step = 14,
            trace_complete = true,
            last_trace_sequence = 2,
        },
        events = events,
        state = {
            fixed_step = 9,
            animation_policy_paused = true,
            graphics_decode_count = 11,
            graphics_gpu_byte_count = 4096,
            view_text_scroll_y = 90.5,
            view_text_scroll_max = 120,
            vertical_split_x = 640,
            horizontal_split_y = 360,
            colored_vertex_count = 400,
            colored_index_count = 600,
            curve_candidate_point_count = 100,
            curve_retained_point_count = 25,
            curve_retention_ratio = 0.25,
        },
        julia_host = {
            runtime_generation = 2,
        },
        simulation = {
            particle = {
                next_sequence = 7,
            },
        },
        arena_baselines = arenas,
    }
}

// Verify a forced failure writes its canonical result and fixed binary trace.
@(test)
artifact_test_failure_bundle :: proc(t: ^testing.T) {
    directory := ".build/test-artifacts/artifact"
    os.remove_all(directory)
    defer os.remove_all(directory)
    events: [2]trace.Event = {
        {
            sequence = 1,
            kind = .Runtime_Starting,
        },
        {
            sequence = 2,
            kind = .Runtime_Reload_Rolled_Back,
        },
    }
    arenas: allocation.Arena_Baselines
    arenas.present[allocation.Arena_Domain_Kind.Animation] = true
    arenas.observed_present[allocation.Arena_Domain_Kind.Animation] = true
    arenas.matched[allocation.Arena_Domain_Kind.Animation] = true
    written := write_bundle(
        directory, artifact_test_failure_bundle_data(events[:], arenas))
    testing.expect(t, written)
    if !written {
        return
    }

    artifact_test_expect_failure_manifest(t, directory)
    artifact_test_expect_failure_trace(t, directory)
    artifact_test_expect_standalone_trace(t, directory, events[:])
    artifact_test_expect_arena_allocations(t, directory)
    artifact_test_expect_viewport_state(t, directory)
    testing.expect(t, !write_bundle("../outside", {}))
    testing.expect(t, !write_trace("../outside.bin", events[:]))
}
