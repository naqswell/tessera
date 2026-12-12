# Review entry points and short client paths

Status: design draft, 2026-12-09. Separate from Last Turn correctness and
delivery work.

## Current paths

### Comment on code (desktop)

1. Open the file and save it.
2. Select a line or range.
3. Press Note (`Space n c`, `:ReviewNote`, or the winbar control).
4. Write the comment.
5. Save draft.
6. Open Notes (`Space n n`, `:ReviewNotes`, winbar, or More).
7. Choose or exclude drafts.
8. Press Send N.
9. Confirm the recipient, count and changed-code warnings.

The first five steps are necessary; the Notes round trip is the main avoidable
friction for a person who already knows what to send.

### Review changes (desktop)

1. Open Changes.
2. Open Scope.
3. Choose Working / Staged / Branch / Commits.
4. Select a file.
5. Press Review.
6. On first use, choose an agent.
7. Use the browser review and Send Feedback.

The default case (review current working changes) should not require the Scope
and Commits detour.

### Phone

The same paths additionally compete with tabs, Files, Terminal and the fixed
navigation bars. Notes and Last Turn are available, but the primary action is
often in More rather than on the first toolbar row.

## Short target paths

### Quick comment

- Select code and press **Add note**; write and **Save draft**.
- A visible **Notes N** badge remains the draft inbox; `Notes 0` means the list is empty. **Add note** creates a new draft.
- **Send N** (or `ReviewSend` / `Space n S`, or More → **Send notes**) opens one
  confirmation showing the exact recipient, selected/total count and any
  `Code changed` / `Code unavailable` warnings.
- Saving never sends. Without an assigned agent the send confirmation offers
  **Choose an agent…** instead of Send. Pending delivery offers Retry/Discard.

### Fast review entry

- **Review** on an ordinary file opens the explicit **Review scope** list. It
  does not guess a range and does not open Plannotator by itself. `Last Turn`
  is first, followed by `Unpushed`, `Uncommitted` and the native ranges.
- **Last Turn** opens the captured agent turn inside Neovim. Its view names the
  turn and exposes **Scope**.
- **Unpushed** compares against `merge-base HEAD @{upstream}` (or `@{push}`):
  local commits plus staged, unstaged and untracked changes not on upstream.
  It opens in Plannotator. Without an upstream it opens a `cannot compare`
  sheet and offers `Uncommitted` or Close; it never substitutes another range.
- **Uncommitted** opens all pending changes in Plannotator. Explicit `Working`,
  `Staged`, `Branch` and `Commits` remain Neovim ranges inside Changes.
- Inside an explicit Changes range, **Review** opens Plannotator for that exact
  range. A comparison selected there is never overridden.
- Scope entries carry an explicit **· editor** or **· web** suffix, and the
  browser action is named **Review · web**, so the surface is visible before
  selection.
- If the chosen comparison has no changes, Review opens the **Review Welcome**
  sheet with a scope-specific reason instead of disappearing. The same
  explanation sheet appears for an unavailable `Last Turn` and any other empty
  or unusable range.

## Non-goals

- Do not auto-send on Save.
- Do not introduce a new task database, controller, delivery queue or browser
  UI.
- Do not modify Plannotator.
- Do not infer a recipient from focus or recency.
- Do not replace Changes; it remains the comparison picker.

## Accepted decisions (2026-12-09, three UX reviews)

- **Review from an ordinary file always opens the explicit Review scope list.** Nothing is guessed and Plannotator does not open until the user picks a range. `Last Turn` is listed first, then `Unpushed` and `Uncommitted`, then the native `Working`, `Staged`, `Branch` and `Commits` ranges. `Last Turn` and `Working`/`Staged`/`Branch`/`Commits` open in Neovim; `Unpushed` and `Uncommitted` open in Plannotator. Inside an explicit Changes range, Review opens Plannotator for that exact range. **Unpushed** is a peer of **Last Turn** in the Changes scope picker and is not duplicated in More or the desktop Git menu. `:ReviewUnpushed` remains a command shortcut. Every entry names its surface with `· editor` or `· web`.
- **An unusable scope explains itself.** If the user chooses Unpushed without an upstream, Last Turn without a captured turn, Staged with nothing staged, or another empty range, Review opens a sheet that states why nothing can be compared and offers one relevant next action plus Close. It does not show a misleading empty diff or silently swap ranges.
- **No Save & Send in the form.** The form has `Save draft` and `Cancel`; Save never sends. Cancelling with text asks before discarding it. Sending is a separate `Send N…` action with a confirmation showing recipient, selected/total count, exclusions and `Code changed` / `Code unavailable` warnings. Send is not the initially selected confirmation action; no send is offered without an assigned agent. Pending delivery shows Retry/Discard, not a new Send.
- **Phone toolbar packing.** At 24 columns the first row is `Review Notes N More`; at 32/40 columns it is `Files Review Notes N More`. Inbox moves to More, and Scope/Branch/Staged stay in More rather than consuming the default review path.

## Open product choices

1. Whether to add a one-tap per-draft Send later. Current decision keeps the
   batch confirmation.
2. Real-device tap-count and software-keyboard checks remain.

## Implementation slices

1. Notes: Send/Retry at the top, `ReviewSend`, large phone Send notes action. Done.
2. Review: direct Review from the file winbar/mobile toolbar, Last Turn first
   with an explicit Scope action, then Unpushed, then all uncommitted changes.
   Unusable scopes explain themselves. Done.
3. Last Turn: direct Note and the same guarded send path; patch-file/history
   actions stay secondary. Done.
4. Measure/tests: desktop and 24/32/40-column phone checks for tap count and
   target sizes. Done locally; real-device checks remain.

## First slice implemented (2026-12-09)

- `ReviewSend` / `Space n S` / More → **Send notes** sends the selected drafts
  after a recipient/count confirmation; Save still never sends.
- Notes puts **Send N** at the top, before the drafts.
- The ordinary-file winbar exposes **Review** directly when a provider is
  available and the window is wide; the phone toolbar/More already exposes it.
- An empty Review now opens a **Review Welcome** sheet explaining the saved-
  change/draft/send flow, with large `Choose comparison` and `Close` actions;
  it no longer hides Review or silently substitutes another comparison.
- Notes and `ReviewSend` both use the same recipient/count/changed-code
  confirmation; no Send appears without an assigned agent. The form uses
  `Save draft`/`Cancel`, with a discard confirmation when text exists.
- Review from an ordinary file now prefers the captured Last Turn, then Unpushed,
  then all uncommitted changes. Explicit comparisons in Changes keep their exact
  range. Last Turn and Review scopes expose direct actions, and unusable scopes
  open an explanation sheet instead of a misleading empty diff.
- Still to validate next: real-device tap-count and software-keyboard checks.