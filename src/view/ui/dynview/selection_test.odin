package ui_dynview

import native "../../native"
import dynviewmodel "../../../dynview/model"
import color "../../../core/color"
import geometry "../../../core/geometry"
import testing "core:testing"
import input "../../input"
import viewmodel "../model"
import theme "../theme"

// Verify clipped selection repaint uses the same partial/multiline geometry and restores the scissor.
@(test)
dynview_selection_repaint_preserves_fragments :: proc(t: ^testing.T) {
    vertices: [8]native.Draw_Vertex
    indices: [12]u32
    batches: [2]native.Draw_Batch
    commands: [2]native.Draw_Command
    encoder: native.Draw_Encoder
    view: Dynview_Selection_View = {
        panel = {
            x = 10,
            y = 20,
            width = 40,
            height = 60,
        },
        text_padding = 5,
        row_height = 20,
        wrap_advance = 10,
        fallback_text = "abcdef",
    }
    draw: Presentation_Selection_Draw = {
        params = {
            encoder = &encoder,
            panel = view.panel,
        },
    }
    directions: [2]bool = {false, true}
    for reversed in directions {
        testing.expect(t, native.draw_encoder_begin(&encoder, {
            vertices = vertices[:],
            indices = indices[:],
            batches = batches[:],
            commands = commands[:],
            custom = nil,
        }, {100, 100}, {100, 100}))
        anchor, head := 1, 5
        if reversed {
            anchor, head = head, anchor
        }
        draw_presentation_selection(&draw, {
            encoder = &encoder,
            selection = {
                mode = .Wrapped_Text,
                revision = 0,
                anchor = {
                    unit_index = anchor,
                },
                head = {
                    unit_index = head,
                },
                active = true,
                dragging = false,
            },
            view = view,
        })
        testing.expect_value(t, encoder.vertex_count, 8)
        testing.expect_value(t, encoder.scissor_count, 1)
        testing.expect_value(t, encoder.batch_count, 2)
        testing.expect_value(t, batches[0].scissor, {
            x = 25,
            y = 25,
            width = 20,
            height = 20,
        })
        testing.expect_value(t, batches[1].scissor, {
            x = 15,
            y = 45,
            width = 20,
            height = 20,
        })
        for vertex in vertices {
            testing.expect_value(t,
                vertex.color, theme.UI_TEXT_SELECTION_BACKGROUND_COLOR)
        }
    }
}

// Verify offscreen selection does not redraw content and panel scissoring remains in force.
@(test)
dynview_selection_repaint_culls_hidden_fragments :: proc(t: ^testing.T) {
    vertices: [4]native.Draw_Vertex
    indices: [6]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    panel: geometry.Rectangle = {
        x = 10,
        y = 20,
        width = 40,
        height = 60,
    }
    _ = native.draw_encoder_push_scissor(&encoder, panel)
    draw: Presentation_Selection_Draw = {
        params = {
            encoder = &encoder,
            panel = panel,
        },
    }
    draw_presentation_selection_fragment(&draw, {
        x = 10,
        y = 100,
        width = 20,
        height = 20,
    })
    testing.expect_value(t, encoder.vertex_count, 0)
    draw_presentation_selection_fragment(&draw, {
        x = 0,
        y = 10,
        width = 20,
        height = 20,
    })
    testing.expect_value(t, encoder.vertex_count, 4)
    testing.expect_value(t, encoder.scissor_count, 2)
    testing.expect_value(t, batches[0].scissor, {
        x = 10,
        y = 20,
        width = 10,
        height = 10,
    })
    testing.expect_value(t, encoder.statistics.command_overflows, u32(0))
}

