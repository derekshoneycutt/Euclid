package accessibility

import "core:sync"
import storage "../core/storage"

NATIVE_ID_CAPACITY :: 4096
ACTION_QUEUE_CAPACITY :: 64
ACTION_PAYLOAD_CAPACITY :: 512
ACTION_RECEIPT_CAPACITY :: 64
ACTION_PENDING_CAPACITY :: 64
SYNTHETIC_NATIVE_ID :: u64(1)

// Identity_Domain distinguishes semantic identity owners in native lookup keys.
Identity_Domain :: enum u8 {
    Synthetic,
    Ui,
    Dynview,
    Presentation,
    Terminal,
}

// Qualified_Identity preserves every fact required to reject stale native targets.
Qualified_Identity :: struct {
    domain: Identity_Domain,
    owner_domain: u16,
    local_id: u64,
    stable_uuid: [16]u8,
    generation: u64,
}

// Native_Id_Entry retains one live or retired session-local mapping.
Native_Id_Entry :: struct {
    identity: Qualified_Identity,
    native_id: u64,
    active: bool,
    free_next: int,
}

// Native_Id_Diagnostics records live mapping and monotonic-ID retirement pressure.
Native_Id_Diagnostics :: struct {
    allocated: u64,
    retired: u64,
    peak_active: int,
    exhaustion: u64,
}

// Native_Id_Registry owns indexed mappings and reusable slots for one native session.
Native_Id_Registry :: struct {
    memory: ^storage.Tlsf_Owner,
    entries: [dynamic]Native_Id_Entry,
    identities: map[Qualified_Identity]int,
    native_ids: map[u64]int,
    count: int,
    active_count: int,
    next_id: u64,
    free_head: int,
    diagnostics: Native_Id_Diagnostics,
}

// Queued_Action stores one callback-copied request without native pointers.
Queued_Action :: struct {
    kind: u16,
    target_native_id: u64,
    publication_generation: u64,
    request: Action_Request,
    qualified: bool,
    numeric_value: f64,
    has_numeric_value: bool,
    replace_entire_text: bool,
    payload: [ACTION_PAYLOAD_CAPACITY]u8,
    payload_length: int,
    selection_anchor: u16,
    selection_focus: u16,
}

// Action_Queue_Status identifies one bounded action-ingress outcome.
Action_Queue_Status :: enum u8 {
    Ok,
    Closing,
    Full,
    Invalid_Target,
    Payload_Overflow,
}

// Action_Queue_Diagnostics records accepted and rejected ingress pressure.
Action_Queue_Diagnostics :: struct {
    accepted: u64,
    drained: u64,
    closing_rejections: u64,
    overflows: u64,
    invalid_requests: u64,
    peak_count: int,
    pending_count: int,
    receipt_count: int,
    peak_pending: int,
    peak_receipts: int,
    receipt_full: u64,
    pending_full: u64,
    retained: u64,
    expired: u64,
    completed: u64,
    stale_receipts: u64,
}

// Pending_Action retains a qualified request until its terminal receipt is queued.
Pending_Action :: struct {
    request: Action_Request,
    outcome: Action_Outcome,
    occupied: bool,
}

// Action_Queue owns synchronized fixed-capacity callback ingress storage.
Action_Queue :: struct {
    mutex: sync.Mutex,
    entries: [ACTION_QUEUE_CAPACITY]Queued_Action,
    pending: [ACTION_PENDING_CAPACITY]Pending_Action,
    receipts: [ACTION_RECEIPT_CAPACITY]Action_Receipt,
    read_index: int,
    write_index: int,
    count: int,
    receipt_read: int,
    receipt_write: int,
    receipt_count: int,
    pending_count: int,
    closing: bool,
    diagnostics: Action_Queue_Diagnostics,
}

// native_id_registry_init reserves the synthetic root ID for one window session.
native_id_registry_init :: proc(
    registry: ^Native_Id_Registry,
    memory: ^storage.Tlsf_Owner) -> bool {
    if registry == nil || registry^.memory != nil ||
       memory == nil || !memory.initialized {
        return false
    }
    registry^ = {
        memory = memory,
    }
    if !native_id_registry_allocate(registry) {
        native_id_registry_destroy(registry)
        return false
    }
    append(&registry^.entries, Native_Id_Entry{
        identity = {
            domain = .Synthetic,
            local_id = SYNTHETIC_ROOT_ID,
        },
        native_id = SYNTHETIC_NATIVE_ID,
        active = true,
    })
    registry^.identities[registry^.entries[0].identity] = 0
    registry^.native_ids[SYNTHETIC_NATIVE_ID] = 0
    registry^.count = 1
    registry^.active_count = 1
    registry^.next_id = SYNTHETIC_NATIVE_ID + 1
    registry^.diagnostics.allocated = 1
    registry^.diagnostics.peak_active = 1
    return true
}

