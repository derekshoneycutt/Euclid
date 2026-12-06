package uioverlay

import core "../../../core"
import contentdata "../../../core/content"
import geometry "../../../core/geometry"
import dyncore "../../../dynview/core"
import view_font "../../font"
import input "../../input"
import native "../../native"
import terminalview "../../terminal"
import ui_dynview "../dynview"
import julia "../../../bridge/host"
import log "core:log"
import viewmodel "../model"
import viewmessages "../../messages"
import viewtext "../text"
import uisemantics "../semantics"
import theme "../theme"
import uiwidgets "../widgets"
import uipresentation "../presentation"
import uiterminal "../terminal"

CONTEXT_MENU_PADDING :: f32(8)
CONTEXT_MENU_ROW_HEIGHT :: f32(28)

// context_menu_padding preserves geometry for popup state initialized by older callers.
context_menu_padding :: #force_inline proc(
    menu: ^viewmodel.Ui_Context_Menu_State) -> f32 {
    return CONTEXT_MENU_PADDING if menu^.padding <= 0 else menu^.padding
}

// context_menu_row_height preserves geometry for popup state initialized by older callers.
context_menu_row_height :: #force_inline proc(
    menu: ^viewmodel.Ui_Context_Menu_State) -> f32 {
    return CONTEXT_MENU_ROW_HEIGHT if menu^.row_height <= 0 else menu^.row_height
}

// context_menu_id qualifies popup nodes by their opening generation.
context_menu_id :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    local_id: int = 0) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Context_Menu,
        local_id = u64(local_id),
        generation = menu^.generation,
    }
}

// context_menu_focus publishes the current enabled item or empty-menu container.
context_menu_focus :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State) {
    local_id := menu^.focused + 1
    semantic_focus^.logical_focus = context_menu_id(menu, local_id)
    semantic_focus^.focus_origin = .Keyboard
    menu^.focus_changed = true
}

// context_menu_close releases popup focus without overriding an outside click.
context_menu_close :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    restore: bool) {
    menu^.active = false
    menu^.focus_changed = restore
    if restore {
        semantic_focus^.logical_focus = menu^.target
        semantic_focus^.focus_origin = .Keyboard
        menu^.focus_changed = true
    } else if semantic_focus^.logical_focus.domain == .Context_Menu {
        uisemantics.semantic_clear_pointer_focus(semantic_focus)
    }
}

// context_menu_move finds one enabled command, wrapping once through bounded storage.
context_menu_move :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    direction: int, edge: bool = false) {
    index := menu^.focused
    if edge {
        index = -1 if direction > 0 else menu^.count
    }
    for _ in 0..<menu^.count {
        index = (index + direction + menu^.count) % menu^.count
        if menu^.items[index].enabled {
            menu^.focused = index
            return
        }
    }
    menu^.focused = -1
}

// context_menu_item_rect returns one row's shared drawing and hit-test geometry.
context_menu_item_rect :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    index: int) -> geometry.Rectangle {
    padding := context_menu_padding(menu)
    row_height := context_menu_row_height(menu)
    return {
        x = menu^.bounds.x + padding,
        y = menu^.bounds.y + padding + f32(index)*row_height,
        width = menu^.bounds.width - 2*padding,
        height = row_height,
    }
}

// context_menu_hit resolves a row without admitting its disabled action.
context_menu_hit :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State, point: geometry.Vector2) -> int {
    for index in 0..<menu^.count {
        if geometry.rectangle_contains(context_menu_item_rect(menu, index), point) {
            return index
        }
    }
    return -1
}

// context_menu_paste_available preserves prompt readiness and foreground ownership.
context_menu_paste_available :: proc(state: ^core.Euclid_General_State) -> bool {
    term := &state^.terminal
    return term^.initialized && term^.julia_session_ready &&
        (state^.shell.phase == .Running ||
         !term^.awaiting_eval && term^.banner_ready && state^.shell.phase == .Inactive)
}

