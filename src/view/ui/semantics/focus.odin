package uisemantics

import uilayout "../layout"

import input "../../input"
import geometry "../../../core/geometry"
import utf8 "core:unicode/utf8"
import viewmodel "../model"
import accessibility "../../../accessibility"

// Semantic_Control_Registration describes one ordinary control registration.
Semantic_Control_Registration :: struct {
    id: viewmodel.Ui_Node_Id,
    parent: viewmodel.Ui_Node_Id,
    active_descendant: viewmodel.Ui_Node_Id,
    controls: viewmodel.Ui_Node_Id,
    role: viewmodel.Ui_Node_Role,
    states: viewmodel.Ui_Node_State,
    actions: viewmodel.Ui_Node_Action_Set,
    region: viewmodel.Ui_Focus_Region,
    traversal_order: u32,
    bounds: geometry.Rectangle,
    clip_bounds: geometry.Rectangle,
    text_input_area: geometry.Rectangle,
    text_character_width: f32,
    numeric_range: viewmodel.Ui_Numeric_Range,
    label: string,
    value: string,
    placeholder: string,
    description: string,
    help: string,
    shortcut: string,
    modal: bool,
    live: accessibility.Live_Kind,
    live_progress: bool,
    relation_targets: [accessibility.ACTION_RELATION_CAPACITY]viewmodel.Ui_Node_Id,
    relation_kinds: [accessibility.ACTION_RELATION_CAPACITY]accessibility.Relation_Kind,
    relation_count: int,
    text_cursor_byte: int,
    text_anchor_byte: int,
    text_present: bool,
    level: u32,
    position_in_set: u32,
    set_size: u32,
}

// External_Text_Action_Input carries one validated native text request.
External_Text_Action_Input :: struct {
    target: viewmodel.Ui_Node_Id,
    kind: viewmodel.Ui_Focus_Command_Kind,
    payload: string,
    anchor: u16,
    focus: u16,
}

// Semantic_Hover_Focus_Input carries the owner-approved pointer-focus request for publication.
Semantic_Hover_Focus_Input :: struct {
    enabled: bool,
    window_focused: bool,
    pointer_moved: bool,
    pointer_captured: bool,
    modal_routing: bool,
    pointer_target: viewmodel.Ui_Interaction_Target,
    position: geometry.Vector2,
}

// semantic_control_id qualifies one existing widget identity by owning domain.
semantic_control_id :: #force_inline proc(
    domain: viewmodel.Ui_Node_Domain, local_id: int) -> viewmodel.Ui_Node_Id {
    return {
        domain = domain,
        local_id = u64(local_id),
    }
}

// semantic_snapshot returns the immutable snapshot used for current routing.
semantic_snapshot :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State) -> ^viewmodel.Ui_Semantic_Snapshot {
    if state == nil {
        return nil
    }
    return &state^.snapshots[state^.committed_index]
}

// semantic_staging_snapshot returns the snapshot currently accepting registrations.
semantic_staging_snapshot :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State) -> ^viewmodel.Ui_Semantic_Snapshot {
    if state == nil || !state^.staging_active {
        return nil
    }
    return &state^.snapshots[state^.staging_index]
}

// semantic_begin starts a fresh staging snapshot without disturbing committed data.
semantic_begin :: proc(state: ^viewmodel.Ui_Semantic_Focus_State) -> bool {
    if state == nil {
        return false
    }
    state^.staging_index = state^.committed_index == 0 ? 1 : 0
    staging := &state^.snapshots[state^.staging_index]
    staging^.node_count = 0
    staging^.text_count = 0
    staging^.generation = 0
    staging^.lookup_probes = 0
    for &slot in staging^.identity_index {
        slot = 0
    }
    state^.staging_active = true
    state^.staging_rejected = false
    state^.staging_accordion_parent = {}
    state^.staging_accordion_clip_set = false
    return true
}

// semantic_node_index resolves one complete identity in a populated snapshot.
semantic_node_index :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    id: viewmodel.Ui_Node_Id) -> int {
    return viewmodel.ui_semantic_snapshot_find(snapshot, id)
}

// semantic_node_text returns one validated text span owned by its snapshot.
semantic_node_text :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    offset, length: u32) -> string {
    if snapshot == nil {
        return ""
    }
    first := int(offset)
    last := first + int(length)
    if first < 0 || last < first || last > snapshot^.text_count {
        return ""
    }
    return string(snapshot^.text[first:last])
}

// semantic_reject marks the current staging publication as unusable.
semantic_reject :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    status: viewmodel.Ui_Semantic_Status,
    id: viewmodel.Ui_Node_Id) -> viewmodel.Ui_Semantic_Status {
    if state == nil {
        return status
    }
    state^.staging_rejected = true
    state^.diagnostics.rejection_count += 1
    state^.diagnostics.last_rejection = status
    state^.diagnostics.offending_id = id
    return status
}

// semantic_registration_status validates one registration without mutating storage.
semantic_registration_status :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    registration: viewmodel.Ui_Semantic_Node_Registration) ->
    viewmodel.Ui_Semantic_Status {
    empty_id: viewmodel.Ui_Node_Id = {}
    if registration.node.id == empty_id {
        return .Invalid_Id
    }
    if semantic_node_index(snapshot, registration.node.id) >= 0 {
        return .Duplicate_Id
    }
    if !utf8.valid_string(registration.label) ||
       !utf8.valid_string(registration.value) ||
       !utf8.valid_string(registration.placeholder) {
        return .Invalid_Utf8
    }
    required_text := u64(len(registration.label)) + u64(len(registration.value)) +
        u64(len(registration.placeholder))
    if required_text > u64(max(u32)) ||
        u64(snapshot^.text_count) > u64(max(u32)) - required_text {
        return .Text_Capacity
    }
    if snapshot^.node_count == max(int) {
        return .Node_Capacity
    }
    return .Ok
}

// semantic_register_node atomically copies one node and its borrowed UTF-8 text.
semantic_register_node :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    registration: viewmodel.Ui_Semantic_Node_Registration) ->
    viewmodel.Ui_Semantic_Status {
    snapshot := semantic_staging_snapshot(state)
    if snapshot == nil {
        return .Not_Staging
    }
    if state^.staging_rejected {
        return state^.diagnostics.last_rejection
    }
    status := semantic_registration_status(snapshot, registration)
    if status != .Ok {
        return semantic_reject(state, status, registration.node.id)
    }
    required_text := snapshot^.text_count + len(registration.label) +
        len(registration.value) + len(registration.placeholder)
    if !viewmodel.ui_semantic_snapshot_init(snapshot) ||
        !viewmodel.ui_semantic_snapshot_reserve_nodes(
            snapshot, snapshot^.node_count + 1) ||
        !viewmodel.ui_semantic_snapshot_reserve_text(snapshot, required_text) {
        return semantic_reject(state, .Allocation_Failed, registration.node.id)
    }
    semantic_copy_registration(snapshot, registration)
    return .Ok
}

