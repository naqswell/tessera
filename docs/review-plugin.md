# Optional Tessera Review Neovim package

## Stage and ownership

`nvim/` is a standard optional plugin (`lua/tessera_review`, `plugin`, `doc`,
isolated Lua checks). It does not depend on the Tessera Neovim configuration.
This is the initial standalone extraction, pending independent review and a
coordinated host cutover. Existing host files are extraction references and
remain untouched. Loading private host modules from a checkout is not supported.
There is no compatibility package injected into `package.loaded`, no global
`AgentUI`/`AgentLayout` mutation, and no replacement registry.

| Owner | Responsibility |
| --- | --- |
| Rust runtime | Worktree binding and recipient validation; persistence; draft reconciliation and anchor validation; send receipts/idempotency; iteration identity, capture, retention and statuses |
| Native Plannotator | Browser UI, native comments/output, Inbox validation, queuing and delivery |
| Plugin Lua | Neovim source capture, optional Diffview reads, event wiring, ordinary commands, native process calls, reader/composer presentation and callback lifecycle |
| Optional host | Source/presentation adapters and shared navigation chrome |

Lua does not maintain a delivery queue, task/session registry, draft store,
iteration store or parallel native protocol state machine. `runtime.lua` is a
thin process adapter, not a replacement runtime. UI generations only invalidate
stale Neovim callbacks. No Rust/FFI UI framework is introduced. Operations run
on explicit actions; Last Turn has a read-only status timer while open, and
capability detection is cached per setup. Scrolling and local menus launch no
processes.

## Independent installation

Install the native CLI separately according to [installation](installation.md).
The editor plugin never downloads it, installs hooks, configures authentication,
starts services, or opens a browser during setup.

Use an existing checkout and point a plugin manager at its `nvim/` directory.
For a local lazy.nvim specification:

```lua
{
  dir = vim.env.TESSERA_REVIEW_CHECKOUT .. '/nvim',
  name = 'tessera-review',
  config = function()
    require('tessera_review').setup({ notes = true, last_turn = true,
      -- Optional, explicit shared presentation package API 1.
      -- presentation = { enabled = true },
    })
  end,
}
```

The optional `presentation = { enabled = true }` requires an existing
`tessera-nvim-presentation` API 1 checkout on `runtimepath`; nothing is
downloaded or installed. Omitted/false keeps the current independent chrome.
Selected but missing/incompatible/setup-failing packages fail that presentation
activation before a standalone reader or chrome is created; no fallback styling
is used, while runtime, browser, Inbox, notes, Last Turn and source handling
remain available. In host-composed setups the same table may carry the host
`attach_panel`/`register_module` adapter; `enabled = true` additionally selects
the shared kit. The package is presentation-only: it receives bounded labels and
visual booleans, never source contexts, patches, callbacks or reader resources.

The checkout location is user configuration. The plugin does not create global
configuration/package links. Other plugin managers can add the same directory
to `runtimepath`. Generate help tags through the manager's normal mechanism.
Neovim 0.11+ is required; the isolated suite was exercised on 0.12.7.

Remove the plugin-manager entry to uninstall. For the current process, call
`require('tessera_review').teardown()`. Neither operation deletes native state,
drafts, settings, receipts, histories or credentials. No migration is attempted.

## Settings and commands

`notes = true` and `last_turn = true` independently select the capability
modules; both default false. Browser settings retain the existing precedence:

1. `TESSERA_NVIM_REVIEW=none|plannotator`;
2. first line of `$XDG_CONFIG_HOME/tessera/nvim-review`;
3. `none`.

The default config home is used when XDG_CONFIG_HOME is unset. Unknown values
are disabled, not silently redirected. Browser `none` only disables browser
review and never deletes or disables notes/Last Turn.

With notes enabled, **Files → Attention** lists paths with local drafts
(`◆`) or confirmed comments explicitly marked **Still open** (`!`).
Folder badges total the comments below them. Tap a file to open it, or
Back to keep the tree position. Reopen Files or use Refresh after edits.

**Review → Turn history** opens retained iterations. Compare **Last 2** or
**Pick pair** to read all edits between completed snapshots. To comment on
a particular iteration, open its saved patch instead.

After an explicit send, **Accepted by Inbox** means the recipient's Inbox
accepted the batch. When edits are saved, open **Check fixes → Code** and
choose **Fixed** or **Still open**. **All fixed** counts sent comments only:
it does not approve the project, close Jira issues or send another message.
Use **Refresh** for external edits made while a reader stays open.

With editor notes and a compatible host, open **Review → Commit check**
from the project. **Staged** shows the diff selected for the next ordinary
commit. Mark each staged file Seen and use Back to check again. Reading a
working change does not mark its staged version. **Drafts**, **Check fixes**
and **Changes** link to the corresponding readers when available.

The check reports missing evidence separately from unresolved work. A
first commit without HEAD has no verified staged comparison. Unsaved named
buffers, unstaged or untracked files, conflicts, detached HEAD, an observed
active turn, unsent notes, pending batches and unresolved checks all need
attention. This deliberately conservative snapshot is not an approval,
test result, Git policy or live monitor. It never stages or commits files.

If the host offers **Prepare**, it opens a separate Git panel for the
current worktree. Select files there, preview the staged patch and confirm
the local commit explicitly. Back returns to a refreshed checklist. This
handoff neither approves the review nor changes any comment decision.
When Git is clean, verified fixed comments can remain visible alongside
**Working tree clean**. A pending delivery or a finding needing another
check still requires attention.

If the panel changes size while confirming a draft send, the original
confirmation can expire. **Not sent · tap Send** means the draft was kept.
Open Send again and verify the destination before confirming.

**Review → Resend N open…** previews a new message containing the original
comments and reviewed excerpts. Confirm the host, session and worktree
before sending. Drafts, fixed comments and those needing another check are
excluded. If the code or decision has changed, review it again first.
For an unconfirmed delivery use the saved receipt in Drafts. A confirmed
reminder returns the same comment to Check fixes without duplicating it.
These features require `note_attention` and `note_followup` respectively.

