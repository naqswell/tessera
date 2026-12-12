# Tessera Neovim design system proposal

Status: host pilot approved; shared package API 1 independently reviewed; host
and both optional plugins consume one implementation. Installation and physical
device/contrast acceptance remain separate. See `presentation-pilot.md` for the
extraction and migration evidence; the host/core plan remains in
`ui-core-integration.md`.

This document defines the target contract. Implementation evidence is not a
claim that every component family or density has reached final parity.

## Direction and evidence

Extend the current terminal-native style: inherited terminal surfaces, indexed
semantic colors, reverse-video selection, visible text labels, square single-line
borders, compact desktop controls and larger mobile controls. Keep ordinary
Neovim readers, buffers, editing and scrolling. Do not reproduce a web dashboard
with nested boxes, giant toolbars or a new widget framework.

Source references below use functions rather than line numbers because the host
and plugins are changing concurrently. Host `lua/`, `colors/` and `tests/` paths
are relative to `nvim/.config/nvim`; plugin paths are relative to their own
repository. These are read-time observations, not certifications of current UI.

| Inspected source | Existing foundation | Concrete mismatch to resolve |
| --- | --- | --- |
| `colors/terminal.lua`; `tests/check_theme.lua` | Terminal defaults, 16 indexed colors, reverse/bold active items; no RGB surface override | Palette inheritance is tested, physical contrast is not. Gray `Comment` also represents unavailable controls |
| `lua/agent_ui.lua`: `render_activity`, `highlight_activity`, `button`, `picker_headers` | Labeled activity rail, bracket buttons, distinct selected module | Rail selection has no separate painted keyboard-focus state here; desktop picker Close is only `[ × ]`, unlike mobile text |
| `lua/layout_ui.lua`: `define_highlights`, `button_lines`, `draw_buttons`, `focus_draw`, `actions` | Shared mobile geometry, icons, semantic badges, focus overlay, overflow menus | `AgentKeyboardFocus` links to reverse-video `Visual`, potentially indistinguishable from active state. `focus_draw` passes cell bounds directly as extmark byte columns. Menu activation differs between guarded release and unguarded press |
| `lua/panel_chrome.lua`: `draw_native`, `bind`, `capture_pointer`, `handle:update` | Fixed navigation/action bands, display-column hit rectangles, revision-bound input, F6 navigation | Painter distinguishes active/enabled but does not paint Store keyboard selection or pressed state separately. Six-row bands depend on available height, not desktop/mobile density |
| `lua/notes_panel.lua`: `button_row`, `build`, `byte_bounds`, `hit` | Scrollable body, primary action, cell-to-byte conversion, full three-row targets | Own sizing/weighting and width-below-32 stacking; short views can become “Screen too small” instead of compact controls; immediate `hit` activation differs from panel release |
| `lua/agent_ui.lua`: `picker_controls`; `lua/layout_ui.lua`: `actions`, `picker_options` | Existing Telescope and Snacks adapters | Separate Close placement, card selection and focus handling. Share chrome semantics without replacing native picker engines |
| `lua/media_preview.lua`: `controls`, `popup`, `covered`, `setup` | Native single border; image occlusion and menu cleanup already handled | PDF arrows lack Previous/Next text; controls bypass common state/geometry. Preserve graphics cleanup when standardizing them |
| Jira `nvim/lua/tessera_jira/renderer.lua`: `draw`, local `add` | Theme-linked groups, readable issue cards, stable reader anchors and preserved view | Separate `TesseraJira*` vocabulary (`Button` → `Special`, `MobileButton` → `Title`), two-cell content indentation and local card spacing |
| Review `nvim/lua/tessera_review/panel.lua`: `open`; `panel_handoff.lua`: `update`, `install`; `notes_panel.lua` | Ordinary reader; exactly one chrome owner; optional host attachment; notes facade delegates to reader | Standalone two-line Actions header/Tab focus differs from host labeled bands/F6. This is existing standalone behavior, not a reason to copy host styling into Review |

### Independent UX audit: decisions to carry into implementation

These findings are design inputs, not fixes delivered by this draft.