// Copy admitted text and update the identity index only after all growth succeeds.
semantic_copy_registration :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    registration: viewmodel.Ui_Semantic_Node_Registration) {
    node := registration.node
    node.label_offset = u32(snapshot^.text_count)
    node.label_length = u32(len(registration.label))
    copy(snapshot^.text[snapshot^.text_count:], transmute([]u8)registration.label)
    snapshot^.text_count += len(registration.label)
    node.value_offset = u32(snapshot^.text_count)
    node.value_length = u32(len(registration.value))
    copy(snapshot^.text[snapshot^.text_count:], transmute([]u8)registration.value)
    snapshot^.text_count += len(registration.value)
    node.placeholder_offset = u32(snapshot^.text_count)
    node.placeholder_length = u32(len(registration.placeholder))
    copy(snapshot^.text[snapshot^.text_count:],
        transmute([]u8)registration.placeholder)
    snapshot^.text_count += len(registration.placeholder)
    snapshot^.nodes[snapshot^.node_count] = node
    viewmodel.ui_semantic_snapshot_index_node(snapshot, snapshot^.node_count)
    snapshot^.node_count += 1
}

// semantic_control_parent resolves the active accordion panel when applicable.
semantic_control_parent :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    control: Semantic_Control_Registration) -> viewmodel.Ui_Node_Id {
    parent := control.parent
    empty_id: viewmodel.Ui_Node_Id
    if state != nil && parent == empty_id &&
       control.region == .Accordion_Content {
        parent = state^.staging_accordion_parent
    }
    return parent
}

// semantic_control_reveal clips selected children and removes hidden focus candidates.
semantic_control_reveal :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    control: Semantic_Control_Registration) ->
    (viewmodel.Ui_Node_State, geometry.Rectangle) {
    states := control.states
    clip := geometry.Rectangle(control.clip_bounds)
    if state != nil && state^.staging_accordion_clip_set &&
        control.region == .Accordion_Content {
        clip = uilayout.stack_panel_clamp_x(uilayout.stack_panel_clamp_y(clip,
            geometry.Rectangle(state^.staging_accordion_clip)),
            geometry.Rectangle(state^.staging_accordion_clip))
        if control.role != .Tree_Item &&
            !(control.id.domain == .Sharing_Control && control.role == .Checkbox) &&
            !geometry.rectangles_intersect(geometry.Rectangle(control.bounds), clip) {
            states -= {.Visible, .Focusable, .Tab_Stop}
        }
    }
    return states, clip
}

// semantic_modal_focus_allowed confines native focus to the current modal subtree.
semantic_modal_focus_allowed :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot, target: viewmodel.Ui_Node_Id) -> bool {
    if snapshot == nil {
        return true
    }
    for node in snapshot^.nodes[:snapshot^.node_count] {
        if !node.facts.modal {
            continue
        }
        current := target
        for steps := 0; current != {} && steps < snapshot^.node_count; steps += 1 {
            if current == node.id {
                return true
            }
            index := semantic_node_index(snapshot, current)
            if index < 0 {
                break
            }
            current = snapshot^.nodes[index].parent
        }
        return false
    }
    return true
}

// semantic_register_control publishes one ordinary control into staging storage.
semantic_register_control :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    control: Semantic_Control_Registration) -> viewmodel.Ui_Semantic_Status {
    if status := semantic_control_facts_status(control); status != .Ok {
        return semantic_reject(state, status, control.id)
    }
    states, clip := semantic_control_reveal(state, control)
    if state != nil && state^.window_focused &&
        state^.focus_origin == .Keyboard && state^.logical_focus == control.id {
        states += {.Focus_Visible}
    }
    return semantic_register_node(state, {
        node = {
            id = control.id,
            parent = semantic_control_parent(state, control),
            active_descendant = control.active_descendant,
            controls = control.controls,
            role = control.role,
            states = states,
            actions = control.actions,
            facts = semantic_control_facts(control),
            relation_targets = control.relation_targets,
            region = control.region,
            traversal_order = control.traversal_order,
            bounds = control.bounds,
            clip_bounds = geometry.Rectangle(clip),
            text_input_area = control.text_input_area,
            text_character_width = control.text_character_width,
            numeric_range = control.numeric_range,
            text_cursor_byte = u32(
                clamp(control.text_cursor_byte, 0, len(control.value))),
            text_anchor_byte = u32(
                clamp(control.text_anchor_byte, 0, len(control.value))),
            text_present = control.text_present,
            level = control.level,
            position_in_set = control.position_in_set,
            set_size = control.set_size,
        },
        label = control.label,
        value = control.value,
        placeholder = control.placeholder,
    })
}

// semantic_control_facts_status rejects invalid bounded metadata before registration.
semantic_control_facts_status :: proc(
    control: Semantic_Control_Registration) -> viewmodel.Ui_Semantic_Status {
    if control.relation_count < 0 ||
       control.relation_count > len(control.relation_targets) ||
       control.live > accessibility.Live_Kind.Assertive {
        return .Invalid_Argument
    }
    texts := [?]string{control.description, control.help, control.shortcut}
    for text in texts {
        if !utf8.valid_string(text) {
            return .Invalid_Utf8
        }
        if len(text) > accessibility.ACTION_TEXT_CAPACITY {
            return .Text_Capacity
        }
    }
    for index in 0..<control.relation_count {
        if control.relation_targets[index] == {} ||
           control.relation_kinds[index] == .None ||
           control.relation_kinds[index] > .Details_For {
            return .Invalid_Argument
        }
    }
    return .Ok
}

// semantic_control_facts copies bounded localized metadata without retaining frame strings.
semantic_control_facts :: proc(
    control: Semantic_Control_Registration) -> accessibility.Action_Facts {
    facts: accessibility.Action_Facts = {
        read_only = .Read_Only in control.states,
        modal = control.modal,
        live = control.live,
        live_progress = control.live_progress,
        relation_count = control.relation_count,
    }
    if control.role == .Status && facts.live == .None {
        facts.live = .Polite
    }
    _ = accessibility.action_text_set(&facts.description, control.description)
    _ = accessibility.action_text_set(&facts.help, control.help)
    _ = accessibility.action_text_set(&facts.menu.shortcut, control.shortcut)
    if control.role == .Menu_Item {
        facts.menu.position_in_set = control.position_in_set
        facts.menu.set_size = control.set_size
    }
    for index in 0..<control.relation_count {
        facts.relations[index].kind = control.relation_kinds[index]
    }
    return facts
}

