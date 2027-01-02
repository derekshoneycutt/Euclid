package accessibility

import "core:testing"

// Verify Unicode offsets and bounded edits reject invalid UTF-8 without partial copies.
@(test)
portable_text_unicode_ranges_and_bounded_payloads :: proc(t: ^testing.T) {
    text := "Aé🦉e\u0301"
    first, valid := control_text_offset(text, 2)
    testing.expect(t, valid)
    testing.expect_value(t, first, len("Aé"))
    character, found := control_text_character(text, first)
    testing.expect(t, found)
    testing.expect_value(t, character, 2)
    value, range_valid := control_text_range(text, 1, 4)
    testing.expect(t, range_valid)
    testing.expect_value(t, value, "é🦉e")
    _, range_valid = control_text_range(text, 4, 2)
    testing.expect(t, !range_valid)
    _, range_valid = control_text_range(text, 0, 6)
    testing.expect(t, !range_valid)
    _, found = control_text_character(text, 2)
    testing.expect(t, !found)
    empty, empty_valid := control_text_range("", 0, 0)
    testing.expect(t, empty_valid && empty == "")
    testing.expect(t, control_text_edit_valid("é🦉"))
    testing.expect(t, !control_text_edit_valid("a\nb"))
    testing.expect(t, !control_text_edit_valid("a\x00b"))
    invalid: [2]u8 = {0xc3, 0x28}
    testing.expect(t, !control_text_edit_valid(string(invalid[:])))
    oversized: [ACTION_PAYLOAD_CAPACITY + 1]u8
    testing.expect(t, !control_text_edit_valid(string(oversized[:])))
}
