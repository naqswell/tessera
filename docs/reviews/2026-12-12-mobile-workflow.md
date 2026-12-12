# Mobile workflow review

At 35×24, opened a fixture issue, prepared its local context, returned to
the project and captured a simulated turn. Opened Review → Changes, tapped
the changed line and its inline plus, typed a comment, inspected the batch
and confirmed the explicit recipient. A local Inbox double recorded one
POST. A second simulated turn changed the saved file. Check fixes → Code
showed the new line. Marking it Fixed and returning to Review showed 1/1;
reopening Jira restored the same prepared issue. Jira handoff was tested
separately with offline fixtures. No live agent, browser or phone was used.

## Findings and code review

- The prepared issue was below a long state path and repeated status. Keep
  the exact path after comments and coverage. This changes presentation only,
  retaining snapshot bytes, pagination, project/source identity and request
  cancellation. The retained issue is accessible through Back to project.
- An accepted send left a blank-looking `0 of 0` and a stale summary. Show
  acceptance on the reloaded sheet with the confirmed destination, and
  invalidate matching worktree summaries on mutations. Returning reads
  status only; no mutation or receipt is replayed. The existing generation,
  reader and request guards still gate presentation. A pending batch is not
  reported as a clean completion.
- Count comparable turns by eligible snapshots. Give sent comments a clear
  all-fixed state only for a nonempty set with no outstanding decisions.
  File-view progress and drafts are independent. Decisions remain local.
- No new subprocess, Git write, assignment, storage or background worker.
  External edits while already viewing a summary still require Refresh.
  Jira has no delivery adapter in the demo; Prepare only saves context.

## Wrapped inline actions

On the iPhone 17e simulator a 33-cell patch line in a 35-cell terminal
left `[` at the right edge and `+]` on a continuation. The original host
only hit-tested the first screen row. Padding the inline marks as a group
keeps the draft count and compose affordance together. The host maps the
continuation back to the same logical row, subtracts the text gutter and
ignores padding outside the affordance. Custom continuation indentation
or showbreak is not assumed to follow this simple geometry.

Review still looks up the exact endpoint, excerpt and draft IDs. Neither
the patch nor its stored anchor is padded. The input path still requires
matched press and release and an enabled entry from the registered namespace.
The simulator opened line 2 via the wrapped plus and the saved comment via
its count. `check_native_return.lua` also exercises the wrapped pair at
20 columns and checks the resulting side, path and line after resizing.