// Verify presentation selection emits only its fill, never an outline over the text.
@(test)
dynview_selection_draws_fill_only :: proc(t: ^testing.T) {
    vertices: [4]native.Draw_Vertex
    indices: [6]u32
    batches: [1]native.Draw_Batch
    commands: [1]native.Draw_Command
    encoder: native.Draw_Encoder
    testing.expect(t, native.draw_encoder_begin(&encoder, {
        vertices = vertices[:],
        indices = indices[:],
        batches = batches[:],
        commands = commands[:],
        custom = nil,
    }, {100, 100}, {100, 100}))
    dynview_draw_selection_rect({
        encoder = &encoder,
        color = theme.UI_PRESENTATION_SELECTION_COLOR,
    }, {
        x = 10,
        y = 20,
        width = 40,
        height = 24,
    })
    testing.expect_value(t, encoder.vertex_count, 4)
    testing.expect_value(t, encoder.index_count, 6)
    testing.expect_value(t, encoder.statistics.command_overflows, u32(0))
    for vertex in vertices {
        testing.expect_value(t, vertex.color, theme.UI_PRESENTATION_SELECTION_COLOR)
    }
}

// Verify selection boundaries normalize forward and reverse drags.
@(test)
dynview_selection_test_orders_unit_boundaries :: proc(t: ^testing.T) {
    first: dynviewmodel.Dynview_Selection_Position = {
        unit_index = 1,
    }
    last: dynviewmodel.Dynview_Selection_Position = {
        unit_index = 4,
    }

    start, end := dynview_selection_ordered(last, first)

    testing.expect_value(t, start, first)
    testing.expect_value(t, end, last)
}

// Verify mixed prose clusters and one atomic math source compose in target order.
@(test)
dynview_selection_test_composes_document_units :: proc(t: ^testing.T) {
    source: string = "α + \\frac{a}{b} = c"
    text := transmute([]u8)source
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 2,
            canonical_text = true,
        },
        {
            offset = 2,
            count = 3,
            canonical_text = true,
        },
        {
            offset = 5,
            count = 11,
        },
        {
            offset = 16,
            count = 4,
            canonical_text = true,
        },
    }

    selected := dynview_document_selection_text(text, targets, {
        unit_index = 1,
    }, {
        unit_index = 4,
    })

    testing.expect_value(t, selected, " + \\frac{a}{b} = c")
}

// Verify collapsed and invalid semantic ranges never expose partial storage.
@(test)
dynview_selection_test_rejects_invalid_document_ranges :: proc(t: ^testing.T) {
    text: []u8 = {'a', 'b'}
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 1,
        },
        {
            offset = 2,
            count = 1,
        },
    }

    testing.expect_value(t, dynview_document_selection_text(text, targets, {
        unit_index = 1,
    }, {
        unit_index = 1,
    }), "")
    testing.expect_value(t, dynview_document_selection_text(text, targets, {
        unit_index = 0,
    }, {
        unit_index = 2,
    }), "")
}

// Verify authored separators copy while soft visual line changes remain invisible.
@(test)
dynview_selection_test_composes_only_authored_separators :: proc(t: ^testing.T) {
    text: []u8 = {'a', 'b', 'c', 'd'}
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 1,
        },
        {
            offset = 1,
            count = 1,
        },
        {
            offset = 2,
            count = 1,
            separator_before = .Line,
        },
        {
            offset = 3,
            count = 1,
            separator_before = .Block,
        },
    }

    selected := dynview_document_selection_text(text, targets, {
        unit_index = 0,
    }, {
        unit_index = 4,
    })

    testing.expect_value(t, selected, "ab\nc\n\nd")
    testing.expect_value(t, dynview_document_selection_text(text, targets, {
        unit_index = 2,
    }, {
        unit_index = 4,
    }), "c\n\nd")
}

// Copy a soft-wrap space only when the selection crosses its boundary.
@(test)
dynview_selection_test_copies_soft_wrap_space :: proc(t: ^testing.T) {
    source: string = "alphabeta"
    text := transmute([]u8)source
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 5,
        },
        {
            offset = 5,
            count = 4,
            separator_before = .Space,
        },
    }
    forward := dynview_document_selection_text(text, targets, {
        unit_index = 0,
    }, {
        unit_index = 2,
    })
    reverse := dynview_document_selection_text(text, targets, {
        unit_index = 2,
    }, {
        unit_index = 0,
    })
    suffix := dynview_document_selection_text(text, targets, {
        unit_index = 1,
    }, {
        unit_index = 2,
    })
    prefix := dynview_document_selection_text(text, targets, {
        unit_index = 0,
    }, {
        unit_index = 1,
    })
    testing.expect_value(t, forward, "alpha beta")
    testing.expect_value(t, reverse, "alpha beta")
    testing.expect_value(t, suffix, "beta")
    testing.expect_value(t, prefix, "alpha")
}

