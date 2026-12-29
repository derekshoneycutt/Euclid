#+test
package native

import os "core:os"
import testing "core:testing"
import geometry "../../core/geometry"

// Verify atlas UVs select distinct in-bounds tiles with complete raster coverage.
@(test)
ui_icon_atlas_uvs_fit_unique_tiles :: proc(t: ^testing.T) {
    for tier in Ui_Icon_Raster_Tier {
        for icon in Ui_Icon {
            uv := ui_icon_atlas_uv(icon, tier)
            tile_index := int(tier) * UI_ICON_COUNT + int(icon)
            raster_size := ui_icon_raster_size(tier)
            raster_offset := (UI_ICON_MAX_RASTER_SIZE - raster_size) / 2
            expected_x := f32(
                (tile_index % UI_ICON_ATLAS_COLUMNS) * UI_ICON_TILE_SIZE +
                UI_ICON_TILE_PADDING + raster_offset) / f32(UI_ICON_ATLAS_WIDTH)
            expected_y := f32(
                (tile_index / UI_ICON_ATLAS_COLUMNS) * UI_ICON_TILE_SIZE +
                UI_ICON_TILE_PADDING + raster_offset) / f32(UI_ICON_ATLAS_HEIGHT)
            testing.expect_value(t, uv.x, expected_x)
            testing.expect_value(t, uv.y, expected_y)
            testing.expect_value(t, uv.width, f32(raster_size) /
                f32(UI_ICON_ATLAS_WIDTH))
            testing.expect(t, uv.x + uv.width <= 1 && uv.y + uv.height <= 1)
        }
    }
}

// Verify raster selection tracks physical output size, including HiDPI scale.
@(test)
ui_icon_atlas_selects_raster_for_physical_size :: proc(t: ^testing.T) {
    encoder: Draw_Encoder = {
        logical_extent = {100, 100},
        physical_extent = {200, 200},
    }
    small_rect: geometry.Rectangle = {
        width = 11,
        height = 11,
    }
    medium_rect: geometry.Rectangle = {
        width = 20,
        height = 20,
    }
    large_rect: geometry.Rectangle = {
        width = 50,
        height = 50,
    }
    testing.expect_value(t, ui_icon_atlas_raster_tier(
        &encoder, small_rect), Ui_Icon_Raster_Tier.Px24)
    testing.expect_value(t, ui_icon_atlas_raster_tier(
        &encoder, medium_rect), Ui_Icon_Raster_Tier.Px48)
    testing.expect_value(t, ui_icon_atlas_raster_tier(
        &encoder, large_rect), Ui_Icon_Raster_Tier.Px128)
}

// Verify atlas assembly retains alpha and writes white coverage inside padding.
@(test)
ui_icon_atlas_pack_preserves_alpha_and_padding :: proc(t: ^testing.T) {
    atlas_pixels, atlas_error := make([]u8, UI_ICON_ATLAS_BYTE_COUNT, context.allocator)
    testing.expect(t, atlas_error == nil)
    if atlas_error != nil {
        return
    }
    defer delete(atlas_pixels, context.allocator)
    icon_pixels, icon_error := make([]u8, UI_ICON_RASTER_BYTE_COUNT, context.allocator)
    testing.expect(t, icon_error == nil)
    if icon_error != nil {
        return
    }
    defer delete(icon_pixels, context.allocator)
    icon_pixels[3] = 73
    testing.expect(t, ui_icon_atlas_pack_icon(atlas_pixels, icon_pixels, .Eye, .Px128))
    tile_index := int(Ui_Icon_Raster_Tier.Px128) * UI_ICON_COUNT + int(Ui_Icon.Eye)
    pixel := ((tile_index / UI_ICON_ATLAS_COLUMNS * UI_ICON_TILE_SIZE +
        UI_ICON_TILE_PADDING) * UI_ICON_ATLAS_WIDTH +
        tile_index % UI_ICON_ATLAS_COLUMNS * UI_ICON_TILE_SIZE +
        UI_ICON_TILE_PADDING) * 4
    testing.expect_value(t, atlas_pixels[pixel], u8(255))
    testing.expect_value(t, atlas_pixels[pixel + 1], u8(255))
    testing.expect_value(t, atlas_pixels[pixel + 2], u8(255))
    testing.expect_value(t, atlas_pixels[pixel + 3], u8(73))
    testing.expect_value(t, atlas_pixels[0], u8(0))
}

// Verify each eye export decodes at its corresponding atlas raster dimensions.
@(test)
ui_icon_atlas_decodes_eye_png :: proc(t: ^testing.T) {
    pixels, pixel_error := make([]u8, UI_ICON_RASTER_BYTE_COUNT, context.allocator)
    testing.expect(t, pixel_error == nil)
    if pixel_error != nil {
        return
    }
    defer delete(pixels, context.allocator)
    paths: [UI_ICON_RASTER_TIER_COUNT]string = {
        "assets/icons/lucide/1.91.0/png/24/eye.png",
        "assets/icons/lucide/1.91.0/png/48/eye.png",
        "assets/icons/lucide/1.91.0/png/eye.png",
    }
    for tier in Ui_Icon_Raster_Tier {
        raster_size := ui_icon_raster_size(tier)
        encoded, read_error := os.read_entire_file(paths[int(tier)], context.allocator)
        testing.expect(t, read_error == nil)
        if read_error != nil {
            return
        }
        testing.expect(t, ui_icon_atlas_decode_png(encoded, pixels, raster_size))
        delete(encoded, context.allocator)
    }
}

