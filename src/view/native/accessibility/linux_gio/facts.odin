#+build linux
package linux_gio

import "core:c"
import "core:strconv"
import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// provider_get returns floating property values from a short publication lease.
provider_get :: proc(
    worker: ^Worker, path, interface, property: cstring) -> ^glib.Variant {
    if string(property) == "version" || string(property) == "InterfaceVersion" {
        return glib.g_variant_new_uint32(
            2 if string(interface) == "org.a11y.atspi.Cache" else 1)
    }
    id, valid := provider_path_id(path)
    if !valid {
        return nil
    }
    lease: ^portable.Control_Publication_Lease
    if worker^.provider.publication != nil {
        lease = portable.protected_control_acquire(worker^.provider.publication)
    }
    if lease != nil {
        defer portable.protected_control_release(worker^.provider.publication, lease)
    }
    publication := &lease^.value if lease != nil else nil
    node := provider_node(publication, id) if publication != nil else nil
    if id > 1 && node == nil {
        return nil
    }
    switch string(interface) {
    case "org.a11y.atspi.Accessible":
        return provider_accessible_property(worker, id, node, publication, property)
    case "org.a11y.atspi.Application":
        return provider_application_property(worker, property)
    case "org.a11y.atspi.Action":
        return glib.g_variant_new_int32(c.int(provider_action_count(node))) if
            string(property) == "NActions" else nil
    case "org.a11y.atspi.Value", "org.a11y.atspi.Selection":
        return provider_get_extra(publication, node, interface, property)
    }
    return nil
}

// provider_get_extra separates ranged and composite-selection property vocabularies.
provider_get_extra :: proc(
    publication: ^portable.Control_Tree_Publication, node: ^portable.Control_Publication,
    interface, property: cstring) -> ^glib.Variant {
    if string(interface) == "org.a11y.atspi.Value" {
        return provider_value_property(node, property)
    }
    return provider_selection_property(publication, node, property)
}

// provider_set admits registry Id bookkeeping and ranged owner commands.
provider_set :: proc(
    worker: ^Worker, path, interface, property: cstring,
    value: ^glib.Variant) -> c.int {
    if string(path) == ROOT_PATH && string(interface) == "org.a11y.atspi.Application" &&
       string(property) == "Id" {
        worker^.provider.application_id = glib.g_variant_get_int32(value)
        return 1
    }
    if string(interface) == "org.a11y.atspi.Value" && string(property) == "CurrentValue" {
        id, valid := provider_path_id(path)
        if valid && id > 1 {
            return 1 if provider_submit_value(
                worker, id, glib.g_variant_get_double(value)) else 0
        }
    }
    return 0
}

// provider_accessible_property maps bounded copied facts and hierarchy properties.
provider_accessible_property :: proc(
    worker: ^Worker, id: u64, node: ^portable.Control_Publication,
    publication: ^portable.Control_Tree_Publication,
    property: cstring) -> ^glib.Variant {
    switch string(property) {
    case "Name":
        return provider_string(provider_name_text(worker, publication, node, id))
    case "Description":
        return provider_string(provider_description(publication, node))
    case "HelpText":
        return provider_string(
            portable.action_text_value(&node^.facts.help) if node != nil else "")
    case "Parent":
        return provider_parent_ref(worker, id, node)
    case "ChildCount":
        return glib.g_variant_new_int32(c.int(provider_child_count(publication, id)))
    case "Locale":
        return glib.g_variant_new_string("en_US")
    case "AccessibleId":
        if id == 1 {
            return glib.g_variant_new_string("application")
        }
        if id == 0 {
            return glib.g_variant_new_string("window")
        }
        buffer: [32]u8
        text := strconv.write_uint(buffer[:], id, 10)
        return provider_string(text)
    }
    return nil
}

// Status progress is readable without replacing its stable live announcement label.
provider_description :: proc(
    publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication) -> string {
    if node == nil {
        return ""
    }
    description := portable.action_text_value(&node^.facts.description)
    if description != "" || node^.role != .Status || publication == nil {
        return description
    }
    label := portable.control_publication_text(
        publication, node^.label_offset, node^.label_length)
    value := portable.control_publication_text(
        publication, node^.value_offset, node^.value_length)
    return value if value != label else ""
}

