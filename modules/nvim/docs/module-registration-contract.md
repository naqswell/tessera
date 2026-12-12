# Optional module registration, version 1 — proposal

Status: **contract approved; host implementation pending independent code
review and real-adapter composition**. Review extraction and host cutover remain
separately gated. Implementation notes are in [module-registry.md](module-registry.md). The
implemented `attach_panel` version 1 API remains unchanged.

## Boundary

The host owns discovery, shared navigation/action presentation, active styling,
capacity, focus routing, input guards, and native source-context snapshots.
Modules own operations, view models, domain validation, authentication, source
binding, persistence, protocols, processes, recipients, and delivery.

Use idiomatic Lua for this native Neovim UI boundary. Existing module Rust
runtimes retain substantive validation/persistence/protocol/process semantics.
The registry must not duplicate those rules, launch a Rust helper to render
local controls, introduce FFI, install modules, or become a package manager.

One registry serves all optional modules. Review and Jira do not get separate
registration systems or host-specific transport adapters. Registration does not
require a panel or a single content window: Diffview and other multi-window
views remain supported through ordinary action contributions and context.

## Exact proposed API

```lua
local owner = {} -- stable opaque identity for this loaded module instance
local handle, reason = AgentLayout.register_module({
  version = 1,
  id = "example",
  label = "Example",
  owner = owner,
  refresh = function(context)
    -- Read cached capabilities/view state only. No processes or operations.
    return presentation_for(context) -- { revision, actions, entries }
  end,
})

local accepted, reason = handle:update({
  revision = 1,
  actions = {
    {
      id = "open",
      label = "Example",
      enabled = true,
      priority = 100,
      run = function(context) open_example(context) end,
    },
    {
      id = "inspect",
      label = "Inspect selection",
      enabled = true,
      priority = 50,
      run = function(context) inspect_example(context) end,
    },
  },
  entries = {
    {
      id = "main",
      action = "open",
      surfaces = { "activity", "general" },
      selected = false,
    },
    {
      id = "selection",
      action = "inspect",
      surfaces = { "context" },
      selected = false,
    },
  },
})

handle:dispose()
```

- IDs and labels are nonempty strings. Owner is an opaque Lua table compared by
  identity, retained by the module rather than recreated on each update.
- Unsupported versions and malformed registrations return `nil, reason`.
  Same ID + same live owner and identical registration metadata returns the same
  handle. Label and refresh callback are immutable registration metadata:
  repeating registration with a different label or callback returns
  `nil, "registration metadata mismatch"` without modifying the live handle.
  A conflicting owner returns `nil, reason` and cannot replace or dispose it.
- Update atomically replaces the presentation. Revision is a non-nil scalar
  string or number; equality is an invalidation marker, not a domain sequence
  number. Every accepted update advances the host's private generation, even
  if the supplied revision is unchanged.
- Action and entry IDs are unique within their respective module lists. Entries
  must reference an action in the same update. Invalid updates return
  `false, reason` and retain the old presentation.
- Actions contain the single authoritative label, enabled state, priority, and
  callback. Entries choose surfaces and selected state; they do not copy or
  override callbacks. Disabled actions are visibly unavailable and never run.
  An action may include `unavailable_reason`, a module-supplied display string
  for its disabled state; the host does not derive a domain explanation.
- Surface names are `activity`, `general`, `context` and, on hosts advertising
  `task_actions == 1`, `task`. Activity is
  desktop navigation; General is shared by desktop More and mobile General;
  Context is the applicable native context menu. The host may put overflow in
  its existing menus, but may not invent extra module actions or separate
  platform-specific contribution lists.
- Selected is presentation state, supplied by the module for its current view;
  the host does not infer it from the last button clicked or a buffer name.
- Update, discovery, repaint, refresh, and dispose do not invoke operation
  callbacks, select a view, switch tabs, request data, run processes, or change
  source state. `refresh` is a presentation callback, never an operation.
- Dispose permanently revokes that handle and its registration generation.
  Every subsequent update on that handle returns `false, "disposed"`.
  Re-registering the same ID and owner after disposal creates a **new handle and
  generation**; it cannot reactivate an old handle.
- Dispose is idempotent. A stale dispose checks its own registration identity
  and cannot remove or mutate a later registration, even with the same owner
  table. It invalidates contributions and pending input for its own generation
  only. Modules detach their own panel handles and cancel their own work;
  registry disposal does not call operations or close content.

