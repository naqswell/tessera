# Changes commit browsing — 2026-12-09

## Behavior

Changes now includes a Mode picker for Working, Staged, Branch and Commits. The existing desktop comparison header and phone toolbar open it; More exposes Changes mode and Commits when the toolbar is too narrow. Existing large menu targets are reused. File history remains a separate file-scoped action.

Commits lists the current HEAD ancestry in pages of 50. Additional pages retain the initial tip. Selecting a commit opens the existing comparison UI with its first parent and exact commit hash; an initial commit uses the repository-specific empty-tree hash. Merge commits intentionally use the first parent. Review inherits those same endpoints, without checking out a revision or including dirty working files. Plannotator UI and the feedback adapter are unchanged.

## Separate code review

Reviewed repository context, argument handling, asynchronous callbacks, cancellation, pagination, first/root/merge commits, browser comparison context, empty views and phone button space.

- Git is invoked with argument arrays. History lookup has a bounded page and timeout, disables signature display, and does not invoke a shell or write Git state.
- Commit and parent hashes come from Git. Empty-tree lookup computes an id without writing an object, supporting the repository's object format.
- Menu callbacks retain their repository and immutable comparison endpoints. Async results are ignored if their originating window is no longer current.
- Loading comparisons reject mode changes while real file layouts are not ready. Empty comparisons still allow Mode; the review caught and fixed an overly broad loading guard that would have blocked them.
- Phone Mode takes priority over the previous Branch shortcut when space is limited. Branch remains in Mode and More, while Review and Inbox retain priority and three-row targets.
- The new test initially tried switching while Diffview was still opening its first file. It now waits for both file panes; a watchdog terminates only its own disposable child on failure.

## Validation

Real Git fixtures and an embedded Neovim UI cover paged history, selected/root/merge/empty commit comparisons, exact Review context, visible phone Mode, narrow-screen fallback, and unchanged HEAD/index/working files. The existing review controls, mobile, mouse, branch comparisons and layout-state checks were also run. Rendered Plannotator and provider delivery are unchanged and were not retested for this editor-only change.
