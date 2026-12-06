package terminalservice

import transport "../../../bridge/transport"

import bridgemodel "../../../bridge/model"
import bridge "../../../bridge/host"
import core "../../../core"
import protocol "../../../core/protocol"
import termhist "../../../terminal/history"
import terminalview ".."
import uiterminal "../../ui/terminal"
import evidence_session "../../../evidence/session"
import trace "../../../evidence/trace"
import "core:testing"

// Transport admission failure records an outcome without dropping safe prompt decoration.
@(test)
terminal_service_test_highlight_failure_preserves_presentation :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    term := &state.terminal
    testing.expect(t, terminalview.terminal_init_with_allocator(
        term, context.allocator, 1))
    defer terminalview.terminal_destroy(term, context.allocator)
    term.banner_ready = true
    term.julia_session_ready = true
    testing.expect(t, termhist.termhist_insert_text(term.history, "ab"))
    terminalview.terminal_highlight_observe_live(term, 0)
    request, ready := terminalview.terminal_highlight_take_request(term, 1)
    testing.expect(t, ready)
    runs: [1]protocol.Highlight_Run = {{
        end_byte = 2,
        weight = .Bold,
    }}
    testing.expect(t, terminalview.terminal_highlight_publish(term, {
        identity = request.identity,
        source = request.source,
        runs = runs[:],
    }))
    testing.expect(t, termhist.termhist_insert_text(term.history, "X"))
    terminal_highlight_service_update(state, {}, 2)
    terminal_highlight_service_update(state, {}, 3)
    mapped := terminalview.terminal_live_highlight_runs(term)
    testing.expect_value(t, len(mapped), 2)
    testing.expect_value(t, mapped[0].weight, protocol.Highlight_Weight.Bold)
    testing.expect_value(t, mapped[0].end_byte, u32(2))
    testing.expect_value(t, mapped[1].weight, protocol.Highlight_Weight.Normal)
    testing.expect_value(t, term.highlighting.failure_count, u64(1))
}

// Round-trip inbox envelopes and recycle them before reading retained runs.
@(test)
terminal_service_test_highlight_transport_publication :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    testing.expect(t, terminalview.terminal_init_with_allocator(
        &state.terminal, context.allocator, 1))
    defer terminalview.terminal_destroy(&state.terminal, context.allocator)
    terminal_service_test_runtime_init(t, state)
    defer terminal_service_test_runtime_destroy(state)
    state.evidence_session.enabled = true
    state.evidence_session.lanes = evidence_session.ALL_LANES
    trace.ring_init(&state.evidence_ring, .Display)
    term := &state.terminal
    term.banner_ready = true
    term.julia_session_ready = true
    termhist.termhist_insert_text(term.history, "α")
    terminal_highlight_service_update(state, {}, 0)
    terminal_highlight_service_update(state, {}, 1)
    envelope, received := transport.consumer_mailbox_try_recv(
        &state.julia_runtime_service.julia_inbox)
    testing.expect(t, received && envelope != nil)
    request, typed := envelope^.(protocol.Highlight_Requested)
    testing.expect(t, typed && request.source == "α")
    runs: [1]protocol.Highlight_Run = {{
        end_byte = 2,
        weight = .Bold,
    }}
    testing.expect_value(t, bridge.send_terminal_highlight_result(
        state.julia_runtime_service, {
            identity = request.identity,
            source = request.source,
            runs = runs[:],
        }), bridgemodel.Communication_Send_Outcome.Sent)
    transport.consumer_mailbox_release(&state.julia_runtime_service.julia_inbox, envelope)
    testing.expect_value(t, terminal_service_test_dispatch_egress(t, state), 1)
    testing.expect_value(t, terminalview.terminal_live_highlight_runs(term)[0].weight,
        protocol.Highlight_Weight.Bold)
    terminal_service_test_highlight_publication(
        t, state.evidence_ring.events[0], request.identity)
}

