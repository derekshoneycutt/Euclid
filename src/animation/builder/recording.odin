package buildermodel

import recording "../recording"
import animation_model "../../core/animation"
import storage "../../core/storage"
import geometry "../../core/geometry"
import corecolor "../../core/color"
import math "core:math"

BUILDER_POINT_RECORDING_DURATION :: f32(5.5)
BUILDER_LINE_RECORDING_DURATION :: f32(7.5)
BUILDER_CIRCLE_RECORDING_DURATION :: f32(8)

Effective_Point :: struct {
    position: geometry.Vector3,
    color_packed: u32,
    brush: f32,
    valid: bool,
}

Effective_Line :: struct {
    first_position: geometry.Vector3,
    second_position: geometry.Vector3,
    color_packed: u32,
    brush: f32,
    valid: bool,
}

Effective_Circle :: struct {
    center: geometry.Vector3,
    radius: f32,
    color_packed: u32,
    brush: f32,
    valid: bool,
}

Local_Identity_Map :: struct {
    host: u16,
    first: u16,
    second: u16,
    valid: bool,
}

// Start or reuse the Builder take-history buffer in one active animation generation.
builder_take_begin :: proc(
    runtime: ^Runtime,
    memory: ^animation_model.Animation_Memory) -> storage.Bounded_Builder_Status {
    if runtime == nil || memory == nil || !memory.initialized ||
        memory.generation == 0 {
        return .Invalid_Argument
    }
    runtime.stopped_take = {}
    if runtime.recording_memory_generation == memory.generation &&
        runtime.take_steps.max_count > 0 {
        status := storage.bounded_element_builder_clear(&runtime.take_steps)
        if status != .Ok {
            return status
        }
    } else {
        status := storage.bounded_element_builder_init(
            &runtime.take_steps, recording.RECORDING_MAX_ACTIONS - 1,
            &memory.arena_owner)
        if status != .Ok {
            return status
        }
        runtime.recording_sealed_bytes = 0
        runtime.recording_memory_generation = memory.generation
    }
    runtime.recording_phase = .Recording
    runtime.recording_memory_generation = memory.generation
    return .Ok
}

// Append one construction or visibility state when this take is recording.
builder_take_append :: proc(
    runtime: ^Runtime,
    memory: ^animation_model.Animation_Memory,
    step: Take_Step) -> storage.Bounded_Builder_Status {
    if runtime == nil || memory == nil || memory.generation == 0 ||
        runtime.recording_phase != .Recording ||
        runtime.recording_memory_generation != memory.generation {
        return .Invalid_Argument
    }
    return storage.bounded_element_builder_append(
        &runtime.take_steps, []Take_Step{step})
}

// Detach every Builder take borrower before an animation-memory reset or destroy.
builder_take_detach_memory :: proc(runtime: ^Runtime) {
    if runtime == nil {
        return
    }
    runtime.take_steps = {}
    runtime.stopped_take = {}
    runtime.recording_memory_generation = 0
    runtime.recording_sealed_bytes = 0
    runtime.recording_phase = .Idle
}

// Count surviving construction and visibility actions without copying shape tables.
builder_take_finalize :: proc(
    runtime: ^Runtime,
    memory: ^animation_model.Animation_Memory) -> Recording_Phase {
    if runtime == nil || memory == nil || !memory.initialized ||
        memory.generation == 0 ||
        runtime.recording_memory_generation != memory.generation ||
        runtime.recording_phase != .Recording {
        return .Idle
    }
    steps, steps_status := storage.bounded_element_builder_view(
        &runtime.take_steps)
    if steps_status != .Ok {
        return runtime.recording_phase
    }
    shape_count := builder_take_surviving_shape_count(runtime, steps)
    if shape_count == 0 {
        _ = storage.bounded_element_builder_clear(&runtime.take_steps)
        runtime.stopped_take = {}
        runtime.recording_phase = .Idle
        return .Idle
    }
    action_count := 1 + shape_count +
        builder_take_surviving_visibility_count(runtime, steps)
    if action_count > recording.RECORDING_MAX_ACTIONS || action_count <= 0 ||
        !builder_take_budget_accepts(runtime, action_count) {
        return runtime.recording_phase
    }
    if !builder_take_seal_resolved(
        runtime, memory, steps, shape_count, action_count) {
        return runtime.recording_phase
    }
    return .Stopped
}