| Priority / source | Finding | Required decision |
| --- | --- | --- |
| P1 — host `panel_chrome.draw_native`, `bind` | Keyboard target is indicated by native cursor movement, not full-button focus; pressed state is not painted | Paint the full target with a distinct focus treatment and transient press treatment; selected module and current native window remain separate |
| P1 — Review `panel_handoff.install`, `update` | Both standalone header rows open Actions on release, although the second row reads `Enter: actions  Tab: content  q: close`; instructions clip at 35 columns | Render explicit bounded Actions, Close and Return-to-content controls. Instruction text is not a hit target; all controls must fit or use reachable overflow |
| P1 — host `panel_chrome.open_menu` | Unavailable actions receive a label suffix but no `enabled = false`; menu selection can close the menu although final dispatch is blocked | Propagate availability and reason through the menu adapter. An unavailable choice stays non-invocable and does not misleadingly confirm/dismiss |
| P1 — Review `review_notes.list`, local `mutation` | `sheet.busy` blocks repeat work without publishing a visible loading/disabled presentation | Publish busy state immediately, label the pending action, disable conflicting operations and restore presentation on success/failure |
| P2 — Jira `panel_chrome` bindings; Review `panel_handoff.install`; host `panel_chrome.bind` | Tab exits Jira chrome, switches Review panes, but traverses host controls | Adopt the common chrome contract below through a coordinated migration, preserving ordinary reader/editing keys |
| P2 — host `draw_native`; Jira `panel_chrome` drawing and `toolbar.mode`; Review standalone header | Height-only host cards, mode-and-height Jira cards and fixed two-row Review header disagree | Choose density from explicit mode plus height budget, including Desktop at 35 columns and Mobile at 160 columns |
| P2 — host `layout_ui.focus_draw` versus `panel_chrome.draw_native` | Ordinary focus overlay uses cell bounds as byte offsets; fixed panel converts them | Use self-describing coordinate units at the presentation boundary and Unicode grid assertions |
| P2 — Jira `renderer.draw`; Review `review_notes.list` and note form | Status/error text can scroll away; `Code changed` is plain content rather than a persistent discoverable summary | Keep a concise fixed status summary/count with an action to reveal details; include it in the chrome budget, never overlay content |
| P2 — semantic highlight mappings | Disabled and secondary text share `Comment`; several states share `DiagnosticInfo` | Distinguish states using labels, markers and behavior as well as theme links; no new hard-coded palette |

## Ownership and presentation model

Start with one **host-owned presentation kit** used by Files, host chrome and
attached module adapters. Refactor existing helpers into it incrementally; avoid
a second renderer alongside the same migrated controls. Names/API below are
proposals, not currently supported capabilities.

The model distinguishes:

- **Surface:** navigation, action bar, reader, menu or dialog; explicit owner,
  lifetime, content identity and layout/density. Navigation is not editor source.
- **Action:** stable ID, label, optional semantic icon, priority, enabled state,
  unavailable reason, optional checked/busy state, and feature-owned invocation.
  Labels and colors never identify actions.
- **Content item:** stable key, title/body/metadata, semantic tone and optional
  action ID. Feature renderers retain exact diff lines, note anchors and issue
  identities rather than passing them through a generic markup engine.
- **Interaction:** focused control, hovered control when available, pressed
  target, selected item, active module and presentation/geometry revision.
  These are distinct fields, not one overloaded `selected` flag.
- **Render result:** text rows, semantic spans, cell-space hit rectangles and
  keyboard order, computed together. Adapters translate spans to native byte
  offsets and install resources; render functions do not execute domain actions.

Keep seven independent state dimensions: (1) selected module, (2) selected list
item/check value, (3) current native window, (4) keyboard target, (5) pointer
hover/press, (6) availability/loading, and (7) semantic status
info/warning/error/success. Native window focus alone does not identify a button.
Geometry records explicitly name cell rows/columns versus byte span offsets;
unqualified `column` fields must not cross the renderer/native adapter boundary.

Feature modules supply actions and state, not arbitrary colors, custom border
glyphs or a second navigation rail. Host owns shared navigation, layout,
presentation tokens, native chrome and source-context routing. Jira/Review own
their content and domain semantics; their Rust runtimes retain validation,
persistence, identity and delivery. Saving a draft must never become sending it
because a shared button was introduced.

**UI Core is not the design system.** Its Store stays design-agnostic, pure Lua:
no `vim`, highlight tokens, renderer, buffer handles or component catalog. Feature
interaction reducers/Executors and native resource adapters remain consumers of
the approved core contract. Do not add another Store, queue or lifecycle framework.

For standalone reuse, choose a separate, explicitly selected Neovim presentation
module only after the host pilot is accepted and a second consumer demonstrates
the need. Extract the same implementation and negotiate a small versioned
presentation contract; do not bundle copies, search sibling checkouts or install
implicitly. Until that decision, preserve existing standalone plugin UI and
describe its visual parity limits honestly. A future common contract alone does
not establish shared styling; missing kit capabilities must not trigger a newly
invented fallback style/framework. Host attachment must retain one chrome owner.

## Tokens: theme-linked, not a new palette

Proposed public groups use `TesseraUI*`; existing names may be aliases during a
bounded migration. Register default links after theme changes, respect user
overrides, and keep the terminal theme's inherited surfaces and indexed palette.
Do not force `termguicolors`, RGB backgrounds, a font family or font size.
The terminal/client owns fonts, zoom, glyph availability and physical cell size.

