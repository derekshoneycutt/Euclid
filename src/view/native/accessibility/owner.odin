package native_accessibility

import portable "../../../accessibility"
import "base:runtime"
import "core:sync"
import "core:log"
import storage "../../../core/storage"
import gio_worker "linux_gio"

ADAPTER_NATIVE_CLASS_CAPACITY :: 16
ADAPTER_EVENT_CAPACITY :: 512
ADAPTER_LIVE_EVENT_CAPACITY :: 64
ADAPTER_GIO_ADDRESS_CAPACITY :: 512

// Adapter_Provider selects one native export; Linux defaults to direct GIO.
Adapter_Provider :: enum u8 {
    Default,
    Accesskit,
    Gio,
}

// Adapter_Create_Failure selects one test-only owner construction boundary.
Adapter_Create_Failure :: enum u8 {
    None,
    After_Publication,
}

// Macos_Failure_Stage identifies one future Cocoa adapter failure boundary.
Macos_Failure_Stage :: enum u8 {
    None,
    Cocoa_Property_Lookup,
    Window_Class_Discovery,
    Focus_Forwarder_Installation,
    Adapter_Creation,
    Update,
    Focus_Update,
    Queued_Event_Raise,
    Teardown,
}

Macos_Failure_Diagnostics :: struct {
    last_stage: Macos_Failure_Stage,
    count: u64,
}

// Windows_Failure_Stage identifies one HWND adapter failure boundary.
Windows_Failure_Stage :: enum u8 {
    None,
    Initial_Publication,
    Hwnd_Property_Lookup,
    Adapter_Creation,
    Update,
    Queued_Event_Raise,
    Teardown,
}

Windows_Failure_Diagnostics :: struct {
    last_stage: Windows_Failure_Stage,
    count: u64,
}

// Adapter_Diagnostic_Event identifies one bounded native lifecycle observation.
Adapter_Diagnostic_Event :: enum u8 {
    Activation,
    Rejected_Callback,
    Action,
    Deactivation,
    Update,
    Destroy,
}

// Adapter_Action_Kind identifies one validated native action for the display owner.
Adapter_Action_Kind :: portable.Action_Kind

// Adapter_Action_Status identifies one display-thread drain or rejection outcome.
Adapter_Action_Status :: enum u8 {
    Ok,
    Empty,
    Closing,
    Unknown_Target,
    Stale_Generation,
    Removed_Target,
    Unsupported_Action,
    Disabled_Target,
    Invalid_Value,
    Expired,
}

// Adapter_Action carries one validated native request without platform pointers.
Adapter_Action :: struct {
    kind: Adapter_Action_Kind,
    identity: portable.Qualified_Identity,
    request: portable.Action_Request,
    qualified: bool,
    numeric_value: f64,
    payload: [portable.ACTION_PAYLOAD_CAPACITY]u8,
    payload_length: int,
    selection_anchor: u16,
    selection_focus: u16,
}

// Adapter_Control_Input pairs one complete portable record with semantic identity.
Adapter_Control_Input :: struct {
    identity: portable.Qualified_Identity,
    parent_identity: portable.Qualified_Identity,
    active_descendant_identity: portable.Qualified_Identity,
    controls_identity: portable.Qualified_Identity,
    relation_targets: [portable.ACTION_RELATION_CAPACITY]portable.Qualified_Identity,
    control: portable.Control_Publication_Input,
}

// Adapter_Tree_Input borrows one complete display-owned ordinary-control projection.
Adapter_Tree_Input :: struct {
    root_bounds: portable.Bounds,
    bounds_scale: f64,
    window_focused: bool,
    controls: []Adapter_Control_Input,
    identity_index: map[portable.Qualified_Identity]int,
}

// Adapter_Diagnostics records content-free callback and owner lifecycle counts.
Adapter_Diagnostics :: struct {
    activations: u64,
    rejected_callbacks: u64,
    actions: u64,
    deactivations: u64,
    updates: u64,
    destroys: u64,
    control_tree_updates: u64,
    control_tree_nodes: u64,
    rejected_actions: u64,
    last_action_status: Adapter_Action_Status,
    macos_failures: Macos_Failure_Diagnostics,
    windows_failures: Windows_Failure_Diagnostics,
}

