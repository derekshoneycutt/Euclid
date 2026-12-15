package settings

import particlemodel "../particles/model"

WINDOW_LANDSCAPE_WIDTH :: 1280
WINDOW_LANDSCAPE_HEIGHT :: 720
WINDOW_PORTRAIT_WIDTH :: 640
WINDOW_PORTRAIT_HEIGHT :: 720
WINDOW_MIN_WIDTH :: 320
WINDOW_MIN_HEIGHT :: 240
WINDOW_MAX_EXTENT :: 16384
DUST_LIMIT_MAX :: particlemodel.MAX_LOW_PARTICLES

Setting_Id :: enum u8 {
    Window_Width,
    Window_Height,
    Window_Mode,
    Window_Layout,
    Rendering_Vsync,
    Rendering_Antialiasing,
    Rendering_Limit_Fps,
    Rendering_Simd,
    Rendering_Gpu_Dust_Instancing,
    Drawing_Dust_Limit,
    Drawing_Sound_Enabled,
    Interface_Display_Fps,
    Interface_Reduce_Motion,
    Interface_Increased_Contrast,
    Interface_Text_Size,
    Persist_Terminal_History,
    Animation_Scale_Percent,
    Animation_Monochrome,
    Interface_Hover_Focus,
    Interface_Control_Size,
    Interface_Show_Magnifier,
    Interface_Magnifier_Input_Lock,
    Interface_Enable_Zoom,
    Interface_Reset_Zoom_On_Animation_Change,
    Interface_Enable_Particle_Effects,
    Animation_Open_Completed,
    Interface_Exercise_Link_Destination,
}

SETTING_COUNT :: 27
Setting_Set :: bit_set[Setting_Id; u32]
ALL_SETTING_IDS :: [SETTING_COUNT]Setting_Id{
    .Window_Width,
    .Window_Height,
    .Window_Mode,
    .Window_Layout,
    .Rendering_Vsync,
    .Rendering_Antialiasing,
    .Rendering_Limit_Fps,
    .Rendering_Simd,
    .Rendering_Gpu_Dust_Instancing,
    .Drawing_Dust_Limit,
    .Drawing_Sound_Enabled,
    .Interface_Display_Fps,
    .Interface_Reduce_Motion,
    .Interface_Increased_Contrast,
    .Interface_Text_Size,
    .Persist_Terminal_History,
    .Animation_Scale_Percent,
    .Animation_Monochrome,
    .Interface_Hover_Focus,
    .Interface_Control_Size,
    .Interface_Show_Magnifier,
    .Interface_Magnifier_Input_Lock,
    .Interface_Enable_Zoom,
    .Interface_Reset_Zoom_On_Animation_Change,
    .Interface_Enable_Particle_Effects,
    .Animation_Open_Completed,
    .Interface_Exercise_Link_Destination,
}

Window_Mode :: enum u8 {
    Fixed,
    Resizable,
}

Layout_Preference :: enum u8 {
    Auto,
    Landscape,
    Portrait,
}

// Exercise_Link_Destination controls the default action for Dynview exercise links.
Exercise_Link_Destination :: enum u8 {
    Ask,
    Builder,
    Terminal,
}

Window_Startup_Policy :: struct {
    width: int,
    height: int,
    mode: Window_Mode,
    layout: Layout_Preference,
}

Setting_Value_Kind :: enum u8 {
    Boolean,
    Integer,
    Window_Mode,
    Layout_Preference,
}

Setting_Storage_Kind :: enum u8 {
    Boolean,
    Integer,
    Text,
}

Setting_Definition :: struct {
    id: Setting_Id,
    namespace: string,
    key: string,
    storage_kind: Setting_Storage_Kind,
}

