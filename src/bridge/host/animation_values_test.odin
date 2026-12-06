package julia_host

import bridge_scene "../scene"

import bridge_animation "../animation"

import bridgemodel "../model"
import geometry "../../core/geometry"

import shapemodel "../../shapes/model"

import animation_model "../../core/animation"
import particles "../../particles"

import "../../core"

import "base:runtime"
import "core:mem"
import "core:testing"
import "core:log"

//   Allocate one generation-ready host state for copied value ABI tests.
animation_value_test_state_create :: proc(
    generation: u64 = 1) -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    state^.saved_context = context
    if !bridge_animation.animation_storage_init(
        &state^.animation_memory,
        &state^.animation_values,
        &state^.dynview_documents) ||
        bridge_animation.animation_storage_begin_generation(
            &state^.animation_memory,
            &state^.animation_values,
            &state^.dynview_documents,
            generation) != .Ok {
        bridge_animation.animation_storage_destroy(
            &state^.animation_memory,
            &state^.animation_values,
            &state^.dynview_documents)
        free(state)
        return nil
    }
    return state
}

//   Destroy one host state allocated for copied value ABI tests.
animation_value_test_state_destroy :: proc(state: ^core.Euclid_General_State) {
    bridge_animation.animation_storage_destroy(
        &state^.animation_memory,
        &state^.animation_values,
        &state^.dynview_documents)
    free(state)
}

// Create one canonical transform entity for mixed transaction tests.
animation_value_test_entity :: proc(
    world: ^shapemodel.Shape_World,
    position: geometry.Vector3) -> shapemodel.Shape_Entity {
    entity: shapemodel.Shape_Entity
    assert(shapemodel.shape_world_create_entity(world, &entity) == .Ok)
    assert(shapemodel.shape_component_insert(&world^.transforms, &world^.registry,
        entity, shapemodel.Shape_Transform{
            position = position,
        }) == .Ok)
    return entity
}

//   Verify copied ABI storage round-trips without retaining caller pointers.
@(test)
animation_value_abi_round_trips_copied_bytes :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    source: [4]u8 = {1, 2, 3, 4}
    identity: Animation_Value_Abi_Identity = {
        key = 7,
        schema_low = 11,
        schema_high = 12,
    }
    testing.expect_value(t, set_animation_value(
        state, identity, raw_data(source[:]), 4), i32(bridgemodel.BRIDGE_STATUS_OK))
    source = {9, 9, 9, 9}

    destination: [4]u8
    testing.expect_value(t, get_animation_value(
        state, identity, raw_data(destination[:]), 4), i32(bridgemodel.BRIDGE_STATUS_OK))
    testing.expect(t, mem.compare(destination[:], []u8{1, 2, 3, 4}) == 0)
}

//   Verify malformed pointers, keys, schemas, and sizes return stable statuses.
@(test)
animation_value_abi_rejects_malformed_calls :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    payload: [1]u8 = {1}
    pointer := raw_data(payload[:])

    testing.expect_value(t, set_animation_value(nil, {
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }, pointer, 1), i32(bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE))
    testing.expect_value(t, set_animation_value(state, {
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }, nil, 1), i32(bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT))
    testing.expect_value(t, set_animation_value(state, {
        key = 0,
        schema_low = 1,
        schema_high = 1,
    }, pointer, 1), i32(bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT))
    testing.expect_value(t, set_animation_value(state, {
        key = 1,
        schema_low = 0,
        schema_high = 0,
    }, pointer, 1), i32(bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT))
    testing.expect_value(t, set_animation_value(state, {
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }, pointer, 0), i32(bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT))
}

//   Verify missing and mismatched reads never alter caller-owned destination bytes.
@(test)
animation_value_abi_preserves_destination_on_rejection :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    source: [2]u8 = {4, 5}
    _ = set_animation_value(state, {
        key = 1,
        schema_low = 2,
        schema_high = 3,
    }, raw_data(source[:]), 2)
    destination: [2]u8 = {8, 9}

    testing.expect_value(t, get_animation_value(state, {
        key = 2,
        schema_low = 2,
        schema_high = 3,
    }, raw_data(destination[:]), 2), i32(bridgemodel.BRIDGE_STATUS_NOT_FOUND))
    testing.expect_value(t, get_animation_value(state, {
        key = 1,
        schema_low = 2,
        schema_high = 4,
    }, raw_data(destination[:]), 2), i32(bridgemodel.BRIDGE_STATUS_SCHEMA_MISMATCH))
    testing.expect_value(t, get_animation_value(state, {
        key = 1,
        schema_low = 2,
        schema_high = 3,
    }, raw_data(destination[:]), 1), i32(bridgemodel.BRIDGE_STATUS_SCHEMA_MISMATCH))
    testing.expect(t, mem.compare(destination[:], []u8{8, 9}) == 0)
}