`AgentLayout.module_snapshot()` returns a fresh read-only metadata list:
`{ { id, label, revision, generation }, ... }`. It exposes no callbacks, private
owner tokens, credentials, or domain state. An absent module has no entries,
disabled placeholders, or startup side effects.

## Optional mobile project status

`handle:project_status(entry_id, function(root, read, publish, surface) ... end)`
links one local entry to a project summary. Register before the first
update. `root` is the canonical Git worktree. When `read` is false use
cached state only. A tap on the project title permits a fresh local read;
`vim.g.tessera_project_status = true` also permits it on entry and focus.
Never send, bind, launch a browser or contact a provider for a summary.

Call `publish(detail, compact_detail, extra, attention, destination)` on the main loop
with plain text (128 bytes maximum each). All fields describe the same
worktree. For `surface == 'task'` the host also displays optional `extra`
and may offer `attention` as the next step. This hint navigates to the
registered activity entry using a fresh source capture. A module can supply
an optional local `destination` entry ID on the `task` surface for a more
specific route. Only enabled navigation entries of that same provider may
be used; never register send or mutation actions on this surface. A task
visit requests a local read. For the project screen only the
first fitting detail is displayed, and neither changes the label used for
dispatch or the button geometry. Updates from another visit, an older
refresh or a disposed provider are ignored. No plugin code runs while
painting, resizing or scrolling the project list.

## Optional mobile Files badges

If available, `handle:file_badges(function(root, publish) ... end)` installs
a provider for explicit Files entry and Refresh. `root` is the canonical
worktree. Publish a map of relative paths to one-cell symbols, each with
`{count = positive_integer, label = plain_text}`. The host aggregates
ancestor counts, renders cached labels and opens the Attention picker.
The provider never receives tree nodes, editor handles or permission to
dispatch actions. Returning late after another visit or disposal is ignored.
Cursor motion and card rendering never call providers.

## Cached capability refresh and surfaces

`refresh(context)` is required. It returns the same presentation shape accepted
by `handle:update`; it receives a recognized frozen context, not a surface name.
The host calls it before opening a module menu or beginning a new navigation or
context-menu interaction, and when the invocation context changes. The returned
presentation is validated and accepted atomically with a private context stamp.
One accepted action map supplies every surface for that context.

Mobile hosts advertising `inline_actions = 1` also accept optional display
hints on `context` entries: `shortcut` (toolbar text), `compact` (short text)
and `badge` (compact header text). A module can supply `inline_ns` (its own
extmark namespace) even with an empty menu surface list. The inline projection
uses the same actions and dispatch checks. A trailing inline decoration after
the last byte of a line is a touch target only within its rendered cells.
Press selects that line and captures the normal
issued context and action token; drag, movement, teardown or stale release
cancels dispatch. The module owns eligibility, decoration and cleanup. Hosts
without the extension retain normal context menu behavior.

An `inline_ns` entry may provide `filter_label` (a plural noun, for example
`comments`). The mobile comparison index can offer With/Without choices from
the first such entry's visible marks. These display-only rows open a file;
they are never code selections. The module owns exact location matching and
no refresh, process or delivery is requested to calculate filter membership.

Refresh may read cached module configuration, capability selection, existing
views, and in-memory availability. It may use the module's pure cached-view
adapter. It must not run a process, read remote data, refresh a project, launch
a review, resolve recipients, change selection, or create/close windows. Missing
cached information is unavailable; it is not permission to probe.

`handle:update` remains the push path after a module changes its cached state.
It invalidates pending interaction without executing it or stealing focus.
Ordinary paint/hover does not recursively call refresh or accept a new generation.
Already-open menus never refresh themselves into a different valid operation:
an intervening update/context change invalidates the old choice. A new explicit
interaction captures context and refreshes again.

Refresh errors or malformed results fail closed for that interaction; no old
context's action map stays actionable. An adapter represents known temporary
unavailability with a valid disabled contribution rather than throwing.

Capability policy is implemented by the module's refresh adapter, without a
second host capability registry:

- Absent plugin or absent/unselected capability: omit its actions and entries
  entirely. Do not show a disabled placeholder for something not selected.
- Selected capability that is temporarily unavailable: retain its entry with
  `enabled = false` and, where useful, `unavailable_reason`.
- Selected and available capability: publish its enabled actions normally.

Required concrete examples:

| Module state | Required presentation |
| --- | --- |
| Review absent | No Review contributions on any surface |
| Review present, browser provider `none` | No browser-review entries; independently selected notes and Last Turn capabilities remain independent |
| Review notes or Last Turn unselected | Omit that capability, regardless of browser selection |
| Selected Review capability temporarily unavailable | Only that capability is disabled with its module-supplied reason |
| Jira absent or reader capability unselected | No Jira contributions |
| Jira reader selected, cached project binding unavailable | Reader contribution disabled with module-supplied reason; no project/profile probe |
| Jira reader selected with cached usable binding | Reader contribution enabled |

These are module decisions, not registry inspection of providers, profiles,
repositories, binaries, or environment variables.

### Retained views and de-duplication

A registered module ID owns its global navigation contributions. The host
suppresses legacy command adapters and automatically generated retained-panel
return entries for that same ID; it must not append a second entry in a rail,
General menu, or context menu.

The module's navigation callback uses its existing retained-view identities:
return to the applicable already-open view without fetching; otherwise perform
the explicitly requested open operation from the supplied context. Ambiguous
retained instances require an explicit module-owned choice, never a guessed
instance or an accidental fresh fetch.

`attach_panel` navigation inside a view still returns to that exact content
identity. Its view-specific actions and revisions retain their **separate
attachment lifecycle**; they are not automatically copied into the global
registry. The module explicitly publishes any desired global action. Multi-
window Review views need not attach a panel at all.

## Load order and readiness

The host installs the methods above, then emits `User TesseraHostReady` with
`event.data = { version = 1 }`. A module installs its readiness listener and
then immediately attempts registration if the supported method is present.
The same idempotent module adapter function handles the event and the immediate
check. It registers contributions and reconciles the module's **already-open**
standalone views, not merely future open commands.

Thus a module loaded first waits for host readiness; a host loaded first is
discovered immediately by the later module. Neither path scans arbitrary Lua
modules, imports an absent plugin, or launches an installer.

After an owner's first accepted presentation, the host emits
`User TesseraModuleReady` with `{ id, generation, revision }`. This is a readiness
notification, not execution authorization. Later observers use
`module_snapshot()` for catch-up; ordinary updates/disposal directly invalidate
the host's surface caches. A disposed owner may register anew, creating a new
host generation that cannot revive old input.

### Late-host reconciliation and chrome ownership

Each module keeps explicit records of its open readers, their retained domain
source bindings, content tab/window/buffer, captured Files-return origin, current
cursor/view/selection, revision, and current chrome owner. The readiness adapter
reconciles those records idempotently. It never reopens the reader, resolves a
new project from current focus, refetches data, or recaptures its source.

For a reader eligible for the unchanged `attach_panel` v1 API:

1. Verify the saved content identity and retain its current source, cursor/view,
   selection, and action state. If it is hidden, a menu/input interaction is
   active, or focus is in standalone chrome that would be removed, defer transfer
   locally until a safe foreground/content-focus boundary. Registration may
   complete meanwhile; the reader remains owned and usable by standalone chrome.
2. At that boundary, invalidate standalone presses/menu choices and advance the
   module's presentation revision. Enter a module-local transfer guard that
   suppresses its re-entrant render/reconcile work. No yield, process, fetch,
   explicit redraw, or unrelated focus change is permitted during the transfer.
3. Remove only the module's standalone chrome, then attach the host to the
   **same** content identity and publish the already-cached actions. Never create
   host chrome while standalone chrome remains an owner. The bounded synchronous
   handoff may temporarily have no chrome; every settled/renderable live-reader
   state must have exactly one owner and one chrome, never two.
4. Commit host ownership only after attachment and the first presentation update
   succeed. Restore the content cursor/view if split geometry adjusted them,
   preserve the previously focused content/other window, and release the guard.
   Repeated readiness events find the existing handle and do not transfer again.

If the host declines attachment or initial update fails, detach any returned
host handle and reconstruct the saved standalone chrome, action revision, and
view before releasing the guard. Invalidate all pre-transfer input on rollback
too. Do not retry by reopening, fetching, or selecting a different source.

Late-host support requires transactional failure cleanup: a failed host attach
must leave no accepted ownership or orphaned chrome; a failed update with a
returned handle must be recoverable through its idempotent detach. This is a
failure-injection review gate for the **existing v1 API**, not a new signature.
If that guarantee is not available, retain standalone ownership and defer
handoff rather than starting a destructive transfer. An unexpected failure
that cannot be rolled back is an explicit integration failure, not success.

