# Review plugin: bounded host cutover plan

Status: bounded host implementation approved by the user and independent
architecture review. The parent reports the previous pointer/Refresh, winbar
and E216 defects fixed and approved. Historical failing runs below are diagnostic
history, not current blockers. Default cutover acceptance remains blocked on
source parity and implementation review of `comparison-source-bridge.md`.
The exact bridge contract is approved and the host producer is now implemented;
independent code review and integration acceptance remain open.
Installer changes remain a separate, unassigned stage.

Host shared-core migration has its own completed approval/pointer gate. That is
not evidence that the independent Review reader or command-ownership cutover
has passed. Gallery and design-system work remain separately owned.

## End state and scope

- The host owns plain files, native Git/Diffview presentation, shared navigation,
  registry/context validation and attachment/layout. Keep these usable without
  Jira or Review plugins.
- Installed plugins own their commands, domain actions, reader UI and cached
  registry contributions. No plugin means no host-generated Review web, Drafts,
  Last Turn or Inbox contributions. A standalone `pln` executable or browser
  preference is not evidence that the Neovim plugin is installed.
- Jira uses the same registry surfaces, not host command detection or filetype
  special cases. A user/plugin-owned `:Jira` remains callable even if it does not
  register; that does not create a host toolbar entry.
- Browser preference, notes selection and Last Turn selection are independent.
  `browser=none` must not disable explicitly enabled notes/turn. Notes and turn
  default off in plugin setup. Presence of the runtime must not enable them.
- Source provenance, worktree assignment, explicit recipient validation, draft
  persistence and receipt identity retain their existing contracts. No Rust,
  Plannotator, retry, credential, provider or installation work is implied.

## Concrete ownership inventory

Paths in this table are relative to `nvim/.config/nvim` unless noted.

| Current host owner/path | Cutover disposition |
| --- | --- |
| `lua/agent_ui.lua` `compatibility_owner`, `legacy_visible`, activity items and provider-dependent label/availability helpers | Remove Jira/Review compatibility synthesis after generic plugin composition passes. Retain generic `module_registry` entry dispatch, frozen input and navigation |
| `agent_ui.lua` `jira_available/current/label/jira` | Remove host command probing, `tessera_jira` detection and direct `vim.cmd.Jira` dispatch. Plugin registration owns selection, return-or-open and no-fetch reuse |
| `agent_ui.lua` browser/Inbox/note/notes/send/turn wrappers, desktop tabline/winbar/status entries, menu strings and refresh hooks | Replace surface contribution consumption with generic registry entries where supported; remove hardcoded module wrappers rather than forward to another hardcoded module |
| `agent_ui.lua` `uncommitted`, `unpushed`, `change_mode` browser/turn choices | Separate native Git scope choices from plugin actions. Preserve working/staged/compare/history Git behavior; plugin comparison/send actions come from plugin-owned UI |
| `agent_ui.lua` `back`, `tabline`, `restore_review`, adaptation paths checking legacy `last_turn` | Remove only legacy Last Turn branches. Keep Diffview capture/restore, selected file, cursor, fold and inline/mobile view preservation |
| `agent_ui.lua` `setup` | Stop `review_notes.setup`, `last_turn.setup`, scheduled refreshes and browser invalidation hooks. Keep gitsigns, Diffview, bufferline and host input/layout setup |
| `lua/layout_ui.lua` `menu`, `panel_menu`, toolbar rendering | Remove hardcoded Jira/Review/Inbox/notes/send entries and provider probes. Retain generic module entries, native Git operations, Layout and generic Close panel |
| `layout_ui.lua` `kind == 'lastturn'`, `last_turn_new`, `sync_layout`, restore-state branches | Retire legacy turn presentation only after plugin reader focus/return/layout tests cover it. Do not remove `working/staged/compare/history` state because variables happen to be named `review` |
| `lua/browser_review.lua` | Legacy web orchestration and module-load command creation: retire from default host load graph; eventually remove after coverage transfer |
| `lua/review_notes.lua`, `lua/notes_panel.lua` | Legacy draft composer/list/actions and local UI shell: retire after plugin coverage proves equivalent persistence, anchors, conditional send/discard and cancellation |
| `lua/last_turn.lua` | Legacy saved-turn reader/history/layout integration: retire after plugin coverage transfer. Never delete turn archives or infer completed captures |
| `lua/review_welcome.lua` | Legacy empty/result/explanation UI: migrate responsibility to plugin-owned `tessera_review.review_welcome`, then remove unused host source |
| `init.lua` | Review setup is currently indirect through `agent_ui.setup`, not a standalone `review.lua` module. Audit the complete load graph; deleting one setup call is insufficient |
| `scripts/setup-nvim`, `scripts/install.sh`, `scripts/export-nvim` | Host-owned future explicit composition/packaging work, separately architecture-reviewed; no changes in this planning stage |

