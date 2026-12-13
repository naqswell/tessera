# Tessera Jira for Neovim

An independent native, mouse-friendly Jira reader. It provides search, issue
details and explicit preparation of local frozen context. **Saved locally means
not sent.** Local drafting and exact-session OpenCode submission are separately
configured optional integrations; neither runs automatically.

## Install explicitly

Requires Neovim 0.11+, **Tessera UI Core API 1**, and a separately installed
compatible access executable. Core is an explicitly selected source dependency,
not a published release. Load its `lua/` package on runtimepath before Jira setup.
The reader has no host dependency or private Store fallback. Missing/incompatible
core disables reader actions with a diagnostic; loading/setup launches no process.
Add this directory to your runtime path using your plugin manager, or place it
in a native `pack/<group>/start/tessera-jira` package directory. No plugin manager
is required. Installation does not build or install the access module.

For a manual runtime-path setup in your own configuration:

```lua
vim.opt.runtimepath:append(vim.fn.expand("~/plugins/tessera-ui-core"))
vim.opt.runtimepath:append(vim.fn.expand("~/plugins/tessera-jira/nvim"))
require("tessera_jira").setup({
  profiles = {
    work = {
      source_id = "work-jira",
      command = { "tessera-jira-access" },
      env = {
        TESSERA_JIRA_PROFILE = "server-dc-v2",
        TESSERA_JIRA_URL = "https://jira.example.org",
        TESSERA_JIRA_TOKEN = vim.env.JIRA_PERSONAL_TOKEN,
      },
      jql = "assignee = currentUser() ORDER BY updated DESC",
      max_results = 50,
    },
    other = {
      source_id = "other-jira",
      command = { "other-compatible-jira-access" },
      jql = "project = OTHER ORDER BY updated DESC",
    },
  },
  projects = {
    [vim.fn.expand("~/projects/work")] = "work",
    [vim.fn.expand("~/projects/other")] = "other",
    [vim.fn.expand("~/projects/work/no-jira")] = false,
  },
})
```

Replace example paths and commands with your own **existing** project roots and
installed compatible executables. No user configuration is changed automatically.
Supply the PAT through your environment, not a tracked configuration file.
Standard access has no mskmac dependency. For the separately installed local
adapter, select `command = {"tessera-jira-mskmac"}` and
`env = {TESSERA_JIRA_MSKMAC = "mskmac"}` instead.
When adding the runtime path after startup, run
`:runtime plugin/tessera_jira.lua` once to register `:Jira`.
Use `:helptags <plugin-directory>/doc` if your plugin manager does not generate
help tags, then `:help tessera-jira`.

Setup and plugin loading make no requests. `:Jira` is the explicit entry point.
`:TesseraJira` is the namespaced equivalent. Existing user commands with either
name are preserved; if both names are occupied, use `require("tessera_jira").open()`.
An unconfigured or disabled project produces a notification and starts no process.
There is no implicit global profile. `setup({})` disables new panels.

### Project and source isolation

- The current file determines scope; unnamed/non-file buffers use the current
  working directory. An unrelated named file does not fall back to the cwd.
- Paths are canonicalized through symlinks. The longest configured containing
  root wins at a directory boundary; a nested `false` excludes its subtree.
  New files use their nearest existing real ancestor. Unresolvable existing
  symlinks fail closed.
- Configuration is explicit Lua supplied by the user. The plugin does not read
  or execute repository-local configuration.
- Each panel freezes the resolved root, profile, command, environment and
  `source_id`. Changing cwd, buffers or setup does not reroute it. Close the
  panel and run `:Jira` from another project to select that project's profile.
- Every subprocess runs with the canonical project root as its explicit `cwd`.
  Relative executable paths containing `/` (for example `./tools/access`) are
  converted to absolute paths against that root when the panel opens. Bare
  executable names use the frozen `PATH`; use absolute executable/PATH entries
  when you need unambiguous executable selection. Relative transport/fixture
  environment paths are consequently interpreted against the project root.
- `source_id` is required and should be a stable, unique label for a Jira
  system. Every response must echo it. This is local identity binding, not
  verification of a remote endpoint.