// semantic_node_is_focus_candidate reports whether a published node admits focus.
semantic_node_is_focus_candidate :: proc(node: viewmodel.Ui_Semantic_Node) -> bool {
    required: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable}
    return node.states & required == required
}

// semantic_node_is_tab_stop reports whether a focus candidate enters global traversal.
semantic_node_is_tab_stop :: proc(node: viewmodel.Ui_Semantic_Node) -> bool {
    return semantic_node_is_focus_candidate(node) && .Tab_Stop in node.states &&
        .Focus in node.actions
}

// semantic_validate_snapshot checks complete identity, hierarchy, and traversal policy.
semantic_validate_snapshot :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot) ->
    (viewmodel.Ui_Semantic_Status, viewmodel.Ui_Node_Id) {
    if snapshot == nil {
        return .Invalid_Argument, {}
    }
    root_parent: viewmodel.Ui_Node_Id = {}
    for &slot in snapshot^.traversal_index {
        slot = 0
    }
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if node.parent != root_parent &&
             semantic_node_index(snapshot, node.parent) < 0 {
            return .Missing_Parent, node.id
        }
        if node.controls != root_parent &&
             semantic_node_index(snapshot, node.controls) < 0 {
            return .Missing_Parent, node.id
        }
        if !semantic_node_is_tab_stop(node) {
            continue
        }
        if !semantic_index_traversal(snapshot, index) {
            return .Traversal_Collision, node.id
        }
    }
    return semantic_validate_parent_chains(snapshot)
}

// Mark parent chains iteratively so malformed hierarchies cannot trap focus repair.
semantic_validate_parent_chains :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot) ->
    (viewmodel.Ui_Semantic_Status, viewmodel.Ui_Node_Id) {
    marks := snapshot^.traversal_index[:snapshot^.node_count]
    for &mark in marks {
        mark = 0
    }
    empty_id: viewmodel.Ui_Node_Id = {}
    for start in 0..<snapshot^.node_count {
        index := start
        for index >= 0 && marks[index] == 0 {
            marks[index] = 1
            parent := snapshot^.nodes[index].parent
            index = -1
            if parent != empty_id {
                index = semantic_node_index(snapshot, parent)
            }
        }
        if index >= 0 && marks[index] == 1 {
            return .Missing_Parent, snapshot^.nodes[index].id
        }
        index = start
        for index >= 0 && marks[index] == 1 {
            marks[index] = 2
            parent := snapshot^.nodes[index].parent
            index = -1
            if parent != empty_id {
                index = semantic_node_index(snapshot, parent)
            }
        }
    }
    return .Ok, {}
}

// Detect tab-order collisions in linear expected work without pairwise scans.
semantic_index_traversal :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot, index: int) -> bool {
    node := snapshot^.nodes[index]
    key: viewmodel.Ui_Node_Id = {
        local_id = u64(node.traversal_order),
        generation = u64(node.region),
    }
    mask := len(snapshot^.traversal_index) - 1
    slot := int(viewmodel.ui_semantic_identity_hash(key) & u64(mask))
    for snapshot^.traversal_index[slot] != 0 {
        prior := snapshot^.nodes[snapshot^.traversal_index[slot] - 1]
        if prior.region == node.region &&
            prior.traversal_order == node.traversal_order {
            return false
        }
        slot = (slot + 1) & mask
    }
    snapshot^.traversal_index[slot] = index + 1
    return true
}

// semantic_tab_stop_before reports explicit global traversal order.
semantic_tab_stop_before :: proc(
    left, right: viewmodel.Ui_Semantic_Node) -> bool {
    return left.region < right.region || left.region == right.region &&
        left.traversal_order < right.traversal_order
}

// semantic_edge_tab_stop finds the first or last enabled global stop.
semantic_edge_tab_stop :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot, reverse: bool) -> int {
    result := -1
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if !semantic_node_is_tab_stop(node) {
            continue
        }
        if result < 0 || reverse == semantic_tab_stop_before(
            snapshot^.nodes[result], node) {
            result = index
        }
    }
    return result
}

// semantic_tab_anchor_index resolves focus or its nearest tab-stop ancestor.
semantic_tab_anchor_index :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    focused: viewmodel.Ui_Node_Id) -> int {
    index := semantic_node_index(snapshot, focused)
    for index >= 0 {
        node := snapshot^.nodes[index]
        if node.role == .Tab {
            for candidate, candidate_index in snapshot^.nodes[:snapshot^.node_count] {
                if candidate.role == .Tab && candidate.region == node.region &&
                    .Selected in candidate.states &&
                    semantic_node_is_tab_stop(candidate) {
                    return candidate_index
                }
            }
        }
        if semantic_node_is_tab_stop(node) {
            return index
        }
        index = semantic_node_index(snapshot, node.parent)
    }
    return -1
}

// semantic_next_tab_stop finds one directional stop and wraps at either edge.
semantic_next_tab_stop :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    focused: viewmodel.Ui_Node_Id, reverse: bool) -> int {
    if handoff := semantic_board_notes_tab_target(snapshot, focused, reverse);
       handoff >= 0 {
        return handoff
    }
    anchor := semantic_tab_anchor_index(snapshot, focused)
    if anchor < 0 {
        return semantic_edge_tab_stop(snapshot, reverse)
    }
    result := -1
    anchor_node := snapshot^.nodes[anchor]
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if !semantic_node_is_tab_stop(node) {
            continue
        }
        follows := semantic_tab_stop_before(anchor_node, node)
        if reverse {
            follows = semantic_tab_stop_before(node, anchor_node)
        }
        if !follows {
            continue
        }
        if result < 0 || reverse == semantic_tab_stop_before(
            snapshot^.nodes[result], node) {
            result = index
        }
    }
    if result >= 0 {
        return result
    }
    return semantic_edge_tab_stop(snapshot, reverse)
}

// semantic_board_notes_tab_target links the exact Board Name and Notes editor pair.
semantic_board_notes_tab_target :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot, focused: viewmodel.Ui_Node_Id,
    reverse: bool) -> int {
    if snapshot == nil || focused.stable_id == {} {
        return -1
    }
    index := semantic_node_index(snapshot, focused)
    if index < 0 {
        return -1
    }
    name := focused.domain == .Animation_Control &&
        focused.local_id == viewmodel.ANIMATION_EDIT_NAME_INPUT_ID
    notes := focused.domain == .Presentation &&
        focused.local_id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID
    save := focused.domain == .Animation_Control &&
        focused.local_id == viewmodel.ANIMATION_EDIT_SAVE_BUTTON_ID
    if !name && !notes && !save || name && reverse || save && !reverse {
        return -1
    }
    for node, candidate in snapshot^.nodes[:snapshot^.node_count] {
        if semantic_node_is_tab_stop(node) &&
           semantic_board_notes_tab_match(node.id, focused, reverse) {
            return candidate
        }
    }
    return -1
}

