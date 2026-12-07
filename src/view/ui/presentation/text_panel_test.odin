#+test
package uipresentation

import geometry "../../../core/geometry"
import theme "../theme"
import testing "core:testing"
import core "../../../core"
import native "../../native"
import uisplitter "../layout/splitter"
import ui_dynview "../dynview"
import dynviewmodel "../../../dynview/model"

// Reading order shares the footer without covering Done, including scaled narrow panes.
@(test)
presentation_note_editor_footer_preserves_both_controls :: proc(t: ^testing.T) {
    widths: [3]f32 = {240, 480, 800}
    scales: [3]int = {100, 150, 200}
    for width in widths {
        for scale in scales {
            panel: geometry.Rectangle = {
                x = 20,
                y = 40,
                width = width,
                height = 520,
            }
            layout := presentation_note_edit_layout(panel, 0.5, scale)
            testing.expect(t, layout.editor_panel.y+layout.editor_panel.height <=
                layout.order_rect.y)
            testing.expect(t, layout.order_rect.y+layout.order_rect.height <=
                panel.y+panel.height)
            testing.expect(t, layout.done_rect.x+layout.done_rect.width <=
                panel.x+panel.width)
            label_end := layout.order_rect.x+layout.order_rect.width+
                theme.ui_scaled_metric(8, scale)+
                f32(len("Notes on top"))*theme.ui_font_size(scale)
            same_row := layout.order_rect.y == layout.done_rect.y
            testing.expect(t, !same_row || label_end <= layout.done_rect.x)
            testing.expect(t, same_row ||
                layout.order_rect.y+layout.order_rect.height <= layout.done_rect.y)
        }
    }
}

// Keep scaled split regions above their useful minimums when the viewport permits.
@(test)
presentation_note_editor_layout_scales_split_minimums :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 480,
        height = 520,
    }
    layout := presentation_note_edit_layout(panel, 0.1, 150)
    minimum_original := theme.ui_scaled_metric(80, 150)
    minimum_editor := theme.ui_scaled_metric(104, 150)
    testing.expect(t, layout.original_panel.height >= minimum_original)
    testing.expect(t, layout.editor_clip.height >= minimum_editor)
    testing.expect_value(t, layout.splitter.y,
        layout.original_panel.y+layout.original_panel.height)
    testing.expect(t, layout.editor_panel.y+layout.editor_panel.height <=
        layout.done_rect.y)
}

// Compact editor geometry remains ordered and non-overlapping below the minimum size.
@(test)
presentation_note_editor_layout_compacts_without_overlap :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 0,
        y = 0,
        width = 240,
        height = 90,
    }
    layout := presentation_note_edit_layout(panel, 0.5, 150)
    testing.expect(t, layout.original_panel.height > 0)
    testing.expect(t, layout.splitter.y >=
        layout.original_panel.y+layout.original_panel.height)
    testing.expect(t, layout.editor_clip.y >=
        layout.splitter.y+layout.splitter.height)
    testing.expect(t, layout.editor_panel.y+layout.editor_panel.height <=
        layout.done_rect.y)
    testing.expect(t, layout.done_rect.y+layout.done_rect.height <=
        panel.y+panel.height)
}

// Reading content height never relocates the viewport or inserts an internal frame.
@(test)
presentation_note_reading_uses_stationary_document_viewport :: proc(t: ^testing.T) {
    panel: geometry.Rectangle = {
        x = 20,
        y = 40,
        width = 320,
        height = 180,
    }
    layout := presentation_note_reading_layout(panel, 1000)
    testing.expect_value(t, layout.original_panel, panel)
    testing.expect_value(t, layout.content_height, f32(1000))
    testing.expect(t, !layout.active && !layout.editing)
    positions: [3]f32 = {0, 400, 820}
    for position in positions {
        views := presentation_interaction_views({
            text_panel = panel,
            note_layout = layout,
            text_percent = 100,
            scroll = {
                view_rect = panel,
                scroll_y_out = position,
            },
        })
        testing.expect_value(t, views.selection.panel, panel)
        testing.expect_value(t, views.selection.scroll_y, position)
        testing.expect_value(t, views.original_screen, panel)
    }
}

// Link activation requires a same-revision click rather than drag selection.
@(test)
presentation_link_press_release_rejects_stale_drag_and_outside_release :: proc(
    t: ^testing.T) {
    valid: Presentation_Link_Activation_Check = {
        pressed = true,
        press_revision = 4,
        content_revision = 4,
        press_offset = 12,
        press_count = 30,
        release_offset = 12,
        release_count = 30,
    }
    testing.expect(t, presentation_link_press_release_matches(valid))

    stale := valid
    stale.content_revision = 5
    testing.expect(t, !presentation_link_press_release_matches(stale))
    dragged := valid
    dragged.distance_squared = 25
    testing.expect(t, !presentation_link_press_release_matches(dragged))
    mismatched := valid
    mismatched.release_offset = 13
    testing.expect(t, !presentation_link_press_release_matches(mismatched))
    selected := valid
    selected.selection_active = true
    testing.expect(t, !presentation_link_press_release_matches(selected))
}

