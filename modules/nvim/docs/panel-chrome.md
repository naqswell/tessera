# Optional fixed panel chrome

`AgentLayout.attach_panel(spec)` implements the version 1 presentation boundary.
It accepts any module ID/label and has no module filetype, transport, credential,
source-binding, recipient, persistence, or process-launch logic.

```lua
local handle = AgentLayout.attach_panel({
  version = 1,
  id = "tasks",
  label = "Tasks",
  tab = content_tab,
  win = content_win,
  buf = content_buf,
  origin = { tab = origin_tab, win = origin_win, buf = origin_buf },
  close = function() close_module_view() end,
})
if handle then
  handle:update({
    revision = revision,
    actions = {
      { id = "search", label = "Search", enabled = true,
        priority = 100, run = function() open_module_search() end },
    },
  })
end
-- Before disposing the module's content:
if handle then handle:detach() end
```

Capture origin before opening the panel tab. Unsupported versions and invalid
attachments return nil. Reattaching the same content identity and ID returns
the same handle. A conflicting live attachment in that tab is rejected.
Detach is repeatable and closes only the handle's chrome; the module owns its
content and cancellation. Close actions invoke the supplied callback.
The callback may ask about unsaved edits before disposing the panel.
In the modular three-row mobile header from 43 columns, Back, Menu and
Close each occupy eight columns.

## Windows and navigation

The module's original normal content window and buffer remain in place. The
host adds a normal split above it, rather than an overlay or proxy content
window. Window variables identify `tessera_panel_role = "content" | "chrome"`;
chrome also carries `tessera_panel_content_win`. Only content has the buffer
marker `tessera_panel = true`. Chrome never becomes an editor source.

For inspection and attached-UI harnesses,
`vim.b[content_buf].tessera_panel_chrome` identifies the owned chrome buffer.
Its `tessera_panel_controls` list contains callback-free rendered targets:
`id`, `label`, `enabled`, `selected`, `top`, `bottom`, `first`, `last`.
Rows and display columns are 1-based inclusive. Navigation IDs use `nav:`;
module targets use `action:` followed by the supplied stable action ID.
Find the normal chrome window through its window role and content-window
reference; do not assume a window count or infer source context from chrome.

Fixed navigation is `≡ / Files / selected module / ×`. Nested actions use
`← / ≡ / selected module / ×`; below 26 cells Files stays in the menu. At a project
start origin, the root shows `← / ≡ / selected module` with explicit Close
in the menu. The arrow returns to the project without disposing the reader.
A second bounded band holds
high-priority actions and Actions overflow. Every action is available in
overflow, including explicitly unavailable actions. The normal mobile bands
are three rows each, preserving at least ten actual reading rows at 35×24.
Shorter viewports use one-row bands, then navigation alone with actions in `≡`.
The viewport resets navigation scrolling when compacting the bands.
Owned chrome and attached content have zero winbar rows: file-only
Scratch/Review/notes/Last Turn headers are suppressed by window role. Reading
capacity counts actual text rows, and every fixed-action border remains visible.
Attached panels use `≡` rather than a duplicate status More.

Desktop retains its activity rail and selected-state styling. Files restores
the exact captured tab/window/buffer identity, without fetching or closing the
panel. If that identity is gone, Files is explicitly unavailable; the host
never substitutes another file, tab, or workspace. The origin tab's desktop
rail/mobile General menu can return to the existing panel without invoking its
module operation. Hidden-panel updates change presentation only.

## Updates and input

`update` replaces the presentation, returns true on acceptance, and never
executes an action or changes focus. Detached/invalid handles and malformed
actions return false. Action IDs are stable and unique within an update.
Callbacks are taken from the current enabled action map after validating the
attachment, revision, presentation generation, tab epoch, and geometry.

