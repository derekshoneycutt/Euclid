package viewdebugmcp

import protocol "../../debug_mcp/protocol"
import builder "../../animation/builder"
import builderui "../ui/builder"
import corecolor "../../core/color"
import "core:fmt"

// Inspect selected Builder records without mutating the display-owned model.
inspect_builder :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    reply: protocol.Local_Reply = {
        tool = .Inspect_Builder,
    }
    if owner == nil || owner.state == nil ||
        !builderui.is_builder_selected(owner.state) {
        reply.error = .Invalid_Argument
        reply.detail = .Builder_Not_Selected
        return reply
    }
    runtime := &owner.state.builder
    sections := request.builder_sections
    if sections == 0 {
        sections = protocol.BUILDER_SECTION_SUMMARY
    }
    offset := int(request.offset)
    limit := inspect_page_limit(request.limit, 128)
    inspect_builder_sections(&reply, runtime, sections, offset, limit)
    return reply
}

// Append requested Builder sections through one read-only coordinator.
inspect_builder_sections :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime,
    sections: u32,
    offset: int,
    limit: int) {
    if sections & protocol.BUILDER_SECTION_SUMMARY != 0 {
        inspect_builder_summary(reply, runtime)
    }
    if sections & protocol.BUILDER_SECTION_STYLE != 0 {
        inspect_builder_style(reply, runtime)
    }
    if sections & protocol.BUILDER_SECTION_SELECTION != 0 {
        inspect_builder_selection(reply, runtime)
    }
    if sections & protocol.BUILDER_SECTION_FIFO != 0 {
        inspect_builder_fifo(reply, runtime, offset, limit)
    }
    if sections & protocol.BUILDER_SECTION_POINTS != 0 {
        inspect_builder_points(reply, runtime, offset, limit)
    }
    if sections & protocol.BUILDER_SECTION_LINES != 0 {
        inspect_builder_lines(reply, runtime, offset, limit)
    }
    if sections & protocol.BUILDER_SECTION_CIRCLES != 0 {
        inspect_builder_circles(reply, runtime, offset, limit)
    }
}

// Append Builder generation, tool, placement and active-work summary fields.
inspect_builder_summary :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime) {
    inspect_section_begin(reply, "summary")
    inspect_u64_append(reply, " generation=", runtime.generation)
    inspect_field(reply, " tool", builder_tool_name(runtime.tool))
    inspect_field(reply,
        " placement_phase", builder_phase_name(runtime.placement_phase))
    inspect_field(reply,
        " placement_status", builder_status_name(runtime.placement_status))
    inspect_bool_append(reply, " failed=", runtime.failed)
    inspect_bool_append(reply, " active_operation=", runtime.active_operation)
    inspect_int_append(reply, " fifo_count=", runtime.job_count)
    inspect_field(reply, " recording_phase",
        builder_recording_phase_name(runtime.recording_phase))
    inspect_int_append(reply, " take_step_count=", runtime.take_steps.count)
    inspect_int_append(reply, " recorded_shape_count=",
        int(runtime.stopped_take.shape_count))
    inspect_bool_append(reply, " save_available=",
        runtime.recording_phase == .Stopped &&
        runtime.stopped_take.shape_count > 0 &&
        len(runtime.stopped_take.actions) > 0)
}

// Append current style and retained dirty style draft.
inspect_builder_style :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime) {
    inspect_section_begin(reply, "style")
    inspect_builder_color(reply, "color", runtime.color)
    inspect_field(reply, " brush_size", runtime.brush_size)
    inspect_int_append(reply, " palette=", runtime.palette_index)
    inspect_bool_append(reply, " draft_color_dirty=", runtime.style_draft_color_dirty)
    inspect_bool_append(reply, " draft_brush_dirty=", runtime.style_draft_brush_dirty)
    inspect_builder_color(reply, " draft_color", runtime.style_draft_color)
    inspect_field(reply, " draft_brush_size", runtime.style_draft_brush_size)
}

