#+build linux
package linux_gio

import "core:c"
import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// provider_editable_text routes granular edits only to the current Search owner.
provider_editable_text :: proc(worker: ^Worker, call: ^Provider_Call) {
    if call^.node == nil || call^.node^.role != .Search_Input &&
       call^.node^.role != .Multiline_Input ||
       .Replace_Selected_Text not_in call^.node^.actions {
        provider_error(call, "Unsupported EditableText target")
        return
    }
    switch string(call^.method) {
    case "SetTextContents":
        provider_editable_contents(worker, call)
    case "InsertText":
        provider_editable_insert(worker, call)
    case "DeleteText", "CopyText", "CutText":
        provider_editable_range(worker, call)
    case "PasteText":
        offset := provider_text_int(call^.parameters, 0)
        if !provider_text_offsets(call, offset, offset) {
            provider_error(call, "Invalid text offset")
            return
        }
        provider_submit_data(worker, .Paste, call, {
            anchor = offset,
            focus = offset,
        })
    case:
        provider_error(call, "Unsupported EditableText method")
    }
}

// provider_editable_contents admits bounded UTF-8 for whole-value replacement.
provider_editable_contents :: proc(worker: ^Worker, call: ^Provider_Call) {
    text := provider_text_string(call^.parameters, 0)
    if !provider_editable_payload_valid(call^.node^.role, text) {
        provider_error(call, "Invalid text payload")
        return
    }
    provider_submit_data(worker, .Replace_Text, call, {
        text = text,
    })
}

// provider_editable_insert validates both UTF-8 boundary and byte-limited insertion.
provider_editable_insert :: proc(worker: ^Worker, call: ^Provider_Call) {
    offset := provider_text_int(call^.parameters, 0)
    text := provider_text_string(call^.parameters, 1)
    length := provider_text_int(call^.parameters, 2)
    if length < 0 || length > len(text) {
        length = len(text)
    }
    text = text[:length]
    if !provider_text_offsets(call, offset, offset) ||
       !provider_editable_payload_valid(call^.node^.role, text) {
        provider_error(call, "Invalid text payload or offset")
        return
    }
    provider_submit_data(worker, .Insert_Text, call, {
        text = text,
        anchor = offset,
        focus = offset,
    })
}

// provider_editable_payload_valid preserves multiline Notes without widening Search.
provider_editable_payload_valid :: proc(
    role: portable.Publication_Role, text: string) -> bool {
    if role == .Multiline_Input {
        if !portable.control_text_payload_valid(text) {
            return false
        }
        for byte in transmute([]u8)text {
            if byte == '\r' {
                return false
            }
        }
        return true
    }
    return portable.control_text_edit_valid(text)
}

// provider_editable_range resolves copy, cut and deletion against current Unicode offsets.
provider_editable_range :: proc(worker: ^Worker, call: ^Provider_Call) {
    first := provider_text_int(call^.parameters, 0)
    last := provider_text_int(call^.parameters, 1)
    if last < first || !provider_text_offsets(call, first, last) {
        provider_error(call, "Invalid text range")
        return
    }
    kind := portable.Action_Kind.Delete_Text
    if string(call^.method) == "CopyText" {
        kind = .Copy
    } else if string(call^.method) == "CutText" {
        kind = .Cut
    }
    provider_submit_data(worker, kind, call, {
        anchor = first,
        focus = last,
    })
}

// provider_text_geometry exposes clipped logical extents and a bounded point lookup.
provider_text_geometry :: proc(worker: ^Worker, call: ^Provider_Call) {
    if string(call^.method) == "GetOffsetAtPoint" {
        provider_text_point(worker, call)
        return
    }
    first, last := 0, 0
    if string(call^.method) == "GetCharacterExtents" {
        first = provider_text_int(call^.parameters, 0)
        last = first + 1
        if first == call^.node^.character_count {
            last = first
        }
    } else {
        first = provider_text_int(call^.parameters, 0)
        last = provider_text_int(call^.parameters, 1)
    }
    if !provider_text_offsets(call, first, last) {
        provider_error(call, "Invalid text range")
        return
    }
    coord := provider_text_uint(call^.parameters,
        1 if string(call^.method) == "GetCharacterExtents" else 2)
    if coord > 2 {
        provider_error(call, "Coordinates unavailable")
        return
    }
    bounds := provider_text_bounds(worker, call, first, last, coord)
    if coord == 0 && !worker^.provider.global_known {
        bounds = provider_unavailable_bounds()
    }
    values := [?]^glib.Variant{
        glib.g_variant_new_int32(
            c.int(bounds.x0)), glib.g_variant_new_int32(c.int(bounds.y0)),
        glib.g_variant_new_int32(c.int(bounds.x1 - bounds.x0)),
        glib.g_variant_new_int32(c.int(bounds.y1 - bounds.y0)),
    }
    provider_reply(call, variant_tuple(values[:]))
}

// provider_text_bounds derives clipped Search geometry without retaining native state.
provider_text_bounds :: proc(
    worker: ^Worker, call: ^Provider_Call,
    first, last: int, coord: u32) -> portable.Bounds {
    bounds := call^.node^.bounds
    width := call^.node^.text_character_width
    if width <= 0 {
        width = 8
    }
    x := bounds.x0 + 4 + f64(first) * width
    if call^.node^.text_caret.x1 > call^.node^.text_caret.x0 {
        x = call^.node^.text_caret.x0 +
            f64(first - call^.node^.cursor_character) * width
    }
    bounds.y0 = max(bounds.y0, call^.node^.text_caret.y0) if
        call^.node^.text_caret.y1 > call^.node^.text_caret.y0 else bounds.y0
    bounds.y1 = min(bounds.y1, call^.node^.text_caret.y1) if
        call^.node^.text_caret.y1 > call^.node^.text_caret.y0 else bounds.y1
    bounds.x0 = clamp(x, bounds.x0, bounds.x1)
    bounds.x1 = clamp(x + f64(max(0, last - first)) * width, bounds.x0, bounds.x1)
    if coord == 0 {
        bounds.x0 += f64(worker^.provider.global_x)
        bounds.x1 += f64(worker^.provider.global_x)
        bounds.y0 += f64(worker^.provider.global_y)
        bounds.y1 += f64(worker^.provider.global_y)
    } else if coord == 2 && call^.publication != nil {
        parent := provider_node(call^.publication, call^.node^.parent_native_id)
        if parent != nil {
            bounds.x0 -= parent^.bounds.x0
            bounds.x1 -= parent^.bounds.x0
            bounds.y0 -= parent^.bounds.y0
            bounds.y1 -= parent^.bounds.y0
        }
    }
    return bounds
}

// provider_text_point maps clipped window coordinates to a Unicode Search offset.
provider_text_point :: proc(worker: ^Worker, call: ^Provider_Call) {
    x := f64(provider_text_int(call^.parameters, 0))
    y := f64(provider_text_int(call^.parameters, 1))
    coord := provider_text_uint(call^.parameters, 2)
    if coord > 2 {
        provider_error(call, "Coordinates unavailable")
        return
    }
    if coord == 0 && !worker^.provider.global_known {
        provider_text_integer(call, -1)
        return
    }
    width := call^.node^.text_character_width
    if width <= 0 {
        width = 8
    }
    bounds := provider_text_bounds(worker, call, 0, 0, coord)
    if y < bounds.y0 || y > bounds.y1 || x < bounds.x0 {
        provider_text_integer(call, -1)
        return
    }
    offset := int((x - bounds.x0) / width + 0.5)
    provider_text_integer(call, min(call^.node^.character_count, offset))
}
