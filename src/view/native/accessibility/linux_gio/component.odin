#+build linux
package linux_gio

import "core:c"
import glib "../../../../../libs/glib"
import portable "../../../../accessibility"

// The AT-SPI sentinel suppresses highlighting without inventing global Wayland geometry.
provider_unavailable_bounds :: proc() -> portable.Bounds {
    return {
        x0 = f64(min(i32)),
        y0 = f64(min(i32)),
        x1 = f64(min(i32)),
        y1 = f64(min(i32)),
    }
}

// provider_component exposes clipped logical geometry and owner-routed focus.
provider_component :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    id, publication := call^.id, call^.publication
    method := call^.method
    if string(method) == "GrabFocus" {
        provider_submit(worker, id, publication, .Focus, call)
        return
    }
    if string(method) == "ScrollTo" || string(method) == "EnsureVisible" {
        provider_component_reveal(worker, call)
        return
    }
    if string(method) == "GetLayer" {
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_uint32(7 if id <= 1 else 3),
        })[:]))
        return
    }
    if string(method) == "GetMDIZOrder" {
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_int16(0),
        })[:]))
        return
    }
    if string(method) == "GetAlpha" {
        provider_reply(call, variant_tuple(([]^glib.Variant{
            glib.g_variant_new_double(1),
        })[:]))
        return
    }
    provider_component_geometry(worker, call)
}

// provider_component_reveal routes scrolling only to advertised composite targets.
provider_component_reveal :: proc(worker: ^Worker, call: ^Provider_Call) {
    node := call^.node
    if node == nil || node^.role != .Tree && node^.role != .Tree_Item &&
       node^.role != .Panel && node^.role != .Checkbox ||
       .Scroll not_in node^.actions {
        provider_error(call, "Unsupported scroll target")
        return
    }
    if string(call^.method) == "ScrollTo" &&
       provider_text_uint(call^.parameters, 0) > 6 {
        provider_error(call, "Invalid scroll type")
        return
    }
    provider_submit(worker, call^.id, call^.publication, .Scroll_Into_View, call)
}

// provider_component_geometry maps window/parent coordinates without inventing Wayland globals.
provider_component_geometry :: proc(
    worker: ^Worker, call: ^Provider_Call) {
    node, publication := call^.node, call^.publication
    method, parameters := call^.method, call^.parameters
    bounds := provider_bounds(publication, node)
    coord := provider_coordinate(method, parameters)
    if coord > 2 {
        provider_error(call, "Invalid coordinate type")
        return
    }
    if coord == 0 && !worker^.provider.global_known {
        provider_component_unavailable(worker, call, method)
        return
    }
    if coord == 0 {
        bounds.x0 += f64(worker^.provider.global_x)
        bounds.y0 += f64(worker^.provider.global_y)
        bounds.x1 += f64(worker^.provider.global_x)
        bounds.y1 += f64(worker^.provider.global_y)
    } else if coord == 2 && node != nil && publication != nil {
        parent := provider_node(publication, node^.parent_native_id)
        if parent != nil {
            bounds.x0 -= parent^.bounds.x0
            bounds.y0 -= parent^.bounds.y0
            bounds.x1 -= parent^.bounds.x0
            bounds.y1 -= parent^.bounds.y0
        }
    }
    provider_geometry_reply(worker, call, bounds)
}

// Return explicit unavailable facts so clients can finish selection without global geometry.
provider_component_unavailable :: proc(
    worker: ^Worker, call: ^Provider_Call, method: cstring) {
    switch string(method) {
    case "GetExtents", "GetPosition":
        provider_geometry_reply(worker, call, provider_unavailable_bounds())
    case "Contains":
        provider_text_boolean(call, false)
    case "GetAccessibleAtPoint":
        provider_reply(call, variant_tuple(([]^glib.Variant{
            provider_null_ref(),
        })[:]))
    case:
        provider_error(call, "Global coordinates unavailable")
    }
}

// provider_coordinate reads the native coordinate argument without retaining it.
provider_coordinate :: proc(method: cstring, parameters: ^glib.Variant) -> u32 {
    index := -1
    if string(method) == "GetExtents" || string(method) == "GetPosition" {
        index = 0
    } else if string(method) == "Contains" || string(method) == "GetAccessibleAtPoint" {
        index = 2
    }
    if index < 0 {
        return 1
    }
    value := glib.g_variant_get_child_value(parameters, uintptr(index))
    defer glib.g_variant_unref(value)
    return glib.g_variant_get_uint32(value)
}

// provider_bounds returns clipped control or synthetic window bounds.
provider_bounds :: proc(
    publication: ^portable.Control_Tree_Publication,
    node: ^portable.Control_Publication) -> portable.Bounds {
    if node != nil {
        return node^.bounds
    }
    if publication != nil {
        return publication^.root_bounds
    }
    return {}
}

