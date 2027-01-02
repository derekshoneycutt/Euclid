package native

import "core:log"
import "core:math"
import "core:os"

import sdl "vendor:sdl3"
import native_accessibility "accessibility"

Sdl_Accessibility_Action :: native_accessibility.Adapter_Action
Sdl_Accessibility_Action_Kind :: native_accessibility.Adapter_Action_Kind
Sdl_Accessibility_Action_Status :: native_accessibility.Adapter_Action_Status
Sdl_Accessibility_Control_Input :: native_accessibility.Adapter_Control_Input
Sdl_Accessibility_Tree_Input :: native_accessibility.Adapter_Tree_Input
Sdl_Accessibility_Provider :: native_accessibility.Adapter_Provider

when ODIN_OS == .Linux {
    SDL_GPU_DRIVER :: "vulkan"
    SDL_GPU_SHADER_FORMAT :: sdl.GPUShaderFormat{.SPIRV}
    SDL_GPU_SHADER_ENTRYPOINT :: "main"
    SDL_GPU_SHADER_SUFFIX :: ".spv"
} else when ODIN_OS == .Darwin {
    SDL_GPU_DRIVER :: "metal"
    SDL_GPU_SHADER_FORMAT :: sdl.GPUShaderFormat{.MSL}
    SDL_GPU_SHADER_ENTRYPOINT :: "main0"
    SDL_GPU_SHADER_SUFFIX :: ".msl"
} else when ODIN_OS == .Windows {
    SDL_GPU_DRIVER :: "direct3d12"
    SDL_GPU_SHADER_FORMAT :: sdl.GPUShaderFormat{.DXIL}
    SDL_GPU_SHADER_ENTRYPOINT :: "main"
    SDL_GPU_SHADER_SUFFIX :: ".dxil"
} else {
    #assert(false, "SDL GPU backend is unsupported on this platform")
}

SDL_SCENE_FORMAT :: sdl.GPUTextureFormat.R8G8B8A8_UNORM
SDL_CAPTURE_ROW_ALIGNMENT :: 256

// Sdl_Frame_Result distinguishes presentation from temporary unavailability and failure.
Sdl_Frame_Result :: enum u8 {
    Presented,
    Unavailable,
    Failed,
}

// Sdl_Frame_Admission reports target readiness without claiming a presentation occurred.
Sdl_Frame_Admission :: enum u8 {
    Ready,
    Unavailable,
    Failed,
}

// Sdl_Window_Metrics records one stable logical and physical window observation.
Sdl_Window_Metrics :: struct {
    window_width: int,
    window_height: int,
    logical_width: int,
    logical_height: int,
    pixel_width: int,
    pixel_height: int,
    pixel_density: f32,
    display_scale: f32,
    content_scale: f32,
}

// Sdl_Input_Diagnostics records content-free lifetime input outcomes.
Sdl_Input_Diagnostics :: struct {
    key_events: u64,
    unmapped_key_events: u64,
    text_runes: u64,
    text_commits: u64,
    text_preedit_events: u64,
    invalid_text_events: u64,
    oversized_text_events: u64,
    unowned_text_events: u64,
    button_events: u64,
    wheel_events: u64,
    focus_events: u64,
    event_overflows: u64,
}

// Sdl_Capture_Timing reports synchronous GPU wait and CPU copy costs.
Sdl_Capture_Timing :: struct {
    fence_wait_ns: u64,
    map_copy_ns: u64,
}

// Sdl_Capture_Transfer_Layout describes one padded GPU download allocation.
Sdl_Capture_Transfer_Layout :: struct {
    pitch_bytes: int,
    transfer_bytes: int,
    valid: bool,
}

// Sdl_Capture_Completion identifies one submitted download awaiting CPU copy.
Sdl_Capture_Completion :: struct {
    device: ^sdl.GPUDevice,
    transfer: ^sdl.GPUTransferBuffer,
    fence: ^sdl.GPUFence,
    destination: []u8,
    width: int,
    height: int,
    source_pitch: int,
    timing: ^Sdl_Capture_Timing,
}

// Sdl_Capture_Completion_Operations supplies post-submission GPU capture calls.
Sdl_Capture_Completion_Operations :: struct {
    user_data: rawptr,
    wait: proc(user_data: rawptr, device: ^sdl.GPUDevice,
        fence: ^sdl.GPUFence) -> bool,
    map_transfer: proc(user_data: rawptr, device: ^sdl.GPUDevice,
        transfer: ^sdl.GPUTransferBuffer) -> rawptr,
    unmap: proc(user_data: rawptr, device: ^sdl.GPUDevice,
        transfer: ^sdl.GPUTransferBuffer),
    release_fence: proc(user_data: rawptr, device: ^sdl.GPUDevice,
        fence: ^sdl.GPUFence),
}

SDL_CAPTURE_COMPLETION_OPERATIONS :: Sdl_Capture_Completion_Operations{
    wait = sdl_capture_wait,
    map_transfer = sdl_capture_map,
    unmap = sdl_capture_unmap,
    release_fence = sdl_capture_release_fence,
}

// Sdl_World_Capture owns optional targets for one frame's sealed world command prefix.
Sdl_World_Capture :: struct {
    requested: bool,
    ready: bool,
    targets: Sdl_Scene_Targets,
}

