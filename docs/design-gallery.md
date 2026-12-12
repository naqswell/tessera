# Offline design gallery

The gallery exercises the current host adapters with synthetic data and, for
strict target runs, the explicitly selected API 1 presentation kit. It records
observations of migrated components; it does not certify physical contrast,
phone or touch behavior, runtime parity or full design-system acceptance, and it
does not implement a second renderer. Independent follow-up **approved the
scoped offline gallery**, resolving all three P2 findings with no blockers. The
parent subsequently opened the first visible gallery through its Rex workflow.

The earlier "before kit" pilot material below is retained as history. Current
target-contract evidence uses the real kit. A run without it is no longer
equivalent for migrated presentation assertions because the host delegates
button, compact and persistent-status rendering to the selected kit.

## Reproduce

Requires existing Neovim, Python 3 and already installed plugin assets. No clone,
installation, provider, browser, Rex command or live service is part of the run.
From the host repository:

```sh
export TESSERA_GALLERY_PACK="/path/to/existing/nvim/site/pack/core/opt"
# Required when the selected host snapshot depends on the shared core:
export TESSERA_GALLERY_UI_CORE="/path/to/existing/ui-core"
# Optional, explicitly selected plugin checkout:
export TESSERA_GALLERY_REVIEW="/path/to/existing/tessera-review"
# Required for strict target-contract runs of migrated presentation:
export TESSERA_GALLERY_PRESENTATION="/path/to/existing/nvim-presentation"
python3 tests/design-gallery/run.py --output "/path/to/new/gallery-results"
```

`TESSERA_GALLERY_PRESENTATION` is copied explicitly and passed to the fixture as
`TESSERA_TEST_PRESENTATION`. The host's `panel_test_init.lua` then sets
`vim.g.tessera_host_options={presentation={enabled=true}}`; the gallery bootstrap
calls the real host adapter's `configure` with that option. Target runs assert
that the option, activation and API version 1 reached the bootstrap. There is no
sibling discovery, fallback renderer or installation.

`TESSERA_GALLERY_JIRA` may select an existing checkout for snapshot inventory;
its offline renderer composition is currently **SKIP**, not a simulated Jira UI.
Review uses its real `tessera_review.panel` with a synthetic patch and unavailable
Send action. Unsupported APIs produce a diagnostic; no feature runtime is started.
Only an absent module/API capability is skipped. Exceptions while loading or
running an available adapter fail the matrix. Review's standalone Actions/Tab
header is an expected parity gap.

The runner copies host configuration, plugin assets, selected dependencies and
the harness into a temporary sandbox. HOME and all four XDG directories are
isolated; cwd is an empty synthetic workspace. It uses the host's
`panel_test_init.lua` parser-installation guard. It does not load the production
entry point that installs packages and initializes integrations. It loads the
actual `agent_ui`, `layout_ui`, `panel_chrome` and Snacks adapters.

The environment is allowlisted, PATH is empty, and common Lua process/network/
browser entry points fail rather than executing. This is a trusted-fixture
guard, **not an OS security sandbox** for arbitrary plugin code. Do not use
untrusted assets or execute arbitrary Ex/shell commands in the gallery.
Temporary copies are deleted on exit. The bounded matrix kills its own process
group on timeout. The explicitly chosen new output directory is retained.

Each run writes per-file SHA-256 fingerprints of the copied host, dependencies,
plugin assets and harness (including the catalog), plus `nvim --version`.
Earlier runs fingerprinted only host/selected dependencies and must not be used
as fully fingerprinted asset/harness evidence. Runs use those
copies even while the host owner migrates source. A copy taken during concurrent
edits is not a released or stable source revision; compare fingerprints before
comparing observations. No fallback core or renderer is supplied.

## Optional local view

The approved gallery can be opened in a separate task terminal:

```sh
python3 tests/design-gallery/run.py --launch --output "/path/to/new/visible-gallery"
```

This command starts only the isolated editor in the calling terminal. Quit with
`:qa!`. Commands are `:DemoPanel`, `:DemoMenu 0`, `:DemoMenu 1`, `:DemoMenu 30`,
`:DemoInput`, `:DemoFiles`, and `:DemoReview`. Existing `:UIMode mobile|desktop` and
`:set background=dark|light` allow inspection. The zero-action menu is expected
to render the inert `No actions available` placeholder.

