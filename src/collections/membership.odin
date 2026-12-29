package collections

import uuid "core:encoding/uuid"
import "core:unicode/utf8"
import strings "core:strings"
import storage "../core/storage"

// Resolve membership across all supported parents without imposing edit policy.
collection_animation_identity :: proc(
    set: ^Set, collection_id,
    animation_id: uuid.Identifier) -> (Placement_Identity, Policy_Error) {
    if set == nil || !set.initialized {
        return {}, .Invalid_Set
    }
    if animation_id == {} {
        return {}, .Invalid_Identity
    }
    if find_collection(set, collection_id) < 0 {
        return {}, .Missing_Collection
    }
    for entry in set.entries[:set.entry_count] {
        if entry.collection_id == collection_id && entry.kind == .Animation &&
            entry.animation_id == animation_id {
            return {
                collection_id = collection_id,
                parent_entry_id = entry.parent_entry_id,
                entry_id = entry.id,
            }, .None
        }
    }
    return {}, .Not_In_Collection
}

// Capture a fresh, unnamed root placement for one writable custom destination.
make_collection_animation_add_mutation :: proc(
    set: ^Set, collection_id, entry_id,
    animation_id: uuid.Identifier) -> (Mutation, Policy_Error) {
    _, failure := collection_edit_index(set, collection_id)
    if failure != .None {
        return {}, failure
    }
    if entry_id == {} || animation_id == {} ||
        find_entry(set, entry_id) >= 0 {
        return {}, .Invalid_Identity
    }
    if collection_animation_exists(set, collection_id, animation_id, -1) {
        return {}, .Already_In_Collection
    }
    if maximum_collection_root_order(set, collection_id) == max(i64) {
        return {}, .Order_Overflow
    }
    return {
        kind = .Add_Collection_Animation,
        placement = {
            collection_id = collection_id,
            entry_id = entry_id,
        },
        entry_id = entry_id,
        animation_id = animation_id,
    }, .None
}

// Capture the exact extant animation placement, including a supported nested parent.
make_collection_animation_remove_mutation :: proc(
    set: ^Set, identity: Placement_Identity) -> (Mutation, Policy_Error) {
    _, failure := collection_edit_index(set, identity.collection_id)
    if failure != .None {
        return {}, failure
    }
    placement, policy := placement_resolve(set, identity)
    if policy != .None {
        return {}, policy
    }
    if placement.kind != .Animation {
        return {}, .Invalid_Identity
    }
    return {
        kind = .Remove_Collection_Animation,
        placement = identity,
        entry_id = identity.entry_id,
        animation_id = placement.animation_id,
    }, .None
}

// Append after the last live root without borrowing a nested child's order.
maximum_collection_root_order :: proc(
    set: ^Set, collection_id: uuid.Identifier) -> i64 {
    maximum_order: i64 = -1
    for entry in set.entries[:set.entry_count] {
        if entry.collection_id == collection_id &&
            entry.parent_entry_id == {} &&
            entry.sibling_order > maximum_order {
            maximum_order = entry.sibling_order
        }
    }
    return maximum_order
}

// Revalidate immutable add scope and acquire a new placement with no historical alias.
apply_collection_animation_add_mutation :: proc(
    set: ^Set, mutation: Mutation) -> Mutation_Error {
    if mutation.placement.entry_id != mutation.entry_id ||
        mutation.placement.parent_entry_id != {} {
        return .Invalid_Entry
    }
    _, failure := make_collection_animation_add_mutation(
        set, mutation.placement.collection_id, mutation.entry_id, mutation.animation_id)
    if failure != .None {
        return .Policy
    }
    appended := append_entry(set, {
        id = mutation.entry_id,
        collection_id = mutation.placement.collection_id,
        sibling_order = maximum_collection_root_order(
            set, mutation.placement.collection_id) + 1,
        kind = .Animation,
        animation_id = mutation.animation_id,
    })
    if appended == .Allocation_Failed || appended == .Capacity {
        return .Allocation_Failed
    }
    if appended != .None {
        return .Policy
    }
    return .None
}