// Adapter_Process_State retains irreversible native class setup across a session.
Adapter_Process_State :: struct {
    mutex: sync.Mutex,
    native_classes: [ADAPTER_NATIVE_CLASS_CAPACITY]rawptr,
    native_class_count: int,
}

// Adapter_Event_Diagnostics exposes explicit loss if bounded owner intents are not drained.
Adapter_Event_Diagnostics :: struct {
    count: int,
    emitted: u64,
    overflow: u64,
    dropped: u64,
}

// Adapter_Event keeps general intents compact; live text uses separately bounded slots.
Adapter_Event :: struct {
    kind: portable.Event_Kind,
    change: portable.Event_Change,
    target: portable.Action_Target,
    related_native_id: u64,
    text_offset: int,
    text_length: int,
    live: portable.Live_Kind,
    live_slot: int,
}

// Adapter owns one platform handle and its callback-visible publication.
Adapter :: struct {
    memory: storage.Tlsf_Owner,
    native: rawptr,
    publication: portable.Protected_Publication,
    control_publication: portable.Protected_Control_Publication,
    native_ids: portable.Native_Id_Registry,
    actions: portable.Action_Queue,
    child_identity: portable.Qualified_Identity,
    child_native_id: u64,
    child_present: bool,
    control_native_ids: []u64,
    staged_native_ids: []u64,
    staged_controls: []portable.Control_Publication_Input,
    staged_index: map[portable.Qualified_Identity]int,
    projection_workspace: []Adapter_Control_Input,
    control_count: int,
    delivered_generation: u64,
    windows_admission_attempted: bool,
    diagnostics_mutex: sync.Mutex,
    diagnostics: Adapter_Diagnostics,
    event_mutex: sync.Mutex,
    events: [ADAPTER_EVENT_CAPACITY]Adapter_Event,
    live_events: [ADAPTER_LIVE_EVENT_CAPACITY]portable.Action_Text,
    live_event_used: [ADAPTER_LIVE_EVENT_CAPACITY]bool,
    event_count: int,
    event_diagnostics: Adapter_Event_Diagnostics,
    provider: Adapter_Provider,
    provider_locked: bool,
    provider_failed: bool,
    gio_started: bool,
    gio_address: [ADAPTER_GIO_ADDRESS_CAPACITY]u8,
    gio_address_length: int,
    gio_window_name: [128]u8,
    gio_window_name_length: int,
    gio: gio_worker.Worker,
}

// Resolve the platform default without claiming an explicit export selection.
adapter_default_provider :: proc() -> Adapter_Provider {
    when ODIN_OS == .Linux {
        return .Gio
    }
    return .Accesskit
}

// adapter_provider resolves platform-supported selection without changing a session.
adapter_provider :: proc(owner: ^Adapter) -> Adapter_Provider {
    if owner == nil {
        return adapter_default_provider()
    }
    if owner^.provider == .Default {
        return adapter_default_provider()
    }
    return owner^.provider
}

// adapter_select_provider locks one export choice for the lifetime of a session.
adapter_select_provider :: proc(owner: ^Adapter, provider: Adapter_Provider) -> bool {
    if owner == nil || provider > .Gio {
        return false
    }
    selected := provider
    if selected == .Default {
        selected = adapter_default_provider()
    }
    when ODIN_OS != .Linux {
        if selected == .Gio {
            return false
        }
    }
    if owner^.provider_locked && adapter_provider(owner) != selected {
        return false
    }
    owner^.provider = selected
    return true
}

// adapter_provider_lock prevents simultaneous export after first admission.
adapter_provider_lock :: proc(owner: ^Adapter) {
    if owner == nil {
        return
    }
    if owner^.provider == .Default {
        owner^.provider = adapter_default_provider()
    }
    owner^.provider_locked = true
}