// Append typed selected-object identity and kind.
inspect_builder_selection :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime) {
    inspect_section_begin(reply, "selection")
    inspect_field(reply, " kind", builder_selection_name(runtime.selection.kind))
    inspect_u64_append(reply, " generation=", builder_selection_generation(runtime))
    inspect_u64_append(reply, " id=", builder_selection_id(runtime))
}

// Append accepted jobs in logical FIFO order, never backing-array order.
inspect_builder_fifo :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime,
    offset: int,
    limit: int) {
    inspect_section_begin(reply, "fifo")
    copied := 0
    for index in 0..<runtime.job_count {
        if index < offset || copied >= limit {
            continue
        }
        job_index := (runtime.job_head + index) % builder.BUILDER_JOB_CAPACITY
        inspect_builder_job(reply, &runtime.jobs[job_index])
        copied += 1
    }
}

// Append logical point records and available live previews.
inspect_builder_points :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime,
    offset: int,
    limit: int) {
    inspect_section_begin(reply, "points")
    copied := 0
    for index in 0..<runtime.point_count {
        if index < offset || copied >= limit {
            continue
        }
        record := &runtime.points[index]
        inspect_section_begin(reply, "point")
        inspect_builder_identity(reply, "id", record.identity)
        inspect_field(reply, " state", builder_point_state_name(record.state))
        inspect_field(reply, " visible", record.visible)
        inspect_field(reply, " entity", record.entity)
        inspect_field(reply, " creation_order", record.creation_order)
        inspect_builder_vector(reply, " position", record.position)
        inspect_builder_color(reply, " color", record.color)
        inspect_field(reply, " brush_size", record.brush_size)
        inspect_bool_append(reply, " preview_active=", record.preview_active)
        if record.preview_active {
            inspect_builder_vector(reply, " preview_position", record.preview_position)
            inspect_builder_identity(reply, " preview_command", record.preview_command)
        }
        copied += 1
    }
}

// Append logical line records and available live previews.
inspect_builder_lines :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime,
    offset: int,
    limit: int) {
    inspect_section_begin(reply, "lines")
    copied := 0
    for index in 0..<runtime.line_count {
        if index < offset || copied >= limit {
            continue
        }
        record := &runtime.lines[index]
        inspect_section_begin(reply, "line")
        inspect_builder_identity(reply, "id", record.identity)
        inspect_field(reply, " state", builder_line_state_name(record.state))
        inspect_bool_append(reply, " visible=", record.visible)
        inspect_u64_append(reply, " shape_entity=", record.shape_entity)
        inspect_u64_append(reply, " first_entity=", record.first_entity)
        inspect_u64_append(reply, " second_entity=", record.second_entity)
        inspect_builder_vector(reply, " first", record.first_position)
        inspect_builder_vector(reply, " second", record.second_position)
        inspect_builder_color(reply, " color", record.color)
        inspect_field(reply, " brush_size", record.brush_size)
        inspect_bool_append(reply, " preview_active=", record.preview_active)
        if record.preview_active {
            inspect_builder_vector(reply, " preview_first", record.preview_first)
            inspect_builder_vector(reply, " preview_second", record.preview_second)
            inspect_builder_identity(reply, " preview_command", record.preview_command)
        }
        copied += 1
    }
}

// Append logical circle records and available live previews.
inspect_builder_circles :: proc(
    reply: ^protocol.Local_Reply,
    runtime: ^builder.Runtime,
    offset: int,
    limit: int) {
    inspect_section_begin(reply, "circles")
    copied := 0
    for index in 0..<runtime.circle_count {
        if index < offset || copied >= limit {
            continue
        }
        record := &runtime.circles[index]
        inspect_section_begin(reply, "circle")
        inspect_builder_identity(reply, "id", record.identity)
        inspect_field(reply, " state", builder_circle_state_name(record.state))
        inspect_bool_append(reply, " visible=", record.visible)
        inspect_u64_append(reply, " entity=", record.entity)
        inspect_builder_circle(reply, " geometry", record.circle_geometry)
        inspect_builder_color(reply, " color", record.color)
        inspect_field(reply, " brush_size", record.brush_size)
        inspect_bool_append(reply, " preview_active=", record.preview_active)
        if record.preview_active {
            inspect_builder_circle(reply, " preview_geometry", record.preview_geometry)
            inspect_builder_identity(reply, " preview_command", record.preview_command)
        }
        copied += 1
    }
}

