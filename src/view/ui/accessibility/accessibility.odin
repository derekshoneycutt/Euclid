package uiaccessibility

import native "../../native"
import native_accessibility "../../native/accessibility"
import accessibility "../../../accessibility"
import uuid "core:encoding/uuid"
import log "core:log"
import viewmodel "../model"
import uisemantics "../semantics"

// accessibility_ui_identity preserves one complete semantic target for native lookup.
accessibility_ui_identity :: proc(
    id: viewmodel.Ui_Node_Id) -> accessibility.Qualified_Identity {
    if id == (viewmodel.Ui_Node_Id{}) {
        return {}
    }
    return {
        domain = .Ui,
        owner_domain = u16(id.domain),
        local_id = id.local_id,
        stable_uuid = cast([16]u8)id.stable_id,
        generation = id.generation,
    }
}

// accessibility_tree_focus_owner preserves one Tab stop for native item focus.
accessibility_tree_focus_owner :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    target: viewmodel.Ui_Node_Id) -> viewmodel.Ui_Node_Id {
    snapshot := uisemantics.semantic_snapshot(semantic)
    index := uisemantics.semantic_node_index(snapshot, target)
    if index < 0 || snapshot^.nodes[index].role != .Tree_Item {
        return target
    }
    semantic^.active_tree_item = target.stable_id
    parent := snapshot^.nodes[index].parent
    for parent != (viewmodel.Ui_Node_Id{}) {
        parent_index := uisemantics.semantic_node_index(snapshot, parent)
        if parent_index < 0 {
            return target
        }
        node := snapshot^.nodes[parent_index]
        if node.role == .Tree {
            return node.id
        }
        parent = node.parent
    }
    return target
}

// accessibility_primary_command_kind maps ordinary native actions.
accessibility_primary_command_kind :: proc(
    kind: native.Sdl_Accessibility_Action_Kind) -> viewmodel.Ui_Focus_Command_Kind {
    #partial switch kind {
    case .Focus:
        return .Focus
    case .Activate:
        return .Activate
    case .Toggle:
        return .Toggle
    case .Increment:
        return .Increment
    case .Decrement:
        return .Decrement
    case .Set_Value:
        return .Set_Value
    case:
        return .None
    }
}

// accessibility_extended_command_kind maps text and composite native actions.
accessibility_extended_command_kind :: proc(
    kind: native.Sdl_Accessibility_Action_Kind) -> viewmodel.Ui_Focus_Command_Kind {
    #partial switch kind {
    case .Replace_Selected_Text:
        return .Replace_Selected_Text
    case .Replace_Text:
        return .Replace_Text
    case .Set_Text_Selection:
        return .Set_Text_Selection
    case .Insert_Text:
        return .Insert_Text
    case .Delete_Text:
        return .Delete_Text
    case .Copy:
        return .Copy
    case .Cut:
        return .Cut
    case .Paste:
        return .Paste
    case .Select:
        return .Select
    case .Expand:
        return .Expand
    case .Collapse:
        return .Collapse
    case .Scroll:
        return .Scroll_Page
    case .Scroll_Into_View:
        return .Scroll_Into_View
    case .Set_Scroll_Value:
        return .Set_Scroll_Value
    case .Show_Context_Menu:
        return .Show_Context_Menu
    }
    return .None
}

// accessibility_command_kind maps one validated native action to UI vocabulary.
accessibility_command_kind :: proc(
    kind: native.Sdl_Accessibility_Action_Kind) -> viewmodel.Ui_Focus_Command_Kind {
    mapped := accessibility_primary_command_kind(kind)
    if mapped != .None {
        return mapped
    }
    return accessibility_extended_command_kind(kind)
}

// apply_accessibility_action converges one validated request with its UI owner.
apply_accessibility_action :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    action: ^native.Sdl_Accessibility_Action) -> accessibility.Action_Outcome {
    identity := action^.identity
    target: viewmodel.Ui_Node_Id = {
        domain = cast(viewmodel.Ui_Node_Domain)identity.owner_domain,
        local_id = identity.local_id,
        stable_id = cast(uuid.Identifier)identity.stable_uuid,
        generation = identity.generation,
    }
    kind := accessibility_command_kind(action^.kind)
    if kind == .Expand && target.domain == .Accordion {
        kind = .Activate
    }
    if kind == .Focus && identity.domain == .Synthetic &&
       identity.local_id == accessibility.SYNTHETIC_ROOT_ID {
        if semantic != nil && semantic^.window_focused {
            return .Applied
        }
        return .Rejected
    }
    if kind == .Focus {
        target = accessibility_tree_focus_owner(semantic, target)
    }
    if kind == .Replace_Selected_Text || kind == .Replace_Text ||
       kind == .Set_Text_Selection || kind == .Insert_Text || kind == .Delete_Text ||
       kind == .Copy || kind == .Cut || kind == .Paste {
        return uisemantics.semantic_external_text_result(semantic, {
            target = target,
            kind = kind,
            payload = string(action^.payload[:action^.payload_length]),
            anchor = action^.selection_anchor,
            focus = action^.selection_focus,
        }, action^.request)
    }
    return uisemantics.semantic_external_action_result(
        semantic, target, kind, action^.numeric_value, action^.request)
}

