#+build windows
package main

import windows "core:sys/windows"

// Check piped stdin for bytes or EOF; wait on the console for interactive use.
stdin_read_ready :: proc() -> bool {
    handle := windows.GetStdHandle(windows.STD_INPUT_HANDLE)
    available: windows.DWORD
    if windows.PeekNamedPipe(handle, nil, 0, nil, &available, nil) {
        return available > 0
    }
    return windows.WaitForSingleObject(handle, 0) != windows.WAIT_TIMEOUT
}