// Multiple soft wraps remain spaces while an explicit break remains a newline.
@(test)
dynview_selection_test_copies_mixed_line_boundaries :: proc(t: ^testing.T) {
    source: string = "abcd"
    text := transmute([]u8)source
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 1,
        },
        {
            offset = 1,
            count = 1,
            separator_before = .Space,
        },
        {
            offset = 2,
            count = 1,
            separator_before = .Space,
        },
        {
            offset = 3,
            count = 1,
            separator_before = .Line,
        },
    }
    testing.expect_value(t, dynview_document_selection_text(text, targets, {
        unit_index = 0,
    }, {
        unit_index = 4,
    }), "a b c\nd")
    testing.expect_value(t, dynview_document_selection_text(text, targets, {
        unit_index = 3,
    }, {
        unit_index = 1,
    }), "b c")
}

// Pointer boundaries split the real width of one selectable space.
@(test)
dynview_selection_test_hits_space_midpoint :: proc(t: ^testing.T) {
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            x = 0,
            y = 0,
            width = 10,
            height = 20,
        },
        {
            x = 10,
            y = 0,
            width = 10,
            height = 20,
        },
        {
            x = 20,
            y = 0,
            width = 10,
            height = 20,
        },
    }
    view: Dynview_Selection_View = {
        panel = {
            x = 0,
            y = 0,
            width = 100,
            height = 40,
        },
    }
    before := dynview_document_hit_boundary(targets, view, {12, 10})
    after := dynview_document_hit_boundary(targets, view, {18, 10})
    testing.expect_value(t, before.unit_index, 1)
    testing.expect_value(t, after.unit_index, 2)
}

// Reflow invalidates target indices even if their total count did not change.
@(test)
dynview_selection_test_reflow_invalidates_indices :: proc(t: ^testing.T) {
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    documents: [1]dynviewmodel.Dynview_Document
    targets: [2]dynviewmodel.Dynview_Document_Layout_Copy_Target
    runtime^.content.documents = documents[:]
    runtime^.compile_cache.document_layout_is_valid = true
    runtime^.compile_cache.document_layout_copy_targets = targets[:]
    runtime^.compile_cache.document_layout_revision = 7
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Semantic_Document,
        revision = 7,
        anchor = {
            unit_index = 0,
        },
        head = {
            unit_index = 2,
        },
        active = true,
    }

    runtime^.compile_cache.document_layout_revision = 8
    content := dynview_selection_content(runtime, "")
    dynview_selection_reconcile(&selection, content)

    testing.expect(t, !selection.active)
    testing.expect_value(t, selection.revision, u64(8))
}

// Verify generated list labels copy beside bodies with one newline per item.
@(test)
dynview_selection_test_composes_list_items :: proc(t: ^testing.T) {
    source: string = "1.alph2.bet"
    text := transmute([]u8)source
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            offset = 0,
            count = 2,
            canonical_text = true,
        },
        {
            offset = 2,
            count = 4,
            canonical_text = true,
            separator_before = .Space,
        },
        {
            offset = 6,
            count = 2,
            canonical_text = true,
            separator_before = .Item,
        },
        {
            offset = 8,
            count = 3,
            canonical_text = true,
            separator_before = .Space,
        },
    }

    selected := dynview_document_selection_text(text, targets, {
        unit_index = 4,
    }, {
        unit_index = 0,
    })

    testing.expect_value(t, selected, "1. alph\n2. bet")
}

// Verify UTF-8 unit boundaries map back to exact source byte boundaries.
@(test)
dynview_selection_test_maps_utf8_unit_boundaries :: proc(t: ^testing.T) {
    text := "aαb"

    testing.expect_value(t, dynview_text_byte_boundary(text, 0), 0)
    testing.expect_value(t, dynview_text_byte_boundary(text, 1), 1)
    testing.expect_value(t, dynview_text_byte_boundary(text, 2), 3)
    testing.expect_value(t, dynview_text_byte_boundary(text, 3), 4)
}