// provider_parent_ref preserves registry parent for root and Frame for ordinary controls.
provider_parent_ref :: proc(
    worker: ^Worker, id: u64, node: ^portable.Control_Publication) -> ^glib.Variant {
    provider := &worker^.provider
    if id == portable.SYNTHETIC_ROOT_ID {
        if provider^.parent_name_length == 0 || provider^.parent_path_length == 0 {
            return provider_null_ref()
        }
        children := [?]^glib.Variant{
            glib.g_variant_new_string(cstring(&provider^.parent_name[0])),
            glib.g_variant_new_object_path(cstring(&provider^.parent_path[0])),
        }
        return variant_tuple(children[:])
    }
    if id == 0 {
        return provider_ref(provider, ROOT_PATH)
    }
    if node == nil {
        return provider_null_ref()
    }
    return provider_object_ref(provider, provider_parent(node^))
}

// provider_application_property exposes application identity without GTK registration.
provider_application_property :: proc(
    worker: ^Worker, property: cstring) -> ^glib.Variant {
    switch string(property) {
    case "ToolkitName":
        return glib.g_variant_new_string("Euclid SDL")
    case "ToolkitVersion", "Version":
        return glib.g_variant_new_string("1")
    case "AtspiVersion":
        return glib.g_variant_new_string("2.1")
    case "Id":
        return glib.g_variant_new_int32(worker^.provider.application_id)
    }
    return nil
}

// provider_application returns locale and bus-address facts without extra native state.
provider_application :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    switch string(call^.method) {
    case "GetLocale":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_string("en_US"),
        })[:]))
    case "GetApplicationBusAddress":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_string(""),
        })[:]))
    case:
        provider_error(call, "Unsupported Application method")
    }
}

// provider_states encodes AT-SPI states as two uint32 bit masks.
provider_states :: proc(
    worker: ^Worker, id: u64, node: ^portable.Control_Publication,
    publication: ^portable.Control_Tree_Publication) -> ^glib.Variant {
    words := provider_state_words(id, node, publication)
    values := [?]^glib.Variant{
        glib.g_variant_new_uint32(words[0]), glib.g_variant_new_uint32(words[1]),
    }
    return variant_array("au", values[:])
}

// provider_state_words derives native state bits without retaining publication storage.
provider_state_words :: proc(
    id: u64, node: ^portable.Control_Publication,
    publication: ^portable.Control_Tree_Publication) -> [2]u32 {
    words: [2]u32
    provider_state_bit(&words, 8)
    provider_state_bit(&words, 24)
    provider_state_bit(&words, 25)
    provider_state_bit(&words, 30)
    if id <= 1 {
        if id == 0 && publication != nil && publication^.window_focused {
            provider_state_bit(&words, 1)
            provider_state_bit(&words, 12)
        }
        provider_state_bit(&words, 11)
    } else if node != nil {
        provider_control_states(node, &words)
        provider_control_metadata_states(node, &words)
    }
    return words
}

// provider_control_states maps ordinary interaction states to AT-SPI bits.
provider_control_states :: proc(node: ^portable.Control_Publication, words: ^[2]u32) {
    if !node^.enabled {
        words[0] &~= u32(1) << 8
        words[0] &~= u32(1) << 24
    }
    if node^.focusable {
        provider_state_bit(words, 11)
    }
    if node^.focused {
        provider_state_bit(words, 12)
    }
    if node^.checked {
        provider_state_bit(words, 4)
    }
    if node^.selected {
        provider_state_bit(words, 23)
    }
    if node^.expanded {
        provider_state_bit(words, 10)
    } else if .Expand in node^.actions {
        provider_state_bit(words, 5)
    }
}

// provider_control_metadata_states maps expansion, busy, modal, and popup facts.
provider_control_metadata_states :: proc(
    node: ^portable.Control_Publication, words: ^[2]u32) {
    if node^.expanded || .Expand in node^.actions || .Collapse in node^.actions {
        provider_state_bit(words, 9)
    }
    if node^.busy {
        provider_state_bit(words, 3)
    }
    if node^.facts.modal {
        provider_state_bit(words, 16)
    }
    if node^.facts.read_only {
        provider_state_bit(words, 43)
    }
    if node^.role == .Tree {
        provider_state_bit(words, 31)
    }
    if (node^.role == .Search_Input || node^.role == .Multiline_Input) &&
       .Replace_Selected_Text in node^.actions {
        provider_state_bit(words, 6)
    }
    if node^.role == .Multiline_Input {
        provider_state_bit(words, 17)
    }
    if .Show_Context_Menu in node^.actions {
        provider_state_bit(words, 42)
    }
}

