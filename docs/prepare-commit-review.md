# Prepare commit — interaction and code review

The host owns all Git writes. Review optionally calls `prepare_commit(root)`;
the project Git menu works without Review. No status refresh, cursor motion,
navigation, message edit or preview triggers a write to the user's index.

## Interaction findings

- The fifth Git menu item caused unnecessary paging at 35×24. When all
  descriptions fit in three rows per item, omit the extra top border.
- File names competed for the toolbar and selecting a file shifted the next
  target. Use row-only actions and keep the selection summary two rows tall.
  Compact padding keeps Refresh beside Preview on narrow Desktop.
- Show every staged path, including previously staged work. A separate
  Cancel/Commit dialog prevents a repeated tap on Preview from committing.
  Returning to Changes after a write refreshes its original scope.

## Code review findings

- Use literal path arguments after `--`, reject overlapping directory
  replacements and recheck selected file metadata and unsaved buffers before
  staging. Unstage uses a path-limited reset without a worktree checkout.
- Recheck canonical root, Git directory, branch, HEAD and porcelain records.
  Compare the preview digest against a private index copy before invoking
  Git. Serialize panel writes per worktree; invalidate stale panel callbacks
  on navigation. Keep the message on failure. Conflicts, special Git
  operations, detached HEAD and submodule changes block this workflow.
- This is not a transaction across external processes. External writes can
  race the last check, and normal hooks may modify the message or staged
  content. A timeout is not evidence that HEAD stayed unchanged. Check the
  repository before retrying. Binary diffs show Git's summary, not bytes.

## Evidence

`check_commit_panel.lua` uses real pointer events and disposable repositories
on Mobile 35/80/120 and Desktop 35/80, shrinking to 20×12 for confirmation.
It checks literal pathspec-like names, multi-selection, Unstage, external
file and index changes, Cancel, a rejecting hook, the final tree and message,
and preservation of unstaged edits. A separate 35-column exercise verified
Review → Prepare → Back and Changes → Prepare → Stage → Back. These are
terminal UI checks; a physical keyboard overlay was not exercised.