// Check exact sealed-action bytes against the reusable generation budget.
builder_take_budget_accepts :: proc(
    runtime: ^Runtime,
    action_count: int) -> bool {
    history_allowance := 2 * (recording.RECORDING_MAX_ACTIONS - 1) *
        size_of(Take_Step)
    sealed_allowance := BUILDER_RECORDING_BYTE_BUDGET - history_allowance
    requested_bytes := action_count * size_of(Compact_Recorded_Action)
    return runtime.recording_sealed_bytes <= sealed_allowance &&
        requested_bytes <= sealed_allowance-runtime.recording_sealed_bytes
}

// Reserve, populate, and publish one exact-sized stopped take.
builder_take_seal_resolved :: proc(
    runtime: ^Runtime,
    memory: ^animation_model.Animation_Memory,
    steps: []Take_Step,
    shape_count, action_count: int) -> bool {
    sealed: storage.Bounded_Element_Builder(Compact_Recorded_Action)
    init_status := storage.bounded_element_builder_init(
        &sealed, action_count, &memory.arena_owner)
    if init_status != .Ok {
        return false
    }
    reserve_status := storage.bounded_element_builder_reserve(&sealed, action_count)
    if reserve_status != .Ok {
        return false
    }
    requested_bytes := action_count * size_of(Compact_Recorded_Action)
    runtime.recording_sealed_bytes += requested_bytes
    if !builder_take_fill_sealed_actions(runtime, steps, &sealed) {
        return false
    }
    actions, seal_status := storage.bounded_element_builder_seal(&sealed)
    if seal_status != .Ok {
        return false
    }
    runtime.stopped_take = {
        memory_generation = memory.generation,
        builder_generation = runtime.generation,
        serial = runtime.next_take_serial,
        shape_count = u16(shape_count),
        actions = actions,
    }
    runtime.recording_phase = .Stopped
    return true
}

// Append the clear and resolved actions to one reserved exact-sized builder.
builder_take_fill_sealed_actions :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    sealed: ^storage.Bounded_Element_Builder(Compact_Recorded_Action)) -> bool {
    clear_action: Compact_Recorded_Action = {
        kind = recording.Action_Kind.Clear,
    }
    if storage.bounded_element_builder_append(
        sealed, []Compact_Recorded_Action{clear_action}) != .Ok {
        return false
    }
    append_status := builder_take_append_resolved(runtime, steps, sealed)
    if append_status != .Ok {
        return false
    }
    return true
}

// Count constructions that still resolve to a valid Builder shape.
builder_take_surviving_shape_count :: proc(
    runtime: ^Runtime,
    steps: []Take_Step) -> int {
    count := 0
    for step, index in steps {
        if !builder_take_construction_step(step) ||
            !builder_take_construction_is_valid(runtime, step) ||
            !builder_take_local_identity_map_valid(runtime, steps, index) {
            continue
        }
        count += 1
    }
    return count
}

// Count visibility actions that target a surviving construction.
builder_take_surviving_visibility_count :: proc(
    runtime: ^Runtime,
    steps: []Take_Step) -> int {
    count := 0
    for step, index in steps {
        if !builder_take_visibility_step(step) ||
            !builder_take_visibility_survives(runtime, steps, index) ||
            builder_take_visibility_is_redundant(steps, index) {
            continue
        }
        count += 1
    }
    return count
}

// Report whether a take step constructs a shape.
builder_take_construction_step :: proc(step: Take_Step) -> bool {
    switch step.kind {
    case .Construct_Point, .Construct_Line, .Construct_Circle:
        return true
    case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
        .Hide_Circle, .Show_Circle:
        return false
    }
    return false
}

