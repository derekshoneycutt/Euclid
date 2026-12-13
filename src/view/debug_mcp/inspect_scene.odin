package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import shapemodel "../../shapes/model"
import "core:unicode/utf8"

Inspect_Scene_Label_Resolution :: struct {
    label: shapemodel.Shape_Label,
    source: string,
    resolved: bool,
}

// Inspect bounded committed native geometry from the display-owned shape world.
inspect_scene :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Inspect_Scene,
    }
    if owner == nil || owner.state == nil {
        reply.error = .Not_Ready
        reply.detail = .State_Not_Ready
        return reply
    }
    sections := request.scene_sections
    if sections == 0 {
        sections = protocol.SCENE_SECTION_SUMMARY
    }
    world := &owner.state.shape_world
    offset := int(request.offset)
    limit := inspect_page_limit(request.limit, 128)
    if sections & protocol.SCENE_SECTION_SUMMARY != 0 {
        inspect_scene_summary(
            &reply, world, owner.published.fixed_step, request.include_baseline)
    }
    if sections & protocol.SCENE_SECTION_ENTITIES != 0 {
        inspect_scene_entities(
            &reply, world, offset, limit, request.include_baseline)
    }
    if sections & protocol.SCENE_SECTION_LABELS != 0 {
        inspect_scene_labels(&reply, world, offset, limit, request.include_baseline)
    }
    if sections & protocol.SCENE_SECTION_CONSTRAINTS != 0 {
        inspect_scene_constraints(&reply, world, offset, limit, request.include_baseline)
    }
    return reply
}

// Summarize registry frontiers and the selected baseline policy.
inspect_scene_summary :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    fixed_step: u64,
    include_baseline: bool) {
    inspect_section_begin(reply, "summary")
    inspect_u64_append(reply, " fixed_step=", fixed_step)
    inspect_u64_append(reply, " entity_count=", u64(world.registry.entity_count))
    inspect_u64_append(reply,
        " baseline_count=", u64(world.registry.animation_entity_start))
    inspect_bool_append(reply, " include_baseline=", include_baseline)
}

// Copy canonical label rows in owner-identity and construction order.
inspect_scene_labels :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    offset: int,
    limit: int,
    include_baseline: bool) {
    inspect_section_begin(reply, "labels")
    admitted := 0
    copied := 0
    for dense_index in 0..<int(world.labels.count) {
        entity := world.labels.entities[dense_index]
        resolution := inspect_scene_resolve_label(world, entity, include_baseline)
        if !resolution.resolved {
            continue
        }
        label := resolution.label
        source := resolution.source
        if admitted >= offset && copied < limit {
            if len(reply.text) - int(reply.text_length) < len(source) + 256 {
                break
            }
            inspect_scene_label(reply, entity, label, source)
            copied += 1
        }
        admitted += 1
    }
    if admitted > offset + copied {
        inspect_u64_append(reply, " next_offset=", u64(offset + copied))
    }
}

// Resolve one label owner, descriptor, and checked source span.
inspect_scene_resolve_label :: proc(
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    include_baseline: bool) -> Inspect_Scene_Label_Resolution {
    if !shapemodel.shape_registry_resolves(&world.registry, entity) {
        return {}
    }
    if !include_baseline &&
        entity.slot <= world.registry.animation_entity_start {
        return {}
    }
    label, found := shapemodel.shape_component_get(&world.labels, &world.registry, entity)
    if !found {
        return {}
    }
    source, source_found := shapemodel.shape_label_source(&world.label_store, label^)
    if !source_found {
        return {}
    }
    return {
        label = label^,
        source = source,
        resolved = true,
    }
}

// Append a label source, MIME, revision, and owner identity.
inspect_scene_label :: proc(
    reply: ^protocol.Local_Reply,
    entity: shapemodel.Shape_Entity,
    label: shapemodel.Shape_Label,
    source: string) {
    inspect_text_append(reply, "\n[label]")
    inspect_u64_append(reply, " owner_slot=", u64(entity.slot))
    inspect_u64_append(reply, " owner_generation=", u64(entity.generation))
    inspect_field(reply, " mime",
        "text/plain" if label.mime == .Text_Plain else "text/latex")
    inspect_u64_append(reply, " revision=", u64(label.revision))
    inspect_text_append(reply, " source=\"")
    inspect_scene_source(reply, source)
    inspect_text_append(reply, "\"")
}