// drain_accessibility_actions converges validated native requests with UI commands.
drain_accessibility_actions :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    platform: ^native.Sdl_Platform, now_ns: u64 = 0) {
    if platform == nil {
        return
    }
    if now_ns != 0 {
        accessibility.action_queue_expire(&platform^.accessibility.actions, now_ns)
    }
    for {
        action: native.Sdl_Accessibility_Action
        status := native.sdl_platform_drain_accessibility_action(platform, &action)
        if status == .Empty || status == .Closing {
            return
        }
        if status != .Ok {
            continue
        }
        outcome := apply_accessibility_action(semantic, &action)
        _ = native_accessibility.adapter_complete_action(
            &platform^.accessibility, action, outcome)
    }
}

// finish_accessibility_actions publishes ordinary owner commits and retries receipts.
finish_accessibility_actions :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State, platform: ^native.Sdl_Platform) {
    if platform == nil {
        return
    }
    for {
        receipt: accessibility.Action_Receipt
        if !uisemantics.semantic_accessibility_commit(semantic, &receipt) {
            break
        }
        _ = accessibility.action_queue_complete(&platform^.accessibility.actions, receipt)
    }
    accessibility.action_queue_flush_receipts(&platform^.accessibility.actions)
}

// accessibility_button_bounds clips one semantic rectangle to its owner viewport.
accessibility_button_bounds :: proc(
    node: viewmodel.Ui_Semantic_Node) -> accessibility.Bounds {
    x0 := max(node.bounds.x, node.clip_bounds.x)
    y0 := max(node.bounds.y, node.clip_bounds.y)
    x1 := min(node.bounds.x + node.bounds.width,
        node.clip_bounds.x + node.clip_bounds.width)
    y1 := min(node.bounds.y + node.bounds.height,
        node.clip_bounds.y + node.clip_bounds.height)
    return {
        x0 = f64(x0),
        y0 = f64(y0),
        x1 = f64(max(x0, x1)),
        y1 = f64(max(y0, y1)),
    }
}

// accessibility_ordinary_publication_role maps ordinary semantic controls.
accessibility_ordinary_publication_role :: proc(
    role: viewmodel.Ui_Node_Role) -> (accessibility.Publication_Role, bool) {
    #partial switch role {
    case .Button:
        return .Button, true
    case .Checkbox:
        return .Checkbox, true
    case .Slider:
        return .Slider, true
    case .Accordion_Header:
        return .Accordion_Header, true
    case .Tab:
        return .Tab, true
    case .Panel:
        return .Panel, true
    case .Status:
        return .Status, true
    case .Menu:
        return .Menu, true
    case .Menu_Item:
        return .Menu_Item, true
    case:
        return {}, false
    }
}

// accessibility_composite_publication_role maps text and tree controls.
accessibility_composite_publication_role :: proc(
    role: viewmodel.Ui_Node_Role) -> (accessibility.Publication_Role, bool) {
    #partial switch role {
    case .Input:
        return .Search_Input, true
    case .Text_Run:
        return .Text_Run, true
    case .Tree:
        return .Tree, true
    case .Tree_Item:
        return .Tree_Item, true
    case .Document, .Terminal:
        return .Panel, true
    case .Surface:
    }
    return {}, false
}

// accessibility_publication_role maps one ordinary semantic role for projection.
accessibility_publication_role :: proc(
    role: viewmodel.Ui_Node_Role) -> (accessibility.Publication_Role, bool) {
    mapped, supported := accessibility_ordinary_publication_role(role)
    if supported {
        return mapped, true
    }
    return accessibility_composite_publication_role(role)
}

// accessibility_ordinary_publication_actions maps ordinary owner actions.
accessibility_ordinary_publication_actions :: proc(
    actions: viewmodel.Ui_Node_Action_Set) -> accessibility.Publication_Action_Set {
    result: accessibility.Publication_Action_Set
    if .Focus in actions {
        result += {.Focus}
    }
    if .Activate in actions {
        result += {.Activate}
    }
    if .Toggle in actions {
        result += {.Toggle}
    }
    if .Increment in actions {
        result += {.Increment}
    }
    if .Decrement in actions {
        result += {.Decrement}
    }
    if .Set_To_Bound in actions {
        result += {.Set_To_Bound}
    }
    if .Set_Value in actions {
        result += {.Set_Value}
    }
    return result
}

