#+build linux
package linux_gio

import "core:c"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import portable "../../../../accessibility"

// Provider_Event_State identifies one native AT-SPI bit and its protocol name.
Provider_Event_State :: struct {
    bit: int,
    name: cstring,
}

// Provider_Event_Args groups native signal facts without retaining publication pointers.
Provider_Event_Args :: struct {
    interface: cstring,
    member: cstring,
    detail: cstring,
    index: c.int,
    value: ^glib.Variant,
}

// provider_events drains only synchronized owner intents; redraws never enter this path.
provider_events :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if provider^.events == nil {
        return
    }
    for {
        event: portable.Event_Intent
        if !provider^.events(provider^.event_data, &event) {
            return
        }
        provider_event(worker, event)
    }
}

// provider_event translates one owner intent, without retaining publication leases for I/O.
provider_event :: proc(worker: ^Worker, event: portable.Event_Intent) {
    switch event.kind {
    case .Hierarchy:
        provider_event_hierarchy(worker, event)
    case .Name:
        provider_event_name(worker, event.target.native_id)
    case .State:
        provider_event_state(worker, event.target.native_id)
    case .Selection:
        provider_event_selection(worker, event.target.native_id)
    case .Focus:
        provider_event_focus(worker, event.target.native_id)
    case .Caret:
        provider_event_caret(worker, event.target.native_id)
    case .Live_Status:
        provider_event_live(worker, event)
    case .Text:
        provider_event_text(worker, event)
    case .Bounds, .None:
    }
}

// provider_event_text emits a copied Search text diff once per owner intent.
provider_event_text :: proc(worker: ^Worker, event: portable.Event_Intent) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    node := provider_node(&lease^.value, event.target.native_id)
    if node == nil || node^.role != .Search_Input && node^.role != .Multiline_Input {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    text := portable.control_publication_text(
        &lease^.value, node^.value_offset, node^.value_length)
    text = provider_event_text_value(text, node^.character_count, event)
    value := provider_string(text)
    portable.protected_control_release(provider^.publication, lease)
    detail: cstring = "insert"
    if event.change == .Removed {
        detail = "delete"
    }
    provider_event_emit(worker, event.target.native_id, provider_event_args(
        "TextChanged", detail, c.int(event.text_offset), value))
}

// provider_event_text_value bounds the changed UTF-8 segment for native event copying.
provider_event_text_value :: proc(
    text: string, count: int, event: portable.Event_Intent) -> string {
    if event.change == .Removed {
        return ""
    }
    if event.text_offset < 0 || event.text_offset > count ||
       event.text_length == 0 && event.change == .Changed {
        return text
    }
    byte, valid := portable.control_text_offset(text, event.text_offset)
    finish := min(count, event.text_offset + max(0, event.text_length))
    end, end_valid := portable.control_text_offset(text, finish)
    if valid && end_valid {
        return text[byte:end]
    }
    return text
}

// provider_event_hierarchy emits cache lifetime and parent-child notification once.
provider_event_hierarchy :: proc(worker: ^Worker, event: portable.Event_Intent) {
    id := event.target.native_id
    if event.change == .Added {
        if !provider_object_exists(&worker^.provider, id) {
            return
        }
        provider_cache_signal(worker, id, true)
    } else if event.change == .Removed {
        provider_cache_signal(worker, id, false)
    }
    parent := event.related_native_id
    if parent == portable.SYNTHETIC_ROOT_ID {
        parent = 0
    }
    if parent == 0 && event.related_native_id == 0 {
        return
    }
    operation: cstring = "add"
    if event.change == .Removed {
        operation = "remove"
    } else if event.change == .Changed {
        provider_event_emit(worker, parent, provider_event_args(
            "ChildrenChanged", "remove", -1, provider_event_ref(&worker^.provider, id)))
    }
    index := provider_event_index(worker, id, event.change)
    value := provider_event_ref(&worker^.provider, id)
    provider_event_emit(worker, parent, provider_event_args(
        "ChildrenChanged", operation, index, value))
}

