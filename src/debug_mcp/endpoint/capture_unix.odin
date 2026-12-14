#+build linux, darwin
package debugmcpendpoint

import "core:c"
import "core:sys/posix"
import protocol "../protocol"

// Derive the only permitted capture name for a connected Unix endpoint and request.
capture_path :: proc(out: []u8, socket: []u8, request_id: u64) -> int {
    socket_suffix := ".sock"
    if len(socket) <= len(socket_suffix) ||
        string(socket[len(socket) - len(socket_suffix):]) != socket_suffix {
        return 0
    }
    stem := socket[:len(socket) - len(socket_suffix)]
    directory_end := len(stem) - 1
    for directory_end > 0 && stem[directory_end] != '/' {
        directory_end -= 1
    }
    if directory_end == 0 || !verify_directory(posix.geteuid(), stem[:directory_end]) {
        return 0
    }
    digits: [20]u8
    capture_request_digits(&digits, request_id)
    suffix := ".png"
    total := len(stem) + len(digits) + len(suffix) + 1
    if total >= len(out) {
        return 0
    }
    copy(out, stem)
    out[len(stem)] = '-'
    copy(out[len(stem) + 1:], digits[:])
    copy(out[total - len(suffix):], transmute([]u8)suffix)
    out[total] = 0
    return total
}

// Reserve a new user-private file before the pathname-based framebuffer exporter runs.
capture_reserve :: proc(path: cstring) -> bool {
    fd := posix.open(path, {.WRONLY, .CREAT, .EXCL, .NOFOLLOW, .CLOEXEC},
        {.IRUSR, .IWUSR})
    if fd < 0 {
        return false
    }
    posix.close(fd)
    return true
}

// Remove a capture pathname that was reserved by this server.
capture_discard :: proc(path: cstring) {
    _ = posix.unlink(path)
}

// Open only a regular, single-link file that is private to the current user.
capture_open :: proc(path: cstring, size: ^posix.off_t) -> (posix.FD, Endpoint_Error) {
    fd := posix.open(path, {.NOFOLLOW, .NONBLOCK, .CLOEXEC})
    if fd < 0 {
        return fd, .Closed
    }
    info: posix.stat_t
    if posix.fstat(fd, &info) != .OK || !posix.S_ISREG(info.st_mode) ||
        info.st_uid != posix.geteuid() || info.st_nlink != 1 ||
        info.st_mode & (posix.S_IRWXG | posix.S_IRWXO) != {} {
        posix.close(fd)
        return -1, .Permission_Denied
    }
    size^ = info.st_size
    return fd, .None
}

// Check the completed export before exposing the file to the adapter.
capture_size :: proc(path: cstring) -> u32 {
    size: posix.off_t
    fd, err := capture_open(path, &size)
    if err != .None {
        return 0
    }
    posix.close(fd)
    if size < 8 || size > protocol.MAX_CAPTURE_PNG_BYTES {
        return 0
    }
    return u32(size)
}

// Unlink an owned file before reading it through the validated handle.
capture_read_owned :: proc(path: cstring, output: []u8) -> (int, Endpoint_Error) {
    file_size: posix.off_t
    fd, err := capture_open(path, &file_size)
    if err != .None {
        return 0, err
    }
    defer posix.close(fd)
    if posix.unlink(path) != .OK {
        return 0, .Permission_Denied
    }
    if file_size < 0 || file_size > posix.off_t(len(output)) {
        return 0, .Frame_Oversize
    }
    size := int(file_size)
    count := 0
    for count < size {
        read := posix.read(fd, raw_data(output[count:size]), c.size_t(size - count))
        if read < 0 && posix.errno() == .EINTR {
            continue
        }
        if read <= 0 {
            return 0, .Closed
        }
        count += int(read)
    }
    return count, .None
}
