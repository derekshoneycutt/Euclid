#+build windows
package debugmcpendpoint

import protocol "../protocol"

import windows "core:sys/windows"
import "core:time"

WINDOWS_ENDPOINT_TIMEOUT_MS :: 5000
WINDOWS_ENDPOINT_BUF_SIZE :: 64 * 1024
WINDOWS_PIPE_NOWAIT :: 1
WINDOWS_PIPE_LISTENING :: 536
foreign import endpoint_advapi32 "system:Advapi32.lib"
foreign import endpoint_kernel32 "system:Kernel32.lib"

foreign endpoint_advapi32 {
    @(link_name="ConvertStringSecurityDescriptorToSecurityDescriptorW")
    endpoint_convert_sddl :: proc(
        sddl: windows.LPCWSTR,
        revision: windows.DWORD,
        security_descriptor: ^rawptr,
        size: ^windows.DWORD) -> windows.BOOL ---
}

foreign endpoint_kernel32 {
    @(link_name="GetTickCount64")
    endpoint_get_tick_count64 :: proc() -> u64 ---
}

// Start one Windows named-pipe server owned by the current user.
server_start :: proc(server: ^Server) -> Endpoint_Error {
    if server == nil {
        return .Invalid_Argument
    }
    server^ = {}
    pid := u32(windows.GetCurrentProcessId())
    server.pid = pid
    path_units: [MAX_ENDPOINT_PATH_BYTES]u16
    path_length := windows_endpoint_pipe_name(path_units[:], pid)
    if path_length == 0 {
        return .Invalid_Argument
    }
    for index in 0..<path_length {
        server.path[index] = u8(path_units[index])
    }
    server.path_length = u16(path_length)
    server.owned = true
    return server_bind(server)
}

// Create the duplex named-pipe instance and begin one-client admission.
server_bind :: proc(server: ^Server) -> Endpoint_Error {
    if server == nil {
        return .Invalid_Argument
    }
    units: [MAX_ENDPOINT_PATH_BYTES]u16
    name_length := windows_endpoint_pipe_name_from_path(
        units[:], server.path[:int(server.path_length)], int(server.path_length))
    if name_length == 0 {
        return .Invalid_Argument
    }
    security_attributes: windows.SECURITY_ATTRIBUTES
    security_descriptor: rawptr
    security_attributes.nLength = windows.DWORD(size_of(windows.SECURITY_ATTRIBUTES))
    security_attributes.bInheritHandle = false
    if !windows_endpoint_current_user_sddl(&security_descriptor, &security_attributes) {
        return .Permission_Denied
    }
    defer windows.LocalFree(security_descriptor)
    handle := windows.CreateNamedPipeW(
        windows.LPCWSTR(raw_data(units[:name_length])),
        windows.PIPE_ACCESS_DUPLEX,
        WINDOWS_PIPE_NOWAIT | windows.PIPE_TYPE_BYTE | windows.PIPE_READMODE_BYTE |
            windows.PIPE_REJECT_REMOTE_CLIENTS,
        1,
        WINDOWS_ENDPOINT_BUF_SIZE,
        WINDOWS_ENDPOINT_BUF_SIZE,
        5000,
        &security_attributes)
    if handle == windows.INVALID_HANDLE_VALUE {
        return .Bind_Failed
    }
    server.listen_fd = cast(rawptr)handle
    server.active_fd = nil
    server.active = false
    return .None
}

// Accept or reject the next named-pipe client.
server_accept :: proc(server: ^Server, timeout_ms: int) -> (rawptr, Endpoint_Error) {
    if server == nil || server.listen_fd == nil {
        return nil, .Closed
    }
    if server.active {
        return nil, .Busy
    }
    if !windows.ConnectNamedPipe(cast(windows.HANDLE)server.listen_fd, nil) {
        error := windows.GetLastError()
        if error == WINDOWS_PIPE_LISTENING {
            time.sleep(time.Duration(timeout_ms) * time.Millisecond)
            return nil, .Timeout
        }
        if error != 535 {
            return nil, .Accept_Failed
        }
    }
    server.active = true
    server.active_fd = server.listen_fd
    return server.listen_fd, .None
}

