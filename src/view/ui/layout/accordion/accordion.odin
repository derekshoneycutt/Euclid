package uiaccordion

import geometry "../../../../core/geometry"
import viewmodel "../../model"
import uiwidgets "../../widgets"
import input "../../../input"
import uisemantics "../../semantics"
import theme "../../theme"
import native "../../../native"

ACCORDION_MAX_SECTION_COUNT :: 4
ACCORDION_HEADER_ID_BASE :: 2201
INTERFACE_TRANSITION_SECONDS :: f64(0.180)
ACCORDION_TRANSITION_SECONDS :: INTERFACE_TRANSITION_SECONDS

// One ordered accordion section and its frame-borrowed display label.
Accordion_Section_Descriptor :: struct {
    section: viewmodel.Ui_Accordion_Section,
    label: string,
    error_indicator: bool,
    accessible_value: string,
}

// Bounded ordered section descriptors for one layout composition.
Accordion_Section_Set :: struct {
    items: [ACCORDION_MAX_SECTION_COUNT]Accordion_Section_Descriptor,
    count: int,
}

// Geometry for tab slots and the shared pane reveal.
Accordion_Layout :: struct {
    tabs: [ACCORDION_MAX_SECTION_COUNT]geometry.Rectangle,
    selection_indicator: geometry.Rectangle,
    header: geometry.Rectangle,
    settled_header: geometry.Rectangle,
    settled_header_section: viewmodel.Ui_Accordion_Section,
    show_settled_header: bool,
    content: geometry.Rectangle,
    contents: [ACCORDION_MAX_SECTION_COUNT]geometry.Rectangle,
    clips: [ACCORDION_MAX_SECTION_COUNT]geometry.Rectangle,
    selected: viewmodel.Ui_Accordion_Section,
}

// Prepared icon-tab interactions paired with their final frame layout.
Accordion_Preparation :: struct {
    sections: Accordion_Section_Set,
    layout: Accordion_Layout,
    tabs: [ACCORDION_MAX_SECTION_COUNT]uiwidgets.Icon_Button_Result,
}

// Shared dependencies for preparing the navigation tabs.
Accordion_Context :: struct {
    panel: geometry.Rectangle,
    mouse_input: input.Input_Frame,
    press_owner: ^viewmodel.Ui_Press_Owner_State,
    semantic_focus: ^viewmodel.Ui_Semantic_Focus_State,
    active: viewmodel.Ui_Accordion_Section,
    transition: ^viewmodel.Ui_Accordion_Transition,
    reduce_motion: bool,
    control_size_percent: int,
    text_size_percent: int,
}

// accordion_control_scale shares the global policy used by other controls.
accordion_control_scale :: #force_inline proc(ctx: Accordion_Context) -> f32 {
    return theme.ui_control_size_scale(ctx.control_size_percent)
}

// accordion_semantic_id returns the stable identity for one navigation tab.
accordion_semantic_id :: #force_inline proc(
    section: viewmodel.Ui_Accordion_Section) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Accordion,
        local_id = u64(section) + 1,
    }
}

// accordion_panel_semantic_id returns the stable identity for one section panel.
accordion_panel_semantic_id :: #force_inline proc(
    section: viewmodel.Ui_Accordion_Section) -> viewmodel.Ui_Node_Id {
    return {
        domain = .Accordion,
        local_id = u64(section) + 101,
    }
}

// register_accordion_panel publishes the active controlled content container.
register_accordion_panel :: proc(
    ctx: Accordion_Context, descriptor: Accordion_Section_Descriptor,
    rect: geometry.Rectangle) {
    id := accordion_panel_semantic_id(descriptor.section)
    clip := rect
    if ctx.transition != nil {
        clip = geometry.Rectangle(ctx.transition^.clips[int(descriptor.section)])
    }
    _ = uisemantics.semantic_register_control(ctx.semantic_focus, {
        id = id,
        role = .Panel,
        states = {.Visible, .Enabled},
        region = .Accordion_Content,
        bounds = geometry.Rectangle(rect),
        clip_bounds = geometry.Rectangle(clip),
        label = descriptor.label,
    })
    if ctx.semantic_focus != nil {
        ctx.semantic_focus^.staging_accordion_parent = id
        ctx.semantic_focus^.staging_accordion_clip = geometry.Rectangle(clip)
        ctx.semantic_focus^.staging_accordion_clip_set = true
    }
}