SETTING_DEFINITIONS :: [SETTING_COUNT]Setting_Definition{
    {
        id = .Window_Width,
        namespace = "window",
        key = "width",
        storage_kind = .Integer,
    },
    {
        id = .Window_Height,
        namespace = "window",
        key = "height",
        storage_kind = .Integer,
    },
    {
        id = .Window_Mode,
        namespace = "window",
        key = "mode",
        storage_kind = .Text,
    },
    {
        id = .Window_Layout,
        namespace = "window",
        key = "layout",
        storage_kind = .Text,
    },
    {
        id = .Rendering_Vsync,
        namespace = "rendering",
        key = "vsync",
        storage_kind = .Boolean,
    },
    {
        id = .Rendering_Antialiasing,
        namespace = "rendering",
        key = "antialiasing",
        storage_kind = .Boolean,
    },
    {
        id = .Rendering_Limit_Fps,
        namespace = "rendering",
        key = "limit_fps",
        storage_kind = .Boolean,
    },
    {
        id = .Rendering_Simd,
        namespace = "rendering",
        key = "simd",
        storage_kind = .Boolean,
    },
    {
        id = .Rendering_Gpu_Dust_Instancing,
        namespace = "rendering",
        key = "gpu_dust_instancing",
        storage_kind = .Boolean,
    },
    {
        id = .Drawing_Dust_Limit,
        namespace = "drawing",
        key = "dust_limit",
        storage_kind = .Integer,
    },
    {
        id = .Drawing_Sound_Enabled,
        namespace = "drawing",
        key = "sound_enabled",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Display_Fps,
        namespace = "interface",
        key = "display_fps",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Reduce_Motion,
        namespace = "interface",
        key = "reduce_motion",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Increased_Contrast,
        namespace = "interface",
        key = "increased_contrast",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Text_Size,
        namespace = "interface",
        key = "text_size_percent",
        storage_kind = .Integer,
    },
    {
        id = .Persist_Terminal_History,
        namespace = "terminal",
        key = "persist_history",
        storage_kind = .Boolean,
    },
    {
        id = .Animation_Scale_Percent,
        namespace = "animation",
        key = "scale_percent",
        storage_kind = .Integer,
    },
    {
        id = .Animation_Monochrome,
        namespace = "animation",
        key = "monochrome",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Hover_Focus,
        namespace = "interface",
        key = "hover_focus",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Control_Size,
        namespace = "interface",
        key = "control_size_percent",
        storage_kind = .Integer,
    },
    {
        id = .Interface_Show_Magnifier,
        namespace = "interface",
        key = "show_magnifier",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Magnifier_Input_Lock,
        namespace = "interface",
        key = "magnifier_input_lock",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Enable_Zoom,
        namespace = "interface",
        key = "enable_zoom",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Reset_Zoom_On_Animation_Change,
        namespace = "interface",
        key = "reset_zoom_on_animation_change",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Enable_Particle_Effects,
        namespace = "interface",
        key = "enable_particle_effects",
        storage_kind = .Boolean,
    },
    {
        id = .Animation_Open_Completed,
        namespace = "animation",
        key = "open_completed",
        storage_kind = .Boolean,
    },
    {
        id = .Interface_Exercise_Link_Destination,
        namespace = "interface",
        key = "exercise_link_destination",
        storage_kind = .Integer,
    },
}

Setting_Value :: struct {
    kind: Setting_Value_Kind,
    boolean: bool,
    integer: int,
    window_mode: Window_Mode,
    layout: Layout_Preference,
}

Preference_Source :: enum u8 {
    Saved,
    Override,
}

Rendering_Preferences :: struct {
    vsync: bool,
    antialiasing: bool,
    limit_fps: bool,
    simd: bool,
    gpu_dust_instancing: bool,
}

Drawing_Preferences :: struct {
    dust_limit: int,
    sound_enabled: bool,
}