// semantic_board_notes_tab_match identifies the exact directional Board/Notes pair.
semantic_board_notes_tab_match :: proc(
    candidate, focused: viewmodel.Ui_Node_Id, reverse: bool) -> bool {
    if candidate.stable_id != focused.stable_id {
        return false
    }
    name := focused.domain == .Animation_Control &&
        focused.local_id == viewmodel.ANIMATION_EDIT_NAME_INPUT_ID
    notes := focused.domain == .Presentation &&
        focused.local_id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID
    save := focused.domain == .Animation_Control &&
        focused.local_id == viewmodel.ANIMATION_EDIT_SAVE_BUTTON_ID
    if (name || save) && candidate.domain == .Presentation &&
       candidate.local_id == viewmodel.LIBRARY_COLLECTION_NOTE_INPUT_ID {
        return true
    }
    return notes && candidate.domain == .Animation_Control &&
        (reverse && candidate.local_id == viewmodel.ANIMATION_EDIT_NAME_INPUT_ID ||
         !reverse && candidate.local_id == viewmodel.ANIMATION_EDIT_SAVE_BUTTON_ID)
}

// semantic_append_command retains one addressed action for current-frame owners.
semantic_append_command :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    command: viewmodel.Ui_Focus_Command) -> bool {
    if state == nil || state^.command_count >= len(state^.commands) {
        return false
    }
    state^.commands[state^.command_count] = command
    state^.command_count += 1
    return true
}

// semantic_command_requested reports one addressed current-frame owner action.
semantic_command_requested :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    target: viewmodel.Ui_Node_Id,
    kind: viewmodel.Ui_Focus_Command_Kind) -> bool {
    if state == nil {
        return false
    }
    for &command in state^.commands[:state^.command_count] {
        if command.target == target && command.kind == kind {
            if accessibility.action_request_valid(command.accessibility) &&
               !command.accessibility_applied {
                command.accessibility_applied = true
            }
            return true
        }
    }
    return false
}

// Map payload-free owner commands to the capability required for authorization.
semantic_simple_action_capability :: proc(
    kind: viewmodel.Ui_Focus_Command_Kind) -> viewmodel.Ui_Node_Action {
    #partial switch kind {
    case .Activate:
        return .Activate
    case .Toggle:
        return .Toggle
    case .Increment:
        return .Increment
    case .Decrement:
        return .Decrement
    case .Select:
        return .Select
    case .Expand:
        return .Expand
    case .Collapse:
        return .Collapse
    case .Show_Context_Menu:
        return .Show_Context_Menu
    }
    return .Focus
}

// semantic_simple_external_action authorizes one payload-free owner command.
semantic_simple_external_action :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, node: viewmodel.Ui_Semantic_Node,
    target: viewmodel.Ui_Node_Id, kind: viewmodel.Ui_Focus_Command_Kind) -> bool {
    required_action := semantic_simple_action_capability(kind)
    if required_action != .Focus && required_action in node.actions {
        return semantic_append_command(state, {
            target = target,
            kind = kind,
        })
    }
    return false
}

// Convert and enqueue an external page-scroll action when the node permits it.
semantic_external_scroll_action :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    node: viewmodel.Ui_Semantic_Node, target: viewmodel.Ui_Node_Id,
    kind: viewmodel.Ui_Focus_Command_Kind, numeric_value: f64) -> bool {
    if kind == .Scroll_Page && .Scroll in node.actions {
        amount := i32(1)
        if numeric_value < 0 {
            amount = -1
        }
        return semantic_append_command(state, {
            target = target,
            kind = kind,
            amount = amount,
        })
    }
    if kind == .Set_Scroll_Value && .Scroll in node.actions {
        return semantic_append_command(state, {
            target = target,
            kind = kind,
            numeric_value = numeric_value,
        })
    }
    if kind == .Scroll_Into_View && .Scroll in node.actions {
        return semantic_append_command(state, {
            target = target,
            kind = kind,
        })
    }
    return false
}

// semantic_apply_external_action validates and converges one owner-external action.
semantic_apply_external_action :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    target: viewmodel.Ui_Node_Id,
    kind: viewmodel.Ui_Focus_Command_Kind,
    numeric_value: f64 = 0) -> bool {
    if state == nil {
        return false
    }
    snapshot := semantic_snapshot(state)
    index := semantic_node_index(snapshot, target)
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    required_states: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable}
    if node.states & required_states != required_states {
        return false
    }
    if kind == .Focus && .Focus in node.actions {
        if !semantic_modal_focus_allowed(snapshot, target) {
            return false
        }
        state^.logical_focus = target
        state^.focus_origin = .Keyboard
        state^.last_region = node.region
        state^.last_traversal_order = node.traversal_order
        return true
    }
    if kind == .Set_Value && .Set_Value in node.actions {
        return semantic_append_command(state, {
            target = target,
            kind = kind,
            numeric_value = numeric_value,
        })
    }
    if semantic_external_scroll_action(state, node, target, kind, numeric_value) {
        return true
    }
    return semantic_simple_external_action(state, node, target, kind)
}

// semantic_external_action_result records owner admission separately from focus commit.
semantic_external_action_result :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, target: viewmodel.Ui_Node_Id,
    kind: viewmodel.Ui_Focus_Command_Kind, numeric_value: f64,
    request: accessibility.Action_Request) -> accessibility.Action_Outcome {
    if !semantic_apply_external_action(state, target, kind, numeric_value) {
        return .Rejected
    }
    if kind == .Focus {
        return .Applied
    }
    if accessibility.action_request_valid(request) {
        state^.commands[state^.command_count - 1].accessibility = request
    }
    return .Accepted
}

// semantic_apply_external_text_action validates and copies one bounded text command.
semantic_apply_external_text_action :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    input: External_Text_Action_Input) -> bool {
    if state == nil ||
       len(input.payload) > viewmodel.UI_FOCUS_COMMAND_PAYLOAD_CAPACITY {
        return false
    }
    snapshot := semantic_snapshot(state)
    index := semantic_node_index(snapshot, input.target)
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    required: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable}
    if node.states & required != required {
        return false
    }
    if !semantic_external_text_range_valid(state, node, input) {
        return false
    }
    command: viewmodel.Ui_Focus_Command = {
        target = input.target,
        kind = input.kind,
        payload_length = u16(len(input.payload)),
        selection_anchor = input.anchor,
        selection_focus = input.focus,
    }
    if input.kind == .Insert_Text || input.kind == .Delete_Text ||
       input.kind == .Copy || input.kind == .Cut || input.kind == .Paste {
        return semantic_external_granular(state, node, command, input.payload)
    }
    if (input.kind == .Replace_Selected_Text || input.kind == .Replace_Text) &&
       .Replace_Selected_Text in node.actions {
        copy(command.payload[:len(input.payload)], transmute([]u8)input.payload)
        return semantic_append_command(state, command)
    }
    if input.kind == .Set_Text_Selection && .Set_Text_Selection in node.actions {
        return semantic_append_command(state, command)
    }
    return false
}