// Append label text with JSON-style escaping and rune-safe boundaries.
inspect_scene_source :: proc(reply: ^protocol.Local_Reply, source: string) {
    offset := 0
    for offset < len(source) {
        byte := source[offset]
        if byte == '\\' {
            inspect_text_append(reply, "\\\\")
            offset += 1
        } else if byte == '"' {
            inspect_text_append(reply, "\\\"")
            offset += 1
        } else {
            _, width := utf8.decode_rune(source[offset:])
            if width <= 0 {
                break
            }
            if width <= 0 || int(reply.text_length) + width >
                len(reply.text) {
                break
            }
            copy(reply.text[int(reply.text_length):],
                transmute([]u8)source[offset:offset + width])
            reply.text_length += u32(width)
            offset += width
        }
    }
}

// Copy typed constraints in stable solver order with exact direct targets.
inspect_scene_constraints :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    offset: int,
    limit: int,
    include_baseline: bool) {
    inspect_section_begin(reply, "constraints")
    admitted := 0
    copied := 0
    for index in 0..<int(world.constraints.count) {
        if !include_baseline && index < int(world.constraints.animation_start) {
            continue
        }
        constraint := world.constraints.values[index]
        if !shapemodel.shape_constraint_targets_resolve(world, constraint) {
            continue
        }
        if admitted >= offset && copied < limit {
            if len(reply.text) - int(reply.text_length) < 256 {
                break
            }
            inspect_scene_constraint(reply, constraint, u16(index))
            copied += 1
        }
        admitted += 1
    }
    if admitted > offset + copied {
        inspect_u64_append(reply, " next_offset=", u64(offset + copied))
    }
}

// Append one constraint kind, enabled state, targets, and parameters.
inspect_scene_constraint :: proc(
    reply: ^protocol.Local_Reply,
    constraint: shapemodel.Shape_Constraint,
    index: u16) {
    inspect_text_append(reply, "\n[constraint]")
    inspect_u64_append(reply, " index=", u64(index))
    inspect_field(reply, " kind", inspect_scene_constraint_kind_name(constraint.kind))
    inspect_bool_append(reply, " enabled=", constraint.enabled)
    inspect_scene_constraint_payload(reply, constraint)
}

// Append one kind-specific constraint target and parameter block.
inspect_scene_constraint_payload :: proc(
    reply: ^protocol.Local_Reply,
    constraint: shapemodel.Shape_Constraint) {
    #partial switch constraint.kind {
    case .Distance:
        inspect_scene_distance_payload(reply, constraint.payload.distance)
    case .Floor:
        payload := constraint.payload.floor
        inspect_scene_entity_ref(reply, "point", payload.point)
        inspect_builder_f32(reply, "floor", "_height=", payload.height)
        inspect_builder_f32(reply, "floor", "_bounce=", payload.bounce)
    case .Snap_To_Floor:
        payload := constraint.payload.snap_to_floor
        inspect_scene_entity_ref(reply, "point", payload.point)
        inspect_builder_f32(reply, "snap_floor", "_height=", payload.height)
        inspect_builder_f32(reply, "snap_floor", "_allowance=", payload.allowance)
    case .Snap_Point:
        payload := constraint.payload.snap_point
        inspect_scene_entity_ref(reply, "point", payload.point)
        inspect_scene_vector(reply, "position", payload.position)
    case .Max_Angle, .Min_Angle:
        inspect_scene_angle_payload(reply, constraint.payload.angle)
    case .Center_Pivot:
        inspect_scene_center_payload(reply, constraint.payload.center_pivot)
    }
}

// Append one distance constraint payload.
inspect_scene_distance_payload :: proc(
    reply: ^protocol.Local_Reply,
    payload: shapemodel.Shape_Distance_Constraint) {
    inspect_scene_entity_ref(reply, "first", payload.first)
    inspect_scene_entity_ref(reply, "second", payload.second)
    inspect_builder_f32(reply, "distance", "_length=", payload.length)
    inspect_field(reply, " movement", inspect_scene_movement_name(payload.movement))
}