// context_menu_target_valid rejects changed content, processes, and hidden geometry.
context_menu_target_valid :: proc(state: ^core.Euclid_General_State) -> bool {
    menu := &state^.ui_runtime.context_menu
    if !uipresentation.ui_presentation_is_visible(
        &state^.ui_runtime.presentation) ||
        menu^.window != state^.ui_runtime.layout.window ||
        menu^.text_size_percent !=
            state^.ui_runtime.preferences.values.interface.text_size_percent ||
        menu^.control_size_percent !=
            state^.ui_runtime.preferences.values.interface.control_size_percent ||
        menu^.viewport != uiwidgets.text_content_panel(
            state^.ui_runtime.layout.ui_regions.text_rect) {
        return false
    }
    if menu^.target.domain == .Terminal {
        return uiterminal.is_terminal_selected(state) &&
            !state^.terminal.history_explorer.active &&
            menu^.target == uiterminal.terminal_semantic_id(state) &&
            menu^.process_id == u64(state^.shell.operation_id.slot) &&
            menu^.process_generation == state^.shell.operation_id.generation
    }
    if context_menu_is_exercise_target(menu^.target) {
        _, visible := uipresentation.presentation_current_link(state, menu^.target)
        return visible && menu^.content_revision == state^.dynview.content.revision
    }
    return !uiterminal.is_terminal_selected(state) &&
        menu^.content_revision == state^.dynview.content.revision &&
        menu^.target == uipresentation.presentation_semantic_id(state)
}

// context_menu_refresh derives availability without reading clipboard content.
context_menu_refresh :: proc(state: ^core.Euclid_General_State) {
    menu := &state^.ui_runtime.context_menu
    if context_menu_is_exercise_target(menu^.target) {
        menu^.items[0].enabled = true
        menu^.items[1].enabled = true
        return
    }
    if menu^.target.domain == .Terminal {
        term := &state^.terminal
        start, end := terminalview.terminal_selection_ordered(
            term^.view_selection_anchor, term^.view_selection_head)
        menu^.items[0].enabled = term^.view_selection_active && start != end
        menu^.items[1].enabled = context_menu_paste_available(state)
    } else {
        text := julia.current_view_snapshot_text(state)
        content := ui_dynview.dynview_selection_content(&state^.dynview, text)
        selection := &state^.ui_runtime.presentation.selection
        ui_dynview.dynview_selection_reconcile(selection, content)
        menu^.items[0].enabled = selection^.active &&
            selection^.anchor.unit_index != selection^.head.unit_index
        menu^.items[1].enabled = content.unit_count > 0
    }
    if menu^.focused >= 0 && !menu^.items[menu^.focused].enabled {
        context_menu_move(menu, 1)
    }
}

// Distinguish the document node from its generation-qualified exercise controls.
context_menu_is_exercise_target :: #force_inline proc(
    target: viewmodel.Ui_Node_Id) -> bool {
    return target.domain == .Presentation && target.local_id != 0
}

// Admit one command and copy its label into bounded popup-owned storage.
context_menu_append_item :: proc(
    state: ^core.Euclid_General_State,
    command: viewmodel.Ui_Context_Command,
    message: contentdata.Content_Message_Id) -> bool {
    menu := &state^.ui_runtime.context_menu
    if menu^.count >= len(menu^.items) || command == .None {
        log.warn("context_menu_item_rejected reason=capacity_or_command")
        return false
    }
    item := &menu^.items[menu^.count]
    label := viewmessages.shell_message(state, message)
    if len(label) == 0 || len(label) > len(item^.label) {
        log.warn("context_menu_item_rejected reason=label")
        return false
    }
    item^.command = command
    item^.label_length = len(label)
    copy(item^.label[:], label)
    menu^.count += 1
    return true
}

// Measure admitted labels with a conservative minimum width for unprepared fonts.
context_menu_size :: proc(state: ^core.Euclid_General_State) -> geometry.Vector2 {
    menu := &state^.ui_runtime.context_menu
    width := f32(140)
    padding := context_menu_padding(menu)
    face := view_font.cache_borrow(&state^.font_cache, .Regular)
    font_size := theme.ui_font_size(menu^.text_size_percent)
    if context_menu_is_exercise_target(menu^.target) {
        return context_menu_exercise_size(menu, face, font_size)
    }
    for &item in menu^.items[:menu^.count] {
        measured_width, measured := viewtext.ui_text_measure_monospace(
            string(item.label[:item.label_length]), face, font_size, 0)
        if measured {
            width = max(width, measured_width + 2*padding)
        }
    }
    return {width, 2*padding + f32(menu^.count)*context_menu_row_height(menu)}
}

