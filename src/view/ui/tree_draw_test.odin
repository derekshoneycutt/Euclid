#+test
package ui

import testing "core:testing"
import bridgemodel "../../bridge/model"
import app_core "../../core"
import geometry "../../core/geometry"
import native "../native"
import theme "theme"
import uilibrary "library"
import viewmodel "model"
import uuid "core:encoding/uuid"
import input "../input"
import log "core:log"

// Fixture structure for handling visible row overflow testing in tree
Tree_Visible_Row_Overflow_Fixture :: struct {
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    items: []viewmodel.Ui_Tree_Item,
    rows: []viewmodel.Ui_Tree_Prepared_Row,
    params: uilibrary.Tree_List_Params,
    prepared: uilibrary.Tree_List_Preparation,
}

// Owns bounded clipped-row test inputs.
Tree_Visible_Row_Scrolled_Fixture :: struct {
    runtime: ^viewmodel.Euclid_Ui_Runtime_State,
    ji: ^bridgemodel.Euclid_Julia_Interface,
    items: []viewmodel.Ui_Tree_Item,
    rows: []viewmodel.Ui_Tree_Prepared_Row,
    panel: geometry.Rectangle,
    params: uilibrary.Tree_List_Params,
    prepared: uilibrary.Tree_List_Preparation,
}


// Verify held feedback follows capture ownership, hover, and primary-button state.
@(test)
tree_pressed_feedback_requires_owned_hover :: proc(t: ^testing.T) {
    owner: viewmodel.Ui_Press_Owner_State
    node, other: viewmodel.Ui_Tree_Item
    node.key[0], other.key[0] = 1, 2
    node.kind, other.kind = .Animation, .Animation
    node.first_child, other.first_child = uilibrary.TREE_NO_ITEM, uilibrary.TREE_NO_ITEM
    frame: input.Input_Frame = {
        mouse_down = {.Left},
    }
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, &node), nil)
    owner = {
        active = true,
        kind = .List_Item,
        id = uilibrary.tree_placement_press_id(&node),
    }
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, &node), &node)
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, &other), nil)
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, nil), nil)
    frame.mouse_down = {}
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, &node), nil)
    frame.mouse_down = {.Left}
    owner.kind = .None
    testing.expect_value(t, uilibrary.tree_pressed_item(owner, frame, &node), nil)
}

// Verify pressed rows receive a subtle overlay without changing selection chrome.
@(test)
tree_draw_encodes_pressed_row_overlay :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    node: viewmodel.Ui_Tree_Item
    node.key[0] = 1
    node.kind = .Animation
    node.first_child = uilibrary.TREE_NO_ITEM
    row: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 100,
        height = theme.TREE_ROW_HEIGHT,
    }
    selections: [2]bool = {false, true}
    for selected in selections {
        tree_draw_test_pressed_case(t, state, &node, row, selected)
    }
}

// Encode and verify pressed overlay chrome for one selection state.
tree_draw_test_pressed_case :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    node: ^viewmodel.Ui_Tree_Item,
    row: geometry.Rectangle, selected: bool) {
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {200, 200}, {200, 200}))
    ctx: uilibrary.Encoded_Tree_Walk_Context = {
        state = state,
        encoder = &encoder,
        panel = row,
        row_height = theme.TREE_ROW_HEIGHT,
        pressed_node = node,
    }
    state^.ui_runtime.library.tree.selected_item_id = node^.key if selected else {}
    uilibrary.draw_encoded_tree_row(ctx, node, 0, row.y)
    offset := 0
    if selected {
        offset = 4
        testing.expect_value(t,
            vertices[0].color, theme.UI_TREE_SELECTION_BACKGROUND_COLOR)
    }
    testing.expect_value(t, encoder.vertex_count, offset + 4)
    testing.expect_value(t, vertices[offset].position, {row.x, row.y})
    highlight := theme.UI_SELECTED_HOVER_COLOR if selected else theme.UI_HOVER_COLOR
    testing.expect_value(t, vertices[offset].color, highlight)
}

