#+test
package evidence_export

import trace "../trace"

import "core:testing"

// Highlight event names are explicit while preserving the fixed version-one envelope.
@(test)
jsonl_test_highlight_event_names :: proc(t: ^testing.T) {
    testing.expect_value(t, event_kind_name(.Terminal_Live_Highlight_Published),
        "terminal.live_highlight_published")
    testing.expect_value(t, event_kind_name(.Terminal_History_Highlight_Published),
        "terminal.history_highlight_published")
    testing.expect_value(t, event_kind_name(.Terminal_Highlight_Discarded),
        "terminal.highlight_discarded")
    testing.expect_value(t, event_kind_name(.Terminal_Highlight_Failed),
        "terminal.highlight_failed")
    testing.expect_value(t, event_kind_name(.Recording_Playback_Action_Completed),
        "recording.playback_action_completed")
    testing.expect_value(t, event_kind_name(.Recording_Playback_Completed),
        "recording.playback_completed")
}

// Verify the exact version-one typed JSONL envelope and stable event spelling.
@(test)
jsonl_test_representative_event_contract :: proc(t: ^testing.T) {
    event: trace.Event = {
        sequence = 7,
        producer = .Display,
        lane = .Lifecycle,
        correlation_kind = .Runtime_Request,
        correlation = 42,
        generation = 3,
        tick = 9,
        revision = 2,
        kind = .Runtime_Ready,
        flags = {.Required},
        payload = {
            counts = {
                first = 4,
                second = 5,
            },
        },
    }
    actual := jsonl_event("run-test", event)
    expected := "{\"schema\":\"euclid.semantic-evidence\",\"version\":1," +
        "\"event\":\"runtime.ready\",\"seq\":7,\"run_id\":\"run-test\"," +
        "\"producer\":1,\"lane\":1,\"correlation_kind\":1," +
        "\"correlation\":42,\"generation\":3,\"tick\":9,\"revision\":2," +
        "\"flags\":1,\"payload_a\":4,\"payload_b\":5}\n"
    testing.expect_value(t, actual, expected)
}