// Release one active pipe client and reconnect the server instance.
server_release_active :: proc(server: ^Server) {
    if server == nil {
        return
    }
    if server.active_fd != nil {
        windows.DisconnectNamedPipe(
            cast(windows.HANDLE)server.active_fd)
    }
    server.active_fd = nil
    server.active = false
}

// Close the owned named-pipe server handle.
server_close :: proc(server: ^Server) {
    if server == nil {
        return
    }
    if server.active_fd != nil {
        windows.DisconnectNamedPipe(
            cast(windows.HANDLE)server.active_fd)
    }
    if server.listen_fd != nil {
        windows.CloseHandle(cast(windows.HANDLE)server.listen_fd)
    }
    server^ = {}
}

// Connect to an explicit named-pipe path.
client_connect :: proc(client: ^Client, path: string) -> Endpoint_Error {
    if client == nil || len(path) == 0 ||
        len(path) > MAX_ENDPOINT_PATH_BYTES {
        return .Invalid_Argument
    }
    client^ = {}
    units: [MAX_ENDPOINT_PATH_BYTES]u16
    count := windows_endpoint_copy_ascii(units[:], path)
    if count == 0 {
        return .Invalid_Argument
    }
    handle := windows.CreateFileW(
        windows.LPCWSTR(raw_data(units[:count])),
        0x80000000 | 0x40000000,
        0,
        nil,
        3,
        0,
        nil)
    if handle == windows.INVALID_HANDLE_VALUE {
        return .Connect_Failed
    }
    client.fd = cast(rawptr)handle
    copy(client.path[:], transmute([]u8)path)
    client.path_length = u16(len(path))
    return .None
}

// Close one named-pipe client handle.
client_close :: proc(client: ^Client) {
    if client == nil {
        return
    }
    if client.fd != nil {
        windows.CloseHandle(cast(windows.HANDLE)client.fd)
    }
    client^ = {}
}

// Send one complete bounded frame with a bounded handle deadline.
send_frame :: proc(handle: rawptr, dst: []u8) -> Endpoint_Error {
    if handle == nil || len(dst) == 0 {
        return .Invalid_Argument
    }
    sent: windows.DWORD
    total_sent := 0
    for total_sent < len(dst) {
        remaining := len(dst) - total_sent
        if remaining > 0xffff {
            remaining = 0xffff
        }
        ok := windows.WriteFile(
            cast(windows.HANDLE)handle,
            raw_data(dst[total_sent:]),
            windows.DWORD(remaining),
            &sent,
            nil)
        if !ok {
            error := windows.GetLastError()
            return error == 121 ? Endpoint_Error.Timeout : .Closed
        }
        if sent == 0 {
            return .Timeout
        }
        total_sent += int(sent)
    }
    return .None
}

// Check for readable pipe data or a closed peer without consuming bytes.
read_ready :: proc(handle: rawptr) -> bool {
    if handle == nil {
        return false
    }
    available: windows.DWORD
    return !windows.PeekNamedPipe(cast(windows.HANDLE)handle,
        nil, 0, nil, &available, nil) || available > 0
}