Existing commands are retained: `BrowserReviewResult`, `ReviewUncommitted`, `ReviewUnpushed`,
`ReviewAgent`, `ReviewInbox`, `ReviewNote`, `ReviewNotes`, `ReviewSend`,
`LastTurn`, `LastTurnHistory`. `Review` opens a comparison picker and
`BrowserReview` opens the captured comparison. User-owned command collisions
are preserved rather than overwritten. No global mappings or legacy globals
are installed; configuration can map the namespaced APIs explicitly.
`ReviewCapabilities` is an explicit source-cache/runtime-probe command for
hosted contributions whose cached availability is not ready.

`ReviewUncommitted` explicitly selects `uncommitted` (native
`--diff-type uncommitted`), using the frozen source worktree even when cwd or a
displayed history comparison differs. `ReviewUnpushed` retains its existing
behavior; `Review` deliberately remains the comparison picker.

Inbox contributes `review:inbox` / **Inbox** on **General** only, at the normal
priority 50. It shares `open_inbox(frozen_source, optional_thread)` with
`ReviewInbox`; registry dispatch never recaptures through the command.
It requires a valid issued source and cached Inbox capability, but not UI Core,
browser selection, notes or Last Turn selection. Setup and menu refresh perform
no capability probe or launch.

Inbox requires exactly `protocols.inbox_open: 1` from the selected wrapper/runtime,
as specified in [runtime protocol 1](runtime-plugin-protocol.md#explicit-inbox-opening).
Missing, malformed or unknown versions fail closed; `browser_feedback` is not
an Inbox compatibility substitute. Without this advertisement the contribution
remains disabled and `ReviewInbox` reports unsupported. Negotiation retains
schema 1, exact wrapper identification and canonical runtime response-path checks.
The runtime owns saved-discussion resolution from the frozen worktree. Optional
explicit thread IDs use ASCII letters, digits and underscores; runtime rejects
invalid IDs and extra arguments. No last-active conversation is inferred.
Capability support is not evidence of native deployment or browser success.

Send and history remain reader-owned actions with their existing explicit
commands. No new global Send/history menu shortcuts are introduced.

`ReviewNote` supports Ex ranges. Files must be saved. Diffview is optional:
when present, both sides retain working/index/commit provenance and original
excerpt. Last Turn notes use exact saved patch lines and retain the iteration
through the existing native `turn reference` operation. Text edits only update
text; they never silently re-anchor. Native `changed`/`unavailable` results are
displayed as Code changed/Source unavailable.

Save is local. Send note saves first and opens explicit batch confirmation.
Unselected drafts stay unselected; pending batches offer exact saved-receipt
retry and explicit discard confirmation. A receipt retry calls `pln send
RECEIPT`, not a lookup of whichever batch is now pending in the worktree.
Acceptance is not a claim of agent execution or correction.

Browser modes preserve working/staged/uncommitted/upstream-base native Git
comparisons. Arbitrary history is captured as the exact static patch. Missing
upstream produces an explicit unavailable state, not another range. The native
adapter freezes its own recipient on review open and retains output/receipt.
No native browser UI is modified.

## Negotiated runtime protocols and conditional operations

The plugin never uses `pln --version`, bare executable presence, or a guessed
launching subcommand as feature evidence. Setup resolves the configured wrapper
and runtime to canonical absolute paths once. Every wrapper call, including
help and negotiation, receives that same pinned `TESSERA_REVIEW_RUNTIME`.
Later cwd, PATH or environment changes cannot select another executable pair.

Only help containing the exact `Tessera wrapper protocol: 1` line and advertising
`--capabilities --json` permits `pln --capabilities --json`. Legacy/unknown
wrappers receive no guessed subcommands. The JSON response must have
`schema_version: 1`, `product: "tessera-review"`, `wrapper_protocol: 1`, and
`runtime_executable` canonically equal to the pinned runtime. Individual
`protocols` keys must be numeric 1; missing, malformed and unknown versions fail
closed per capability. Re-running setup explicitly re-resolves and re-probes.

The [Rust-owned protocol contract](runtime-plugin-protocol.md) defines
`browser_feedback`, `assignment`, `notes`, `last_turn`, `receipt_retry`,
`note_checks`, `note_send_expected_recipient`, and `note_discard_expected_batch`.

The optional `note_checks` reader compares confirmed sent notes with the
saved worktree. It uses ordinary Review panels, local decisions and the
runtime's conditional token protocol. Drafts exposes the entry after
negotiation; General and Context can also return to a retained reader.
The reader does not infer authorship or interpret an accepted receipt as
proof that an agent has acted. Only a human marks a fix.

Review findings for this reader: on a 35-cell screen the status action
originally displaced Reopen. Code view now reserves the primary actions for
the decisions. Resizing to 20×12 could reset the cursor to line one, so the
reader restores its own last code view after the chrome resize. The content
check includes both the saved file and the translated patch source; loss of
a retained patch invalidates the displayed token. The local decision sidecar
uses the note lock and atomic state writer. A stale token, concurrent verdict,
unavailable file or failed read never silently produces a new Fixed result.
Neither code navigation nor a verdict invokes agent assignment or delivery.

Sending requires the conditional send protocol and calls
`pln note send --expect-recipient HOST SESSION` with explicit confirmed draft
IDs on stdin. Rust atomically checks the authoritative binding. IDs freeze
membership, not concurrent edits to draft text; this is not a fully atomic
preview snapshot.

Discard requires the conditional discard protocol and calls
`pln note discard --expect-batch BATCH --expect-receipt RECEIPT` with both values
frozen from the shown batch. Native conflicts (`recipient_changed` or
`pending_batch_changed`, nonzero exit and JSON `status: "conflict"`) refresh the
sheet and require a new confirmation. No automatic resend/discard and no
unconditional fallback exist. Receipt retry is independently gated by
`receipt_retry` and names the exact saved receipt.

## Source and presentation adapters

The optional `source.snapshot()` returns a copied source identity:
`root`, `tab`, `win`, `buf`, `revisions`, optional `title`. Capture happens
before opening menus/composers. Ordinary standalone buffers resolve their own
Git worktree, not a terminal's last-active session.
Diffview snapshots capture the displayed view's root and comparison before
asynchronous work, even when cwd belongs to another worktree. Supported
historical commit pairs remain exact static patches. Unsupported comparisons
and scratch surfaces are rejected rather than inferred as cwd/working.
The recipient picker displays the full worktree and invalidates both delayed
responses and selections when source window, buffer, cwd or comparison changes.

For an additional host-owned source surface, `source.anchor(snapshot, range)`
may return the exact displayed anchor: `root`, `path`, `side`, `line_start`,
`line_end`, `excerpt`, `revision`; or `nil, error` for unsupported contexts.
This is source capture, not recipient selection or runtime anchor validation.
It must use the passed frozen source rather than whichever window is active
later. Host-specific mobile patch mapping needs this explicit adapter; this
package never mutates a host's mobile state.

`presentation.attach_panel(spec)` is the sole optional chrome boundary. It
uses the approved panel-chrome version 1 attachment/update/detach contract
unchanged. The host gets content identity, captured origin and presentation
callbacks, never transport, credentials, binding state or delivery ownership.
When attachment is unavailable, the plugin owns a separate normal fixed-action
split above its normal content window. Only one chrome owner exists.

Standalone `≡` or `g?` exposes all actions, including `← Back to content`
and `× Close`. From the toolbar `←` focuses content; from content it returns
to the original source without closing the reader. The menu also offers
`← Back to source` for a valid tab/window/buffer identity. The title fills the middle,
and `×` closes the reader. Details shares the notice row, outside navigation.
F6 toggles content/chrome; Tab and arrows traverse controls, Enter activates
and Escape returns to content. The menu remains available with no domain actions.
The action menu is `vim.ui.select`; the reader keeps native scrolling,
selection, wrapping and cursor state. Press/release on chrome must match the
same cell, target and revision. Stale menus and torn-down callbacks are ignored.

Local review of the navigation change found two standalone gaps: a first
click from content could miss the chrome press, and resizing a split without
resizing the terminal could leave old bounds. Ordered buffer-local mappings
route gestures outside expression textlock and width changes invalidate the
reader presentation. The 16 offline Lua suites passed, including conditional
conflicts, saved anchors, late handoff and cleanup. Cargo fmt, Clippy and locked
tests passed (43 passed, one opt-in test ignored). No live delivery was tested.

`registration.lua` consumes the independently approved generic host
registration v1 API; it does not implement another registry. It installs the
`TesseraHostReady` listener before immediate discovery and registers a stable
owner with immutable metadata. Teardown permanently revokes that generation.
Actions for browser review, drafts, note composition and Last Turn share one
cached presentation across activity/general/context surfaces.

Refresh performs no process, project lookup, operation, native source recapture
or window change. Browser choice is cached at setup; runtime protocols are
cached by explicit operations. A plain-file worktree is cached by source
capture outside refresh (`ReviewCapabilities` can explicitly warm it).
Missing caches disable a selected capability with a reason. Unselected
capabilities are omitted; browser `none` does not remove notes or Last Turn.
The optional pure `source.cached_snapshot(issued_context)` may supply
already-loaded domain metadata for additional host-owned source surfaces.

The exact host-issued context object is retained for validation, never
deep-copied or serialized as an authorization token. The adapter freezes its
own root/comparison/view metadata during cached refresh. Dispatch validates
both the issued native context and that domain binding, then sends frozen
source/selection through the same snapshot/anchor/compose implementation.
The buffer/cursor currently under a menu cannot replace the frozen source.

Attached readers publish a primary **Close** action (priority 1000, always
enabled) in addition to their domain actions, so return to the source never
requires the Actions overflow. Standalone chrome keeps its explicit Close
control. This mirrors Jira's Back/Close primary slot in the shared design
contract.

Reader records retain a domain source separately from Files-return origin.
Navigation returns to the exact applicable retained reader without fetching;
ambiguous instances require an explicit choice. Retained focus saves and
synchronously restores the reader view, so window-entry scrolloff correction
cannot move the cursor on a read-only Files/module return. The registration
regression covers a short retained window whose cursor sits inside the
scrolloff margin. Already-open standalone
readers are reconciled on late host readiness. Hidden readers, chrome focus,
active menus and pressed input defer transfer. At a safe content-focus boundary
the synchronous guarded transfer invalidates old input, removes standalone
chrome, attaches the same content identity and publishes cached actions.
Ownership commits only after that first update succeeds. Refusal or initial
update failure detaches the returned handle and reconstructs one standalone
chrome, preserving source, origin, cursor/view and focus without reopening or
fetching. Missing/replaced content is not recreated. Legacy globals without
the new registry readiness contract do not trigger destructive handoff.

This is a separate adapter milestone from the five review fixes. The consumer
contract fixture and isolated actual-host registry/context/chrome composition
pass, but this package does not claim full host integration is complete.
Host Files/module return, real pointer behavior,
wide/narrow layout transitions, 35×24 rendered capacity, Rex restart and
reconnect require coordinated host checks. At this registration milestone,
Review Store/MVI migration was deferred pending host pilot approval. The
subsequently authorized reader slice is recorded below. Rust remains
authoritative for conditional operations.

## Last Turn

The view reads Rust-owned status/diagnostics and saved patch bytes. Running,
Completed, Failed, Interrupted and Incomplete remain explicit; boundary labels
are not upgraded. An open iteration stays selected when a newer iteration
appears; New changes is an explicit action. Background reads update only the
existing reader, never switch to its tab. Closing stops the status timer.

Unlike the old inline-header reader, the saved patch starts at buffer line 1.
Status belongs in chrome/winbar, so persisted patch anchors retain correct
saved-file line numbers. No snapshot Git operations, commits or refs are
created by the UI.
Current assignment and ignored-event diagnostics appear as virtual display
rows alongside the retained patch, without shifting persisted patch-line
anchors. A Capture warning indicator and Diagnostics action remain available.
A newer ignored session-mismatch event does not hide behind an older completed
patch, replace that patch, or upgrade its saved iteration status.

## Verification and migration gate

Run:

```sh
nvim --headless -u NONE -i NONE -l nvim/tests/check_standalone.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_review_regressions.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_registration.lua
# With the locally built target/debug/tessera-review:
nvim --headless -u NONE -i NONE -l nvim/tests/check_runtime_contract.lua
```

The suite runs without host configuration, browsers/providers or native state.
It checks missing/unknown capability behavior, no setup processes, preserved
command ownership, frozen source/range/excerpt and original-language text,
save-versus-send, Code changed, selection confirmation, pending retry/discard,
explicit agent choice/cancel/Inspect only, Diffview old/new snapshots, native
exact-history bytes, Last Turn status/cursor/New changes/background focus,
fixed chrome ownership, stale callbacks and cleanup.
The regression suite reproduces the five independent-review findings using
real isolated Git roots, without source-root overrides. It checks exact
Diffview B/base→target capture while cwd is A, same-tab stale recipient replies
and picks, current diagnostics alongside old patches, conditional send/discard
conflicts, legacy/unknown/mismatched capabilities and pinned executable pairs.
Its wrapper fixtures exercise Lua behavior; Rust owns lock/persistence tests.
The runtime-contract suite also composes the real built binary and wrapper in
isolated XDG/Git state. Capability negotiation and actual conditional conflicts
pass without invoking any native/provider process or creating a receipt.
The registry-consumer fixture checks host-first/module-first discovery,
cached capability filtering, opaque issued contexts, frozen file/Diffview
composition, stale domain bindings, exact retained return, permanent disposal,
late-host deferral, attach/update/rollback failure injection, single chrome
ownership and zero process/refetch/operation calls during presentation.
It is not a substitute for the host owner's registry/context implementation
checks or actual composed-host validation.

The opt-in `nvim/tests/check_real_host.lua` loads the actual host
`module_registry`, `source_context`, `panel_chrome` and chrome layout helpers
from `TESSERA_TEST_HOST_NVIM`. It verifies all 16 browser/notes/Last Turn and
load-order combinations, absent-plugin contributions, missing runtime
capabilities, opaque userdata identity, frozen dispatch, exact retained return
and late-host single chrome ownership. It negotiates capabilities with the
real pinned local wrapper/runtime. With `TESSERA_TEST_DIFFVIEW` it also opens
actual upstream Diffview in the disposable repository and verifies index/working
comparison, old-side provenance and frozen excerpt through real host dispatch.
Both modes passed. No browser/provider/service is called; native execution is
blocked. This is headless composition, not an actual-click or phone assertion.

### Stable milestone and local code review

The five findings plus pinned runtime gating are ready for independent
re-review. Registration is separately ready for independent adapter review.
The local review covered source/recipient identity, callback generations,
Git side effects, asynchronous completion, capability failure and chrome
ownership. Material corrections included false-valued availability being
mistaken for a failure, stale async reader callbacks, Files-return origin
being mistaken for a domain source, replaced-content cleanup, and failed
host updates leaving chrome ownership unresolved. Disabled callbacks now
also refuse direct invocation. Regression checks cover these cases and UI
disposal leaving a submitted process running while ignoring stale completion.
UI teardown never cancels delivery or changes Rust receipt state.

Validation: all five package Lua suites, actual upstream Diffview composition,
`cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`,
`cargo test --locked` and all 54 Python tests passed. The native preset test
remains explicitly ignored. Independent re-review and coordinated attached-UI
checks remain required. No MVI implementation, host cutover, installation or
commit was part of that registration milestone.

## Reader interaction Store slice — independent review pending

The user subsequently approved this slice after shared-core, host and Jira
reader migration review. Changes are limited to the Review plugin and this
document. This migrates reader interaction/attachment lifecycle, including
the common reader used for forms; it does not migrate draft/delivery rules.

### Selected dependency

Explicit dependency: `tessera_ui_core`, API **1**, package metadata **0.1.0**.
The reviewed uncommitted source is identified by manifest SHA-256
`1c996f66ee6be3ede7aeb1e843c9fac6ac36fe2d6da26b5bffc58ef151293970`.
The manifest hash and all 19 entries were verified against the selected
checkout. This is source evidence, not a release or invented commit.

Select that checkout through the existing plugin manager or explicitly place
it on runtimepath before `setup`. `ui_core.lua` checks API/module/Store surface
without host imports, installation or another Store implementation. Missing
or incompatible core disables dependent contributions with a reason and stops
reader commands before source discovery/runtime calls. Re-run setup after
explicitly changing core selection. Persisted state is untouched.

Browser review uses the same result/empty-state readers and is therefore
dependency-gated too; it is not falsely advertised as independent.
`ReviewAgent`, `ReviewInbox` and explicit `ReviewCapabilities` diagnostics do
not use readers and remain independent. Browser `none`, notes selection and
Last Turn selection still filter independently. Cached registry refresh
performs no dependency discovery, operation or process.

### State and resource boundary

`reader_state.lua` supplies a bounded feature schema, pure reducer and Executor
to the shared core. Each reader owns a distinct Store. State has presentation
revision, interaction/sequence counters, menu/press booleans, pending action ID,
attachment (`none`, `standalone`, `host`), transfer outcome, closed and fixed
error code. Strings are bounded to 128 bytes and counters to finite safe
integers. Snapshots reject unknown fields, metatables, resources and nested
graphs. No generic copier or private Store machinery is introduced.

Native window/buffer identities, text, cursor/view, action functions, source
metadata, opaque issued contexts, patches and attachment handles remain in
the resource coordinator. Issued contexts retain their original identity;
none enters a Store snapshot. Replaceable pending paint payloads occupy one
adapter slot; Intents carry only a scalar lookup ID. This is not a domain queue.

Messages commit synchronously through the Executor. Navigation/action Labels
are emitted only after pending action State commits; the coordinator validates
native identity, restores content focus, validates again, invokes once and
returns completion through an Intent. Admission is never a success receipt.
Reentrant menu and paint requests execute through the Store serializer rather
than assuming `accept` already completed them. State observers do not run effects.

Native authority is revoked immediately by an adapter-owned lease token when
input is invalidated, even if the corresponding presentation Intent is queued
behind an active callback. That token is not a second model/Store. It prevents
WinEnter/autocommand reentry from executing a formerly valid action or committing
a stale transfer before the serialized revision update is visible.

### Native transfer and terminal handling

Handoff remains one synchronous native transaction in the Executor. It checks
the safe foreground boundary again at execution, invalidates old input, removes
standalone chrome, attaches/publishes to the host and revalidates after native
calls. Only the final observed ownership/outcome is published. Refusal, thrown
attachment/update or changed authority restores standalone chrome when content
is still owned. Failed restoration disposes the reader. Reentrant focus changes
are not overwritten; replaced content is not closed or recreated.

Close revokes authority immediately and disposes only that reader's resources.
Faults use the core's deterministic terminal cleanup once; last committed
State remains readable, while Store status and the bounded fault diagnostic
are authoritative after fault. Native cleanup checks captured identities,
including deferred cleanup after a textlocked call. It does not acquire a
replacement attachment or cancel any submitted process. Rust receipts,
conditional send/discard validation and retries remain authoritative.

### Local review findings and verification

A separate local code-review pass identified and corrected:

- Reentrant `set` during a Label could admit an invalidation without painting,
  leaving Last Turn's selected metadata ahead of its buffer. Paint now executes
  through a scalar resource lookup Intent. The New changes action regression
  verifies selected iteration, exact patch bytes and anchor together.
- Native WinEnter could invalidate authority while its revision Intent remained
  queued. Immediate lease revocation plus post-native validation blocks the action.
- Failed initial split creation could leave a buffer behind. Initialization now
  uses the owned content buffer directly and retires failed native resources.
- A terminal paint could retire the Last Turn reader while diagnostics/timer
  code continued. Those continuations now check reader validity.

Checks use explicitly selected core via `TESSERA_TEST_UI_CORE`:

```sh
export TESSERA_TEST_UI_CORE="$CORE_CHECKOUT"
# Optional: also exercise the explicitly selected shared presentation package.
export TESSERA_TEST_PRESENTATION="${PRESENTATION_CHECKOUT:-}"
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_state.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_lifecycle.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_dependency.lua
TESSERA_TEST_PRESENTATION="$PRESENTATION_CHECKOUT" \
  nvim --headless -u NONE -i NONE -l nvim/tests/check_presentation_dependency.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_standalone.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_review_regressions.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_registration.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_runtime_contract.lua
# Additionally select the real host configuration and upstream Diffview checkouts:
TESSERA_TEST_HOST_NVIM="$HOST_NVIM_CHECKOUT" \
TESSERA_TEST_DIFFVIEW="$DIFFVIEW_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_real_host.lua
```

Coverage includes pure feature snapshots/transitions, private synchronous Msg
and Label ordering, observer reentry, terminal faults, two simultaneous readers,
stale menu completion, disposal without cancelling submitted sends, native
replacement/focus reentry, late-host rollback, preserved Last Turn patch/virtual
diagnostics, actual Diffview provenance, all 16 real-host capability/load-order
combinations and the real pinned runtime's conditional conflicts. The Rust
fmt/clippy/locked tests and existing 54 Python tests also pass; the opt-in
native preset test remains ignored.

The supplemental legacy host `check_last_turn.lua` and
`check_review_notes.lua` also passed in isolated XDG directories with the
explicit core and existing offline plugin packages. The first legacy harness
attempt timed out; an explicit offline startup check followed by fresh
isolated runs passed both. No host file or installed configuration was changed.

Independent reader-slice review and coordinated attached-editor pointer
acceptance remain required before cutover. These headless checks do not
certify live delivery, physical-device behavior or a global installation.

### External pointer rejection and retained-return repair

External acceptance initially rejected the reader slice at 35/80/120×24
Mobile (`review-acceptance-run.ZXWRuy`, stable copied source fingerprints).
Refresh worked before Files navigation but neither pointer nor keyboard Refresh
worked after the visible Last Turn return. Direct registry composition had
missed this native event sequence.

Root cause owned by Review: `TabLeave` advanced the presentation revision
without republishing the attached host action map. Its closures retained the
previous revision and were rejected after return. The new `leave` Message
revokes menu/press/action interaction identity but preserves an unchanged
presentation revision. Native authority still revokes immediately. Paint,
resize, transfer and explicit presentation invalidation continue to advance
the presentation revision. No action guard was removed and no return fetch
or direct dispatch workaround was added.

The feature regression proves that navigation rejects the old menu completion
while permitting fresh input against the unchanged published actions.
`check_native_return.lua` exercises actual host controls: visible General →
Last Turn, content-focused Files, visible General → Last Turn return, pointer
Actions → Refresh and F6/traversal/Enter Refresh. It checks retained source,
window/buffer/view, patch bytes, exact line-30 anchor and virtual diagnostics;
return performs zero runtime requests. This is an attached native editor
test, not a direct registry/reader callback substitute.

Two other failures had separate ownership:

- Last Turn refresh writes a content winbar. The host owner repaired enforcement
  of the zero-content-winbar contract for attached readers. Review did not edit
  host code or remove standalone status/diagnostic presentation.
- E216 was traced rather than suppressed. On the old copied host, the disposal
  tail's click hit the underlying Files toolbar. The exact stack was
  `layout_ui.toolbar_click` → Neo-tree command `execute` → `ensure_config` →
  `neo-tree/setup/init.lua:525`, executing
  `silent! autocmd! FileExplorer *`. The missing group belonged to host/dependency
  initialization, not Review cleanup. The host owner added the group before
  Neo-tree setup. The new regression records command/error stacks without
  clearing `vim.v.errmsg`; its default error gate still fails on an error.
  `TESSERA_TEST_TRACE_HOST_ERRORS=1` allows attributed-error investigation only
  and must not be used as an acceptance result.

Evidence from the unchanged external harness:

- `review-acceptance-run.MJyOqf`: Review-only action repair passed pointer
  **5→6** and keyboard **6→7** after return at all widths; the winbar and E216
  gates still failed on the then-current host.
- `review-acceptance-run.xokNGw`: with the host owner's repairs, the complete
  external run passed all three widths, geometry, stale input, anchors,
  no-fetch return, reader isolation and disposal error gates. Copy/run source
  fingerprints and approved core manifest verification passed.

Run the plugin-native regression with explicitly selected existing dependencies:

```sh
TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
TESSERA_TEST_HOST_NVIM="$HOST_NVIM_CHECKOUT" \
TESSERA_TEST_NATIVE_PACK="$EXISTING_PLUGIN_OPT_DIRECTORY" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_native_return.lua
```

Local review rechecked every revision-changing path: paint and handoff publish
their action maps, disposal revokes the owner, and navigation now changes only
input identity. The native regression, feature/lifecycle, standalone,
registration, five-finding and real-runtime conditional-conflict suites passed,
as did Rust fmt/clippy/locked tests and all 54 Python tests. Submitted-send
noncancellation and Rust conditional gates are unchanged.
The host owner's new `check_review_panel_headers.lua` also passed against the
repaired Review plugin in the isolated accepted host snapshot: Refresh and
status-failure headers, native actions and FileExplorer setup at all widths.

The external harness, host, core and runtime were not edited by Review.
These repairs are ready for independent re-review. **Cutover remains blocked**
until the coordinated review/approval gate is explicitly closed.

### Independent P2 follow-up: custom dialog authority

Independent follow-up rejected approval despite passing pointer acceptance:
notes' custom draft and send/discard dialogs still checked only
`sheet.revision`. Preserving the published action-map revision on departure
therefore allowed an old selection to open an editor or an old confirmation
to dispatch a conditional send after leaving the tab. The Rust conditional
checks remain necessary but do not authorize stale UI intent.

`Reader:guard` now freezes this reader's presentation revision, interaction
identity, admitted action sequence, immediate authority lease, native
tab/window/buffer identities and bounded source binding. It validates the live
reader and selected tab on every callback. These captured resources stay in
the closure; opaque issued contexts are neither copied nor put in Store State.
There is no global/universal state counter. Departure revokes the lease and
interaction identity even when returning to the same presentation.

The same guard is retained across each complete nested dialog chain:

- Draft selection and Edit text / Include / Exclude / Remove.
- Asynchronous recipient lookup and Send confirmation.
- Pending-batch discard confirmation.
- Assignment lookup, selection and result-driven reload.
- Reader-initiated list/compose admission, mutation completion/reload,
  Last Turn reference-before-save and save-then-review completion.
- Last Turn history lookup/selection and saved-file selection.

Fresh actions after return create fresh guards and still work with the same
host action map. A new action on the same reader supersedes an older pending
lookup. Already-submitted mutations continue; stale completions may release
their local busy flag but cannot submit another operation, close/reopen UI,
move focus or revive confirmation. Expected recipient/batch/receipt arguments
and explicit draft IDs remain unchanged.

`check_note_dialog_guards.lua` exercises departure and leave/return at both
picker levels, delayed recipient/reassignment/list results, send/discard
confirmation, mutation/save tails, delayed retain-reference completion,
Last Turn history/file callbacks, source-binding change, disposal and opaque
resource retention. Negative cases assert no new runtime call, dialog or focus
change; positive cases verify fresh conditional Send/Discard and edit/save.
The existing frozen-anchor save check now explicitly returns to the retained
composer for a fresh Save rather than issuing a hidden-form save from another tab.

```sh
TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_note_dialog_guards.lua
```

Local code review audited nested callbacks, prerequisite-to-mutation chaining,
post-mutation reloads, source/reader identity and completion-versus-cancellation.
The new regression and standalone, five-finding, registration, reader-lifecycle,
real-host/actual-Diffview and real-runtime conditional-conflict suites pass.
Rust fmt/clippy/locked tests and all 54 Python tests pass.

The unchanged external pointer harness passed again at 35/80/120×24 with stable
Review/host/core fingerprints: `review-acceptance-run.jn9SoB`. This confirms
that the original Refresh-return fix is preserved; it does not substitute for
dialog lifecycle tests or independent P2 re-review. **Approval and cutover remain
blocked pending independent re-review of this fix.**

### Bounded cutover parity follow-up

The parent reports independent approval of the stale-dialog P2 follow-up with
no remaining findings in that scope. The subsequent parity work adds the
collision-preserving `ReviewUncommitted` alias and General-only Inbox consumer
described above. Inbox capability negotiation was initially blocked; the approved
consumer is now wired to the runtime owner's additive contract recorded below.

Local review checked command ownership, exact source root versus cwd, cached
refresh, original issued-context validation, post-capability callback validation,
core-independent Inbox dispatch and missing-capability behavior. No new source
capture occurs through `ReviewInbox` during registry dispatch. No recipient
selection, persistence or delivery mechanism was added.

Standalone, registration, reader-dependency, five-finding/alias,
real-host/actual-Diffview and stale-dialog suites pass, along with Rust
fmt/clippy/locked tests and diff checks. External fixture
`review-acceptance-run.yI7JFG` passed native pointer assertions at 35/80/120×24,
but its owner-input stability check failed: it is **not stable acceptance
evidence** and requires a coordinated rerun once owner inputs are frozen.

The source bridge is a separate pre-cutover gate, not implemented here.
The current cached snapshot whitelist and binding do not preserve arbitrary
comparison-generation metadata. Proposed contract points for parent/host
review (not an adopted API):

- Distinguish not-my-surface (fallback permitted), recognized-unsupported
  (fallback forbidden), and supported exact metadata.
- Host owns canonical root, displayed endpoints, line/side mapping and a
  comparison-instance token changed even on A→B→A in the same buffer.
- Review explicitly preserves the approved token in snapshots/bindings and
  invokes the agreed host validator before dispatch and anchor conversion.
  Opaque registry contexts retain their original identity separately.
- Define token lifetime, validation arguments and unsupported-anchor behavior
  before coding; arbitrary extra snapshot fields are insufficient.

No source-bridge implementation or speculative generation validation is part
of this change. Source parity, independent review and stable composition
acceptance remain required before host cutover.

### Inbox-open additive capability wiring

The parent reports independent approval of the alias and Inbox consumer, with
only capability wiring outstanding. The runtime owner supplied the documented
additive `inbox_open: 1` contract; runtime-addon independent review is separately
pending. The Lua mapping now uses only that exact key/version.

`check_inbox_contract.lua` runs the actual selected local wrapper and built
runtime with UI Core deliberately unavailable and browser preference `none`.
The native executable is an isolated fake that logs argv, cwd and inherited
environment and returns a nonzero status. Setup and cached refresh launch no
processes; capability negotiation makes only help/capabilities calls and creates
no native log or state. Explicit General dispatch uses the frozen root, and the
explicit command preserves its thread ID. All wrapper invocations retain the
pinned runtime environment despite an ambient replacement. Native errors surface
as errors without fallback/retry; invalid threads and extra arguments never reach
the fake native executable.

```sh
nvim --headless -u NONE -i NONE -l nvim/tests/check_inbox_contract.lua
```

The negotiation regression additionally covers absent/unknown keys, false,
string/object and wrong versions, malformed envelopes and mismatched runtime
paths, including responses that advertise Inbox but fail envelope validation.
Actual-runtime conditional-conflict tests also require the new capability.
These offline checks do not open a live browser, contact a provider, or certify
rendering, saved-discussion availability or delivery.

The Inbox integration, negotiation regressions, cached registration, actual-host
16-combination/actual-Diffview suite and real-runtime conditional-conflict checks
pass. Rust fmt/clippy/locked tests pass (43 tests; the opt-in native preset check
remains ignored). Local code review rechecked exact-version admission, malformed
envelopes, path pinning, core independence, cached refresh and error propagation.
The wiring is ready for independent consumer follow-up, not host cutover.

### Approved comparison bridge — consumer implementation

The parent subsequently approved the exact host-owned comparison-source
contract and assigned the Review consumer. Inbox wiring is independently
approved. Explicit composition supplies the existing `source` hooks; production
Review code imports no host module and changes no registry API.

`comparison.lua` validates the version-1 plain metadata, native source identities,
generation/selection, endpoint tags, root/revision consistency and original lease.
`nil, nil` is the only adapter fallback. Claimed errors, thrown hooks, malformed
results, unknown versions, missing validators and conflicting metadata reject.
Certified host metadata returns directly: it cannot be overwritten by Diffview
or ordinary-file inference. Unsupported browser encodings remain explicit errors;
commit-to-index metadata is not silently translated into a moving HEAD review.

`source.snapshot(frozen, range)` preserves the frozen-snapshot overload and uses
its separate range argument for direct capture. The host receives normalized
inclusive `snapshot(range?)`; cached capture receives the original issued context
unchanged. The complete plain `comparison`, including selection and generation,
participates in source binding. The original validator function is retained
outside serialized metadata and Store State. Its result must be exactly `true`.

ReviewNote captures Ex ranges before asynchronous admission. Anchoring checks the
same admitted range and invokes the host's saved-map hook; it never falls through
to rendered buffer text for a claimed comparison. Original excerpt, old/new side,
source-line range and exact revision survive conversion. Headers/mixed selections
stay unsupported. History anchors remain explicitly unsupported pending their
separate encoding agreement, even when an exact browser comparison is available.

Registry dispatch and frozen conversion validate the lease. Browser selection,
recipient, capture and submission continuations recheck source authority.
Composer admission rechecks after capability completion and native UI operations
that can fire autocmds. These checks retain the existing reader interaction
guards. Once the immutable anchor is admitted, subsequent save/send does not
depend on the original editor window or lease remaining alive.

New checks:

```sh
TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_comparison_consumer.lua

TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
TESSERA_TEST_HOST_NVIM="$HOST_NVIM_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_host_comparison.lua
```

The adversarial suite covers terminal failures without Diffview fallback, complete
binding/closure preservation, malformed snapshots and anchors, frozen Ex ranges,
A→B→A leases, delayed note/browser completion, autocmd revocation during composer
creation, ordinary-file fallback and saving an admitted draft after revocation.
The actual-host test composes the producer's public `adapter()` with Review and
real core: old/new ranges/text, cached opaque contexts under recapture/process
traps, unsupported headers/mixed selections/history anchors, working/staged
metadata, restored generations and real composer admission pass.

Local code review checked callback boundaries, metadata conflicts, original
context/closure retention, fallback paths, native-window replacement and the
admission-versus-draft-lifetime boundary. It added native source/tick checks and
frozen-snapshot revalidation; it also prevented implicit HEAD browser encodings.
Both new suites, standalone, five-finding/alias, registration, stale-dialog,
missing-core and real-host/actual-Diffview suites pass. Rust fmt/clippy/locked
tests pass (43 tests, one opt-in preset test ignored).
Reader lifecycle, real-runtime conditional-conflict checks, all 54 Python tests
and `git diff --check` also pass.

This is producer/consumer contract composition, not complete rendered mobile/
inline cutover acceptance. Independent consumer review, host renderer parity and
stable coordinated acceptance remain gates. No history-anchor parity, live native
delivery or host cutover is claimed.

### Approved immutable patch transport and root-history extension

The parent subsequently approved the history source-line encoding, additive
version-1 patch transport, and root-only comparison version 2. These supersede the
history/staged-browser limitations recorded above; independent implementation
review and coordinated renderer acceptance remain required.

Transport descriptors are exact plain data:

```lua
transport = {
  version = 1, kind = 'patch', format = 'git-unified', encoding = 'utf-8',
  scope = 'comparison', bytes = N, sha256 = '<64 lowercase hex digits>',
}
```

The explicitly supplied adapter must advertise `patch_version = 1` and implement
`patch(snapshot)`. The snapshot has no top-level `revisions`. Missing or malformed
descriptors, incompatible hooks and conflicting encodings fail closed.
The complete descriptor participates in source binding; original validators
remain unmodified closures outside Store State and serialized metadata.

The patch hook returns the original complete bytes, including an empty string,
or an error. A transport-bearing snapshot is always claimed, so `nil, nil` cannot
fall back. Review independently checks exact length, SHA-256, valid UTF-8, no NUL,
and the inclusive 16 MiB limit. CRLF and trailing-newline presence are preserved.
Binary sections and combined merge patches fail closed. Clipped preview text is
never reconstructed into a submission; the producer retains the original patch.

Browser dispatch handles transport before revision defaults or Git capture:
`pln review --patch-file - --title TITLE`, frozen worktree cwd, exact stdin.
It queries neither the current HEAD nor the index to recreate that comparison.
Empty bytes produce a local No changes message before recipient selection or
browser invocation. Lease checks bracket byte access and async admission and
precede submission. After submission, source revocation does not interrupt the
native review or discard its result. Running-review identity includes worktree,
endpoints and transport, not cursor/selection/display-generation alone.
Explicit scope-changing commands on a transport source fail closed rather than
submit its captured patch under a different requested scope; select the intended
source comparison first. Existing ordinary-source aliases remain unchanged.

Version-1 history anchors require two exact commit endpoints and map rendered
rows to source-file lines, original text and the selected old/new path. Deletions,
additions and contiguous context are supported when certified by the producer.
Headers, mixed/noncontiguous/cross-entry selections and combined merge views are
not anchors. A merge requires an explicitly selected parent.

Comparison version 2 is exclusively root history: `owner = 'host'`,
`kind = 'history'`, `root_commit = true`, absent `left`, and an exact commit
`right`, with all existing identity/generation/selection/lease requirements.
The host certifies zero parents from the raw commit without replacement objects;
Review does not infer root status from shallow history. Anchors are new-side
only. Rust receives only `{ kind = 'history', label = frozen_label,
right = { source = 'commit', commit = exact_oid } }`, with no left/version/root
fields. Root browser review requires transport; an explicit browser error can
leave notes available when transport is unavailable. No empty-tree-as-commit,
`OID^`, HEAD or working-tree substitute is introduced.

New verification:

```sh
TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_patch_transport.lua

TESSERA_TEST_UI_CORE="$CORE_CHECKOUT" \
TESSERA_TEST_HOST_NVIM="$HOST_NVIM_CHECKOUT" \
nvim --headless -u NONE -i NONE -l nvim/tests/check_host_transport.lua
```

The first suite uses the actual selected wrapper/runtime and an offline fake
native executable. It verifies exact CRLF stdin, exact 16 MiB boundary delivery,
frozen-root dispatch after isolated HEAD/index changes, no plugin Git recapture,
empty/oversize/malformed/digest/UTF-8/binary rejection, stale continuations,
selection-independent running identity and post-launch result preservation.
A real existing parentless commit is exposed read-only to a disposable repository;
its root anchor passes real Rust save/reload/reconciliation after lease revocation.
No commit is created in the source repository.

Actual-host composition reuses the host's isolated transport fixture through the
real Review consumer: clipped previews retain full bytes, renamed paths preserve
anchors, explicit merge parents are validated, shallow false roots are rejected,
replacement objects cannot manufacture root proof, and version-2 root patch and
anchor conversion work. `check_host_comparison.lua` additionally covers direct
real-producer root/normal/shallow proof and exact old/new mappings.

Installed Plannotator 0.29.26 help documents `--patch-file -`; the wrapper preserves
stdin. These tests certify the selected wrapper/runtime-to-native-executable byte
boundary, **not the actual native parser or rendered browser**. No safe parser-only
fixture was selected in this task. Native parser/rendering remains unverified,
and binary sections remain disabled pending that separate fixture.

Local code review checked transport/schema admission, byte normalization risks,
empty handling, source-versus-payload identity, async submission boundaries and
root-to-Rust projection. It tightened endpoint/title validation and root labels,
blocked missing-transport root fallback, and rejected explicit scope overrides
that would relabel a captured patch. The new transport and actual-host suites,
comparison consumer, standalone, five-finding/alias and actual-host/Diffview
16-combination suites pass. Inbox, registration and stale-dialog checks pass.
Rust fmt/clippy/locked tests pass (43 tests, one opt-in native preset test ignored);
all 54 Python checks pass. Independent review and coordinated stable acceptance
remain outstanding. Presentation-package migration is still separately gated on
its approved shared API; this work adds no renderer.

Existing host suites remain untouched: `check_review_agent.lua`,
`check_review_notes.lua`, `check_last_turn.lua`, `check_review_ui.lua` and
opt-in native browser checks. Their full source scenarios informed the
standalone checks; their host-specific UI assertions are not claimed to pass
against this package before cutover. No live delivery, rendered browser,
phone access or provider authentication was tested.

Separate code review is required before an implementation milestone is
complete. Extraction review findings addressed locally: native review must not
have a short process timeout; owned chrome/content windows must both close;
stale draft menus must not reopen a composer; exact patch lines must not be
header-shifted; receipt retries must not look up a newly replaced batch.
Independent review then found five material gaps: Diffview browser source
identity, same-tab recipient-picker invalidation, newer Last Turn diagnostics,
conditional send gating, and conditional discard gating. These are addressed
by the fixes and regression suites above; independent re-review and combined
host validation remain pending.

Checks run during extraction: the standalone Lua suite and `git diff --check`
passed. Existing isolated Python suites also passed: editor notes (10), Last
Turn (16), turn adapters (4), and review feedback (10), using the available
built runtime. The three five-fix/runtime suites and the separate registry
consumer suite pass.
The initial Cargo failure was a PATH issue: Cargo 1.100.1 is available through
`$HOME/.cargo/bin/cargo`. The Rust owner runs the required fmt/clippy/locked-test
checks; their results and additional runtime regressions are recorded in
[the protocol verification](runtime-plugin-protocol.md#review-findings-and-verification).
Lua/Python checks do not replace those Rust checks.
