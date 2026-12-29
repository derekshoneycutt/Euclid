module EuclidLogicNot

using UUIDs
using ..AnimationCatalog
using ..OdinJuliaBridge
using ..EuclidAnimations
using ..EuclidLatex

include("not_content.jl")

export get_view_content, initialize, clean, loop, animation_entry

const AnimationId = UUID("9f6972f7-949b-4290-bfda-11dcbfcab409")
"""Return explanatory content for bounded negation as a Lune difference."""
function get_view_content(_state_ptr::Ptr{Cvoid})
    return EuclidLogicNotContent.get_view_content()
end

"""Create this leaf's directional Lune region."""
function create_region(state_ptr::Ptr{Cvoid}, first_center, first_radius,
    second_center, second_radius; color)
    return OdinJuliaBridge.create_new_lune(state_ptr, first_center, first_radius,
        second_center, second_radius; color)
end

"""Publish this leaf's bounded-negation explanation."""
function publish_content(state_ptr::Ptr{Cvoid})
    OdinJuliaBridge.publish_view_content(state_ptr, get_view_content)
end

const FirstCenter = Float32[0.42f0, 0.50f0, 0f0]
const SecondCenter = Float32[0.58f0, 0.50f0, 0f0]
const CircleRadius = 0.24f0
const FirstStart = FirstCenter + Float32[CircleRadius, 0f0, 0f0]
const SecondStart = SecondCenter + Float32[CircleRadius, 0f0, 0f0]
const FirstLabelPosition = Float32[0.29f0, 0.68f0, 0f0]
const SecondLabelPosition = Float32[0.68f0, 0.68f0, 0f0]
const FullSweep = 2f0 * Float32(pi)
const FirstColor = :steelblue
const SecondColor = :palevioletred1
const RegionColor = :khaki3
const LabelColor = :plum1
const RegionBaseColor = OdinJuliaBridge.bridge_color(RegionColor)
const RegionMaxAlpha = UInt8(112)
const CircleBrush = 5f0
const LabelBrush = 16f0
const TopZ = 1.4f0
const DescendDuration = 1.5f0
const DrawDuration = 6f0
const ArcMoveDuration = 2.5f0
const RiseDuration = 1.5f0
const RevealDuration = 1.5f0
const LabelRevealDuration = 1.2f0
const HoldDuration = 3f0

const PhaseDescendFirst = UInt8(0)
const PhaseDrawFirst = UInt8(1)
const PhaseArcMoveSecond = UInt8(2)
const PhaseDrawSecond = UInt8(3)
const PhaseRiseSecond = UInt8(4)
const PhaseReveal = UInt8(5)
const PhaseHold = UInt8(6)

"""Immutable native identities and cycle timing for bounded negation."""
struct AnimationState
    first_circle_id::UInt64
    second_circle_id::UInt64
    region_id::UInt64
    first_label_id::UInt64
    second_label_id::UInt64
    phase::UInt8
    timer::Float32
end

const StateKey = OdinJuliaBridge.AnimationKey{AnimationState}(0x01)

"""Return state with updated timing and unchanged native identities."""
function with_timing(state::AnimationState, phase::UInt8, timer::Float32)
    return AnimationState(state.first_circle_id, state.second_circle_id,
        state.region_id, state.first_label_id, state.second_label_id, phase, timer)
end

"""Show the two full circles, their labels, and the Lune directly."""
function show_completed(state_ptr::Ptr{Cvoid})::Bool
    state = OdinJuliaBridge.get_animation_value(state_ptr, StateKey)
    ids = (state.first_circle_id, state.second_circle_id, state.region_id,
        state.first_label_id, state.second_label_id)
    for id in ids
        OdinJuliaBridge.hide_point(state_ptr, id)
    end
    for id in (state.first_circle_id, state.second_circle_id)
        OdinJuliaBridge.set_arc_geometry(state_ptr, id, CircleRadius, 0f0, FullSweep)
    end
    set_region_final_color(state_ptr, state.region_id)
    for id in ids
        OdinJuliaBridge.show_point(state_ptr, id)
    end
    OdinJuliaBridge.hide_compass(state_ptr)
    return true
end

"""Restore the region's translucent final color."""
function set_region_final_color(state_ptr::Ptr{Cvoid}, region_id)
    color = OdinJuliaBridge.BridgeColor(RegionBaseColor.r,
        RegionBaseColor.g, RegionBaseColor.b, RegionMaxAlpha)
    OdinJuliaBridge.set_point_color(state_ptr, region_id, color)