- All inherited `TESSERA_*` variables are removed before applying the
  profile's `env`; `TESSERA_JIRA_SOURCE_ID` is always forced from `source_id`.
  Ordinary environment variables, including `PATH`, remain available.
- Different source labels do not change the fixed origin of the same transport.
  Different Jira systems require separately configured supported transports or
  protocol-compatible access executables. There is no fallback between profiles.

For explicit offline use, configure a profile with
`env = { TESSERA_JIRA_FIXTURE_DIR = "/your/fixture/directory" }` and
`jql = "project = DEMO ORDER BY key ASC"`. The plugin does not discover fixtures.

## Read and prepare

The modular mobile reader shows the source, issue and description first.
**Actions → Details** reveals dates, project and query. **Comments** reads
the full discussion in memory through the configured context operation.
**Refresh** there reloads comments; **Back** cancels a pending load and
restores the issue position. For the offline fixture, open **DEMO-1 →
Comments → Back**. This does not create a snapshot, draft or submission.
Use **Actions → Prepare** to save a fresh context. A configured **Start task**
takes precedence over **To agent** on the toolbar; both remain in Actions.

`:Jira` opens one dedicated tab with a named **Jira** native scratch buffer.
A compact project title and full source label remain visible. The issue list
uses separated cards with highlighted keys, status/type, complete wrapped titles
and a human-readable page/result range. Descriptions keep paragraph spacing;
comments show author/date headings.

Actions occupy a **fixed normal split above the original content window**, never
the scrolling issue text or exact preview. Standalone navigation is `≡ Files Jira ×`
at the first page. Nested views and saved previous pages use `← ≡ Jira ×`.
Below 26 cells Files is in `≡`. The title fills the middle. The second band has
at most two feature actions and Actions overflow. Every module
action remains reachable through overflow. Files returns to the explicitly
captured workspace; `:Jira` returns without fetching again. An unavailable origin
never falls back to another tab.

Desktop controls use compact rows. Mobile
uses **three-row bordered button tiles**, centered labels and large click targets
covering the entire border, padding and label. Two or three columns fit the actual
window width; longer actions such as Prepare send retain their full labels.
Selecting Mobile in the optional host uses tiles even at **80/120 columns**.
Standalone `NVIM_UI=mobile` or `NVIM_UI=desktop` selects the presentation explicitly;
otherwise windows of **60 columns or less** use mobile automatically.

At **35×24**, two three-row bands leave at least ten content rows. Short viewports
use compact bands and overflow instead. Tab/Shift-Tab from content focuses chrome;
With the shared kit, Tab/Shift-Tab moves between controls and F6 or Escape
returns to content. Enter activates
its current target; `q` closes from either window. Wheel over chrome scrolls content.
Prepare always uses the saved content-window selection, even with chrome focused.

The target minimum is **35 terminal columns**; narrower widths are not certified.
Long unbroken reader text wraps natively rather than being cut off.
Details (in overflow, or `?` in content) toggles full project/profile/JQL and keyboard
help. Diagnostics are hidden initially. Disabled overflow actions say
`(unavailable)` and cannot execute. Errors retain a textual `Error:` prefix.
Meaning does not depend on color.

| Text control | Keyboard | Action |
|---|---|---|
| Search | `/` | Enter JQL and search from the first page |
| Refresh | `r` | Reload the current list page or issue |
| Next | `n` | Request the server's next list page |
| Back | `b` | Return to the saved list position or previous list page |
| Prepare | `p` | Fetch complete context for the open issue or cursor's list row |
| Close | `q` | Cancel work and close the dedicated tab |
| Draft (opt-in, prepared context only) | `d` | Prepare a local instruction/context draft |
| Prepare send (delivery opt-in) | `Enter` on control | Validate and freeze a submission; does not send |
| Send | `Enter` on control | Explicitly queue/resume the previewed existing session |
| Retry (unconfirmed only) | `Enter` on control | Reuse the same saved submission/request |
| Status | `Enter` on control | Read saved local submission evidence |
| Details | `?` or `Enter` on control | Expand/collapse project/query details and keyboard help |
| Issue row/control | `Enter` | Activate the item under the cursor |

