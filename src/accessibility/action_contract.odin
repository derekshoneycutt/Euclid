package accessibility

import "core:unicode/utf8"

ACTION_TEXT_CAPACITY :: 256
ACTION_RELATION_CAPACITY :: 4

// Action_Kind is provider-independent; it includes operations not yet exposed by
// every provider, without implying that a projected control supports them.
Action_Kind :: enum u8 {
    None,
    Focus,
    Activate,
    Toggle,
    Increment,
    Decrement,
    Set_To_Bound,
    Set_Value,
    Replace_Selected_Text,
    Replace_Text,
    Set_Text_Selection,
    Insert_Text,
    Delete_Text,
    Copy,
    Cut,
    Paste,
    Select,
    Expand,
    Collapse,
    Scroll,
    Scroll_Into_View,
    Set_Scroll_Value,
    Show_Context_Menu,
}

// Action_Token qualifies a request within one native session; IDs never wrap.
Action_Token :: struct {
    session_generation: u64,
    value: u64,
}

// Action_Target qualifies one native ID against the publication that exposed it.
Action_Target :: struct {
    native_id: u64,
    publication_generation: u64,
}

// Action_Completion identifies whether the native method promises admission or commit.
Action_Completion :: enum u8 {
    None,
    Admission,
    Commit,
}

// Action_Request carries only value facts; deadlines use monotonic nanoseconds.
Action_Request :: struct {
    token: Action_Token,
    target: Action_Target,
    kind: Action_Kind,
    completion: Action_Completion,
    deadline_ns: u64,
}

// Action_Outcome distinguishes admission from commit and explicit terminal failures.
Action_Outcome :: enum u8 {
    None,
    Accepted,
    Applied,
    Rejected,
    Stale,
    Expired,
    Full,
    Closing,
}

// Action_Receipt identifies exactly one owner outcome without native pointers.
Action_Receipt :: struct {
    token: Action_Token,
    target: Action_Target,
    outcome: Action_Outcome,
}

// Action_Request_Status separates invalid input, supersession, and deadline expiry.
Action_Request_Status :: enum u8 {
    Valid,
    Invalid,
    Stale,
    Expired,
}

// Event_Kind identifies owner-intended facts, not individual redraws.
Event_Kind :: enum u8 {
    None,
    Hierarchy,
    Name,
    State,
    Text,
    Selection,
    Focus,
    Caret,
    Live_Status,
    Bounds,
}

// Event_Change identifies what happened to the target or to a related hierarchy node.
Event_Change :: enum u8 {
    None,
    Added,
    Removed,
    Changed,
}

// Event_Intent is copied owner data; a hierarchy event qualifies its related node.
Event_Intent :: struct {
    kind: Event_Kind,
    change: Event_Change,
    target: Action_Target,
    related_native_id: u64,
    text_offset: int,
    text_length: int,
    live: Live_Kind,
    live_text: Action_Text,
}

// Action_Text owns bounded copied UTF-8; the zero value represents empty text.
Action_Text :: struct {
    bytes: [ACTION_TEXT_CAPACITY]u8,
    length: int,
}

// Live_Kind describes optional native live-region policy independently of focus.
Live_Kind :: enum u8 {
    None,
    Off,
    Polite,
    Assertive,
}

// Action_Menu_Metadata separates shortcut text from the localized menu-item label.
Action_Menu_Metadata :: struct {
    shortcut: Action_Text,
    position_in_set: u32,
    set_size: u32,
    has_popup: bool,
}

// Relation_Kind names typed semantic relations; no provider import is needed.
Relation_Kind :: enum u8 {
    None,
    Controller_For,
    Controlled_By,
    Active_Descendant,
    Described_By,
    Details,
    Details_For,
}

// Action_Relation qualifies a typed relation to one other native publication node.
Action_Relation :: struct {
    kind: Relation_Kind,
    target_native_id: u64,
}

// Action_Facts owns bounded portable metadata independently of native translation.
Action_Facts :: struct {
    description: Action_Text,
    help: Action_Text,
    read_only: bool,
    modal: bool,
    live: Live_Kind,
    live_progress: bool,
    menu: Action_Menu_Metadata,
    relations: [ACTION_RELATION_CAPACITY]Action_Relation,
    relation_count: int,
}

// Accesskit_Action mirrors the pinned C ABI wire values without importing the binding.
Accesskit_Action :: enum u16 {
    Click = 0,
    Focus = 1,
    Blur = 2,
    Collapse = 3,
    Expand = 4,
    Decrement = 6,
    Increment = 7,
    Replace_Selected_Text = 10,
    Scroll_Down = 11,
    Scroll_Left = 12,
    Scroll_Right = 13,
    Scroll_Up = 14,
    Scroll_Into_View = 15,
    Set_Scroll_Offset = 17,
    Set_Text_Selection = 18,
    Set_Value = 20,
    Show_Context_Menu = 21,
}

// Accesskit_Value_Kind preserves the C ABI's overloaded numeric versus text Set_Value.
Accesskit_Value_Kind :: enum u8 {
    None,
    Numeric,
    Text,
    Selection,
}

