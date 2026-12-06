package bridge_scene

import bridgemodel "../model"

import shapemodel "../../shapes/model"
import core "../../core"
import geometry "../../core/geometry"
import color "../../core/color"
import particles "../../particles"
import shapes "../../shapes"
import projection "../../view/world/projection"
import worldmodel "../../view/world/model"
import view_font "../../view/font"
import viewtext "../../view/ui/text"
import "core:math/linalg"

// Group immutable component sources selected for one bridge query.
Bridge_Shape_Query_Source :: struct {
    registry: ^shapemodel.Shape_Registry,
    transforms: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Transform),
    orientations: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Orientation),
    arcs: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Arc),
    trochoids: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Trochoid),
    cycloids: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Cycloid),
    cycloid_tools: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Cycloid_Tool),
    parabolas: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Parabola),
    hyperbolas: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Hyperbola),
    parabola_tools: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Parabola_Tool),
    hyperbola_tools: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Hyperbola_Tool),
    render_styles: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Render_Style),
    active_features: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Active_Feature),
    geometries: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Geometry),
    labels: ^shapemodel.Shape_Component_Set(shapemodel.Shape_Label),
    label_store: ^shapemodel.Shape_Label_Store,
}

// Hold one resolved literal Cycloid line.
Bridge_Cycloid_Line :: struct {
    first: Vector3,
    second: Vector3,
}

// Map canonical world outcomes to stable bridge status values.
bridge_shape_status :: proc(status: shapemodel.Shape_World_Status) -> i32 {
    switch status {
    case .Ok:
        return bridgemodel.BRIDGE_STATUS_OK
    case .Invalid_Argument:
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    case .Illegal_State, .Already_Present:
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    case .Not_Found:
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    case .Out_Of_Capacity:
        return bridgemodel.BRIDGE_STATUS_OUT_OF_CAPACITY
    case .Invalid_Utf8:
        return bridgemodel.BRIDGE_STATUS_INVALID_UTF8
    case .Unsupported_Mime:
        return bridgemodel.BRIDGE_STATUS_UNSUPPORTED_MIME
    }
    return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
}

// Resolve the authoritative canonical world owned by one runtime state.
bridge_shape_world :: proc(
    state: ^core.Euclid_General_State) -> ^shapemodel.Shape_World {
    if state == nil {
        return nil
    }
    return &state.shape_world
}

// Decode and validate one packed entity against the authoritative registry.
bridge_shape_resolve :: proc(
    state: ^core.Euclid_General_State,
    packed: u64) -> (shapemodel.Shape_Entity, bool) {
    world := bridge_shape_world(state)
    entity := shapemodel.shape_entity_unpack(packed)
    return entity, world != nil &&
        shapemodel.shape_registry_resolves(&world.registry, entity)
}

// Borrow immutable component projections for the lifetime of the active snapshot.
bridge_shape_snapshot_query_source :: proc(
    shapes: ^shapemodel.Shape_Query_Snapshot) -> Bridge_Shape_Query_Source {
    return {
        registry = &shapes.registry,
        transforms = &shapes.transforms,
        orientations = &shapes.orientations,
        arcs = &shapes.arcs,
        trochoids = &shapes.trochoids,
        cycloids = &shapes.cycloids,
        cycloid_tools = &shapes.cycloid_tools,
        parabolas = &shapes.parabolas,
        hyperbolas = &shapes.hyperbolas,
        parabola_tools = &shapes.parabola_tools,
        hyperbola_tools = &shapes.hyperbola_tools,
        render_styles = &shapes.render_styles,
        active_features = &shapes.active_features,
        geometries = &shapes.geometries,
        labels = &shapes.labels,
        label_store = &shapes.label_store,
    }
}

// Select worker-owned projections during capture and canonical state otherwise.
bridge_shape_query_source :: proc(
    state: ^core.Euclid_General_State) -> (Bridge_Shape_Query_Source, bool) {
    snapshot := active_animation_query_snapshot(state)
    if snapshot != nil {
        return bridge_shape_snapshot_query_source(&snapshot.shapes), true
    }
    world := bridge_shape_world(state)
    if world == nil {
        return {}, false
    }
    return {
        registry = &world.registry,
        transforms = &world.transforms,
        orientations = &world.orientations,
        arcs = &world.arcs,
        trochoids = &world.trochoids,
        cycloids = &world.cycloids,
        cycloid_tools = &world.cycloid_tools,
        parabolas = &world.parabolas,
        hyperbolas = &world.hyperbolas,
        parabola_tools = &world.parabola_tools,
        hyperbola_tools = &world.hyperbola_tools,
        render_styles = &world.render_styles,
        active_features = &world.active_features,
        geometries = &world.geometries,
        labels = &world.labels,
        label_store = &world.label_store,
    }, true
}

// Convert ABI presentation values into canonical world construction style.
bridge_shape_style :: proc(style: Bridge_Shape_Style) -> shapes.Shape_Style {
    return {
        color = style.color,
        brush_size = style.brush_size,
    }
}

// Pack one standalone entity constructor result for ABI return.
bridge_shape_entity_result :: proc(
    entity: shapemodel.Shape_Entity,
    status: shapemodel.Shape_World_Status) -> Bridge_Shape_Entity_Result {
    return {
        status = bridge_shape_status(status),
        entity = shapemodel.shape_entity_pack(entity),
    }
}

// Create one standalone transform-backed point in the canonical world.
shape_create_point :: proc "c" (
    state: ^core.Euclid_General_State,
    input: Bridge_Positioned_Shape_Input) -> Bridge_Shape_Entity_Result {
    context = state.saved_context
    handle, status := shapes.world_create_point(
        &state.shape_world, input.position, bridge_shape_style(input.style))
    return bridge_shape_entity_result(handle.entity, status)
}

