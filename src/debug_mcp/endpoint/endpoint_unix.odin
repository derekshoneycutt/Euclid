#+build linux, darwin
package debugmcpendpoint

import protocol "../protocol"

import "core:c"
import "core:os"
import "core:sys/posix"

SERVER_LISTEN_TIMEOUT_MS :: 100
SOCKET_TIMEOUT_MS :: 5000

foreign import unix_endpoint_libc "system:c"

foreign unix_endpoint_libc {
    when ODIN_OS == .Linux {
        @(link_name="getsockopt")
        unix_endpoint_getsockopt :: proc(
            socket: posix.FD,
            level: c.int,
            option_name: c.int,
            option_value: rawptr,
            option_len: ^posix.socklen_t) -> posix.result ---
    } else {
        @(link_name="getpeereid")
        unix_endpoint_getpeereid :: proc(
            socket: posix.FD,
            effective_uid: ^posix.uid_t,
            effective_gid: ^posix.gid_t) -> c.int ---
    }
}

Peer_Credentials :: struct {
    pid: c.int,
    uid: c.int,
    gid: c.int,
}

// Resolve the private endpoint directory and start the server there.
server_start :: proc(server: ^Server) -> Endpoint_Error {
    directory: [MAX_ENDPOINT_PATH_BYTES]u8
    directory_length := endpoint_directory(directory[:])
    return server_start_in(server, directory[:directory_length])
}

// Reset server storage and bind this process's endpoint in one private directory.
server_start_in :: proc(server: ^Server, directory: []u8) -> Endpoint_Error {
    if server == nil {
        return .Invalid_Argument
    }
    server^ = {
        listen_fd = nil,
        active_fd = nil,
    }
    prepare_error := server_prepare_directory(directory)
    if prepare_error != .None {
        return prepare_error
    }
    pid := u32(posix.getpid())
    server.pid = pid
    path_length := format_server_path(server.path[:], directory, pid)
    if path_length == 0 {
        return .Invalid_Directory
    }
    server.path_length = u16(path_length)
    server.owned = true
    return server_bind(server)
}

// Create and verify private runtime directory ownership and permissions.
server_prepare_directory :: proc(directory: []u8) -> Endpoint_Error {
    if len(directory) == 0 {
        return .Invalid_Directory
    }
    directory_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    directory_string := fixed_cstring(directory, directory_storage[:])
    if posix.mkdir(directory_string, posix.S_IRWXU) != .OK &&
        posix.errno() != .EEXIST {
        return .Permission_Denied
    }
    info: posix.stat_t
    if posix.lstat(directory_string, &info) != .OK || !posix.S_ISDIR(info.st_mode) {
        return .Invalid_Directory
    }
    if u64(info.st_uid) != u64(posix.geteuid()) {
        return .Permission_Denied
    }
    if info.st_mode & posix.S_IRWXU != posix.S_IRWXU ||
        info.st_mode & (posix.S_IRWXG | posix.S_IRWXO) != {} {
        return .Permission_Denied
    }
    return .None
}

// Bind and listen on one private Unix stream socket.
server_bind :: proc(server: ^Server) -> Endpoint_Error {
    path_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    path_c := fixed_cstring(server.path[:int(server.path_length)], path_storage[:])
    _ = posix.unlink(path_c)
    fd := posix.socket(.UNIX, .STREAM)
    if fd == posix.FD(-1) {
        return .Bind_Failed
    }
    address: posix.sockaddr_un
    address.sun_family = .UNIX
    for index in 0..<int(server.path_length) {
        address.sun_path[index] = c.char(server.path[index])
    }
    address.sun_path[server.path_length] = 0
    address_len := posix.socklen_t(size_of(posix.sockaddr_un))
    if posix.bind(fd, (^posix.sockaddr)(&address), address_len) != .OK ||
        posix.listen(fd, 2) != .OK {
        posix.close(fd)
        return .Bind_Failed
    }
    socket_mode: posix.mode_t = {.IRUSR, .IWUSR}
    if posix.chmod(path_c, socket_mode) != .OK {
        posix.close(fd)
        posix.unlink(path_c)
        return .Permission_Denied
    }
    server.listen_fd = transmute(rawptr)int(fd)
    return .None
}