If content disappears during reconciliation, abandon transfer, dispose only
owned chrome/handles, and let the module's existing cancellation/close lifecycle
handle its reader. Never recreate missing content or steal focus as recovery.
Multi-window views that do not use `attach_panel` keep their module-owned windows;
late registration contributes navigation/actions without reconstructing them.

## Source-context services

```lua
local context, reason = AgentLayout.capture_context(explicit_window_id)
local valid, reason = AgentLayout.context_valid(context)
```

No omitted-window fallback, last-active-terminal lookup, project guess, session
lookup, recipient, or delivery behavior belongs in these services.

The context is a read-only snapshot with these fields:

```lua
{
  version = 1,
  tab = tab_id,
  win = source_win_id,
  buf = source_buf_id,
  changedtick = buffer_changedtick,
  name = exact_buffer_name,
  filetype = filetype,
  buftype = buftype,
  cwd = window_working_directory,
  cwd_scope = "global", -- or "tab" / "window"
  cursor = { line, byte_column },
  selection = nil, -- or { kind, anchor = {line, byte_column},
                   --      cursor = {line, byte_column}, exclusive }
  windows = {
    {
      win = peer_win, buf = peer_buf, changedtick = peer_tick,
      name = peer_name, filetype = peer_filetype, buftype = peer_buftype,
      cwd = peer_cwd, cwd_scope = peer_cwd_scope,
      cursor = { line, byte_column },
    },
  },
}
```

Contexts are **recursively immutable**, including cursor, selection, peer list,
and every peer record. The host retains a canonical snapshot separately and
recognizes context objects by private issuance identity, not by matching fields
or accepting a caller-supplied token. Fabricated tables, copied/serialized
contexts, wrappers, mutated views, and unrecognized objects are rejected by
validation and dispatch. This is an in-process correctness contract, not a
sandbox against hostile Lua plugins. No caller-visible field can authorize a
different source or replace the canonical saved cursor.

- Capture accepts an explicit live native source window, including a floating
  editor or a Diffview pane. The exact peer set is all live windows in the source
  tab, including the primary and normal/floating content, sorted by window ID,
  **except explicitly identified owned navigation/menu chrome**. Unclassified
  windows are conservatively content; names, filetypes, and scratch status are
  not exclusion heuristics. The host tracks its own navigation/menu provenance;
  module chrome uses the explicit window-role association. There is no assumption
  that one tab equals one file or that Review must use `attach_panel`.
- A chrome window may resolve only through its explicit live content-window
  association. Activity/menu adapters capture their source window before
  moving focus into navigation. Missing or ambiguous association returns nil;
  it never substitutes a convenient buffer.
- The attachment's `origin` is for **Files return only**. It is never a source
  fallback for a panel, chrome, menu, registry action, or domain adapter.
- Names/cwd are native snapshots, not inferred repositories or project
  bindings. Domain meaning, diff sides/revisions, patch anchors, and selection
  semantics remain with the module and its existing runtime.
- Validation compares the exact peer set: added or removed content windows
  invalidate the context. Opening/closing explicitly classified navigation or
  menu chrome does not alter that set.
- For primary and every peer, validation checks tab/window/buffer identity,
  changedtick, exact buffer name, filetype, buftype, effective window cwd and
  cwd scope. Rename, `lcd`/`tcd`/cwd changes, filetype/buftype changes, role or
  association changes, and buffer replacement invalidate context even without
  a changedtick change. Private native-resource epochs also invalidate
  change-then-restore sequences; matching final strings cannot revive a context.
- Role/association epochs require an audited mutation boundary: Neovim emits no
  event for arbitrary window-variable writes. Host-owned attach, detach and
  handoff paths use the private `source_context.set_panel_role` setter, which
  invalidates the window epoch **before** a changed role or association is
  written. Repeating unchanged metadata is a no-op. Adapters use the existing
  attachment lifecycle rather than writing host-owned metadata directly.
  A new supported mutation path must join this boundary (or explicitly invalidate
  before mutation) and receive a roundtrip regression. Validation still detects
  currently differing metadata, but cannot detect an arbitrary unaudited raw
  write followed by restoration between observations. This observation-boundary
  clarification requires independent follow-up review; it is not a claim of
  interception of arbitrary Lua writes or a new public registration API.
- Cursor movement alone does not authorize a new selection or rewrite the saved
  one. Dispatch restores the **canonical captured cursor**, not a caller field or
  a later menu/current-window cursor. Native selection, when present, is captured
  before leaving the explicit source window; stale last-visual marks are never
  inferred as an active selection. Selection kinds are character/line/block,
  with native byte positions and the captured exclusive-selection setting.
