# Debug MCP Architecture

> Euclid's debug MCP support splits external JSON-RPC stdio handling from the live GUI
> frame loop across two processes: a standalone `euclid_mcp` stdio adapter and an
> in-process `Session_Owner` serviced only at display-thread boundaries over a private,
> bounded local IPC endpoint.

## Table Of Contents

1. [Compile-Time And Launch Boundary](#compile-time-and-launch-boundary)
1. [Two-Process Topology](#two-process-topology)
1. [Source Map](#source-map)
1. [Single-Slot Display Handoff And Memory Model](#single-slot-display-handoff-and-memory-model)
1. [Shared Schema Vocabulary](#shared-schema-vocabulary)
1. [Live Events, Waits, Gestures, And Screenshots](#live-events-waits-gestures-and-screenshots)
1. [Verification And Extension Routes](#verification-and-extension-routes)

## Compile-Time And Launch Boundary

Debug MCP is strictly a debug/test capability (`core.DEBUG_MCP_ENABLED`, tied to
`SCENARIOS_ENABLED` in [`src/core/core.odin`](../../../src/core/core.odin)). Release
and `--strict` builds omit both its CLI flags and its display-loop hooks.

Even in a debug binary, the endpoint stays off unless `--debug-mcp` is passed at
startup (and `--debug-mcp` is mutually exclusive with `--scenario=PATH` in
[`src/app/launch.odin`](../../../src/app/launch.odin)). Debug builds also emit the
standalone stdio adapter binary at `.build/debug/euclid_mcp` (`euclid_mcp.exe` on
Windows).

## Two-Process Topology

```mermaid
flowchart LR
    Client[MCP client]
    Adapter[euclid_mcp<br/>stdio JSON-RPC adapter]
    IPC[Private local endpoint<br/>fixed binary wire frames]
    Worker[Session_Owner I/O worker<br/>1 client, 1 active slot]
    Display[Display thread<br/>frame-boundary handlers]

    Client <-->|JSON-RPC 2.0 stdio| Adapter
    Adapter <-->|20B header + bounded frame| IPC
    IPC <--> Worker
    Worker <-->|Slot_State mutex/cond| Display
```

Separating the stdio server from the GUI process solves two constraints at once:

- **Lifecycle & framing isolation:** MCP hosts speak newline-delimited JSON-RPC over
  stdio (`initialize`, `ping`, `tools/list`, `tools/call`) and expect local discovery
  and handshake calls to work without stalling or coupling to SDL window stdio.
- **Display-thread authority:** Inside Euclid, only the display thread may inspect or
  mutate visible UI, Builder, viewport, or scene state or capture GPU framebuffers.
  JSON parsing, `@NAME@` schema expansion, and base64 PNG encoding stay entirely inside
  `euclid_mcp`.

Local IPC ([`src/debug_mcp/endpoint/`](../../../src/debug_mcp/endpoint/)) binds a
per-PID endpoint in a private user-owned directory, verifies same-user peer credentials
(`SO_PEERCRED` / `getpeereid` on Unix; private pipe ACLs on Windows), and auto-discovers
a single live Euclid instance unless `--endpoint=PATH` is specified.

## Source Map

| Area | Location | Responsibility |
| --- | --- | --- |
| Standalone stdio adapter | [`tools/debug_mcp/`](../../../tools/debug_mcp/) | Stdio loop, JSON-RPC framing, `@NAME@` schema expansion (`schemas.odin`), local discovery/client retry, reply formatting, and PNG base64 encoding. |
| Wire protocol & vocabulary | [`src/debug_mcp/protocol/`](../../../src/debug_mcp/protocol/) | Fixed binary frame codec (`codec.odin`), bounded `Local_Request`/`Local_Reply` types (`model.odin`), and shared tool vocabularies (`vocabulary.odin`). |
| Local IPC & capture files | [`src/debug_mcp/endpoint/`](../../../src/debug_mcp/endpoint/) | Platform socket/pipe server, peer-credential checks, instance discovery, and owner-verified private capture file reads. |
| Live semantic event ring | [`src/debug_mcp/live_events/`](../../../src/debug_mcp/live_events/) | Fixed `2048`-event window attached to `evidence_session`, tracking cursors and eviction gaps (`missed`). |
| In-process owner & handlers | [`src/view/debug_mcp/`](../../../src/view/debug_mcp/) | `Session_Owner`, single-client I/O worker (`worker.odin`), and display-thread inspection, control, wait, Builder, and screenshot handlers. |

## Single-Slot Display Handoff And Memory Model

Both processes run with **fixed startup allocations and zero steady-state heap growth**
(each covered by one `ReviewedAllocationPolicy` entry in
[`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl)):

- `euclid_mcp` allocates one `Adapter_Workspace` at startup (`main.odin`) holding fixed
  stdin/stdout, JSON-RPC queue, wire frame, and `8 MiB` PNG buffers.
- Euclid allocates one `Session_Owner` (`owner.odin`) when `--debug-mcp` starts,
  owning one `Local_Request` slot, one `Local_Reply` slot, fixed wire buffers,
  `Published_Snapshot`, and the `live_events.Window` ring.

`owner_io_worker` (`worker.odin`) admits one client connection and one in-flight
request at a time through `Slot_State` (`Idle -> Pending_Display -> Waiting_Async ->
Reply_Ready`). The display thread services `Session_Owner` during both loading
([`loading.odin`](../../../src/view/loading.odin)) and ordinary frames
([`frame.odin`](../../../src/view/frame.odin)), routing mutations through the same
owner APIs used by normal UI and scenario paths rather than bypassing production
validation. Client disconnect or `Cancel_Request` cancels active waits and releases any
held Builder pointer gesture.

## Shared Schema Vocabulary

Tool enum strings are defined once in
[`src/debug_mcp/protocol/vocabulary.odin`](../../../src/debug_mcp/protocol/vocabulary.odin)
and [`src/evidence/trace/names.odin`](../../../src/evidence/trace/names.odin). In
[`tools/debug_mcp/schemas.odin`](../../../tools/debug_mcp/schemas.odin),
`TOOLS_LIST_SCHEMA` embeds `@NAME@` placeholders (`@SECTIONS@`, `@WAIT_EVENTS@`,
`@WAIT_STATES@`, `@PLAYBACK@`, etc.) outside JSON strings and expands them from those
shared arrays when serving `tools/list`. When adding an accepted enum value, update the
shared vocabulary rather than hardcoding duplicate strings in the schema text.

## Live Events, Waits, Gestures, And Screenshots

- **Cursors & waits (`wait_event`, `wait_state`, `read_events`):** Mutating tools
  return a typed `Correlation_Identity` and live-event `Cursor`. `Active_Wait` arms on
  the display thread (`Waiting_Async`) and re-evaluates each frame until matched,
  timed out, cancelled, or invalidated by a `2048`-event ring eviction (`evidence_gap`).
- **Held & multi-step Builder pointers (`builder_pointer`):** Board-coordinate pointer
  presses remain captured across separate MCP calls on the same connection until
  `release`, `cancel`, or socket disconnect; bounded `click` and `drag` actions step
  across frames in [`frame.odin`](../../../src/view/frame.odin).
- **Out-of-band PNG screenshots (`capture_screenshot`):** Wire replies are capped at
  `64 KiB` (`MAX_WIRE_REPLY_BYTES`), whereas PNG captures allow up to `8 MiB`.
  [`capture_handler.odin`](../../../src/view/debug_mcp/capture_handler.odin) writes the
  next presented `window` or `world` frame to a request-keyed private file beside the
  endpoint and returns its path and byte count;
  [`capture_reply.odin`](../../../tools/debug_mcp/capture_reply.odin) verifies file
  ownership, derived path, exact byte length, and PNG header before base64-encoding the
  image reply.

## Verification And Extension Routes

| Check | Command / files |
| --- | --- |
| Protocol, endpoint, adapter stub & handler unit tests | `julia tools/make.jl unit odin` (`protocol_test.odin`, `endpoint_test.odin`, `adapter_test.odin`, `owner_test.odin`, `*_handlers_test.odin`) |
| Live two-process + GPU window integration | `julia tools/make.jl build --debug` then `julia --project=tools/analysis tools/test/debug_mcp_tests.jl` (see [Debug MCP Testing](TestingStrategy.md#debug-mcp-testing)) |

When adding or modifying a tool, keep [`protocol/model.odin`](../../../src/debug_mcp/protocol/model.odin),
[`protocol/codec.odin`](../../../src/debug_mcp/protocol/codec.odin),
[`protocol/vocabulary.odin`](../../../src/debug_mcp/protocol/vocabulary.odin),
[`tools/debug_mcp/schemas.odin`](../../../tools/debug_mcp/schemas.odin),
[`tools/debug_mcp/tools_call.odin`](../../../tools/debug_mcp/tools_call.odin), and the
display handler under [`src/view/debug_mcp/`](../../../src/view/debug_mcp/) symmetric.
