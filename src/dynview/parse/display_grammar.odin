package dynview_parse

// Retain one top-level technical-display environment spelling and policy.
Tex_Document_Display_Info :: struct {
    kind: Tex_Document_Display_Kind,
    opener: string,
    closer: string,
    numbered: bool,
}

// Retain source boundaries discovered while scanning one display row.
Tex_Document_Display_Row_Source :: struct {
    start: int,
    end: int,
    alignment: int,
    notag: int,
}

Tex_Display_Scan_Result :: struct {
    row: Tex_Document_Display_Row_Source,
    next: int,
    ok: bool,
}

Tex_Display_Control_Action :: enum u8 {
    None,
    Continue,
    Row_End,
    Invalid,
}

Tex_Display_Control_Result :: struct {
    action: Tex_Display_Control_Action,
    next: int,
}

// State mutated while accepting a top-level alignment marker.
Tex_Display_Alignment_State :: struct {
    kind: Tex_Document_Display_Kind,
    brace_depth: int,
    environment_depth: int,
    row: ^Tex_Document_Display_Row_Source,
}

// Mutable scanner state for one token in a display row.
Tex_Display_Scan_State :: struct {
    source: string,
    kind: Tex_Document_Display_Kind,
    brace_depth: ^int,
    environment_depth: ^int,
    row: ^Tex_Document_Display_Row_Source,
}

// Tex_Display_Inline describes one parsed display segment and its source range.
Tex_Display_Inline :: struct {
    source_start, source_end: int,
    program: int,
    text: string,
    color: Tex_Document_Color,
}

// Tex_Display_Commit_Input identifies one row segment to parse and publish.
Tex_Display_Commit_Input :: struct {
    block_index: int,
    row: Tex_Document_Display_Row_Source,
    start, end: int,
    color: Tex_Document_Color,
}

// Tex_Display_Finish_Input identifies one completed display environment.
Tex_Display_Finish_Input :: struct {
    block_index, row_start, source_start, body_end: int,
    info: Tex_Document_Display_Info,
}

// Inputs for parsing bounded rows within one appended display block.
Tex_Display_Rows_Input :: struct {
    parser: ^Tex_Document_Parser,
    block_index: int,
    body_start: int,
    body_end: int,
    info: Tex_Document_Display_Info,
    color: Tex_Document_Color,
}

// Return the technical display beginning at the parser cursor, if any.
tex_document_display_info :: proc(
    parser: ^Tex_Document_Parser) -> Tex_Document_Display_Info {

    infos := [?]Tex_Document_Display_Info{
        {
            kind = .Equation,
            opener = "\\begin{equation*}",
            closer = "\\end{equation*}",
            numbered = false,
        },
        {
            kind = .Equation,
            opener = "\\begin{equation}",
            closer = "\\end{equation}",
            numbered = true,
        },
        {
            kind = .Align,
            opener = "\\begin{align*}",
            closer = "\\end{align*}",
            numbered = false,
        },
        {
            kind = .Align,
            opener = "\\begin{align}",
            closer = "\\end{align}",
            numbered = true,
        },
        {
            kind = .Gather,
            opener = "\\begin{gather*}",
            closer = "\\end{gather*}",
            numbered = false,
        },
        {
            kind = .Gather,
            opener = "\\begin{gather}",
            closer = "\\end{gather}",
            numbered = true,
        },
        {
            kind = .Multline,
            opener = "\\begin{multline*}",
            closer = "\\end{multline*}",
            numbered = false,
        },
        {
            kind = .Multline,
            opener = "\\begin{multline}",
            closer = "\\end{multline}",
            numbered = true,
        },
    }
    for info in infos {
        if tex_document_starts(parser, info.opener) {
            return info
        }
    }
    return {}
}

// Report whether a command at one offset ends before another control word letter.
tex_display_command_at :: proc(source: string, offset: int, command: string) -> bool {
    if offset < 0 || len(command) > len(source)-offset ||
        source[offset:offset+len(command)] != command {
        return false
    }
    end := offset+len(command)
    return end >= len(source) || source[end] < 'A' || source[end] > 'Z' &&
        source[end] < 'a' || source[end] > 'z'
}

// Find the closing boundary of a nested begin/end environment command.
tex_display_environment_command_end :: proc(source: string, offset: int) -> int {
    open := tex_document_find(source, "{", offset)
    if open != offset+len("\\begin") && open != offset+len("\\end") {
        return offset
    }
    close := tex_document_find(source, "}", open+1)
    return close+1 if close >= 0 else offset
}

