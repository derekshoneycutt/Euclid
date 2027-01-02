#+build linux
package linux_gio

import "core:c"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import portable "../../../../accessibility"

// Provider_Call groups native method inputs without retaining GIO pointers.
Provider_Call :: struct {
    id: u64,
    node: ^portable.Control_Publication,
    publication: ^portable.Control_Tree_Publication,
    interface: cstring,
    method: cstring,
    parameters: ^glib.Variant,
    invocation: ^gio.Dbus_Method_Invocation,
    reply: ^glib.Variant,
    error: cstring,
}

// provider_method dispatches native methods after resolving a current publication lease.
provider_method :: proc(
    worker: ^Worker, path: cstring, call: Provider_Call) {
    interface, method := call.interface, call.method
    invocation := call.invocation
    if string(path) == CACHE_PATH && string(interface) == "org.a11y.atspi.Cache" {
        provider_cache(worker, method, invocation)
        return
    }
    id, valid := provider_path_id(path)
    if !valid || id > 1 && !provider_object_exists(&worker^.provider, id) {
        variant_error(invocation, "Retired accessible object")
        return
    }
    provider_method_current(worker, id, call)
}

// provider_method_current releases the publication before replying to native I/O.
provider_method_current :: proc(worker: ^Worker, id: u64, call: Provider_Call) {
    invocation := call.invocation
    lease: ^portable.Control_Publication_Lease
    if worker^.provider.publication != nil {
        lease = portable.protected_control_acquire(worker^.provider.publication)
    }
    publication := &lease^.value if lease != nil else nil
    node := provider_node(publication, id) if publication != nil else nil
    if id > 1 && node == nil {
        if lease != nil {
            portable.protected_control_release(worker^.provider.publication, lease)
        }
        variant_error(invocation, "Stale accessible object")
        return
    }
    resolved := call
    resolved.id = id
    resolved.node = node
    resolved.publication = publication
    provider_dispatch(worker, &resolved)
    if lease != nil {
        portable.protected_control_release(worker^.provider.publication, lease)
    }
    if resolved.reply != nil {
        variant_reply(invocation, resolved.reply)
    } else if resolved.error != nil {
        variant_error(invocation, resolved.error)
    }
}

// provider_reply defers native I/O until the method's publication lease is released.
provider_reply :: proc(call: ^Provider_Call, value: ^glib.Variant) {
    call^.reply = value
}

// provider_error defers native errors until the method's publication lease is released.
provider_error :: proc(call: ^Provider_Call, message: cstring) {
    call^.error = message
}

// provider_object_exists checks the worker's active path cache without display mutation.
provider_object_exists :: proc(provider: ^Provider, id: u64) -> bool {
    object, found := provider^.objects[id]
    return found && !object.retired
}

// provider_dispatch routes one method without retaining a lease across native reply I/O.
provider_dispatch :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    switch string(call^.interface) {
    case "org.a11y.atspi.Accessible":
        provider_accessible(worker, call)
    case "org.a11y.atspi.Component":
        provider_component(worker, call)
    case "org.a11y.atspi.Action":
        provider_action(worker, call)
    case "org.a11y.atspi.Application":
        provider_application(worker, call)
    case "org.a11y.atspi.Text":
        provider_text(worker, call)
    case "org.a11y.atspi.EditableText":
        provider_editable_text(worker, call)
    case "org.a11y.atspi.Selection":
        provider_selection(worker, call)
    case:
        provider_error(call, "Unsupported interface")
    }
}

// provider_name_text returns the localized publication label or named synthetic frame.
provider_name_text :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication, id: u64) -> string {
    if node != nil {
        return portable.control_publication_text(
            publication, node^.label_offset, node^.label_length)
    }
    if id <= 1 && worker^.provider.window_name_length > 0 {
        return string(worker^.provider.window_name[:worker^.provider.window_name_length])
    }
    return "Euclid"
}

// provider_string returns a floating GVariant copied from a bounded Odin string.
provider_string :: proc(value: string) -> ^glib.Variant {
    storage := make([]u8, len(value) + 1, context.temp_allocator)
    copy(storage, transmute([]u8)value)
    return glib.g_variant_new_string(cstring(raw_data(storage)))
}

// provider_accessible exposes hierarchy and portable facts for one current object.
provider_accessible :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    id, publication := call^.id, call^.publication
    parameters := call^.parameters
    switch string(call^.method) {
    case "GetChildren":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_children(worker, publication, id),
        })[:]))
    case "GetChildAtIndex":
        provider_child_at(worker, publication, id, parameters, call)
    case "GetIndexInParent":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_int32(c.int(provider_index(publication, id))),
        })[:]))
    case:
        provider_accessible_facts(worker, call)
    }
}