// adapter_set_gio_address copies a bounded session bus address into owner storage.
adapter_set_gio_address :: proc(owner: ^Adapter, address: string) -> bool {
    if owner == nil || len(address) == 0 || len(address) >= len(owner^.gio_address) {
        return false
    }
    for byte in transmute([]u8)address {
        if byte == 0 {
            return false
        }
    }
    owner^.gio_address = {}
    copy(owner^.gio_address[:], transmute([]u8)address)
    owner^.gio_address_length = len(address)
    return true
}

// adapter_provider_failed reports one failure without stopping independent SDL services.
adapter_provider_failed :: proc(owner: ^Adapter) {
    if owner == nil || owner^.provider_failed {
        return
    }
    owner^.provider_failed = true
    log.warn("accessibility_provider_failed")
}

// adapter_provider_service polls direct startup without waiting on the display thread.
adapter_provider_service :: proc(owner: ^Adapter) {
    when ODIN_OS == .Linux {
        if owner == nil || adapter_provider(owner) != .Gio || !owner^.gio_started {
            return
        }
        diagnostics := gio_worker.worker_diagnostics(&owner^.gio)
        if diagnostics.status == .Failed ||
           (diagnostics.status == .Stopped && diagnostics.failure != .None) {
            adapter_provider_failed(owner)
        }
    }
}

// adapter_start_gio starts only the direct worker, never AccessKit, for one SDL session.
adapter_start_gio :: proc(owner: ^Adapter) -> bool {
    when ODIN_OS == .Linux {
        if owner == nil || adapter_provider(owner) != .Gio ||
           owner^.gio_started || owner^.provider_failed {
            return false
        }
        adapter_provider_lock(owner)
        if !gio_worker.worker_start(&owner^.gio, {
            address = string(owner^.gio_address[:owner^.gio_address_length]),
            discover = owner^.gio_address_length == 0,
            provider = true,
            publication = &owner^.control_publication,
            actions = &owner^.actions,
            events = adapter_gio_event_pop,
            event_data = rawptr(owner),
            window_name = string(owner^.gio_window_name[:owner^.gio_window_name_length]),
        }) {
            adapter_provider_failed(owner)
            return false
        }
        owner^.gio_started = true
        return true
    }
    return false
}

// adapter_gio_event_pop lends only synchronized owner intents to the GIO worker.
adapter_gio_event_pop :: proc "c" (
    data: rawptr, event: ^portable.Event_Intent) -> bool {
    context = runtime.default_context()
    return adapter_event_pop(cast(^Adapter)data, event)
}

// adapter_destroy_provider closes ingress, joins GIO, then drains and frees publication.
adapter_destroy_provider :: proc(owner: ^Adapter) {
    if owner == nil {
        return
    }
    adapter_close_admission(owner)
    when ODIN_OS == .Linux {
        if adapter_provider(owner) == .Gio {
            if owner^.gio_started {
                gio_worker.worker_stop(&owner^.gio)
                owner^.gio_started = false
            }
            adapter_finish_destroy(owner)
            return
        }
    }
    if owner^.native == nil {
        adapter_finish_destroy(owner)
    }
}

// adapter_event_emit retains distinct owner intents in generation/priority order.
adapter_event_emit :: proc(owner: ^Adapter, event: portable.Event_Intent) {
    if owner == nil || !portable.event_intent_valid(event) {
        return
    }
    sync.mutex_lock(&owner^.event_mutex)
    defer sync.mutex_unlock(&owner^.event_mutex)
    if owner^.event_count == len(owner^.events) {
        owner^.event_diagnostics.overflow += 1
        owner^.event_diagnostics.dropped += 1
        return
    }
    for previous in owner^.events[:owner^.event_count] {
        if adapter_event_equal(owner, previous, event) {
            return
        }
    }
    stored := adapter_event_header(event)
    if event.kind == .Live_Status {
        stored.live_slot = adapter_event_live_slot(owner, event)
        if stored.live_slot == 0 {
            owner^.event_diagnostics.overflow += 1
            owner^.event_diagnostics.dropped += 1
            return
        }
    }
    adapter_event_insert(owner, stored)
}

