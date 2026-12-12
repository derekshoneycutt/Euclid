#+test
#+build linux, darwin
package debugmcpendpoint

import protocol "../protocol"

import "core:testing"
import "core:os"
import "core:fmt"
import "core:c"
import "core:sys/posix"
import "core:time"

Endpoint_Test_Lock :: struct {
    owned: bool,
}

// Acquire a process-local directory lock for tests sharing one PID endpoint path.
endpoint_test_lock_acquire :: proc(lock: ^Endpoint_Test_Lock) -> bool {
    if lock == nil {
        return false
    }
    lock.owned = false
    lock_path := "/tmp/euclid-endpoint-test.lock"
    path_bytes := transmute([]u8)lock_path
    storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    path := fixed_cstring(path_bytes, storage[:])
    for _ in 0..<100 {
        if posix.mkdir(path, posix.S_IRWXU) == .OK {
            lock.owned = true
            return true
        }
        time.sleep(time.Millisecond * 10)
    }
    return false
}

// Release a test directory lock after the fixture has closed.
endpoint_test_lock_release :: proc(lock: ^Endpoint_Test_Lock) {
    if lock == nil || !lock.owned {
        return
    }
    lock_path := "/tmp/euclid-endpoint-test.lock"
    path_bytes := transmute([]u8)lock_path
    storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    path := fixed_cstring(path_bytes, storage[:])
    posix.rmdir(path)
    lock.owned = false
}

// Verify a Unix server binds privately and two same-host frames round-trip.
@(test)
unix_endpoint_bind_connect_and_round_trip :: proc(t: ^testing.T) {
    lock: Endpoint_Test_Lock
    testing.expect(t, endpoint_test_lock_acquire(&lock))
    defer endpoint_test_lock_release(&lock)
    server: Server
    testing.expect_value(t, server_start(&server), Endpoint_Error.None)
    defer server_close(&server)

    client: Client
    path := string(server.path[:int(server.path_length)])
    testing.expect_value(t, client_connect(&client, path), Endpoint_Error.None)
    defer client_close(&client)

    accepted_fd, accept_error := server_accept(&server, 1000)
    testing.expect_value(t, accept_error, Endpoint_Error.None)
    testing.expect(t, accepted_fd != nil)

    request: [protocol.WIRE_HEADER_BYTES + protocol.MAX_WIRE_REQUEST_BYTES]u8
    request_value: protocol.Local_Request = {
        request_id = 42,
        kind = .Get_State,
    }
    sent, send_ok := protocol.encode_request(request[:], request_value)
    testing.expect(t, send_ok)
    testing.expect_value(t, send_frame(client.fd, request[:sent]), Endpoint_Error.None)

    received, receive_error := recv_frame(accepted_fd, request[:])
    testing.expect_value(t, receive_error, Endpoint_Error.None)
    testing.expect(t, received >= protocol.WIRE_HEADER_BYTES)
    decoded, valid := protocol.decode_request(request[:received])
    testing.expect(t, valid)
    testing.expect_value(t, decoded.request_id, u64(42))

    server_release_active(&server)
}

// Verify a second same-host client receives a header-only busy rejection.
@(test)
unix_endpoint_rejects_second_active_client :: proc(t: ^testing.T) {
    lock: Endpoint_Test_Lock
    testing.expect(t, endpoint_test_lock_acquire(&lock))
    defer endpoint_test_lock_release(&lock)
    server: Server
    testing.expect_value(t, server_start(&server), Endpoint_Error.None)
    defer server_close(&server)

    first: Client
    path := string(server.path[:int(server.path_length)])
    testing.expect_value(t, client_connect(&first, path), Endpoint_Error.None)
    defer client_close(&first)
    _, accept_error := server_accept(&server, 1000)
    testing.expect_value(t, accept_error, Endpoint_Error.None)

    second: Client
    testing.expect_value(t, client_connect(&second, path), Endpoint_Error.None)
    defer client_close(&second)
    _, accept_error = server_accept(&server, 1000)
    testing.expect(t, accept_error == .Busy)

    busy: [protocol.WIRE_HEADER_BYTES]u8
    _, receive_error := recv_frame(second.fd, busy[:])
    testing.expect_value(t, receive_error, Endpoint_Error.None)
    header, valid := protocol.decode_header(busy[:])
    testing.expect(t, valid)
    testing.expect_value(t, header.kind, protocol.Frame_Kind.Endpoint_Busy)
    testing.expect_value(t, header.payload_bytes, u32(0))
}

// Format a per-process private discovery directory so live instances never interfere.
endpoint_test_directory :: proc(out: []u8) -> int {
    return len(fmt.bprintf(out, "/tmp/euclid-endpoint-test-%d", posix.getpid()))
}

// Remove one private discovery directory after its sockets have been closed.
endpoint_test_remove_directory :: proc(directory: []u8) {
    storage: [MAX_ENDPOINT_PATH_BYTES + 1]c.char
    posix.rmdir(fixed_cstring(directory, storage[:]))
}

// Verify discovery reports no live servers after the only server closes.
@(test)
unix_endpoint_discovery_empty :: proc(t: ^testing.T) {
    lock: Endpoint_Test_Lock
    testing.expect(t, endpoint_test_lock_acquire(&lock))
    defer endpoint_test_lock_release(&lock)
    directory: [MAX_ENDPOINT_PATH_BYTES]u8
    directory_length := endpoint_test_directory(directory[:])
    defer endpoint_test_remove_directory(directory[:directory_length])
    server: Server
    testing.expect_value(t,
        server_start_in(&server, directory[:directory_length]), Endpoint_Error.None)
    server_close(&server)

    result, error := discover_in(directory[:directory_length])
    testing.expect_value(t, error, Endpoint_Error.None)
    testing.expect_value(t, result.kind, Discovery_Kind.None_Found)
}

// Verify discovery reports one server and multiple live endpoint files.
@(test)
unix_endpoint_discovery_counts :: proc(t: ^testing.T) {
    lock: Endpoint_Test_Lock
    testing.expect(t, endpoint_test_lock_acquire(&lock))
    defer endpoint_test_lock_release(&lock)
    directory: [MAX_ENDPOINT_PATH_BYTES]u8
    directory_length := endpoint_test_directory(directory[:])
    defer endpoint_test_remove_directory(directory[:directory_length])
    server: Server
    testing.expect_value(t,
        server_start_in(&server, directory[:directory_length]), Endpoint_Error.None)
    defer server_close(&server)

    result, error := discover_in(directory[:directory_length])
    testing.expect_value(t, error, Endpoint_Error.None)
    testing.expect_value(t, result.kind, Discovery_Kind.Single)

    other: Server
    other.pid = u32(posix.getppid())
    other.path_length = u16(format_server_path(
        other.path[:], directory[:directory_length], other.pid))
    other.owned = true
    testing.expect_value(t, server_bind(&other), Endpoint_Error.None)
    defer server_close(&other)

    stale_path := fmt.tprintf("%s/euclid-4294967295.sock",
        string(directory[:directory_length]))
    testing.expect(t, os.write_entire_file(stale_path, []u8{'x'}) == nil)
    defer os.remove(stale_path)

    multiple, multiple_error := discover_in(directory[:directory_length])
    testing.expect_value(t, multiple_error, Endpoint_Error.None)
    testing.expect_value(t, multiple.kind, Discovery_Kind.Multiple)
    testing.expect_value(t, multiple.count, u16(2))
    testing.expect(t, os.exists(stale_path))
}
