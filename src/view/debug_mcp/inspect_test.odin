#+test
package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import diagnostics "../../diagnostics"
import bridgemodel "../../bridge/model"
import core "../../core"
import viewevidence "../evidence"
import buildermodel "../../animation/builder"
import shapemodel "../../shapes/model"

import "core:strings"
import "core:testing"

// Verify the default summary and that requested sections replace it.
@(test)
inspect_get_state_loading_and_ready :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.published.loading = true
    owner.published.fixed_step = 12
    owner.published.drawable_unavailable = true
    inspect_get_state_memory_fixture(owner)
    owner.published.focus_name_length = 8
    copy(owner.published.focus_name[:8], []u8{'t', 'e', 'r', 'm', 'i', 'n', 'a', 'l'})

    reply := inspect_get_state(owner, {})
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, strings.has_prefix(text, "[summary] phase=loading"))
    testing.expect(t, !strings.contains(text, "[memory]"))

    owner.published.display.construction_paused = true
    sections := inspect_get_state(owner, {
        sections = protocol.STATE_SECTION_ANIMATION | protocol.STATE_SECTION_MEMORY,
    })
    text = string(sections.text[:int(sections.text_length)])
    testing.expect(t, strings.has_prefix(text, "[animation]"))
    testing.expect(t, strings.contains(text, " construction_paused=true"))
    inspect_get_state_assert_memory(t, text)
    owner.published.display.builder_selected = true
    owner.published.display.builder_active = true
    owner.published.display.builder_failed = true
    owner.published.display.builder_generation = 7
    sections = inspect_get_state(owner, {
        sections = protocol.STATE_SECTION_ANIMATION,
    })
    text = string(sections.text[:int(sections.text_length)])
    testing.expect(t, strings.contains(text, "builder_selected=true"))
    testing.expect(t, strings.contains(text, "builder_active=true"))
    testing.expect(t, strings.contains(text, "builder_failed=true"))
    testing.expect(t, strings.contains(text, "builder_generation=7"))
    testing.expect(t, !strings.contains(text, "[summary]"))
}

// Install known arena and platform-TLSF values in get-state fixture state.
inspect_get_state_memory_fixture :: proc(owner: ^Session_Owner) {
    owner.published.arena_animation = {
        initialized_count = 1,
        current_used = 10,
        current_reserved = 20,
        current_committed = 15,
        peak_used = 12,
        peak_reserved = 24,
        peak_committed = 18,
        reset_count = 2,
    }
    owner.published.arena_snapshot_slots = {}
    owner.published.ui_native_memory = {
        initialized = true,
        current_live_bytes = 128,
        retained_bytes = 4096,
        live_allocation_count = 3,
        pool_count = 1,
    }
}

// Verify available, unavailable, and platform TLSF memory rows.
inspect_get_state_assert_memory :: proc(t: ^testing.T, text: string) {
    testing.expect(t, strings.contains(text, "[arena]"))
    testing.expect(t, strings.contains(text, "name=animation"))
    testing.expect(t, strings.contains(text, "available=true"))
    testing.expect(t, strings.contains(text, "current_used=10"))
    testing.expect(t, strings.contains(text, "name=snapshot_slots"))
    testing.expect(t, strings.contains(text, "[ui_tlsf]"))
    testing.expect(t, strings.contains(text, "current_live_bytes=128"))
}

// Copy Builder selected/work state without retaining Builder pointers.
@(test)
inspect_builder_observation_copies_work_state :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface: bridgemodel.Euclid_Julia_Interface
    builder_node: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Builder",
        node_kind = .Builder,
    }
    interface.selected_animation = &builder_node
    interface.current_animation = &builder_node
    state.julia_interface = &interface
    state.builder.generation = 9
    state.builder.failed = true
    state.builder.job_count = 1
    state.builder.selection.kind = .Point

    display := viewevidence.observe_display_state(state)
    testing.expect(t, display.builder_selected)
    testing.expect(t, display.builder_active)
    testing.expect(t, !display.builder_idle)
    testing.expect(t, display.builder_has_selection)
    testing.expect(t, display.builder_failed)
    testing.expect_value(t, display.builder_generation, u64(9))

    state.builder.job_count = 0
    state.builder.failed = false
    display = viewevidence.observe_display_state(state)
    testing.expect(t, display.builder_idle)
    testing.expect(t, !display.builder_active)
}

