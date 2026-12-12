# Jira shared presentation consumer: bounded integration proposal

Status: bounded consumer integration implemented 2026-12-11 against the
independently approved package API 1. Selection remains explicit and optional;
no installed user configuration, browser, provider or machine path is created.
Independent consumer review and external composed acceptance remain gates.

## Inspected contract and source

Read the selected `nvim-presentation` package's `docs/api.md`, activation example,
`lua/tessera_nvim_presentation/{init,native,_text}.lua`, and the host's
`docs/presentation-pilot.md`, `docs/design-system.md` and attached-panel update
implementation. The pilot's approved bounded API supersedes older proposal
names in the design-system document.

Read-time package fingerprints (not approval or release attestations):

- `SOURCE-MANIFEST.sha256`:
  `6e5c10484b0ca1f9ead03c486782cc0cd695a4057a97e11624c74e0e5cbc116a`
- `lua/tessera_nvim_presentation/init.lua`:
  `29356bc6201da84c962a8d1e5749bb4801dd83673ab3621c10d63ba540569967`
- `lua/tessera_nvim_presentation/native.lua`:
  `e18b07c463d32fcac67fd8348a84335a177d22a256f2d13e9d8fa8b7f83adb84`

Recheck approved source before switching; review may change these files.

## Selection proposal — option spelling awaits coordination

Propose this user-owned setup, consistent with explicit host package selection:

```lua
-- User selects an existing package; no installation or path discovery.
vim.opt.runtimepath:append("/path/to/selected/nvim-presentation")
require("tessera_jira").setup({
  presentation = { enabled = true },
  -- Existing explicit profiles/projects and UI Core selection remain required.
})
```

This is a proposal, **not a currently implemented Jira option**. Agree the option
shape with the host owner before exposing it. Do not persist paths in plugin
configuration, search sibling checkouts or silently install packages.

| Selection | Proposed activation behavior |
| --- | --- |
| Omitted / `enabled = false` | Existing UI remains until coordinated migration; do not load/setup the kit |
| Selected, compatible API 1 | Preflight and explicit `kit.setup()` before registering dependent presentation |
| Selected, missing/incompatible/setup failure | Diagnose and reject this presentation activation; no legacy renderer substitution |

Failure is scoped to the requested presentation capability. It does not disable
Rust executables, independent browser/plain-file use, source hooks, UI Core, or
other modules. A new standalone reader requiring the rejected presentation must
not create chrome or launch a fetch first. For an already open reader, reject a
failed reconfiguration transaction without disposing its Store, source, drafts
or existing chrome; retaining an existing owner is not activating a fallback.
Propose applying successful selection changes only to new panels, with the
selected implementation frozen for each panel lifetime. Host selection belongs
to the host; Jira must not configure it or infer approval from its presence.

Preflight checks `kit.api_version == 1`, functions `setup`, `fit`, `button`,
`compact`, `highlights`, and `kit.native.byte_span`. Protect setup failure and
cache the result for registry refresh; no require/setup, environment reads,
filesystem probes or effects inside capability refresh.

## Concrete mapping and mismatches

| Current consumer | Actual API / required consumer adaptation |
| --- | --- |
| `toolbar.draw` constructs brackets, borders, badges and padding | Delegate text construction to `kit.compact(label, cells, visual)` and `kit.button(label, cells, nil, false, "center", visual)`; the latter returns one table of three strings, not three return values |
| Local label fitting / navigation allocation | Use `kit.fit(text, cells)`; allocate bounded per-control widths and overflow in Jira, not the kit. No `draw_toolbar`, layout or target API exists |
| `hint = "active"/"expanded"/"collapsed"` | Map locally to boolean `active` / `checked`; never pass the action record or hint as `visual` |
| Marks use `"TesseraJira" .. role` | Apply `kit.highlights(visual)` roles in order through a consumer-local map to standard `TesseraUI*` groups, with full-target state painting |
| `toolbar` spans are one-based inclusive **bytes**, tested against mouse byte columns | New selected-path rectangles use explicitly named logical cell bounds; adapt mouse/keyboard coordinates before hit testing, and retain byte metadata only for compatibility |
| Extmarks consume locally computed byte indices | After writing the real chrome lines, use `kit.native.byte_span(chrome_win, row1, first_cell1, last_cell1)`; skip `(0, 0)` rather than expanding it |
| Chrome window does not explicitly set `conceallevel` | Own `conceallevel = 0` for the dedicated chrome window; kit deliberately returns empty spans for concealed windows |
| `self:update` retains only `revision/actions` | Add a validated optional status publication and fixed-row budget in the standalone adapter |
| `init.lua` projects only generation/query/mode/selection/status | Project existing MVI `loading`, `pending`, `error` into adapter presentation data; no separate Store or lifecycle |
| Late handoff rebuilds `{revision, actions}` | Carry the same optional status and busy/checked/reason fields through initial publication, transfer, rollback and reconstruction |