// Verify selected disclosures use readable rose text independently of keyboard focus.
@(test)
tree_draw_selected_disclosure_preserves_keyboard_focus :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    focus := new(viewmodel.Ui_Semantic_Focus_State, context.allocator)
    defer free(focus, context.allocator)
    node: viewmodel.Ui_Tree_Item = {
        first_child = 0,
    }
    node.key[0] = 1
    state^.ui_runtime.semantic_focus = focus
    focus^.window_focused = true
    focus^.focus_origin = .Keyboard
    focus^.logical_focus = uilibrary.tree_semantic_id()
    focus^.active_tree_item = node.key
    for selected in ([2]bool{false, true}) {
        tree_draw_test_disclosure_case(t, state, &node, selected)
    }
}

// Encode and verify selected disclosure color for one selection state.
tree_draw_test_disclosure_case :: proc(
    t: ^testing.T, state: ^app_core.Euclid_General_State,
    node: ^viewmodel.Ui_Tree_Item, selected: bool) {
    vertices: [128]native.Draw_Vertex
    indices: [256]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {200, 200}, {200, 200}))
    state^.ui_runtime.library.tree.selected_item_id =
        node^.key if selected else uuid.Identifier{}
    uilibrary.draw_encoded_tree_row({
        state = state,
        encoder = &encoder,
        panel = {
            x = 10,
            y = 20,
            width = 100,
            height = theme.TREE_ROW_HEIGHT,
        },
        row_height = theme.TREE_ROW_HEIGHT,
    }, node, 0, 20, true)
    testing.expect(t, encoder.vertex_count > 16)
    tint := theme.UI_TREE_SELECTION_TEXT_COLOR if selected else theme.UI_TEXT_COLOR
    testing.expect_value(t, vertices[encoder.vertex_count - 1].color, tint)
    ring_start := 4 if selected else 0
    testing.expect_value(t, vertices[ring_start].color, theme.UI_TEXT_COLOR)
    testing.expect_value(t,
        vertices[ring_start + 8].color, theme.UI_SELECTION_TEXT_COLOR)
}

// Verify prepared tree chrome balances scissors and never advances motion or retained scrolling.
@(test)
tree_draw_prepared_geometry_is_observational :: proc(t: ^testing.T) {
    state := new(app_core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    ji: bridgemodel.Euclid_Julia_Interface
    nodes: [6]bridgemodel.Euclid_Julia_Animation_Interface
    params := tree_transition_fixture(&state^.ui_runtime, &ji, nodes[:])
    state^.julia_interface = &ji
    prepared: uilibrary.Tree_List_Preparation
    uilibrary.prepare_tree_list_panel(params, &prepared)
    nodes[0].is_expanded = false
    uilibrary.prepare_tree_list_panel(params, &prepared)
    before := state^.ui_runtime.library.motion.branches[0]
    state^.ui_runtime.library.tree.scroll_y = 400
    vertices: [256]native.Draw_Vertex
    indices: [512]u32
    batches: [64]native.Draw_Batch
    commands: [64]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {800, 800}, {800, 800}))
    uilibrary.draw_encoded_tree_geometry(state, &encoder, &prepared)
    testing.expect_value(t, encoder.scissor_count, 1)
    testing.expect_value(t, encoder.statistics.scissor_overflows, u32(0))
    testing.expect_value(t, encoder.statistics.command_overflows, u32(0))
    testing.expect_value(t, state^.ui_runtime.library.tree.scroll_y, f32(400))
    testing.expect_value(t, state^.ui_runtime.library.motion.branches[0], before)
}

// Build scrolled rows that mix fully visible, partially visible, and excluded rows.
tree_visible_row_snapshot_scroll_setup :: proc(
    fixture: ^Tree_Visible_Row_Scrolled_Fixture) {
    fixture.runtime^.layout.active_accordion_section = .Library
    fixture.runtime^.library.tree.scroll_y = f32(20)
    reveal: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    }
    items := fixture.items
    rows := fixture.rows
    for index in 0..<len(items) {
        items[index].key[0] = byte(index + 1)
        rows[index] = {
            item = &items[index],
            content_y = f32(index * 80),
            row_height = theme.TREE_ROW_HEIGHT,
            reveal = reveal,
            logical = index != 3,
        }
    }
    fixture.panel = {
        x = 10,
        y = 20,
        width = 200,
        height = 100,
    }
    fixture.params = {
        ji = fixture.ji,
        ui_runtime = fixture.runtime,
        list_panel = fixture.panel,
        scroll_y = &fixture.runtime^.library.tree.scroll_y,
    }
    fixture.prepared.scroll.view_rect = fixture.panel
    fixture.prepared.scroll.scroll_y_out = f32(20)
    fixture.prepared.layout.rows = rows[:]
    fixture.prepared.layout.count = len(rows)
}

