package projection

import math "core:math"
import testing "core:testing"
import geometry "../../../core/geometry"
import worldmodel "../model"

TEST_EPSILON :: f32(1e-4)

// Verify the inline zoom model starts at the unzoomed, centered contract.
@(test)
world_zoom_model_zero_initialization_and_constants :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale

    testing.expect_value(t, worldmodel.WORLD_ZOOM_MAX_FACTOR, f32(2.5))
    testing.expect_value(t, worldmodel.WORLD_ZOOM_TRANSITION_SECONDS, f32(0.25))
    testing.expect_value(t, worldmodel.WORLD_ZOOM_MAX_FRAME_DELTA, f32(0.05))
    testing.expect_value(t, scale.zoom, f32(0))
    testing.expect_value(t, scale.zoom_focus, geometry.Vector2{})
    testing.expect(t, !scale.zoom_focus_initialized)
    testing.expect(t, !scale.zoom_transition_active)
    testing.expect_value(t, scale.zoom_transition_elapsed, f32(0))
}

// Verify exponential zoom gain and effective focus compatibility.
@(test)
world_zoom_factor_and_effective_focus :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale

    testing.expect_value(t, world_zoom_factor(-1), f32(1))
    testing.expect_value(t, world_zoom_factor(0), f32(1))
    testing.expect_value(t, world_zoom_factor(1), f32(2.5))
    midpoint := f32(math.sqrt(f64(worldmodel.WORLD_ZOOM_MAX_FACTOR)))
    testing.expect(t, math.abs(world_zoom_factor(0.5)-midpoint) <= TEST_EPSILON)
    expect_vec2_close(t, world_zoom_effective_focus(scale), {0.5, 0.5},
        "zero-initialized focus")
}

// Verify zoom focus clamps to the center at zero and all corners at maximum.
@(test)
world_zoom_focus_clamping_contract :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    scale.zoom = 0

    testing.expect(t, clamp_world_zoom_focus(&scale, {0.2, 0.8}) == {0.5, 0.5})
    scale.zoom = 1
    expect_vec2_close(t,
        clamp_world_zoom_focus(&scale, {0, 0}), {0, 0}, "bottom-left zoom corner")
    expect_vec2_close(t,
        clamp_world_zoom_focus(&scale, {1, 1}), {1, 1}, "top-right zoom corner")

    scale.zoom = 0.5
    midpoint := clamp_world_zoom_focus(&scale, {0, 1})
    scale.zoom = 1
    maximum := clamp_world_zoom_focus(&scale, {0, 1})
    testing.expect(t, midpoint.x > 0)
    testing.expect(t, midpoint.y < 1)
    testing.expect(t, maximum.x == 0)
    testing.expect(t, maximum.y == 1)
}

// Verify a focused board point remains anchored through pose and viewport changes.
@(test)
world_zoom_focus_pins_across_poses_and_resizes :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&scale, 900, 500)
    scale.zoom = 1
    scale.zoom_focus = {0.25, 0.75}
    scale.zoom_focus_initialized = true
    fit_iso_scale_to_viewport(&scale, 900, 500)

    focus: geometry.Vector3 = {0.25, 0.75, 0}
    expect_vec2_close(t, iso_to_cartesian(focus, scale),
        scale.projection_anchor, "isometric zoom focus")

    set_projection_progress(&scale, 0.5)
    fit_iso_scale_to_viewport(&scale, 1100, 700)
    expect_vec2_close(t, iso_to_cartesian(focus, scale),
        scale.projection_anchor, "intermediate zoom focus")

    set_projection_progress(&scale, 1)
    fit_iso_scale_to_viewport(&scale, 1200, 650)
    expect_vec2_close(t, iso_to_cartesian(focus, scale),
        scale.projection_anchor, "top zoom focus")

    set_projection_progress(&scale, 0)
    fit_iso_scale_to_viewport(&scale, 600, 720)
    expect_vec2_close(t, iso_to_cartesian(focus, scale),
        scale.projection_anchor, "resized isometric zoom focus")
}

