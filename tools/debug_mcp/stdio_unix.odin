#+build linux, darwin
package main

import "core:sys/posix"

// Check stdin readiness without blocking the active IPC request.
stdin_read_ready :: proc() -> bool {
    descriptor: posix.pollfd = {
        fd = 0,
        events = {.IN},
    }
    return posix.poll(&descriptor, 1, 0) > 0
}