Single-click an issue to open it; click **Prepare** in the issue view to save its
context. Activation occurs on stationary mouse release. Native drag selection
and wheel scrolling remain Neovim's own behavior. Double-click is not remapped;
on an issue row, the first stationary click can already open that issue.
The plugin does not change global mouse/clipboard/shell settings. Mouse use
requires mouse support already enabled by your Neovim setup (for example,
`:set mouse=a` if you choose). Keyboard navigation works without it.

Requests use asynchronous `vim.system()` with an argument array, appending
`request`, and schema-1 JSON on stdin. No shell interpolation or HTTP client
exists in the UI. Request supersession and closing invalidate late callbacks;
pending processes receive termination. A 135-second UI deadline bounds a request,
allowing the access module's 120-second collection budget plus process overhead.
Errors stay visible while previously readable content remains available.
Search commits its query, page and navigation history together only on success.
After a failed new query, Next and Refresh still use the last successful query
and its offsets.
Reader UI state uses one shared-core Store per panel: bounded query, page/history
IDs, request generation, loading/error, selection and mode. Native capabilities,
frozen execution configuration and response bodies/bytes stay outside that Store.
See [the reader migration boundary](doc/mvi-migration-plan.md).
Refresh in a saved-context view fetches a fresh issue view; it never rewrites
the saved snapshot. Prepare is always explicit.

### Local snapshots

Prepare requires matching issue/source identity and complete issue/comment
coverage. It writes a unique JSON file under:

```text
stdpath("state")/tessera/jira/contexts/
```

Each snapshot includes `schema_version`, `source_id`, `project_root`,
`profile_name`, decoded `context`, and `raw_response`. The `raw_response` JSON
**string** preserves the exact original response stdout and is the authoritative
payload, including unknown numeric fields beyond Lua's exact integer range.
Decoded `context` and the overview are for presentation; decoding/re-encoding
can round large numbers. Consumers requiring fidelity should parse `raw_response`
with a lossless JSON implementation. The readable overview shows issue text,
comments, coverage limitations and the saved path. Plain-text/wiki description
and comment paragraphs retain newlines; rich-text objects have a minimal fallback.

The state root must be an owned private directory (`0700`), not a symlink.
Missing directories are created privately; existing permissions are never
repaired. Ancestor aliases such as macOS `/var` and `/tmp` are canonicalized.
Canonical ancestors must belong to the current user or root and must not permit
group/other writes, except root-owned sticky directories such as `/tmp`.
All snapshot operations then use the canonical state path.

Private directories use `0700`; exclusive staging files begin at `0600` and
are synced/read-only (`0400`) before an exclusive hard link atomically publishes
them. Existing names are never overwritten. Unsafe existing snapshot directories
are rejected rather than chmodded. Filesystems must support hard links.
Snapshots are immutable to this plugin; their owner can still explicitly change
permissions or remove them. No automatic retention or deletion runs.
This requires trusted filesystem ancestry and POSIX ownership/mode semantics.
Validation uses pathname-based libuv calls, not directory-fd-relative operations;
it is not a general defense against concurrent namespace changes by a trusted
owner/root or additional ACL grants. Ownership, ACLs and administrative changes
outside those mode checks remain part of the local environment's trust boundary.

Coverage includes the issue and all collected comments, not linked issue
bodies, history or attachment contents. Collection is not an atomic upstream
snapshot. The overview clearly says **Saved locally — not sent**.

## Start task

