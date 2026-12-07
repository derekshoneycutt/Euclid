#+test
package uiwidgets

import testing "core:testing"
import geometry "../../../core/geometry"
import native "../../native"
import theme "../theme"
import worldmodel "../../world/model"

// Verify overflow draws the exact prepared hit-test track and thumb in UI colors.
@(test)
scrollbar_draw_matches_prepared_geometry :: proc(t: ^testing.T) {
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {200, 200}, {200, 200}))
    offsets: [3]f32 = {0, 150, 300}
    for scroll_y in offsets {
        scrollbar := build_vertical_scrollbar({
            panel = {
                x = 10,
                y = 20,
                width = 100,
                height = 100,
            },
            content_h = 400,
            scroll_y = scroll_y,
            max_scroll = 300,
        }, theme.SCROLLBAR_WIDTH, theme.SCROLLBAR_THUMB_MIN_HEIGHT)
        draw_encoded_scrollbar(&encoder, scrollbar)
        testing.expect_value(t, encoder.vertex_count, 8)
        testing.expect_value(t, encoder.index_count, 12)
        rectangles: [2]geometry.Rectangle = {
            scrollbar.track_rect, scrollbar.thumb_rect,
        }
        for rect, index in rectangles {
            testing.expect_value(t, vertices[index * 4].position, {rect.x, rect.y})
            testing.expect_value(t, vertices[index * 4 + 2].position,
                {rect.x + rect.width, rect.y + rect.height})
        }
        testing.expect_value(t, vertices[0].color, worldmodel.BACKGROUND_COLOR)
        testing.expect_value(t, vertices[4].color, theme.UI_CONTROL_BORDER_COLOR)
        testing.expect(t, native.draw_encoder_begin(&encoder, {
            vertices = vertices[:],
            indices = indices[:],
            batches = batches[:],
            commands = commands[:],
            custom = nil,
        }, {200, 200}, {200, 200}))
    }
}

// Verify fitting and empty content do not emit scrollbar primitives.
@(test)
scrollbar_draw_omits_non_overflowing_content :: proc(t: ^testing.T) {
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {200, 200}, {200, 200}))
    heights: [3]f32 = {0, 50, 100}
    for content_height in heights {
        scrollbar := build_vertical_scrollbar({
            panel = {
                x = 10,
                y = 20,
                width = 100,
                height = 100,
            },
            content_h = content_height,
            scroll_y = 0,
            max_scroll = 0,
        }, theme.SCROLLBAR_WIDTH, theme.SCROLLBAR_THUMB_MIN_HEIGHT)
        draw_encoded_scrollbar(&encoder, scrollbar)
    }
    testing.expect_value(t, encoder.vertex_count, 0)
    testing.expect_value(t, encoder.index_count, 0)
    testing.expect_value(t, encoder.command_count, 0)
}

// Scrollbar targets use control size without inheriting interface text size.
@(test)
scrollbar_visual_scales_width_and_thumb_target :: proc(t: ^testing.T) {
    baseline := scroll_container_visual({
        x = 10,
        y = 20,
        width = 100,
        height = 100,
    }, 1000, 0, 20, 100)
    enlarged := scroll_container_visual({
        x = 10,
        y = 20,
        width = 100,
        height = 100,
    }, 1000, 0, 20, 200)
    testing.expect_value(t, baseline.scrollbar.track_rect.width,
        theme.SCROLLBAR_WIDTH)
    testing.expect_value(t, enlarged.scrollbar.track_rect.width,
        theme.SCROLLBAR_WIDTH * 2)
    testing.expect_value(t, baseline.scrollbar.thumb_height,
        theme.SCROLLBAR_THUMB_MIN_HEIGHT)
    testing.expect_value(t, enlarged.scrollbar.thumb_height,
        theme.SCROLLBAR_THUMB_MIN_HEIGHT * 2)
}