// Append one generation-qualified Builder identity row fragment.
inspect_builder_identity :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    identity: $T) {
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "_generation=")
    inspect_u64_append(reply, "", identity.generation)
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "=")
    inspect_u64_append(reply, "", identity.id)
}

// Append an RGB-A style tuple.
inspect_builder_color :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    color: corecolor.Color_RGBA8) {
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "_r=")
    inspect_u64_append(reply, "", u64(color.r))
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "_g=")
    inspect_u64_append(reply, "", u64(color.g))
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "_b=")
    inspect_u64_append(reply, "", u64(color.b))
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, "_a=")
    inspect_u64_append(reply, "", u64(color.a))
}

// Append three board/vector coordinates.
inspect_builder_vector :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    position: $T) {
    inspect_builder_f32(reply, label, "_x=", position.x)
    inspect_builder_f32(reply, label, "_y=", position.y)
    inspect_builder_f32(reply, label, "_z=", position.z)
}

// Append circle center and radius dimensions.
inspect_builder_circle :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    geometry: builder.Circle_Geometry) {
    inspect_builder_f32(reply, label, "_center_x=", geometry.center.x)
    inspect_builder_f32(reply, label, "_center_y=", geometry.center.y)
    inspect_builder_f32(reply, label, "_center_z=", geometry.center.z)
    inspect_builder_f32(reply, label, "_radius=", geometry.radius)
}

// Append one fixed-precision f32 field with dynamic section suffix.
inspect_builder_f32 :: proc(
    reply: ^protocol.Local_Reply,
    label: string,
    suffix: string,
    value: f32) {
    inspect_text_append(reply, " ")
    inspect_text_append(reply, label)
    inspect_text_append(reply, suffix)
    start := int(reply.text_length)
    written := fmt.bprintf(reply.text[start:], "%.6g", value)
    reply.text_length += u32(len(written))
}

// Append one FIFO job in logical FIFO order.
inspect_builder_job :: proc(reply: ^protocol.Local_Reply, job: ^builder.Job) {
    if reply.text_length > 0 {
        inspect_text_append(reply, "\n")
    }
    inspect_text_append(reply, "[job]")
    inspect_field(reply, " kind", builder_job_name(job.kind))
    inspect_u64_append(reply, " command_generation=", job.identity.generation)
    inspect_u64_append(reply, " command_id=", job.identity.id)
    if job.point.generation != 0 {
        inspect_builder_identity(reply, "point", job.point)
    }
    if job.line.generation != 0 {
        inspect_builder_identity(reply, "line", job.line)
    }
    if job.circle.generation != 0 {
        inspect_builder_identity(reply, "circle", job.circle)
    }
    if job.kind == .Move_Line_Endpoint {
        inspect_field(reply, " endpoint", builder_endpoint_name(job.endpoint))
    }
}

// Return stable Builder tool spelling.
builder_recording_phase_name :: proc(
    phase: builder.Recording_Phase) -> string {
    switch phase {
    case .Idle:
        return "idle"
    case .Recording:
        return "recording"
    case .Stopped:
        return "stopped"
    }
    return "idle"
}

// Return stable Builder tool spelling.
builder_tool_name :: proc(tool: builder.Tool_Mode) -> string {
    switch tool {
    case .None:
        return "none"
    case .Point:
        return "point"
    case .Line:
        return "line"
    case .Circle:
        return "circle"
    }
    return "none"
}

// Return stable Builder placement phase spelling.
builder_phase_name :: proc(phase: builder.Placement_Phase) -> string {
    switch phase {
    case .Idle:
        return "idle"
    case .Hover:
        return "hover"
    case .Held:
        return "held"
    case .Waiting:
        return "waiting"
    }
    return "idle"
}

