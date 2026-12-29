#+test
package scenario

import particlemodel "../../particles/model"
import uidust "../../particles/ui_dust"
import "../observe"
import trace "../trace"
import settings "../../settings"

import "core:strings"
import "core:testing"
import os "core:os"

// Flat scalar dispatch preserves transport acknowledgement and effects-only dispatch.
@(test)
scenario_test_scalar_state_dispatch :: proc(t: ^testing.T) {
    display: observe.Display = {
        construction_paused = true,
        animation_tick_pending = true,
        exercise_header_scroll_clamped = true,
    }
    testing.expect(t, !state_matches("construction_paused", display))
    testing.expect(t, !state_matches("construction_playing", display))
    display.animation_tick_pending = false
    testing.expect(t, state_matches("construction_paused", display))
    display.animation_completed = true
    display.animation_completion_pending = true
    testing.expect(t, !state_matches("animation_completed", display))
    display.animation_completion_pending = false
    testing.expect(t, state_matches("animation_completed", display))
    display.animation_completion_failed = true
    testing.expect(t, state_matches("animation_completion_failed", display))
    display.construction_paused = false
    testing.expect(t, !state_matches("construction_playing", display))
    display.animation_completed = false
    testing.expect(t, state_matches("construction_playing", display))
    testing.expect(t, state_matches("tooltip_hidden", display))
    testing.expect(t, state_matches("exercise_header_hidden", display))
    testing.expect(t, state_matches("exercise_header_collapsed", display))
    testing.expect(t, state_matches("exercise_header_scroll_clamped", display))
    display.exercise_header_visible = true
    display.exercise_header_expanded = true
    display.exercise_header_scroll_clamped = false
    display.exercise_header_scroll_at_limit = true
    testing.expect(t, state_matches("exercise_header_visible", display))
    testing.expect(t, state_matches("exercise_header_expanded", display))
    testing.expect(t, !state_matches("exercise_header_scroll_clamped", display))
    testing.expect(t, state_matches("exercise_header_scroll_at_limit", display))
    testing.expect(t, state_matches("presentation_effects_settled", display))
    testing.expect(t, !state_matches("unknown_state", display))
}

// Builder predicates remain false outside Builder and idle permits retained failure.
@(test)
scenario_test_builder_state_dispatch :: proc(t: ^testing.T) {
    display: observe.Display
    testing.expect(t, !state_matches("builder_selected", display))
    testing.expect(t, !state_matches("builder_active", display))
    testing.expect(t, !state_matches("builder_idle", display))
    testing.expect(t, !state_matches("builder_has_selection", display))
    testing.expect(t, !state_matches("builder_failed", display))

    display.builder_selected = true
    display.builder_idle = true
    testing.expect(t, state_matches("builder_selected", display))
    testing.expect(t, state_matches("builder_idle", display))
    testing.expect(t, !state_matches("builder_active", display))
    display.builder_failed = true
    testing.expect(t, state_matches("builder_failed", display))
    testing.expect(t, state_matches("builder_idle", display))
    display.builder_idle = false
    display.builder_active = true
    display.builder_has_selection = true
    testing.expect(t, state_matches("builder_active", display))
    testing.expect(t, state_matches("builder_has_selection", display))
    testing.expect(t, !state_matches("builder_idle", display))
    testing.expect(t, state_matches("builder_recording_idle", display))
    testing.expect(t, !state_matches("builder_recording_active", display))
    display.builder_recording_phase = 1
    testing.expect(t, state_matches("builder_recording_active", display))
    testing.expect(t, !state_matches("builder_recording_idle", display))
    display.builder_recording_phase = 2
    testing.expect(t, state_matches("builder_recording_stopped", display))
}

// Armed GIF state remains distinct from an active recording session.
@(test)
scenario_test_gif_state_dispatch :: proc(t: ^testing.T) {
    display: observe.Display
    testing.expect(t, state_matches("gif_idle", display))
    testing.expect(t, !state_matches("gif_armed", display))
    display.gif_capture_phase = .Armed
    testing.expect(t, state_matches("gif_armed", display))
    testing.expect(t, state_matches("gif_idle", display))
    display.gif_capture_active = true
    testing.expect(t, state_matches("gif_active", display))
    testing.expect(t, !state_matches("gif_idle", display))
}

// Inspection-view endpoint predicates distinguish motion from settled poses.
@(test)
scenario_test_inspection_view_state_predicates :: proc(t: ^testing.T) {
    display: observe.Display = {
        inspection_view_progress = 1,
        inspection_view_moving = true,
    }
    testing.expect(t, state_matches("inspection_view_top", display))
    testing.expect(t, state_matches("inspection_view_moving", display))
    display.inspection_view_progress = 0
    display.inspection_view_moving = false
    testing.expect(t, state_matches("inspection_view_isometric", display))
}

// Consolidated compound predicates preserve acknowledgement and exact dust thresholds.
@(test)
scenario_test_compound_state_dispatch_boundaries :: proc(t: ^testing.T) {
    display: observe.Display
    testing.expect(t, state_matches("animation_idle", display))
    display.animation_tick_pending = true
    display.animation_tick_sequence = 2
    display.animation_last_committed_sequence = 1
    testing.expect(t, !state_matches("animation_idle", display))
    display.animation_last_committed_sequence = 2
    testing.expect(t, state_matches("animation_idle", display))
    testing.expect(t, !state_matches("dust_settled", display))
    testing.expect(t, !state_matches("dust_active", display))
    display.dust_live_count = 1
    display.dust_grounded_count = 1
    display.dust_peak_speed_sq = particlemodel.DUST_SETTLED_SPEED_SQ
    testing.expect(t, state_matches("dust_settled", display))
    testing.expect(t, !state_matches("dust_active", display))
    display.dust_peak_speed_sq += 1
    testing.expect(t, !state_matches("dust_settled", display))
    testing.expect(t, state_matches("dust_active", display))
    display.dust_peak_speed_sq = 0
    display.dust_airborne_count = 1
    testing.expect(t, !state_matches("dust_settled", display))
    testing.expect(t, state_matches("dust_active", display))
    testing.expect(t, state_matches("dust_airborne", display))
}

// Disabled effects and saved settings require all corresponding work to be retired.
@(test)
scenario_test_retirement_state_dispatch :: proc(t: ^testing.T) {
    display: observe.Display = {
        settings_save_status = .Saved,
    }
    testing.expect(t, state_matches("settings_saved", display))
    display.settings_save_active = true
    testing.expect(t, !state_matches("settings_saved", display))
    display.settings_save_active = false
    display.settings_pending_count = 1
    testing.expect(t, !state_matches("settings_saved", display))
    testing.expect(t, state_matches("particle_effects_disabled", display))
    display.presentation_effects.arrival_active = true
    testing.expect(t, !state_matches("particle_effects_disabled", display))
    display.presentation_effects.arrival_active = false
    display.presentation_effects.live_count = 1
    testing.expect(t, !state_matches("particle_effects_disabled", display))
    display.presentation_effects.live_count = 0
    display.settings_preferences.interface.enable_particle_effects = true
    testing.expect(t, !state_matches("particle_effects_disabled", display))
}

