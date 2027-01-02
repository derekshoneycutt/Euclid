#+build linux
package linux_gio

import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import portable "../../../../accessibility"

// provider_cache exposes complete current objects without retaining a predecessor lease.
provider_cache :: proc(
    worker: ^Worker, method: cstring, invocation: ^gio.Dbus_Method_Invocation) {
    if string(method) != "GetItems" {
        variant_error(invocation, "Unsupported Cache method")
        return
    }
    lease: ^portable.Control_Publication_Lease
    if worker^.provider.publication != nil {
        lease = portable.protected_control_acquire(worker^.provider.publication)
    }
    publication := &lease^.value if lease != nil else nil
    reply := provider_cache_reply(worker, publication)
    if lease != nil {
        portable.protected_control_release(worker^.provider.publication, lease)
    }
    variant_reply(invocation, reply)
}

// provider_cache_reply builds exact cache tuples under the caller's lease.
provider_cache_reply :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication) -> ^glib.Variant {
    kind := glib.g_variant_type_new("a((so)(so)(so)iiassusau)")
    defer glib.g_variant_type_free(kind)
    builder := glib.g_variant_builder_new(kind)
    defer glib.g_variant_builder_unref(builder)
    glib.g_variant_builder_add_value(
        builder, provider_cache_item(worker, publication, 1, nil))
    glib.g_variant_builder_add_value(
        builder, provider_cache_item(worker, publication, 0, nil))
    if publication != nil {
        for &node in publication^.controls[:publication^.control_count] {
            if !provider_object_exists(&worker^.provider, node.native_id) {
                continue
            }
            glib.g_variant_builder_add_value(builder,
                provider_cache_item(worker, publication, node.native_id, &node))
        }
    }
    children := [?]^glib.Variant{glib.g_variant_builder_end(builder)}
    return variant_tuple(children[:])
}

// provider_cache_item builds the exact AT-SPI cache record from copied facts.
provider_cache_item :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication,
    id: u64, node: ^portable.Control_Publication) -> ^glib.Variant {
    parent := provider_parent_ref(worker, id, node)
    children := [?]^glib.Variant{
        provider_object_ref(&worker^.provider, id),
        provider_ref(&worker^.provider, ROOT_PATH),
        parent,
        glib.g_variant_new_int32(i32(provider_index(publication, id))),
        glib.g_variant_new_int32(i32(provider_child_count(publication, id))),
        provider_interfaces(worker, id, node),
        provider_string(provider_name_text(worker, publication, node, id)),
        glib.g_variant_new_uint32(provider_node_role(id, node)),
        provider_string(
            portable.action_text_value(&node^.facts.description) if node != nil else ""),
        provider_states(worker, id, node, publication),
    }
    return variant_tuple(children[:])
}

// provider_cache_signal emits Add/Remove after releasing publication leases.
provider_cache_signal :: proc(worker: ^Worker, id: u64, added: bool) {
    provider := &worker^.provider
    value: ^glib.Variant
    member: cstring = "RemoveAccessible"
    if added {
        lease := portable.protected_control_acquire(provider^.publication)
        if lease == nil {
            return
        }
        node := provider_node(&lease^.value, id)
        if node == nil {
            portable.protected_control_release(provider^.publication, lease)
            return
        }
        value = provider_cache_item(worker, &lease^.value, id, node)
        portable.protected_control_release(provider^.publication, lease)
        member = "AddAccessible"
    } else {
        object: Provider_Object
        provider_object_path(&object, id)
        value = provider_ref(provider, cstring(&object.path[0]))
    }
    children := [?]^glib.Variant{value}
    parameters := variant_tuple(children[:])
    glib.g_variant_ref_sink(parameters)
    defer glib.g_variant_unref(parameters)
    error: ^glib.Error
    _ = gio.g_dbus_connection_emit_signal(worker^.connection, nil, CACHE_PATH,
        "org.a11y.atspi.Cache", member, parameters, &error)
    if error != nil {
        glib.g_error_free(error)
    }
}

// provider_focus_signal emits AT-SPI focus state changes, never redraw events.
provider_focus_signal :: proc(worker: ^Worker, id: u64, focused: bool) {
    provider_event_emit(worker, id, provider_event_args(
        "StateChanged", "focused", 1 if focused else 0, nil))
}