// Use the drawing font's column advance for wrapping, even before glyphs are ready.
context_menu_wrap_advance :: proc(face: view_font.Font_Face, percent: int) -> f32 {
    advance, valid := viewtext.ui_text_column_advance(face, theme.ui_font_size(percent))
    return advance if valid else theme.ui_scaled_metric(theme.TEXT_WRAP_ADVANCE, percent)
}

// Fit both exercise commands into the window without cutting off descriptions.
context_menu_exercise_size :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State, face: view_font.Font_Face,
    font_size: f32) -> geometry.Vector2 {
    padding := context_menu_padding(menu)
    advance := context_menu_wrap_advance(face, menu^.text_size_percent)
    width := f32(140)
    for &item in menu^.items[:menu^.count] {
        label := string(item.label[:item.label_length])
        measured, valid := viewtext.ui_text_measure_monospace(label, face, font_size, 0)
        if !valid {
            measured = f32(len(label))*advance
        }
        width = max(width, measured+2*padding)
    }
    width = min(width, f32(menu^.window.width))
    chars := dyncore.chars_per_text_row(width-2*padding, advance)
    lines := 1
    for &item in menu^.items[:menu^.count] {
        lines = max(lines, dyncore.count_wrapped_text_rows(
            string(item.label[:item.label_length]), chars))
    }
    menu^.row_height = max(menu^.row_height, f32(lines)*font_size+2*padding)
    return {width, 2*padding + f32(menu^.count)*menu^.row_height}
}

// Supply surface commands independently of popup navigation and rendering.
context_menu_surface_items :: proc(state: ^core.Euclid_General_State) -> bool {
    if context_menu_is_exercise_target(state^.ui_runtime.context_menu.target) {
        return context_menu_append_item(
            state, .Open_In_Builder, .Context_Open_Exercise_Builder) &&
            context_menu_append_item(
                state, .Open_In_Terminal, .Context_Open_Exercise_Terminal)
    }
    if !context_menu_append_item(state, .Copy, .Context_Copy) {
        return false
    }
    if state^.ui_runtime.context_menu.target.domain == .Terminal {
        return context_menu_append_item(state, .Paste, .Context_Paste)
    }
    return context_menu_append_item(state, .Select_All, .Context_Select_All)
}

// context_menu_place keeps the popup inside the current logical window.
context_menu_place :: proc(
    anchor: geometry.Vector2, size: geometry.Vector2,
    window: viewmodel.Ui_Window_Metrics) -> geometry.Rectangle {
    width := min(size.x, f32(window.width))
    height := min(size.y, f32(window.height))
    return {
        x = max(0, min(anchor.x, f32(window.width)-width)),
        y = max(0, min(anchor.y, f32(window.height)-height)),
        width = width,
        height = height,
    }
}

// context_menu_open records an immutable target while preserving selection and cursor.
context_menu_open :: proc(
    state: ^core.Euclid_General_State,
    target: viewmodel.Ui_Node_Id, anchor: geometry.Vector2) {
    runtime := &state^.ui_runtime
    menu := &runtime^.context_menu
    generation := menu^.generation + 1
    capture := menu^.captured_buttons
    swallowed := menu^.swallowed_activation_keys
    caret := menu^.keyboard_anchor
    scale := theme.ui_control_size_scale(
        runtime^.preferences.values.interface.control_size_percent)
    padding := CONTEXT_MENU_PADDING * scale
    menu^ = {
        active = true,
        target = target,
        generation = generation,
        content_revision = state^.dynview.content.revision,
        process_id = u64(state^.shell.operation_id.slot),
        process_generation = state^.shell.operation_id.generation,
        focused = -1,
        pressed_item = -1,
        captured_buttons = capture,
        swallowed_activation_keys = swallowed,
        keyboard_anchor = caret,
        window = runtime^.layout.window,
        viewport = uiwidgets.text_content_panel(runtime^.layout.ui_regions.text_rect),
        text_size_percent =
            runtime^.preferences.values.interface.text_size_percent,
        control_size_percent =
            runtime^.preferences.values.interface.control_size_percent,
        padding = padding,
        row_height = CONTEXT_MENU_ROW_HEIGHT * scale,
    }
    if !context_menu_surface_items(state) {
        context_menu_close(menu, runtime^.semantic_focus, false)
        return
    }
    context_menu_refresh(state)
    context_menu_move(menu, 1)
    menu^.bounds = context_menu_place(
        anchor, context_menu_size(state), runtime^.layout.window)
    runtime^.input.interaction.logical_focus =
        {
            kind = .Terminal,
        } if target.domain == .Terminal else viewmodel.Ui_Focus_Target{
            kind = .Presentation,
        }
    context_menu_focus(menu, runtime^.semantic_focus)
}

