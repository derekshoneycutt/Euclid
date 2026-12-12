package debugmcpendpoint

MAX_ENDPOINT_PATH_BYTES :: 256
MAX_DISCOVERED_INSTANCES :: 16

Endpoint_Error :: enum u8 {
    None,
    Invalid_Argument,
    Invalid_Directory,
    Permission_Denied,
    Busy,
    Bind_Failed,
    Connect_Failed,
    Accept_Failed,
    Peer_Rejected,
    Timeout,
    Closed,
    Frame_Oversize,
    Invalid_Frame,
    Internal_Failure,
}

Discovery_Kind :: enum u8 {
    None_Found,
    Single,
    Multiple,
}

Server :: struct {
    listen_fd: rawptr,
    active_fd: rawptr,
    pid: u32,
    owned: bool,
    active: bool,
    path: [MAX_ENDPOINT_PATH_BYTES]u8,
    path_length: u16,
}

Client :: struct {
    fd: rawptr,
    path: [MAX_ENDPOINT_PATH_BYTES]u8,
    path_length: u16,
}

Discovery_Result :: struct {
    kind: Discovery_Kind,
    count: u16,
    pids: [MAX_DISCOVERED_INSTANCES]u32,
    paths: [MAX_DISCOVERED_INSTANCES][MAX_ENDPOINT_PATH_BYTES]u8,
    path_lengths: [MAX_DISCOVERED_INSTANCES]u16,
}

// Encode the request identity into a fixed-width filename component.
capture_request_digits :: proc(out: ^[20]u8, request_id: u64) {
    value := request_id
    for i := len(out^) - 1; i >= 0; i -= 1 {
        out[i] = '0' + u8(value % 10)
        value /= 10
    }
}