// Verify wrapped fallback selection preserves exact authored newline bytes.
@(test)
dynview_selection_test_wrapped_copy_preserves_newlines :: proc(t: ^testing.T) {
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Wrapped_Text,
        active = true,
        anchor = {
            unit_index = 1,
        },
        head = {
            unit_index = 4,
        },
    }

    testing.expect_value(t, dynview_selection_text(nil, selection, "a\nbc"), "\nbc")
}

// Verify semantic selection reads the immutable published document bytes.
@(test)
dynview_selection_test_uses_published_document_text :: proc(t: ^testing.T) {
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    published: []u8 = {'r', 'i', 'g', 'h', 't'}
    runtime^.content.document_text = published[:]
    runtime^.compile_cache.document_text[0] = 'x'
    runtime^.compile_cache.document_layout_copy_targets =
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            {
                offset = 0,
                count = 5,
            },
        }
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Semantic_Document,
        active = true,
        anchor = {
            unit_index = 0,
        },
        head = {
            unit_index = 1,
        },
    }

    testing.expect_value(t, dynview_selection_text(runtime, selection, ""), "right")
}

// Verify selection copy exposes only the visible label, never its hidden destination.
@(test)
dynview_selection_copy_omits_exercise_link_target :: proc(t: ^testing.T) {
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    text := "euclid:exercise/user/phase33Open"
    published: [64]u8
    copy(published[:], transmute([]u8)text)
    runtime^.content.document_text = published[:len(text)]
    label_offset := len("euclid:exercise/user/phase33")
    runtime^.compile_cache.document_layout_copy_targets =
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            {
                offset = label_offset,
                count = 4,
                link_id = 1,
                link_target_offset = 0,
                link_target_count = label_offset,
                canonical_text = true,
            },
        }
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Semantic_Document,
        active = true,
        anchor = {
            unit_index = 0,
        },
        head = {
            unit_index = 1,
        },
    }

    testing.expect_value(t, dynview_selection_text(runtime, selection, ""), "Open")
}

// Verify semantic hit testing chooses the nearest half-open target boundary.
@(test)
dynview_selection_test_hits_semantic_boundaries :: proc(t: ^testing.T) {
    targets: []dynviewmodel.Dynview_Document_Layout_Copy_Target = {
        {
            x = 0,
            y = 0,
            width = 10,
            height = 12,
        },
        {
            x = 10,
            y = 0,
            width = 20,
            height = 12,
        },
    }
    view: Dynview_Selection_View = {
        panel = {
            x = 100,
            y = 50,
            width = 100,
            height = 30,
        },
        text_padding = 5,
    }

    testing.expect_value(t, dynview_document_hit_boundary(
        targets, view, {106, 56}).unit_index, 0)
    testing.expect_value(t, dynview_document_hit_boundary(
        targets, view, {112, 56}).unit_index, 1)
    testing.expect_value(t, dynview_document_hit_boundary(
        targets, view, {129, 56}).unit_index, 2)
}

// Verify content revision and mode changes retire stale logical boundaries.
@(test)
dynview_selection_test_reconciles_content_identity :: proc(t: ^testing.T) {
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Semantic_Document,
        revision = 4,
        anchor = {
            unit_index = 1,
        },
        head = {
            unit_index = 3,
        },
        active = true,
    }

    dynview_selection_reconcile(&selection, {
        mode = .Semantic_Document,
        revision = 5,
        unit_count = 4,
    })

    testing.expect(t, !selection.active)
    testing.expect_value(t, selection.mode,
        dynviewmodel.Dynview_Selection_Mode.Semantic_Document)
    testing.expect_value(t, selection.revision, u64(5))
}

// Verify Ctrl+A selects every unit and Ctrl+C preserves active selection state.
@(test)
dynview_selection_test_keyboard_selects_all :: proc(t: ^testing.T) {
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .A,
            modifiers = {.Control},
        },
    }
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Wrapped_Text,
        revision = 2,
    }

    dynview_selection_update_keyboard(nil, &selection, {
        mode = .Wrapped_Text,
        revision = 2,
        unit_count = 4,
    }, "test", {
        events = events[:],
    })

    testing.expect(t, selection.active)
    testing.expect_value(t, selection.anchor.unit_index, 0)
    testing.expect_value(t, selection.head.unit_index, 4)
    testing.expect_value(t, dynview_selection_text(nil, selection, "test"), "test")
}

