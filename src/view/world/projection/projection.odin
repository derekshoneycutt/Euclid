package projection

import simd "core:simd"
import math "core:math"
import geometry "../../../core/geometry"
import worldmodel "../model"

// The display projection and its cached affine rows are resolved here.


SCREENSHAKE_TRAUMA_MAX :: 1.0
SCREENSHAKE_DUST_KICK_IMPULSE :: 0.82
SCREENSHAKE_DUST_KICK_BATCH_BASE_IMPULSE :: 0.55
SCREENSHAKE_DUST_KICK_BATCH_GAIN_IMPULSE :: 0.22
SCREENSHAKE_DECAY_RATE :: 8.8
SCREENSHAKE_PHASE_SPEED :: 78.0
SCREENSHAKE_MAX_PIXELS :: 10.0
SCREENSHAKE_TRAUMA_EPSILON :: 0.01
SCREENSHAKE_MAX_TIME :: 0.24

USE_SIMD_BATCH_PROJECTION :: true

ISO_AZIMUTH :: f32(-0.7853981634)
ISO_ELEVATION :: f32(0.6154797087)
TOP_ELEVATION :: f32(1.5707963268)
INV_SQRT_TWO :: f32(0.7071067812)
ISO_UP_GAIN_FACTOR :: f32(0.6123724357)

Iso_Batch_Projection :: struct {
    xs, ys, zs: []f32,
    out: []geometry.Vector2,
    scale: worldmodel.Iso_Scale,
}

// Resolve the perceptual exponential world-zoom gain.
world_zoom_factor :: proc(zoom: f32) -> f32 {
    if zoom <= 0 {
        return 1
    }
    z := math.clamp(zoom, f32(0), f32(1))
    return f32(math.pow(f64(worldmodel.WORLD_ZOOM_MAX_FACTOR), f64(z)))
}

// Resolve the compatibility center for zero-initialized zoom state.
world_zoom_effective_focus :: proc(
    scale: worldmodel.Iso_Scale) -> geometry.Vector2 {
    if !scale.zoom_focus_initialized {
        return {0.5, 0.5}
    }
    return scale.zoom_focus
}

//   Report whether the configured build can execute hardware SIMD projection.
simd_batch_projection_available :: proc() -> bool {
    return USE_SIMD_BATCH_PROJECTION && simd.HAS_HARDWARE_SIMD
}

//   Wrap one angle to [0, 2π).
screenshake_normalize_theta :: #force_inline proc(theta: f32) -> f32 {
    tau := f32(2.0 * math.PI)
    if tau <= 0 {
        return theta
    }

    t := math.mod(theta, tau)
    if t < 0 {
        t += tau
    }
    return t
}

//   Reset shake state to a fully at-rest condition.
screenshake_clear :: proc(scale: ^worldmodel.Iso_Scale) {
    scale^.screenshake_trauma = 0
    scale^.screenshake_elapsed = 0
    scale^.screenshake_offset_x = 0
    scale^.screenshake_offset_y = 0
    scale^.screenshake_phase = 0
}

//   Add one single dust-kick trauma impulse.
screenshake_on_dust_kick :: proc(scale: ^worldmodel.Iso_Scale) {
    screenshake_add_trauma(scale, SCREENSHAKE_DUST_KICK_IMPULSE)
}

//   Add one aggregated trauma impulse for batched dust-kick events.
screenshake_on_dust_kick_batch :: proc(scale: ^worldmodel.Iso_Scale, count: int) {
    if count <= 0 {
        return
    }

    count_scale := f32(math.sqrt(f64(count)))
    impulse := SCREENSHAKE_DUST_KICK_BATCH_BASE_IMPULSE +
        SCREENSHAKE_DUST_KICK_BATCH_GAIN_IMPULSE * count_scale
    screenshake_add_trauma(scale, impulse)
}

