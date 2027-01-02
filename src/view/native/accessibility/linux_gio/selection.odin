#+build linux
package linux_gio

import "core:c"
import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// provider_selection_selected finds the current selected descendant under one Tree.
provider_selection_selected :: proc(
    publication: ^portable.Control_Tree_Publication, tree: u64) -> u64 {
    if publication == nil {
        return 0
    }
    for node in publication^.controls[:publication^.control_count] {
        if node.role == .Tree_Item && node.selected &&
           provider_selection_descendant(publication, node.native_id, tree) {
            return node.native_id
        }
    }
    return 0
}

// provider_selection_descendant checks a bounded parent chain without native state.
provider_selection_descendant :: proc(
    publication: ^portable.Control_Tree_Publication, id, tree: u64) -> bool {
    current := id
    for steps := 0; steps < publication^.control_count; steps += 1 {
        if current == tree {
            return true
        }
        node := provider_node(publication, current)
        if node == nil || node^.parent_native_id == 0 {
            return false
        }
        current = node^.parent_native_id
    }
    return false
}

// provider_selection_property exposes the actual single-selection count.
provider_selection_property :: proc(
    publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication, property: cstring) -> ^glib.Variant {
    if node == nil || node^.role != .Tree || string(property) != "NSelectedChildren" {
        return nil
    }
    count := 0
    if provider_selection_selected(publication, node^.native_id) != 0 {
        count = 1
    }
    return glib.g_variant_new_int32(c.int(count))
}

// provider_selection routes composite selection reads and exact child owner commands.
provider_selection :: proc(worker: ^Worker, call: ^Provider_Call) {
    if call^.node == nil || call^.node^.role != .Tree {
        provider_error(call, "Unsupported Selection target")
        return
    }
    switch string(call^.method) {
    case "GetSelectedChild":
        provider_selection_child(worker, call)
    case "SelectChild", "IsChildSelected":
        provider_selection_index(worker, call)
    case "DeselectSelectedChild", "DeselectChild", "SelectAll", "ClearSelection":
        provider_text_boolean(call, false)
    case:
        provider_error(call, "Unsupported Selection method")
    }
}

// provider_selection_child returns the selected descendant or a safe null reference.
provider_selection_child :: proc(worker: ^Worker, call: ^Provider_Call) {
    index := provider_text_int(call^.parameters, 0)
    selected := provider_selection_selected(call^.publication, call^.id)
    if index != 0 || selected == 0 {
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_null_ref(),
        })[:]))
        return
    }
    provider_reply(call, variant_tuple(([]^glib.Variant{
        provider_object_ref(&worker^.provider, selected),
    })[:]))
}

// provider_selection_index resolves a direct child before reading or admitting selection.
provider_selection_index :: proc(worker: ^Worker, call: ^Provider_Call) {
    index := provider_text_int(call^.parameters, 0)
    publication := call^.publication
    parent := portable.control_tree_find_id(publication, call^.id) + 1
    if index < 0 || parent < 0 || parent >= len(publication^.child_counts) ||
       index >= publication^.child_counts[parent] {
        provider_error(call, "Invalid selection index")
        return
    }
    id := publication^.children[publication^.child_offsets[parent] + index]
    node := provider_node(publication, id)
    if node == nil {
        provider_error(call, "Stale selection target")
        return
    }
    if string(call^.method) == "IsChildSelected" {
        provider_text_boolean(call, node^.selected)
        return
    }
    if .Select not_in node^.actions {
        provider_error(call, "Unsupported selection target")
        return
    }
    provider_submit(worker, id, publication, .Select, call)
}
