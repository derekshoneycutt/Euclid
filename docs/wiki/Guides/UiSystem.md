# UI System

> Euclid's UI system turns window geometry and routed input into an interactive
> application surface: it lays out the world and panels, composes reusable widgets,
> manages focus, and prepares the frame for rendering.

## Table Of Contents

1. [How The UI Grew](#how-the-ui-grew)
1. [The System At A Glance](#the-system-at-a-glance)
1. [Widgets: Shared Interaction Building Blocks](#widgets-shared-interaction-building-blocks)
1. [How A Frame Becomes A UI](#how-a-frame-becomes-a-ui)
1. [Layout And Panel Composition](#layout-and-panel-composition)
    1. [Surface Elevation](#surface-elevation)
1. [Input, Capture, And Focus](#input-capture-and-focus)
1. [Normal-Mode Contrast](#normal-mode-contrast)
1. [Increased Contrast](#increased-contrast)
1. [Choose A Route By Task](#choose-a-route-by-task)
1. [Changing The UI](#changing-the-ui)

## How The UI Grew

Euclid was first explored in Julia, GLMakie, and Jupyter notebooks. The desktop
application grew separately from Odin experiments, first using Raylib and later moving
to SDL. The UI followed that transition from Odin/Raylib to Odin/SDL.

The earliest application UI was a handful of controls drawn in a standard order: an
animation list at the side, text along the bottom, and a small toolbar above the Library
list. Settings and GIF controls joined that same right-hand space. As the application
grew, a single sequence of controls became a more organized UI system:

- reusable widgets separated common geometry and pointer behavior from panel policy;
- layout owners began deriving panel and splitter geometry from the current window;
- routed input and semantic focus replaced ad-hoc control checks in each drawing path;
- right-side controls became the sections of an accordion, later replaced by a
  bottom-tabbed sidebar that retained the `accordion` code naming;
- presentation text, localized shell labels, transitions, and capture acquired clearer
  ownership boundaries;
- Terminal became a full interactive surface integrated into View, rather than another
  ordinary widget.

The result is intentionally a hybrid. Most UI geometry is prepared anew from current
state, while selected interaction facts persist between frames. It is neither a
fully-retained widget tree nor a collection of draw calls with no state model. This
history helps explain why layout, preparation, service updates, and drawing live in
different parts of the view packages.

## The System At A Glance

Euclid's UI is the display-owned layer that makes the application usable: it arranges
the world, View, and side panels; provides reusable controls; routes pointer and
keyboard interaction; and connects those controls to the state-owning features. It is
more than drawing, but it is not one monolithic widget tree. Layout, shared widgets,
feature panels, and rendering cooperate while keeping their state with the subsystem
that owns it.

The display thread owns visible UI state and native drawing. The UI receives current
application state and one portable input frame, prepares frame-local geometry and
interaction results, commits actions to the owning subsystem, then encodes the prepared
result.

```mermaid
flowchart LR
    Device[SDL events] --> Input[Portable input frame]
    State[Display-owned application state] --> Layout[Layout and panel geometry]
    Input --> Route[Interaction routing]
    Layout --> Route
    Route --> Panels[Active panel and widget preparation]
    Panels --> Services[Content and subsystem owners]
    Services --> Prepared[Frame-local draw preparation]
    Prepared --> Encoder[Bounded draw encoder]
    Encoder --> GPU[SDL GPU presentation]
```

### Who owns what

| Concern | Owner | What crosses into the UI |
| --- | --- | --- |
| Frame order and composition | [`frame.odin`](../../../src/view/frame.odin) | Current application state and display services |
| SDL callback ingestion and portable event facts | [`src/view/input/`](../../../src/view/input/) | Bounded copied events retained until one accepted `Input_Frame` |
| Layout, panels, widgets, and persistent UI interaction | [`src/view/ui/`](../../../src/view/ui/) | Display-owned state, routed input, prepared values |
| Animation catalogue and search | [`src/view/ui/library/`](../../../src/view/ui/library/) plus content service | IDs, copied labels, and bounded query results |
| Terminal state and interactive protocol | [`src/view/terminal/`](../../../src/view/terminal/) | Routed input, prepared terminal frame, draw requests |
| Font faces and shaping/raster publication | [`src/view/font/`](../../../src/view/font/) | Font capabilities and generation-aware prepared text |
| Presentation replacement effects | [`src/view/presentation/`](../../../src/view/presentation/) and [`src/particles/ui_dust/`](../../../src/particles/ui_dust/) | Bounded display-owned ink dust and arrival fade |
| Capture policy and framebuffer/GIF lifecycle | [`src/view/capture/`](../../../src/view/capture/) | Capture state and framebuffer operations |
| Native drawing and presentation | [`src/view/native/`](../../../src/view/native/) | Bounded encoder commands consumed on the display thread |

The UI's persistent records are not the owners of every visible domain. For example,
the UI stores the active accordion section and the Presentation scroll offset, but
Terminal retains its own grid, scrollback, and editor state; Dynview retains compiled
presentation data; capture retains GIF phase and encoder state. The UI composes these
owners without merging their lifetimes.

`Euclid_Ui_Runtime_State` in
[`src/view/ui/model/model.odin`](../../../src/view/ui/model/model.odin) composes
the persistent UI records by behavior: layout, Library, Presentation interaction,
Settings-panel interaction, Terminal interaction, shared input, preferences,
rendering controls, and playback controls. These records remain embedded in the
startup-owned application state, so this decomposition changes access boundaries,
not the upfront allocation strategy. A leaf operation should borrow the record it
uses rather than requiring the complete runtime solely because the records share an
allocation owner.

| Runtime field | Persistent state owned |
| --- | --- |
| `layout` | Window metrics, split intent and geometry, accordion intent and transition |
| `library` | Tree projection/scroll, tree motion and actions, bounded search results |
| `presentation` | View visibility, text scrolling, and selection interaction |
| `settings_panel` | Settings-panel scroll and active pointer interaction |
| `terminal` | UI-owned Terminal scroll and semantic-focus generation |
| `input` | Shared press owner, routed interaction, and cursor |
| `preferences` | Current preference values and save feedback |
| `rendering`, `playback` | Effective display controls and pause intent |
| `magnifier` | Display-owned pointer/caret lens placement retained between frames |
| `tooltip`, `context_menu`, `gif_path_input` | Cross-panel transient UI state |
| `semantic_focus` | Separately owned growable snapshot slots, bounded commands, and logical focus |

`semantic_focus` keeps its existing explicit allocation and shutdown lifecycle; it is
not moved into the startup allocation. Component references are borrowed on the
display thread and do not change that ownership.

Frame preparation is caller-owned. The frame coordinator keeps its
`Frame_Draw_Preparation` alive from preparation through encoding and drawing; tree,
control, and text preparation fill destinations within that value. Tree rows borrow
projection-owned reusable buffers. Prepared values
and pointers into their source models are frame-bounded and must not be retained past
that frame. Unit tests should construct the smallest relevant component records:
layout tests use `Ui_Layout_State`, tree preparation uses bounded Library components,
and only coordinator/integration tests need composed application state or full
production-capacity fixtures.

Workers may prepare bounded derived results, such as simulation or text caches. The
display owner joins accepted work before consuming its results. See
[Architecture Summary](ArchitectureSummary.md) for the process-wide execution model.

## Widgets: Shared Interaction Building Blocks

The UI has a defined reusable widget layer under
[`src/view/ui/widgets/`](../../../src/view/ui/widgets/). These are the common controls
used to build the application panels—not merely drawing helpers or a possible future
abstraction. They provide reusable geometry and interaction behavior so a panel can
concentrate on what its controls mean.

| Widget family | Examples and route |
| --- | --- |
| Buttons | Text buttons, icon buttons, and ordinary activation: [`text_button.odin`](../../../src/view/ui/widgets/text_button.odin), [`icon_button.odin`](../../../src/view/ui/widgets/icon_button.odin), [`button.odin`](../../../src/view/ui/widgets/button.odin) |
| Choice and disclosure | Checkboxes and expandable controls: [`checkbox.odin`](../../../src/view/ui/widgets/checkbox.odin), [`disclosure.odin`](../../../src/view/ui/widgets/disclosure.odin) |
| Value entry | Text input, ranges, and sliders: [`input_box.odin`](../../../src/view/ui/widgets/input_box.odin), [`range.odin`](../../../src/view/ui/widgets/range.odin), [`sliders.odin`](../../../src/view/ui/widgets/sliders.odin) |
| Collections and scrolling | List items, scroll containers, and treeview primitives: [`list_item.odin`](../../../src/view/ui/widgets/list_item.odin), [`scroll.odin`](../../../src/view/ui/widgets/scroll.odin), [`treeview/`](../../../src/view/ui/widgets/treeview/) |
| Composition and display | Containers and text panels: [`container.odin`](../../../src/view/ui/widgets/container.odin), [`text_panel.odin`](../../../src/view/ui/widgets/text_panel.odin) |

Typical use follows this path:

```mermaid
flowchart LR
    Panel[Feature panel owns policy and state] --> Widget[Shared widget prepares geometry and interaction]
    Input[Routed input and semantic commands] --> Widget
    Widget --> Result[Activation, value change, scroll, or prepared text]
    Result --> Panel
    Panel --> Prepared[Panel draw and semantic preparation]
    Prepared --> Encoder[Frame encoder]
```

A widget usually receives geometry, routed input, and the relevant state or descriptor;
it returns an action/update and prepared geometry for the caller. The owning panel
decides what an activation or changed value means, updates its state, and participates
in semantic publication and drawing. The exact contract varies by widget: for example,
an input box edits caller-owned bounded text storage, while the button helper converges
pointer activation with addressed semantic activation.

Editable Library search/name and GIF-path fields share grapheme-aware, atomic UTF-8
range editing. SDL commit and preedit events keep their poll order and carry their
editable target identity. Preedit is transient widget state, not model text: it does
not trigger search, autosave, or submission. Native composing keys are claimed before
semantic traversal and widget editing; a later commit restores ordinary key handling
in that same ordered frame. Losing focus or eligibility clears composition, including
when the old field is hidden and no longer prepared.

The display frame publishes native text-input eligibility and the prepared logical
caret rectangle. Terminal uses the same lifecycle but retains its own draft editor and
foreground-input ownership; no Julia call occurs from native input callbacks.
Native eligibility resolves the focused node by its full semantic identity, not by
assuming its local ID equals the portable input ID. Input boxes whose routing ID is
remapped, such as Library collection/placement names, supply `text_input_id` explicitly
so addressed commit and preedit events reach the same editor.

### Placement-Scoped Collection Notes

Eligible user-collection animation placements expose **Edit notes** in their Library
drawer. The Presentation surface switches to a split workspace with the unchanged
predefined material above a shared multiline input; its internal splitter is independent
of the pane splitters. The note editor uses animation-generation-owned bounded storage
and the ordinary routed focus, IME, and semantic-input paths.

In reading mode, nonempty notes use the supported LaTeX grammar and compose before or
after the animation's presentation in one Dynview document flow. Notes remain available
alone when no animation text is supplied. Both bodies share the same stationary viewport,
scrollbar, semantic selection/copy path, and presentation transitions. There is no
app-generated heading, separator line, or separate reading frame; users can author their
own headings. Empty notes add no content or spacer.

Native presentation composition parses the bodies independently. Animation plain text
remains literal; rejected TeX renders literally without hiding a valid neighboring body.
Placement changes, loaded notes, note revisions, reading order, and animation events
invalidate the composition without requiring another Julia presentation event.
Switching placements loads by both collection and placement identity, including when
two placements refer to the same animation.

Authoring retains the original-only upper pane, shared multiline source editor, and
Done action. **Notes on top** sits below the multiline input beside **Done Editing**,
not in the Library drawer, and remains keyboard accessible. Narrow panes place these
footer controls on separate rows to keep them usable. Their pointer captures belong
to Presentation, including checkbox-label hits, and survive Library clipping until
release; portrait View clipping still cancels releases outside the revealed pane.
Its borders use normal control
paint; only hovering or dragging exposes
the narrow internal splitter accent. Accessible editor identification does not require
a visible heading. The `presentation_idle` scenario predicate waits for presentation
publication and readable display state, independently of note saving.

Text and reading-order edits are debounced and committed as immutable worker snapshots.
Done, placement changes, animation reset/reload, deletion, and shutdown preserve the
active draft until the required save joins successfully; failed ordinary transitions
leave the editor and generation active. See
[`collection_note.odin`](../../../src/view/ui/library/collection_note.odin),
[`text_panel.odin`](../../../src/view/ui/presentation/text_panel.odin), and
[`Sqlite3.md`](Sqlite3.md) for the UI and storage ownership details.

### Dynview Exercise Links

Animation reading text and collection-note reading views may contain reference-only
`\href{euclid:exercise/...}{label}` links. The native document parser validates the
target grammar but does not check whether a record currently exists. A syntactically
valid unavailable reference leaves the surrounding document readable; activation
reports the resolution failure instead of substituting stale instructions.

Presentation registers a link only when its label has visible, measured layout
geometry. Hit regions follow wrapped glyphs and intersect the current reading clip,
including the collection-note composition's scroll position. A pointer activation
requires press and release on the same target and document revision; dragging for text
selection, releasing outside, or changing the document cannot activate it. The target
is omitted from selection/copy output. Each visible link is a semantic Button with its
label, focus bounds, keyboard activation, and accessibility activation; all routes use
the shared exercise-link destination. Editing a collection note does not expose its
source as an activatable link.

This division is useful when extending the UI: add common control mechanics to the
widget layer when multiple callers can share them; keep feature policy in the owning
panel. The Library tree is a notable specialization: it uses treeview primitives, but
the Library still owns its production tree preparation, motion, and drawing integration.

## How A Frame Becomes A UI

A frame is split into preparation and presentation. The preparation path may update
state and consume input; the draw path consumes the prepared results and encodes
geometry. The boundary prevents drawing the same prepared frame twice from repeating a
button action or input commit.

```mermaid
sequenceDiagram
    participant SDL as SDL input
    participant Frame as Display frame coordinator
    participant UI as UI preparation
    participant Services as Panel and content services
    participant Sim as Simulation and frame workers
    participant Draw as Draw encoder
    participant GPU as SDL GPU

    SDL->>Frame: Poll one portable input frame
    Frame->>UI: Arbitrate overlays and prepare window geometry
    UI->>UI: Resolve static targets and route input
    Frame->>UI: Prepare controls and active accordion child
    Frame->>Services: Service Library and Terminal work
    Frame->>Sim: Advance simulation and prepare derived caches
    Sim-->>Frame: Joined frame results
    Frame->>UI: Finish layout-dependent Presentation interaction
    UI-->>Frame: Prepared panels, controls, and text interaction
    Frame->>Draw: Encode world and UI from prepared values
    Draw->>GPU: Submit one frame
```

This diagram is the conceptual ordering; the application coordinator is the authority
for exact calls. Start at
[`prepare_sdl_frame`](../../../src/view/frame.odin), then follow
[`prepare_ui_geometry`](../../../src/view/ui/geometry.odin),
[`prepare_ui_controls`](../../../src/view/ui/controls.odin), and
[`prepare_and_finish_ui_layout`](../../../src/view/ui/controls.odin). Drawing proceeds
through `encode_sdl_geometry_frame` in `frame.odin` and the panel encoders in
[`ui.odin`](../../../src/view/ui/ui.odin).

The phases answer different questions:

| Phase | Question it answers | Representative owner |
| --- | --- | --- |
| Poll | What device events occurred this frame? | SDL input adapter |
| Geometry | What are the current regions, splits, and clips? | UI layout |
| Static routing | Which visible surface owns pointer, wheel, or keyboard input? | UI interaction router |
| Control preparation | What widget actions and panel intents follow from that input? | Widget and active-panel owners |
| Services | What domain work must be processed before drawing? | Library, Terminal, settings, presentation |
| Derived preparation | What worker-built state is needed to render this frame? | Simulation and text preparation |
| Layout-dependent interaction | What can only be resolved after authoritative content layout exists? | Presentation and Dynview UI |
| Encoding and present | What prepared geometry is submitted? | Display thread |

### Final-frame magnifier composition

The optional magnifier is prepared by the display-frame coordinator from the current
logical pointer position or the focused input owner's prepared caret and clip, admitted
window metrics, and reduced-motion state. Caret mode uses the existing text-input target
resolver, so it follows only an eligible focused mutable input and hides when the caret
is clipped or its owner is retired; it never falls back to the pointer. The renderer
receives only that bounded presentation descriptor; it does not alter UI geometry,
pointer routing, hit testing, text editing, or semantic publication.

When enabled, SDL GPU samples the resolved scene target into the acquired swapchain
image in one final composition pass. The pass draws the ordinary scene plus the
magnified lens and source indicator, without rerunning world or UI drawing. When
disabled, the existing direct scene-to-swapchain blit remains the presentation path.
Capture continues to read the scene target before this final pass, so screenshots and
GIF frames are not magnified. The lens has no CPU readback path and owns no per-frame
image allocation.

One ordering dependency is especially useful when investigating UI bugs: splitters and
window metrics update before panel regions and Dynview tracking; interaction uses those
regions; then simulation and Dynview preparation run; finally layout-dependent
Presentation scrolling and selection use the resulting layout. A symptom that appears
one frame late often means a producer and consumer are on opposite sides of this
boundary.

## Layout And Panel Composition

`Ui_Regions` is the shared spatial vocabulary for the application. The region calculator
derives the world and application panels from the current logical window extent and
split intent. These regions are consumed by input hit testing, viewport fitting, content
tracking, clipping, and drawing—not only by panel painting.

```mermaid
flowchart TB
    Preference[Layout preference and live window metrics] --> Resolve[Resolve landscape or portrait]
    Split[Splitter intent] --> Compute[Clamp splits and compute regions]
    Resolve --> Compute
    Compute --> Regions[World, View, and accordion regions]
    Regions --> World[World viewport and controls]
    Regions --> View[Presentation or Terminal surface]
    Regions --> Accordion[Active application section]
    Regions --> Input[Hit testing, focus bounds, and clips]
```

The two layouts arrange those same application concerns differently:

```mermaid
flowchart TB
    subgraph Landscape
        LWorld[World]
        LView[Presentation or Terminal]
        LAccordion[Library, Sharing, or Settings]
        LWorld --- LView
        LWorld --- LAccordion
        LView --- LAccordion
    end
    subgraph Portrait
        PWorld[World]
        PAccordion[View, Library, Sharing, or Settings]
        PWorld --> PAccordion
    end
```

In landscape, the world and View share the left side while the accordion fills the right.
In portrait, the world occupies the upper region and View becomes an accordion section
alongside Library, Sharing, and Settings. The application keeps separate layout intent
for the two modes; changing orientation need not destroy the other mode's split and
section choice.

The tabbed sidebar (`accordion`) has one logically active section. During an animated
transition, an opaque backdrop hides outgoing body content while the selected pane and
its header reveal upward over the settled header and the bottom tab bar's selection
indicator slides; pointer and wheel input are clipped to the revealed region.

Useful layout entry points:

| Question | Owning source |
| --- | --- |
| How are regions derived and validated? | [`layout/regions/layout.odin`](../../../src/view/ui/layout/regions/layout.odin) |
| How are splitter interactions and ratios handled? | [`layout/splitter/`](../../../src/view/ui/layout/splitter/) |
| How are accordion sections and reveal clips prepared? | [`layout/accordion/`](../../../src/view/ui/layout/accordion/) |
| Where do those regions feed viewport and Dynview layout? | [`geometry.odin`](../../../src/view/ui/geometry.odin) |
| Where is composition selected and drawn? | [`composition.odin`](../../../src/view/ui/composition.odin), [`ui.odin`](../../../src/view/ui/ui.odin) |

When changing a region, follow all of its consumers. A split change can affect world
projection, presentation wrapping, Terminal geometry, pointer routing, accessibility
bounds, and the source area used for GIF capture.

### Surface Elevation

UI surface elevation is a shared visual policy: docked panels, floating animation
controls, and transient overlays use low, medium, and high presets. The policy lives
in [`theme/elevation.odin`](../../../src/view/ui/theme/elevation.odin); the UI adapter
and bounded native mesh are owned by
[`surface_shadow.odin`](../../../src/view/ui/widgets/surface_shadow.odin) and
[`draw_shadow.odin`](../../../src/view/native/draw_shadow.odin). Apply a shadow at the
owning container's draw site immediately before its surface; shadows do not change
layout, clipping, or hit geometry.

## Input, Capture, And Focus

Device events are polled once and translated into an `Input_Frame`. UI routing turns
that frame into focused copies for the owners that need it. Filtering matters: a
pointer press intended for a splitter or popup should not also activate an accordion
child or the drawing world.

```mermaid
flowchart LR
    Raw[One portable input frame] --> Popup[Context menu arbitration]
    Popup --> Geometry[Current regions and visible clips]
    Geometry --> Router[Resolve hover, capture, focus, and wheel]
    Router --> Controls[Accordion and control input]
    Router --> Terminal[Terminal input copy]
    Router --> Presentation[Presentation input copy]
    Controls --> Commit[Commit actions before drawing]
    Terminal --> Commit
    Presentation --> Commit
    Commit --> Semantics[Publish current semantic snapshot]
    Semantics --> Draw[Draw prepared state]
```

The route is not a generic broadcast. Top-level hit testing chooses the visible
target; surface-specific filters then preserve only the input facts that surface may
consume. Existing capture takes precedence over current hover so a drag or release
does not jump to whichever control happens to be under the pointer now.

### Opt-In Hover Focus

The persisted Accessibility preference `interface.hover_focus` defaults off. When
enabled, the UI applies pointer-origin logical focus after the current frame has
registered and validated its semantic controls. The routed top-level surface and
reverse registration order resolve the topmost focusable control; its visible bounds
and clip must contain the pointer, and disabled topmost controls do not pass focus
through to lower controls.

The rule runs only on pointer movement. It does not activate controls or change input
caret and selection state, and it does not pull focus back from keyboard traversal
while the pointer is stationary. Pointer capture, window-focus loss, context menus,
and the Library membership popup remain with their current owner-specific routing.
See the [Accessibility guide](Accessibility.md#opt-in-hover-focus) for user-facing
behavior and scope.

### World Animation Controls

All world controls share the prepared icon-button path and viewport-relative styling.

| Position | Controls | Availability |
| --- | --- | --- |
| Top right | Borderless eye / crossed-out eye | Available even with the overlay hidden |
| Bottom left | Restart, pause/resume, and fast-forward rate | Expanded animation overlay |
| Bottom right | Favorites star | Eligible selected animation |
| Beside the star | Collection ellipsis | Eligible selection with custom collections |

The optional plain-text exercise header occupies the upper-left world overlay. Its
preview is measured using the current board width and text scale; disclosure appears
only when the full source wraps beyond the preview. Expansion is capped at one-third
of board height and uses an internal scroll container whose offset is clamped when
geometry changes. The close button dismisses the header; the eye hides and reveals it
with the other animation controls while preserving its prompt and disclosure state.
Visible header press, wheel, and scrollbar capture are resolved before world tools and
Terminal scrollback; its accessible prompt exposes the full text and scroll action,
alongside semantic disclosure and close buttons. See
[Terminal Architecture](TerminalArchitecture.md#euclidrepl-and-tick-streams) for the
Julia API and ownership boundary.

A committed animation selection clears the prior header and invalidates requests issued
before that transition; a restart preserves its prompt, disclosure, and scroll offset.
The next prepared geometry clamps the retained offset to the rebuilt viewport. The
[exercise-header lifecycle acceptance](../../../tools/scenarios/exercises/exercise-header-lifecycle-acceptance.jsonl)
checks replacement, dismissal, restart, navigation, capture, and allocation cleanup.

The star reads accepted placement state and submits edits through the serialized
user-data save flow. Re-adding a favorite creates a fresh placement without resetting
playback. Both control boxes share insets, padding, background, and border.

The eye has no permanent backing frame or border; keyboard focus still has its
ordinary visible outline. It hides both bottom frames and closes the membership
popup. Hidden controls do not draw, intercept input, offer tooltips, participate
in traversal, or appear in native accessibility. Focus owned by those controls or
the popup moves to the eye. Hiding does not pause playback or change the selected
animation. Visibility starts expanded and survives selection/reload for the session.
Recording suppresses even the eye, without overwriting the session choice.

Fast-forward cycles **1x, 2x, 4x** in one ordinary icon-sized button. At 1x its
fast-forward glyph is crossed out; at 2x and 4x a small circular badge containing
**2** or **4** overlays the glyph's bottom-right. There is no separate rate text.
Its accessible label describes the current rate and next action. Changing rate
while paused does not resume; restart and selection retain the rate. Only selected
animation authored time accelerates: native simulation, global Julia maintenance,
UI effects, reset cooldown, and Terminal attachment playback do not.

GIF capture overrides effective playback to **1x** while Armed, Recording, or
Finalizing, and also while a save request is waiting for its fixed step. The
visible rate control is disabled during that override. The session choice is
retained, so completion, cancellation, and errors restore it without a separate
save/restore mutation. Recording waits for accelerated outstanding work to retire
before admitting a clean cycle boundary.

### Collection Membership Popup

**Add to collections** lists custom destinations—including empty ones—in Library
order. Checkboxes read accepted membership; rejected edits never change their checks.
The popup retains a thin outer border. Destination rows show the stronger focus ring
only for keyboard/native focus, not pointer opening or clicking; keyboard navigation
restores it without changing membership.

| Interaction | Behavior |
| --- | --- |
| Toggle | Keeps the popup open for further edits |
| Wheel, scrollbar, keyboard traversal | Scrolls or reveals destination rows |
| Escape | Dismisses and restores ellipsis focus |
| Outside click | Dismisses without stealing the new target |
| Window focus loss | Dismisses |
| Selection, generation, window/anchor, or recording change | Invalidates the opening context rather than retargeting |

Checking appends a fresh root placement. Unchecking resolves the exact qualified
placement, including inside stored groups. Re-adding restores canonical naming and
appends with a new UUID.

Ownership and ordering safeguards:

- Display-owned TLSF ordering capacity is reused across frames and openings.
- Names and checks are borrowed from accepted data, not a second membership model.
- Native toggles commit before Library preparation borrows projection rows; immediate
  dismissal cannot discard an admitted toggle.
- Held activation captures only its keyboard transaction and correlated text.
  Unrelated editor text remains available after dismissal.
- Caller-owned popup routing buffers live through all frame input consumption.

Custom placements share Favorites' naming, ordering, playback, unavailable-target,
keyboard, and drawer behavior. Stored group hierarchy is retained; group authoring
remains outside this UI.

### Collection Heads And Editing

Collections and Favorites start collapsed. Session expansion survives search filtering
and temporary emptiness; branch expansion is independent of drawer disclosure.
Search remains catalogue-only.

| Head | Visibility and editing |
| --- | --- |
| Collections root | Always visible; selection exposes the localized create (`+`) control |
| Favorites | Hidden when empty; otherwise precedes custom heads; excluded from head naming and ordering |
| Custom collection | Visible when empty; supports naming, adjacent moves, and guarded deletion |

Pointer, keyboard, and native creation share
[`collections.odin`](../../../src/view/ui/library/collections.odin). Creation appends
a durable empty `New Collection`, expands Collections, selects its UUID, and opens its
drawer without changing playback. Duplicate names are valid.

The single typed editor in
[`entry_name.odin`](../../../src/view/ui/library/entry_name.odin) serves heads and
placements. Head names are mandatory; invalid or rejected edits retain a dirty draft
without clearing the accepted label. Adjacent head moves reuse Favorites' responsive
layout and motion.

### Guarded Collection Deletion

The second-row **Delete collection** control uses one pointer/keyboard/native guard:

1. First activation arms a UUID- and generation-scoped **Confirm delete** warning:
   red outline plus a short row/drawer shake.
2. Every activation restarts a 0.5-second quiet interval. Confirmation must occur
   strictly after its boundary; SDL multi-click presses cannot confirm, even if their
   release arrives later.
3. Confirmation flushes naming, removes the owned subtree, retires its editor/controls,
   and repairs tree focus without changing playback.

Reduced motion preserves warning text and outline but suppresses translation.
Closing the drawer, changing selection/context, reload, or retirement disarms the warning.

Saved recordings use the World Board Star and collection membership popup like
other animations. Their last placement requires a permanent-delete confirmation;
see [saved_recording.odin](../../../src/view/ui/overlay/saved_recording.odin).

### Collection Acceptance And Scenario Addresses

Scenario targets resolve UUIDs, never display names—even when names are duplicated.
`selected_collection` resolves the selected custom UUID; `first_collection` and
`last_collection` resolve custom order endpoints.

| Scenario | Coverage |
| --- | --- |
| [Empty collections](../../../tools/scenarios/library/collections/empty-collections-acceptance.jsonl) | Keyboard/pointer creation, empty disclosure, save, reload, and independent restart |
| [Head editing](../../../tools/scenarios/library/collections/collection-heads-acceptance.jsonl) | Submit/blur naming, repeated/reversed moves, playback preservation, portrait restart, and durable UUID/order comparison |
| [Guarded deletion](../../../tools/scenarios/library/collections/collection-delete-acceptance.jsonl) | Pointer arming, rapid native rejection, disarm/reopen, keyboard/reduced-motion confirmation, final-head focus repair, and SQL absence after restart |
| [Membership](../../../tools/scenarios/library/collections/collection-membership-acceptance.jsonl) | Independent checks/aliases, moves, remove/re-add, Favorites independence, reload, SQL readback, and portrait restoration |

Creation uses `create_focus`, `create_press`, and `create_release` on `collections`;
its semantic focus name is `library_create_collection`.

Deletion uses `delete_focus`, `delete_activate`, `delete_press`, and `delete_release`
on a published custom head. Its semantic focus name is `library_delete_collection`;
`collection_delete_ready` observes the guard's quiet boundary.

### Settings Telemetry And Save Feedback

Display-owned telemetry continuously samples rendered world Dust/Trail peaks and total
live UI Dust, even with Settings closed or simulation paused.

- All three counts publish together every five seconds.
- Counts stay zero until the first interval completes, then retain the previous
  interval's maxima.
- The interval note applies only to particles; Julia animation entries are a live count.
- UI Dust has no separate control; reduced motion remains its user-facing policy.

The shared preference/collection save line reports:

| State | Meaning |
| --- | --- |
| Pending | Accepted edits await commit |
| Saving | A worker transaction is active |
| Saved | No queued edits or unresolved failure remain |
| Failed | Writes are exhausted or unrecoverable |
| Unavailable | Storage is missing or unwritable |

Retries retain failure feedback until a committed batch covers the failed revision.
The Settings header keeps an error dot while failure or unavailable storage persists;
its accessible value exposes the localized error without replacing the label.
Opening Settings does not clear it. Recovery removes the dot; unavailable storage
retains it and updates its accessible description.

### Hover Feedback

The world controls use a subtle, low-alpha rounded hover highlight matching the existing
row feedback. A non-overlapping triangle fan keeps its translucent fill uniform.
It is visual-only: button hit rectangles, press state, focus behavior, and
the Favorites gold checked fill remain unchanged.

### Focus, Capture, And Event Debugging

Three concepts are easy to conflate:

| Concept | Meaning | Owner |
| --- | --- | --- |
| Hover target | Topmost control or surface under the current pointer sample | UI interaction router |
| Press capture | One pointer transaction that keeps ownership through movement and release | Shared `Ui_Press_Owner_State` |
| Semantic focus | Persistent logical focus and addressed keyboard/accessibility actions | Semantic focus state |

Terminal protocol mouse capture is a fourth, separate mechanism. A Terminal child may
own mouse behavior inside the terminal emulator while the UI still routes the overall
surface. Avoid adding a single "focused" or "captured" boolean to stand in for all four
concepts.

Keyboard traversal and semantic actions operate on a prepared snapshot of visible
controls. That snapshot carries stable identities, roles, bounds, clips, labels, and
available actions; owners publish the snapshot after preparing controls. Accessibility
adapters consume the semantic model through their own display-owned boundary. For
platform capabilities and limitations, see the [Accessibility guide](Accessibility.md).

Follow this path when debugging an event that disappears or reaches the wrong place:

1. Check event translation and the single-poll contract in [`src/view/input/`](../../../src/view/input/).
2. Inspect top-level hover, capture, and wheel arbitration in [`interaction.odin`](../../../src/view/ui/interaction.odin).
3. Check focused frame copies and control ordering in [`controls.odin`](../../../src/view/ui/controls.odin).
4. Follow the target owner: a widget, Library, Presentation, or the Terminal facade.
5. Check semantic registration separately if pointer behavior works but keyboard or
   accessibility behavior does not.

## Normal-Mode Contrast

The stock normal presentation targets at least **4.5:1 for enabled informational
text** and **3:1 for essential control boundaries, glyphs, and state indicators**.
These are WCAG 2.2 AA-informed contrast thresholds, not a claim of full WCAG
conformance. Ordinary 16-logical-pixel text does not use the large-text exception.
Evaluate alpha layers after compositing on the renderer's UNORM scene target,
then apply the WCAG sRGB relative-luminance formula; do not round a failing ratio
up to the threshold.

The [UI palette](../../../src/view/ui/theme/palette.odin) separates decorative
borders from essential control boundaries and selection roles. Keep ordinary
warm text and dark backgrounds where they already pass. Do not reuse the faint
decorative border as selected-text backing or as the only visible checkbox,
input, scrollbar, or other essential control indicator.

| Stock pair or state | Nominal contrast |
| --- | --- |
| Ordinary text on burgundy / dark panel | 5.05:1 / 6.38:1 |
| Selected Library row: warm `#C7AEB3` on drawer rose `#563742` | 5.01:1 |
| Selected input, GIF timing, or active animation glyph: dark on muted rose | 6.38:1 |
| Essential control outline on burgundy / dark panel | 3.28:1 / 4.15:1 |
| Terminal package / shell prompt on dark panel | 6.47:1 / 6.23:1 |
| Terminal completion preview on dark panel | 4.70:1 |
| Terminal and default presentation selected text / selection fill against dark panel | 5.55:1 / 3.17:1 |
| Fully shown blue splitter feedback against burgundy | 3.38:1 |

These are source-color ratios, not measurements of antialiased glyph-edge pixels.
The [contrast tests](../../../src/view/ui/contrast_test.odin) cover production
colors and composited states. Draw-encoder tests and rendered scenarios separately
check that the intended colors actually reach the draw paths. Explorer Standard and
Increased captures, selected/unselected Julia rows, and compact/narrow layouts are
covered by the [history explorer acceptance](../../../tools/scenarios/terminal/history/terminal-history-explorer-acceptance.jsonl)
and [layout scenario](../../../tools/scenarios/terminal/history/explorer-layouts.jsonl).

Selection, keyboard focus, and pressing have independent meanings. Selected rows
keep their drawer-rose fill when focus leaves; labels, disclosures, and action
glyphs must use a foreground that matches their actual backing. Keyboard focus
uses light and dark edges so it remains visible on selected and unselected fills.
Editable selection clips full shaped runs rather than reshaping selected
substrings. Presentation selection uses the Terminal's opaque blue-gray `#5A6A7C`
fill and white selected stock text, including prose, math glyphs and rules, and
plain-text fallback. It clips repainting to the existing selection fragments without
reshaping, mutating semantic caches, or contributing selection ink to presentation
effects. Explicit authored colors remain unchanged (even if they match the ordinary
text color); their contrast against selection is not guaranteed. No selection outline
is drawn. Splitters preserve their blue,
hover-only feedback and existing fade; no permanent splitter stripe is introduced.

Julia/StyledStrings owns syntax highlighting in both modes, including stock
comments, keywords, syntax-error faces, `faces.toml`, and environment customizations.
Euclid neither installs replacement faces nor rehighlights when contrast changes.
Resolved syntax colors are not part of the application's contrast guarantee.
Completion previews remain application-owned and have a dotted underline as well
as a distinct, readable foreground.

Terminal History Explorer uses its own selected backing role so application-owned
fallback text, query selection, age, status, hints, and preview messages keep
the enabled-text target without changing shared Terminal selection colors. Its
circle markers stay in a source-independent gutter: small circles for ordinary
rows and a larger, accented open circle for the current row. Julia is implicit in
the list; other modes use a prompt-colored grid symbol, expanding to a dark name
on a mode-colored badge when current. Badge lettering meets the enabled-text
target, while compact symbols and the current-row marker meet the essential
indicator target. Arbitrary Julia syntax faces retain the syntax-color exception.
The recall/cancel hints interrupt the preview's bottom outline, right-aligned on
an opaque panel backing rather than consuming a separate footer row. The preview
uses remaining fractional height, avoiding unused space below that footer.

Scope and exceptions:

- Disabled labels remain readable but subdued; inactive controls are exempt from
  the numerical pass/fail target and remain unavailable to input.
- Decorative panel borders, separators, shadows, and animation fade endpoints are
  not essential control boundaries. Do not brighten them indiscriminately.
- Authored presentation/animation colors, arbitrary Terminal output, explicit
  backgrounds, indexed/direct colors, OSC palette changes, and all Julia syntax
  theme colors are preserved, not automatically contrast-corrected.
- Default Dynview prose/math and fallback text remain in scope. Their owning style
  package must not import the UI theme; update its style revision if defaults change.
- Font sizing remains separate work.

## Increased Contrast

Settings exposes a persisted **Increased contrast** checkbox. Effective policy is
the manual request OR the last successfully acquired system request; an unchecked
checkbox does not disable a system request. The localized system-active note has
its own accessible static-text node. Only manual intent is saved.

The [appearance roles](../../../src/view/ui/theme/appearance.odin) are immutable,
display-selected tables borrowed for one frame. Native drawing does not interpret
or remap RGB values. Default Dynview prose, math, rules, and fallback text resolve
roles at draw time; geometry, semantic caches, authored colors, and layout stay
unchanged. Terminal live and retained app-authored prefixes have explicit ownership
markers, so they can update without recoloring identical arbitrary output. Explicit
OSC foreground/cursor overrides take precedence until their corresponding reset.

Enabled application-owned informational text targets **7:1**, including composited
hover/selected states, prompts, completion previews, and selection lettering.
Essential control outlines retain the **3:1** target. Disabled controls, authored
content, Julia syntax colors, and arbitrary terminal output retain the exceptions
above. These targets are not a claim of full accessibility conformance.

History Explorer uses application text against its local `#2C2C2C` selection
backing in both modes. Its source-independent current-row marker remains legible
even when custom syntax backgrounds obscure the selected fill.

| Increased pair | Nominal contrast |
| --- | --- |
| Warm `#D6BFC3` on unchanged burgundy / dark panel | 8.00:1 / 10.13:1 |
| Selected tree `#E8D2D6` on unchanged drawer rose `#563742` | 7.24:1 |
| Selected Terminal/Dynview white on blue-gray `#4A5868` | 7.27:1 |

The darker text-selection fill is an explicit trade-off: its distinction from the
dark panel is approximately 2.42:1, not 3:1. A single uniform fill cannot reach both
3:1 against that panel and 7:1 with white lettering. The selected-text target takes
precedence here; no outline, panel redesign, or change to Standard selection is
introduced. Tree selection likewise retains the exact existing drawer fill.
Splitters keep their original blue hover-only behavior in both modes.

Native preference acquisition belongs to
[the SDL contrast boundary](../../../src/view/native/sdl_contrast.odin): Windows
uses `SPI_GETHIGHCONTRAST`, macOS uses `NSWorkspace`'s increased-contrast request,
and Linux optionally reads the appearance portal's `contrast` key. Linux desktop
service work runs off the display thread, with a bounded request and joined teardown.
Queries refresh on reactivation and every five seconds. Unsupported services and
failed queries are reported separately and retain the last successful request.
This follows a system accessibility request, not the operating system's palette.

## Choose A Route By Task

### A particular panel or feature

The application-level panel composition is in
[`ui.odin`](../../../src/view/ui/ui.odin) and
[`composition.odin`](../../../src/view/ui/composition.odin). The selected section owns
its interaction and domain-specific controls:

| Task | Start here | Deeper owner |
| --- | --- | --- |
| Search and browse animations | [`library/`](../../../src/view/ui/library/) | Content service at [`src/view/content/`](../../../src/view/content/) |
| Change application settings | [`settings/`](../../../src/view/ui/settings/) | Typed settings at [`src/settings/`](../../../src/settings/) |
| Configure or start a GIF | [`gif/`](../../../src/view/ui/gif/) | Capture policy at [`src/view/capture/`](../../../src/view/capture/) |
| Show authored animation text | [`presentation/`](../../../src/view/ui/presentation/) | Dynview compiler and [`src/dynview/`](../../../src/dynview/) |
| Transition accepted Dynview changes | [`src/view/presentation/`](../../../src/view/presentation/) | UI dust model in [`src/particles/ui_dust/`](../../../src/particles/ui_dust/) |
| Use the interactive Terminal | [`terminal/`](../../../src/view/ui/terminal/) | [Terminal Architecture](TerminalArchitecture.md) |
| Refresh or pause/play an animation | [`animation/`](../../../src/view/ui/animation/) | Animation policy and bridge |
| Tooltip or context menu | [`overlay/`](../../../src/view/ui/overlay/) | UI routing and display input |

The general UI composes the panels; it does not own all their data. For example,
Library search results originate in the content service, Terminal state belongs to its
session subsystem, and GIF capture phase belongs to capture policy. Follow a feature
past its panel adapter to the state owner before changing persistence, threading, or
lifecycle.

### Reusable controls and scrolling

The [widget layer](#widgets-shared-interaction-building-blocks) provides shared
geometry and interaction mechanics. Panel owners apply those results to settings,
search, scroll offsets, or capture configuration. This keeps a button or slider from
importing the application coordinator merely to implement a press.

Scroll containers combine content extent, viewport geometry, wheel routing, scrollbar
capture, and clipping. They are shared by the tree and text surfaces, but the content
and scroll state stay with their respective owners. Start at
[`widgets/scroll.odin`](../../../src/view/ui/widgets/scroll.odin); then trace the caller
in `library/`, `presentation/`, or the Terminal facade.

Treeview contracts and primitives live in
[`widgets/treeview/`](../../../src/view/ui/widgets/treeview/). The Library continues to
own its production tree preparation, motion, and draw integration; do not assume the
primitive package is the sole owner of the Library tree.

### Text, fonts, and localization

Several kinds of text appear in the interface, and their ownership differs:

| Text kind | Examples | Route |
| --- | --- | --- |
| Shell labels | Accordion headers, control labels, accessible names | [`src/view/messages/`](../../../src/view/messages/) and [Localization And Editions](Localization.md) |
| Authored View content | Animation prose and mathematics | [`presentation/`](../../../src/view/ui/presentation/), [`src/dynview/`](../../../src/dynview/), [LaTeX Support](LaTeXSupport.md) |
| Terminal cells and prompt | Interactive Julia or shell output | [`src/view/terminal/`](../../../src/view/terminal/) and [Terminal Architecture](TerminalArchitecture.md) |
| Glyph preparation and shaping | Font faces, glyph residency, shaping identity | [`src/view/font/`](../../../src/view/font/) and [Font Rasterization](FontRasterization.md) |

UI text measurement and drawing helpers live under
[`text/`](../../../src/view/ui/text/); common palette and visual metrics live under
[`theme/`](../../../src/view/ui/theme/). These helpers route text to the right font
capability but do not make all text sources share a lifetime.

### Control-size geometry

The persisted `interface.control_size_percent` preference is independent of
`interface.text_size_percent`. Its 100%-200% range uses 25-point steps and defaults
to 100%. Shared metric helpers in
[`theme/metrics.odin`](../../../src/view/ui/theme/metrics.odin) distinguish geometry
that follows the control-size preference alone from existing geometry that must retain
a text-size minimum. Font selection remains tied to text size; authored animation
content does not consume the control-size preference.

Each UI owner prepares the resulting geometry once for rendering, pointer admission,
and semantic publication. This includes the larger hit bounds for splitters and
scrollbars, and the reflow or retained scrolling needed by panels with enlarged
controls. Do not apply the effective text/control scale indiscriminately: fixed target
metrics must preserve their 100% geometry at every text-size setting, while controls
whose layout already followed text size must retain that minimum.

### Capture and the rendered frame

The **Sharing** accordion contains bold **Save PNG** and **Save GIF** subsections,
in that order. Both use the shared selectable, read-only saved-path textbox.
The Sharing panel scrolls independently in short viewports, preserving scaled control
geometry and semantic clipping.

Save PNG queues one request for the next eligible presented frame without changing
playback, including when paused or holding the completed figure. It saves only the
animation/world area with its opaque background, at current physical-pixel resolution.
PNG ignores GIF scale and cadence settings. Requested or active GIF work disables PNG.
The last successful PNG path remains visible during later saves and failures.

PNG uses the prepared frame's sealed world-command prefix, replayed into temporary
native targets before CPU readback. This excludes controls and all UI overlays without
hiding anything on screen or running simulation twice. Target sampling and transforms
match the visible frame; crop edges round outward like the renderer's scissor edges.
The magnifier is not included. Ordinary application screenshots and GIF capture retain
their existing sources.

PNG files use timestamped `Euclid_*.png` names under `pngs`, beside the existing `gifs`
folder. Both formats try Pictures, user-data, cache, then temporary-directory locations.
The file is encoded into a reserved sibling temporary path and published only after
success; failures do not replace the displayed successful path.

The GIF controls are ordinary UI; capture is not. The capture subsystem owns phase,
timing, framebuffer acquisition, normalization, and encoding. The current GIF source is
the world/view region, not the surrounding UI. The distinction is visible in the path:

```mermaid
flowchart LR
    Panel[GIF controls] --> Request[Capture request and options]
    Request --> Policy[Capture owner validates phase and source]
    Policy --> Present[Display presents world and UI]
    Present --> Readback[Capture source framebuffer region]
    Readback --> Normalize[Crop and normalize frame]
    Normalize --> Encoder[Stage pixels with timing]
    Encoder --> File[Publish encoded GIF]
```

Start at [`gif_panel.odin`](../../../src/view/ui/gif/gif_panel.odin) for the UI and
[`gif.odin`](../../../src/view/capture/gif.odin) for policy. Readback and native encoding
are under [`src/view/capture/backend/`](../../../src/view/capture/backend/). Splitter
changes can be locked while capture framing is active, so layout and capture must be
considered together.

[`sharing_panel.odin`](../../../src/view/ui/sharing/sharing_panel.odin) composes both
sections; [`png.odin`](../../../src/view/capture/png.odin) owns one-shot PNG publication.

### Startup presentation

Before normal view resources are ready,
[`loading.odin`](../../../src/view/loading.odin) draws a lightweight startup
presentation. [`startup_outline.odin`](../../../src/view/startup/startup_outline.odin)
derives its fixed geometry from the normal layout helpers, but does not depend on
initialized fonts or ordinary panel runtime state. It is a separate startup route, not
the first normal UI frame.

## Changing The UI

Use this as an investigation path, not a checklist that replaces local code and tests:

| Change | Inspect together |
| --- | --- |
| Add or move a panel | `ui.odin`, `composition.odin`, accordion descriptors/layout, active-panel preparation, draw dispatch, semantic labels |
| Change a split or orientation | region calculation, splitter intent, world viewport fit, Dynview tracking, Terminal geometry, capture framing |
| Add a widget interaction | widget preparation, stable identity, routed input copy, owner state update, semantic registration, focused tests |
| Change keyboard or accessibility behavior | semantic snapshot registration, focus reconciliation, event claiming, platform adapter behavior |
| Change displayed text | source owner (shell message, Dynview, Terminal), font capability, clipping/scrolling, and generation lifetime |
| Change GIF interaction | GIF panel, capture status/policy, framebuffer source, splitter lock, shutdown path |

Relevant tests:

| Concern | Useful tests |
| --- | --- |
| Region, interaction routing, widgets, and scrolling | [`ui_test.odin`](../../../src/view/ui/ui_test.odin) |
| Semantic focus | [`focus_test.odin`](../../../src/view/ui/focus_test.odin) |
| Accordion and tree transitions | [`accordion_transition_test.odin`](../../../src/view/ui/accordion_transition_test.odin), [`tree_transition_test.odin`](../../../src/view/ui/tree_transition_test.odin) |
| Dynview selection and text helpers | [`selection_test.odin`](../../../src/view/ui/dynview/selection_test.odin), [`text_test.odin`](../../../src/view/ui/text/text_test.odin) |
| Portable input behavior | [`input_test.odin`](../../../src/view/input/input_test.odin) |
| Framebuffer capture mechanics | [`framebuffer_test.odin`](../../../src/view/capture/framebuffer_test.odin) |

Scenario evidence is useful when correctness depends on frame ordering, interaction
commit, capture, or shutdown. See [Testing Strategy](TestingStrategy.md) for selecting
the appropriate evidence; a screenshot alone does not establish that an interaction
completed successfully.

## Boundaries Worth Keeping In Mind

- Poll device input once per frame; route copies rather than letting each panel repoll.
- Keep pointer hover, press capture, semantic focus, and Terminal protocol capture
  distinct.
- Let layout prepare geometry shared by hit testing, clipping, content layout, and draw.
- Keep persistent state with the subsystem whose lifetime it describes.
- Let reusable widgets return interaction results; let panel owners apply policy.
- Commit actions before drawing; the encoder consumes prepared state.
- Join worker-produced data before the display consumes or publishes it.

This guide is a map into the current system, not a second implementation specification.
For normative code practices use [Coding Standards](CodingStandards.md); for the
application-wide ownership model use [Architecture Summary](ArchitectureSummary.md).