// Playback predicates distinguish session choices from capture's effective rate.
@(test)
scenario_test_playback_state_predicates :: proc(t: ^testing.T) {
    display: observe.Display = {
        animation_controls_hidden = true,
        animation_playback_rate = .Quadruple,
        animation_effective_rate = .Normal,
    }
    names := [?]string{
        "animation_controls_hidden", "animation_controls_visible",
        "animation_speed_1x", "animation_speed_2x", "animation_speed_4x",
        "animation_effective_speed_1x", "animation_effective_speed_2x",
        "animation_effective_speed_4x", "animation_speed_8x",
    }
    expected := [?]bool{true, false, false, false, true, true, false, false, false}
    for name, index in names {
        testing.expect_value(t, state_matches(name, display), expected[index])
    }
    display.animation_playback_rate = .Double
    display.animation_effective_rate = .Double
    display.animation_controls_hidden = false
    testing.expect(t, state_matches("animation_speed_2x", display))
    testing.expect(t, state_matches("animation_effective_speed_2x", display))
    testing.expect(t, state_matches("animation_controls_visible", display))
    testing.expect(t, !state_matches("animation_controls_hidden", display))
    display.animation_playback_rate = .Normal
    display.animation_effective_rate = .Quadruple
    testing.expect(t, state_matches("animation_speed_1x", display))
    testing.expect(t, state_matches("animation_effective_speed_4x", display))
}

// Verify the lifecycle fixture parses all display-owned header actions.
@(test)
scenario_test_exercise_header_lifecycle_fixture :: proc(t: ^testing.T) {
    source := #load(
        "../../../tools/scenarios/exercises/exercise-header-lifecycle-acceptance.jsonl",
        string)
    program: Program
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    found_set := false
    found_replace_assertion := false
    found_expand := false
    found_scroll := false
    found_reset := false
    found_hide := false
    for command in program.commands[:program.count] {
        found_set = found_set || command.kind == .Set_Exercise_Header
        found_replace_assertion = found_replace_assertion ||
            command.kind == .Assert_Exercise_Header
        found_expand = found_expand || command.kind == .Expand_Exercise_Header
        found_scroll = found_scroll ||
            command.kind == .Set_Exercise_Header_Scroll && command.value == 100000
        found_reset = found_reset || command.kind == .Reset_Animation
        found_hide = found_hide || command.kind == .Hide_Exercise_Header
    }
    testing.expect(t, found_set && found_replace_assertion && found_expand)
    testing.expect(t, found_scroll && found_reset && found_hide)
}

// Verify the checked-in selection fixture stays accepted by the shipped scenario parser.
@(test)
scenario_test_dynview_selection_fixture :: proc(t: ^testing.T) {
    source := #load(
        "../../../tools/scenarios/presentation/dynview-selection-acceptance.jsonl",
        string)
    program: Program
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.count, 43)
}

// Highlight waits use the same additive vocabulary as recorded display publications.
@(test)
scenario_test_highlight_event_names :: proc(t: ^testing.T) {
    names := [?]string{"terminal_live_highlight_published",
        "terminal_history_highlight_published", "terminal_highlight_discarded",
        "terminal_highlight_failed"}
    kinds := [?]trace.Kind{.Terminal_Live_Highlight_Published,
        .Terminal_History_Highlight_Published, .Terminal_Highlight_Discarded,
        .Terminal_Highlight_Failed}
    for name, index in names {
        kind, ok := event_kind(name)
        testing.expect(t, ok)
        testing.expect_value(t, kind, kinds[index])
    }
}

// Parse bounded Favorites actions while rejecting empty payloads and combined actions.
@(test)
scenario_favorites_actions_are_bounded :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"favorite_control\":\"press\"}\n" +
        "{\"library_placement\":\"focus:favorite:Point\"}\n" +
        "{\"assert_favorites\":\"order:Point\"}\n", &program), Parse_Error.None)
    testing.expect_value(t, program.count, 3)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Favorite_Control)
    testing.expect_value(t, program.commands[1].kind, Command_Kind.Library_Placement)
    testing.expect_value(t, program.commands[2].kind, Command_Kind.Assert_Favorites)
    testing.expect_value(t,
        text_string(&program.commands[1].text), "focus:favorite:Point")
    invalid := [?]string{
        "{\"favorite_control\":\"\"}",
        "{\"library_placement\":\"\"}",
        "{\"assert_favorites\":\"\"}",
        "{\"favorite_control\":\"press\",\"shutdown\":true}",
        "{\"library_placement\":\"select:favorite:Point\",\"assert_favorites\":\"empty\"}",
    }
    for source in invalid {
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify name-editor text has its own bounded action without weakening Terminal typing.
@(test)
scenario_library_name_text_is_bounded :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"type_library_name\":\"A name with α\"}\n", &program),
        Parse_Error.None)
    testing.expect_value(t, program.count, 1)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Type_Library_Name)
    testing.expect_value(t, text_string(&program.commands[0].text), "A name with α")
    invalid := [?]string{
        "{\"type_library_name\":\"\"}",
        "{\"type_library_name\":\"name\",\"shutdown\":true}",
        "{\"type\":\"terminal text\",\"type_library_name\":\"name\"}",
    }
    for source in invalid {
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify collection-note typing preserves its own bounded focused-input action.
@(test)
scenario_collection_note_text_is_bounded :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"type_collection_note\":\"First line\\nSecond line α\"}\n",
        &program), Parse_Error.None)
    testing.expect_value(t, program.count, 1)
    testing.expect_value(t, program.commands[0].kind,
        Command_Kind.Type_Collection_Note)
    testing.expect_value(t,
        text_string(&program.commands[0].text), "First line\nSecond line α")
    invalid := [?]string{
        "{\"type_collection_note\":\"\"}",
        "{\"type_collection_note\":\"note\",\"shutdown\":true}",
        "{\"type\":\"terminal text\",\"type_collection_note\":\"note\"}",
    }
    for source in invalid {
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify transition predicates distinguish concurrent motion from settled tree geometry.
@(test)
scenario_tree_motion_predicates :: proc(t: ^testing.T) {
    testing.expect(t, state_matches("tree_settled", {}))
    testing.expect(t, !state_matches("tree_transitioning", {}))
    display: observe.Display = {
        tree_transition_count = 2,
    }
    testing.expect(t, state_matches("tree_transitioning", display))
    testing.expect(t, !state_matches("tree_settled", display))
}

// Verify note predicates require a ready owner for the selected placement.
@(test)
scenario_collection_note_predicates :: proc(t: ^testing.T) {
    display: observe.Display = {
        collection_note_ready = true,
        collection_note_editing = true,
        collection_note_dirty = true,
        collection_note_notes_on_top = true,
    }
    testing.expect(t, state_matches("collection_note_ready", display))
    testing.expect(t, state_matches("collection_note_editing", display))
    testing.expect(t, state_matches("collection_note_dirty", display))
    testing.expect(t, state_matches("collection_note_order_top", display))
    testing.expect(t, !state_matches("collection_note_order_bottom", display))
    testing.expect(t, !state_matches("collection_note_clean", display))
    display.collection_note_editing = false
    display.collection_note_dirty = false
    display.collection_note_notes_on_top = false
    testing.expect(t, state_matches("collection_note_clean", display))
    testing.expect(t, state_matches("collection_note_order_bottom", display))
}

// Verify exact typed settings payloads reject unknown keys, wrong types and extra actions.
@(test)
scenario_test_settings_payload_validation :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"set_setting\":{\"key\":\"drawing.dust_limit\",\"value\":1400}}\n" +
        "{\"assert_setting\":{\"key\":\"window.mode\",\"value\":\"fixed\"}}\n" +
        "{\"confirm_terminal_history_delete\":\"cleared\"}\n" +
        "{\"wait_terminal_history_idle\":true}\n",
        &program), Parse_Error.None)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Set_Setting)
    testing.expect_value(t, program.commands[0].setting_id,
        settings.Setting_Id.Drawing_Dust_Limit)
    testing.expect_value(t, program.commands[0].setting_value.integer, 1400)
    testing.expect_value(t, program.commands[2].kind,
        Command_Kind.Confirm_Terminal_History_Delete)
    testing.expect_value(t, text_string(&program.commands[2].text), "cleared")
    testing.expect_value(t, program.commands[3].kind,
        Command_Kind.Wait_Terminal_History_Idle)
    invalid := [?]string{
        "{\"set_setting\":{\"key\":\"drawing.dust_limit\",\"value\":-1}}",
        "{\"set_setting\":{\"key\":\"drawing.dust_limit\",\"value\":1.5}}",
        "{\"set_setting\":{\"key\":\"rendering.simd\",\"value\":1}}",
        "{\"set_setting\":{\"key\":\"unknown.key\",\"value\":true}}",
        "{\"set_setting\":{\"key\":\"window.layout\",\"value\":\"wide\"}}",
        "{\"set_setting\":{\"key\":\"interface.display_fps\",\"value\":true,\"x\":1}}",
        "{\"set_setting\":{\"key\":\"drawing.dust_limit\",\"value\":1},\"shutdown\":true}",
        "{\"set_setting\":{\"key\":\"drawing.dust_limit\",\"value\":1}," +
            "\"assert_setting\":{\"key\":\"drawing.dust_limit\",\"value\":1}}",
        "{\"confirm_terminal_history_delete\":\"success\"}",
    }
    for source in invalid {
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify settings waits distinguish pending saves and expose worker ownership evidence.
@(test)
scenario_test_settings_states_and_events :: proc(t: ^testing.T) {
    display: observe.Display = {
        settings_save_status = .Saved,
    }
    testing.expect(t, state_matches("settings_saved", display))
    display.settings_pending_count = 1
    testing.expect(t, !state_matches("settings_saved", display))
    display.settings_save_active = true
    testing.expect(t, state_matches("settings_saving", display))
    display.settings_save_owner_execution_count = 1
    testing.expect(t, !state_matches("settings_worker_only", display))
    kind, valid := event_kind("settings_save_committed")
    testing.expect(t, valid)
    testing.expect_value(t, kind, trace.Kind.Settings_Save_Committed)
}

// Return accepted allocation assertions for runner tests.
scenario_test_allocation_action :: proc(
    _: rawptr, command: ^Command) -> Action_Result {
    return {
        accepted = command.kind == .Allocation_Checkpoint ||
            command.kind == .Assert_Allocation_Baseline ||
            command.kind == .Assert_No_Bad_Frees,
    }
}

// Return one typed runtime-request identity for action-alias tests.
scenario_test_runtime_action :: proc(
    _: rawptr, _: ^Command) -> Action_Result {
    return {
        accepted = true,
        correlation = {
            kind = .Runtime_Request,
            id = 42,
            generation = 3,
        },
    }
}

// Verify bounded JSONL is validated into Euclid commands.
@(test)
scenario_test_parse_json_lines :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"select_animation\":\"Euclid.Proposition1\",\"as\":\"selection\"}\n" +
        "{\"wait_state\":\"animation_idle\",\"timeout_ms\":10}\n" +
        "{\"assert_focus\":\"accordion_settings\"}\n" +
        "{\"shutdown\":true}\n", &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 4)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Select_Animation)
    testing.expect_value(t, name_string(&program.commands[0].alias), "selection")
    testing.expect_value(t, program.commands[1].timeout_ms, u32(10))
    testing.expect_value(t, program.commands[2].kind, Command_Kind.Assert_Focus)
    testing.expect_value(t,
        text_string(&program.commands[2].text), "accordion_settings")
}