// Verify cursor-anchored zoom keeps the sampled board point under the cursor.
@(test)
zoom_world_at_screen_point_preserves_cursor_anchor :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&scale, 900, 500)
    cursor: geometry.Vector2 = {620, 270}
    board_pt, ok := cartesian_to_iso_board(cursor, scale)
    testing.expect(t, ok)

    zoom_world_at_screen_point(&scale, 1, cursor)

    projected := iso_to_cartesian({board_pt.x, board_pt.y, 0}, scale)
    expect_vec2_close(t, projected, cursor, "cursor-anchored zoom")

    zoom_world_at_screen_point(&scale, 0, cursor)
    expect_vec2_close(t, world_zoom_effective_focus(scale), {0.5, 0.5},
        "zoom-out focus")
    testing.expect_value(t, scale.zoom, f32(0))
}

// Verify drag pan glues a grabbed board point beneath the cursor.
@(test)
pan_world_anchor_to_screen_point_has_no_cumulative_drift :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&scale, 900, 500)
    set_world_zoom_and_focus(&scale, 1, {0.25, 0.75})
    anchor: geometry.Vector2 = {0.25, 0.75}
    cursor: geometry.Vector2 = {720, 180}

    pan_world_anchor_to_screen_point(&scale, anchor, cursor)
    grabbed := iso_to_cartesian({anchor.x, anchor.y, 0}, scale)
    expect_vec2_close(t, grabbed, cursor, "first pan")

    pan_world_anchor_to_screen_point(&scale, anchor, grabbed)
    grabbed_again := iso_to_cartesian({anchor.x, anchor.y, 0}, scale)
    expect_vec2_close(t, grabbed_again, cursor, "second pan")
}

// Verify scalar and SIMD projection remain identical under zoom and pan.
@(test)
zoomed_panned_scalar_and_simd_batches_match :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&scale, 1000, 720)
    set_world_zoom_and_focus(&scale, 0.75, {0.3, 0.7})
    xs: []f32 = {0, 1, 0.3, 0.8, -0.2}
    ys: []f32 = {0, 0, 0.7, 1.2, 0.5}
    zs: []f32 = {0, 0.4, 1, -0.3, 2}
    scalar: [5]geometry.Vector2
    simd_output: [5]geometry.Vector2

    scalar_count := iso_to_cartesian_components_batch(xs, ys, zs, scalar[:], scale)
    simd_count := iso_to_cartesian_components_batch_simd(
        xs, ys, zs, simd_output[:], scale)

    testing.expect_value(t, simd_count, scalar_count)
    for i in 0..<scalar_count {
        expect_vec2_close(t, simd_output[i], scalar[i],
            "zoomed/panned scalar/SIMD parity")
    }
}

// Verify zoom and pan preserve board inverse accuracy under screen shake.
@(test)
cartesian_to_iso_board_round_trips_zoom_pan_and_shake :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&scale, 900, 500)
    set_world_zoom_and_focus(&scale, 1, {0.35, 0.65})
    screenshake_on_dust_kick(&scale)
    screenshake_update(&scale, 0.01)
    expected: geometry.Vector3 = {0.37, 0.64, 0}
    base := screenshake_apply_origin(&scale, true)
    screen := iso_to_cartesian(expected, scale)
    screenshake_restore_origin(&scale, base)

    actual, valid := cartesian_to_iso_board(screen, scale, true)

    testing.expect(t, valid)
    expect_vec2_close(t, {actual.x, actual.y}, {expected.x, expected.y},
        "zoom/pan board inverse under shake")
}

//   Assert that two Vector2 values match component-wise within TEST_EPSILON.
expect_vec2_close :: proc(
    t: ^testing.T,
    actual, expected: geometry.Vector2,
    msg: string) {
    testing.expectf(t, math.abs(actual.x - expected.x) <= TEST_EPSILON,
        "%s (x) | expected=%v got=%v", msg, expected.x, actual.x)
    testing.expectf(t, math.abs(actual.y - expected.y) <= TEST_EPSILON,
        "%s (y) | expected=%v got=%v", msg, expected.y, actual.y)
}

