package uiwidgets

import geometry "../../../core/geometry"
import native "../../native"
import theme "../theme"

// draw_encoded_focus_ring keeps keyboard focus visible on both dark and selected fills.
draw_encoded_focus_ring :: proc(
    encoder: ^native.Draw_Encoder, bounds: geometry.Rectangle,
    scale := f32(1)) {
    _ = native.draw_encoder_rectangle_outline(
        encoder, bounds, 2*scale, theme.draw_color(encoder, .Text))
    inner: geometry.Rectangle = {
        x = bounds.x + 2*scale,
        y = bounds.y + 2*scale,
        width = max(0, bounds.width - 4*scale),
        height = max(0, bounds.height - 4*scale),
    }
    _ = native.draw_encoder_rectangle_outline(
        encoder, inner, scale, theme.draw_color(encoder, .Selection_Text))
}