### Commands and collisions

The current host creates:

- In `agent_ui.setup`: `Review`, `ReviewUncommitted`, `ReviewScope`, and `Changes`.
- At `browser_review.lua` load: `BrowserReviewResult`, `ReviewUnpushed`,
  `ReviewAgent`, `ReviewInbox`.
- In notes/turn setup: `ReviewNote`, `ReviewNotes`, `ReviewSend`, `LastTurn`,
  `LastTurnHistory`.

The plugin's `tessera_review.setup` creates `Review`, `BrowserReview`,
`BrowserReviewResult`, `ReviewUnpushed`, `ReviewAgent`, `ReviewInbox`, note/send/
turn commands and `ReviewCapabilities`. It preserves any pre-existing command.
Consequently, simply loading the plugin after the old host does **not** transfer
ownership. Browser module-load side effects must also leave the host load graph.

Keep `Changes` and native Git scope selection host-owned. Audit `ReviewScope`
as a native-Git compatibility name; it must not imply a second browser lifecycle.
The plugin's `Review` opens a comparison chooser; the old host's `Review` opens
web review for the current scope. Document that deliberate semantic transition.
`ReviewUncommitted` has no corresponding plugin command in the inspected API:
decide with the plugin owner whether to add a plugin-owned compatibility alias
or explicitly deprecate it. Do not quietly keep a host web launcher.

Use a fresh editor for cutover acceptance. Do not delete commands by name in an
existing user session: user commands may own them. Any supported hot teardown
would need verified ownership identities and separate tests, not guessed names.

## Inspected plugin contracts and concrete gaps

`tessera_review.setup` accepts independent `notes` and `last_turn` booleans plus
`source` and `presentation` adapters. Its runtime resolves/pins wrapper and binary;
the host must not create another capability probe or runtime resolver.

`tessera_review.registration` registers module ID `review` through
`register_module` v1, discovers on `TesseraHostReady`, retains the original
issued context object, validates before cached refresh and revalidates before
frozen dispatch. Contributions use `activity`, `general`, `context` surfaces.
Refresh must remain cached and non-launching; `ReviewCapabilities` is explicit.

Current contribution set:

| Selection | Plugin entries |
| --- | --- |
| Browser Plannotator | `browser` / Review |
| Notes enabled | `notes` / Drafts; `note` / Add note |
| Last Turn enabled | `last-turn` / Last Turn |
| Browser none, notes/turn off | No feature entries |

Inbox is a plugin command but **not currently a registry entry**. Removing the
host's hardcoded Inbox removes its menu access unless the plugin owner supplies
a generic capability-gated contribution. Coordinate this before claiming menu
parity. Similarly, global Send drafts/history shortcuts are not current registry
entries; reader-owned actions may be the intended replacement, but acceptance
must explicitly record that decision.

The public registry does not currently advertise arbitrary winbar/statusline
surfaces. Do not invent private imports or a second discovery mechanism to
preserve every legacy button location. Use approved existing surfaces; any
additional surface contract requires independent architecture review.

Core unavailability is handled independently by host and plugin. Reader-dependent
plugin actions fail closed; assignment, Inbox and diagnostics have separate
contracts. Preserve that distinction rather than infer all capabilities from
browser preference or executable presence.