Interface_Preferences :: struct {
    enable_particle_effects: bool,
    display_fps: bool,
    reduce_motion: bool,
    increased_contrast: bool,
    text_size_percent: int,
    hover_focus: bool,
    control_size_percent: int,
    show_magnifier: bool,
    magnifier_input_lock: bool,
    enable_zoom: bool,
    reset_zoom_on_animation_change: bool,
    exercise_link_destination: Exercise_Link_Destination,
}

Terminal_Preferences :: struct {
    persist_history: bool,
}

Animation_Preferences :: struct {
    open_completed: bool,
    scale_percent: int,
    monochrome: bool,
}

Preferences :: struct {
    window: Window_Startup_Policy,
    rendering: Rendering_Preferences,
    drawing: Drawing_Preferences,
    interface: Interface_Preferences,
    terminal: Terminal_Preferences,
    animation: Animation_Preferences,
    present: Setting_Set,
    overrides: Setting_Set,
}

Change_Kind :: enum u8 {
    Set,
    Reset,
}

Change :: struct {
    id: Setting_Id,
    kind: Change_Kind,
    value: Setting_Value,
}

Change_Set :: struct {
    changes: [SETTING_COUNT]Change,
    count: int,
}

// Return the established startup dimensions, modes, and no-database defaults.
default_preferences :: proc() -> Preferences {
    return {
        window = {
            width = WINDOW_LANDSCAPE_WIDTH,
            height = WINDOW_LANDSCAPE_HEIGHT,
            mode = .Fixed,
            layout = .Auto,
        },
        rendering = {
            vsync = true,
            antialiasing = true,
            limit_fps = true,
            simd = true,
            gpu_dust_instancing = true,
        },
        drawing = {
            dust_limit = particlemodel.MAX_LOW_PARTICLES,
            sound_enabled = false,
        },
        interface = {
            enable_particle_effects = true,
            display_fps = false,
            reduce_motion = false,
            increased_contrast = false,
            text_size_percent = 100,
            hover_focus = false,
            control_size_percent = 100,
            show_magnifier = false,
            magnifier_input_lock = false,
            enable_zoom = false,
            reset_zoom_on_animation_change = false,
        },
        animation = {
            scale_percent = 100,
            monochrome = false,
        },
    }
}

// Check the shared minimum and maximum for a startup width.
valid_window_width :: proc(width: i64) -> bool {
    return width >= i64(WINDOW_MIN_WIDTH) && width <= i64(WINDOW_MAX_EXTENT)
}

// Check the shared minimum and maximum for a startup height.
valid_window_height :: proc(height: i64) -> bool {
    return height >= i64(WINDOW_MIN_HEIGHT) && height <= i64(WINDOW_MAX_EXTENT)
}

// Check both startup extents with the canonical preference bounds.
valid_window_dimensions :: proc(width, height: i64) -> bool {
    return valid_window_width(width) && valid_window_height(height)
}

// Check a window mode enum value before it enters preference state.
valid_window_mode :: proc(mode: Window_Mode) -> bool {
    return mode == .Fixed || mode == .Resizable
}

// Check a layout preference enum value before it enters preference state.
valid_layout_preference :: proc(layout: Layout_Preference) -> bool {
    return layout == .Auto || layout == .Landscape || layout == .Portrait
}

// Check the existing dust particle capacity range.
valid_dust_limit :: proc(limit: i64) -> bool {
    return limit >= 0 && limit <= i64(DUST_LIMIT_MAX)
}

// Check that a text-size preference is one of the supported discrete percentages.
valid_text_size_percent :: proc(percent: i64) -> bool {
    return percent == 100 || percent == 125 || percent == 150 || percent == 175
}

// Check the supported discrete control-size percentages.
valid_control_size_percent :: proc(percent: i64) -> bool {
    return percent >= 100 && percent <= 200 && (percent - 100) % 25 == 0
}

// Check the supported animation ink scale range and discrete step.
valid_animation_scale_percent :: proc(percent: i64) -> bool {
    return percent >= 50 && percent <= 200 && (percent - 50) % 5 == 0
}