// Insert one retained event in generation and owner-priority order.
adapter_event_insert :: proc(owner: ^Adapter, event: Adapter_Event) {
    index := owner^.event_count
    priority, _ := portable.event_intent_priority(event.kind)
    for index > 0 {
        previous := owner^.events[index - 1]
        if previous.target.publication_generation != event.target.publication_generation {
            break
        }
        prior, _ := portable.event_intent_priority(previous.kind)
        if prior <= priority {
            break
        }
        index -= 1
    }
    for position := owner^.event_count; position > index; position -= 1 {
        owner^.events[position] = owner^.events[position - 1]
    }
    owner^.events[index] = event
    owner^.event_count += 1
    owner^.event_diagnostics.emitted += 1
}

// Strip copied live text from the general event header without altering its qualification.
adapter_event_header :: proc(event: portable.Event_Intent) -> Adapter_Event {
    return {
        kind = event.kind,
        change = event.change,
        target = event.target,
        related_native_id = event.related_native_id,
        text_offset = event.text_offset,
        text_length = event.text_length,
        live = event.live,
    }
}

// Compare queued headers and copied live text without allocating duplicate event storage.
adapter_event_equal :: proc(
    owner: ^Adapter, stored: Adapter_Event, event: portable.Event_Intent) -> bool {
    header := stored
    header.live_slot = 0
    if header != adapter_event_header(event) {
        return false
    }
    return event.kind != .Live_Status ||
        owner^.live_events[stored.live_slot - 1] == event.live_text
}

// Reserve one fixed live payload slot, independently of native admission.
adapter_event_live_slot :: proc(owner: ^Adapter, event: portable.Event_Intent) -> int {
    for used, index in owner^.live_event_used {
        if !used {
            owner^.live_event_used[index] = true
            owner^.live_events[index] = event.live_text
            return index + 1
        }
    }
    return 0
}

// adapter_event_pop consumes one owner event without borrowing publication storage.
adapter_event_pop :: proc(
    owner: ^Adapter, destination: ^portable.Event_Intent) -> bool {
    if owner == nil || destination == nil {
        return false
    }
    sync.mutex_lock(&owner^.event_mutex)
    defer sync.mutex_unlock(&owner^.event_mutex)
    if owner^.event_count == 0 {
        return false
    }
    stored := owner^.events[0]
    destination^ = {
        kind = stored.kind,
        change = stored.change,
        target = stored.target,
        related_native_id = stored.related_native_id,
        text_offset = stored.text_offset,
        text_length = stored.text_length,
        live = stored.live,
    }
    if stored.live_slot > 0 {
        index := stored.live_slot - 1
        destination^.live_text = owner^.live_events[index]
        owner^.live_events[index] = {}
        owner^.live_event_used[index] = false
    }
    for index in 1..<owner^.event_count {
        owner^.events[index - 1] = owner^.events[index]
    }
    owner^.event_count -= 1
    owner^.events[owner^.event_count] = {}
    return true
}

// adapter_event_diagnostics observes bounded owner event pressure without native pointers.
adapter_event_diagnostics :: proc(owner: ^Adapter) -> Adapter_Event_Diagnostics {
    if owner == nil {
        return {}
    }
    sync.mutex_lock(&owner^.event_mutex)
    defer sync.mutex_unlock(&owner^.event_mutex)
    result := owner^.event_diagnostics
    result.count = owner^.event_count
    return result
}

// adapter_event_diff derives owner intents from committed facts, never from redraws.
adapter_event_diff :: proc(
    owner: ^Adapter, previous, current: ^portable.Control_Tree_Publication) {
    if current^.generation == 0 || previous^.generation == current^.generation {
        return
    }
    if previous^.window_focused != current^.window_focused {
        adapter_event_fact(
            owner, .Focus, adapter_event_target(current^.root_id, current^.generation),
            0, .Changed)
    }
    for node in previous^.controls[:previous^.control_count] {
        if portable.control_tree_find_id(current, node.native_id) < 0 {
            adapter_event_fact(owner, .Hierarchy,
                adapter_event_target(node.native_id, current^.generation),
                node.parent_native_id, .Removed)
        }
    }
    for node in current^.controls[:current^.control_count] {
        index := portable.control_tree_find_id(previous, node.native_id)
        if index < 0 {
            adapter_event_new_node(owner, current, node)
        } else {
            adapter_event_changed_node(
                owner, previous, current, previous^.controls[index], node)
        }
    }
}