## Exact source provenance without legacy domain imports

The plugin already handles real Diffview through its source adapter:
`tessera_review.source` resolves the displayed tab's view, actual owning side/
buffer, worktree, revision types and explicit commit pair. It rejects unsupported
scratch/conflict sources instead of choosing working changes. Prefer this
existing supported path; do not duplicate Diffview interpretation in host.

The plugin additionally supports `opts.source.snapshot()` and
`opts.source.cached_snapshot(context)`. Cached snapshots enumerate root,
revisions, title, diff context and explicit browser/anchor errors. They must not
perform Git queries, lazy loading or current-focus capture during menu refresh.

Before removing legacy mobile source logic, inventory mobile native-Git and
inline/history sources in `AgentLayout.states`/`AgentUI.capture_review`. If the
plugin cannot identify a surface through its native Diffview path, provide a
bounded **generic host comparison-source adapter** at explicit composition,
not a `require('review_notes')`/Last Turn adapter and not an opaque-context copy.

The adapter must bind the supplied context's exact tab/window/buffer to the
displayed comparison and its revision/generation. Return scalar/plain domain
metadata only: canonical worktree, comparison kind and exact left/right refs,
side, path, anchor revision/range/original excerpt where the supported contract
requires them. Preserve old/new side and commit/index/working distinctions.
A surface without certified metadata returns unsupported; never default it to
cwd, the last active editor, current HEAD or working changes.

Test comparison switches that keep the same buffer, cwd outside the displayed
repository, changedtick/range changes, stale menus, closed/replaced readers and
both Diffview sides. A new public comparison-source contract, if needed beyond
the existing composition hooks, is an architecture-review item before coding.
The immutable host-issued context remains the original identity credential;
plain snapshot metadata does not replace `context_valid`.

No source adapter chooses a recipient. Dispatch freezes the exact source and
explicit assignment; plugin/Rust ownership of native keys, receipts, conditional
versions and retries remains unchanged.

## Explicit composition and installer policy

The inspected host `scripts/setup-nvim` currently supports `--with-review PATH`
as: invoke that local Review checkout's native installer, select Plannotator,
and optionally pass selected Rex setup. It conflicts with browser none.
`--browser-review` selects/preserves a provider file only. Neither installs the
new Neovim plugin nor UI Core. Preserve these meanings; update documentation
honestly during transition.

Stage one uses explicitly selected existing runtimepaths for offline composition,
with core before plugin, then explicit plugin setup. No automatic sibling search,
clone, native package link, network install or setup-on-discovery. Just having a
plugin directory on disk must not silently enable notes or Last Turn.

For later installer support, submit distinct proposed options for architecture
review, for example:

- `--with-review-plugin PATH` selecting the existing Review checkout's `nvim/`;
- `--with-ui-core PATH` selecting an existing API-compatible core checkout;
- explicit independent notes/turn opt-ins, preserving prior explicit choices.

These are **proposed, not implemented flags**. Final names, accepted path roots,
configuration ownership, removal/reload and backup behavior need review.
Plugin selection must not implicitly invoke the CLI installer or enable a browser;
existing `--with-review` must not silently select plugin/core. No new package
manager: use the user's selected existing mechanism or reviewed local-source
composition. Missing selected paths/API fail before configuration replacement.

`setup-nvim` startup checks must exercise the selected composition before writing
new selection files, preserve symlink-managed settings and explicit provider
choices, and retain independently installed CLI/core/plugin modules on partial
failure. `check_portable.py` currently asserts the archive includes legacy
`browser_review.lua`; replace that assertion only in the eventual removal stage,
with ownership/absence tests, not a blanket removal of portable coverage.

## Staged implementation and acceptance

1. **Gate/input freeze:** implementation assignment and prior defect approval
   are received. Record host/plugin/core source manifests. Resolve Inbox,
   command-alias and mobile-source gaps with their owners. Review new installation
   flags or public source/surface policy before implementation.