// Report whether a take step changes one shape's visibility.
builder_take_visibility_step :: proc(step: Take_Step) -> bool {
    switch step.kind {
    case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
        .Hide_Circle, .Show_Circle:
        return true
    case .Construct_Point, .Construct_Line, .Construct_Circle:
        return false
    }
    return false
}

// Resolve a construction against its canonical or pending effective state.
builder_take_construction_is_valid :: proc(
    runtime: ^Runtime,
    step: Take_Step) -> bool {
    switch step.kind {
    case .Construct_Point:
        point := builder_take_effective_point(runtime, step.object_id)
        return point.valid
    case .Construct_Line:
        line := builder_take_effective_line(runtime, step.object_id)
        return line.valid
    case .Construct_Circle:
        circle := builder_take_effective_circle(runtime, step.object_id)
        return circle.valid
    case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
        .Hide_Circle, .Show_Circle:
        return false
    }
    return false
}

// Verify one construction can receive monotonically assigned local identities.
builder_take_local_identity_map_valid :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    construction_index: int) -> bool {
    next_identity: u16 = 1
    for step, index in steps {
        if index >= construction_index {
            break
        }
        switch step.kind {
        case .Construct_Point, .Construct_Circle:
            next_identity += 1
        case .Construct_Line:
            next_identity += 3
        case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
            .Hide_Circle, .Show_Circle:
        }
    }
    if next_identity > recording.RECORDING_MAX_ENTITIES {
        return false
    }
    step := steps[construction_index]
    if step.kind == .Construct_Line {
        return next_identity + 2 <= recording.RECORDING_MAX_ENTITIES
    }
    return true
}

// Report whether a visibility step has a surviving matching construction.
builder_take_visibility_survives :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    visibility_index: int) -> bool {
    step := steps[visibility_index]
    for construction, construction_index in steps {
        if !builder_take_construction_step(construction) ||
            construction.object_id != step.object_id ||
            !builder_take_construction_kind_matches(step.kind, construction.kind) {
            continue
        }
        if !builder_take_construction_is_valid(runtime, construction) ||
            !builder_take_local_identity_map_valid(
                runtime, steps, construction_index) {
            return false
        }
        return true
    }
    return false
}

// Match a point, line, or circle visibility kind to its construction kind.
builder_take_construction_kind_matches :: proc(
    visibility_kind: Take_Step_Kind,
    construction_kind: Take_Step_Kind) -> bool {
    switch visibility_kind {
    case .Hide_Point, .Show_Point:
        return construction_kind == .Construct_Point
    case .Hide_Line, .Show_Line:
        return construction_kind == .Construct_Line
    case .Hide_Circle, .Show_Circle:
        return construction_kind == .Construct_Circle
    case .Construct_Point, .Construct_Line, .Construct_Circle:
        return false
    }
    return false
}

// Drop one visibility step when the immediately previous step repeats its state.
builder_take_visibility_is_redundant :: proc(
    steps: []Take_Step,
    visibility_index: int) -> bool {
    if visibility_index == 0 {
        return false
    }
    previous := steps[visibility_index - 1]
    current := steps[visibility_index]
    return previous.object_id == current.object_id && previous.kind == current.kind
}

// Resolve a point construction, including pending style and move edits.
builder_take_effective_point :: proc(
    runtime: ^Runtime,
    object_id: u64) -> Effective_Point {
    for record, index in runtime.points {
        if index >= runtime.point_count {
            break
        }
        if record.identity.generation != runtime.generation ||
            record.identity.id != object_id {
            continue
        }
        if record.state == .Failed {
            return {}
        }
        result: Effective_Point = {
            position = record.position,
            color_packed = builder_take_pack_color(record.color),
            brush = record.brush_size,
            valid = true,
        }
        result = builder_take_fold_point_jobs(runtime, object_id, result)
        result.valid = builder_take_point_is_valid(result)
        return result
    }
    return {}
}