// Receive one complete bounded frame with a bounded handle deadline.
recv_frame :: proc(handle: rawptr, dst: []u8) -> (int, Endpoint_Error) {
    if handle == nil || len(dst) < protocol.WIRE_HEADER_BYTES {
        return 0, .Invalid_Argument
    }
    received := recv_exact_windows(handle, dst[:protocol.WIRE_HEADER_BYTES])
    if received != protocol.WIRE_HEADER_BYTES {
        return 0, received == 0 ? Endpoint_Error.Closed : .Timeout
    }
    header, valid := protocol.decode_header(dst[:protocol.WIRE_HEADER_BYTES])
    if !valid {
        return 0, .Invalid_Frame
    }
    payload_limit := protocol.MAX_WIRE_REPLY_BYTES
    if header.kind == .Request || header.kind == .Cancel_Request {
        payload_limit = protocol.MAX_WIRE_REQUEST_BYTES
    }
    if int(header.payload_bytes) > payload_limit ||
        len(dst) < protocol.WIRE_HEADER_BYTES + int(header.payload_bytes) {
        return 0, .Frame_Oversize
    }
    payload_received := 0
    if header.payload_bytes > 0 {
        payload_received = recv_exact_windows(handle,
            dst[protocol.WIRE_HEADER_BYTES:
                protocol.WIRE_HEADER_BYTES + int(header.payload_bytes)])
        if payload_received != int(header.payload_bytes) {
            return 0, payload_received == 0 ? Endpoint_Error.Closed : .Timeout
        }
    }
    return protocol.WIRE_HEADER_BYTES + payload_received, .None
}

// Receive a bounded segment from one named-pipe handle.
recv_exact_windows :: proc(handle: rawptr, dst: []u8) -> int {
    received: int
    deadline := endpoint_get_tick_count64() +
        u64(WINDOWS_ENDPOINT_TIMEOUT_MS)
    for received < len(dst) {
        if endpoint_get_tick_count64() >= deadline {
            return -1
        }
        available: windows.DWORD
        if !windows.PeekNamedPipe(
            cast(windows.HANDLE)handle, nil, 0, nil, &available, nil) {
            return 0
        }
        if available == 0 {
            time.sleep(5 * time.Millisecond)
            continue
        }
        remaining := min(len(dst) - received, int(available), 0xffff)
        count: windows.DWORD
        if !windows.ReadFile(cast(windows.HANDLE)handle,
            raw_data(dst[received:]), u32(remaining), &count, nil) || count == 0 {
            return 0
        }
        received += int(count)
    }
    return received
}

// Enumerate current-user Euclid named pipes.
discover_single :: proc(
    explicit_path: string = "") -> (Discovery_Result, Endpoint_Error) {
    result: Discovery_Result
    if len(explicit_path) > 0 {
        return windows_discover_explicit(result, explicit_path)
    }
    pattern: [MAX_ENDPOINT_PATH_BYTES]u16
    pattern_text := "\\\\.\\pipe\\euclid-debug-*"
    pattern_count := windows_endpoint_copy_ascii(pattern[:], pattern_text)
    if pattern_count == 0 {
        return result, .Invalid_Directory
    }
    find_data: windows.WIN32_FIND_DATAW
    find := windows.FindFirstFileW(
        windows.LPCWSTR(raw_data(pattern[:pattern_count])), &find_data)
    if find == windows.INVALID_HANDLE_VALUE {
        return result, .None
    }
    defer windows.FindClose(find)
    loop: for {
        windows_discover_entry(&result, &find_data)
        if !windows.FindNextFileW(find, &find_data) {
            break loop
        }
    }
    switch result.count {
    case 0:
        result.kind = .None_Found
    case 1:
        result.kind = .Single
    case:
        result.kind = .Multiple
    }
    return result, .None
}

// Return a discovery result for one explicitly requested pipe.
windows_discover_explicit :: proc(
    result: Discovery_Result,
    explicit_path: string) -> (Discovery_Result, Endpoint_Error) {
    if len(explicit_path) > MAX_ENDPOINT_PATH_BYTES {
        return result, .Invalid_Argument
    }
    mutable := result
    pid := windows_endpoint_parse_pid(transmute([]u8)explicit_path)
    for index in 0..<len(explicit_path) {
        mutable.paths[0][index] = explicit_path[index]
    }
    mutable.path_lengths[0] = u16(len(explicit_path))
    mutable.pids[0] = pid
    mutable.count = 1
    mutable.kind = .Single
    return mutable, .None
}

