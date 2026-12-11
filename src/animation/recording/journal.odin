package recording

import sync "core:sync"

// Open one working take and enqueue its connection-local definition row.
journal_begin :: proc(
    journal: ^Journal, take_generation: u64) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Invalid_Request, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if take_generation == 0 || journal^.take_generation != 0 ||
       journal^.reserved_request_id != 0 {
        return .Invalid_Request, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_request_capacity(journal) {
        return .Queue_Full, 0
    }
    journal_reset_take(journal, take_generation)
    journal_enqueue(journal, {
        request_id = request_id,
        take_generation = take_generation,
        kind = .Begin,
        format_version = RECORDING_FORMAT_VERSION,
    })
    return .Accepted, request_id
}

// Validate and copy one action before advancing the accepted sequence.
journal_append :: proc(
    journal: ^Journal,
    take_generation: u64,
    action: Recording_Action) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Not_Recording, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return journal_append_locked(journal, take_generation, action)
}

// Validate and enqueue one append while the journal lock is held.
journal_append_locked :: proc(
    journal: ^Journal,
    take_generation: u64,
    action: Recording_Action) -> (Journal_Admission_Result, u64) {
    status := journal_append_validation(journal, take_generation, action)
    if status != .Accepted {
        return status, 0
    }
    if !journal_has_request_capacity(journal) {
        return .Queue_Full, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available {
        return .Queue_Full, 0
    }
    request: Journal_Request = {
        request_id = request_id,
        take_generation = take_generation,
        sequence = action.sequence,
        kind = .Append,
        format_version = action.format_version,
    }
    if !recording_action_encode(action, request.action_bytes[:]) {
        return .Invalid_Action, 0
    }
    journal_enqueue(journal, request)
    journal_add_action_identities(journal, action)
    journal^.next_sequence += 1
    return .Accepted, request_id
}

// Check action order, lifecycle, values, and recording-local references.
journal_append_validation :: proc(
    journal: ^Journal,
    take_generation: u64,
    action: Recording_Action) -> Journal_Admission_Result {
    if journal^.take_generation != take_generation ||
       take_generation == 0 {
        return .Not_Recording
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full
    }
    if journal^.closed || journal^.failed || journal^.retiring {
        return .Closed
    }
    if action.sequence != journal^.next_sequence {
        return .Invalid_Order
    }
    if action.sequence > u64(RECORDING_MAX_ACTIONS) {
        return .Queue_Full
    }
    if recording_action_valid(action) != .None {
        return .Invalid_Action
    }
    if !journal_action_references_valid(journal, action) {
        return .Invalid_Action
    }
    return .Accepted
}

// Open a take and atomically admit its ordered start-clear action.
journal_begin_with_clear :: proc(
    journal: ^Journal,
    take_generation: u64,
    clear_action: Recording_Action) -> Journal_Admission_Result {
    if journal == nil {
        return .Invalid_Request
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if take_generation == 0 || journal^.take_generation != 0 ||
       journal^.reserved_request_id != 0 {
        return .Invalid_Request
    }
    if clear_action.kind != .Clear || clear_action.sequence != 1 ||
       recording_action_valid(clear_action) != .None {
        return .Invalid_Action
    }
    if !journal_has_request_capacity_for(journal, 2) ||
       journal^.next_request_id > max(u64) - 2 {
        return .Queue_Full
    }
    begin_id, begin_available := journal_next_request_id(journal)
    append_id, append_available := journal_next_request_id(journal)
    if !begin_available || !append_available {
        return .Unavailable
    }
    return journal_begin_with_clear_requests(
        journal, take_generation, clear_action, begin_id, append_id)
}

// Commit both initial requests after their values and capacity are validated.
journal_begin_with_clear_requests :: proc(
    journal: ^Journal,
    take_generation: u64,
    clear_action: Recording_Action,
    begin_id, append_id: u64) -> Journal_Admission_Result {
    append_request: Journal_Request = {
        request_id = append_id,
        take_generation = take_generation,
        sequence = clear_action.sequence,
        kind = .Append,
        format_version = clear_action.format_version,
    }
    if !recording_action_encode(clear_action, append_request.action_bytes[:]) {
        return .Invalid_Action
    }
    journal_reset_take(journal, take_generation)
    begin_request: Journal_Request = {
        request_id = begin_id,
        take_generation = take_generation,
        kind = .Begin,
        format_version = RECORDING_FORMAT_VERSION,
    }
    journal_enqueue(journal, begin_request)
    journal_enqueue(journal, append_request)
    journal^.next_sequence += 1
    return .Accepted
}

// Reset take-local state when a new generation becomes authoritative.
journal_reset_take :: proc(journal: ^Journal, take_generation: u64) {
    journal^.take_generation = take_generation
    journal^.next_sequence = 1
    journal^.closed = false
    journal^.failed = false
    journal^.retiring = false
    journal^.save_requested = false
    journal^.retiring_after_save = false
    journal^.local_identity_count = 0
    journal^.host_identity_count = 0
}

// Reserve journal capacity before Julia reserves the corresponding native host.
journal_prepare_append :: proc(
    journal: ^Journal,
    take_generation: u64,
    kind: Action_Kind,
    identity_count: int,
    reference_identity: u64 = 0) -> Journal_Admission_Reservation {
    if journal == nil {
        return journal_rejected_reservation(.Not_Recording)
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return journal_prepare_append_locked(
        journal, take_generation, kind, identity_count, reference_identity)
}

// Validate and reserve one append while the journal lock is held.
journal_prepare_append_locked :: proc(
    journal: ^Journal,
    take_generation: u64,
    kind: Action_Kind,
    identity_count: int,
    reference_identity: u64) -> Journal_Admission_Reservation {
    status := journal_prepare_append_validation(
        journal, take_generation, kind, identity_count, reference_identity)
    if status != .Accepted {
        return journal_rejected_reservation(status)
    }
    request_id, available := journal_next_request_id(journal)
    if !available {
        return journal_rejected_reservation(.Unavailable)
    }
    journal^.reserved_request_id = request_id
    journal^.reserved_take_generation = take_generation
    journal^.reserved_sequence = journal^.next_sequence
    journal^.reserved_identity_count = identity_count
    return {
        status = .Accepted,
        token = request_id,
        sequence = journal^.next_sequence,
    }
}

// Check lifecycle, references, identity bounds, sequence, and request capacity.
journal_prepare_append_validation :: proc(
    journal: ^Journal,
    take_generation: u64,
    kind: Action_Kind,
    identity_count: int,
    reference_identity: u64) -> Journal_Admission_Result {
    if journal^.take_generation != take_generation || take_generation == 0 {
        return .Not_Recording
    }
    if journal^.closed || journal^.failed || journal^.retiring {
        return .Closed
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full
    }
    if (kind == .Hide || kind == .Show) &&
       !recording_identity_contains(
           journal^.host_identities[:journal^.host_identity_count],
           reference_identity) {
        return .Not_Recording
    }
    if !journal_action_identity_count_valid(kind, identity_count) ||
       journal^.local_identity_count + identity_count > RECORDING_MAX_ENTITIES ||
       (identity_count > 0 &&
        journal^.host_identity_count >= RECORDING_MAX_ENTITIES) {
        return .Queue_Full
    }
    if journal^.next_sequence > u64(RECORDING_MAX_ACTIONS) ||
       !journal_has_request_capacity(journal) {
        return .Queue_Full
    }
    return .Accepted
}

// Return the number of local identities created by one action kind.
journal_action_identity_count :: proc(kind: Action_Kind) -> int {
    if kind == .Point || kind == .Circle || kind == .Trochoid ||
       kind == .Label || kind == .Parabola || kind == .Hyperbola {
        return 1
    }
    if kind == .Line || kind == .Cycloid || kind == .Circle_Region {
        return 3
    }
    return 0
}

// Accept the fixed construction shapes and variable three-to-five vertex polygons.
journal_action_identity_count_valid :: proc(kind: Action_Kind, count: int) -> bool {
    if kind == .Polygon {
        return count >= 4 && count <= 6
    }
    return count == journal_action_identity_count(kind)
}

// Match preflight identity accounting to the exact identities a commit introduces.
journal_action_reserved_identity_count :: proc(action: Recording_Action) -> int {
    if action.kind == .Polygon {
        return int(action.identity_count)
    }
    return journal_action_identity_count(action.kind)
}

// Return a typed failed reservation without relying on compact named literals.
journal_rejected_reservation :: proc(
    status: Journal_Admission_Result) -> Journal_Admission_Reservation {
    return {
        status = status,
    }
}

// Commit one prepared action after its native identities are successfully reserved.
journal_commit_append :: proc(
    journal: ^Journal,
    token: u64,
    action: Recording_Action) -> Journal_Admission_Result {
    if journal == nil || token == 0 {
        return .Invalid_Request
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return journal_commit_append_locked(journal, token, action)
}

// Validate and enqueue one prepared action while the journal lock is held.
journal_commit_append_locked :: proc(
    journal: ^Journal,
    token: u64,
    action: Recording_Action) -> Journal_Admission_Result {
    status := journal_commit_append_validation(journal, token, action)
    if status != .Accepted {
        return status
    }
    request: Journal_Request = {
        request_id = token,
        take_generation = journal^.take_generation,
        sequence = action.sequence,
        kind = .Append,
        format_version = action.format_version,
    }
    if !recording_action_encode(action, request.action_bytes[:]) {
        return .Invalid_Action
    }
    journal_enqueue(journal, request)
    journal_add_action_identities(journal, action)
    journal^.next_sequence += 1
    journal_clear_append_reservation(journal)
    return .Accepted
}

// Check that a committed action matches its open preflight reservation.
journal_commit_append_validation :: proc(
    journal: ^Journal,
    token: u64,
    action: Recording_Action) -> Journal_Admission_Result {
    if journal^.reserved_request_id != token ||
       journal^.reserved_take_generation != journal^.take_generation {
        return .Invalid_Request
    }
    if journal^.closed || journal^.failed || journal^.retiring {
        return .Closed
    }
    if action.sequence != journal^.reserved_sequence ||
       journal^.take_generation == 0 {
        return .Invalid_Order
    }
    if recording_action_valid(action) != .None ||
       !journal_action_references_valid(journal, action) ||
       journal_action_reserved_identity_count(action) !=
            journal^.reserved_identity_count {
        return .Invalid_Action
    }
    return .Accepted
}

// Release one preflighted admission after native construction rejects it.
journal_cancel_append :: proc(journal: ^Journal, token: u64) -> bool {
    if journal == nil || token == 0 {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.reserved_request_id != token {
        return false
    }
    journal_clear_append_reservation(journal)
    return true
}

// Return a stable copy of journal lifecycle and queue state.
journal_status :: proc(journal: ^Journal) -> Journal_Status {
    if journal == nil {
        return {}
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return {
        take_generation = journal^.take_generation,
        next_sequence = journal^.next_sequence,
        request_count = u32(journal^.request_count),
        result_count = u32(journal^.result_count),
        recording = journal^.take_generation != 0 && !journal^.closed,
        closed = journal^.closed,
        failed = journal^.failed,
        retiring = journal^.retiring,
        save_requested = journal^.save_requested,
        request_active = journal^.request_active,
    }
}

// Report retirement state without exposing concurrently-mutated journal fields.
journal_is_retiring :: proc(journal: ^Journal) -> bool {
    if journal == nil {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return journal^.retiring
}

// Queue terminal retirement atomically with observing the active take generation.
journal_retire_current :: proc(
    journal: ^Journal) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Invalid_Request, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    journal_forget_take_results(journal)
    if journal^.take_generation == 0 {
        return .Not_Recording, 0
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full, 0
    }
    if journal^.retiring {
        return .Closed, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_internal_request_capacity(journal) {
        return .Queue_Full, 0
    }
    preserve_save := journal^.save_requested
    if !preserve_save {
        journal^.request_count = 0
        journal^.request_head = 0
    }
    journal^.closed = true
    journal^.retiring = true
    journal^.retiring_after_save = preserve_save
    journal_enqueue(journal, {
        request_id = request_id,
        take_generation = journal^.take_generation,
        kind = .Discard,
        format_version = RECORDING_FORMAT_VERSION,
    })
    return .Accepted, request_id
}

// Drop the closed Terminal's take results without disturbing collection lookups.
journal_forget_take_results :: proc(journal: ^Journal) {
    kept := 0
    for offset in 0..<journal^.result_count {
        index := (journal^.result_head + offset) % RECORDING_JOURNAL_RESULT_CAPACITY
        result := journal^.results[index]
        if result.take_generation == 0 {
            tail := (journal^.result_head + kept) % RECORDING_JOURNAL_RESULT_CAPACITY
            journal^.results[tail] = result
            kept += 1
        }
    }
    journal^.result_count = kept
}

// Report queued requests that the shared userdata worker must service.
journal_has_pending :: proc(journal: ^Journal) -> bool {
    if journal == nil {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    return journal^.request_count > 0
}

// Validate local identities before admitting an action to the ordered journal.
journal_action_references_valid :: proc(
    journal: ^Journal, action: Recording_Action) -> bool {
    switch action.kind {
    case .Hide, .Show:
        return recording_identity_contains(
            journal^.host_identities[:journal^.host_identity_count],
            action.identities[0])
    case .Transform:
        return journal_transform_references_valid(journal, action)
    case .Point, .Line, .Circle, .Cycloid, .Trochoid, .Polygon,
        .Circle_Region, .Label, .Parabola, .Hyperbola:
        return journal_construction_references_valid(journal, action)
    case .Pen_Highlight, .Compass_Highlight:
        return true
    case .Clear, .Wait:
        return true
    }
    return false
}

// Require transform targets and optional orientation hosts to be take-local.
journal_transform_references_valid :: proc(
    journal: ^Journal, action: Recording_Action) -> bool {
    payload, valid := action.payload.(Recording_Transform_Payload)
    if !valid {
        return false
    }
    if payload.host_identity != 0 &&
       !recording_identity_contains(
           journal^.host_identities[:journal^.host_identity_count],
           payload.host_identity) {
        return false
    }
    for index in 0..<int(action.identity_count) {
        if !recording_identity_contains(
            journal^.local_identities[:journal^.local_identity_count],
            action.identities[index]) {
            return false
        }
    }
    return true
}

// Reserve identity capacity and reject duplicates before appending a construction.
journal_construction_references_valid :: proc(
    journal: ^Journal, action: Recording_Action) -> bool {
    added := int(action.identity_count)
    if journal^.local_identity_count + added > RECORDING_MAX_ENTITIES ||
       journal^.host_identity_count >= RECORDING_MAX_ENTITIES {
        return false
    }
    for index in 0..<added {
        identity := action.identities[index]
        if recording_identity_contains(
            journal^.local_identities[:journal^.local_identity_count], identity) {
            return false
        }
    }
    return true
}

// Retain introduced local identities only after request admission succeeds.
journal_add_action_identities :: proc(
    journal: ^Journal, action: Recording_Action) {
    if action.kind != .Point && action.kind != .Line && action.kind != .Circle &&
       action.kind != .Cycloid && action.kind != .Trochoid &&
       action.kind != .Polygon && action.kind != .Circle_Region &&
       action.kind != .Label && action.kind != .Parabola &&
       action.kind != .Hyperbola {
        return
    }
    added := int(action.identity_count)
    for index in 0..<added {
        identity := action.identities[index]
        journal^.local_identities[journal^.local_identity_count] = identity
        journal^.local_identity_count += 1
    }
    journal^.host_identities[journal^.host_identity_count] =
        action.identities[0]
    journal^.host_identity_count += 1
}

// Close membership immediately and append an ordered close request.
journal_close :: proc(
    journal: ^Journal, take_generation: u64) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Not_Recording, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.take_generation != take_generation ||
       take_generation == 0 {
        return .Not_Recording, 0
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full, 0
    }
    if journal^.closed || journal^.failed || journal^.retiring {
        return .Closed, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_internal_request_capacity(journal) {
        return .Queue_Full, 0
    }
    journal_enqueue(journal, {
        request_id = request_id,
        take_generation = take_generation,
        kind = .Close,
        format_version = RECORDING_FORMAT_VERSION,
    })
    journal^.closed = true
    return .Accepted, request_id
}

// Queue one exact-name save after every already-admitted action and close.
journal_save :: proc(
    journal: ^Journal,
    take_generation: u64,
    name: string) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Not_Recording, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.take_generation != take_generation ||
       take_generation == 0 {
        return .Not_Recording, 0
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full, 0
    }
    if !recording_name_is_valid(name) {
        return .Invalid_Request, 0
    }
    if !journal^.closed || journal^.failed || journal^.retiring ||
       journal^.save_requested {
        return .Closed, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_request_capacity(journal) {
        return .Queue_Full, 0
    }
    request: Journal_Request = {
        request_id = request_id,
        take_generation = take_generation,
        kind = .Save,
        format_version = RECORDING_FORMAT_VERSION,
        name_length = u16(len(name)),
    }
    copy(request.name[:len(name)], transmute([]u8)name)
    journal_enqueue(journal, request)
    journal^.save_requested = true
    return .Accepted, request_id
}

// Admit a save destined by exact Collection name.
journal_save_collection_name :: proc(
    journal: ^Journal,
    take_generation: u64,
    title: string,
    collection_name: string) -> (Journal_Admission_Result, u64) {
    if journal == nil || take_generation == 0 ||
       !recording_name_is_valid(title) ||
       !recording_name_is_valid(collection_name) {
        return .Invalid_Request, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    destination: Journal_Save_Destination_Request = {
        take_generation = take_generation,
        title_length = u16(len(title)),
        destination_kind = .Collection_Name,
        collection_name_length = u16(len(collection_name)),
    }
    copy(destination.title[:len(title)], transmute([]u8)title)
    copy(destination.collection_name[:len(collection_name)],
        transmute([]u8)collection_name)
    return journal_save_destination_locked(journal, &destination)
}

// Admit a save destined by a pinned Collection UUID text.
journal_save_collection_uuid :: proc(
    journal: ^Journal,
    take_generation: u64,
    title: string,
    collection_uuid: string) -> (Journal_Admission_Result, u64) {
    if journal == nil || take_generation == 0 ||
       !recording_name_is_valid(title) || len(collection_uuid) != 36 {
        return .Invalid_Request, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    destination: Journal_Save_Destination_Request = {
        take_generation = take_generation,
        title_length = u16(len(title)),
        destination_kind = .Collection_Uuid,
        collection_uuid_length = u16(len(collection_uuid)),
    }
    copy(destination.title[:len(title)], transmute([]u8)title)
    copy(destination.collection_uuid[:len(collection_uuid)],
        transmute([]u8)collection_uuid)
    return journal_save_destination_locked(journal, &destination)
}

// Enqueue one collection-destination save after validating closed take state.
journal_save_destination_locked :: proc(
    journal: ^Journal,
    destination: ^Journal_Save_Destination_Request) -> (Journal_Admission_Result, u64) {
    if journal^.take_generation != destination^.take_generation ||
       !journal^.closed || journal^.failed || journal^.retiring ||
       journal^.save_requested {
        return .Closed, 0
    }
    if !journal_has_request_capacity(journal) {
        return .Queue_Full, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available {
        return .Queue_Full, 0
    }
    request: Journal_Request = {
        request_id = request_id,
        take_generation = destination^.take_generation,
        kind = .Save,
        format_version = RECORDING_FORMAT_VERSION,
        destination_kind = destination^.destination_kind,
        name_length = destination^.title_length,
        collection_name_length = destination^.collection_name_length,
        collection_uuid_length = destination^.collection_uuid_length,
    }
    copy(request.name[:destination^.title_length],
        destination^.title[:destination^.title_length])
    copy(request.collection_name[:destination^.collection_name_length],
        destination^.collection_name[:destination^.collection_name_length])
    copy(request.collection_uuid[:destination^.collection_uuid_length],
        destination^.collection_uuid[:destination^.collection_uuid_length])
    journal_enqueue(journal, request)
    journal^.save_requested = true
    return .Accepted, request_id
}

// Admit an exact-name Collection lookup behind the shared worker queue.
journal_collection_lookup :: proc(
    journal: ^Journal,
    name: string,
    occurrence: u32) -> (Journal_Admission_Result, u64) {
    if journal == nil || occurrence == 0 ||
       !recording_name_is_valid(name) {
        return .Invalid_Request, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if !journal_has_request_capacity(journal) {
        return .Queue_Full, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available {
        return .Queue_Full, 0
    }
    request: Journal_Request = {
        request_id = request_id,
        kind = .Collection_Lookup,
        format_version = RECORDING_FORMAT_VERSION,
        destination_kind = .Collection_Name,
        occurrence = occurrence,
    }
    request.collection_name_length = u16(len(name))
    copy(request.collection_name[:len(name)], transmute([]u8)name)
    journal_enqueue(journal, request)
    return .Accepted, request_id
}

// Retire a take, retaining its ordered source when a named save was admitted.
journal_discard :: proc(
    journal: ^Journal, take_generation: u64) -> (Journal_Admission_Result, u64) {
    if journal == nil {
        return .Not_Recording, 0
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.take_generation != take_generation ||
       take_generation == 0 {
        return .Not_Recording, 0
    }
    if journal^.reserved_request_id != 0 {
        return .Queue_Full, 0
    }
    if journal^.retiring {
        return .Closed, 0
    }
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_internal_request_capacity(journal) {
        return .Queue_Full, 0
    }
    preserve_save := journal^.save_requested
    if !preserve_save {
        journal^.request_count = 0
        journal^.request_head = 0
    }
    journal^.closed = true
    journal^.retiring = true
    journal^.retiring_after_save = preserve_save
    journal_enqueue(journal, {
        request_id = request_id,
        take_generation = take_generation,
        kind = .Discard,
        format_version = RECORDING_FORMAT_VERSION,
    })
    return .Accepted, request_id
}

// Return the next immutable request without transferring its queue ownership.
journal_peek_request :: proc(journal: ^Journal) -> (Journal_Request, bool) {
    if journal == nil {
        return {}, false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.request_active || journal^.request_count == 0 {
        return {}, false
    }
    return journal^.requests[journal^.request_head], true
}

// Move exactly the current queue head into worker-owned active storage.
journal_mark_submitted :: proc(
    journal: ^Journal, request_id, take_generation: u64) -> bool {
    if journal == nil {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.request_active || journal^.request_count == 0 {
        return false
    }
    request := journal^.requests[journal^.request_head]
    if request.request_id != request_id ||
       request.take_generation != take_generation {
        return false
    }
    journal^.active_request = request
    journal^.request_active = true
    journal^.request_head = (journal^.request_head + 1) %
        RECORDING_JOURNAL_REQUEST_CAPACITY
    journal^.request_count -= 1
    return true
}

// Publish one joined result only if its take generation is still current.
journal_complete :: proc(
    journal: ^Journal,
    request_id, take_generation: u64,
    succeeded: bool) -> bool {
    if journal == nil {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if !journal^.request_active {
        return false
    }
    request := journal^.active_request
    if request.request_id != request_id ||
       request.take_generation != take_generation {
        return false
    }
    journal^.request_active = false
    journal^.active_request = {}
    return journal_complete_result(journal, request, take_generation, succeeded)
}

// Complete an active save or lookup and copy its joined destination UUID text.
journal_complete_destination :: proc(
    journal: ^Journal,
    request_id, take_generation: u64,
    succeeded: bool,
    destination: ^Journal_Destination_Result) -> bool {
    if journal == nil || destination == nil ||
       destination^.uuid_length > u16(len(destination^.uuid_text)) {
        return false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if !journal^.request_active {
        return false
    }
    request := journal^.active_request
    if request.request_id != request_id ||
       (request.kind != .Collection_Lookup &&
        request.take_generation != take_generation) {
        return false
    }
    copy(request.destination_uuid[:destination^.uuid_length],
        destination^.uuid_text[:destination^.uuid_length])
    request.destination_uuid_length = destination^.uuid_length
    journal^.request_active = false
    journal^.active_request = {}
    return journal_complete_result(journal, request, take_generation, succeeded)
}

// Publish or retire one joined request after its identity has been verified.
journal_complete_result :: proc(
    journal: ^Journal,
    request: Journal_Request,
    take_generation: u64,
    succeeded: bool) -> bool {
    if request.kind == .Discard {
        return journal_complete_discard(journal, succeeded)
    }
    if request.kind == .Save {
        journal^.save_requested = false
        journal^.retiring_after_save = false
        journal_publish_result(journal, request, succeeded)
        return true
    }
    if request.kind == .Collection_Lookup {
        journal_publish_result(journal, request, succeeded)
        return true
    }
    if take_generation != journal^.take_generation ||
       (journal^.retiring && !journal^.retiring_after_save) {
        return false
    }
    journal_publish_result(journal, request, succeeded)
    if !succeeded {
        journal^.failed = true
        journal^.closed = true
        _ = journal_cancel_queued_save(journal)
        _ = journal_schedule_failure_discard(journal)
    }
    return true
}

// Clear take-local state only after its ordered TEMP discard succeeds.
journal_complete_discard :: proc(journal: ^Journal, succeeded: bool) -> bool {
    if !succeeded {
        journal^.failed = true
        journal^.retiring = false
        journal^.retiring_after_save = false
        journal^.save_requested = false
        journal^.retiring_after_save = false
        return false
    }
    journal^.take_generation = 0
    journal^.next_sequence = 0
    journal^.closed = false
    journal^.failed = false
    journal^.retiring = false
    journal^.local_identity_count = 0
    journal^.host_identity_count = 0
    journal_clear_append_reservation(journal)
    return true
}

// Report an admitted save as failed if an earlier journal write invalidates it.
journal_cancel_queued_save :: proc(journal: ^Journal) -> bool {
    for offset in 0..<journal^.request_count {
        index := (journal^.request_head + offset) %
            RECORDING_JOURNAL_REQUEST_CAPACITY
        request := journal^.requests[index]
        if request.kind == .Save {
            journal_publish_result(journal, request, false)
            journal^.save_requested = false
            journal^.retiring_after_save = false
            return true
        }
    }
    return false
}

// Consume one generation-qualified result after its owner handles the outcome.
journal_take_result :: proc(journal: ^Journal) -> (Journal_Result, bool) {
    if journal == nil {
        return {}, false
    }
    sync.mutex_lock(&journal^.mutex)
    defer sync.mutex_unlock(&journal^.mutex)
    if journal^.result_count == 0 {
        return {}, false
    }
    result := journal^.results[journal^.result_head]
    journal^.results[journal^.result_head] = {}
    journal^.result_head = (journal^.result_head + 1) %
        RECORDING_JOURNAL_RESULT_CAPACITY
    journal^.result_count -= 1
    return result, true
}

// Generate one nonzero monotonically increasing request identity.
journal_next_request_id :: proc(journal: ^Journal) -> (u64, bool) {
    if journal == nil || journal^.next_request_id == max(u64) {
        return 0, false
    }
    journal^.next_request_id += 1
    return journal^.next_request_id, true
}

// Reserve a result slot for every accepted request and one failure cleanup.
journal_has_request_capacity :: proc(journal: ^Journal) -> bool {
    outstanding := journal^.request_count + journal^.result_count
    if journal^.request_active {
        outstanding += 1
    }
    if journal^.reserved_request_id != 0 {
        outstanding += 1
    }
    return outstanding < RECORDING_JOURNAL_REQUEST_CAPACITY - 1
}

// Check caller capacity for an atomic multi-request admission.
journal_has_request_capacity_for :: proc(
    journal: ^Journal, requested: int) -> bool {
    outstanding := journal^.request_count + journal^.result_count
    if journal^.request_active {
        outstanding += 1
    }
    if journal^.reserved_request_id != 0 {
        outstanding += 1
    }
    return outstanding + requested < RECORDING_JOURNAL_REQUEST_CAPACITY - 1
}

// Allow internal cleanup to consume the one slot reserved from caller requests.
journal_has_internal_request_capacity :: proc(journal: ^Journal) -> bool {
    outstanding := journal^.request_count + journal^.result_count
    if journal^.request_active {
        outstanding += 1
    }
    if journal^.reserved_request_id != 0 {
        outstanding += 1
    }
    return outstanding < RECORDING_JOURNAL_REQUEST_CAPACITY
}

// Release the single outstanding animation admission reservation.
journal_clear_append_reservation :: proc(journal: ^Journal) {
    journal^.reserved_request_id = 0
    journal^.reserved_take_generation = 0
    journal^.reserved_sequence = 0
    journal^.reserved_identity_count = 0
}

// Append one copied request to the bounded journal FIFO.
journal_enqueue :: proc(journal: ^Journal, request: Journal_Request) {
    tail := (journal^.request_head + journal^.request_count) %
        RECORDING_JOURNAL_REQUEST_CAPACITY
    journal^.requests[tail] = request
    journal^.request_count += 1
}

// Publish only while the result still has a consumer.
journal_publish_result :: proc(
    journal: ^Journal, request: Journal_Request, succeeded: bool) {
    if journal^.retiring && request.take_generation != 0 {
        return
    }
    tail := (journal^.result_head + journal^.result_count) %
        RECORDING_JOURNAL_RESULT_CAPACITY
    journal^.results[tail] = {
        request_id = request.request_id,
        take_generation = request.take_generation,
        sequence = request.sequence,
        kind = request.kind,
        succeeded = succeeded,
        destination_uuid = request.destination_uuid,
        destination_uuid_length = request.destination_uuid_length,
    }
    journal^.result_count += 1
}

// Ensure a failed write cannot leave a partial take eligible for save.
journal_schedule_failure_discard :: proc(journal: ^Journal) -> bool {
    request_id, available := journal_next_request_id(journal)
    if !available || !journal_has_internal_request_capacity(journal) {
        return false
    }
    journal^.request_count = 0
    journal^.request_head = 0
    journal^.retiring = true
    journal^.retiring_after_save = false
    journal_enqueue(journal, {
        request_id = request_id,
        take_generation = journal^.take_generation,
        kind = .Discard,
        format_version = RECORDING_FORMAT_VERSION,
    })
    return true
}
