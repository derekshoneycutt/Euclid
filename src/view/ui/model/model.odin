package viewmodel

import dynviewmodel "../../../dynview/model"
import geometry "../../../core/geometry"
import settings "../../../settings"
import collections "../../../collections"
import storage "../../../core/storage"
import uuid "core:encoding/uuid"
import preferencesmodel "../../preferences/model"
import worldmodel "../../world/model"
import animationmodel "../../../core/animation"

WINDOW_HEIGHT :: 720
WINDOW_WIDTH :: 1280
BOTTOM_BAR_HEIGHT :: WINDOW_HEIGHT - worldmodel.VIEW_HEIGHT
RIGHT_BAR_WIDTH :: WINDOW_WIDTH - worldmodel.VIEW_WIDTH
WINDOW_TITLE :: "Euclid's Elements"

LIBRARY_SEARCH_QUERY_BYTE_CAPACITY :: 512

LIBRARY_SEARCH_RESULT_CAPACITY :: 64
UI_SHARING_SELECTION_CAPACITY :: 256
UI_SHARING_ACCESSIBLE_VALUE_CAPACITY :: 536

LIBRARY_COLLECTION_NOTE_INPUT_ID :: 6421
LIBRARY_COLLECTION_NOTE_ORDER_ID :: 6423
PRESENTATION_NOTE_SPLITTER_ID :: 6423

UI_TREE_NODE_CAPACITY :: 512
TREE_COLLECTIONS_ROOT_ID :: uuid.Identifier{
    0x45, 0x55, 0x43, 0x4c, 0x49, 0x44, 0x00, 0x00,
    0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02,
}

UI_FOCUS_COMMAND_CAPACITY :: 128

UI_FOCUS_COMMAND_PAYLOAD_CAPACITY :: LIBRARY_SEARCH_QUERY_BYTE_CAPACITY

Ui_Layout_Mode :: enum u8 {
    Landscape,
    Portrait,
}

// Ui_Window_Metrics records the display thread's authoritative logical extent.
Ui_Window_Metrics :: struct {
    width: int,
    height: int,
}

// Ui_Landscape_Layout_State retains split intent independently of pixel extent.
Ui_Landscape_Layout_State :: struct {
    vertical_ratio: f32,
    horizontal_ratio: f32,
    active_section: Ui_Accordion_Section,
}

// Ui_Portrait_Layout_State retains portrait split and accordion intent.
Ui_Portrait_Layout_State :: struct {
    world_height_ratio: f32,
    active_section: Ui_Accordion_Section,
    entered: bool,
}

// Ui_Accordion_Section identifies the one expanded auxiliary application view.
Ui_Accordion_Section :: enum u8 {
    Library,
    Save_Gif,
    Settings,
    View,
}

Ui_Regions :: struct {
    world_rect: geometry.Rectangle,
    accordion_rect: geometry.Rectangle,
    text_rect: geometry.Rectangle,
    terminal_rect: geometry.Rectangle,
}

Ui_Press_Owner_Kind :: enum {
    None,
    List_Item,
    Icon_Button,
    Text_Button,
    Input_Box,
    Checkbox,
    Slider,
    Scrollbar,
    Splitter,
    Dynview_Selection,
    Builder_Placement,
    World_Pan,
}

Ui_Press_Owner_State :: struct {
    active: bool,
    kind: Ui_Press_Owner_Kind,
    id: int,
}

Ui_Focus_Kind :: enum u8 {
    None,
    Terminal,
    Builder,
    Presentation,
    Accordion,
    Input_Box,
}

Ui_Focus_Target :: struct {
    kind: Ui_Focus_Kind,
    id: int,
}

Ui_Interaction_Target_Kind :: enum u8 {
    None,
    Splitter,
    Control,
    Scrollbar,
    Panel_Content,
    World,
}

Ui_Interaction_Target :: struct {
    kind: Ui_Interaction_Target_Kind,
    focus: Ui_Focus_Target,
    id: int,
}

Ui_Surface_Interaction :: struct {
    keyboard: bool,
    pointer: bool,
    wheel: bool,
}

Ui_Interaction_State :: struct {
    logical_focus: Ui_Focus_Target,
    terminal_was_present: bool,
    builder_was_present: bool,
    terminal_effectively_focused: bool,
}

Ui_Interaction_Frame :: struct {
    logical_focus: Ui_Focus_Target,
    effective_focus: Ui_Focus_Target,
    hover: Ui_Interaction_Target,
    pointer_capture: Ui_Interaction_Target,
    pointer_target: Ui_Interaction_Target,
    wheel_target: Ui_Interaction_Target,
    terminal: Ui_Surface_Interaction,
    builder: Ui_Surface_Interaction,
    presentation: Ui_Surface_Interaction,
    accordion: Ui_Surface_Interaction,
    terminal_focus_changed: bool,
    terminal_focused: bool,
}

// Ui_Node_Domain qualifies semantic identities across independently owned UI areas.
Ui_Node_Domain :: enum u8 {
    None,
    Application,
    Animation_Control,
    Accordion,
    Library_Control,
    Animation_Tree,
    Gif_Control,
    Settings_Control,
    Presentation,
    Terminal,
    Builder,
    Context_Menu,
    Library_Action,
    Collection_Membership,
    Sharing_Control,
}