// Append one angle constraint payload.
inspect_scene_angle_payload :: proc(
    reply: ^protocol.Local_Reply,
    payload: shapemodel.Shape_Angle_Constraint) {
    inspect_scene_entity_ref(reply, "first", payload.first)
    inspect_scene_entity_ref(reply, "pivot", payload.pivot)
    inspect_scene_entity_ref(reply, "second", payload.second)
    inspect_builder_f32(reply, "angle", "_limit=", payload.limit)
    inspect_field(reply, " movement", inspect_scene_movement_name(payload.movement))
}

// Append one center-pivot constraint payload.
inspect_scene_center_payload :: proc(
    reply: ^protocol.Local_Reply,
    payload: shapemodel.Shape_Center_Pivot_Constraint) {
    inspect_scene_entity_ref(reply, "first", payload.first)
    inspect_scene_entity_ref(reply, "pivot", payload.pivot)
    inspect_scene_entity_ref(reply, "second", payload.second)
    inspect_builder_f32(reply, "center_pivot", "_limb_length=", payload.limb_length)
}

// Map constraint kinds to stable MCP names.
inspect_scene_constraint_kind_name :: proc(
    kind: shapemodel.Shape_Constraint_Kind) -> string {
    switch kind {
    case .Distance:
        return "distance"
    case .Floor:
        return "floor"
    case .Snap_To_Floor:
        return "snap_to_floor"
    case .Snap_Point:
        return "snap_point"
    case .Max_Angle:
        return "max_angle"
    case .Min_Angle:
        return "min_angle"
    case .Center_Pivot:
        return "center_pivot"
    }
    return "unknown"
}

// Map constraint movement policy to stable MCP names.
inspect_scene_movement_name :: proc(
    movement: shapemodel.Shape_Constraint_Movement_Policy) -> string {
    switch movement {
    case .Move_First:
        return "move_first"
    case .Move_Both:
        return "move_both"
    case .Move_Second:
        return "move_second"
    }
    return "unknown"
}

// Append one Vector3 position in scene row format.
inspect_scene_vector :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    position: shapemodel.Vector3) {
    inspect_builder_f32(reply, label, "_x=", position.x)
    inspect_builder_f32(reply, label, "_y=", position.y)
    inspect_builder_f32(reply, label, "_z=", position.z)
}

// Copy generation-qualified entity rows in deterministic slot order.
inspect_scene_entities :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    offset: int,
    limit: int,
    include_baseline: bool) {
    inspect_section_begin(reply, "entities")
    admitted := 0
    copied := 0
    first := u32(1)
    if !include_baseline {
        first = world.registry.animation_entity_start + 1
    }
    for slot in first..=world.registry.entity_count {
        entity: shapemodel.Shape_Entity = {
            slot = slot,
            generation = world.registry.generations[slot - 1],
        }
        if !shapemodel.shape_registry_resolves(&world.registry, entity) {
            continue
        }
        _, has_geometry := shapemodel.shape_component_get(
            &world.geometries, &world.registry, entity)
        if !has_geometry {
            continue
        }
        if admitted >= offset && copied < limit {
            inspect_scene_entity(reply, world, entity)
            copied += 1
        }
        admitted += 1
    }
    if admitted > offset + copied {
        inspect_u64_append(reply, " next_offset=", u64(offset + copied))
    }
}

// Append one complete native entity row and validated kind-specific data.
inspect_scene_entity :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    if reply.text_length > 0 {
        inspect_text_append(reply, "\n")
    }
    inspect_text_append(reply, "[entity]")
    inspect_u64_append(reply, " slot=", u64(entity.slot))
    inspect_u64_append(reply, " generation=", u64(entity.generation))
    geometry, has_geometry := shapemodel.shape_component_get(
        &world.geometries, &world.registry, entity)
    if !has_geometry {
        inspect_field(reply, " kind", "unknown")
        inspect_scene_position(reply, world, entity)
        inspect_scene_style(reply, world, entity)
        return
    }
    inspect_field(reply, " kind", inspect_scene_geometry_kind_name(geometry.kind))
    inspect_scene_position(reply, world, entity)
    inspect_scene_orientation(reply, world, entity)
    inspect_scene_style(reply, world, entity)
    inspect_scene_geometry(reply, world, entity, geometry)
}

// Append the entity transform when present and valid.
inspect_scene_position :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    position, found := shapemodel.shape_component_get(
        &world.transforms, &world.registry, entity)
    if found {
        inspect_builder_vector(reply, "position", position.position)
    }
}