//   Add trauma, clamp, and restart deterministic shake window.
screenshake_add_trauma :: proc(scale: ^worldmodel.Iso_Scale, impulse: f32) {
    if impulse <= 0 {
        return
    }

    scale^.screenshake_trauma = math.clamp(
        scale^.screenshake_trauma + impulse,
        f32(0.0),
        SCREENSHAKE_TRAUMA_MAX)
    scale^.screenshake_elapsed = 0

    if scale^.screenshake_phase == 0 {
        scale^.screenshake_phase = 0.6180339
    }

    screenshake_set_offsets_from_trauma(scale)
}

//   Rebuild current shake offsets from trauma and phase without advancing time.
screenshake_set_offsets_from_trauma :: proc(scale: ^worldmodel.Iso_Scale) {
    amplitude := SCREENSHAKE_MAX_PIXELS *
        scale^.screenshake_trauma * scale^.screenshake_trauma
    phase_y := screenshake_normalize_theta(
        scale^.screenshake_phase * 1.6180339 + 1.0471976)
    scale^.screenshake_offset_x = amplitude * f32(math.sin(scale^.screenshake_phase))
    scale^.screenshake_offset_y = amplitude * f32(math.sin(phase_y))
}

//   Advance trauma envelope and synthesize per-frame x/y shake offsets.
screenshake_update :: proc(scale: ^worldmodel.Iso_Scale, dt: f32) {
    if scale^.screenshake_trauma <= 0 {
        screenshake_clear(scale)
        return
    }

    scale^.screenshake_elapsed += dt

    decay := f32(math.exp(f64(-SCREENSHAKE_DECAY_RATE * dt)))
    scale^.screenshake_trauma *= decay

    if scale^.screenshake_elapsed >= SCREENSHAKE_MAX_TIME ||
        scale^.screenshake_trauma <= SCREENSHAKE_TRAUMA_EPSILON {
        screenshake_clear(scale)
        return
    }

    scale^.screenshake_phase = screenshake_normalize_theta(
        scale^.screenshake_phase + SCREENSHAKE_PHASE_SPEED * dt)

    screenshake_set_offsets_from_trauma(scale)
}

// Shift the projection origin by the current viewport-fitted shake and return the
// unshaken origin, which the caller must pass to screenshake_restore_origin.
screenshake_apply_origin :: proc(
    scale: ^worldmodel.Iso_Scale, enabled: bool) -> geometry.Vector2 {
    base: geometry.Vector2 = {scale^.x_offset, scale^.y_offset}
    if enabled {
        fit := viewport_scale_factor(scale^)
        scale^.x_offset += scale^.screenshake_offset_x * fit
        scale^.y_offset += scale^.screenshake_offset_y * fit
    }
    return base
}

// Restore the projection origin captured by screenshake_apply_origin.
screenshake_restore_origin :: proc(
    scale: ^worldmodel.Iso_Scale, base: geometry.Vector2) {
    scale^.x_offset = base.x
    scale^.y_offset = base.y
}

// Resolve the exact legacy rows and scalar sizes for the isometric endpoint.
projection_resolve_isometric_rows :: proc(scale: ^worldmodel.Iso_Scale) {
    scale^.screen_x_row = {scale^.half_scale, -scale^.half_scale, 0}
    scale^.screen_y_row = {
        -scale^.quarter_scale, -scale^.quarter_scale, -scale^.half_scale}
    scale^.view_right = {INV_SQRT_TWO, -INV_SQRT_TWO, 0}
    scale^.view_up = {0.40824829, 0.40824829, 0.81649658}
    scale^.view_forward = {-0.57735027, -0.57735027, 0.57735027}
    scale^.effective_uniform_size = scale^.scale
    scale^.effective_projection_size = scale^.half_scale
}