// Ui_Node_Id identifies one semantic node across stable and generated content.
Ui_Node_Id :: struct {
    domain: Ui_Node_Domain,
    local_id: u64,
    stable_id: uuid.Identifier,
    generation: u64,
}

// Ui_Node_Role describes the application-level meaning of one semantic node.
Ui_Node_Role :: enum u8 {
    Surface,
    Button,
    Input,
    Text_Run,
    Checkbox,
    Slider,
    Accordion_Header,
    Tab,
    Panel,
    Status,
    Tree,
    Tree_Item,
    Document,
    Terminal,
    Menu,
    Menu_Item,
}

Ui_Node_State_Flag :: enum u8 {
    Visible,
    Enabled,
    Focusable,
    Tab_Stop,
    Selected,
    Checked,
    Expanded,
    Read_Only,
    Focus_Visible,
    Busy,
}

Ui_Node_State :: bit_set[Ui_Node_State_Flag; u16]

Ui_Node_Action :: enum u8 {
    Focus,
    Activate,
    Toggle,
    Increment,
    Decrement,
    Set_To_Bound,
    Set_Value,
    Select,
    Expand,
    Collapse,
    Copy,
    Scroll,
    Replace_Selected_Text,
    Set_Text_Selection,
    Show_Context_Menu,
}

Ui_Node_Action_Set :: bit_set[Ui_Node_Action; u16]

// Ui_Control_Action_Source records which input routes produced one control action.
Ui_Control_Action_Source_Flag :: enum u8 {
    Pointer,
    Semantic,
    Scenario,
}

Ui_Control_Action_Source :: bit_set[Ui_Control_Action_Source_Flag; u8]

// Ui_Control_Geometry carries authoritative interaction and clipping bounds.
Ui_Control_Geometry :: struct {
    bounds: geometry.Rectangle,
    clip_bounds: geometry.Rectangle,
}

// Ui_Range_Orientation describes the axis of one numeric control.
Ui_Range_Orientation :: enum u8 {
    Horizontal,
    Vertical,
}

// Ui_Numeric_Range exposes typed range facts without parsing display text.
Ui_Numeric_Range :: struct {
    minimum: f64,
    maximum: f64,
    current: f64,
    step: f64,
    orientation: Ui_Range_Orientation,
    present: bool,
}

// Ui_Editable_Text_Mode distinguishes mutable input from read-only text fields.
Ui_Editable_Text_Mode :: enum u8 {
    Read_Only,
    Editable,
}

// Ui_Editable_Text_Descriptor borrows one committed UTF-8 value for a frame.
Ui_Editable_Text_Descriptor :: struct {
    id: Ui_Node_Id,
    text_run_id: Ui_Node_Id,
    parent: Ui_Node_Id,
    region: Ui_Focus_Region,
    traversal_order: u32,
    label: string,
    placeholder: string,
    text: string,
    mode: Ui_Editable_Text_Mode,
    cursor_byte: int,
    anchor_byte: int,
    content_revision: u64,
}

// Ui_Editable_Text_Geometry carries prepared control, caret, and selection facts.
Ui_Editable_Text_Geometry :: struct {
    control: Ui_Control_Geometry,
    caret: geometry.Rectangle,
    selection: geometry.Rectangle,
    cursor_column: int,
    anchor_column: int,
}

// Ui_Focus_Command_Kind identifies one action addressed to its current owner.
Ui_Focus_Command_Kind :: enum u8 {
    None,
    Focus,
    Activate,
    Toggle,
    Increment,
    Decrement,
    Set_Minimum,
    Set_Maximum,
    Set_Value,
    Page_Step,
    Tree_Previous,
    Tree_Next,
    Tree_Parent,
    Tree_Child,
    Tree_First,
    Tree_Last,
    Tree_Move_Up,
    Tree_Move_Down,
    Tree_Rename,
    Select,
    Expand,
    Collapse,
    Copy,
    Scroll_Page,
    Set_Scroll_Value,
    Replace_Selected_Text,
    Replace_Text,
    Set_Text_Selection,
    Show_Context_Menu,
    Dismiss,
}

// Ui_Focus_Command carries one bounded event-derived action to a semantic owner.
Ui_Focus_Command :: struct {
    target: Ui_Node_Id,
    kind: Ui_Focus_Command_Kind,
    amount: i32,
    numeric_value: f64,
    payload: [UI_FOCUS_COMMAND_PAYLOAD_CAPACITY]u8,
    payload_length: u16,
    selection_anchor: u16,
    selection_focus: u16,
    event_index: u16,
}

// Ui_Focus_Region defines explicit global traversal groups.
Ui_Focus_Region :: enum u8 {
    None,
    Animation_Overlay,
    Accordion_Headers,
    Accordion_Content,
    Pane_Layout,
    Presentation,
}