// context_menu_keyboard_anchor uses current prepared caret geometry or pane fallback.
context_menu_keyboard_anchor :: proc(
    state: ^core.Euclid_General_State) -> geometry.Vector2 {
    scale := theme.ui_control_size_scale(
        state^.ui_runtime.preferences.values.interface.control_size_percent)
    padding := CONTEXT_MENU_PADDING * scale
    panel := uiwidgets.text_content_panel(state^.ui_runtime.layout.ui_regions.text_rect)
    caret := state^.ui_runtime.context_menu.keyboard_anchor
    if uiterminal.is_terminal_selected(state) && caret.height > 0 {
        return {
            max(panel.x, min(caret.x, panel.x+panel.width-padding)),
            max(panel.y,
                min(caret.y+caret.height, panel.y+panel.height-padding)),
        }
    }
    selection := state^.ui_runtime.presentation.selection
    targets := state^.dynview.compile_cache.document_layout_copy_targets
    if selection.active && selection.mode == .Semantic_Document && len(targets) > 0 {
        index := max(0, min(selection.head.unit_index-1, len(targets)-1))
        rect := ui_dynview.dynview_document_target_rect(targets[index], {
            panel = panel,
            scroll_y = state^.ui_runtime.presentation.text_scroll_y,
            text_padding = theme.TEXT_PADDING,
        })
        return {
            max(panel.x, min(rect.x, panel.x+panel.width-padding)),
            max(panel.y,
                min(rect.y+rect.height, panel.y+panel.height-padding)),
        }
    }
    return {panel.x + padding, panel.y + padding}
}

// context_menu_pointer_target admits content presses without stealing child capture.
context_menu_pointer_target :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    child_capture: bool) -> viewmodel.Ui_Node_Id {
    runtime := &state^.ui_runtime
    if !frame.window_focused || runtime^.input.press_owner.active || child_capture ||
        !uipresentation.ui_presentation_is_visible(&runtime^.presentation) {
        return {}
    }
    panel := uiwidgets.text_content_panel(runtime^.layout.ui_regions.text_rect)
    panel.width -= theme.ui_control_size_metric(
        theme.SCROLLBAR_WIDTH,
        runtime^.preferences.values.interface.control_size_percent)
    if !geometry.rectangle_contains(panel, uiwidgets.input_frame_mouse_position(frame)) {
        return {}
    }
    if uiterminal.is_terminal_selected(state) {
        if terminalview.terminal_mouse_reporting_owns_pointer(&state^.terminal, frame) {
            return {}
        }
        if !state^.terminal.initialized || !state^.terminal.julia_session_ready ||
            state^.terminal.history_explorer.active {
            return {}
        }
        return uiterminal.terminal_semantic_id(state)
    }
    link := uipresentation.presentation_link_at_pointer(
        state, uiwidgets.input_frame_mouse_position(frame))
    if link != (viewmodel.Ui_Node_Id{}) {
        return link
    }
    return uipresentation.presentation_semantic_id(state)
}

// context_menu_activate retains exactly one validated owner command.
context_menu_activate :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    index: int) {
    if index < 0 || index >= menu^.count || !menu^.items[index].enabled {
        return
    }
    menu^.pending = menu^.items[index].command
    context_menu_close(menu, semantic_focus, true)
}

// Apply directional keys independently of command activation and dismissal.
context_menu_navigation_key :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State, key: input.Input_Key) -> bool {
    #partial switch key {
    case .Down:
        context_menu_move(menu, 1)
    case .Up:
        context_menu_move(menu, -1)
    case .Home:
        context_menu_move(menu, 1, true)
    case .End:
        context_menu_move(menu, -1, true)
    case:
        return false
    }
    return true
}