// Append an orientation XYZW value when present.
inspect_scene_orientation :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    orientation, found := shapemodel.shape_component_get(
        &world.orientations, &world.registry, entity)
    if found {
        inspect_builder_f32(reply, "orientation", "_x=", orientation.orientation.x)
        inspect_builder_f32(reply, "orientation", "_y=", orientation.orientation.y)
        inspect_builder_f32(reply, "orientation", "_z=", orientation.orientation.z)
        inspect_builder_f32(reply, "orientation", "_w=", orientation.orientation.w)
    }
}

// Append canonical render style fields for one entity.
inspect_scene_style :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    style, found := shapemodel.shape_component_get(
        &world.render_styles, &world.registry, entity)
    if !found {
        return
    }
    inspect_bool_append(reply, " visible=", style.visible)
    inspect_builder_f32(reply, "style", "_brush=", style.brush_size)
    inspect_scene_color(reply, "style", style.color)
}

// Append one RGBA render color to fixed reply text.
inspect_scene_color :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    color: $T) {
    inspect_builder_f32(reply, label, "_r=", f32(color[0]))
    inspect_builder_f32(reply, label, "_g=", f32(color[1]))
    inspect_builder_f32(reply, label, "_b=", f32(color[2]))
    inspect_builder_f32(reply, label, "_a=", f32(color[3]))
}

// Map native geometry kind to a stable display-facing name.
inspect_scene_geometry_kind_name :: proc(
    kind: shapemodel.Shape_Geometry_Kind) -> string {
    switch kind {
    case .Point:
        return "point"
    case .Line:
        return "line"
    case .Arc:
        return "arc"
    case .Filled_Arc:
        return "filled_arc"
    case .Circle_Region:
        return "circle_region"
    case .Trochoid:
        return "trochoid"
    case .Trochoid_Tool:
        return "trochoid_tool"
    case .Cycloid:
        return "cycloid"
    case .Cycloid_Tool:
        return "cycloid_tool"
    case .Parabola:
        return "parabola"
    case .Hyperbola:
        return "hyperbola"
    case .Parabola_Tool:
        return "parabola_tool"
    case .Hyperbola_Tool:
        return "hyperbola_tool"
    case .Polygon:
        return "polygon"
    case .Pen:
        return "pen"
    case .Compass:
        return "compass"
    }
    return "unknown"
}

// Append supported immutable and mutable kind-specific geometry fields.
inspect_scene_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    geometry: ^shapemodel.Shape_Geometry) {
    switch geometry.kind {
    case .Line:
        inspect_scene_line_geometry(reply, geometry)
    case .Arc, .Filled_Arc:
        inspect_scene_arc_geometry(reply, world, entity)
    case .Circle_Region:
        inspect_scene_circle_geometry(reply, geometry)
    case .Trochoid, .Trochoid_Tool:
        inspect_scene_trochoid_geometry(reply, world, entity, geometry.kind)
    case .Cycloid, .Cycloid_Tool:
        inspect_scene_cycloid_geometry(reply, world, entity, geometry)
    case .Parabola, .Parabola_Tool,
        .Hyperbola, .Hyperbola_Tool:
        inspect_scene_conic_geometry(reply, world, entity, geometry.kind)
    case .Polygon:
        inspect_scene_polygon_geometry(reply, world, geometry)
    case .Pen, .Compass:
        inspect_scene_link_geometry(reply, geometry)
    case .Point:
        return
    }
}

// Append one immutable line endpoint reference pair.
inspect_scene_line_geometry :: proc(
    reply: ^protocol.Local_Reply,
    geometry: ^shapemodel.Shape_Geometry) {
    inspect_scene_entity_ref(reply, "first_entity", geometry.payload.line.first)
    inspect_scene_entity_ref(reply, "second_entity", geometry.payload.line.second)
}

// Append validated mutable arc parameters.
inspect_scene_arc_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    arc, found := shapemodel.shape_component_get(
        &world.arcs, &world.registry, entity)
    if found {
        inspect_builder_f32(reply, "arc", "_radius=", arc.radius)
        inspect_builder_f32(reply, "arc", "_start_theta=", arc.start_theta)
        inspect_builder_f32(reply, "arc", "_sweep_theta=", arc.sweep_theta)
    }
}

