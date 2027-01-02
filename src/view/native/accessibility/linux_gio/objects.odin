#+build linux
package linux_gio

import "core:strconv"
import "core:strings"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import portable "../../../../accessibility"

// provider_object_path formats one monotonic native ID into worker-owned fixed storage.
provider_object_path :: proc(object: ^Provider_Object, id: u64) {
    object^.id = id
    copy(object.path[:], transmute([]u8)string(NODE_PREFIX))
    digits: [20]u8
    count := 0
    value := id
    for {
        digits[count] = u8('0') + u8(value % 10)
        count += 1
        value /= 10
        if value == 0 {
            break
        }
    }
    object^.path_length = len(NODE_PREFIX)
    for index := count - 1; index >= 0; index -= 1 {
        object^.path[object^.path_length] = digits[index]
        object^.path_length += 1
    }
}

// provider_path_id resolves only exported paths, never a replacement target.
provider_path_id :: proc(path: cstring) -> (u64, bool) {
    text := string(path)
    if text == ROOT_PATH {
        return portable.SYNTHETIC_ROOT_ID, true
    }
    if text == WINDOW_PATH {
        return 0, true
    }
    if !strings.has_prefix(text, NODE_PREFIX) {
        return 0, false
    }
    id, valid := strconv.parse_u64(text[len(NODE_PREFIX):])
    return id, valid && id > portable.SYNTHETIC_ROOT_ID
}

// provider_object_ref resolves one native ID to a reference in the current worker.
provider_object_ref :: proc(provider: ^Provider, id: u64) -> ^glib.Variant {
    if id == 0 {
        return provider_ref(provider, WINDOW_PATH)
    }
    if id == portable.SYNTHETIC_ROOT_ID {
        return provider_ref(provider, ROOT_PATH)
    }
    object, found := provider^.objects[id]
    if !found || object.retired {
        return provider_null_ref()
    }
    return provider_ref(provider, cstring(&object.path[0]))
}

// provider_interfaces_for maps roles and advertised actions without adding fake controls.
provider_interfaces_for :: proc(node: portable.Control_Publication) -> u16 {
    mask := u16(1 << u8(Provider_Interface.Accessible) |
        1 << u8(Provider_Interface.Component))
    if node.actions != {} {
        mask |= u16(1 << u8(Provider_Interface.Action))
    }
    if node.role == .Slider {
        mask |= u16(1 << u8(Provider_Interface.Value))
    }
    if node.role == .Tree {
        mask |= u16(1 << u8(Provider_Interface.Selection))
    }
    if (node.role == .Search_Input || node.role == .Multiline_Input) &&
       node.text_present {
        mask |= u16(1 << u8(Provider_Interface.Text))
        if portable.Publication_Action.Replace_Selected_Text in node.actions {
            mask |= u16(1 << u8(Provider_Interface.Editable_Text))
        }
    }
    return mask
}

// provider_register_control registers only interfaces admitted by the current node.
provider_register_control :: proc(
    worker: ^Worker, node: portable.Control_Publication) {
    provider := &worker^.provider
    object, found := provider^.objects[node.native_id]
    if found && object.retired {
        return
    }
    if !found {
        provider_object_path(&object, node.native_id)
    }
    mask := provider_interfaces_for(node)
    for interface in Provider_Interface {
        bit := u16(1 << u8(interface))
        if interface == .Application || interface == .Cache {
            continue
        }
        if mask & bit != 0 && object.registrations[int(interface)] == 0 {
            object.registrations[int(interface)] = provider_register(
                worker, cstring(&object.path[0]), interface)
        } else if mask & bit == 0 && object.registrations[int(interface)] != 0 {
            _ = gio.g_dbus_connection_unregister_object(worker^.connection,
                object.registrations[int(interface)])
            object.registrations[int(interface)] = 0
        }
    }
    object.interfaces = mask
    object.prior_states = object.states
    node := node
    object.states = provider_state_words(node.native_id, &node, nil)
    provider^.objects[node.native_id] = object
}