The parent reported the first visible launch using `--launch`, explicitly
selected PACK/core/Review inputs, and the approved temporary output directory
named `gallery-visible-v1`. Its capture confirmed the real host's Desktop
`DEMO` fixed navigation/action bar, Unicode text, `Unavailable`, `Actions`, and
the synthetic catalog body, without providers. This is first-visible-rendering
evidence, not a full interactive test or phone certification. The launch uses
isolated source copies; concurrent owner changes do not establish source parity
with this view or earlier matrix snapshots. Only synthetic DEMO content belongs
in gallery captures.

## One catalog and evidence

`tests/design-gallery/catalog.json` lists the ten proposed families, existing
sources, current highlight mappings and coverage limits. Reader prose describing
a family is not evidence that its control exists. In particular, illustrative
loading/error/diff text is not feature busy state or a persisted annotation.

The attached-UI matrix captures native screen-cell text (`*.txt`), resolved
highlights, hit rectangles, extmark byte boundaries and content-window heights
(`*.json`). It sends `nvim_input_mouse` from content focus at action border,
padding and interior, captures press before release, and sends native F6,
Tab, Shift-Tab and Escape. No action callback is invoked by the driver.
Menus use the actual Snacks list with one and thirty actions, `G` scrolling to
the unavailable last entry, and Enter. Native input receives synthetic typed
text. Empty menus are checked at card heights 1/2/3 with native mouse and Enter.
Keyboard behavior is observed,
not replaced by the proposal's desired behavior.

Matrix: Desktop and Mobile at 35×24, 80×24, 120×24 and 160×24;
Mobile 35×16 and 35×10, each with dark/light `background`. These are option
variants, **not two measured physical terminal palettes**. Palette environment
and unknown defaults are recorded. Explicit RGB foreground/background pairs use
linearized sRGB relative luminance and `(Lmax + .05)/(Lmin + .05)`; inherited or
indexed pairs remain unresolved. No WCAG or physical touch-target claim follows.

## Initial observations and remaining gates

The selected core-enabled snapshot completed the host matrix:

- Reading capacity was 14 rows at all 24-row cases, 10 at 35×16 and 4 at 35×10.
- The corrected action border/padding/interior cases each invoked one synthetic
  action on release; pressed captures had no additional invocation. Earlier
  "padding" results actually used the vertical border and are superseded.
  Padding now searches the rendered middle row for a blank strictly inside
  target bounds and outside the full label, checks the native screen glyph,
  and asserts that all three screen coordinates differ.
- Native input returned `DEMO typed 漢字`.
- The explicit Review checkout rendered its real standalone reader with 18
  content rows. This does not establish host attachment or standalone parity.
- The Files `open_file` adapter displayed the sandbox's synthetic file. The
  tree and full picker compositions remain outside this evidence.
- The final captured host extmarks had 531 valid UTF-8 start/end boundaries;
  this is not proof of grapheme-safe clipping.
- The 30-action picker reached the unavailable last entry through native keys.
- Historical snapshots failed on an empty-menu placeholder without `menu_index`.
  The host owner has since fixed that behavior; fresh snapshots must render an
  inert `No actions available` placeholder. That old exception is now a failure,
  never an allowed mismatch.
- Without the newly selected core, host attachment was rejected. No replacement
  implementation was introduced.

Earlier bootstrap attempts exposed mobile floating-window attachment and a
hit-enter startup boundary. The fixture now starts Desktop, selects an ordinary
reader, initializes the real bufferline adapter, records startup messages, and
clears that boundary before RPC observations. Final startup reports only
`gitsigns: git not in path. Aborting setup`, expected with the isolated empty
PATH. These changes are in the harness only. Timeout cleanup was strengthened
to stop the child group.

Outstanding: full Files tree/picker composition; Jira adapter; Review host and
standalone matrix; actual busy/checked/hover states; physical-client focus/press inspection;
ASCII/icons-off capability; grapheme-safe clipping assertions beyond UTF-8 byte
boundaries; physical palettes/phone; wheel, drag, stale-input, resize-between-
press/release and tab teardown coverage; comprehensive resource accounting.
The host's existing interaction suites remain necessary. Gallery completion
means observation collection completed, never “all design gates PASS.”

Independent follow-up approved this gallery scope. The presentation pilot
described below was subsequently extracted to the independently reviewed API 1
package; the historical target runs predate host delegation. Runtime behavior
fixes belong to the separate host/module owners; the outstanding parity and
device gates above remain open.