// Append one filled-circle region and its center references.
inspect_scene_circle_geometry :: proc(
    reply: ^protocol.Local_Reply,
    geometry: ^shapemodel.Shape_Geometry) {
    region := geometry.payload.circle_region
    inspect_scene_entity_ref(reply, "first_center", region.first_center)
    inspect_scene_entity_ref(reply, "second_center", region.second_center)
    inspect_builder_f32(
        reply, "circle_region", "_first_radius=", region.value.first_radius)
    inspect_builder_f32(
        reply, "circle_region", "_second_radius=", region.value.second_radius)
}

// Append trochoid or permanent-tool parameters.
inspect_scene_trochoid_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    kind: shapemodel.Shape_Geometry_Kind) {
    if kind == .Trochoid {
        value, found := shapemodel.shape_component_get(
            &world.trochoids, &world.registry, entity)
        if found {
            inspect_scene_trochoid(reply, value)
        }
        return
    }
    value, found := shapemodel.shape_component_get(
        &world.trochoid_tools, &world.registry, entity)
    if found {
        inspect_scene_trochoid_tool(reply, value)
    }
}

// Append cycloid or permanent-guide parameters.
inspect_scene_cycloid_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    geometry: ^shapemodel.Shape_Geometry) {
    if geometry.kind == .Cycloid {
        value, found := shapemodel.shape_component_get(
            &world.cycloids, &world.registry, entity)
        if found {
            inspect_builder_f32(
                reply, "cycloid", "_rolling_radius=", value.rolling_radius)
            inspect_builder_f32(
                reply, "cycloid", "_tracer_distance=", value.tracer_distance)
            inspect_builder_f32(reply, "cycloid", "_tracer_phase=", value.tracer_phase)
        }
        inspect_scene_entity_ref(reply, "first_endpoint", geometry.payload.cycloid.first)
        inspect_scene_entity_ref(
            reply, "second_endpoint", geometry.payload.cycloid.second)
        return
    }
    value, found := shapemodel.shape_component_get(
        &world.cycloid_tools, &world.registry, entity)
    if found {
        inspect_builder_f32(
            reply, "cycloid_tool", "_rolling_radius=", value.rolling_radius)
        inspect_builder_f32(reply, "cycloid_tool", "_parameter=", value.parameter)
    }
    inspect_scene_entity_ref(reply, "first_endpoint",
        geometry.payload.cycloid_tool.first)
    inspect_scene_entity_ref(reply, "second_endpoint",
        geometry.payload.cycloid_tool.second)
}

// Dispatch one conic kind to its focused parameter handler.
inspect_scene_conic_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity,
    kind: shapemodel.Shape_Geometry_Kind) {
    #partial switch kind {
    case .Parabola:
        inspect_scene_parabola_geometry(reply, world, entity)
    case .Parabola_Tool:
        inspect_scene_parabola_tool_geometry(reply, world, entity)
    case .Hyperbola:
        inspect_scene_hyperbola_geometry(reply, world, entity)
    case .Hyperbola_Tool:
        inspect_scene_hyperbola_tool_geometry(reply, world, entity)
    case:
        return
    }
}

// Append mutable parabola parameters.
inspect_scene_parabola_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    value, found := shapemodel.shape_component_get(
        &world.parabolas, &world.registry, entity)
    if found {
        inspect_scene_parabola(reply, "parabola", value)
    }
}

// Append permanent parabola-tool parameters.
inspect_scene_parabola_tool_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    value, found := shapemodel.shape_component_get(
        &world.parabola_tools, &world.registry, entity)
    if found {
        inspect_builder_f32(
            reply, "parabola_tool", "_focal_distance=", value.focal_distance)
        inspect_builder_f32(
            reply, "parabola_tool", "_link_length=", value.link_length)
    }
}

// Append mutable hyperbola parameters.
inspect_scene_hyperbola_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    value, found := shapemodel.shape_component_get(
        &world.hyperbolas, &world.registry, entity)
    if found {
        inspect_builder_f32(reply, "hyperbola", "_semimajor=", value.semimajor)
        inspect_builder_f32(reply, "hyperbola", "_semiminor=", value.semiminor)
        inspect_builder_f32(reply, "hyperbola", "_rotation=", value.rotation)
    }
}

