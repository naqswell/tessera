# Last Turn

Last Turn shows the worktree changes observed during the most recent continuous
period of work by the assigned agent. It is an observed difference, not a claim
about line authorship: manual and other writers' changes during that interval
are included.

In Neovim, **Review** on an ordinary file opens the explicit Review scope list;
it never guesses a range or opens Plannotator by itself. Last Turn is listed
first, followed by Unpushed, Uncommitted and the native ranges. Its visible
title names Last Turn, and **Scope** switches to another range. Choosing Last
Turn when no turn exists opens an explanation instead of an empty patch.

## Turn history in the independent Neovim plugin

Open **Review → Turn history**. Numbers describe the currently retained list,
not permanent IDs. Tap a turn to read its saved patch. **Last 2** compares
the two most recent completed snapshots. For a different range, **Pick pair**
asks for the newer turn, then an earlier one. The result always reads from
older to newer. It includes all intervening edits, even those made while
the agent was idle. Newer live edits are not included.

Tap a path to see its changes. File arrows switch within the same comparison;
Back returns to the list. A comparison is read-only. To comment, open a
single saved turn, select a code line and tap **Comment**. Stale or missing
objects do not trigger fallback to the working tree. A saved patch remains
independently readable if its snapshot objects are gone.

## What is captured

- A baseline snapshot when the assigned agent accepts a new user input.
- An end snapshot when the harness reports idle, interruption, failure, or the
  session ends.
- A self-contained patch and a file summary stored outside the repository.
- Snapshots use a throwaway Git index and a separate object directory; the
  real index, HEAD, branch, refs and worktree are not changed. Raw worktree
  bytes are hashed with Git filters disabled, so clean filters and LFS do not
  replace the reviewed content. Tracked ignored files are included; untracked
  ignored files are not.
- A patch is capped at 64 MiB; an oversized or unreadable snapshot is marked
  Incomplete rather than claiming a complete result.
- A submodule whose checkout or contents differ from the parent index is
  unsupported by capture and makes the result Incomplete. It is not silently
  represented as an empty completed change.
- Codex `Interrupt` and `SessionEnd` hooks have a three-second limit. A capture
  killed by that limit may leave an explicit Incomplete result without a patch;
  the normal prompt/Stop paths use longer limits.

If the harness is busy across several inputs or steering messages, the first
baseline is preserved for the same continuous iteration. A later input does not
reset it. A following iteration is a separate record.

Repeated idle/Stop events do not recapture an already stopping iteration or
extend its grace period. When both the saved execution and incoming event have
turn IDs, a terminal event for an older execution cannot close the active one.
Without turn IDs, the boundary remains session-scoped. A patch referenced by a
saved note is immutable, including during assignment changes and error events.
An iteration retains the execution IDs observed across steering so that a
delayed event for an earlier execution is still recognized after completion.

Retention defaults to the latest ten iterations. Set
`TESSERA_LAST_TURN_LIMIT` to a value from 1 to 1000. Iterations explicitly
marked as referenced are kept beyond the limit. Patches are ordinary files in
XDG state, so a later Git garbage collection cannot make a referenced version
unreadable.

Execution-ID deduplication is limited to retained iteration records. Pruning an
iteration also removes its execution-ID history; there is no separate permanent
event ledger.

## States

| State | Meaning |
| --- | --- |
| Running | The assigned agent is working; the view can refresh automatically. |
| Completed | An idle boundary was observed and the result is frozen. |
| Stopping | Stop was observed; a short grace period checks for continuation. |
| Interrupted | The turn was interrupted; available changes are retained. |
| Failed | The harness reported an execution error; available changes are retained. |
| Incomplete | A boundary or snapshot was missing or unreliable. The view does not claim an exact full-iteration diff. |

The normal observed boundaries are scoped in the state: `prompt-stop` for
Codex and `execution-idle` for OpenCode. They were checked live on the tested
versions. Automated steering fixtures preserve the first baseline and can
complete after the final matching idle event; that does not certify every live
steering or continuation path. Missing or unreliable boundaries become
Incomplete; observed interruption and failure retain their explicit states.
A completed state is not a promise of exactly-once processing or recovery
across restart.

## Neovim controls

- **Changes → Last Turn** opens the current or latest iteration.
- While it runs, the patch view refreshes and retains the cursor/view position.
- On completion the same view freezes.
- **Files** jumps to a changed file's patch section; **Note** opens the normal
  editor-note form anchored to the saved patch lines; **History** lists
  retained iterations.
- A newer iteration produces **New changes**; it does not replace the open
  review automatically. Choose it explicitly.
- On the phone, the same patch uses the full-width Changes area and large
  More/toolbar controls.

The desktop view is a patch buffer in Changes. It is intentionally not a
per-file Diffview layout: the saved patch is the durable artifact and remains
readable independently of Git objects.

## Harness connection