// Return landscape descriptors borrowing caller-resolved labels.
accordion_landscape_sections :: proc(
    labels: [3]string = {}) -> Accordion_Section_Set {
    return {
        items = {
            {
                section = .Library,
                label = labels[0],
            },
            {
                section = .Save_Gif,
                label = labels[1],
            },
            {
                section = .Settings,
                label = labels[2],
            },
            {},
        },
        count = 3,
    }
}

// Return portrait descriptors borrowing the caller-resolved title and labels.
accordion_portrait_sections :: proc(
    title: string, labels: [3]string = {}) -> Accordion_Section_Set {
    utilities := accordion_landscape_sections(labels)
    return {
        items = {
            {
                section = .View,
                label = title,
            },
            utilities.items[0],
            utilities.items[1],
            utilities.items[2],
        },
        count = 4,
    }
}


// Construct geometry-only or caller-labelled sections without retaining their bytes.
accordion_section_descriptors :: proc(
    mode: viewmodel.Ui_Layout_Mode, title: string,
    labels: [3]string = {}) -> Accordion_Section_Set {
    if mode == .Portrait {
        return accordion_portrait_sections(title, labels)
    }
    return accordion_landscape_sections(labels)
}

// Return the active descriptor index, falling back to the first supplied section.
accordion_section_index :: proc(
    sections: Accordion_Section_Set,
    active: viewmodel.Ui_Accordion_Section) -> int {
    for index in 0..<sections.count {
        if sections.items[index].section == active {
            return index
        }
    }
    return 0
}

// accordion_tab_indicator_rect places the top selection bar inside one tab slot.
accordion_tab_indicator_rect :: #force_inline proc(
    tab: geometry.Rectangle, scale: f32) -> geometry.Rectangle {
    return {
        x = tab.x + 4 * scale,
        y = tab.y + 4 * scale,
        width = max(f32(0), tab.width - 8 * scale),
        height = 2 * scale,
    }
}

// accordion_indicator_target_x resolves the settled x position of the selection bar.
accordion_indicator_target_x :: #force_inline proc(
    panel: geometry.Rectangle, sections: Accordion_Section_Set,
    selected: viewmodel.Ui_Accordion_Section, scale: f32) -> f32 {
    inset := theme.ACCORDION_PANEL_INSET * scale
    inner_x := panel.x + inset
    inner_width := max(f32(0), panel.width - inset * 2)
    tab_width := inner_width / f32(max(1, sections.count))
    selected_index := accordion_section_index(sections, selected)
    return inner_x + f32(selected_index) * tab_width + 4 * scale
}

// Place a shared content pane above a fixed row of evenly sized tabs.
accordion_layout :: proc(
    panel: geometry.Rectangle,
    sections: Accordion_Section_Set,
    active: viewmodel.Ui_Accordion_Section,
    scale := f32(1), text_size_percent := 100) -> Accordion_Layout {
    transition := accordion_transition_settle(
        panel, sections, active, scale, text_size_percent)
    return accordion_visual_layout(panel, sections, &transition)
}

// accordion_transition_sample reveals the selected pane and slides the tab indicator.
accordion_transition_sample :: proc(
    transition: ^viewmodel.Ui_Accordion_Transition,
    sections: Accordion_Section_Set, now_seconds: f64) {
    target_x := accordion_indicator_target_x(
        transition^.panel, sections, transition^.selected, transition^.scale)
    if !transition^.running {
        transition^.indicator_start_x = target_x
        transition^.indicator_x = target_x
        return
    }
    transition^.reveal_fraction = interface_motion_ease(
        transition^.start_seconds, now_seconds)
    height := accordion_body_height(
        transition^.panel, transition^.scale, transition^.header_height)
    transition^.heights = {}
    transition^.heights[int(transition^.selected)] =
        height * transition^.reveal_fraction
    transition^.indicator_x = transition^.indicator_start_x +
        (target_x - transition^.indicator_start_x) * transition^.reveal_fraction
    transition^.running =
        now_seconds < transition^.start_seconds + ACCORDION_TRANSITION_SECONDS
    if !transition^.running {
        transition^.heights = {}
        transition^.heights[int(transition^.selected)] = height
        transition^.reveal_fraction = 1
        transition^.settled_section = transition^.selected
        transition^.indicator_start_x = target_x
        transition^.indicator_x = target_x
    }
}