// Scan one top-level control command and update nested-environment row state.
tex_display_scan_control :: proc(
    source: string,
    offset: int,
    kind: Tex_Document_Display_Kind,
    environment_depth: ^int,
    row: ^Tex_Document_Display_Row_Source) -> Tex_Display_Control_Result {

    command_end := tex_display_environment_command_end(source, offset)
    if command_end > offset {
        if tex_display_command_at(source, offset, "\\begin") {
            environment_depth^ += 1
        } else if environment_depth^ > 0 {
            environment_depth^ -= 1
        } else {
            return {
                action = .Invalid,
                next = offset,
            }
        }
        return {
            action = .Continue,
            next = command_end,
        }
    }
    if environment_depth^ == 0 && offset <= len(source)-2 &&
        source[offset:offset+2] == "\\\\" {
        row^.end = offset
        return {
            action = .Row_End,
            next = offset+2,
        }
    }
    if environment_depth^ != 0 ||
        !tex_display_command_at(source, offset, "\\notag") {
        return {
            action = .None,
            next = offset,
        }
    }
    if kind != .Align || row^.notag >= 0 {
        return {
            action = .Invalid,
            next = offset,
        }
    }
    row^.notag = offset
    return {
        action = .Continue,
        next = offset+len("\\notag"),
    }
}

// Validate and record one top-level alignment marker.
tex_display_scan_alignment :: proc(
    state: Tex_Display_Alignment_State, offset: int) -> bool {
    if state.kind != .Align || state.row^.alignment >= 0 {
        return false
    }
    state.row^.alignment = offset
    return true
}

// Scan one display token and return its next offset or a row boundary.
tex_display_scan_step :: proc(
    state: Tex_Display_Scan_State, offset: int) -> Tex_Display_Control_Result {
    brace_handled, brace_valid := tex_display_scan_brace(
        state.source[offset], state.brace_depth)
    if brace_handled {
        if !brace_valid {
            return {
                action = .Invalid,
                next = offset,
            }
        }
        return {
            action = .Continue,
            next = offset + 1,
        }
    }
    if state.source[offset] == '\\' && state.brace_depth^ == 0 {
        control := tex_display_scan_control(
            state.source, offset, state.kind, state.environment_depth, state.row)
        if control.action != .None {
            return control
        }
    }
    if state.source[offset] == '&' && state.brace_depth^ == 0 &&
        state.environment_depth^ == 0 &&
        !tex_display_scan_alignment({
            kind = state.kind,
            brace_depth = state.brace_depth^,
            environment_depth = state.environment_depth^,
            row = state.row,
        }, offset) {
        return {
            action = .Invalid,
            next = offset,
        }
    }
    return {
        action = .Continue,
        next = offset + tex_utf8_sequence_width(state.source, offset),
    }
}

// Scan one row through a top-level separator while preserving nested math tables.
tex_display_scan_row :: proc(
    source: string,
    row_start, body_end: int,
    kind: Tex_Document_Display_Kind) -> Tex_Display_Scan_Result {

    result: Tex_Document_Display_Row_Source = {
        start = row_start,
        end = body_end,
        alignment = -1,
        notag = -1,
    }
    brace_depth := 0
    environment_depth := 0
    offset := row_start
    for offset < body_end {
        step := tex_display_scan_step({
            source = source,
            kind = kind,
            brace_depth = &brace_depth,
            environment_depth = &environment_depth,
            row = &result,
        }, offset)
        if step.action == .Invalid {
            return {
                row = result,
                next = offset,
                ok = false,
            }
        }
        if step.action == .Row_End {
            return {
                row = result,
                next = step.next,
                ok = true,
            }
        }
        offset = step.next
    }
    return {
        row = result,
        next = body_end,
        ok = brace_depth == 0 && environment_depth == 0,
    }
}

// Update nested brace depth and report whether one byte was consumed.
tex_display_scan_brace :: proc(value: u8, depth: ^int) -> (bool, bool) {
    if value == '{' {
        depth^ += 1
        return true, true
    }
    if value != '}' {
        return false, true
    }
    if depth^ == 0 {
        return true, false
    }
    depth^ -= 1
    return true, true
}

// Return a trimmed row segment, excluding a trailing numbering suppression command.
tex_display_row_segment :: proc(
    source: string,
    row: Tex_Document_Display_Row_Source,
    start, end: int) -> (string, bool) {

    segment_end := end
    if row.notag >= start && row.notag < end {
        segment_end = row.notag
        if len(tex_document_trim(source[row.notag+len("\\notag"):end])) != 0 {
            return "", false
        }
    }
    text := tex_document_trim(source[start:segment_end])
    return text, len(text) > 0
}

// Parse and append one existing native math program for a display row segment.
tex_display_parse_program :: proc(
    parser: ^Tex_Document_Parser,
    source: string) -> (int, Tex_Parse_Status) {

    return tex_parse_math_fragment(source, .Display, parser.output, parser.limits)
}

// Append one display math inline retaining the segment's source and copy geometry.
tex_display_append_inline :: proc(
    parser: ^Tex_Document_Parser,
    block_index: int,
    segment: Tex_Display_Inline) -> Tex_Parse_Status {

    span, ok := tex_semantic_append_text(parser.output, segment.text)
    if !ok {
        return .Work_Limit
    }
    if !tex_semantic_append_document_inline(parser.output, block_index, {
        kind = .Math,
        source = {
            offset = segment.source_start,
            length = segment.source_end - segment.source_start,
        },
        text = span,
        color = segment.color,
        root_style = .Display,
        math_program = segment.program,
    }) {
        return .Work_Limit
    }
    return .Ok
}

