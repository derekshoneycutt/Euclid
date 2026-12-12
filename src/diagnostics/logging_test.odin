#+test
package diagnostics

import "core:log"
import "core:os"
import "core:strings"
import "core:testing"
import "core:thread"
import runtime "base:runtime"
import "core:unicode/utf8"

LOGGING_TEST_PATH :: ".build/diagnostics-test.log"
LOGGING_TEST_PRODUCERS :: 4
LOGGING_TEST_RECORDS_PER_PRODUCER :: 100

Logging_Test_Producer :: struct {
    id: int,
}

// Verify zero-valued diagnostics own no sink until explicitly started.
@(test)
logging_test_disabled_by_default :: proc(t: ^testing.T) {
    state: Logging_State

    testing.expect(t, !state.enabled)
    testing.expect(t, state.file == nil)
    testing.expect(t, state.logger.procedure == nil)
}

// Verify ring rollover retains only the newest fixed window and reports misses.
@(test)
logging_diagnostic_ring_rollover_and_copy :: proc(t: ^testing.T) {
    state: Logging_State
    location: runtime.Source_Code_Location = {
        file_path = "logging_test.odin",
        line = 42,
        procedure = "logging_diagnostic_ring_rollover",
    }
    for sequence in 1..=DIAGNOSTIC_RING_CAPACITY + 2 {
        diagnostics_record_append(&state, .Warning, "warning", location)
    }
    destination: [DIAGNOSTIC_RING_CAPACITY]Diagnostic_Record
    copy_result := diagnostics_copy_since(&state, 0, .Warning, destination[:])
    testing.expect_value(t, copy_result.count, DIAGNOSTIC_RING_CAPACITY)
    testing.expect_value(t, copy_result.next_sequence, u64(DIAGNOSTIC_RING_CAPACITY + 2))
    testing.expect_value(t, copy_result.dropped_count, u64(3))
    testing.expect_value(t, destination[0].sequence, u64(3))
    testing.expect_value(t, destination[127].sequence,
        u64(DIAGNOSTIC_RING_CAPACITY + 2))
}

// Verify diagnostics truncate only on clean UTF-8 boundaries and replace bad bytes.
@(test)
logging_diagnostic_ring_utf8_and_filtering :: proc(t: ^testing.T) {
    state: Logging_State
    location: runtime.Source_Code_Location = {
        file_path = "logging_test.odin",
        line = 77,
    }
    euros := strings.repeat("€", 86, context.temp_allocator)
    diagnostics_record_append(&state, .Error, euros, location)
    diagnostics_record_append(&state, .Warning, "warning", location)
    diagnostics_record_append(&state, .Info, "filtered info", location)
    diagnostics_record_append(&state, .Fatal, "\xc3\x28", location)

    destination: [4]Diagnostic_Record
    copy_result := diagnostics_copy_since(&state, 0, .Error, destination[:])
    testing.expect_value(t, copy_result.count, 2)

    copy_result = diagnostics_copy_since(&state, 0, .Warning, destination[:])
    testing.expect_value(t, copy_result.count, 3)
    testing.expect_value(t, destination[0].message_length, 255)
    testing.expect(t, utf8.valid_string(
        string(destination[0].message[:destination[0].message_length])))

    copy_result = diagnostics_copy_since(&state, 0, .Fatal, destination[:])
    testing.expect_value(t, copy_result.count, 1)
    testing.expect(t, utf8.valid_string(
        string(destination[0].message[:destination[0].message_length])))
}

// Verify ring-only logging works without an opened diagnostics file.
@(test)
logging_diagnostic_ring_only_mode :: proc(t: ^testing.T) {
    state: Logging_State
    testing.expect(t, logging_enable_ring_only(&state, .Debug))
    testing.expect(t, state.enabled)
    testing.expect(t, state.file == nil)
    location: runtime.Source_Code_Location = {
        file_path = "logging_test.odin",
        line = 93,
    }
    synchronized_file_logger_proc(
        rawptr(&state), .Warning, "ring only warning", {}, location)
    synchronized_file_logger_proc(
        rawptr(&state), .Error, "ring only error", {}, location)

    destination: [2]Diagnostic_Record
    copy_result := diagnostics_copy_since(&state, 0, .Warning, destination[:])
    testing.expect_value(t, copy_result.count, 2)
    testing.expect_value(t, copy_result.next_sequence, u64(2))
    testing.expect_value(t, copy_result.dropped_count, u64(1))
    logging_stop(&state)
}

// Emit uniquely delimited records through one inherited synchronized logger.
logging_test_producer :: proc(thread_handle: ^thread.Thread) {
    producer := (^Logging_Test_Producer)(thread_handle.data)
    for record in 0..<LOGGING_TEST_RECORDS_PER_PRODUCER {
        log.infof("producer=%d record=%d end", producer^.id, record)
    }
}

// Run and join every producer sharing the installed synchronized logger.
logging_test_run_producers :: proc(t: ^testing.T) {
    producers: [LOGGING_TEST_PRODUCERS]Logging_Test_Producer
    threads: [LOGGING_TEST_PRODUCERS]^thread.Thread
    for producer_id in 0..<LOGGING_TEST_PRODUCERS {
        producers[producer_id].id = producer_id
        threads[producer_id] = thread.create(logging_test_producer)
        testing.expect(t, threads[producer_id] != nil)
        threads[producer_id].data = &producers[producer_id]
        threads[producer_id].init_context = context
        thread.start(threads[producer_id])
    }
    for producer in threads {
        thread.join(producer)
        thread.destroy(producer)
    }
}

// Verify filtering, source metadata, correlation text, serialization, and shutdown.
@(test)
logging_test_routing_and_lifecycle :: proc(t: ^testing.T) {
    state: Logging_State
    testing.expect(t, logging_start(&state, LOGGING_TEST_PATH, .Info))
    context.logger = state.logger

    log.debug("filtered diagnostic")
    log.info("request_id=42 routed diagnostic")

    logging_test_run_producers(t)

    log.info("application_stop exit_code=0")
    context.logger = log.nil_logger()
    logging_stop(&state)
    log.info("post-shutdown diagnostic")

    content_bytes, read_error := os.read_entire_file(
        LOGGING_TEST_PATH, context.allocator)
    testing.expect(t, read_error == nil)
    defer delete(content_bytes)
    defer os.remove(LOGGING_TEST_PATH)
    content := string(content_bytes)

    testing.expect(t, !strings.contains(content, "filtered diagnostic"))
    testing.expect(t, strings.contains(content, "[euclid]"))
    testing.expect(t, strings.contains(content, "request_id=42 routed diagnostic"))
    testing.expect(t, strings.contains(content, "application_stop exit_code=0"))
    testing.expect(t, strings.contains(content, "logging_test.odin"))
    testing.expect(t, !strings.contains(content, "post-shutdown diagnostic"))
    testing.expect_value(t, strings.count(content, " end\n"),
        LOGGING_TEST_PRODUCERS * LOGGING_TEST_RECORDS_PER_PRODUCER)
}