// accordion_header_height fits one localized text row above the tab bar.
accordion_header_height :: #force_inline proc(
    panel: geometry.Rectangle, scale: f32, text_size_percent: int) -> f32 {
    desired := max(theme.ACCORDION_HEADER_HEIGHT * scale,
        theme.ui_font_size(text_size_percent) +
            theme.ACCORDION_HEADER_TEXT_PADDING * scale * 2)
    available := max(f32(0), panel.height -
        theme.ACCORDION_PANEL_INSET * scale * 2 -
        theme.ACCORDION_TAB_BAR_HEIGHT * scale)
    return min(desired, available)
}

// accordion_body_height reserves the header and fixed bottom tab strip.
accordion_body_height :: #force_inline proc(
    panel: geometry.Rectangle, scale, header_height: f32) -> f32 {
    return max(f32(0), panel.height -
        theme.ACCORDION_PANEL_INSET * scale * 2 -
        theme.ACCORDION_TAB_BAR_HEIGHT * scale - header_height)
}

// interface_motion_ease gives bounded cubic ease-out independent of simulation time.
interface_motion_ease :: proc(start_seconds, now_seconds: f64) -> f32 {
    if now_seconds >= start_seconds + INTERFACE_TRANSITION_SECONDS {
        return 1
    }
    progress := clamp((now_seconds - start_seconds) / INTERFACE_TRANSITION_SECONDS, 0, 1)
    return f32(1 - (1 - progress) * (1 - progress) * (1 - progress))
}

// ui_reduced_motion combines explicit interface intent with independent platform policy.
ui_reduced_motion :: #force_inline proc(
    user_reduce_motion, platform_reduce_motion: bool) -> bool {
    return user_reduce_motion || platform_reduce_motion
}

// accordion_transition_settle builds the settled selected pane state without animation.
accordion_transition_settle :: proc(
    panel: geometry.Rectangle, sections: Accordion_Section_Set,
    selected: viewmodel.Ui_Accordion_Section,
    scale := f32(1),
    text_size_percent := 100) -> viewmodel.Ui_Accordion_Transition {
    header_height := accordion_header_height(panel, scale, text_size_percent)
    indicator_x := accordion_indicator_target_x(panel, sections, selected, scale)
    transition: viewmodel.Ui_Accordion_Transition = {
        initialized = true,
        panel = geometry.Rectangle(panel),
        section_count = sections.count,
        scale = scale,
        header_height = header_height,
        settled_section = selected,
        selected = selected,
        reveal_fraction = 1,
        indicator_start_x = indicator_x,
        indicator_x = indicator_x,
    }
    transition.heights[int(selected)] =
        accordion_body_height(panel, scale, header_height)
    return transition
}

// accordion_layout_tabs_and_sections assigns stable slots and shared body clips.
accordion_layout_tabs_and_sections :: proc(
    result: ^Accordion_Layout, inner: geometry.Rectangle,
    sections: Accordion_Section_Set,
    transition: ^viewmodel.Ui_Accordion_Transition, tab_height: f32) {
    tab_width := inner.width / f32(max(1, sections.count))
    for index in 0..<sections.count {
        section := sections.items[index].section
        section_index := int(section)
        result^.tabs[index] = {
            x = inner.x + f32(index) * tab_width,
            y = inner.y + inner.height - tab_height,
            width = tab_width,
            height = tab_height,
        }
        result^.contents[section_index] = result^.content
        result^.clips[section_index] = accordion_section_clip(
            result^.content, transition, section)
    }
    if sections.count > 0 {
        indicator := accordion_tab_indicator_rect(result^.tabs[0], transition^.scale)
        indicator.x = transition^.indicator_x
        result^.selection_indicator = indicator
    }
    result^.content = result^.contents[int(transition^.selected)]
    for index in 0..<ACCORDION_MAX_SECTION_COUNT {
        transition^.contents[index] = result^.contents[index]
        transition^.clips[index] = result^.clips[index]
    }
}

// accordion_section_clip computes one pane's reveal or outgoing-backdrop clip.
accordion_section_clip :: proc(
    content: geometry.Rectangle,
    transition: ^viewmodel.Ui_Accordion_Transition,
    section: viewmodel.Ui_Accordion_Section) -> geometry.Rectangle {
    section_index := int(section)
    if section == transition^.selected {
        reveal := transition^.heights[section_index]
        return {
            x = content.x,
            y = content.y + content.height - reveal,
            width = content.width,
            height = reveal,
        }
    }
    return {
        x = content.x,
        y = content.y + content.height,
        width = content.width,
        height = 0,
    }
}