// Resolve an intermediate or exact top-down affine basis and its gains.
projection_resolve_oriented_rows :: proc(
    scale: ^worldmodel.Iso_Scale, progress, projection_gain: f32) {
    if progress >= 1 {
        scale^.view_right = {1, 0, 0}
        scale^.view_up = {0, 1, 0}
        scale^.view_forward = {0, 0, 1}
        gain := scale^.scale * INV_SQRT_TWO * projection_gain
        scale^.screen_x_row = {gain, 0, 0}
        scale^.screen_y_row = {0, -gain, 0}
    } else {
        azimuth := (1-progress) * ISO_AZIMUTH
        elevation := (1-progress)*ISO_ELEVATION + progress*TOP_ELEVATION
        cos_azimuth := f32(math.cos(f64(azimuth)))
        sin_azimuth := f32(math.sin(f64(azimuth)))
        cos_elevation := f32(math.cos(f64(elevation)))
        sin_elevation := f32(math.sin(f64(elevation)))
        scale^.view_right = {cos_azimuth, sin_azimuth, 0}
        scale^.view_up = {
            -sin_azimuth*sin_elevation,
            cos_azimuth*sin_elevation,
            cos_elevation,
        }
        scale^.view_forward = {
            sin_azimuth*cos_elevation,
            -cos_azimuth*cos_elevation,
            sin_elevation,
        }
        right_gain := scale^.scale * INV_SQRT_TWO * projection_gain
        up_gain := scale^.scale *
            (ISO_UP_GAIN_FACTOR + progress*(INV_SQRT_TWO-ISO_UP_GAIN_FACTOR)) *
            projection_gain
        scale^.screen_x_row = scale^.view_right * right_gain
        scale^.screen_y_row = scale^.view_up * -up_gain
    }
}

// Clamp normalized board focus so it tightens smoothly with world zoom.
clamp_world_zoom_focus :: proc(
    scale: ^worldmodel.Iso_Scale, focus: geometry.Vector2) -> geometry.Vector2 {
    if scale == nil {
        return {0.5, 0.5}
    }
    if scale^.zoom <= 0 {
        scale^.zoom = 0
        scale^.zoom_focus = {0.5, 0.5}
        scale^.zoom_focus_initialized = true
        return scale^.zoom_focus
    }
    gain := world_zoom_factor(scale^.zoom)
    maximum_offset := f32(0.5) *
        ((gain - 1) /
            (worldmodel.WORLD_ZOOM_MAX_FACTOR - 1))
    maximum_offset = math.clamp(
        maximum_offset, f32(0), f32(0.5))
    center := f32(0.5)
    clamped: geometry.Vector2 = {
        math.clamp(focus.x, f32(0), f32(1)),
        math.clamp(focus.y, f32(0), f32(1)),
    }
    clamped.x = math.clamp(
        clamped.x, center-maximum_offset, center+maximum_offset)
    clamped.y = math.clamp(
        clamped.y, center-maximum_offset, center+maximum_offset)
    scale^.zoom_focus = clamped
    scale^.zoom_focus_initialized = true
    return clamped
}

// Anchor a resolved affine pose at the projected board focus.
projection_apply_board_anchor :: proc(scale: ^worldmodel.Iso_Scale) {
    if !scale^.projection_anchor_valid {
        return
    }
    if scale^.zoom <= 0 {
        center := f32(0.5)
        scale^.x_offset = scale^.projection_anchor.x -
            scale^.screen_x_row.x*center - scale^.screen_x_row.y*center
        scale^.y_offset = scale^.projection_anchor.y -
            scale^.screen_y_row.x*center - scale^.screen_y_row.y*center
        return
    }
    focus := world_zoom_effective_focus(scale^)
    focus = clamp_world_zoom_focus(scale, focus)
    if scale^.view_progress <= 0 {
        scale^.x_offset = scale^.projection_anchor.x -
            (focus.x-focus.y)*scale^.half_scale
        scale^.y_offset = scale^.projection_anchor.y +
            (focus.x+focus.y)*scale^.quarter_scale
        return
    }
    scale^.x_offset = scale^.projection_anchor.x -
        scale^.screen_x_row.x*focus.x - scale^.screen_x_row.y*focus.y
    scale^.y_offset = scale^.projection_anchor.y -
        scale^.screen_y_row.x*focus.x - scale^.screen_y_row.y*focus.y
}