//   Build an Iso_Scale with the given scale and offsets, precomputing coefficients.
make_iso_scale :: proc(scale, x_offset, y_offset: f32) -> worldmodel.Iso_Scale {
    iso: worldmodel.Iso_Scale = {
        scale = scale,
        x_offset = x_offset,
        y_offset = y_offset,
    }
    recompute_iso_scale_precompute(&iso)
    return iso
}

//   Verify a single dust kick adds trauma and resets the screenshake clock.
@(test)
screenshake_on_dust_kick_adds_trauma :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale

    screenshake_on_dust_kick(&scale)

    testing.expect(t, scale.screenshake_trauma > 0)
    testing.expect_value(t, scale.screenshake_elapsed, 0.0)
}

//   Verify a batched dust kick produces a stronger aggregated impulse.
@(test)
screenshake_on_dust_kick_batch_uses_stronger_aggregated_impulse :: proc(t: ^testing.T) {
    single: worldmodel.Iso_Scale
    batch: worldmodel.Iso_Scale

    screenshake_on_dust_kick(&single)
    screenshake_on_dust_kick_batch(&batch, 8)

    testing.expect(t, batch.screenshake_trauma > single.screenshake_trauma)
}

//   Verify screenshake decay clears all state at the bounded duration.
@(test)
screenshake_update_decays_and_clears_deterministically :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    screenshake_on_dust_kick(&scale)
    before := scale.screenshake_trauma

    screenshake_update(&scale, 0.01)

    testing.expect(t, scale.screenshake_trauma < before)
    testing.expect(t, scale.screenshake_offset_x != 0 || scale.screenshake_offset_y != 0)
    screenshake_update(&scale, SCREENSHAKE_MAX_TIME)
    testing.expect_value(t, scale.screenshake_trauma, 0.0)
    testing.expect_value(t, scale.screenshake_elapsed, 0.0)
    testing.expect_value(t, scale.screenshake_offset_x, 0.0)
    testing.expect_value(t, scale.screenshake_offset_y, 0.0)
}

//   Verify an enabled shake shifts the fitted origin and restore returns it exactly.
@(test)
screenshake_apply_origin_shifts_and_restores_fitted_origin :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(
        &scale, worldmodel.VIEW_WIDTH * 2, worldmodel.VIEW_HEIGHT * 2)
    screenshake_on_dust_kick(&scale)
    screenshake_update(&scale, 0.01)
    fitted: geometry.Vector2 = {scale.x_offset, scale.y_offset}

    base := screenshake_apply_origin(&scale, true)

    expect_vec2_close(t, base, fitted, "apply returns unshaken origin")
    expect_vec2_close(t, {scale.x_offset, scale.y_offset},
        fitted + {scale.screenshake_offset_x, scale.screenshake_offset_y} * 2,
        "shake scales with viewport fit")
    screenshake_restore_origin(&scale, base)
    expect_vec2_close(t, {scale.x_offset, scale.y_offset}, fitted, "restore")
}

//   Verify a disabled shake leaves the origin untouched despite active trauma.
@(test)
screenshake_apply_origin_disabled_keeps_origin :: proc(t: ^testing.T) {
    scale := make_iso_scale(800, 450, 250)
    screenshake_on_dust_kick(&scale)

    base := screenshake_apply_origin(&scale, false)

    expect_vec2_close(t, base, {450, 250}, "base origin")
    expect_vec2_close(t, {scale.x_offset, scale.y_offset}, {450, 250}, "unchanged")
}

//   Verify recompute_iso_scale_precompute sets the cached half/quarter coefficients.
@(test)
recompute_iso_scale_precompute_sets_cached_coefficients :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale = {
        scale = 800,
    }

    recompute_iso_scale_precompute(&iso)

    testing.expect_value(t, iso.half_scale, f32(400))
    testing.expect_value(t, iso.quarter_scale, f32(200))
}