// Accept at most one same-UID peer; reject extra clients with Endpoint_Busy.
server_accept :: proc(server: ^Server, timeout_ms: int) -> (rawptr, Endpoint_Error) {
    if server == nil || server.listen_fd == nil {
        return nil, .Closed
    }
    descriptor: posix.pollfd = {
        fd = posix.FD(transmute(int)server.listen_fd),
        events = {.IN},
    }
    poll_result := posix.poll(&descriptor, 1, c.int(timeout_ms))
    if poll_result <= 0 {
        return nil, poll_result == 0 ? Endpoint_Error.Timeout : .Accept_Failed
    }
    address: posix.sockaddr
    address_length: posix.socklen_t
    client_fd := posix.accept(
        posix.FD(transmute(int)server.listen_fd), &address, &address_length)
    if client_fd == posix.FD(-1) {
        return nil, .Accept_Failed
    }
    if !peer_uid_matches(client_fd) {
        posix.close(client_fd)
        return nil, .Peer_Rejected
    }
    if server.active {
        header: protocol.Wire_Header = {
            magic = {'E', 'M', 'C', 'P'},
            version = 1,
            kind = .Endpoint_Busy,
            flags = 0,
            payload_bytes = 0,
            request_id = 0,
        }
        frame: [protocol.WIRE_HEADER_BYTES]u8
        written, ok := protocol.encode_header(frame[:], header)
        if ok {
            _ = posix.send(client_fd, raw_data(frame[:written]), c.size_t(written), {})
        }
        posix.close(client_fd)
        return nil, .Busy
    }
    server.active = true
    server.active_fd = transmute(rawptr)int(client_fd)
    return transmute(rawptr)int(client_fd), .None
}

// Close the active peer and owned listening socket.
server_close :: proc(server: ^Server) {
    if server == nil {
        return
    }
    if server.active_fd != nil {
        posix.close(posix.FD(transmute(int)server.active_fd))
    }
    if server.listen_fd != nil {
        posix.close(posix.FD(transmute(int)server.listen_fd))
    }
    if server.owned && server.path_length > 0 {
        path_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
        path_c := fixed_cstring(server.path[:int(server.path_length)], path_storage[:])
        posix.unlink(path_c)
    }
    server^ = {
        listen_fd = nil,
        active_fd = nil,
    }
}

// Connect one client to an explicit Unix socket path.
client_connect :: proc(client: ^Client, path: string) -> Endpoint_Error {
    if client == nil || len(path) == 0 ||
        len(path) > MAX_ENDPOINT_PATH_BYTES {
        return .Invalid_Argument
    }
    client^ = {
        fd = nil,
    }
    copy(client.path[:], transmute([]u8)path)
    client.path_length = u16(len(path))
    fd := posix.socket(.UNIX, .STREAM)
    if fd == posix.FD(-1) {
        return .Connect_Failed
    }
    address: posix.sockaddr_un
    address.sun_family = .UNIX
    for index in 0..<len(path) {
        address.sun_path[index] = c.char(path[index])
    }
    address.sun_path[len(path)] = 0
    address_len := posix.socklen_t(size_of(posix.sockaddr_un))
    if posix.connect(fd, (^posix.sockaddr)(&address), address_len) != .OK {
        posix.close(fd)
        return .Connect_Failed
    }
    client.fd = transmute(rawptr)int(fd)
    return .None
}

// Close one client socket.
client_close :: proc(client: ^Client) {
    if client == nil {
        return
    }
    if client.fd != nil {
        posix.close(posix.FD(transmute(int)client.fd))
    }
    client^ = {
        fd = nil,
    }
}

// Send one complete bounded wire frame with a fixed deadline.
send_frame :: proc(fd: rawptr, dst: []u8) -> Endpoint_Error {
    if fd == nil || len(dst) == 0 {
        return .Invalid_Argument
    }
    sent := 0
    elapsed := 0
    for sent < len(dst) {
        if elapsed >= SOCKET_TIMEOUT_MS {
            return .Timeout
        }
        descriptor: posix.pollfd = {
            fd = posix.FD(transmute(int)fd),
            events = {.OUT},
        }
        poll_result := posix.poll(&descriptor, 1, 100)
        if poll_result <= 0 {
            elapsed += poll_result == 0 ? 100 : SOCKET_TIMEOUT_MS
            continue
        }
        count := posix.send(posix.FD(transmute(int)fd), raw_data(dst[sent:]),
            c.size_t(int(len(dst)) - sent), {.NOSIGNAL})
        if count <= 0 {
            return posix.errno() == .EINTR ? .Timeout : .Closed
        }
        sent += int(count)
    }
    return .None
}