// adapter_event_fact records one qualified fact without retaining a predecessor lease.
adapter_event_fact :: proc(
    owner: ^Adapter, kind: portable.Event_Kind, target: portable.Action_Target,
    related: u64,
    change: portable.Event_Change) {
    adapter_event_emit(owner, {
        kind = kind,
        change = change,
        target = target,
        related_native_id = related,
    })
}

// adapter_event_target qualifies an event target in the committed publication.
adapter_event_target :: proc(native_id, generation: u64) -> portable.Action_Target {
    return {
        native_id = native_id,
        publication_generation = generation,
    }
}

// adapter_event_new_node emits hierarchy before facts for one added publication node.
adapter_event_new_node :: proc(
    owner: ^Adapter, current: ^portable.Control_Tree_Publication,
    node: portable.Control_Publication) {
    generation := current^.generation
    target := adapter_event_target(node.native_id, generation)
    adapter_event_fact(owner, .Hierarchy, target,
        node.parent_native_id, .Added)
    if node.label_length > 0 {
        adapter_event_fact(owner, .Name, target, 0, .Changed)
        adapter_event_live_status(owner, current, node)
    }
    adapter_event_fact(owner, .State, target, 0, .Changed)
    if node.role != .Status && node.value_length > 0 {
        adapter_event_fact(owner, .Text, target, 0, .Changed)
    }
    if node.selected {
        adapter_event_fact(owner, .Selection, target, 0, .Changed)
    }
    if node.focused {
        adapter_event_fact(owner, .Focus, target, 0, .Changed)
    }
    if node.text_present {
        adapter_event_fact(owner, .Caret, target, 0, .Changed)
    }
}

// adapter_event_changed_node compares semantic facts, excluding geometry-only redraws.
adapter_event_changed_node :: proc(
    owner: ^Adapter, previous, current: ^portable.Control_Tree_Publication,
    old, node: portable.Control_Publication) {
    generation := current^.generation
    target := adapter_event_target(node.native_id, generation)
    if old.parent_native_id != node.parent_native_id ||
       adapter_event_sibling_index(previous, old) !=
           adapter_event_sibling_index(current, node) {
        adapter_event_fact(owner, .Hierarchy, target,
            node.parent_native_id, .Changed)
    }
    name_changed := adapter_event_node_text(previous, old, .Name) !=
        adapter_event_node_text(current, node, .Name)
    value_changed := adapter_event_node_text(previous, old, .Text) !=
        adapter_event_node_text(current, node, .Text)
    if name_changed {
        adapter_event_fact(owner, .Name, target, 0, .Changed)
        adapter_event_live_status(owner, current, node)
    }
    if value_changed && node.role == .Status && !name_changed &&
       !node.facts.live_progress {
        adapter_event_live_status(owner, current, node, true)
    } else if value_changed && node.role != .Status {
        adapter_event_text(owner, previous, current, old, node)
    }
    adapter_event_state(owner, old, node, generation)
}

// Copy one bounded status message at publication, independently of later redraws.
adapter_event_live_status :: proc(
    owner: ^Adapter, current: ^portable.Control_Tree_Publication,
    node: portable.Control_Publication, use_value := false) {
    if node.role != .Status || node.facts.live == .None || node.facts.live == .Off {
        return
    }
    event: portable.Event_Intent = {
        kind = .Live_Status,
        change = .Changed,
        target = adapter_event_target(node.native_id, current^.generation),
        live = node.facts.live,
    }
    text := adapter_event_node_text(current, node, .Name)
    if use_value || len(text) == 0 {
        text = adapter_event_node_text(current, node, .Text)
    }
    if !portable.action_text_set(&event.live_text, text) {
        log.warn("accessibility_live_status_capacity_or_utf8_rejected")
        return
    }
    if len(text) > 0 {
        adapter_event_emit(owner, event)
    }
}

