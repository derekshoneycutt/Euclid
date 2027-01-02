package accessibility

import "core:testing"

// action_contract_fixture returns a qualified request for one observed publication.
action_contract_fixture :: proc() -> Action_Request {
    return {
        token = {
            session_generation = 3,
            value = 42,
        },
        target = {
            native_id = 9,
            publication_generation = 7,
        },
        kind = .Activate,
        completion = .Commit,
        deadline_ns = 100,
    }
}

// Verify tokens and target generations cannot acknowledge replacement requests.
@(test)
action_contract_qualifies_tokens_targets_and_deadlines :: proc(t: ^testing.T) {
    request := action_contract_fixture()
    testing.expect(t, action_request_valid(request))
    testing.expect_value(t, action_request_status(request, request.target, 99),
        Action_Request_Status.Valid)
    testing.expect_value(t, action_request_status(request, request.target, 100),
        Action_Request_Status.Expired)
    changed := request.target
    changed.publication_generation += 1
    testing.expect_value(t, action_request_status(request, changed, 99),
        Action_Request_Status.Stale)
    changed = request.target
    changed.native_id += 1
    testing.expect_value(t, action_request_status(request, changed, 99),
        Action_Request_Status.Stale)
    testing.expect_value(t, action_request_status(request, {}, 99),
        Action_Request_Status.Invalid)
    receipt: Action_Receipt = {
        token = request.token,
        target = request.target,
        outcome = .Applied,
    }
    testing.expect(t, action_receipt_matches(request, receipt))
    receipt.token.value += 1
    testing.expect(t, !action_receipt_matches(request, receipt))
    receipt.token = request.token
    receipt.token.session_generation += 1
    testing.expect(t, !action_receipt_matches(request, receipt))
    receipt.token = request.token
    receipt.target.publication_generation += 1
    testing.expect(t, !action_receipt_matches(request, receipt))
    receipt.target = request.target
    receipt.target.native_id += 1
    testing.expect(t, !action_receipt_matches(request, receipt))
    receipt.target = request.target
    receipt.outcome = .None
    testing.expect(t, !action_receipt_matches(request, receipt))
    receipt.outcome = Action_Outcome(255)
    testing.expect(t, !action_receipt_matches(request, receipt))
}

// Verify invalid requests and unknown action/outcome values never become valid.
@(test)
action_contract_rejects_invalid_inputs :: proc(t: ^testing.T) {
    request := action_contract_fixture()
    request.token.value = 0
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.token.session_generation = 0
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.target.native_id = 0
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.target.publication_generation = 0
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.deadline_ns = 0
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.kind = .None
    testing.expect(t, !action_request_valid(request))
    request.kind = Action_Kind(255)
    testing.expect(t, !action_request_valid(request))
    request = action_contract_fixture()
    request.completion = .None
    testing.expect(t, !action_request_valid(request))
    request.completion = Action_Completion(255)
    testing.expect(t, !action_request_valid(request))
    testing.expect(t, !action_outcome_terminal(.None, .Commit))
    testing.expect(t, !action_outcome_terminal(Action_Outcome(255), .Commit))
    testing.expect(t, !action_outcome_terminal(.Closing, .None))
}

// Verify acceptance is final only when the native method promises admission.
@(test)
action_contract_distinguishes_admission_from_commit :: proc(t: ^testing.T) {
    testing.expect(t, action_outcome_terminal(.Accepted, .Admission))
    testing.expect(t, !action_outcome_terminal(.Accepted, .Commit))
    testing.expect(t, action_outcome_terminal(.Applied, .Admission))
    testing.expect(t, action_outcome_terminal(.Applied, .Commit))
    failures := [?]Action_Outcome{.Rejected, .Stale, .Expired, .Full, .Closing}
    for outcome in failures {
        testing.expect(t, action_outcome_terminal(outcome, .Admission))
        testing.expect(t, action_outcome_terminal(outcome, .Commit))
    }
}

// Verify event facts and owner-intended ordering do not infer redraw events.
@(test)
action_contract_orders_valid_event_intents :: proc(t: ^testing.T) {
    target := action_contract_fixture().target
    hierarchy: Event_Intent = {
        kind = .Hierarchy,
        change = .Added,
        target = target,
        related_native_id = 10,
    }
    testing.expect(t, event_intent_valid(hierarchy))
    hierarchy.change = .Removed
    testing.expect(t, event_intent_valid(hierarchy))
    hierarchy.change = .Changed
    testing.expect(t, event_intent_valid(hierarchy))
    hierarchy.related_native_id = target.native_id
    testing.expect(t, !event_intent_valid(hierarchy))
    hierarchy.related_native_id = 0
    testing.expect(t, !event_intent_valid(hierarchy))
    kinds := [?]Event_Kind{
        .Hierarchy, .Name, .State, .Text, .Selection, .Focus, .Caret,
        .Live_Status, .Bounds,
    }
    previous := -1
    for kind in kinds {
        priority, valid := event_intent_priority(kind)
        testing.expect(t, valid)
        testing.expect(t, priority > previous)
        previous = priority
        event: Event_Intent = {
            kind = kind,
            change = .Changed,
            target = target,
        }
        if kind == .Hierarchy {
            event.related_native_id = 10
        }
        if kind == .Live_Status {
            event.live = .Polite
            testing.expect(t, action_text_set(&event.live_text, "Saved"))
        }
        testing.expect(t, event_intent_valid(event))
    }
    _, unknown := event_intent_priority(Event_Kind(255))
    testing.expect(t, !unknown)
    testing.expect(t, !event_intent_valid({}))
    testing.expect(t, !event_intent_valid({
        kind = .Name,
        change = .Changed,
        target = target,
        related_native_id = 10,
    }))
}

