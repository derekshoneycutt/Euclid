package worldmodel

import portable_color "../../../core/color"
import geometry "../../../core/geometry"

TOOL_LENGTH :: 0.35

MAX_TOOL_BRUSH_OCCLUDERS :: 2

// Authored drawing sizes are exact at this reference viewport and projection.
VIEW_WIDTH :: 900
VIEW_HEIGHT :: 500

WORLD_ZOOM_MAX_FACTOR :: f32(2.5)
WORLD_ZOOM_TRANSITION_SECONDS :: f32(0.25)
WORLD_ZOOM_MAX_FRAME_DELTA :: f32(0.05)

// Iso_Scale owns display projection and screen-shake state.
Iso_Scale :: struct {
    scale: f32,
    x_offset: f32,
    y_offset: f32,
    half_scale: f32,
    quarter_scale: f32,
    screen_x_row: geometry.Vector3,
    screen_y_row: geometry.Vector3,
    view_right: geometry.Vector3,
    view_up: geometry.Vector3,
    view_forward: geometry.Vector3,
    projection_anchor: geometry.Vector2,
    effective_uniform_size: f32,
    effective_projection_size: f32,
    view_progress: f32,
    view_target_progress: f32,
    view_transition_start: f32,
    view_transition_elapsed: f32,
    view_transition_active: bool,
    projection_fit: f32,
    projection_anchor_valid: bool,
    affine_rows_valid: bool,
    zoom: f32,
    zoom_focus: geometry.Vector2,
    zoom_focus_initialized: bool,
    viewport_width: f32,
    viewport_height: f32,
    board_margin: f32,
    zoom_transition_active: bool,
    zoom_transition_elapsed: f32,
    zoom_transition_start_zoom: f32,
    zoom_transition_target_zoom: f32,
    zoom_transition_start_focus: geometry.Vector2,
    zoom_transition_target_focus: geometry.Vector2,
    main_light_dir: geometry.Vector3,
    use_directional_shadow: bool,
    screenshake_trauma: f32,
    screenshake_elapsed: f32,
    screenshake_offset_x: f32,
    screenshake_offset_y: f32,
    screenshake_phase: f32,
}

// Euclid_Drawing_Surface defines the display-owned world drawing plane.
Euclid_Drawing_Surface :: struct {
    zeros: geometry.Vector3,
    right_up: geometry.Vector3,
    left_down: geometry.Vector3,
    right_down: geometry.Vector3,
    color: portable_color.Color_RGBA8,
    edge_color: portable_color.Color_RGBA8,
    edge_size: f32,
}

ISO_SCALE_VALUE :: 800

ISO_X_OFFSET :: 450

ISO_Y_OFFSET :: 450

BACKGROUND_COLOR :: portable_color.Color_RGBA8{36, 5, 16, 255}

TOOL_COLOR :: portable_color.Color_RGBA8{160, 135, 135, 255}

SURFACE_COLOR :: portable_color.Color_RGBA8{25, 25, 25, 255}

SURFACE_EDGE_SIZE :: 0.05

SURFACE_EDGE_COLOR :: portable_color.Color_RGBA8{96, 65, 76, 255}