// Sdl_Platform owns display-thread native state for one window session.
Sdl_Platform :: struct {
    window: ^sdl.Window,
    collection_dialog: Sdl_File_Dialog,
    device: ^sdl.GPUDevice,
    scene_target: ^sdl.GPUTexture,
    multisample_target: ^sdl.GPUTexture,
    world_capture: Sdl_World_Capture,
    default_cursor: ^sdl.Cursor,
    text_cursor: ^sdl.Cursor,
    resize_ew_cursor: ^sdl.Cursor,
    resize_ns_cursor: ^sdl.Cursor,
    active_cursor: ^sdl.Cursor,
    metrics: Sdl_Window_Metrics,
    scene_width: u32,
    scene_height: u32,
    sample_count: sdl.GPUSampleCount,
    window_claimed: bool,
    close_requested: bool,
    resize_pending: bool,
    text_input_active: bool,
    text_input_area: sdl.Rect,
    text_input_cursor: int,
    text_input_area_valid: bool,
    window_focused: bool,
    accessibility_admission_attempted: bool,
    window_show_attempted: bool,
    window_shown: bool,
    unavailable_frames: u64,
    input_diagnostics: Sdl_Input_Diagnostics,
    motion: Sdl_Motion_Preference,
    contrast: Sdl_Contrast_Preference,
    accessibility_process_state: native_accessibility.Adapter_Process_State,
    accessibility: native_accessibility.Adapter,
}

// Sdl_Platform_Options defines immutable creation policy for one window session.
Sdl_Platform_Options :: struct {
    title: cstring,
    width: int,
    height: int,
    resizable: bool,
    vsync: bool,
    antialiasing: bool,
    accessibility_provider: Sdl_Accessibility_Provider,
    accessibility_address: string,
}

// Sdl_Windows_Accessibility_Operations isolates HWND admission ordering for tests.
Sdl_Windows_Accessibility_Operations :: struct {
    user_data: rawptr,
    hwnd: proc(user_data: rawptr, window: ^sdl.Window) -> rawptr,
    publish: proc(user_data: rawptr, owner: ^native_accessibility.Adapter,
        hwnd: rawptr, input: Sdl_Accessibility_Tree_Input) -> bool,
    show: proc(user_data: rawptr, window: ^sdl.Window) -> bool,
}

// Sdl_Swapchain_Image records one acquired presentation texture and extent.
Sdl_Swapchain_Image :: struct {
    texture: ^sdl.GPUTexture,
    width: u32,
    height: u32,
}

// Sdl_Scene_Targets owns one complete render and resolve target pair.
Sdl_Scene_Targets :: struct {
    scene: ^sdl.GPUTexture,
    multisample: ^sdl.GPUTexture,
}

// Sdl_Scene_Target_Operations isolates transactional target admission, not frame scheduling.
Sdl_Scene_Target_Operations :: struct {
    metrics: proc(window: ^sdl.Window) -> (Sdl_Window_Metrics, bool),
    create: proc(device: ^sdl.GPUDevice, width, height: u32,
        samples: sdl.GPUSampleCount) -> Sdl_Scene_Targets,
    wait: proc(device: ^sdl.GPUDevice) -> bool,
    release: proc(device: ^sdl.GPUDevice, scene, multisample: ^sdl.GPUTexture),
}

SDL_SCENE_TARGET_OPERATIONS :: Sdl_Scene_Target_Operations{
    metrics = sdl_platform_metrics,
    create = sdl_scene_targets_create,
    wait = sdl_scene_target_wait,
    release = sdl_scene_targets_release,
}

SDL_WINDOWS_ACCESSIBILITY_OPERATIONS :: Sdl_Windows_Accessibility_Operations{
    hwnd = sdl_windows_native_hwnd,
    publish = sdl_windows_native_publish,
    show = sdl_windows_native_show,
}

// Retire operation-scoped PNG targets after readback or any failed frame submission.
sdl_world_capture_release :: proc(platform: ^Sdl_Platform) {
    sdl_scene_targets_release(platform.device, platform.world_capture.targets.scene,
        platform.world_capture.targets.multisample)
    platform.world_capture = {}
}

// sdl_scale_or_one normalizes failed SDL scale queries.
sdl_scale_or_one :: proc(scale: f32) -> f32 {
    return scale if scale > 0 else 1
}

// sdl_content_scale separates platform content scaling from pixel density.
sdl_content_scale :: proc(display_scale, pixel_density: f32) -> f32 {
    if display_scale <= 0 || pixel_density <= 0 {
       return 1
    }
    return display_scale / pixel_density
}

// sdl_application_extent converts physical pixels to readable content units.
sdl_application_extent :: proc(pixel_extent: int, display_scale: f32) -> int {
    return max(1, int(f32(pixel_extent) / sdl_scale_or_one(display_scale) + 0.5))
}

// sdl_application_coordinate converts native window coordinates to content units.
sdl_application_coordinate :: proc(
    coordinate, content_scale: f32) -> f32 {
    return coordinate / sdl_scale_or_one(content_scale)
}

// sdl_startup_extent converts requested content units to native window units.
sdl_startup_extent :: proc(extent: int, content_scale: f32) -> int {
    return max(1, int(f32(extent) * sdl_scale_or_one(content_scale) + 0.5))
}

// sdl_primary_content_scale returns the startup display's readable-content scale.
sdl_primary_content_scale :: proc() -> f32 {
    display := sdl.GetPrimaryDisplay()
    if display == 0 {
       return 1
    }
    return sdl_scale_or_one(sdl.GetDisplayContentScale(display))
}