// context_menu_key applies popup-only navigation without Terminal key interpretation.
context_menu_key :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    event: input.Input_Event) {
    if event.kind != .Press && event.kind != .Repeat {
        return
    }
    if context_menu_navigation_key(menu, event.key) {
        context_menu_focus(menu, semantic_focus)
        return
    }
    #partial switch event.key {
    case .Enter, .Space:
        menu^.swallowed_activation_keys |= 1 if event.key == .Enter else 2
        if event.kind == .Press {
            context_menu_activate(menu, semantic_focus, menu^.focused)
        }
    case .Escape:
        context_menu_close(menu, semantic_focus, true)
    case .Tab:
        if event.kind != .Press {
            return
        }
        context_menu_close(menu, semantic_focus, true)
        snapshot := uisemantics.semantic_snapshot(semantic_focus)
        next := uisemantics.semantic_next_tab_stop(
            snapshot, menu^.target, .Shift in event.modifiers)
        if next >= 0 {
            semantic_focus^.logical_focus = snapshot^.nodes[next].id
        }
    }
    if menu^.active {
        context_menu_focus(menu, semantic_focus)
    }
}

// context_menu_opening_key recognizes reserved Euclid popup chords.
context_menu_opening_key :: proc(event: input.Input_Event) -> bool {
    return event.kind == .Press &&
        (event.key == .Menu && event.modifiers == {} ||
         event.key == .F10 && event.modifiers == {.Shift})
}

// context_menu_route_keyboard claims popup events and their correlated text.
context_menu_route_keyboard :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    claims: ^input.Input_Event_Claim_State) {
    menu := &state^.ui_runtime.context_menu
    owned := menu^.active || menu^.pending != .None
    for event, index in frame.events {
        bit := u8(1) if event.key == .Enter else u8(2) if event.key == .Space else u8(0)
        if bit != 0 && menu^.swallowed_activation_keys & bit != 0 {
            _ = input.input_event_claim(frame, index, claims)
            if event.kind == .Release {
                menu^.swallowed_activation_keys &= ~bit
            }
            continue
        }
        if !owned && frame.window_focused && context_menu_opening_key(event) {
            target := state^.ui_runtime.semantic_focus^.logical_focus
            if context_menu_open_at_focus(state, target) {
                owned = true
            }
        } else if menu^.active {
            context_menu_key(menu, state^.ui_runtime.semantic_focus, event)
        }
        if owned {
            _ = input.input_event_claim(frame, index, claims)
        }
    }
}

// Anchor keyboard and accessibility popup requests to their actual link or pane.
context_menu_open_at_focus :: proc(
    state: ^core.Euclid_General_State, target: viewmodel.Ui_Node_Id) -> bool {
    if context_menu_is_exercise_target(target) {
        link, visible := uipresentation.presentation_current_link(state, target)
        if !visible {
            return false
        }
        bounds := link.bounds
        context_menu_open(state, target, {bounds.x, bounds.y+bounds.height})
        return state^.ui_runtime.context_menu.active
    }
    if target == uipresentation.presentation_semantic_id(state) &&
        !uiterminal.is_terminal_selected(state) ||
        target == uiterminal.terminal_semantic_id(state) &&
        uiterminal.is_terminal_selected(state) {
        context_menu_open(state, target, context_menu_keyboard_anchor(state))
        return state^.ui_runtime.context_menu.active
    }
    return false
}

// Retain all popup presses, activating only a matching left-button release.
context_menu_pointer_items :: proc(
    menu: ^viewmodel.Ui_Context_Menu_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    frame: input.Input_Frame,
    result: input.Input_Frame, captured: input.Input_Mouse_Buttons) {
    point := uiwidgets.input_frame_mouse_position(frame)
    inside := geometry.rectangle_contains(menu^.bounds, point)
    index := context_menu_hit(menu, point)
    if inside {
        menu^.captured_buttons |= transmute(u8)result.mouse_pressed
        if index >= 0 && menu^.items[index].enabled && frame.mouse_moved {
            menu^.focused = index
            context_menu_focus(menu, semantic_focus)
        }
        if .Left in result.mouse_pressed {
            menu^.pressed_item = index
        }
    }
    if .Left in frame.mouse_released && .Left in captured {
        if inside && index == menu^.pressed_item {
            context_menu_activate(menu, semantic_focus, index)
        }
        menu^.pressed_item = -1
    }
}