- Changed, deleted, fabricated, or unrecognized context returns `false, reason`.
  The module must still perform its domain-specific validation.

## Required module adapter conversions

Restoring focus is not a substitute for passing frozen context. Registry
callbacks must use context-taking module paths; calling an old helper that
recaptures mutable current-buffer/cwd/selection state is not conforming.

**Review:** the existing no-argument snapshot helper and compose path that
recaptures context need explicit context-taking adapter paths. During cached
refresh, the Review adapter may freeze its already-loaded view/selection
metadata using the recognized native context. On dispatch it validates the
native context and its own view/revision binding, then passes the frozen source
and selection into snapshot/compose. The existing Review anchor adapter remains
the single implementation of file/revision/side/range/excerpt anchoring,
including Diffview's multi-window semantics. The registry must not infer a
repository, diff range, patch side, assignment, session, or recipient, nor create
a second anchor adapter. Direct commands may capture context once and delegate;
they may not recapture after a menu moves focus.

**Jira:** open and project-resolution paths that currently read the current
buffer/cwd need explicit frozen-input paths. The Jira adapter consumes the
validated `name`/cwd/source identity and its cached module-owned binding state,
then delegates to the existing reader/runtime boundary. The registry does not
choose a profile, inspect environment settings, interpret queries, or select a
transport. Returning to an existing reader uses its retained binding and content
identity without resolve/refetch. Late-host handoff uses that same retained
binding, not the Files-return origin or whatever file currently has focus.

Domain conversion remains in each module; presentation/context identity stays
in the host. Existing Rust runtimes remain authoritative for substantive runtime
validation, persistence, process/protocol, and delivery semantics.

## Guarded dispatch

Every surface uses the same dispatcher. It freezes owner generation,
presentation generation/revision, entry/action IDs, enabled state, source
context, tab epoch, and rendered target geometry when the interaction begins.
Mouse release and delayed menu choice must revalidate them all. Stationary
same-target mouse activation and keyboard/Escape behavior follow the host's
existing guarded chrome conventions.

On a valid explicit activation, the dispatcher resolves the **current** callback
by stable action ID, restores the captured source window/cursor, and invokes
`run(context)` once. The window and cursor come from the host's canonical issued
snapshot. It never falls back to a new owner, another source context,
or a similarly named action. It does not restore focus after the callback:
the user's requested operation may intentionally open another view.

Background presentation changes invalidate pending interaction but never
execute it. Removed/disabled actions, changed source context, replaced owners,
geometry/tab changes, and disposed handles fail closed.

## Required review and implementation gates

Before implementation, independently confirm this revised contract with the
host, Jira, and Review owners. No registry or Review cutover is authorized by
this proposal alone.

Required tests use a synthetic **third module** as well as both real adapters:

- Host-first and module-first registration, repeated readiness, and late host
  after a standalone reader is already open. Check content/source/cursor
  preservation, deferred hidden/focused-chrome transfer, exactly one settled
  chrome owner, input invalidation, injected attach/update/rollback failures,
  zero refetch/process/operation calls, and no background focus changes.
- Recursive mutation attempts on context, cursor, selection, peers and peer
  cursors; fabricated/copied/unrecognized contexts; canonical cursor restore.
  Rename, effective cwd/scope, filetype/buftype, association, peer add/remove,
  and change-then-restore invalidation, including multi-window Diffview.
- Owner conflict, metadata/label mismatch on repeated registration, atomic
  rejected updates, permanent disposal, re-registration with the same owner,
  stale update/dispose after replacement, and stale presses/menu choices.
- All capability-matrix rows above on activity, desktop/mobile General, and
  context surfaces. Assert refresh uses only cached state, all surfaces share
  the accepted action map, and absent/unselected capabilities emit no UI.
- De-duplicated registry/retained-panel navigation and exact existing-view
  return without fetching; separate attached-panel action/disposal lifecycle.
- Real Review snapshot/compose consume frozen native and anchor-adapter context;
  real Jira open/resolve consumes frozen native input. Move focus/cwd/selection
  after menu creation and verify no adapter silently recaptures a new source.

Keep existing Review behavior until its separate package, adapters, and composed
fixtures pass independent review. The approved fixed-chrome v1 implementation
and its signature are not changed by this documentation revision.
