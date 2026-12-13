# Tessera Review for Neovim

An optional, standalone plugin. Requires Neovim 0.11+; tested with 0.12.7.
Readers require explicitly selected Tessera UI Core API 1, independently of the
host. The native Tessera Review runtime and Plannotator are separate installations.

Select the approved core checkout through your existing plugin manager or add
its path to `runtimepath` explicitly before setup. Add this `nvim/` directory,
then:

```lua
require('tessera_review').setup({
  notes = true,
  last_turn = true,
})
```

Both capabilities default off. Browser preference remains independent:
`TESSERA_NVIM_REVIEW=none|plannotator`, otherwise
`$XDG_CONFIG_HOME/tessera/nvim-review` (default config home when unset).
`none` disables browser opening only.

### Example: mobile Changes with Tessera Neovim

Use a host revision with `comparison_source` and module registration.
Load UI Core API 1, Tessera Neovim Presentation API 1 and this plugin's
`nvim/` directory on `runtimepath` first. Install the [CLI and runtime](../docs/installation.md)
from a compatible checkout. In a new shell, verify `command -v pln` and
`command -v tessera-review`. Use this setup **instead of** the minimal
example above, after the host is ready:

```lua
require('tessera_review').setup({
  notes = true,
  presentation = { enabled = true },
  source = require('comparison_source').adapter(),
})
```

Open a Git worktree with a saved, unstaged edit to a tracked file.
Tap **Changes**, open the file, tap an added line, then **[+]**.
Enter a comment, tap **Code** to check the original excerpt, then **Back**
and **Save draft**. Open **Review → Drafts** and tap the path or first line
of the comment to edit, include, exclude or remove it. Removal asks for
confirmation. This exercise needs no assigned agent.
If the file list is empty, check `git diff --stat` and whether the edit
is already staged. If Review is absent, check the plugin setup and
dependencies before troubleshooting the browser provider.

### Controls

On a mobile host with `inline_actions = 1`, tap a saved code line and then
`[+]` or **Comment** (**Note** on narrow screens). The first explicit gesture
can resolve the worktree and negotiate notes support. For host-rendered diffs,
pass the host's comparison adapter as `source` in the composition setup.
With unsaved edits, **Back**, **×** and normal-mode `q` offer **Keep writing**,
**Save draft** or **Discard edits**. Discarding edits leaves a previously
saved draft intact. **Later** (under **Actions** on narrow screens) returns
to the source without saving. Use **Review → Resume note** or the **Resume
note** suggestion in Task to return to the open composer. Each worktree
can keep one unfinished note and its own Drafts view. A draft with unsaved
edits in this editor cannot be removed or sent from the list until you
save or discard those edits.
Unsaved text lives only in the open editor; save before quitting or reloading.
If you type during a save, save again to update the same draft.

**Save draft** keeps the note local. **Send…** opens a one-note review;
assign a recipient if needed and confirm the exact recipient before delivery.
Tap `◆ 1` after a line to read its draft, edit it, reply or confirm deletion.
Replies are separate drafts quoting the original text at the same anchor.
Multiple drafts on a line open a chooser first. The header count (for example
**Drafts (2)** or **◆ 2** on a phone) opens the worktree list. Open **Drafts**
to load previously saved notes or refresh changes from another session.
Unsaved buffers and unsupported diff headers do not expose `[+]`.

With Plannotator enabled, **Review in browser** opens the original comparison
or asks for a scope from an ordinary file. **Browser result** shows the last
completed output for this worktree in this editor session. Use **Back** to
return. The direct **Plannotator** action stays in the comparison menu.
Browser and editor drafts are separate.

**Review** opens the worktree overview beside Changes on the project screen.
Tap either line of a row. **Choose agent** or **Change agent** opens the
recipient picker; changing the assignment does not send a message.
**Inspect only · clear agent** removes the current assignment for this worktree.
While delivery is pending, inspect **Drafts** first.

Changes, Drafts and Check fixes precede the Plannotator actions.
**Browser result** appears after a review completes in this editor session.
With the modular launcher, **Notifications** records the completion status.
Tap it to open Review, then select **Browser result** for the latest output.
The optional `on_event(root, status, state)` callback receives a status
label and `done` or `error`, not the feedback text or a delivery receipt.
Use **Refresh** if a menu was open when the result arrived. **Inbox** opens
native discussions when supported. **Iterations** groups Last Turn and
Turn history, and **Git** contains Commit check when the host provides it. Last Turn
describes changes observed during an iteration, not proven authorship.
Review & send opens Drafts for selection and explicit recipient confirmation.
Pending deliveries are separate from confirmed comments. Refresh reads
current status; returning from a child reuses its local results.

In the standalone reader header, `←` returns to content from the far left;
`≡` opens actions and `×` closes the reader.

In **Task workspace**, Review reports local drafts, remarks explicitly
marked still open and, when checks are available, comments needing
verification. Suggested actions open **Check fixes** or **Drafts** directly.
Open Review for the full worktree summary and pending deliveries.

With multiple sent comments, **Check fixes → Remaining** lists unchecked,
open and changed items. Select one to compare Before and Now, then use
**Code** for the saved file. **All comments** also includes fixed items.

**Review → Turn history** shows retained turns, newest first. **Last 2**
compares the last two completed end snapshots. **Pick pair** selects any
newer and earlier completed turns. Tap a file and use the file arrows to
read all intervening edits, including manual changes. For anchored comments,
open a single saved turn rather than the read-only comparison.

