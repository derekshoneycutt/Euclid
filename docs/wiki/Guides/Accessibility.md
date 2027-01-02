# Accessibility

## Status and Product Claim

Last consolidated: 2026-09-30.

Euclid provides a scope-limited native accessibility projection for its application
shell and sidebar. Linux defaults to the direct Odin/GIO AT-SPI provider; macOS and
Windows retain AccessKit C 0.23.1. Linux can explicitly roll back to AccessKit.
The supported surface
is the ordinary controls, Library Search, Library Tree, and content-free context-menu
entry points described in this guide.
All three platforms consume the same semantic publication, identity, validation, and
display-thread action model. Their native adapters differ in some observable states and
operable actions, so this is a version-qualified cross-platform implementation, not a
claim of identical native API behavior.

Euclid does **not** currently claim whole-application accessibility. In particular:

- Dynview, including mathematical and document content, is excluded.
- Terminal content, input, history, and live output are excluded.
- The drawing surface and animation geometry are excluded.
- Exact screen-reader speech, announcement timing, and navigation parity are not
  guaranteed.

The current defensible product claim is:

> Euclid exposes its application shell and sidebar controls, Search, and Tree through
> native accessibility APIs on Linux, macOS, and Windows, subject to the platform and
> provider limitations recorded here. Dynview, Terminal, and drawing content are not
> exposed.

On Linux, `EUCLID_ACCESSIBILITY_PROVIDER=accesskit` selects the rollback provider
for that process; `gio` explicitly selects the direct provider. Unset or invalid
values use GIO. The direct provider uses `AT_SPI_BUS_ADDRESS` when set; otherwise
its GIO worker asks `org.a11y.Bus.GetAddress` on the standard session bus. A
failed provider does not switch to a second export within the same session.

In particular, AccessKit is simultaneously great and disappointing across the different
platforms here. A strong start is provided, but a lot of work is needed, some of it
with serious question to AccessKit, forking it, and so on. A defensible start was
initiated here, such that we can proceed. This is mostly exasperated details about that
simultaneous success and failure leading to the current state.

This document is a work in progress. Unlike other guides for this project, this includes
several technical details and historical records for re-evaluation upon returning to this
part of the project. Accessibility is currently a massive work-in-progress for Euclid,
and limitations in AccessKit complicate what we want to document at the current stage.

## Construction Playback And Particles

Pause/Resume holds authored construction while loose dust, independent presentation
effects and already-admitted reveals continue. It does not advance tools, authored
phases or curve frontiers. While paused, fast-forward offers **Show completed figure**
with an end-stop badge instead of changing the remembered 1x/2x/4x speed. Play from the
completed form disperses it and starts again. Restart always starts ordinary playback.

Two independent saved Settings checkboxes control this behavior:

- **Enable particle effects** (`interface.enable_particle_effects`, default on).
  Turning it off immediately clears world and presentation particles and resolves
  their reveals into readable ink. Capacity and GPU-instancing choices are retained.
  Turning it back on permits future effects without replaying old ones.
- **Open completed animations** (`animation.open_completed`, default
  off). Applies to subsequent catalog selections, not the current construction or
  Terminal. The initial incomplete geometry/tools are not presented while the
  completed form is prepared. Play starts construction at the remembered speed.

Reduced interface motion and drawing sound remain separate preferences. Pending
completion is not success: the held scene remains until transactional publication;
failure leaves it held with localized transport help and correlated diagnostics.

## Scope

### Included Surface

The shared projection supports:

- a synthetic application root and ordered visible hierarchy;
- buttons, including Restart and Pause/Resume;
- checkboxes, including Display FPS;
- numeric sliders and splitters;
- accordion headers and their currently expanded panels;
- Save GIF controls and bounded status text;
- Library Search as editable text with placeholder, caret, and selection facts;
- the Library Tree and TreeItems, including levels, set position, active descendant,
  selection, filtering, expansion facts, and identity retirement;
- Search-to-Tree and accordion-to-panel control relations;
- named Presentation and Terminal panes with Focus and Show Context Menu actions,
  plus their transient Menu and MenuItem children;
- logical focus, host-window focus, clipped bounds, display scale, enabled, checked,
  selected, expanded, and busy facts where the native adapter exposes them;
- activation, toggle, increment, decrement, range mutation, text replacement, text
  selection, Tree selection, expansion/collapse, and scrolling where the native adapter
  dispatches the corresponding operation; and
- clean provider startup, repeated sessions, stale-target rejection, and teardown.

Collapsed accordion content is intentionally absent from the native tree. Euclid starts
with Library active. Settings or Save GIF controls become discoverable only after their
accordion is expanded and a native client refreshes its view if necessary.

Accordion selection and expanded state change immediately, independently of the
180 ms visual height transition. Outgoing panels may remain briefly rendered through
a shrinking scissor but do not publish operable children. Selected child semantic
bounds use the same reveal clip as drawing; unrevealed controls are not keyboard
traversal candidates. Header focus remains responsive and selection does not synthesize
child focus. Portrait View retains ordinary logical hiding and Terminal focus-out.