// Check the stored destination before narrowing it to the preference enum.
valid_exercise_link_destination :: proc(destination: int) -> bool {
    return destination >= int(Exercise_Link_Destination.Ask) &&
        destination <= int(Exercise_Link_Destination.Terminal)
}

// Check that an identifier names one of the bounded preferences.
valid_setting_id :: proc(id: Setting_Id) -> bool {
    switch id {
    case .Window_Width, .Window_Height, .Window_Mode, .Window_Layout,
         .Rendering_Vsync, .Rendering_Antialiasing, .Rendering_Limit_Fps,
         .Rendering_Simd, .Rendering_Gpu_Dust_Instancing,
         .Drawing_Dust_Limit, .Drawing_Sound_Enabled, .Interface_Display_Fps,
         .Interface_Reduce_Motion, .Interface_Increased_Contrast,
         .Interface_Text_Size, .Persist_Terminal_History,
         .Animation_Scale_Percent, .Animation_Monochrome,
         .Interface_Hover_Focus, .Interface_Control_Size,
         .Interface_Show_Magnifier, .Interface_Magnifier_Input_Lock,
         .Interface_Enable_Zoom, .Interface_Reset_Zoom_On_Animation_Change,
         .Interface_Enable_Particle_Effects, .Animation_Open_Completed,
         .Interface_Exercise_Link_Destination:
        return true
    }
    return false
}

// Resolve one stable durable namespace/key and its generic scalar storage type.
setting_definition :: proc(id: Setting_Id) -> (Setting_Definition, bool) {
    if !valid_setting_id(id) {
        return {}, false
    }
    definitions := SETTING_DEFINITIONS
    return definitions[int(id)], true
}

// Return whether a typed scalar is valid for its known setting.
valid_setting_value :: proc(id: Setting_Id, value: Setting_Value) -> bool {
    if !setting_value_kind_matches(id, value.kind) {
        return false
    }
    return valid_setting_value_range(id, value)
}

// Check the in-memory kind against the setting's durable schema.
setting_value_kind_matches :: proc(id: Setting_Id, kind: Setting_Value_Kind) -> bool {
    definition, known := setting_definition(id)
    if !known {
        return false
    }
    switch definition.storage_kind {
    case .Boolean:
        return kind == .Boolean
    case .Integer:
        return kind == .Integer
    case .Text:
        return (id == .Window_Mode && kind == .Window_Mode) ||
            (id == .Window_Layout && kind == .Layout_Preference)
    }
    return false
}

// Check scalar constraints after the setting identifier and value kind are validated.
valid_setting_value_range :: proc(id: Setting_Id, value: Setting_Value) -> bool {
    switch id {
    case .Window_Width:
        return valid_window_width(i64(value.integer))
    case .Window_Height:
        return valid_window_height(i64(value.integer))
    case .Window_Mode:
        return valid_window_mode(value.window_mode)
    case .Window_Layout:
        return valid_layout_preference(value.layout)
    case .Rendering_Vsync, .Rendering_Antialiasing, .Rendering_Limit_Fps,
         .Rendering_Simd, .Rendering_Gpu_Dust_Instancing,
         .Drawing_Sound_Enabled, .Interface_Display_Fps, .Interface_Reduce_Motion,
         .Interface_Increased_Contrast, .Persist_Terminal_History,
         .Animation_Monochrome, .Interface_Hover_Focus,
         .Interface_Show_Magnifier, .Interface_Magnifier_Input_Lock,
         .Interface_Enable_Zoom, .Interface_Reset_Zoom_On_Animation_Change,
         .Interface_Enable_Particle_Effects, .Animation_Open_Completed:
        return true
    case .Drawing_Dust_Limit:
        return valid_dust_limit(i64(value.integer))
    case .Interface_Text_Size:
        return valid_text_size_percent(i64(value.integer))
    case .Interface_Control_Size:
        return valid_control_size_percent(i64(value.integer))
    case .Animation_Scale_Percent:
        return valid_animation_scale_percent(i64(value.integer))
    case .Interface_Exercise_Link_Destination:
        return valid_exercise_link_destination(value.integer)
    }
    return false
}