// sdl_platform_metrics reads positive logical and physical extents from one window.
sdl_platform_metrics :: proc(window: ^sdl.Window) -> (Sdl_Window_Metrics, bool) {
    window_width, window_height: i32
    pixel_width, pixel_height: i32
    if window == nil || !sdl.GetWindowSize(window, &window_width, &window_height) ||
       !sdl.GetWindowSizeInPixels(window, &pixel_width, &pixel_height) ||
       window_width <= 0 || window_height <= 0 || pixel_width <= 0 || pixel_height <= 0 {
        return {}, false
    }
    pixel_density := sdl_scale_or_one(sdl.GetWindowPixelDensity(window))
    display_scale := sdl_scale_or_one(sdl.GetWindowDisplayScale(window))
    return {
        window_width = max(1, int(window_width)),
        window_height = max(1, int(window_height)),
        logical_width = sdl_application_extent(int(pixel_width), display_scale),
        logical_height = sdl_application_extent(int(pixel_height), display_scale),
        pixel_width = max(1, int(pixel_width)),
        pixel_height = max(1, int(pixel_height)),
        pixel_density = pixel_density,
        display_scale = display_scale,
        content_scale = sdl_content_scale(display_scale, pixel_density),
    }, true
}

// sdl_scene_target_create creates one physical-pixel color target.
sdl_scene_target_create :: proc(
    device: ^sdl.GPUDevice, width, height: u32,
    sample_count: sdl.GPUSampleCount) -> ^sdl.GPUTexture {
    if device == nil || width == 0 || height == 0 {
        return nil
    }
    usage: sdl.GPUTextureUsageFlags = {.COLOR_TARGET}
    if sample_count == ._1 {
       usage += {.SAMPLER}
    }
    return sdl.CreateGPUTexture(device, {
        type = .D2,
        format = SDL_SCENE_FORMAT,
        usage = usage,
        width = width,
        height = height,
        layer_count_or_depth = 1,
        num_levels = 1,
        sample_count = sample_count,
    })
}

// sdl_scene_sample_count selects the best requested scene sample count.
sdl_scene_sample_count :: proc(
    device: ^sdl.GPUDevice, antialiasing: bool) -> sdl.GPUSampleCount {
    if !antialiasing {
       return ._1
    }
    if sdl.GPUTextureSupportsSampleCount(device, SDL_SCENE_FORMAT, ._4) {
        return ._4
    }
    if sdl.GPUTextureSupportsSampleCount(device, SDL_SCENE_FORMAT, ._2) {
        return ._2
    }
    return ._1
}

// sdl_scene_sample_count_value returns the physical sample count for diagnostics.
sdl_scene_sample_count_value :: proc(sample_count: sdl.GPUSampleCount) -> int {
    switch sample_count {
    case ._1:
        return 1
    case ._2:
        return 2
    case ._4:
        return 4
    case ._8:
        return 8
    }
    return 1
}

// sdl_scene_multisample_target_create creates the optional resolve source.
sdl_scene_multisample_target_create :: proc(
    device: ^sdl.GPUDevice, width, height: u32,
    sample_count: sdl.GPUSampleCount) -> ^sdl.GPUTexture {
    if sample_count == ._1 {
       return nil
    }
    return sdl_scene_target_create(device, width, height, sample_count)
}

// sdl_scene_targets_create admits a complete render and resolve target pair.
sdl_scene_targets_create :: proc(
    device: ^sdl.GPUDevice, width, height: u32,
    sample_count: sdl.GPUSampleCount) -> Sdl_Scene_Targets {
    targets: Sdl_Scene_Targets = {
        scene = sdl_scene_target_create(device, width, height, ._1),
    }
    if targets.scene == nil {
       return {}
    }
    targets.multisample = sdl_scene_multisample_target_create(
        device, width, height, sample_count)
    if sample_count != ._1 && targets.multisample == nil {
        sdl.ReleaseGPUTexture(device, targets.scene)
        return {}
    }
    return targets
}

// sdl_scene_targets_release releases a render target before its resolve target.
sdl_scene_targets_release :: proc(
    device: ^sdl.GPUDevice, scene_target,
    multisample_target: ^sdl.GPUTexture) {
    if multisample_target != nil {
        sdl.ReleaseGPUTexture(device, multisample_target)
    }
    if scene_target != nil {
       sdl.ReleaseGPUTexture(device, scene_target)
    }
}

// sdl_platform_refresh_target atomically replaces a mismatched scene target.
sdl_platform_refresh_target :: proc(
    platform: ^Sdl_Platform, operations := SDL_SCENE_TARGET_OPERATIONS) -> bool {
    metrics, ok := operations.metrics(platform^.window)
    if !ok {
        return false
    }
    width := u32(metrics.pixel_width)
    height := u32(metrics.pixel_height)
    if platform^.scene_target != nil && platform^.scene_width == width &&
       platform^.scene_height == height {
        platform^.metrics = metrics
        platform^.resize_pending = false
        return true
    }
    candidate := operations.create(
        platform^.device, width, height, platform^.sample_count)
    if candidate.scene == nil {
       return false
    }
    if platform^.scene_target != nil {
        if !operations.wait(platform^.device) {
            operations.release(
                platform^.device, candidate.scene, candidate.multisample)
            return false
        }
        operations.release(platform^.device, platform^.scene_target,
            platform^.multisample_target)
    }
    platform^.scene_target = candidate.scene
    platform^.multisample_target = candidate.multisample
    platform^.scene_width, platform^.scene_height = width, height
    platform^.metrics = metrics
    platform^.resize_pending = false
    return true
}

// sdl_scene_target_wait retains the conservative global fence until resize stall acceptance is measured.
sdl_scene_target_wait :: proc(device: ^sdl.GPUDevice) -> bool {
    return sdl.WaitForGPUIdle(device)
}

// sdl_scene_color_target_info resolves optional MSAA into the capture target.
sdl_scene_color_target_info :: proc(
    platform: ^Sdl_Platform, clear_color: sdl.FColor) -> sdl.GPUColorTargetInfo {
    if platform^.multisample_target == nil {
        return {
            texture = platform^.scene_target,
            clear_color = clear_color,
            load_op = .CLEAR,
            store_op = .STORE,
        }
    }
    return {
        texture = platform^.multisample_target,
        clear_color = clear_color,
        load_op = .CLEAR,
        store_op = .RESOLVE,
        resolve_texture = platform^.scene_target,
    }
}

