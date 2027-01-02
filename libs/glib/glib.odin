#+build linux
package glib_raw

import "core:c"

foreign import glib_library "system:glib-2.0"

// Opaque GLib dispatch, source, variant, and variant-type handles.
Main_Context :: struct {}
Source :: struct {}
Variant :: struct {}
Variant_Type :: struct {}
Variant_Builder :: struct {}

// GError is a public GLib ABI record; its message belongs to GLib.
Error :: struct {
    domain: u32,
    code: c.int,
    message: cstring,
}
// GLib callback signatures used by private-context sources.
Source_Func :: proc "c" (data: rawptr) -> c.int
Destroy_Notify :: proc "c" (data: rawptr)

foreign glib_library {
    g_main_context_new :: proc() -> ^Main_Context ---
    g_main_context_ref :: proc(ctx: ^Main_Context) -> ^Main_Context ---
    g_main_context_unref :: proc(ctx: ^Main_Context) ---
    g_main_context_push_thread_default :: proc(ctx: ^Main_Context) ---
    g_main_context_pop_thread_default :: proc(ctx: ^Main_Context) ---
    g_main_context_get_thread_default :: proc() -> ^Main_Context ---
    g_main_context_iteration :: proc(ctx: ^Main_Context, may_block: c.int) -> c.int ---
    g_main_context_wakeup :: proc(ctx: ^Main_Context) ---
    g_timeout_source_new :: proc(interval: u32) -> ^Source ---
    g_source_attach :: proc(source: ^Source, ctx: ^Main_Context) -> u32 ---
    g_source_set_callback :: proc(
        source: ^Source, callback: Source_Func, data: rawptr, notify: Destroy_Notify) ---
    g_source_ref :: proc(source: ^Source) -> ^Source ---
    g_source_unref :: proc(source: ^Source) ---
    g_source_destroy :: proc(source: ^Source) ---
    g_source_get_context :: proc(source: ^Source) -> ^Main_Context ---
    g_error_free :: proc(error: ^Error) ---
    g_set_error_literal :: proc(
        error: ^^Error, domain: u32, code: c.int, message: cstring) ---
    g_free :: proc(data: rawptr) ---
    g_variant_new_boolean :: proc(value: c.int) -> ^Variant ---
    g_variant_new_int32 :: proc(value: c.int) -> ^Variant ---
    g_variant_new_int16 :: proc(value: i16) -> ^Variant ---
    g_variant_new_uint32 :: proc(value: u32) -> ^Variant ---
    g_variant_new_double :: proc(value: f64) -> ^Variant ---
    g_variant_new_string :: proc(value: cstring) -> ^Variant ---
    g_variant_new_object_path :: proc(value: cstring) -> ^Variant ---
    g_variant_new_variant :: proc(value: ^Variant) -> ^Variant ---
    g_variant_new_tuple :: proc(children: [^]^Variant, count: uintptr) -> ^Variant ---
    g_variant_new_dict_entry :: proc(key, value: ^Variant) -> ^Variant ---
    g_variant_new_array :: proc(
        kind: ^Variant_Type, children: [^]^Variant, count: uintptr) -> ^Variant ---
    g_variant_type_new :: proc(signature: cstring) -> ^Variant_Type ---
    g_variant_type_free :: proc(kind: ^Variant_Type) ---
    g_variant_get_type_string :: proc(value: ^Variant) -> cstring ---
    g_variant_get_boolean :: proc(value: ^Variant) -> c.int ---
    g_variant_get_int32 :: proc(value: ^Variant) -> c.int ---
    g_variant_get_uint32 :: proc(value: ^Variant) -> u32 ---
    g_variant_get_double :: proc(value: ^Variant) -> f64 ---
    g_variant_get_string :: proc(value: ^Variant, length: ^uintptr) -> cstring ---
    g_variant_n_children :: proc(value: ^Variant) -> uintptr ---
    g_variant_get_child_value :: proc(value: ^Variant, index: uintptr) -> ^Variant ---
    g_variant_get_variant :: proc(value: ^Variant) -> ^Variant ---
    g_variant_is_floating :: proc(value: ^Variant) -> c.int ---
    g_variant_ref :: proc(value: ^Variant) -> ^Variant ---
    g_variant_ref_sink :: proc(value: ^Variant) -> ^Variant ---
    g_variant_unref :: proc(value: ^Variant) ---
    g_variant_builder_new :: proc(kind: ^Variant_Type) -> ^Variant_Builder ---
    g_variant_builder_add_value :: proc(builder: ^Variant_Builder, value: ^Variant) ---
    g_variant_builder_end :: proc(builder: ^Variant_Builder) -> ^Variant ---
    g_variant_builder_unref :: proc(builder: ^Variant_Builder) ---
}
