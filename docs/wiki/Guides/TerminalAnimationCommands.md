# Terminal Animation Commands

Use Euclid's Terminal to draw a design on the board, then move, highlight, hide, or
reveal its parts. These commands are available at the **Julia prompt** when you select
**Terminal** in the Library. No imports are needed. They do not run at the shell prompt.

- [Draw your first design](#draw-your-first-design)
- [Coordinates, style, and timing](#coordinates-style-and-timing)
- [Points, lines, circles, and labels](#points-lines-circles-and-labels)
- [Filled polygons and circle regions](#filled-polygons-and-circle-regions)
- [Cycloids, roulettes, and conics](#cycloids-roulettes-and-conics)
- [Move whole shapes or defining points](#move-whole-shapes-or-defining-points)
- [Highlights](#highlights)
- [Visibility and queue status](#visibility-and-queue-status)
- [Terminal recording and playback](#terminal-recording-and-playback)
- [Exercise instructions](#exercise-instructions)

## Draw Your First Design

Enter these lines in order. You do not have to wait for each animation before entering
the next line.

```julia
rim = circle!([0.5, 0.5, 0], 0.22; duration=2)
face = triangle!([0.37, 0.43, 0], [0.63, 0.43, 0], [0.5, 0.64, 0];
    color=:khaki3, duration=2)
rotate_z!(face, pi/3; pivot=[0.5, 0.5, 0], duration=1)
label!("A rotating triangle", [0.29, 0.77, 0]; duration=1)
```

`rim` and `face` are **handles**: values that refer to the shapes you made. The
constructors return them immediately, before the drawing finishes. Later queued commands
can use those handles and will run in submission order. Try `hide!(rim)` and then
`show!(rim)`. Type `status()` to see what the queue is doing or `?circle!` to
open Julia help for a command.

## Coordinates, Style, and Timing

- **Positions and displacements** use Julia vectors such as `[x, y, z]`, not tuples.
  Supply three finite real components. For ordinary board work, use `x` and `y` between
  `0` and `1`, and `z=0` for the board surface. Positive `z` is above the board. Motion
  uses world coordinates and is not clamped to the board.
- **Angles** are in radians. A quarter turn is `pi/2`; a full turn is `2pi`. Rotations
  use the right-hand rule about their directed axis.
- **`color`** accepts a color name as a symbol or string, or a Julia `Colorant` value.
  Try `:steelblue`, `"firebrick"`, or `"#cc8844"`. `euclidcolors()` returns the seven
  colors of Euclid's palette as color values: `steelblue`, `palevioletred1`, `khaki3`,
  `grey60`, `plum1`, `lightgreen`, and `firebrick`, in that order.
- **`brush`** sets the brush size where the signature offers it. It must be finite
  and positive.
- **`duration`** is in seconds and must be finite and positive. For tool-driven drawing,
  it covers the full action, not just the time the tool spends drawing.

In the signatures below, arguments after `;` are keywords. A keyword with no `=default`
is required. The [Animation Style guide](AnimationsStyle.md) has suggestions for palette,
pacing, and placement.

## Points, Lines, Circles, and Labels

```julia
point!(pos; color=:steelblue, brush=5, duration=5.5)
line!(start_pos, end_pos; color=:steelblue, brush=5, duration=7.5)
circle!(center, radius; start_theta=0, sweep_theta=2pi, filled=false,
    color=:steelblue, brush=5, duration=8)
label!(text, position; color=:plum1, brush=5, duration=3.2)
```

| Command | What it draws and returns |
| --- | --- |
| `point!` | A pen-drawn point at `pos`. The point handle's `.index` is also its point ID. |
| `line!` | A pen-drawn segment between the supplied positions. The line handle owns two defining endpoints. |
| `circle!` | A compass-drawn circle or arc. With `filled=true`, it draws a disk or sector. Returns a circle handle. |
| `label!` | A plain-text label. Returns a handle usable with `hide!` and `show!`, but not with motion commands. |

`line!` takes positions, not point handles; drawing a point at the same position does not
attach it to the line. For `circle!`, the radius must be positive and finite. The arc
starts at `start_theta` measured from positive X in the XY plane at the center's
elevation. A positive sweep increases the angle; a negative sweep decreases it. Use `2pi`
or `-2pi` for an explicit full turn. Label text is limited to 256 UTF-8 bytes and may not
contain NUL.

```julia
p = point!([0.2, 0.3, 0]; brush=7)
edge = line!([0.2, 0.3, 0], [0.4, 0.3, 0])
sector = circle!([0.6, 0.5, 0], 0.15; start_theta=pi/2, sweep_theta=-pi, filled=true)
label!("A", [0.18, 0.33, 0])
```

## Filled Polygons and Circle Regions

```julia
triangle!(a, b, c; color=:steelblue, duration=7.5)
square!(a, b, c, d; color=:steelblue, duration=7.5)
pentagon!(a, b, c, d, e; color=:steelblue, duration=7.5)
lens!(first_center, first_radius, second_center, second_radius; color=:steelblue, duration=3.2)
lune!(first_center, first_radius, second_center, second_radius; color=:steelblue, duration=3.2)
```

The polygon commands trace and fill the outline, returning a polygon handle. Supply
distinct vertices in boundary order at the same `z`. The outline must have nonzero area
and must not cross itself. `square!` takes four
explicit corners; it does not calculate the corners for you.

`lens!` fills the intersection of two circles. `lune!` fills the part of the **first**
circle outside the second, so swapping the inputs changes the result. Both return a
circle-region handle. The circles must have finite positive radii, equal center
elevations, and two distinct intersections. Tangent, concentric, and wholly contained
circles are not accepted. Neither command draws separate outlines for the source circles.

```julia
tile = square!([0.2, 0.2, 0], [0.4, 0.2, 0], [0.4, 0.4, 0], [0.2, 0.4, 0])
overlap = lens!([0.4, 0.65, 0], 0.12, [0.5, 0.65, 0], 0.12; color=:khaki3)
crescent = lune!([0.65, 0.65, 0], 0.12, [0.72, 0.65, 0], 0.10)
```

## Cycloids, Roulettes, and Conics

For these curves, `parameter_start` and `parameter_finish` define a directed interval.
They must be finite and distinct; a decreasing interval draws in the reverse parameter
direction. `draw_parameter` is where drawing stops, not a fraction of the interval. It
must lie between the endpoints, inclusive. For a partial curve, set it explicitly. Named
helpers sometimes supply their own endpoint defaults, as noted below.

### Cycloids on a Straight Rail

```julia
cycloid!(first, second; rolling_radius, tracer_distance=rolling_radius,
    tracer_phase=0, parameter_start=0, parameter_finish=4pi,
    draw_parameter=parameter_finish, color=:steelblue, brush=5, duration=8)
```

| Helper | Positional arguments | Tracer placement |
| --- | --- | --- |
| `ordinary_cycloid!` | `first, second, radius` | On the rolling circle. |
| `curtate_cycloid!` | `first, second, radius, tracer_distance` | Inside: `0 <= tracer_distance < radius`. |
| `prolate_cycloid!` | `first, second, radius, tracer_distance` | Outside: `tracer_distance > radius`. |

All three named helpers take these optional keywords after `;`:
`tracer_phase=0`, `parameter_start=0`, `parameter_finish=4pi`,
`draw_parameter=parameter_finish`, `color=:steelblue`, `brush=5`, and `duration=8`.
Use `cycloid!` if you want to set the rolling radius and tracer distance as keywords
instead.

The two rail endpoints must share one `z` and have nonzero XY separation. The full
interval's rolling travel, `rolling_radius * abs(parameter_finish - parameter_start)`,
must fit on the rail even when drawing only part of the curve. Use a finite positive
radius and a finite nonnegative tracer distance. `tracer_phase` offsets the tracer's
starting orientation in radians. All four commands return a cycloid handle whose
`.first_id` and `.second_id` are the rail point IDs.

```julia
rail_curve = ordinary_cycloid!([0.15, 0.3, 0], [0.85, 0.3, 0], 0.04;
    parameter_finish=2pi, color=:firebrick, duration=3)
```

### Rolling Around a Circle

```julia
trochoid!(center; mode=:external, fixed_radius, rolling_radius, tracer_distance,
    tracer_phase=0, rotation=0, parameter_start=0, parameter_finish=2pi,
    draw_parameter=parameter_finish, color=:steelblue, brush=5, duration=8)
```

The rolling circle travels outside (`:external`) or inside (`:internal`) the fixed circle.
Both radii must be finite and positive; internal rolling also requires
`fixed_radius > rolling_radius`. `tracer_distance` is the finite, nonnegative distance
from the rolling center to the tracer. `tracer_phase` changes the tracer's initial
orientation; `rotation` turns the construction in its XY plane. The result is a single
curve handle, not separate handles for the guide circles.

| Helper | Positional arguments | Preset geometry |
| --- | --- | --- |
| `ellipse!` | `center, a, b` | Internal rolling for finite positive semiaxes `a >= b`. |
| `cardioid!` | `center, radius` | External rolling with equal radii and `tracer_distance=radius`. |
| `limacon!` | `center, radius, tracer_distance` | External rolling with equal radii and the supplied tracer distance. |
| `convex_limacon!` | `center, radius` | Limacon with tracer distance `0.4 * radius`. |
| `dimpled_limacon!` | `center, radius` | Limacon with tracer distance `0.75 * radius`. |

All five helpers take these optional keywords after `;`:
`tracer_phase=0`, `rotation=0`, `parameter_start=0`, `parameter_finish=2pi`,
`draw_parameter=2pi`, `color=:steelblue`, `brush=5`, and `duration=8`.
Unlike `trochoid!`, their default `draw_parameter` is **`2pi`** even when you change
`parameter_finish`. To draw a half-ellipse, for example, set both `parameter_finish=pi`
and `draw_parameter=pi`. Use `trochoid!` to choose the rolling mode, both radii, and the
tracer distance directly.

### Closed Roulettes

| Helper | Positional arguments | Preset geometry |
| --- | --- | --- |
| `epitrochoid!` | `center, fixed_radius, k, tracer_distance` | External rolling with radius ratio `k`. |
| `hypotrochoid!` | `center, fixed_radius, k, tracer_distance` | Internal rolling with radius ratio `k`. |
| `hypocycloid!` | `center, fixed_radius, k` | Hypotrochoid with the tracer on the rolling circle. |
| `deltoid!` | `center, fixed_radius` | Hypocycloid with `k=3//1`. |
| `astroid!` | `center, fixed_radius` | Hypocycloid with `k=4//1`. |
| `five_hypocycloid!` | `center, fixed_radius` | Hypocycloid with `k=5//1`. |
| `eleven_half_hypocycloid!` | `center, fixed_radius` | Hypocycloid with `k=11//2`. |
| `nephroid!` | `center, fixed_radius` | Epitrochoid with `k=2//1` and tracer distance `fixed_radius / 2`. |
| `three_dimple_epitrochoid!` | `center, fixed_radius, tracer_distance` | Epitrochoid with `k=3//1`. |
| `five_point_hypotrochoid!` | `center, fixed_radius` | Hypotrochoid with `k=5//3` and tracer distance `fixed_radius`. |

Every helper in this table takes these optional keywords after `;`:
`tracer_phase=0`, `rotation=0`, `parameter_start=0`, `parameter_finish=nothing`,
`draw_parameter=nothing`, `color=:steelblue`, `brush=5`, and `duration=8`.
Leave `parameter_finish` unset (or pass `nothing`) to use
`parameter_start + 2pi * denominator(k)`.
Leave `draw_parameter` unset (or pass `nothing`) to draw through that finish.

`k` is `fixed_radius / rolling_radius`, passed as a Julia rational (for example `5//3`,
not `5/3`). It must be positive for external rolling and greater than one for internal
rolling. Each helper returns a trochoid handle.

```julia
oval = ellipse!([0.25, 0.5, 0], 0.15, 0.08; rotation=pi/6)
star = five_point_hypotrochoid!([0.65, 0.5, 0], 0.14; color=:firebrick)
```

### Parabolas and Hyperbolas

```julia
parabola!(vertex; focal_distance, rotation=0, parameter_start=-1, parameter_finish=1,
    draw_parameter=parameter_finish, color=:steelblue, brush=5, duration=8)
hyperbola!(center; semimajor, semiminor, branches=:both, rotation=0,
    parameter_start=-1, parameter_finish=1, draw_parameter=parameter_finish,
    rail_half_length=nothing, color=:steelblue, brush=5, duration=8)
```

- `parabola!` opens toward positive X when `rotation=0`. `focal_distance` is the
  vertex-to-focus distance and must be finite and positive. For parameter `t`, the local
  point is `(focal_distance*t^2, 2*focal_distance*t)`.
- `hyperbola!` takes finite positive semiaxes. Its local positive branch is
  `(semimajor*cosh(t), semiminor*sinh(t))`; the negative branch negates both coordinates.
  Choose `:positive`, `:negative`, or `:both` at construction. Both branches share one
  handle. Parameter endpoints must have magnitude at most `4`. Leave `rail_half_length`
  unset to size the instrument automatically; an explicit value must be finite, positive,
  and long enough for both carriages over the full interval.

Both use `rotation` to turn the curve in its XY plane and return a conic handle.

```julia
arch = parabola!([0.35, 0.45, 0]; focal_distance=0.07, rotation=pi/2)
branch = hyperbola!([0.65, 0.45, 0]; semimajor=0.07, semiminor=0.04, branches=:positive)
```

## Move Whole Shapes or Defining Points

### Whole-Shape Motion

```julia
translate!(shape, displacement; duration=2.5)
rotate!(shape, axis_start, axis_end, angle; duration=2.5)
rotate_x!(shape, angle; pivot, duration=2.5)
rotate_y!(shape, angle; pivot, duration=2.5)
rotate_z!(shape, angle; pivot, duration=2.5)
reflect!(shape, line_start, line_end; duration=2.5)
```

These commands return the same shape handle. They accept Terminal-managed points, lines,
circles and sectors, polygons, regions, and curves, but not labels. The start pose is
sampled when the action begins, so successive motions compose in queue order. `rotate!`
uses a line through two distinct points and accepts negative and multi-turn angles. The
X/Y/Z shortcuts use the named world axis through the required `pivot`.

`reflect!` animates a half-turn about a directed line in the target plane, not a general
3D mirror. Reversing the line endpoints reverses the lift direction without changing the
final reflection.

```julia
arc = circle!([0.4, 0.4, 0], 0.1; sweep_theta=pi)
translate!(arc, [0.15, 0, 0])
rotate_z!(arc, pi/2; pivot=[0.55, 0.4, 0])
reflect!(arc, [0.55, 0, 0], [0.55, 1, 0])
```

### Defining-Point Motion

| Command | Returns |
| --- | --- |
| `line_endpoint_ids(line)` | The start and end IDs as a tuple. |
| `polygon_vertex_ids(polygon)` | A vector of IDs in the original construction order. |
| `circle_region_center_ids(region)` | The first and second circle center IDs as a tuple. |

An ID identifies a particular point; it is not a coordinate. A standalone point's ID is
`point.index`; a cycloid's rail IDs are `curve.first_id` and `curve.second_id`.

```julia
translate_points!(ids, displacement; duration=2.5)
rotate_points!(ids, axis_start, axis_end, angle; duration=2.5)
rotate_points_x!(ids, angle; duration=2.5)
rotate_points_y!(ids, angle; duration=2.5)
rotate_points_z!(ids, angle; duration=2.5)
reflect2d_points!(ids, line_start, line_end; duration=2.5)
reflect2d_points_x_axis!(ids; duration=2.5)
reflect2d_points_y_axis!(ids; duration=2.5)
reflect2d_points_diag_pos!(ids; duration=2.5)
reflect2d_points_diag_neg!(ids; duration=2.5)
```

Pass a collection of 1–16 distinct point IDs. The commands return a copy of the IDs and
sample starting positions when their action begins. Unlike the whole-shape shortcuts,
`rotate_points_x!`, `rotate_points_y!`, and `rotate_points_z!` rotate through the
**world origin**, not a supplied pivot. Use `rotate_points!` for a custom axis. The
reflection line lies in `z=0` and needs distinct XY endpoints. The four reflection
shortcuts use `y=0`, `x=0`, `y=x`, and `y=-x`, respectively.

Moving one vertex can deform a polygon. Moving all its vertices by the same displacement
moves it as a whole. Point edits do not rotate a dependent analytic shape's plane; use
whole-shape motion to move the defining points and turn the plane together.

```julia
panel = triangle!([0.2, 0.2, 0], [0.4, 0.2, 0], [0.3, 0.4, 0])
vertices = polygon_vertex_ids(panel)
translate_points!([vertices[3]], [0, 0.08, 0])
translate_points!(vertices, [0.2, 0, 0])
```

## Highlights

```julia
highlight_pen!(start_pos, end_pos; color=:lightgreen, duration=3.2)
highlight_compass!(center, start_pos, angle_theta, radius; color=:lightgreen,
    filled=false, duration=3.2)
```

Highlights queue a temporary tool pass and return `nothing`, not a shape handle. The pen
follows the segment out and back. The compass uses the XY direction from `center` to
`start_pos`, starts at the given positive radius, sweeps through the signed angle
`angle_theta`, then returns. `filled=true` highlights the swept sector instead of just
the arc.

```julia
highlight_pen!([0.2, 0.3, 0], [0.4, 0.3, 0])
highlight_compass!([0.6, 0.5, 0], [0.75, 0.5, 0], pi/2, 0.15; filled=true)
```

## Visibility and Queue Status

| Command | Behavior |
| --- | --- |
| `hide!(shape)` / `show!(shape)` | Queue hiding or revealing a managed shape. Also accept its packed host ID. Return `nothing`. |
| `clear!()` | Queues hiding all managed shapes admitted so far. Returns `true` on admission. |
| `status()` | Reads the current queue state without adding an action. |

`clear!()` does not erase the Terminal, cancel earlier actions, delete handles, or affect
shapes admitted after it. A cleared shape can be shown again in the same session.
Restarting Terminal is different: it discards the current drawing, pending commands, and
Julia bindings. Named saved recordings remain available after a restart.

The queue runs one action at a time and holds up to **32 outstanding actions**, including
the active one. An invalid command or a full queue can reject a submission immediately. If
an admitted action fails during execution, the queue can stop with work pending; check
`status().failed` and restart Terminal before submitting new drawing actions to a failed
queue.

| `status()` field | What it tells you |
| --- | --- |
| `active`, `kind` | Whether an action is active and its kind (`nothing` when idle). |
| `elapsed`, `duration` | Active action time and configured duration in seconds; `nothing` when idle. |
| `pending_count`, `completed_count` | How many actions are waiting and how many have finished in this session. |
| `managed_shape_count` | How many shape hosts this session manages, including hidden ones. |
| `failed`, `drained` | Whether the queue failed and whether all queued work has finished successfully. |

When checking a sequence, look for `drained` **or** `failed`, not just `!active`: there
can be a gap between actions. A drained queue does not mean that particles have settled or
that a frame has already been presented.

## Terminal Recording and Playback

Record admitted construction instructions, save them by name, and play a committed take:

```julia
start_recording!()
p = point!([0.25, 0.4, 0]; duration=1)
edge = line!([0.25, 0.4, 0], [0.75, 0.4, 0]; duration=2)
rim = circle!([0.5, 0.55, 0], 0.15; sweep_theta=-pi, filled=true, duration=3)
wait!(0.5)
hide!(edge)
show!(edge)
end_recording!()
save_recording!("Example")
recording_status()
play_recording!("Example")
```

Recording covers the Terminal construction families (`point!`, `line!`, `circle!`,
labels, polygons, circle regions, cycloids, trochoids, and conics), shape and
point-group motion, visibility and timing controls, and pen/compass highlights.
It stores accepted actions' effective values and recording-local identities, not
Julia source or calculations.
Non-animation commands are not recorded. Visibility changes to shapes created before
recording still run normally but are not part of the take.

`start_recording!()` opens a take and queues the usual clear at its FIFO boundary.
`clear!()` still hides all Terminal-managed shapes live; its recorded effect applies only
to hosts introduced earlier in the take. Hosts created after that clear remain eligible.
End the take before saving. Save and playback are asynchronous: `recording_status()`
reports save admission and completion, plus playback status, cursor, and action count.
Playback requires a committed saved take, clears the Terminal-managed scene, and runs its
actions through native operations. It uses fresh shape identities and respects the
ordinary simulation pause and cancellation behavior.

Terminal playback runs once. A recording selected from a Library Collection holds its
final figure briefly, then replays from the baseline. While paused, **Show Completed**
holds the final figure; **Play** then restarts the take. Play from an ordinary pause
instead resumes where the recording stopped. Selecting a Collection folder leaves
the current animation playing and keeps its View text.

Names are matched exactly and case-sensitively. Saving under an existing name atomically
replaces that saved take; `"Example"` and `"example"` are separate names. An unsaved take
belongs to the current Terminal session and is discarded when that session ends.
Selecting another animation ends the session; returning to Terminal starts a fresh
session in which you can record a new take.

## Exercise Instructions

An exercise header is separate from the drawing and from board labels. It can provide a
prompt or explain what your design demonstrates, without restarting Terminal.

| Command | Behavior |
| --- | --- |
| `show_exercise!(text)` | Shows or replaces the plain-text header. Text must be nonblank valid UTF-8, at most 32 KiB, without NUL. |
| `hide_exercise!()` | Dismisses the header without changing the construction. |
| `choose_exercise()` | Browses built-in and user exercises. Enter loads; `q` or Ctrl+C cancels. |
| `exercises()` | Returns the two namespaces as `(:builtin, :user)`. |
| `exercises(namespace; parent=nothing, offset=0, limit=16, all=false)` | Pages through catalogue children; `all=true` lists all user exercises instead. |
| `exercises(namespace, animation_id; offset=0, limit=16)` | Pages through exercises for the exact animation UUID. |
| `resolve_exercise(reference)` | Returns a summary without loading the header. |
| `load_exercise!(reference)` | Loads the header and returns the summary without changing the current construction. |

Pass `"builtin"` or `"user"` as the namespace string. A reference is a string such as
`"builtin:elements-i-1"`, with the `builtin:` or `user:` prefix followed by an alias or
UUID. Pages have `entries`, `offset`, `total`, and `more` fields; request 1–16 entries per
page with a nonnegative `Int32`-range offset.

```julia
show_exercise!("Construct a triangle and rotate it about one vertex.")
load_exercise!("builtin:elements-i-1")
```

To maintain your own exercise prompts:

```julia
create_user_exercise!(animation_id, reference, title, instructions)
update_user_exercise!(identity, animation_id, reference, title, instructions)
delete_user_exercise!(identity)
```

Create and update return a summary with the exercise UUID (`.id`) and namespaced
`.reference`. Supply an available animation's UUID and a bare alias of 1–16 lowercase
ASCII letters, digits, hyphens, or underscores. The title and instructions must be
nonblank valid UTF-8 without NUL, up to 256 bytes and 32 KiB respectively. Update and
delete take the exercise UUID as `identity`, not the animation UUID or alias. Updating
preserves the exercise UUID and retires a replaced alias; deleting returns `nothing` and
retires both the ID and current alias. These commands save **instructions**, not a drawing
or an animation.

For runtime details and related facilities, see
[Terminal Architecture](TerminalArchitecture.md). The
[Terminal helper definitions](../../../src/julia/euclidrepl.jl) and
[whole-shape motion definitions](../../../src/julia/repl_transforms.jl)
are the source for this reference.
