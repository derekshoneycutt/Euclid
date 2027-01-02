#+build linux
package linux_gio

import "core:os"
import "core:testing"
import "core:time"
import portable "../../../../accessibility"
import storage "../../../../core/storage"

// Provider_Tree_Fixture owns test-side topology and scroll facts, never native handles.
Provider_Tree_Fixture :: struct {
    publication: ^portable.Protected_Control_Publication,
    actions: ^portable.Action_Queue,
    expanded: bool,
    reordered: bool,
    selected: u64,
    leaf: u64,
    revealed: bool,
}

// provider_tree_fixture_controls publishes stable branch and sibling IDs plus a leaf.
provider_tree_fixture_controls :: proc(
    fixture: ^Provider_Tree_Fixture) -> [4]portable.Control_Publication_Input {
    branch: portable.Control_Publication_Input = {
        native_id = 3,
        parent_native_id = 2,
        role = .Tree_Item,
        label = "Branch",
        actions = {.Focus, .Expand, .Collapse, .Toggle, .Scroll},
        enabled = true,
        focusable = true,
        expanded = fixture^.expanded,
        position_in_set = 1,
        set_size = 2,
    }
    sibling: portable.Control_Publication_Input = {
        native_id = 5,
        parent_native_id = 2,
        role = .Tree_Item,
        label = "Sibling",
        actions = {.Focus, .Select, .Scroll},
        enabled = true,
        focusable = true,
        selected = fixture^.selected == 5,
        position_in_set = 2,
        set_size = 2,
    }
    leaf: portable.Control_Publication_Input = {
        native_id = fixture^.leaf,
        parent_native_id = 3,
        role = .Tree_Item,
        label = "Leaf",
        actions = {.Focus, .Select, .Scroll},
        enabled = true,
        focusable = true,
        selected = fixture^.selected == fixture^.leaf,
        position_in_set = 1,
        set_size = 1,
    }
    root: portable.Control_Publication_Input = {
        native_id = 2,
        role = .Tree,
        label = "Library",
        actions = {.Focus, .Scroll},
        enabled = true,
        focusable = true,
        active_descendant_native_id = fixture^.selected,
    }
    if fixture^.reordered {
        branch.position_in_set = 2
        sibling.position_in_set = 1
        return {root, sibling, branch, leaf}
    }
    return {root, branch, leaf, sibling}
}

// provider_tree_fixture_publish publishes only current topology and keeps retired IDs absent.
provider_tree_fixture_publish :: proc(t: ^testing.T, fixture: ^Provider_Tree_Fixture) {
    controls := provider_tree_fixture_controls(fixture)
    count := 4
    if !fixture^.expanded {
        for index in 0..<len(controls) {
            if controls[index].native_id == fixture^.leaf {
                for next := index + 1; next < len(controls); next += 1 {
                    controls[next - 1] = controls[next]
                }
                count -= 1
                break
            }
        }
    }
    testing.expect_value(t, portable.protected_publish_controls(fixture^.publication, {
        controls = controls[:count],
    }), portable.Publication_Status.Ok)
}

// Verify reorder, expansion, selection, reveal and ghost prevention on a private bus.
@(test)
provider_private_bus_tree_reorder_reveal_and_retirement :: proc(t: ^testing.T) {
    bus: Worker_Test_Bus
    defer worker_test_bus_stop(&bus)
    testing.expect(t, worker_test_bus(t, &bus))
    testing.expect(t, worker_test_registry(&bus))
    memory: storage.Tlsf_Owner
    testing.expect_value(t, storage.tlsf_owner_init(&memory, context.allocator),
        storage.Tlsf_Owner_Status.Ok)
    defer storage.tlsf_owner_destroy(&memory)
    publication: portable.Protected_Control_Publication = {
        memory = &memory,
    }
    actions: portable.Action_Queue
    fixture: Provider_Tree_Fixture = {
        publication = &publication,
        actions = &actions,
        expanded = true,
        selected = 4,
        leaf = 4,
    }
    provider_tree_fixture_publish(t, &fixture)
    worker := new(Worker, context.allocator)
    defer free(worker, context.allocator)
    defer worker_stop(worker)
    provider_test_start(t, worker, &bus, &publication, &actions)
    provider_tree_fixture_probe(t, worker, &bus, &fixture)
    portable.protected_control_close(&publication)
    testing.expect(t, portable.protected_control_collect(&publication))
}

// provider_tree_fixture_probe coordinates independent Python checks and display receipts.
provider_tree_fixture_probe :: proc(
    t: ^testing.T, worker: ^Worker, bus: ^Worker_Test_Bus,
    fixture: ^Provider_Tree_Fixture) {
    probe: [8]u8
    flag, flag_error := os.lookup_env(probe[:], "EUCLID_GIO_PROTOCOL_PROBE")
    if flag_error != nil || flag != "1" {
        return
    }
    diagnostics := worker_diagnostics(worker)
    read, write, pipe_error := os.pipe()
    testing.expect(t, pipe_error == nil)
    if pipe_error != nil {
        return
    }
    defer os.close(read)
    process, error := os.process_start({
        command = {
            "python3", "tools/accessibility/gio_provider_probe.py",
            string(bus^.address[:bus^.length]),
            string(diagnostics.unique_name[:diagnostics.unique_length]), "tree",
        },
        stderr = os.stderr,
        stdout = write,
    })
    os.close(write)
    testing.expect(t, error == nil)
    if error != nil {
        return
    }
    byte: [1]u8
    count, read_error := os.read(read, byte[:])
    testing.expect(t, read_error == nil && count == 1 && byte[0] == 'R')
    fixture^.reordered = true
    provider_tree_fixture_publish(t, fixture)
    for index := 0; index < 5; index += 1 {
        if !provider_tree_fixture_request(t, fixture) {
            break
        }
    }
    result, wait_error := os.process_wait(process)
    testing.expect(t, wait_error == nil && result.success)
}

// provider_tree_fixture_request applies one owner command and republishes current facts.
provider_tree_fixture_request :: proc(
    t: ^testing.T, fixture: ^Provider_Tree_Fixture) -> bool {
    start := time.tick_now()
    for time.tick_since(start) < 5 * time.Second {
        request: portable.Queued_Action
        if !portable.action_queue_pop(fixture^.actions, &request) {
            time.sleep(time.Millisecond)
            continue
        }
        provider_tree_fixture_apply(fixture, request)
        provider_tree_fixture_publish(t, fixture)
        testing.expect(t, portable.action_queue_complete(fixture^.actions, {
            token = request.request.token,
            target = request.request.target,
            outcome = .Applied,
        }))
        return true
    }
    testing.expect(t, false)
    return false
}

// provider_tree_fixture_apply emulates only owner-side topology and reveal commits.
provider_tree_fixture_apply :: proc(
    fixture: ^Provider_Tree_Fixture, request: portable.Queued_Action) {
    #partial switch request.request.kind {
    case .Collapse:
        fixture^.expanded = false
        fixture^.selected = 0
    case .Expand:
        fixture^.expanded = true
        fixture^.leaf = 6
    case .Scroll_Into_View:
        fixture^.revealed = true
    case .Select:
        fixture^.selected = request.target_native_id
    case:
    }
}
