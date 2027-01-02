package uioverlay

import core "../../../core"
import viewmodel "../model"
import native "../../native"
import viewmessages "../../messages"
import uisemantics "../semantics"
import uiwidgets "../widgets"
import theme "../theme"
import uuid "core:encoding/uuid"

// Mark only the exact destructive checkbox; Favorites uses the separate Star.
membership_confirming :: proc(
    state: ^core.Euclid_General_State, collection_id: uuid.Identifier) -> bool {
    return state^.ui_runtime.membership.target_kind == .Saved_Recording &&
        state^.ui_runtime.recording_removal.placement.collection_id == collection_id &&
        saved_recording_confirmation(state).collection_id == collection_id
}

// Use the same non-color warning for the visible row and its accessible name.
membership_row_label :: proc(
    state: ^core.Euclid_General_State, title: string, confirming: bool) -> string {
    return viewmessages.shell_message(state, .Animation_Confirm_Recording_Delete) if
        confirming else title
}

// Consume UUID/opening-qualified native commands without allowing a stale popup to retarget.
membership_commands :: proc(state: ^core.Euclid_General_State) {
    menu := &state.ui_runtime.membership
    if !menu.active {
        return
    }
    focus := state.ui_runtime.semantic_focus
    for command in focus.commands[:focus.command_count] {
        if command.target.domain != .Collection_Membership ||
            command.target != membership_id(menu, command.target.stable_id) {
            continue
        }
        if command.kind == .Toggle {
            if membership_request(state, command.target.stable_id) {
                uisemantics.semantic_command_consumed(focus, command.accessibility.token)
            } else {
                uisemantics.semantic_command_rejected(focus, command.accessibility.token)
            }
        }
        if command.kind == .Focus {
            membership_focus(state, command.target.stable_id)
        }
    }
}

// Publish real checkbox roles with accepted values and the same clipped geometry as pointer input.
membership_publish_row :: proc(state: ^core.Euclid_General_State, index: int) {
    menu := &state.ui_runtime.membership
    set := &state.preferences_runtime.collections_state
    head := &set.collections[menu.order[index]]
    params := membership_checkbox(state, index, {})
    states: viewmodel.Ui_Node_State = {.Visible, .Focusable}
    if params.enabled {
        states += {.Enabled}
    }
    if params.checked {
        states += {.Checked}
    }
    if !params.enabled && (head.is_read_only ||
        state^.ui_runtime.sharing.edit_admission_blocked ||
        state^.ui_runtime.sharing.collection_edit_locked) {
        states += {.Read_Only}
    }
    _ = uisemantics.semantic_register_control(state.ui_runtime.semantic_focus, {
        id = membership_id(menu, head.id),
        parent = membership_id(menu),
        role = .Checkbox,
        states = states,
        actions = {.Focus, .Toggle},
        traversal_order = u32(index),
        bounds = membership_row(menu, index),
        clip_bounds = menu.clip,
        label = membership_row_label(state, string(head.name[:head.name_length]),
            membership_confirming(state, head.id)),
    })
}

// Final geometry validation happens after splitters, layout and selection commits.
membership_prepare :: proc(state: ^core.Euclid_General_State) {
    menu := &state.ui_runtime.membership
    if !menu.active {
        return
    }
    if !membership_valid(state) || !membership_order(state) {
        membership_close(state, false)
        return
    }
    membership_place(state)
    focused := state.ui_runtime.semantic_focus.logical_focus
    if focused.domain == .Collection_Membership && focused.generation == menu.serial &&
        focused.stable_id != menu.focused {
        membership_focus(state, focused.stable_id)
    }
    _ = uisemantics.semantic_register_control(state.ui_runtime.semantic_focus, {
        id = membership_id(menu),
        role = .Panel,
        states = {.Visible, .Enabled},
        modal = true,
        bounds = menu.bounds,
        clip_bounds = menu.bounds,
        label = viewmessages.shell_message(state, .Animation_Add_Collections),
    })
    for index in 0..<menu.count {
        membership_publish_row(state, index)
    }
}

// Draw accepted checkboxes and borrowed labels inside a scroll-clipped destination list.
membership_draw_row :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder, index: int) {
    menu := &state.ui_runtime.membership
    row := membership_row(menu, index)
    if row.y + row.height <= menu.clip.y || row.y >= menu.clip.y + menu.clip.height {
        return
    }
    head := &state.preferences_runtime.collections_state.collections[menu.order[index]]
    params := membership_checkbox(state, index, {})
    if head.id == menu.focused &&
        state.ui_runtime.semantic_focus.focus_origin == .Keyboard {
        uiwidgets.draw_encoded_focus_ring(encoder, row,
            theme.ui_control_size_scale(menu.control_size_percent))
    }
    uiwidgets.draw_encoded_checkbox_geometry(encoder, params.rect, params.checked,
        theme.ui_control_size_scale(menu.control_size_percent))
    label := row
    scale := theme.ui_control_size_scale(menu.control_size_percent)
    label.x += 28 * scale
    label.width -= 28 * scale
    confirming := membership_confirming(state, head.id)
    role := theme.Color_Role.Text if params.enabled else .Disabled_Text
    context_menu_draw_label(state, encoder, membership_row_label(
        state, string(head.name[:head.name_length]), confirming), label,
        .Error_Text if confirming else role)
}

// Paint the popup after ordinary UI; labels never retain pointers across content reloads.
draw_encoded_membership :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    menu := &state.ui_runtime.membership
    if !menu.active {
        return
    }
    scale := theme.ui_control_size_scale(menu.control_size_percent)
    _ = uiwidgets.surface_shadow_draw(encoder, menu.bounds, .High)
    _ = native.draw_encoder_rectangle(
        encoder, menu.bounds, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, menu.bounds, scale, theme.UI_BORDER_COLOR)
    _ = native.draw_encoder_push_scissor(encoder, menu.bounds)
    context_menu_draw_label(state, encoder,
        viewmessages.shell_message(state, .Animation_Add_Collections), {
            x = menu.bounds.x + 8*scale,
            y = menu.bounds.y + 4*scale,
            width = menu.bounds.width - 16*scale,
            height = menu.header_height - 8*scale,
        }, .Text)
    _ = native.draw_encoder_push_scissor(encoder, menu.clip)
    for index in 0..<menu.count {
        membership_draw_row(state, encoder, index)
    }
    _ = native.draw_encoder_pop_scissor(encoder)
    scrolling := uiwidgets.scroll_container_visual(menu.clip,
        f32(menu.count)*menu.row_height, menu.scroll_y, menu.row_height * 3,
        menu.control_size_percent)
    uiwidgets.draw_encoded_scrollbar(encoder, scrolling.scrollbar)
    _ = native.draw_encoder_pop_scissor(encoder)
}