// semantic_external_text_range_valid checks Unicode ranges against committed owner text.
semantic_external_text_range_valid :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, node: viewmodel.Ui_Semantic_Node,
    input: External_Text_Action_Input) -> bool {
    if input.kind != .Set_Text_Selection && input.kind != .Insert_Text &&
       input.kind != .Delete_Text && input.kind != .Copy && input.kind != .Cut &&
       input.kind != .Paste {
        return true
    }
    snapshot := semantic_snapshot(state)
    text := semantic_node_text(snapshot, node.value_offset, node.value_length)
    _, first_valid := accessibility.control_text_offset(text, int(input.anchor))
    _, last_valid := accessibility.control_text_offset(text, int(input.focus))
    return first_valid && last_valid
}

// semantic_external_granular authorizes granular text work through editable capability.
semantic_external_granular :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, node: viewmodel.Ui_Semantic_Node,
    command: viewmodel.Ui_Focus_Command, payload: string) -> bool {
    if .Replace_Selected_Text not_in node.actions {
        return false
    }
    command := command
    copy(command.payload[:len(payload)], transmute([]u8)payload)
    return semantic_append_command(state, command)
}

// semantic_external_text_result preserves the exact token on admitted ordinary text work.
semantic_external_text_result :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, input: External_Text_Action_Input,
    request: accessibility.Action_Request) -> accessibility.Action_Outcome {
    if !semantic_apply_external_text_action(state, input) {
        return .Rejected
    }
    if accessibility.action_request_valid(request) {
        state^.commands[state^.command_count - 1].accessibility = request
    }
    return .Accepted
}

// semantic_command_consumed records owner execution for one exact command token.
semantic_command_consumed :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, token: accessibility.Action_Token) {
    if state == nil || !accessibility.action_token_valid(token) {
        return
    }
    for &command in state^.commands[:state^.command_count] {
        if command.accessibility.token == token {
            command.accessibility_applied = true
            command.accessibility_outcome = .Applied
            return
        }
    }
}

// semantic_command_rejected records an explicit owner failure for an exact token.
semantic_command_rejected :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, token: accessibility.Action_Token) {
    semantic_command_outcome(state, token, .Rejected)
}

// semantic_command_outcome records one exact terminal owner result without native data.
semantic_command_outcome :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, token: accessibility.Action_Token,
    outcome: accessibility.Action_Outcome) {
    if state == nil || !accessibility.action_token_valid(token) {
        return
    }
    for &command in state^.commands[:state^.command_count] {
        if command.accessibility.token == token {
            command.accessibility_applied = true
            command.accessibility_outcome = outcome
            return
        }
    }
}

// semantic_accessibility_commit returns the next ordinary command executed this frame.
semantic_accessibility_commit :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    destination: ^accessibility.Action_Receipt) -> bool {
    if state == nil || destination == nil {
        return false
    }
    for &command in state^.commands[:state^.command_count] {
        if !command.accessibility_applied ||
           !accessibility.action_request_valid(command.accessibility) {
            continue
        }
        destination^ = {
            token = command.accessibility.token,
            target = command.accessibility.target,
            outcome = command.accessibility_outcome if
                command.accessibility_outcome != .None else .Applied,
        }
        command.accessibility = {}
        return true
    }
    return false
}

// semantic_request_pointer_focus moves focus to one registered staging node.
semantic_request_pointer_focus :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    target: viewmodel.Ui_Node_Id) -> bool {
    snapshot := semantic_staging_snapshot(state)
    index := semantic_node_index(snapshot, target)
    if index < 0 || !semantic_node_is_focus_candidate(snapshot^.nodes[index]) {
        return false
    }
    node := snapshot^.nodes[index]
    state^.logical_focus = target
    state^.focus_origin = .Pointer
    state^.last_region = node.region
    state^.last_traversal_order = node.traversal_order
    return true
}

// semantic_clear_pointer_focus clears control focus for a broad pointer target.
semantic_clear_pointer_focus :: proc(state: ^viewmodel.Ui_Semantic_Focus_State) {
    if state == nil {
        return
    }
    state^.logical_focus = {}
    state^.focus_origin = .Pointer
    state^.last_region = .None
    state^.last_traversal_order = 0
}

// semantic_focus_for_press applies pointer focus for one exact capture owner.
semantic_focus_for_press :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    owner: ^viewmodel.Ui_Press_Owner_State,
    kind: viewmodel.Ui_Press_Owner_Kind,
    press_id: int,
    target: viewmodel.Ui_Node_Id) -> bool {
    if owner == nil || !owner^.active || owner^.kind != kind ||
        owner^.id != press_id {
        return false
    }
    return semantic_request_pointer_focus(state, target)
}

// semantic_activation_command maps discrete activation for ordinary controls.
semantic_activation_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    event: input.Input_Event) -> viewmodel.Ui_Focus_Command_Kind {
    if event.kind != .Press {
        return .None
    }
    if node.role == .Checkbox && event.key == .Space &&
        .Toggle in node.actions {
        return .Toggle
    }
    if (node.role == .Button || node.role == .Accordion_Header ||
        node.role == .Tab) &&
        (event.key == .Enter || event.key == .Space) &&
        .Activate in node.actions {
        return .Activate
    }
    return .None
}

// semantic_tree_command maps composite navigation to advertised tree actions.
semantic_tree_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    key: input.Input_Key) -> viewmodel.Ui_Focus_Command_Kind {
    if key == .F2 {
        return .Tree_Rename
    }
    if key == .Left && (.Collapse in node.actions || .Select in node.actions) {
        return .Tree_Parent
    }
    if key == .Right && (.Expand in node.actions || .Select in node.actions) {
        return .Tree_Child
    }
    if key == .Space &&
        (.Expand in node.actions || .Collapse in node.actions) {
        return .Toggle
    }
    return semantic_tree_position_command(node, key)
}

