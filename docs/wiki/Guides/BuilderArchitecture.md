# Builder Architecture

> Builder is Euclid's native Odin interactive construction surface. Unlike catalog
> scripts and Terminal commands—which originate on the Julia owner thread—Builder runs
> entirely on the display/native side, pairing `View`-pane controls and direct board
> gestures with a bounded FIFO that schedules native tool operations and scene batches.

## Table Of Contents

1. [Architectural Role](#architectural-role)
1. [Source Map](#source-map)
1. [Dual-Surface Interaction And Ownership](#dual-surface-interaction-and-ownership)
1. [Generations, FIFO Scheduling, And Baseline Isolation](#generations-fifo-scheduling-and-baseline-isolation)
1. [Live Preview Vs. Committed Scene](#live-preview-vs-committed-scene)
1. [Verification And Change Routes](#verification-and-change-routes)

## Architectural Role

Most Euclid animations are driven by Julia policy (`src/content/` or `EuclidRepl` in
Terminal). Builder is the deliberate native counterpart: an interactive geometric
authoring mode owned and stepped in Odin without entering `libjulia` for placements or
edits.

Builder enters when the active catalog item has `node_kind == .Builder` (including
navigation from Dynview exercise links in [`src/view/exercise_link/`](../../../src/view/exercise_link/)).
While active, it acts as the third mode of the `View` surface alongside Dynview
presentation and [Terminal](TerminalArchitecture.md)—occupying the `View` pane in
landscape or folding into the `View` tab in portrait—while also claiming pointer
hit-testing and gestures on the world board.

## Source Map

| Area | Package / files | Responsibility |
| --- | --- | --- |
| Portable model & math | [`src/animation/builder/`](../../../src/animation/builder/) (`buildermodel`) | Generation-qualified identities, fixed-capacity point/line/circle tables, bounded `Job` FIFO, and board-space geometry validation. Zero heap allocations. |
| Panel & board UI | [`src/view/ui/builder/`](../../../src/view/ui/builder/) (`builderui`) | `View`-pane tool/palette/brush/visibility controls, world-board hit-testing and drag/placement gestures (`surface.odin`), and selection cues (`selection.odin`). |
| Native FIFO scheduler | [`src/bridge/host/builder_scheduler.odin`](../../../src/bridge/host/builder_scheduler.odin) | Generation start/rewind, `shape_world` baseline isolation, FIFO admission/execution, timed construction submission, and synchronous `Scene_Command_Batch` edits. |
| Timed recipes & slots | [`src/animation/construction_recipes.odin`](../../../src/animation/construction_recipes.odin), [`src/animation/operations/`](../../../src/animation/operations/) | Shared pen/compass construction trajectories and native operation storage shared with the rest of the animation runtime. |
| Debug MCP surface | [`control_builder.odin`](../../../src/view/debug_mcp/control_builder.odin), [`inspect_builder.odin`](../../../src/view/debug_mcp/inspect_builder.odin) | Typed Builder UI control actions, board-coordinate pointer injection (`builder_pointer`), and read-only state/FIFO inspection. |

**Why `builder_scheduler.odin` lives under `src/bridge/host/`:** Builder does not call
Julia, but `julia_host` owns active native operation lifecycle
([`active_operations.odin`](../../../src/bridge/host/active_operations.odin)),
animation-generation transitions
([`animation_lifecycle.odin`](../../../src/bridge/host/animation_lifecycle.odin)), and
[`bridge_scene`](../../../src/bridge/scene/) batch commits. Keeping the scheduler there
lets Builder share one scene-transaction and operation-retirement boundary with the
rest of the host.

## Dual-Surface Interaction And Ownership

```mermaid
flowchart LR
    Input[View-pane controls & board pointer input]
    UI[builderui<br/>hit-testing, gestures & preview state]
    FIFO[builder_scheduler<br/>bounded Job FIFO]
    Ops[Native timed recipes & Scene_Command_Batch]
    World[shape_world<br/>committed entities above baseline]

    Input --> UI
    UI -->|enqueue typed Job| FIFO
    FIFO --> Ops
    Ops --> World
    UI -.->|frame preview overlay| Display[World & UI draw encoding]
    World --> Display
```

- **Display thread owns all Builder state:** `state.builder`, pane widget preparation,
  world-board pointer capture (`Builder_Placement` and drag press IDs), preview state,
  and rendering all stay on the display thread.
- **No dynamic memory growth:** Capacities for queued jobs, points, lines, circles, and
  owned entity tracking (`Builder_Owned_Entity_Map`) are compile-time constants in
  [`model.odin`](../../../src/animation/builder/model.odin) and
  [`builder_scheduler.odin`](../../../src/bridge/host/builder_scheduler.odin).
  Synchronous edit batches use frame-reclaimed `context.temp_allocator` storage under
  explicit `ReviewedAllocationPolicy` entries in
  [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl).

## Generations, FIFO Scheduling, And Baseline Isolation

1. **Baseline freeze on entry:** When `commit_animation_lifecycle_transition` starts
   Builder (`builder_begin`), it freezes the existing `shape_world` prefix and records
   `base_entity_count`. Builder can therefore construct over a pre-populated baseline
   figure while keeping baseline entities immutable and distinct from Builder-owned
   slots.
2. **Immediate logical identity, deferred native entity:** Enqueueing a construction
   validates geometry and capacity up front, returning a generation-qualified logical
   identity (`Point_Identity`, `Line_Identity`, `Circle_Identity`) and
   `Command_Identity` immediately. Records progress through `Pending -> Constructing ->
   Ready` as the FIFO head reaches them and reserves native `shape_world` entities.
3. **Native-owned operation retirement:** Timed constructions (`Construct_Point`,
   `Construct_Line`, `Construct_Circle`) submit native tool recipes tagged with
   `BUILDER_REQUEST_ID_PREFIX`. Their operation outcomes are native-owned: the display
   owner consumes completion directly and skips Julia egress. Style, visibility, move,
   and resize jobs commit synchronously at the FIFO head via
   `begin_native_scene_command_batch` and `commit_scene_command_batch`.
4. **Rewind and teardown:** On reset or animation change,
   `builder_reset_after_animation_rewind` retires active Builder operations and removes
   only Builder-owned entities above `base_entity_count`, restoring the frozen baseline.

## Live Preview Vs. Committed Scene

Builder separates responsive pointer feedback from authoritative `shape_world` commits:

- During an active placement or drag gesture, `builderui` projects board-space pointer
  motion into transient preview geometry without mutating `shape_world`.
- When a drag releases and enqueues a move or resize job into a non-empty FIFO, the
  target record retains `preview_active` and its `preview_command` identity so the
  visual object does not snap back to its pre-drag position while earlier FIFO jobs
  finish.
- As soon as `builder_scheduler` commits the matching `Command_Identity` (or if the
  job/gesture is cancelled or fails), `preview_active` clears and rendering reads the
  committed `shape_world` state seamlessly.

## Verification And Change Routes

| Concern | Primary tests & tools |
| --- | --- |
| Board geometry & constraints | [`geometry_test.odin`](../../../src/animation/builder/geometry_test.odin) |
| FIFO admission, baseline isolation & scene commits | [`builder_scheduler_test.odin`](../../../src/bridge/host/builder_scheduler_test.odin) |
| Pane controls, hit-testing, drags & accessibility | [`surface_test.odin`](../../../src/view/ui/builder/surface_test.odin) |
| Frame preview vs. simulation/scene handoff | [`builder_preview_test.odin`](../../../src/view/simulation/builder_preview_test.odin) |
| Debug MCP actions, pointer gestures & inspection | [`control_builder_test.odin`](../../../src/view/debug_mcp/control_builder_test.odin) and [Debug MCP Testing](TestingStrategy.md#debug-mcp-testing) |

When adding a new Builder shape or edit kind, update [`src/animation/builder/`](../../../src/animation/builder/)
(`Job_Kind`, record capacity, geometry validation), [`builder_scheduler.odin`](../../../src/bridge/host/builder_scheduler.odin)
(enqueue, FIFO dispatch, owned-entity cleanup, rewind), [`src/view/ui/builder/`](../../../src/view/ui/builder/)
(controls, hit-testing, preview), and the debug MCP inspection/control handlers together.