// Pointer links use the visible portion of exact measured glyph geometry.
@(test)
presentation_link_hit_testing_respects_viewport_clipping :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    documents: [1]dynviewmodel.Dynview_Document
    state^.dynview.content.documents = documents[:]
    state^.dynview.compile_cache.document_layout_is_valid = true
    state^.dynview.compile_cache.document_layout_copy_targets =
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            {
                link_id = 1,
                link_target_offset = 20,
                link_target_count = 30,
                width = 24,
                height = 12,
            },
        }
    view: ui_dynview.Dynview_Selection_View = {
        panel = {
            x = 10,
            y = 10,
            width = 100,
            height = 30,
        },
    }

    inside := presentation_link_hit_target(state, view, {
        x = 10,
        y = 10,
        width = 8,
        height = 12,
    }, {12, 12})
    clipped := presentation_link_hit_target(state, view, {
        x = 10,
        y = 10,
        width = 8,
        height = 12,
    }, {22, 12})
    view.scroll_y = 40
    scrolled_away := presentation_link_hit_target(state, view, {
        x = 10,
        y = 10,
        width = 8,
        height = 12,
    }, {12, 12})

    testing.expect(t, inside.hit)
    testing.expect_value(t, inside.offset, 20)
    testing.expect_value(t, inside.count, 30)
    testing.expect(t, !clipped.hit)
    testing.expect(t, !scrolled_away.hit)
}

// Only the final fragment owns the indicator, and direct mode removes its hit area.
@(test)
presentation_exercise_indicator_shares_link_hit_area :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    documents: [1]dynviewmodel.Dynview_Document
    state^.dynview.content.documents = documents[:]
    cache := &state^.dynview.compile_cache
    cache^.document_layout_is_valid = true
    targets: [2]dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
            width = 24,
            height = 12,
        },
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
            line_index = 1,
            y = 16,
            width = 24,
            height = 12,
        },
    }
    cache^.document_layout_copy_targets = targets[:]
    view: ui_dynview.Dynview_Selection_View = {
        panel = {
            x = 10,
            y = 10,
            width = 100,
            height = 60,
        },
    }
    clip := view.panel
    testing.expect_value(t,
        presentation_link_indicator(state, view, clip, 0).width, f32(0))
    indicator := presentation_link_indicator(state, view, clip, 1)
    testing.expect(t, indicator.width >= 10 && indicator.height >= 5)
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
    }, {200, 100}, {200, 100}))
    presentation_draw_link_indicators(state, &encoder, {
        text_panel = clip,
        selection_view = view,
        note_layout = {
            original_panel = clip,
        },
    })
    testing.expect_value(t, encoder.vertex_count, 8)
    testing.expect_value(t, encoder.index_count, 12)
    point: geometry.Vector2 = {indicator.x+1, indicator.y+1}
    hit := presentation_link_hit_target(state, view, clip, point)
    testing.expect(t, hit.hit && hit.offset == 12 && hit.count == 32)
    state^.ui_runtime.preferences.values.interface.exercise_link_destination = .Builder
    testing.expect(t, !presentation_link_hit_target(state, view, clip, point).hit)
}

// A small movement across a glyph boundary still activates the chevron, not selection.
@(test)
presentation_exercise_indicator_click_opens_menu :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    documents: [1]dynviewmodel.Dynview_Document
    state^.dynview.content.documents = documents[:]
    cache := &state^.dynview.compile_cache
    cache^.document_layout_is_valid = true
    cache^.compiled_revision = 7
    targets: [2]dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            link_id = 1,
            link_target_offset = 12,
            link_target_count = 32,
            width = 8,
            height = 12,
        },
        {
            x = 10,
            width = 8,
            height = 12,
        },
    }
    cache^.document_layout_copy_targets = targets[:]
    view: ui_dynview.Dynview_Selection_View = {
        panel = {
            x = 10,
            y = 10,
            width = 100,
            height = 30,
        },
    }
    content: ui_dynview.Dynview_Selection_Content = {
        mode = .Semantic_Document,
        revision = 7,
        unit_count = len(targets),
    }
    request: Presentation_Content_Interaction = {
        selection_view = view,
        original_screen = view.panel,
        mouse_input = {
            mouse_position = {
                x = 13,
                y = 19,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
    }
    presentation_update_selection_mouse(state, request, content)
    request.mouse_input = {
        mouse_position = {
            x = 15,
            y = 19,
        },
        mouse_released = {.Left},
    }
    presentation_update_selection_mouse(state, request, content)
    testing.expect_value(t, state^.ui_runtime.context_menu.requested_link,
        presentation_link_semantic_id(state, 12))
    testing.expect(t, !state^.ui_runtime.presentation.selection.active)
}

// The internal splitter's idle chrome has no accent; hover paints only its narrow line.
@(test)
presentation_note_splitter_only_paints_accent_on_interaction :: proc(t: ^testing.T) {
    state := new(core.Euclid_General_State, context.allocator)
    defer free(state, context.allocator)
    state^.ui_runtime.preferences.values.interface.control_size_percent = 100
    layout := presentation_note_edit_layout({
        x = 20,
        y = 40,
        width = 320,
        height = 180,
    }, 0.5, 100)
    vertices: [64]native.Draw_Vertex
    indices: [96]u32
    batches: [16]native.Draw_Batch
    commands: [16]native.Draw_Command
    encoder: native.Draw_Encoder
    hover_states: [2]bool = {false, true}
    for hovered in hover_states {
        testing.expect(t, native.draw_encoder_begin(&encoder, {
            vertices = vertices[:],
            indices = indices[:],
            batches = batches[:],
            commands = commands[:],
            custom = nil,
        }, {400, 300}, {400, 300}))
        state^.ui_runtime.library.collection_note.splitter_hovered = hovered
        presentation_draw_note_geometry(state, &encoder, &layout)
        accent_vertices := 0
        for vertex in vertices[:encoder.vertex_count] {
            if vertex.color == uisplitter.SPLITTER_ACTIVE_COLOR {
                accent_vertices += 1
                testing.expect(t, vertex.position.y >= layout.splitter.y)
                testing.expect(t, vertex.position.y <=
                    layout.splitter.y+layout.splitter.height)
            }
        }
        testing.expect_value(t, accent_vertices, 4 if hovered else 0)
        testing.expect_value(t, encoder.scissor_count, 1)
    }
}