// provider_event_index reads only current hierarchy under a short publication lease.
provider_event_index :: proc(
    worker: ^Worker, id: u64, change: portable.Event_Change) -> c.int {
    if change == .Removed || worker^.provider.publication == nil {
        return -1
    }
    lease := portable.protected_control_acquire(worker^.provider.publication)
    if lease == nil {
        return -1
    }
    defer portable.protected_control_release(worker^.provider.publication, lease)
    return c.int(provider_index(&lease^.value, id))
}

// provider_event_ref preserves a retired reference for hierarchy removal notifications.
provider_event_ref :: proc(provider: ^Provider, id: u64) -> ^glib.Variant {
    if id <= portable.SYNTHETIC_ROOT_ID {
        return provider_object_ref(provider, id)
    }
    object: Provider_Object
    provider_object_path(&object, id)
    return provider_ref(provider, cstring(&object.path[0]))
}

// provider_event_name copies localized name before emitting PropertyChange.
provider_event_name :: proc(worker: ^Worker, id: u64) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    node := provider_node(&lease^.value, id)
    if node == nil {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    text := portable.control_publication_text(
        &lease^.value, node^.value_offset, node^.value_length)
    if node^.role == .Menu_Item || node^.value_length == 0 {
        text = provider_name_text(worker, &lease^.value, node, id)
    }
    value := provider_string(text)
    portable.protected_control_release(provider^.publication, lease)
    provider_event_emit(worker, id, provider_event_args(
        "PropertyChange", "accessible-name", 0, value))
}

// provider_event_args selects the native interface for one grouped AT-SPI signal.
provider_event_args :: proc(
    member, detail: cstring, index: c.int, value: ^glib.Variant) -> Provider_Event_Args {
    interface: cstring = "org.a11y.atspi.Event.Object"
    if string(member) == "Activate" || string(member) == "Deactivate" {
        interface = "org.a11y.atspi.Event.Window"
    }
    return {
        interface = interface,
        member = member,
        detail = detail,
        index = index,
        value = value,
    }
}

// provider_event_emit releases native values and reports signal failures explicitly.
provider_event_emit :: proc(
    worker: ^Worker, id: u64, args: Provider_Event_Args) {
    value := args.value
    if value == nil {
        value = glib.g_variant_new_string("")
    }
    parameters := [?]^glib.Variant{
        glib.g_variant_new_string(args.detail),
        glib.g_variant_new_int32(args.index),
        glib.g_variant_new_int32(0),
        glib.g_variant_new_variant(value),
        variant_array("a{sv}", nil),
    }
    payload := variant_tuple(parameters[:])
    glib.g_variant_ref_sink(payload)
    defer glib.g_variant_unref(payload)
    object: Provider_Object
    path: cstring = WINDOW_PATH
    if id == portable.SYNTHETIC_ROOT_ID {
        path = ROOT_PATH
    } else if id > portable.SYNTHETIC_ROOT_ID {
        provider_object_path(&object, id)
        path = cstring(&object.path[0])
    }
    error: ^glib.Error
    _ = gio.g_dbus_connection_emit_signal(worker^.connection, nil, path,
        args.interface, args.member, payload, &error)
    if error != nil {
        worker_record_error(worker, error)
        glib.g_error_free(error)
    }
}

// provider_event_state translates changed shell and control state bits once per intent.
provider_event_state :: proc(worker: ^Worker, id: u64) {
    object, found := worker^.provider.objects[id]
    if !found || object.retired {
        return
    }
    names := [?]Provider_Event_State{
        {
            bit = 3,
            name = "busy",
        },
        {
            bit = 4,
            name = "checked",
        },
        {
            bit = 8,
            name = "enabled",
        },
        {
            bit = 10,
            name = "expanded",
        },
        {
            bit = 11,
            name = "focusable",
        },
        {
            bit = 16,
            name = "modal",
        },
        {
            bit = 42,
            name = "has-popup",
        },
        {
            bit = 43,
            name = "read-only",
        },
    }
    emitted := false
    initial := object.prior_states == {}
    for state in names {
        if provider_event_state_changed(worker, id, object, state, initial) {
            emitted = true
        }
    }
    if initial && !emitted {
        provider_event_emit(worker, id, provider_event_args("StateChanged", "showing", 1, nil))
        return
    }
    if !emitted {
        provider_event_value(worker, id)
    }
}