// Fold pending point moves and style edits into one effective point state.
builder_take_fold_point_jobs :: proc(
    runtime: ^Runtime,
    object_id: u64,
    initial: Effective_Point) -> Effective_Point {
    result := initial
    for ring_index in 0..<runtime.job_count {
        job_index := (runtime.job_head + ring_index) % BUILDER_JOB_CAPACITY
        job := runtime.jobs[job_index]
        if job.point.generation != runtime.generation ||
            job.point.id != object_id {
            continue
        }
        switch job.kind {
        case .Move_Point:
            result.position = job.position
        case .Edit_Point_Style:
            if job.style.color_set {
                result.color_packed = builder_take_pack_color(job.style.color)
            }
            if job.style.brush_set {
                result.brush = job.style.brush_size
            }
        case .Construct_Point, .Hide_Point, .Show_Point, .Construct_Line,
            .Construct_Circle, .Edit_Line_Style, .Hide_Line, .Show_Line,
            .Move_Line_Endpoint, .Move_Line, .Edit_Circle_Style,
            .Hide_Circle, .Show_Circle, .Move_Circle, .Resize_Circle:
        }
    }
    return result
}

// Resolve a line construction, including pending style and geometry edits.
builder_take_effective_line :: proc(
    runtime: ^Runtime,
    object_id: u64) -> Effective_Line {
    for record, index in runtime.lines {
        if index >= runtime.line_count {
            break
        }
        if record.identity.generation != runtime.generation ||
            record.identity.id != object_id {
            continue
        }
        if record.state == .Failed {
            return {}
        }
        result: Effective_Line = {
            first_position = record.first_position,
            second_position = record.second_position,
            color_packed = builder_take_pack_color(record.color),
            brush = record.brush_size,
            valid = true,
        }
        result = builder_take_fold_line_jobs(runtime, object_id, result)
        result.valid = line_geometry_is_valid({
            first = result.first_position,
            second = result.second_position,
        }) && !math.is_nan(result.brush) &&
            !math.is_inf(result.brush) && result.brush > 0
        return result
    }
    return {}
}

// Fold pending line moves and style edits into one effective line state.
builder_take_fold_line_jobs :: proc(
    runtime: ^Runtime,
    object_id: u64,
    initial: Effective_Line) -> Effective_Line {
    result := initial
    for ring_index in 0..<runtime.job_count {
        job_index := (runtime.job_head + ring_index) % BUILDER_JOB_CAPACITY
        job := runtime.jobs[job_index]
        if job.line.generation != runtime.generation ||
            job.line.id != object_id {
            continue
        }
        switch job.kind {
        case .Edit_Line_Style:
            if job.style.color_set {
                result.color_packed = builder_take_pack_color(job.style.color)
            }
            if job.style.brush_set {
                result.brush = job.style.brush_size
            }
        case .Move_Line_Endpoint, .Move_Line:
            result.first_position = job.first_position
            result.second_position = job.second_position
        case .Construct_Point, .Edit_Point_Style, .Hide_Point, .Show_Point,
            .Move_Point, .Construct_Line, .Construct_Circle, .Hide_Line,
            .Show_Line, .Edit_Circle_Style, .Hide_Circle, .Show_Circle,
            .Move_Circle, .Resize_Circle:
        }
    }
    return result
}

// Resolve a circle construction, including pending style and geometry edits.
builder_take_effective_circle :: proc(
    runtime: ^Runtime,
    object_id: u64) -> Effective_Circle {
    for record, index in runtime.circles {
        if index >= runtime.circle_count {
            break
        }
        if record.identity.generation != runtime.generation ||
            record.identity.id != object_id {
            continue
        }
        if record.state == .Failed {
            return {}
        }
        result: Effective_Circle = {
            center = record.circle_geometry.center,
            radius = record.circle_geometry.radius,
            color_packed = builder_take_pack_color(record.color),
            brush = record.brush_size,
            valid = true,
        }
        result = builder_take_fold_circle_jobs(runtime, object_id, result)
        result.valid = circle_geometry_is_valid({
            center = result.center,
            radius = result.radius,
        }) && !math.is_nan(result.brush) &&
            !math.is_inf(result.brush) && result.brush > 0
        return result
    }
    return {}
}