// accordion_visual_layout separates final pane size from reveal and backdrop clips.
accordion_visual_layout :: proc(
    panel: geometry.Rectangle, sections: Accordion_Section_Set,
    transition: ^viewmodel.Ui_Accordion_Transition) -> Accordion_Layout {
    inset := theme.ACCORDION_PANEL_INSET * transition^.scale
    tab_height := theme.ACCORDION_TAB_BAR_HEIGHT * transition^.scale
    header_height := transition^.header_height
    inner: geometry.Rectangle = {
        x = panel.x + inset,
        y = panel.y + inset,
        width = max(f32(0), panel.width - inset * 2),
        height = max(f32(0), panel.height - inset * 2),
    }
    content_height := max(f32(0), inner.height - tab_height - header_height)
    result: Accordion_Layout
    result.selected = transition^.selected
    result.content = {
        x = inner.x,
        y = inner.y + header_height,
        width = inner.width,
        height = content_height,
    }
    header_offset := content_height * (1 - transition^.reveal_fraction)
    result.header = {
        x = inner.x,
        y = inner.y + header_offset,
        width = inner.width,
        height = header_height,
    }
    result.settled_header = {
        x = inner.x,
        y = inner.y,
        width = inner.width,
        height = header_height,
    }
    result.settled_header_section = transition^.settled_section
    result.show_settled_header = transition^.running
    accordion_layout_tabs_and_sections(
        &result, inner, sections, transition, tab_height)
    return result
}

// accordion_transition_layout settles geometry changes and reveals the latest selection.
accordion_transition_layout :: proc(
    ctx: Accordion_Context, sections: Accordion_Section_Set,
    selected: viewmodel.Ui_Accordion_Section) -> Accordion_Layout {
    transition := ctx.transition
    scale := accordion_control_scale(ctx)
    if transition == nil {
        return accordion_layout(
            ctx.panel, sections, selected, scale, ctx.text_size_percent)
    }
    header_height := accordion_header_height(
        ctx.panel, scale, ctx.text_size_percent)
    if !transition^.initialized || transition^.panel != geometry.Rectangle(ctx.panel) ||
        transition^.section_count != sections.count ||
        transition^.scale != scale || transition^.header_height != header_height ||
        ctx.reduce_motion {
        transition^ = accordion_transition_settle(
            ctx.panel, sections, selected, scale, ctx.text_size_percent)
    } else {
        accordion_transition_sample(
            transition, sections, ctx.mouse_input.sample_time_seconds)
        if transition^.selected != selected {
            transition^.indicator_start_x = transition^.indicator_x
            transition^.selected = selected
            transition^.start_seconds = ctx.mouse_input.sample_time_seconds
            transition^.running = true
            transition^.reveal_fraction = 0
        }
        accordion_transition_sample(
            transition, sections, ctx.mouse_input.sample_time_seconds)
    }
    return accordion_visual_layout(ctx.panel, sections, transition)
}

// accordion_content_rect returns prepared child geometry, falling back before first frame.
accordion_content_rect :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    section: viewmodel.Ui_Accordion_Section) -> geometry.Rectangle {
    if layout^.accordion_transition.initialized {
        return geometry.Rectangle(
            layout^.accordion_transition.contents[int(section)])
    }
    sections := accordion_section_descriptors(layout^.current_layout_mode, "")
    return accordion_layout(
        geometry.Rectangle(layout^.ui_regions.accordion_rect), sections, section).content
}

// accordion_content_clip exposes only the visible part of a selected child's layout.
accordion_content_clip :: proc(
    layout: ^viewmodel.Ui_Layout_State,
    section: viewmodel.Ui_Accordion_Section) -> geometry.Rectangle {
    if layout^.accordion_transition.initialized {
        return geometry.Rectangle(
            layout^.accordion_transition.clips[int(section)])
    }
    return accordion_content_rect(layout, section)
}

// accordion_tab_icon maps each stable section to its Lucide navigation artwork.
accordion_tab_icon :: #force_inline proc(
    section: viewmodel.Ui_Accordion_Section) -> native.Ui_Icon {
    switch section {
    case .View:
        return .Scroll_Text
    case .Library:
        return .Library
    case .Save_Gif:
        return .Share
    case .Settings:
        return .Settings
    }
    return .Scroll_Text
}