// accessibility_extended_publication_actions maps text and composite actions.
accessibility_extended_publication_actions :: proc(
    actions: viewmodel.Ui_Node_Action_Set) -> accessibility.Publication_Action_Set {
    result: accessibility.Publication_Action_Set
    if .Replace_Selected_Text in actions {
        result += {.Replace_Selected_Text}
    }
    if .Set_Text_Selection in actions {
        result += {.Set_Text_Selection}
    }
    if .Select in actions {
        result += {.Select}
    }
    if .Expand in actions {
        result += {.Expand}
    }
    if .Collapse in actions {
        result += {.Collapse}
    }
    if .Scroll in actions {
        result += {.Scroll}
    }
    return result
}

// accessibility_publication_actions maps advertised owner actions without widening.
accessibility_publication_actions :: proc(
    actions: viewmodel.Ui_Node_Action_Set) -> accessibility.Publication_Action_Set {
    result := accessibility_ordinary_publication_actions(actions) |
        accessibility_extended_publication_actions(actions)
    if .Show_Context_Menu in actions {
        result += {.Show_Context_Menu}
    }
    return result
}

// Publish pane entry points without retaining any content or text-selection facts.
accessibility_pane_record :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    node: viewmodel.Ui_Semantic_Node) -> accessibility.Control_Publication_Input {
    return {
        role = .Panel,
        bounds = accessibility_button_bounds(node),
        label = uisemantics.semantic_node_text(
            snapshot, node.label_offset, node.label_length),
        enabled = .Enabled in node.states,
        focusable = .Focusable in node.states,
        focused = semantic^.logical_focus == node.id,
        actions = {.Focus, .Show_Context_Menu},
        facts = node.facts,
    }
}

// accessibility_control_record copies one portable semantic control record.
accessibility_control_record :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    node: viewmodel.Ui_Semantic_Node,
    role: accessibility.Publication_Role) -> accessibility.Control_Publication_Input {
    if node.role == .Document || node.role == .Terminal {
        return accessibility_pane_record(semantic, snapshot, node)
    }
    resolved_role := role
    if node.role == .Input && node.id.domain == .Presentation &&
       node.id.local_id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        resolved_role = .Multiline_Input
    }
    record: accessibility.Control_Publication_Input = {
        role = resolved_role,
        bounds = accessibility_button_bounds(node),
        label = uisemantics.semantic_node_text(
            snapshot, node.label_offset, node.label_length),
        value = uisemantics.semantic_node_text(
            snapshot, node.value_offset, node.value_length),
        placeholder = uisemantics.semantic_node_text(
            snapshot, node.placeholder_offset, node.placeholder_length),
        actions = accessibility_publication_actions(node.actions),
        range = {
            minimum = node.numeric_range.minimum,
            maximum = node.numeric_range.maximum,
            current = node.numeric_range.current,
            step = node.numeric_range.step,
            vertical = node.numeric_range.orientation == .Vertical,
            present = node.numeric_range.present,
        },
        facts = node.facts,
        enabled = .Enabled in node.states,
        focusable = .Focusable in node.states,
        focused = semantic^.logical_focus == node.id,
        checked = .Checked in node.states,
        selected = .Selected in node.states,
        expanded = .Expanded in node.states,
        busy = .Busy in node.states,
        text_present = node.text_present,
        text_cursor_byte = int(node.text_cursor_byte),
        text_anchor_byte = int(node.text_anchor_byte),
        text_caret = accessibility_button_bounds({
            bounds = node.text_input_area,
            clip_bounds = node.clip_bounds,
        }),
        text_character_width = f64(node.text_character_width),
        level = node.level,
        position_in_set = node.position_in_set,
        set_size = node.set_size,
    }
    accessibility_shell_record(&record, node)
    return record
}

// accessibility_shell_record projects accordion expansion and GIF live intent only.
accessibility_shell_record :: proc(
    record: ^accessibility.Control_Publication_Input, node: viewmodel.Ui_Semantic_Node) {
    if node.role == .Tab && node.region == .Accordion_Headers {
        record^.expanded = .Selected in node.states
        if !record^.expanded {
            record^.actions += {.Expand}
        }
    }
    if node.role == .Status && node.id.domain == .Gif_Control &&
       record^.facts.live == .None {
        record^.facts.live = .Polite
    }
}