// sdl_swapchain_acquire acquires one command buffer and its presentation image.
sdl_swapchain_acquire :: proc(
    platform: ^Sdl_Platform,
    command_buffer: ^^sdl.GPUCommandBuffer) -> (Sdl_Swapchain_Image, bool) {
    command_buffer^ = sdl.AcquireGPUCommandBuffer(platform^.device)
    if command_buffer^ == nil {
        return {}, false
    }
    image: Sdl_Swapchain_Image
    if !sdl.AcquireGPUSwapchainTexture(command_buffer^, platform^.window,
        &image.texture, &image.width, &image.height) {
        _ = sdl.CancelGPUCommandBuffer(command_buffer^)
        return {}, false
    }
    return image, true
}

// sdl_platform_prepare_frame admits a complete target and metrics before any frame encoding.
sdl_platform_prepare_frame :: proc(platform: ^Sdl_Platform) -> Sdl_Frame_Admission {
    if .MINIMIZED in sdl.GetWindowFlags(platform^.window) {
        return .Unavailable
    }
    metrics, ok := sdl_platform_metrics(platform^.window)
    if !ok {
        platform^.unavailable_frames += 1
        return .Unavailable
    }
    changed := metrics != platform^.metrics
    if changed {
        platform^.resize_pending = true
    }
    if platform^.resize_pending && !sdl_platform_refresh_target(platform) {
        log.errorf("sdl_frame_target_admission_failed error=%s", sdl.GetError())
        return .Failed
    }
    if changed {
        log.debugf("sdl_frame_extent_admitted logical=%dx%d pixels=%dx%d target=%dx%d",
            platform^.metrics.logical_width, platform^.metrics.logical_height,
            platform^.metrics.pixel_width, platform^.metrics.pixel_height,
            platform^.scene_width, platform^.scene_height)
    }
    return .Ready
}

// sdl_platform_present_draw submits one bounded scene and final presentation.
sdl_platform_present_draw :: proc(
    platform: ^Sdl_Platform, runtime: ^Sdl_Draw_Runtime,
    encoder: ^Draw_Encoder, clear_color: sdl.FColor,
    magnifier: Sdl_Magnifier_Presentation) -> Sdl_Frame_Result {
    command_buffer: ^sdl.GPUCommandBuffer
    image, acquired := sdl_swapchain_acquire(platform, &command_buffer)
    if !acquired {
       return .Failed
    }
    if image.texture == nil {
        platform^.unavailable_frames += 1
        if !sdl.SubmitGPUCommandBuffer(command_buffer) {
           return .Failed
        }
        return .Unavailable
    }
    if image.width != platform^.scene_width || image.height != platform^.scene_height {
        platform^.resize_pending = true
        platform^.unavailable_frames += 1
        if !sdl.CancelGPUCommandBuffer(command_buffer) {
            return .Failed
        }
        return .Unavailable
    }
    if !sdl_draw_submit(platform, runtime, encoder, {
        command_buffer = command_buffer,
        image = image,
        clear_color = clear_color,
        magnifier = magnifier,
    }) {
        return .Failed
    }
    return .Presented
}

// sdl_capture_transfer_layout resolves one backend-friendly RGBA8 download layout.
sdl_capture_transfer_layout :: proc(
    width, height: u32) -> Sdl_Capture_Transfer_Layout {
    if width == 0 || height == 0 ||
        u64(width) > u64(math.max(int)) / 4 {
        return {}
    }
    row_bytes := int(width) * 4
    if row_bytes > math.max(int) - (SDL_CAPTURE_ROW_ALIGNMENT - 1) {
        return {}
    }
    pitch_bytes := (row_bytes + SDL_CAPTURE_ROW_ALIGNMENT - 1) /
        SDL_CAPTURE_ROW_ALIGNMENT * SDL_CAPTURE_ROW_ALIGNMENT
    if int(height) > math.max(int) / pitch_bytes {
        return {}
    }
    transfer_bytes := pitch_bytes * int(height)
    return {
        pitch_bytes = pitch_bytes,
        transfer_bytes = transfer_bytes,
        valid = transfer_bytes <= int(math.max(u32)),
    }
}

// sdl_capture_copy_rgba8 normalizes padded top-left rows into tight storage.
sdl_capture_copy_rgba8 :: proc(
    destination: []u8, source: rawptr,
    width, height, source_pitch: int) -> bool {
    if source == nil || width <= 0 || height <= 0 ||
        width > math.max(int) / 4 {
        return false
    }
    row_bytes := width * 4
    if source_pitch < row_bytes || height > math.max(int) / source_pitch ||
        len(destination) != row_bytes * height {
        return false
    }
    source_bytes := (cast([^]u8)source)[:source_pitch * height]
    for row in 0..<height {
        copy(destination[row * row_bytes:][:row_bytes],
            source_bytes[row * source_pitch:][:row_bytes])
    }
    return true
}

// sdl_capture_wait waits for one submitted capture fence through SDL.
sdl_capture_wait :: proc(
    _: rawptr, device: ^sdl.GPUDevice, fence: ^sdl.GPUFence) -> bool {
    fences: [1]^sdl.GPUFence = {fence}
    return sdl.WaitForGPUFences(device, true, raw_data(fences[:]), len(fences))
}

// sdl_capture_map maps one completed download transfer through SDL.
sdl_capture_map :: proc(
    _: rawptr, device: ^sdl.GPUDevice,
    transfer: ^sdl.GPUTransferBuffer) -> rawptr {
    return sdl.MapGPUTransferBuffer(device, transfer, false)
}