2. **Generic composition tests first:** add host-owned isolated cutover fixtures
   using actual existing plugin/core and native runtime where applicable. Test
   both load orders, plugin absent, browser none, all notes/turn combinations,
   missing core/runtime capabilities and pre-existing user commands. No mocks of
   Store mechanics or Rust concurrency.
3. **Host default load/contribution cutover:** stop legacy setup/import side
   effects and remove hardcoded Jira/Review UI synthesis. Keep old source files
   quarantined from default startup until their coverage has transferred.
   Register plugin UI once through the approved registry; no duplicate commands,
   fresh fetch on retained return or plugin-specific fallback.
4. **Provenance adapter completion:** certify generic source integration for native
   Git mobile/inline surfaces and real Diffview; unsupported sources stay disabled.
   Preserve native Git behavior without either optional plugin.
5. **Coverage transfer, then source retirement:** move/re-express legacy browser,
   assignment, notes, turn, welcome/result and state-preservation regressions
   against the actual plugin. Only then remove unreferenced host modules and
   obsolete owned archive entries. Never remove persistence or user-owned files.
6. **Optional installer work:** after policy approval, implement explicit local
   selections in host-owned scripts and portable fixtures. No installation is
   authorized by this planning task.
7. **Independent cutover review:** source identity, command ownership, registry
   contributions, identity races, native failure cleanup and persistence.
   Parent stable-pointer/composition acceptance follows. Live verification is a
   separate selected step.

### Regression ownership and commands

Retain/re-express host `check_review_ui.lua`, `check_review_agent.lua`,
`check_review_notes.lua`, `check_last_turn.lua`, and opt-in `check_plannotator.lua`.
The latter remains outside default CI; native loopback/browser/agent evidence
must not be inferred from offline fixtures. Keep native Git `check_branches`,
`check_commits`, `check_layout_state`, `check_file_return`, `check_mouse` and
`check_mobile`. Convert `check_jira_entry` from command-probing expectations to
actual registered-plugin/absence behavior, retaining its input/provenance cases.

Host `check_review_cutover.lua` now covers default-load absence and command
ownership with the actual plugin in both load orders. Use isolated XDG with host config selected, existing
installed dependency assets and explicit core:

```sh
# From the host's nvim/.config/nvim, after implementation:
TESSERA_TEST_UI_CORE="$CORE" \
  nvim --headless -u NONE -i NONE -l tests/check_review_cutover.lua
TESSERA_TEST_UI_CORE="$CORE" \
  nvim --headless -u NONE -i NONE -l tests/check_module_registry_ui.lua
TESSERA_TEST_UI_CORE="$CORE" \
  nvim --headless -u NONE -i NONE -l tests/check_panel_mvi.lua
TESSERA_TEST_UI_CORE="$CORE" \
  nvim --headless -u NONE -i NONE -l tests/check_empty_menu.lua
```

Set `TESSERA_TEST_REVIEW_PLUGIN` to the selected Review checkout's `nvim/`;
the host is selected by the isolated `XDG_CONFIG_HOME/nvim` symlink.
Existing Review checks run from
the selected Review root, with its owner's documented `TESSERA_TEST_UI_CORE`:

```sh
for test in standalone review_regressions registration reader_state reader_lifecycle reader_dependency runtime_contract; do
  nvim --headless -u NONE -i NONE -l "nvim/tests/check_${test}.lua"
done
TESSERA_TEST_HOST_NVIM="$HOST_CONFIG" TESSERA_TEST_DIFFVIEW="$DIFFVIEW" \
  nvim --headless -u NONE -i NONE \
  --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_UI_CORE)' \
  -l nvim/tests/check_real_host.lua
```

These are future verification commands, not new results. The runtime-contract
check requires the owner's built wrapper/binary. Reuse actual Jira
`nvim/tests/host_registration.lua` with its explicit host/plugin/pack/sandbox
environment and both load orders. After installer changes, run host
`python3 nvim/.config/nvim/tests/check_portable.py` with selected Review checkout
for composition checks, then `git diff --check`. Rust runtime tests remain with
the runtime owner; no runtime change is planned here.