The package has lowercase `api_version`, no top-level `byte_span`, public tokens
table, role setter or `setup(options)`. Call `setup()` without arguments. It
registers default links and one ColorScheme handler, preserving existing user
overrides across repeated setup. Do not clear or redefine shared groups from Jira.

For selected chrome, use a local explicit map: `Action`, `Active`, `Checked`,
`Busy`, `Focus`, `Pressed`, `Disabled` to their corresponding `TesseraUI` groups;
use `TesseraUIBorder` for base borders and Info/Warning/Error/Success for notices.
Apply state overlays in the returned order with deterministic extmark priority.
Focus and press remain distinct from active module and checked state. Legacy
`TesseraJira*` names need not be globally relinked. Reader body/card redesign,
exact diff/preview styling and a generic component framework are outside this
first consumer slice.

Labels must be valid UTF-8 and at most 4,096 bytes; widths must be integers in
`0..4096`, icons at most 128 bytes. The renderer throws on invalid inputs rather
than coercing them. Use short feature-owned summaries; do not hand arbitrary
response/error text to the kit. In particular, current reader status truncation
uses byte slicing and can end inside UTF-8: it cannot safely be used verbatim as
a kit label. Preserve existing detail data and use a bounded valid summary.
Full response bodies, commands, environment, source-context userdata, native
handles, callbacks and Store references never enter `visual` or other kit input.

Kit rows do not include targets/highlight spans. Jira still owns rectangles,
keyboard order, native focus/press capture, hit conversion and dispatch. Logical
virtual cells are not screen x coordinates or `getmousepos().column` byte columns.
Use the explicitly owned nonwrapping window's native conversion; keep native
screen positions separately for stationary-release checks.

## Busy and persistent-status adapter contract

Publish the same plain presentation to the standalone or attached owner:

```lua
{
  revision = revision,
  status = { kind = "busy", label = "Loading issues", action_id = "status_details" },
  actions = {
    -- Other actions retain stable IDs and existing guarded callbacks.
    { id = "status_details", label = "Details", enabled = true, run = show_status },
  },
}
```

This is the existing host handle contract, not a kit function. Supported kinds
are `info`, `warning`, `error`, `success`, `busy`; label must be nonempty and
single-line; `action_id` must reference an enabled, nonbusy action in the same
publication. Omission clears status. Host validation occurs before replacement;
the standalone adapter should likewise retain its previous presentation on
invalid input. Check `handle:update` acceptance rather than assuming success.

Proposed mapping:

| Feature evidence | Fixed summary |
| --- | --- |
| `loading` with pending search/issue/context | `busy`: “Loading issues”, “Loading issue”, “Preparing context” |
| Pending optional local/delivery operation | `busy` with an existing operation-specific label; never imply accepted/sent |
| `error` present | `error`: “Request failed — Details”; details show existing error evidence |
| Ready/idle | Clear notice unless an existing saved/unconfirmed outcome needs a summary |
| Saved snapshot/draft | `info`: “Saved locally — not sent” |
| Existing unconfirmed delivery evidence | `warning`: explicit unconfirmed wording; no inferred retry or acceptance |
| Store terminal fault | Diagnostic notice with a native read-only Details action and Close still usable |

Derive outcome summaries from existing feature evidence, not string matching
arbitrary status messages or inventing new delivery semantics. Exact previews
and snapshots remain unchanged. Painting a notice never navigates or invokes
its details action. Explicit Details reveals the existing status in the owned
reader, with content identity/view guards; it must work without a healthy Store
for terminal diagnostics. Current Details merely toggles metadata and is disabled
with other actions on Store faults, so it is not yet this contract.

**Busy-action mapping decision:** current `pending = "search"` cannot identify
whether Search, Next or Refresh initiated it. Do not guess from labels or query
contents, or disable every action and silently remove existing supersession.
Propose adding one bounded `pending_action` ID to feature Intents/private Messages/
State, cleared on result/cancel. Map that ID to busy and duplicate-invocation
suppression; preserve other explicit superseding actions, Back, Close and Files.
This requires approval as part of the next consumer slice, not a UI Core change.
Until agreed, a fixed busy summary alone is possible but is not full busy-action
parity. The kit's `busy` role does not enforce any invocation guard.

The kit adds no Loading prefix; Jira supplies it once. Overflow must preserve
busy/disabled/reason metadata and suppress dispatch. Stock `vim.ui.select` has
no nondismissing disabled-item contract; this is a native menu-adapter gap, not
a missing kit renderer. The bounded proposal retains explicit explanations and
noninvocation; nondismissing reason navigation requires a separately agreed
menu behavior. Do not import host-private menus or add Snacks as a kit dependency.

## Ownership, input and budget

- Host attachment continues to use the existing public `attach_panel` handle;
  exactly one owner paints chrome. Jira passes presentation, never creates a
  second navigation/status strip beside host chrome.
- Standalone selected rendering delegates to the same package, without copying
  its implementation or importing host-private helpers. UI Core has no coupling
  to this package; the native Jira adapter consumes both independently.