// sdl_capture_unmap unmaps one completed download transfer through SDL.
sdl_capture_unmap :: proc(
    _: rawptr, device: ^sdl.GPUDevice, transfer: ^sdl.GPUTransferBuffer) {
    sdl.UnmapGPUTransferBuffer(device, transfer)
}

// sdl_capture_release_fence releases one submitted capture fence through SDL.
sdl_capture_release_fence :: proc(
    _: rawptr, device: ^sdl.GPUDevice, fence: ^sdl.GPUFence) {
    sdl.ReleaseGPUFence(device, fence)
}

// sdl_capture_complete normalizes one submitted download and releases completion state.
sdl_capture_complete :: proc(
    completion: Sdl_Capture_Completion,
    operations: Sdl_Capture_Completion_Operations) -> bool {
    if completion.fence == nil || operations.wait == nil ||
        operations.map_transfer == nil ||
        operations.unmap == nil || operations.release_fence == nil {
        return false
    }
    defer operations.release_fence(
        operations.user_data, completion.device, completion.fence)
    wait_started_at := sdl_time_ticks()
    if !operations.wait(
        operations.user_data, completion.device, completion.fence) {
        return false
    }
    wait_finished_at := sdl_time_ticks()
    mapped := operations.map_transfer(
        operations.user_data, completion.device, completion.transfer)
    if mapped == nil {
       return false
    }
    defer operations.unmap(
        operations.user_data, completion.device, completion.transfer)
    copied := sdl_capture_copy_rgba8(
        completion.destination, mapped, completion.width,
        completion.height, completion.source_pitch)
    if completion.timing != nil {
        completion.timing^.fence_wait_ns = wait_finished_at - wait_started_at
        completion.timing^.map_copy_ns = sdl_time_ticks() - wait_finished_at
    }
    return copied
}

// sdl_capture_submit_scene records and submits one owned-target download.
sdl_capture_submit_scene :: proc(
    platform: ^Sdl_Platform, transfer: ^sdl.GPUTransferBuffer,
    layout: Sdl_Capture_Transfer_Layout) -> ^sdl.GPUFence {
    command_buffer := sdl.AcquireGPUCommandBuffer(platform^.device)
    if command_buffer == nil {
       return nil
    }
    copy_pass := sdl.BeginGPUCopyPass(command_buffer)
    if copy_pass == nil {
        _ = sdl.CancelGPUCommandBuffer(command_buffer)
        return nil
    }
    sdl.DownloadFromGPUTexture(copy_pass, {
        texture = platform^.scene_target,
        w = platform^.scene_width,
        h = platform^.scene_height,
        d = 1,
    }, {
        transfer_buffer = transfer,
        pixels_per_row = u32(layout.pitch_bytes / 4),
        rows_per_layer = platform^.scene_height,
    })
    sdl.EndGPUCopyPass(copy_pass)
    return sdl.SubmitGPUCommandBufferAndAcquireFence(command_buffer)
}

// sdl_platform_read_scene_rgba8 synchronously copies the owned scene target.
sdl_platform_read_scene_rgba8 :: proc(
    platform: ^Sdl_Platform, destination: []u8,
    timing: ^Sdl_Capture_Timing = nil) -> bool {
    if platform == nil || platform^.device == nil || platform^.scene_target == nil {
        return false
    }
    layout := sdl_capture_transfer_layout(
        platform^.scene_width, platform^.scene_height)
    if !layout.valid {
       return false
    }
    row_bytes := int(platform^.scene_width) * 4
    if len(destination) != row_bytes * int(platform^.scene_height) {
       return false
    }
    transfer := sdl.CreateGPUTransferBuffer(platform^.device, {
        usage = .DOWNLOAD,
        size = u32(layout.transfer_bytes),
    })
    if transfer == nil {
       return false
    }
    defer sdl.ReleaseGPUTransferBuffer(platform^.device, transfer)
    fence := sdl_capture_submit_scene(platform, transfer, layout)
    if fence == nil {
       return false
    }
    return sdl_capture_complete({
        device = platform^.device,
        transfer = transfer,
        fence = fence,
        destination = destination,
        width = int(platform^.scene_width),
        height = int(platform^.scene_height),
        source_pitch = layout.pitch_bytes,
        timing = timing,
    }, SDL_CAPTURE_COMPLETION_OPERATIONS)
}

// sdl_platform_save_png persists borrowed top-left RGBA8 rows through SDL core.
sdl_platform_save_png :: proc(
    pixels: []u8, width, height, pitch_bytes: int, path: cstring) -> bool {
    if len(pixels) == 0 || width <= 0 || height <= 0 || path == nil ||
        width > int(math.max(i32)) || height > int(math.max(i32)) ||
        width > math.max(int) / 4 || pitch_bytes < width * 4 ||
        pitch_bytes > int(math.max(i32)) ||
        height > math.max(int) / pitch_bytes ||
        len(pixels) < pitch_bytes * height {
        return false
    }
    surface := sdl.CreateSurfaceFrom(
        i32(width), i32(height), .RGBA32, raw_data(pixels), i32(pitch_bytes))
    if surface == nil {
        log.errorf("sdl_capture_surface_failed error=%s", sdl.GetError())
        return false
    }
    defer sdl.DestroySurface(surface)
    started_at := sdl_time_ticks()
    if !sdl.SavePNG(surface, path) {
        log.errorf("sdl_capture_png_failed error=%s", sdl.GetError())
        return false
    }
    log.infof("sdl_capture_png width=%d height=%d elapsed_ns=%d",
        width, height, sdl_time_ticks() - started_at)
    return true
}