| Semantic token | Initial theme source / treatment | Use |
| --- | --- | --- |
| `Surface`, `SurfaceFloat`, `Text` | `Normal`, `NormalFloat`, `Normal` | Plain readers and chrome; no elevation colors |
| `Muted`, `Heading`, `Border` | `Comment`, `Title`, `FloatBorder` | Secondary text, headings, single-line boundaries |
| `Action` | `AgentWinBarButton` | Labeled enabled control |
| `Active` | `AgentActivityActive` | Current module; reverse/bold plus visible active marker |
| `Focus` | Inherit text color; underline/bold plus reserved `>` marker | Keyboard focus, including on an already active item |
| `Hover`, `Pressed` | Inherit text color; underline / reverse with explicit pressed marker | Optional pointer feedback, never focus or activation authority |
| `Disabled` | `Comment` plus `Unavailable` and a reason | Unavailable action; keep readable, not only faint |
| `Info`, `Warning`, `Error`, `Success` | `DiagnosticInfo`, `DiagnosticWarn`, `DiagnosticError`, `DiagnosticOk` | Always paired with status text |
| `DiffAdd`, `DiffDelete`, `DiffChange` | Native `DiffAdd`, `DiffDelete`, `DiffChange` | Preserve diff `+`/`-` and context semantics |

Focus/pressed attributes are additive treatments, not competing blanket
backgrounds. Priority: unavailable/busy gates behavior; press overrides hover;
focus remains visible; active module/check state remains legible underneath.
Reserve marker cells before fitting text so state changes do not shift targets.
Use `*` as an ASCII active marker and `[x]`/`[ ]` for checked/unchecked fallback.

Dark/light acceptance requires actual terminal palettes, not merely toggling
`background`. Aim for at least 4.5:1 text contrast and 3:1 essential boundaries/
focus indicators on the tested rendered palette. Indexed colors and reverse video
cannot guarantee these ratios without knowing terminal colors. Record palette
and client test evidence locally; unresolved contrast is an acceptance gap.
Do not put essential instructions only in gray or rely on red/green distinction.

## Geometry and density

All dimensions are **display cells and rows**, never bytes or assumed pixels.
Use `strdisplaywidth` for fitting and native display-column conversion for hits;
convert to byte offsets only at extmark APIs. Do not split UTF-8 or combining
sequences. Test wide characters, combining marks, emoji sequences, tabs and
ambiguous-width glyphs against the actual grid. A codepoint-count loop alone is
not evidence of grapheme-safe clipping.

- Spacing scale: zero, one or two cells horizontally; zero or one blank row
  vertically. Content padding is one cell in narrow layouts, up to two in wide
  readers. Avoid blank rows between every metadata field.
- Borders: existing square `┌─┐│└┘`, one cell thick, one owner per boundary;
  ASCII `+-|` is the same kit's glyph mode. No nested card border around every
  list entry. Compact buttons use `[ Label ]`; flat navigation uses a marker.
- Icons are optional accents beside text, omitted before labels are truncated.
  Every action has a text fallback, including Close, Previous and Next. No
  required Nerd Font; do not move icons onto borders as a new semantic channel.
- Desktop compact controls are one row; list rows are one row plus optional
  metadata. Mobile large controls use the existing three-row rectangle, including
  all border/padding cells in the hit area. List items can use two or three rows,
  with metadata inside the same semantic item.
- Three terminal rows do **not** establish a 44px touch target. Measure actual
  phone/client hit area at its current font/zoom and verify tapping separately.
  Do not claim phone usability from headless geometry or forwarded connections.

Honor effective layout, including explicit Mobile at 80×24 and 160×24, and
explicit Desktop at 35×24. Narrow Desktop remains compact and uses overflow.
Auto mode follows
terminal dimensions; density is constrained by height as well as width.
Do not infer device or browser routing from the selected layout.

### Fixed chrome budget

Shared navigation and module actions remain separate bands, fixed while content
scrolls independently. Desktop keeps the activity rail and compact action row.
Mobile uses `≡ | Files | current module | Close` or `← | ≡ | current module | Close`, then a bounded set of
priority actions plus `Actions`. Every omitted action remains in overflow.
Never grow another toolbar row merely because a module adds an action.

At **35×24**, reserve at least **10 actual readable content rows**, after native
tabline, statusline, command line, separators, winbars and all chrome. A target
budget is 6 rows for the two large bands, at most 8 rows for every other reservation,
and at least 10 for content. This is an upper-bound budget, not permission to
fill unused space. Measure the resulting content window, not just arithmetic on
`vim.o.lines`. Avoid duplicated Files tabs, file-only headers or extra More bars
on attached module readers.