// Verify every Lucide raster tier decodes at all three fixed sizes.
@(test)
ui_icon_atlas_decodes_all_tier_pngs :: proc(t: ^testing.T) {
    paths: [UI_ICON_RASTER_TIER_COUNT][UI_ICON_COUNT]string = {
        {
            "assets/icons/lucide/1.91.0/png/24/eye.png",
            "assets/icons/lucide/1.91.0/png/24/eye-off.png",
            "assets/icons/lucide/1.91.0/png/24/refresh-cw.png",
            "assets/icons/lucide/1.91.0/png/24/play.png",
            "assets/icons/lucide/1.91.0/png/24/pause.png",
            "assets/icons/lucide/1.91.0/png/24/fast-forward.png",
            "assets/icons/lucide/1.91.0/png/24/skip-forward.png",
            "assets/icons/lucide/1.91.0/png/24/star.png",
            "assets/icons/lucide/1.91.0/png/24/star-filled.png",
            "assets/icons/lucide/1.91.0/png/24/ellipsis-vertical.png",
            "assets/icons/lucide/1.91.0/png/24/mouse-pointer-2.png",
            "assets/icons/lucide/1.91.0/png/24/scroll-text.png",
            "assets/icons/lucide/1.91.0/png/24/library.png",
            "assets/icons/lucide/1.91.0/png/24/share.png",
            "assets/icons/lucide/1.91.0/png/24/settings.png",
            "assets/icons/lucide/1.91.0/png/24/video.png",
            "assets/icons/lucide/1.91.0/png/24/video-off.png",
            "assets/icons/lucide/1.91.0/png/24/save.png",
            "assets/icons/lucide/1.91.0/png/24/pen.png",
            "assets/icons/lucide/1.91.0/png/24/x.png",
        },
        {
            "assets/icons/lucide/1.91.0/png/48/eye.png",
            "assets/icons/lucide/1.91.0/png/48/eye-off.png",
            "assets/icons/lucide/1.91.0/png/48/refresh-cw.png",
            "assets/icons/lucide/1.91.0/png/48/play.png",
            "assets/icons/lucide/1.91.0/png/48/pause.png",
            "assets/icons/lucide/1.91.0/png/48/fast-forward.png",
            "assets/icons/lucide/1.91.0/png/48/skip-forward.png",
            "assets/icons/lucide/1.91.0/png/48/star.png",
            "assets/icons/lucide/1.91.0/png/48/star-filled.png",
            "assets/icons/lucide/1.91.0/png/48/ellipsis-vertical.png",
            "assets/icons/lucide/1.91.0/png/48/mouse-pointer-2.png",
            "assets/icons/lucide/1.91.0/png/48/scroll-text.png",
            "assets/icons/lucide/1.91.0/png/48/library.png",
            "assets/icons/lucide/1.91.0/png/48/share.png",
            "assets/icons/lucide/1.91.0/png/48/settings.png",
            "assets/icons/lucide/1.91.0/png/48/video.png",
            "assets/icons/lucide/1.91.0/png/48/video-off.png",
            "assets/icons/lucide/1.91.0/png/48/save.png",
            "assets/icons/lucide/1.91.0/png/48/pen.png",
            "assets/icons/lucide/1.91.0/png/48/x.png",
        },
        {
            "assets/icons/lucide/1.91.0/png/eye.png",
            "assets/icons/lucide/1.91.0/png/eye-off.png",
            "assets/icons/lucide/1.91.0/png/refresh-cw.png",
            "assets/icons/lucide/1.91.0/png/play.png",
            "assets/icons/lucide/1.91.0/png/pause.png",
            "assets/icons/lucide/1.91.0/png/fast-forward.png",
            "assets/icons/lucide/1.91.0/png/skip-forward.png",
            "assets/icons/lucide/1.91.0/png/star.png",
            "assets/icons/lucide/1.91.0/png/star-filled.png",
            "assets/icons/lucide/1.91.0/png/ellipsis-vertical.png",
            "assets/icons/lucide/1.91.0/png/mouse-pointer-2.png",
            "assets/icons/lucide/1.91.0/png/scroll-text.png",
            "assets/icons/lucide/1.91.0/png/library.png",
            "assets/icons/lucide/1.91.0/png/share.png",
            "assets/icons/lucide/1.91.0/png/settings.png",
            "assets/icons/lucide/1.91.0/png/video.png",
            "assets/icons/lucide/1.91.0/png/video-off.png",
            "assets/icons/lucide/1.91.0/png/save.png",
            "assets/icons/lucide/1.91.0/png/pen.png",
            "assets/icons/lucide/1.91.0/png/x.png",
        },
    }
    pixels, pixel_error := make([]u8, UI_ICON_RASTER_BYTE_COUNT, context.allocator)
    testing.expect(t, pixel_error == nil)
    if pixel_error != nil {
        return
    }
    defer delete(pixels, context.allocator)
    for tier in Ui_Icon_Raster_Tier {
        raster_size := ui_icon_raster_size(tier)
        for icon in Ui_Icon {
            encoded, read_error := os.read_entire_file(
                paths[int(tier)][int(icon)], context.allocator)
            testing.expect(t, read_error == nil)
            if read_error != nil {
                continue
            }
            testing.expect(t, ui_icon_atlas_decode_png(
                encoded, pixels, raster_size))
            delete(encoded, context.allocator)
        }
    }
}