// sdl_platform_destroy_gpu releases admitted GPU resources in owner order.
sdl_platform_destroy_gpu :: proc(platform: ^Sdl_Platform) {
    if platform^.device == nil {
       return
    }
    if !sdl.WaitForGPUIdle(platform^.device) {
        log.errorf("sdl_gpu_idle_failed error=%s", sdl.GetError())
    }
    sdl_scene_targets_release(platform^.device, platform^.scene_target,
        platform^.multisample_target)
    if platform^.window_claimed {
        sdl.ReleaseWindowFromGPUDevice(platform^.device, platform^.window)
    }
    sdl.DestroyGPUDevice(platform^.device)
}

// sdl_platform_destroy releases all admitted native resources in reverse order.
sdl_platform_destroy :: proc(platform: ^Sdl_Platform) {
    if platform == nil {
        return
    }
    sdl_contrast_native_destroy(&platform^.contrast)
    diagnostics := platform^.input_diagnostics
    log.infof(
        "sdl_input_summary keys=%d unmapped=%d text_runes=%d commits=%d " +
        "preedit=%d invalid_text=%d oversized_text=%d unowned_text=%d " +
        "buttons=%d " +
        "wheels=%d focus=%d overflows=%d",
        diagnostics.key_events, diagnostics.unmapped_key_events,
        diagnostics.text_runes, diagnostics.text_commits,
        diagnostics.text_preedit_events, diagnostics.invalid_text_events,
        diagnostics.oversized_text_events, diagnostics.unowned_text_events,
        diagnostics.button_events, diagnostics.wheel_events,
        diagnostics.focus_events, diagnostics.event_overflows)
    if platform^.text_input_active && platform^.window != nil {
        _ = sdl.StopTextInput(platform^.window)
    }
    when ODIN_OS == .Linux {
        sdl_platform_destroy_linux_accessibility(platform)
    } else when ODIN_OS == .Darwin {
        native_accessibility.macos_adapter_destroy(&platform^.accessibility)
    } else when ODIN_OS == .Windows {
        native_accessibility.windows_adapter_destroy(&platform^.accessibility)
    }
    sdl_platform_destroy_gpu(platform)
    if platform^.window != nil {
        sdl_platform_destroy_cursors(platform)
        sdl.DestroyWindow(platform^.window)
    }
    platform^ = {}
}

// sdl_platform_destroy_linux_accessibility dispatches only the selected Linux owner.
sdl_platform_destroy_linux_accessibility :: proc(platform: ^Sdl_Platform) {
    when ODIN_OS == .Linux {
        owner := &platform^.accessibility
        if native_accessibility.adapter_provider(owner) == .Gio {
            native_accessibility.adapter_destroy_provider(owner)
        } else {
            native_accessibility.unix_adapter_destroy(owner)
        }
    }
}

// sdl_platform_service_accessibility retains and forwards native host focus.
sdl_platform_service_accessibility :: proc(
    platform: ^Sdl_Platform, focused: bool) {
    if platform == nil {
        return
    }
    platform^.window_focused = focused
    when ODIN_OS == .Linux {
        if !sdl_platform_linux_accessibility_active(platform) {
            return
        }
        width := f64(platform^.metrics.logical_width)
        height := f64(platform^.metrics.logical_height)
        if string(sdl.GetCurrentVideoDriver()) != "x11" {
            return
        }
        x, y: i32
        if !sdl.GetWindowPosition(platform^.window, &x, &y) {
            return
        }
        native_accessibility.unix_adapter_set_root_bounds(&platform^.accessibility, {
            x0 = f64(x),
            y0 = f64(y),
            x1 = f64(x) + width,
            y1 = f64(y) + height,
        }, {
            x0 = f64(x),
            y0 = f64(y),
            x1 = f64(x) + width,
            y1 = f64(y) + height,
        })
    } else when ODIN_OS == .Darwin {
        native_accessibility.macos_adapter_update_focus(
            &platform^.accessibility, focused)
    }
}

// sdl_platform_linux_accessibility_active services direct startup and gates legacy focus.
sdl_platform_linux_accessibility_active :: proc(platform: ^Sdl_Platform) -> bool {
    when ODIN_OS == .Linux {
        owner := &platform^.accessibility
        native_accessibility.adapter_provider_service(owner)
        return native_accessibility.adapter_provider(owner) != .Gio &&
            owner^.native != nil
    }
    return false
}

// sdl_platform_cocoa_window returns SDL's borrowed NSWindow property.
sdl_platform_cocoa_window :: proc(platform: ^Sdl_Platform) -> rawptr {
    when ODIN_OS == .Darwin {
        if platform == nil || platform^.window == nil {
           return nil
        }
        properties := sdl.GetWindowProperties(platform^.window)
        if properties == 0 {
           return nil
        }
        return sdl.GetPointerProperty(
            properties, sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil)
    }
    return nil
}

// sdl_platform_win32_hwnd returns SDL's borrowed HWND property.
sdl_platform_win32_hwnd :: proc(window: ^sdl.Window) -> rawptr {
    when ODIN_OS == .Windows {
        if window == nil {
           return nil
        }
        properties := sdl.GetWindowProperties(window)
        if properties == 0 {
           return nil
        }
        return sdl.GetPointerProperty(
            properties, sdl.PROP_WINDOW_WIN32_HWND_POINTER, nil)
    }
    return nil
}

// sdl_windows_native_hwnd resolves the borrowed handle after SDL window creation.
sdl_windows_native_hwnd :: proc(_: rawptr, window: ^sdl.Window) -> rawptr {
    return sdl_platform_win32_hwnd(window)
}

