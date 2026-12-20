package native

import "core:c"
import "core:os"
import color "../../core/color"
import geometry "../../core/geometry"
import image "vendor:sdl3/image"
import sdl "vendor:sdl3"

UI_ICON_RASTER_SIZES :: [3]int{24, 48, 128}
UI_ICON_TILE_PADDING :: 4
UI_ICON_MAX_RASTER_SIZE :: 128
UI_ICON_TILE_SIZE :: UI_ICON_MAX_RASTER_SIZE + UI_ICON_TILE_PADDING * 2
UI_ICON_ATLAS_COLUMNS :: 4

Ui_Icon :: enum u8 {
    Eye,
    Eye_Off,
    Refresh_Cw,
    Play,
    Pause,
    Fast_Forward,
    Skip_Forward,
    Star,
    Star_Filled,
    Ellipsis_Vertical,
    Mouse_Pointer_Two,
    Scroll_Text,
    Library,
    Share,
    Settings,
    Video,
    Video_Off,
    Save,
    Pen,
    X,
}

UI_ICON_COUNT :: len(Ui_Icon)
UI_ICON_RASTER_TIER_COUNT :: len(UI_ICON_RASTER_SIZES)
UI_ICON_ATLAS_TILE_COUNT :: UI_ICON_COUNT * UI_ICON_RASTER_TIER_COUNT
UI_ICON_ATLAS_ROWS :: (UI_ICON_ATLAS_TILE_COUNT + UI_ICON_ATLAS_COLUMNS - 1) /
    UI_ICON_ATLAS_COLUMNS
UI_ICON_ATLAS_WIDTH :: UI_ICON_ATLAS_COLUMNS * UI_ICON_TILE_SIZE
UI_ICON_ATLAS_HEIGHT :: UI_ICON_ATLAS_ROWS * UI_ICON_TILE_SIZE
UI_ICON_RASTER_BYTE_COUNT :: UI_ICON_MAX_RASTER_SIZE * UI_ICON_MAX_RASTER_SIZE * 4
UI_ICON_ATLAS_BYTE_COUNT :: UI_ICON_ATLAS_WIDTH * UI_ICON_ATLAS_HEIGHT * 4

Ui_Icon_Raster_Tier :: enum u8 {
    Px24,
    Px48,
    Px128,
}

// Ui_Icon_Atlas owns one synchronously uploaded display texture.
Ui_Icon_Atlas :: struct {
    texture: Sampled_Texture,
    ready: bool,
}

// ui_icon_raster_size returns the fixed source dimensions for one tier.
ui_icon_raster_size :: proc(tier: Ui_Icon_Raster_Tier) -> int {
    switch tier {
    case .Px24:
        return UI_ICON_RASTER_SIZES[0]
    case .Px48:
        return UI_ICON_RASTER_SIZES[1]
    case .Px128:
        return UI_ICON_RASTER_SIZES[2]
    }
    return UI_ICON_MAX_RASTER_SIZE
}

// ui_icon_atlas_uv returns one centered raster tier within its padded tile.
ui_icon_atlas_uv :: proc(
    icon: Ui_Icon, tier: Ui_Icon_Raster_Tier) -> geometry.Rectangle {
    tile_index := int(tier) * UI_ICON_COUNT + int(icon)
    column := tile_index % UI_ICON_ATLAS_COLUMNS
    row := tile_index / UI_ICON_ATLAS_COLUMNS
    raster_size := ui_icon_raster_size(tier)
    raster_offset := (UI_ICON_MAX_RASTER_SIZE - raster_size) / 2
    return {
        x = f32(column * UI_ICON_TILE_SIZE + UI_ICON_TILE_PADDING + raster_offset) /
            f32(UI_ICON_ATLAS_WIDTH),
        y = f32(row * UI_ICON_TILE_SIZE + UI_ICON_TILE_PADDING + raster_offset) /
            f32(UI_ICON_ATLAS_HEIGHT),
        width = f32(raster_size) / f32(UI_ICON_ATLAS_WIDTH),
        height = f32(raster_size) / f32(UI_ICON_ATLAS_HEIGHT),
    }
}