// Parse one nonempty display segment and append its semantic inline.
tex_display_commit_segment :: proc(
    parser: ^Tex_Document_Parser,
    input: Tex_Display_Commit_Input) -> (int, Tex_Parse_Status) {

    text, ok := tex_display_row_segment(
        parser.source, input.row, input.start, input.end)
    if !ok {
        return -1, .Unexpected_Token
    }
    program, status := tex_display_parse_program(parser, text)
    if status != .Ok {
        return -1, status
    }
    status = tex_display_append_inline(parser, input.block_index, {
        source_start = input.start,
        source_end = input.end,
        program = program,
        text = text,
        color = input.color,
    })
    return program, status
}

// Parse, publish, and retain one bounded row in a technical display block.
tex_display_commit_row :: proc(
    parser: ^Tex_Document_Parser,
    block_index: int,
    row: Tex_Document_Display_Row_Source,
    kind: Tex_Document_Display_Kind,
    color: Tex_Document_Color) -> Tex_Parse_Status {

    if kind == .Align && row.alignment < 0 {
        return .Unexpected_Token
    }
    split := row.alignment if row.alignment >= 0 else row.end
    primary, status := tex_display_commit_segment(parser, {
        block_index = block_index,
        row = row,
        start = row.start,
        end = split,
        color = color,
    })
    if status != .Ok {
        return status
    }
    secondary := -1
    if row.alignment >= 0 {
        secondary, status = tex_display_commit_segment(parser, {
            block_index = block_index,
            row = row,
            start = row.alignment+1,
            end = row.end,
            color = color,
        })
        if status != .Ok {
            return status
        }
    }
    row_index := tex_semantic_append_document_display_row(parser.output, {
        source = {
            offset = row.start,
            length = row.end - row.start,
        },
        primary_program = primary,
        secondary_program = secondary,
        alignment = .Center,
        suppress_number = row.notag >= 0,
    })
    return .Ok if row_index >= 0 else .Work_Limit
}

// Finalize display row count, multline alignment, and parser advancement.
tex_display_finish_environment :: proc(
    parser: ^Tex_Document_Parser,
    input: Tex_Display_Finish_Input) -> Tex_Parse_Status {

    block := &parser.output.document_blocks[input.block_index]
    block.display_row_count = parser.output.document_display_row_count-input.row_start
    block.source = {
        offset = input.source_start,
        length = input.body_end+len(input.info.closer)-input.source_start,
    }
    if block.display_row_count == 0 ||
       input.info.kind == .Equation && block.display_row_count != 1 {
        return .Unexpected_Token
    }
    if input.info.kind == .Multline {
        rows := parser.output.document_display_rows[
            input.row_start:input.row_start+block.display_row_count]
        rows[0].alignment = .Left
        rows[len(rows)-1].alignment = .Right
        if len(rows) == 1 {
            rows[0].alignment = .Center
        }
    }
    parser.offset = input.body_end+len(input.info.closer)
    return .Ok
}

// Parse rows between display delimiters into the newly appended semantic block.
tex_document_parse_display_rows :: proc(
    input: Tex_Display_Rows_Input) -> Tex_Parse_Status {
    next := input.body_start
    for next < input.body_end {
        scanned := tex_display_scan_row(
            input.parser.source, next, input.body_end, input.info.kind)
        if !scanned.ok {
            return .Unexpected_Token
        }
        status := tex_display_commit_row(
            input.parser, input.block_index, scanned.row,
            input.info.kind, input.color)
        if status != .Ok {
            return status
        }
        next = scanned.next
    }
    return .Ok
}

// Parse all rows in one top-level technical display environment.
tex_document_parse_display_environment :: proc(
    parser: ^Tex_Document_Parser,
    info: Tex_Document_Display_Info,
    color: Tex_Document_Color) -> Tex_Parse_Status {

    source_start := parser.offset
    body_start := source_start+len(info.opener)
    body_end := tex_document_find(parser.source, info.closer, body_start)
    if body_end < 0 {
        return .Unexpected_Token
    }
    tex_document_close_paragraph(parser)
    row_start := parser.output.document_display_row_count
    block_index := tex_semantic_append_document_block(parser.output, {
        kind = .Display,
        inline_start = parser.output.document_inline_count,
        source = {
            offset = source_start,
            length = body_end + len(info.closer) - source_start,
        },
        format = tex_document_block_format(parser, .Center),
        display_kind = info.kind,
        display_row_start = row_start,
        display_numbered = info.numbered,
    })
    if block_index < 0 {
        return .Work_Limit
    }
    status := tex_document_parse_display_rows(Tex_Display_Rows_Input{
        parser = parser,
        block_index = block_index,
        body_start = body_start,
        body_end = body_end,
        info = info,
        color = color,
    })
    if status != .Ok {
        return status
    }
    return tex_display_finish_environment(parser, {
        block_index = block_index,
        row_start = row_start,
        source_start = source_start,
        body_end = body_end,
        info = info,
    })
}
