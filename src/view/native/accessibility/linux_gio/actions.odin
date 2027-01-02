#+build linux
package linux_gio

import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// provider_action_count includes only advertised portable operations.
provider_action_count :: proc(node: ^portable.Control_Publication) -> int {
    if node == nil {
        return 0
    }
    count := 0
    for action in portable.Publication_Action {
        if provider_action_supported(action) && action in node^.actions {
            count += 1
        }
    }
    return count
}

// provider_action_supported keeps native action vocabulary distinct from UI commands.
provider_action_supported :: proc(action: portable.Publication_Action) -> bool {
    switch action {
    case .Focus, .Activate, .Toggle, .Increment, .Decrement, .Select, .Expand,
         .Collapse, .Show_Context_Menu:
        return true
    case .Set_To_Bound, .Set_Value, .Replace_Selected_Text, .Set_Text_Selection, .Scroll:
        return false
    }
    return false
}

// provider_action_at resolves one advertised index without relying on native IDs.
provider_action_at :: proc(
    node: ^portable.Control_Publication,
    index: int) -> (portable.Publication_Action, bool) {
    if node == nil || index < 0 {
        return {}, false
    }
    current := 0
    for action in portable.Publication_Action {
        if !provider_action_supported(action) || action not_in node^.actions {
            continue
        }
        if current == index {
            return action, true
        }
        current += 1
    }
    return {}, false
}

// provider_action_name maps machine-readable AT-SPI action names.
provider_action_name :: proc(action: portable.Publication_Action) -> cstring {
    switch action {
    case .Focus:
        return "focus"
    case .Activate:
        return "activate"
    case .Toggle:
        return "toggle"
    case .Increment:
        return "increment"
    case .Decrement:
        return "decrement"
    case .Select:
        return "select"
    case .Expand:
        return "expand"
    case .Collapse:
        return "collapse"
    case .Show_Context_Menu:
        return "show-context-menu"
    case .Set_To_Bound, .Set_Value, .Replace_Selected_Text, .Set_Text_Selection, .Scroll:
        return ""
    }
    return ""
}

// provider_action_label separates localized menu names from machine action vocabulary.
provider_action_label :: proc(
    publication: ^portable.Control_Tree_Publication, node: ^portable.Control_Publication,
    action: portable.Publication_Action) -> string {
    if node != nil && node^.role == .Menu_Item && action == .Activate {
        return portable.control_publication_text(
            publication, node^.label_offset, node^.label_length)
    }
    return string(provider_action_name(action))
}

// provider_action_kind maps the admitted AT-SPI action to the portable owner contract.
provider_action_kind :: proc(
    action: portable.Publication_Action) -> portable.Action_Kind {
    switch action {
    case .Focus:
        return .Focus
    case .Activate:
        return .Activate
    case .Toggle:
        return .Toggle
    case .Increment:
        return .Increment
    case .Decrement:
        return .Decrement
    case .Select:
        return .Select
    case .Expand:
        return .Expand
    case .Collapse:
        return .Collapse
    case .Show_Context_Menu:
        return .Show_Context_Menu
    case .Set_To_Bound, .Set_Value, .Replace_Selected_Text, .Set_Text_Selection, .Scroll:
        return .None
    }
    return .None
}

// provider_action serves action metadata and queues exact owner execution.
provider_action :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    id, node, publication := call^.id, call^.node, call^.publication
    method, parameters := call^.method, call^.parameters
    if string(method) == "GetActions" {
        provider_action_list(publication, node, call)
        return
    }
    index := glib.g_variant_get_child_value(parameters, 0)
    defer glib.g_variant_unref(index)
    action, valid := provider_action_at(node, int(glib.g_variant_get_int32(index)))
    if !valid {
        provider_error(call, "Invalid action index")
        return
    }
    if string(method) == "DoAction" {
        provider_submit(worker, id, publication, provider_action_kind(action), call)
        return
    }
    provider_action_metadata(publication, node, action, method, call)
}

// provider_action_metadata returns copied facts separately from action execution.
provider_action_metadata :: proc(
    publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication, action: portable.Publication_Action,
    method: cstring, call: ^Provider_Call) {
    value := provider_action_label(publication, node, action)
    if string(method) == "GetDescription" {
        if node != nil {
            provider_reply(call, variant_tuple(([]^glib.Variant{
                provider_string(portable.action_text_value(&node^.facts.description)),
            })[:]))
            return
        }
        value = ""
    } else if string(method) == "GetKeyBinding" {
        if node != nil {
            provider_reply(call, variant_tuple(([]^glib.Variant{
                provider_string(portable.action_text_value(&node^.facts.menu.shortcut)),
            })[:]))
            return
        }
        value = ""
    }
    provider_reply(call, variant_tuple(([]^glib.Variant{
        provider_string(value),
    })[:]))
}

// provider_action_list returns localized name/description/keybinding tuples.
provider_action_list :: proc(
    publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication, call: ^Provider_Call) {
    kind := glib.g_variant_type_new("a(sss)")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    if node != nil {
        for action in portable.Publication_Action {
            if !provider_action_supported(action) || action not_in node^.actions {
                continue
            }
            name := provider_action_label(publication, node, action)
            values := [?]^glib.Variant{
                provider_string(name),
                provider_string(portable.action_text_value(&node^.facts.description)),
                provider_string(portable.action_text_value(&node^.facts.menu.shortcut)),
            }
            glib.g_variant_builder_add_value(builder, variant_tuple(values[:]))
        }
    }
    values := [?]^glib.Variant{glib.g_variant_builder_end(builder)}
    provider_reply(call, variant_tuple(values[:]))
}

// provider_value_property exposes real slider ranges, never composite Tree scrolling.
provider_value_property :: proc(
    node: ^portable.Control_Publication, property: cstring) -> ^glib.Variant {
    if node == nil || node^.role == .Tree || !node^.range.present {
        return nil
    }
    switch string(property) {
    case "CurrentValue":
        return glib.g_variant_new_double(node^.range.current)
    case "MinimumValue":
        return glib.g_variant_new_double(node^.range.minimum)
    case "MaximumValue":
        return glib.g_variant_new_double(node^.range.maximum)
    case "MinimumIncrement":
        return glib.g_variant_new_double(node^.range.step)
    }
    return nil
}