// Temporary drain pressure reschedules the existing highlight snapshot instead of failing it.
@(test)
terminal_service_highlight_retries_drain_pressure :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    testing.expect(t, terminalview.terminal_init_with_allocator(
        &state.terminal, context.allocator, 1))
    defer terminalview.terminal_destroy(&state.terminal, context.allocator)
    terminal_service_test_runtime_init(t, state)
    defer terminal_service_test_runtime_destroy(state)
    term := &state.terminal
    term.banner_ready = true
    term.julia_session_ready = true
    inbox := &state.julia_runtime_service.julia_inbox
    _ = bridge.send_terminal_ingress(state.julia_runtime_service, protocol.Tick_Pulse{})
    blocked, _ := transport.consumer_mailbox_try_recv(inbox)
    testing.expect(t, termhist.termhist_insert_text(term.history, "abc"))
    terminal_highlight_service_update(state, {}, 0)
    terminal_highlight_service_update(state, {}, 1)
    testing.expect_value(t, term.highlighting.failure_count, u64(0))
    testing.expect_value(t, term.highlighting.live.phase,
        type_of(term.highlighting.live.phase).Scheduled)
    transport.consumer_mailbox_release(inbox, blocked)
    terminal_highlight_service_update(state, {}, 2)
    message, ready := transport.consumer_mailbox_try_recv(inbox)
    testing.expect(t, ready)
    request := message^.(protocol.Highlight_Requested)
    testing.expect_value(t, request.source, "abc")
    transport.consumer_mailbox_release(inbox, message)
}

// Accepted evidence retains the request identity and complete UTF-8 coverage counters.
terminal_service_test_highlight_publication :: proc(
    t: ^testing.T, event: trace.Event, identity: protocol.Highlight_Identity) {
    testing.expect_value(t, event.kind, trace.Kind.Terminal_Live_Highlight_Published)
    testing.expect_value(t, trace.event_identity(event), {
        kind = .Terminal_Highlight,
        id = u64(identity.request_id),
        generation = identity.animation_generation,
    })
    testing.expect_value(t, event.revision, identity.source_revision)
    testing.expect_value(t, event.payload.counts, {
        first = 2,
        second = 1,
    })
}

// Visible history is issued even while evaluation hides the live editor.
@(test)
terminal_service_test_highlight_history_during_evaluation :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    testing.expect(t, terminalview.terminal_init_with_allocator(
        &state.terminal, context.allocator, 1))
    defer terminalview.terminal_destroy(&state.terminal, context.allocator)
    terminal_service_test_runtime_init(t, state)
    defer terminal_service_test_runtime_destroy(state)
    term := &state.terminal
    term.banner_ready = true
    term.julia_session_ready = true
    termhist.termhist_insert_text(term.history, "x = 1")
    source := terminalview.terminal_submit(term)
    terminalview.terminal_highlight_end_submission(term, 100, 1, source)
    testing.expect(t, terminalview.terminal_begin_eval(term, source))
    prepared: uiterminal.Terminal_Prepared_Frame = {
        available = true,
        layout = {
            line_height = 20,
        },
        scroll = {
            view_rect = {
                height = 200,
            },
        },
    }
    terminal_highlight_service_update(state, prepared, 1)
    envelope, received := transport.consumer_mailbox_try_recv(
        &state.julia_runtime_service.julia_inbox)
    testing.expect(t, received && envelope != nil)
    request, typed := envelope^.(protocol.Highlight_Requested)
    testing.expect(t, typed && request.identity.target_kind == .History_Entry)
    failure := bridgemodel.Julia_Host_Egress({
        identity = request.identity,
        reason = .Mailbox_Full,
    })
    testing.expect(t, terminal_service_dispatch_egress(state, &failure))
    transport.consumer_mailbox_release(&state.julia_runtime_service.julia_inbox, envelope)
    terminal_highlight_service_update(state, prepared, 2)
    _, duplicate := transport.consumer_mailbox_try_recv(
        &state.julia_runtime_service.julia_inbox)
    testing.expect(t, !duplicate)
    testing.expect(t, term.awaiting_eval)
}

