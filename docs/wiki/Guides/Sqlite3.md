# SQLite Architecture

> Euclid uses SQLite for two different jobs: a packaged, immutable catalogue
> that ships with the application, and a separate writable database for durable
> user data.

## Table Of Contents

1. [How The Database Role Grew](#how-the-database-role-grew)
1. [Two Databases, Different Lifetimes](#two-databases-different-lifetimes)
1. [Packaged Content And Search](#packaged-content-and-search)
1. [Persistent User Settings](#persistent-user-settings)
1. [Shared SQLite Mechanics](#shared-sqlite-mechanics)
1. [Where To Trace A Change](#where-to-trace-a-change)
1. [What Could Grow Next](#what-could-grow-next)

## How The Database Role Grew

SQLite entered Euclid to support full-text search (FTS) over the built-in animation
catalogue. As the content model expanded, the packaged database also became the home
for localization declarations, catalogue names, editions, availability, and the
search projection. Persistent application settings later introduced a separate
mutable user database.

The two paths share SQLite mechanics, but not a schema, owner, or lifecycle. Content is
authored and built into an application asset, then admitted as an immutable generation.
User settings are read from and committed to a durable per-user file at runtime. Treating
these as one generic “application database” would obscure those distinct responsibilities.

## Two Databases, Different Lifetimes

| | Packaged content database | User data database |
| --- | --- | --- |
| Purpose | Catalogue, localization, search data, and built-in exercises | Durable user preferences, collections, saved recordings, user exercises, and opted-in Terminal history |
| Produced or changed by | Julia content declarations and the asset builder | Application startup and user-data operation owners |
| Runtime access | Read-only connection owned by the content worker | Read and write through the user-data store |
| Lifetime | Packaged asset and staged/active content generations | User-data file, admitted for the application session |
| Current publication model | Build, validate, package, then replace as a complete immutable asset | Load saved values; commit settings/collection batches and user-exercise operations through their serialized owners |
| Schema ownership | Content builder and content-store admission | `src/persistence/userdata/`, using typed definitions from `src/settings/` |

Both databases use `src/sqlite/` for explicit connection, statement, binding, and column
operations. Runtime SQL, binding, decoding, and statement cleanup live in two concrete
API sets under [`src/persistence/`](../../../src/persistence/):

- [`content/`](../../../src/persistence/content/) owns immutable database admission,
  native generation materialization, friendly-query-to-FTS compilation, and search.
- [`userdata/`](../../../src/persistence/userdata/) owns user-store admission,
  migrations, settings, collections, and their atomic commit composition.
  Its [`history/`](../../../src/persistence/userdata/history/) child keeps TEMP and
  durable history operations together, including SQLite search callbacks.

These are ordinary operation APIs, not a generic repository framework. Their SQL
files and native binding/decoding contracts have the same implementation home.
The user-store root still creates and migrates durable history tables using the
schema beside history SQL. The content builder remains a separate tool-owned writer.

Sharing the substrate does not make connections interchangeable.
The content worker keeps its connection exclusive
while servicing content requests. The settings connection is opened and admitted by the
application coordinator; settings writes run as worker-only tasks, are joined before
their payload or store can be reused, and are drained during shutdown. User exercise
operations are serialized on that admitted user connection and return copied results;
they do not borrow a second connection or run SQL from the UI or Julia host.

The UI does not issue SQL. Content requests cross the worker boundary as bounded values.
Settings and collection changes use the shared user-data save queue; Terminal history
and user-exercise operations use the same connection-admission protocol for their
worker tasks. Display drawing and controls operate on application-owned state.

## Packaged Content And Search

The packaged database brings authored and generated facts together. This ERD is a
navigation map of the domain, not a promise that every internal FTS table or compatibility
view is a stable application API.

```mermaid
erDiagram
    CONTENT_METADATA {
        text key PK
        text value
    }
    LOCALE {
        text tag PK
        integer is_default
    }
    UI_MESSAGE {
        text message_key PK
        integer native_message_id UK
        text developer_context
    }
    UI_ARGUMENT {
        text message_key PK, FK
        integer ordinal PK
        text argument_name
        text argument_type
    }
    UI_TRANSLATION {
        text locale_tag PK, FK
        text message_key PK, FK
        text template
    }
    CONTENT_SUBJECT {
        text source_namespace PK
        text animation_id PK
    }
    CATALOG_NODE {
        text source_namespace PK, FK
        text animation_id PK, FK
        text parent_animation_id FK
        integer node_kind
        integer sibling_order
        integer catalog_order
        text implementation_path
    }
    CATALOG_NAME {
        text source_namespace PK, FK
        text animation_id PK, FK
        text locale_tag PK, FK
        text display_name
    }
    EDITION {
        text edition_id PK
        text unique_name UK
        text text_language_tag
        text description
    }
    AVAILABILITY {
        text source_namespace PK, FK
        text animation_id PK, FK
        text locale_tag PK, FK
        text edition_id PK, FK
        integer is_default
    }
    SEARCH_PROJECTION {
        integer projection_id PK
        text source_namespace FK
        text animation_id FK
        text locale_tag FK
        text edition_id FK
        text display_name
        text hierarchy_path
        text semantic_text
        text aliases
    }
    BUILTIN_EXERCISE {
        text exercise_id PK
        text source_namespace FK
        text animation_id FK
        text reference UK
        text title
        integer display_order
        text instructions
    }
    RETIRED_EXERCISE_REFERENCE {
        text exercise_id
        text reference PK
        integer identity_retired
    }
    ANIMATION_SEARCH {
        integer rowid PK
        text display_name
        text hierarchy_path
        text aliases
        text semantic_text
    }
    SEARCH_TERMS {
        text word
        integer rank
    }

    UI_MESSAGE ||--o{ UI_ARGUMENT : declares
    UI_MESSAGE ||--o{ UI_TRANSLATION : translated_as
    LOCALE ||--o{ UI_TRANSLATION : scopes
    CONTENT_SUBJECT ||--o| CATALOG_NODE : appears_in
    CATALOG_NODE |o--o{ CATALOG_NODE : parents
    CATALOG_NODE ||--o{ CATALOG_NAME : localized_as
    LOCALE ||--o{ CATALOG_NAME : scopes
    CONTENT_SUBJECT ||--o{ AVAILABILITY : offers
    LOCALE ||--o{ AVAILABILITY : permits
    EDITION ||--o{ AVAILABILITY : identifies
    CATALOG_NODE ||--o{ SEARCH_PROJECTION : indexes
    AVAILABILITY ||--o| SEARCH_PROJECTION : authorizes
    SEARCH_PROJECTION ||..|| ANIMATION_SEARCH : indexed_by_rowid
    CATALOG_NODE ||--o{ BUILTIN_EXERCISE : exercises
```

`CONTENT_METADATA` describes the generated content and search generation. UI message
definitions and translations serve typed native messages; catalogue nodes and localized
names describe the Library tree; editions and availability connect authored content to
the catalogue; `SEARCH_PROJECTION` gathers text used for retrieval. Built-in exercise
rows attach bounded plain-text instructions to stable catalogue identities, while
retired-reference rows reserve renamed or deleted identifiers. Exercise text is read
on demand by the content worker and is not copied into the materialized catalogue
generation. `ANIMATION_SEARCH` is an FTS5 index over that projection, linked by
rowid rather than by a foreign key. `SEARCH_TERMS` shows the spelling vocabulary's
word and rank, not the full spellfix interface. The `animation_catalog` and
`search_metadata` views and virtual-table shadow
tables are omitted; see the [builder schema](../../../tools/content_builder/sql/schema.sql)
for their definitions and the full set of constraints.

### Build-Only Vocabulary

The builder needs human-readable terms for spelling suggestions, while the retrieval
index uses Porter stemming. It therefore builds a second, neutral-tokenized projection
from the same search text, reads its `fts5vocab` rows into `SEARCH_TERMS`, and drops the
temporary projection before commit. This is build machinery, not another packaged
content model:

```mermaid
flowchart LR
    Projection[Search projection text] --> Plain[Build-only neutral FTS index]
    Plain --> Vocabulary[fts5vocab rows]
    Vocabulary --> Terms[Packaged spellfix vocabulary]
    Plain --> Drop[Drop build-only index]
```

The builder's SQLite connection also keeps SQLite temporary work in memory. This is
separate from the two ordinary tables used for the intermediate vocabulary projection:
those exist only during construction and are removed before the database is finalized.

The lifecycle runs from content authoring through asset admission:

```mermaid
flowchart LR
    Julia[Localized declarations and search sidecars]
    Export[Canonical content records]
    Builder[Standalone content builder]
    Packaged[Immutable content database]
    Asset[Validated application asset]
    Worker[Content worker and read-only connection]
    Display[Display-owned Library state]

    Julia --> Export --> Builder --> Packaged --> Asset --> Worker
    Display -->|bounded query| Worker
    Worker -->|IDs, exercise pages, and copied text| Display
```

The builder creates the normalized tables, publishes the search indexes, and validates
the result before it is packaged. Runtime admission checks the packaged identity and
content metadata, then materializes a bounded native generation. The content service
keeps active and staged generations in dedicated service storage: reload builds the
inactive slot while the active slot remains available, then publication either promotes
the candidate or retires it. This native generation storage is distinct from both
SQLite's temporary workspace and the packaged database.

The content-reader API copies SQLite column values into the admitted generation before
stepping statements again; those borrowed column views do not escape. Query execution
likewise uses worker-local temporary storage, releases it after publishing the bounded
result, and returns identifiers and copied suggestion values—not SQLite pointers. The
display checks query and index generations before resolving accepted identifiers against
the active catalogue.

For editorial declarations and consumer behavior, see
[Localization And Editions](Localization.md). For Library search syntax and UI policy,
follow the source map below into the query compiler, worker, and coordinator.

## Persistent User Settings

The user database is not the packaged catalogue with writes enabled. It is a separate
durable file owned by the user-data subsystem. Its schema contains one `user_setting`
row per known preference, keyed by namespace and key; ordered collection placements
with optional names and notes; saved Terminal and Collection recordings; user
exercises; and Terminal history rows when the user explicitly opts in. This diagram
covers durable tables; connection-local tables are shown below.

```mermaid
erDiagram
    USER_SETTING {
        text namespace PK
        text key PK
        text value_type
        integer integer_value
        text text_value
    }
    USER_COLLECTION {
        blob collection_id PK
        text system_role
        text display_name
        integer collection_order
        integer is_read_only
    }
    USER_COLLECTION_ENTRY {
        blob entry_id PK
        blob collection_id FK
        blob parent_entry_id FK
        integer sibling_order
        text entry_kind
        blob animation_id
        blob recording_id FK
        text custom_name
    }
    USER_COLLECTION_NOTE {
        blob collection_id PK
        blob entry_id PK
        text note_text
        integer notes_on_top
    }
    USER_RECORDING {
        blob recording_id PK
        text title
        text scope
        integer format_version
        integer action_count
    }
    USER_TERMINAL_RECORDING {
        text name PK
        blob recording_id FK, UK
    }
    USER_RECORDING_ACTION {
        blob recording_id PK, FK
        integer sequence PK
        integer format_version
        blob payload
    }
    USER_TERMINAL_HISTORY {
        integer entry_id PK
        text source
        integer mode
        integer submitted_at_unix_ms
        integer terminal_generation
        integer source_revision
    }
    USER_EXERCISE {
        blob exercise_id PK
        blob animation_id
        text reference UK
        text title
        text instructions
    }
    USER_EXERCISE_RETIRED_REFERENCE {
        text reference PK
        blob exercise_id
        integer identity_retired
    }
    USER_COLLECTION ||--o{ USER_COLLECTION_ENTRY : contains
    USER_COLLECTION_ENTRY |o--o{ USER_COLLECTION_ENTRY : parents
    USER_COLLECTION_ENTRY ||..o| USER_COLLECTION_NOTE : owns_by_placement
    USER_RECORDING |o--o{ USER_COLLECTION_ENTRY : placed_as
    USER_RECORDING ||--o| USER_TERMINAL_RECORDING : named_in_terminal
    USER_RECORDING ||--o{ USER_RECORDING_ACTION : contains
```

The note link is enforced by the store, not by a foreign key. Installed-animation
IDs resolve through the application catalogue, not through a foreign key across
database files. See the [user-data SQL](../../../src/persistence/userdata/sql/) for
the table constraints.

The value type selects which scalar column is populated: booleans and integers use
`integer_value`; closed application enums use `text_value`. The `src/settings/` catalog
defines the known keys, value kinds, defaults, and validation. Unknown keys are not
loaded into application state. A reset deletes the saved row, allowing the current
application default to apply; it does not store a duplicate default.

```mermaid
sequenceDiagram
    participant App as Application coordinator
    participant Store as User-data store
    participant View as Display runtime
    participant Pool as Worker-only task pool

    App->>Store: Open or admit user database
    App->>Store: Load known settings
    Store-->>App: Validated typed values
    App->>View: Start with saved values and explicit overrides
    View->>Pool: Submit coalesced user-data changes
    Pool->>Store: Commit one transaction
    Pool-->>View: Joined save outcome
    View->>Pool: Drain accepted saves during shutdown
    App->>Store: Close after view teardown
```

### Loading And Saving

The store contains window, rendering, drawing, and interface preferences plus ordered
collections and placements. They share one serialized worker-only transaction queue.

- **Load order:** defaults, saved values, then explicit launch overrides.
- **Invalid data:** invalid known rows are ignored and reported. Failed reads or
  explicitly requested stores are not silently presented as successful loads.
- **Commit:** coalesced typed batches are validated and committed atomically. Failed
  batches remain uncommitted and retained for retry or reporting.
- **Shutdown:** accepted writes drain before the coordinator closes the store.

The Settings save line reports aggregate durability:

| Status | Meaning |
| --- | --- |
| Pending | Accepted edits have not yet committed. |
| Saving | A transaction is active. |
| Saved | No queued edits or unresolved failure remain. |

A failed batch stays unresolved until a committed batch covers its revision.

### User Exercises

User-authored exercises live in the same writable user database but use their own
`user_exercise` records and `user_exercise_retired_reference` reservations. Each record
has a stable UUID, an associated animation UUID, a friendly alias, a title, and
plain-text instructions. The user store serializes create/update/delete and read/list
operations on its admitted connection; callers receive copied, bounded summaries or
instruction text. Built-in exercise rows remain in the packaged read-only content
database and are served by its content worker. Neither namespace is imported into or
merged with the other.

Aliases are unique lowercase ASCII values of 1-16 bytes. Renaming or deleting an
exercise reserves its old alias; deletion also retires its UUID. A rename preserves the
UUID. Reusing a retired alias or identity is rejected, and an update cannot change the
UUID. Titles are nonblank valid UTF-8 of at most 256 bytes; instruction text is
nonblank valid UTF-8 of at most 32 KiB. NUL bytes and over-limit values are rejected.
The persistence transaction also rejects records whose animation UUID is unavailable.
These are per-database identities: user-reference portability between machines is not
promised.

### Collection Mutations

Favorites and custom collection edits use immutable replay followed by transactional
replacement of the validated final snapshot—not cascading deletes or delta writes.

| Operation | Durable contract |
| --- | --- |
| Create | Carries a UUID and copied bounded name; appends a unique positive custom order. Empty heads need no placeholder entries. Favorites retains order zero. |
| Rename | Copies bounded nonempty text. Equal display names are valid. |
| Move | Captures both adjacent head UUIDs and swaps existing positive orders without arithmetic. Replay rejects a neighbor that is no longer adjacent. |
| Delete | Captures the custom UUID and retires all owned groups, placements, and aliases without allocation or changing canonical animation identities. Favorites and read-only heads reject deletion. |

Editor flushes precede deletion in immutable operation order. A stale delete rejects
the entire transaction; it cannot resurrect an owner or partially save an earlier rename.

### Animation Membership

One placement represents membership; there is no separate join table. A placement
targets either an installed animation or a saved recording, or represents a group.
For installed animations, model validation and a partial unique SQL index enforce
one occurrence per destination, including nested placements.

- **Add:** appends a root placement.
- **Remove:** captures collection, parent, placement, and target identity.
- **Re-add:** creates a fresh UUID, canonical label, and end position.

Membership uses the same replay and complete-snapshot transaction path as other edits.
Schema v2 is updated in place for disposable development databases; there is no
migration or reset fallback.

### Collection Notes

`user_collection_note` stores at most 4096 UTF-8 bytes and the placement's reading
order, keyed by `(collection_id, entry_id)`. Reads and writes validate the active
user-owned installed or recorded animation placement on the serialized worker
connection. Notes are not embedded in the replay `Set`: snapshot replacement can
temporarily remove placements, so orphan notes are deleted only against the final
committed topology.
An empty note keeps its row and reading-order value durable, but contributes no heading
or section while reading.

The display owns a single active-generation note buffer. Debounced immutable snapshots
join the ordinary Settings save queue; reset/reload and workspace retirement wait for a
covering commit without blocking the display thread. Shutdown performs the existing
bounded drain and exits unsuccessfully if the final note revision remains dirty.

### Recorded Animations

The connection-local journal holds the current take separately from durable
recordings and from command history:

```mermaid
erDiagram
    ANIMATION_RECORDING_DEFINITION {
        integer take_generation PK
        integer format_version
        integer next_sequence
        integer closed
    }
    ANIMATION_RECORDING_ACTION {
        integer take_generation PK, FK
        integer sequence PK
        integer format_version
        blob payload
    }
    TERMINAL_HISTORY {
        integer submission_id PK
        integer persistent_entry_id "optional durable history link"
        text source
        integer mode
        integer submitted_at_unix_ms
        integer terminal_generation
        integer source_revision
    }
    ANIMATION_RECORDING_DEFINITION ||--o{ ANIMATION_RECORDING_ACTION : journals
```

Saving a finalized take copies its ordered actions into durable storage in one
transaction. A Terminal save replaces the recording under an exact name in
`user_terminal_recording`. A Collection save creates a recording UUID and a separate
placement UUID; its notes belong to the placement, not to the underlying recording.
Collection snapshot cleanup removes unreferenced Collection recordings and their
actions. The [TEMP journal schema](../../../src/persistence/userdata/sql/recording_journal_schema.sql),
[durable recording schema](../../../src/persistence/userdata/sql/user_recording_schema.sql),
and [save/load implementation](../../../src/persistence/userdata/recordings.odin)
are the entry points for those paths.

### Replay Ownership

Replay uses a separate Store-owned TLSF `Set`. Allocation failures preserve structured
errors through rollback. Save work joins before replay sampling or store close.

### Terminal History Persistence

The durable `user_terminal_history` table is separate from the connection-local
`TEMP.terminal_history` table. TEMP rows keep Up/Down history available for the current
launch regardless of the preference and disappear when the SQLite connection closes.
Durable rows are written only for submissions accepted while the typed
`terminal.persist_history` setting is enabled. Disabling the preference hides existing
durable rows from browsing and stops future durable writes; it does not delete saved
rows or retroactively persist session-only submissions.

The history runtime owns the SQL and uses the already-admitted user-data connection,
serialized with settings and collection work through worker-only tasks. A paired
submission is transactionally associated across the TEMP and durable tables so combined
browsing returns it once. Confirmed deletion clears both tables in one serialized
transaction even when persistence is disabled. SQLite success is published only after
the worker result joins; a failed write or clear remains a visible failure, and a failed
durable insert may still be retained in TEMP so evaluation can continue.

This feature leaves `user_version` at schema version 2 and adds no migration or
compatibility branch. Pre-feature local development databases are disposable and may be
removed and recreated; wrong-application and unsupported/future-version admission
checks remain unchanged. The checked-in schema is maintained under
[`src/persistence/userdata/`](../../../src/persistence/userdata/) and
[`src/persistence/userdata/history/`](../../../src/persistence/userdata/history/).

## Shared SQLite Mechanics

`src/sqlite/` wraps the narrow native binding with explicit connection and statement
lifetimes, typed bind and column operations, and structured errors. It deliberately does
not own schemas, application records, migrations, worker scheduling, or transaction
policy. The content builder, content runtime, and user-data store each own those choices.

The [scalar-function boundary](../../../src/sqlite/function.odin) adds strict INTEGER
and callback-lifetime TEXT reads, boolean/error/OOM results, and application-only
`DIRECTONLY` registration without a deterministic flag. Validation failure retains
caller ownership; a native `_v2` registration attempt transfers destructor
notification even on failure. Replacement, unregister, and close each notify the
registered owner exactly once. Inline application adapters must outlive that
notification; SQLite does not free their surrounding owner.

The [progress boundary](../../../src/sqlite/progress.odin) tracks the connection's
installed handler. An exclusive temporary user must chain the prior handler and
restore its registration before releasing admission. History search uses this
scope together with PCRE2 cancellation, without a connection-wide interrupt or
auxdata-owned compilation. Its SQL filters full source before matching-row limits;
neither an FTS index nor a history schema change is involved.

The SQL validation runner requires an explicit `history_matches` fixture capability
for the history case. It checks the scalar's three-argument ABI using identity `1`
and the fixed literal query `source`; it does not claim to validate native grammar.
Store tests execute the real registered predicate, compiled plans, and query plans.

The vendored SQLite build includes FTS5 and the spellfix extension needed by the content
index. Runtime extension loading is not used. Connections must have exclusive,
sequential ownership; the content worker owns its connection, while the user-data store
is only handed to a settings worker for bounded work that is joined before reuse. See
[`sqlite/`](../../../src/sqlite/), the [SQLite binding](../../../libs/sqlite3/sqlite3.odin),
and [SQLite build configuration](../../../tools/build_config.jl).

The low-level binding also uses temporary scratch storage for operations such as
immutable-URI path encoding, and `SQLITE_TRANSIENT` when binding text so SQLite copies
the bytes before caller storage can expire. These short-lived mechanics buffers are
different from database-owned generations or durable rows; their exact APIs live in
the substrate rather than in consumer schema policy.

Dedicated SQL follows the [SQLite standard](CodingStandards.md#sqlite-rules-required).
The six structural rules block production analysis. Typed cases in
[`sqlite_cases.jl`](../../../tools/sqlite_cases.jl) declare actual schemas,
ordered setup/operation steps, connection requirements and explicit bindings;
every discovered first-party SQL file requires successful declared-mode coverage.
The [Euclid-owned runner](../../../tools/sqlite_validator/) uses this same native
provider in fresh disposable in-memory processes. No developer/user database is
opened. Native execution evidence does not replace the owning behavior tests.

```sh
julia tools/make.jl sqlite-adoption-test
```

Normal production analysis prepares the native runner before sending the
analyzer's immutable source snapshots. Structural capabilities, native
preparation/execution, transaction/cleanup outcomes and source coverage remain
separate report evidence; neither a successful first statement nor membership
in a case is full-file validation.

## Where To Trace A Change

| If the change is about… | Start here |
| --- | --- |
| Connection, statement, binding, or column mechanics | [`src/sqlite/`](../../../src/sqlite/) |
| SQLite native build and binding | [`libs/sqlite3/`](../../../libs/sqlite3/) and [`build_config.jl`](../../../tools/build_config.jl) |
| Content declarations, editions, or search corpus | [`src/content/localization/`](../../../src/content/localization/), [`src/julia/search/`](../../../src/julia/search/) |
| Content database schema and generation | [`schema.sql`](../../../tools/content_builder/sql/schema.sql), [`content_builder/`](../../../tools/content_builder/) |
| Content admission, named SQL, native decoding, or search execution | [`src/persistence/content/`](../../../src/persistence/content/) |
| Search syntax and query validation | [`query.odin`](../../../src/persistence/content/query.odin) |
| Content worker scheduling, generation publication, or reload lifecycle | [`src/view/content/`](../../../src/view/content/) |
| Known preference identities, defaults, and validation | [`src/settings/`](../../../src/settings/) |
| User database schema, path, admission, and transactions | [`src/persistence/userdata/`](../../../src/persistence/userdata/) |
| TEMP/durable history SQL, native rows, or SQLite search adapters | [`history/`](../../../src/persistence/userdata/history/) |
| Terminal recording journal and durable saves | [`recording_journal.odin`](../../../src/persistence/userdata/recording_journal.odin), [`recordings.odin`](../../../src/persistence/userdata/recordings.odin) |
| Startup preference loading and overrides | [`launch.odin`](../../../src/app/launch.odin) |
| Placement-name bounds, rename mutation, and inline draft admission | [`model.odin`](../../../src/collections/model.odin), [`entry_name.odin`](../../../src/view/ui/library/entry_name.odin) |
| Runtime saves and shutdown drain | [`settings_save.odin`](../../../src/view/preferences/settings_save.odin), [`shutdown.odin`](../../../src/view/shutdown.odin) |

The tests beside these modules cover substrate mechanics, database admission,
content-generation validation, settings loads and commits, and save lifecycle behavior.
Use the narrowest documented language suite while developing; use the repository's
complete `check` target when a database or lifecycle change requires full validation.

## What Could Grow Next

Further user-authored data or saved use history would need an explicit owning database,
privacy and retention policy, and deletion contract. User-created or learned data must
not silently become part of the reproducible packaged content index; keep content and
user-data lifecycles distinct unless a deliberate design gives them a safe bridge.