// sdl_windows_native_publish attaches or updates the HWND subclassing adapter.
sdl_windows_native_publish :: proc(
    _: rawptr, owner: ^native_accessibility.Adapter, hwnd: rawptr,
    input: Sdl_Accessibility_Tree_Input) -> bool {
    when ODIN_OS == .Windows {
        return native_accessibility.windows_adapter_publish_controls(
            owner, hwnd, input)
    }
    return false
}

// sdl_windows_native_show makes one successfully created SDL window visible.
sdl_windows_native_show :: proc(_: rawptr, window: ^sdl.Window) -> bool {
    when ODIN_OS == .Windows {return sdl.ShowWindow(window)}
    return false
}

// sdl_platform_windows_publish_with_operations admits before one show attempt.
sdl_platform_windows_publish_with_operations :: proc(
    platform: ^Sdl_Platform, input: Sdl_Accessibility_Tree_Input,
    operations: Sdl_Windows_Accessibility_Operations) -> bool {
    if platform == nil || platform^.window == nil {
       return false
    }
    if platform^.accessibility_admission_attempted {
        if platform^.accessibility.native == nil {
           return false
        }
        return operations.publish(operations.user_data,
            &platform^.accessibility, nil, input)
    }
    platform^.accessibility_admission_attempted = true
    hwnd := operations.hwnd(operations.user_data, platform^.window)
    published := operations.publish(operations.user_data,
        &platform^.accessibility, hwnd, input)
    if !platform^.window_show_attempted {
        platform^.window_show_attempted = true
        platform^.window_shown = operations.show(
            operations.user_data, platform^.window)
    }
    return published
}

// sdl_platform_publish_accessibility_controls publishes one complete control tree.
sdl_platform_publish_accessibility_controls :: proc(
    platform: ^Sdl_Platform,
    input: Sdl_Accessibility_Tree_Input) -> bool {
    if platform == nil {
       return false
    }
    when ODIN_OS == .Linux {
        owner := &platform^.accessibility
        if native_accessibility.adapter_provider(owner) == .Gio {
            if !native_accessibility.adapter_publish_controls(owner, input) {
                return false
            }
            if !owner^.gio_started && !owner^.provider_failed {
                _ = native_accessibility.adapter_start_gio(owner)
            }
            return true
        }
        native_accessibility.adapter_provider_lock(owner)
        return native_accessibility.unix_adapter_publish_controls(
            owner, input)
    } else when ODIN_OS == .Darwin {
        return native_accessibility.macos_adapter_publish_controls(
            &platform^.accessibility, &platform^.accessibility_process_state,
            sdl_platform_cocoa_window(platform), input)
    } else when ODIN_OS == .Windows {
        return sdl_platform_windows_publish_with_operations(
            platform, input, SDL_WINDOWS_ACCESSIBILITY_OPERATIONS)
    }
    return true
}

// sdl_platform_drain_accessibility_action returns one validated native request.
sdl_platform_drain_accessibility_action :: proc(
    platform: ^Sdl_Platform,
    destination: ^Sdl_Accessibility_Action) -> Sdl_Accessibility_Action_Status {
    if platform == nil {
       return .Closing
    }
    when ODIN_OS == .Linux {
        if native_accessibility.adapter_provider(&platform^.accessibility) == .Gio {
            return native_accessibility.adapter_drain_action(
                &platform^.accessibility, destination)
        }
        return native_accessibility.unix_adapter_drain_action(
            &platform^.accessibility, destination)
    } else when ODIN_OS == .Darwin {
        return native_accessibility.macos_adapter_drain_action(
            &platform^.accessibility, destination)
    } else when ODIN_OS == .Windows {
        return native_accessibility.windows_adapter_drain_action(
            &platform^.accessibility, destination)
    }
    return .Empty
}

// sdl_platform_select_accessibility_provider selects one export before admission.
sdl_platform_select_accessibility_provider :: proc(
    platform: ^Sdl_Platform, provider: Sdl_Accessibility_Provider) -> bool {
    if platform == nil {
        return false
    }
    return native_accessibility.adapter_select_provider(
        &platform^.accessibility, provider)
}

// sdl_platform_accessibility_provider resolves explicit selection, environment, or default.
sdl_platform_accessibility_provider :: proc(
    provider: Sdl_Accessibility_Provider) -> Sdl_Accessibility_Provider {
    if provider != .Default {
        return provider
    }
    when ODIN_OS == .Linux {
        storage: [32]u8
        value, error := os.lookup_env(storage[:], "EUCLID_ACCESSIBILITY_PROVIDER")
        if error != nil || len(value) == 0 {
            return .Gio
        }
        parsed, valid := sdl_accessibility_provider_value(value)
        if valid {
            return parsed
        }
        log.warn("sdl_accessibility_provider_invalid")
        return .Gio
    }
    return .Accesskit
}

// sdl_accessibility_provider_value parses explicit Linux provider vocabulary.
sdl_accessibility_provider_value :: proc(
    value: string) -> (Sdl_Accessibility_Provider, bool) {
    if value == "accesskit" {
        return .Accesskit, true
    }
    if value == "gio" {
        return .Gio, true
    }
    return native_accessibility.adapter_default_provider(), false
}

