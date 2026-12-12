package main

import protocol "../../src/debug_mcp/protocol"
import trace "../../src/evidence/trace"
import live_events "../../src/debug_mcp/live_events"

// Readable tools/list result. Whitespace outside strings is removed on output and
// each @NAME@ outside a string expands to a JSON string array from the shared
// vocabulary, so advertised values cannot drift from argument validation.
TOOLS_LIST_SCHEMA :: `{"tools": [
{"name": "get_state",
 "description": "Read bounded display and runtime state as [section] lines of name=value fields. Without sections, returns the summary. structuredContent.cursor is the current live-event cursor.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "sections": {"type": "array", "items": {"type": "string", "enum": @SECTIONS@},
        "description": "Sections to include, in output order of the schema enum."}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "list_animations",
 "description": "List animation catalogue rows as PARENT/NAME id=STABLE_ID selected=BOOL. Use either value with select_animation.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "query": {"type": "string", "maxLength": 256, "description": "Case-insensitive substring of the leaf name."},
    "offset": {"type": "integer", "minimum": 0},
    "limit": {"type": "integer", "minimum": 1, "maximum": 128, "default": 128}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "read_events",
 "description": "Read retained live semantic events (2048-event window) oldest first. Frame, shape-cache and Dynview-compile events are summarized as counters, not retained. Pass the returned structuredContent.cursor as cursor to read the next page; missed counts events evicted before the cursor.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "cursor": {"type": "object", "additionalProperties": false, "properties": {
        "instance_id": {"type": "integer", "minimum": 0},
        "sequence": {"type": "integer", "minimum": 0}},
        "description": "Resume point from a previous reply; omit to read from the oldest retained event."},
    "limit": {"type": "integer", "minimum": 1, "maximum": 128, "default": 128},
    "lanes": {"type": "array", "items": {"type": "string", "enum": @LANES@}},
    "kinds": {"type": "array", "maxItems": 128, "items": {"type": "string", "enum": @EVENT_KINDS@}}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "read_diagnostics",
 "description": "Read retained warning-and-above diagnostic log records with sequence greater than since_sequence. Pass the returned next_sequence as since_sequence to continue.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "since_sequence": {"type": "integer", "minimum": 0},
    "limit": {"type": "integer", "minimum": 1, "maximum": 64, "default": 64},
    "min_level": {"type": "string", "enum": @LEVELS@, "default": "warn"}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "wait_event",
 "description": "Wait for a live event. With a correlation and no after_cursor, scanning starts where the most recent successful mutating call was admitted; for an older mutation pass its returned cursor as after_cursor. Without a correlation, only events after the wait is armed match. status is matched, timed_out or evidence_gap; a match returns the cursor just after the event.",
 "inputSchema": {"type": "object", "additionalProperties": false, "required": ["event"], "properties": {
    "event": {"type": "string", "enum": @WAIT_EVENTS@},
    "correlation": {"type": "object", "additionalProperties": false, "properties": {
        "kind": {"type": "string", "enum": @CORRELATION_KINDS@},
        "id": {"type": "integer", "minimum": 0},
        "generation": {"type": "integer", "minimum": 0}},
        "description": "The correlation object returned by a mutating tool. Alternative to the flat fields; zero or omitted members match any value."},
    "correlation_kind": {"type": "string", "enum": @CORRELATION_KINDS@},
    "correlation_id": {"type": "integer", "minimum": 0, "description": "Zero or omitted matches any id."},
    "generation": {"type": "integer", "minimum": 0, "description": "Zero or omitted matches any generation."},
    "after_cursor": {"type": "object", "additionalProperties": false, "properties": {
        "instance_id": {"type": "integer", "minimum": 0},
        "sequence": {"type": "integer", "minimum": 0}},
        "description": "Match only events at or after this cursor, for example a mutating tool's returned cursor."},
    "timeout_ms": {"type": "integer", "minimum": 1, "maximum": 60000, "default": 5000}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "wait_state",
 "description": "Wait until a display state predicate holds; returns status matched or timed_out.",
 "inputSchema": {"type": "object", "additionalProperties": false, "required": ["state"], "properties": {
    "state": {"type": "string", "enum": @WAIT_STATES@},
    "timeout_ms": {"type": "integer", "minimum": 1, "maximum": 60000, "default": 5000}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "select_animation",
 "description": "Select one animation by exactly one of name or stable_id. An ambiguous leaf name is rejected with candidates. Returns an animation correlation for wait_event animation_selected.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "name": {"type": "string", "maxLength": 256, "description": "PARENT/NAME, or a leaf name that is unique."},
    "stable_id": {"type": "string", "description": "Hyphenated UUID from list_animations."}}},
 "annotations": {"readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false}},
{"name": "control_playback",
 "description": "Control playback. Simulation actions pause or resume fixed-step simulation. Construction actions set construction playback and are no-ops when already in that state. show_completed requires paused, incomplete construction.",
 "inputSchema": {"type": "object", "additionalProperties": false, "required": ["action"], "properties": {
    "action": {"type": "string", "enum": @PLAYBACK@}}},
 "annotations": {"readOnlyHint": false, "destructiveHint": true, "idempotentHint": false, "openWorldHint": false}},
{"name": "set_viewport",
 "description": "Apply all provided viewport fields together at the next frame; if any field is rejected, none apply. Omitted splitter axes keep their current value. inspection_view requires a paused, completed figure.",
 "inputSchema": {"type": "object", "additionalProperties": false, "minProperties": 1, "properties": {
    "inspection_view": {"type": "string", "enum": @VIEWS@},
    "view_scroll_y": {"type": "number", "minimum": 0, "description": "Presentation scroll in logical pixels; clamped to content."},
    "vertical_split_x": {"type": "number", "minimum": 0, "description": "Logical pixels; clamped to pane minimums."},
    "horizontal_split_y": {"type": "number", "minimum": 0, "description": "Logical pixels; clamped to pane minimums."}}},
 "annotations": {"readOnlyHint": false, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}},
{"name": "set_view_content",
 "description": "Publish presentation source through the Julia owner. Returns a unique text correlation for wait_event presentation_semantic_published (LaTeX only) or dynview_published.",
 "inputSchema": {"type": "object", "additionalProperties": false, "required": ["mime", "source"], "properties": {
    "mime": {"type": "string", "enum": @MIMES@},
    "source": {"type": "string", "minLength": 1, "maxLength": 768}}},
 "annotations": {"readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false}},
{"name": "search_library",
 "description": "Apply a Library search action. search requires query; apply_suggestion accepts the current suggestion; clear empties the query.",
 "inputSchema": {"type": "object", "additionalProperties": false, "required": ["action"], "properties": {
    "action": {"type": "string", "enum": @SEARCH@},
    "query": {"type": "string", "minLength": 1, "maxLength": 256}}},
 "annotations": {"readOnlyHint": false, "destructiveHint": false, "idempotentHint": false, "openWorldHint": false}},
{"name": "capture_screenshot",
 "description": "Capture the next presented frame as PNG. window is the full window; world is the animation board only.",
 "inputSchema": {"type": "object", "additionalProperties": false, "properties": {
    "target": {"type": "string", "enum": @TARGETS@, "default": "window"},
    "max_dimension": {"type": "integer", "minimum": 64, "maximum": 4096, "description": "Downscale so the longer side fits; omit for full size."}}},
 "annotations": {"readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false}}
]}`