// context_menu_route_pointer isolates complete popup pointer transactions.
context_menu_route_pointer :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    child_capture: bool) -> input.Input_Frame {
    menu := &state^.ui_runtime.context_menu
    result := frame
    captured := transmute(input.Input_Mouse_Buttons)menu^.captured_buttons
    result.mouse_pressed -= captured
    result.mouse_released -= captured
    result.mouse_down -= captured
    menu^.captured_buttons = transmute(u8)(captured & frame.mouse_down)
    inside_existing := menu^.active && geometry.rectangle_contains(
        menu^.bounds, uiwidgets.input_frame_mouse_position(frame))
    if .Right in result.mouse_pressed && !inside_existing {
        target := context_menu_pointer_target(state, frame, child_capture)
        if target != (viewmodel.Ui_Node_Id{}) {
            context_menu_open(state, target, uiwidgets.input_frame_mouse_position(frame))
            menu^.captured_buttons |= transmute(u8)input.Input_Mouse_Buttons{.Right}
        } else if menu^.active {
            context_menu_close(menu, state^.ui_runtime.semantic_focus, false)
            return result
        }
    }
    if !menu^.active {
        return result
    }
    point := uiwidgets.input_frame_mouse_position(frame)
    inside := geometry.rectangle_contains(menu^.bounds, point)
    if !inside && card(result.mouse_pressed - {.Right}) > 0 {
        context_menu_close(menu, state^.ui_runtime.semantic_focus, false)
        return result
    }
    context_menu_pointer_items(
        menu, state^.ui_runtime.semantic_focus, frame, result, captured)
    return input.input_frame_filter_pointer(result, {.Screen_Position})
}

// context_menu_route runs before ordinary routing and returns only unowned input.
context_menu_route :: proc(
    state: ^core.Euclid_General_State, frame: input.Input_Frame,
    storage: []input.Input_Event, child_capture: bool) -> input.Input_Frame {
    menu := &state^.ui_runtime.context_menu
    if menu^.active && (!frame.window_focused || !context_menu_target_valid(state)) {
        context_menu_close(menu, state^.ui_runtime.semantic_focus, false)
    }
    if menu^.active {
        context_menu_refresh(state)
    }
    result := context_menu_route_pointer(state, frame, child_capture)
    claims: input.Input_Event_Claim_State
    context_menu_route_keyboard(state, result, &claims)
    return input.input_frame_copy_unclaimed_events(result, &claims, storage)
}

// context_menu_publish registers content-free popup nodes in the staged hierarchy.
context_menu_publish :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime
    menu := &runtime^.context_menu
    if !menu^.active {
        return
    }
    id := context_menu_id(menu)
    _ = uisemantics.semantic_register_control(runtime^.semantic_focus, {
        id = id,
        parent = menu^.target,
        role = .Menu,
        states = {.Visible, .Enabled, .Focusable},
        actions = {.Focus},
        bounds = menu^.bounds,
        clip_bounds = menu^.bounds,
        label = viewmessages.shell_message(state, .Context_Menu_Label),
    })
    for &item, index in menu^.items[:menu^.count] {
        states: viewmodel.Ui_Node_State = {.Visible, .Focusable}
        if item.enabled {
            states += {.Enabled}
        }
        _ = uisemantics.semantic_register_control(runtime^.semantic_focus, {
            id = context_menu_id(menu, index+1),
            parent = id,
            role = .Menu_Item,
            states = states,
            actions = {.Focus, .Activate},
            bounds = context_menu_item_rect(menu, index),
            clip_bounds = menu^.bounds,
            label = string(item.label[:item.label_length]),
        })
    }
}

// context_menu_prepare converges native popup requests before semantic publication.
context_menu_prepare :: proc(state: ^core.Euclid_General_State) {
    runtime := &state^.ui_runtime
    menu := &runtime^.context_menu
    if menu^.active && !context_menu_target_valid(state) {
        context_menu_close(menu, runtime^.semantic_focus, false)
    }
    requested := menu^.requested_link
    menu^.requested_link = {}
    if !menu^.active && menu^.pending == .None &&
       context_menu_is_exercise_target(requested) {
        _ = context_menu_open_at_focus(state, requested)
    }
    commands := runtime^.semantic_focus^.commands[:runtime^.semantic_focus^.command_count]
    for command in commands {
        if command.kind == .Show_Context_Menu && menu^.pending == .None {
            _ = context_menu_open_at_focus(state, command.target)
        }
        if menu^.active &&
            command.target == context_menu_id(menu, int(command.target.local_id)) &&
            command.kind == .Activate {
            context_menu_activate(
                menu, runtime^.semantic_focus, int(command.target.local_id)-1)
        }
    }
    if menu^.active {
        context_menu_refresh(state)
        focused := runtime^.semantic_focus^.logical_focus
        if focused.domain == .Context_Menu && focused.local_id > 0 {
            menu^.focused = int(focused.local_id)-1
        }
        context_menu_publish(state)
    }
}

