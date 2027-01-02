#+build linux
package gio_raw

import "core:c"
import glib "../glib"

foreign import gio_library "system:gio-2.0"

// Opaque GIO objects, async results, and introspection handles.
Dbus_Connection :: struct {}
Dbus_Method_Invocation :: struct {}
Cancellable :: struct {}
Async_Result :: struct {}
Auth_Observer :: struct {}

// Public GDBus introspection ABI records use null-terminated pointer arrays.
Dbus_Interface_Info :: struct {
    ref_count: c.int,
    name: cstring,
    methods: [^]rawptr,
    signals: [^]rawptr,
    properties: [^]rawptr,
    annotations: [^]rawptr,
}

// Public GDBus node ABI record; interface lookup returns a borrowed reference.
Dbus_Node_Info :: struct {
    ref_count: c.int,
    path: cstring,
    interfaces: [^]^Dbus_Interface_Info,
    nodes: [^]^Dbus_Node_Info,
    annotations: [^]rawptr,
}

// GDBus callback signatures retain GIO's exact C ABI and reference ownership.
Method_Call :: proc "c" (
    connection: ^Dbus_Connection, sender, path, interface, method: cstring,
    parameters: ^glib.Variant, invocation: ^Dbus_Method_Invocation, data: rawptr)
Get_Property :: proc "c" (
    connection: ^Dbus_Connection, sender, path, interface, property: cstring,
    error: ^^glib.Error, data: rawptr) -> ^glib.Variant
Set_Property :: proc "c" (
    connection: ^Dbus_Connection, sender, path, interface, property: cstring,
    value: ^glib.Variant, error: ^^glib.Error, data: rawptr) -> c.int
Destroy_Notify :: proc "c" (data: rawptr)
Async_Ready :: proc "c" (source: rawptr, result: ^Async_Result, data: rawptr)

// GDBusInterfaceVTable includes the eight ABI padding pointers reserved by GIO.
Dbus_Interface_Vtable :: struct {
    method_call: Method_Call,
    get_property: Get_Property,
    set_property: Set_Property,
    padding: [8]rawptr,
}

// GDBus connection and call flags mirror the pinned GLib ABI.
Dbus_Connection_Flags :: bit_set[Dbus_Connection_Flag; u32]
Dbus_Connection_Flag :: enum c.int {
    Authentication_Client = 0,
    Authentication_Server = 1,
    Authentication_Allow_Anonymous = 2,
    Message_Bus_Connection = 3,
    Delay_Message_Processing = 4,
    Authentication_Require_Same_User = 5,
    Cross_Namespace = 6,
}
Dbus_Call_Flags :: bit_set[Dbus_Call_Flag; u32]
Dbus_Call_Flag :: enum c.int {
    No_Auto_Start = 0,
    Allow_Interactive_Authorization = 1,
}

Bus_Type :: enum c.int {
    Starter = -1,
    None = 0,
    System = 1,
    Session = 2,
}

foreign gio_library {
    g_dbus_error_quark :: proc() -> u32 ---
    g_dbus_address_get_for_bus_sync :: proc(
        bus: Bus_Type, cancellable: ^Cancellable, error: ^^glib.Error) -> cstring ---
    g_dbus_connection_new_for_address :: proc(
        address: cstring, flags: Dbus_Connection_Flags, observer: ^Auth_Observer,
        cancellable: ^Cancellable, callback: Async_Ready, data: rawptr) ---
    g_dbus_connection_new_for_address_finish :: proc(
        result: ^Async_Result, error: ^^glib.Error) -> ^Dbus_Connection ---
    g_dbus_connection_new_for_address_sync :: proc(
        address: cstring, flags: Dbus_Connection_Flags, observer: ^Auth_Observer,
        cancellable: ^Cancellable, error: ^^glib.Error) -> ^Dbus_Connection ---
    g_dbus_connection_close_sync :: proc(
        connection: ^Dbus_Connection, cancellable: ^Cancellable,
        error: ^^glib.Error) -> c.int ---
    g_dbus_connection_is_closed :: proc(connection: ^Dbus_Connection) -> c.int ---
    g_dbus_connection_get_unique_name :: proc(connection: ^Dbus_Connection) -> cstring ---
    g_dbus_connection_set_exit_on_close :: proc(
        connection: ^Dbus_Connection, exit_on_close: c.int) ---
    g_dbus_connection_start_message_processing :: proc(connection: ^Dbus_Connection) ---
    g_dbus_node_info_new_for_xml :: proc(
        xml: cstring, error: ^^glib.Error) -> ^Dbus_Node_Info ---
    g_dbus_node_info_lookup_interface :: proc(
        node: ^Dbus_Node_Info, name: cstring) -> ^Dbus_Interface_Info ---
    g_dbus_node_info_unref :: proc(node: ^Dbus_Node_Info) ---
    g_dbus_connection_register_object :: proc(
        connection: ^Dbus_Connection, path: cstring, interface: ^Dbus_Interface_Info,
        vtable: ^Dbus_Interface_Vtable, data: rawptr, destroy: Destroy_Notify,
        error: ^^glib.Error) -> u32 ---
    g_dbus_connection_unregister_object :: proc(
        connection: ^Dbus_Connection, registration: u32) -> c.int ---
    g_dbus_connection_call_sync :: proc(
        connection: ^Dbus_Connection, bus, path, interface, method: cstring,
        parameters: ^glib.Variant, reply_type: ^glib.Variant_Type, flags: Dbus_Call_Flags,
        timeout: c.int, cancellable: ^Cancellable,
        error: ^^glib.Error) -> ^glib.Variant ---
    g_dbus_connection_call :: proc(
        connection: ^Dbus_Connection, bus, path, interface, method: cstring,
        parameters: ^glib.Variant, reply_type: ^glib.Variant_Type, flags: Dbus_Call_Flags,
        timeout: c.int, cancellable: ^Cancellable,
        callback: Async_Ready, data: rawptr) ---
    g_dbus_connection_call_finish :: proc(
        connection: ^Dbus_Connection, result: ^Async_Result,
        error: ^^glib.Error) -> ^glib.Variant ---
    g_dbus_connection_emit_signal :: proc(
        connection: ^Dbus_Connection, destination, path, interface, member: cstring,
        parameters: ^glib.Variant, error: ^^glib.Error) -> c.int ---
    g_dbus_method_invocation_return_value :: proc(
        invocation: ^Dbus_Method_Invocation, parameters: ^glib.Variant) ---
    g_dbus_method_invocation_return_dbus_error :: proc(
        invocation: ^Dbus_Method_Invocation, name, message: cstring) ---
    g_cancellable_new :: proc() -> ^Cancellable ---
    g_cancellable_cancel :: proc(cancellable: ^Cancellable) ---
}

#assert(size_of(Dbus_Interface_Vtable) == 11 * size_of(rawptr))
#assert(size_of(Dbus_Node_Info) == 5 * size_of(rawptr))
#assert(size_of(Dbus_Interface_Info) == 6 * size_of(rawptr))