// Verify arrows extend and collapse a bounded logical-unit selection.
@(test)
dynview_selection_test_keyboard_moves_and_extends :: proc(t: ^testing.T) {
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Wrapped_Text,
        revision = 2,
        anchor = {
            unit_index = 1,
        },
        head = {
            unit_index = 1,
        },
    }
    events: [1]input.Input_Event = {
        {
            kind = .Press,
            key = .Right,
            modifiers = {.Shift},
        },
    }
    dynview_selection_update_keyboard(nil, &selection, {
        mode = .Wrapped_Text,
        revision = 2,
        unit_count = 4,
    }, "test", {
        events = events[:],
    })
    testing.expect(t, selection.active)
    testing.expect_value(t, selection.anchor.unit_index, 1)
    testing.expect_value(t, selection.head.unit_index, 2)

    events[0] = {
        kind = .Press,
        key = .Right,
    }
    dynview_selection_update_keyboard(nil, &selection, {
        mode = .Wrapped_Text,
        revision = 2,
        unit_count = 4,
    }, "test", {
        events = events[:],
    })
    testing.expect(t, !selection.active)
    testing.expect_value(t, selection.head.unit_index, 2)
    testing.expect_value(t, selection.anchor.unit_index, 2)
}

// Verify Home and End remain clamped to the current logical content.
@(test)
dynview_selection_test_keyboard_home_end_are_bounded :: proc(t: ^testing.T) {
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Semantic_Document,
        revision = 3,
        anchor = {
            unit_index = 2,
        },
        head = {
            unit_index = 2,
        },
    }
    events: [1]input.Input_Event = {
        {
            kind = .Repeat,
            key = .End,
        },
    }
    dynview_selection_update_keyboard(nil, &selection, {
        mode = .Semantic_Document,
        revision = 3,
        unit_count = 5,
    }, "", {
        events = events[:],
    })
    testing.expect_value(t, selection.head.unit_index, 5)
    events[0] = {
        kind = .Press,
        key = .Home,
        modifiers = {.Shift},
    }
    dynview_selection_update_keyboard(nil, &selection, {
        mode = .Semantic_Document,
        revision = 3,
        unit_count = 5,
    }, "", {
        events = events[:],
    })
    testing.expect(t, selection.active)
    testing.expect_value(t, selection.anchor.unit_index, 5)
    testing.expect_value(t, selection.head.unit_index, 0)
}

// Verify a pointer drag captures ownership and finalizes a nonempty range.
@(test)
dynview_selection_test_drag_finalizes_wrapped_range :: proc(t: ^testing.T) {
    selection: dynviewmodel.Dynview_Selection_State = {
        mode = .Wrapped_Text,
        revision = 1,
    }
    owner: viewmodel.Ui_Press_Owner_State
    view: Dynview_Selection_View = {
        panel = {
            x = 0,
            y = 0,
            width = 100,
            height = 30,
        },
        row_height = 20,
        wrap_advance = 8,
        fallback_text = "test",
    }
    dynview_selection_update_mouse({
        selection = &selection,
        press_owner = &owner,
        content = {
            mode = .Wrapped_Text,
            revision = 1,
            unit_count = 4,
        },
        view = view,
        frame = {
            mouse_position = {
                x = 1,
                y = 5,
            },
            mouse_pressed = {.Left},
            mouse_down = {.Left},
        },
    })
    dynview_selection_update_mouse({
        selection = &selection,
        press_owner = &owner,
        content = {
            mode = .Wrapped_Text,
            revision = 1,
            unit_count = 4,
        },
        view = view,
        frame = {
            mouse_position = {
                x = 25,
                y = 5,
            },
            mouse_released = {.Left},
        },
    })

    testing.expect(t, selection.active && !selection.dragging)
    testing.expect(t, !owner.active)
    testing.expect_value(t, dynview_selection_text(nil, selection, "test"), "tes")
}

