const MarkerRadialTrailSamples = 8f0

"""
Emit a trailing filled-circle radius particle burst for the current frame.
"""
function emit_filledcircle_radius_trail(
    state_ptr::Ptr{Cvoid}, joint_point::AbstractVector{<:Real},
    end_point::AbstractVector{<:Real}, color)

    for i in 0:MarkerRadialTrailSamples
        t = (Float32(i) / Float32(MarkerRadialTrailSamples)) +
            Float32(rand() - 0.5f0) / MarkerRadialTrailSamples
        markerpoint = joint_point + (end_point - joint_point) * t
        OdinJuliaBridge.emit_trailing_particle(state_ptr, markerpoint, color)
    end
end



"""
Animate drawing a circle sector using compass motion.

--------

Parameters:

- state_ptr : Pointer to the Euclid application state.
- timer : Elapsed animation time.
- duration : Total duration for the circle draw sequence.
- joint_point : Compass pivot position vector [x, y, z].
- start_point : Marker start point vector [x, y, z].
- angle_theta : Sweep angle in radians.
- radius : Marker radius.
- brush : Brush size for the marker host primitive.
- color : Marker and trail color.
- marker_host_id : Host id for the filled marker primitive.

Returns:

- nothing
"""
function animate_draw_circle(
    state_ptr::Ptr{Cvoid},
    timer::Real, duration::Real,
    joint_point::AbstractVector{<:Real}, start_point::AbstractVector{<:Real},
    angle_theta::Real, radius::Real;
    brush::Real=0f0,
    color=:black,
    marker_host_id::Integer=0)

    if !native_adapter_available()
        t = clamp(timer / duration, 0f0, 1f0)
        start_theta = Float32(atan(start_point[2] - joint_point[2],
            start_point[1] - joint_point[1]))
        theta = start_theta + angle_theta * t
        end_point = [
            joint_point[1] + radius * Float32(cos(theta)),
            joint_point[2] + radius * Float32(sin(theta)),
            0f0]
        OdinJuliaBridge.lock_compass_joint1(
            state_ptr, joint_point, sweep=false)
        OdinJuliaBridge.set_compass_active(state_ptr, 3, color)
        OdinJuliaBridge.lock_compass_joint2(
            state_ptr, end_point, sweep=false)
        OdinJuliaBridge.show_compass(state_ptr)
        OdinJuliaBridge.set_point_color(
            state_ptr, marker_host_id, color)
        OdinJuliaBridge.set_point_brush(
            state_ptr, marker_host_id, brush)
        OdinJuliaBridge.set_arc_geometry(
            state_ptr, marker_host_id, radius,
            start_theta, angle_theta * t)
        OdinJuliaBridge.show_point(state_ptr, marker_host_id)
        OdinJuliaBridge.emit_trailing_particle(
            state_ptr, end_point, color)
        return
    end
    request = OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_MODIFIER_DRAW_CIRCLE;
        entity=marker_host_id, second_entity=2, third_entity=3,
        elapsed=timer, duration=duration,
        start_position=joint_point, second_position=start_point,
        angle=angle_theta, radius=radius, brush=brush,
        color=OdinJuliaBridge.bridge_color(color))
    submit_native_modifier(state_ptr, request)
end

"""Draw one circle-frame sweep with the compass and a trailing particle."""
function advance_circle_compass_draw(
    state_ptr::Ptr{Cvoid}, circle_id::UInt64,
    center, radius::Real, sweep::Real, elevation::Real, color)

    place_compass(state_ptr, center, sweep, radius, elevation)
    OdinJuliaBridge.set_arc_geometry(
        state_ptr, circle_id, radius, 0f0, sweep)
    pencil = Float32[
        center[1] + radius * cos(sweep),
        center[2] + radius * sin(sweep),
        elevation]
    OdinJuliaBridge.emit_trailing_particle(state_ptr, pencil, color)