// Create one null-terminated UTF-8 plain-text label with transactional source copying.
shape_create_label :: proc "c" (
    state: ^core.Euclid_General_State,
    source: cstring,
    mime: i32,
    input: Bridge_Positioned_Shape_Input) -> Bridge_Shape_Entity_Result {
    context = state.saved_context
    if source == nil || mime < 0 ||
        mime > i32(shapemodel.Shape_Text_Mime.Text_Latex) {
        return {
            status = bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT,
            entity = 0,
        }
    }
    text := string(source)
    handle, status := shapes.world_create_label(&state.shape_world, {
        source = text,
        mime = shapemodel.Shape_Text_Mime(mime),
        position = input.position,
        style = bridge_shape_style(input.style),
    })
    return bridge_shape_entity_result(handle.entity, status)
}

// Create one line with direct packed endpoint handles.
shape_create_line :: proc "c" (
    state: ^core.Euclid_General_State,
    first, second: Vector3,
    style: Bridge_Shape_Style) -> Bridge_Shape_Line_Result {
    context = state.saved_context
    handle, status := shapes.world_create_line(
        &state.shape_world, first, second, bridge_shape_style(style))
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        first = shapemodel.shape_entity_pack(handle.first),
        second = shapemodel.shape_entity_pack(handle.second),
    }
}

// Create one outlined arc and return its packed host identity.
shape_create_arc :: proc "c" (
    state: ^core.Euclid_General_State,
    center: Vector3,
    arc: shapemodel.Bridge_Arc_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Arc_Result {
    context = state.saved_context
    handle, status := shapes.world_create_arc(&state.shape_world, {
        center = center,
        radius = arc.radius,
        start_theta = arc.start_theta,
        sweep_theta = arc.sweep_theta,
        style = bridge_shape_style(style),
    })
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
    }
}

// Create one filled arc and return its packed host identity.
shape_create_filled_arc :: proc "c" (
    state: ^core.Euclid_General_State,
    center: Vector3,
    arc: shapemodel.Bridge_Arc_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Arc_Result {
    context = state.saved_context
    handle, status := shapes.world_create_filled_arc(&state.shape_world, {
        center = center,
        radius = arc.radius,
        start_theta = arc.start_theta,
        sweep_theta = arc.sweep_theta,
        style = bridge_shape_style(style),
    })
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
    }
}

// Create one two-circle filled region and return its direct packed identities.
shape_create_circle_region :: proc "c" (
    state: ^core.Euclid_General_State,
    first_center, second_center: Vector3,
    geometry: shapemodel.Bridge_Circle_Region_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Circle_Region_Result {
    context = state.saved_context
    if geometry.operation < 0 || geometry.operation >
        i32(shapemodel.Shape_Circle_Region_Operation.Difference) {
        return {
            status = bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT,
        }
    }
    input: shapes.Circle_Region_Input = {
        first_center = first_center,
        second_center = second_center,
        first_radius = geometry.first_radius,
        second_radius = geometry.second_radius,
        operation = shapemodel.Shape_Circle_Region_Operation(geometry.operation),
        style = bridge_shape_style(style),
    }
    handle, status := shapes.world_create_circle_region(&state.shape_world, input)
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        first_center = shapemodel.shape_entity_pack(handle.first_center),
        second_center = shapemodel.shape_entity_pack(handle.second_center),
    }
}

// Convert one bridge trochoid value into validated canonical state.
bridge_trochoid_value :: proc(
    geometry: shapemodel.Bridge_Trochoid_Geometry) -> shapemodel.Shape_Trochoid {
    if geometry.mode < 0 || geometry.mode > i32(shapemodel.Shape_Trochoid_Mode.Internal) {
        return {}
    }
    return {
        mode = shapemodel.Shape_Trochoid_Mode(geometry.mode),
        fixed_radius = geometry.fixed_radius,
        rolling_radius = geometry.rolling_radius,
        tracer_distance = geometry.tracer_distance,
        tracer_phase = geometry.tracer_phase,
        rotation = geometry.rotation,
        parameter_start = geometry.parameter_start,
        parameter_finish = geometry.parameter_finish,
        draw_parameter = geometry.draw_parameter,
    }
}

// Convert one bridge cycloid description into canonical scalar state.
bridge_cycloid_value :: proc(
    geometry: shapemodel.Bridge_Cycloid_Geometry) -> shapemodel.Shape_Cycloid {
    return {
        rolling_radius = geometry.rolling_radius,
        tracer_distance = geometry.tracer_distance,
        tracer_phase = geometry.tracer_phase,
        parameter_start = geometry.parameter_start,
        parameter_finish = geometry.parameter_finish,
        draw_parameter = geometry.draw_parameter,
    }
}

// Convert the public parabola geometry layout into canonical shape state.
bridge_parabola_value :: proc(
    geometry: shapemodel.Bridge_Parabola_Geometry) -> shapemodel.Shape_Parabola {
    return {
        focal_distance = geometry.focal_distance,
        rotation = geometry.rotation,
        parameter_start = geometry.parameter_start,
        parameter_finish = geometry.parameter_finish,
        draw_parameter = geometry.draw_parameter,
    }
}

// Convert the public hyperbola layout into common two-branch state.
bridge_hyperbola_value :: proc(
    geometry: shapemodel.Bridge_Hyperbola_Geometry) -> shapemodel.Shape_Hyperbola {
    return {
        semimajor = geometry.semimajor,
        semiminor = geometry.semiminor,
        rotation = geometry.rotation,
        parameter_start = geometry.parameter_start,
        parameter_finish = geometry.parameter_finish,
        draw_parameter = geometry.draw_parameter,
    }
}

