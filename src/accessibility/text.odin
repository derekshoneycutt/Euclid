package accessibility

import "core:unicode/utf8"

// control_text_offset converts a Unicode character offset to a validated UTF-8 byte offset.
control_text_offset :: proc(text: string, offset: int) -> (int, bool) {
    if offset < 0 || !utf8.valid_string(text) {
        return 0, false
    }
    position := 0
    for character := 0; character < offset; character += 1 {
        if position == len(text) {
            return 0, false
        }
        _, width := utf8.decode_rune(text[position:])
        if width <= 0 {
            return 0, false
        }
        position += width
    }
    return position, true
}

// control_text_character converts a UTF-8 boundary to its Unicode character offset.
control_text_character :: proc(text: string, offset: int) -> (int, bool) {
    if !control_text_boundary(text, offset) {
        return 0, false
    }
    return utf8.rune_count(text[:offset]), true
}

// control_text_range validates an ordered Unicode range and borrows its exact UTF-8.
control_text_range :: proc(text: string, first, last: int) -> (string, bool) {
    if last < first {
        return "", false
    }
    start, valid_start := control_text_offset(text, first)
    finish, valid_finish := control_text_offset(text, last)
    if !valid_start || !valid_finish {
        return "", false
    }
    return text[start:finish], true
}

// control_text_payload_valid checks bounded UTF-8 and excludes embedded native NUL.
control_text_payload_valid :: proc(text: string) -> bool {
    if len(text) > ACTION_PAYLOAD_CAPACITY || !utf8.valid_string(text) {
        return false
    }
    for byte in transmute([]u8)text {
        if byte == 0 {
            return false
        }
    }
    return true
}

// control_text_edit_valid adds the single-line Search edit policy to portable validation.
control_text_edit_valid :: proc(text: string) -> bool {
    if !control_text_payload_valid(text) {
        return false
    }
    for byte in transmute([]u8)text {
        if byte == '\r' || byte == '\n' {
            return false
        }
    }
    return true
}