// Verify copied metadata bounds, UTF-8 and relation qualification.
@(test)
action_contract_bounds_metadata_and_typed_relations :: proc(t: ^testing.T) {
    facts: Action_Facts = {
        read_only = true,
        modal = true,
        live = .Polite,
        menu = {
            position_in_set = 1,
            set_size = 3,
            has_popup = true,
        },
        relation_count = 2,
    }
    testing.expect(t, action_text_set(&facts.description, "Description"))
    testing.expect(t, action_text_set(&facts.help, "H\xc3\xa9"))
    testing.expect(t, action_text_set(&facts.menu.shortcut, "Ctrl+F"))
    facts.relations[0] = {
        kind = .Controller_For,
        target_native_id = 11,
    }
    facts.relations[1] = {
        kind = .Described_By,
        target_native_id = 12,
    }
    testing.expect(t, action_facts_valid(facts))
    testing.expect_value(t, action_text_value(&facts.help), "H\xc3\xa9")
    testing.expect_value(t, action_text_value(&facts.menu.shortcut), "Ctrl+F")
    testing.expect(t, action_relation_valid({
        kind = .Controlled_By,
        target_native_id = 9,
    }))
    testing.expect(t, action_relation_valid({
        kind = .Active_Descendant,
        target_native_id = 9,
    }))
    testing.expect(t, action_relation_valid({
        kind = .Details_For,
        target_native_id = 9,
    }))
    facts.relations[1] = facts.relations[0]
    testing.expect(t, !action_facts_valid(facts))
    facts.relations[1] = {
        kind = .None,
        target_native_id = 12,
    }
    testing.expect(t, !action_facts_valid(facts))
    facts.relations[1] = {
        kind = Relation_Kind(255),
        target_native_id = 12,
    }
    testing.expect(t, !action_facts_valid(facts))
    facts.relations[1] = {
        kind = .Details,
        target_native_id = 0,
    }
    testing.expect(t, !action_facts_valid(facts))
    facts.relation_count = ACTION_RELATION_CAPACITY + 1
    testing.expect(t, !action_facts_valid(facts))
}

// Verify invalid copies preserve prior text and never borrow caller backing.
@(test)
action_contract_rejects_text_overflow_and_invalid_utf8 :: proc(t: ^testing.T) {
    value: Action_Text
    source: [ACTION_TEXT_CAPACITY]u8
    for &byte in source {
        byte = 'x'
    }
    testing.expect(t, action_text_set(&value, string(source[:])))
    source[0] = 'y'
    testing.expect_value(t, value.bytes[0], u8('x'))
    testing.expect_value(t, value.length, ACTION_TEXT_CAPACITY)
    testing.expect(t, action_text_valid(value))
    oversized: [ACTION_TEXT_CAPACITY + 1]u8
    testing.expect(t, !action_text_set(&value, string(oversized[:])))
    testing.expect_value(t, value.length, ACTION_TEXT_CAPACITY)
    invalid: [1]u8 = {0xff}
    testing.expect(t, !action_text_set(&value, string(invalid[:])))
    testing.expect_value(t, value.length, ACTION_TEXT_CAPACITY)
    value.bytes[0] = 0xff
    testing.expect(t, !action_text_valid(value))
    value.length = -1
    testing.expect(t, !action_text_valid(value))
    testing.expect_value(t, action_text_value(&value), "")
    testing.expect(t, action_text_set(&value, ""))
    testing.expect_value(t, value.length, 0)
    testing.expect_value(t, action_text_value(&value), "")
    testing.expect_value(t, action_text_value(nil), "")
    testing.expect(t, action_text_set(&value, "self"))
    testing.expect(t, action_text_set(&value, action_text_value(&value)))
    testing.expect_value(t, action_text_value(&value), "self")
    testing.expect(t, action_text_set(&value, "x"))
    testing.expect_value(t, value.bytes[1], u8(0))
    testing.expect(t, !action_text_set(nil, "x"))
}