Checks performed: bounded attached-UI matrix with selected core and Review;
Neovim `loadfile` syntax checks for each gallery Lua file; Python AST and catalog
JSON parsing; new-file whitespace check; `git diff --check`. No runtime source
was changed by this gallery owner. A separate self-review found and corrected
timeout child-process cleanup, mutable harness loading (now copied), and
overbroad expected-error handling (the exception allowance is now removed).
Independent follow-up is complete for the scoped gallery; no installation or
commit was performed.

## Independent review corrections

The three P2 harness findings were addressed within gallery ownership:
copied asset/harness hashes and Neovim version; explicit capability-only skips
with unexpected adapter exceptions propagated; genuine interior blank padding.
`check_harness.lua` verifies missing capabilities, propagated Review/Files
failures, and native scheduled-error observation in a disposable embedded UI:

```sh
nvim --headless -u NONE -i NONE -l tests/design-gallery/check_harness.lua
```

The observer collects native `emsg`/`echoerr`/`lua_error` messages and error-level
notifications through shutdown into `ui-errors.json`. `final-messages.txt`
retains message history. There is no allowed error exception, including the
historical `menu_index` error. Synchronous or observed asynchronous errors make
`completed` false and exit nonzero. `known_baseline_exceptions` is now zero and
`unexpected_failures` counts synchronous/observed UI failures. Completion is
not a passing runtime/design gate.

The independent follow-up resolved all three P2 findings and reported no
blockers. The reviewer reran `check_harness.lua` in isolation, including injected
failure/asynchronous-error detection, and verified manifest values. The reviewer
did not rerun the full matrix; the matrix results below remain the gallery
owner's recorded evidence.

The first P2-corrected snapshot still reproduced the empty-menu exception.
A subsequent, different host fingerprint set returned a rendered empty menu
without that exception. This is recorded as a snapshot-specific observation,
not a gallery-authored runtime fix. Following the host owner's stable-fix notice,
the exception classifier was removed and the regression requires inert rendered
empty states at all three card heights. Compare host fingerprints rather than
assuming these runs used identical source.

Final P2 rerun (Neovim 0.12.7): exit 0, `completed: true`, zero
`known_baseline_exceptions`, zero `unexpected_failures` and zero
`unexpected_ui_errors`. The copied host fingerprints matched the earlier
stable-host attempt. Manifests covered 52 host files, 7 harness/catalog files,
5,962 asset files, 20 selected core files and 20 selected Review files.

All three empty-card heights rendered `No actions available`; mouse and Enter
left the menu open and action count unchanged at 3. Border, genuine blank
padding, and label-interior clicks had before/pressed/released counts
0/0/1, 1/1/2 and 2/2/3. Reading budgets remained 14/10/4 rows for viewport
heights 24/16/10. These are the corrected observations, not the earlier
misidentified-padding evidence.

The observer's `ext_messages` attachment initially changed Neovim's default
command-line reservation. A failing harness assertion exposed this; bootstrap
now explicitly preserves the host's `cmdheight=1`. Tiny empty-menu cases run
after detaching the measured host panel, avoiding its hidden split constraints.
Those intermediate attempts exited 1 with `completed: false`; they are not
successful baselines. No runtime code changed during these corrections.

## Implementation pilot: opt-in strict target contracts

The host owner handed off the stable presentation pilot and documented its real
status API in `presentation-pilot.md`. The bound strict matrix now passes against
its copied snapshot. Earlier gallery approval does not approve this runtime
implementation; independent pilot review is the next gate. Future reruns require
an explicit stable owner handoff, not polling changing source.

With explicitly selected asset/core/Review inputs:

```sh
python3 tests/design-gallery/run.py --target-contract --output "/path/to/new/contract-results"
```

Ordinary runs remain observational baselines. Target mode runs real host
components and native input, emits `contract.json`, and exits nonzero for any
`FAIL` or `UNBOUND` requirement. `summary.json` distinguishes contract failures,
unbound fixture requirements and unexpected execution/UI errors. A runtime error
is never converted to an expected baseline skip. Copies, complete fingerprints,
Neovim version capture and error collection remain enabled.
Target mode requires the selected Review input and required adapter capabilities;
missing capabilities fail rather than becoming baseline skips.

Executed contract coverage:

| Area | Native observation / assertion |
| --- | --- |
| Button / NavItem focus | F6/Tab reaches actual action/module geometry; rendered attributes change across the full target, not merely the cursor; selected module stays selected |
| Pressed state | Border, true blank padding and label-interior native presses differ from resting and keyboard-focused paint across the target; only release invokes |
| Disabled action | Real unavailable action has distinct paint and cannot invoke by mouse; Enter is checked if native traversal allows disabled focus |
| ActionBar density | Explicit Desktop targets are one row, Mobile targets three rows at 24-high, including Desktop 35-wide and Mobile 160-wide |
| Geometry / reading | Full rectangles in bounds and nonoverlapping; actual reader >=10 rows at 24-high; every rendered cell maps into its UTF-8 character display range and extmark boundaries are valid |
| Snacks Menu | Native G selects the actual disabled last entry; Enter and mouse neither invoke nor dismiss it; existing empty-card checks remain |
| Persistent StatusNotice | Real handle publication; native fixed-grid label before/after G scroll; prioritized visible details action; stationary native mouse release reveals owned warning context; invalid replacement is rejected without presentation change |

No speculative component/package API or alternate renderer was added.
Status text in the ordinary catalog reader is not a published host notice.
The fixture uses exactly the documented additive `handle:update` publication:
`status={kind='warning',label='Warning: demo',action_id='details'}` and an enabled
`details` action in the same action list. Its real callback reveals the warning
at owned reader line 9. Publication must not invoke the callback or steal reader
focus; native press must not dispatch, and stationary release must dispatch once.
The status predicate reads captured native chrome cells, not desired model text.
An invalid details reference must return false and preserve chrome/targets without
dispatch; omission of `status` clears the summary. These assertions run across
both backgrounds and all layout cases. Fixed visibility/details activation is
required at 24-high; short cases retain geometry and publication checks without
claiming unavailable notice space.
Current target capture also records native cell attributes, coordinates and byte
ranges. UTF-8 mapping still does not certify grapheme-safe clipping.

Predicate regression checks deliberately reject cursor-only/partial focus paint,
wrong Mobile density, overlapping geometry, bad cell/byte mapping, insufficient
reading rows and absent fixed status context:

```sh
nvim --headless -u NONE -i NONE -l tests/design-gallery/check_contract.lua
nvim --headless -u NONE -i NONE -l tests/design-gallery/check_harness.lua
```

These regression checks passed, including missing/rejected status binding,
publication data, inert publication, disabled details and status removal.
They test assertion/fixture machinery, not a mock renderer. Separately, the full
native target matrix passed 637 assertions (400 status-related) across 20
layout/theme cases: exit 0, zero failures, zero UNBOUND requirements and zero
unexpected synchronous/UI errors. With status published, 24-high readers retained
13 rows in Mobile and 17 in Desktop, exceeding the ten-row minimum.

The first bound run correctly failed after host assertions when the evolving
Review adapter required explicit UI Core initialization. The fixture now calls
its dependency's real `setup()` with the selected core before opening the reader;
missing/incompatible dependencies fail. No provider/runtime startup is added.
The final handoff run, `gallery-status-pilot-handoff`, repeated all 637 assertions
successfully. Its copied manifests cover 63 host files, 5,962 plugin asset files,
20 core files, 35 Review files and 9 harness/catalog files. All five trees matched
their source hashes at the post-run check, recorded in `source-stability.json`.
An earlier passing snapshot had a later change only in host
`tests/check_presentation.lua`; the final run includes that updated test.
This is snapshot acceptance evidence, not a future-checkout parity claim.

Still outside full acceptance: toggle/checked and hover, feature-owned busy
transitions, Card/Jira composition, full Files tree/pickers, Review attached and
standalone parity, real notes/diff annotations, other dialogs/sheets, ASCII/icon
capabilities, lifecycle/stale-input coverage, physical palette and phone checks.
Existing baselines become resolved only when the corresponding real fixture
assertions execute successfully; no new bug is automatically grandfathered.

## API 1 kit target rerun — 2026-12-11

Evidence label `gallery-kit-target-api1-2026-12-11`, Neovim 0.12.7. The run
copied the current host worktree (base commit `7c849be`, including the uncommitted
presentation migration files), the reviewed `tessera-nvim-presentation` API 1
checkout, the existing UI Core, the current Review checkout and the already
installed plugin pack. The host commit alone does not identify the copied bytes;
the per-file manifests below do.