// provider_geometry_reply serializes exact AT-SPI geometry tuples.
provider_geometry_reply :: proc(
    worker: ^Worker, call: ^Provider_Call, bounds: portable.Bounds) {
    method, parameters := call^.method, call^.parameters
    x, y := c.int(bounds.x0), c.int(bounds.y0)
    width, height := c.int(bounds.x1 - bounds.x0), c.int(bounds.y1 - bounds.y0)
    switch string(method) {
    case "GetExtents":
        values := [?]^glib.Variant{
            glib.g_variant_new_int32(x), glib.g_variant_new_int32(y),
            glib.g_variant_new_int32(width), glib.g_variant_new_int32(height),
        }
        outer := [?]^glib.Variant{variant_tuple(values[:])}
        provider_reply(call, variant_tuple(outer[:]))
    case "GetPosition":
        values := [?]^glib.Variant{
            glib.g_variant_new_int32(x), glib.g_variant_new_int32(y),
        }
        provider_reply(call, variant_tuple(values[:]))
    case "GetSize":
        values := [?]^glib.Variant{
            glib.g_variant_new_int32(width), glib.g_variant_new_int32(height),
        }
        provider_reply(call, variant_tuple(values[:]))
    case "Contains":
        provider_contains(parameters, call, bounds)
    case "GetAccessibleAtPoint":
        hit := provider_point(worker, call, bounds)
        values := [?]^glib.Variant{
            provider_object_ref(&worker^.provider, hit) if hit != max(u64) else
                provider_null_ref(),
        }
        provider_reply(call, variant_tuple(values[:]))
    case:
        provider_error(call, "Unsupported Component method")
    }
}

// provider_point hit-tests descendants in window coordinates under the method lease.
provider_point :: proc(
    worker: ^Worker, call: ^Provider_Call, bounds: portable.Bounds) -> u64 {
    x, y := provider_point_coordinates(call^.parameters)
    if !provider_contains_point(bounds, x, y) {
        return max(u64)
    }
    coord := provider_coordinate(call^.method, call^.parameters)
    if coord == 0 {
        x -= f64(worker^.provider.global_x)
        y -= f64(worker^.provider.global_y)
    } else if coord == 2 && call^.node != nil && call^.publication != nil {
        parent := provider_node(call^.publication, call^.node^.parent_native_id)
        if parent != nil {
            x += parent^.bounds.x0
            y += parent^.bounds.y0
        }
    }
    if call^.publication == nil {
        return call^.id
    }
    if call^.id == portable.SYNTHETIC_ROOT_ID {
        return provider_hit_children(call^.publication, 0, x, y)
    }
    return provider_hit_children(call^.publication, call^.id, x, y)
}

// provider_point_coordinates copies the integer point from a native method call.
provider_point_coordinates :: proc(parameters: ^glib.Variant) -> (f64, f64) {
    px := glib.g_variant_get_child_value(parameters, 0)
    defer glib.g_variant_unref(px)
    py := glib.g_variant_get_child_value(parameters, 1)
    defer glib.g_variant_unref(py)
    return f64(glib.g_variant_get_int32(px)), f64(glib.g_variant_get_int32(py))
}

// provider_hit_children picks the last matching descendant in the current publication.
provider_hit_children :: proc(
    publication: ^portable.Control_Tree_Publication, id: u64, x, y: f64) -> u64 {
    parent := publication^.root_id if id == 0 else id
    index := portable.control_tree_find_id(publication, parent) + 1
    if index < 0 || index >= len(publication^.child_counts) {
        return id
    }
    start := publication^.child_offsets[index]
    for offset in 0..<publication^.child_counts[index] {
        child := publication^.children[start + offset]
        node := provider_node(publication, child)
        if node != nil && provider_contains_point(node^.bounds, x, y) {
            return provider_hit_children(publication, child, x, y)
        }
    }
    return id
}

// provider_contains_point checks logical geometry without allocating native objects.
provider_contains_point :: proc(bounds: portable.Bounds, x, y: f64) -> bool {
    return x >= bounds.x0 && x < bounds.x1 && y >= bounds.y0 && y < bounds.y1
}

// provider_contains checks a point against copied geometry without native pointers.
provider_contains :: proc(
    parameters: ^glib.Variant, call: ^Provider_Call,
    bounds: portable.Bounds) {
    x, y := provider_point_coordinates(parameters)
    hit := provider_contains_point(bounds, x, y)
    values := [?]^glib.Variant{glib.g_variant_new_boolean(1 if hit else 0)}
    provider_reply(call, variant_tuple(values[:]))
}
