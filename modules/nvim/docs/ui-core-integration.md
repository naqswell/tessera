# Fixed-panel UI Core API 1 integration plan

Status: host shared-core migration independently approved. Parent external
explicit-core pointer checks passed at 35/80/120 columns with stable manifests
(evidence run `mvi-acceptance-run.EQD4XJ`, exit 0).
The parent approved the API 1 implementation identified by the SHA-256 of
`SOURCE-MANIFEST.sha256`:
`1c996f66ee6be3ede7aeb1e843c9fac6ac36fe2d6da26b5bffc58ef151293970`.
The manifest and every listed file verified before host cutover. Core remains
an independently selected, uncommitted checkout, package version `0.1.0`.
No dependency was installed, linked, cloned or copied into the host.

## Implemented migration and launch contract

`panel_core.lua` preflights the explicitly discoverable `tessera_ui_core` module.
`panel_interaction.lua` now contains only the feature reducer, bounded snapshot
hook and Executor factory. All generic Store/subject/serializer code was removed.
`panel_chrome.lua` constructs the real API 1 Store and retains the native
coordinator, resources, authority, ownership and metadata-only trace.

Captured immutable userdata never crosses core admission: the ordered command
projects known fields into a plain Intent. Arbitrary public action identifiers
are interned as short private control keys. Public revisions stay in native
authority snapshots, not model State. State reads are detached `getState`
results. Native guards require active core lifecycle; update results also check
ownership and failure accounting rather than equating admission with success.
Construction happens before native setup or dependent action registration.

Missing/incompatible core disables fixed-panel interaction with a diagnostic;
public attachment returns nil without native mutation. Plain file UI and the
independent registry remain available. No bundled fallback Store exists.

For an explicitly selected launch (substitute the chosen existing checkout):

```sh
TESSERA_UI_CORE=/path/to/selected/ui-core \
  nvim --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_UI_CORE)'
```

This affects only that launch. The host does not read this environment variable
automatically or infer a sibling path. No installed/global configuration was
changed. Since an installed config may point at this checkout, the dependency
must be explicitly selected before the next panel/Rex launch.

Host fixture selection uses `TESSERA_TEST_UI_CORE`; `panel_test_init.lua` adds
that explicit checkout for child editors. Direct composition scripts also use
`--cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_UI_CORE)'`.

```sh
TESSERA_TEST_UI_CORE=/path/to/selected/ui-core \
  nvim --headless -u NONE -i NONE -l tests/check_panel_interaction.lua
```

Run from `nvim/.config/nvim`, with the existing isolated XDG fixture setup for
attached UI tests. Core checks run from the selected core checkout:
`luajit tests/run.lua` and
`nvim --headless -u NONE -i NONE -n -l tests/nvim.lua`.

### Migration review notes and evidence

The implementation self-review checked construction failure, admission-versus-
execution returns, snapshot ownership, native continuation after terminal latch,
deferred retirement, failure cleanup and provenance. Construction was moved
before native setup so a throwing constructor or invalid Store surface cannot
reconcile the file layout, register actions, change roles or create chrome.
No Git, domain persistence or process-launch behavior was added.

The native MVI fixture includes a State-observer fault during update: core
latches faulted, later observers are skipped, native paint does not run, public
update reports failure, and native cleanup/completion occur once. A new panel
can subsequently attach. Pure feature tests use two real core Stores to verify
fault isolation and reducer mutation-before-throw preservation.

Both core runners passed 28 conformance cases plus import isolation and the
counter example. Thirteen host checks passed with the explicit core checkout:
`panel_interaction`, `panel_dependency`, `panel_mvi`, `panel_chrome`,
`module_registry`, `module_registry_ui`, `module_late_host`, `native_panel`,
`jira_entry`, `mouse`, `file_return`, `review_ui`, `layout_state`.
Dependency rejection covers five cases: absent module, unsupported API, invalid
module surface, invalid Store surface and throwing constructor. The fixture
uses disposable no-swap children so unsaved synthetic edits cannot create a
recovery prompt in the next case. It verifies native resources, mappings, focus,
file layout and fixture persistence are unchanged. Actual Jira composition passed
both load orders; actual Review composition passed all 16 capability/load-order
combinations. These remain offline fixture results, not provider delivery.

The chrome fixture can save synthetic terminal-grid captures by setting
`TESSERA_TEST_EVIDENCE_DIR`. Inspected 35×24 and 80×24 Mobile captures show all
six chrome rows/borders and 15 content rows, with retained reading position.
These are rendered Neovim grid captures, not physical-phone/Rex screenshots.
Independent migration review and the parent's external stable-snapshot pointer
rerun remain gates before live verification.

### Migrated runtime fingerprints