// Rebuild cached projection rows and view basis for the current fitted pose.
recompute_iso_scale_precompute :: proc(scale: ^worldmodel.Iso_Scale) {
    base_scale := scale^.scale
    if scale^.viewport_width > 0 && scale^.viewport_height > 0 {
        width_ratio := max(scale^.viewport_width, f32(1)) /
            f32(worldmodel.VIEW_WIDTH)
        height_ratio := max(scale^.viewport_height, f32(1)) /
            f32(worldmodel.VIEW_HEIGHT)
        base_scale = f32(worldmodel.ISO_SCALE_VALUE) *
            min(width_ratio, height_ratio)
    }
    scale^.scale = base_scale * world_zoom_factor(scale^.zoom)
    scale^.half_scale = scale^.scale * 0.5
    scale^.quarter_scale = scale^.scale * 0.25
    progress := math.clamp(scale^.view_progress, f32(0), f32(1))
    scale^.view_progress = progress
    scale^.affine_rows_valid = true
    if progress <= 0 {
        projection_resolve_isometric_rows(scale)
        projection_apply_board_anchor(scale)
        return
    }
    projection_gain := scale^.projection_fit
    if projection_gain <= 0 {
        projection_gain = 1
        scale^.projection_fit = projection_gain
    }
    projection_resolve_oriented_rows(scale, progress, projection_gain)
    scale^.effective_uniform_size = scale^.scale * projection_gain
    scale^.effective_projection_size = max(
        max(max(math.abs(scale^.screen_x_row.x), math.abs(scale^.screen_x_row.y)),
            math.abs(scale^.screen_x_row.z)),
        max(max(math.abs(scale^.screen_y_row.x), math.abs(scale^.screen_y_row.y)),
            math.abs(scale^.screen_y_row.z)))
    projection_apply_board_anchor(scale)
}

// Set a normalized transition pose while preserving the current board anchor.
set_projection_progress :: proc(scale: ^worldmodel.Iso_Scale, progress: f32) {
    was_moving_view := scale^.view_progress > 0
    if !scale^.projection_anchor_valid {
        scale^.projection_anchor = {
            scale^.x_offset,
            scale^.y_offset - scale^.quarter_scale,
        }
        scale^.projection_anchor_valid = true
        scale^.projection_fit = 1
    }
    scale^.view_progress = math.clamp(progress, f32(0), f32(1))
    if was_moving_view && scale^.view_progress <= 0 && scale^.zoom <= 0 {
        scale^.x_offset = scale^.projection_anchor.x
        scale^.y_offset = scale^.projection_anchor.y + scale^.scale*0.25
    }
    recompute_iso_scale_precompute(scale)
}

// Resolve the unzoomed oriented-pose gain around the board center.
fit_oriented_projection_gain :: proc(
    scale: ^worldmodel.Iso_Scale,
    viewport_width, viewport_height: f32) -> f32 {
    width_ratio := max(viewport_width, f32(1)) / f32(worldmodel.VIEW_WIDTH)
    height_ratio := max(viewport_height, f32(1)) / f32(worldmodel.VIEW_HEIGHT)
    scale^.scale = f32(worldmodel.ISO_SCALE_VALUE) *
        min(width_ratio, height_ratio)
    scale^.projection_anchor = {viewport_width*0.5, viewport_height*0.5}
    scale^.projection_anchor_valid = true
    scale^.projection_fit = 1
    recompute_iso_scale_precompute(scale)
    margin := scale^.board_margin
    half_extent := 0.5 + margin
    x_extent := (math.abs(scale^.screen_x_row.x) +
        math.abs(scale^.screen_x_row.y)) * half_extent
    y_extent := (math.abs(scale^.screen_y_row.x) +
        math.abs(scale^.screen_y_row.y)) * half_extent
    available_x := min(scale^.projection_anchor.x,
        max(viewport_width - scale^.projection_anchor.x, f32(0)))
    available_y := min(scale^.projection_anchor.y,
        max(viewport_height - scale^.projection_anchor.y, f32(0)))
    fit_x := available_x / max(x_extent, f32(0.0001))
    fit_y := available_y / max(y_extent, f32(0.0001))
    return min(f32(1), min(fit_x, fit_y))
}