Mouse activation requires stationary same-target press/release. Drag, tab
changes, geometry changes, and intervening updates invalidate pressed targets
and pending menu choices. Selection-dependent callbacks run in the original
content window against the content cursor saved at press/menu-open time.
Wheel input over chrome scrolls content. The module's native content bindings
remain responsible for reading and selection.

Host chrome callbacks are non-expression mappings and may change focus after
validation. A content-buffer mouse forwarder must leave expression-map textlock
before invoking them, for example by returning an ordered `<Cmd>` dispatch.
Calling a host callback synchronously through `nvim_win_call` from an expression
mapping is not supported: Neovim forbids the required window/tab operations there.
Forwarding must preserve event order and the stationary press/release guard;
tests start with content focused, not with chrome artificially pre-focused.

An action may also bind a non-overlapping inclusive `first_row`–`last_row`
range of content buffer lines (1-based, at most 65 lines). This is another
target for the same action, not an independent callback. Republish after
changing the buffer: targets are bound to its changedtick. A press keeps
focus in content; drag cancels, and release uses the existing Store guards.

F6 enters chrome from content. Arrows or Tab/Shift-Tab traverse its stable
targets, Enter activates, and Escape/F6 returns to content. Escape from the
overflow menu also returns to content. A pre-existing buffer-local F6 mapping
is restored on detach unless the user replaced the host mapping meanwhile.

`AgentLayout.native_panel_mobile()` reports effective layout, including explicit
Mobile at wide widths. `User TesseraPanelLayoutChanged` carries
`event.data = { buf, win, mode }` for meaningful content geometry/mode changes.
Updates do not emit this event merely because labels or revisions changed.

## Verification boundary

Attached content/chrome retain zero winbar rows across updates, not only
attachment. Host paint clears module-written winbars with native authority
checks; role-aware OptionSet reconciliation also covers status-only writes with
no following presentation update. This preserves saved patch line numbers
without adding display headers to content.

`tests/check_review_panel_headers.lua` selects an actual Review plugin through
`TESSERA_TEST_REVIEW_PLUGIN` and core through `TESSERA_TEST_UI_CORE`. Its synthetic
runtime boundary drives real content-focused pointer Refresh actions at
35/80/120 columns and the status-failure path. It also exercises Neo-tree's
real lazy configuration from a source-loaded host without netrw: the host
provides the conventional FileExplorer group with `clear=false` before upstream
`open_current` setup clears it. This avoids the reproduced E216 without
suppressing errors or changing directory hijacking policy.
The test does not certify Review's separate post-Files-return action-binding fix.

Host-side verification: the new real-Review header test plus `panel_mvi`,
`panel_chrome`, `native_panel`, `module_registry_ui`, `mouse`, `mobile` and
`file_return` passed. The mobile Search test initially timed out; its isolated
rerun with explicit core loading passed. `git diff --check` passed.

The unchanged external Review harness was also run against the frozen failing
Review snapshot, isolating these host fixes. Stable run
`review-acceptance-run.MXZUyE` reports zero winbar/15 reading rows, preserved
source/view/patch anchors and clean disposal error gates at 35/80/120 columns.
It still exits 1 for six post-return pointer/keyboard Refresh failures in that
old Review snapshot. This is diagnostic separation, not overall Review
acceptance or approval of the plugin owner's subsequent fix.

`tests/check_panel_chrome.lua` exercises a synthetic module with a non-Jira
filetype using an attached UI: delayed attachment, original window identity,
fixed coordinates, scrolling, reading capacity, wide Mobile, compact screens,
saved-cursor callbacks, mouse/keyboard guards, exact origin return, background
updates, missing origin, callback-driven close, and repeatable cleanup.

Panel tests use `tests/panel_test_init.lua` to disable parser installation only.
Plugin installation, media rendering, live module data, and physical-device
rendering require their separate checks.

This API is panel presentation only. A shared optional-module registration and
context-services contract is a separate reviewed milestone; it will also support
multi-window views. It must not duplicate domain validation, persistence,
protocol, or process semantics already owned by module Rust runtimes.