SHA-256, uncommitted host source; paths relative to `nvim/.config/nvim`:

| File | SHA-256 |
| --- | --- |
| `lua/panel_core.lua` | `72f7efba4ed74976c60fcceb598069bc80574e6dac8b9083409f7595d1e28e71` |
| `lua/panel_interaction.lua` | `8732d5e04ad13bb0333d809f65872d5816219b52079c9509fd74f42ce8d53b45` |
| `lua/panel_chrome.lua` | `81b2a3fe94cf2dd57e97bd1938ab93991dba16816ca8fe7f0c7bdccb9e82b62e` |

The source-to-destination relationship is explicit: host reducer/Executor and
native feature adapters remain host-owned under the repository MIT notice;
generic Store/subject code and generic conformance were removed from the host,
not recopied or relicensed. The separate approved core's manifest, LICENSE,
UPSTREAM attribution and file-level notices own its mixed Apache-2.0/MIT
derivation. Host feature tests exercise the real dependency rather than retaining
a translated generic conformance suite.

The sections below preserve the reviewed seam and migration input manifest.
They specify ownership and the intended gates, not a second runtime framework.

The inspected sibling core `docs/api.md` and `docs/conformance.md` still label
themselves drafts. The approval reported by the owner is separate from those
file headers. The fingerprints below identify the contract actually inspected;
implementation review must reconcile any subsequent contract changes.

## Patch boundary

| Current source | Post-approval responsibility |
| --- | --- |
| `lua/panel_interaction.lua`: `initial`, `reduce` | Host feature model and pure reducer; no core/domain/native imports required |
| Same file: default `execute` branches | Host feature Executor using `executor.execute(intent, ctx)`; authorize first, dispatch private Msgs, invoke guarded adapter effects |
| Same file: `subject`, Intent serializer, observer/lifecycle plumbing | Remove at cutover; use only `tessera_ui_core.new` |
| Same file: `reducer_input`, `source_context.readonly` inside Store | Replace with a bounded feature `snapshot(kind, value)` hook; no generic graph copier |
| `lua/panel_chrome.lua`: `make_store`, effects, navigation coordinator | Construct API 1 Store; retain native resources, authority checks, effect cleanup and one executing Label subscriber |
| `lua/agent_ui.lua`: expression mapping capture | Keep capture-only immutable mailbox and ordered command admission |
| `lua/layout_ui.lua`: `attach_panel` and panel setup | Availability guard before dependent registration, reconciliation or native mutation |

`panel_interaction` may remain the feature module name, but must not remain an
alternate Store implementation or old-API compatibility framework. Implement
only the panel reducer, schema hook and Executor factory there. Generic queues,
subjects, snapshots, terminal policy and conformance belong exclusively to core.

### Feature flow

1. Expression mapping captures coordinates, lifetime, presentation and resource
   lookup tokens into the host mailbox. Zero Store execution under textlock.
2. Ordered `<Cmd>` consumes that immutable envelope and constructs an explicitly
   enumerated plain Intent table. Do not pass the existing read-only userdata to
   API 1 or attempt to transport it with `pairs`, deepcopy or serialization.
3. Core snapshots/admit; feature Executor validates immediate native authority.
   It uses `ctx.dispatch` synchronously, and reads `ctx.getState()` before effects.
4. Private Msgs remain `present`, `geometry`, `cancel`, `failed`, `consumed`,
   `menu_open`, `menu_close`, `press`, `release`, `activate`, `select`,
   `navigation_pending` and `navigation_result`. Remove the unused model
   `dispose` branch/lifecycle field in favor of core lifecycle; do not add a
   competing model disposal state machine.
5. The Executor commits pending navigation, then publishes
   `NavigationRequested` using `ctx.publishLabel`. The one existing native
   coordinator resolves IDs, revalidates each native step and admits a result
   Intent. Only its matching success Msg changes selected-view State.

Windows, buffers, source contexts, cursor/view snapshots, callbacks, display
labels, original action identifiers and arbitrary public presentation revisions
stay in `panel_chrome` adapter tables. Private integer tokens resolve those
resources. Exact origin return, no-fetch retained readers, immediate update/
dispose revocation, applied-paint caching, window ownership and deferred
retirement remain host responsibilities.

## Bounded feature snapshot hook

Use four explicit schemas, with per-kind required/optional fields and unknown
field rejection. Copy only the listed scalar fields and known nested records;
never recursively walk arbitrary objects. The hook must have no Store/native
calls, retained output references or input mutation.