// Fit the current pose around the board center without changing its progress.
fit_iso_scale_to_viewport :: proc(
    scale: ^worldmodel.Iso_Scale, viewport_width, viewport_height: f32,
    board_margin: f32 = 0) {

    scale^.viewport_width = max(viewport_width, f32(1))
    scale^.viewport_height = max(viewport_height, f32(1))
    scale^.board_margin = max(board_margin, f32(0))
    width_ratio := max(viewport_width, f32(1)) / f32(worldmodel.VIEW_WIDTH)
    height_ratio := max(viewport_height, f32(1)) / f32(worldmodel.VIEW_HEIGHT)
    scale^.scale = f32(worldmodel.ISO_SCALE_VALUE) * min(width_ratio, height_ratio)
    if scale^.view_progress <= 0 {
        scale^.projection_fit = 1
        scale^.x_offset = viewport_width *
            f32(worldmodel.ISO_X_OFFSET) / f32(worldmodel.VIEW_WIDTH)
        scale^.y_offset = viewport_height *
            f32(worldmodel.ISO_Y_OFFSET) / f32(worldmodel.VIEW_HEIGHT)
        scale^.projection_anchor = {
            scale^.x_offset, scale^.y_offset - scale^.scale*0.25}
        scale^.projection_anchor_valid = true
        recompute_iso_scale_precompute(scale)
        return
    }
    zoom := scale^.zoom
    scale^.zoom = 0
    scale^.projection_fit = fit_oriented_projection_gain(
        scale, viewport_width, viewport_height)
    scale^.zoom = zoom
    recompute_iso_scale_precompute(scale)
}

// Remove the live shake contribution before solving a world zoom or pan pose.
world_screen_unshaken :: proc(
    screen: geometry.Vector2,
    scale: worldmodel.Iso_Scale,
    shake_enabled: bool) -> geometry.Vector2 {
    if !shake_enabled {
        return screen
    }
    fit := viewport_scale_factor(scale)
    return {
        screen.x - scale.screenshake_offset_x*fit,
        screen.y - scale.screenshake_offset_y*fit,
    }
}

// Reapply normalized zoom and focus, refitting only when cached viewport data exists.
set_world_zoom_and_focus :: proc(
    scale: ^worldmodel.Iso_Scale,
    zoom: f32,
    focus: geometry.Vector2) {
    scale^.zoom = math.clamp(zoom, f32(0), f32(1))
    scale^.zoom_focus_initialized = true
    if scale^.zoom <= 0 {
        scale^.zoom = 0
        scale^.zoom_focus = {0.5, 0.5}
    } else {
        scale^.zoom_focus = clamp_world_zoom_focus(scale, focus)
    }
    if scale^.viewport_width > 0 && scale^.viewport_height > 0 {
        fit_iso_scale_to_viewport(
            scale, scale^.viewport_width, scale^.viewport_height, scale^.board_margin)
        return
    }
    recompute_iso_scale_precompute(scale)
}

// Solve a new focus so an existing board point remains under the cursor.
zoom_world_at_screen_point :: proc(
    scale: ^worldmodel.Iso_Scale,
    target_zoom: f32,
    cursor: geometry.Vector2,
    shake_enabled: bool = false) {
    board_pt, ok := cartesian_to_iso_board(cursor, scale^, shake_enabled)
    if !ok {
        return
    }
    target := math.clamp(target_zoom, f32(0), f32(1))
    set_world_zoom_and_focus(scale, target, world_zoom_effective_focus(scale^))
    if target <= 0 {
        return
    }
    cursor_unshaken := world_screen_unshaken(cursor, scale^, shake_enabled)
    if !scale^.projection_anchor_valid {
        return
    }
    screen_delta := cursor_unshaken - scale^.projection_anchor
    board_offset, offset_ok := cartesian_delta_to_iso_board(screen_delta, scale^)
    if !offset_ok {
        return
    }
    solved: geometry.Vector2 = {
        board_pt.x-board_offset.x,
        board_pt.y-board_offset.y,
    }
    scale^.zoom_focus = clamp_world_zoom_focus(scale, solved)
    scale^.zoom_focus_initialized = true
    recompute_iso_scale_precompute(scale)
}