// semantic_tab_arrow_target_index resolves an adjacent focusable tab with wraparound.
semantic_tab_arrow_target_index :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    focused: viewmodel.Ui_Semantic_Node,
    backwards: bool) -> int {
    candidate := -1
    edge := -1
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if node.role != .Tab || node.region != focused.region ||
            .Focusable not_in node.states || .Visible not_in node.states {
            continue
        }
        if edge < 0 ||
            (backwards && node.traversal_order > snapshot^.nodes[edge].traversal_order) ||
            (!backwards && node.traversal_order < snapshot^.nodes[edge].traversal_order) {
            edge = index
        }
        if backwards && node.traversal_order < focused.traversal_order &&
            (candidate < 0 ||
                node.traversal_order > snapshot^.nodes[candidate].traversal_order) {
            candidate = index
        }
        if !backwards && node.traversal_order > focused.traversal_order &&
            (candidate < 0 ||
                node.traversal_order < snapshot^.nodes[candidate].traversal_order) {
            candidate = index
        }
    }
    if candidate >= 0 {
        return candidate
    }
    return edge
}

// semantic_route_tab_arrow_focus moves roving focus without activating a tab.
semantic_route_tab_arrow_focus :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    frame: input.Input_Frame,
    event_index: int,
    claims: ^input.Input_Event_Claim_State) -> bool {
    event := frame.events[event_index]
    focused_index := semantic_node_index(snapshot, state^.logical_focus)
    if event.kind != .Press || focused_index < 0 ||
        snapshot^.nodes[focused_index].role != .Tab ||
        (event.key != .Left && event.key != .Right) ||
        .Control in event.modifiers || .Alt in event.modifiers ||
        .Super in event.modifiers {
        return false
    }
    focused := snapshot^.nodes[focused_index]
    target_index := semantic_tab_arrow_target_index(snapshot, focused, event.key == .Left)
    if target_index < 0 || !input.input_event_claim(frame, event_index, claims) {
        return false
    }
    target := snapshot^.nodes[target_index]
    state^.logical_focus = target.id
    state^.focus_origin = .Keyboard
    state^.last_region = target.region
    state^.last_traversal_order = target.traversal_order
    return true
}

// semantic_slider_command maps repeatable adjustment keys to bounded owner commands.
semantic_slider_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    key: input.Input_Key) -> (viewmodel.Ui_Focus_Command_Kind, i32) {
    if (key == .Left || key == .Down) && .Decrement in node.actions {
        return .Decrement, 1
    }
    if (key == .Right || key == .Up) && .Increment in node.actions {
        return .Increment, 1
    }
    if key == .Home && .Set_To_Bound in node.actions {
        return .Set_Minimum, 0
    }
    if key == .End && .Set_To_Bound in node.actions {
        return .Set_Maximum, 0
    }
    if key == .Page_Down && .Decrement in node.actions {
        return .Page_Step, -1
    }
    if key == .Page_Up && .Increment in node.actions {
        return .Page_Step, 1
    }
    return .None, 0
}

// semantic_document_command maps page navigation to the document scroll owner.
semantic_document_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    key: input.Input_Key) -> (viewmodel.Ui_Focus_Command_Kind, i32) {
    if .Scroll not_in node.actions {
        return .None, 0
    }
    if key == .Page_Down {
        return .Scroll_Page, 1
    }
    if key == .Page_Up {
        return .Scroll_Page, -1
    }
    return .None, 0
}

// Map directional tree keys independently of position and selection commands.
semantic_tree_position_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    key: input.Input_Key) -> viewmodel.Ui_Focus_Command_Kind {
    if .Select not_in node.actions {
        return .None
    }
    #partial switch key {
    case .Up:
        return .Tree_Previous
    case .Down:
        return .Tree_Next
    case .Home:
        return .Tree_First
    case .End:
        return .Tree_Last
    case .Enter:
        return .Select
    }
    return .None
}

// Map an exact Alt+Up/Alt+Down chord only while the semantic Tree role owns focus.
semantic_tree_move_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    event: input.Input_Event) -> (viewmodel.Ui_Focus_Command_Kind, bool) {
    if event.modifiers != {.Alt} || (node.role != .Tree && node.role != .Tree_Item) {
        return .None, false
    }
    if event.key == .Up {
        return .Tree_Move_Up, true
    }
    if event.key == .Down {
        return .Tree_Move_Down, true
    }
    return .None, false
}

// Map the primary-key shortcut only on the selected Collections root.
semantic_library_new_collection_command :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    node: viewmodel.Ui_Semantic_Node,
    event: input.Input_Event) -> (viewmodel.Ui_Focus_Command_Kind, bool) {
    if event.kind != .Press || event.key != .N ||
        (node.role != .Tree && node.role != .Tree_Item) {
        return .None, false
    }
    descendant := node.id
    if node.role == .Tree {
        descendant = node.active_descendant
    }
    if snapshot == nil {
        return .None, false
    }
    descendant_index := semantic_node_index(snapshot, descendant)
    if descendant_index < 0 {
        return .None, false
    }
    descendant_node := snapshot^.nodes[descendant_index]
    if descendant_node.id.stable_id != viewmodel.TREE_COLLECTIONS_ROOT_ID ||
        .Selected not_in descendant_node.states {
        return .None, false
    }
    when ODIN_OS == .Darwin {
        if event.modifiers != {.Super} {
            return .None, false
        }
    } else {
        if event.modifiers != {.Control} {
            return .None, false
        }
    }
    return .Library_New_Collection, true
}

// semantic_command_for_event maps one focused role and key to an owner command.
semantic_role_command :: proc(
    node: viewmodel.Ui_Semantic_Node,
    event: input.Input_Event) -> (viewmodel.Ui_Focus_Command_Kind, i32) {
    #partial switch node.role {
    case .Button, .Accordion_Header, .Tab, .Menu_Item:
        return semantic_activation_command(node, event), 0
    case .Checkbox:
        return semantic_activation_command(node, event), 0
    case .Slider:
        return semantic_slider_command(node, event.key)
    case .Tree, .Tree_Item:
        return semantic_tree_command(node, event.key), 0
    case .Document, .Panel:
        return semantic_document_command(node, event.key)
    case:
    }
    return .None, 0
}

// semantic_command_for_event maps one focused role and key to an owner command.
semantic_command_for_event :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    node: viewmodel.Ui_Semantic_Node,
    event: input.Input_Event) -> (viewmodel.Ui_Focus_Command_Kind, i32) {
    if event.kind != .Press && event.kind != .Repeat {
        return .None, 0
    }
    library_create, is_library_create :=
        semantic_library_new_collection_command(snapshot, node, event)
    if is_library_create {
        return library_create, 0
    }
    move, moved := semantic_tree_move_command(node, event)
    if moved {
        return move, 0
    }
    if .Control in event.modifiers || .Alt in event.modifiers ||
        .Super in event.modifiers {
        return .None, 0
    }
    if node.id.domain == .Library_Action && event.kind == .Press &&
        event.key == .Escape {
        return .Dismiss, 0
    }
    return semantic_role_command(node, event)
}