// Ui_Semantic_Node owns offsets into its containing snapshot's UTF-8 storage.
Ui_Semantic_Node :: struct {
    id: Ui_Node_Id,
    parent: Ui_Node_Id,
    active_descendant: Ui_Node_Id,
    controls: Ui_Node_Id,
    role: Ui_Node_Role,
    states: Ui_Node_State,
    actions: Ui_Node_Action_Set,
    region: Ui_Focus_Region,
    traversal_order: u32,
    bounds: geometry.Rectangle,
    clip_bounds: geometry.Rectangle,
    text_input_area: geometry.Rectangle,
    numeric_range: Ui_Numeric_Range,
    label_offset: u32,
    label_length: u32,
    value_offset: u32,
    value_length: u32,
    placeholder_offset: u32,
    placeholder_length: u32,
    text_cursor_byte: u32,
    text_anchor_byte: u32,
    text_present: bool,
    level: u32,
    position_in_set: u32,
    set_size: u32,
}

// Ui_Semantic_Node_Registration borrows text only for one atomic registration.
Ui_Semantic_Node_Registration :: struct {
    node: Ui_Semantic_Node,
    label: string,
    value: string,
    placeholder: string,
}

// Ui_Semantic_Snapshot owns one complete immutable semantic tree publication.
Ui_Semantic_Snapshot :: struct {
    allocator: storage.Tlsf_Owner,
    nodes: []Ui_Semantic_Node,
    text: []u8,
    identity_index: []int,
    traversal_index: []int,
    node_count: int,
    text_count: int,
    generation: u64,
    lookup_probes: u64,
}

Ui_Semantic_Status :: enum u8 {
    Ok,
    Invalid_Argument,
    Invalid_Id,
    Duplicate_Id,
    Missing_Parent,
    Node_Capacity,
    Text_Capacity,
    Invalid_Utf8,
    Traversal_Collision,
    Not_Staging,
    Allocation_Failed,
}

Ui_Focus_Origin :: enum u8 {
    None,
    Pointer,
    Keyboard,
}

// Ui_Semantic_Diagnostics records bounded-storage pressure and publication failures.
Ui_Semantic_Diagnostics :: struct {
    node_high_water: int,
    text_high_water: int,
    rejection_count: u64,
    last_rejection: Ui_Semantic_Status,
    offending_id: Ui_Node_Id,
}

// Ui_Semantic_Focus_State owns double-buffered snapshots and persistent logical focus.
Ui_Semantic_Focus_State :: struct {
    snapshots: [2]Ui_Semantic_Snapshot,
    committed_index: u8,
    staging_index: u8,
    staging_active: bool,
    staging_rejected: bool,
    staging_accordion_parent: Ui_Node_Id,
    staging_accordion_clip: geometry.Rectangle,
    staging_accordion_clip_set: bool,
    window_focused: bool,
    logical_focus: Ui_Node_Id,
    focus_origin: Ui_Focus_Origin,
    last_region: Ui_Focus_Region,
    last_traversal_order: u32,
    active_tree_item: uuid.Identifier,
    commands: [UI_FOCUS_COMMAND_CAPACITY]Ui_Focus_Command,
    command_count: int,
    diagnostics: Ui_Semantic_Diagnostics,
}

// Ui_Cursor_Kind is the portable pointer shape requested by UI interaction.
Ui_Cursor_Kind :: enum u8 {
    Default,
    Text,
    Resize_Ew,
    Resize_Ns,
}

UI_CONTEXT_MENU_CAPACITY :: 8
UI_LIBRARY_VISIBLE_ROW_CAPACITY :: 512

// Ui_Context_Command identifies an operation executed by the originating surface.
Ui_Context_Command :: enum u8 {
    None, Copy, Select_All, Paste, Open_In_Builder, Open_In_Terminal,
    Library_Open, Library_Toggle_Favorite, Library_Edit_Placement,
    Library_Move_Up, Library_Move_Down, Library_Remove_Placement,
    Library_Rename_Collection, Library_Delete_Collection, Library_New_Collection,
}

// Ui_Context_Menu_Item owns a bounded localized command label and availability.
Ui_Context_Menu_Item :: struct {
    command: Ui_Context_Command,
    enabled: bool,
    label: [128]u8,
    label_length: int,
    shortcut: [24]u8,
    shortcut_length: int,
}

// Ui_Context_Menu_State retains no borrowed text or display-resource pointers.
Ui_Context_Menu_State :: struct {
    active: bool,
    target: Ui_Node_Id,
    content_revision: u64,
    process_id: u64,
    process_generation: u64,
    generation: u64,
    focused: int,
    items: [UI_CONTEXT_MENU_CAPACITY]Ui_Context_Menu_Item,
    count: int,
    bounds: geometry.Rectangle,
    viewport: geometry.Rectangle,
    window: Ui_Window_Metrics,
    text_size_percent: int,
    control_size_percent: int,
    padding: f32,
    row_height: f32,
    pressed_item: int,
    captured_buttons: u8,
    pending: Ui_Context_Command,
    requested_link: Ui_Node_Id,
    focus_changed: bool,
    swallowed_activation_keys: u8,
    keyboard_anchor: geometry.Rectangle,
    library_entry_id: uuid.Identifier,
    library_edit_intent: bool,
    library_activation_active: bool,
    library_activation_popup_generation: u64,
    library_activation_sample_time_seconds: f64,
    library_activation_press_click_count: u8,
    library_removal_armed: bool,
    library_removal_identity: collections.Placement_Identity,
    library_removal_generation: u64,
    library_removal_last_activation_seconds: f64,
    library_delete_armed: bool,
    library_delete_collection_id: uuid.Identifier,
    library_delete_generation: u64,
    library_delete_last_activation_seconds: f64,
    library_delete_escalated: bool,
}