// Remove only the captured animation placement; never retarget a stale membership toggle.
apply_collection_animation_remove_mutation :: proc(
    set: ^Set, mutation: Mutation) -> Mutation_Error {
    if mutation.entry_id != mutation.placement.entry_id ||
        mutation.animation_id == {} {
        return .Invalid_Entry
    }
    current, failure := make_collection_animation_remove_mutation(
        set, mutation.placement)
    if failure != .None || current.animation_id != mutation.animation_id {
        return .Policy
    }
    index := find_entry(set, mutation.entry_id)
    if placement_remove_at(set, index) != .None {
        return .Policy
    }
    return .None
}

// Append one new recording placement with the mutation title as its canonical label.
apply_collection_recording_add_mutation :: proc(
    set: ^Set, mutation: Mutation) -> Mutation_Error {
    if mutation.placement.entry_id != mutation.entry_id ||
        mutation.placement.parent_entry_id != {} ||
        mutation.recording_id == {} ||
        mutation.custom_name_length <= 0 ||
        mutation.custom_name_length > ENTRY_NAME_MAX_BYTES {
        return .Invalid_Entry
    }
    mutable_mutation := mutation
    title_bytes: [ENTRY_NAME_MAX_BYTES]u8
    copy(title_bytes[:mutation.custom_name_length],
        mutable_mutation.custom_name[:mutation.custom_name_length])
    title := string(title_bytes[:mutation.custom_name_length])
    made, failure := make_collection_recording_add_mutation(
        set, mutation.placement.collection_id, mutation.entry_id,
        mutation.recording_id, title)
    if failure != .None || made.kind != mutation.kind {
        return .Policy
    }
    appended := append_entry(set, recording_add_entry(set, mutation, title))
    if appended == .Allocation_Failed || appended == .Capacity {
        return .Allocation_Failed
    }
    return .Policy if appended != .None else .None
}

// Keep the definition's title separate from a copied placement display name.
recording_add_entry :: proc(set: ^Set, mutation: Mutation, title: string) -> Entry {
    canonical := transmute([]u8)title
    for entry in set.entries[:set.entry_count] {
        if entry.kind == .Recording && entry.recording_id == mutation.recording_id {
            canonical = entry.canonical_name
            break
        }
    }
    custom := transmute([]u8)title if string(canonical) != title else nil
    return {
        id = mutation.entry_id,
        collection_id = mutation.placement.collection_id,
        sibling_order = maximum_collection_root_order(
            set, mutation.placement.collection_id) + 1,
        kind = .Recording,
        recording_id = mutation.recording_id,
        canonical_name = canonical,
        canonical_name_length = len(canonical),
        custom_name = custom,
        custom_name_length = len(custom),
    }
}

// Count durable placements across custom lists and Favorites.
recording_placement_count :: proc(set: ^Set, recording_id: uuid.Identifier) -> int {
    count := 0
    for entry in set.entries[:set.entry_count] {
        if entry.kind == .Recording && entry.recording_id == recording_id {
            count += 1
        }
    }
    return count
}

// Collection deletion loses a recording only when every placement leaves the subtree.
collection_delete_loses_recording :: proc(
    set: ^Set, collection_id: uuid.Identifier) -> bool {
    if set == nil {
        return false
    }
    for candidate in set.entries[:set.entry_count] {
        if candidate.kind != .Recording || candidate.collection_id != collection_id {
            continue
        }
        survivor := false
        for entry in set.entries[:set.entry_count] {
            if entry.kind == .Recording &&
                entry.recording_id == candidate.recording_id &&
                entry.collection_id != collection_id {
                survivor = true
                break
            }
        }
        if !survivor {
            return true
        }
    }
    return false
}

// Remove only the exact recording placement captured by this mutation.
apply_collection_recording_remove_mutation :: proc(
    set: ^Set, mutation: Mutation) -> Mutation_Error {
    if mutation.entry_id != mutation.placement.entry_id ||
        mutation.recording_id == {} {
        return .Invalid_Entry
    }
    current, failure := make_collection_recording_remove_mutation(set, mutation.placement)
    if failure != .None ||
        current.recording_id != mutation.recording_id {
        return .Policy
    }
    index := find_entry(set, mutation.entry_id)
    if placement_remove_at(set, index) != .None {
        return .Policy
    }
    return .None
}