// Reserve mapping tables before publishing the synthetic root mapping.
native_id_registry_allocate :: proc(registry: ^Native_Id_Registry) -> bool {
    allocator := storage.tlsf_owner_allocator(registry^.memory)
    entries, entry_error := make([dynamic]Native_Id_Entry, 0, 1, allocator)
    if entry_error != nil {
        return false
    }
    registry^.entries = entries
    identities, identity_error := make(map[Qualified_Identity]int, 1, allocator)
    if identity_error != nil {
        return false
    }
    registry^.identities = identities
    ids, id_error := make(map[u64]int, 1, allocator)
    if id_error != nil {
        return false
    }
    registry^.native_ids = ids
    return true
}

// native_id_registry_destroy releases display-owned mapping slots after close.
native_id_registry_destroy :: proc(registry: ^Native_Id_Registry) {
    if registry == nil || registry^.memory == nil {
        return
    }
    delete(registry^.entries)
    delete(registry^.identities)
    delete(registry^.native_ids)
    registry^ = {}
}

// native_id_resolve returns an existing mapping or allocates one monotonically.
native_id_resolve :: proc(
    registry: ^Native_Id_Registry, identity: Qualified_Identity) -> (u64, bool) {
    if registry == nil ||
       (identity.local_id == 0 && identity.stable_uuid == ([16]u8{}) &&
        (identity.domain != .Ui || identity.owner_domain == 0)) {
        return 0, false
    }
    if index, found := registry^.identities[identity]; found {
        return registry^.entries[index].native_id, true
    }
    if registry^.memory == nil || registry^.next_id == 0 {
        registry^.diagnostics.exhaustion += 1
        return 0, false
    }
    native_id := registry^.next_id
    if reserve(&registry^.identities, registry^.active_count + 1) != nil ||
       reserve(&registry^.native_ids, registry^.active_count + 1) != nil {
        registry^.diagnostics.exhaustion += 1
        return 0, false
    }
    index, admitted := native_id_admit_slot(registry)
    if !admitted {
        registry^.diagnostics.exhaustion += 1
        return 0, false
    }
    registry^.next_id += 1
    registry^.entries[index] = {
        identity = identity,
        native_id = native_id,
        active = true,
    }
    registry^.identities[identity] = index
    registry^.native_ids[native_id] = index
    registry^.count = len(registry^.entries)
    registry^.active_count += 1
    registry^.diagnostics.allocated += 1
    registry^.diagnostics.peak_active = max(
        registry^.diagnostics.peak_active, registry^.active_count)
    return native_id, true
}

// Reuse retired record backing without ever reusing its numeric native identity.
native_id_admit_slot :: proc(registry: ^Native_Id_Registry) -> (int, bool) {
    index := registry^.free_head - 1
    if index < 0 {
        _, error := append(&registry^.entries, {})
        if error != nil {
            return -1, false
        }
        index = len(registry^.entries) - 1
    } else {
        registry^.free_head = registry^.entries[index].free_next
    }
    return index, true
}

// native_id_lookup resolves one active native ID back to its qualified identity.
native_id_lookup :: proc(
    registry: ^Native_Id_Registry, native_id: u64) -> (Qualified_Identity, bool) {
    if registry == nil || native_id == 0 {
        return {}, false
    }
    if index, found := registry^.native_ids[native_id]; found {
        return registry^.entries[index].identity, true
    }
    return {}, false
}

// native_id_retire invalidates one mapping without making its ID reusable.
native_id_retire :: proc(registry: ^Native_Id_Registry, native_id: u64) -> bool {
    if registry == nil || native_id == SYNTHETIC_NATIVE_ID {
        return false
    }
    if index, found := registry^.native_ids[native_id]; found {
        entry := &registry^.entries[index]
        delete_key(&registry^.native_ids, native_id)
        delete_key(&registry^.identities, entry^.identity)
        entry^.active = false
        entry^.free_next = registry^.free_head
        registry^.free_head = index + 1
        registry^.active_count -= 1
        registry^.diagnostics.retired += 1
        return true
    }
    return false
}