UI_TOOLTIP_TEXT_CAPACITY :: 128

// Ui_Tooltip_Source identifies how the current tooltip owner was reached.
Ui_Tooltip_Source :: enum u8 {
    None,
    Pointer,
    Keyboard,
}

// Ui_Tooltip_Content owns one bounded plain-text tooltip and its control anchor.
Ui_Tooltip_Content :: struct {
    owner: Ui_Node_Id,
    source: Ui_Tooltip_Source,
    anchor: geometry.Rectangle,
    prefer_above: bool,
    text: [UI_TOOLTIP_TEXT_CAPACITY]u8,
    text_length: int,
}

// Ui_Tooltip_State retains the single display-owned tooltip slot across frames.
//
// Controls replace `offer` during preparation each frame; resolution then derives
// `visible` from the offer, hover timing, and dismissal state.
Ui_Tooltip_State :: struct {
    offer: Ui_Tooltip_Content,
    shown: Ui_Tooltip_Content,
    visible: bool,
    hover_owner: Ui_Node_Id,
    hover_started_seconds: f64,
    warm_until_seconds: f64,
    dismissed_owner: Ui_Node_Id,
}

// Ui_Input_Box_State retains bounded interaction state while borrowing model text.
Ui_Input_Box_State :: struct {
    cursor_byte: int,
    anchor_byte: int,
    preedit: [32]u8,
    preedit_length: int,
    preedit_selection_start: int,
    preedit_selection_end: int,
    preedit_replace_start: int,
    preedit_replace_end: int,
    preedit_content_revision: u64,
    scroll_x: f32,
    scroll_y: f32,
    preferred_column: int,
    preferred_column_valid: bool,
    content_revision: u64,
    dragging: bool,
    fixed_selection: bool,
    unicode_dismissed: bool,
    preedit_active: bool,
}

// Library_Search_State owns bounded display-side query and accepted-result state.
Library_Search_State :: struct {
    query: [LIBRARY_SEARCH_QUERY_BYTE_CAPACITY]u8,
    query_length: int,
    query_revision: u64,
    input: Ui_Input_Box_State,
    generation: u64,
    committed_generation: u64,
    index_generation: u64,
    debounce_remaining_seconds: f32,
    query_dirty: bool,
    submit_requested: bool,
    worker_available: bool,
    invalid_query: bool,
    active: bool,
    visible_id_allocator: storage.Tlsf_Owner,
    visible_ids: []uuid.Identifier,
    visible_id_count: int,
    staged_visible_ids: []uuid.Identifier,
    staged_visible_id_count: int,
    total_match_count: u32,
    more_available: bool,
    suggestion: [LIBRARY_SEARCH_QUERY_BYTE_CAPACITY]u8,
    suggestion_length: int,
    scenario_correlation: u64,
    scenario_correlation_generation: u64,
}

// Ui_Accordion_Transition retains one incoming reveal over an opaque pane background.
Ui_Accordion_Transition :: struct {
    initialized: bool,
    running: bool,
    panel: geometry.Rectangle,
    section_count: int,
    scale: f32,
    header_height: f32,
    settled_section: Ui_Accordion_Section,
    selected: Ui_Accordion_Section,
    start_seconds: f64,
    reveal_fraction: f32,
    indicator_start_x: f32,
    indicator_x: f32,
    heights: [4]f32,
    contents: [4]geometry.Rectangle,
    clips: [4]geometry.Rectangle,
}

// Ui_Tree_Branch_Motion retains one sampled descendant extent, never row content.
Ui_Tree_Branch_Motion :: struct {
    stable_id: uuid.Identifier,
    expanded: bool,
    running: bool,
    start_seconds: f64,
    start_height: f32,
    height: f32,
    full_height: f32,
}

Ui_Tree_Item_Kind :: enum u8 {
    Animation,
    Collections,
    Collection,
    Placement,
    Group,
}

// Ui_Tree_Item is a display-owned placement that resolves canonical targets by UUID.
Ui_Tree_Item :: struct {
    key: uuid.Identifier,
    target_animation_id: uuid.Identifier,
    canonical_name: []u8,
    canonical_name_length: int,
    kind: Ui_Tree_Item_Kind,
    terminal: bool,
    parent: int,
    first_child: int,
    last_child: int,
    next_sibling: int,
    expanded: bool,
    selectable: bool,
    semantic_position: u32,
    semantic_set_size: u32,
}

Ui_Tree_Index_Slot :: struct {
    key: uuid.Identifier,
    item_index: int,
    occupied: bool,
}