// adapter_event_text copies a Unicode diff without retaining predecessor publication data.
adapter_event_text :: proc(
    owner: ^Adapter, previous, current: ^portable.Control_Tree_Publication,
    old, node: portable.Control_Publication) {
    before := adapter_event_node_text(previous, old, .Text)
    after := adapter_event_node_text(current, node, .Text)
    change := portable.Event_Change.Changed
    if len(after) > len(before) {
        change = .Added
    } else if len(after) < len(before) {
        change = .Removed
    }
    first, last := adapter_event_text_diff(before, after)
    text := after if change != .Removed else before
    character, _ := portable.control_text_character(text, first)
    finish, _ := portable.control_text_character(text, last)
    adapter_event_emit(owner, {
        kind = .Text,
        change = change,
        target = adapter_event_target(node.native_id, current^.generation),
        text_offset = character,
        text_length = finish - character,
    })
}

// adapter_event_text_diff finds one common-prefix and suffix diff at Unicode boundaries.
adapter_event_text_diff :: proc(before, after: string) -> (int, int) {
    offset := 0
    for offset < len(before) && offset < len(after) && before[offset] == after[offset] {
        offset += 1
    }
    for offset > 0 && offset < len(before) && before[offset] & 0xc0 == 0x80 {
        offset -= 1
    }
    for offset > 0 && offset < len(after) && after[offset] & 0xc0 == 0x80 {
        offset -= 1
    }
    suffix := 0
    for suffix < len(before) - offset && suffix < len(after) - offset &&
        before[len(before) - 1 - suffix] == after[len(after) - 1 - suffix] {
        suffix += 1
    }
    end := len(after) - suffix if len(after) >= len(before) else len(before) - suffix
    text := after if len(after) >= len(before) else before
    for end > offset && end < len(text) && text[end] & 0xc0 == 0x80 {
        end -= 1
    }
    return offset, end
}

// adapter_event_state compares state, selection, focus and caret independently.
adapter_event_state :: proc(
    owner: ^Adapter, old, node: portable.Control_Publication, generation: u64) {
    target := adapter_event_target(node.native_id, generation)
    if old.enabled != node.enabled || old.focusable != node.focusable ||
       old.checked != node.checked || old.expanded != node.expanded ||
       old.busy != node.busy || old.actions != node.actions || old.range != node.range ||
       old.facts.read_only != node.facts.read_only ||
       old.facts.modal != node.facts.modal ||
       old.facts.live != node.facts.live || old.facts.menu != node.facts.menu ||
       old.facts.description != node.facts.description ||
       old.facts.help != node.facts.help || old.facts.relations != node.facts.relations ||
       old.controls_native_id != node.controls_native_id {
        adapter_event_fact(owner, .State, target, 0, .Changed)
    }
    if old.selected != node.selected ||
       old.active_descendant_native_id != node.active_descendant_native_id {
        adapter_event_fact(owner, .Selection, target, 0, .Changed)
    }
    if old.focused != node.focused {
        adapter_event_fact(owner, .Focus, target, 0, .Changed)
    }
    if old.text_present != node.text_present ||
       old.cursor_character != node.cursor_character {
        adapter_event_fact(owner, .Caret, target, 0, .Changed)
    }
    if (node.role == .Search_Input || node.role == .Multiline_Input) &&
       old.anchor_character != node.anchor_character {
        adapter_event_fact(owner, .Selection, target, 0, .Changed)
    }
}

// adapter_event_node_text compares copied owner text without retaining borrowed data.
adapter_event_node_text :: proc(
    value: ^portable.Control_Tree_Publication, node: portable.Control_Publication,
    kind: portable.Event_Kind) -> string {
    if kind == .Name {
        return portable.control_publication_text(
            value, node.label_offset, node.label_length)
    }
    return portable.control_publication_text(value, node.value_offset, node.value_length)
}