// semantic_route_traversal applies one admitted directional traversal event.
semantic_route_traversal :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    frame: input.Input_Frame, event_index: int,
    terminal_owns_keyboard: bool,
    claims: ^input.Input_Event_Claim_State) -> bool {
    snapshot := semantic_snapshot(state)
    event := frame.events[event_index]
    focused_index := semantic_node_index(snapshot, state^.logical_focus)
    terminal_focused := focused_index >= 0 &&
        snapshot^.nodes[focused_index].role == .Terminal
    terminal_focused = terminal_focused ||
        focused_index < 0 && terminal_owns_keyboard
    if event.kind != .Press || event.key != .Tab || .Alt in event.modifiers ||
        .Super in event.modifiers ||
        terminal_focused != (.Control in event.modifiers) {
        return false
    }
    next := semantic_next_tab_stop(snapshot, state^.logical_focus,
        .Shift in event.modifiers)
    if next < 0 || !input.input_event_claim(frame, event_index, claims) {
        return false
    }
    node := snapshot^.nodes[next]
    state^.logical_focus = node.id
    state^.focus_origin = .Keyboard
    state^.last_region = node.region
    state^.last_traversal_order = node.traversal_order
    return semantic_append_command(state, {
        target = node.id,
        kind = .Focus,
        event_index = u16(event_index),
    })
}

// semantic_route_focused_command routes one non-traversal event to current focus.
semantic_route_focused_command :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    frame: input.Input_Frame, event_index: int,
    claims: ^input.Input_Event_Claim_State) {
    focused_index := semantic_node_index(snapshot, state^.logical_focus)
    if focused_index < 0 {
        return
    }
    if semantic_route_tab_arrow_focus(
        state, snapshot, frame, event_index, claims) {
        return
    }
    node := snapshot^.nodes[focused_index]
    kind, amount := semantic_command_for_event(snapshot, node, frame.events[event_index])
    if kind == .None || !input.input_event_claim(frame, event_index, claims) {
        return
    }
    if node.role == .Tree || node.role == .Tree_Item {
        state^.focus_origin = .Keyboard
    }
    _ = semantic_append_command(state, {
        target = state^.logical_focus,
        kind = kind,
        amount = amount,
        event_index = u16(event_index),
    })
}

// semantic_route_keyboard claims traversal and emits bounded role commands in order.
semantic_route_keyboard :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    frame: input.Input_Frame,
    terminal_owns_keyboard: bool = false,
    composing: bool = false) -> input.Input_Event_Claim_State {
    claims: input.Input_Event_Claim_State
    if state == nil {
        return claims
    }
    state^.window_focused = frame.window_focused
    state^.command_count = 0
    snapshot := semantic_snapshot(state)
    composition_active := composing
    for _, event_index in frame.events {
        if input.input_event_composition_owns_key(
            frame.events[event_index], &composition_active) {
            _ = input.input_event_claim(frame, event_index, &claims)
            continue
        }
        if semantic_route_traversal(state, frame, event_index,
            terminal_owns_keyboard, &claims) {
            continue
        }
        if terminal_owns_keyboard {
            continue
        }
        semantic_route_focused_command(
            state, snapshot, frame, event_index, &claims)
    }
    return claims
}

// semantic_focus_moved reports whether this frame produced a focus command.
semantic_focus_moved :: proc(state: ^viewmodel.Ui_Semantic_Focus_State) -> bool {
    return state != nil && state^.command_count > 0 &&
        state^.commands[0].kind == .Focus
}

// semantic_legacy_focus maps semantic ownership into transitional surface routing.
semantic_legacy_focus :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State) ->
    (viewmodel.Ui_Focus_Target, bool) {
    snapshot := semantic_snapshot(state)
    index := semantic_node_index(snapshot, state^.logical_focus)
    if index < 0 {
        return {}, false
    }
    node := snapshot^.nodes[index]
    if node.id.domain == .Context_Menu {
        return {}, true
    }
    if node.role == .Terminal || node.id.domain == .Terminal {
        return {
            kind = .Terminal,
        }, true
    }
    if node.role == .Input {
        return {
            kind = .Input_Box,
            id = int(node.id.local_id),
        }, true
    }
    if node.role == .Document || node.id.domain == .Presentation {
        return {
            kind = .Presentation,
        }, true
    }
    if node.id.domain == .Builder {
        return {
            kind = .Builder,
        }, true
    }
    if node.id.domain == .Animation_Control {
        return {}, true
    }
    return {
        kind = .Accordion,
    }, true
}

// semantic_hover_control_matches_target matches one direct control focus surface.
semantic_hover_control_matches_target :: proc(
    node: viewmodel.Ui_Semantic_Node,
    target: viewmodel.Ui_Interaction_Target) -> bool {
    #partial switch target.focus.kind {
    case .None:
        return node.id.domain == .Animation_Control &&
            node.id.local_id == u64(target.id)
    case .Accordion:
        return node.region == .Accordion_Headers
    case .Builder:
        return node.id.domain == .Builder
    case .Input_Box:
        return node.role == .Input
    }
    return false
}

// Check whether one semantic node belongs to the routed top-level hover surface.
semantic_hover_node_matches_target :: proc(
    node: viewmodel.Ui_Semantic_Node,
    target: viewmodel.Ui_Interaction_Target) -> bool {
    #partial switch target.kind {
    case .Splitter:
        return node.id.domain == .Application &&
            node.id.local_id == u64(target.id)
    case .Control:
        return semantic_hover_control_matches_target(node, target)
    case .Panel_Content:
        #partial switch target.focus.kind {
        case .Accordion:
            return node.region == .Accordion_Headers ||
                node.region == .Accordion_Content
        case .Presentation:
            return node.id.domain == .Presentation
        case .Terminal:
            return node.id.domain == .Terminal || node.role == .Terminal
        case .Builder:
            return node.id.domain == .Builder
        }
    }
    return false
}

// Find the topmost visible, clipped focus target in the routed hover surface.
semantic_hover_focus_candidate :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    hover: Semantic_Hover_Focus_Input) -> int {
    for offset in 0..<snapshot^.node_count {
        index := snapshot^.node_count - offset - 1
        node := snapshot^.nodes[index]
        if .Visible not_in node.states || .Focusable not_in node.states ||
            !semantic_hover_node_matches_target(node, hover.pointer_target) ||
            !geometry.rectangle_contains(node.bounds, hover.position) ||
            !geometry.rectangle_contains(node.clip_bounds, hover.position) {
            continue
        }
        return index
    }
    return -1
}

// Apply pointer-origin focus only after the staging tree has passed validation.
semantic_apply_hover_focus :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    hover: Semantic_Hover_Focus_Input) {
    if !hover.enabled || !hover.window_focused || !hover.pointer_moved ||
        hover.pointer_captured || hover.modal_routing {
        return
    }
    index := semantic_hover_focus_candidate(snapshot, hover)
    if index < 0 || !semantic_node_is_focus_candidate(snapshot^.nodes[index]) {
        return
    }
    node := snapshot^.nodes[index]
    state^.logical_focus = node.id
    state^.focus_origin = .Pointer
    state^.last_region = node.region
    state^.last_traversal_order = node.traversal_order
}