// Accesskit_Action_Mapping resolves an action; Click is resolved against node facts.
Accesskit_Action_Mapping :: struct {
    kind: Action_Kind,
    required: Publication_Action,
    numeric_value: f64,
    click: bool,
    supported: bool,
}

// action_token_valid rejects unqualified tokens and reserved zero identities.
action_token_valid :: proc(token: Action_Token) -> bool {
    return token.session_generation != 0 && token.value != 0
}

// action_target_valid rejects unqualified native targets and publication generations.
action_target_valid :: proc(target: Action_Target) -> bool {
    return target.native_id != 0 && target.publication_generation != 0
}

// action_kind_valid checks even unknown cast values without a native dependency.
action_kind_valid :: proc(kind: Action_Kind) -> bool {
    return kind > .None && kind <= .Show_Context_Menu
}

// action_request_valid requires a qualified token, target, kind, completion and deadline.
action_request_valid :: proc(request: Action_Request) -> bool {
    return action_token_valid(request.token) && action_target_valid(request.target) &&
        action_kind_valid(request.kind) &&
        (request.completion == .Admission || request.completion == .Commit) &&
        request.deadline_ns != 0
}

// action_request_status checks qualification, supersession and the inclusive deadline.
action_request_status :: proc(
    request: Action_Request,
    current: Action_Target, now_ns: u64) -> Action_Request_Status {
    if !action_request_valid(request) || !action_target_valid(current) {
        return .Invalid
    }
    if request.target != current {
        return .Stale
    }
    if now_ns >= request.deadline_ns {
        return .Expired
    }
    return .Valid
}

// action_receipt_matches requires every token and target qualification to agree.
action_receipt_matches :: proc(
    request: Action_Request, receipt: Action_Receipt) -> bool {
    return action_request_valid(request) && receipt.token == request.token &&
        receipt.target == request.target && receipt.outcome > .None &&
        receipt.outcome <= .Closing
}

// action_outcome_terminal treats Accepted as final only when admission is promised.
action_outcome_terminal :: proc(
    outcome: Action_Outcome, completion: Action_Completion) -> bool {
    switch outcome {
    case .None:
        return false
    case .Accepted:
        return completion == .Admission
    case .Applied:
        return completion == .Admission || completion == .Commit
    case .Rejected, .Stale, .Expired, .Full, .Closing:
        return completion == .Admission || completion == .Commit
    case:
        return false
    }
}

// event_kind_valid rejects unknown event kinds while allowing future explicit extension.
event_kind_valid :: proc(kind: Event_Kind) -> bool {
    return kind > .None && kind <= .Bounds
}

// event_intent_valid requires a changed target and a hierarchy-related node when present.
event_intent_valid :: proc(event: Event_Intent) -> bool {
    if !event_kind_valid(event.kind) || !action_target_valid(event.target) ||
       (event.change != .Added && event.change != .Removed && event.change != .Changed) {
        return false
    }
    if event.kind == .Live_Status {
        text := event.live_text
        return event.related_native_id == 0 &&
            (event.live == .Polite || event.live == .Assertive) &&
            event.live_text.length > 0 &&
            event.live_text.length <= len(event.live_text.bytes) &&
            utf8.valid_string(action_text_value(&text))
    }
    if event.kind == .Hierarchy {
        return event.related_native_id != 0 &&
            event.related_native_id != event.target.native_id
    }
    return event.related_native_id == 0
}

// event_intent_priority orders hierarchy, name/state, then selection/focus/caret.
event_intent_priority :: proc(kind: Event_Kind) -> (int, bool) {
    switch kind {
    case .Hierarchy:
        return 0, true
    case .Name:
        return 1, true
    case .State:
        return 2, true
    case .Text:
        return 3, true
    case .Selection:
        return 4, true
    case .Focus:
        return 5, true
    case .Caret:
        return 6, true
    case .Live_Status:
        return 7, true
    case .Bounds:
        return 8, true
    case .None:
        return 0, false
    }
    return 0, false
}

// action_text_set copies bounded UTF-8 atomically and clears old backing on success.
action_text_set :: proc(destination: ^Action_Text, value: string) -> bool {
    if destination == nil || len(value) > len(destination^.bytes) ||
       !utf8.valid_string(value) {
        return false
    }
    copied: Action_Text
    copy(copied.bytes[:], transmute([]u8)value)
    copied.length = len(value)
    destination^ = copied
    return true
}

// action_text_value returns borrowed UTF-8; a nil destination denotes empty text.
action_text_value :: proc(value: ^Action_Text) -> string {
    if value == nil || value^.length < 0 || value^.length > len(value^.bytes) {
        return ""
    }
    return string(value^.bytes[:value^.length])
}

// action_text_valid rejects invalid ranges and UTF-8 in copied or staged facts.
action_text_valid :: proc(value: Action_Text) -> bool {
    copied := value
    return value.length >= 0 && value.length <= len(value.bytes) &&
        utf8.valid_string(action_text_value(&copied))
}

// action_relation_valid requires a real target and a known typed relation.
action_relation_valid :: proc(relation: Action_Relation) -> bool {
    return relation.kind > .None && relation.kind <= .Details_For &&
        relation.target_native_id != 0
}