// provider_sync reconciles active paths from a short immutable publication lease.
provider_sync :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if provider^.publication == nil || worker^.connection == nil ||
       !provider^.allocator_ready {
        return
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return
    }
    if lease^.value.generation == provider^.generation {
        portable.protected_control_release(provider^.publication, lease)
        return
    }
    added := make([dynamic]u64, context.temp_allocator)
    focused := provider_sync_nodes(worker, &lease^.value, &added)
    removed := provider_retire_absent(worker, &lease^.value)
    provider^.generation = lease^.value.generation
    portable.protected_control_release(provider^.publication, lease)
    if provider^.events == nil {
        for id in added {
            provider_cache_signal(worker, id, true)
        }
        for id in removed {
            provider_cache_signal(worker, id, false)
        }
    }
    if provider^.events == nil && focused != provider^.focused_id {
        if provider^.focused_id > 1 {
            provider_focus_signal(worker, provider^.focused_id, false)
        }
        if focused > 1 {
            provider_focus_signal(worker, focused, true)
        }
    }
    provider^.focused_id = focused
}

// provider_sync_nodes reconciles registrations and finds one current focused control.
provider_sync_nodes :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication,
    added: ^[dynamic]u64) -> u64 {
    focused := u64(0)
    for node in publication^.controls[:publication^.control_count] {
        object, found := worker^.provider.objects[node.native_id]
        if found && object.retired {
            continue
        }
        if !found {
            append(added, node.native_id)
        }
        provider_register_control(worker, node)
        if node.focused {
            focused = node.native_id
        }
    }
    return focused
}

// provider_retire_absent unregisters removed IDs without reusing their paths.
provider_retire_absent :: proc(
    worker: ^Worker, publication: ^portable.Control_Tree_Publication) -> [dynamic]u64 {
    provider := &worker^.provider
    removed := make([dynamic]u64, context.temp_allocator)
    for id, object in provider^.objects {
        if id <= portable.SYNTHETIC_ROOT_ID || object.retired ||
           portable.control_tree_find_id(publication, id) >= 0 {
            continue
        }
        for registration in object.registrations {
            if registration != 0 {
                _ = gio.g_dbus_connection_unregister_object(
                    worker^.connection, registration)
            }
        }
        retired := object
        retired.registrations = {}
        retired.interfaces = 0
        retired.retired = true
        provider^.objects[id] = retired
        append(&removed, id)
    }
    return removed
}

// provider_node resolves a current node while the caller holds a publication lease.
provider_node :: proc(
    publication: ^portable.Control_Tree_Publication,
    id: u64) -> ^portable.Control_Publication {
    index := portable.control_tree_find_id(publication, id)
    if index < 0 {
        return nil
    }
    return &publication^.controls[index]
}

// provider_parent maps synthetic publication ancestry to the separate named Frame.
provider_parent :: proc(node: portable.Control_Publication) -> u64 {
    if node.parent_native_id == portable.SYNTHETIC_ROOT_ID {
        return 0
    }
    return node.parent_native_id
}

// provider_role maps portable controls to AT-SPI's numeric role ABI.
provider_role :: proc(role: portable.Publication_Role) -> u32 {
    switch role {
    case .Label:
        return 29
    case .Text_Run:
        return 61
    case .Button:
        return 43
    case .Checkbox:
        return 7
    case .Slider:
        return 51
    case .Accordion_Header:
        return 62
    case .Tab:
        return 37
    case .Panel:
        return 39
    case .Status:
        return 54
    case .Search_Input:
        return 79
    case .Multiline_Input:
        return 79
    case .Tree:
        return 65
    case .Tree_Item:
        return 91
    case .Menu:
        return 33
    case .Menu_Item:
        return 35
    }
    return 0
}

// provider_role_name supplies standard role vocabulary without inventing UI labels.
provider_role_name :: proc(role: u32) -> cstring {
    switch role {
    case 75:
        return "application"
    case 23:
        return "frame"
    case 29:
        return "label"
    case 61:
        return "text"
    case 43:
        return "push button"
    case 7:
        return "check box"
    case 51:
        return "slider"
    case 62:
        return "toggle button"
    case 37:
        return "page tab"
    case 39:
        return "panel"
    case 54:
        return "status bar"
    case 79:
        return "entry"
    case 65:
        return "tree"
    case 91:
        return "tree item"
    case 33:
        return "menu"
    case 35:
        return "menu item"
    }
    return "unknown"
}