// context_menu_execute_presentation applies the shared selection representation.
context_menu_execute_presentation :: proc(
    state: ^core.Euclid_General_State, command: viewmodel.Ui_Context_Command) {
    text := julia.current_view_snapshot_text(state)
    content := ui_dynview.dynview_selection_content(&state^.dynview, text)
    selection := &state^.ui_runtime.presentation.selection
    ui_dynview.dynview_selection_reconcile(selection, content)
    if command == .Select_All {
        ui_dynview.dynview_selection_select_all(selection, content.unit_count)
    } else if command == .Copy {
        if !ui_dynview.dynview_selection_copy(&state^.dynview, selection^, text) {
            log.warn("context_menu_copy_rejected")
        }
    }
}

// draw_encoded_context_menu renders the popup after all ordinary UI passes.
draw_encoded_context_menu :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder) {
    menu := &state^.ui_runtime.context_menu
    if !menu^.active {
        return
    }
    _ = uiwidgets.surface_shadow_draw(encoder, menu^.bounds, .High)
    _ = native.draw_encoder_push_scissor(encoder, menu^.bounds)
    _ = native.draw_encoder_rectangle(
        encoder, menu^.bounds, theme.UI_COMPONENT_BACKGROUND_COLOR)
    _ = native.draw_encoder_rectangle_outline(
        encoder, menu^.bounds,
        theme.ui_control_size_scale(menu^.control_size_percent),
        theme.UI_BORDER_COLOR)
    for &item, index in menu^.items[:menu^.count] {
        row := context_menu_item_rect(menu, index)
        if menu^.focused == index {
            uiwidgets.draw_encoded_focus_ring(
                encoder, row,
                theme.ui_control_size_scale(menu^.control_size_percent))
        }
        label := string(item.label[:item.label_length])
        if context_menu_is_exercise_target(menu^.target) {
            context_menu_draw_exercise_label(state, encoder, label, row, item.enabled)
        } else {
            context_menu_draw_label(state, encoder, label, row, item.enabled)
        }
    }

    _ = native.draw_encoder_pop_scissor(encoder)
}

// Wrap the exercise descriptions without shrinking the user's selected text size.
context_menu_draw_exercise_label :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    label: string, row: geometry.Rectangle, enabled: bool) {
    menu := &state^.ui_runtime.context_menu
    face := view_font.cache_borrow(&state^.font_cache, .Regular)
    font_size := theme.ui_font_size(menu^.text_size_percent)
    inset := context_menu_padding(menu)
    panel: geometry.Rectangle = {
        x = row.x,
        y = row.y+inset,
        width = row.width,
        height = row.height-2*inset,
    }
    viewtext.draw_wrapped_text_content(label, {
        encoder = encoder,
        panel = panel,
        font = face,
        text_row_height = font_size,
        text_color = theme.draw_color(encoder, .Text if enabled else .Disabled_Text),
        wrap_advance = context_menu_wrap_advance(face, menu^.text_size_percent),
        font_size = font_size,
        font_cache = &state^.font_cache,
        font_key = .Regular,
    })
}

// context_menu_draw_label distinguishes disabled commands without hiding their names.
context_menu_draw_label :: proc(
    state: ^core.Euclid_General_State, encoder: ^native.Draw_Encoder,
    label: string, row: geometry.Rectangle, enabled: bool) {
    face := view_font.cache_borrow(&state^.font_cache, .Regular)
    tint := theme.draw_color(encoder, .Text)
    if !enabled {
        tint = theme.draw_color(encoder, .Disabled_Text)
    }
    font_size_mod := (row.height - theme.ui_font_size(
        state^.ui_runtime.preferences.values.interface.text_size_percent)) * 0.5
    _ = viewtext.ui_text_shaped({
        encoder = encoder,
        resolver = view_font.cache_terminal_resolver(&state^.font_cache),
        key = .Regular,
        text = label,
        position = {
            row.x,
            row.y + font_size_mod,
        },
        color = tint,
        font = viewtext.ui_text_font(face, encoder^.ui_text_size_percent),
    })
}
