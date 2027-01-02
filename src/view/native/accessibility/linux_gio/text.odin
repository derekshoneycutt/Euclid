#+build linux
package linux_gio

import "core:c"
import "core:unicode/utf8"
import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// provider_text_int copies one signed method argument without retaining its variant.
provider_text_int :: proc(parameters: ^glib.Variant, index: int) -> int {
    child := glib.g_variant_get_child_value(parameters, uintptr(index))
    defer glib.g_variant_unref(child)
    return int(glib.g_variant_get_int32(child))
}

// provider_text_uint copies one unsigned method argument without retaining its variant.
provider_text_uint :: proc(parameters: ^glib.Variant, index: int) -> u32 {
    child := glib.g_variant_get_child_value(parameters, uintptr(index))
    defer glib.g_variant_unref(child)
    return glib.g_variant_get_uint32(child)
}

// provider_text_string borrows native method input only for the current callback.
provider_text_string :: proc(parameters: ^glib.Variant, index: int) -> string {
    child := glib.g_variant_get_child_value(parameters, uintptr(index))
    defer glib.g_variant_unref(child)
    length: uintptr
    value := glib.g_variant_get_string(child, &length)
    return string(value) if length == 0 else string(value)[:int(length)]
}

// provider_text_value borrows publication text for a currently leased Search object.
provider_text_value :: proc(call: ^Provider_Call) -> string {
    if call^.publication == nil || call^.node == nil {
        return ""
    }
    return portable.control_publication_text(
        call^.publication, call^.node^.value_offset, call^.node^.value_length)
}

// provider_text_integer replies with a single AT-SPI signed scalar.
provider_text_integer :: proc(call: ^Provider_Call, value: int) {
    provider_reply(call, variant_tuple(([]^glib.Variant{
        glib.g_variant_new_int32(c.int(value)),
    })[:]))
}

// provider_text_boolean replies with one AT-SPI boolean.
provider_text_boolean :: proc(call: ^Provider_Call, value: bool) {
    provider_reply(call, variant_tuple(([]^glib.Variant{
        glib.g_variant_new_boolean(1 if value else 0),
    })[:]))
}

// provider_text dispatches bounded text reads and owner-routed selection changes.
provider_text :: proc(worker: ^Worker, call: ^Provider_Call) {
    if call^.node == nil || call^.node^.role != .Search_Input &&
       call^.node^.role != .Multiline_Input ||
       !call^.node^.text_present {
        provider_error(call, "Unsupported Text target")
        return
    }
    provider_text_dispatch(worker, call)
}

// provider_text_dispatch routes one validated method through a single flat switch.
provider_text_dispatch :: proc(worker: ^Worker, call: ^Provider_Call) {
    switch string(call^.method) {
    case "GetCharacterCount":
        provider_text_integer(call, call^.node^.character_count)
    case "GetText":
        provider_text_get(call)
    case "GetCaretOffset":
        provider_text_integer(call, call^.node^.cursor_character)
    case "GetNSelections":
        provider_text_selection_count(call)
    case "GetSelection":
        provider_text_selection(call)
    case "SetCaretOffset", "SetSelection", "AddSelection", "RemoveSelection":
        provider_text_set_selection(worker, call)
    case "GetDefaultAttributes", "GetAttributeRun", "GetAttributes", "GetAttributeValue":
        provider_text_attributes(call)
    case "GetCharacterAtOffset":
        provider_text_character(call)
    case "GetCharacterExtents", "GetRangeExtents", "GetOffsetAtPoint":
        provider_text_geometry(worker, call)
    case "GetTextAtOffset", "GetTextBeforeOffset", "GetTextAfterOffset",
         "GetStringAtOffset":
        provider_text_run(call)
    case "ScrollSubstringTo":
        provider_text_boolean(call, true)
    case:
        provider_error(call, "Unsupported Text method")
    }
}

// provider_text_selection_count reports the one supported Search selection.
provider_text_selection_count :: proc(call: ^Provider_Call) {
    count := 0
    if call^.node^.anchor_character != call^.node^.cursor_character {
        count = 1
    }
    provider_text_integer(call, count)
}

// provider_text_get returns only a complete validated Unicode range, including empty text.
provider_text_get :: proc(call: ^Provider_Call) {
    first := provider_text_int(call^.parameters, 0)
    last := provider_text_int(call^.parameters, 1)
    if last == -1 {
        last = call^.node^.character_count
    }
    text, valid := portable.control_text_range(provider_text_value(call), first, last)
    if !valid {
        provider_error(call, "Invalid text range")
        return
    }
    provider_reply(call, variant_tuple(([]^glib.Variant{provider_string(text)})[:]))
}

// provider_text_selection returns one current selection, without inventing extra ones.
provider_text_selection :: proc(call: ^Provider_Call) {
    index := provider_text_int(call^.parameters, 0)
    if index != 0 || call^.node^.anchor_character == call^.node^.cursor_character {
        provider_error(call, "Invalid text selection")
        return
    }
    values := [?]^glib.Variant{
        glib.g_variant_new_int32(c.int(min(call^.node^.anchor_character,
            call^.node^.cursor_character))),
        glib.g_variant_new_int32(c.int(max(call^.node^.anchor_character,
            call^.node^.cursor_character))),
    }
    provider_reply(call, variant_tuple(values[:]))
}