// Retain one matching named-pipe discovery entry.
windows_discover_entry :: proc(
    result: ^Discovery_Result, find_data: ^windows.WIN32_FIND_DATAW) {
    name_units := find_data.cFileName[:]
    name_count := 0
    for unit in name_units {
        if unit == 0 {
            break
        }
        name_count += 1
    }
    name: [MAX_ENDPOINT_PATH_BYTES]u8
    for index in 0..<name_count {
        name[index] = u8(find_data.cFileName[index])
    }
    text := string(name[:name_count])
    prefix := "euclid-debug-"
    if len(text) <= len(prefix) || text[:len(prefix)] != prefix {
        return
    }
    if !windows_endpoint_name_matches_current_user(name[:name_count]) {
        return
    }
    pid, valid := windows_endpoint_parse_pid_text(text[len(prefix):])
    if !valid || result.count >= u16(MAX_DISCOVERED_INSTANCES) {
        return
    }
    index := int(result.count)
    base_text := "\\\\.\\pipe\\"
    copy(result.paths[index][:], transmute([]u8)base_text)
    base_length := len(base_text)
    copy(result.paths[index][base_length:], name[:name_count])
    path_length := base_length + name_count
    result.path_lengths[index] = u16(path_length)
    result.pids[index] = pid
    result.count += 1
}

// Copy ASCII text into fixed UTF-16 storage.
windows_endpoint_copy_ascii :: proc(out: []u16, text: string) -> int {
    if len(text) + 1 > len(out) {
        return 0
    }
    for index in 0..<len(text) {
        out[index] = u16(text[index])
    }
    out[len(text)] = 0
    return len(text)
}

// Format the current-user SID and PID named-pipe path.
windows_endpoint_pipe_name :: proc(out: []u16, pid: u32) -> int {
    sid: [MAX_ENDPOINT_PATH_BYTES]u8
    sid_length := windows_endpoint_current_sid(sid[:])
    if sid_length == 0 {
        return 0
    }
    pid_digits: [16]u8
    pid_length := windows_endpoint_append_u32(pid_digits[:], pid)
    prefix := "\\\\.\\pipe\\euclid-debug-"
    name: [MAX_ENDPOINT_PATH_BYTES]u8
    offset := 0
    copy(name[offset:], transmute([]u8)prefix)
    offset += len(prefix)
    copy(name[offset:], sid[:sid_length])
    offset += sid_length
    name[offset] = '-'
    offset += 1
    copy(name[offset:], pid_digits[:pid_length])
    offset += pid_length
    if offset + 1 > len(out) {
        return 0
    }
    for index in 0..<offset {
        out[index] = u16(name[index])
    }
    out[offset] = 0
    return offset
}

// Convert an already formatted server byte path into UTF-16 pipe text.
windows_endpoint_pipe_name_from_path :: proc(
    out: []u16, path: []u8, path_length: int) -> int {
    if path_length + 1 > len(out) {
        return 0
    }
    for index in 0..<path_length {
        out[index] = u16(path[index])
    }
    out[path_length] = 0
    return path_length
}

// Return the current process token SID as ASCII text.
windows_endpoint_current_sid :: proc(out: []u8) -> int {
    token: windows.HANDLE
    if !windows.OpenProcessToken(
        windows.GetCurrentProcess(), windows.TOKEN_QUERY, &token) {
        return 0
    }
    defer windows.CloseHandle(token)
    storage: [256]u8
    user := cast(^windows.TOKEN_USER)raw_data(storage[:])
    return_length: windows.DWORD
    if !windows.GetTokenInformation(
        token, windows.TOKEN_INFORMATION_CLASS.TokenUser,
        user, windows.DWORD(len(storage)),
        &return_length) {
        return 0
    }
    sid := (^windows.SID)(user.User.Sid)
    sid_string: windows.LPCWSTR
    if !windows.ConvertSidToStringSidW(sid, &sid_string) {
        return 0
    }
    defer windows.LocalFree(rawptr(sid_string))
    sid_units := ([^]u16)(sid_string)
    index := 0
    for index < len(out) {
        unit := sid_units[index]
        if unit == 0 {
            break
        }
        if unit > 127 {
            return 0
        }
        out[index] = u8(unit)
        index += 1
    }
    return index
}