// action_queue_push copies one validated pointer-free request into bounded storage.
action_queue_push :: proc(
    queue: ^Action_Queue, request: ^Queued_Action) -> Action_Queue_Status {
    if queue == nil || request == nil || request^.target_native_id == 0 {
        return .Invalid_Target
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    if queue^.closing {
        queue^.diagnostics.closing_rejections += 1
        return .Closing
    }
    status := action_queue_payload_valid(request)
    if status != .Ok {
        queue^.diagnostics.invalid_requests += 1
        return status
    }
    if !action_queue_request_valid(queue, request) {
        queue^.diagnostics.invalid_requests += 1
        return .Invalid_Target
    }
    if queue^.count == len(queue^.entries) {
        queue^.diagnostics.overflows += 1
        return .Full
    }
    if request^.qualified && !action_queue_admit_pending(queue, request^.request) {
        queue^.diagnostics.pending_full += 1
        return .Full
    }
    queue^.entries[queue^.write_index] = request^
    queue^.write_index = (queue^.write_index + 1) % len(queue^.entries)
    queue^.count += 1
    queue^.diagnostics.accepted += 1
    queue^.diagnostics.peak_count = max(
        queue^.diagnostics.peak_count, queue^.count)
    return .Ok
}

// action_queue_payload_valid rejects malformed qualified UTF-8 before synchronized copy.
action_queue_payload_valid :: proc(request: ^Queued_Action) -> Action_Queue_Status {
    if request^.payload_length < 0 || request^.payload_length > len(request^.payload) {
        return .Payload_Overflow
    }
    if request^.payload_length > 0 &&
       !control_text_payload_valid(string(request^.payload[:request^.payload_length])) {
        return .Invalid_Target
    }
    return .Ok
}

// action_queue_request_valid checks qualified targets without changing ingress storage.
action_queue_request_valid :: proc(
    queue: ^Action_Queue, request: ^Queued_Action) -> bool {
    if !request^.qualified {
        return true
    }
    target := request^.request.target
    return action_request_valid(request^.request) &&
        target.native_id == request^.target_native_id &&
        target.publication_generation == request^.publication_generation &&
        action_queue_pending(queue, request^.request.token) < 0
}

// action_queue_pop removes one copied request at the display-thread boundary.
action_queue_pop :: proc(queue: ^Action_Queue, destination: ^Queued_Action) -> bool {
    if queue == nil || destination == nil {
        return false
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    if queue^.count == 0 {
        return false
    }
    for queue^.count > 0 {
        entry := queue^.entries[queue^.read_index]
        queue^.entries[queue^.read_index] = {}
        queue^.read_index = (queue^.read_index + 1) % len(queue^.entries)
        queue^.count -= 1
        queue^.diagnostics.drained += 1
        if entry.qualified && !action_queue_pending_live(queue, entry.request.token) {
            continue
        }
        destination^ = entry
        return true
    }
    return false
}

// action_queue_close rejects new callbacks while preserving accepted drainable work.
action_queue_close :: proc(queue: ^Action_Queue) {
    if queue == nil {
        return
    }
    sync.mutex_lock(&queue^.mutex)
    queue^.closing = true
    for &pending in queue^.pending {
        if pending.occupied &&
           (pending.outcome == .None || pending.outcome == .Accepted &&
            pending.request.completion == .Commit) {
            pending.outcome = .Closing
        }
    }
    action_queue_flush_locked(queue)
    sync.mutex_unlock(&queue^.mutex)
}

// action_queue_diagnostics_snapshot returns synchronized queue pressure counters.
action_queue_diagnostics_snapshot :: proc(
    queue: ^Action_Queue) -> Action_Queue_Diagnostics {
    if queue == nil {
        return {}
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    result := queue^.diagnostics
    result.pending_count = queue^.pending_count
    result.receipt_count = queue^.receipt_count
    return result
}

// action_queue_pending finds the exact token in fixed owner storage.
action_queue_pending :: proc(queue: ^Action_Queue, token: Action_Token) -> int {
    for entry, index in queue^.pending {
        if entry.occupied && entry.request.token == token {
            return index
        }
    }
    return -1
}

// action_queue_admit_pending reserves a fixed slot before accepting native ingress.
action_queue_admit_pending :: proc(
    queue: ^Action_Queue, request: Action_Request) -> bool {
    if !action_request_valid(request) ||
       action_queue_pending(queue, request.token) >= 0 {
        return false
    }
    for &entry in queue^.pending {
        if entry.occupied {
            continue
        }
        entry = {
            request = request,
            occupied = true,
        }
        queue^.pending_count += 1
        queue^.diagnostics.peak_pending = max(
            queue^.diagnostics.peak_pending, queue^.pending_count)
        return true
    }
    return false
}

// action_queue_pending_live excludes terminal pending work from later ingress drain.
action_queue_pending_live :: proc(queue: ^Action_Queue, token: Action_Token) -> bool {
    index := action_queue_pending(queue, token)
    if index < 0 {
        return false
    }
    entry := queue^.pending[index]
    return entry.outcome == .None ||
        entry.outcome == .Accepted && entry.request.completion == .Commit
}

// action_queue_complete retains exact outcomes and retries a saturated receipt queue.
action_queue_complete :: proc(
    queue: ^Action_Queue, receipt: Action_Receipt) -> bool {
    if queue == nil || !action_token_valid(receipt.token) {
        return false
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    index := action_queue_pending(queue, receipt.token)
    if index < 0 {
        queue^.diagnostics.stale_receipts += 1
        return false
    }
    pending := &queue^.pending[index]
    if !action_receipt_matches(pending^.request, receipt) {
        queue^.diagnostics.stale_receipts += 1
        return false
    }
    if pending^.outcome != .None && pending^.outcome != .Accepted {
        return false
    }
    if receipt.outcome == .Accepted &&
       pending^.request.completion == .Commit {
        pending^.outcome = .Accepted
        return true
    }
    pending^.outcome = receipt.outcome
    action_queue_flush_locked(queue)
    return true
}

// action_queue_expire resolves queued and admitted requests at the inclusive deadline.
action_queue_expire :: proc(queue: ^Action_Queue, now_ns: u64) {
    if queue == nil {
        return
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    for &entry in queue^.pending {
        if entry.occupied && (entry.outcome == .None ||
           entry.outcome == .Accepted && entry.request.completion == .Commit) &&
           now_ns >= entry.request.deadline_ns {
            entry.outcome = .Expired
            queue^.diagnostics.expired += 1
        }
    }
    action_queue_flush_locked(queue)
}

// action_queue_flush_receipts retries retained terminal outcomes at a display boundary.
action_queue_flush_receipts :: proc(queue: ^Action_Queue) {
    if queue == nil {
        return
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    action_queue_flush_locked(queue)
}

// action_queue_flush_locked publishes terminal outcomes without dropping pending work.
action_queue_flush_locked :: proc(queue: ^Action_Queue) {
    for &entry in queue^.pending {
        if !entry.occupied ||
           !action_outcome_terminal(entry.outcome, entry.request.completion) {
            continue
        }
        if queue^.receipt_count == len(queue^.receipts) {
            queue^.diagnostics.receipt_full += 1
            queue^.diagnostics.retained = u64(queue^.pending_count)
            return
        }
        queue^.receipts[queue^.receipt_write] = {
            token = entry.request.token,
            target = entry.request.target,
            outcome = entry.outcome,
        }
        queue^.receipt_write = (queue^.receipt_write + 1) % len(queue^.receipts)
        queue^.receipt_count += 1
        queue^.diagnostics.peak_receipts = max(
            queue^.diagnostics.peak_receipts, queue^.receipt_count)
        queue^.diagnostics.completed += 1
        entry = {}
        queue^.pending_count -= 1
    }
}

// action_queue_pop_receipt consumes one exact owner outcome without native pointers.
action_queue_pop_receipt :: proc(
    queue: ^Action_Queue, destination: ^Action_Receipt) -> bool {
    if queue == nil || destination == nil {
        return false
    }
    sync.mutex_lock(&queue^.mutex)
    defer sync.mutex_unlock(&queue^.mutex)
    if queue^.receipt_count == 0 {
        return false
    }
    destination^ = queue^.receipts[queue^.receipt_read]
    queue^.receipts[queue^.receipt_read] = {}
    queue^.receipt_read = (queue^.receipt_read + 1) % len(queue^.receipts)
    queue^.receipt_count -= 1
    return true
}