// Append the compact tools/list result, expanding vocabulary placeholders.
append_tools_list :: proc(workspace: ^Adapter_Workspace, written: ^int) -> bool {
    schema := TOOLS_LIST_SCHEMA
    in_string := false
    escaped := false
    index := 0
    for index < len(schema) {
        byte := schema[index]
        index += 1
        if in_string {
            in_string = escaped || byte != '"'
            escaped = !escaped && byte == '\\'
        } else if byte == '@' {
            end := index
            for end < len(schema) && schema[end] != '@' {
                end += 1
            }
            if end >= len(schema) ||
                !append_vocabulary(workspace, written, schema[index:end]) {
                return false
            }
            index = end + 1
            continue
        } else if byte == ' ' || byte == '\n' || byte == '\r' || byte == '\t' {
            continue
        } else {
            in_string = byte == '"'
        }
        bytes: [1]u8 = {byte}
        if !append_response_bytes(workspace, written, bytes[:]) {
            return false
        }
    }
    return true
}

// Append one named vocabulary as a JSON string array.
append_vocabulary :: proc(
    workspace: ^Adapter_Workspace, written: ^int, name: string) -> bool {
    switch name {
    case "SECTIONS":
        return append_names(workspace, written, protocol.STATE_SECTION_NAMES)
    case "LEVELS":
        return append_names(workspace, written, protocol.DIAGNOSTIC_LEVEL_NAMES)
    case "WAIT_EVENTS":
        return append_names(workspace, written, protocol.WAIT_EVENT_NAMES)
    case "WAIT_STATES":
        return append_names(workspace, written, protocol.WAIT_STATE_NAMES)
    case "PLAYBACK":
        return append_names(workspace, written, protocol.PLAYBACK_ACTION_NAMES)
    case "VIEWS":
        return append_names(workspace, written, protocol.INSPECTION_VIEW_NAMES)
    case "MIMES":
        return append_names(workspace, written, protocol.VIEW_CONTENT_MIME_NAMES)
    case "SEARCH":
        return append_names(workspace, written, protocol.SEARCH_ACTION_NAMES)
    case "TARGETS":
        return append_names(workspace, written, protocol.CAPTURE_TARGET_NAMES)
    case "LANES":
        return append_lane_names(workspace, written)
    case "EVENT_KINDS":
        return append_event_kind_names(workspace, written)
    case "CORRELATION_KINDS":
        return append_correlation_kind_names(workspace, written)
    }
    return false
}