// Joined speculative history reads copy source into the exact revision cache slot.
@(test)
terminal_service_test_highlight_source_read_publication :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    term := &state.terminal
    testing.expect(t, terminalview.terminal_init_with_allocator(
        term, context.allocator, 1))
    defer terminalview.terminal_destroy(term, context.allocator)
    term.julia_session_ready = true
    termhist.termhist_insert_text(term.history, "cached source")
    source := terminalview.terminal_submit(term)
    terminalview.terminal_highlight_end_submission(term, 55, 1, source)
    terminalview.terminal_highlight_observe_history(term, 0, 1)
    slot := terminalview.terminal_highlight_cache_slot(term, 55, 1)
    testing.expect(t, slot != nil)
    if slot == nil {
        return
    }
    slot.source_length = 0
    slot.phase = .Empty
    source_request, requested :=
        terminalview.terminal_highlight_source_request_next(term)
    id := source_request.submission_id
    revision := source_request.source_revision
    testing.expect(t, requested)
    testing.expect(t, terminalview.terminal_highlight_source_fetch_begin(
        term, id, revision, 100))
    terminal_service_test_set_highlight_read_result(state, id, revision)
    terminal_service_consume_history_read(state)
    highlight, ready := terminalview.terminal_highlight_take_request(term, 1)
    testing.expect(t, ready)
    testing.expect_value(t, highlight.source, "cached source")
}

// Prepare one joined result as though the history worker completed a keyed read.
terminal_service_test_set_highlight_read_result :: proc(
    state: ^core.Euclid_General_State, id, revision: u64) {
    history := &state^.terminal_history_runtime
    source := "cached source"
    history^.read_result_request = {
        kind = .By_Id,
        priority = .Speculative,
        target = .Highlighting,
        submission_id = id,
        source_scope = .Session,
        request_id = 100,
        terminal_generation = state^.terminal.animation_generation,
        source_revision = revision,
        face_generation = state^.terminal.highlighting.face_generation,
    }
    history^.read_result = {
        outcome = .Found,
        record = {
            submission_id = id,
            scope = .Session,
            source_id = id,
            mode = .Normal,
            terminal_generation = state^.terminal.animation_generation,
            source_revision = revision,
        },
        source_length = len(source),
    }
    copy(history^.read_result_source[:len(source)], transmute([]u8)source)
    history^.read_result_ready = true
}

// Stale, malformed, and failed replies remain distinct from publication in typed evidence.
@(test)
terminal_service_test_highlight_outcome_evidence :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    testing.expect(t, terminalview.terminal_init_with_allocator(
        &state.terminal, context.allocator, 1))
    defer terminalview.terminal_destroy(&state.terminal, context.allocator)
    state.evidence_session.enabled = true
    state.evidence_session.lanes = evidence_session.ALL_LANES
    term := &state.terminal
    term.banner_ready = true
    term.julia_session_ready = true
    termhist.termhist_insert_text(term.history, "x")
    runs: [1]protocol.Highlight_Run = {{
        end_byte = 1,
    }}
    for outcome in 0..<3 {
        trace.ring_init(&state.evidence_ring, .Display)
        terminalview.terminal_highlight_invalidate(term)
        terminalview.terminal_highlight_observe_live(term, 0)
        request, ready := terminalview.terminal_highlight_take_request(term, 1)
        testing.expect(t, ready)
        if outcome == 0 {
            terminalview.terminal_highlight_set_face_generation(term, 2)
        }
        message := bridgemodel.Julia_Host_Egress({
            identity = request.identity,
            source = "y" if outcome == 1 else request.source,
            runs = runs[:],
        })
        if outcome == 2 {
            message = {
                identity = request.identity,
                reason = .Mailbox_Full,
            }
        }
        _ = terminal_highlight_dispatch(state, &message)
        terminal_service_test_highlight_outcome(t, state.evidence_ring.events[0], outcome)
        testing.expect_value(t, len(terminalview.terminal_live_highlight_runs(term)), 0)
    }
}

// Check exact outcome kind and flags so rejection cannot masquerade as accepted source.
terminal_service_test_highlight_outcome :: proc(
    t: ^testing.T, event: trace.Event, outcome: int) {
    expected := trace.Kind.Terminal_Highlight_Failed if outcome == 2 else
        trace.Kind.Terminal_Highlight_Discarded
    testing.expect_value(t, event.kind, expected)
    testing.expect(t, .Required in event.flags)
    testing.expect_value(t, .Stale in event.flags, outcome == 0)
    testing.expect_value(t, .Failure in event.flags, outcome != 0)
    if outcome == 2 {
        testing.expect_value(t, event.payload.request.reason,
            u16(protocol.Highlight_Failure_Reason.Mailbox_Full))
    }
}