```sh
TESSERA_GALLERY_PACK="/path/to/existing/nvim/site/pack/core/opt" \
TESSERA_GALLERY_UI_CORE="/path/to/existing/ui-core" \
TESSERA_GALLERY_REVIEW="/path/to/existing/tessera-review" \
TESSERA_GALLERY_PRESENTATION="/path/to/existing/nvim-presentation" \
python3 tests/design-gallery/run.py --target-contract \
  --output "/path/to/new/gallery-kit-results"
```

Result: exit 0, `completed: true`, **640 assertions**: the previous 637 target
assertions plus three bootstrap checks (host `presentation={enabled=true}` option
present, host adapter active, kit `api_version == 1`). Zero failures, zero
UNBOUND requirements, zero known baseline exceptions, zero unexpected synchronous
or observed UI errors. `source-stability.json` reports that all six source trees
still matched their copy-time manifests.

The same target mode without the selected kit exits nonzero on 36 migrated
paint/status assertions. That is the expected dependency of the current host
delegation, not a waived or weakened result; no target-kit failure was accepted.
The runner still supplies no fallback renderer.

Fingerprinted copies and their file counts:

| Tree | Files | Key SHA-256 evidence |
| --- | ---: | --- |
| Host configuration | 64 | `presentation.lua` `869a277f…`, `panel_chrome.lua` `e9247bce…`, `agent_ui.lua` `ac4ed927…`, `layout_ui.lua` `ad62d2f9…` |
| Gallery harness/catalog | 9 | `matrix.lua` `2da20f14…`, `stories.lua` `7055b49b…`, `run.py` `6b03c055…` |
| Existing plugin pack | 5,962 | full manifest only |
| Selected UI Core | 20 | full manifest only |
| Selected Review checkout | 38 | full manifest only |
| Presentation kit | 16 | `init.lua` `29356bc6…`, `native.lua` `e18b07c4…`, `_text.lua` `43680d2e…` |

Bootstrap observation: the option was true, `require('presentation').enabled()`
was true, and the loaded package reported API 1. The explicit kit path is first
applied by `panel_test_init.lua`; the fixture then invokes the real host adapter's
`configure`, so the migrated renderer rather than the legacy fallback produced
the observations.

Observed across both backgrounds and all 20 width/layout cases:

- Widths 35, 80, 120 and 160 at 24 rows, plus Mobile 35×16 and 35×10. Explicit
  Desktop targets were one row and Mobile targets three rows at 24-high. All
  target rectangles were in bounds and nonoverlapping; every captured cell mapped
  into its UTF-8 display range and extmark endpoints were valid byte boundaries.
- Reading capacity was 18 rows for Desktop and 14 for Mobile at 24-high. With the
  fixed warning published it was 17 Desktop and 13 Mobile, still above the
  ten-row minimum. Short cases measured 9/3 rows with the status present and made
  no ten-row claim.
- Native border, true blank padding and label-interior presses used distinct
  screen cells and produced before/pressed/released action counts 0/0/1, 1/1/2
  and 2/2/3. Resting, keyboard-focused and pressed paint differed across the full
  target; only release invoked. The selected module stayed selected.
- Native input returned `DEMO typed 漢字`. This is cell/byte observation, not a
  grapheme-safe clipping certificate.
- The 30-action menu reached the actual disabled last entry with native `G`;
  Enter and mouse neither invoked nor dismissed it. Empty menus at card heights
  1, 2 and 3 rendered the inert `No actions available` placeholder and ignored
  mouse and Enter.
- Publishing the real warning summary did not invoke or focus the details action.
  The summary stayed in fixed chrome after native scroll; stationary release on
  the enabled details target invoked it once and revealed owned reader line 9.
  An invalid details reference was rejected without changing chrome or targets;
  omitting `status` cleared the summary.
- The selected Review checkout rendered its real standalone reader with 18
  content rows. Files displayed a synthetic file through the real `open_file`
  adapter. These do not establish host attachment or full tree/picker parity.

The predicate regressions `check_contract.lua` and `check_harness.lua` passed
after the harness change, as did Python AST/catalog parsing and Lua `loadfile`
syntax checks for every gallery file.

Scope limits: these are observations of migrated components inside fresh copied
offline fixtures. They are **not** physical terminal palette or WCAG contrast
evidence, not phone/touch acceptance, not grapheme-safe clipping proof, and not
full design-system or runtime parity. Jira was not selected and its composition
remains SKIP. Providers, browser, Rex, agent delivery, installation and commits
were not used. No runtime source was edited; changes are limited to this gallery
harness and this document.