If the budget fails: reduce to two one-row bands, then one navigation row with
actions under More. Shorter viewports use this compact fallback even in explicit
Mobile; it is a height constraint, not an implicit switch to Desktop. At heights
where 10 reading rows are physically impossible, keep close/return/overflow
reachable and maximize content; state the reduced reading capacity. Do not
replace the reader with a wall of stacked action tiles.

### Mobile navigation

Confirmed layout for the fixed module chrome:

- Module root: `≡  Files  <module>  ×`
- Project-start origin: `←  ≡  <module>`, with Close in the menu.
- Nested view: `←  ≡  <module>  ×`
- `≡` opens the navigation menu (modules, actions, close); the text `More` button
  is removed.
- Files stays a visible primary button at the root and is not pushed into the
  menu; inside a nested view Back precedes the menu and Files remains a
  menu entry.
- Back/Close menu entries keep text **and** gain `←`/`×` prefixes for
  recognition; corner icons are an additional affordance, not a replacement for
  accessible text.

Implemented for the attached host chrome: the previous fixed Files/More text
buttons are replaced by optional `←`, `≡`, module title and `×`. The menu keeps
text entries with `←`/`×` prefixes. At a 20-cell chrome (Desktop 35) Files moves
into the `≡` menu; at 26+ cells it stays a visible button. Host presentation,
panel chrome, MVI, registry UI, empty menu, native panel and Review header
suites were migrated to target ids and pass. External composed acceptance
(`pilot-final-e24o2mmt`, `review-acceptance-run.837afQ`) passed for the first
≡/←/× implementation on Mobile 35/80/120 and Desktop 35/80. The later corner
sizing and full-width title refinement also passed a fresh external run
(`pilot-final-9vwrko5o`, `review-acceptance-run.wt7nRt`): 4-cell corners at
chrome 20, 6-cell corners on phone/wide, full middle title, one-tap Back/Close,
stable snapshots and clean processes. A local Rex window shows
`≡ Files [Jira] ×` at the root and `← ≡ [Jira] ×` inside an issue.

### Mobile project start and standalone verification (2026-12-12)

Mobile is touch-first. Navigation, dismissal and starting an edit must be
available through visible tap targets. Do not instruct users to enter a Vim
mode or press a shortcut. `+ New file` enters text input in one tap.

The optional host services `touch_input` and `touch_select` use a native
field, kit-rendered controls and the existing menu picker. The text keyboard
is for the value. Cancel, Clear and the named submit action are tap targets.
Confirmations default to cancellation; the positive action requires a
stationary press/release. Resizing invalidates pending presses. Desktop and
hosts without these services use their own `vim.ui` providers.

At full height and 26+ columns, Files, editor, Git and Terminal
share the `≡` and `Files` rectangles at the top left. Only the title, return
control and contextual actions change. `≡` opens General; More opens the
current context. Files, Terminal and Git never present hidden editor tabs.
On short screens Back moves to bottom navigation. Up changes directory only.
Keep tree messages aligned to the card grid without file mutation actions.

Review findings covered by `check_mobile_start`, `check_mobile` and
`check_file_return`: same-cell Files round trips at 35/49/80/120, drag
cancellation, 35×10 focus and dirty-buffer return, touch-only search dismissal
and first character, retained terminal, Git context and a stale discard
decision after an intervening edit. Standalone Review returns from toolbar to
content and from content to the exact source, retaining the reader.

The first empty mobile editor uses a single list, without ≡ or More. Files
extends to the left edge, retaining the same label cells and hit area as
the workspace. The Git project title includes `↻` and refreshes the summary
on tap. Below it, pair Changes with Review and Jira with Agent where they
fit. Providers own the status text; use the existing kit button with the
longest fitting variant, dropping the detail before shortening the action.
Keep target positions fixed while summaries arrive. A dashboard puts Git
directly below the project actions. Follow with Find file, Search text,
New file, reopen when available, other enabled entries once per ID, Git
if not already shown in a repository, and Usage. Keep the embedded shell in General; Rex provides
direct shell access outside the editor. Scroll by whole cards or tap Next/Previous. The
existing toolbar renders kit buttons over its own rows; the original editor
buffer stays editable and receives the first character. No synthetic file
tab or Saved claim is shown. A reader opened from this screen uses `←` at
its root to restore the project without disposal; `× Close` stays in the
menu. The active file opened from Files uses `←` for its saved tree position.
Jira also promotes Back on a list page with committed pagination history.

### Mobile action placement