// Verify key actions preserve legacy spelling and exact modifier payloads.
@(test)
scenario_test_parse_key_modifiers :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"key\":\"tab\"}\n" +
        "{\"key\":{\"name\":\"tab\",\"shift\":true}}\n" +
        "{\"key\":{\"name\":\"tab\",\"ctrl\":true,\"shift\":true}}\n" +
        "{\"key\":{\"name\":\"up\",\"alt\":true}}\n",
        &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 4)
    testing.expect_value(t, text_string(&program.commands[0].text), "tab")
    testing.expect(t, !program.commands[0].key_shift)
    testing.expect(t, program.commands[1].key_shift)
    testing.expect(t, program.commands[2].key_shift)
    testing.expect(t, program.commands[2].key_control)
    testing.expect(t, program.commands[3].key_alt)
    testing.expect_value(t, text_string(&program.commands[3].text), "up")

    invalid := [?]string{
        "{\"key\":{\"shift\":true}}\n",
        "{\"key\":{\"name\":\"tab\",\"ctrl\":1}}\n",
    }
    for source in invalid {
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify library-search actions, event vocabulary, and state predicates are bounded.
@(test)
scenario_test_library_search_commands :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"set_library_search\":\"-circle \\\"right angle\\\"\",\"as\":\"search\"}\n" +
        "{\"apply_library_search_suggestion\":true,\"as\":\"correction\"}\n" +
        "{\"clear_library_search\":true,\"as\":\"clear\"}\n" +
        "{\"assert_library_search\":\"α\"}\n",
        &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 4)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Set_Library_Search)
    testing.expect_value(t,
        text_string(&program.commands[0].text), `-circle "right angle"`)
    testing.expect_value(t, program.commands[1].kind,
        Command_Kind.Apply_Library_Search_Suggestion)
    testing.expect_value(t, program.commands[2].kind,
        Command_Kind.Clear_Library_Search)
    testing.expect_value(t, program.commands[3].kind, Command_Kind.Assert_Library_Search)
    testing.expect_value(t, text_string(&program.commands[3].text), "α")
    invalid: Program
    testing.expect_value(t, parse(
        "{\"assert_library_search\":\"α\",\"key\":\"right\"}", &invalid),
        Parse_Error.Invalid_Command)

    event, event_valid := event_kind("library_search_committed")
    testing.expect(t, event_valid)
    testing.expect_value(t, event, trace.Kind.Library_Search_Committed)
    testing.expect(t, state_matches("library_search_idle", observe.Display{
        library_search_idle = true,
    }))
    testing.expect(t, state_matches("library_search_has_matches", observe.Display{
        library_search_has_matches = true,
    }))
}

// Verify tooltip predicates mirror the observed display-owned visibility.
@(test)
scenario_test_tooltip_state_predicates :: proc(t: ^testing.T) {
    testing.expect(t, state_matches("tooltip_visible", observe.Display{
        tooltip_visible = true,
    }))
    testing.expect(t, !state_matches("tooltip_visible", observe.Display{}))
    testing.expect(t, state_matches("tooltip_hidden", observe.Display{}))
    testing.expect(t, !state_matches("tooltip_hidden", observe.Display{
        tooltip_visible = true,
    }))
}