// Ui_Tree_Projection owns stable node addresses and UUID-indexed logical topology.
Ui_Tree_Projection :: struct {
    allocator: storage.Tlsf_Owner,
    items: []^Ui_Tree_Item,
    index: []Ui_Tree_Index_Slot,
    order_workspace: []int,
    frame_rows: []Ui_Tree_Prepared_Row,
    scratch_rows: []Ui_Tree_Prepared_Row,
    motion_branches: []Ui_Tree_Branch_Motion,
    reorder_rows: []Ui_Tree_Reorder_Row,
    traversal_frames: []Ui_Tree_Traversal_Frame,
    prepared_nodes: [3]^Ui_Tree_Item,
    prepared_node_count: int,
    prepared_mutation: collections.Mutation,
    mutation_prepared: bool,
    valid: bool,
    content_generation: u64,
    collections_revision: u64,
    topology_revision: u64,
    build_count: u64,
    count: int,
    capacity: int,
    first_root: int,
    last_root: int,
    collections_expanded: bool,
    favorites_expanded: bool,
}

// Ui_Tree_Motion retains only generation-scoped identities and reveal geometry.
Ui_Tree_Motion :: struct {
    initialized: bool,
    generation: u64,
    topology_revision: u64,
    query_revision: u64,
    search_generation: u64,
    search_active: bool,
    panel: geometry.Rectangle,
    row_height: f32,
    count: int,
    visual_height: f32,
    branches: []Ui_Tree_Branch_Motion,
    anchor_id: uuid.Identifier,
    anchor_view_y: f32,
    anchored: bool,
}

// Ui_Tree_Reorder_Row retains sampled positions without borrowing projection storage.
Ui_Tree_Reorder_Row :: struct {
    id: uuid.Identifier,
    from_y: f32,
    target_y: f32,
}

// Ui_Tree_Actions_Layout stores geometry and eligibility for one placement's controls.
Ui_Tree_Actions_Layout :: struct {
    eligible: bool,
    open: bool,
    height: f32,
    toggle_rect: geometry.Rectangle,
    label_clip: geometry.Rectangle,
    drawer_rect: geometry.Rectangle,
    move_up_rect: geometry.Rectangle,
    move_down_rect: geometry.Rectangle,
    notes_rect: geometry.Rectangle,
    delete_rect: geometry.Rectangle,
    delete_enabled: bool,
    move_up_enabled: bool,
    move_down_enabled: bool,
    notes_eligible: bool,
    toggle_id: int,
    move_up_id: int,
    move_down_id: int,
    notes_id: int,
    delete_id: int,
}

// Ui_Tree_Prepared_Row is a compact frame borrow of one logical or closing row.
Ui_Tree_Prepared_Row :: struct {
    item: ^Ui_Tree_Item,
    depth: int,
    content_y: f32,
    canonical_y: f32,
    row_height: f32,
    offset_x: f32,
    reveal: geometry.Rectangle,
    logical: bool,
    expanded: bool,
    actions: Ui_Tree_Actions_Layout,
}

// Ui_Tree_Traversal_Frame holds one iterative layout or motion walk position.
Ui_Tree_Traversal_Frame :: struct {
    item_index: int,
    next_child: int,
    sibling_steps: int,
    depth: int,
    content_y: f32,
    child_y: f32,
    children_height: f32,
    reveal: geometry.Rectangle,
    logical: bool,
    expanded: bool,
    entered: bool,
    actions: Ui_Tree_Actions_Layout,
}

// Ui_Tree_Traversal_Step carries one bounded iterative traversal transition.
Ui_Tree_Traversal_Step :: struct {
    stack_count: int,
    extent: f32,
    complete: bool,
    valid: bool,
}

// Ui_Tree_Prepared_Layout borrows owner-backed rows through the frame's final consumer.
Ui_Tree_Prepared_Layout :: struct {
    rows: []Ui_Tree_Prepared_Row,
    count: int,
    content_height: f32,
}

// Ui_Tree_Reorder_Motion owns bounded visual offsets for accepted Favorites moves.
Ui_Tree_Reorder_Motion :: struct {
    active: bool,
    retarget_pending: bool,
    owner: uuid.Identifier,
    generation: u64,
    topology_revision: u64,
    panel: geometry.Rectangle,
    drawer_height: f32,
    start_seconds: f64,
    count: int,
    rows: []Ui_Tree_Reorder_Row,
}

// Ui_Tree_Actions_Motion retains one transient Favorites drawer by placement UUID.
Ui_Tree_Actions_Motion :: struct {
    entry_id: uuid.Identifier,
    open: bool,
    height: f32,
    start_height: f32,
    start_seconds: f64,
    running: bool,
}

// Ui_Tree_Reveal_Reason distinguishes navigation from external topology replacement.
Ui_Tree_Reveal_Reason :: enum {
    Programmatic,
    Navigation,
}

// Ui_Layout_State retains resolved geometry and independent layout intent.
Ui_Layout_State :: struct {
    window: Ui_Window_Metrics,
    layout_preference: settings.Layout_Preference,
    landscape: Ui_Landscape_Layout_State,
    portrait: Ui_Portrait_Layout_State,
    current_layout_mode: Ui_Layout_Mode,
    ui_regions: Ui_Regions,
    active_accordion_section: Ui_Accordion_Section,
    accordion_transition: Ui_Accordion_Transition,
    vertical_split_x: f32,
    horizontal_split_y: f32,
    vertical_split_hover: f32,
    horizontal_split_hover: f32,
    splitter_drag_offset: f32,
}