The Settings checkbox **Reduce interface motion** persists `interface.reduce_motion`
and applies to interface transitions only. A supported platform request also disables
motion and cannot be overridden by unchecking the box. See the UI guide's
[panel and feature route](UiSystem.md#a-particular-panel-or-feature)
for native sources, refresh frequency,
unavailable desktops, and failure behavior. Screen-reader adapter admission is not
required for this policy.

Tree branch transitions use the same 180 ms reduced-motion policy. Logical collapse
immediately removes closing descendants from the operable tree even while their clipped
visual tails remain. Incoming item bounds share prepared reveal geometry; unrevealed
items are not focus candidates and advertise no actions. Logical ancestor records remain
available to preserve hierarchy. Keyboard or addressed focus settles the ancestor path
needed to reach a child, without waiting for unrelated branch motion.
Search and programmatic reveal remain immediate, and the tree retains one Tab stop,
stable item UUIDs, and ordinary expansion/selection semantics.

The selected Favorites placement exposes a localized "Actions for {name}" disclosure
button and an attached actions panel, separate from tree branch expansion. The
panel extends the selected row's background across its full width, with distinct
borderless action-button fills even at rest and when disabled. Enabled
actions retain pointer feedback and visible keyboard-focus outlines. The
ellipsis disclosure inverts its fill and dots while open; the collapsed appearance
is unchanged. Its explicit
Tab stops follow the tree: disclosure, enabled Move Up, then enabled Move Down.
Enter or Space activates the focused control; opening retains disclosure focus.
Escape is claimed only by these action controls and closes the drawer with focus on
the disclosure. Interior moves retain action focus; reaching an endpoint returns
focus to the disclosure. Retired owners repair to the tree or panel without stealing
focus from a new selection. Addressed focus reveals the control, while ordinary
scrolling preserves the open choice and removes clipped controls from traversal.

Accepted Favorites moves update sibling order and endpoint states immediately, then
animate the selected placement and its attached drawer vertically over displaced
neighbors using the shared 180 ms interface easing. Repeated or reversed moves
retarget from sampled positions without disabling actions. Pointer targets, focus
outlines, and native bounds follow the same visible geometry; native sibling order
remains the committed logical order. Passing rows are clipped behind the selected
block, including their labels, and cannot capture pointer input through it.
Focused-action reveal considers the committed destination once rather than forcing
scrolling each animation frame. Ordinary scrolling preserves running content-space
motion. Drawer closure, selection or context changes, incompatible topology, reload,
viewport changes, and reduced motion settle the visual offsets to committed order;
drawer disclosure retains its independent closing-tail policy.

Native records use placement-qualified, content-generation-qualified identities,
clipped bounds, current enabled and expanded states, and a disclosure-to-panel relation.
Buttons do not increase Favorites membership counts. Sibling positions and native
child order follow the saved ordering. Native and keyboard activation revalidate
selection, ancestry, drawer state, clipping, and sibling policy at the display owner;
queued requests cannot operate a closed, deselected, or retired drawer. These facts
extend the bounded projection, not its screen-reader speech or platform-parity claims.

When the Settings viewport is short, its retained scrollbar provides wheel and thumb
navigation plus a focusable scroll-panel tab stop with Page Up and Page Down actions.
Scrolling can reveal the final preference and persistence status without changing the
accordion's height or making clipped controls operable.

### App-Owned Text Size

Settings provides a persisted text-size preference with four stops: 100%, 125%, 150%,
and 175%. It is an Euclid control rather than a query of operating-system text-size
settings, which do not provide one consistent cross-platform preference for this
application. The selected scale applies to interface chrome, Dynview text and
mathematics, and Terminal text and layout. It reflows those surfaces without changing
the authored size of labels on the animation canvas or the SDL display scale.

This visual preference does not expand the native accessibility projection. Dynview
document content and Terminal content remain excluded as described below; larger
rendered text is not a substitute for screen-reader semantics.

### Interface/Control Size

Settings > Accessibility offers **Control Size**, a persisted setting at
`interface.control_size_percent`. It defaults to 100% and provides five bounded stops
from 100% through 200% in 25-point increments. This preference is independent of text
size: it enlarges control geometry and pointer targets without changing fonts,
authored animation geometry, or the SDL display scale.

The scale applies to shared control surfaces such as sliders, splitters, scrollbars,
Library rows and actions, animation controls, accordion headers, and transient menus.
Existing text-driven minimums remain when needed to fit selected fonts; fixed target
geometry follows Control Size alone. At 100%, the previous geometry remains intact
for every text-size setting. Pointer hit bounds, visible geometry, layout reservations,
focus indication, and published native accessibility bounds are prepared from the
same owner geometry. Panels retain their normal scrolling when larger controls no
longer fit the viewport.

Control Size improves motor access, but does not make authored animation content
larger and is not a substitute for text size or screen-reader support.

### Opt-In Hover Focus

Settings > Accessibility offers **Focus follows mouse hover**, persisted as
`interface.hover_focus` and off by default. When enabled, pointer movement may move
logical focus to the topmost visible, enabled, focusable control under the pointer.
The ordinary semantic bounds and clips determine eligibility, including controls in
the Library tree and its attached actions.

Hover focus changes focus only. It never activates a control, toggles a checkbox,
selects a tree item, or moves an input caret or selection. It applies on pointer
movement rather than reasserting focus every stationary frame, so keyboard traversal
can move focus while the pointer remains still. A pointer capture, unfocused window,
context menu, or membership popup keeps its existing owner routing and suppresses this
general rule. Disabled, hidden, and clipped controls cannot become focused. Keyboard-
origin focus indication remains unchanged.

The checkbox's localized help is available through the normal pointer and keyboard
tooltip path. This preference supplements ordinary pointer use; it does not broaden
the native accessibility projection or imply screen-reader completeness or WCAG
conformance.

### Opt-In Pointer and Caret Magnifier

Settings > Accessibility offers **Show magnifier**, persisted as
`interface.show_magnifier` and off by default. When enabled, a 240-by-160 logical-pixel
lens enlarges the completed scene by 2.5×. By default, it follows the pointer. The
separate **Lock magnifier to text input** option, persisted as
`interface.magnifier_input_lock`, switches the same lens to caret mode and is available
only while the magnifier is enabled. In either mode, the lens chooses an above/below
placement, clamps to the window edges, and uses the existing brief position easing
unless reduced motion is requested. A high-contrast frame separates the sampled region
and magnified view from the ordinary scene.

The magnifier is output-only. It does not change pointer hit targets, native semantic
bounds, keyboard focus, text carets, or the operating-system cursor. In pointer mode,
it appears only while the application window is focused and the pointer is inside it.
In caret mode, it appears only while an eligible mutable input
owns focus and its prepared caret intersects the visible clip. This includes app-owned
text fields and the Terminal's current editable draft or history query. With no
eligible, visible caret, the lens hides; caret mode never falls back to pointer mode.
The source indicator follows the visible caret geometry, not the mouse.

The renderer samples the already-resolved scene in a final GPU composition pass; it
does not read pixels back to the CPU or render the world a second time. Screen and GIF
capture continue to use their existing scene source, without the magnifier overlay. The
feature assists visual inspection of animation framing and text, but does not expand the
native accessibility projection or constitute a screen-reader or WCAG conformance
claim.

The renderer is integrated with the supported SDL GPU backends, but platform support
must not be inferred from a shader build or a run on another backend. Linux/Vulkan has
had a live startup and ordinary-presentation run; a magnifier-enabled visual check and
native macOS/Metal and Windows/D3D12 runtime validation remain outstanding. The
single-pass design avoids CPU readback, duplicate scene rendering, and per-frame image
allocation, but no comparative GPU frame-time measurement is claimed here.

### Explicitly Excluded: Dynview

Dynview document roles are intentionally filtered from the current projection. A named,
content-free Presentation pane exposes Focus and Show Context Menu, and its popup
exposes Copy and Select All. The native tree does not contain document text, prose,
headings, mathematical expressions, selection, or animation geometry.
A plain or verbal rendering of mathematics is not
equivalent to mathematical accessibility and must not be advertised as such.

The pinned AccessKit schema can represent ordinary structure and mathematical roles,
but it has no complete portable MathML payload, speech-expression payload, or protocol
for navigating fractions, scripts, matrices, operators, and notation consistently
across AT-SPI, NSAccessibility, and UI Automation. Dynview also needs a larger retained
document model, character geometry, cross-node selection, viewport relations, and
immutable callback lifetime rules that are deliberately outside the current bounded
control tree.

Future Dynview work must begin as a new document-accessibility design. It must not widen
the current control projection incrementally or claim success from readable fallback
text alone.

### Explicitly Excluded: Terminal

Terminal content roles are also intentionally filtered from the current projection.
A named, content-free Terminal pane exposes Focus and Show Context Menu, and its popup
exposes Copy and Paste. These command entry points do not expose clipboard contents.
Euclid does
not expose Terminal input, output, scrollback, cursor, selection, links, alternate-screen
content, or command history through AccessKit.

AccessKit provides useful text primitives but no complete terminal protocol. Before
implementation, Euclid needs an explicit semantic and threat model covering prompt and
input boundaries, protected input and secrets, retained scrollback, live-output
batching, cursor speech, links, selection, alternate-screen behavior, virtualization,
and whether off-screen or historical data may be disclosed to native clients. Terminal
accessibility must not resume until those privacy and security decisions are recorded.

## Architecture and Ownership

Odin owns the semantic UI, publication, native adapters, actions, and lifecycle. Julia
is never entered from an accessibility callback.

The flow is:

1. The display thread commits one semantic UI snapshot.
2. Visible supported nodes are copied into one complete native-ready candidate.
3. The candidate is validated for identities, hierarchy, relations, UTF-8, ranges,
   bounds, representable widths, and allocation success.
4. Qualified semantic identities resolve to monotonic session-local native IDs.
5. One protected immutable tree generation is published to the selected provider.
6. Native callbacks acquire an immutable publication lease, copy bounded requests, update
   content-free diagnostics, and release transferred native values.
7. The display thread drains requests, revalidates target identity, generation, action,
   state, and payload, then routes an ordinary semantic UI command to the owner.
8. The next committed UI snapshot republishes the resulting state.

The shared substrate begins in `src/accessibility/publication.odin`.
Shared native ownership is in `src/view/native/accessibility/owner.odin`; Linux GIO
is under `src/view/native/accessibility/linux_gio/`. AccessKit translation and action
validation are in
`src/view/native/accessibility/action_adapter.odin` and
`src/view/native/accessibility/accesskit_translation.odin`. Display-thread projection
and owner convergence are in `src/view/ui/accessibility/accessibility.odin`.

### Identity and Lifecycle Contract

A native target is keyed by domain, owner domain, local ID, stable UUID, and generation.
Surviving semantic controls keep their native ID for the window session. Removed IDs
are retired and never reused, so a retained native element cannot retarget a later
control. Mapping slots are recycled after retirement, but their numeric native IDs are
not. Both qualified-identity and native-ID lookups are indexed. Numeric ID exhaustion
rejects publication rather than wrapping IDs.

The display owner creates and destroys each platform adapter. Teardown closes protected
publication and action admission before AccessKit is freed and before the SDL window is
destroyed. New callbacks are rejected while already accepted bounded work remains safe
to drain for legacy AccessKit. Qualified requests resolve explicitly at close; queued
qualified work is not executed after close. Native callbacks borrow only immutable
native-owned generation storage, never
mutable UI or Library storage, and cannot mutate UI state.

Each adapter owns a separate TLSF domain for copied control records, text, character
metadata, child lists, staging, and mappings. Only the display owner allocates or frees
in this domain. It is not the display Library allocator. Callback acquisition and release
change synchronized reader counts only. Replacement retires the predecessor without
invalidating existing leases; subsequent display collection reclaims generations whose
last reader has released. Native destruction closes admission, releases the upstream
adapter, joins outstanding leases, and drains the domain before its owner can disappear.
The nonblocking drain API retains storage and reports incomplete while any lease survives.
`protected_control_snapshot` is a display-owner-only borrowed descriptor, not a callback
snapshot API.

Logical equality compares committed facts and used text, not slice addresses, spare
capacity, or generations. Unchanged publications retain the generation and backing
storage without rebuilding the candidate or issuing a redundant native update. Hierarchy
validation and child grouping use indexed identities and linear traversal; callbacks
consume precomputed immutable child lists without allocating display scratch.

[Native owner tests](../../../src/view/native/accessibility/publication_owner_test.odin)
cover publication reuse and callback drain. TLSF samples and AccessKit construction
counts are separate observations, not platform-native AT qualification.

### Validation and Failure Policy

A candidate with an invalid ID, duplicate ID, missing parent, cycle, unreachable node,
invalid UTF-8, invalid bounds, invalid numeric range, invalid text boundary, or capacity
overflow is rejected as a whole. The implementation does not publish a truncated or
partially remapped tree. Unknown, stale, retired, unsupported, disabled, or invalid
native actions are rejected without owner mutation.

Diagnostics may retain generations, IDs, counts, capacities, statuses, failure stages,
and queue pressure. They must not log arbitrary Search, Dynview, or Terminal content.

## Published Storage and Bounded Action Ingress

Control publication and mapping storage are actual-sized and owner-backed. They no
longer impose the former 320-control, 32-KiB copied-text, 1,024-character, or
4,096-mapping limits. Allocation failure rejects the complete candidate and retains
its predecessor; publication never silently truncates accepted Library records.
Tree levels and sibling
facts are `u32`; copied text and character offsets/counts use checked `int` sizes.
The action ingress protocol remains deliberately bounded:

| Limit | Current value | Behavior at limit |
| --- | ---: | --- |
| Queued native actions | 64 | Reject additional ingress and increment overflow diagnostics. |
| Pending qualified requests | 64 | Reject ingress when pending capacity is exhausted. |
| Owner receipts | 64 | Retain terminal outcomes and retry at a display boundary. |
| Text payload per action | 512 bytes | Reject the action. |
| Static bootstrap label | 64 bytes | Reject invalid bootstrap publication. |

Qualified requests distinguish admission from commit: ordinary command admission is
not proof of application. Focus can commit immediately; other commands report a commit
only when their display owner consumes them. Stale, expired, full, closing, and rejected
outcomes remain explicit. The portable contract is in
[`action_contract.odin`](../../../src/accessibility/action_contract.odin).

Text offsets from the UI owner are UTF-8 byte offsets. Publication validates boundaries
and converts them to native character positions. Native action selections outside the
bounded ingress representation are rejected before narrowing. The projection carries
one caret/selection pair and basic word starts, not a complete styled text document or
arbitrary text geometry.
AccessKit's optional word-start positions use byte-wide indices. When a text run has
a word start outside that representation, its word-start hint is omitted as a whole;
the full UTF-8 value, character widths, and selection are retained.

Published roles are Label, TextRun, Button, Checkbox, Slider, AccordionHeader, Panel,
Status, SearchInput, Tree, TreeItem, Menu, and MenuItem. The current UI projection uses
all except the standalone Label role. Surface and Document UI roles are ignored;
Presentation and Terminal are projected only as content-free named panels.

### Context Menus

Right-click, Shift+F10, and Menu open one display-owned flat popup. The native
Show Context Menu action is advertised and mapped, but the retained AccessKit callback
gate currently rejects it; complete native operation is not qualified. Disabled
commands remain visible and published but cannot
activate. Up/Down wrap over enabled commands, Home/End select an edge, and Enter/Space
activate once. Escape restores pane focus. Tab/Shift+Tab close and traverse from the
pane, including in Terminal. Outside presses dismiss and use normal click-through
routing; presses inside retain their release ownership even after dismissal.

Menu identities include an opening generation. Closed or replaced menu actions are
rejected, and native IDs are retired without numeric reuse. Repeated openings recycle
mapping slots rather than accumulating retired entries for the rest of the session.
Menu callbacks enqueue bounded owner requests and never read clipboard or pane text.
Menu-role/action translation and stale/disabled rejection have automated coverage;
complete screen-reader menu workflows remain unqualified on all three platforms.

## Cross-Platform Coverage

“Passed” below means the recorded Euclid native workflow operated that behavior on the
versioned platform. It does not mean exhaustive conformance or identical behavior among
inspectors and assistive technologies.

| Capability | Linux / AT-SPI | macOS / AX | Windows / UIA |
| --- | --- | --- | --- |
| Root, hierarchy, roles, names, bounds | Passed | Passed | Passed |
| Buttons and focus | Passed | Passed | Passed |
| Checkbox toggle | Passed | Passed | Passed |
| Ordinary numeric range mutation | Passed | Passed | Passed |
| Accordion and panel discovery | Passed with expanded state | Panel discovery passed; native expanded selector absent | Passed |
| Search replacement | Passed, including granular editing | Passed through `AXValue` | Passed through Value pattern |
| Caret and text selection | Basic selection passed | Set and rejection passed | Caret and whole-document selection passed; partial range is a no-op |
| Selected-text replacement | Passed through native text dispatch | Not dispatched by AccessKit macOS 0.27.1 | Not exposed by the qualified managed UIA client |
| Search-to-Tree relation | Passed | Passed as linked elements | Unavailable through the qualified managed UIA client |
| Tree filtering and selection | Passed | Passed | Passed |
| Tree expand/collapse | Named actions and expanded state passed | Not dispatched by AccessKit macOS 0.27.1 | Passed |
| Composite Tree scrolling | Native ScrollTo/EnsureVisible passed | Positive native range passed | RangeValue is exposed read-only |
| Identity continuity and retirement | Passed | Passed | Passed, including stale-item rejection and ID non-reuse |
| Repeated provider teardown | Passed | Passed | Passed |
| Busy-state projection | GIF and Settings status passed | Not exposed by AccessKit macOS 0.27.1 | Transient GIF state not yet automated |
| Primary screen-reader workflow | No archived complete Orca workflow | VoiceOver review completed | Complete Narrator workflow not recorded |
| Content-free context menus | Automated shared role/action tests; native workflow unqualified | Native workflow unqualified | Native workflow unqualified |
| Dynview and mathematics | Excluded | Excluded | Excluded |
| Terminal | Excluded | Excluded | Excluded |

The platforms therefore provide roughly equivalent access to the current sidebar, but
not native action-by-action parity. The Tree operation used for expansion or scrolling
is notably different on each adapter.

## Verification Model

Accessibility evidence has distinct layers. Do not substitute one for another:

| Evidence | What it proves | What it does not prove |
| --- | --- | --- |
| Deterministic Odin tests | Validation, copying, identity, queue, owner routing, adapter lifecycle, and failure behavior | Native adapter dispatch or assistive-technology usability |
| AccessKit ABI probe | Header layout, enums, symbols, linkage, and retained provider loading | Semantic correctness |
| Application scenarios | Owner mutation, republication, shutdown, and correlated application evidence | Native API exposure |
| Native platform probe | Discovery and operation through AT-SPI, AX, or UIA | Complete API conformance or screen-reader speech |
| Inspector review | Human-observable native structure and state | Full keyboard or screen-reader workflow |
| Assistive-technology review | User workflow on one named client and environment | Other clients, desktops, scales, or architectures |

Public API existence does not prove adapter behavior. Adapter source does not prove the
retained provider. A passing native probe does not prove a screen reader will navigate
or speak the surface usefully.

### Common Commands

Build the debug application before a native probe:

```sh
cmake --build --preset debug
```

Validate the retained C ABI on the active host:

```sh
julia tools/make.jl accesskit-abi
```

Run the platform command on a logged-in graphical session:

```sh
julia tools/make.jl accessibility-tree
julia tools/make.jl accessibility-macos
julia tools/make.jl accessibility-windows
```

Only the command for the active platform is valid. Native probes run two complete
application sessions and require provider removal after shutdown. After substantive
changes, also run the relevant language unit suite, debug/default builds when affected,
and the canonical gate:

```sh
cmake --build --preset default --target check
```

## Native Probes

### AccessKit C ABI Probe

`tools/accessibility/run_accesskit_abi_probe.jl`
compiles the C probe against the retained header and provider. It checks action and role
values, structure sizes and offsets, required platform symbols, Windows adjacent-DLL
loading, and exact host linkage assumptions. Output is generated under
`.build/accesskit-abi/`.

Run this whenever the AccessKit artifact, header, Odin binding, platform toolchain,
packaging, or runtime closure changes. It says nothing about native semantic behavior.

### Linux AT-SPI Probes

`julia tools/make.jl accessibility-gio` runs the direct provider's private-bus
protocol tests. `julia tools/make.jl accessibility-workflow` runs the default
direct provider against a real headed debug SDL on a private bus; build debug first.
`julia tools/make.jl accessibility-tree` explicitly selects AccessKit rollback and
runs a headed SDL registration and shutdown check against a private bus.

Prerequisites are Linux, Python 3 with PyGObject, a headed SDL session, the debug
build, and the repository's current Hyprland/`hyprctl` close workflow. The last
requirement is a probe portability limitation, not an application requirement.

The rollback probe writes `.build/accessibility/workflow/<run>/rollback/report.json`.
It verifies the launched process's AccessKit root, child visibility, and orderly SDL
shutdown. The separate legacy `tools/accessibility/accesskit_tree_probe.py` remains
available for its recorded desktop probe; its limitations below are not claims about
the direct GIO provider.

### macOS AX Probe

`tools/accessibility/accesskit_macos_tree_probe.swift`
uses the system Accessibility API. It requires Apple Silicon macOS, Swift, a logged-in
GUI session, the debug build, and Accessibility permission for the terminal or VS Code
process launching the command. Enable that process under **System Settings > Privacy &
Security > Accessibility**.

The command launches `.build/debug/Euclid.app`, validates its bundle identity and a
system-wide point hit, then operates Search, selection, relations, filtering, Tree
selection, identity continuity and retirement, composite scrolling, Settings,
checkbox, slider, Restart, native close, and provider removal. It writes two-session
schema-3 evidence to `.build/accessibility-macos/ax.json` and session logs beside it.

Launch the packaged default artifact with `open bin/Euclid.app` for manual inspection.
A bare Mach-O process has no application bundle identity and Accessibility Inspector's
point picker may ignore it.

### Windows UIA Probe

`tools/accessibility/accesskit_windows_tree_probe.cs`
is a .NET file-based UI Automation client. It requires Windows 11 x64, .NET SDK 10 or
newer, a logged-in interactive desktop, and the debug build. By default it targets
`.build/debug/euclid.exe`; `--binary=bin/euclid.exe` may target the default build.

The command runs two complete sessions covering the root, ordered controls, Restart,
Pause/Resume, splitters, Settings, Display FPS, Maximum Dust, GIF idle state, focus,
Search Value and Text patterns, multibyte text, caret, whole-document selection,
filtering, Tree selection and expansion, identity continuity, retirement, stale-item
rejection, ID non-reuse, process exit, and provider removal. It writes schema-3 evidence
to `.build/accessibility-windows/uia.json`, with session logs and scenario artifacts
beside it.

Accessibility Insights remains necessary for manual relation, dynamic event, transient
state, scale, resize, and client-behavior review. Expand Settings or Save GIF in Euclid,
then refresh or reselect the Euclid root if Live Inspect has not followed the update.

## Known AccessKit and Client Limits

### Attribution Rules

Classify every finding at the narrowest evidenced boundary:

| Boundary | Question |
| --- | --- |
| Native API | Can AT-SPI, NSAccessibility, or UIA represent the behavior? |
| AccessKit schema | Can a portable AccessKit node carry it? |
| AccessKit C | Is the schema feature exported across the C ABI? |
| Rust platform adapter | Does the adapter translate the fact or action? |
| Euclid binding and publication | Does Euclid declare, publish, and route it? |
| Native client and evidence | Does the qualified inspector or assistive technology expose and operate it? |

Do not label a behavior an AccessKit defect merely because one inspector cannot observe
it. Conversely, deterministic owner tests prove Euclid can handle a request but do not
prove an adapter can emit it.

### Portable Schema Limits

The pinned schema has no complete representation for:

- exact mathematical payloads and navigation;
- a complete terminal semantic protocol;
- arbitrary announcements with portable queueing, interruption, priority, and
  attribution guarantees;
- custom VoiceOver rotors or equivalent native navigation collections;
- AT-SPI Component alpha or MDI z-order; and
- every native-only property, action, notification, and text pattern.

Live-region and status facts can be published, but Euclid cannot promise identical
spoken timing. Structural roles should be preferred over custom navigation extensions.

### AccessKit C and Euclid Binding

No confirmed current failure has been attributed to AccessKit C 0.23.1 itself. Its API
exports the text, range, relation, focus, selection, expansion, scrolling, and state
features used by the current model. Euclid intentionally binds only the subset it owns.
The binding does not yet expose every description, invalid/read-only/required/modal/
hidden state, language, text direction, transform, role description, state description,
braille description, or detailed text-geometry setter available upstream.

Evaluate future features as **available and used**, **available but unused**, or
**unavailable**. Add binding symbols only with a semantic owner, deterministic tests,
and a native acceptance case.

### Linux / AccessKit rollback (Unix 0.24.0)

- TreeItem exposes one `click` action rather than named Expand and Collapse actions.
  Euclid treats `click` on a branch as an expansion toggle.
- Expanded state was not visible through the qualified AT-SPI projection.
- Tree scrolling uses a finite Value range because useful named native scrolling
  actions were not exposed.
- Search requires a TextRun descendant to expose Text. Even an empty TextRun must carry
  a value; omitting it can reach an adapter unwrap and disconnect the client.
- `EditableText.setTextContents` works and maps to whole-value replacement.
  `insert_text`, `delete_text`, `copy_text`, `cut_text`, and `paste_text` return
  unsupported through AccessKit Unix.
- Accerciser's text editor uses granular `insert_text`, so typing there fails even
  though the direct probe's whole-value replacement succeeds.
- For unstyled Search text, an observed Accerciser path receives `None` for text
  attributes and crashes while assuming a dictionary. The producing AccessKit,
  libatspi/pyatspi, or client layer has not been isolated. Euclid must not invent style
  attributes to mask that client failure.
- Component alpha and MDI z-order have no portable node property. The probe records the
  native results, but these inspector methods should block only if they affect native
  conformance, stability, or real assistive-technology behavior.
- No complete Orca workflow or GNOME/KDE, X11/Wayland matrix is archived.

The Linux claim remains direct AT-SPI operation on the recorded session, not exhaustive
interface or screen-reader qualification.

### macOS / AccessKit macOS 0.27.1

- DisclosureTriangle maps to `AXButton` and controls relations map to
  `AXLinkedUIElements`.
- The adapter does not expose an expanded-state selector or operable native Tree
  Expand/Collapse dispatch. `AXPress` and `AXPick` did not change branch topology.
- `AXSelectedTextRange` maps to SetTextSelection, but there is no
  `setAccessibilitySelectedText:` implementation to dispatch ReplaceSelectedText.
- Busy state is not exposed by this adapter version.
- Positive composite Tree scrolling through `AXValue` passed and is not a limitation.

Tree expansion/collapse and selected-text replacement are native action blockers for a
strict parity claim, even though their shared Euclid owner paths are tested.

### Windows / AccessKit Windows 0.35.1

- Selecting a valid partial TextPattern range leaves the previous owner-published
  selection unchanged. Caret and whole-document selection pass.
- The Tree publishes a positive vertical range, but UIA exposes RangeValue as read-only,
  so the qualified client cannot perform composite scrolling.
- The inbox managed UIA client exposes no selected-text replacement operation.
- That client reports ControllerFor as unsupported even though Euclid publishes the
  Search-to-Tree and accordion-to-panel relations.
- Transient GIF busy/disabled events, complete dynamic-event review, resize,
  multi-monitor behavior, and 100/200 percent scale checks remain unqualified.

Partial selection and read-only Tree range are adapter projection differences.
Selected-text replacement and ControllerFor also require lower-level UIA or
Accessibility Insights evidence before assigning them solely to AccessKit.

## Qualification Records

These records preserve what was actually run on 2026-09-30. Generated `.build/`
artifacts are local evidence and are not source-controlled specifications.

### macOS Qualification

| Component | Qualified version |
| --- | --- |
| macOS | 26.6.2 (25G83) |
| Architecture | Apple Silicon arm64 |
| Euclid candidate | `8fee5a0b09434930928362ec640548f99e8d213a` plus the then-uncommitted qualification patch |
| AccessKit C / schema / macOS | 0.23.1 / 0.25.1 / 0.27.1 |
| SDL3 / SDL3_image | 3.4.16 / 3.4.6 |
| Accessibility Inspector / VoiceOver | 5.0 / 10 |
| Odin / Julia | dev-2026-09:a2fb372b7 / 1.13.0 |
| Apple clang / Xcode / CMake | 21.0.0 / 27.0 / 4.4.3 |

The focused Odin suite passed 1,470/1,470 and the Julia suite passed 2,363/2,363.
The canonical gate passed 3,833 application tests and 710 analyzer tests with 782 files
analyzed and no warnings or failures. ABI, debug/default builds, two AX sessions,
provider removal, native Tree scrolling from 0 to 616, Accessibility Inspector, and
VoiceOver review passed. Retina bounds were checked against the 30 by 30 Restart frame.

The checked runtime-closure hash was
`9980e96012c0982c9c952cab74d73bcfdbc801c6ed3205cce013adf2be66d7d5`; the generated
form was `ea331071f6cd2c607e65e77fc2e2ed250726da73a22dc9b5e864d5e33fe06bd6`.
The forms are intentionally not byte-identical. A future formal freeze must identify
one committed candidate and re-run all gates after adapter changes.

### Windows Qualification

| Component | Qualified version |
| --- | --- |
| Windows | Windows 11 Home 10.0.26200, build 26200 |
| Architecture / scale | AMD64 / 150 percent (`AppliedDPI=144`) |
| Euclid candidate | `9c86605dda3fe7c87cc59e692f6cd14ff78ff898` plus the then-uncommitted qualification patch |
| Analyzer candidate | `70b818f5f428bdf91234c63b7aedafb6853e6668` plus the path-normalization test fix |
| AccessKit C / schema / Windows | 0.23.1 / 0.25.1 / 0.35.1 |
| SDL3 / SDL3_image | 3.4.16 / 3.4.6 |
| Accessibility Insights | 1.1.2924.1 |
| Odin / Julia | dev-2026-09-nightly:a2fb372 / 1.13.0 |
| MSVC / CMake | 19.51.36260 for x64 / 3.29.2 |

The focused native suite passed 17/17. The canonical gate passed 3,829 application
tests and 710 analyzer tests; analyzer self-analysis covered 55 files and repository
analysis covered 787 files with no warnings or failures. ABI and adjacent-DLL loading,
debug/default builds and loader smokes, two UIA sessions, stale-item rejection, provider
removal, and ID non-reuse passed. The staged `accesskit.dll` hash was
`d9f9d834eb0a86c799044800065887749397e2343f37681d38f9725535beaa63`.

The qualification report hash was
`697e692d8770ac35ef256bbeedb1774678f71bef4a65f3c18fe3ce9f947361d3`.
Default and debug executable hashes were
`9d93b1a81b3eb87219ab43b81376d8caa5a35e077838c0db36f43b52388241f3` and
`cee7c0f9a55ff6a67154d1cf47083929a1a3e7211e6a93944d00470c83ea8427`.
Checked and generated runtime-closure hashes were
`3cd3ae3865af43a957f0ada53d782950634272c6bd62454689ff29160c5edc94` and
`89204020f4fd84487e0a1c68e1936389f0eb0a2cbded7fa4d6358db564befa81`.

Manual Accessibility Insights discovery passed for the root, Restart, Pause, and active
accordion subtree. It was not the complete transient GIF, relation, dynamic filtering,
composite scrolling, teardown, resize, or 100/200 percent scale matrix. A future formal
freeze must use one committed candidate and close or explicitly re-scope those gates.

## Resuming Accessibility Work

Use this order when accessibility work resumes:

1. Re-run `accesskit-abi` and the active platform probe on the current committed
   revision. Archive OS, desktop/compositor, display server, scale, locale,
   architecture, AccessKit versions and hashes, native client versions, report schema,
   and dirty state.
2. Expand Linux evidence first: complete Component, Text, EditableText, event,
   retained-object, resize/scale, GNOME/KDE, Wayland/X11, and Orca coverage. Record each
   operation as passed, unsupported, rejected, no-op, timeout, crash, or provider loss.
3. Extract one platform-neutral operation vocabulary from all three probes while
   retaining platform-native observations. Do not force false equality between APIs.
4. Reproduce each suspected adapter defect outside owner logic and add the smallest
   upstream Rust regression test before patching AccessKit.
5. Prefer a fork of the main AccessKit Rust repository with AccessKit C retained as the
   stable `extern "C"` boundary. Fork AccessKit C only when a required schema feature or
   adapter configuration cannot cross its current API.
6. Re-run ABI, deterministic tests, native probes, manual inspectors, representative
   assistive technologies, builds, runtime closure, and the canonical gate on every
   supported platform affected by a patch.
7. Treat Dynview as a separate document-and-math program and Terminal as a separate
   semantic, privacy, and security program. Neither belongs in a patch that merely
   improves the current sidebar.

Strong initial adapter candidates are Unix granular EditableText operations and named
Tree state/actions, macOS Tree expansion and selected-text replacement, Windows partial
TextPattern selection, and a writable Windows composite-scroll operation. Patch only
user-relevant behavior that is reproducible below Euclid's owner layer and representable
by the native platform.

## Source Map

- Shared publication and capacities: `src/accessibility/publication.odin`
- Native IDs and action ingress: `src/accessibility/native_storage.odin`
- Shared adapter ownership: `src/view/native/accessibility/owner.odin`
- Translation and action validation:
  `src/view/native/accessibility/accesskit_translation.odin` and
  `src/view/native/accessibility/action_adapter.odin`
- Platform adapters: `src/view/native/accessibility/unix_adapter.odin`,
  `src/view/native/accessibility/macos_adapter.odin`, and
  `src/view/native/accessibility/windows_adapter.odin`
- Display projection and owner convergence: `src/view/ui/accessibility/accessibility.odin`
- Narrow Odin binding: `libs/accesskit/accesskit.odin`
- Retained C header: `libs/accesskit/include/accesskit.h`
- Linux native probe: `tools/accessibility/accesskit_tree_probe.py`
- Command driver: `tools/make.jl`

This guide is the accessibility source of truth. Update it whenever supported roles,
capacities, AccessKit versions, platform evidence, exclusions, or qualification claims
change.
