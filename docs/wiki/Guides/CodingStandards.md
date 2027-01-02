# Coding Standards

This guide and [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl) are
the coding sources of truth for Euclid. This document defines the human review
standard and where Euclid adopts or departs from upstream Odin and Julia conventions;
[`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl) defines active
automated enforcement.

[Memory Architecture](MemoryArchitecture.md) owns the normative memory allocation,
ownership, reuse, and retirement standard.

## Table Of Contents

1. [How To Read This Standard](#how-to-read-this-standard)
1. [Upstream Style Relationship](#upstream-style-relationship)
1. [Global Rules](#global-rules)
1. [Package Dependency Direction](#package-dependency-direction)
1. [Allocation And Lifetime](#allocation-and-lifetime)
1. [Odin-Julia Boundary Rules](#odin-julia-boundary-rules)
1. [Odin Rules (Required)](#odin-rules-required)
1. [Julia Rules (Required)](#julia-rules-required)
1. [SQLite Rules (Required)](#sqlite-rules-required)
1. [HLSL Rules (Required)](#hlsl-rules-required)
1. [Documentation Rules](#documentation-rules)
1. [Error Handling, Performance, Safety](#error-handling-performance-safety)
1. [Verification Gate](#verification-gate)
1. [Standard Updates](#standard-updates)

## How To Read This Standard

| Term | Meaning |
| --- | --- |
| **MUST** | Required. Violations block acceptance unless an explicit exception applies. |
| **SHOULD** | Strong default. Deviations need a concrete correctness or clarity reason. |
| **MAY** | Optional and context-dependent. |
| **Automated** | Enforced by CMake `check`, compiler flags, tests, or static analysis. |
| **Review** | Checked in code review where static automation does not apply. |

### Living Automated Policy

[`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl) layers Euclid's
rule responses, thresholds, architecture boundaries, call roots, SQLite validation
cases, and reviewed waivers over the analyzer baseline in
[`tools/analysis/README.md`](../../../tools/analysis/README.md).

When guidance appears to conflict, apply this precedence:

1. Safety, correctness, thread/memory ownership, and ABI contracts.
1. Active automated policy in [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl).
1. Repository rules in this guide and [Memory Architecture](MemoryArchitecture.md#allocation-and-lifetime-standard).
1. Established local subsystem conventions.
1. Upstream Odin and Julia style guides.

Reviewed waivers live in [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl)
with drift detection (`*-POLICY-DRIFT => Fail`), not inline suppression comments.
Improve weak code before requesting a waiver.

## Upstream Style Relationship

Euclid starts from the community standards for both primary languages and states every
intentional departure explicitly:

- [Odin naming and style conventions](https://github.com/odin-lang/examples/wiki/Naming-and-style-convention)
- [Julia Style Guide](https://docs.julialang.org/en/v1/manual/style-guide/)

### Odin Upstream Baseline Vs. Euclid

| Area | Upstream Odin idiom | Euclid policy & enforcement |
| --- | --- | --- |
| **Adopted baseline** | `Ada_Case` types/enums, `snake_case` procs/locals, `SCREAMING_SNAKE_CASE` constants; `-vet -strict-style -warnings-as-errors`; guard clauses; `:=` inference for calls/scalars/expressions and `[?]T{...}`. | **Adopted** (`ODIN-NAMING => Warn`, analytical Odin build). |
| **Indentation & spacing** | Hard tabs (`-vet-tabs`); column-aligned `=` in struct literals. | **4 spaces, tabs forbidden** (`COMMON-NO-TABS => Fail`, omits `-vet-tabs`); exact single space around `=`, `:=`, `::`, and `x: T` (`ODIN-*-SPACING => Fail`). |
| **Direct literal bindings** | `value := My_Struct{...}` | **`value: My_Struct = {...}`** for single mutable bindings (`ODIN-COMPOUND-LITERAL-DECLARATION => Fail`). |
| **Struct literal fields & layout** | Inline `{x = 1, y = 2}` and short positional `{1, 2}` struct literals. | **Named fields + multiline one-field-per-line with trailing commas** (`ODIN-STRUCT-INITIALIZER-NAMED-FIELDS => Fail`, `ODIN-NAMED-INITIALIZER-LAYOUT => Fail`), paired with `:aggregate_initializers` line counting. |
| **Control & `switch` bodies** | `if cond do ...`, single-line `if cond { return }`, inline `case .X: return 1`. | **Multiline braced `if`/`else`/`for`; no `do`; `case` statements after `:` line** (`-disallow-do` + `ODIN-SINGLE-LINE-CONTROL-BODY`, `ODIN-DO-CONTROL-BODY`, `ODIN-CASE-BODY-PLACEMENT` all `Fail`), paired with the flat-switch exemption. |
| **Wrapped `)` placement** | Standalone `)` or `) -> T {` on a continuation line. | **Never start a line with `)`** (`ODIN-CLOSING-PAREN-PLACEMENT => Fail`). |
| **Allocators** | Implicit default `allocator := context.allocator` omitted by callers. | **Explicit allocator required** (`ODIN-ALLOCATION-IMPLICIT => Fail`); dedicated lifetime owners in production (`ODIN-ALLOCATION-CONTEXT => Warn`, ignored in `*_test.odin`). |
| **Return arity** | 3–4 positional returns `(a, b, c, ok)` are common in `core:`. | **Max 2-tuple** (`ODIN-RETURN-TUPLE => Fail`); 3+ values require a named `Ada_Case` struct. |
| **File order & docs** | Local structs/consts mixed near procs; private helpers undocumented. | **All top-level consts/structs before procedures** (`ODIN-DECLARATION-ORDER => Fail`); **doc comment on every named procedure** (`ODIN-DOC-MISSING => Fail`). |

### Julia Upstream Baseline Vs. Euclid

| Area | Upstream Julia idiom | Euclid policy & enforcement |
| --- | --- | --- |
| **Adopted baseline** | Functions over scripts; generic dispatch (`f(x)`, `Integer`/`Number` over `Int64`); caller-side conversion; no type piracy; trailing `!` for mutation; Base argument order; `eachindex`; pass `f` not `x -> f(x)`; boundary `catch` only. | **Adopted** (review + `JULIA-NONCONST-GLOBAL => Fail`, `JULIA-CONST-MUTABLE-REF => Warn`, `JULIA-BROAD-CATCH => Warn`, JET). |
| **Wrapped `)` placement** | Trailing standalone `)` line on wrapped signatures and calls. | **Never start a line with `)`** (`JULIA-CLOSING-PAREN-PLACEMENT => Fail`); keep `::ReturnType` on that same header line. |
| **Line width** | 92 columns (BlueStyle/JuliaFormatter default). | **Hard 90 columns** (`COMMON-LINE-90 => Fail`). |
| **Naming & ABI types** | Squashed lowercase (`isequal`); unannotated arguments everywhere. | **`snake_case` encouraged** for multi-word clarity; **bridge wrappers stay symmetric with Odin** (`state_ptr` first as mutated host context) and use exact C ABI types (`Cint`, `Cfloat`, `Ptr{Cvoid}`). |
| **Docstrings** | Public/exported bindings documented; private helpers optional. | **Docstring on every named function**, including private helpers (`JULIA-DOC-MISSING => Fail`). |
| **File order, size & arity** | Consts/structs mixed freely; N-tuples common; flexible function size. | **Consts/structs before functions** (`JULIA-DECLARATION-ORDER => Fail`); **max 2-tuple** (`JULIA-RETURN-TUPLE => Fail`); **`<= 35` lines, `<= 10` CC, `<= 8` params** (`Fail`, with `AnimationLoopFiles` exemptions). |

## Global Rules

### Automated Gate Summary

Active thresholds in [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl):

| Check | Active threshold & response | Active exemptions |
| --- | --- | --- |
| Line width & tabs | `> 90` chars => `Fail` (`COMMON-LINE-90`); any tab => `Fail` (`COMMON-NO-TABS`). | Comment-only code lines; Markdown fenced blocks, tables, and link lines. |
| Leading `)` | Line starting with `)` => `Fail` (`ODIN/JULIA-CLOSING-PAREN-PLACEMENT`). | None. |
| Declaration order | Top-level `const`/`struct` after a proc/function => `Fail` (`ODIN/JULIA-DECLARATION-ORDER`). | Local declarations inside procedures/functions. |
| Odin embedded procedures | Procedure literal with a body inside another procedure body => `Fail` (`ODIN-EMBEDDED-PROCEDURE`). | Package-scope definitions, procedure types, references to existing procedures, and bodyless foreign declarations are outside the rule. |
| Function length | `> 35` executable lines => `Fail` (`ODIN/JULIA-FUNCTION-LINES-*`). | Odin `:aggregate_initializers`, Odin flat-switch, and `ReviewedComplexity` (`AnimationLoopFiles`). |
| Cyclomatic complexity | `> 10` CC => `Fail` (`ODIN/JULIA-CYCLOMATIC-*`). | Odin flat-switch and `ReviewedComplexity` (`AnimationLoopFiles`). |
| Parameter count | Odin `6–8` => `Warn`, `> 8` => `Fail`; Julia `> 8` => `Fail`. | `ReviewedComplexity` / `ReviewedDiagnosticPolicy` (e.g., 7-param Odin allocator ABI). |
| Return arity | `> 2` positional return values => `Fail` (`ODIN/JULIA-RETURN-TUPLE`). | Single named result struct, slice/collection, or union. |
| Documentation | Missing Odin proc comment or Julia function docstring => `Fail` (`ODIN/JULIA-DOC-MISSING`). | Anonymous callbacks; shared semantic multi-method Julia docstring. |
| Odin allocators | Implicit/unclassified => `Fail`; `:context`/`:heap`/`:arena`/`:hidden` => `Warn`. | `*_test.odin` ignores `:context`; production waivers use `ReviewedAllocationPolicy`. |
| Architecture & drift | Forbidden layer edge, cycle, unauthorized SDL import, or stale waiver => `Fail`. | Exact native owners in `sdl_boundary_analysis.jl`; registered `CallRootEntryPoint`s. |

### Closing Parenthesis Placement (Absolute)

In both Odin and Julia, a closing `)` MUST remain on the same physical line as the
final parameter or argument across declarations, definitions, calls, and macros.
Lines starting with `)`, `) {`, `) -> Return_Type {`, `)::ReturnType`, or `) = begin`
are forbidden without exception. Reflow earlier parameters or introduce a named
parameter/return struct rather than wrapping `)` onto a new line.

### Declaration Order

Within every Odin and Julia source file, all top-level constants and type/`struct`
declarations MUST appear before any top-level procedure or function. Do not interleave
file-private structs or constants between procedures halfway down a file.

### Function Size, Complexity, And Exemptions

Keep each procedure or function focused on one clear responsibility within `<= 35`
executable lines and `<= 10` cyclomatic complexity. Treat metric findings as design
feedback—do not extract pointless single-return wrappers merely to appease a counter.

Four built-in policies prevent style rules from penalizing clean declarative or
dispatch code (full mechanics live in [`tools/analysis/README.md`](../../../tools/analysis/README.md)):

- **Odin aggregate initializers (`odin_line_count_mode=:aggregate_initializers`):**
  Properly formatted multiline named initializers and positional array/slice/matrix
  literals of simple values collapse to 1–2 enforcement lines; inline them rather than
  wrapping struct literals in trivial helper procedures.
- **Odin flat-switch dispatch (`odin_flat_switch_enabled=true`):** A procedure with
  exactly one top-level switch (`<= 1` simple statement per case, `<= 6` simple source
  lines outside the switch, and no hidden branching/guards/`defer`/`or_*`) is exempt
  from NLOC and CC limits. Prefer one flat switch over fragmented subset switches.
- **Odin test allocators:** Explicit `context.allocator` warnings are ignored in
  `*_test.odin` so tests stay direct without artificial fixture arenas.
- **Julia animation state machines:** Registered `AnimationLoopFiles` exempt phase
  `loop`, `get_view_content`, `initialize`, and `reset_cycle_state` functions.

### Return Shape

Return one semantic value, or a two-item tuple such as `(value, ok)` when the pairing
is immediate. When three or more values travel together—or when fields carry units,
ownership, or lifecycle relationships—define a named struct instead.

### Command-Line Short Flags

For paired CLI flags, lowercase enables and uppercase disables (such as `-a`/`-A`),
evaluated left to right so the last flag wins. Unpaired actions remain lowercase.

## Package Dependency Direction

Root package `src/core` owns application composition (`Euclid_General_State`,
`Euclid_Run_Settings`), not shared leaf models. Leaf and `model` packages are
`substrate` and MUST NOT import `src/core`; `src/app`, `src/main.odin`, `src/harness`,
`src/bridge`, and `src/view` are `coordinator`s and MAY import `src/core` and
`substrate`. Consumers MUST import the package that owns a type directly without
root-core forwarding aliases.

Raylib and rlgl imports are forbidden (`EUCLID-SDL-BOUNDARY => Fail`). SDL imports are
admitted only in the exact native display, audio, icon, clipboard, timing, input, and
callback-entry owners listed in [`tools/sdl_boundary_analysis.jl`](../../../tools/sdl_boundary_analysis.jl).

## Allocation And Lifetime

Follow the normative
[Allocation And Lifetime Standard](MemoryArchitecture.md#allocation-and-lifetime-standard)
in [Memory Architecture](MemoryArchitecture.md) for storage selection, explicit
allocators, bounded arenas/TLSF pools, borrower retirement, Julia GC rooting, and
`ReviewedAllocationPolicy` entries.

## Odin-Julia Boundary Rules

- **Symmetric bridge changes:** Add or change Odin exports, Julia wrappers, dispatch,
  tests, and documentation together; do not rename or reshape one side independently.
- **Explicit ownership and lifecycle:** Document allocator/owner, mutator, and
  retirement boundary on every bridge API. Surface errors predictably rather than
  hiding failures behind silent fallbacks.
- **Julia thread affinity:** Every Julia C API call (including exception inspection
  and shutdown) MUST execute on the persistent Julia owner thread. Worker tasks MUST
  assert owner identity before calling Julia.
- **Bounded cross-thread payloads:** Cross-thread requests and events MUST use bounded
  service-owned storage or self-contained copied payloads with explicit generation
  identity, saturation policy, and completion reporting.
- **Dynamic entry-point roots:** Julia functions resolved dynamically from Odin
  (`jl_get_function`) or `Base.invokelatest` MUST be registered as
  `CallRootEntryPoint` entries in [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl)
  (`CALL-ROOT-POLICY-DRIFT => Fail`).

## Odin Rules (Required)

### Compiler Flags And Naming

Production Odin code MUST compile cleanly under:

```text
-vet -strict-style -disallow-do -warnings-as-errors
```

Euclid omits `-vet-tabs` because four-space indentation is required.

| Construct | Form | Example |
| --- | --- | --- |
| Import name | `snake_case` (prefer one word) | `strings`, `sdl`, `uiaccordion` |
| Type / Enum value | `Ada_Case` | `Scene_Command_Batch`, `Request_State.Ready` |
| Procedure / Local | `snake_case` | `publish_scene_batch`, `point_index` |
| Constant | `SCREAMING_SNAKE_CASE` | `MAX_SCENE_COMMANDS` |

Communicate domain role and units in names (`elapsed_seconds`, `command_count` over
`value`, `size`), phrase booleans as predicates (`is_ready`, `has_capacity`), and avoid
ad hoc abbreviations outside established conventions (`abi`, `ui`, `io`, `dt`, `ptr`).

### Formatting, Spacing, And Control Bodies

- **Indentation and width:** Four spaces per level, zero tabs, `<= 90` columns.
- **Separator spacing (`Fail`):** `value: int` (zero spaces before `:`, one after);
  exact single space on both sides of `=`, `:=`, and `::` (`NAME :: 5`). Never pad `=`
  for vertical column alignment.
- **Control bodies (`Fail`):** `if`, `else`, and `for` bodies MUST use braces whose `{`
  and `}` sit on different lines; `do` bodies are forbidden.
- **Switch cases (`Fail`):** Case statements MUST start on a line after the terminating
  `:` of the `case` label (empty cases are allowed).

### Declarations And Initializers

- **Direct compound literals (`ODIN-COMPOUND-LITERAL-DECLARATION => Fail`):** Single
  mutable bindings initialized directly by a typed compound literal MUST place the type
  on the declaration (`value: Type = {...}`, not `value := Type{...}`). Keep `:=` for
  calls, conversions, scalars, expressions, and inferred-length arrays (`[?]int{1, 2}`).
- **Named multiline struct literals (`Fail`):** Nonempty literals of proven struct
  types MUST name every field (`ODIN-STRUCT-INITIALIZER-NAMED-FIELDS`) and place one
  field per line indented four spaces with trailing commas and an aligned closing `}`
  (`ODIN-NAMED-INITIALIZER-LAYOUT`). Empty `{}` and array/slice/matrix literals are
  exempt from named-field layout.

```odin
// Build and validate one generation-stamped scene batch.
build_scene_batch :: proc(
    state: ^Euclid_General_State,
    generation: u64) -> (Scene_Command_Batch, bool) {
    batch: Scene_Command_Batch = {
        generation = generation,
    }
    weights := [?]f32{0.25, 0.75}
    _ = weights
    return batch, validate_scene_batch(state, &batch)
}
```

### Procedures, Resource Management, And Comments

- **No embedded procedures (`ODIN-EMBEDDED-PROCEDURE => Fail`):** Do not define
  named local helpers or inline anonymous callbacks inside another procedure.
  Define them at package scope, pass any required state explicitly, and pass the
  procedure by reference where a callback is needed.
- Pass narrow subsystem or owner pointers rather than broad state when full composition
  is unnecessary; use guard clauses to keep happy paths flat.
- Pair resource acquisition and teardown visibly (`defer` when multiple exits share
  cleanup; direct linear cleanup when a single exit is clearer). Never retain
  `context.temp_allocator` memory past its reset boundary.
- Place a doc comment immediately above every named procedure (including private
  helpers) and reusable type/enum. Document invariants, units, ownership, and failure
  behavior rather than narrating syntax.

## Julia Rules (Required)

### Formatting And Structure

- Use four-space indentation, `<= 90` columns, and functions rather than top-level
  script logic. Do not parenthesize `if` or `while` conditions.
- Keep `)` and any `::ReturnType` annotation on the final parameter or argument line.
- Mutable module state (`JULIA-NONCONST-GLOBAL => Fail`) and hidden mutable globals
  such as `const Ref` (`JULIA-CONST-MUTABLE-REF => Warn`) are forbidden; thread state
  explicitly through its owning runtime structures.

```julia
"""Return the current callback binding, or `nothing` when undefined."""
function resolve_entry(
    module_ref::Module,
    symbol::Symbol)::Union{Nothing,Function}
    return isdefined(module_ref, symbol) ? getfield(module_ref, symbol) : nothing
end
```

### Naming, Types, And Dispatch

- **Naming:** `CamelCase` for modules and types; lowercase or `snake_case` for
  functions; trailing `!` required when mutating explicit arguments beyond implicit
  `IO` or RNG advancement.
- **Generic vs. ABI typing:** Leave domain functions generic (`f(x)`, `Integer`,
  `Number`) when operations define the contract, convert at callers rather than silently
  widening/rounding inside narrow APIs, prefer `isa`/`<:` and `typeof(x)` over unused
  static type parameters, and avoid type piracy on Base types. At C bridge boundaries,
  exact types (`Cint`, `Cfloat`, `Ptr{Cvoid}`) are required ABI contracts.

### Argument Order And Control Flow

- Follow Julia Base argument order when applicable:
  1. Function/callback (`map(f, values)`)
  1. `IO` stream (`show(io, value)`)
  1. Mutated destination (`fill!(dest, value)`) — bridge wrappers MAY keep `state_ptr`
     first as the mutated host context
  1. Output type (`parse(Int, text)`)
  1. Non-mutated domain inputs, key/index before value, varargs, then keyword policy
- Pass named functions directly (`f`, not `x -> f(x)`), iterate with `eachindex` rather
  than `1:length(x)`, avoid splatting merely to collect, use `zero`/`oneunit` or integer
  literals to avoid unintended float promotion, and restrict `try/catch` to boundaries
  that translate, recover, or protect the host (`JULIA-BROAD-CATCH => Warn`).

### Embedded Runtime And Docstrings

- Keep all Julia C API work on the persistent owner thread; stop transactional bridge
  emission immediately after a failure status.
- Restrict `Base.invokelatest` to dynamic Terminal or content-reload boundaries, and
  wrap both binding lookups (`isdefined`, `getfield`) and calls in `Base.invokelatest`
  (`--depwarn=error` rejects world-age warnings).
- Every named function (including private helpers), module, and reusable type MUST have
  an attached Julia docstring (`JULIA-DOC-MISSING => Fail`).
- Animation `get_view_content` and `publish_view_content` producers follow
  [View Text Authoring](AnimationsStyle.md#view-text-authoring).

## SQLite Rules (Required)

Euclid SQL targets the repository's configured SQLite build directly. Substantive
schemas and reusable queries belong in `.sql` files under the owning subsystem's `sql/`
directory, embedded via `#load("sql/name.sql", string)` and passed as
`cstring(CONSTANT)` at SQLite boundaries; tiny transaction-control statements and
test-local SQL may remain inline.

### Automated SQL Conventions

All six SQL rules are configured as `Fail` in
[`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl):

| Rule | Required convention |
| --- | --- |
| `SQL-KEYWORD-CASING` | Uppercase grammar-selected keywords, not contextual identifiers. |
| `SQL-SEMICOLON` | Terminate each authored statement with `;`. |
| `SQL-NUMBERED-BINDS` | Use explicit positive numbered bind slots (`?1`, `?5`); never interpolate. |
| `SQL-EXPLICIT-AS` | Write `AS` wherever SQLite permits a column or source alias. |
| `SQL-PROJECTION-WILDCARD` | Name exposed result columns explicitly (`COUNT(*)` and `EXISTS` allowed). |
| `SQL-COMMA-JOIN` | Use explicit `JOIN` clauses rather than comma-separated `FROM` sources. |

Sparse/repeated numbered slots (`?5` without `?1..4`) are intentional contracts—never
renumber slots as formatting. Use four spaces, `snake_case` identifiers, and
left-aligned major clauses in review.

### Interfaces, Lifetimes, And Native Validation

- Keep runtime SQL beside its binder/decoder in `src/persistence/content/` or
  `src/persistence/userdata/` while `src/sqlite/` stays schema-agnostic. Projection
  order, bind indices, storage classes, nullability, byte-vs-char length, and units
  are native ABI contracts with Odin decoders.
- Copy borrowed column slices before statement `reset`/`finalize` when retained, and
  make transaction/conflict/ordering semantics explicit.
- Every first-party `.sql` file MUST have executed coverage in
  [`tools/sqlite_cases.jl`](../../../tools/sqlite_cases.jl) (`julia tools/make.jl sqlite-runner-test`;
  protocol details live in [`tools/sqlite_validator/README.md`](../../../tools/sqlite_validator/README.md)).

## HLSL Rules (Required)

First-party `.hlsl` and `.hlsli` files are analyzed lexically (`COMMON-NO-TABS => Fail`,
`COMMON-LINE-90 => Fail` outside comment-only lines) and validated at build time by
[`tools/shaders.jl`](../../../tools/shaders.jl) compilation, reflection, stage
interface, and uniform ABI checks.

- **Formatting & comments (Review):** Four-space indentation, same-line `{`, multiline
  braced control bodies, `PascalCase` structs, and `snake_case` fields/helpers
  (preserving `main` and HLSL semantics). Document non-obvious coordinate spaces,
  units, channel roles, and valid input ranges on entry points and helpers.
- **Host & numerical contracts (Review):** Keep vertex layouts, uniform padding,
  bindings, matrix order, projection spaces, and straight/premultiplied/additive alpha
  contracts synchronized with Odin host declarations. Guard divisions and
  normalizations against degenerate inputs where preconditions do not exclude them, and
  pair rendering changes with visual or scenario evidence.

## Documentation Rules

### Markdown Structure

- **Automated (`MARKDOWN-*`, `COMMON-*`):** Exactly one `#` H1 per file, sequential
  heading levels, language tags on fenced code blocks, repository-relative internal
  links, alt text on images, zero tabs, and **`<= 90`-character prose lines** (tables,
  fenced code blocks, and lines containing links are exempt).
- Use inline code for paths, commands, identifiers, flags, and literal values.

### Doc Comments And Docstrings (Required)

Doc comments and docstrings are mandatory source contracts and can feed the optional
generated Wiki Code reference (`ODIN-DOC-MISSING => Fail`, `JULIA-DOC-MISSING => Fail`):

| Declaration | Requirement |
| --- | --- |
| Named Odin procedure / Julia function | Required on every named binding, including private helpers. |
| Package / Module / Reusable type or enum | Document responsibility, invariants, and ownership. |
| Bridge declaration or wrapper | Document ABI inputs, outputs, mutation, ownership, and failure. |
| Non-obvious constant | Document units, sentinel meaning, or capacity policy. |

Summarize behavior and contracts—side effects, units, valid ranges, ownership transfer,
thread affinity, and failure semantics—rather than restating syntax. Remove stale
comments in the change that invalidates them.

## Error Handling, Performance, Safety

- **Boundaries & atomicity:** Validate untrusted or cross-module input at the receiving
  boundary. Build or mutate in staging, validate, and publish atomically; never swallow
  errors silently or leave partially mutated state visible.
- **Failure responses:**

| Failure kind | Required response |
| --- | --- |
| Programmer invariant violation | Assert or fail immediately with operation context. |
| Invalid external/user input | Reject at the boundary with an actionable status/message. |
| Capacity or backpressure | Return explicit status and apply bounded retry/drop policy. |
| Transactional bridge failure | Stop emission, discard staging, retain canonical state. |
| Optional presentation failure | Use a documented complete fallback. |

- **Performance & safety:** Optimize from measured workload evidence and data layout
  rather than speculative micro-syntax; follow [Memory Architecture](MemoryArchitecture.md)
  for bounded storage. Compile terminal/scenario injection paths only into debug/test
  builds, keeping production builds closed by default.

## Verification Gate

Run the narrowest relevant suite while iterating (`unit odin`, `unit julia`), then run
the canonical gate before delivery:

```sh
cmake --build --preset default --target check
```

`check` runs the validated build, Odin and Julia unit suites, authored Guide and
bridge
validation, SQLite case validation, JET analysis, and repository static
analysis (`vet` omits unit
tests; `ctest` alone omits the analytical build and analyzer). Use
`julia tools/make.jl test --with-analysis`
when changing [`tools/analysis/`](../../../tools/analysis/README.md) or
[`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl), and see
[Testing Strategy](TestingStrategy.md) for scenarios, persistence acceptance, and
headed MCP checks.

| Surface | Enforcement | Expected result |
| --- | --- | --- |
| Odin analytical build | `-vet -strict-style -disallow-do -warnings-as-errors` | Zero warnings or failures. |
| Odin & Julia tests | `odin test src -all-packages` and `src/julia/test/runtests.jl` | All tests pass. |
| Static & SQLite analysis | OdinJuliaAnalysis, JET, and `tools/sqlite_cases.jl` | Zero failures and zero unexplained new warnings. |
| Guides & bridge | `julia tools/make.jl check-guides` and `check-bridge` | Valid authored links, anchors, and bridge ABI/docs. |
| Optional Code Wiki | `julia tools/make.jl wiki` and `check-wiki` | Deterministic generated reference artifact. |

## Standard Updates

- Keep this guide and [`tools/analysis_settings.jl`](../../../tools/analysis_settings.jl)
  synchronized in the same change whenever automated rules, thresholds, or exemptions
  change.
- Document expectations, scope, and review guidance here; leave analyzer AST/protocol
  internals in [`tools/analysis/README.md`](../../../tools/analysis/README.md) and
  [`tools/sqlite_validator/README.md`](../../../tools/sqlite_validator/README.md).
- Recheck upstream Odin and Julia style updates against Euclid's intentional
  divergences rather than adopting conflicting defaults implicitly.