// Fold pending circle moves, radius edits, and style edits into effective state.
builder_take_fold_circle_jobs :: proc(
    runtime: ^Runtime,
    object_id: u64,
    initial: Effective_Circle) -> Effective_Circle {
    result := initial
    for ring_index in 0..<runtime.job_count {
        job_index := (runtime.job_head + ring_index) % BUILDER_JOB_CAPACITY
        job := runtime.jobs[job_index]
        if job.circle.generation != runtime.generation ||
            job.circle.id != object_id {
            continue
        }
        switch job.kind {
        case .Edit_Circle_Style:
            if job.style.color_set {
                result.color_packed = builder_take_pack_color(job.style.color)
            }
            if job.style.brush_set {
                result.brush = job.style.brush_size
            }
        case .Move_Circle, .Resize_Circle:
            result.center = job.circle_geometry.center
            result.radius = job.circle_geometry.radius
        case .Construct_Point, .Edit_Point_Style, .Hide_Point, .Show_Point,
            .Move_Point, .Construct_Line, .Construct_Circle,
            .Edit_Line_Style, .Hide_Line, .Show_Line,
            .Move_Line_Endpoint, .Move_Line, .Hide_Circle, .Show_Circle:
        }
    }
    return result
}

// Pack a Builder RGBA color into the recording action convention.
builder_take_pack_color :: proc(
    value: corecolor.Color_RGBA8) -> u32 {
    return u32(value.r) | (u32(value.g) << 8) |
        (u32(value.b) << 16) | (u32(value.a) << 24)
}

// Validate final point geometry and effective style.
builder_take_point_is_valid :: proc(value: Effective_Point) -> bool {
    return circle_point_is_in_board(value.position) &&
        !math.is_nan(value.brush) && !math.is_inf(value.brush) &&
        value.brush > 0
}

// Materialize resolved construction and visibility actions in take order.
builder_take_append_resolved :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    sealed: ^storage.Bounded_Element_Builder(Compact_Recorded_Action)) ->
    storage.Bounded_Builder_Status {
    for _, index in steps {
        status := builder_take_append_resolved_step(runtime, steps, index, sealed)
        if status != .Ok {
            return status
        }
    }
    return .Ok
}

// Append one surviving construction or visibility step in recorded order.
builder_take_append_resolved_step :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    index: int,
    sealed: ^storage.Bounded_Element_Builder(Compact_Recorded_Action)) ->
        storage.Bounded_Builder_Status {
    step := steps[index]
    if builder_take_construction_step(step) {
        if !builder_take_construction_is_valid(runtime, step) ||
            !builder_take_local_identity_map_valid(runtime, steps, index) {
            return .Ok
        }
        compact, valid := builder_take_resolve_construction(
            runtime, steps, index)
        if valid {
            return storage.bounded_element_builder_append(
                sealed, []Compact_Recorded_Action{compact})
        }
        return .Ok
    }
    if builder_take_visibility_step(step) &&
        builder_take_visibility_survives(runtime, steps, index) &&
        !builder_take_visibility_is_redundant(steps, index) {
        compact, valid := builder_take_resolve_visibility(runtime, steps, index)
        if valid {
            return storage.bounded_element_builder_append(
                sealed, []Compact_Recorded_Action{compact})
        }
    }
    return .Ok
}

// Resolve one construction to compact final draw parameters.
builder_take_resolve_construction :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    construction_index: int) -> (Compact_Recorded_Action, bool) {
    step := steps[construction_index]
    identities := builder_take_local_identity_map(
        runtime, steps, construction_index)
    if !identities.valid {
        return {}, false
    }
    switch step.kind {
    case .Construct_Point:
        return builder_take_compact_point(runtime, step.object_id, identities)
    case .Construct_Line:
        return builder_take_compact_line(runtime, step.object_id, identities)
    case .Construct_Circle:
        return builder_take_compact_circle(runtime, step.object_id, identities)
    case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
        .Hide_Circle, .Show_Circle:
        return {}, false
    }
    return {}, false
}