// provider_state_bit sets a state in AT-SPI's uint32 bitmask representation.
provider_state_bit :: proc(words: ^[2]u32, state: int) {
    words[state / 32] |= u32(1) << u32(state % 32)
}

// provider_interfaces returns only interfaces actually registered for the object.
provider_interfaces :: proc(
    worker: ^Worker, id: u64, node: ^portable.Control_Publication) -> ^glib.Variant {
    kind := glib.g_variant_type_new("as")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    glib.g_variant_builder_add_value(
        builder, glib.g_variant_new_string(provider_interface_name(.Accessible)))
    glib.g_variant_builder_add_value(
        builder, glib.g_variant_new_string(provider_interface_name(.Component)))
    if id == 1 {
        glib.g_variant_builder_add_value(
            builder, glib.g_variant_new_string(provider_interface_name(.Application)))
    } else if node != nil {
        mask := provider_interfaces_for(node^)
        provider_optional_interfaces(builder, mask)
    }
    return glib.g_variant_builder_end(builder)
}

// provider_optional_interfaces adds only registered ordinary-control interfaces.
provider_optional_interfaces :: proc(builder: ^glib.Variant_Builder, mask: u16) {
    for interface in Provider_Interface {
        if interface == .Accessible || interface == .Component ||
           interface == .Application || interface == .Cache {
            continue
        }
        if mask & u16(1 << u8(interface)) != 0 {
            glib.g_variant_builder_add_value(
                builder, glib.g_variant_new_string(provider_interface_name(interface)))
        }
    }
}

// provider_attributes emits safe scalar strings without retaining publication text.
provider_attributes :: proc(node: ^portable.Control_Publication) -> ^glib.Variant {
    kind := glib.g_variant_type_new("a{ss}")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    if node != nil {
        provider_attribute(builder, "level", node^.level)
        provider_attribute(builder, "posinset", node^.position_in_set)
        provider_attribute(builder, "setsize", node^.set_size)
    }
    return glib.g_variant_builder_end(builder)
}

// provider_attribute adds one copied scalar dictionary entry.
provider_attribute :: proc(builder: ^glib.Variant_Builder, key: cstring, value: u32) {
    buffer: [32]u8
    text := strconv.write_uint(buffer[:], u64(value), 10)
    children := [?]^glib.Variant{
        glib.g_variant_new_string(key),
        provider_string(text),
    }
    glib.g_variant_builder_add_value(
        builder, glib.g_variant_new_dict_entry(children[0], children[1]))
}

// provider_relations maps typed portable facts to AT-SPI relation constants.
provider_relations :: proc(
    worker: ^Worker, node: ^portable.Control_Publication) -> ^glib.Variant {
    kind := glib.g_variant_type_new("a(ua(so))")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    if node != nil {
        for index in 0..<node^.facts.relation_count {
            relation := node^.facts.relations[index]
            code := provider_relation_code(relation.kind)
            if code == 0 {
                continue
            }
            references := [?]^glib.Variant{
                provider_object_ref(&worker^.provider, relation.target_native_id),
            }
            values := [?]^glib.Variant{
                glib.g_variant_new_uint32(code), variant_array("a(so)", references[:]),
            }
            glib.g_variant_builder_add_value(builder, variant_tuple(values[:]))
        }
    }
    return glib.g_variant_builder_end(builder)
}

// provider_relation_code maps typed portable relation kinds to AT-SPI enum values.
provider_relation_code :: proc(kind: portable.Relation_Kind) -> u32 {
    switch kind {
    case .Controller_For:
        return 3
    case .Controlled_By:
        return 4
    case .Details:
        return 19
    case .Details_For:
        return 20
    case .Active_Descendant, .Described_By, .None:
        return 0
    }
    return 0
}