// Apply one boolean preference to its owning field.
apply_boolean_preference :: proc(
    preferences: ^Preferences, id: Setting_Id, value: bool) {
    #partial switch id {
    case .Rendering_Vsync:
        preferences^.rendering.vsync = value
    case .Rendering_Antialiasing:
        preferences^.rendering.antialiasing = value
    case .Rendering_Limit_Fps:
        preferences^.rendering.limit_fps = value
    case .Rendering_Simd:
        preferences^.rendering.simd = value
    case .Rendering_Gpu_Dust_Instancing:
        preferences^.rendering.gpu_dust_instancing = value
    case .Drawing_Sound_Enabled:
        preferences^.drawing.sound_enabled = value
    case .Interface_Display_Fps:
        preferences^.interface.display_fps = value
    case .Interface_Reduce_Motion:
        preferences^.interface.reduce_motion = value
    case .Interface_Enable_Particle_Effects:
        preferences^.interface.enable_particle_effects = value
    case .Animation_Open_Completed:
        preferences^.animation.open_completed = value
    case .Interface_Increased_Contrast:
        preferences^.interface.increased_contrast = value
    case .Interface_Hover_Focus:
        preferences^.interface.hover_focus = value
    case .Interface_Show_Magnifier:
        preferences^.interface.show_magnifier = value
    case .Interface_Magnifier_Input_Lock:
        preferences^.interface.magnifier_input_lock = value
    case .Interface_Enable_Zoom:
        preferences^.interface.enable_zoom = value
    case .Interface_Reset_Zoom_On_Animation_Change:
        preferences^.interface.reset_zoom_on_animation_change = value
    case .Animation_Monochrome:
        preferences^.animation.monochrome = value
    case .Persist_Terminal_History:
        preferences^.terminal.persist_history = value
    }
}

// Apply one integer preference to its owning field.
apply_integer_preference :: proc(
    preferences: ^Preferences, id: Setting_Id, value: int) {
    #partial switch id {
    case .Window_Width:
        preferences^.window.width = value
    case .Window_Height:
        preferences^.window.height = value
    case .Drawing_Dust_Limit:
        preferences^.drawing.dust_limit = value
    case .Interface_Text_Size:
        preferences^.interface.text_size_percent = value
    case .Interface_Control_Size:
        preferences^.interface.control_size_percent = value
    case .Animation_Scale_Percent:
        preferences^.animation.scale_percent = value
    case .Interface_Exercise_Link_Destination:
        preferences^.interface.exercise_link_destination =
            Exercise_Link_Destination(value)
    }
}

// Apply one validated saved value or explicit invocation override.
apply_setting_value :: proc(
    preferences: ^Preferences,
    id: Setting_Id,
    value: Setting_Value,
    source: Preference_Source) -> bool {
    if preferences == nil || !valid_setting_value(id, value) ||
        (source != .Saved && source != .Override) {
        return false
    }
    switch value.kind {
    case .Boolean:
        apply_boolean_preference(preferences, id, value.boolean)
    case .Integer:
        apply_integer_preference(preferences, id, value.integer)
    case .Window_Mode:
        preferences^.window.mode = value.window_mode
    case .Layout_Preference:
        preferences^.window.layout = value.layout
    }
    if source == .Saved {
        preferences^.present += Setting_Set{id}
    } else {
        preferences^.overrides += Setting_Set{id}
    }
    return true
}

// Build a typed scalar value for a boolean preference.
boolean_value :: proc(value: bool) -> Setting_Value {
    return {
        kind = .Boolean,
        boolean = value,
    }
}