// Verify scrolled Library snapshots retain only revealed logical row geometry.
@(test)
tree_visible_row_snapshot_clips_scrolled_and_excluded_rows :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    ji: bridgemodel.Euclid_Julia_Interface
    items: [4]viewmodel.Ui_Tree_Item
    rows: [4]viewmodel.Ui_Tree_Prepared_Row
    fixture: Tree_Visible_Row_Scrolled_Fixture = {
        runtime = &runtime,
        ji = &ji,
        items = items[:],
        rows = rows[:],
    }
    tree_visible_row_snapshot_scroll_setup(&fixture)
    uilibrary.tree_visible_row_snapshot_publish(
        fixture.params, &fixture.prepared)
    testing.expect_value(t, fixture.runtime^.library.tree.visible_row_count, 2)
    testing.expect(t, !fixture.runtime^.library.tree.visible_row_overflow)
    testing.expect_value(t,
        fixture.runtime^.library.tree.visible_rows[0].entry_id, items[0].key)
    visible_rows :=
        fixture.runtime^.library.tree.visible_rows[
            :fixture.runtime^.library.tree.visible_row_count]
    for row in visible_rows {
        testing.expect(t, row.clip_bounds.y >= fixture.panel.y)
        testing.expect(t, row.clip_bounds.y + row.clip_bounds.height <=
            fixture.panel.y + fixture.panel.height)
    }
}

// Verify reorder foreground precedence removes an overlapping row behind the moving block.
@(test)
tree_visible_row_snapshot_reorder_overlap_precedence :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.layout.active_accordion_section = .Library
    ji: bridgemodel.Euclid_Julia_Interface
    items: [2]viewmodel.Ui_Tree_Item
    rows: [2]viewmodel.Ui_Tree_Prepared_Row
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 200,
        height = 100,
    }
    reveal: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 100,
    }
    for index in 0..<2 {
        items[index].key[0] = byte(index + 1)
        rows[index] = {
            item = &items[index],
            content_y = f32(20),
            row_height = theme.TREE_ROW_HEIGHT,
            reveal = reveal,
            logical = true,
        }
    }
    runtime.library.actions.reorder.active = true
    runtime.library.actions.reorder.owner = items[1].key
    params: uilibrary.Tree_List_Params = {
        ji = &ji,
        ui_runtime = &runtime,
        list_panel = panel,
        scroll_y = &runtime.library.tree.scroll_y,
    }
    prepared: uilibrary.Tree_List_Preparation
    prepared.scroll.view_rect = panel
    prepared.scroll.scroll_y_out = f32(0)
    prepared.layout.rows = rows[:]
    prepared.layout.count = 2
    uilibrary.tree_visible_row_snapshot_publish(params, &prepared)
    testing.expect_value(t, runtime.library.tree.visible_row_count, 1)
    testing.expect_value(t,
        runtime.library.tree.visible_rows[0].entry_id, items[1].key)
}

// Verify rows sharing one inherited reveal clip publish disjoint per-row hit regions.
@(test)
tree_visible_row_snapshot_shared_reveal_clips_to_row :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.layout.active_accordion_section = .Library
    ji: bridgemodel.Euclid_Julia_Interface
    items: [3]viewmodel.Ui_Tree_Item
    rows: [3]viewmodel.Ui_Tree_Prepared_Row
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 200,
        height = 200,
    }
    reveal: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    }
    for index in 0..<3 {
        items[index].key[0] = byte(index + 1)
        rows[index] = {
            item = &items[index],
            content_y = f32(index) * theme.TREE_ROW_HEIGHT,
            row_height = theme.TREE_ROW_HEIGHT,
            reveal = reveal,
            logical = true,
        }
    }
    params: uilibrary.Tree_List_Params = {
        ji = &ji,
        ui_runtime = &runtime,
        list_panel = panel,
        scroll_y = &runtime.library.tree.scroll_y,
    }
    prepared: uilibrary.Tree_List_Preparation
    prepared.scroll.view_rect = panel
    prepared.layout.rows = rows[:]
    prepared.layout.count = 3
    uilibrary.tree_visible_row_snapshot_publish(params, &prepared)
    tree := &runtime.library.tree
    testing.expect_value(t, tree.visible_row_count, 3)
    target := tree.visible_rows[2].bounds
    point: geometry.Vector2 = {
        target.x + target.width * 0.5,
        target.y + target.height * 0.5,
    }
    for row, index in tree.visible_rows[:tree.visible_row_count] {
        testing.expect_value(t, row.clip_bounds.height, row.bounds.height)
        testing.expect_value(t,
            geometry.rectangle_contains(row.clip_bounds, point), index == 2)
    }
}

