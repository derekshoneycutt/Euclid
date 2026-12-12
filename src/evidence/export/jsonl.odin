package evidence_export

// Package evidence_export presents completed typed evidence as versioned JSON Lines.
//
// Each line is one self-contained event envelope. The exporter borrows the
// session snapshot, preserves its retained order, and owns no runtime state.

import evidence_session "../session"
import trace "../trace"

import "core:fmt"
import "core:os"

// Stable identity and version of the JSON envelope, independent of the binary
// trace record version.
JSONL_SCHEMA_NAME :: "euclid.semantic-evidence"
JSONL_SCHEMA_VERSION :: 1

//   Serialize one typed event into the version-one JSONL envelope.
//
// Parameters:
//   - run_id: Session identity copied into the event envelope.
//   - event: Complete typed event to present without semantic modification.
//
// Returns:
//   - One temporary-allocator-backed JSON object followed by a newline.
//
// Notes:
//   - The event kind determines how consumers interpret payload_a and payload_b.
//   - Those fields expose the fixed eight-byte payload as two raw words.
jsonl_event :: proc(run_id: string, event: trace.Event) -> string {
    return fmt.tprintf(
        "{{\"schema\":\"%s\",\"version\":%d,\"event\":\"%s\"," +
        "\"seq\":%d,\"run_id\":\"%s\",\"producer\":%d,\"lane\":%d," +
        "\"correlation_kind\":%d,\"correlation\":%d,\"generation\":%d," +
        "\"tick\":%d,\"revision\":%d,\"flags\":%d," +
        "\"payload_a\":%d,\"payload_b\":%d}}\n",
        JSONL_SCHEMA_NAME, JSONL_SCHEMA_VERSION, trace.kind_name(event.kind),
        event.sequence, run_id, event.producer, event.lane,
        event.correlation_kind, event.correlation, event.generation,
        event.tick, event.revision, transmute(u16)event.flags,
        event.payload.counts.first, event.payload.counts.second)
}

//   Write the cumulative typed snapshot to the configured destination.
//
// Parameters:
//   - session: Borrowed session containing output policy and retained events.
//
// Returns:
//   - true when output is unnecessary or every retained event was written.
//   - false for a missing file path or any open/write failure.
//
// Side effects:
//   - Writes complete lines to stdout, or creates and truncates the output file.
//
// Notes:
//   - Events are emitted in session retention order.
//   - Nil, disabled, and sink sessions intentionally perform no I/O and succeed.
//   - The caller owns recording export failure in run-level evidence policy.
write_session_jsonl_file :: proc(
    session: ^evidence_session.Session, run_id: string) -> bool {
    path := string(session.output_path[:session.output_path_count])
    if len(path) == 0 {
        return false
    }
    handle, open_error := os.open(path, {.Create, .Write, .Trunc})
    if open_error != nil {
        return false
    }
    defer os.close(handle)
    for event in session.events[:session.event_count] {
        line := jsonl_event(run_id, event)
        written := 0
        for written < len(line) {
            count, write_error := os.write(handle, transmute([]u8)line[written:])
            if write_error != nil || count <= 0 {
                return false
            }
            written += count
        }
    }
    return true
}

//   Write the cumulative typed snapshot to the configured destination.
//
// Parameters:
//   - session: Borrowed session containing output policy and retained events.
//
// Returns:
//   - true when output is unnecessary or every retained event was written.
//   - false for a missing file path or any open/write failure.
//
// Side effects:
//   - Writes complete lines to stdout, or creates and truncates the output file.
//
// Notes:
//   - Events are emitted in session retention order.
//   - Nil, disabled, sink, and non-JSON sessions perform no I/O and succeed.
//   - The caller owns recording export failure in run-level evidence policy.
write_session_jsonl :: proc(session: ^evidence_session.Session) -> bool {
    if session == nil || !session.enabled || session.output_mode == .Sink {
        return true
    }
    run_id := string(session.run_id[:session.run_id_count])
    switch session.output_mode {
    case .Stdout:
        for event in session.events[:session.event_count] {
            fmt.print(jsonl_event(run_id, event))
        }
        return true
    case .File:
        return write_session_jsonl_file(session, run_id)
    case .Disabled, .Binary_File, .Sink:
        return true
    }
    return false
}