In the modular phone layout, tap rows in **Review** directly. **Changes**,
**Drafts**, recipient selection, **Check fixes** and **Commit check** come
before iteration and browser tools. Inside Changes, use the bottom **Comment**
and **□ Seen** buttons. **More → Next unviewed file** skips viewed files
and wraps. The check appears after the filename so paths stay aligned.

On the classic toolbar, tap **Mark viewed** (`□ Seen`) to toggle it.
**Next unseen** skips viewed files and wraps.
In lists of four or more files, or once progress exists, the **N unseen ›**
shortcut resumes at the first unviewed file across the whole comparison
when toolbar space permits. The host's **▾** filename opens an edit map
for files with multiple edits. Jumping never marks a file viewed.
Marks persist as empty digest-named files under
`stdpath('state')/tessera-review/viewed/`. Each digest covers the worktree,
comparison kind, commit endpoints and exact file patch. Changing the patch
requires another review; returning to identical bytes restores the mark.
Progress is independent of sending comments and deciding fixes.

**Files → Attention** lists files with drafts (`◆`) and comments marked
Still open (`!`); folders show totals. **Review → Resend N open…** previews
only those open comments, including the original code. Confirm the recipient
and worktree to send. Accepted reminders return the same comments to Check
fixes. For an unconfirmed delivery, retry its existing receipt in Drafts.

**Drafts → Check fixes** shows confirmed sent comments, newest first, when
the runtime advertises `note_checks` v1. With a pending selection on a narrow
screen, find it in **Actions**. **Code** opens a read-only view of the saved
worktree file, not unsaved editor text. A unique unchanged excerpt can move;
if the text differs, the original line is only a starting point. Repeated
matches never select a guessed line. **Fixed**, **Still open** and **Reopen**
are local decisions. **Next** advances through comments, **Actions → All
comments** jumps to one, and **Refresh** compares the files again. A new file
version requires another check. Back restores the comment and then Drafts.

Commands: `Review`, `BrowserReview`, `BrowserReviewResult`, `ReviewUnpushed`,
`ReviewAgent`, `ReviewInbox`, `ReviewHub` (notes or Last Turn enabled),
`ReviewNote`, `ReviewNotes`, `ReviewSend`,
`LastTurn`, `LastTurnHistory`.

Nothing installs, starts, authenticates, or changes configuration during setup.
Commands already owned by your configuration are preserved.
Missing/incompatible core disables reader-dependent contributions and commands
before work starts. Browser review also depends on its result/empty-state
readers, so it is gated too. Explicit agent assignment, Inbox and capability
diagnostics remain independent. There is no bundled or host-private fallback.

Readers have separate fixed action chrome. Press `g?` for all actions, or Tab
to focus standalone chrome and Enter to choose an action. Native scrolling
remains in the content window. Composer text is a normal editable buffer;
Save draft never sends. Send note saves first, then opens explicit confirmation.

The wrapper/runtime pair is resolved to canonical paths once during setup.
Known non-launching help must advertise protocol 1 before capability negotiation.
Malformed/mismatched pairs and missing individual protocols fail closed.
Send and discard require the respective conditional protocols: conflicts refresh
the sheet and require new confirmation. Explicit IDs freeze membership, not
concurrent draft-text edits. Receipt retry names the exact saved receipt.

Diffview captures its displayed worktree and comparison, independently of cwd.
Unsupported scratch surfaces never default to working changes. Recipient pickers
show the worktree and reject stale source changes. Last Turn preserves its saved
status/patch while showing current assignment and ignored-event warnings.

Run isolated checks from the repository root:

```sh
export TESSERA_TEST_UI_CORE="$CORE_CHECKOUT"
nvim --headless -u NONE -i NONE -l nvim/tests/check_standalone.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_review_regressions.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_registration.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_state.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_lifecycle.lua
nvim --headless -u NONE -i NONE -l nvim/tests/check_reader_dependency.lua
# Requires the locally built target/debug/tessera-review:
nvim --headless -u NONE -i NONE -l nvim/tests/check_runtime_contract.lua
```

The regression suite reproduces the five independent-review findings using real isolated
Git roots and fixture responses at the native wrapper boundary. No source-root
override masks discovery. Rust lock/protocol behavior is tested by its owner;
the Lua tests do not simulate the runtime's locking or persistence.
The runtime-contract check composes the real local wrapper and binary in
isolated XDG/Git state, verifies pinned negotiation and actual conditional
conflicts, and asserts that no native/provider process was invoked.

An optional public host registry is discovered immediately or on
`TesseraHostReady`. Rendering consumes cached state only; use
`:ReviewCapabilities` explicitly to warm the current source and runtime.
Issued source contexts stay opaque and are validated before frozen-input
dispatch. Existing standalone readers transfer chrome transactionally at safe
focus boundaries, or retain standalone chrome on failure. The registration
suite checks these consumer guarantees with a contract fixture. The opt-in
`check_real_host.lua` also composes the actual host registry/context/chrome and
local runtime pair. Set `TESSERA_TEST_HOST_NVIM` to the host configuration
checkout and optionally `TESSERA_TEST_DIFFVIEW` to the upstream plugin checkout.
The bounded reader interaction/attachment Store slice is implemented and awaits
independent review. Attached-UI acceptance remains a gate before host cutover.
Rust draft/delivery state and native text/source/patch resources stay outside
the per-reader Store; UI disposal never cancels submitted sends.

See [design, installation and migration limits](../docs/review-plugin.md)
and `:help tessera-review`.