// Resolve one recording placement in exactly one writable Collection scope.
collection_recording_identity :: proc(
    set: ^Set, collection_id,
    recording_id: uuid.Identifier) -> (Placement_Identity, Policy_Error) {
    if set == nil || !set.initialized {
        return {}, .Invalid_Set
    }
    if recording_id == {} {
        return {}, .Invalid_Identity
    }
    if find_collection(set, collection_id) < 0 {
        return {}, .Missing_Collection
    }
    for entry in set.entries[:set.entry_count] {
        if entry.collection_id == collection_id &&
            entry.kind == .Recording &&
            entry.recording_id == recording_id {
            return {
                collection_id = collection_id,
                parent_entry_id = entry.parent_entry_id,
                entry_id = entry.id,
            }, .None
        }
    }
    return {}, .Not_In_Collection
}

// Capture a fresh recording placement under a writable list or Favorites.
make_collection_recording_add_mutation :: proc(
    set: ^Set, collection_id, entry_id,
    recording_id: uuid.Identifier,
    title: string) -> (Mutation, Policy_Error) {
    _, failure := collection_edit_index(set, collection_id)
    if failure != .None &&
        (failure != .Read_Only || collection_id != FAVORITES_COLLECTION_ID) {
        return {}, failure
    }
    if entry_id == {} || recording_id == {} ||
        find_entry(set, entry_id) >= 0 ||
        len(title) == 0 || len(title) > ENTRY_NAME_MAX_BYTES ||
        !utf8.valid_string(title) ||
        len(strings.trim_space(title)) == 0 {
        if len(title) == 0 || len(title) > ENTRY_NAME_MAX_BYTES ||
            !utf8.valid_string(title) ||
            len(strings.trim_space(title)) == 0 {
            return {}, .Invalid_Name
        }
        return {}, .Invalid_Identity
    }
    if collection_recording_exists(set, collection_id, recording_id, -1) {
        return {}, .Already_Favorited if
            collection_id == FAVORITES_COLLECTION_ID else .Already_In_Collection
    }
    if maximum_collection_root_order(set, collection_id) == max(i64) {
        return {}, .Order_Overflow
    }
    title_bytes := transmute([]u8)title
    mutation: Mutation = {
        kind = .Add_Favorite if collection_id == FAVORITES_COLLECTION_ID else
            .Add_Collection_Recording,
        placement = {
            collection_id = collection_id,
            entry_id = entry_id,
        },
        entry_id = entry_id,
        recording_id = recording_id,
        custom_name_length = len(title),
    }
    copy(mutation.custom_name[:mutation.custom_name_length], title_bytes)
    return mutation, .None
}

// Capture the exact extant recording placement, including a supported nested parent.
make_collection_recording_remove_mutation :: proc(
    set: ^Set,
    identity: Placement_Identity) -> (Mutation, Policy_Error) {
    _, failure := collection_edit_index(set, identity.collection_id)
    if failure != .None {
        return {}, failure
    }
    placement, policy := placement_resolve(set, identity)
    if policy != .None {
        return {}, policy
    }
    if placement.kind != .Recording {
        return {}, .Invalid_Identity
    }
    return {
        kind = .Remove_Collection_Recording,
        placement = identity,
        entry_id = identity.entry_id,
        recording_id = placement.recording_id,
    }, .None
}

// Retire one leaf's owned labels and repair lookup positions without allocation.
placement_remove_at :: proc(set: ^Set, index: int) -> Policy_Error {
    allocator := storage.tlsf_owner_allocator(&set.allocator)
    delete(set.entries[index].custom_name, allocator)
    delete(set.entries[index].canonical_name, allocator)
    for move in index..<(set.entry_count - 1) {
        set.entries[move] = set.entries[move + 1]
    }
    set.entry_count -= 1
    set.entries[set.entry_count] = {}
    if !entry_index_rebuild(set) {
        return .Invalid_Set
    }
    return .None
}
