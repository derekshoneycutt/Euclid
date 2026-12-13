#+test
package viewdebugmcp

import core "../../core"
import protocol "../../debug_mcp/protocol"
import bridgemodel "../../bridge/model"
import uuid "core:encoding/uuid"

import "core:testing"

// Build a deterministic authored and Library-style animation registry fixture.
animation_handler_fixture :: proc(
    state: ^core.Euclid_General_State) -> ^bridgemodel.Euclid_Julia_Interface {
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    parent_a := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    parent_b := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    child_a := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    child_b := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    parent_a.name = "Book I"
    parent_b.name = "Book II"
    child_a.name = "Proposition I"
    child_b.name = "Proposition I"
    child_a.parent = parent_a
    child_b.parent = parent_b
    child_a.node_kind = .Animation
    child_b.node_kind = .Animation
    child_a.stable_id = uuid.Identifier{}
    child_b.stable_id = uuid.Identifier{}
    child_a.stable_id[15] = 1
    child_b.stable_id[15] = 2
    parent_a.first_child = child_a
    parent_b.first_child = child_b
    interface.animation_head = child_a
    child_a.next_in_registry = child_b
    child_b.next_in_registry = nil
    interface.animation_count = 2
    state.julia_interface = interface
    state.julia_interface.current_animation = child_a
    state.julia_interface.selected_animation = child_a
    return interface
}

// Verify bare-leaf ambiguity reports up to eight PARENT/NAME candidates.
@(test)
animation_handler_resolves_ambiguous_leaf :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := animation_handler_fixture(state)
    defer free(interface.animation_head.next_in_registry, context.allocator)
    defer free(interface.animation_head.next_in_registry.parent, context.allocator)
    defer free(interface.animation_head.parent, context.allocator)
    defer free(interface.animation_head, context.allocator)
    defer free(interface, context.allocator)

    resolution := resolve_animation_text(state, "Proposition I")
    testing.expect(t, resolution.ambiguous)
    testing.expect(t, resolution.animation == nil)
    testing.expect_value(t, resolution.candidate_count, 2)
    testing.expect_value(t, resolution.candidate_lengths[0], 20)
}

// Builder catalogue nodes resolve by qualified and bare leaf name like listings.
@(test)
animation_handler_resolves_builder_catalogue_node :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state)
    interface := new(bridgemodel.Euclid_Julia_Interface, context.allocator)
    defer free(interface)
    parent := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(parent)
    builder_node := new(bridgemodel.Euclid_Julia_Animation_Interface, context.allocator)
    defer free(builder_node)
    parent.name = "Tools"
    builder_node.name = "Builder"
    builder_node.node_kind = .Builder
    builder_node.parent = parent
    interface.animation_head = builder_node
    state.julia_interface = interface

    qualified := resolve_animation_text(state, "Tools/Builder")
    testing.expect(t, qualified.animation == builder_node)
    testing.expect(t, !qualified.ambiguous)
    bare := resolve_animation_text(state, "Builder")
    testing.expect(t, bare.animation == builder_node)
    testing.expect(t, !bare.ambiguous)
}

// Verify construction pause and resume set state, so repeating either is a no-op.
@(test)
animation_handler_construction_playback_sets_state :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    playback := &state.ui_runtime.playback
    for _ in 0..<2 {
        error, detail := playback_apply_action(state, playback, .Pause_Construction)
        testing.expect_value(t, error, protocol.Error_Code.None)
        testing.expect_value(t, detail, protocol.Error_Detail.None)
        testing.expect(t, playback.construction_paused)
    }
    for _ in 0..<2 {
        error, _ := playback_apply_action(state, playback, .Resume_Construction)
        testing.expect_value(t, error, protocol.Error_Code.None)
        testing.expect(t, !playback.construction_paused)
    }
}
