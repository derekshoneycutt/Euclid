package diagnostics

import "core:log"
import "core:os"
import "core:sync"
import "core:unicode/utf8"
import runtime "base:runtime"

// Diagnostic levels are ordered from verbose investigation details to process-ending
// failures. Domain events and trace-hot-path evidence must not be projected here.
Diagnostic_Level :: log.Level

DIAGNOSTIC_RING_CAPACITY :: 128
DIAGNOSTIC_TEXT_CAPACITY :: 256
DIAGNOSTIC_FILE_CAPACITY :: 96

Diagnostic_Record :: struct {
    sequence: u64,
    level: log.Level,
    thread_id: int,
    line: int,
    file: [DIAGNOSTIC_FILE_CAPACITY]u8,
    file_length: int,
    message: [DIAGNOSTIC_TEXT_CAPACITY]u8,
    message_length: int,
}

Diagnostic_Ring :: struct {
    records: [DIAGNOSTIC_RING_CAPACITY]Diagnostic_Record,
    count: int,
    write_index: int,
    next_sequence: u64,
}

Diagnostic_Copy_Result :: struct {
    count: int,
    next_sequence: u64,
    dropped_count: u64,
}

// Application-owned state shared by every thread context using the configured logger.
Logging_State :: struct {
    mutex: sync.Mutex,
    file: ^os.File,
    logger: log.Logger,
    enabled: bool,
    ring: Diagnostic_Ring,
}

//   Serialize one formatted core logger record into the lifecycle-owned file.
//
// Notes:
//   - Formatting has already used the caller's temporary allocator before this procedure.
//   - Do not call this sink from allocator implementations or semantic trace emission.
//
// Side effects:
//   - Locks the shared sink and writes one complete record when logging remains enabled.
synchronized_file_logger_proc :: proc(
    data: rawptr, level: log.Level, text: string, options: log.Options,
    location := #caller_location) {
    state := (^Logging_State)(data)
    sync.mutex_lock(&state^.mutex)
    defer sync.mutex_unlock(&state^.mutex)
    diagnostics_record_append(state, level, text, location)
    if !state^.enabled || state^.file == nil {
        return
    }
    file_data: log.File_Console_Logger_Data = {
        file_handle = state^.file,
        ident = "euclid",
    }
    log.file_logger_proc(rawptr(&file_data), level, text, options, location)
}

// Append one warning-or-higher record to the fixed in-memory ring.
diagnostics_record_append :: proc(
    state: ^Logging_State, level: log.Level, text: string,
    location: runtime.Source_Code_Location) {
    if level < .Warning {
        return
    }
    ring := &state.ring
    sequence := ring.next_sequence + 1
    ring.next_sequence = sequence
    record := &ring.records[ring.write_index]
    record.sequence = sequence
    record.level = level
    record.thread_id = sync.current_thread_id()
    record.line = int(location.line)
    record.file_length = diagnostics_copy_utf8(record.file[:], location.file_path)
    record.message_length = diagnostics_copy_utf8(record.message[:], text)
    ring.write_index = (ring.write_index + 1) % DIAGNOSTIC_RING_CAPACITY
    if ring.count < DIAGNOSTIC_RING_CAPACITY {
        ring.count += 1
    }
}

// Copy valid UTF-8 text into one fixed destination with clean truncation.
diagnostics_copy_utf8 :: proc(destination: []u8, source: string) -> int {
    written := 0
    offset := 0
    for offset < len(source) && written < len(destination) {
        rune_value, width := utf8.decode_rune_in_string(source[offset:])
        if width <= 0 {
            break
        }
        if rune_value == utf8.RUNE_ERROR && width == 1 {
            if written + 1 > len(destination) {
                break
            }
            destination[written] = '?'
            written += 1
        } else {
            encoded, encoded_length := utf8.encode_rune(rune_value)
            if written + encoded_length > len(destination) {
                break
            }
            for index in 0..<encoded_length {
                destination[written + index] = encoded[index]
            }
            written += encoded_length
        }
        offset += width
    }
    return written
}

//   Open one synchronized diagnostic file sink for explicit context installation.
//
// Returns:
//   - True after the path is opened and the logger is ready; false with no live sink.
//
// Side effects:
//   - Creates or truncates the requested file. The lifecycle owner installs `state.logger`.
logging_start :: proc(
    state: ^Logging_State, path: string,
    lowest_level := Diagnostic_Level.Debug) -> bool {
    if state == nil || state^.enabled || len(path) == 0 {
        return false
    }
    file, open_error := os.create(path)
    if open_error != nil {
        return false
    }
    state^.file = file
    state^.logger = log.Logger{
        procedure = synchronized_file_logger_proc,
        data = rawptr(state),
        lowest_level = lowest_level,
        options = log.Default_File_Logger_Opts + {.Thread_Id},
    }
    state^.enabled = true
    return true
}

// Enable warning-and-higher ring capture without opening a file sink.
logging_enable_ring_only :: proc(
    state: ^Logging_State,
    lowest_level: Diagnostic_Level = .Debug) -> bool {
    if state == nil || state.enabled {
        return false
    }
    state.file = nil
    state.logger = {
        procedure = synchronized_file_logger_proc,
        data = rawptr(state),
        lowest_level = lowest_level,
        options = log.Default_File_Logger_Opts + {.Thread_Id},
    }
    state.enabled = true
    return true
}

// Copy warning-or-higher retained records newer than one cursor.
diagnostics_copy_since :: proc(
    state: ^Logging_State,
    since_sequence: u64,
    min_level: log.Level,
    destination: []Diagnostic_Record) -> Diagnostic_Copy_Result {
    if state == nil {
        return {}
    }
    sync.mutex_lock(&state.mutex)
    defer sync.mutex_unlock(&state.mutex)
    ring := &state.ring
    return {
        count = diagnostics_copy_records(ring, since_sequence, min_level, destination),
        next_sequence = ring.next_sequence,
        dropped_count = diagnostics_dropped_count(ring, since_sequence),
    }
}

// Return the fixed-ring records missed before one cursor sequence.
diagnostics_dropped_count :: proc(
    ring: ^Diagnostic_Ring, since_sequence: u64) -> u64 {
    if ring.count == 0 {
        return 0
    }
    oldest_sequence := ring.next_sequence - u64(ring.count) + 1
    if since_sequence >= oldest_sequence {
        return 0
    }
    return oldest_sequence - since_sequence
}

// Copy filtered retained records into caller-provided storage.
diagnostics_copy_records :: proc(
    ring: ^Diagnostic_Ring,
    since_sequence: u64,
    min_level: log.Level,
    destination: []Diagnostic_Record) -> int {
    oldest_index := 0
    if ring.count == DIAGNOSTIC_RING_CAPACITY {
        oldest_index = ring.write_index
    }
    copied := 0
    for offset in 0..<ring.count {
        index := (oldest_index + offset) % DIAGNOSTIC_RING_CAPACITY
        record := ring.records[index]
        if record.sequence <= since_sequence || record.level < min_level {
            continue
        }
        if copied >= len(destination) {
            break
        }
        destination[copied] = record
        copied += 1
    }
    return copied
}

//   Disable logging and close its file after every context has detached from the sink.
//
// Side effects:
//   - Closes the owned file. The lifecycle owner must first install a different logger.
logging_stop :: proc(state: ^Logging_State) {
    if state == nil || !state^.enabled {
        return
    }
    sync.mutex_lock(&state^.mutex)
    state^.enabled = false
    file := state^.file
    state^.file = nil
    sync.mutex_unlock(&state^.mutex)
    if file != nil {
        os.close(file)
    }
}