end

"""Reset both circles, the Lune, labels, and compass for a fresh cycle."""
function reset_cycle_state(state_ptr::Ptr{Cvoid}, state::AnimationState)
    OdinJuliaBridge.hide_point_batch(state_ptr, [state.first_circle_id,
        state.second_circle_id, state.region_id, state.first_label_id,
        state.second_label_id])
    OdinJuliaBridge.set_arc_geometry(
        state_ptr, state.first_circle_id, CircleRadius, 0f0, 0f0)
    OdinJuliaBridge.set_arc_geometry(
        state_ptr, state.second_circle_id, CircleRadius, 0f0, 0f0)
    set_region_final_color(state_ptr, state.region_id)
    OdinJuliaBridge.hide_compass(state_ptr)
    EuclidAnimations.place_compass(
        state_ptr, FirstCenter, 0f0, CircleRadius, TopZ)
    OdinJuliaBridge.set_animation_value!(
        state_ptr, StateKey, with_timing(state, PhaseDescendFirst, 0f0))
end

"""Create the persistent negation entities and first construction cycle."""
function initialize(state_ptr::Ptr{Cvoid})
    first = OdinJuliaBridge.create_new_circle(
        state_ptr, FirstCenter, CircleRadius, 0f0, 0f0, FirstColor, CircleBrush)
    second = OdinJuliaBridge.create_new_circle(
        state_ptr, SecondCenter, CircleRadius, 0f0, 0f0, SecondColor, CircleBrush)
    region = create_region(state_ptr, FirstCenter, CircleRadius,
        SecondCenter, CircleRadius; color=RegionColor)
    first_label = OdinJuliaBridge.create_new_label(
        state_ptr, 'A', FirstLabelPosition, LabelColor, LabelBrush)
    second_label = OdinJuliaBridge.create_new_label(
        state_ptr, 'B', SecondLabelPosition, LabelColor, LabelBrush)
    state = AnimationState(first.host_id, second.host_id, region.host_id,
        first_label.index, second_label.index, PhaseDescendFirst, 0f0)
    reset_cycle_state(state_ptr, state)
    OdinJuliaBridge.set_compass_active(state_ptr, 3, FirstColor)
    publish_content(state_ptr)
end

"""Hide the process-global compass when negation is deselected."""
function clean(state_ptr::Ptr{Cvoid})
    OdinJuliaBridge.hide_compass(state_ptr)
end

"""Advance the first circle and transfer the compass to the second."""
function advance_first_construction_and_transfer(
    state_ptr::Ptr{Cvoid}, state::AnimationState, phase::UInt8,
    timer::Float32, dt::Float32)
    if phase == PhaseDescendFirst
        EuclidAnimations.place_visible_compass(state_ptr, FirstCenter, 0f0,
            CircleRadius, TopZ * (1f0 - clamp(timer / DescendDuration, 0f0, 1f0)))
        timer += dt
        if timer >= DescendDuration
            OdinJuliaBridge.show_point(state_ptr, state.first_circle_id)
            return PhaseDrawFirst, 0f0
        end
    elseif phase == PhaseDrawFirst
        progress = clamp(timer / DrawDuration, 0f0, 1f0)
        sweep = FullSweep * progress
        EuclidAnimations.advance_circle_compass_draw(
            state_ptr, state.first_circle_id, FirstCenter, CircleRadius,
            sweep, 0f0, FirstColor)
        timer += dt
        if timer >= DrawDuration
            OdinJuliaBridge.set_arc_geometry(
                state_ptr, state.first_circle_id, CircleRadius, 0f0, FullSweep)
            OdinJuliaBridge.show_point(state_ptr, state.first_label_id)
            EuclidAnimations.reveal_label(
                state_ptr, state.first_label_id; duration=LabelRevealDuration)
            return PhaseArcMoveSecond, 0f0
        end
    elseif phase == PhaseArcMoveSecond
        EuclidAnimations.animate_compass_arcmove(
            state_ptr, timer, ArcMoveDuration,
            FirstCenter, SecondCenter, FirstStart, SecondStart)
        timer += dt
        if timer >= ArcMoveDuration
            OdinJuliaBridge.set_compass_active(state_ptr, 3, SecondColor)
            OdinJuliaBridge.show_point(state_ptr, state.second_circle_id)
            return PhaseDrawSecond, 0f0
        end
    end
    return phase, timer