// Return stable Builder placement status spelling.
builder_status_name :: proc(status: builder.Placement_Status) -> string {
    switch status {
    case .Ready:
        return "ready"
    case .Point_Queued:
        return "point_queued"
    case .Queue_Full:
        return "queue_full"
    case .Point_Capacity_Full:
        return "point_capacity_full"
    case .Failed:
        return "failed"
    case .Line_Queued:
        return "line_queued"
    case .Line_Capacity_Full:
        return "line_capacity_full"
    case .Circle_Queued:
        return "circle_queued"
    case .Circle_Capacity_Full:
        return "circle_capacity_full"
    case .Circle_Infeasible:
        return "circle_infeasible"
    }
    return "ready"
}

// Return stable logical selection spelling.
builder_selection_name :: proc(selection: builder.Selection_Kind) -> string {
    switch selection {
    case .None:
        return "none"
    case .Point:
        return "point"
    case .Line:
        return "line"
    case .Circle:
        return "circle"
    }
    return "none"
}

// Return generation for the currently selected shape identity.
builder_selection_generation :: proc(runtime: ^builder.Runtime) -> u64 {
    switch runtime.selection.kind {
    case .Point:
        return runtime.selection.point.generation
    case .Line:
        return runtime.selection.line.generation
    case .Circle:
        return runtime.selection.circle.generation
    case .None:
        return 0
    }
    return 0
}

// Return ID for the currently selected shape identity.
builder_selection_id :: proc(runtime: ^builder.Runtime) -> u64 {
    switch runtime.selection.kind {
    case .Point:
        return runtime.selection.point.id
    case .Line:
        return runtime.selection.line.id
    case .Circle:
        return runtime.selection.circle.id
    case .None:
        return 0
    }
    return 0
}

// Return stable logical point state spelling.
builder_point_state_name :: proc(state: builder.Point_State) -> string {
    switch state {
    case .Pending:
        return "pending"
    case .Constructing:
        return "constructing"
    case .Ready:
        return "ready"
    case .Failed:
        return "failed"
    }
    return "pending"
}

// Return stable logical line state spelling.
builder_line_state_name :: proc(state: builder.Line_State) -> string {
    switch state {
    case .Pending:
        return "pending"
    case .Constructing:
        return "constructing"
    case .Ready:
        return "ready"
    case .Failed:
        return "failed"
    }
    return "pending"
}

// Return stable logical circle state spelling.
builder_circle_state_name :: proc(state: builder.Circle_State) -> string {
    switch state {
    case .Pending:
        return "pending"
    case .Constructing:
        return "constructing"
    case .Ready:
        return "ready"
    case .Failed:
        return "failed"
    }
    return "pending"
}

// Return stable FIFO job kind spelling.
builder_job_name :: proc(kind: builder.Job_Kind) -> string {
    switch kind {
    case .Construct_Point:
        return "construct_point"
    case .Edit_Point_Style:
        return "edit_point_style"
    case .Hide_Point:
        return "hide_point"
    case .Show_Point:
        return "show_point"
    case .Move_Point:
        return "move_point"
    case .Construct_Line:
        return "construct_line"
    case .Construct_Circle:
        return "construct_circle"
    case .Edit_Line_Style:
        return "edit_line_style"
    case .Hide_Line:
        return "hide_line"
    case .Show_Line:
        return "show_line"
    case .Move_Line_Endpoint:
        return "move_line_endpoint"
    case .Move_Line:
        return "move_line"
    case .Edit_Circle_Style:
        return "edit_circle_style"
    case .Hide_Circle:
        return "hide_circle"
    case .Show_Circle:
        return "show_circle"
    case .Move_Circle:
        return "move_circle"
    case .Resize_Circle:
        return "resize_circle"
    }
    return "construct_point"
}

// Return stable line endpoint spelling.
builder_endpoint_name :: proc(endpoint: builder.Line_Endpoint_Kind) -> string {
    switch endpoint {
    case .First:
        return "first"
    case .Second:
        return "second"
    }
    return "first"
}