// Verify adjacent semantic targets merge into one full-line-height underlay.
@(test)
dynview_selection_test_draws_merged_document_line :: proc(t: ^testing.T) {
    vertices: [4]native.Draw_Vertex
    indices: [6]u32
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
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    runtime^.compile_cache.document_layout_lines =
        []dynviewmodel.Dynview_Document_Layout_Line{
            {
                top = 2,
                bottom = 20,
            },
        }
    runtime^.compile_cache.document_layout_copy_targets =
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            {
                line_index = 0,
                x = 10,
                y = 7,
                width = 8,
                height = 9,
            },
            {
                line_index = 0,
                x = 22,
                y = 7,
                width = 12,
                height = 9,
            },
        }

    dynview_draw_selection({
        encoder = &encoder,
        runtime = runtime,
        selection = {
            mode = .Semantic_Document,
            revision = 0,
            anchor = {
                unit_index = 0,
            },
            head = {
                unit_index = 2,
            },
            active = true,
            dragging = false,
        },
        view = {
            panel = {
                x = 100,
                y = 40,
                width = 80,
                height = 50,
            },
            text_padding = 5,
            scroll_y = 3,
        },
        color = color.WHITE,
    })

    testing.expect_value(t, encoder.vertex_count, 4)
    testing.expect_value(t, vertices[0].position, {115, 44})
    testing.expect_value(t, vertices[2].position, {139, 62})
}

// Verify multi-line semantic selection extends only continuation edges.
@(test)
dynview_selection_test_draws_document_continuation_bands :: proc(t: ^testing.T) {
    vertices: [12]native.Draw_Vertex
    indices: [18]u32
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
    runtime := new(dynviewmodel.Dynview_System, context.allocator)
    defer free(runtime, context.allocator)
    runtime^.compile_cache.document_layout_lines =
        []dynviewmodel.Dynview_Document_Layout_Line{
            {
                top = 0,
                bottom = 10,
            }, {
                top = 14,
                bottom = 24,
            },
            {
                top = 28,
                bottom = 38,
            },
        }
    runtime^.compile_cache.document_layout_copy_targets =
        []dynviewmodel.Dynview_Document_Layout_Copy_Target{
            {
                line_index = 0,
                x = 20,
                width = 10,
            },
            {
                line_index = 1,
                x = 6,
                width = 8,
            },
            {
                line_index = 2,
                x = 12,
                width = 9,
            },
        }

    dynview_draw_selection({
        encoder = &encoder,
        runtime = runtime,
        selection = {
            mode = .Semantic_Document,
            revision = 0,
            anchor = {
                unit_index = 0,
            },
            head = {
                unit_index = 3,
            },
            active = true,
            dragging = false,
        },
        view = {
            panel = {
                x = 10,
                y = 20,
                width = 100,
                height = 60,
            },
            text_padding = 5,
        },
        color = color.WHITE,
    })

    testing.expect_value(t, encoder.vertex_count, 12)
    testing.expect_value(t, vertices[0].position, {35, 25})
    testing.expect_value(t, vertices[2].position, {105, 35})
    testing.expect_value(t, vertices[4].position, {15, 39})
    testing.expect_value(t, vertices[6].position, {105, 49})
    testing.expect_value(t, vertices[8].position, {15, 53})
    testing.expect_value(t, vertices[10].position, {36, 63})
}

// Verify wrapped selection uses full rows with partial outer fragments.
@(test)
dynview_selection_test_draws_wrapped_row_bands :: proc(t: ^testing.T) {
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
    }, {100, 100}, {100, 100}))

    dynview_draw_selection({
        encoder = &encoder,
        selection = {
            mode = .Wrapped_Text,
            revision = 0,
            anchor = {
                unit_index = 1,
            },
            head = {
                unit_index = 5,
            },
            active = true,
            dragging = false,
        },
        view = {
            panel = {
                x = 10,
                y = 20,
                width = 40,
                height = 60,
            },
            text_padding = 5,
            row_height = 20,
            wrap_advance = 10,
            fallback_text = "abcdef",
        },
        color = color.WHITE,
    })

    testing.expect_value(t, encoder.vertex_count, 8)
    testing.expect_value(t, vertices[0].position, {25, 25})
    testing.expect_value(t, vertices[2].position, {45, 45})
    testing.expect_value(t, vertices[4].position, {15, 45})
    testing.expect_value(t, vertices[6].position, {35, 65})
}