// accordion_tab_badge_geometry reserves a fixed top-right status-dot position.
accordion_tab_badge_geometry :: #force_inline proc(
    tab: geometry.Rectangle, scale: f32) -> (geometry.Vector2, f32) {
    radius := 3 * scale
    return {tab.x + tab.width - 10 * scale, tab.y + 10 * scale}, radius
}

// prepare_accordion_tabs resolves icon activation and offers localized tooltips.
prepare_accordion_tabs :: proc(
    ctx: Accordion_Context, sections: Accordion_Section_Set,
    result: ^Accordion_Preparation,
    selected: viewmodel.Ui_Accordion_Section) -> viewmodel.Ui_Accordion_Section {
    resolved := selected
    for section_index in 0..<sections.count {
        descriptor := sections.items[section_index]
        id := accordion_semantic_id(descriptor.section)
        press_id := ACCORDION_HEADER_ID_BASE + int(descriptor.section)
        states: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable}
        controls: viewmodel.Ui_Node_Id
        if descriptor.section == selected {
            states += {.Selected, .Tab_Stop}
            controls = accordion_panel_semantic_id(descriptor.section)
        }
        result^.tabs[section_index] = uiwidgets.update_icon_button({
            id = press_id,
            rect = result^.layout.tabs[section_index],
            icon_id = .None,
            toggle = false,
            mouse = ctx.mouse_input,
            interaction_space_rect = ctx.panel,
            interaction_enabled = true,
            inset_scale = theme.ACCORDION_TAB_ICON_SCALE,
            semantics = {
                publish = false,
                focus = ctx.semantic_focus,
                id = id,
                parent = {},
                controls = controls,
                role = .Tab,
                states = states,
                region = .Accordion_Headers,
                traversal_order = u32(section_index),
                clip_bounds = ctx.panel,
                label = descriptor.label,
                value = descriptor.accessible_value,
            },
        }, ctx.press_owner)
        result_tab := result^.tabs[section_index]
        if result_tab.action.activated ||
            uisemantics.semantic_command_requested(ctx.semantic_focus, id, .Activate) {
            resolved = descriptor.section
        }
    }
    return resolved
}

// register_accordion_tabs publishes roving focus and the selected pane association.
register_accordion_tabs :: proc(
    ctx: Accordion_Context, sections: Accordion_Section_Set,
    result: ^Accordion_Preparation,
    selected: viewmodel.Ui_Accordion_Section) {
    for index in 0..<sections.count {
        descriptor := sections.items[index]
        id := accordion_semantic_id(descriptor.section)
        press_id := ACCORDION_HEADER_ID_BASE + int(descriptor.section)
        states: viewmodel.Ui_Node_State = {.Visible, .Enabled, .Focusable}
        controls: viewmodel.Ui_Node_Id
        if descriptor.section == selected {
            states += {.Selected, .Tab_Stop}
            controls = accordion_panel_semantic_id(descriptor.section)
        }
        _ = uisemantics.semantic_register_control(ctx.semantic_focus, {
            id = id,
            controls = controls,
            role = .Tab,
            states = states,
            actions = {.Focus, .Activate},
            region = .Accordion_Headers,
            traversal_order = u32(index),
            bounds = result^.layout.tabs[index],
            clip_bounds = ctx.panel,
            label = descriptor.label,
            value = descriptor.accessible_value,
        })
        _ = uisemantics.semantic_focus_for_press(
            ctx.semantic_focus, ctx.press_owner, .Icon_Button, press_id, id)
    }
}

// Resolve tab activation and publish the selected tab and controlled pane.
prepare_accordion :: proc(
    ctx: Accordion_Context,
    sections: Accordion_Section_Set,
    active: ^viewmodel.Ui_Accordion_Section) -> Accordion_Preparation {
    active_index := accordion_section_index(sections, active^)
    active^ = sections.items[active_index].section
    result: Accordion_Preparation = {
        sections = sections,
        layout = accordion_transition_layout(ctx, sections, active^),
    }
    selected := prepare_accordion_tabs(ctx, sections, &result, active^)
    if selected != active^ {
        active^ = selected
        result.layout = accordion_transition_layout(ctx, sections, selected)
    }
    selected_index := accordion_section_index(sections, selected)
    register_accordion_panel(
        ctx, sections.items[selected_index], result.layout.content)
    register_accordion_tabs(ctx, sections, &result, selected)
    return result
}