// sdl_platform_configure_accessibility copies optional direct-bus setup without SDL I/O.
sdl_platform_configure_accessibility :: proc(
    platform: ^Sdl_Platform, options: Sdl_Platform_Options) {
    if platform == nil {
        return
    }
    provider := sdl_platform_accessibility_provider(options.accessibility_provider)
    if !sdl_platform_select_accessibility_provider(platform, provider) {
        log.warn("sdl_accessibility_provider_unavailable")
        _ = sdl_platform_select_accessibility_provider(platform, .Accesskit)
    }
    when ODIN_OS == .Linux {
        if options.title != nil {
            title := string(options.title)
            owner := &platform^.accessibility
            owner^.gio_window_name_length = min(len(title), len(owner^.gio_window_name))
            copy(owner^.gio_window_name[:],
                transmute([]u8)title[:owner^.gio_window_name_length])
        }
        if len(options.accessibility_address) > 0 {
            if !native_accessibility.adapter_set_gio_address(
                &platform^.accessibility, options.accessibility_address) {
                log.warn("sdl_accessibility_address_invalid")
            }
            return
        }
        storage: [native_accessibility.ADAPTER_GIO_ADDRESS_CAPACITY]u8
        address, error := os.lookup_env(storage[:], "AT_SPI_BUS_ADDRESS")
        if error == nil && len(address) > 0 {
            _ = native_accessibility.adapter_set_gio_address(
                &platform^.accessibility, address)
        }
    }
}

// sdl_platform_admit_gpu creates, claims, and configures the native GPU device.
sdl_platform_admit_gpu :: proc(
    platform: ^Sdl_Platform, vsync: bool) -> (sdl.GPUPresentMode, bool) {
    if !sdl.GPUSupportsShaderFormats(SDL_GPU_SHADER_FORMAT, SDL_GPU_DRIVER) {
        return {}, false
    }
    platform^.device = sdl.CreateGPUDevice(
        SDL_GPU_SHADER_FORMAT, true, SDL_GPU_DRIVER)
    if platform^.device == nil ||
       !sdl.ClaimWindowForGPUDevice(platform^.device, platform^.window) {
        return {}, false
    }
    platform^.window_claimed = true
    present_mode := sdl.GPUPresentMode.VSYNC
    if !vsync && sdl.WindowSupportsGPUPresentMode(
        platform^.device, platform^.window, .IMMEDIATE) {
        present_mode = .IMMEDIATE
    }
    configured := sdl.SetGPUSwapchainParameters(
        platform^.device, platform^.window, .SDR, present_mode)
    return present_mode, configured
}

// sdl_platform_log_ready records the admitted runtime and presentation contract.
sdl_platform_log_ready :: proc(
    platform: ^Sdl_Platform, present_mode: sdl.GPUPresentMode) {
    log.infof(
        "sdl_platform_ready version=%d video=%s gpu_driver=%s shader_formats=%v " +
        "swapchain_format=%d present_mode=%d samples=%d logical=%dx%d " +
        "window=%dx%d pixels=%dx%d pixel_density=%f display_scale=%f " +
        "content_scale=%f",
        sdl.GetVersion(), sdl.GetCurrentVideoDriver(),
        sdl.GetGPUDeviceDriver(platform^.device),
        sdl.GetGPUShaderFormats(platform^.device),
        sdl.GetGPUSwapchainTextureFormat(platform^.device, platform^.window),
        present_mode, sdl_scene_sample_count_value(platform^.sample_count),
        platform^.metrics.logical_width,
        platform^.metrics.logical_height, platform^.metrics.window_width,
        platform^.metrics.window_height, platform^.metrics.pixel_width,
        platform^.metrics.pixel_height, platform^.metrics.pixel_density,
        platform^.metrics.display_scale, platform^.metrics.content_scale)
}

// Return the claimed window's swapchain format for the final presentation pipeline.
sdl_platform_swapchain_format :: proc(
    platform: ^Sdl_Platform) -> sdl.GPUTextureFormat {
    return sdl.GetGPUSwapchainTextureFormat(platform^.device, platform^.window)
}

// sdl_platform_window_flags selects platform-specific initial visibility.
sdl_platform_window_flags :: proc(options: Sdl_Platform_Options) -> sdl.WindowFlags {
    flags: sdl.WindowFlags = {.HIGH_PIXEL_DENSITY}
    if options.resizable {
       flags += {.RESIZABLE}
    }
    when ODIN_OS == .Windows {flags += {.HIDDEN}}
    return flags
}

// sdl_platform_admit_window creates the native high-density application window.
sdl_platform_admit_window :: proc(
    platform: ^Sdl_Platform, options: Sdl_Platform_Options) -> bool {
    content_scale := sdl_primary_content_scale()
    window_width := sdl_startup_extent(options.width, content_scale)
    window_height := sdl_startup_extent(options.height, content_scale)
    platform^.window = sdl.CreateWindow(
        options.title, i32(window_width), i32(window_height),
        sdl_platform_window_flags(options))
    return platform^.window != nil
}

// sdl_platform_create initializes one native GPU window and owned scene target.
sdl_platform_create :: proc(
    platform: ^Sdl_Platform, options: Sdl_Platform_Options) -> bool {
    if platform == nil || options.width <= 0 || options.height <= 0 ||
       !sdl.Init({.VIDEO, .EVENTS}) {
        return false
    }
    sdl_platform_configure_accessibility(platform, options)
    if !sdl_platform_admit_window(platform, options) {
        sdl_platform_destroy(platform)
        return false
    }
    if !sdl_platform_admit_cursors(platform) {
        sdl_platform_destroy(platform)
        return false
    }
    present_mode, gpu_ready := sdl_platform_admit_gpu(platform, options.vsync)
    if !gpu_ready {
        sdl_platform_destroy(platform)
        return false
    }
    platform^.sample_count = sdl_scene_sample_count(
        platform^.device, options.antialiasing)
    platform^.resize_pending = true
    if !sdl_platform_refresh_target(platform) {
        sdl_platform_destroy(platform)
        return false
    }
    platform^.window_focused =
        .INPUT_FOCUS in sdl.GetWindowFlags(platform^.window)
    sdl_platform_log_ready(platform, present_mode)
    return true
}