// Solve a board-to-screen grab as a pan while preserving the zoom level.
pan_world_anchor_to_screen_point :: proc(
    scale: ^worldmodel.Iso_Scale,
    board_anchor: geometry.Vector2,
    cursor: geometry.Vector2,
    shake_enabled: bool = false) {
    if scale^.zoom <= 0 || !scale^.projection_anchor_valid {
        return
    }
    cursor_unshaken := world_screen_unshaken(cursor, scale^, shake_enabled)
    screen_delta := cursor_unshaken-scale^.projection_anchor
    board_offset, ok := cartesian_delta_to_iso_board(screen_delta, scale^)
    if !ok {
        return
    }
    solved: geometry.Vector2 = {
        board_anchor.x-board_offset.x,
        board_anchor.y-board_offset.y,
    }
    scale^.zoom_focus = clamp_world_zoom_focus(scale, solved)
    scale^.zoom_focus_initialized = true
    recompute_iso_scale_precompute(scale)
}

// viewport_scale_factor reports the uniform fit relative to the reference view.
viewport_scale_factor :: #force_inline proc(scale: worldmodel.Iso_Scale) -> f32 {
    if scale.affine_rows_valid {
        return scale.effective_uniform_size / f32(worldmodel.ISO_SCALE_VALUE)
    }
    return scale.scale / f32(worldmodel.ISO_SCALE_VALUE)
}

// effective_ink_size applies viewport fit and the saved animation scale to ink.
effective_ink_size :: #force_inline proc(
    authored_size: f32, scale: worldmodel.Iso_Scale,
    user_scale_percent := 100) -> f32 {
    return authored_size * viewport_scale_factor(scale) *
        f32(user_scale_percent) * 0.01
}

//   Fast force-inlined projection helper using precomputed coefficients.
//
// Parameters:
//   - coord: World-space isometric coordinate.
//   - scale: Projection scale and precomputed coefficients.
//
// Returns:
//   - screen: 2D screen coordinate.
iso_to_cartesian_components_inline :: #force_inline proc(
    x, y, z: f32,
    scale: worldmodel.Iso_Scale) -> geometry.Vector2 {
    if !scale.affine_rows_valid || scale.view_progress <= 0 {
        return {
            (x-y)*scale.half_scale + scale.x_offset,
            -(x+y)*scale.quarter_scale + scale.y_offset - z*scale.half_scale,
        }
    }
    return {
        scale.screen_x_row.x*x + scale.screen_x_row.y*y +
            scale.screen_x_row.z*z + scale.x_offset,
        scale.screen_y_row.x*x + scale.screen_y_row.y*y +
            scale.screen_y_row.z*z + scale.y_offset,
    }
}

//   Batch-project decomposed x/y/z arrays into screen-space points.
//
// Parameters:
//   - xs: World-space x positions.
//   - ys: World-space y positions.
//   - zs: World-space z positions.
//   - out: Destination array for projected screen coordinates.
//   - scale: Projection scale and precomputed coefficients.
//
// Returns:
//   - count: Number of projected elements written to out.
iso_to_cartesian_components_batch :: proc(
    xs, ys, zs: []f32,
    out: []geometry.Vector2,
    scale: worldmodel.Iso_Scale) -> int {
    count := len(xs)
    if len(ys) < count {
        count = len(ys)
    }
    if len(zs) < count {
        count = len(zs)
    }
    if len(out) < count {
        count = len(out)
    }

    for i in 0..<count {
        out[i] = iso_to_cartesian_components_inline(xs[i], ys[i], zs[i], scale)
    }
    return count
}