// ui_icon_atlas_decode_png converts one sized PNG into caller-owned RGBA8 bytes.
ui_icon_atlas_decode_png :: proc(
    encoded, pixels: []u8, raster_size: int) -> bool {
    if len(encoded) == 0 || raster_size <= 0 ||
        raster_size > UI_ICON_MAX_RASTER_SIZE ||
        len(pixels) < raster_size * raster_size * 4 {
        return false
    }
    stream := sdl.IOFromConstMem(raw_data(encoded), uint(len(encoded)))
    if stream == nil {
        return false
    }
    surface := image.LoadTyped_IO(stream, true, "PNG")
    if surface == nil {
        return false
    }
    defer sdl.DestroySurface(surface)
    if int(surface.w) != raster_size ||
        int(surface.h) != raster_size || surface.pixels == nil ||
        surface.pitch <= 0 {
        return false
    }
    return sdl.ConvertPixels(
        surface.w, surface.h, surface.format, surface.pixels, surface.pitch,
        .RGBA32, raw_data(pixels), c.int(raster_size * 4))
}

// ui_icon_atlas_pack_icon places one raster's white coverage into its padded tile.
ui_icon_atlas_pack_icon :: proc(
    atlas_pixels, icon_pixels: []u8,
    icon: Ui_Icon, tier: Ui_Icon_Raster_Tier) -> bool {
    raster_size := ui_icon_raster_size(tier)
    if len(atlas_pixels) != UI_ICON_ATLAS_BYTE_COUNT ||
        len(icon_pixels) < raster_size * raster_size * 4 {
        return false
    }
    tile_index := int(tier) * UI_ICON_COUNT + int(icon)
    tile_x := (tile_index % UI_ICON_ATLAS_COLUMNS) * UI_ICON_TILE_SIZE
    tile_y := (tile_index / UI_ICON_ATLAS_COLUMNS) * UI_ICON_TILE_SIZE
    raster_offset := (UI_ICON_MAX_RASTER_SIZE - raster_size) / 2
    for y in 0..<raster_size {
        for x in 0..<raster_size {
            source := (y * raster_size + x) * 4
            destination := ((tile_y + UI_ICON_TILE_PADDING + raster_offset + y) *
                UI_ICON_ATLAS_WIDTH + tile_x +
                UI_ICON_TILE_PADDING + raster_offset + x) * 4
            atlas_pixels[destination] = 255
            atlas_pixels[destination + 1] = 255
            atlas_pixels[destination + 2] = 255
            atlas_pixels[destination + 3] = icon_pixels[source + 3]
        }
    }
    return true
}

// ui_icon_atlas_build_pixels decodes each fixed PNG into its padded atlas tile.
ui_icon_atlas_build_pixels :: proc(
    paths: [UI_ICON_RASTER_TIER_COUNT][UI_ICON_COUNT]string,
    atlas_pixels, icon_pixels: []u8) -> bool {
    if len(atlas_pixels) != UI_ICON_ATLAS_BYTE_COUNT ||
        len(icon_pixels) != UI_ICON_RASTER_BYTE_COUNT {
        return false
    }
    for byte in 0..<len(atlas_pixels) {
        atlas_pixels[byte] = 0
    }
    for tier in Ui_Icon_Raster_Tier {
        raster_size := ui_icon_raster_size(tier)
        for icon in Ui_Icon {
            encoded, read_error := os.read_entire_file(
                paths[int(tier)][int(icon)], context.temp_allocator)
            if read_error != nil ||
                !ui_icon_atlas_decode_png(encoded, icon_pixels, raster_size) ||
                !ui_icon_atlas_pack_icon(atlas_pixels, icon_pixels, icon, tier) {
                return false
            }
        }
    }
    return true
}

