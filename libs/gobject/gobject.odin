#+build linux
package gobject_raw

import "core:c"

foreign import gobject_library "system:gobject-2.0"

// GObject reference operations accept opaque native object pointers.
Object :: struct {}

foreign gobject_library {
    g_object_ref :: proc(object: rawptr) -> rawptr ---
    g_object_unref :: proc(object: rawptr) ---
    g_object_ref_sink :: proc(object: rawptr) -> rawptr ---
    g_object_is_floating :: proc(object: rawptr) -> c.int ---
}