// Project one group of four coordinates using the resolved projection rows.
project_simd_components :: #force_inline proc(
    xs, ys, zs: simd.f32x4,
    scale: worldmodel.Iso_Scale) -> (simd.f32x4, simd.f32x4) {
    x_offset: simd.f32x4 = {
        scale.x_offset, scale.x_offset, scale.x_offset, scale.x_offset}
    y_offset: simd.f32x4 = {
        scale.y_offset, scale.y_offset, scale.y_offset, scale.y_offset}
    if !scale.affine_rows_valid || scale.view_progress <= 0 {
        half_scale: simd.f32x4 = {
            scale.half_scale, scale.half_scale,
            scale.half_scale, scale.half_scale}
        quarter_scale: simd.f32x4 = {
            scale.quarter_scale, scale.quarter_scale,
            scale.quarter_scale, scale.quarter_scale}
        return (xs-ys)*half_scale+x_offset,
            -((xs+ys)*quarter_scale)+y_offset-zs*half_scale
    }
    x_row_x: simd.f32x4 = {
        scale.screen_x_row.x, scale.screen_x_row.x,
        scale.screen_x_row.x, scale.screen_x_row.x}
    x_row_y: simd.f32x4 = {
        scale.screen_x_row.y, scale.screen_x_row.y,
        scale.screen_x_row.y, scale.screen_x_row.y}
    x_row_z: simd.f32x4 = {
        scale.screen_x_row.z, scale.screen_x_row.z,
        scale.screen_x_row.z, scale.screen_x_row.z}
    y_row_x: simd.f32x4 = {
        scale.screen_y_row.x, scale.screen_y_row.x,
        scale.screen_y_row.x, scale.screen_y_row.x}
    y_row_y: simd.f32x4 = {
        scale.screen_y_row.y, scale.screen_y_row.y,
        scale.screen_y_row.y, scale.screen_y_row.y}
    y_row_z: simd.f32x4 = {
        scale.screen_y_row.z, scale.screen_y_row.z,
        scale.screen_y_row.z, scale.screen_y_row.z}
    return xs*x_row_x+ys*x_row_y+zs*x_row_z+x_offset,
        xs*y_row_x+ys*y_row_y+zs*y_row_z+y_offset
}

// Store one SIMD projection result in caller-owned output.
store_simd_projection :: #force_inline proc(
    out: []geometry.Vector2,
    index: int,
    screen_x, screen_y: simd.f32x4) {

    xs := simd.to_array(screen_x)
    ys := simd.to_array(screen_y)
    for lane in 0..<4 {
        out[index + lane].x = xs[lane]
        out[index + lane].y = ys[lane]
    }
}

//   Batch-project decomposed arrays using core:simd f32x4 operations.
//
// Notes:
//   - Processes 4 elements per iteration with explicit SIMD vectors.
//   - Falls back to scalar semantics for any remainder.
//   - This is basically equal and probably worth having off a lot, but was a first go into simd use
iso_to_cartesian_components_batch_simd :: proc(
    xs, ys, zs: []f32,
    out: []geometry.Vector2,
    scale: worldmodel.Iso_Scale) -> int {
    count := len(xs)
    if len(ys) < count {
        count = len(ys)
    }
    if len(zs) < count {
        count = len(zs)
    }
    if len(out) < count {
        count = len(out)
    }

    i := 0
    for i + 3 < count {
        xv: simd.f32x4 = {xs[i], xs[i + 1], xs[i + 2], xs[i + 3]}
        yv: simd.f32x4 = {ys[i], ys[i + 1], ys[i + 2], ys[i + 3]}
        zv: simd.f32x4 = {zs[i], zs[i + 1], zs[i + 2], zs[i + 3]}

        screen_x, screen_y := project_simd_components(xv, yv, zv, scale)

        store_simd_projection(out, i, screen_x, screen_y)

        i += 4
    }

    for i < count {
        out[i] = iso_to_cartesian_components_inline(xs[i], ys[i], zs[i], scale)
        i += 1
    }
    return count
}

//   Select the configured scalar or SIMD batch projection strategy.
iso_to_cartesian_components_batch_selected :: proc(
    batch: Iso_Batch_Projection,
    use_simd_projection: bool) -> int {
    if use_simd_projection && simd_batch_projection_available() {
        return iso_to_cartesian_components_batch_simd(
            batch.xs, batch.ys, batch.zs, batch.out, batch.scale)
    }
    return iso_to_cartesian_components_batch(
        batch.xs, batch.ys, batch.zs, batch.out, batch.scale)
}

