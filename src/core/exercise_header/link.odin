package exerciseheader

import uuid "core:encoding/uuid"

// Link_Phase tracks one internal exercise link through resolve, reset, and read.
Link_Phase :: enum u8 {
    Idle,
    Resolving,
    Awaiting_Inspection_Return,
    Awaiting_Reset,
    Awaiting_Ready,
    Reading,
}

// Link_Destination identifies the owner of the fresh exercise attempt.
Link_Destination :: enum u8 {
    Terminal,
    Builder,
}

// Link_State retains the request and resolved identity across destination reset.
Link_State :: struct {
    phase: Link_Phase,
    destination: Link_Destination,
    dynview_origin: bool,
    user_namespace: bool,
    token: u64,
    source_runtime_generation: u64,
    source_animation_generation: u64,
    source_animation_id: [36]u8,
    destination_animation_id: uuid.Identifier,
    destination_generation: u64,
    header_request_id: u64,
    identity: [36]u8,
}
