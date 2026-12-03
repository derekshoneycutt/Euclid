#+test
package exercise_link

import core "../../core"
import bridgemodel "../../bridge/model"
import "core:testing"
import uuid "core:encoding/uuid"

// A newer deferred selection cancels an exercise link to its superseded destination.
@(test)
exercise_link_inspection_return_cancels_superseded_destination :: proc(
    t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    service := new(bridgemodel.Julia_Runtime_Service, context.allocator)
    defer free(service, context.allocator)
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(interface, context.allocator)
    source := new(
        bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(source, context.allocator)

    source^.stable_id[0] = 1
    interface^.current_animation = source
    interface^.selected_animation = source
    service^.runtime_generation = 2
    service^.animation_generation = 3
    request_id := bridgemodel.exercise_header_request_next(
        &service^.exercise_header_request_sequence)

    state^.julia_runtime_service = service
    state^.julia_interface = interface
    state^.ui_runtime.inspection_view.return_active = true
    state^.ui_runtime.inspection_view.continuation.kind = .Select_Animation
    state^.ui_runtime.inspection_view.continuation.animation_id[0] = 5
    destination_id: uuid.Identifier
    destination_id[0] = 4
    source_id: [36]u8
    _ = uuid.to_string(source^.stable_id, source_id[:])
    state^.exercise_link = {
        phase = .Awaiting_Inspection_Return,
        source_runtime_generation = service^.runtime_generation,
        source_animation_generation = service^.animation_generation,
        source_animation_id = source_id,
        destination_animation_id = destination_id,
        header_request_id = request_id,
    }

    terminal_exercise_link_observe_inspection_return(state)

    testing.expect_value(t, state^.exercise_link.phase, .Idle)
    testing.expect_value(
        t, state^.ui_runtime.inspection_view.continuation.animation_id[0],
        byte(5))
}