end

"""
Animate drawing a filled circular sector marker using compass motion.

--------

Parameters:

- state_ptr : Pointer to the Euclid application state.
- timer : Elapsed animation time.
- duration : Total duration for the marker draw sequence.
- joint_point : Compass pivot position vector [x, y, z].
- start_point : Marker start point vector [x, y, z].
- angle_theta : Sweep angle in radians.
- radius : Marker radius.
- brush : Brush size for the marker host primitive.
- color : Marker and trail color.
- marker_host_id : Host id for the filled marker primitive.
- formation : Form the sector behind the leg from a sweep reveal started at
  `timer <= 0` while trailing the compass tip; when false, emit the sampled
  radius trail instead.

Returns:

- nothing
"""
function animate_draw_filledcircle(
    state_ptr::Ptr{Cvoid},
    timer::Real, duration::Real,
    joint_point::AbstractVector{<:Real}, start_point::AbstractVector{<:Real},
    angle_theta::Real, radius::Real;
    brush::Real=0f0,
    color=:black,
    marker_host_id::Integer=0,
    formation::Bool=true)

    if !native_adapter_available()
        animate_filledcircle_legacy(
            state_ptr, timer, duration, joint_point, start_point,
            angle_theta, radius, brush;
            color=color, marker_host_id=marker_host_id,
            formation=formation)
        return
    end
    request = OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_MODIFIER_DRAW_FILLED_CIRCLE;
        entity=marker_host_id, second_entity=2, third_entity=3,
        elapsed=timer, duration=duration,
        start_position=joint_point, second_position=start_point,
        angle=angle_theta, radius=radius, brush=brush,
        color=OdinJuliaBridge.bridge_color(color), flag=formation)
    submit_native_modifier(state_ptr, request)
end

"""Run the legacy filled-circle fixture path when native adapters are unavailable."""
function animate_filledcircle_legacy(
    state_ptr::Ptr{Cvoid},
    timer::Real, duration::Real,
    joint_point::AbstractVector{<:Real},
    start_point::AbstractVector{<:Real},
    angle_theta::Real, radius::Real, brush::Real;
    color, marker_host_id::Integer, formation::Bool)
    t = clamp(timer / duration, 0f0, 1f0)
    start_theta = Float32(atan(start_point[2] - joint_point[2],
        start_point[1] - joint_point[1]))
    theta = start_theta + angle_theta * t
    end_point = [
        joint_point[1] + radius * Float32(cos(theta)),
        joint_point[2] + radius * Float32(sin(theta)),
        0f0]
    OdinJuliaBridge.lock_compass_joint1(
        state_ptr, joint_point, sweep=false)
    OdinJuliaBridge.set_compass_active(state_ptr, 3, color)
    OdinJuliaBridge.lock_compass_joint2(state_ptr, end_point)
    OdinJuliaBridge.show_compass(state_ptr)
    OdinJuliaBridge.set_point_color(
        state_ptr, marker_host_id, color)
    OdinJuliaBridge.set_point_brush(
        state_ptr, marker_host_id, brush)
    OdinJuliaBridge.set_arc_geometry(
        state_ptr, marker_host_id, radius,
        start_theta, angle_theta * t)
    OdinJuliaBridge.show_point(state_ptr, marker_host_id)
    if !formation
        emit_filledcircle_radius_trail(
            state_ptr, joint_point, end_point, color)
        return
    end
    OdinJuliaBridge.emit_trailing_particle(
        state_ptr, end_point, color)
    if timer <= 0
        OdinJuliaBridge.reveal_sweep!(
            state_ptr, marker_host_id, duration)
    end
end

