#+test
package buildermodel

import recording "../recording"
import animation_model "../../core/animation"
import storage "../../core/storage"
import corecolor "../../core/color"
import "core:testing"

Recording_Test_Fixture :: struct {
    runtime: ^Runtime,
    memory: ^animation_model.Animation_Memory,
}

// Create heap-backed Runtime and Animation_Memory fixtures for resolver tests.
recording_test_fixture_create :: proc(generation: u64) -> Recording_Test_Fixture {
    runtime := new(Runtime, context.allocator)
    memory := new(animation_model.Animation_Memory, context.allocator)
    if !animation_model.animation_memory_init(memory) {
        free(runtime, context.allocator)
        free(memory, context.allocator)
        return {}
    }
    if animation_model.animation_memory_begin_generation(memory, generation) != .Ok {
        animation_model.animation_memory_destroy(memory)
        free(runtime, context.allocator)
        free(memory, context.allocator)
        return {}
    }
    runtime.generation = generation
    return {
        runtime = runtime,
        memory = memory,
    }
}

// Release heap-backed recording test fixtures.
recording_test_fixture_destroy :: proc(fixture: Recording_Test_Fixture) {
    if fixture.memory != nil {
        animation_model.animation_memory_destroy(fixture.memory)
        free(fixture.memory, context.allocator)
    }
    if fixture.runtime != nil {
        free(fixture.runtime, context.allocator)
    }
}

@(test)
// Verify the recording headers stay within the small inline Runtime growth target.
builder_recording_runtime_storage_growth_is_bounded :: proc(t: ^testing.T) {
    recording_growth := size_of(Recording_Phase) +
        size_of(u64) * 3 + size_of(int) +
        size_of(storage.Bounded_Element_Builder(Take_Step)) +
        size_of(Finalized_Take)
    testing.expect(t, recording_growth < 256)
}

@(test)
// Verify retroactive point moves and style edits fold before point/Hide codec expansion.
builder_take_point_fold_pending_edits :: proc(t: ^testing.T) {
    fixture := recording_test_fixture_create(7)
    defer recording_test_fixture_destroy(fixture)
    runtime, memory := fixture.runtime, fixture.memory
    testing.expect(t, memory != nil)
    runtime.next_take_serial = 3
    testing.expect_value(t, builder_take_begin(runtime, memory),
        storage.Bounded_Builder_Status.Ok)
    point: Point_Identity = {
        generation = 7,
        id = 11,
    }
    runtime.points[0] = {
        identity = point,
        position = {0.25, 0.4, 0},
        color = corecolor.Color_RGBA8{12, 34, 56, 255},
        brush_size = 4,
        visible = true,
        state = .Ready,
    }
    runtime.point_count = 1
    testing.expect_value(t, builder_take_append(runtime, memory, {
        kind = .Construct_Point,
        object_id = 11,
    }), storage.Bounded_Builder_Status.Ok)
    runtime.jobs[0] = {
        identity = {
            generation = 7,
            id = 1,
        },
        kind = .Move_Point,
        point = point,
        position = {0.75, 0.6, 0},
    }
    runtime.jobs[1] = {
        identity = {
            generation = 7,
            id = 2,
        },
        kind = .Edit_Point_Style,
        point = point,
        style = {
            color_set = true,
            color = corecolor.Color_RGBA8{99, 88, 77, 255},
            brush_set = true,
            brush_size = 6,
        },
    }
    runtime.job_count = 2
    testing.expect_value(t,
        builder_take_finalize(runtime, memory), Recording_Phase.Stopped)
    testing.expect_value(t, runtime.stopped_take.shape_count, u16(1))
    testing.expect_value(t, len(runtime.stopped_take.actions), 2)
    testing.expect_value(t,
        runtime.stopped_take.actions[0].kind, recording.Action_Kind.Clear)
    testing.expect_value(t,
        runtime.stopped_take.actions[1].kind, recording.Action_Kind.Point)
    testing.expect_value(t,
        runtime.stopped_take.actions[1].first_position, {0.75, 0.6, 0})
    testing.expect_value(t, runtime.stopped_take.actions[1].brush, f32(6))
    expanded := compact_recorded_action_expand(runtime.stopped_take.actions[1], 2)
    testing.expect_value(t, recording.recording_action_valid(expanded),
        recording.Validation_Error.None)
}

@(test)
// Verify duplicate Hide steps coalesce and expand through the compact codec.
builder_take_visibility_coalesces_and_expands :: proc(t: ^testing.T) {
    fixture := recording_test_fixture_create(8)
    defer recording_test_fixture_destroy(fixture)
    runtime, memory := fixture.runtime, fixture.memory
    testing.expect(t, memory != nil)
    testing.expect_value(t, builder_take_begin(runtime, memory),
        storage.Bounded_Builder_Status.Ok)
    point: Point_Identity = {
        generation = 8,
        id = 12,
    }
    runtime.points[0] = {
        identity = point,
        position = {0.3, 0.5, 0},
        color = corecolor.WHITE,
        brush_size = 5,
        visible = true,
        state = .Ready,
    }
    runtime.point_count = 1
    testing.expect_value(t, builder_take_append(runtime, memory, {
        kind = .Construct_Point,
        object_id = 12,
    }), storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, builder_take_append(runtime, memory, {
        kind = .Hide_Point,
        object_id = 12,
    }), storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, builder_take_append(runtime, memory, {
        kind = .Hide_Point,
        object_id = 12,
    }), storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t,
        builder_take_finalize(runtime, memory), Recording_Phase.Stopped)
    testing.expect_value(t, len(runtime.stopped_take.actions), 3)
    testing.expect_value(t,
        runtime.stopped_take.actions[2].kind, recording.Action_Kind.Hide)
    hide := compact_recorded_action_expand(
        runtime.stopped_take.actions[2], 3)
    testing.expect_value(t, recording.recording_action_valid(hide),
        recording.Validation_Error.None)
}

@(test)
// Verify failed and empty Builder takes publish no stopped action slice.
builder_take_failed_and_empty_shapes_publish_no_take :: proc(t: ^testing.T) {
    runtime := new(Runtime, context.allocator)
    defer free(runtime, context.allocator)
    memory := new(animation_model.Animation_Memory, context.allocator)
    defer free(memory, context.allocator)
    testing.expect(t, animation_model.animation_memory_init(memory))
    defer animation_model.animation_memory_destroy(memory)
    testing.expect_value(t,
        animation_model.animation_memory_begin_generation(memory, 9),
        animation_model.Animation_Memory_Status.Ok)
    runtime.generation = 9
    testing.expect_value(t,
        builder_take_begin(runtime, memory), storage.Bounded_Builder_Status.Ok)
    runtime.points[0] = {
        identity = {
            generation = 9,
            id = 1,
        },
        state = .Failed,
    }
    runtime.point_count = 1
    testing.expect_value(t, builder_take_append(runtime, memory, {
        kind = .Construct_Point,
        object_id = 1,
    }), storage.Bounded_Builder_Status.Ok)
    testing.expect_value(t, builder_take_finalize(runtime, memory), Recording_Phase.Idle)
    testing.expect_value(t, len(runtime.stopped_take.actions), 0)
    testing.expect_value(t, runtime.take_steps.count, 0)
}