//   Verify tick reads fall back to their snapshot and newest staged write.
animation_value_test_stage_pending_writes :: proc(
    t: ^testing.T,
    state: ^core.Euclid_General_State,
    identity: Animation_Value_Abi_Identity) {
    pending_values: [2]u8 = {2, 3}
    for &value in pending_values {
        testing.expect_value(t, set_animation_value(
            state, identity, &value, size_of(value)),
            i32(bridgemodel.BRIDGE_STATUS_OK))
    }
}

//   Verify tick reads fall back to their snapshot and newest staged write.
@(test)
animation_value_abi_reads_snapshot_and_newest_pending_write :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    identity: Animation_Value_Abi_Identity = {
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }
    canonical: [1]u8 = {1}
    _ = set_animation_value(
        state, identity, raw_data(canonical[:]), len(canonical))
    snapshot := new(bridgemodel.Animation_Query_Snapshot, context.allocator)
    defer free(snapshot)
    snapshot^.animation_values_valid = animation_model.animation_value_store_pack(
        &state^.animation_values,
        state^.animation_values.generation,
        &snapshot^.animation_values) == .Ok
    batch: bridgemodel.Scene_Command_Batch
    state^.scene_command_batch_target = &batch
    state^.animation_query_snapshot_target = snapshot
    destination: [1]u8

    testing.expect_value(t, get_animation_value(
        state, identity, raw_data(destination[:]), len(destination)),
        i32(bridgemodel.BRIDGE_STATUS_OK))
    testing.expect_value(t, destination[0], u8(1))
    animation_value_test_stage_pending_writes(t, state, identity)
    testing.expect_value(t, get_animation_value(
        state, identity, raw_data(destination[:]), len(destination)),
        i32(bridgemodel.BRIDGE_STATUS_OK))
    testing.expect_value(t, destination[0], u8(3))

    state^.scene_command_batch_target = nil
    state^.animation_query_snapshot_target = nil
    testing.expect_value(t, get_animation_value(
        state, identity, raw_data(destination[:]), len(destination)),
        i32(bridgemodel.BRIDGE_STATUS_OK))
    testing.expect_value(t, destination[0], u8(1))
}

//   Verify one valid mixed batch publishes its scene command and typed write.
@(test)
animation_value_batch_commits_scene_and_typed_state :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    world := &state^.shape_world
    animation := &interface.null_animation
    state^.julia_interface = &interface
    interface.current_animation = animation
    entity := animation_value_test_entity(world, {})
    identity: animation_model.Animation_Value_Identity = {
        generation = 1,
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }
    _ = animation_model.animation_value_store_set(
        &state^.animation_values, identity, []u8{1})
    batch: bridgemodel.Scene_Command_Batch = {
        animation = animation,
        command_count = 1,
    }
    batch.commands[0] = {
        kind = .Set_Shape_Position,
        entity = shapemodel.shape_entity_pack(entity),
        position = {2, 3, 4},
    }
    _ = animation_model.animation_value_pending_append(
        &batch.animation_value_writes, identity, []u8{2})

    testing.expect(t, bridge_scene.commit_scene_command_batch(state, &batch))
    transform, found := shapemodel.shape_component_get(
        &world.transforms, &world.registry, entity)
    testing.expect(t, found && transform^.position == geometry.Vector3{2, 3, 4})
    destination: [1]u8
    testing.expect_value(t, animation_model.animation_value_store_copy(
        &state^.animation_values, identity, destination[:]),
        animation_model.Animation_Value_Status.Ok)
    testing.expect_value(t, destination[0], u8(2))
}