| Surface | Direct controls | Secondary actions and return |
| --- | --- | --- |
| Project | Files, then a single vertical list | Git and Usage open their own lists; dismissal restores the project |
| Files | Changes, New file, New folder, Find file when space permits | More: selected node, path and clipboard; destructive actions last. Up changes directory; Back leaves the browser |
| Editable file | Changes, Edit, Save, Search text when space permits | More: Save as, paths, file lifecycle, Markdown preview. A drag across Save must not write |
| PDF | Only available page directions, search | More: file operations without editing controls |
| Terminal | Changes, Paste, Enter, Stop when space permits | Pasting and executing are separate gestures. Back retains the shell |
| Git | Staged / Working, Compare, contextual shortcuts, Commits when space permits | Back restores the initiating view even after switching comparisons |
| Jira | Search, Next when available, Refresh | Preserve list history, issue selection and local draft. Confirm delivery explicitly |
| Review | Reader-specific actions; prioritize Edit drafts when drafts exist | Keep anchors and recipient checks across nested selections |

**Explain before selection.** For choices with similar technical names, put a
short outcome below the label inside the same selectable card. Keep the
current comparison visible and explain it again in the diff status line.
The optional plugin supplies its own descriptions through `describe_item`.
Never cover source text with an annotation. A line action follows the last
character. A count next to code opens that line's comments; a count in the
header opens all drafts. Anchor the reading card above or below the line
when space permits. Keep Edit, Reply and Delete available by touch, with
separate deletion confirmation. Editing or changing source invalidates
the action until the module can bind it to a saved location again.

**Changes path budget:** one stationary tap from project start, Files, editor
or Terminal in a repository. In full-height workspace views the button occupies
cells 1–11 of the second band. With the toolbar collapsed, use the tab strip
in the editor (35+ cells) or the bottom navigation in Files and Terminal
(27+ cells). No menu, scope selection or confirmation precedes the working diff.
Switching to Staged takes one additional tap. Back must restore the caller,
not just a file hidden behind it. Exercise the path against distinct staged
and working-tree contents, and compare the selected path and first visible
tree node before and after at widths 35, 49, 60, 70, 80 and 120.

**Reading several files:** for a complete ordinary unified preview, show
the file count and totals above two-line targets (path, then additions,
deletions and optional module marks). Both lines open the same file.
One file skips the list. Preserve the complete Git result for the comparison
while projecting just the selected file; a summary line must never produce
a code anchor. `↑`/`↓` navigate changed blocks and `‹ File`/`File ›` follow
the visible file order. Keep a separate scroll position per file. Back from
detail restores the list and selects the last inspected file. A second Back
restores the original screen. Oversized previews retain the bounded, explicitly
truncated fallback instead of reporting incomplete totals.

Use the shared toolbar for Last Turn when the module contributes it. The
optional `All ▾` filter reads locally rendered marks only. Verify All,
With comments and Without comments by pointer, including an unmarked file
and a marked file with identical surrounding text. Drag must not open a file.
Check that the context remains tied to the selected branch pair, that the
active file number changes, and that narrow views keep the Back target.

Review findings: the file title initially displaced the branch pair from
the status bar; the status now retains the pair. A press spanning a page
rewrite is rejected by changedtick. Git's trailing header separator for a
path containing spaces is removed before anchor validation. The native
pointer fixture checks the old side of `a file.txt` at line 21, then moves
to another file and verifies the original new-side comment at line 2.
Navigation reuses the captured result and has no Git mutation or delivery
step. The offline send check stops at recipient confirmation and cancels.

Inspect the rendered screen before opening a menu, while it is visible and
after dismissal. Check the same sequence in a terminal without true color:
the menu must cover background labels even when blending is unavailable.
Verify control bounds in display cells, including multibyte borders. Exercise
empty, modified, read-only, disabled and overflowing states; do not infer
usability from successful command execution alone.

`check_mobile_start` and `check_file_return` passed with real UI input,
including drag rejection, picker cancellation, retained module return,
first input, directory, selection and scroll. Mobile, mouse, layout-state,
presentation, fixed panel, MVI, registry UI, empty menu, native panel,
Review headers and interaction checks passed in isolated runs.

The optional `alongside = 'diff'` entry shares the first Changes band on
project start at 30 cells or wider. Other entries retain normal paging.
The Review plugin supplies the overview, decisions and reading progress;
the host supplies Git summaries, versioned file identities and navigation.
The 35-cell offline walkthrough verified project → Review → Changes →
Seen → Unseen → file list → Review, including the updated progress count.
Native 35/80/120 tests cover drag cancellation on overview rows, child
return, updated verdict counts and invalidation after another edit.

The Files attention picker uses the same touch cards and Back header.
At 20×12 the detail `!1 open · ◆1 draft` fits without losing a category.
The isolated runtime fixture verified cold Files entry, directory totals
and no changes to the notes file. Native 35/80/120 fixtures exercised
preview, cancel, explicit confirmation against a fake recipient, return,
and opening a marked file from the Attention picker.

