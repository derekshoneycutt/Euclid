#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"

import "core:testing"

// Verify capture admission rejects unavailable presentation and invalid bounds.
@(test)
capture_handler_rejects_unavailable_and_invalid :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    unavailable := handle_capture_screenshot(owner, state, {
        request_id = 1,
        capture_target = .Window,
        max_dimension = 128,
    }, true)
    testing.expect_value(t,
        unavailable.error, protocol.Error_Code.Presentation_Unavailable)

    invalid := handle_capture_screenshot(owner, state, {
        request_id = 2,
        capture_target = .Window,
        max_dimension = 63,
    }, false)
    testing.expect_value(t, invalid.error, protocol.Error_Code.Invalid_Argument)
}

// Verify window/world capture admission arms exactly one bounded request.
@(test)
capture_handler_arms_window_and_world :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    window_reply := handle_capture_screenshot(owner, state, {
        request_id = 3,
        capture_target = .Window,
        max_dimension = 1024,
    }, false)
    testing.expect_value(t, window_reply.error, protocol.Error_Code.None)
    testing.expect(t, owner.active_capture.armed)
    testing.expect_value(t, owner.active_capture.target, Capture_Target.Window)

    owner.active_capture = {}
    world_reply := handle_capture_screenshot(owner, state, {
        request_id = 4,
        capture_target = .World,
        max_dimension = 0,
    }, false)
    testing.expect_value(t, world_reply.error, protocol.Error_Code.None)
    requested := false
    capture_arm_world(owner, &requested)
    testing.expect(t, requested)
}
