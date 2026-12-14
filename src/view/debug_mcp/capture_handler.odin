package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import core "../../core"
import capturemodel "../capture/model"
import capture "../capture"
import endpoint "../../debug_mcp/endpoint"
import "core:sync"

Capture_Target :: enum u8 {
    Window,
    World,
}

Active_Capture :: struct {
    armed: bool,
    target: Capture_Target,
    max_dimension: u32,
    presented_frame: u64,
    fixed_step: u64,
    temp_path: [512]u8,
    temp_path_length: int,
    request_id: u64,
    connection_id: u64,
}

Capture_Resize_Result :: struct {
    width: int,
    height: int,
    ready: bool,
}

// Admit one bounded screenshot request at the display frame boundary.
handle_capture_screenshot :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State,
    request: protocol.Local_Request,
    drawable_unavailable: bool) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Capture_Screenshot,
    }
    if state == nil || drawable_unavailable {
        reply.error = .Presentation_Unavailable
        reply.detail = .Drawable_Unavailable
        return reply
    }
    if owner.active_capture.armed {
        reply.error = .Busy
        reply.detail = .Capture_In_Flight
        return reply
    }
    if request.max_dimension != 0 &&
        (request.max_dimension < 64 || request.max_dimension > 4096) {
        reply.error = .Invalid_Argument
        return reply
    }
    target: Capture_Target
    if request.capture_target == .World {
        target = .World
    } else {
        target = .Window
    }
    owner.active_capture = {
        armed = true,
        target = target,
        max_dimension = request.max_dimension,
        request_id = request.request_id,
        connection_id = owner.connection_id,
    }
    return reply
}

// Arm world capture only through the ordinary native presentation path.
capture_arm_world :: proc(
    owner: ^Session_Owner,
    platform_world_requested: ^bool) {
    if owner == nil || !owner.active_capture.armed {
        return
    }
    if owner.active_capture.target == .World {
        platform_world_requested^ = true
    }
}

// Fulfill an armed MCP capture after a presented frame.
capture_after_present :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State,
    operations: capturemodel.Framebuffer_Capture_Operations,
    drawable_unavailable: bool,
    world_extent: [2]int) {
    if owner == nil || !owner.active_capture.armed {
        return
    }
    if drawable_unavailable {
        capture_complete_failure(owner, .Presentation_Unavailable, .Drawable_Unavailable)
        return
    }
    owner.active_capture.presented_frame = owner.live_window.presented_frame_count + 1
    owner.active_capture.fixed_step = state.fixed_step
    capture_complete(owner, state, operations, world_extent)
}

// Acquire, resize, export, and publish one private MCP PNG reply.
// World captures are cropped to the world pane, matching ordinary PNG capture.
capture_complete :: proc(
    owner: ^Session_Owner,
    state: ^core.Euclid_General_State,
    operations: capturemodel.Framebuffer_Capture_Operations,
    world_extent: [2]int) {
    source_operations := operations
    world := owner.active_capture.target == .World
    if world {
        source_operations.load = operations.load_world
    }
    image, acquired := capture.framebuffer_acquire_with_operations(source_operations)
    if !acquired {
        detail := protocol.Error_Detail.Capture_Failed
        if owner.active_capture.target == .World {
            detail = .World_Capture_Unavailable
        }
        capture_complete_failure(owner, .Presentation_Unavailable, detail)
        return
    }
    defer capture.framebuffer_release_with_operations(&image, source_operations)
    if world && !capture.framebuffer_crop_with_operations(
        &image, min(world_extent.x, image.width), min(world_extent.y, image.height),
        source_operations) {
        capture_complete_failure(owner, .Internal_Failure, .Capture_Failed)
        return
    }
    resize := capture_resize_acquired(owner, &image, source_operations)
    if !resize.ready {
        return
    }
    byte_count := capture_export_private(owner, &image, source_operations)
    if byte_count == 0 {
        return
    }
    capture_publish_success(owner, resize.width, resize.height, byte_count)
}

// Resize an acquired framebuffer and return final dimensions.
capture_resize_acquired :: proc(
    owner: ^Session_Owner,
    image: ^capturemodel.Framebuffer_Pixels,
    operations: capturemodel.Framebuffer_Capture_Operations) -> Capture_Resize_Result {
    width := image.width
    height := image.height
    max_dimension := int(owner.active_capture.max_dimension)
    if max_dimension == 0 || max(width, height) <= max_dimension {
        return {
            width = width,
            height = height,
            ready = true,
        }
    }
    width, height = capture_resize_dimensions(width, height, max_dimension)
    if !capture.framebuffer_resize_with_operations(image, width, height, operations) {
        capture_complete_failure(owner, .Oversize_Capture, .Capture_Oversize)
        return {
            ready = false,
        }
    }
    return {
        width = width,
        height = height,
        ready = true,
    }
}