// provider_event_state_changed emits one distinct native state transition.
provider_event_state_changed :: proc(
    worker: ^Worker, id: u64, object: Provider_Object,
    state: Provider_Event_State, initial: bool) -> bool {
    previous := provider_event_bit(object.prior_states, state.bit)
    current := provider_event_bit(object.states, state.bit)
    if initial && (state.bit == 8 || state.bit == 11) || previous == current {
        return false
    }
    provider_event_emit(worker, id, provider_event_args(
        "StateChanged", state.name, 1 if current else 0, nil))
    return true
}

// provider_event_bit reads one AT-SPI mask bit without native state pointers.
provider_event_bit :: proc(words: [2]u32, bit: int) -> bool {
    return words[bit / 32] & (u32(1) << u32(bit % 32)) != 0
}

// provider_event_value emits changed ranged state without inventing a state transition.
provider_event_value :: proc(worker: ^Worker, id: u64) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    node := provider_node(&lease^.value, id)
    if node == nil || !node^.range.present {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    value := glib.g_variant_new_double(node^.range.current)
    portable.protected_control_release(provider^.publication, lease)
    provider_event_emit(worker, id, provider_event_args(
        "PropertyChange", "accessible-value", 0, value))
}

// provider_event_focus emits AT-SPI focus state and root window activation.
provider_event_focus :: proc(worker: ^Worker, id: u64) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    focused := false
    if id == portable.SYNTHETIC_ROOT_ID {
        focused = lease^.value.window_focused
    } else if node := provider_node(&lease^.value, id); node != nil {
        focused = node^.focused
    }
    portable.protected_control_release(provider^.publication, lease)
    if id == portable.SYNTHETIC_ROOT_ID {
        provider_event_emit(worker, 0, provider_event_args(
            "Activate" if focused else "Deactivate", "", 0, nil))
        return
    }
    provider_focus_signal(worker, id, focused)
}

// provider_event_selection emits active-descendant or parent selection changes.
provider_event_selection :: proc(worker: ^Worker, id: u64) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    node := provider_node(&lease^.value, id)
    if node == nil {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    active, parent := node^.active_descendant_native_id, provider_parent(node^)
    search := node^.role == .Search_Input || node^.role == .Multiline_Input
    value: ^glib.Variant
    if search {
        provider_event_emit(worker, id,
            provider_event_args("TextSelectionChanged", "", 0, nil))
    } else if active != 0 {
        value = provider_event_ref(provider, active)
    }
    portable.protected_control_release(provider^.publication, lease)
    if active != 0 {
        provider_event_emit(worker, id, provider_event_args(
            "ActiveDescendantChanged", "", 0, value))
    } else {
        provider_event_emit(worker, parent, provider_event_args("SelectionChanged", "", 0, nil))
    }
}

// provider_event_caret emits one text caret position from current owner facts.
provider_event_caret :: proc(worker: ^Worker, id: u64) {
    provider := &worker^.provider
    if provider^.publication == nil {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    node := provider_node(&lease^.value, id)
    if node == nil || !node^.text_present {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    position := c.int(node^.cursor_character)
    portable.protected_control_release(provider^.publication, lease)
    provider_event_emit(worker, id, provider_event_args("TextCaretMoved", "", position, nil))
}

// Emit copied status text once, even when a later publication already superseded it.
provider_event_live :: proc(worker: ^Worker, event: portable.Event_Intent) {
    if !portable.event_intent_valid(event) || event.kind != .Live_Status ||
       !provider_object_exists(&worker^.provider, event.target.native_id) {
        return
    }
    politeness := c.int(2 if event.live == .Assertive else 1)
    text := event.live_text
    value := provider_string(portable.action_text_value(&text))
    provider_event_emit(worker, event.target.native_id,
        provider_event_args("Announcement", "", politeness, value))
}