//   Verify an invalid scene tail preserves canonical typed state.
@(test)
animation_value_batch_rejects_typed_write_with_invalid_scene :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    animation := &interface.null_animation
    state^.julia_interface = &interface
    interface.current_animation = animation
    identity: animation_model.Animation_Value_Identity = {
        generation = 1,
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }
    _ = animation_model.animation_value_store_set(
        &state^.animation_values, identity, []u8{1})
    batch: bridgemodel.Scene_Command_Batch = {
        animation = animation,
        command_count = 1,
    }
    batch.commands[0] = {
        kind = .Set_Shape_Position,
        entity = shapemodel.shape_entity_pack({
            slot = 1,
            generation = 1,
        }),
        position = {2, 3, 4},
    }
    _ = animation_model.animation_value_pending_append(
        &batch.animation_value_writes, identity, []u8{2})

    testing.expect(t, !bridge_scene.commit_scene_command_batch(state, &batch))
    destination: [1]u8
    _ = animation_model.animation_value_store_copy(
        &state^.animation_values, identity, destination[:])
    testing.expect_value(t, destination[0], u8(1))
}

//   Verify malformed typed state preserves canonical scene state.
@(test)
animation_value_batch_rejects_scene_with_invalid_typed_write :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    world := &state^.shape_world
    animation := &interface.null_animation
    state^.julia_interface = &interface
    interface.current_animation = animation
    entity := animation_value_test_entity(world, {9, 9, 9})
    batch: bridgemodel.Scene_Command_Batch = {
        animation = animation,
        command_count = 1,
    }
    batch.commands[0] = {
        kind = .Set_Shape_Position,
        entity = shapemodel.shape_entity_pack(entity),
        position = {2, 3, 4},
    }
    _ = animation_model.animation_value_pending_append(&batch.animation_value_writes, {
        generation = 1,
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }, []u8{2})
    batch.animation_value_writes.entries[0].payload_offset =
        i32(animation_model.ANIMATION_VALUE_TOTAL_PAYLOAD_BYTES)

    testing.expect(t, !bridge_scene.commit_scene_command_batch(state, &batch))
    transform, found := shapemodel.shape_component_get(
        &world.transforms, &world.registry, entity)
    testing.expect(t, found && transform^.position == geometry.Vector3{9, 9, 9})
}

//   Verify runtime generation rejection prevents stale typed publication.
@(test)
animation_value_stale_tick_does_not_commit_typed_write :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    service := new(Julia_Runtime_Service, context.allocator)
    service^.bootstrap_allocator = context.allocator
    testing.expect_value(t, init_julia_runtime_mailboxes(service),
        runtime.Allocator_Error.None)
    defer destroy_julia_runtime_service(service)
    animation := &interface.null_animation
    state^.julia_interface = &interface
    state^.julia_runtime_service = service
    interface.current_animation = animation
    interface.selected_animation = animation
    service.animation_generation = 2
    identity: animation_model.Animation_Value_Identity = {
        generation = 1,
        key = 1,
        schema_low = 1,
        schema_high = 1,
    }
    _ = animation_model.animation_value_store_set(
        &state^.animation_values, identity, []u8{1})
    slot := &service.animation_tick_slots[0]
    slot.state = .Accepted
    slot.generation = 1
    slot.sequence = 1
    slot.animation = animation
    slot.scene_batch.animation = animation
    _ = animation_model.animation_value_pending_append(
        &slot.scene_batch.animation_value_writes, identity, []u8{2})

    testing.expect(t, !publish_available_animation_tick(state))
    destination: [1]u8
    _ = animation_model.animation_value_store_copy(
        &state^.animation_values, identity, destination[:])
    testing.expect_value(t, destination[0], u8(1))
}

// Prepare one completed tick with a recorded authored interval.
prepare_manual_animation_tick_slot :: proc(
    service: ^Julia_Runtime_Service,
    animation: ^bridgemodel.Euclid_Julia_Animation_Interface) ->
        ^bridgemodel.Animation_Tick_Slot {
    slot := &service^.animation_tick_slots[0]
    slot^.state = .Accepted
    slot^.generation = service^.animation_generation
    slot^.sequence = 1
    slot^.animation = animation
    slot^.effective_progress = 0.25
    slot^.scene_batch.animation = animation
    slot^.scene_batch.animation_generation = service^.animation_generation
    slot^.scene_batch.tick_sequence = 1
    slot^.scene_batch.animation_progress = slot^.effective_progress
    slot^.formation_intervals[0] = {
        step = 1,
        generation = service^.animation_generation,
        authored_seconds = 0.25,
    }
    slot^.formation_interval_count = 1
    service^.animation_tick_pending = true
    return slot
}