// Append permanent hyperbola-tool parameters.
inspect_scene_hyperbola_tool_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    entity: shapemodel.Shape_Entity) {
    value, found := shapemodel.shape_component_get(
        &world.hyperbola_tools, &world.registry, entity)
    if found {
        inspect_builder_f32(reply, "hyperbola_tool", "_semimajor=", value.semimajor)
        inspect_builder_f32(reply, "hyperbola_tool", "_semiminor=", value.semiminor)
        inspect_builder_f32(
            reply, "hyperbola_tool", "_rail_half_length=", value.rail_half_length)
    }
}

// Append an ordered polygon vertex span.
inspect_scene_polygon_geometry :: proc(
    reply: ^protocol.Local_Reply,
    world: ^shapemodel.Shape_World,
    geometry: ^shapemodel.Shape_Geometry) {
    vertices, found := shapemodel.shape_polygon_vertices(world, geometry.payload.polygon)
    if !found {
        return
    }
    inspect_int_append(reply, " vertex_count=", len(vertices))
    for vertex, index in vertices {
        inspect_text_append(reply, " vertex")
        inspect_int_append(reply, "=", index)
        inspect_u64_append(reply, "_slot=", u64(vertex.slot))
        inspect_u64_append(reply, "_generation=", u64(vertex.generation))
        inspect_scene_position(reply, world, vertex)
    }
}

// Append pen or compass direct geometry references.
inspect_scene_link_geometry :: proc(
    reply: ^protocol.Local_Reply,
    geometry: ^shapemodel.Shape_Geometry) {
    if geometry.kind == .Pen {
        inspect_scene_entity_ref(reply, "joint1", geometry.payload.pen.joint1)
        inspect_scene_entity_ref(reply, "joint2", geometry.payload.pen.joint2)
        return
    }
    inspect_scene_entity_ref(reply, "joint1", geometry.payload.compass.joint1)
    inspect_scene_entity_ref(reply, "pivot", geometry.payload.compass.pivot)
    inspect_scene_entity_ref(reply, "joint2", geometry.payload.compass.joint2)
}

// Append one bounded entity slot/generation reference.
inspect_scene_entity_ref :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    entity: shapemodel.Shape_Entity) {
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_u64_append(reply, "_slot=", u64(entity.slot))
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_u64_append(reply, "_generation=", u64(entity.generation))
}

// Append mutable trochoid parameters.
inspect_scene_trochoid :: proc(
    reply: ^protocol.Local_Reply,
    value: ^shapemodel.Shape_Trochoid) {
    inspect_field(reply, " mode", value.mode)
    inspect_builder_f32(reply, "trochoid", "_fixed_radius=", value.fixed_radius)
    inspect_builder_f32(reply, "trochoid", "_rolling_radius=", value.rolling_radius)
    inspect_builder_f32(reply, "trochoid", "_tracer_distance=", value.tracer_distance)
    inspect_builder_f32(reply, "trochoid", "_tracer_phase=", value.tracer_phase)
    inspect_builder_f32(reply, "trochoid", "_parameter_start=", value.parameter_start)
    inspect_builder_f32(reply, "trochoid", "_parameter_finish=", value.parameter_finish)
}

// Append permanent trochoid tool parameters.
inspect_scene_trochoid_tool :: proc(
    reply: ^protocol.Local_Reply,
    value: ^shapemodel.Shape_Trochoid_Tool) {
    inspect_field(reply, " mode", value.mode)
    inspect_builder_f32(reply, "trochoid_tool", "_fixed_radius=", value.fixed_radius)
    inspect_builder_f32(reply, "trochoid_tool", "_rolling_radius=", value.rolling_radius)
    inspect_builder_f32(reply, "trochoid_tool", "_parameter=", value.parameter)
}

// Append supported mutable parabola fields.
inspect_scene_parabola :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    value: ^shapemodel.Shape_Parabola) {
    inspect_builder_f32(reply, label, "_focal_distance=", value.focal_distance)
    inspect_builder_f32(reply, label, "_rotation=", value.rotation)
    inspect_builder_f32(reply, label, "_parameter_start=", value.parameter_start)
    inspect_builder_f32(reply, label, "_parameter_finish=", value.parameter_finish)
    inspect_builder_f32(reply, label, "_draw_parameter=", value.draw_parameter)
}