// adapter_event_sibling_index detects actual hierarchy reordering without native events.
adapter_event_sibling_index :: proc(
    value: ^portable.Control_Tree_Publication,
    node: portable.Control_Publication) -> int {
    parent := portable.control_tree_find_id(value, node.parent_native_id) + 1
    if parent < 0 || parent >= len(value^.child_counts) {
        return -1
    }
    start := value^.child_offsets[parent]
    for index in 0..<value^.child_counts[parent] {
        if value^.children[start + index] == node.native_id {
            return index
        }
    }
    return -1
}

// adapter_record_action_rejection retains one typed display-thread rejection.
adapter_record_action_rejection :: proc(
    owner: ^Adapter, status: Adapter_Action_Status) {
    if owner == nil || status == .Ok || status == .Empty {
       return
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    owner^.diagnostics.rejected_actions += 1
    owner^.diagnostics.last_action_status = status
    sync.mutex_unlock(&owner^.diagnostics_mutex)
}

// adapter_record_macos_failure retains one content-free Cocoa failure stage.
adapter_record_macos_failure :: proc(
    owner: ^Adapter, stage: Macos_Failure_Stage) {
    if owner == nil || stage == .None {
       return
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    owner^.diagnostics.macos_failures.last_stage = stage
    owner^.diagnostics.macos_failures.count += 1
    sync.mutex_unlock(&owner^.diagnostics_mutex)
}

// adapter_macos_failures_snapshot returns one synchronized failure observation.
adapter_macos_failures_snapshot :: proc(owner: ^Adapter) -> Macos_Failure_Diagnostics {
    if owner == nil {
       return {}
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    defer sync.mutex_unlock(&owner^.diagnostics_mutex)
    return owner^.diagnostics.macos_failures
}

// adapter_record_windows_failure retains one content-free HWND failure stage.
adapter_record_windows_failure :: proc(
    owner: ^Adapter, stage: Windows_Failure_Stage) {
    if owner == nil || stage == .None {
       return
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    owner^.diagnostics.windows_failures.last_stage = stage
    owner^.diagnostics.windows_failures.count += 1
    sync.mutex_unlock(&owner^.diagnostics_mutex)
}

// adapter_windows_failures_snapshot returns one synchronized failure observation.
adapter_windows_failures_snapshot :: proc(
    owner: ^Adapter) -> Windows_Failure_Diagnostics {
    if owner == nil {
       return {}
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    defer sync.mutex_unlock(&owner^.diagnostics_mutex)
    return owner^.diagnostics.windows_failures
}

// adapter_record_diagnostic increments one bounded content-free lifecycle counter.
adapter_record_diagnostic :: proc(
    owner: ^Adapter, event: Adapter_Diagnostic_Event) {
    if owner == nil {
       return
    }
    sync.mutex_lock(&owner^.diagnostics_mutex)
    defer sync.mutex_unlock(&owner^.diagnostics_mutex)
    switch event {
    case .Activation:
        owner^.diagnostics.activations += 1
    case .Rejected_Callback:
        owner^.diagnostics.rejected_callbacks += 1
    case .Action:
        owner^.diagnostics.actions += 1
    case .Deactivation:
        owner^.diagnostics.deactivations += 1
    case .Update:
        owner^.diagnostics.updates += 1
    case .Destroy:
        owner^.diagnostics.destroys += 1
    }
}

// adapter_diagnostics_snapshot returns one synchronized lifecycle observation.
adapter_diagnostics_snapshot :: proc(owner: ^Adapter) -> Adapter_Diagnostics {
    if owner == nil {
       return {}
    }

    sync.mutex_lock(&owner^.diagnostics_mutex)
    defer sync.mutex_unlock(&owner^.diagnostics_mutex)
    return owner^.diagnostics
}

// Count successful AccessKit construction separately from reusable TLSF publication storage.
adapter_record_control_tree_construction :: proc(owner: ^Adapter, controls: int) {
    sync.mutex_lock(&owner^.diagnostics_mutex)
    defer sync.mutex_unlock(&owner^.diagnostics_mutex)
    owner^.diagnostics.control_tree_updates += 1
    owner^.diagnostics.control_tree_nodes += u64(controls) + 1
}