The independent Review turn-history reader uses the same bounded action
rows and Back navigation. The 35-cell offline walkthrough used three real
local captures and checked that two turns sharing a timestamp remain
distinguishable. A 20×12 comparison showed the path, hunk and both sides
without scrolling through Git metadata. Native 35/80/120 fixtures cover
manual and latest-pair selection, per-file navigation without re-fetching,
and the distinction between saved-patch anchors and read-only comparisons.

The offline 35×24 workflow returned from a prepared Jira issue to the
project, captured a simulated turn, commented in Changes and confirmed
one batch against a local Inbox double. The next simulated edit was
verified in Check fixes. Back showed the updated fixed count and Jira
restored the prepared issue. Jira submission was a separate fixture.

The offline target gallery passed 670 checks with no unbound requirements.
Stable external runs `mvi-acceptance-run.HJb3vs` and
`review-acceptance-run.SJcdVD` verified standalone and composed Jira and
Review on Mobile 35/80/120 and Desktop 35/80, with an additional 20-cell
standalone split. Both manifest and owner fingerprint checks passed.
The Review run also passed composed comparison and anchor checks.

The optional Agent module uses the same panel, action rows and touch
dialogs. A module entry can request `alongside = 'activity'` to share a
start row with the preceding activity from another module when both fit.
The desktop activity rail collapses below 35 columns on native panels
to leave the full narrow window for content and Back. Agent's separate
offline fixture covers Mobile 35/80/120, Desktop 35/80, resize to 20×12,
assignment isolation, preview cancellation and same-request retry.

Agent uses two-row actions for the issue, reply teaser, message, current
changes and recorded turn. The reader keeps word wrapping; teaser fitting
uses the kit in plain cells to avoid width distortion from `linebreak`.
When the mobile panel has just one header row and at least 48 columns,
use spare title space for Actions and the leading action if it fits.
At 68×6, confirmations reclaim frame space for text and paging so the
last page is reachable without dismissing the keyboard.

Review's **Commit check** reuses the fixed panel and full-width action rows.
The host exposes `commit_summary(root, done, current)` for read-only Git
counts and staged file digests. It also accepts a requested `staged` or
`working` scope in `panel_changes` after `can_panel_diff` succeeds. On
small screens single-file staged views reserve space for the compact Seen
shortcut. The host owns Git navigation; Review owns progress and verdicts.

**Prepare commit** uses native panel chrome, shared input and confirmation
dialogs and full-width two-line file targets. A `row_only` action stays
available in the list and menu without competing for toolbar space. Selection
keeps file positions stable; the toolbar names the operation and count.
Checked rows use both a tick and active highlighting. Preview and final
confirmation are separate steps. Back clears selection or leaves the preview
before closing the panel. See `nvim/.config/nvim/tests/check_commit_panel.lua`.

On a 20×12 terminal the start screen keeps three touch bands: Files and
project name, the current action row, and paging. A pair of action labels
can share a band if both fit with their borders. A panel opting into
`keep_project` may display local Back and Project together when its exact
origin is still the project start. Close remains available through the menu.
Long confirmations page separately from the submit target. The submit
target is inactive until the final page; page navigation never confirms.
See [the phone workflow audit](phone-workflow-audit.md).

The optional Check fixes reader additionally passed native touch checks
at 35/80/120 and a 20×12 resize. Keep the local verdict actions together
in code view. Back restores comment detail, then the invoking reader.
The 35-cell offline runtime fixture verified stale rejection and explicit
refresh after changing a saved file without altering its sent comment.
These results cover synthetic native-editor input, not physical phone
contrast, live service access or browser rendering.

### Back and Close

Use one primary navigation control, not a hidden menu entry:

- **Back** appears in the fixed navigation row inside a nested view (for
  example an open Jira issue) and returns one level within the module.
- **Close** is the explicit dismissal action. Project return and file-tree
  return use Back without closing the retained reader or file.
- Both remain enabled during reader faults and loading, are labeled with text,
  and have a pointer/keyboard path. Menus and dialogs use the same `Close`/`Back`
  labels for dismissal; instruction text is never the only affordance.
- Keep the action band ordered by feature priority, without Back/Close.
- Corner controls are touch targets: `≡`, `←`, `×` widen with the chrome
  (4 cells at a 20-cell chrome, up to 6 on phones/wide windows) instead of
  staying a three-cell glyph slot. The module title is a boxed block that fills
  the entire remaining middle space between the corner controls; it is not a
  plain label and does not leave an empty gap before `×`.