//   Verify viewport fitting preserves baseline projection values.
@(test)
fit_iso_scale_to_viewport_preserves_baseline :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)

    testing.expect_value(t, iso.scale, f32(worldmodel.ISO_SCALE_VALUE))
    testing.expect_value(t, iso.x_offset, f32(worldmodel.ISO_X_OFFSET))
    testing.expect_value(t, iso.y_offset, f32(worldmodel.ISO_Y_OFFSET))
    testing.expect_value(t, iso.half_scale, f32(worldmodel.ISO_SCALE_VALUE) * 0.5)
    testing.expect_value(t, iso.quarter_scale, f32(worldmodel.ISO_SCALE_VALUE) * 0.25)
}

//   Verify viewport fitting uses the limiting axis and proportional anchors.
@(test)
fit_iso_scale_to_viewport_uses_limiting_axis :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH * 0.5, worldmodel.VIEW_HEIGHT)
    testing.expect_value(t, iso.scale, f32(worldmodel.ISO_SCALE_VALUE) * 0.5)
    testing.expect_value(t, iso.x_offset, f32(worldmodel.ISO_X_OFFSET) * 0.5)
    testing.expect_value(t, iso.y_offset, f32(worldmodel.ISO_Y_OFFSET))

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT * 0.5)
    testing.expect_value(t, iso.scale, f32(worldmodel.ISO_SCALE_VALUE) * 0.5)
    testing.expect_value(t, iso.x_offset, f32(worldmodel.ISO_X_OFFSET))
    testing.expect_value(t, iso.y_offset, f32(worldmodel.ISO_Y_OFFSET) * 0.5)
}

// Verify authored ink sizes follow the fitted projection uniformly.
@(test)
effective_ink_size_tracks_reference_viewport_fit :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)
    testing.expect_value(t, effective_ink_size(4, iso), f32(4))

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH * 0.5,
        worldmodel.VIEW_HEIGHT)
    testing.expect_value(t, effective_ink_size(4, iso), f32(2))

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH * 2,
        worldmodel.VIEW_HEIGHT * 2)
    testing.expect_value(t, effective_ink_size(4, iso), f32(8))
}

// Verify the saved animation multiplier composes with the viewport fit.
@(test)
effective_ink_size_applies_user_multiplier :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)
    testing.expect_value(t, effective_ink_size(4, iso, 50), f32(2))
    testing.expect_value(t, effective_ink_size(4, iso, 100), f32(4))
    testing.expect_value(t, effective_ink_size(4, iso, 200), f32(8))

    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH * 0.5,
        worldmodel.VIEW_HEIGHT)
    testing.expect_value(t, effective_ink_size(4, iso, 50), f32(1))
    testing.expect_value(t, effective_ink_size(4, iso, 100), f32(2))
    testing.expect_value(t, effective_ink_size(4, iso, 200), f32(4))
}

// Verify projection translation does not affect a reference ink size.
@(test)
effective_ink_size_ignores_projection_translation :: proc(t: ^testing.T) {
    iso: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(&iso, worldmodel.VIEW_WIDTH, worldmodel.VIEW_HEIGHT)
    expected := effective_ink_size(20, iso)
    iso.x_offset += 125
    iso.y_offset -= 80

    testing.expect_value(t, effective_ink_size(20, iso), expected)
}

//   Verify the inline component projection matches the isometric formula.
@(test)
iso_to_cartesian_components_inline_matches_projection_formula :: proc(t: ^testing.T) {
    iso := make_iso_scale(800, 450, 450)

    projected := iso_to_cartesian_components_inline(2, -1, 3, iso)

    expect_vec2_close(t, projected, {1650, -950},
        "components inline projection should match formula")
}

// Verify board coordinates round-trip through the current fitted projection.
@(test)
cartesian_to_iso_board_round_trips_projection :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale = {
        scale = 240,
        x_offset = 315,
        y_offset = 184,
    }
    recompute_iso_scale_precompute(&scale)
    expected: geometry.Vector3 = {7.25, -3.5, 0}
    screen := iso_to_cartesian(expected, scale)
    actual, valid := cartesian_to_iso_board(screen, scale)
    testing.expect(t, valid)
    testing.expect_value(t, actual.x, expected.x)
    testing.expect_value(t, actual.y, expected.y)
    testing.expect_value(t, actual.z, f32(0))
}