// Check for readable data or EOF without consuming the stream.
read_ready :: proc(fd: rawptr) -> bool {
    if fd == nil {
        return false
    }
    descriptor: posix.pollfd = {
        fd = posix.FD(transmute(int)fd),
        events = {.IN},
    }
    return posix.poll(&descriptor, 1, 0) > 0
}

// Receive one complete bounded wire frame with a fixed deadline.
recv_frame :: proc(fd: rawptr, dst: []u8) -> (int, Endpoint_Error) {
    if fd == nil || len(dst) < protocol.WIRE_HEADER_BYTES {
        return 0, .Invalid_Argument
    }
    header_count := recv_exact(fd, dst[:protocol.WIRE_HEADER_BYTES], 5000)
    if header_count != protocol.WIRE_HEADER_BYTES {
        return 0, header_count == 0 ? Endpoint_Error.Closed : .Timeout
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
    payload_count := 0
    if header.payload_bytes > 0 {
        payload_count = recv_exact(fd,
            dst[protocol.WIRE_HEADER_BYTES:
                protocol.WIRE_HEADER_BYTES + int(header.payload_bytes)], 5000)
        if payload_count != int(header.payload_bytes) {
            return 0, payload_count == 0 ? Endpoint_Error.Closed : .Timeout
        }
    }
    return protocol.WIRE_HEADER_BYTES + payload_count, .None
}

// Receive exactly a bounded segment or report timeout/close.
recv_exact :: proc(fd: rawptr, dst: []u8, timeout_ms: int) -> int {
    received := 0
    elapsed := 0
    for received < len(dst) {
        if elapsed >= timeout_ms {
            return -1
        }
        descriptor: posix.pollfd = {
            fd = posix.FD(transmute(int)fd),
            events = {.IN},
        }
        poll_result := posix.poll(&descriptor, 1, 100)
        if poll_result <= 0 {
            elapsed += poll_result == 0 ? 100 : timeout_ms
            continue
        }
        count := posix.recv(posix.FD(transmute(int)fd), raw_data(dst[received:]),
            c.size_t(int(len(dst)) - received), {})
        if count <= 0 {
            return 0
        }
        received += int(count)
    }
    return received
}

// Convert a fixed byte path into a stack NUL-terminated libc string.
fixed_cstring :: proc(
    path: []u8,
    storage: []c.char) -> cstring {
    if len(storage) < len(path) + 1 {
        return nil
    }
    for index in 0..<len(path) {
        storage[index] = c.char(path[index])
    }
    storage[len(path)] = 0
    return cast(cstring)raw_data(storage[:])
}

// Resolve a private directory with fixed environment buffers.
endpoint_directory :: proc(out: []u8) -> int {
    uid := posix.geteuid()
    env_buffer: [MAX_ENDPOINT_PATH_BYTES]u8
    xdg_source, env_result := os.lookup_env(env_buffer[:], "XDG_RUNTIME_DIR")
    if env_result == nil &&
        len(xdg_source) > 0 &&
        len(xdg_source) + len("/euclid-debug") <= len(out) {
        for index in 0..<len(xdg_source) {
            out[index] = xdg_source[index]
        }
        offset := len(xdg_source)
        suffix := "/euclid-debug"
        copy(out[offset:], transmute([]u8)suffix)
        if verify_directory(uid, out[:offset + len(suffix)]) {
            return offset + len(suffix)
        }
    }
    tmp_buffer: [MAX_ENDPOINT_PATH_BYTES]u8
    tmp_source, tmp_result := os.lookup_env(tmp_buffer[:], "TMPDIR")
    root := "/tmp"
    if tmp_result == nil && len(tmp_source) > 0 {
        root = tmp_source
    }
    uid_digits: [16]u8
    uid_count := append_u32_decimal(uid_digits[:], u32(uid))
    prefix_length := len(root)
    suffix_length := len("/euclid-debug-") + uid_count
    if prefix_length + suffix_length > len(out) {
        return 0
    }
    copy(out[:prefix_length], transmute([]u8)root)
    suffix := "/euclid-debug-"
    copy(out[prefix_length:], transmute([]u8)suffix)
    offset := prefix_length + len(suffix)
    copy(out[offset:], uid_digits[:uid_count])
    return offset + uid_count
}

// Verify directory ownership and permitted private mode.
verify_directory :: proc(uid: posix.uid_t, path: []u8) -> bool {
    path_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    path_c := fixed_cstring(path, path_storage[:])
    info: posix.stat_t
    if posix.lstat(path_c, &info) != .OK || !posix.S_ISDIR(info.st_mode) {
        return false
    }
    if u64(info.st_uid) != u64(uid) {
        return false
    }
    if info.st_mode & posix.S_IRWXU != posix.S_IRWXU {
        return false
    }
    return info.st_mode & (posix.S_IRWXG | posix.S_IRWXO) == {}
}

// Format euclid-<pid>.sock below one resolved directory.
format_server_path :: proc(out: []u8, directory: []u8, pid: u32) -> int {
    pid_digits: [16]u8
    pid_count := append_u32_decimal(pid_digits[:], pid)
    prefix := "/euclid-"
    suffix := ".sock"
    total := len(directory) + len(prefix) + pid_count + len(suffix)
    if total >= len(out) {
        return 0
    }
    copy(out[:len(directory)], directory)
    offset := len(directory)
    copy(out[offset:], transmute([]u8)prefix)
    offset += len(prefix)
    copy(out[offset:], pid_digits[:pid_count])
    offset += pid_count
    copy(out[offset:], transmute([]u8)suffix)
    return offset + len(suffix)
}

// Append an unsigned decimal integer to a fixed buffer.
append_u32_decimal :: proc(out: []u8, value: u32) -> int {
    if len(out) < 10 {
        return 0
    }
    digits: [10]u8
    count := 0
    if value == 0 {
        digits[0] = '0'
        count = 1
    } else {
        remaining := value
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

// Verify the connecting peer belongs to the effective user.
peer_uid_matches :: proc(fd: posix.FD) -> bool {
    when ODIN_OS == .Linux {
        credentials: Peer_Credentials
        length := posix.socklen_t(size_of(Peer_Credentials))
        result := unix_endpoint_getsockopt(fd, 1, 17,
            &credentials, &length)
        return result == .OK && u64(credentials.uid) == u64(posix.geteuid())
    } else {
        uid: posix.uid_t
        gid: posix.gid_t
        return unix_endpoint_getpeereid(fd, &uid, &gid) == 0 &&
            u64(uid) == u64(posix.geteuid())
    }
}

// Mark a current peer disconnected so the server can accept another client.
server_release_active :: proc(server: ^Server) {
    if server == nil {
        return
    }
    if server.active_fd != nil {
        posix.close(posix.FD(transmute(int)server.active_fd))
        server.active_fd = nil
    }
    server.active = false
}

// Discover live Euclid Unix endpoints owned by this process user.
discover_single :: proc(
    explicit_path: string = "") -> (Discovery_Result, Endpoint_Error) {
    result: Discovery_Result
    if len(explicit_path) > 0 {
        return discover_explicit(result, explicit_path)
    }
    directory: [MAX_ENDPOINT_PATH_BYTES]u8
    length := endpoint_directory(directory[:])
    if length == 0 {
        return result, .Invalid_Directory
    }
    return discover_in(directory[:length])
}

// Discover live endpoints owned by this process user in one private directory.
discover_in :: proc(directory: []u8) -> (Discovery_Result, Endpoint_Error) {
    result: Discovery_Result
    directory_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    directory_c := fixed_cstring(directory, directory_storage[:])
    dir := posix.opendir(directory_c)
    if dir == nil {
        return result, .None if posix.errno() == .ENOENT else .Invalid_Directory
    }
    defer posix.closedir(dir)
    if !verify_directory(posix.geteuid(), directory) {
        return result, .Permission_Denied
    }
    for entry := posix.readdir(dir); entry != nil; entry = posix.readdir(dir) {
        discover_directory_entry(&result, directory, entry)
    }
    discover_finish_kind(&result)
    return result, .None
}

// Return a discovery result for one explicitly requested path.
discover_explicit :: proc(
    result: Discovery_Result,
    explicit_path: string) -> (Discovery_Result, Endpoint_Error) {
    if len(explicit_path) > MAX_ENDPOINT_PATH_BYTES {
        return result, .Invalid_Argument
    }
    mutable := result
    pid := parse_endpoint_pid(transmute([]u8)explicit_path)
    mutable.count = 1
    mutable.pids[0] = pid
    for index in 0..<len(explicit_path) {
        mutable.paths[0][index] = explicit_path[index]
    }
    mutable.path_lengths[0] = u16(len(explicit_path))
    mutable.kind = .Single
    return mutable, .None
}

// Retain or prune one directory entry from discovery.
discover_directory_entry :: proc(
    result: ^Discovery_Result, directory: []u8, entry: ^posix.dirent) {
    name := cstring(raw_data(entry.d_name[:]))
    text := string(name)
    pid, valid := discover_entry_pid(text)
    if !valid || !discovery_is_owned_socket(directory, text) {
        return
    }
    kill_result := posix.kill(posix.pid_t(pid), posix.Signal.NONE)
    if kill_result != .OK && posix.errno() != .EPERM {
        discover_prune_stale(directory, text)
        return
    }
    discover_retain_entry(result, directory, text, pid)
}

// Restrict discovery and stale-file cleanup to same-user socket entries.
discovery_is_owned_socket :: proc(directory: []u8, name: string) -> bool {
    path: [MAX_ENDPOINT_PATH_BYTES]u8
    length := len(directory) + len(name) + 1
    if length >= len(path) {
        return false
    }
    copy(path[:], directory)
    path[len(directory)] = '/'
    copy(path[len(directory) + 1:], transmute([]u8)name)
    storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    info: posix.stat_t
    return posix.lstat(fixed_cstring(path[:length], storage[:]), &info) == .OK &&
        posix.S_ISSOCK(info.st_mode) && info.st_uid == posix.geteuid()
}

// Parse a live Euclid socket filename into a PID.
discover_entry_pid :: proc(text: string) -> (u32, bool) {
    if len(text) < len("euclid-") + len(".sock") ||
        text[:len("euclid-")] != "euclid-" ||
        text[len(text) - len(".sock"):] != ".sock" {
        return 0, false
    }
    return parse_decimal_u32(text[len("euclid-"):len(text) - len(".sock")])
}

// Remove one stale Euclid socket path.
discover_prune_stale :: proc(directory: []u8, text: string) {
    stale: [MAX_ENDPOINT_PATH_BYTES]u8
    copy(stale[:len(directory)], directory)
    stale[len(directory)] = '/'
    copy(stale[len(directory) + 1:], transmute([]u8)text)
    stale_storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    stale_c := fixed_cstring(stale[:len(directory) + 1 + len(text)], stale_storage[:])
    posix.unlink(stale_c)
}

// Retain one live endpoint while capacity and path bounds permit.
discover_retain_entry :: proc(
    result: ^Discovery_Result, directory: []u8, text: string, pid: u32) {
    if result.count >= u16(MAX_DISCOVERED_INSTANCES) ||
        len(directory) + 1 + len(text) >= MAX_ENDPOINT_PATH_BYTES {
        return
    }
    index := int(result.count)
    copy(result.paths[index][:len(directory)], directory)
    result.paths[index][len(directory)] = '/'
    copy(result.paths[index][len(directory) + 1:], transmute([]u8)text)
    path_length := len(directory) + 1 + len(text)
    result.path_lengths[index] = u16(path_length)
    result.pids[index] = pid
    result.count += 1
}

// Set the discovery cardinality classification after enumeration.
discover_finish_kind :: proc(result: ^Discovery_Result) {
    switch result.count {
    case 0:
        result.kind = .None_Found
    case 1:
        result.kind = .Single
    case:
        result.kind = .Multiple
    }
}

// Parse a PID from euclid-<pid>.sock within one explicit path.
parse_endpoint_pid :: proc(path: []u8) -> u32 {
    text := string(path)
    marker := "euclid-"
    suffix := ".sock"
    marker_index := 0
    found := false
    for index in 0..<len(text) {
        if index + len(marker) <= len(text) &&
            text[index:index + len(marker)] == marker {
            marker_index = index + len(marker)
            found = true
            break
        }
    }
    if !found || len(text) < marker_index + len(suffix) ||
        text[len(text) - len(suffix):] != suffix {
        return 0
    }
    pid_text := text[marker_index:len(text) - len(suffix)]
    pid, valid := parse_decimal_u32(pid_text)
    return valid ? pid : 0
}

// Parse a decimal positive PID from fixed text.
parse_decimal_u32 :: proc(text: string) -> (u32, bool) {
    if len(text) == 0 {
        return 0, false
    }
    value: u32
    for byte in text {
        if byte < '0' || byte > '9' {
            return 0, false
        }
        digit := u32(byte - '0')
        if value > (u32(0xffffffff) - digit) / 10 {
            return 0, false
        }
        value = value * 10 + digit
    }
    return value, value > 0
}