// Verify a current scene batch commits without reserving presentation storage.
@(test)
animation_tick_commits_without_view_candidate :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    particles.formation_reset_generation(&state^.particle_system, 7)
    interface: bridgemodel.Euclid_Julia_Interface
    service := new(Julia_Runtime_Service, context.allocator)
    service^.bootstrap_allocator = context.allocator
    testing.expect_value(t, init_julia_runtime_mailboxes(service),
        runtime.Allocator_Error.None)
    defer destroy_julia_runtime_service(service)
    animation := &interface.null_animation
    state^.julia_interface = &interface
    state^.julia_runtime_service = service
    interface.current_animation = animation
    interface.selected_animation = animation
    service.animation_generation = 7
    slot := prepare_manual_animation_tick_slot(service, animation)

    testing.expect(t, publish_available_animation_tick(state))
    testing.expect_value(t, service.animation_last_committed_sequence, u64(1))
    testing.expect_value(t, service.animation_progress, 0.25)
    testing.expect_value(t, state^.particle_system.formation.accepted_progress, 0.25)
    testing.expect(t, !service.animation_tick_pending)
    testing.expect_value(t, slot.state, bridgemodel.Animation_Tick_Slot_State.Free)
    for snapshot in service.view_snapshots {
        testing.expect_value(t, snapshot.state, bridgemodel.View_Snapshot_Slot_State.Free)
    }
}

// Dense figures fit one bounded atomic batch without expanding immutable-state writes.
@(test)
animation_completed_dense_scene_batch_preserves_atomic_capacity :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    state^.julia_interface = &interface
    interface.current_animation = &interface.null_animation
    entity := animation_value_test_entity(&state^.shape_world, {})
    batch := new(bridge_scene.Scene_Command_Batch, context.allocator)
    defer free(batch)
    batch^.animation = interface.current_animation
    batch^.animation_generation = 1
    batch^.tick_sequence = 1
    batch^.command_count = bridge_scene.SCENE_COMMAND_BATCH_CAPACITY
    testing.expect(t, batch^.command_count >
        animation_model.ANIMATION_VALUE_PENDING_WRITE_CAPACITY)
    for &command, index in batch^.commands {
        command = {
            kind = .Set_Shape_Position,
            entity = shapemodel.shape_entity_pack(entity),
            position = {
                f32(index) / f32(bridge_scene.SCENE_COMMAND_BATCH_CAPACITY), 0, 0,
            },
        }
    }
    testing.expect(t, bridge_scene.commit_scene_command_batch(state, batch))
    transform, found := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry, entity)
    testing.expect(t, found)
    testing.expect_value(t, transform.position.x,
        f32(bridge_scene.SCENE_COMMAND_BATCH_CAPACITY - 1) /
            f32(bridge_scene.SCENE_COMMAND_BATCH_CAPACITY))
}

// Reject completion results after Play, reset, selection, generation or sequence changes.
@(test)
animation_completed_results_require_current_held_intent :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    defer animation_value_test_state_destroy(state)
    service := new(Julia_Runtime_Service, context.allocator)
    defer free(service)
    interface: bridgemodel.Euclid_Julia_Interface
    other: bridgemodel.Euclid_Julia_Animation_Interface
    state^.julia_interface = &interface
    interface.current_animation = &interface.null_animation
    interface.selected_animation = interface.current_animation
    service^.animation_generation = 7
    slot := &service^.animation_tick_slots[0]
    slot^ = {
        generation = 7,
        sequence = 3,
        animation = interface.current_animation,
        show_completed = true,
    }
    playback := &state^.ui_runtime.playback
    playback^.construction_paused = true
    playback^.completion_requested = true
    testing.expect(t, animation_tick_matches_current(state, service, slot))
    playback^.completion_requested = false
    testing.expect(t, !animation_tick_matches_current(state, service, slot))
    playback^.completion_requested = true
    interface.pending_animation_reset = true
    testing.expect(t, !animation_tick_matches_current(state, service, slot))
    interface.pending_animation_reset = false
    interface.selected_animation = &other
    testing.expect(t, !animation_tick_matches_current(state, service, slot))
    interface.selected_animation = interface.current_animation
    service^.animation_generation = 8
    testing.expect(t, !animation_tick_matches_current(state, service, slot))
    service^.animation_generation = 7
    service^.animation_last_committed_sequence = 3
    testing.expect(t, !animation_tick_matches_current(state, service, slot))
}