// Build a typed scalar value for an integer preference.
integer_value :: proc(value: int) -> Setting_Value {
    return {
        kind = .Integer,
        integer = value,
    }
}

// Build a typed scalar value for the window mode preference.
window_mode_value :: proc(value: Window_Mode) -> Setting_Value {
    return {
        kind = .Window_Mode,
        window_mode = value,
    }
}

// Build a typed scalar value for the layout preference.
layout_preference_value :: proc(value: Layout_Preference) -> Setting_Value {
    return {
        kind = .Layout_Preference,
        layout = value,
    }
}

// Read one typed scalar from the fixed preference record.
read_integer_preference :: proc(
    preferences: Preferences, id: Setting_Id) -> Setting_Value {
    #partial switch id {
    case .Window_Width:
        return integer_value(preferences.window.width)
    case .Window_Height:
        return integer_value(preferences.window.height)
    case .Drawing_Dust_Limit:
        return integer_value(preferences.drawing.dust_limit)
    case .Interface_Text_Size:
        return integer_value(preferences.interface.text_size_percent)
    case .Interface_Control_Size:
        return integer_value(preferences.interface.control_size_percent)
    case .Animation_Scale_Percent:
        return integer_value(preferences.animation.scale_percent)
    case .Interface_Exercise_Link_Destination:
        return integer_value(int(preferences.interface.exercise_link_destination))
    }
    return {}
}

// Read one boolean preference from the fixed preference record.
read_boolean_preference :: proc(
    preferences: Preferences, id: Setting_Id) -> Setting_Value {
    #partial switch id {
    case .Rendering_Vsync:
        return boolean_value(preferences.rendering.vsync)
    case .Rendering_Antialiasing:
        return boolean_value(preferences.rendering.antialiasing)
    case .Rendering_Limit_Fps:
        return boolean_value(preferences.rendering.limit_fps)
    case .Rendering_Simd:
        return boolean_value(preferences.rendering.simd)
    case .Rendering_Gpu_Dust_Instancing:
        return boolean_value(preferences.rendering.gpu_dust_instancing)
    case .Drawing_Sound_Enabled:
        return boolean_value(preferences.drawing.sound_enabled)
    case .Interface_Display_Fps:
        return boolean_value(preferences.interface.display_fps)
    case .Interface_Reduce_Motion:
        return boolean_value(preferences.interface.reduce_motion)
    case .Interface_Enable_Particle_Effects:
        return boolean_value(preferences.interface.enable_particle_effects)
    case .Animation_Open_Completed:
        return boolean_value(preferences.animation.open_completed)
    case .Interface_Increased_Contrast:
        return boolean_value(preferences.interface.increased_contrast)
    case .Interface_Hover_Focus:
        return boolean_value(preferences.interface.hover_focus)
    case .Interface_Show_Magnifier:
        return boolean_value(preferences.interface.show_magnifier)
    case .Interface_Magnifier_Input_Lock:
        return boolean_value(preferences.interface.magnifier_input_lock)
    case .Interface_Enable_Zoom:
        return boolean_value(preferences.interface.enable_zoom)
    case .Interface_Reset_Zoom_On_Animation_Change:
        return boolean_value(preferences.interface.reset_zoom_on_animation_change)
    case .Persist_Terminal_History:
        return boolean_value(preferences.terminal.persist_history)
    case .Animation_Monochrome:
        return boolean_value(preferences.animation.monochrome)
    }
    return {}
}

