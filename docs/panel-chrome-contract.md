# Optional host panel chrome, version 1

Status: independently reviewed contract; implementation in progress.

This is the shared presentation boundary for the fixed-navigation correction.
It is module-neutral: the host receives presentation/callbacks, never Jira
configuration, transport, credentials or delivery logic. The broader plugin
registry, installation and capability lifecycle remain a separate stage.

## Attachment

The optional host API is `AgentLayout.attach_panel(spec)`:

```lua
local handle = AgentLayout.attach_panel({
  version = 1,
  id = "jira",
  label = "Jira",
  tab = content_tab,
  win = content_win,
  buf = content_buf,
  origin = { tab = origin_tab, win = origin_win, buf = origin_buf },
  close = function() end,
})

handle:update({
  revision = revision,
  actions = {
    { id = "search", label = "Search", enabled = true,
      priority = 100, run = function() end },
  },
})
handle:detach()
```

Capture origin before opening the panel tab. Attachment is idempotent for the
same content identity; unsupported versions return nil. Update replaces
presentation without executing operations or changing focus. Dispatch validates
current attachment, revision and enabled action ID, then invokes its current
callback. Detach is idempotent and disposes only owned chrome.

The standalone reader capability-detects the host and otherwise uses its own
fixed-action window. There must never be two simultaneous chrome owners.

## Ownership and geometry

The module retains its original normal content window/buffer, lifecycle,
selection, source binding and async state. The host owns a normal horizontal
chrome split above it, common navigation, active indication, menus, styling,
capacity and cleanup. No rehosting or overlay over reading content.

Window roles are `tessera_panel_role = "chrome" | "content"`. Chrome also carries
`tessera_panel_content_win`; only the content buffer has `tessera_panel = true`.
Chrome is never a source editor or inferred origin. Native panel discovery
returns the content identity even when chrome has focus.

`TesseraPanelLayoutChanged` retains explicit content buf/win/mode and emits only
meaningful geometry/mode changes. Avoid layout/redraw recursion.

## Navigation and capacity

Mobile fixed navigation follows the existing host style:
Files / selected module / More, then a bounded row of primary module actions
and Actions overflow. Files returns to the captured workspace without closing
the panel; selecting the module returns without fetching again. Missing origin
shows an explicit unavailable action or workspace picker, never a guessed tab.
Close calls the module callback, including async cancellation.

At 35×24 reserve at least ten actual content rows. Normally use one three-row
navigation band and one three-row action band, not wrapped tile rows for every
action. Reserve overflow first. On shorter screens compact the bands and move
secondary actions into overflow while retaining a positive reading area.
Every action remains reachable. Desktop keeps its established navigation style.

## Input and asynchronous behavior

- Use stable action IDs rather than numeric toolbar indices.
- Invoke selection-dependent actions against the saved content cursor.
- Explicit keyboard focus traversal, Enter activation and Escape-to-content.
- Native content selection, scrolling and wrapping remain intact.
- Wheel over chrome scrolls content, not navigation.
- Stationary same-target press/release is required; revision, tab or geometry
  changes invalidate pressed targets and pending menu choices.
- Background responses while Files is active never steal focus or switch tabs.
- Exact preview bytes, reading anchors and source/cwd identity remain unchanged.

## Review gates

Attached-UI checks cover fixed screen coordinates after scrolling, 35×24 content
capacity, wide Mobile, mode transitions, delayed attachment, Files/module return,
deleted origin, real pointer and keyboard actions, stale menus/clicks, selected
issue Prepare, background responses and repeated cleanup.

Standalone tests exercise the same fixed-content separation without any host
globals. Host and module implementations receive separate independent review,
followed by combined actual-binary fixture checks and visible Rex restart.