- When the chrome is too narrow for both a 12-cell Actions control and a labeled
  critical action, keep the critical corner affordance and omit the redundant
  Actions control; the `≡` navigation menu already lists every action. Do not
  push Back/Close into overflow.

## Initial component catalog: ten families

Implement these from existing surfaces, not a general-purpose declarative UI tree.

| Component | Inputs and composition | States / existing starting point |
| --- | --- | --- |
| **Button / Toggle** | Action ID, label, optional icon, checked, priority; compact or large rectangle | Focus, press, unavailable, busy, checked; `button_lines`, bracket buttons |
| **NavItem** | Destination ID, label, active state, return availability | Active independent of focus; activity rail and fixed panel navigation |
| **ActionBar** | Ordered actions, bounded primary slots, overflow | Stable IDs across resize; `draw_buttons`, `draw_native` |
| **Menu** | Action rows, title, optional sections; scrollable overflow | Focus, disabled reason, checked, empty; `actions` and native picker adapters |
| **ListRow** | Key, title, optional metadata, selection/action | Selected is not active module; Files tree, Jira issue rows, review history |
| **Card** | Heading, metadata, body made from text/ListRow/Notice | Lightweight content grouping; Jira issue/detail, note summary; no nested chrome |
| **StatusNotice** | Tone, concise text, optional recovery action | Info/error/success plus empty/loading variants; badges and reader status |
| **Dialog / Sheet** | Title, independently scrollable body, bounded ActionBar, explicit cancel | Confirmation/error/loading; notes sheet and picker shell; preserved origin |
| **Input** | Label, value, prompt/help, validation message | Editing, invalid, busy/read-only; wrap existing native prompt/Telescope input |
| **Diff / Note annotation** | Exact source side/range/revision, excerpt, status, actions | Draft, Code changed, pending, failed; existing diff reader and notes composition |

Empty and loading are Notice compositions, not two extra frameworks. Show
`No items yet` versus `Loading items…` distinctly; retained stale content is
labeled while loading. A static loading label is sufficient; animation must be
optional and timers owned/cleaned up. Errors keep actionable context and an
explicit retry where the feature permits it. Diff annotations must not restyle
away side/range information or silently re-anchor after edits.

## Interaction contract

| State | Meaning and required visible behavior |
| --- | --- |
| Active module | Current destination, persistent while focus enters content or menus |
| Keyboard focus | Control receiving Enter; visible marker plus attribute, cleared on leaving its surface |
| Selected item / checked | Content selection or toggle value; persists independently of focus and hover |
| Hovered | Optional pointer location feedback only; no action or focus movement. Terminals without motion events remain fully usable |
| Pressed | Captured target pending same-target stationary release; visible without a layout shift |
| Disabled | No invocation by keyboard, mouse or overflow; readable reason, no silent dead control |
| Loading | Busy action says what is happening; duplicate invocation suppressed by the feature; unrelated navigation/cancel remains usable |
| Warning / Error | Explicit text and recovery action when available; fixed discoverable summary links to details, never imply success or retry automatically |

Use F6 to enter/leave fixed chrome, Tab/Shift-Tab or arrows within it, Enter to
activate, and Escape to return/cancel. Toggle may additionally use Space when its
surface owns that binding. Preserve native input editing and reader mappings;
never steal Tab from ordinary editing globally. Disabled items may be focused
for explanation but cannot activate. Return to the exact captured content
identity where valid; do not guess a replacement source.

Adopt the fixed-panel stationary press/release contract for action controls:
release must be on the **same exact screen cell**, within the same target and
unchanged authority/geometry. Do not relax this to any point inside the rectangle
without a separate explicit interaction decision.
Cancel on drag, changed geometry, revision replacement, tab switch or teardown;
double-click must not invoke an action twice. Use the same measured rectangles
for painting and input. Scrolling over fixed chrome scrolls its owned reader,
without moving chrome. Menus scroll their own entries.

Keep capture under expression-map textlock side-effect free; admit through the
ordered command boundary. Content-dependent actions observe the saved content
cursor, not the chrome cursor. Tests must click from content focus, with no
artificial focus prepositioning. Painting and background state updates never
navigate, fetch, send, or steal focus.

## Migration and review sequence

1. **Read-only design review:** inspect this proposal against the current host,
   Jira and Review sources; agree token/state differentiation and the height
   budget. Reconcile concurrent changes by function/API, not stale line numbers.
   This gate is separate from approval of UI Core migration.
2. **Host pilot:** consolidate geometry, tokens and rendered hit metadata behind
   the existing fixed-panel contract. Add visible focus/press treatment. Review
   actual ownership, stale-input guards and cleanup before expanding adoption.
3. **Files:** migrate activity/navigation, buttons and menus, then tree rows and
   picker Close/input adapters. Preserve native picker selection and editing.
   Apply the bounded chrome budget before expanding large target styling.