// ui_icon_atlas_upload creates and synchronously uploads one candidate texture.
ui_icon_atlas_upload :: proc(
    platform: ^Sdl_Platform, runtime: ^Sdl_Draw_Runtime,
    atlas_pixels: []u8) -> (Sampled_Texture, bool) {
    candidate := sdl_sampled_texture_create(
        platform, u32(UI_ICON_ATLAS_WIDTH), u32(UI_ICON_ATLAS_HEIGHT))
    if !sampled_texture_is_valid(candidate) {
        return {}, false
    }
    if !texture_operation_enqueue_upload(
        &runtime^.texture_operations, {
            kind = .Create,
            texture = candidate,
            format = .Rgba8,
            source = atlas_pixels,
            identity = 1,
            generation = 1,
        }) {
        sdl_sampled_texture_release(platform, &candidate)
        return {}, false
    }
    if !sdl_draw_submit_texture_operations(platform, runtime) {
        return {}, false
    }
    return candidate, true
}

// ui_icon_atlas_initialize decodes fixed packaged PNGs and publishes one texture.
ui_icon_atlas_initialize :: proc(
    platform: ^Sdl_Platform, runtime: ^Sdl_Draw_Runtime,
    paths: [UI_ICON_RASTER_TIER_COUNT][UI_ICON_COUNT]string,
    atlas: ^Ui_Icon_Atlas) -> bool {
    if platform == nil || runtime == nil || atlas == nil || atlas^.ready {
        return false
    }
    atlas_pixels, atlas_error := make(
        []u8, UI_ICON_ATLAS_BYTE_COUNT, context.temp_allocator)
    if atlas_error != nil {
        return false
    }
    icon_pixels, icon_error := make(
        []u8, UI_ICON_RASTER_BYTE_COUNT, context.temp_allocator)
    if icon_error != nil ||
       !ui_icon_atlas_build_pixels(paths, atlas_pixels, icon_pixels) {
        return false
    }
    candidate, uploaded := ui_icon_atlas_upload(platform, runtime, atlas_pixels)
    if !uploaded {
        return false
    }
    atlas^.texture = candidate
    atlas^.ready = true
    return true
}

// ui_icon_atlas_release retires the display-owned atlas before device teardown.
ui_icon_atlas_release :: proc(
    atlas: ^Ui_Icon_Atlas, device: ^sdl.GPUDevice) {
    if atlas == nil || device == nil || atlas^.texture.handle == nil {
        return
    }
    sdl.ReleaseGPUTexture(device, cast(^sdl.GPUTexture)atlas^.texture.handle)
    atlas^ = {}
}

// ui_icon_atlas_raster_tier selects the closest raster to physical draw size.
ui_icon_atlas_raster_tier :: proc(
    encoder: ^Draw_Encoder, rectangle: geometry.Rectangle) -> Ui_Icon_Raster_Tier {
    if encoder == nil || encoder^.logical_extent.x <= 0 ||
        encoder^.logical_extent.y <= 0 {
        return .Px128
    }
    scale_x := f32(encoder^.physical_extent.x) / encoder^.logical_extent.x
    scale_y := f32(encoder^.physical_extent.y) / encoder^.logical_extent.y
    physical_size := min(rectangle.width * scale_x, rectangle.height * scale_y)
    if physical_size < 36 {
        return .Px24
    }
    if physical_size < 88 {
        return .Px48
    }
    return .Px128
}

// draw_encoder_ui_icon records one physical-size-matched tinted atlas quad.
draw_encoder_ui_icon :: proc(
    encoder: ^Draw_Encoder, atlas: Ui_Icon_Atlas, icon: Ui_Icon,
    rectangle: geometry.Rectangle, tint: color.Color_RGBA8) -> bool {
    if !atlas.ready || !sampled_texture_is_valid(atlas.texture) {
        return false
    }
    tier := ui_icon_atlas_raster_tier(encoder, rectangle)
    return draw_encoder_texture_quad(
        encoder, rectangle, ui_icon_atlas_uv(icon, tier), tint, {
            texture = atlas.texture.handle,
            sampler = .Linear,
        })
}