// Verify screen shake is removed before inverting a displayed board position.
@(test)
cartesian_to_iso_board_round_trips_screen_shake :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    fit_iso_scale_to_viewport(
        &scale, worldmodel.VIEW_WIDTH * 2, worldmodel.VIEW_HEIGHT * 2)
    screenshake_on_dust_kick(&scale)
    screenshake_update(&scale, 0.01)
    expected: geometry.Vector3 = {0.37, 0.64, 0}
    base := screenshake_apply_origin(&scale, true)
    shaken_screen := iso_to_cartesian(expected, scale)
    screenshake_restore_origin(&scale, base)

    actual, valid := cartesian_to_iso_board(shaken_screen, scale, true)
    testing.expect(t, valid)
    expect_vec2_close(t, {actual.x, actual.y}, {expected.x, expected.y},
        "board inverse under screen shake")
}

//   Verify the coordinate, inline, and component projection variants agree.
@(test)
iso_to_cartesian_variants_match_each_other :: proc(t: ^testing.T) {
    iso := make_iso_scale(640, 320, 240)
    input: geometry.Vector3 = {3, 1, -2}

    via_coord := iso_to_cartesian(input, iso)
    via_inline := iso_to_cartesian_inline(input, iso)
    via_components := iso_to_cartesian_components_inline(
        input.x, input.y, input.z, iso)

    expect_vec2_close(t, via_coord, via_inline,
        "iso_to_cartesian and iso_to_cartesian_inline should agree")
    expect_vec2_close(t, via_coord, via_components,
        "coordinate and component projection helpers should agree")
}

//   Verify the batch projection stops at the shortest input slice length.
@(test)
iso_to_cartesian_components_batch_respects_shortest_input_length :: proc(t: ^testing.T) {
    iso := make_iso_scale(800, 450, 450)

    xs: []f32 = {0, 1, 2, 3}
    ys: []f32 = {0, 1}
    zs: []f32 = {0, 0, 0}
    out: [4]geometry.Vector2

    count := iso_to_cartesian_components_batch(xs, ys, zs, out[:], iso)

    testing.expect_value(t, count, 2)
    expect_vec2_close(t, out[0], iso_to_cartesian_components_inline(0, 0, 0, iso),
        "batch projection index 0")
    expect_vec2_close(t, out[1], iso_to_cartesian_components_inline(1, 1, 0, iso),
        "batch projection index 1")
}

//   Verify the scalar selected projection path matches the batch projection.
@(test)
iso_to_cartesian_components_batch_selected_scalar_path_matches_batch :: proc(
    t: ^testing.T) {
    iso := make_iso_scale(500, 100, -50)

    xs: []f32 = {1, 2, 3, 4}
    ys: []f32 = {2, 3, 4, 5}
    zs: []f32 = {0, 1, 2, 3}

    out_batch: [4]geometry.Vector2
    out_selected: [4]geometry.Vector2

    batch_count := iso_to_cartesian_components_batch(xs, ys, zs, out_batch[:], iso)
    selected_count := iso_to_cartesian_components_batch_selected({
        xs = xs,
        ys = ys,
        zs = zs,
        out = out_selected[:],
        scale = iso,
    }, false)

    testing.expect_value(t, selected_count, batch_count)
    for i in 0..<batch_count {
        expect_vec2_close(t, out_selected[i], out_batch[i],
            "selected scalar path should match scalar batch")
    }
}