// Verify named viewport payloads retain explicit zero and both splitter coordinates.
@(test)
scenario_test_parse_viewport_actions :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"set_view_scroll\":{\"y\":0}}\n" +
        "{\"set_splitters\":{\"vertical\":640.5,\"horizontal\":360}}\n",
        &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 2)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Set_View_Scroll)
    testing.expect_value(t, program.commands[0].value, f32(0))
    testing.expect_value(t, program.commands[1].kind, Command_Kind.Set_Splitters)
    testing.expect_value(t, program.commands[1].value, f32(640.5))
    testing.expect_value(t, program.commands[1].secondary_value, f32(360))
}

// Verify viewport payloads reject missing, extra, nonnumeric, and competing actions.
@(test)
scenario_test_reject_invalid_viewport_actions :: proc(t: ^testing.T) {
    invalid_sources := [?]string{
        "{\"set_view_scroll\":{}}\n",
        "{\"set_view_scroll\":{\"y\":1,\"extra\":2}}\n",
        "{\"set_view_scroll\":{\"y\":\"bottom\"}}\n",
        "{\"set_splitters\":{\"vertical\":640}}\n",
        "{\"set_splitters\":{\"vertical\":640,\"horizontal\":360,\"extra\":1}}\n",
        "{\"set_view_scroll\":{\"y\":10},\"shutdown\":true}\n",
    }
    for source in invalid_sources {
        program: Program
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify every retained arrival style parses and unknown or empty styles reject.
@(test)
scenario_test_parse_arrival_style_actions :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"set_arrival_style\":\"immediate\"}\n" +
        "{\"set_arrival_style\":\"fade\"}\n" +
        "{\"set_arrival_style\":\"falling_ink\"}\n" +
        "{\"set_arrival_style\":\"draw_in\"}\n",
        &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 4)
    expected := [?]uidust.Ui_Dust_Arrival_Style{
        .Immediate, .Fade, .Falling_Ink, .Draw_In}
    for style, index in expected {
        command := program.commands[index]
        testing.expect_value(t, command.kind, Command_Kind.Set_Arrival_Style)
        testing.expect_value(t, command.arrival_style, style)
        testing.expect(t, command_kind_ends_frame(command.kind))
    }
    invalid_sources := [?]string{
        "{\"set_arrival_style\":\"Draw_In\"}\n",
        "{\"set_arrival_style\":\"sparkle\"}\n",
        "{\"set_arrival_style\":\"fade\",\"shutdown\":true}\n",
    }
    for source in invalid_sources {
        invalid: Program
        testing.expect_value(t, parse(source, &invalid), Parse_Error.Invalid_Command)
    }
}

// Inspection-view scenario actions accept only the two display-owned endpoints.
@(test)
scenario_test_parse_inspection_view_actions :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"set_inspection_view\":\"top\"}\n" +
        "{\"set_inspection_view\":\"isometric\"}\n", &program),
        Parse_Error.None)
    testing.expect_value(t, program.count, 2)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Set_Inspection_View)
    testing.expect_value(t, program.commands[0].inspection_view_target,
        Inspection_View_Target.Top)
    testing.expect_value(t, program.commands[1].inspection_view_target,
        Inspection_View_Target.Isometric)
    testing.expect(t, command_kind_ends_frame(program.commands[0].kind))
    invalid := [?]string{
        "{\"set_inspection_view\":\"Top\"}\n",
        "{\"set_inspection_view\":\"tilted\"}\n",
        "{\"set_inspection_view\":\"top\",\"shutdown\":true}\n",
    }
    for source in invalid {
        rejected: Program
        testing.expect_value(t, parse(source, &rejected), Parse_Error.Invalid_Command)
    }
}

// Verify presentation-effect predicates distinguish dust, arrivals, and settled panes.
@(test)
scenario_test_presentation_effect_predicates :: proc(t: ^testing.T) {
    settled: observe.Display = {}
    dust: observe.Display = {
        presentation_effects = {
            departure_particle_count = 12,
        },
    }
    fade: observe.Display = {
        presentation_effects = {
            arrival_active = true,
        },
    }
    falling: observe.Display = {
        presentation_effects = {
            arrival_active = true,
            arrival_particle_count = 4,
        },
    }
    testing.expect(t, state_matches("presentation_effects_settled", settled))
    testing.expect(t, !state_matches("presentation_effects_active", settled))
    testing.expect(t, state_matches("presentation_dust_active", dust))
    testing.expect(t, state_matches("presentation_effects_active", dust))
    testing.expect(t, !state_matches("presentation_effects_settled", dust))
    testing.expect(t, state_matches("presentation_arrival_active", fade))
    testing.expect(t, !state_matches("presentation_arrival_idle", fade))
    testing.expect(t, state_matches("presentation_arrival_idle", dust))
    testing.expect(t, !state_matches("presentation_arrival_particles", fade))
    testing.expect(t, !state_matches("presentation_effects_settled", fade))
    testing.expect(t, state_matches("presentation_arrival_particles", falling))
    testing.expect(t, !state_matches("presentation_dust_active", falling))
}

// Reclamation predicates distinguish live material from retained completion facts.
@(test)
scenario_test_presentation_surface_predicates :: proc(t: ^testing.T) {
    testing.expect(t, presentation_effects_state_matches(
        "presentation_surface_dynview", {
            surface = .Dynview,
        }))
    testing.expect(t, presentation_effects_state_matches(
        "presentation_surface_terminal", {
            surface = .Terminal,
        }))
    testing.expect(t, presentation_effects_state_matches(
        "presentation_surface_history", {
            surface = .History,
        }))
    testing.expect(t, !presentation_effects_state_matches(
        "presentation_surface_history", {
            surface = .Terminal,
        }))
}

// Reclamation predicates distinguish live material from retained completion facts.
@(test)
scenario_test_reclamation_predicates :: proc(t: ^testing.T) {
    effects: observe.Presentation_Effects = {
        reclaimed_count = 2,
        fresh_count = 1,
        resting_count = 3,
        live_count = 6,
        eviction_count = 1,
        arrival_cancelled_count = 1,
        arrival_completed_count = 1,
        arrival_completed_duration = 0.30,
    }
    for name in ([9]string{
        "presentation_reclaimed", "presentation_fresh", "presentation_floor_dust",
        "presentation_evicted", "presentation_cancelled", "presentation_reclaim_mode",
        "presentation_pool_bounded", "presentation_arrival_completed",
        "presentation_arrival_quick",
    }) {
        testing.expect(t, presentation_effects_state_matches(name, effects))
        testing.expect(t, state_matches(name, {
            presentation_effects = effects,
        }))
    }
    effects.arrival_completed_duration = 0.31
    effects.live_count = 4097
    effects.transition = .Independent
    testing.expect(t, !presentation_effects_state_matches("presentation_arrival_quick",
        effects))
    testing.expect(t, !presentation_effects_state_matches("presentation_pool_bounded",
        effects))
    testing.expect(t, !presentation_effects_state_matches("presentation_reclaim_mode",
        effects))
    testing.expect(t, !presentation_effects_state_matches("presentation_reclaimed", {}))
    testing.expect(t,
        !presentation_effects_state_matches("presentation_arrival_completed", {}))
    effects.live_count = -1
    testing.expect(t, !presentation_effects_state_matches("presentation_pool_bounded", effects))
    testing.expect(t, !presentation_effects_state_matches("unknown_state", effects))
}