// Build a current-user-only DACL via an SDDL security descriptor.
windows_endpoint_current_user_sddl :: proc(
    descriptor: ^rawptr,
    attributes: ^windows.SECURITY_ATTRIBUTES) -> bool {
    sid: [MAX_ENDPOINT_PATH_BYTES]u8
    sid_length := windows_endpoint_current_sid(sid[:])
    if sid_length == 0 {
        return false
    }
    sddl: [MAX_ENDPOINT_PATH_BYTES + 32]u8
    prefix := "D:P(A;;GA;;;"
    suffix := ")"
    offset := 0
    copy(sddl[offset:], transmute([]u8)prefix)
    offset += len(prefix)
    copy(sddl[offset:], sid[:sid_length])
    offset += sid_length
    copy(sddl[offset:], transmute([]u8)suffix)
    offset += len(suffix)
    units: [MAX_ENDPOINT_PATH_BYTES + 32]u16
    for index in 0..<offset {
        units[index] = u16(sddl[index])
    }
    units[offset] = 0
    size: windows.DWORD
    converted := endpoint_convert_sddl(
        windows.LPCWSTR(raw_data(units[:offset + 1])), 1,
        descriptor, &size)
    if !converted || descriptor^ == nil {
        return false
    }
    attributes.lpSecurityDescriptor = descriptor^
    return true
}

// Match discovered pipe names against the current user SID.
windows_endpoint_name_matches_current_user :: proc(name: []u8) -> bool {
    sid: [MAX_ENDPOINT_PATH_BYTES]u8
    sid_length := windows_endpoint_current_sid(sid[:])
    if sid_length == 0 {
        return false
    }
    prefix := "euclid-debug-"
    if len(name) <= len(prefix) + sid_length + 1 {
        return false
    }
    if !mem_compare(name[:len(prefix)], transmute([]u8)prefix) {
        return false
    }
    start := len(prefix)
    return mem_compare(name[start:start + sid_length], sid[:sid_length])
}

// Parse PID from an explicit Euclid pipe path.
windows_endpoint_parse_pid :: proc(path: []u8) -> u32 {
    text := string(path)
    pid, valid := windows_endpoint_parse_pid_text(text)
    return valid ? pid : 0
}

// Parse PID from an Euclid pipe name's trailing PID segment.
windows_endpoint_parse_pid_text :: proc(text: string) -> (u32, bool) {
    last_hyphen := -1
    for index in 0..<len(text) {
        if text[index] == '-' {
            last_hyphen = index
        }
    }
    if last_hyphen < 0 || last_hyphen + 1 >= len(text) {
        return 0, false
    }
    value: u32
    for index in last_hyphen + 1..<len(text) {
        byte := text[index]
        if byte < '0' || byte > '9' {
            return 0, false
        }
        value = value * 10 + u32(byte - '0')
    }
    return value, value > 0
}

// Append an unsigned decimal integer to fixed storage.
windows_endpoint_append_u32 :: proc(out: []u8, value: u32) -> int {
    digits: [10]u8
    count := 0
    remaining := value
    if remaining == 0 {
        digits[0] = '0'
        count = 1
    } else {
        for remaining > 0 {
            digits[count] = u8('0' + remaining % 10)
            remaining /= 10
            count += 1
        }
    }
    for index in 0..<count {
        out[index] = digits[count - index - 1]
    }
    return count
}

// Compare fixed byte slices without allocating.
mem_compare :: proc(left: []u8, right: []u8) -> bool {
    if len(left) != len(right) {
        return false
    }
    for index in 0..<len(left) {
        if left[index] != right[index] {
            return false
        }
    }
    return true
}