// Set the overflow fixture without allocating or retaining fixture-local slices.
tree_visible_row_snapshot_overflow_setup :: proc(
    fixture: ^Tree_Visible_Row_Overflow_Fixture) {
    fixture.runtime^.layout.active_accordion_section = .Library
    reveal: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 200,
        height = 10000,
    }
    for index in 0..<len(fixture.items) {
        fixture.items[index].key[0] = byte(index + 1)
        fixture.rows[index] = {
            item = &fixture.items[index],
            content_y = f32(0),
            row_height = theme.TREE_ROW_HEIGHT,
            reveal = reveal,
            logical = true,
        }
    }
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 200,
        height = 200,
    }
    fixture.params = {
        ji = fixture.ji,
        ui_runtime = fixture.runtime,
        list_panel = panel,
        scroll_y = &fixture.runtime^.library.tree.scroll_y,
    }
    fixture.prepared.scroll.view_rect = panel
    fixture.prepared.scroll.scroll_y_out = f32(0)
    fixture.prepared.layout.rows = fixture.rows[:]
    fixture.prepared.layout.count = len(fixture.rows)
}

// Verify overflow publishes no partial usable row snapshot.
@(test)
tree_visible_row_snapshot_overflow :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.layout.active_accordion_section = .Library
    ji: bridgemodel.Euclid_Julia_Interface
    items: [viewmodel.UI_LIBRARY_VISIBLE_ROW_CAPACITY + 1]viewmodel.Ui_Tree_Item
    rows: [viewmodel.UI_LIBRARY_VISIBLE_ROW_CAPACITY + 1]viewmodel.Ui_Tree_Prepared_Row
    fixture: Tree_Visible_Row_Overflow_Fixture = {
        runtime = &runtime,
        ji = &ji,
        items = items[:],
        rows = rows[:],
    }
    tree_visible_row_snapshot_overflow_setup(&fixture)
    prior_logger := context.logger
    context.logger = log.nil_logger()
    uilibrary.tree_visible_row_snapshot_publish(fixture.params, &fixture.prepared)
    context.logger = prior_logger
    testing.expect_value(t, runtime.library.tree.visible_row_count, 0)
    testing.expect(t, runtime.library.tree.visible_row_overflow)
}

// Verify inactive Library preparation retires stale snapshot state.
@(test)
tree_visible_row_snapshot_retirement :: proc(t: ^testing.T) {
    runtime: viewmodel.Euclid_Ui_Runtime_State
    runtime.layout.active_accordion_section = .Settings
    ji: bridgemodel.Euclid_Julia_Interface
    item: viewmodel.Ui_Tree_Item
    rows: [1]viewmodel.Ui_Tree_Prepared_Row
    row: viewmodel.Ui_Tree_Prepared_Row = {
        item = &item,
        logical = true,
        row_height = theme.TREE_ROW_HEIGHT,
    }
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 200,
        height = 200,
    }
    row.reveal = {
        x = 0,
        y = 0,
        width = 200,
        height = 200,
    }
    params: uilibrary.Tree_List_Params = {
        ji = &ji,
        ui_runtime = &runtime,
        list_panel = panel,
        scroll_y = &runtime.library.tree.scroll_y,
    }
    prepared: uilibrary.Tree_List_Preparation
    prepared.scroll.view_rect = panel
    prepared.layout.rows = rows[:1]
    prepared.layout.rows[0] = row
    prepared.layout.count = 1
    runtime.library.tree.visible_row_count = 1
    uilibrary.tree_visible_row_snapshot_publish(params, &prepared)
    testing.expect_value(t, runtime.library.tree.visible_row_count, 0)
    testing.expect(t, !runtime.library.tree.visible_row_overflow)
}
