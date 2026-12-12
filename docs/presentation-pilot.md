# Host presentation pilot and standalone extraction proposal

The user assigned implementation of the approved design direction. This file
tracks the host pilot without editing designer/gallery-owned documents.

## Extraction boundary — architecture approved, package review pending

After host pilot acceptance, extract the **same** Neovim presentation helper to
the independently selected checkout `tessera-nvim-presentation`,
API 1. This is separate from UI Core, with no Store or dependency on UI Core.
Consumers explicitly add its runtimepath; no sibling discovery, hidden host
imports, bundled copies, installation or package-manager behavior.

Proposed boundary: semantic highlight registration, display-cell fitting and
byte-span conversion, and stateless button-row rendering from plain action/
interaction data. Inputs include label, active/checked, focus, pressed,
enabled/busy and explicit density. Output is rows plus semantic highlights;
native adapters own targets, resources, validation and dispatch. No domain
callbacks, buffers, leases or Store references cross this renderer boundary.
Menus continue using maintained Snacks. Native adapter lifetime/input contracts
stay with each feature and are not part of this package.

Missing/incompatible presentation API must be diagnosed before migrating a
standalone consumer; do not create a styling fallback fork. Standalone owners
must explicitly opt in and test theme, Unicode and native input behavior.
Until approval and coordinated extraction, `lua/presentation.lua` is host-local.
No new standalone package or global dependency is created by this pilot.

Approved bounded optional kit API (supersedes the earlier proposal):

```lua
kit.api_version == 1
kit.setup()
kit.fit(text, cells)
kit.native.byte_span(win, row, first_cell, last_cell)
kit.button(text, width, icon, icon_on_top, align, visual)
kit.compact(text, width, visual)
kit.highlights(visual)
```

The extracted implementation uses standard Neovim semantic defaults, never Agent
highlight names. `highlights` returns ordered semantic roles; the native host
adapter maps these locally to highlight groups. There is no global role-map
configuration. Require is side-effect free; explicit setup is idempotent with
one ColorScheme handler and default links that preserve user overrides.
`visual` is plain data: `active`, `focused`, `pressed`, `enabled`, `busy`,
`checked`. No callback is invoked by the renderer. Host and standalone plugin
adapters must use this one selected implementation, not copies. The dependency
is optional to select, but required once its presentation capability is selected:
diagnose absence/version mismatch rather than silently substitute a styling fork.
UI Core remains presentation-agnostic. The independent
`tessera-nvim-presentation` package passed package review (API 1, 11 package
checks, 1,311 approved-host output comparisons, manifest verification). The
host renderer now delegates to it with no copied implementation:

- an unselected kit keeps the current UI;
- selected but missing/incompatible/failing setup rejects host presentation
  activation with a startup diagnostic before kit resources are allocated;
  the host continues its existing independent UI (plain files, native
  Git/Diffview, source hooks, statusline) rather than disabling them, and does
  not present the unselected renderer as the selected kit;
- plain files, Git/Diffview, browser and source hooks remain usable without it;
- no dependency discovery, download or installation occurs.

Explicit launch used for verification (existing checkout only):

```sh
TESSERA_UI_CORE=/path/to/ui-core \
TESSERA_NVIM_PRESENTATION=/path/to/nvim-presentation \
nvim --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_UI_CORE)' \
     --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_NVIM_PRESENTATION)' \
     --cmd 'lua vim.g.tessera_host_options = { presentation = { enabled = true } }'
```

Jira and Review consume the same package through their own explicit
`presentation = { enabled = true }` option; their adapter-local role maps and
native resources remain outside the kit.