end

"""Advance the second circle and rise phases."""
function advance_second_construction(
    state_ptr::Ptr{Cvoid}, state::AnimationState, phase::UInt8,
    timer::Float32, dt::Float32)
    if phase == PhaseDrawSecond
        progress = clamp(timer / DrawDuration, 0f0, 1f0)
        sweep = FullSweep * progress
        EuclidAnimations.advance_circle_compass_draw(
            state_ptr, state.second_circle_id, SecondCenter, CircleRadius,
            sweep, 0f0, SecondColor)
        timer += dt
        if timer >= DrawDuration
            OdinJuliaBridge.set_arc_geometry(
                state_ptr, state.second_circle_id, CircleRadius, 0f0, FullSweep)
            return PhaseRiseSecond, 0f0
        end
    elseif phase == PhaseRiseSecond
        EuclidAnimations.place_compass(state_ptr, SecondCenter, FullSweep,
            CircleRadius, TopZ * clamp(timer / RiseDuration, 0f0, 1f0))
        timer += dt
        if timer >= RiseDuration
            OdinJuliaBridge.hide_compass(state_ptr)
            OdinJuliaBridge.show_point(state_ptr, state.second_label_id)
            EuclidAnimations.reveal_label(
                state_ptr, state.second_label_id; duration=LabelRevealDuration)
            set_region_final_color(state_ptr, state.region_id)
            OdinJuliaBridge.show_point(state_ptr, state.region_id)
            EuclidAnimations.reveal_region(
                state_ptr, state.region_id; duration=RevealDuration)
            return PhaseReveal, 0f0
        end
    end
    return phase, timer
end

"""Advance the Lune reveal and readable hold phases."""
function advance_region_finish(
    state_ptr::Ptr{Cvoid}, state::AnimationState, phase::UInt8,
    timer::Float32, dt::Float32)
    if phase == PhaseReveal
        timer += dt
        if timer >= RevealDuration
            OdinJuliaBridge.notify_animation_cycle_boundary(state_ptr)
            return PhaseHold, 0f0
        end
    elseif phase == PhaseHold
        timer += dt
        if timer >= HoldDuration
            reset_cycle_state(state_ptr, state)
            return PhaseDescendFirst, 0f0
        end
    end
    return phase, timer
end

"""Advance the negation construction and synchronized region reveal."""
function loop(state_ptr::Ptr{Cvoid}, dt::Float32)
    state = OdinJuliaBridge.get_animation_value(state_ptr, StateKey)
    phase, timer = state.phase, state.timer
    if phase <= PhaseArcMoveSecond
        phase, timer = advance_first_construction_and_transfer(
            state_ptr, state, phase, timer, dt)
    elseif phase <= PhaseRiseSecond
        phase, timer = advance_second_construction(
            state_ptr, state, phase, timer, dt)
    else
        phase, timer = advance_region_finish(
            state_ptr, state, phase, timer, dt)
        phase == PhaseDescendFirst && return
    end
    OdinJuliaBridge.set_animation_value!(
        state_ptr, StateKey, with_timing(state, phase, timer))
end

"""Dispatch one bridge-stable lifecycle operation for negation."""
function animation_entry(
    state_ptr::Ptr{Cvoid}, operation::Int32, dt::Float32)::Bool
    if operation == OdinJuliaBridge.ANIMATION_OPERATION_PRESENTATION_SELECTION_CHANGED
        return true
    elseif operation == OdinJuliaBridge.ANIMATION_OPERATION_ENTER
        OdinJuliaBridge.animation_content_specification(state_ptr)
        initialize(state_ptr)
    elseif operation == OdinJuliaBridge.ANIMATION_OPERATION_SHOW_COMPLETED
        return show_completed(state_ptr)
    elseif operation == OdinJuliaBridge.ANIMATION_OPERATION_TICK
        loop(state_ptr, dt)
    elseif operation == OdinJuliaBridge.ANIMATION_OPERATION_EXIT
        clean(state_ptr)
    else
        return false
    end
    return true
end

end

AnimationCatalog.animation(EuclidLogicNot.AnimationId,
    EuclidLogicNot.animation_entry)