// Ui_Library_Tree_State retains the visible tree and its navigation state.
Ui_Library_Tree_State :: struct {
    scroll_y: f32,
    reveal_pending: bool,
    reveal_stable_id: uuid.Identifier,
    reveal_reason: Ui_Tree_Reveal_Reason,
    selected_item_id: uuid.Identifier,
    projection: Ui_Tree_Projection,
    scroll_dragging: bool,
    scroll_drag_off: f32,
    visible_row_count: int,
    visible_row_overflow: bool,
    visible_rows: [UI_LIBRARY_VISIBLE_ROW_CAPACITY]Ui_Library_Visible_Row,
}

// Ui_Library_Visible_Row retains one clipped visible row for exact Library targeting.
Ui_Library_Visible_Row :: struct {
    entry_id: uuid.Identifier,
    bounds: geometry.Rectangle,
    clip_bounds: geometry.Rectangle,
}

// Ui_Library_Actions_State retains transient drawer and reorder interactions.
Ui_Library_Actions_State :: struct {
    delete_confirmation: Ui_Collection_Delete_Confirmation,
    delete_pointer_clicks: u8,
    drawer: Ui_Tree_Actions_Motion,
    reorder: Ui_Tree_Reorder_Motion,
    press_entry: uuid.Identifier,
    last_focus: Ui_Node_Id,
    reveal_pending: bool,
}

// Session-only destructive intent is qualified by UUID and content generation.
Ui_Collection_Delete_Confirmation :: struct {
    collection_id: uuid.Identifier,
    generation: u64,
    last_activation_seconds: f64,
    shake_started_seconds: f64,
    armed: bool,
}

Ui_Library_Name_Target_Kind :: enum u8 {
    Placement,
    Collection,
}

// Ui_Library_Entry_Name_Draft owns the single typed head-or-placement editor.
Ui_Library_Entry_Name_Draft :: struct {
    target_kind: Ui_Library_Name_Target_Kind,
    entry_id: uuid.Identifier,
    rect: geometry.Rectangle,
    clip_rect: geometry.Rectangle,
    value: [collections.ENTRY_NAME_MAX_BYTES]u8,
    value_length: int,
    accepted_name: [collections.ENTRY_NAME_MAX_BYTES]u8,
    accepted_name_length: int,
    input: Ui_Input_Box_State,
    revision: u64,
    last_admission_error: collections.Mutation_Error,
    active: bool,
    edit_intent: bool,
    dirty: bool,
    admission_failed: bool,
}

Ui_Collection_Note_Status :: enum u8 {
    Idle,
    Loading,
    Ready,
    Failed,
}

// Ui_Library_Collection_Note retains placement-qualified note interaction state.
Ui_Library_Collection_Note :: struct {
    identity: collections.Placement_Identity,
    animation_id: uuid.Identifier,
    recording_id: uuid.Identifier,
    generation: u64,
    request_id: u64,
    text_length: int,
    input: Ui_Input_Box_State,
    editor_rect: geometry.Rectangle,
    editor_clip_rect: geometry.Rectangle,
    splitter_rect: geometry.Rectangle,
    done_rect: geometry.Rectangle,
    order_rect: geometry.Rectangle,
    split_ratio: f32,
    splitter_hovered: bool,
    revision: u64,
    saved_revision: u64,
    debounce_remaining_seconds: f64,
    status: Ui_Collection_Note_Status,
    notes_on_top: bool,
    pending_selection_entry_id: uuid.Identifier,
    pending_selection_revision: u64,
    editing: bool,
    edit_requested: bool,
    dirty: bool,
    save_failed: bool,
    leave_editing_after_save: bool,
}

// Ui_Library_Placement_Edit_Draft owns one bounded World Board placement name transaction.
Ui_Library_Placement_Edit_Draft :: struct {
    active: bool,
    entry_id: uuid.Identifier,
    library_origin: bool,
    name_focus_pending: bool,
    name_input: Ui_Input_Box_State,
    name_value: [64]u8,
    name_length: int,
    original_name: [64]u8,
    original_name_length: int,
    note_request_id: u64,
    note_generation: u64,
    note_revision: u64,
    note_value: [animationmodel.ANIMATION_NOTE_BUFFER_CAPACITY]u8,
    note_length: int,
    notes_on_top: bool,
    name_rect: geometry.Rectangle,
    name_clip_rect: geometry.Rectangle,
}

// Ui_Library_Edit_Intent retains one exact placement Edit across selection and note loading.
Ui_Library_Edit_Intent :: struct {
    active: bool,
    identity: collections.Placement_Identity,
    selection_attempt: u64,
    runtime_generation: u64,
    content_generation: u64,
    note_request_id: u64,
    memory_generation: u64,
}