Independent host/consumer review approved the migration after two fixes:
selected-but-missing presentation now diagnoses and continues the independent
host UI without allocating kit resources or claiming activation, and the
unselected legacy buttons/menu styles were restored to their pre-migration
behavior. Selected and unselected host suites, all Jira suites (including kit
`mobile_ui` and dependency gating) and Review standalone/dependency/lifecycle
suites passed. Final composed pointer acceptance subsequently passed all five
surfaces on stable copied sources: Mobile 35/80/120 Review/Jira, Desktop 35/80
Review and Jira, and the presentation fixture. Desktop 35 retained Drafts
20/15/height 18, Last Turn 30/25/col 3, and pointer/keyboard Refresh continued
4→5→6→7 with zero errors; snapshot and source fingerprints stayed stable.
Independent final code review approved the host presentation migration, Jira and
Review consumers, staged browser-error policy and retained-view restore with no
remaining blocker in scope.

A fresh Rex test editor then loaded a Jira profile through the shared
kit (`presentation = { enabled = true }`, explicit core/kit runtimepaths). The
visible Mobile view showed the shared navigation/action states, a live issue
list, a real Actions menu, a primary **Close** at the list root
and a primary **Back** inside an issue. This is a local test composition; no
installed user configuration was changed and no browser/delivery action ran.

Back/Close consistency acceptance (`pilot-final-9d5py3bl`) passed on Mobile
35/80/120 and Desktop 35/80 for Jira and Review: the critical action occupied
the first fixed slot, one tap returned to the list/source with selection and view
preserved, and `More` remained reachable. At the 20-cell narrow Desktop chrome
the redundant Actions control is omitted so Back/Close cannot fall into
overflow; More still lists every action. Source and six-tree fingerprints
stayed stable.

Follow-up dedupe acceptance (`pilot-final-druqhxpb`) also passed: a status that
references a primary action produces exactly one fixed target; modules that
publish `action:close` no longer show a duplicate `Close panel` in More;
modules without Close retain that entry. Jira Back now keeps the readonly
fault path after host attachment. The refreshed Rex window visibly shows a
primary Close at the list root and Back inside an issue. Stable snapshot
`babe9c88…`.

## Fixed status publication binding

The existing attached-panel handle accepts this additive presentation:

```lua
handle:update({
  revision = revision,
  status = { kind = 'warning', label = 'Warning: demo', action_id = 'details' },
  actions = {
    { id = 'details', label = 'Details', enabled = true, run = show_details },
  },
})
```

Kinds are `info`, `warning`, `error`, `success`, and `busy`. Labels are nonempty
single-line text. The details ID must reference an enabled action in the same
publication; invalid updates leave the current presentation untouched. Omit
`status` to clear it. The summary occupies a fixed semantic-colored row when
height permits, and the referenced action is prioritized into the existing
action band. The callback follows the existing capture/admission and stationary
release contract; publication never invokes it. At 35×24 both Desktop and Mobile
retain at least ten reader rows. Extremely short surfaces retain the existing
compact fallback rather than claiming room for a notice.

Gallery handoff: publish the fixture through the above real handle, then bind
`contract.notice(id, before_scroll, after_scroll, 'Warning: demo',
'action:details')`. The first target-contract run (`design-contract-rjlzic9g`)
reported zero failed assertions and one UNBOUND status requirement; this is a
nonzero incomplete result, not visual acceptance. Gallery files are separately
owned and were not changed by the host pilot.

Follow-up `design-pilot-vegmo7x7` passed `presentation`, `panel_chrome`,
`panel_mvi`, `empty_menu`, `theme`, and `mouse`. The presentation check publishes
the real warning status, scrolls the reader, invokes its details callback by
native pointer input in both densities, and rejects malformed replacement
publications without changing live chrome. It also exposed a narrow Desktop
pane overflow defect: a 35-column terminal may leave a 20-column content pane.
The referenced details target now shrinks to the available cells instead of
being dropped behind overflow.

Author review checked publication validation before mutation, status removal,
existing callback capture/dispatch, fixed-row budgeting, source-independent
painting and geometry invalidation. Independent design review and the gallery
owner's bound status contract remain acceptance gates. No transport producer
files changed during this resumed presentation milestone.

## First implementation milestone