// Resolve one cycloid host's immutable endpoint references and current positions.
bridge_cycloid_endpoints :: proc(source: ^Bridge_Shape_Query_Source,
    entity: shapemodel.Shape_Entity) -> (Bridge_Cycloid_Line, bool) {
    geometry, has_geometry := shapemodel.shape_component_get(
        source^.geometries, source^.registry, entity)
    if !has_geometry || geometry.kind != .Cycloid {
        return {}, false
    }
    first, first_ok := shapemodel.shape_component_get(
        source^.transforms, source^.registry, geometry.payload.cycloid.first)
    second, second_ok := shapemodel.shape_component_get(
        source^.transforms, source^.registry, geometry.payload.cycloid.second)
    if !first_ok || !second_ok {
        return {}, false
    }
    return {
        first = first.position,
        second = second.position,
    }, true
}

// Create one outlined trochoid and return its packed host identity.
shape_create_trochoid :: proc "c" (
    state: ^core.Euclid_General_State,
    center: Vector3,
    geometry: shapemodel.Bridge_Trochoid_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Trochoid_Result {
    context = state.saved_context
    value := bridge_trochoid_value(geometry)
    handle, status := shapes.world_create_trochoid(&state.shape_world, {
        center = center,
        mode = value.mode,
        fixed_radius = value.fixed_radius,
        rolling_radius = value.rolling_radius,
        tracer_distance = value.tracer_distance,
        tracer_phase = value.tracer_phase,
        rotation = value.rotation,
        parameter_start = value.parameter_start,
        parameter_finish = value.parameter_finish,
        draw_parameter = value.draw_parameter,
        style = bridge_shape_style(style),
    })
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
    }
}

// Create one literal-line cycloid and return its host and endpoint identities.
shape_create_cycloid :: proc "c" (
    state: ^core.Euclid_General_State,
    first, second: Vector3,
    geometry: shapemodel.Bridge_Cycloid_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Cycloid_Result {
    context = state.saved_context
    value := bridge_cycloid_value(geometry)
    handle, status := shapes.world_create_cycloid(&state.shape_world, {
        first = first,
        second = second,
        rolling_radius = value.rolling_radius,
        tracer_distance = value.tracer_distance,
        tracer_phase = value.tracer_phase,
        parameter_start = value.parameter_start,
        parameter_finish = value.parameter_finish,
        draw_parameter = value.draw_parameter,
        style = bridge_shape_style(style),
    })
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        first = shapemodel.shape_entity_pack(handle.first),
        second = shapemodel.shape_entity_pack(handle.second),
    }
}

// Create one analytic parabola with an exact frontier-aware native curve packet.
shape_create_parabola :: proc "c" (
    state: ^core.Euclid_General_State, position: Vector3,
    geometry: shapemodel.Bridge_Parabola_Geometry,
    style: Bridge_Shape_Style) -> Bridge_Shape_Parabola_Result {
    context = state.saved_context
    value := bridge_parabola_value(geometry)
    entity, status := shapes.world_create_parabola(&state.shape_world, {
        vertex = position,
        focal_distance = value.focal_distance,
        rotation = value.rotation,
        parameter_start = value.parameter_start,
        parameter_finish = value.parameter_finish,
        draw_parameter = value.draw_parameter,
        style = bridge_shape_style(style),
    })
    if status == .Ok {
        command: Scene_Command = {
            kind = .Set_Shape_Parabola,
            entity = shapemodel.shape_entity_pack(entity),
        }
        record_conic_creation_evidence(state, &command)
    }
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(entity),
    }
}

// Create one analytic hyperbola host owning both branches.
shape_create_hyperbola :: proc "c" (
    state: ^core.Euclid_General_State, position: Vector3,
    geometry: shapemodel.Bridge_Hyperbola_Geometry,
    style: Bridge_Shape_Style,
    branches: shapemodel.Hyperbola_Branches = .Both) -> Bridge_Shape_Hyperbola_Result {
    context = state.saved_context
    value := bridge_hyperbola_value(geometry)
    entity, status := shapes.world_create_hyperbola(&state.shape_world, {
        branches = branches,
        center = position,
        semimajor = value.semimajor,
        semiminor = value.semiminor,
        rotation = value.rotation,
        parameter_start = value.parameter_start,
        parameter_finish = value.parameter_finish,
        draw_parameter = value.draw_parameter,
        style = bridge_shape_style(style),
    })
    if status == .Ok {
        command: Scene_Command = {
            kind = .Set_Shape_Hyperbola,
            entity = shapemodel.shape_entity_pack(entity),
        }
        record_conic_creation_evidence(state, &command)
    }
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(entity),
    }
}

// Create one triangle with direct packed ordered vertex handles.
shape_create_triangle :: proc "c" (
    state: ^core.Euclid_General_State,
    vertices: [3]Vector3,
    style: Bridge_Shape_Style) -> Bridge_Shape_Triangle_Result {
    context = state.saved_context
    handle, status := shapes.world_create_triangle(
        &state.shape_world, vertices, bridge_shape_style(style))
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        first = shapemodel.shape_entity_pack(handle.first),
        second = shapemodel.shape_entity_pack(handle.second),
        third = shapemodel.shape_entity_pack(handle.third),
    }
}

// Create one square with direct packed ordered vertex handles.
shape_create_square :: proc "c" (
    state: ^core.Euclid_General_State,
    vertices: shapemodel.Bridge_Square_Vertices,
    style: Bridge_Shape_Style) -> Bridge_Shape_Square_Result {
    context = state.saved_context
    handle, status := shapes.world_create_square(
        &state.shape_world, vertices.vertices, bridge_shape_style(style))
    packed: [4]u64
    for entity, index in handle.vertices {
        packed[index] = shapemodel.shape_entity_pack(entity)
    }
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        vertices = packed,
    }
}