4. **Jira:** consume shared attached chrome; map `TesseraJira*` presentation roles
   to semantic tokens and align card spacing. Preserve issue anchors, exact
   prepared-message previews, source identity and no-fetch retained readers.
5. **Review:** migrate host legacy notes only through its owner's coordinated
   cutover; migrate the independent plugin via negotiated presentation services.
   Preserve conditional send/discard capabilities, saved patches, drafts,
   receipts, recipient binding and exact diff anchors. Keep stock Plannotator
   unchanged. Do not remove legacy UI or install the plugin implicitly.
6. **Media and standalone decision:** adopt labeled pagination and shared dialog
   chrome while retaining graphics occlusion. Evaluate extracting the single
   presentation module using real offline host/plugin composition evidence.

Each step needs independent review before its implementation milestone is called
complete. There is no blocking question for this draft; standalone package
extraction is a later explicit scope decision, not a prerequisite to the host pilot.

## Local component gallery and acceptance gates

Propose a local Neovim component-gallery entry point in the test harness, not an
installed global command. It uses the real presentation kit with synthetic
fixtures: `Demo item`, `Sample note`, `No results`, `Loading items`, `Unavailable`.
No production providers, credentials, histories, corporate issue data or
screenshots; no external design uploads. Layout/density/theme toggles and a
state grid form the terminal equivalent of a component storybook.

Required matrix: Desktop 80×24, Mobile 35×24, explicit Mobile 80×24 and 160×24,
explicit Desktop 35×24, and short 35×16/35×10 fallback; terminal dark/light
palettes, icons on/off and ASCII mode. Run composed Jira and Review plus each
standalone plugin against this matrix; standalone parity remains a gap until its
owner adopts the contract. Fixtures use isolated state directories, never existing
persisted state. Exercise menus with zero, one and thirty actions, including an
unavailable last item, through actual picker scrolling rather than a mocked
`vim.ui.select`.
Show default/active/focused/active+focused/pressed/unavailable/loading/error,
including long labels and Unicode. Grid fixtures may scroll; the real composed
reader must satisfy its independent reading budget.

Acceptance gates for implementation, **not checks already passed by this draft**:

- **Geometry:** all visible targets in bounds, nonoverlapping, text/byte spans
  correct; 35×24 has at least 10 real reading rows and fixed navigation after
  scrolling. Wide explicit Mobile keeps large targets. Overflow stays reachable.
  CJK, combining marks and emoji must produce neither extmark errors nor
  misplaced focus; assert rendered grid and hit geometry, not byte counts alone.
- **Input:** attached-UI tests send real mouse press/release at corners, borders,
  padding and interior from content focus; test wheel, drag cancellation, stale
  menu choice, disabled targets, resize between press/release and tab changes.
  Close the owner/tab with a menu pending; verify the stale choice cannot run.
  Keyboard navigation shows focus distinguishable from active module and reaches
  every action. Pure reducer tests alone cannot pass this gate.
- **Theme/accessibility:** resolved highlight assertions plus actual dark/light
  terminal inspection and contrast evidence. No RGB palette overwrite, icon-only
  required controls, invisible focus, or false physical touch-target claims.
  Do not claim WCAG conformance from highlight links or these proposed targets.
  Actual phone tapping/rendering remains a separately recorded manual/device gate.
- **Composition:** offline Files/Jira/Review fixtures preserve source buffer/window,
  cursor/view, selected item and drafts across resize, switch, close and reopen.
  Return does not fetch. Attach/detach yields exactly one chrome owner; both
  dependency load orders and absent/unsupported capabilities are exercised.
- **Resources:** repeated open/close and failure paths leave no owned windows,
  buffers, extmarks, mappings, autocmds, subscriptions, timers or image placements.
  Restore only still-owned settings/mappings; preserve user replacements and
  persisted state. Pending callbacks cannot act on disposed presentations.
- **Regression:** run affected existing `check_theme`, `check_mobile`,
  `check_mouse`, `check_layout_state`, `check_file_return`, `check_panel_chrome`,
  `check_panel_interaction`, `check_panel_mvi`, registry/native-panel checks,
  `check_media`, `check_review_notes` and `check_last_turn` as applicable, using
  isolated configuration and temporary fixtures. Run module owners' standalone
  and real-host checks when their adapters change. Record actual commands/results;
  do not install globally, launch providers or treat fixture success as live delivery.
- **Independent review:** inspect state races, action/source identity, native
  failures, cleanup, Git side effects and claims of unsupported behavior. Record
  material findings/fixes before accepting each migration.

This draft was grounded by read-only source inspection. Runtime visual parity,
contrast, phone usability and component-gallery operation remain unverified.