// provider_text_set_selection submits an exact selection range to the display owner.
provider_text_set_selection :: proc(worker: ^Worker, call: ^Provider_Call) {
    method := string(call^.method)
    anchor, focus := 0, 0
    if method == "SetCaretOffset" || method == "RemoveSelection" {
        if method == "RemoveSelection" && provider_text_int(call^.parameters, 0) != 0 {
            provider_error(call, "Invalid text selection")
            return
        }
        anchor = provider_text_int(call^.parameters, 0) if method == "SetCaretOffset" else
            call^.node^.cursor_character
        focus = anchor
    } else {
        index := 0
        if method == "SetSelection" {
            if provider_text_int(call^.parameters, 0) != 0 {
                provider_error(call, "Invalid text selection")
                return
            }
            index = 1
        }
        anchor = provider_text_int(call^.parameters, index)
        focus = provider_text_int(call^.parameters, index + 1)
    }
    if !provider_text_offsets(call, anchor, focus) {
        provider_error(call, "Invalid text range")
        return
    }
    provider_submit_data(worker, .Set_Text_Selection, call, {
        anchor = anchor,
        focus = focus,
    })
}

// provider_text_offsets validates Unicode offsets against the current publication.
provider_text_offsets :: proc(call: ^Provider_Call, first, last: int) -> bool {
    if call^.node == nil || first < 0 || last < 0 ||
       first > call^.node^.character_count || last > call^.node^.character_count {
        return false
    }
    _, valid := portable.control_text_range(provider_text_value(call),
        min(first, last), max(first, last))
    return valid
}

// provider_text_character returns the Unicode scalar value at one valid character.
provider_text_character :: proc(call: ^Provider_Call) {
    offset := provider_text_int(call^.parameters, 0)
    text := provider_text_value(call)
    if offset < 0 || offset >= call^.node^.character_count {
        provider_error(call, "Invalid text offset")
        return
    }
    byte, valid := portable.control_text_offset(text, offset)
    if !valid {
        provider_error(call, "Invalid text offset")
        return
    }
    value, _ := utf8.decode_rune(text[byte:])
    provider_text_integer(call, int(value))
}

// provider_text_attributes returns safe empty dictionaries and complete attribute runs.
provider_text_attributes :: proc(call: ^Provider_Call) {
    method := string(call^.method)
    if method == "GetAttributeValue" {
        provider_reply(call, variant_tuple(([]^glib.Variant{provider_string("")})[:]))
        return
    }
    if method == "GetAttributeRun" || method == "GetAttributes" {
        if provider_text_int(call^.parameters, 0) < 0 ||
           provider_text_int(call^.parameters, 0) > call^.node^.character_count {
            provider_error(call, "Invalid text offset")
            return
        }
    }
    kind := glib.g_variant_type_new("a{ss}")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    attributes := glib.g_variant_builder_end(builder)
    if method == "GetDefaultAttributes" {
        provider_reply(call, variant_tuple(([]^glib.Variant{attributes})[:]))
        return
    }
    values := [?]^glib.Variant{
        attributes, glib.g_variant_new_int32(0),
        glib.g_variant_new_int32(c.int(call^.node^.character_count)),
    }
    provider_reply(call, variant_tuple(values[:]))
}

// provider_text_run returns a Unicode character or a bounded word/line run.
provider_text_run :: proc(call: ^Provider_Call) {
    offset := provider_text_int(call^.parameters, 0)
    granularity := provider_text_uint(call^.parameters, 1)
    text := provider_text_value(call)
    if offset < 0 || offset > call^.node^.character_count {
        provider_error(call, "Invalid text offset")
        return
    }
    first, last := provider_text_run_range(text, offset, granularity)
    if string(call^.method) == "GetTextBeforeOffset" && first == offset {
        first, last = provider_text_run_range(text, max(0, offset - 1), granularity)
    } else if string(call^.method) == "GetTextAfterOffset" && last <= offset {
        first, last = provider_text_run_range(text, min(call^.node^.character_count,
            offset + 1), granularity)
    }
    value, _ := portable.control_text_range(text, first, last)
    values := [?]^glib.Variant{
        provider_string(value), glib.g_variant_new_int32(c.int(first)),
        glib.g_variant_new_int32(c.int(last)),
    }
    provider_reply(call, variant_tuple(values[:]))
}

// provider_text_run_range finds word boundaries without retaining native data.
provider_text_run_range :: proc(text: string, offset: int, kind: u32) -> (int, int) {
    count := utf8.rune_count(text)
    if kind == 0 || count == 0 {
        return offset, min(count, offset + 1)
    }
    if kind >= 2 {
        return 0, count
    }
    first, last := offset, offset
    for first > 0 && !provider_text_space(text, first - 1) {
        first -= 1
    }
    for last < count && !provider_text_space(text, last) {
        last += 1
    }
    if last == first && last < count {
        last += 1
    }
    return first, last
}

// provider_text_space identifies ASCII word separators in the Search query.
provider_text_space :: proc(text: string, offset: int) -> bool {
    byte, valid := portable.control_text_offset(text, offset)
    if !valid || byte >= len(text) {
        return true
    }
    return text[byte] == ' ' || text[byte] == '\t' || text[byte] == '\n'
}