Connection is opt-in. Do not install these globally without an explicit choice.

### Codex

Merge `adapters/codex/hooks.json` into the selected Codex hooks source. It
registers `UserPromptSubmit`, `Stop`, `Interrupt` and `SessionEnd` calls to
`tessera-review turn hook codex`. Review/trust the hooks in `/hooks`, or use
`--dangerously-bypass-hook-trust` only for vetted automation. The hook uses
`session_id` and `cwd`; it captures only when that session exactly matches the
worktree's Tessera assignment.

### OpenCode

Copy or link `adapters/opencode/tessera-last-turn.js` into the selected
OpenCode plugin directory (a local plugin directory is auto-discovered; a
single configured file is not). It supports both the v1 `server()` event hook
and the v2 `setup()` / `ctx.session.hook("prompt")` / `ctx.event.subscribe()`
surface. The adapter sends:

- prompt admission through `session.hook("prompt")` and
  `session.inbox.enqueued`;
- `session.execution.succeeded`, `session.idle` or an idle status as idle;
- `session.execution.failed` as failed;
- `session.execution.interrupted` as interrupted.

OpenCode places the session id in `event.data.sessionID` for execution events.
The adapter merges `data` and `properties` before sending the payload.

OpenCode 2 TUI contexts do not expose the server's `session.hook("prompt")` and
event-stream API. In that context the adapter observes the TUI session status:
a root session transitioning to `running` requests the baseline, and leaving
`running` requests idle. Child/subagent sessions are ignored, and a turn already
running when the plugin loads is seeded without inventing a baseline. The
normal boundary remains `execution-idle`; the TUI status transition is not
claimed as an awaited prompt barrier.

The OpenCode adapter writes a diagnostic line only when
`TESSERA_OPENCODE_DEBUG=/path` is set. The line includes the event, session,
spawn status/signal and bounded stderr. Ordinary use remains quiet.

## Assignment and diagnostics

An exact session can be assigned without the native connected-session list:

```sh
pln agent --bind HOST SESSION
```

The host and session are validated syntactically, the command checks that the
current directory is a Git worktree, and it writes the same explicit worktree
binding used by the interactive picker. It deliberately does not claim that
the session is connected: Last Turn only needs the exact session identity.
Feedback delivery still depends on that host being a supported native Inbox
recipient. `pln agent --clear` removes the assignment.

When a hook arrives with no assignment or from a different session, the runtime
records one small diagnostic per worktree:

```text
last-turn/<hash>.diagnostic.json
{ "event": "prompt", "session": "ses_...", "assigned": null,
  "reason": "not-assigned", "at": ... }
```

`pln turn current --json` includes `assigned` and `last_ignored`; the human
form prints the ignored event and reason. Neovim Last Turn uses the same fields
to explain that no agent is assigned, or that the assigned session differs from
the latest event. A successful matching capture clears the diagnostic.

If a hook cannot acquire capture admission, the diagnostic reason is
`capture-incomplete`. Unlike an assignment mismatch, this records a missing
lifecycle boundary. Failure evidence retains the harness, session, execution ID
when supplied, and event time. Publication verifies ownership; reads mark only
an affected matching iteration Incomplete. Foreign or stale terminal failures
cannot replace relevant missed-boundary evidence. Legacy diagnostics without
execution IDs remain session-scoped and require a matching saved assignment.
A later idle event or reassignment does not erase applicable failure evidence;
a new baseline started after the failure clears it. Ordinary native feedback
delivery does not hold the capture lock, so its callbacks can still report
prompt/idle boundaries.

One assignment remains in force per worktree. Other sessions are ignored and
diagnosed; they never create, replace or capture an iteration automatically.
Switch sessions explicitly with `pln agent` or `pln agent --bind`.

## CLI

```sh
pln turn current --json
pln turn list --json
pln turn patch ITERATION_ID
pln turn reference ITERATION_ID
pln turn unreference ITERATION_ID
tessera-review turn hook codex      # stdin JSON, used by hooks
tessera-review turn hook opencode   # stdin JSON, used by the plugin
```

`pln turn reference` keeps an iteration beyond the retention limit. Saving a
Last Turn note marks its iteration referenced automatically, so retention does
not remove the context the comment quotes. The note stores the patch path and
exact patch lines; if the patch is later unavailable it is shown as Code
unavailable instead of being re-anchored.

## Evidence and limits

The 2026-12-09 live checks recorded separate Codex and OpenCode runs in isolated
temporary repositories: a bound session produced a completed capture whose patch
contained the agent-created file, while HEAD, branch and the real index stayed
unchanged. See [the capture review](reviews/2026-12-09-last-turn-capture.md).

Not yet certified:

- every Codex Stop-continuation sequence and long error path;
- all OpenCode busy/steering timing, permission/question pauses and restarts;
- rendered phone behavior beyond the headless terminal checks;
- exactly-once processing or immutable Git enforcement.
