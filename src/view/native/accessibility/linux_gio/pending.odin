#+build linux
package linux_gio

import "core:time"
import glib "../../../../../libs/glib"
import gio "../../../../../libs/gio"
import gobject "../../../../../libs/gobject"
import portable "../../../../accessibility"

// Provider_Text_Request carries copied, validated native text and Unicode range facts.
Provider_Text_Request :: struct {
    text: string,
    anchor: int,
    focus: int,
}

// provider_now_ns uses the same monotonic origin as SDL's deadline clock.
provider_now_ns :: proc() -> u64 {
    return u64(time.duration_nanoseconds(time.tick_diff(time.Tick{}, time.tick_now())))
}

// provider_submit copies a qualified request and retains one native invocation reference.
provider_submit :: proc(
    worker: ^Worker, id: u64, publication: ^portable.Control_Tree_Publication,
    kind: portable.Action_Kind, call: ^Provider_Call) {
    call^.id = id
    call^.publication = publication
    provider_submit_data(worker, kind, call, {})
}

// provider_submit_data retains one exact invocation and copies bounded text into ingress.
provider_submit_data :: proc(
    worker: ^Worker, kind: portable.Action_Kind, call: ^Provider_Call,
    data: Provider_Text_Request) {
    invocation := call^.invocation
    publication := call^.publication
    if publication == nil || publication^.generation == 0 ||
       worker^.provider.actions == nil {
        provider_error(call, "No current publication")
        return
    }
    if kind == .None {
        provider_error(call, "Unsupported action")
        return
    }
    if data.anchor < 0 || data.focus < 0 || data.anchor > int(max(u16)) ||
       data.focus > int(max(u16)) || !portable.control_text_payload_valid(data.text) {
        provider_error(call, "Invalid text request")
        return
    }
    request := provider_submit_request(worker, call^.id, publication, kind, data)
    provider_submit_pending(worker, request, invocation, call)
}

// provider_submit_request qualifies copied text and a token for one native invocation.
provider_submit_request :: proc(
    worker: ^Worker, id: u64, publication: ^portable.Control_Tree_Publication,
    kind: portable.Action_Kind, data: Provider_Text_Request) -> portable.Queued_Action {
    provider := &worker^.provider
    provider^.next_token += 1
    target: portable.Action_Target = {
        native_id = id if id != 0 else publication^.root_id,
        publication_generation = publication^.generation,
    }
    token: portable.Action_Token = {
        session_generation = provider^.session,
        value = provider^.next_token,
    }
    request: portable.Queued_Action = {
        qualified = true,
        target_native_id = target.native_id,
        publication_generation = target.publication_generation,
        selection_anchor = u16(data.anchor),
        selection_focus = u16(data.focus),
        payload_length = len(data.text),
        request = {
            token = token,
            target = target,
            kind = kind,
            completion = .Commit,
            deadline_ns = provider_now_ns() + u64(5 * time.Second),
        },
    }
    copy(request.payload[:], transmute([]u8)data.text)
    return request
}

// provider_submit_pending retains invocation ownership only after queue admission.
provider_submit_pending :: proc(
    worker: ^Worker, request: portable.Queued_Action,
    invocation: ^gio.Dbus_Method_Invocation, call: ^Provider_Call) {
    provider := &worker^.provider
    request := request
    slot := provider_pending_slot(provider)
    if slot < 0 {
        provider_error(call, "Pending invocation capacity")
        return
    }
    pending := &provider^.pending[slot]
    pending^ = {
        invocation =
            cast(^gio.Dbus_Method_Invocation)gobject.g_object_ref(rawptr(invocation)),
        token = request.request.token,
        target = request.request.target,
        deadline = request.request.deadline_ns,
        occupied = true,
    }
    if portable.action_queue_push(provider^.actions, &request) != .Ok {
        gobject.g_object_unref(rawptr(pending^.invocation))
        pending^ = {}
        provider_error(call, "Action ingress rejected")
    }
}

// provider_pending_slot finds fixed native-invocation storage without heap growth.
provider_pending_slot :: proc(provider: ^Provider) -> int {
    for entry, index in provider^.pending {
        if !entry.occupied {
            return index
        }
    }
    return -1
}

// provider_service polls exact owner receipts and expires retained invocations once.
provider_service :: proc(worker: ^Worker) {
    provider := &worker^.provider
    if worker^.connection == nil {
        return
    }
    provider_watch_registry(worker)
    if provider^.publication == nil {
        return
    }
    provider_sync(worker)
    provider_events(worker)
    if provider^.actions != nil {
        for {
            receipt: portable.Action_Receipt
            if !portable.action_queue_pop_receipt(provider^.actions, &receipt) {
                break
            }
            provider_receipt(provider, receipt)
        }
    }
    now := provider_now_ns()
    for &pending in provider^.pending {
        if pending.occupied && now >= pending.deadline {
            variant_error(pending.invocation, "Action deadline expired")
            gobject.g_object_unref(rawptr(pending.invocation))
            pending = {}
        }
    }
}

// provider_receipt replies exactly once to a generation-qualified native invocation.
provider_receipt :: proc(provider: ^Provider, receipt: portable.Action_Receipt) {
    for &pending in provider^.pending {
        if !pending.occupied || pending.token != receipt.token ||
           pending.target != receipt.target {
            continue
        }
        if receipt.outcome == .Applied || receipt.outcome == .Accepted {
            values := [?]^glib.Variant{glib.g_variant_new_boolean(1)}
            variant_reply(pending.invocation, variant_tuple(values[:]))
        } else {
            variant_error(pending.invocation, "Action rejected")
        }
        gobject.g_object_unref(rawptr(pending.invocation))
        pending = {}
        return
    }
}

// provider_submit_value admits a property setter without claiming owner commit.
provider_submit_value :: proc(worker: ^Worker, id: u64, value: f64) -> bool {
    provider := &worker^.provider
    if provider^.publication == nil || provider^.actions == nil {
        return false
    }
    lease := portable.protected_control_acquire(provider^.publication)
    if lease == nil {
        return false
    }
    defer portable.protected_control_release(provider^.publication, lease)
    node := provider_node(&lease^.value, id)
    if node == nil || !node^.range.present || value < node^.range.minimum ||
       value > node^.range.maximum {
        return false
    }
    provider^.next_token += 1
    target: portable.Action_Target = {
        native_id = id,
        publication_generation = lease^.value.generation,
    }
    request: portable.Queued_Action = {
        qualified = true,
        target_native_id = id,
        publication_generation = target.publication_generation,
        numeric_value = value,
        has_numeric_value = true,
        request = {
            token = {
                session_generation = provider^.session,
                value = provider^.next_token,
            },
            target = target,
            kind = .Set_Value,
            completion = .Admission,
            deadline_ns = provider_now_ns() + u64(5 * time.Second),
        },
    }
    return portable.action_queue_push(provider^.actions, &request) == .Ok
}