// Verify the top endpoint has square orientation, equal axes, and no Z projection.
@(test)
top_projection_is_square_and_height_independent :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    set_projection_progress(&scale, 1)
    fit_iso_scale_to_viewport(&scale, 900, 500)

    center := iso_to_cartesian({0.5, 0.5, 0}, scale)
    right := iso_to_cartesian({1, 0.5, 0}, scale)
    up := iso_to_cartesian({0.5, 1, 0}, scale)
    elevated := iso_to_cartesian({0.5, 0.5, 10}, scale)
    expect_vec2_close(t, center, scale.projection_anchor, "top-view board center")
    testing.expect_value(t, right.y, center.y)
    testing.expect_value(t, up.x, center.x)
    testing.expect(t, math.abs((right.x-center.x) - (center.y-up.y)) <= TEST_EPSILON)
    expect_vec2_close(t, elevated, center, "top view removes Z projection")
    expected: geometry.Vector3 = {0.37, 0.64, 0}
    actual, valid := cartesian_to_iso_board(iso_to_cartesian(expected, scale), scale)
    testing.expect(t, valid)
    expect_vec2_close(t, {actual.x, actual.y}, {expected.x, expected.y},
        "top-view board inverse")
}

// Verify the board and its expanded edge fit within a resized top-view viewport.
@(test)
top_projection_fit_contains_board_margin_and_keeps_anchor_centered :: proc(
    t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    set_projection_progress(&scale, 1)
    fit_iso_scale_to_viewport(&scale, 900, 500, 0.05)

    corners: [4]geometry.Vector3 = {
        {-0.05, -0.05, 0}, {-0.05, 1.05, 0},
        {1.05, -0.05, 0}, {1.05, 1.05, 0},
    }
    for corner in corners {
        projected := iso_to_cartesian(corner, scale)
        testing.expect(t, projected.x >= -TEST_EPSILON)
        testing.expect(t, projected.x <= 900+TEST_EPSILON)
        testing.expect(t, projected.y >= -TEST_EPSILON)
        testing.expect(t, projected.y <= 500+TEST_EPSILON)
    }
    expect_vec2_close(t, scale.projection_anchor, {450, 250},
        "resized top-view anchor")
    testing.expect(t, scale.projection_fit < 1)

    fit_iso_scale_to_viewport(&scale, 1200, 650, 0.05)

    testing.expect_value(t, scale.view_progress, f32(1))
    expect_vec2_close(t, scale.projection_anchor, {600, 325}, "resized top-view anchor")
}

// Verify intermediate affine poses invert the same board-plane mapping.
@(test)
intermediate_projection_round_trips_board_coordinates :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    set_projection_progress(&scale, 0.37)
    fit_iso_scale_to_viewport(&scale, 1100, 700, 0.05)
    expected: geometry.Vector3 = {0.37, 0.64, 0}
    screen := iso_to_cartesian(expected, scale)

    actual, valid := cartesian_to_iso_board(screen, scale)

    testing.expect(t, valid)
    expect_vec2_close(t, {actual.x, actual.y}, {expected.x, expected.y},
        "intermediate board inverse")
    testing.expect_value(t, actual.z, f32(0))
}

// Verify every pose uses identical cached rows for scalar and SIMD projection.
@(test)
intermediate_projection_scalar_and_simd_batches_match :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    set_projection_progress(&scale, 0.63)
    fit_iso_scale_to_viewport(&scale, 1000, 720, 0.05)
    xs: []f32 = {0, 1, 0.3, 0.8, -0.2}
    ys: []f32 = {0, 0, 0.7, 1.2, 0.5}
    zs: []f32 = {0, 0.4, 1, -0.3, 2}
    scalar: [5]geometry.Vector2
    simd_output: [5]geometry.Vector2

    scalar_count := iso_to_cartesian_components_batch(xs, ys, zs, scalar[:], scale)
    simd_count := iso_to_cartesian_components_batch_simd(
        xs, ys, zs, simd_output[:], scale)

    testing.expect_value(t, simd_count, scalar_count)
    for i in 0..<scalar_count {
        expect_vec2_close(t, simd_output[i], scalar[i],
            "intermediate scalar/SIMD parity")
    }
}

// Verify the generalized inverse rejects singular affine mappings.
@(test)
projection_inverse_rejects_singular_affine_rows :: proc(t: ^testing.T) {
    scale: worldmodel.Iso_Scale
    set_projection_progress(&scale, 1)
    fit_iso_scale_to_viewport(&scale, 900, 500)
    scale.screen_y_row = {0, 0, 0}

    _, valid := cartesian_delta_to_iso_board({}, scale)

    testing.expect(t, !valid)
}