// Verify view-content actions preserve exact source, MIME, alias, and empty content.
@(test)
scenario_test_parse_view_content_actions :: proc(t: ^testing.T) {
    program: Program
    source := "\\textbf{Point} $A_1$"
    result := parse(
        "{\"set_view_content\":{\"mime\":\"text/latex\",\"source\":\"\\\\textbf{Point} $A_1$\"},\"as\":\"latex\"}\n" +
        "{\"set_view_content\":{\"mime\":\"text/plain\",\"source\":\"\"}}\n",
        &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 2)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Set_View_Content)
    testing.expect_value(t, program.commands[0].view_content_mime,
        View_Content_Mime.Text_Latex)
    testing.expect_value(t, text_string(&program.commands[0].text), source)
    testing.expect_value(t, name_string(&program.commands[0].alias), "latex")
    testing.expect_value(t, program.commands[1].view_content_mime,
        View_Content_Mime.Text_Plain)
    testing.expect_value(t, text_string(&program.commands[1].text), "")
}

// Verify the exact view-content capacity is accepted and one extra byte is rejected.
@(test)
scenario_test_view_content_respects_text_capacity :: proc(t: ^testing.T) {
    accepted_bytes: [SCENARIO_TEXT_CAPACITY]u8
    rejected_bytes: [SCENARIO_TEXT_CAPACITY + 1]u8
    for &value in accepted_bytes {
        value = 'x'
    }
    for &value in rejected_bytes {
        value = 'x'
    }
    accepted, accepted_ok := text_copy(string(accepted_bytes[:]))
    _, rejected_ok := text_copy(string(rejected_bytes[:]))
    testing.expect(t, accepted_ok)
    testing.expect_value(t, len(text_string(&accepted)), SCENARIO_TEXT_CAPACITY)
    testing.expect(t, !rejected_ok)
}

// Verify view-content objects reject malformed shape, MIME, and competing actions.
@(test)
scenario_test_reject_invalid_view_content_actions :: proc(t: ^testing.T) {
    invalid_sources := [?]string{
        "{\"set_view_content\":{\"source\":\"x\"}}\n",
        "{\"set_view_content\":{\"mime\":\"text/markdown\",\"source\":\"x\"}}\n",
        "{\"set_view_content\":{\"mime\":\"text/plain\",\"source\":\"x\",\"extra\":1}}\n",
        "{\"set_view_content\":{\"mime\":\"text/plain\",\"source\":\"x\"},\"shutdown\":true}\n",
    }
    for source in invalid_sources {
        program: Program
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
    program: Program
    testing.expect_value(t, parse(
        "{\"set_view_content\":\"x\"}\n", &program), Parse_Error.Invalid_Json)
}

// Verify scenario dust emission preserves its deterministic bounded payload.
@(test)
scenario_test_parse_dust_emission :: proc(t: ^testing.T) {
    program: Program
    source := "{\"emit_dust\":{\"distribution\":\"disc\",\"count\":20000," +
        "\"x\":0.5,\"y\":0.4,\"radius\":0.03,\"seed\":7},\"as\":\"dust\"}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    command := &program.commands[0]
    testing.expect_value(t, command.kind, Command_Kind.Emit_Dust)
    testing.expect_value(t, command.dust_distribution, Dust_Distribution.Disc)
    testing.expect_value(t, command.dust_count, u32(20_000))
    testing.expect_value(t, command.value, f32(0.5))
    testing.expect_value(t, command.secondary_value, f32(0.4))
    testing.expect_value(t, command.tertiary_value, f32(0.03))
    testing.expect_value(t, command.dust_seed, u64(7))
    testing.expect_value(t, name_string(&command.alias), "dust")
}

// Verify malformed, out-of-range, and competing dust emissions are rejected.
@(test)
scenario_test_reject_invalid_dust_emission :: proc(t: ^testing.T) {
    invalid_sources := [?]string{
        "{\"emit_dust\":{\"distribution\":\"disc\",\"count\":0,\"x\":0.5,\"y\":0.5,\"radius\":0.1,\"seed\":1}}\n",
        "{\"emit_dust\":{\"distribution\":\"cloud\",\"count\":1,\"x\":0.5,\"y\":0.5,\"radius\":0.1,\"seed\":1}}\n",
        "{\"emit_dust\":{\"distribution\":\"point\",\"count\":1,\"x\":-1,\"y\":0.5,\"radius\":0,\"seed\":1}}\n",
        "{\"emit_dust\":{\"distribution\":\"grid\",\"count\":1,\"x\":0.5,\"y\":0.5,\"radius\":2,\"seed\":1}}\n",
        "{\"emit_dust\":{\"distribution\":\"point\",\"count\":1,\"x\":0.5,\"y\":0.5,\"radius\":0,\"seed\":1,\"extra\":1}}\n",
        "{\"emit_dust\":{\"distribution\":\"point\",\"count\":1,\"x\":0.5,\"y\":0.5,\"radius\":0,\"seed\":1},\"shutdown\":true}\n",
    }
    for source in invalid_sources {
        program: Program
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify dust disturbance commands are exact, bounded scenario actions.
@(test)
scenario_test_parse_dust_disturbance_actions :: proc(t: ^testing.T) {
    program: Program
    source := "{\"contact_dust\":{\"x\":0.25,\"y\":0.75}}\n" +
        "{\"do\":\"kick_dust\"}\n" +
        "{\"do\":\"pause_animation\"}\n" +
        "{\"do\":\"resume_animation\"}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Contact_Dust)
    testing.expect_value(t, program.commands[0].value, f32(0.25))
    testing.expect_value(t, program.commands[0].secondary_value, f32(0.75))
    testing.expect_value(t, program.commands[1].kind, Command_Kind.Kick_Dust)
    testing.expect_value(t, program.commands[2].kind, Command_Kind.Pause_Animation)
    testing.expect_value(t, program.commands[3].kind, Command_Kind.Resume_Animation)

    invalid_sources := [?]string{
        "{\"contact_dust\":{\"x\":-1,\"y\":0.5}}\n",
        "{\"contact_dust\":{\"x\":0.5,\"y\":2}}\n",
        "{\"contact_dust\":{\"x\":0.5,\"y\":0.5,\"z\":0}}\n",
    }
    for invalid in invalid_sources {
        testing.expect_value(t, parse(invalid, &program), Parse_Error.Invalid_Command)
    }
}

// Verify viewport actions yield a frame before the next scenario command executes.
@(test)
scenario_test_viewport_actions_create_frame_boundaries :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"set_view_scroll\":{\"y\":10}}\n" +
        "{\"set_splitters\":{\"vertical\":640,\"horizontal\":360}}\n" +
        "{\"shutdown\":true}\n", &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    frame: Runner_Frame = {
        display = {
            required_evidence_complete = true,
        },
        actions = {
            issue = scenario_test_runtime_action,
        },
    }

    testing.expect_value(t, runner_update(&runner, frame), Run_Status.Running)
    testing.expect_value(t, runner.step, 1)
    testing.expect_value(t, runner_update(&runner, frame), Run_Status.Running)
    testing.expect_value(t, runner.step, 2)
    testing.expect_value(t, runner_update(&runner, frame), Run_Status.Passed)
}

// Verify view-content publication yields a frame before later commands execute.
@(test)
scenario_test_view_content_creates_frame_boundary :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"set_view_content\":{\"mime\":\"text/plain\",\"source\":\"Point\"}}\n" +
        "{\"shutdown\":true}\n", &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    frame: Runner_Frame = {
        display = {
            required_evidence_complete = true,
        },
        actions = {
            issue = scenario_test_runtime_action,
        },
    }

    testing.expect_value(t, runner_update(&runner, frame), Run_Status.Running)
    testing.expect_value(t, runner.step, 1)
    testing.expect_value(t, runner_update(&runner, frame), Run_Status.Passed)
}

// Verify animation idleness follows pending work and publication identity.
@(test)
scenario_test_animation_idle_state :: proc(t: ^testing.T) {
    testing.expect(t, !state_matches("animation_idle", observe.Display{
        animation_tick_pending = true,
        animation_tick_sequence = 2,
        animation_last_committed_sequence = 1,
    }))
    testing.expect(t, state_matches("animation_idle", observe.Display{
        animation_tick_pending = true,
        animation_tick_sequence = 2,
        animation_last_committed_sequence = 2,
    }))
    testing.expect(t, state_matches("animation_idle", observe.Display{
        animation_tick_pending = false,
        animation_tick_sequence = 2,
        animation_last_committed_sequence = 1,
    }))
}

// Transport actions yield before assertions consume their copied frame observations.
@(test)
scenario_construction_transport_yields_observation_frame :: proc(t: ^testing.T) {
    testing.expect(t, command_kind_ends_frame(.Pause_Construction))
    testing.expect(t, command_kind_ends_frame(.Resume_Construction))
    testing.expect(t, command_kind_ends_frame(.Show_Completed))
}

// Verify dust predicates distinguish complete rest from local and airborne activity.
@(test)
scenario_test_dust_state_predicates :: proc(t: ^testing.T) {
    settled: observe.Display = {
        dust_live_count = 8,
        dust_grounded_count = 8,
        dust_peak_speed_sq = particlemodel.DUST_SETTLED_SPEED_SQ,
    }
    testing.expect(t, state_matches("dust_settled", settled))
    testing.expect(t, !state_matches("particle_effects_disabled", settled))
    testing.expect(t, state_matches("particle_effects_disabled", observe.Display{}))
    enabled: observe.Display
    enabled.settings_preferences.interface.enable_particle_effects = true
    testing.expect(t, !state_matches("particle_effects_disabled", enabled))
    testing.expect(t, !state_matches("dust_active", settled))
    testing.expect(t, !state_matches("dust_settled", observe.Display{
        dust_live_count = 8,
        dust_grounded_count = 7,
    }))
    testing.expect(t, state_matches("dust_active", observe.Display{
        dust_live_count = 8,
        dust_grounded_count = 8,
        dust_peak_speed_sq = particlemodel.DUST_SETTLED_SPEED_SQ * 2,
    }))
    testing.expect(t, state_matches("dust_airborne", observe.Display{
        dust_live_count = 8,
        dust_airborne_count = 1,
    }))
}

// Verify Terminal input, internal hyperlink activation, and cell assertions.
@(test)
scenario_test_terminal_commands :: proc(t: ^testing.T) {
    program: Program
    result := parse(
        "{\"type\":\"1 + 1\"}\n" +
        "{\"key\":\"enter\"}\n" +
        "{\"activate_terminal_link\":\"euclid:exercise/builtin/elements-i-1\"}\n" +
        "{\"assert_terminal_contains\":\"2\"}\n", &program)
    testing.expect_value(t, result, Parse_Error.None)
    testing.expect_value(t, program.count, 4)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Type_Text)
    testing.expect_value(t, program.commands[1].kind, Command_Kind.Key)
    testing.expect_value(
        t, program.commands[2].kind, Command_Kind.Activate_Terminal_Link)
    testing.expect_value(t,
        program.commands[3].kind, Command_Kind.Assert_Terminal_Contains)
    testing.expect(t, state_matches("terminal_idle", observe.Display{
        terminal_idle = true,
    }))
    testing.expect(t, state_matches("terminal_interactive", observe.Display{
        terminal_interactive = true,
    }))
    testing.expect(t, !state_matches("terminal_interactive", observe.Display{}))
    testing.expect(t, state_matches("terminal_completion_ready", observe.Display{
        terminal_completion_ready = true,
    }))
    testing.expect(t, !state_matches("terminal_completion_ready", observe.Display{}))
}