// Ui_Library_State composes bounded Library state under one owner.
Ui_Library_State :: struct {
    tree: Ui_Library_Tree_State,
    motion: Ui_Tree_Motion,
    actions: Ui_Library_Actions_State,
    entry_name: Ui_Library_Entry_Name_Draft,
    collection_note: Ui_Library_Collection_Note,
    placement_edit: Ui_Library_Placement_Edit_Draft,
    placement_edit_serial: u64,
    placement_edit_return_focus: uuid.Identifier,
    edit_selection_attempt: u64,
    edit_intent: Ui_Library_Edit_Intent,
    search: Library_Search_State,
}

// Ui_Presentation_Interaction_State retains Presentation scroll and selection.
Ui_Presentation_Interaction_State :: struct {
    text_scroll_y: f32,
    text_scroll_max: f32,
    visible: bool,
    scroll_dragging: bool,
    scroll_drag_off: f32,
    selection: dynviewmodel.Dynview_Selection_State,
    has_hovered_link: bool,
    hovered_link_target_offset: int,
    link_press_active: bool,
    link_press_revision: u64,
    link_press_target_offset: int,
    link_press_target_count: int,
    link_press_x, link_press_y: f32,
}

// Ui_Settings_Panel_State retains Settings panel interaction and scrolling.
Ui_Settings_Panel_State :: struct {
    scroll_y: f32,
    scroll_dragging: bool,
    scroll_drag_off: f32,
    slider_dragging: bool,
    slider_drag_offset_x: f32,
    history_delete_status: Ui_History_Delete_Status,
    history_delete_armed_at_seconds: f64,
    history_delete_completion_serial: u64,
}

// Ui_History_Delete_Status reports only database-confirmed deletion outcomes.
Ui_History_Delete_Status :: enum u8 {
    Idle,
    Armed,
    Pending,
    Cleared,
    Failed,
}

// Ui_Terminal_Interaction_State retains only UI-owned Terminal interaction.
Ui_Terminal_Interaction_State :: struct {
    scroll_dragging: bool,
    scroll_drag_off: f32,
    semantic_focus_initialized: bool,
    semantic_focus_generation: u64,
}

// Ui_Shared_Interaction_State retains cross-panel input routing state.
Ui_Shared_Interaction_State :: struct {
    press_owner: Ui_Press_Owner_State,
    interaction: Ui_Interaction_State,
    interaction_frame: Ui_Interaction_Frame,
    cursor: Ui_Cursor_Kind,
}

// Ui_Preference_State retains current intent and durable save feedback.
Ui_Preference_State :: struct {
    values: settings.Preferences,
    save_status: preferencesmodel.Settings_Save_Status,
    store_available: bool,
}

// Ui_Rendering_Control_State retains effective display and GPU controls.
Ui_Rendering_Control_State :: struct {
    limit_fps: bool,
    display_fps: bool,
    use_simd_batch_projection: bool,
    gpu_dust_instancing_available: bool,
    use_gpu_dust_instancing: bool,
}

// Ui_Playback_Control_State retains display-owned transport and native selection.
Ui_Playback_Control_State :: struct {
    recording_placement_id: uuid.Identifier,
    simulation_paused: bool,
    construction_paused: bool,
    completed: bool,
    completion_requested: bool,
    completion_failed: bool,
    completion_initial: bool,
    animation_policy_paused: bool,
    controls_hidden: bool,
    rate: animationmodel.Playback_Rate,
}

// Ui_Inspection_View_Continuation is one copied action held until the view returns.
Ui_Inspection_View_Continuation_Kind :: enum u8 {
    None,
    Play,
    Restart,
    Select_Animation,
}

Ui_Inspection_View_Continuation :: struct {
    kind: Ui_Inspection_View_Continuation_Kind,
    animation_id: uuid.Identifier,
    placement_id: uuid.Identifier,
    selection_attempt: u64,
}

// Ui_Inspection_View_State owns the bounded automatic-return handoff.
Ui_Inspection_View_State :: struct {
    return_requested: bool,
    return_active: bool,
    control_request_pending: bool,
    control_request_top: bool,
    continuation: Ui_Inspection_View_Continuation,
}

// Ui_Inspection_View_Control_Status is the shared control admission snapshot.
Ui_Inspection_View_Control_Status :: struct {
    visible: bool,
    enabled: bool,
    returning: bool,
    capture_locked: bool,
    target_top: bool,
}

Ui_Inspection_View_Admission :: enum u8 {
    Apply,
    Deferred,
    Rejected,
}

// Ui_Magnifier_State retains the display-owned lens position between frames.
Ui_Magnifier_State :: struct {
    initialized: bool,
    lens_rect: geometry.Rectangle,
}

// Ui_Magnifier_Presentation contains the prepared source point and lens geometry.
Ui_Magnifier_Presentation :: struct {
    visible: bool,
    source: geometry.Vector2,
    lens_rect: geometry.Rectangle,
}

Ui_Builder_Pending_Action :: enum u8 {
    None,
    Select_Point,
    Select_Line,
    Select_Circle,
    Arm_Point_Tool,
    Arm_Line_Tool,
    Arm_Circle_Tool,
    Toggle_Tool,
    Clear_Selection,
    Hide_Point,
    Show_Point,
    Hide_Line,
    Show_Line,
    Hide_Circle,
    Show_Circle,
}

