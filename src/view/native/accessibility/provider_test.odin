#+build linux
package native_accessibility

import "core:testing"
import "core:time"
import portable "../../../accessibility"
import gio_worker "linux_gio"

// Verify one provider is locked per session and direct startup never creates AccessKit.
@(test)
adapter_provider_selection_and_failed_startup_are_exclusive :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect_value(t, adapter_provider(owner), Adapter_Provider.Gio)
    testing.expect_value(t, adapter_default_provider(), Adapter_Provider.Gio)
    testing.expect(t, adapter_select_provider(owner, .Gio))
    testing.expect(t,
        adapter_set_gio_address(owner, "unix:path=/nonexistent/euclid-provider"))
    controls := native_publication_sibling_controls()
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    testing.expect(t, adapter_start_gio(owner))
    testing.expect(t, owner^.native == nil)
    testing.expect(t, !adapter_select_provider(owner, .Accesskit))
    testing.expect_value(t, gio_worker.worker_wait_ready(&owner^.gio, 3 * time.Second),
        gio_worker.Worker_Status.Failed)
    adapter_provider_service(owner)
    testing.expect(t, owner^.provider_failed)
    testing.expect(t, owner^.native == nil)
    testing.expect_value(t, owner^.control_publication.current.generation, u64(1))
    adapter_destroy_provider(owner)
    testing.expect(t, !owner^.memory.initialized)
    testing.expect(t, !owner^.gio_started)
}

// Explicit rollback remains available, and an AccessKit owner cannot start GIO.
@(test)
adapter_provider_explicit_accesskit_rollback_is_exclusive :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect(t, adapter_select_provider(owner, .Accesskit))
    adapter_provider_lock(owner)
    testing.expect(t, !adapter_start_gio(owner))
    testing.expect(t, !adapter_select_provider(owner, .Gio))
    testing.expect_value(t, adapter_provider(owner), Adapter_Provider.Accesskit)
    testing.expect(t, !owner^.gio_started)
    adapter_destroy_provider(owner)
}

// Verify GIO shutdown closes ingress before joining and retains leased backing.
@(test)
adapter_provider_shutdown_keeps_leases_until_display_collection :: proc(t: ^testing.T) {
    owner := new(Adapter, context.allocator)
    defer free(owner, context.allocator)
    testing.expect(t, adapter_select_provider(owner, .Gio))
    controls := native_publication_sibling_controls()
    testing.expect(t, adapter_publish_controls(owner, {
        controls = controls[:],
    }))
    lease := portable.protected_control_acquire(&owner^.control_publication)
    adapter_close_admission(owner)
    testing.expect(t, !adapter_drain_memory(owner))
    testing.expect(t, owner^.memory.initialized)
    portable.protected_control_release(&owner^.control_publication, lease)
    adapter_destroy_provider(owner)
    testing.expect(t, !owner^.memory.initialized)
}
