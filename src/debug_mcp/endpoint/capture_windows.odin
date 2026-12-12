#+build windows
package debugmcpendpoint

import "core:os"
import windows "core:sys/windows"
import protocol "../protocol"

foreign import capture_advapi32 "system:Advapi32.lib"

foreign capture_advapi32 {
    @(link_name="GetSecurityInfo")
    capture_get_security_info :: proc(handle: windows.HANDLE, object_type, flags: u32,
        owner, group, dacl, sacl, descriptor: ^rawptr) -> u32 ---
}

// Derive the capture path inside the current user's local application directory.
capture_path :: proc(out: []u8, pipe: []u8, request_id: u64) -> int {
    prefix := "\\\\.\\pipe\\"
    if len(pipe) <= len(prefix) || string(pipe[:len(prefix)]) != prefix {
        return 0
    }
    name := pipe[len(prefix):]
    for byte in name {
        if !(byte >= 'a' && byte <= 'z' || byte >= '0' && byte <= '9' ||
            byte == '-' || byte == 'S') {
            return 0
        }
    }
    home: [512]u8
    directory, err := os.lookup_env(home[:], "LOCALAPPDATA")
    suffix := ".png"
    digits: [20]u8
    if err != nil || len(directory) == 0 ||
        len(directory) + len(name) + len(digits) + len(suffix) + 2 >= len(out) {
        return 0
    }
    capture_request_digits(&digits, request_id)
    used := copy(out, transmute([]u8)directory)
    out[used] = '\\'
    used += 1 + copy(out[used + 1:], name)
    out[used] = '-'
    used += 1 + copy(out[used + 1:], digits[:])
    used += copy(out[used:], transmute([]u8)suffix)
    out[used] = 0
    return used
}

// Reserve a new file with a protected current-user-only DACL.
capture_reserve :: proc(path: cstring) -> bool {
    units: [512]u16
    wide := windows.utf8_to_utf16(units[:], string(path))
    attributes: windows.SECURITY_ATTRIBUTES
    attributes.nLength = size_of(windows.SECURITY_ATTRIBUTES)
    descriptor: rawptr
    if len(wide) == 0 ||
        !windows_endpoint_current_user_sddl(&descriptor, &attributes) {
        return false
    }
    defer windows.LocalFree(descriptor)
    file := windows.CreateFileW(cast(windows.LPCWSTR)raw_data(wide),
        windows.GENERIC_WRITE, 0, &attributes, 1, windows.FILE_ATTRIBUTE_NORMAL, nil)
    if file == windows.INVALID_HANDLE_VALUE {
        return false
    }
    windows.CloseHandle(file)
    return true
}

// Remove a private path reserved by this server.
capture_discard :: proc(path: cstring) {
    units: [512]u16
    wide := windows.utf8_to_utf16(units[:], string(path))
    if len(wide) != 0 {
        _ = windows.DeleteFileW(cast(windows.LPCWSTR)raw_data(wide))
    }
}

// Verify the file owner against the SID of the current process.
capture_owner_matches :: proc(file: windows.HANDLE) -> bool {
    owner, descriptor: rawptr
    if capture_get_security_info(file, 1, 1, &owner, nil, nil, nil, &descriptor) != 0 {
        return false
    }
    defer windows.LocalFree(descriptor)
    sid: windows.LPCWSTR
    if !windows.ConvertSidToStringSidW(cast(^windows.SID)owner, &sid) {
        return false
    }
    defer windows.LocalFree(cast(rawptr)sid)
    sid_units := cast([^]u16)sid
    current: [MAX_ENDPOINT_PATH_BYTES]u8
    count := windows_endpoint_current_sid(current[:])
    for i in 0..<count {
        if sid_units[i] != u16(current[i]) {
            return false
        }
    }
    return count > 0 && sid_units[count] == 0
}

// Open and validate an ordinary, singly-linked current-user capture file.
capture_open :: proc(
    path: cstring, access: u32, size: ^u64) -> (windows.HANDLE, Endpoint_Error) {
    units: [512]u16
    wide := windows.utf8_to_utf16(units[:], string(path))
    if len(wide) == 0 {
        return nil, .Invalid_Argument
    }
    file := windows.CreateFileW(cast(windows.LPCWSTR)raw_data(wide),
        access | windows.READ_CONTROL, 0, nil, 3,
        windows.FILE_FLAG_OPEN_REPARSE_POINT, nil)
    if file == windows.INVALID_HANDLE_VALUE {
        return nil, .Closed
    }
    info: windows.BY_HANDLE_FILE_INFORMATION
    if !windows.GetFileInformationByHandle(file, &info) || info.nNumberOfLinks != 1 ||
        info.dwFileAttributes & (windows.FILE_ATTRIBUTE_DIRECTORY |
            windows.FILE_ATTRIBUTE_REPARSE_POINT) != 0 || !capture_owner_matches(file) {
        windows.CloseHandle(file)
        return nil, .Permission_Denied
    }
    size^ = u64(info.nFileSizeHigh) << 32 | u64(info.nFileSizeLow)
    return file, .None
}

// Check the completed export before exposing the file to the adapter.
capture_size :: proc(path: cstring) -> u32 {
    size: u64
    file, err := capture_open(path, windows.GENERIC_READ, &size)
    if err != .None {
        return 0
    }
    windows.CloseHandle(file)
    if size < 8 || size > protocol.MAX_CAPTURE_PNG_BYTES {
        return 0
    }
    return u32(size)
}

// Mark the verified handle for deletion and read into the fixed adapter buffer.
capture_read_owned :: proc(path: cstring, output: []u8) -> (int, Endpoint_Error) {
    size: u64
    file, err := capture_open(path, windows.GENERIC_READ | windows.DELETE, &size)
    if err != .None {
        return 0, err
    }
    defer windows.CloseHandle(file)
    remove: windows.BOOL = true
    if !windows.SetFileInformationByHandle(
        file, .FileDispositionInfo, &remove, size_of(remove)) {
        return 0, .Permission_Denied
    }
    if size > u64(len(output)) {
        return 0, .Frame_Oversize
    }
    count: windows.DWORD
    if size > 0 && (!windows.ReadFile(file, raw_data(output), u32(size), &count, nil) ||
        u64(count) != size) {
        return 0, .Closed
    }
    return int(count), .None
}