Ui_Builder_Pending_Selection_Kind :: enum u8 {
    None,
    Point,
    Line,
    Circle,
}

// Ui_Builder_Interaction_State retains Builder scrolling and deferred intent.
Ui_Builder_Interaction_State :: struct {
    scroll_y: f32,
    scroll_dragging: bool,
    scroll_drag_off: f32,
    layout_initialized: bool,
    last_panel: geometry.Rectangle,
    last_clip: geometry.Rectangle,
    last_world: geometry.Rectangle,
    pending_action: Ui_Builder_Pending_Action,
    pending_selection_kind: Ui_Builder_Pending_Selection_Kind,
    pending_point_generation: u64,
    pending_point_id: u64,
    pending_line_generation: u64,
    pending_line_id: u64,
    pending_circle_generation: u64,
    pending_circle_id: u64,
}

// Euclid_Ui_Runtime_State composes persistent display-owned UI state.
Ui_World_Zoom_State :: struct {
    was_enabled: bool,
    selection_observed: bool,
    observed_animation_id: uuid.Identifier,
    observed_node_kind: i32,
    observed_placement_id: uuid.Identifier,
    observed_null_selection: bool,
    pan_gesture_active: bool,
    pan_started: bool,
    pan_requires_middle: bool,
    pan_board_anchor: geometry.Vector2,
    pan_cursor: geometry.Vector2,
    pan_shake_enabled: bool,
    pan_wasd_w: bool,
    pan_wasd_a: bool,
    pan_wasd_s: bool,
    pan_wasd_d: bool,
    pan_velocity: geometry.Vector2,
}

Euclid_Ui_Runtime_State :: struct {
    layout: Ui_Layout_State,
    library: Ui_Library_State,
    presentation: Ui_Presentation_Interaction_State,
    builder: Ui_Builder_Interaction_State,
    settings_panel: Ui_Settings_Panel_State,
    terminal: Ui_Terminal_Interaction_State,
    input: Ui_Shared_Interaction_State,
    preferences: Ui_Preference_State,
    rendering: Ui_Rendering_Control_State,
    playback: Ui_Playback_Control_State,
    inspection_view: Ui_Inspection_View_State,
    world_zoom: Ui_World_Zoom_State,
    magnifier: Ui_Magnifier_State,
    platform_reduce_motion: bool,
    platform_increased_contrast: bool,
    gif_path_input: Ui_Input_Box_State,
    png_path_input: Ui_Input_Box_State,
    sharing: Ui_Sharing_State,
    tooltip: Ui_Tooltip_State,
    context_menu: Ui_Context_Menu_State,
    exercise_link_failure_generation: u64,
    membership: Ui_Collection_Membership_State,
    recording_removal: Ui_Recording_Removal_Confirmation,
    favorite_pointer_clicks: u8,
    semantic_focus: ^Ui_Semantic_Focus_State,
}

Ui_Sharing_Dialog_Kind :: enum u8 {
    None,
    Export,
    Import,
}

Ui_Sharing_Error_Kind :: enum u8 {
    None,
    Read,
    Unsupported,
    Write,
}

// Ui_Sharing_State retains session interaction and bounded exchange selections.
Ui_Sharing_State :: struct {
    scroll_y: f32,
    scroll_dragging: bool,
    scroll_drag_off: f32,
    png_path_available: bool,
    import_left_out_entries: bool,
    last_import_omitted_entry_count: int,
    export_selected_ids: [UI_SHARING_SELECTION_CAPACITY]uuid.Identifier,
    export_selected_count: int,
    import_selected: [UI_SHARING_SELECTION_CAPACITY]bool,
    import_selected_count: int,
    import_selection_initialized: bool,
    exchange_dialog_request: Ui_Sharing_Dialog_Kind,
    exchange_dialog_intent: Ui_Sharing_Dialog_Kind,
    exchange_error: Ui_Sharing_Error_Kind,
    exchange_last_action: Ui_Sharing_Dialog_Kind,
    accessible_value: [UI_SHARING_ACCESSIBLE_VALUE_CAPACITY]u8,
    exchange_state_storage: storage.Arena_Owner,
    exchange_runtime: rawptr,
    exchange_task_active: bool,
    edit_admission_blocked: bool,
    collection_edit_locked: bool,
}

// library_search_clear_results removes accepted topology and suggestion state.
library_search_clear_results :: proc(search: ^Library_Search_State) {
    search^.active = false
    search^.invalid_query = false
    search^.visible_id_count = 0
    search^.staged_visible_id_count = 0
    search^.total_match_count = 0
    search^.more_available = false
    search^.suggestion_length = 0
}

// library_search_query_changed invalidates results and starts the typeahead debounce.
library_search_query_changed :: proc(
    search: ^Library_Search_State, debounce_seconds: f32,
    content_replaced: bool = false) {
    search^.generation += 1
    search^.scenario_correlation = 0
    search^.scenario_correlation_generation = 0
    if content_replaced {
       search^.query_revision += 1
    }
    library_search_clear_results(search)
    search^.query_dirty = search^.query_length > 0
    search^.submit_requested = false
    search^.debounce_remaining_seconds = max(debounce_seconds, f32(0))
}