"""
Animate a compass-only filled arc highlight sweep without mutating marker geometry.

--------

Parameters:

- state_ptr : Pointer to the Euclid application state.
- timer : Elapsed animation time.
- duration : Total duration for the highlight sweep.
- joint_point : Compass pivot position vector [x, y, z].
- start_point : Sweep start point vector [x, y, z].
- angle_theta : Sweep angle in radians.
- radius : Sweep radius.
- color : Trail and compass-active color.

Returns:

- nothing
"""
function animate_compass_fill_arc_highlight(
    state_ptr::Ptr{Cvoid},
    timer::Real, duration::Real,
    joint_point::AbstractVector{<:Real}, start_point::AbstractVector{<:Real},
    angle_theta::Real, radius::Real, color)

    if native_adapter_available()
        return submit_compass_highlight(
            state_ptr, timer, duration, joint_point, start_point, angle_theta,
            radius, color; filled=true)
    end
    t = clamp(timer / duration, 0f0, 1f0)
    start_theta = Float32(atan(start_point[2] - joint_point[2],
        start_point[1] - joint_point[1]))
    theta = start_theta + angle_theta * t

    end_point = [
        joint_point[1] + radius * Float32(cos(theta)),
        joint_point[2] + radius * Float32(sin(theta)),
        0f0]

    OdinJuliaBridge.lock_compass_joint1(state_ptr, joint_point; sweep = false)
    OdinJuliaBridge.lock_compass_joint2(state_ptr, end_point; sweep = false)
    OdinJuliaBridge.set_compass_active(state_ptr, 3, color)
    OdinJuliaBridge.show_compass(state_ptr)

    emit_filledcircle_radius_trail(state_ptr, joint_point, end_point, color)
end

"""
Animate a compass-only unfilled arc highlight sweep without mutating marker geometry.

--------

Parameters:

- state_ptr : Pointer to the Euclid application state.
- timer : Elapsed animation time.
- duration : Total duration for the highlight sweep.
- joint_point : Compass pivot position vector [x, y, z].
- start_point : Sweep start point vector [x, y, z].
- angle_theta : Sweep angle in radians.
- radius : Sweep radius.
- color : Trail and compass-active color.

Returns:

- nothing
"""
function animate_compass_arc_highlight(
    state_ptr::Ptr{Cvoid},
    timer::Real, duration::Real,
    joint_point::AbstractVector{<:Real}, start_point::AbstractVector{<:Real},
    angle_theta::Real, radius::Real, color)

    if native_adapter_available()
        return submit_compass_highlight(
            state_ptr, timer, duration, joint_point, start_point, angle_theta,
            radius, color; filled=false)
    end
    t = clamp(timer / duration, 0f0, 1f0)
    start_theta = Float32(atan(start_point[2] - joint_point[2],
        start_point[1] - joint_point[1]))
    theta = start_theta + angle_theta * t

    end_point = [
        joint_point[1] + radius * Float32(cos(theta)),
        joint_point[2] + radius * Float32(sin(theta)),
        0f0]

    OdinJuliaBridge.lock_compass_joint1(state_ptr, joint_point; sweep = false)
    OdinJuliaBridge.lock_compass_joint2(state_ptr, end_point; sweep = false)
    OdinJuliaBridge.set_compass_active(state_ptr, 3, color)
    OdinJuliaBridge.show_compass(state_ptr)

    OdinJuliaBridge.emit_trailing_particle(state_ptr, end_point, color)
end

"""Capture marker-free highlight mechanics while preserving directed sweeps."""
function submit_compass_highlight(
    state_ptr::Ptr{Cvoid}, timer::Real, duration::Real,
    center, start, angle::Real, radius::Real, color; filled::Bool)
    request = OdinJuliaBridge.native_modifier_request(
        OdinJuliaBridge.NATIVE_MODIFIER_COMPASS_HIGHLIGHT;
        entity=2, second_entity=3, elapsed=timer, duration=duration,
        start_position=center, second_position=start, angle=angle, radius=radius,
        color=OdinJuliaBridge.bridge_color(color), flag=filled)
    return submit_native_modifier(state_ptr, request)
end