For the modular installation see [project task rules](../../../README.md#project-task-rules).
With the offline fixture bound to a temporary Git root, use
`task_rules = { [root] = { base = 'main', branch = 'demo/{key}' } }`
alongside `jira` in the bundle options. With a committed local `main`,
open **DEMO-1 → Start task** and inspect `demo/DEMO-1`. **Back** cancels;
**Create** makes a separate checkout. Remove the rule and restart to hide
the action. This does not prepare a handoff or change the panel's binding.
For a type and title suffix, use `branch = '{type}/{key}-{topic}'`.
The fixture's `Task` type maps to `feature` by default.

## Mobile project handoff

Set `project_handoff = true` **inside a profile** with `handoff` configured
as below. This explicitly selects the profile's canonical project root as
the proposed destination for the shortcut. Use the ordinary **Draft** flow
instead for a different worktree. The Agent and Review editor plugins are
optional. Delivery requires the separately configured OpenCode adapter.

1. Tap an issue → **To agent**. Jira retrieves all comment pages and saves
   the context. From an existing context the same action reuses its snapshot.
2. Enter the instruction (up to 16 KiB) → **Save draft**. Review the issue,
   comments, instruction, destination and exact payload. **Edit** saves a new
   local draft. Back → **Resume** reopens the draft for this snapshot.
3. With delivery configured, **Prepare send** checks the existing assignment
   and observed directory. Review the host and exact session before **Send**.
   Without delivery the flow stops at the local draft.
4. **Status** reads saved evidence. If acceptance is uncertain, use **Retry**
   on the same prepared submission. Acceptance does not mean work is complete.

See [project handoff review](../docs/project-handoff-review.md) for offline checks.

## Optional local handoff drafts

Install the independent handoff executable separately, then explicitly add this
field to each profile where local drafting is wanted:

```lua
handoff = {
  command = { "tessera-jira-handoff" },
  env = {},
},
```

Profiles without `handoff` have no Draft control/key mapping and start no handoff
process. The plugin never builds or installs the executable. Draft is available
only after **Prepare** has saved a context snapshot.

Click **Draft** (or `d`), choose an existing absolute destination directory, and
enter a concrete instruction. The default `vim.ui.input` instruction prompt is
single-line; custom input providers may supply multiline text. The instruction
is passed unchanged, including its original language and whitespace. Neither
prompt guesses a destination or instruction. Cancelling either prompt starts no
process and writes nothing.

The snapshot, origin project, source and handoff configuration are frozen across
the input sequence. The handoff environment is separate from access environment
overrides: inherited `TESSERA_*` values are cleared, then only `handoff.env` is
applied and `TESSERA_JIRA_SOURCE_ID` is forced from the profile. Its command runs
as an argument array with `request`, with the frozen canonical origin as cwd.
Relative commands follow the same project-root rules as access commands.
The proposed destination does not select another Jira profile or an agent.

The independent Rust handoff module validates the saved context and writes a new,
self-contained local draft. It owns draft persistence under
`XDG_STATE_HOME/tessera/jira/handoff-drafts` (HOME fallback), separately from the
editor's snapshot directory. The UI shows the returned draft path and exact
multiline message, without rebuilding or translating the preview:

**Saved locally — not sent; compatible delivery adapter required.**

Back returns to the prepared context. Refresh returns to the issue reader;
neither action changes the saved draft or snapshot. Navigation, refresh and
closing invalidate pending input/process callbacks. If a process already saved
a draft before cancellation, that local file may remain; there is no background
worker, automatic retry or later submission.

The handoff module itself has no Send/Retry, recipient discovery or native Inbox
call. A saved draft is not an assignment, queue entry or receipt. The native Inbox
person-message interface remains unsuitable because it can substitute sessions.

## Optional exact-session OpenCode delivery

Install `tessera-jira-opencode` separately and explicitly configure `delivery`
on the selected profile. Local drafts remain usable without it. For example:

```lua
delivery = {
  command = { "tessera-jira-opencode" },
  env = {
    TESSERA_JIRA_OPENCODE_URL = assert(vim.env.JIRA_OPENCODE_URL),
    TESSERA_JIRA_OPENCODE_PASSWORD = assert(vim.env.JIRA_OPENCODE_PASSWORD),
    -- Optional: TESSERA_JIRA_ASSIGNMENT_COMMAND = "/your/explicit/pln",
  },
},
```

The URL must identify your explicitly selected existing loopback OpenCode
endpoint, including its port. Supply the existing password explicitly; do not
put secrets in tracked configuration. Provider environment is separate from
access/handoff overrides and clears inherited `TESSERA_*` variables before
applying `delivery.env` and the forced source ID. Command, environment, canonical
origin cwd and source stay frozen for the panel and each prepared submission.

From a saved draft:

1. **Prepare send** invokes the provider's `prepare` operation with that exact
   `draft_path`, origin project and issue. It validates the existing Review
   assignment and exact OpenCode session/observed directory, then saves a
   prepared submission. It does **not** POST a message.
2. Inspect the exact host, session, destination, native message ID and unchanged
   message preview. **Send** is a separate explicit click. It queues the message
   with `resume:true`, which may start processing in that existing session.
3. **Status** reads saved local evidence. An unconfirmed attempt exposes
   **Retry**, which reuses the same submission path and native message ID.
   Unknown/invalid responses require Status first. No automatic retry or new
   identity is created to recover uncertainty.

Controls are inactive while an operation is pending. Confirmed acceptance shows
**Accepted by OpenCode — not completed**, with no Send/Retry action.
Back returns to the original local draft; its Status control uses the existing
submission rather than preparing another one. Errors preserve the readable
preview and block unverified state transitions.
After reader navigation or refresh, Status remains available for the panel's
last prepared submission, using its original frozen identity.

The provider rechecks exact assignment/session/directory before Send/Retry.
Directory observation is not an execution lease: the session may move later.
Acceptance does not establish that the agent read or completed the work.
Native ID deduplication has no permanent guarantee after deletion/cancellation;
Retry means the same saved request, not permanent exactly-once delivery.

Navigation/closing invalidates UI callbacks and can terminate the foreground
provider process, but **does not revoke a potentially accepted native message**.
There is no background sender, session creation, recipient fallback or service
startup by the plugin. Current `pln agent --json` requires the native Inbox
backend to be available for assignment lookup; browser interaction is not
required. An existing configured OpenCode endpoint is also required.

## Native host integration

### Optional module registration

When the supported methods are already available, the plugin registers
`AgentLayout.register_module({version=1,id="jira",label="Jira",owner,refresh})`.
Otherwise it waits for `User TesseraHostReady` with `{version=1}`. The same
idempotent adapter handles both load orders. There is no standalone registry,
host import, installer, or dependency on a host store.

One `open` action supplies a `main` entry on `activity`, `general` and `context`.
The host owns de-duplication against its legacy Jira command and retained-panel
entries. View-specific actions remain on the separate `attach_panel` handle.
Returning to the existing reader preserves its original binding and does not
fetch again.

Refresh reads cached module configuration and view state only. Local source
events and setup populate the binding cache. Unselected Jira or an explicitly
disabled project has no entries; a selected capability without a cached binding
is disabled with a reason. Menu refresh runs no process, filesystem profile
probe, environment read, or remote request.

The callback accepts the host-issued frozen native context and validates it
through `AgentLayout.context_valid(context)`. `open(context)` and
`config.resolve(context)` use its saved name/cwd and the module-owned cached
root/profile conversion. They never re-read the current file/cwd after a menu
moves focus. Fabricated, copied or stale contexts are rejected. Configuration
changes and registration disposal invalidate old callbacks.

Host readiness also reconciles an already-open standalone reader. Transfer waits
for its original content window to be foreground and for menus/input to finish.
It invalidates old input, removes standalone chrome, attaches the same content
to the host and publishes cached actions, then restores the reading view.
Declined attachment or a failed initial update rolls back to standalone chrome.
There is no refetch, source recapture or competing chrome owner. This relies on
the v1 host's transactional attachment cleanup guarantee; broken cleanup is an
explicit integration error, not a successful transfer.

`require("tessera_jira").teardown()` disposes registration, closes the owned panel
and cancels pending work. Persisted snapshots/drafts and user commands remain
untouched. A later explicit setup/open can start a fresh registration generation.

### Fixed panel chrome

The plugin creates an unlisted `nofile` buffer named
`jira://panel/<buffer-number>/Jira`, with `filetype=tessera_jira` and
`vim.b[buf].tessera_panel = true`. The flag and name are set **before FileType
or displaying the buffer**. It then opens that buffer in a normal dedicated
tab window and retains that window identity.

An optional host should respect this explicit panel flag: preserve the original
window/buffer rather than rehosting it in a floating file editor, and omit
file-only Review/Notes/sidebar controls. Returning to a normal file tab remains
the host's responsibility. The plugin is independently usable without a host.

The optional version-1 `AgentLayout.attach_panel(spec)` API receives only
`version`, `id="jira"`, `label`, the original content `tab`/`win`/`buf`,
`origin={tab,win,buf}` captured before creating the panel tab, and `close`.
Its handle accepts `update({revision, actions})` and idempotent `detach()`.
Each action has a stable `id`, `label`, `enabled`, `priority`, and revision-guarded
`run` callback. The host owns navigation, capacity, style and fixed chrome.
The plugin owns source identity, content, selected issue, requests and cancellation.
No host module is imported. An absent capability or nil handle selects standalone
chrome; a host handle prevents a second chrome owner. Attachment errors close the
new panel rather than opening competing chrome.

The content window has `w:tessera_panel_role="content"`. Standalone chrome has
`w:tessera_panel_role="chrome"` and `w:tessera_panel_content_win`; only content
has `b:tessera_panel=true`. Updates while Files is active neither switch tabs nor
reopen missing chrome. Closing cancels requests and detaches once. Revisions,
geometry changes and tab departure invalidate stale clicks/menu choices.

The optional layout bridge calls the already loaded
`AgentLayout.native_panel_mobile()` getter in the original panel window's
context. It never imports or requires host modules. The host emits
`User TesseraPanelLayoutChanged` with `event.data = {buf, win, mode}`, where mode
is `"mobile"` or `"desktop"`. Events for another buffer/window are ignored.
This honors the host's selected Mobile mode at wide sizes. If the getter is absent
or fails, the standalone environment/width rules above apply. There is no second
host layout configuration or required UI framework.

The content buffer publishes `b:tessera_jira_chrome={owner="host"}` or
`{owner="standalone",win,buf}`. **Content contains no controls.** For standalone
testing, the chrome buffer publishes read-only `tessera_jira_controls` entries
for visible targets with `id`, `label`, `enabled`, `win`, `buf`, `row`, `column`,
and `spans = {{row,first,last}, ...}`. Secondary actions are reached via Actions
and `vim.ui.select`; they do not have fictitious screen coordinates.
Host-owned tests use the host's own chrome metadata and menus.
Desktop targets have bracketed labels; mobile labels are plain text inside boxes.
Rows and byte columns are **1-based**, inclusive; mobile spans cover all three
tile rows. `row`/`column` identify the label for keyboard or `screenpos()` targeting.
Standalone `tessera_jira_layout` reports `"mobile"` or `"desktop"` on both buffers;
short screens may use compact targets even in mobile mode. These fields contain no
callbacks, provider settings or credentials.

Rendering lives in `lua/tessera_jira/renderer.lua`. Theme-linked
`TesseraJiraTitle`, `TesseraJiraHeading`, `TesseraJiraKey`, `TesseraJiraStatus`,
`TesseraJiraType`, `TesseraJiraButton`, `TesseraJiraDisabled`, `TesseraJiraSource`,
`TesseraJiraMuted` and `TesseraJiraError` groups use Neovim's existing theme colors.
`TesseraJiraMobileBorder` links to `FloatBorder` and `TesseraJiraMobileButton` to
`Title`, matching native bordered controls without fixed colors.
Wrapping, break indentation, gutters and cursorline are window-local settings.
Resizing/Details preserve the selected issue and reading byte position without
requests or changes to saved state. Draft/submission message lines remain
**unprefixed and byte-exact**; only surrounding UI gets presentation padding.

## Tests

```sh
export TESSERA_UI_CORE=/path/to/selected/ui-core
sh tests/run.sh
```

The core path is required; the runner does not discover, download or install it.
It supplies the selected source package to embedded test children too.
The runner creates and cleans a temporary XDG sandbox and invokes
`nvim --headless -u NONE -i NONE -l` for `tests/headless.lua`, `tests/draft.lua`,
`tests/delivery.lua`, `tests/reader_ui.lua`, `tests/mobile_ui.lua` and
`tests/pointer_ui.lua`, `tests/registration.lua`, `tests/reader_store.lua` and
`tests/core_dependency.lua`.
Tests fake asynchronous
process callbacks and exercise routing, identity mismatch, pagination, mouse
activation/drag suppression, back position, supersession, close cancellation,
snapshot privacy/publication failure and same-key different-source snapshots.
Regressions also cover frozen execution cwd/relative commands, failed-query
navigation consistency, rejection of unsafe state roots/ancestors, and exact
large-number retention in the authoritative response string.
Draft tests cover absent integrations, both prompt cancellations, stale prompts
and process responses, isolated source/cwd/environment, unchanged snapshots,
runtime errors, invalid response identities/status, and exact multilingual,
multiline preview bytes.
Delivery tests mock every subprocess: explicit Prepare without Send, immutable
path/message/target checks, double-click suppression, Status/Retry after uncertain
outcomes, accepted-no-resend, frozen routing, and stale callbacks after close or
refresh. They send no real messages.
Reader UI tests use a real 35-column split inside a wider editor, exercise
control mappings, multirow mouse hit maps, Unicode/long titles, resize/Details
reading-position preservation and early host panel identification.
Reader layout assertions run after normal initialization in an attached child
editor; the direct `-l`/synchronous `feedkeys` path intermittently crashed Neovim
0.12.7 during redraw/teardown tests. The separate mobile **attached-UI** test uses
real `nvim_input` and mouse input,
including borders/padding/labels, wide forced Mobile, standalone 35×24 capacity,
fixed coordinates after scrolling, compact short screens, stale menus/hotspots,
Files/background responses, saved-selection Prepare, Unicode wrapped titles,
exact previews, explicit Send/Retry and repeated close-key cycles. A mocked host
checks the version-1 attachment, origin, sole ownership and detach contract.
Actual host composition and independent review remain separate gates. All subprocess responses
are mocked; no Jira or native message endpoint is contacted.
The pointer regression starts with content focused and sends real press/release
input into a host-fixture Files control whose mapping changes windows. It covers
the expression-textlock E565 regression, ordered forwarding, stale geometry/tab/
closure rejection, and returning to the original Jira view without refetching.
Registration tests use a synthetic v1 host fixture in an attached child editor:
both load orders, exact context validation, frozen source conversion after focus
moves, cached-only refresh, command collisions, lifecycle revocation, deferred
late transfer and transactional attach/update failure injection. They preserve
the original content cursor and exact draft preview bytes across handoff.
Independent review remains a separate gate.
The two feature suites cover bounded detached schemas, successful-only query and
history commits, cancellation/late results, source-envelope rejection, exact
API 1 admission returns, terminal effects and missing/incompatible core gating.

An opt-in actual-host composition suite is also available. Supply the existing
host config and installed dependency directory explicitly:

```sh
TESSERA_UI_CORE=/path/to/selected/ui-core \
TESSERA_JIRA_TEST_HOST=/path/to/host/nvim/config \
TESSERA_JIRA_TEST_PACK=/path/to/site/pack/core/opt \
sh tests/run.sh host_registration
```

It loads the real host registry, source-context service, panel chrome and UI using
native `packadd` for already-installed dependencies. All subprocess responses are
mocked and parser installation is suppressed by the host's offline test helper.
It checks both load orders, readonly userdata contexts, late handoff, navigation
de-duplication, real Files clicks at desktop/35-column Mobile, retained no-refetch,
disabled projects and stale native sources. It uses isolated XDG state and does
not install or alter host files. Physical-phone verification remains separate.
Individual suites can be selected, for example `sh tests/run.sh mobile_ui`.
They never contact Jira or change user configuration. Mocked mouse events do not
certify a real terminal's mouse rendering. Actual access-module composition and
live provider verification are separate checks.

To reuse the parent-owned offline composition harness with an **already built**
access binary, select this Jira checkout explicitly:

```sh
TESSERA_UI_CORE=/path/to/selected/ui-core \
TESSERA_JIRA_TEST_ROOT=/path/to/selected/jira-modules \
sh tests/run.sh binary
```

This opt-in wrapper neither edits the parent harness nor builds/installs binaries.
It tests the real access executable with explicit synthetic fixture data.