//   Fast force-inlined projection helper using precomputed coefficients.
//
// Parameters:
//   - coord: World-space isometric coordinate.
//   - scale: Projection scale and precomputed coefficients.
//
// Returns:
//   - screen: 2D screen coordinate.
iso_to_cartesian_inline :: #force_inline proc(
    coord: geometry.Vector3,
    scale: worldmodel.Iso_Scale) -> geometry.Vector2 {
    return iso_to_cartesian_components_inline(coord.x, coord.y, coord.z, scale)
}

// Invert the affine XY projection for a screen-space displacement.
cartesian_delta_to_iso_board :: proc(
    delta: geometry.Vector2, scale: worldmodel.Iso_Scale) -> (geometry.Vector3, bool) {
    if math.is_nan(delta.x) || math.is_inf(delta.x) ||
       math.is_nan(delta.y) || math.is_inf(delta.y) {
        return {}, false
    }
    if !scale.affine_rows_valid {
        if scale.half_scale <= 0 || scale.quarter_scale <= 0 {
            return {}, false
        }
        difference := delta.x / scale.half_scale
        sum := -delta.y / scale.quarter_scale
        return {(sum+difference)*0.5, (sum-difference)*0.5, 0}, true
    }
    row_x, row_y := scale.screen_x_row, scale.screen_y_row
    determinant := row_x.x*row_y.y - row_x.y*row_y.x
    if scale.effective_uniform_size <= 0 ||
       math.is_nan(determinant) || math.is_inf(determinant) ||
       math.abs(determinant) <= 0.00000001 ||
       math.is_nan(row_x.x) || math.is_inf(row_x.x) ||
       math.is_nan(row_x.y) || math.is_inf(row_x.y) ||
       math.is_nan(row_y.x) || math.is_inf(row_y.x) ||
       math.is_nan(row_y.y) || math.is_inf(row_y.y) {
        return {}, false
    }
    return {
        (row_y.y*delta.x - row_x.y*delta.y) / determinant,
        (row_x.x*delta.y - row_y.x*delta.x) / determinant,
        0,
    }, true
}

// Invert the displayed board projection, optionally removing screen shake.
cartesian_to_iso_board :: proc(
    screen: geometry.Vector2,
    scale: worldmodel.Iso_Scale,
    shake_enabled := false) -> (geometry.Vector3, bool) {
    if math.is_nan(screen.x) || math.is_inf(screen.x) ||
       math.is_nan(screen.y) || math.is_inf(screen.y) ||
       math.is_nan(scale.x_offset) || math.is_inf(scale.x_offset) ||
       math.is_nan(scale.y_offset) || math.is_inf(scale.y_offset) ||
       (shake_enabled &&
           (math.is_nan(scale.screenshake_offset_x) ||
               math.is_inf(scale.screenshake_offset_x) ||
               math.is_nan(scale.screenshake_offset_y) ||
               math.is_inf(scale.screenshake_offset_y))) {
        return {}, false
    }
    unshaken_screen := screen
    if shake_enabled {
        fit := viewport_scale_factor(scale)
        unshaken_screen.x -= scale.screenshake_offset_x * fit
        unshaken_screen.y -= scale.screenshake_offset_y * fit
    }
    delta: geometry.Vector2 = {
        unshaken_screen.x - scale.x_offset,
        unshaken_screen.y - scale.y_offset,
    }
    return cartesian_delta_to_iso_board(delta, scale)
}

//   Project an isometric 3D coordinate into 2D screen space.
//
// Parameters:
//   - coord: World-space isometric coordinate.
//   - scale: Projection scale and screen-offset configuration.
//
// Returns:
//   - screen: 2D screen coordinate.
iso_to_cartesian :: proc(
    coord: geometry.Vector3,
    scale: worldmodel.Iso_Scale) -> geometry.Vector2 {
    return iso_to_cartesian_inline(coord, scale)
}