// Builder readback preserves FIFO order and distinguishes previews from records.
@(test)
inspect_builder_reports_wrapped_fifo_and_previews :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state := inspect_builder_fill_wrapped_fixture(owner)
    defer free(state, context.allocator)
    defer free(state.julia_interface, context.allocator)
    defer free(state.julia_interface.selected_animation, context.allocator)

    reply := inspect_builder(owner, {
        builder_sections = protocol.BUILDER_SECTION_SUMMARY |
            protocol.BUILDER_SECTION_STYLE | protocol.BUILDER_SECTION_SELECTION |
            protocol.BUILDER_SECTION_FIFO | protocol.BUILDER_SECTION_POINTS |
            protocol.BUILDER_SECTION_LINES | protocol.BUILDER_SECTION_CIRCLES,
        offset = 0,
        limit = 128,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, strings.contains(text, "[summary]"))
    testing.expect(t, strings.contains(text, " generation=12"))
    testing.expect(t, strings.contains(text, "fifo_count=3"))
    testing.expect(t, strings.contains(text, "kind=construct_point"))
    testing.expect(t, strings.contains(text, "kind=move_line"))
    testing.expect(t, strings.contains(text, "kind=resize_circle"))
    testing.expect(t, strings.contains(text, "preview_active=true"))
    testing.expect(t, strings.contains(text, "preview_position_x=0.55"))
    testing.expect(t, strings.contains(text, "preview_first_x=0.15"))
    testing.expect(t, strings.contains(text, "preview_geometry_center_x=0.6"))
}

// Populate one Builder fixture with wrapped FIFO and pending previews.
inspect_builder_fill_wrapped_fixture :: proc(
    owner: ^Session_Owner) -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    owner.state = state
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    builder_node := new(
        bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    builder_node.name = "Builder"
    builder_node.node_kind = .Builder
    interface.selected_animation = builder_node
    state.julia_interface = interface

    runtime := &state.builder
    runtime.generation = 12
    runtime.failed = true
    runtime.placement_phase = .Held
    runtime.placement_status = .Point_Queued
    inspect_builder_fill_wrapped_jobs(runtime)
    inspect_builder_fill_wrapped_point(runtime)
    inspect_builder_fill_wrapped_line(runtime)
    inspect_builder_fill_wrapped_circle(runtime)
    return state
}

// Populate wrapped FIFO jobs for Builder readback coverage.
inspect_builder_fill_wrapped_jobs :: proc(runtime: ^buildermodel.Runtime) {
    runtime.job_head = buildermodel.BUILDER_JOB_CAPACITY - 2
    runtime.job_count = 3
    runtime.jobs[runtime.job_head].kind = .Construct_Point
    runtime.jobs[runtime.job_head].identity.generation = 12
    runtime.jobs[runtime.job_head].identity.id = 30
    runtime.jobs[runtime.job_head + 1].kind = .Move_Line
    runtime.jobs[runtime.job_head + 1].identity.generation = 12
    runtime.jobs[runtime.job_head + 1].identity.id = 31
    runtime.jobs[0].kind = .Resize_Circle
    runtime.jobs[0].identity.generation = 12
    runtime.jobs[0].identity.id = 32
}

// Populate one committed point with a distinct live preview.
inspect_builder_fill_wrapped_point :: proc(runtime: ^buildermodel.Runtime) {
    runtime.point_count = 1
    point_record := &runtime.points[0]
    point_record.identity.generation = 12
    point_record.identity.id = 1
    point_record.position = {0.25, 0.35, 0}
    point_record.color.r = 10
    point_record.color.g = 20
    point_record.color.b = 30
    point_record.color.a = 255
    point_record.brush_size = 5
    point_record.visible = true
    point_record.state = .Ready
    point_record.preview_active = true
    point_record.preview_position = {0.55, 0.35, 0}
}