Absence tests must inspect visible registry contributions, module load graph,
command ownership and process logs—not merely hidden labels. Sentinel drafts,
receipts, turn state, native settings, real Git index/HEAD/worktree and file
cursor/view must remain unchanged. Saving drafts never sends.

## Documentation reconciliation at completion

### Implemented scaffolding, pending source acceptance

The default host load graph no longer imports or sets up legacy browser,
notes or Last Turn modules. Host Jira command/filetype probes, direct dispatch,
compatibility contribution synthesis and legacy refresh hooks are removed.
Generic registry surfaces and native Git remain. `Changes` and `ReviewScope`
preserve existing commands; the latter is a native-Git compatibility alias.
The scope menu now says **Git scope** and contains native comparisons only.

Legacy module files and their historical tests remain for separately reviewed
coverage transfer/removal. Tests expecting `AgentUI.browser_review`,
`AgentUI.jira` or automatic legacy setup no longer describe default behavior;
do not report those historical suites as passing cutover. In particular,
`check_jira_entry` command-probing coverage is superseded by actual Jira
`host_registration.lua` plus the new full-host absence test. Legacy browser/
notes/turn test transfer remains an explicit acceptance item.

The commit comparison test now checks exact endpoints through the actual
Review source adapter rather than stubbing the removed host browser launcher.
It requires `TESSERA_TEST_REVIEW_PLUGIN`. Branch tests follow the renamed
native Git scope menu; their native pointer and Git-state assertions remain.

Checks performed for scaffolding:

- `check_review_cutover`, `check_module_registry_ui`, `check_panel_chrome`,
  `check_review_panel_headers`.
- `check_branches`, `check_commits`, `check_layout_state`, `check_mobile`,
  `check_mouse`, `check_file_return`.
- Review-owner `check_real_host`: 16 capability/load-order combinations,
  missing runtime capabilities, retained-reader return and actual Diffview.
- Review-owner `check_reader_dependency`: unavailable/incompatible core.
- Jira-owner `host_registration.lua`: both load orders, Files/Jira retained
  return without refetch and disabled/stale source rejection. Module-first
  requires core on the child Lua path before host setup; the first run omitted
  that input and failed, then passed with explicit `LUA_PATH` selecting core.
- `git diff --check`.

For Jira composition, set its documented `TESSERA_JIRA_TEST_PLUGIN`,
`TESSERA_JIRA_TEST_HOST`, `TESSERA_JIRA_TEST_PACK` and
`TESSERA_JIRA_TEST_SANDBOX`, and export
`LUA_PATH="$CORE/lua/?.lua;$CORE/lua/?/init.lua;;"` plus
`TESSERA_TEST_UI_CORE="$CORE"` for both child load orders.

These do not certify the unimplemented mobile/inline/history bridge or replace
independent cutover review. Packaging and installer code are unchanged.

Separate host code-review pass: checked default imports, command creation and
collision preservation, cached registry consumption, native Git scope/restore
paths and removal of refresh hooks. No native Git write path was added; branch
and commit regressions assert index/HEAD/worktree preservation. No persistence
migration or cleanup was added. Material open findings are source generation/
anchor parity and legacy coverage transfer, both still acceptance gates.

After actual cutover, update host AGENTS/README/install-together ownership
language: plugin owns notes/turn UI; host owns generic presentation/source
services; runtime owns persistence/delivery. Coordinate matching Review docs
with that owner. Preserve the transition note until installed-plugin/core
composition really exists. Do not claim `--with-review` installs the plugin,
standalone parity, stable phone access or recipient delivery before their
separate acceptance evidence.

Future launches through an existing host checkout symlink will observe removal
of legacy optional UI. Without explicitly composed plugins, optional Review/Jira
UI is absent by design. Do not overwrite installed settings or infer plugin
selection from a CLI executable. Gallery, installers, plugin/core source and
persisted user state remain outside host cutover ownership.