| Kind | Allowed model shape |
| --- | --- |
| State | `lifetime`, `presentation`, `geometry`; optional `selected`, `menu`, `pending_navigation`, `selected_view`, `navigation_error`, `failure`; optional `pressed = { id, token, row, col }`, `activation = { id, token }` |
| Intent | Discriminated by `kind`: present/paint/geometry/cancel/menu_close/navigation_result/press/release/activate/select/focus_content/wheel/menu/navigate; only fields consumed by that branch |
| Message | Discriminated by the private Msg list above; only its reducer fields |
| Label | Exactly `kind = "NavigationRequested"`, `origin_ref_id`, `request_id`, `lifetime` |

Common branch fields are `lifetime`, `presentation`, `geometry`, `id`, `token`,
`row`, `col`, `request`, `success`, `view`, `navigation`, `surface`, `key`,
`cancel_navigation`, `view_left`. Their presence is branch-specific, not permission
to put every field on every value.

Proposed concrete bounds: at most 16 root fields, nesting depth two, at most four
fields per nested record; finite integral numeric tokens/coordinates within
Lua's exact integer range (nonnegative, positive where an issued ID is required).
Booleans are actual booleans. Strings are fixed enumerations or private control
keys of at most 64 bytes. Enumerate wheel keys, menu surfaces, view values and
failure codes; reject unknown kinds/keys, metatables, cycles, userdata, functions,
threads, NaN and infinity.

Avoid imposing a new length/type restriction on the public attachment API.
Intern arbitrary action IDs into short private control keys and resolve them in
the adapter; keep display text and original IDs outside State. Use the existing
presentation generation as the model revision, keeping the original revision
only in native authority snapshots. The current reducer's optional `revision`
field is redundant and can be removed from the internal schema. This is a
feature projection, not serialization of a recognized source context.

## API consumer mismatches to handle explicitly

- Core accepts plain root tables only. Current `contexts.readonly` envelopes are
  userdata: explicitly project them at command admission, before core snapshot.
- Replace `state()` with `getState()` and handle `nil, code`; never index a failed
  read. `status()` exposes only `lifecycle`; remove assumptions about `draining`,
  `revoked`, `faulted`, `cleaned` booleans.
- Track native cleanup completion and in-flight effect guards in the adapter,
  not by recreating core lifecycle. Authority predicates additionally require
  `status().lifecycle == "active"` after each callback-capable operation.
- `accept() == true` means admitted even if synchronous execution subsequently
  faults. Public `handle:update` must combine admission with current ownership,
  active lifecycle and native failure accounting. Reentrant admission retains
  its current meaning; it cannot promise paint completion before returning.
- API 1 emits State for equal-valued reductions. Coalesce feature paint only;
  do not add equality suppression to core or coalesce user actions.
- State-observer reentry returns `false, state_observer_reentry`, not an exception.
  Update tests accordingly. Presentation-only observers remain mandatory.
- Unexpected observer/Executor faults are terminal. Remaining observer traversal
  is skipped on termination; the prototype's disposal `A,B` expectation is not
  API 1 behavior. Use core's independently reviewed transcripts, not legacy
  prototype expectations as substitute conformance.
- Expected native operation failures must be caught by the feature Executor/
  coordinator and represented as failure Msgs/result Intents. Do not rely on a
  generic core `failed` callback or recover a terminal observer failure.
- `onFault(code)` runs at finalization, not necessarily at the instant of latch.
  Native continuation checks core lifecycle immediately; `onFault` records only
  a fixed diagnostic and revokes host ownership. `executor.dispose` owns cleanup
  after callbacks unwind. Failed construction has not transferred ownership:
  host attach must roll back its own partial resources.
- Core has no trace API or arbitrary options such as `authorized`, `effect`,
  `trace_limit`, `cleanup`, `failed`. Keep bounded, opt-in metadata-only tracing
  at host Executor/effect/admission boundaries. Do not patch core for diagnostics.

These are known consumer adaptations, not requests to change API 1. No blocker
to the inspected surface is identified; exact approved implementation identity
and its tested terminal behavior remain prerequisites.

## Explicit dependency preflight

After approval, use an explicitly selected existing checkout on runtimepath
(or package.path in pure tests). Before registering dependent panel actions,
guarded `require("tessera_ui_core")` must succeed and return a table with
`API_VERSION == 1`, a package-version string and `new` function. Check the
constructed Store's documented method surface before exposing a handle; if
construction/surface validation fails, roll back only host-owned setup.
Structural checks are not conformance certification.

Record package version and the exact composition-tested core source manifest
separately from API compatibility. Do not invent a core Git revision or treat
the upstream Kotlin pin as a core revision. Resolve one explicit dependency;
no automatic `packadd`, search of sibling folders, download, clone, install link,
updater or bundled-Store fallback. No automatic runtime hot-swap of an active
Store; explicit reload uses normal owned teardown.

