package viewdebugmcp

import protocol "../../debug_mcp/protocol"

// Dispatch one read-only MCP inspection request.
handle_inspect_request :: proc(
    owner: ^Session_Owner,
    request: protocol.Local_Request) -> protocol.Local_Reply {
    #partial switch request.kind {
    case .Get_State:
        return inspect_get_state(owner, request)
    case .List_Animations:
        return inspect_list_animations(owner, request)
    case .Read_Events:
        return inspect_read_events(owner, request)
    case .Read_Diagnostics:
        return inspect_read_diagnostics(owner, request)
    case .Inspect_Builder:
        return inspect_builder(owner, request)
    case .Inspect_Scene:
        return inspect_scene(owner, request)
    case:
        return {
            tool = request.kind,
            error = .Invalid_Argument,
        }
    }
}