// Resolve a point construction to compact draw parameters.
builder_take_compact_point :: proc(
    runtime: ^Runtime,
    object_id: u64,
    identities: Local_Identity_Map) -> (Compact_Recorded_Action, bool) {
    point := builder_take_effective_point(runtime, object_id)
    if !point.valid {
        return {}, false
    }
    return {
        kind = recording.Action_Kind.Point,
        identity_count = 1,
        identities = {identities.host, 0, 0},
        first_position = point.position,
        duration = BUILDER_POINT_RECORDING_DURATION,
        brush = point.brush,
        color_packed = point.color_packed,
    }, true
}

// Resolve a line construction to compact draw parameters.
builder_take_compact_line :: proc(
    runtime: ^Runtime,
    object_id: u64,
    identities: Local_Identity_Map) -> (Compact_Recorded_Action, bool) {
    line := builder_take_effective_line(runtime, object_id)
    if !line.valid {
        return {}, false
    }
    return {
        kind = recording.Action_Kind.Line,
        identity_count = 3,
        identities = {identities.host, identities.first, identities.second},
        first_position = line.first_position,
        second_position = line.second_position,
        duration = BUILDER_LINE_RECORDING_DURATION,
        brush = line.brush,
        color_packed = line.color_packed,
    }, true
}

// Resolve a circle construction to compact draw parameters.
builder_take_compact_circle :: proc(
    runtime: ^Runtime,
    object_id: u64,
    identities: Local_Identity_Map) -> (Compact_Recorded_Action, bool) {
    circle := builder_take_effective_circle(runtime, object_id)
    if !circle.valid {
        return {}, false
    }
    return {
        kind = recording.Action_Kind.Circle,
        identity_count = 1,
        identities = {identities.host, 0, 0},
        first_position = circle.center,
        radius = circle.radius,
        duration = BUILDER_CIRCLE_RECORDING_DURATION,
        brush = circle.brush,
        color_packed = circle.color_packed,
    }, true
}

// Resolve the monotonic local identities assigned to one construction.
builder_take_local_identity_map :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    construction_index: int) -> Local_Identity_Map {
    next_identity: u16 = 1
    for step, index in steps {
        if index >= construction_index {
            break
        }
        switch step.kind {
        case .Construct_Point, .Construct_Circle:
            next_identity += 1
        case .Construct_Line:
            next_identity += 3
        case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
            .Hide_Circle, .Show_Circle:
        }
    }
    step := steps[construction_index]
    switch step.kind {
    case .Construct_Point, .Construct_Circle:
        return {
            host = next_identity,
            valid = next_identity <= recording.RECORDING_MAX_ENTITIES,
        }
    case .Construct_Line:
        return {
            host = next_identity,
            first = next_identity + 1,
            second = next_identity + 2,
            valid = next_identity + 2 <= recording.RECORDING_MAX_ENTITIES,
        }
    case .Hide_Point, .Show_Point, .Hide_Line, .Show_Line,
        .Hide_Circle, .Show_Circle:
        return {}
    }
    return {}
}

// Resolve one Hide or Show action to the construction host identity.
builder_take_resolve_visibility :: proc(
    runtime: ^Runtime,
    steps: []Take_Step,
    visibility_index: int) -> (Compact_Recorded_Action, bool) {
    visibility := steps[visibility_index]
    for construction, construction_index in steps {
        if !builder_take_construction_step(construction) ||
            construction.object_id != visibility.object_id ||
            !builder_take_construction_kind_matches(visibility.kind, construction.kind) {
            continue
        }
        identities := builder_take_local_identity_map(runtime, steps, construction_index)
        if !identities.valid {
            return {}, false
        }
        kind := recording.Action_Kind.Hide
        if visibility.kind == .Show_Point ||
            visibility.kind == .Show_Line ||
            visibility.kind == .Show_Circle {
            kind = .Show
        }
        return Compact_Recorded_Action{
            kind = kind,
            identity_count = 1,
            identities = {identities.host, 0, 0},
        }, true
    }
    return {}, false
}