// Verify event predicates progress immediately and deadlines bound failure.
@(test)
scenario_test_runner_event_and_deadline :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"wait_event\":\"runtime_ready\",\"timeout_ms\":5}\n",
        &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    display: observe.Display = {
        required_evidence_complete = true,
    }

    testing.expect_value(t, runner_update(&runner, {
        now_ns = 100,
        display = display,
    }), Run_Status.Running)
    event: trace.Event = {
        kind = .Runtime_Ready,
    }
    testing.expect_value(t, runner_update(&runner, {
        now_ns = 101,
        events = {
            event,
        },
        display = display,
    }), Run_Status.Passed)

    runner_init(&runner, program)
    testing.expect_value(t, runner_update(&runner, {
        now_ns = 100,
        display = display,
    }), Run_Status.Running)
    testing.expect_value(t,runner_update(&runner, {
        now_ns = 5_000_100,
        display = display,
    }), Run_Status.Failed)
}

// Verify presentation replacement transitions are available to scenarios.
@(test)
scenario_test_presentation_lifecycle_events :: proc(t: ^testing.T) {
    cleared, cleared_valid := event_kind("presentation_cleared")
    superseded, superseded_valid := event_kind("presentation_superseded")
    testing.expect(t, cleared_valid && superseded_valid)
    testing.expect_value(t, cleared, trace.Kind.Presentation_Cleared)
    testing.expect_value(t, superseded, trace.Kind.Presentation_Superseded)
}

// Verify native arc geometry commits are available to authored scenarios.
@(test)
scenario_test_arc_geometry_event :: proc(t: ^testing.T) {
    kind, valid := event_kind("arc_geometry_committed")
    testing.expect(t, valid)
    testing.expect_value(t, kind, trace.Kind.Arc_Geometry_Committed)
}

// Verify the scenario vocabulary exposes generation-owned animation lifecycle events.
@(test)
scenario_test_animation_loaded_event :: proc(t: ^testing.T) {
    loaded, loaded_valid := event_kind("animation_loaded")
    reset, reset_valid := event_kind("animation_reset_committed")
    testing.expect(t, loaded_valid && reset_valid)
    testing.expect_value(t, loaded, trace.Kind.Animation_Loaded)
    testing.expect_value(t, reset, trace.Kind.Animation_Reset_Committed)
}

// Verify deterministic reload failure injection is parsed as an ordinary action.
@(test)
scenario_test_reload_failure_injection :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"inject_reload_failure\":\"candidate_load\"}\n",
        &program), Parse_Error.None)
    testing.expect_value(t, program.count, 1)
    testing.expect_value(t,
        program.commands[0].kind, Command_Kind.Inject_Reload_Failure)
}