Migrate existing host button helpers, attached panel navigation/action bands and
menu availability. Distinguish module-active, keyboard target, pressed,
disabled and busy states; keep target geometry stable across state changes.
Use explicit desktop/mobile density with the existing short-height fallback.
Preserve capture/admission, stationary release, source authority and cleanup.
Other component families remain incremental follow-up work, not delivered by
renaming tokens or showing illustrative gallery prose.

Composition/gallery owners should use their existing copied snapshots during
edits. New evidence must fingerprint the tested sources; prior acceptance is
not evidence for an evolving checkout. Physical terminal palette and phone
contrast/touch acceptance remain separate from synthetic resolved-color tests.

## Preserved pilot progress at history-transport handoff

The host-local renderer now supplies semantic highlights, Unicode-aware fitting,
cell-to-byte spans and shared button rows. Attached panel navigation/action
bands paint active, focused, pressed, disabled and busy states. Explicit
Desktop/Mobile density is honored; unavailable/busy overflow entries retain
their disabled state and reason in the native menu adapter.

`check_presentation.lua` exercises native keyboard focus, stationary pointer
press/release at top/middle/bottom target bounds, drag rejection, disabled/busy
overflow, 35-column Desktop and 160-column Mobile, minimum content height,
Unicode spans and resolved dark/light fixture colors. Fixture text contrast
was approximately 14.41:1 and 14.30:1; these are not physical terminal or phone
measurements. Panel MVI, chrome and empty-menu regressions also passed in the
fingerprinted `history-transport-pxud_50q` run.

The pilot remains bounded and awaits independent presentation re-review. This does
not establish standalone-plugin visual parity or complete all component
families. Package extraction was subsequently approved and assigned to its own
owner; host activation awaits independent package review.

## Independent review holds and fixes

Three P2 findings are fixed in the host, pending independent re-review:

1. Compact Desktop navigation in a 20-cell pane reserved almost all cells for
   state markers. Navigation now allocates text-aware compact widths, preserving
   Files/More and the module's remaining space. Compact rendering drops redundant
   marker/framing space before label text; native full-target state highlights
   remain. Tests assert actual rendered Files/module/More text at 35×24.
2. Wheel cancellation cleared press authority without repainting. The existing
   wheel effect now schedules guarded painting after scroll. Native tests press,
   wheel, then release and assert cleared marker/visual state, no invocation,
   unchanged focus and unchanged geometry. The retained reviewer wheel probe
   also passed without modifications.
3. A long unavailable reason was clipped into one menu row. The existing Snacks
   picker now has a labeled Reason header control and `?` binding to show the
   complete wrapped explanation, with Back/`?` returning to actions. This keeps
   the same picker, guard and lifecycle. Disabled Enter remains nondismissing
   and noninvoking. Native tests cover pointer and keyboard opening, scrolling
   to the final reason text, and preservation of all explanation bytes. Busy
   labels no longer duplicate the Loading prefix.

The renderer also removes border icons: optional icons render inline only when
the full text plus icon fits. This change was reported to the package owner;
the host did not edit the independent package. Renderer SHA-256 provenance:

- Before: `647581587a07e7c3e433b2b051b02d0b13b4059f321c014d8ef38d00fe2b3d83`
- After: `f89ce6ab0f94021332cb2d99285c83dba8d55ce4542283f47dfd12c68f3471cc`

Focused run `design-holds-lmz_3evf` passed presentation, panel chrome, panel MVI,
empty menus, mouse and theme checks. Author review additionally corrected
section-highlight lookup to use control identity rather than position after
adding the Reason control. Gallery and independent-review acceptance remain
separate from these focused regression results.

The gallery owner's subsequently bound harness passed in
`design-bound-contract-44k114du`: **637 assertions, zero failures, zero UNBOUND,
observations completed**, with Core and the actual Review checkout explicitly
selected. The copied host manifest matched the current host sources after the
run. This includes the real fixed-status producer binding, not reader prose.
It establishes the bounded host pilot target contract, not full design-system,
standalone-kit, physical contrast or phone acceptance. Independent re-review
of the three P2 fixes is still required before closing the milestone.