Missing, failed-load or unsupported core disables only dependent fixed-panel
interaction before its actions/mappings/autocmds are registered. Keep loading
the host's plain file UI and independent registry/context contracts. Audit
`agent_ui` and `layout_ui` callers so disabled panel entry points safely no-op.
`AgentLayout.attach_panel` remains callable and returns nil before reconciliation,
window-role writes, mappings or focus changes. A fixed diagnostic explains that
fixed-panel UI requires an explicitly selected UI Core API 1; no raw load error.

Preserve all files, drafts, receipts, histories, configuration and external
ownership. Nil attachment is not proof that a plugin successfully falls back:
test each actual adapter's existing optional-host behavior. A plugin that itself
requires core must independently disable its dependent feature; host must not
manufacture standalone success or provide a substitute Store for it.

## Verification plan after approval

1. Run the core owner's standalone Lua and Neovim/LuaJIT conformance tests on the
   exact approved checkout, using their actual commands and recording versions.
   Do not mock Store semantics or duplicate its universal conformance suite.
2. Test the feature snapshot's exact schema, bounds, detached nested inputs/
   outputs and rejected resource objects. Exercise reducer mutation-before-throw
   with the real core; verify prior State preservation.
3. Isolated host+core runtimepath composition, both load orders: core import is
   setup-free; no bootstrap execution; one coordinator subscribed before initial
   admission. Record resolved paths locally, never in tracked machine config.
4. Missing core, API mismatch, invalid module surface and construction failure:
   ordinary file opening/editing works; no panel actions/effects or ownership
   writes; public attach returns nil; persisted fixture bytes remain unchanged.
   A tiny mock module is appropriate only for dependency rejection, never Store
   behavior. Verify actual optional-host plugin behavior separately.
5. Run adapted `check_panel_interaction`, `check_panel_mvi`, `check_panel_chrome`,
   registry/UI/late-host/native-panel checks against the real core. Preserve
   idle expression-capture zero execution and ordered press/release; native
   update/dispose aborts; OptionSet same-replacement paint; implicit retirement;
   stale/disabled menus; owned cleanup; hidden updates; bounded trace.
6. Actual Jira/Review offline fixture composition, exact source/content/view,
   no-fetch return and geometry at 35×24 and wide Mobile. Independent migration
   code review, then parent-owned stable-snapshot pointer acceptance. Neither
   pure conformance nor fixtures certify live Rex/browser/phone behavior.

Preparation added no availability mock. The implemented migration now exercises
the real preflight/attach seam in `check_panel_dependency.lua`, using mock modules
only to inject dependency rejection; every Store behavior test uses real core.

## Source and provenance manifest

Read-time SHA-256 fingerprints, 2026-12-11; host pilot files are uncommitted.
This is the migration input manifest, not an extraction or core test claim.
Recompute at actual cutover and record source-to-destination portions, test
derivations, applied changes and the approved core manifest.

| Source | SHA-256 |
| --- | --- |
| Host `LICENSE` | `3dfa16e69c8eb97155b7e03c682da131da538e0895e719748047e56ae5fef8be` |
| Host `lua/panel_interaction.lua` | `4ec98af05599aad171bd9839ad31a14057d8bec87ee21a95511837e5a4296c99` |
| Host `lua/panel_chrome.lua` | `e6db2218d5d6faccf5d9e0ea1fcaab1be65c779be5c3c08ac38f46b7217fb740` |
| Host `tests/check_panel_interaction.lua` | `c689570ef5e312e144198fa191ac76b9e667431544269f865f2a2b2fe70be582` |
| Host `tests/check_panel_mvi.lua` | `187fd3639c8660929b7a2eecd46ee3511b02c63dfb358a4b44600ccd26118c65` |
| Core `docs/api.md` | `8db8982e0c56a1c94da00904f2b0fb0f8bd1d9610d8430bdc5f75c19e91f3dcd` |
| Core `docs/conformance.md` | `2e315a2966c45eac556abc2663abc29467122623267194640f1e9a3db2cec54d` |
| Core `docs/provenance.md` | `0f505eec550c924a4aa056ffc6bf85117fff7c78db749d9e9dcd22847fb518d9` |

Host Lua/test paths above are relative to `nvim/.config/nvim`. Preserve the host
MIT notice, copyright (c) 2026 naqswell, for retained/extracted substantial host
feature code. Generic semantic translations and translated tests require the
core owner's file-level Apache-2.0 attribution treatment in `docs/provenance.md`,
including the pinned MVIKotlin source identities and changed-file notices.
No vendored Kotlin files does not imply MIT-only provenance. No sources or
licenses are copied into the sibling core by this host preparation.