// Verify Builder pointer, semantic controls, and typed queue/point assertions parse.
@(test)
scenario_test_builder_commands_and_observations :: proc(t: ^testing.T) {
    program: Program
    source := "{\"builder_pointer\":{\"x\":640,\"y\":360,\"action\":\"press\"}}\n" +
        "{\"builder_control\":{\"name\":\"palette_2\",\"action\":\"activate\"}}\n" +
        "{\"builder_control\":{\"name\":\"select\",\"action\":\"activate\"}}\n" +
        "{\"assert_builder\":{\"generation\":3,\"point_count\":1," +
        "\"queue_count\":1,\"selected_point\":7,\"failed\":false," +
        "\"phase\":\"waiting\",\"status\":\"point_queued\",\"tool\":\"none\"," +
        "\"point\":{\"id\":7,\"state\":\"ready\",\"x\":0.25,\"y\":0.3," +
        "\"z\":0,\"r\":70,\"g\":130,\"b\":180,\"a\":255," +
        "\"brush_size\":5,\"visible\":true}," +
        "\"queue_head\":{\"command_id\":9,\"kind\":\"hide\",\"point_id\":7}}}\n" +
        "{\"wait_builder\":{\"generation\":3,\"point_count\":1," +
        "\"queue_count\":0,\"selected_point\":7,\"failed\":false}," +
        "\"timeout_ms\":1000}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.count, 5)
    testing.expect_value(t, program.commands[0].kind, Command_Kind.Builder_Pointer)
    testing.expect_value(t, program.commands[0].builder_pointer.action,
        Builder_Pointer_Action.Press)
    testing.expect_value(t, program.commands[1].kind, Command_Kind.Builder_Control)
    testing.expect_value(t, program.commands[1].builder_control.control,
        Builder_Control.Palette2)
    testing.expect_value(t, program.commands[2].builder_control.control,
        Builder_Control.Select)
    testing.expect_value(t, program.commands[3].kind, Command_Kind.Assert_Builder)
    testing.expect_value(t, program.commands[3].builder_observation.phase,
        Builder_Placement_Phase.Waiting)
    testing.expect_value(t, program.commands[3].builder_observation.status,
        Builder_Placement_Status.Point_Queued)
    testing.expect_value(t, program.commands[3].builder_observation.tool,
        Builder_Tool_Mode.None)
    testing.expect(t, program.commands[3].builder_observation.point_present)
    testing.expect(t, program.commands[3].builder_observation.queue_head_present)
    testing.expect_value(t, program.commands[4].kind, Command_Kind.Wait_Builder)
    testing.expect_value(t, program.commands[4].timeout_ms, u32(1000))
}

// Parse generation-qualified line geometry and endpoint FIFO observations.
@(test)
scenario_test_builder_line_observation_and_controls :: proc(t: ^testing.T) {
    program: Program
    source := "{\"builder_control\":{\"name\":\"line_tool\"," +
        "\"action\":\"activate\"}}\n" +
        "{\"assert_builder\":{\"generation\":4,\"point_count\":0," +
        "\"line_count\":1,\"queue_count\":1,\"selected_point\":0," +
        "\"selected_line\":8,\"failed\":false,\"tool\":\"none\"," +
        "\"line\":{\"id\":8,\"state\":\"ready\"," +
        "\"first_x\":0.25,\"first_y\":0.3,\"first_z\":0," +
        "\"second_x\":0.75,\"second_y\":0.3,\"second_z\":0," +
        "\"r\":70,\"g\":130,\"b\":180,\"a\":255," +
        "\"brush_size\":5,\"visible\":true}," +
        "\"queue_head\":{\"command_id\":12,\"kind\":\"move_line_endpoint\"," +
        "\"line_id\":8,\"endpoint\":\"second\"}}}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.count, 2)
    testing.expect_value(t, program.commands[0].builder_control.control,
        Builder_Control.Line_Tool)
    observation := program.commands[1].builder_observation
    testing.expect(t, observation.line_count_present &&
        observation.line_count == 1 && observation.selected_line_present &&
        observation.selected_line_id == 8)
    testing.expect(t, observation.line_present &&
        observation.line.id == 8 &&
        observation.line.first_position == [3]f32{0.25, 0.3, 0} &&
        observation.line.second_position == [3]f32{0.75, 0.3, 0})
    testing.expect(t, observation.queue_head_present &&
        observation.queue_head.kind == .Move_Line_Endpoint &&
        observation.queue_head.line_id == 8 &&
        observation.queue_head.endpoint_present &&
        observation.queue_head.endpoint == .Second)
}

// Parse a whole-line FIFO observation without an endpoint selector.
@(test)
scenario_test_builder_line_move_observation :: proc(t: ^testing.T) {
    program: Program
    source := "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
        "\"queue_count\":1,\"selected_point\":0,\"failed\":false," +
        "\"queue_head\":{\"command_id\":2,\"kind\":\"move_line\"," +
        "\"line_id\":1}}}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.commands[0].builder_observation.queue_head.kind,
        Builder_Queue_Kind.Move_Line)
    testing.expect(t,
        !program.commands[0].builder_observation.queue_head.endpoint_present)
}

// Parse Circle toolbar, committed and transient geometry, and FIFO identities.
@(test)
scenario_test_builder_circle_observations :: proc(t: ^testing.T) {
    program: Program
    source :=
        "{\"builder_control\":{\"name\":\"circle_tool\",\"action\":\"activate\"}}\n" +
        "{\"assert_builder\":{\"generation\":4,\"point_count\":0," +
        "\"circle_count\":1,\"selected_circle\":8,\"queue_count\":1," +
        "\"selected_point\":0,\"failed\":false,\"tool\":\"circle\"," +
        "\"status\":\"circle_infeasible\"," +
        "\"circle\":{\"id\":8,\"state\":\"ready\",\"center_x\":0.4," +
        "\"center_y\":0.5,\"center_z\":0,\"radius\":0.2," +
        "\"r\":70,\"g\":130,\"b\":180,\"a\":255," +
        "\"brush_size\":5,\"visible\":true}," +
        "\"circle_preview\":{\"id\":8,\"center_x\":0.3,\"center_y\":0.5," +
        "\"center_z\":0,\"radius\":0.1}," +
        "\"queue_head\":{\"command_id\":12,\"kind\":\"resize_circle\"," +
        "\"circle_id\":8}}}\n"
    testing.expect_value(t, parse(source, &program), Parse_Error.None)
    testing.expect_value(t, program.commands[0].builder_control.control,
        Builder_Control.Circle_Tool)
    observation := program.commands[1].builder_observation
    testing.expect(t, observation.circle_count_present &&
        observation.circle_count == 1 && observation.selected_circle_present &&
        observation.selected_circle_id == 8)
    testing.expect(t, observation.circle_present &&
        observation.circle.geometry.center == [3]f32{0.4, 0.5, 0} &&
        observation.circle.geometry.radius == 0.2)
    testing.expect(t, observation.circle_preview_present &&
        observation.circle_preview.center == [3]f32{0.3, 0.5, 0} &&
        observation.circle_preview.radius == 0.1)
    testing.expect(t, observation.queue_head_present &&
        observation.queue_head.kind == .Resize_Circle &&
        observation.queue_head.circle_id == 8)
    testing.expect_value(t,
        observation.status, Builder_Placement_Status.Circle_Infeasible)
    testing.expect_value(t, observation.tool, Builder_Tool_Mode.Circle)
}