// action_facts_valid validates fixed facts and rejects duplicate typed relations.
action_facts_valid :: proc(facts: Action_Facts) -> bool {
    if !action_text_valid(facts.description) || !action_text_valid(facts.help) ||
       !action_text_valid(facts.menu.shortcut) ||
       (facts.live != .None && facts.live != .Off &&
        facts.live != .Polite && facts.live != .Assertive) ||
       facts.relation_count < 0 || facts.relation_count > len(facts.relations) {
        return false
    }
    if facts.menu.position_in_set > facts.menu.set_size {
        return false
    }
    for index in 0..<facts.relation_count {
        relation := facts.relations[index]
        if !action_relation_valid(relation) {
            return false
        }
        for prior_index in 0..<index {
            if facts.relations[prior_index] == relation {
                return false
            }
        }
    }
    return true
}

// accesskit_action_mapping preserves pinned native behavior without an FFI dependency.
accesskit_action_mapping :: proc(
    action: u16, value_kind: Accesskit_Value_Kind = .None) -> Accesskit_Action_Mapping {
    switch Accesskit_Action(action) {
    case .Click:
        return {
            click = true,
            supported = true,
        }
    case .Focus:
        return {
            kind = .Focus,
            required = .Focus,
            supported = true,
        }
    case .Increment:
        return {
            kind = .Increment,
            required = .Increment,
            supported = true,
        }
    case .Decrement:
        return {
            kind = .Decrement,
            required = .Decrement,
            supported = true,
        }
    case .Expand:
        return {
            kind = .Expand,
            required = .Expand,
            supported = true,
        }
    case .Collapse:
        return {
            kind = .Collapse,
            required = .Collapse,
            supported = true,
        }
    case .Scroll_Up:
        return {
            kind = .Scroll,
            required = .Scroll,
            numeric_value = -1,
            supported = true,
        }
    case .Scroll_Down:
        return {
            kind = .Scroll,
            required = .Scroll,
            numeric_value = 1,
            supported = true,
        }
    case .Show_Context_Menu:
        return {
            kind = .Show_Context_Menu,
            required = .Show_Context_Menu,
            supported = true,
        }
    case .Set_Value:
        return accesskit_set_value_mapping(value_kind)
    case .Replace_Selected_Text:
        return {
            kind = .Replace_Selected_Text,
            required = .Replace_Selected_Text,
            supported = true,
        }
    case .Set_Text_Selection:
        return {
            kind = .Set_Text_Selection,
            required = .Set_Text_Selection,
            supported = true,
        }
    case .Blur, .Scroll_Left, .Scroll_Right, .Scroll_Into_View, .Set_Scroll_Offset:
        return {}
    }
    return {}
}

// accesskit_set_value_mapping preserves the legacy text/numeric overload.
accesskit_set_value_mapping :: proc(
    value_kind: Accesskit_Value_Kind) -> Accesskit_Action_Mapping {
    if value_kind == .Text {
        return {
            kind = .Replace_Text,
            required = .Replace_Selected_Text,
            supported = true,
        }
    }
    if value_kind == .None || value_kind == .Numeric {
        return {
            kind = .Set_Value,
            required = .Set_Value,
            supported = true,
        }
    }
    return {}
}

// accesskit_action_payload_valid distinguishes supported action IDs from valid payloads.
accesskit_action_payload_valid :: proc(
    action: u16, value_kind: Accesskit_Value_Kind) -> bool {
    switch Accesskit_Action(action) {
    case .Replace_Selected_Text:
        return value_kind == .Text
    case .Set_Text_Selection:
        return value_kind == .Selection
    case .Set_Value:
        return value_kind == .Numeric || value_kind == .Text
    case .Click, .Focus, .Increment, .Decrement, .Expand, .Collapse,
         .Scroll_Up, .Scroll_Down, .Show_Context_Menu:
        return value_kind == .None
    case .Blur, .Scroll_Left, .Scroll_Right, .Scroll_Into_View, .Set_Scroll_Offset:
        return false
    }
    return false
}

// accesskit_action_admitted mirrors the existing callback gate, separately from mapping.
accesskit_action_admitted :: proc(action: u16) -> bool {
    switch Accesskit_Action(action) {
    case .Click, .Focus, .Increment, .Decrement, .Set_Value,
         .Replace_Selected_Text, .Set_Text_Selection, .Expand, .Collapse,
         .Scroll_Up, .Scroll_Down:
        return true
    case .Blur, .Scroll_Left, .Scroll_Right, .Scroll_Into_View, .Set_Scroll_Offset,
         .Show_Context_Menu:
        return false
    }
    return false
}

// accesskit_click_action preserves branch Toggle, then Select/Toggle/Activate priority.
accesskit_click_action :: proc(
    role: Publication_Role, actions: Publication_Action_Set) -> (Action_Kind, bool) {
    if role == .Tree_Item && .Toggle in actions {
        return .Toggle, true
    }
    if .Select in actions {
        return .Select, true
    }
    if .Toggle in actions {
        return .Toggle, true
    }
    if .Activate in actions {
        return .Activate, true
    }
    return .None, false
}