// Expand one compact Builder action into a validated portable recording action.
compact_recorded_action_expand :: proc(
    compact: Compact_Recorded_Action,
    sequence: u64) -> recording.Recording_Action {
    switch compact.kind {
    case .Point:
        return compact_expand_point(compact, sequence)
    case .Line:
        return compact_expand_line(compact, sequence)
    case .Circle:
        return compact_expand_circle(compact, sequence)
    case .Hide, .Show:
        return compact_expand_visibility(compact, sequence)
    case .Clear:
        return compact_expand_clear(sequence)
    case .Wait, .Cycloid, .Trochoid, .Transform, .Polygon,
        .Circle_Region, .Label, .Parabola, .Hyperbola,
        .Pen_Highlight, .Compass_Highlight:
        return {}
    }
    return {}
}

// Copy compact local identities into the portable action identity arrays.
compact_expand_identities :: proc(
    compact: Compact_Recorded_Action) ->
    ([recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64,
     int) {
    identities: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]u64
    identity_count := int(compact.identity_count)
    if identity_count > len(compact.identities) {
        identity_count = len(compact.identities)
    }
    for index in 0..<identity_count {
        identities[index] = u64(compact.identities[index])
    }
    return identities, identity_count
}

// Expand a compact point construction.
compact_expand_point :: proc(
    compact: Compact_Recorded_Action,
    sequence: u64) -> recording.Recording_Action {
    roles: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]recording.Identity_Role
    roles[0] = .Host
    identities, _ := compact_expand_identities(compact)
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Point,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = recording.Recording_Point_Payload{
            position = compact.first_position,
            duration = compact.duration,
            brush = compact.brush,
            color_packed = compact.color_packed,
        },
    }
}

// Expand a compact line construction.
compact_expand_line :: proc(
    compact: Compact_Recorded_Action,
    sequence: u64) -> recording.Recording_Action {
    roles: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]recording.Identity_Role
    roles[0], roles[1], roles[2] =
        .Host, .First_Defining_Point, .Second_Defining_Point
    identities, _ := compact_expand_identities(compact)
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Line,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 3,
        payload = recording.Recording_Line_Payload{
            first_position = compact.first_position,
            second_position = compact.second_position,
            duration = compact.duration,
            brush = compact.brush,
            color_packed = compact.color_packed,
        },
    }
}

// Expand a compact circle construction.
compact_expand_circle :: proc(
    compact: Compact_Recorded_Action,
    sequence: u64) -> recording.Recording_Action {
    roles: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]recording.Identity_Role
    roles[0] = .Host
    identities, _ := compact_expand_identities(compact)
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Circle,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = recording.Recording_Circle_Payload{
            center = compact.first_position,
            radius = compact.radius,
            start_theta = 0,
            sweep_theta = f32(2 * math.PI),
            duration = compact.duration,
            brush = compact.brush,
            color_packed = compact.color_packed,
            filled = false,
        },
    }
}

// Expand a compact visibility transition.
compact_expand_visibility :: proc(
    compact: Compact_Recorded_Action,
    sequence: u64) -> recording.Recording_Action {
    roles: [recording.RECORDING_MAX_IDENTITIES_PER_ACTION]recording.Identity_Role
    roles[0] = .Target
    identities, _ := compact_expand_identities(compact)
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = compact.kind,
        sequence = sequence,
        identity_roles = roles,
        identities = identities,
        identity_count = 1,
        payload = recording.Recording_Visibility_Payload{},
    }
}

// Expand a compact scene clear.
compact_expand_clear :: proc(sequence: u64) -> recording.Recording_Action {
    return {
        format_version = recording.RECORDING_FORMAT_VERSION,
        kind = .Clear,
        sequence = sequence,
        payload = recording.Recording_Clear_Payload{},
    }
}