// Reject malformed Circle geometry and Circle jobs with missing or wrong target IDs.
@(test)
scenario_test_builder_circle_payload_validation :: proc(t: ^testing.T) {
    invalid := [?]string{
        "\"circle_count\":65",
        "\"circle_preview\":{\"id\":1,\"center_x\":0.5,\"center_y\":0.5," +
            "\"center_z\":0,\"radius\":0}",
        "\"circle_preview\":{\"id\":1,\"center_x\":0.5,\"center_y\":0.5," +
            "\"center_z\":1,\"radius\":0.1}",
        "\"queue_head\":{\"command_id\":1,\"kind\":\"move_circle\",\"line_id\":1}",
        "\"queue_head\":{\"command_id\":1,\"kind\":\"resize_circle\",\"circle_id\":0}",
    }
    for field in invalid {
        program: Program
        parts := [?]string{
            "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
                "\"queue_count\":0,\"selected_point\":0,\"failed\":false,",
            field, "}}\n",
        }
        source := strings.concatenate(parts[:], context.allocator)
        defer delete(source, context.allocator)
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Parse Builder recording controls and recording observation fields.
@(test)
scenario_test_builder_recording_payloads :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"builder_control\":{\"name\":\"start_recording\",\"action\":\"activate\"}}\n"+
        "{\"builder_control\":{\"name\":\"stop_recording\",\"action\":\"activate\"}}\n"+
        "{\"wait_builder\":{\"generation\":1,\"point_count\":0,"+
        "\"queue_count\":0,\"selected_point\":0,\"failed\":false,"+
        "\"recording_phase\":\"stopped\",\"take_step_count\":1,"+
        "\"recorded_shape_count\":1,\"save_available\":true}}\n",
        &program), Parse_Error.None)
}

// Parse the registered recording lifecycle JSONL from its real source file.
@(test)
scenario_test_builder_recording_lifecycle_file :: proc(t: ^testing.T) {
    source, read_error := os.read_entire_file(
        "tools/scenarios/builder/builder-recording-lifecycle-acceptance.jsonl",
        context.allocator)
    defer delete(source)
    testing.expect(t, read_error == nil)
    program: Program
    testing.expect_value(t, parse(string(source), &program), Parse_Error.None)
}

// Reject malformed or out-of-range Builder observations before runtime execution.
@(test)
scenario_test_builder_payload_validation :: proc(t: ^testing.T) {
    invalid := [?]string{
        "{\"builder_pointer\":{\"x\":20000,\"y\":20,\"action\":\"press\"}}\n",
        "{\"builder_pointer\":{\"x\":2,\"y\":3,\"action\":\"double_click\"}}\n",
        "{\"builder_control\":{\"name\":\"tool\",\"action\":\"delete\"}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":129," +
            "\"queue_count\":0,\"selected_point\":0,\"failed\":false}}\n",
        "{\"wait_builder\":{\"generation\":1,\"point_count\":0," +
            "\"queue_count\":33,\"selected_point\":0,\"failed\":false}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
            "\"queue_count\":0,\"selected_point\":0,\"failed\":false," +
            "\"queue_head\":{\"command_id\":0,\"kind\":\"bad\",\"point_id\":0}}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
            "\"queue_count\":0,\"selected_point\":0,\"failed\":false," +
            "\"phase\":\"unknown\"}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
            "\"line_count\":65,\"queue_count\":0,\"selected_point\":0," +
            "\"failed\":false}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
            "\"queue_count\":1,\"selected_point\":0,\"failed\":false," +
            "\"queue_head\":{\"command_id\":3,\"kind\":\"move_line_endpoint\"," +
            "\"line_id\":1,\"endpoint\":\"unknown\"}}}\n",
        "{\"assert_builder\":{\"generation\":1,\"point_count\":0," +
            "\"queue_count\":0,\"selected_point\":0,\"failed\":false," +
            "\"line\":{\"id\":1,\"state\":\"ready\"," +
            "\"first_x\":0,\"first_y\":0,\"first_z\":0," +
            "\"second_x\":1.1,\"second_y\":1,\"second_z\":0," +
            "\"r\":1,\"g\":2,\"b\":3,\"a\":255," +
            "\"brush_size\":5,\"visible\":true}}}\n",
    }
    for source in invalid {
        program: Program
        testing.expect_value(t, parse(source, &program), Parse_Error.Invalid_Command)
    }
}

// Verify required evidence loss makes the run inconclusive before actions execute.
@(test)
scenario_test_required_trace_loss_is_inconclusive :: proc(t: ^testing.T) {
    program: Program = {
        count = 1,
    }
    program.commands[0] = {
        kind = .Shutdown,
    }
    runner: Runner
    runner_init(&runner, program)

    testing.expect_value(t,
        runner_update(&runner, {}), Run_Status.Inconclusive)
}

// Verify aliases retain kind and generation when matching events.
@(test)
scenario_test_typed_alias_matching :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"do\":\"reload_runtime\",\"as\":\"reload\"}\n" +
        "{\"wait_event\":\"runtime_reload_committed\"," +
        "\"correlation\":\"reload\"}\n", &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    display: observe.Display = {
        required_evidence_complete = true,
    }
    testing.expect_value(t, runner_update(&runner, {
        display = display,
        actions = {
            issue = scenario_test_runtime_action,
        },
    }), Run_Status.Running)

    wrong_generation: trace.Event = {
        kind = .Runtime_Reload_Committed,
        correlation_kind = .Runtime_Request,
        correlation = 42,
        generation = 2,
    }
    testing.expect_value(t, runner_update(&runner, {
        now_ns = 1,
        events = {
            wrong_generation,
        },
        display = display,
    }), Run_Status.Running)
    matching: [2]trace.Event = {wrong_generation, {
        kind = .Runtime_Reload_Committed,
        correlation_kind = .Runtime_Request,
        correlation = 42,
        generation = 3,
    }}
    testing.expect_value(t, runner_update(&runner, {
        now_ns = 2,
        events = matching[:],
        display = display,
    }), Run_Status.Passed)
}

// Verify frame-specific waits inspect the typed animation event payload.
@(test)
scenario_test_animation_frame_matching :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"wait_event\":\"animation_frame_presented\"," +
        "\"frame_number\":2}\n", &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    display: observe.Display = {
        required_evidence_complete = true,
    }
    wrong_frame: trace.Event = {
        kind = .Animation_Frame_Presented,
        payload = {
            counts = {
                first = 1,
            },
        },
    }
    testing.expect_value(t, runner_update(&runner, {
        events = {
            wrong_frame,
        },
        display = display,
    }), Run_Status.Running)
    matching: [2]trace.Event = {wrong_frame, {
        kind = .Animation_Frame_Presented,
        payload = {
            counts = {
                first = 2,
            },
        },
    }}
    testing.expect_value(t, runner_update(&runner, {
        events = matching[:],
        display = display,
    }), Run_Status.Passed)
}

// Verify allocation checkpoints and assertions use the ordinary action boundary.
@(test)
scenario_test_allocation_commands :: proc(t: ^testing.T) {
    program: Program
    testing.expect_value(t, parse(
        "{\"allocation_checkpoint\":\"runtime\"}\n" +
        "{\"assert_allocation_baseline\":\"runtime\"}\n" +
        "{\"assert_no_bad_frees\":true}\n", &program), Parse_Error.None)
    runner: Runner
    runner_init(&runner, program)
    testing.expect_value(t, runner_update(&runner, {
        display = observe.Display{
            required_evidence_complete = true,
        },
        actions = {
            issue = scenario_test_allocation_action,
        },
    }), Run_Status.Passed)
    testing.expect_value(t, runner.assertion_count, u32(2))
}