// Create one pentagon with direct packed ordered vertex handles.
shape_create_pentagon :: proc "c" (
    state: ^core.Euclid_General_State,
    vertices: shapemodel.Bridge_Pentagon_Vertices,
    style: Bridge_Shape_Style) -> Bridge_Shape_Pentagon_Result {
    context = state.saved_context
    handle, status := shapes.world_create_pentagon(
        &state.shape_world, vertices.vertices, bridge_shape_style(style))
    packed: [5]u64
    for entity, index in handle.vertices {
        packed[index] = shapemodel.shape_entity_pack(entity)
    }
    return {
        status = bridge_shape_status(status),
        shape = shapemodel.shape_entity_pack(handle.shape),
        vertices = packed,
    }
}

// Project one entity's transform and render style into a bridge view.
shape_view_project_presentation :: proc(
    source: ^Bridge_Shape_Query_Source,
    entity: shapemodel.Shape_Entity,
    view: ^Bridge_Shape_View) {
    transform, has_transform := shapemodel.shape_component_get(
        source^.transforms, source^.registry, entity)
    if has_transform {
        view^.has_transform = 1
        view^.position = transform.position
    }
    style, has_style := shapemodel.shape_component_get(
        source^.render_styles, source^.registry, entity)
    if has_style {
        view^.has_style = 1
        view^.visible = u8(style.visible)
        view^.color = {style.color.r, style.color.g, style.color.b, style.color.a}
        active_color, has_active_color := style.active_color.?
        view^.has_active_color = u8(has_active_color)
        view^.active_color = {active_color.r, active_color.g,
            active_color.b, active_color.a}
        view^.brush_size = style.brush_size
    }
}

// Project one entity's semantic components into a bridge view.
shape_view_project_semantics :: proc(
    source: ^Bridge_Shape_Query_Source,
    entity: shapemodel.Shape_Entity,
    view: ^Bridge_Shape_View) {
    feature, has_feature := shapemodel.shape_component_get(
        source^.active_features, source^.registry, entity)
    if has_feature {
        view^.has_active_feature = 1
        view^.active_feature = feature.index
    }
    geometry, has_geometry := shapemodel.shape_component_get(
        source^.geometries, source^.registry, entity)
    if has_geometry {
        view^.kind = i32(geometry.kind)
    }
}

// Resolve one packed entity into pointer-free component projections.
shape_get_view :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_View {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            entity = packed,
        }
    }
    view: Bridge_Shape_View = {
        status = bridgemodel.BRIDGE_STATUS_OK,
        entity = packed,
        kind = -1,
    }
    shape_view_project_presentation(&source, entity, &view)
    shape_view_project_semantics(&source, entity, &view)
    return view
}