// Count expected publication diagnostics without using the failing test logger.
animation_completion_test_log :: proc(
    data: rawptr, level: log.Level, _: string, _: log.Options,
    _ := #caller_location) {
    if level == .Error {
        (^int)(data)^ += 1
    }
}

// Completion publication preserves authored time and failure leaves the held scene intact.
@(test)
animation_completed_publication_is_transactional_and_not_elapsed_time :: proc(
    t: ^testing.T) {
    errors := 0
    previous_logger := context.logger
    context.logger = {
        procedure = animation_completion_test_log,
        data = &errors,
    }
    defer context.logger = previous_logger
    outcomes: [2]bool = {false, true}
    for rejected in outcomes {
        state := animation_value_test_state_create()
        defer animation_value_test_state_destroy(state)
        interface: bridgemodel.Euclid_Julia_Interface
        service := new(Julia_Runtime_Service, context.allocator)
        service^.bootstrap_allocator = context.allocator
        testing.expect_value(t, init_julia_runtime_mailboxes(service),
            runtime.Allocator_Error.None)
        defer destroy_julia_runtime_service(service)
        state^.julia_interface = &interface
        state^.julia_runtime_service = service
        interface.current_animation = &interface.null_animation
        interface.selected_animation = interface.current_animation
        service^.animation_generation = 7
        particles.formation_reset_generation(
            &state^.particle_system, service^.animation_generation)
        service^.animation_progress = 0.25
        state^.ui_runtime.playback.construction_paused = true
        state^.ui_runtime.playback.completion_requested = true
        service^.animation_tick_slots[0] = {
            state = .Accepted,
            generation = 7,
            sequence = 1,
            animation = interface.current_animation,
            show_completed = true,
            effective_progress = 0.25,
            scene_batch = {
                animation = interface.current_animation,
                animation_generation = 7,
                tick_sequence = 1,
                animation_progress = 0.25,
                overflowed = rejected,
            },
        }
        testing.expect_value(t, publish_available_animation_tick(state), !rejected)
        testing.expect_value(t, service^.animation_progress, 0.25)
        testing.expect_value(t, state^.ui_runtime.playback.completed, !rejected)
        testing.expect_value(t, state^.ui_runtime.playback.completion_failed, rejected)
        testing.expect(t, !state^.ui_runtime.playback.completion_requested)
        testing.expect(t, state^.ui_runtime.playback.construction_paused)
    }
    testing.expect_value(t, errors, 1)
}

// Verify coalesced tick time is copied into its immutable publication candidate.
@(test)
animation_tick_effective_progress_includes_accumulated_dt :: proc(t: ^testing.T) {
    state := animation_value_test_state_create()
    testing.expect(t, state != nil)
    defer animation_value_test_state_destroy(state)
    interface: bridgemodel.Euclid_Julia_Interface
    service := new(Julia_Runtime_Service, context.allocator)
    service^.bootstrap_allocator = context.allocator
    testing.expect_value(t, init_julia_runtime_mailboxes(service),
        runtime.Allocator_Error.None)
    defer destroy_julia_runtime_service(service)
    state^.julia_interface = &interface
    state^.julia_runtime_service = service
    interface.current_animation = &interface.null_animation
    service.animation_generation = 4
    service.animation_progress = 1.25
    coalesce_animation_tick(service, 0.1, 0.1, false)
    coalesce_animation_tick(service, 0.1, 0.1, false)
    total_dt := min(0.05 + service.animation_accumulated_dt,
        MAX_ACCUMULATED_ANIMATION_DT)
    slot := new(bridgemodel.Animation_Tick_Slot, context.allocator)
    defer free(slot, context.allocator)

    fill_animation_tick_slot(state, slot, total_dt, total_dt, false)

    testing.expect_value(t, slot^.dt, 0.25)
    testing.expect_value(t, slot^.effective_progress, 1.5)
    testing.expect_value(t, service.animation_progress, 1.25)
}