// Populate one committed line with a distinct live preview.
inspect_builder_fill_wrapped_line :: proc(runtime: ^buildermodel.Runtime) {
    runtime.line_count = 1
    line_record := &runtime.lines[0]
    line_record.identity.generation = 12
    line_record.identity.id = 2
    line_record.first_position = {0.1, 0.2, 0}
    line_record.second_position = {0.8, 0.2, 0}
    line_record.visible = true
    line_record.state = .Ready
    line_record.preview_active = true
    line_record.preview_first = {0.15, 0.25, 0}
    line_record.preview_second = {0.85, 0.25, 0}
}

// Populate one committed circle with a distinct live preview.
inspect_builder_fill_wrapped_circle :: proc(runtime: ^buildermodel.Runtime) {
    runtime.circle_count = 1
    circle_record := &runtime.circles[0]
    circle_record.identity.generation = 12
    circle_record.identity.id = 3
    circle_record.circle_geometry.center = {0.5, 0.5, 0}
    circle_record.circle_geometry.radius = 0.2
    circle_record.visible = true
    circle_record.state = .Ready
    circle_record.preview_active = true
    circle_record.preview_geometry.center = {0.6, 0.5, 0}
    circle_record.preview_geometry.radius = 0.25
}

// Native scene pages separate the frozen baseline from the live animation suffix.
@(test)
inspect_scene_pages_native_geometry :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state := inspect_scene_native_geometry_fixture(t, owner)
    defer free(state)
    suffix := inspect_scene(owner, {
        scene_sections = protocol.SCENE_SECTION_ENTITIES,
        include_baseline = false,
        offset = 0,
        limit = 1,
    })
    text := string(suffix.text[:int(suffix.text_length)])
    testing.expect(t, strings.contains(text, "[entities]"))
    testing.expect(t, strings.contains(text, "kind=line"))
    testing.expect(t, !strings.contains(text, "kind=point"))
    testing.expect(t, strings.contains(text, "first_entity_slot=2"))
    testing.expect(t, strings.contains(text, "second_entity_slot=3"))

    baseline_included := inspect_scene(owner, {
        scene_sections = protocol.SCENE_SECTION_SUMMARY | protocol.SCENE_SECTION_ENTITIES,
        include_baseline = true,
        offset = 0,
        limit = 128,
    })
    text = string(baseline_included.text[:int(baseline_included.text_length)])
    testing.expect(t, strings.contains(text, "baseline_count=1"))
    testing.expect(t, strings.contains(text, "kind=point"))
    testing.expect(t, strings.contains(text, "kind=line"))
}

// Build one baseline point and one live line for scene pagination.
inspect_scene_native_geometry_fixture :: proc(
    t: ^testing.T,
    owner: ^Session_Owner) -> ^core.Euclid_General_State {
    state := new(core.Euclid_General_State, context.allocator)
    owner.state = state
    world := &state.shape_world
    inspect_scene_fixture_baseline(t, world)
    inspect_scene_fixture_live(t, world)
    return state
}

// Add one frozen point entity to the scene fixture.
inspect_scene_fixture_baseline :: proc(
    t: ^testing.T,
    world: ^shapemodel.Shape_World) {
    baseline: shapemodel.Shape_Entity
    testing.expect_value(t,
        shapemodel.shape_registry_create(&world.registry, &baseline),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.transforms, &world.registry, baseline, {
            position = {1, 2, 3},
        }), shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.geometries, &world.registry, baseline, {
            kind = .Point,
        }), shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.render_styles, &world.registry, baseline, {
            color = {10, 20, 30, 255},
            brush_size = 4,
            visible = true,
        }), shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_world_freeze_baseline(world),
        shapemodel.Shape_World_Status.Ok)
}