// Read one typed scalar from the fixed preference record.
setting_value :: proc(preferences: Preferences, id: Setting_Id) -> Setting_Value {
    switch id {
    case .Window_Width, .Window_Height, .Drawing_Dust_Limit,
         .Interface_Text_Size, .Interface_Control_Size, .Animation_Scale_Percent,
         .Interface_Exercise_Link_Destination:
        return read_integer_preference(preferences, id)
    case .Rendering_Vsync, .Rendering_Antialiasing, .Rendering_Limit_Fps,
         .Rendering_Simd, .Rendering_Gpu_Dust_Instancing,
         .Drawing_Sound_Enabled, .Interface_Display_Fps, .Interface_Reduce_Motion,
         .Interface_Increased_Contrast, .Persist_Terminal_History,
         .Animation_Monochrome, .Interface_Hover_Focus,
         .Interface_Show_Magnifier, .Interface_Magnifier_Input_Lock,
         .Interface_Enable_Zoom, .Interface_Reset_Zoom_On_Animation_Change,
         .Interface_Enable_Particle_Effects, .Animation_Open_Completed:
        return read_boolean_preference(preferences, id)
    case .Window_Mode:
        return window_mode_value(preferences.window.mode)
    case .Window_Layout:
        return layout_preference_value(preferences.window.layout)
    }
    return {}
}

// Find the stored operation for one known setting.
change_index :: proc(changes: ^Change_Set, id: Setting_Id) -> int {
    for index in 0..<changes^.count {
        if changes^.changes[index].id == id {
            return index
        }
    }
    return -1
}

// Store a validated Set operation, replacing an older operation for its key.
change_set_set :: proc(
    changes: ^Change_Set, id: Setting_Id, value: Setting_Value) -> bool {
    if changes == nil || !valid_change_set(changes^) ||
        !valid_setting_value(id, value) {
        return false
    }
    index := change_index(changes, id)
    if index < 0 {
        if changes^.count >= SETTING_COUNT {
            return false
        }
        index = changes^.count
        changes^.count += 1
    }
    changes^.changes[index] = {
        id = id,
        kind = .Set,
        value = value,
    }
    return true
}

// Store a Reset operation, replacing an older operation for its key.
change_set_reset :: proc(changes: ^Change_Set, id: Setting_Id) -> bool {
    if changes == nil || !valid_change_set(changes^) || !valid_setting_id(id) {
        return false
    }
    index := change_index(changes, id)
    if index < 0 {
        if changes^.count >= SETTING_COUNT {
            return false
        }
        index = changes^.count
        changes^.count += 1
    }
    changes^.changes[index] = {
        id = id,
        kind = .Reset,
    }
    return true
}

// Merge newer operations over existing operations by setting identity.
change_set_merge_newer :: proc(
    destination: ^Change_Set, newer: Change_Set) -> bool {
    if destination == nil || !valid_change_set(destination^) ||
        !valid_change_set(newer) {
        return false
    }
    for index in 0..<newer.count {
        change := newer.changes[index]
        if change.kind == .Set {
            if !change_set_set(destination, change.id, change.value) {
                return false
            }
        } else if !change_set_reset(destination, change.id) {
            return false
        }
    }
    return true
}

// Restore failed older operations only where no newer pending edit exists.
merge_failed_batch :: proc(
    pending: ^Change_Set, failed: Change_Set) -> bool {
    if pending == nil || !valid_change_set(pending^) ||
        !valid_change_set(failed) {
        return false
    }
    for index in 0..<failed.count {
        change := failed.changes[index]
        if change_index(pending, change.id) >= 0 {
            continue
        }
        if pending^.count >= SETTING_COUNT {
            return false
        }
        pending^.changes[pending^.count] = change
        pending^.count += 1
    }
    return true
}

// Reject malformed externally assembled batches before any merge is applied.
valid_change_set :: proc(changes: Change_Set) -> bool {
    if changes.count < 0 || changes.count > SETTING_COUNT {
        return false
    }
    seen: Setting_Set
    for index in 0..<changes.count {
        change := changes.changes[index]
        if !valid_setting_id(change.id) || change.id in seen {
            return false
        }
        if change.kind == .Set {
            if !valid_setting_value(change.id, change.value) {
                return false
            }
        } else if change.kind != .Reset {
            return false
        }
        seen += Setting_Set{change.id}
    }
    return true
}