// accessibility_control_input copies one committed ordinary semantic record.
accessibility_control_input :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    node: viewmodel.Ui_Semantic_Node,
    role: accessibility.Publication_Role) -> native.Sdl_Accessibility_Control_Input {
    record := accessibility_control_record(semantic, snapshot, node, role)
    relation_targets := accessibility_control_relations(snapshot, node, &record.facts)
    return {
        identity = accessibility_ui_identity(node.id),
        parent_identity = accessibility_ui_identity(node.parent),
        active_descendant_identity = accessibility_ui_identity(
            node.active_descendant),
        controls_identity = accessibility_ui_identity(node.controls),
        relation_targets = relation_targets,
        control = record,
    }
}

// accessibility_control_relations resolves semantic identities without native IDs.
accessibility_control_relations :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot, node: viewmodel.Ui_Semantic_Node,
    facts: ^accessibility.Action_Facts) ->
        [accessibility.ACTION_RELATION_CAPACITY]accessibility.Qualified_Identity {
    targets: [accessibility.ACTION_RELATION_CAPACITY]accessibility.Qualified_Identity
    for index in 0..<facts^.relation_count {
        target := node.relation_targets[index]
        targets[index] = accessibility_ui_identity(target)
    }
    if node.controls != (viewmodel.Ui_Node_Id{}) {
        accessibility_add_relation(facts, &targets, .Controller_For, node.controls)
    }
    if node.active_descendant != (viewmodel.Ui_Node_Id{}) {
        accessibility_add_relation(
            facts, &targets, .Active_Descendant, node.active_descendant)
    }
    for other in snapshot^.nodes[:snapshot^.node_count] {
        if other.controls == node.id {
            accessibility_add_relation(facts, &targets, .Controlled_By, other.id)
        }
    }
    return targets
}

// accessibility_add_relation adds one unique typed semantic relation when capacity permits.
accessibility_add_relation :: proc(
    facts: ^accessibility.Action_Facts,
    targets: ^[accessibility.ACTION_RELATION_CAPACITY]accessibility.Qualified_Identity,
    kind: accessibility.Relation_Kind, target: viewmodel.Ui_Node_Id) {
    identity := accessibility_ui_identity(target)
    for index in 0..<facts^.relation_count {
        if facts^.relations[index].kind == kind && targets[index] == identity {
            return
        }
    }
    if facts^.relation_count >= len(facts^.relations) {
        log.warn("accessibility_relation_capacity")
        return
    }
    index := facts^.relation_count
    facts^.relations[index] = {
        kind = kind,
    }
    targets[index] = identity
    facts^.relation_count += 1
}

// accessibility_project_controls borrows native-owner workspace for the committed projection.
accessibility_project_controls :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    owner: ^native_accessibility.Adapter) -> (
        []native.Sdl_Accessibility_Control_Input, bool) {
    snapshot := uisemantics.semantic_snapshot(semantic)
    if snapshot == nil {
        return nil, false
    }
    count := 0
    for node in snapshot^.nodes[:snapshot^.node_count] {
        _, supported := accessibility_publication_role(node.role)
        if supported && .Visible in node.states {
            count += 1
        }
    }
    controls, ok := native_accessibility.adapter_projection_workspace(owner, count)
    if !ok {
        return nil, false
    }
    index := 0
    for node in snapshot^.nodes[:snapshot^.node_count] {
        role, supported := accessibility_publication_role(node.role)
        if !supported || .Visible not_in node.states {
            continue
        }
        controls[index] = accessibility_control_input(semantic, snapshot, node, role)
        index += 1
    }
    return controls, true
}

// publish_accessibility_controls projects all committed controls without fixed staging limits.
publish_accessibility_controls :: proc(
    semantic: ^viewmodel.Ui_Semantic_Focus_State,
    platform: ^native.Sdl_Platform) {
    if platform == nil {
        return
    }
    controls, ready := accessibility_project_controls(semantic, &platform^.accessibility)
    if !ready {
        log.warn("accessibility_control_workspace_failed")
        return
    }
    defer native_accessibility.adapter_projection_release(&platform^.accessibility)
    root_bounds: accessibility.Bounds = {
        x0 = 0,
        y0 = 0,
        x1 = f64(platform^.metrics.logical_width),
        y1 = f64(platform^.metrics.logical_height),
    }
    if !native.sdl_platform_publish_accessibility_controls(platform,
        {
            root_bounds = root_bounds,
            bounds_scale = f64(platform^.metrics.display_scale),
            window_focused = semantic^.window_focused,
            controls = controls,
        }) {
        log.warn("accessibility_control_publication_failed")
    }
}