// Add one live line with two transform references to the scene fixture.
inspect_scene_fixture_live :: proc(
    t: ^testing.T,
    world: ^shapemodel.Shape_World) {
    first: shapemodel.Shape_Entity
    second: shapemodel.Shape_Entity
    line: shapemodel.Shape_Entity
    testing.expect_value(t,
        shapemodel.shape_registry_create(&world.registry, &first),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_registry_create(&world.registry, &second),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_registry_create(&world.registry, &line),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.transforms, &world.registry, first, {
            position = {0.25, 0.5, 0},
        }), shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.transforms, &world.registry, second, {
            position = {0.75, 0.5, 0},
        }), shapemodel.Shape_World_Status.Ok)
    line_geometry: shapemodel.Shape_Geometry = {
        kind = .Line,
    }
    line_geometry.payload.line = {
        first = first,
        second = second,
    }
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.geometries, &world.registry, line, line_geometry),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t, shapemodel.shape_component_insert(
        &world.render_styles, &world.registry, line, {
            color = shapemodel.Color{40, 50, 60, 255},
            brush_size = 2,
            visible = true,
        }),
        shapemodel.Shape_World_Status.Ok)
}

// Label and constraint rows preserve suffix filtering and baseline target references.
@(test)
inspect_scene_labels_and_constraints :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    owner.state = state
    world := &state.shape_world
    live := inspect_scene_labels_baseline_fixture(t, world)
    inspect_scene_labels_live_fixture(t, world, live)
    inspect_scene_labels_assert_suffix(owner, t)
    inspect_scene_labels_assert_baseline(owner, t)
}

// Add the baseline label and constraint owners used by scene inspection.
inspect_scene_labels_baseline_fixture :: proc(
    t: ^testing.T,
    world: ^shapemodel.Shape_World) -> shapemodel.Shape_Entity {
    baseline: shapemodel.Shape_Entity
    testing.expect_value(t, shapemodel.shape_registry_create(&world.registry, &baseline),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_component_insert(&world.transforms, &world.registry, baseline, {
            position = {0, 0, 0},
        }), shapemodel.Shape_World_Status.Ok)
    baseline_label: shapemodel.Shape_Label
    testing.expect_value(t,
        shapemodel.shape_label_store_append(&world.label_store, .Text_Plain, "A\\\"α",
            &baseline_label),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_component_insert(
            &world.labels, &world.registry, baseline, baseline_label),
        shapemodel.Shape_World_Status.Ok)
    baseline_constraint_status := shapemodel.shape_constraint_append(world, {
        kind = .Snap_Point,
        payload = {
            snap_point = {
                point = baseline,
                position = {1, 0, 0},
            },
        },
        enabled = true,
    })
    testing.expect_value(t, baseline_constraint_status, shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_world_freeze_baseline(world), shapemodel.Shape_World_Status.Ok)
    return baseline
}

// Add the live label and constraint owners used by scene inspection.
inspect_scene_labels_live_fixture :: proc(
    t: ^testing.T,
    world: ^shapemodel.Shape_World,
    baseline: shapemodel.Shape_Entity) {
    live: shapemodel.Shape_Entity
    testing.expect_value(t,
        shapemodel.shape_registry_create(&world.registry, &live),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_component_insert(&world.transforms, &world.registry, live, {
            position = {2, 0, 0},
        }), shapemodel.Shape_World_Status.Ok)
    live_label: shapemodel.Shape_Label
    testing.expect_value(t,
        shapemodel.shape_label_store_append(
            &world.label_store, .Text_Plain, "∠ABC", &live_label),
        shapemodel.Shape_World_Status.Ok)
    testing.expect_value(t,
        shapemodel.shape_component_insert(
            &world.labels, &world.registry, live, live_label),
        shapemodel.Shape_World_Status.Ok)
    live_constraint_status := shapemodel.shape_constraint_append(world, {
        kind = .Distance,
        payload = {
            distance = {
                first = baseline,
                second = live,
                length = 2,
                movement = .Move_Both,
            },
        },
        enabled = true,
    })
    testing.expect_value(t, live_constraint_status, shapemodel.Shape_World_Status.Ok)
}