// Append fixed names as one JSON string array.
append_names :: proc(
    workspace: ^Adapter_Workspace, written: ^int, names: [$N]string) -> bool {
    count := 0
    if !append_response_text(workspace, written, "[") {
        return false
    }
    for name in names {
        if !append_name_item(workspace, written, name, &count) {
            return false
        }
    }
    return append_response_text(workspace, written, "]")
}

// Append every selectable lane name.
append_lane_names :: proc(workspace: ^Adapter_Workspace, written: ^int) -> bool {
    count := 0
    if !append_response_text(workspace, written, "[") {
        return false
    }
    for spelling, lane in trace.LANE_NAMES {
        if lane == .Unknown {
            continue
        }
        if !append_name_item(workspace, written, spelling, &count) {
            return false
        }
    }
    return append_response_text(workspace, written, "]")
}

// Append every named event kind except unknown.
append_event_kind_names :: proc(workspace: ^Adapter_Workspace, written: ^int) -> bool {
    count := 0
    if !append_response_text(workspace, written, "[") {
        return false
    }
    names := trace.EVENT_KIND_NAMES
    for spelling, kind in names {
        if kind == .Unknown || len(spelling) == 0 ||
            !live_events.kind_is_retained(kind) {
            continue
        }
        if !append_name_item(workspace, written, spelling, &count) {
            return false
        }
    }
    return append_response_text(workspace, written, "]")
}

// Append every selectable correlation kind name.
append_correlation_kind_names :: proc(
    workspace: ^Adapter_Workspace, written: ^int) -> bool {
    count := 0
    if !append_response_text(workspace, written, "[") {
        return false
    }
    for spelling, kind in trace.CORRELATION_KIND_NAMES {
        if kind == .None {
            continue
        }
        if !append_name_item(workspace, written, spelling, &count) {
            return false
        }
    }
    return append_response_text(workspace, written, "]")
}

// Append one comma-separated JSON string element.
append_name_item :: proc(
    workspace: ^Adapter_Workspace, written: ^int, name: string, count: ^int) -> bool {
    if count^ > 0 && !append_response_text(workspace, written, ",") {
        return false
    }
    count^ += 1
    return format_append_reply_text(workspace, written, transmute([]u8)name)
}