// Verify explicit compatibility wire IDs and payload-free action mappings.
@(test)
action_contract_preserves_accesskit_wire_mapping :: proc(t: ^testing.T) {
    testing.expect_value(t, u16(Accesskit_Action.Click), u16(0))
    testing.expect_value(t, u16(Accesskit_Action.Focus), u16(1))
    testing.expect_value(t, u16(Accesskit_Action.Collapse), u16(3))
    testing.expect_value(t, u16(Accesskit_Action.Expand), u16(4))
    testing.expect_value(t, u16(Accesskit_Action.Decrement), u16(6))
    testing.expect_value(t, u16(Accesskit_Action.Increment), u16(7))
    testing.expect_value(t, u16(Accesskit_Action.Replace_Selected_Text), u16(10))
    testing.expect_value(t, u16(Accesskit_Action.Scroll_Down), u16(11))
    testing.expect_value(t, u16(Accesskit_Action.Scroll_Up), u16(14))
    testing.expect_value(t, u16(Accesskit_Action.Set_Text_Selection), u16(18))
    testing.expect_value(t, u16(Accesskit_Action.Set_Value), u16(20))
    testing.expect_value(t, u16(Accesskit_Action.Show_Context_Menu), u16(21))
    testing.expect_value(t, accesskit_action_mapping(1).kind, Action_Kind.Focus)
    testing.expect_value(t, accesskit_action_mapping(3).kind, Action_Kind.Collapse)
    testing.expect_value(t, accesskit_action_mapping(4).kind, Action_Kind.Expand)
    testing.expect_value(t, accesskit_action_mapping(6).kind, Action_Kind.Decrement)
    testing.expect_value(t, accesskit_action_mapping(7).kind, Action_Kind.Increment)
    testing.expect_value(t, accesskit_action_mapping(11).numeric_value, f64(1))
    testing.expect_value(t, accesskit_action_mapping(14).numeric_value, f64(-1))
    testing.expect_value(t,
        accesskit_action_mapping(21).kind, Action_Kind.Show_Context_Menu)
    testing.expect(t, accesskit_action_mapping(0).click)
    testing.expect(t, accesskit_action_mapping(21).supported)
    testing.expect(t, !accesskit_action_admitted(21))
    testing.expect(t, !accesskit_action_mapping(2).supported)
    testing.expect(t, !accesskit_action_mapping(12).supported)
    testing.expect(t, !accesskit_action_mapping(13).supported)
    testing.expect(t, !accesskit_action_mapping(15).supported)
    testing.expect(t, !accesskit_action_mapping(17).supported)
    testing.expect(t, !accesskit_action_mapping(255).supported)
    testing.expect(t, accesskit_action_admitted(0))
    testing.expect(t, accesskit_action_admitted(20))
    testing.expect(t, !accesskit_action_admitted(255))
}

// Verify the legacy text/numeric overload and granular click priority are unchanged.
@(test)
action_contract_preserves_accesskit_payload_and_click_behavior :: proc(t: ^testing.T) {
    numeric := accesskit_action_mapping(20, .Numeric)
    testing.expect_value(t, numeric.kind, Action_Kind.Set_Value)
    testing.expect_value(t, numeric.required, Publication_Action.Set_Value)
    text := accesskit_action_mapping(20, .Text)
    testing.expect_value(t, text.kind, Action_Kind.Replace_Text)
    testing.expect_value(t, text.required, Publication_Action.Replace_Selected_Text)
    testing.expect(t, accesskit_action_mapping(20).supported)
    testing.expect(t, !accesskit_action_mapping(20, .Selection).supported)
    testing.expect(t, accesskit_action_payload_valid(20, .Numeric))
    testing.expect(t, accesskit_action_payload_valid(20, .Text))
    testing.expect(t, !accesskit_action_payload_valid(20, .None))
    testing.expect(t, accesskit_action_payload_valid(10, .Text))
    testing.expect(t, !accesskit_action_payload_valid(10, .None))
    testing.expect(t, accesskit_action_payload_valid(18, .Selection))
    testing.expect(t, !accesskit_action_payload_valid(18, .None))
    testing.expect(t, accesskit_action_payload_valid(0, .None))
    testing.expect(t, !accesskit_action_payload_valid(0, .Numeric))
    kind, supported := accesskit_click_action(.Tree_Item, {.Toggle, .Select, .Activate})
    testing.expect(t, supported)
    testing.expect_value(t, kind, Action_Kind.Toggle)
    kind, supported = accesskit_click_action(.Button, {.Toggle, .Select, .Activate})
    testing.expect(t, supported)
    testing.expect_value(t, kind, Action_Kind.Select)
    kind, supported = accesskit_click_action(.Checkbox, {.Toggle, .Activate})
    testing.expect(t, supported)
    testing.expect_value(t, kind, Action_Kind.Toggle)
    kind, supported = accesskit_click_action(.Button, {.Activate})
    testing.expect(t, supported)
    testing.expect_value(t, kind, Action_Kind.Activate)
    kind, supported = accesskit_click_action(.Button, {.Focus})
    testing.expect(t, !supported)
    testing.expect_value(t, kind, Action_Kind.None)
}