// Preserve aspect ratio while fitting one captured image to a maximum dimension.
capture_resize_dimensions :: proc(
    width: int, height: int, max_dimension: int) -> (int, int) {
    if width >= height {
        return max_dimension,
            max(1, height * max_dimension / width)
    }
    return max(1, width * max_dimension / height),
        max_dimension
}

// Reserve a private endpoint file and export into it through native PNG capture.
capture_export_private :: proc(
    owner: ^Session_Owner,
    image: ^capturemodel.Framebuffer_Pixels,
    operations: capturemodel.Framebuffer_Capture_Operations) -> u32 {
    capture_discard_retained(owner)
    active := &owner.active_capture
    active.temp_path_length = endpoint.capture_path(active.temp_path[:],
        owner.server.path[:int(owner.server.path_length)], active.request_id)
    path := cast(cstring)raw_data(active.temp_path[:])
    if active.temp_path_length == 0 || !endpoint.capture_reserve(path) {
        capture_complete_failure(owner, .Internal_Failure, .Capture_Failed)
        return 0
    }
    if !capture.framebuffer_export_with_operations(image, path, operations) {
        endpoint.capture_discard(path)
        capture_complete_failure(owner, .Internal_Failure, .Capture_Failed)
        return 0
    }
    byte_count := endpoint.capture_size(path)
    if byte_count == 0 {
        endpoint.capture_discard(path)
        capture_complete_failure(owner, .Oversize_Capture, .Capture_Oversize)
    }
    return byte_count
}

// Reclaim the last handoff if the adapter did not consume its file.
capture_discard_retained :: proc(owner: ^Session_Owner) {
    if owner.retained_capture_path[0] != 0 {
        endpoint.capture_discard(cast(cstring)raw_data(owner.retained_capture_path[:]))
        owner.retained_capture_path[0] = 0
    }
}

// Publish one completed MCP capture reply and release the armed state.
capture_publish_success :: proc(
    owner: ^Session_Owner,
    width: int,
    height: int,
    byte_count: u32) {
    reply: protocol.Local_Reply = {
        tool = .Capture_Screenshot,
        status = .Matched,
        presented_frame = owner.active_capture.presented_frame,
        fixed_step = owner.active_capture.fixed_step,
        width = u32(width),
        height = u32(height),
        capture_byte_count = byte_count,
        request_id = owner.active_capture.request_id,
    }
    reply.text_length = u32(copy(reply.text[:],
        owner.active_capture.temp_path[:owner.active_capture.temp_path_length]))
    owner.retained_capture_path = owner.active_capture.temp_path
    owner.retained_capture_connection = owner.active_capture.connection_id
    if !capture_publish_reply(owner, reply) {
        capture_discard_retained(owner)
    }
}

// Complete an armed capture with one fixed domain error.
capture_complete_failure :: proc(
    owner: ^Session_Owner,
    error: protocol.Error_Code,
    detail: protocol.Error_Detail) {
    reply: protocol.Local_Reply = {
        tool = .Capture_Screenshot,
        error = error,
        detail = detail,
        request_id = owner.active_capture.request_id,
    }
    _ = capture_publish_reply(owner, reply)
}

// Publish only if the exact display capture still owns the active request slot.
capture_publish_reply :: proc(
    owner: ^Session_Owner, reply: protocol.Local_Reply) -> bool {
    connection_id := owner.active_capture.connection_id
    owner.active_capture = {}
    sync.mutex_lock(&owner.mutex)
    defer sync.mutex_unlock(&owner.mutex)
    if owner.slot_state != .Waiting_Async || owner.connection_id != connection_id ||
        owner.active_request_id != reply.request_id || owner.cancel_requested {
        return false
    }
    owner.reply_slot = reply
    owner_stamp_reply(owner, &owner.reply_slot)
    owner.slot_state = .Reply_Ready
    sync.cond_broadcast(&owner.changed)
    return true
}

// Drop cancelled or disconnected display-owned capture state before new work.
capture_retire_stale :: proc(owner: ^Session_Owner) {
    sync.mutex_lock(&owner.mutex)
    if owner.active_capture.armed && (owner.slot_state != .Waiting_Async ||
        owner.connection_id != owner.active_capture.connection_id ||
        owner.active_request_id != owner.active_capture.request_id ||
        owner.cancel_requested) {
        owner.active_capture = {}
    }
    discard := owner.connection_id != owner.retained_capture_connection
    sync.mutex_unlock(&owner.mutex)
    if discard {
        capture_discard_retained(owner)
    }
}