// Return one resolved arc host's complete mutable geometry.
shape_get_arc :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_Arc_Query_Result {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    arc, found := shapemodel.shape_component_get(source.arcs, source.registry, entity)
    if !found {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    return {
        status = bridgemodel.BRIDGE_STATUS_OK,
        shape = packed,
        arc = {
            radius = arc.radius,
            start_theta = arc.start_theta,
            sweep_theta = arc.sweep_theta,
        },
    }
}

// Return one resolved trochoid host's complete mutable geometry.
shape_get_trochoid :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_Trochoid_Query_Result {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    value, found := shapemodel.shape_component_get(
        source.trochoids, source.registry, entity)
    if !found {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    return {
        status = bridgemodel.BRIDGE_STATUS_OK,
        shape = packed,
        geometry = {
            mode = i32(value.mode),
            fixed_radius = value.fixed_radius,
            rolling_radius = value.rolling_radius,
            tracer_distance = value.tracer_distance,
            tracer_phase = value.tracer_phase,
            rotation = value.rotation,
            parameter_start = value.parameter_start,
            parameter_finish = value.parameter_finish,
            draw_parameter = value.draw_parameter,
        },
    }
}

// Return one resolved cycloid host's endpoint positions and scalar geometry.
shape_get_cycloid :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_Cycloid_Query_Result {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    value, found := shapemodel.shape_component_get(
        source.cycloids, source.registry, entity)
    line, endpoints_ok := bridge_cycloid_endpoints(&source, entity)
    if !found || !endpoints_ok {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    geometry: shapemodel.Bridge_Cycloid_Geometry = {
        rolling_radius = value.rolling_radius,
        tracer_distance = value.tracer_distance,
        tracer_phase = value.tracer_phase,
        parameter_start = value.parameter_start,
        parameter_finish = value.parameter_finish,
        draw_parameter = value.draw_parameter,
    }
    return {
        status = bridgemodel.BRIDGE_STATUS_OK,
        shape = packed,
        first = line.first,
        second = line.second,
        geometry = geometry,
    }
}

// Return one resolved parabola's complete analytic description.
shape_get_parabola :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_Parabola_Query_Result {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    value, found := shapemodel.shape_component_get(
        source.parabolas, source.registry, entity)
    if !found {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    return {
        status = bridgemodel.BRIDGE_STATUS_OK,
        shape = packed,
        geometry = {
            focal_distance = value.focal_distance,
            rotation = value.rotation,
            parameter_start = value.parameter_start,
            parameter_finish = value.parameter_finish,
            draw_parameter = value.draw_parameter,
        },
    }
}

// Return one resolved hyperbola's common analytic description.
shape_get_hyperbola :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64) -> Bridge_Shape_Hyperbola_Query_Result {
    context = state.saved_context
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    value, found := shapemodel.shape_component_get(
        source.hyperbolas, source.registry, entity)
    if !found {
        return {
            status = bridgemodel.BRIDGE_STATUS_NOT_FOUND,
            shape = packed,
        }
    }
    return {
        status = bridgemodel.BRIDGE_STATUS_OK,
        shape = packed,
        geometry = {
            semimajor = value.semimajor,
            semiminor = value.semiminor,
            rotation = value.rotation,
            parameter_start = value.parameter_start,
            parameter_finish = value.parameter_finish,
            draw_parameter = value.draw_parameter,
        },
        branches = value.branches,
    }
}

// Set one complete parabola while preserving its prior interpolation sample.
shape_set_parabola :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64,
    geometry: shapemodel.Bridge_Parabola_Geometry) -> i32 {
    context = state.saved_context
    value := bridge_parabola_value(geometry)
    if !shapemodel.shape_parabola_is_valid(value) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Parabola, packed)
    if command != nil {
        command.parabola = value
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, present := shapemodel.shape_component_get_mut(&state.shape_world.parabolas,
        &state.shape_world.registry, entity)
    if !present {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    previous := current^
    current^ = value
    current.previous_focal_distance = previous.previous_focal_distance
    current.previous_rotation = previous.previous_rotation
    current.previous_parameter_start = previous.previous_parameter_start
    current.previous_parameter_finish = previous.previous_parameter_finish
    current.previous_draw_parameter = previous.previous_draw_parameter
    return bridgemodel.BRIDGE_STATUS_OK
}

// Change one parabola's reveal frontier without replacing its directed domain.
shape_set_parabola_frontier :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64, parameter: f32) -> i32 {
    context = state.saved_context
    if !shapemodel.shape_scalar_is_finite(parameter) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(
        state, .Set_Shape_Parabola_Frontier, packed)
    if command != nil {
        command.scalar = parameter
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, present := shapemodel.shape_component_get_mut(&state.shape_world.parabolas,
        &state.shape_world.registry, entity)
    if !present || !shapemodel.shape_parameter_is_in_directed_domain(
        current.parameter_start, current.parameter_finish, parameter) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    current.draw_parameter = parameter
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one complete hyperbola while preserving prior interpolation values.
shape_set_hyperbola :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64,
    geometry: shapemodel.Bridge_Hyperbola_Geometry) -> i32 {
    context = state.saved_context
    value := bridge_hyperbola_value(geometry)
    if !shapemodel.shape_hyperbola_is_valid(value) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Hyperbola, packed)
    if command != nil {
        command.hyperbola = value
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, present := shapemodel.shape_component_get_mut(&state.shape_world.hyperbolas,
        &state.shape_world.registry, entity)
    if !present {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    previous := current^
    value.branches = previous.branches
    current^ = value
    current.previous_semimajor = previous.previous_semimajor
    current.previous_semiminor = previous.previous_semiminor
    current.previous_rotation = previous.previous_rotation
    current.previous_parameter_start = previous.previous_parameter_start
    current.previous_parameter_finish = previous.previous_parameter_finish
    current.previous_draw_parameter = previous.previous_draw_parameter
    return bridgemodel.BRIDGE_STATUS_OK
}

// Advance selected hyperbola ink without replacing the common directed domain.
shape_set_hyperbola_frontier :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64, parameter: f32) -> i32 {
    context = state.saved_context
    if !shapemodel.shape_scalar_is_finite(parameter) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(
        state, .Set_Shape_Hyperbola_Frontier, packed)
    if command != nil {
        command.scalar = parameter
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, present := shapemodel.shape_component_get_mut(&state.shape_world.hyperbolas,
        &state.shape_world.registry, entity)
    if !present || !shapemodel.shape_parameter_is_in_directed_domain(
        current.parameter_start, current.parameter_finish, parameter) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    current.draw_parameter = parameter
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live transform position by packed entity identity.
shape_set_position :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    position: Vector3) -> i32 {
    context = state.saved_context
    if !shapemodel.shape_scalar_is_finite(position.x) ||
        !shapemodel.shape_scalar_is_finite(position.y) ||
        !shapemodel.shape_scalar_is_finite(position.z) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Position, packed)
    if command != nil {
        command.position = position
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    transform, has_transform := shapemodel.shape_component_get_mut(
        &state.shape_world.transforms, &state.shape_world.registry, entity)
    if !has_transform {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    commands := [?]Scene_Command{{
        kind = .Set_Shape_Position,
        entity = packed,
        position = position,
    }}
    if !shape_plane_edits_valid(&state.shape_world, commands[:]) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    transform.position = position
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live arc's complete mutable geometry by packed host identity.
shape_set_arc :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    arc: shapemodel.Bridge_Arc_Geometry) -> i32 {
    context = state.saved_context
    value: shapemodel.Shape_Arc = {
        radius = arc.radius,
        start_theta = arc.start_theta,
        sweep_theta = arc.sweep_theta,
    }
    if !shapemodel.shape_arc_is_valid(value) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Arc, packed)
    if command != nil {
        command.arc = value
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, has_arc := shapemodel.shape_component_get_mut(
        &state.shape_world.arcs, &state.shape_world.registry, entity)
    if !has_arc {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current.radius = value.radius
    current.start_theta = value.start_theta
    current.sweep_theta = value.sweep_theta
    return bridgemodel.BRIDGE_STATUS_OK
}

// Restore the previous interpolation sample after replacing trochoid values.
bridge_trochoid_preserve_previous :: proc(
    current: ^shapemodel.Shape_Trochoid, previous: shapemodel.Shape_Trochoid) {
    current^.previous_fixed_radius = previous.previous_fixed_radius
    current^.previous_rolling_radius = previous.previous_rolling_radius
    current^.previous_tracer_distance = previous.previous_tracer_distance
    current^.previous_tracer_phase = previous.previous_tracer_phase
    current^.previous_rotation = previous.previous_rotation
    current^.previous_parameter_start = previous.previous_parameter_start
    current^.previous_parameter_finish = previous.previous_parameter_finish
    current^.previous_draw_parameter = previous.previous_draw_parameter
}

// Set one live trochoid's complete mutable description.
shape_set_trochoid :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    geometry: shapemodel.Bridge_Trochoid_Geometry) -> i32 {
    context = state.saved_context
    value := bridge_trochoid_value(geometry)
    if !shapemodel.shape_trochoid_is_valid(value) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Trochoid, packed)
    if command != nil {
        command.trochoid = value
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, has_value := shapemodel.shape_component_get_mut(
        &state.shape_world.trochoids, &state.shape_world.registry, entity)
    if !has_value {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style, has_style := shapemodel.shape_component_get(
        &state.shape_world.render_styles, &state.shape_world.registry, entity)
    if !has_style || current.mode != value.mode && style.visible {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    previous := current^
    current^ = value
    bridge_trochoid_preserve_previous(current, previous)
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live trochoid's reveal frontier without changing its complete domain.
shape_set_trochoid_frontier :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    frontier: f32) -> i32 {
    context = state.saved_context
    if !shapemodel.shape_scalar_is_finite(frontier) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(
        state, .Set_Shape_Trochoid_Frontier, packed)
    if command != nil {
        command.scalar = frontier
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, has_value := shapemodel.shape_component_get_mut(
        &state.shape_world.trochoids, &state.shape_world.registry, entity)
    if !has_value || !shapemodel.shape_parameter_is_in_directed_domain(
        current.parameter_start, current.parameter_finish, frontier) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    current.draw_parameter = frontier
    return bridgemodel.BRIDGE_STATUS_OK
}

// Restore the previous interpolation sample after replacing cycloid values.
bridge_cycloid_preserve_previous :: proc(
    current: ^shapemodel.Shape_Cycloid, previous: shapemodel.Shape_Cycloid) {
    current^.previous_rolling_radius = previous.previous_rolling_radius
    current^.previous_tracer_distance = previous.previous_tracer_distance
    current^.previous_tracer_phase = previous.previous_tracer_phase
    current^.previous_parameter_start = previous.previous_parameter_start
    current^.previous_parameter_finish = previous.previous_parameter_finish
    current^.previous_draw_parameter = previous.previous_draw_parameter
}

// Validate scalar edits against the live rail or the captured transaction's final rail.
shape_set_cycloid :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    geometry: shapemodel.Bridge_Cycloid_Geometry) -> i32 {
    context = state.saved_context
    value := bridge_cycloid_value(geometry)
    source, available := bridge_shape_query_source(state)
    entity := shapemodel.shape_entity_unpack(packed)
    if !available || !shapemodel.shape_registry_resolves(source.registry, entity) {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    if !shapemodel.shape_cycloid_is_valid(value) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Cycloid, packed)
    if command != nil {
        command.cycloid = value
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    line, endpoints_ok := bridge_cycloid_endpoints(&source, entity)
    if !endpoints_ok || !shapemodel.shape_cycloid_line_is_valid({},
        {linalg.length(line.second - line.first), 0, 0},
        value.rolling_radius, value.parameter_start, value.parameter_finish) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    current, has_value := shapemodel.shape_component_get_mut(
        &state.shape_world.cycloids, &state.shape_world.registry, entity)
    if !has_value {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    previous := current^
    current^ = value
    bridge_cycloid_preserve_previous(current, previous)
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live cycloid's reveal frontier without changing its complete domain.
shape_set_cycloid_frontier :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    frontier: f32) -> i32 {
    context = state.saved_context
    if !shapemodel.shape_scalar_is_finite(frontier) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(
        state, .Set_Shape_Cycloid_Frontier, packed)
    if command != nil {
        command.scalar = frontier
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    current, has_value := shapemodel.shape_component_get_mut(
        &state.shape_world.cycloids, &state.shape_world.registry, entity)
    if !has_value || !shapemodel.shape_parameter_is_in_directed_domain(
        current.parameter_start, current.parameter_finish, frontier) {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    current.draw_parameter = frontier
    return bridgemodel.BRIDGE_STATUS_OK
}

// Apply one visibility transition and report whether it emitted hide dust.
shape_set_visible_local :: proc(
    state: ^core.Euclid_General_State,
    packed: u64,
    visible: u8,
    kick_dust: bool) -> (i32, bool) {
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND, false
    }
    style, has_style := shapemodel.shape_component_get_mut(
        &state.shape_world.render_styles, &state.shape_world.registry, entity)
    if !has_style {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND, false
    }
    target_visible := visible != 0
    opacity := particles.formation_owner_opacity(&state^.particle_system, packed)
    if !target_visible {
        _ = particles.formation_cancel_owner(
            &state^.particle_system, packed,
            state^.particle_system.formation.animation_generation)
    }
    emitted := false
    if !style^.visible && target_visible {
        queue_revealed_label_dust_contact(state, entity, style^.brush_size)
    }
    if style^.visible && !target_visible {
        emitted = shape_emit_hide_departure(
            state, entity, style^, kick_dust, opacity)
        if emitted && kick_dust {
            projection.screenshake_on_dust_kick(&state^.iso_scale)
        }
    }
    style^.visible = target_visible
    return bridgemodel.BRIDGE_STATUS_OK, emitted
}

// Emit one owner's captured material before its render visibility is cleared.
// Opacity is the pre-cancel formation fraction; an unformed owner emits nothing.
shape_emit_hide_departure :: proc(
    state: ^core.Euclid_General_State,
    entity: shapemodel.Shape_Entity,
    style: shapemodel.Shape_Render_Style,
    kick_dust: bool, opacity: f32) -> bool {
    if state^.particle_system.effects_disabled || !(opacity > 0) {
        return false
    }
    if shapemodel.shape_component_contains(
        &state^.shape_world.labels, &state^.shape_world.registry, entity) {
        emitted := emit_label_departure_material(
            state, entity, style.color, style.brush_size, opacity)
        if emitted && kick_dust {
            particles.kick_existing_dust(&state^.particle_system)
        }
        return emitted
    }
    return particles.emit_shape_world_hide_burst(&state^.particle_system,
        &state^.shape_world, entity, {
            kick_dust = kick_dust,
            projected_scale = state^.iso_scale.scale,
            opacity = opacity,
        })
}

// Set one live render style's visibility by packed entity identity.
shape_set_visible :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    visible: u8) -> i32 {
    context = state.saved_context
    command, captured := capture_shape_command(state, .Set_Shape_Visible, packed)
    if command != nil {
        command.flag = visible != 0
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    status, _ := shape_set_visible_local(state, packed, visible, true)
    return status
}

// Capture one authored label reveal for validation at the animation commit boundary.
shape_reveal_label :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64, duration: f32) -> i32 {
    if state == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    context = state^.saved_context
    if !shapemodel.shape_scalar_is_finite(duration) || duration < 0 {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    if state^.scene_command_batch_target == nil ||
        state^.animation_query_snapshot_target == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    command, captured := capture_shape_command(state, .Reveal_Label, packed)
    if command != nil {
        command^.reveal = {
            kind = .Label,
            owner_entity = packed,
            duration = duration,
        }
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
}

// Capture one authored filled-region reveal for transactional display validation.
shape_reveal_region :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64, duration: f32) -> i32 {
    if state == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    context = state^.saved_context
    if !shapemodel.shape_scalar_is_finite(duration) || duration < 0 {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    if state^.scene_command_batch_target == nil ||
        state^.animation_query_snapshot_target == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    command, captured := capture_shape_command(state, .Reveal_Region, packed)
    if command != nil {
        command^.reveal = {
            kind = .Region,
            owner_entity = packed,
            duration = duration,
        }
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
}

// Capture one authored compass-sector reveal that forms behind the swinging leg.
shape_reveal_sweep :: proc "c" (
    state: ^core.Euclid_General_State, packed: u64, duration: f32) -> i32 {
    if state == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    context = state^.saved_context
    if !shapemodel.shape_scalar_is_finite(duration) || duration < 0 {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    if state^.scene_command_batch_target == nil ||
        state^.animation_query_snapshot_target == nil {
        return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
    }
    command, captured := capture_shape_command(state, .Reveal_Sweep, packed)
    if command != nil {
        command^.reveal = {
            kind = .Sweep,
            owner_entity = packed,
            duration = duration,
        }
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    return bridgemodel.BRIDGE_STATUS_ILLEGAL_STATE
}

// Set one live render style's color by packed entity identity.
shape_set_color :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    color: Bridge_Color) -> i32 {
    context = state.saved_context
    command, captured := capture_shape_command(state, .Set_Shape_Color, packed)
    if command != nil {
        command.color = color
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style, has_style := shapemodel.shape_component_get_mut(
        &state.shape_world.render_styles, &state.shape_world.registry, entity)
    if !has_style {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style.color = {color.r, color.g, color.b, color.a}
    return bridgemodel.BRIDGE_STATUS_OK
}

// Prepare and emit copied coverage points for one visible shaped label.
// Partial opacity uniformly thins the copied samples to the visible fraction.
emit_label_departure_material :: proc(
    state: ^core.Euclid_General_State,
    entity: shapemodel.Shape_Entity,
    tint: color.Color_RGBA8,
    font_size: f32, opacity: f32 = 1) -> bool {
    samples: [particles.MAX_DEPARTURE_MATERIAL_SAMPLES]particles.Departure_Material_Sample
    count := bridge_prepare_label_departure_samples(
        state, entity, font_size, samples[:])
    if count <= 0 {
        state^.particle_system.departure_capture_failures += 1
        return false
    }
    kept := bridge_thin_departure_samples(samples[:count], opacity)
    return particles.emit_departure_material_burst(
        &state^.particle_system, samples[:kept], tint)
}

// Keep a uniform ceil(count * opacity) subset in place; full opacity keeps all.
bridge_thin_departure_samples :: proc(
    samples: []particles.Departure_Material_Sample, opacity: f32) -> int {
    count := len(samples)
    if !(opacity > 0) || count == 0 {
        return 0
    }
    kept := min(count, max(1, int(f32(count) * min(opacity, 1) + 0.999)))
    for index in 0..<kept {
        samples[index] = samples[index * count / kept]
    }
    return kept
}

// Capture resident glyph coverage and convert it to bounded world-space origins.
bridge_prepare_label_departure_samples :: proc(
    state: ^core.Euclid_General_State,
    entity: shapemodel.Shape_Entity,
    font_size: f32,
    output: []particles.Departure_Material_Sample) -> int {
    label, has_label := shapemodel.shape_component_get(
        &state^.shape_world.labels, &state^.shape_world.registry, entity)
    transform, has_transform := shapemodel.shape_component_get(
        &state^.shape_world.transforms, &state^.shape_world.registry, entity)
    if !has_label || !has_transform || len(output) == 0 {
        return 0
    }
    source, has_source := shapemodel.shape_label_source(
        &state^.shape_world.label_store, label^)
    if !has_source {
        return 0
    }
    ink: [4096]viewtext.Ui_Text_Ink_Sample
    ink_count, status := bridge_collect_label_ink(state, source, transform^.position,
        font_size, ink[:])
    if status != .Ready {
        return 0
    }
    return bridge_resample_label_ink(
        ink[:ink_count], transform^.position, state^.iso_scale, output)
}

// Resolve label source coverage through the same font path as its crisp draw.
bridge_collect_label_ink :: proc(
    state: ^core.Euclid_General_State,
    source: string,
    position: Vector3, font_size: f32,
    output: []viewtext.Ui_Text_Ink_Sample) -> (int, viewtext.Ui_Text_Ink_Sample_Status) {
    screen := projection.iso_to_cartesian(position, state^.iso_scale)
    resolver := view_font.cache_terminal_resolver(&state^.font_cache)
    return viewtext.ui_text_collect_shaped_ink_samples({
        resolver = resolver,
        key = .Regular,
        text = source,
        position = screen,
        color = color.WHITE,
        font = {
            font = view_font.cache_borrow(&state^.font_cache, .Regular),
            font_size = font_size,
        },
    }, output)
}

// Resample coverage-weighted screen ink and invert projection at the label's height.
bridge_resample_label_ink :: proc(
    ink: []viewtext.Ui_Text_Ink_Sample,
    anchor: Vector3,
    scale: worldmodel.Iso_Scale,
    output: []particles.Departure_Material_Sample) -> int {
    _, valid_projection := projection.cartesian_delta_to_iso_board({}, scale)
    if len(ink) == 0 || !valid_projection {
        return 0
    }
    total_weight: u64
    for sample in ink {
        total_weight += u64(sample.coverage)
    }
    count := min(len(output), len(ink))
    if total_weight == 0 || count == 0 {
        return 0
    }
    anchor_screen := projection.iso_to_cartesian(anchor, scale)
    for output_index in 0..<count {
        target := (u64(output_index)*2+1)*total_weight/u64(count*2)
        sample := bridge_label_ink_at_weight(ink, target)
        position, valid := bridge_label_ink_world_position(
            sample.position, anchor, anchor_screen, scale)
        if !valid {
            return 0
        }
        output[output_index] = {
            position = position,
            coverage = sample.coverage,
        }
    }
    return count
}

// Select one ink centroid at its cumulative coverage weight.
bridge_label_ink_at_weight :: proc(
    ink: []viewtext.Ui_Text_Ink_Sample,
    target: u64) -> viewtext.Ui_Text_Ink_Sample {
    accumulated: u64
    for sample in ink {
        accumulated += u64(sample.coverage)
        if target < accumulated {
            return sample
        }
    }
    return ink[len(ink)-1]
}

// Map one rendered screen ink point to the label's horizontal world plane.
bridge_label_ink_world_position :: proc(
    screen: geometry.Vector2, anchor: Vector3,
    anchor_screen: geometry.Vector2,
    scale: worldmodel.Iso_Scale) -> (Vector3, bool) {
    delta := screen - anchor_screen
    offset, valid := projection.cartesian_delta_to_iso_board(delta, scale)
    if !valid {
        return {}, false
    }
    return {anchor.x + offset.x, anchor.y + offset.y, anchor.z}, true
}

// Emit one bulk clear from last-presented geometry and freshly copied label ink.
// Returns true when the clear visibly disturbed the board, either by kicking live
// surface dust or by emitting departure material from formed shapes.
emit_shape_world_clear_departures :: proc(
    state: ^core.Euclid_General_State) -> bool {
    if state == nil || state^.particle_system.effects_disabled ||
        state^.particle_system.use_max_dust_particles < 1 {
        return false
    }
    emitted := particles.kick_existing_dust(&state^.particle_system)
    world := &state^.shape_world
    for index in 0..<world.render_styles.count {
        entity := world.render_styles.entities[index]
        style := world.render_styles.values[index]
        opacity := particles.formation_owner_opacity(
            &state^.particle_system, shapemodel.shape_entity_pack(entity))
        if !style.visible || !(opacity > 0) ||
            !shapemodel.shape_registry_resolves(&world.registry, entity) {
            continue
        }
        if shapemodel.shape_component_contains(
            &world.labels, &world.registry, entity) {
            emitted = emit_label_departure_material(
                state, entity, style.color, style.brush_size, opacity) || emitted
        } else {
            emitted = particles.emit_shape_world_hide_burst(&state^.particle_system,
                world, entity, {
                    kick_dust = false,
                    projected_scale = state^.iso_scale.scale,
                    opacity = opacity,
                }) || emitted
        }
    }
    return emitted
}

// Set one live render style's optional active color by packed entity identity.
shape_set_active_color :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    color: Bridge_Color) -> i32 {
    context = state.saved_context
    command, captured := capture_shape_command(
        state, .Set_Shape_Active_Color, packed)
    if command != nil {
        command.color = color
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style, has_style := shapemodel.shape_component_get_mut(
        &state.shape_world.render_styles, &state.shape_world.registry, entity)
    if !has_style {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style.active_color = color
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live render style's brush size by packed entity identity.
shape_set_brush_size :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    brush_size: f32) -> i32 {
    context = state.saved_context
    if brush_size < 0 {
        return bridgemodel.BRIDGE_STATUS_INVALID_ARGUMENT
    }
    command, captured := capture_shape_command(state, .Set_Shape_Brush, packed)
    if command != nil {
        command.scalar = brush_size
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style, has_style := shapemodel.shape_component_get_mut(
        &state.shape_world.render_styles, &state.shape_world.registry, entity)
    if !has_style {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    style.brush_size = brush_size
    return bridgemodel.BRIDGE_STATUS_OK
}

// Set one live optional active feature by packed entity identity.
shape_set_active_feature :: proc "c" (
    state: ^core.Euclid_General_State,
    packed: u64,
    active_feature: u16) -> i32 {
    context = state.saved_context
    command, captured := capture_shape_command(
        state, .Set_Shape_Active_Feature, packed)
    if command != nil {
        command.integer = int(active_feature)
    }
    if captured {
        return bridgemodel.BRIDGE_STATUS_OK
    }
    entity, found := bridge_shape_resolve(state, packed)
    if !found {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    feature, has_feature := shapemodel.shape_component_get_mut(
        &state.shape_world.active_features, &state.shape_world.registry, entity)
    if !has_feature {
        return bridgemodel.BRIDGE_STATUS_NOT_FOUND
    }
    feature.index = active_feature
    return bridgemodel.BRIDGE_STATUS_OK
}
