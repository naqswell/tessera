# Turn history: implementation review

Scope: independent Review plugin, Rust end-snapshot comparisons and offline
Neovim input. No agent delivery or browser session was exercised.

## Findings and changes

- Comparing saved patch texts misses changes between turns. Compare the two
  retained end trees instead. The offline Rust fixture includes a file added
  between turns, a binary file and a later live edit. Only the first two
  appear in the result. HEAD, branch, refs, index, status and iteration
  records are compared before and after.
- A list can become stale during selection or Git I/O. Resolve tokens under
  the worktree lock, release it for Git and check both endpoints again.
  Unknown, expired, reversed and duplicate selections fail. Git gets validated
  object hashes, not user revisions. Missing objects never trigger a live
  diff fallback. The child has a timeout, bounded output and kill-on-drop.
- Two captures within one second produced identical rows. Display numbers
  distinguish them; numbers are local to the list and never authorize a
  comparison. Show the selected range and all intervening edits.
- On 20×12, metadata pushed the changed lines off screen. Start comparison
  text at the first hunk; retain metadata-only changes. Saved single turns
  keep their original buffer offsets. Comparison rows never issue anchors.
- Closing and immediately opening a patch reader during pointer dispatch
  could lose the next file. Update the same reader and restore per-file
  positions instead. Native tests cover forward/back, no additional runtime
  requests, manual pair selection and the last two completed turns.
- A wrapper accidentally selected as its own runtime was treated as a
  candidate before probing. Reject identical resolved paths. The host
  cutover test now passes with both load orders and the plugin absent.

## Verification boundaries

The legacy host tests assume built-in global modules removed by the host
cutover. They were run against an isolated pre-cutover host archive. The
current host was tested with the independent plugin in `check_review_cutover`
and `check_native_return`, including widths 35, 80 and 120 and resize to
20×12. This is terminal input evidence, not a physical phone test.