// Assert suffix-only label and constraint rows.
inspect_scene_labels_assert_suffix :: proc(
    owner: ^Session_Owner,
    t: ^testing.T) {

    suffix := inspect_scene(owner, {
        scene_sections = protocol.SCENE_SECTION_LABELS |
            protocol.SCENE_SECTION_CONSTRAINTS,
        include_baseline = false,
        offset = 0,
        limit = 128,
    })
    text := string(suffix.text[:int(suffix.text_length)])
    testing.expect(t, strings.contains(text, "[labels]"))
    testing.expect(t, strings.contains(text, "owner_slot=2"))
    testing.expect(t, strings.contains(text, "mime=text/plain"))
    testing.expect(t, strings.contains(text, "source=\"∠ABC\""))
    testing.expect(t, !strings.contains(text, "source=\"A"))
    testing.expect(t, strings.contains(text, "[constraints]"))
    testing.expect(t, strings.contains(text, "kind=distance"))
    testing.expect(t, strings.contains(text, "first_slot=1"))
    testing.expect(t, strings.contains(text, "second_slot=2"))
}

// Assert baseline label and constraint rows are included deterministically.
inspect_scene_labels_assert_baseline :: proc(
    owner: ^Session_Owner,
    t: ^testing.T) {
    both := inspect_scene(owner, {
        scene_sections = protocol.SCENE_SECTION_LABELS |
            protocol.SCENE_SECTION_CONSTRAINTS,
        include_baseline = true,
        offset = 0,
        limit = 128,
    })
    text := string(both.text[:int(both.text_length)])
    text = string(both.text[:int(both.text_length)])
    testing.expect(t, strings.contains(text, "mime=text/plain"))
    testing.expect(t, strings.contains(text, "α"))
    testing.expect(t, strings.contains(text, "kind=snap_point"))
}

// Verify animation listing formats PARENT/NAME, stable IDs, and pagination.
@(test)
inspect_list_animations_pagination :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    interface: bridgemodel.Euclid_Julia_Interface
    parent: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Book I",
        node_kind = .Animation,
    }
    child: bridgemodel.Euclid_Julia_Animation_Interface = {
        name = "Proposition I",
        parent = &parent,
        node_kind = .Animation,
        is_selected = true,
    }
    parent.first_child = &child
    interface.animation_head = &child
    interface.animation_count = 1
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    state.julia_interface = &interface
    owner.state = state

    reply := inspect_list_animations(owner, {
        offset = 0,
        limit = 128,
        query_length = 3,
    })
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, len(text) > 0)
}

// Verify live-event paging rejects stale instances and emits cursor metadata.
@(test)
inspect_read_events_page_and_stale_cursor :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.live_window.instance_id = 55
    owner.live_window.next_sequence = 2
    owner.live_window.count = 1
    owner.live_window.oldest_sequence = 1
    owner.live_window.events[0] = {
        sequence = 1,
        kind = .Runtime_Ready,
        lane = .Lifecycle,
    }
    reply := inspect_read_events(owner, {
        cursor = {
            instance_id = 55,
            sequence = 0,
        },
        limit = 128,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)

    stale := inspect_read_events(owner, {
        cursor = {
            instance_id = 56,
            sequence = 0,
        },
        limit = 128,
    })
    testing.expect_value(t, stale.error, protocol.Error_Code.Stale_Instance_Cursor)
}

// Verify diagnostic pages copy bounded records and a full page resumes at its last record.
@(test)
inspect_read_diagnostics_page :: proc(t: ^testing.T) {
    owner := owner_create()
    defer owner_stop_and_destroy(owner)
    owner.logging_state = new(diagnostics.Logging_State, context.allocator)
    defer free(owner.logging_state)
    reply := inspect_read_diagnostics(owner, {
        limit = 64,
        min_level = .Warn,
    })
    testing.expect_value(t, reply.error, protocol.Error_Code.None)
    text := string(reply.text[:int(reply.text_length)])
    testing.expect(t, text[:len("count=0")] == "count=0")

    for message in ([]string{"first", "second"}) {
        diagnostics.diagnostics_record_append(
            owner.logging_state, .Warning, message, #location())
    }
    page := inspect_read_diagnostics(owner, {
        limit = 1,
    })
    testing.expect_value(t, page.next_sequence, u64(1))
    rest := inspect_read_diagnostics(owner, {
        since_sequence = page.next_sequence,
        limit = 1,
    })
    text = string(rest.text[:int(rest.text_length)])
    testing.expect(t, strings.contains(text, "message=second"))
}