// provider_accessible_facts serves scalar state, role, relations and interfaces.
provider_accessible_facts :: proc(worker: ^Worker, call: ^Provider_Call) {
    id, node := call^.id, call^.node
    switch string(call^.method) {
    case "GetRole":
        role := provider_node_role(id, node)
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_uint32(role),
        })[:]))
    case "GetRoleName", "GetLocalizedRoleName":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_string(provider_role_name(provider_node_role(id, node))),
        })[:]))
    case "GetState":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_states(worker, id, node, call^.publication),
        })[:]))
    case "GetInterfaces":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_interfaces(worker, id, node),
        })[:]))
    case "GetApplication":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_ref(&worker^.provider, ROOT_PATH),
        })[:]))
    case "GetAttributes":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_attributes(node),
        })[:]))
    case "GetRelationSet":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_relations(worker, node),
        })[:]))
    case:
        provider_error(call, "Unsupported Accessible method")
    }
}

// provider_node_role distinguishes synthetic application/frame from portable controls.
provider_node_role :: proc(id: u64, node: ^portable.Control_Publication) -> u32 {
    if id == portable.SYNTHETIC_ROOT_ID {
        return 75
    }
    if id == 0 {
        return 23
    }
    return provider_role(node^.role)
}

// provider_children returns an AT-SPI array of current child references.
provider_children :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication,
    id: u64) -> ^glib.Variant {
    kind := glib.g_variant_type_new("a(so)")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    if id == portable.SYNTHETIC_ROOT_ID {
        glib.g_variant_builder_add_value(
            builder, provider_ref(&worker^.provider, WINDOW_PATH))
    } else if publication != nil {
        parent := id
        if id == 0 {
            parent = publication^.root_id
        }
        index := portable.control_tree_find_id(publication, parent) + 1
        if index >= 0 && index < len(publication^.child_counts) {
            start := publication^.child_offsets[index]
            for offset in 0..<publication^.child_counts[index] {
                child := publication^.children[start + offset]
                glib.g_variant_builder_add_value(
                    builder, provider_object_ref(&worker^.provider, child))
            }
        }
    }
    return glib.g_variant_builder_end(builder)
}

// provider_child_at validates an index before returning a reference.
provider_child_at :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication, id: u64,
    parameters: ^glib.Variant, call: ^Provider_Call) {
    index := glib.g_variant_get_child_value(parameters, 0)
    defer glib.g_variant_unref(index)
    offset := glib.g_variant_get_int32(index)
    if id == portable.SYNTHETIC_ROOT_ID && offset == 0 {
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_ref(&worker^.provider, WINDOW_PATH),
        })[:]))
        return
    }
    if publication != nil && offset >= 0 {
        parent := id if id != 0 else publication^.root_id
        parent_index := portable.control_tree_find_id(publication, parent) + 1
        if parent_index >= 0 && parent_index < len(publication^.child_counts) &&
           int(offset) < publication^.child_counts[parent_index] {
            child := publication^.children[
                publication^.child_offsets[parent_index] + int(offset)]
            provider_reply(call, variant_tuple(([]^glib.Variant{
                provider_object_ref(&worker^.provider, child),
            })[:]))
            return
        }
    }
    provider_error(call, "Child index out of range")
}

// provider_index returns a stable sibling index for cache and Accessible.
provider_index :: proc(publication: ^portable.Control_Tree_Publication, id: u64) -> int {
    if id == portable.SYNTHETIC_ROOT_ID {
        return -1
    }
    if id == 0 {
        return 0
    }
    if publication == nil {
        return -1
    }
    node := provider_node(publication, id)
    if node == nil {
        return -1
    }
    parent := portable.control_tree_find_id(publication, node^.parent_native_id) + 1
    if parent < 0 || parent >= len(publication^.child_counts) {
        return -1
    }
    start := publication^.child_offsets[parent]
    for index in 0..<publication^.child_counts[parent] {
        if publication^.children[start + index] == id {
            return index
        }
    }
    return -1
}

// provider_child_count returns current hierarchy size without retaining display storage.
provider_child_count :: proc(
    publication: ^portable.Control_Tree_Publication, id: u64) -> int {
    if id == portable.SYNTHETIC_ROOT_ID {
        return 1
    }
    if publication == nil {
        return 0
    }
    parent := id if id != 0 else publication^.root_id
    index := portable.control_tree_find_id(publication, parent) + 1
    if index < 0 || index >= len(publication^.child_counts) {
        return 0
    }
    return publication^.child_counts[index]
}