// semantic_nearest_candidate finds the next, then prior, candidate in one local order.
semantic_nearest_candidate :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    reference: viewmodel.Ui_Semantic_Node,
    require_same_parent: bool) -> int {
    next_index, prior_index := -1, -1
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if !semantic_node_is_focus_candidate(node) {
            continue
        }
        if !require_same_parent && !semantic_node_is_tab_stop(node) {
            continue
        }
        if node.region != reference.region ||
            (require_same_parent && node.parent != reference.parent) {
            continue
        }
        if node.traversal_order > reference.traversal_order &&
             (next_index < 0 || node.traversal_order <
                snapshot^.nodes[next_index].traversal_order) {
            next_index = index
        }
        if node.traversal_order < reference.traversal_order &&
             (prior_index < 0 || node.traversal_order >
                snapshot^.nodes[prior_index].traversal_order) {
            prior_index = index
        }
    }
    if next_index >= 0 {
        return next_index
    }
    return prior_index
}

// semantic_first_candidate finds the earliest candidate in global region order.
semantic_first_candidate :: proc(snapshot: ^viewmodel.Ui_Semantic_Snapshot) -> int {
    result := -1
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if !semantic_node_is_tab_stop(node) {
            continue
        }
        if result < 0 || node.region < snapshot^.nodes[result].region ||
            (node.region == snapshot^.nodes[result].region &&
             node.traversal_order < snapshot^.nodes[result].traversal_order) {
            result = index
        }
    }
    return result
}

// semantic_generation_replacement finds the same qualified identity after renewal.
semantic_generation_replacement :: proc(
    snapshot: ^viewmodel.Ui_Semantic_Snapshot,
    id: viewmodel.Ui_Node_Id) -> int {
    for node, index in snapshot^.nodes[:snapshot^.node_count] {
        if node.id.domain == id.domain && node.id.local_id == id.local_id &&
            node.id.stable_id == id.stable_id &&
            semantic_node_is_focus_candidate(node) {
                return index
            }
    }
    return -1
}

// semantic_find_repair_candidate chooses deterministic focus after identity retirement.
semantic_find_repair_candidate :: proc(
    current, previous: ^viewmodel.Ui_Semantic_Snapshot,
    focused: viewmodel.Ui_Node_Id) -> int {
    previous_index := semantic_node_index(previous, focused)
    if previous_index < 0 {
        return semantic_first_candidate(current)
    }
    replacement := semantic_generation_replacement(current, focused)
    if replacement >= 0 {
        return replacement
    }
    previous_node := previous^.nodes[previous_index]
    empty_id: viewmodel.Ui_Node_Id = {}
    if previous_node.parent != empty_id {
        sibling := semantic_nearest_candidate(current, previous_node, true)
        if sibling >= 0 {
            return sibling
        }
        parent := semantic_node_index(current, previous_node.parent)
        if parent >= 0 && semantic_node_is_focus_candidate(
            current^.nodes[parent]) {
            return parent
        }
    }
    nearby := semantic_nearest_candidate(current, previous_node, false)
    if nearby >= 0 {
        return nearby
    }
    return semantic_first_candidate(current)
}

// semantic_reconcile_focus preserves valid focus or repairs it against current nodes.
semantic_reconcile_focus :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    current, previous: ^viewmodel.Ui_Semantic_Snapshot) {
    empty_id: viewmodel.Ui_Node_Id = {}
    if state^.logical_focus == empty_id {
        return
    }
    focused_index := semantic_node_index(current, state^.logical_focus)
    if focused_index >= 0 && semantic_node_is_focus_candidate(
        current^.nodes[focused_index]) {
        return
    }
    replacement := semantic_find_repair_candidate(current, previous,
        state^.logical_focus)
    if replacement < 0 {
        state^.logical_focus = {}
        state^.last_region = .None
        state^.last_traversal_order = 0
        return
    }
    node := current^.nodes[replacement]
    state^.logical_focus = node.id
    state^.last_region = node.region
    state^.last_traversal_order = node.traversal_order
}

// semantic_refresh_focus_visible marks only effective keyboard-origin focus.
semantic_refresh_focus_visible :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    snapshot: ^viewmodel.Ui_Semantic_Snapshot) {
    for &node in snapshot^.nodes[:snapshot^.node_count] {
        node.states -= {.Focus_Visible}
    }
    if !state^.window_focused || state^.focus_origin != .Keyboard {
        return
    }
    index := semantic_node_index(snapshot, state^.logical_focus)
    if index >= 0 {
        snapshot^.nodes[index].states += {.Focus_Visible}
    }
}

// semantic_publish validates, reconciles, and atomically commits the staging snapshot.
semantic_publish :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State,
    hover: Semantic_Hover_Focus_Input = {}) -> viewmodel.Ui_Semantic_Status {
    staging := semantic_staging_snapshot(state)
    if staging == nil {
        return .Not_Staging
    }
    if state^.staging_rejected {
        state^.staging_active = false
        return state^.diagnostics.last_rejection
    }
    status, offending_id := semantic_validate_snapshot(staging)
    if status != .Ok {
        _ = semantic_reject(state, status, offending_id)
        state^.staging_active = false
        return status
    }
    semantic_apply_hover_focus(state, staging, hover)
    previous := semantic_snapshot(state)
    semantic_reconcile_focus(state, staging, previous)
    semantic_refresh_focus_visible(state, staging)
    staging^.generation = previous^.generation
    if !semantic_snapshots_equal(staging, previous) {
        staging^.generation += 1
    }
    state^.committed_index = state^.staging_index
    state^.staging_active = false
    state^.diagnostics.node_high_water = max(
        state^.diagnostics.node_high_water, staging^.node_count)
    state^.diagnostics.text_high_water = max(
        state^.diagnostics.text_high_water, staging^.text_count)
    state^.diagnostics.last_rejection = .Ok
    state^.diagnostics.offending_id = {}
    return .Ok
}

// Compare populated content only; retained capacities and lookup work are not output.
semantic_snapshots_equal :: proc(
    first, second: ^viewmodel.Ui_Semantic_Snapshot) -> bool {
    if first^.node_count != second^.node_count ||
        first^.text_count != second^.text_count {
        return false
    }
    for node, index in first^.nodes[:first^.node_count] {
        if node != second^.nodes[index] {
            return false
        }
    }
    for value, index in first^.text[:first^.text_count] {
        if value != second^.text[index] {
            return false
        }
    }
    return true
}