- Keep `forward_press` and the native `<LeftMouse><Cmd>...` ordering that fixed
  E565. No window changes under expression textlock and no scheduled replacement
  for press forwarding that release can overtake.
- Add visual focus/press repaint at safe native boundaries without changing
  request generations or publication authority just to paint. Clear press on
  wheel, drag, geometry/revision change, tab leave and teardown, including its
  visible state. Revalidate unchanged screen cell, target and source identity.
- Coordinate F6 entry/return and Tab/Shift-Tab/arrow traversal on chrome only.
  Preserve ordinary editing keys and the exact captured content window.
- Keep two bounded bands, at most two primary actions plus overflow. Allocate
  label-aware widths so narrow Desktop Files/Jira/More remain readable. Budget a
  status row only when actual reader height permits; prioritize its Details action.
  At 35×24 retain at least ten content rows. Short surfaces compact bands and keep
  Details/Close/return/overflow reachable instead of adding rows indefinitely.
- Preserve frozen source contexts, retained no-refetch return, cached-only
  registration, cancellation and late-host transactional transfer. No status or
  highlight update may fetch, send, move focus or change source authority.

## Minimal implementation sequence after approval

1. Confirm approved package fingerprints, selection option, busy-action policy
   and bounded menu acceptance with the parent. Add explicit preflight and freeze
   selection per panel; capability refresh uses cached results only.
2. Add the local presentation adapter and selected toolbar delegation, coordinate
   conversion, role mapping and native focus/press painting. Keep unselected
   behavior unchanged; no fallback within a selected activation.
3. Project existing reader status and the approved busy-action ID, publish the
   validated status/Details contract, and preserve it through host handoff.
4. Run the matrix below against the approved actual package and actual host.
   Record source fingerprints and independent consumer review before live cutover.

## Executed tests

Use explicit `TESSERA_PRESENTATION=/path/to/selected/package` with
`nvim/tests/run.sh`, alongside `TESSERA_UI_CORE`. The runner exports
`TESSERA_TEST_PRESENTATION` for fixtures and adds the checkout to runtimepath.
No sibling discovery or download occurs; unselected suites run without the
package. `mobile_ui` enables `presentation = { enabled = true }` only when that
explicit input is present, and `presentation_dependency` verifies missing/wrong
packages disable only the selected presentation activation.

The option is the same `presentation` table used by the host composition
adapter. `enabled = true` requests the shared kit; host/registration tables are
not created or inferred by Jira.

Standalone navigation now uses `≡ / Files or ← / Jira / ×`. Committed
pagination history counts as a Back destination, including after a failed
search. The menu includes Files, Jira, `← Back`, `× Close` and feature actions.
Back and Close never consume feature slots. The default ten offline suites
passed with explicit core and presentation, including late transfer and
content-focus pointer forwarding. The real-host registration check also passed.
Local review found redundant writes could retrigger CursorMoved at the right
edge; identical chrome rows now only need their marks refreshed.

- **Activation:** omitted/false does not require/setup kit; missing, wrong version,
  missing function and setup error reject only selected activation before chrome/
  operation. Failed reconfiguration preserves an existing reader. Repeated setup/
  ColorScheme preserves user overrides and one package handler.
- **Actual API:** verify rows, ordered semantic roles and native byte spans with
  the real package, not only mocks. Reject opaque visual values, oversized labels/
  widths, malformed UTF-8 and empty spans without styling fallback.
- **State/status:** pending origin distinguishes Search/Next/Refresh; stale results
  cannot clear a newer busy notice; error retains committed query/page/history.
  Details works during loading/faults, status survives scrolling, omission clears,
  invalid replacement preserves previous publication. No acceptance inferred from
  rendering or successful Store admission.
- **Geometry/input:** Desktop 35×24/80×24, Mobile 35×24/80×24/160×24 and short
  35×16/35×10; actual content-height and nonoverlapping full-target assertions.
  Test CJK, combining marks, joined emoji, tabs and `ambiwidth` modes with rendered
  native grids; zero-width/concealed/closed-window span handling.
- **Interactions:** content-focused real press/release at borders/padding/interior;
  E565 regression, wheel-after-press clearing, drag/resize/tab/teardown rejection,
  disabled/busy overflow and keyboard focus distinct from active/checked state.
  No double dispatch or geometry shift from state painting.
- **Composition:** both host/module load orders; one chrome owner; exact cursor/
  source/preview preservation during late transfer and rollback; status copied in
  every initial/updated presentation; Files→Jira no-refetch and no background focus
  theft. Selected-kit failure must not take down unrelated host modules.
- **Regression:** existing nine Jira suites, actual-host `host_registration` and
  opt-in real-binary `binary` fixture, plus selected-path theme/status/input cases.
  Parent-owned host/gallery checks remain with their owners.

Physical phone targets, live service behavior and physical palette contrast
remain separate acceptance evidence.
