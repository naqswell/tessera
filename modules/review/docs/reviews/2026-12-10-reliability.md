# Reliability fixes and independent review — 2026-12-10

Status: accepted after independent re-review. No remaining material findings
were identified in the final scoped review.

## Scope

This pass repairs Last Turn event handling, saved-note retention, and installer
recovery. It also reconciles the ordinary review workflow with the current
explicit-assignment adapter. Stock Plannotator remains unchanged.

## Initial fixes

- Duplicate idle/Stop events do not replace a stopping iteration's patch or
  extend its grace deadline. Referenced artifacts remain immutable during
  failure and assignment-finalization paths.
- Terminal events carrying a different execution identity cannot close the
  active execution. Steering retains the continuous iteration's first baseline.
- Capture and assignment changes are coordinated rather than relying on an
  identity check made before waiting for the capture lock.
- CLI Last Turn note creation validates the actual iteration and saved patch,
  then references it before excerpt validation and draft persistence. A failed
  save may conservatively retain the patch.
- Changed or dirty submodules produce Incomplete instead of a misleading
  complete empty capture.
- Installer preflight accepts an owned dangling runtime link for repair,
  normalizes relative runtime selections, preserves complete managed-shell PATH
  blocks without writing through symlinks, and rejects damaged/duplicate blocks.
- Removal instructions account for owned links, shell configuration, externally
  selected runtimes, and retained local state.

## Independent review

The installer received a separate source review and independent execution of
all ten installer tests, with no material findings. The documentation now
explicitly distinguishes Review's managed-shell PATH support from the optional
Rex helper's continued refusal of symlink-managed shell files.

The first runtime review found additional cases requiring correction:

1. Capture could fail admission during ordinary feedback-delivery lock
   contention, losing an ID-less boundary without a useful diagnostic.
2. Steering replaced the only stored execution ID. A delayed Stop for an
   earlier execution could create a missing-baseline record and displace the
   real completed result under retention.
3. Cross-module inspection found that Neovim Last Turn notes used displayed
   buffer line numbers, including a title prefix, instead of saved patch line
   coordinates. This correction belongs to the editor module.

The next review closed delivery-lock contention and steering-ID deduplication:
capture no longer acquires the binding lock held by delivery, and completed
iterations retain all observed execution IDs. It also confirmed the editor's
corrected patch-coordinate mapping through the real runtime.

It found two additional diagnostic-identity cases: a timed-out stale terminal
event could invalidate a newer execution, and an unrelated session's timeout
could replace relevant missed-boundary evidence. These require failure
publication and consumption to enforce the same identity rules as admitted
events. Final correction and re-review results will be recorded before
acceptance.

Those identity corrections passed the next review. That review also accepted
the move to Rust-first runtime regressions: 17 isolated integration tests and
one internal identity test replace the new Python runtime scenarios while
preserving existing external coverage.

One combined interleaving remained: during a paused baseline capture, persisted
state still described the preceding execution. A pruned-ID timeout could
replace a recorded missed idle for the in-flight execution. The correction must
account for in-flight identity and test both orders of failure publication.

That interleaving is now corrected. A bounded admission identity is stored
before baseline capture. Diagnostic relevance uses the in-flight identity;
result publication atomically replaces admission, and abandoned admission
recovers as Incomplete. Regressions cover both event orders, killed baselines,
failed storage and abandoned steering. The final independent review closed this
finding and found no new material lock-order or identity issues.

## Final checks

- `cargo fmt --check`
- `cargo clippy --locked --all-targets -- -D warnings`
- `cargo test --locked`: **30 passed, 1 opt-in ignored**
- Python external/setup suite: **54 passed**
- Corrected Neovim Last Turn integration against the rebuilt runtime, including
  normal and diagnostic display-header anchors
- Isolated composed Review/Neovim installation, repeat runs, optional Rex, and
  partial-failure preservation
- Diff whitespace checks

New runtime regressions are Rust unit/integration tests. Added Python runtime
duplicates were removed; existing external coverage and installer/adapter
checks were preserved.

## Verification scope

Tests use disposable repositories and isolated native state. Snapshot capture
must preserve the real index, HEAD, refs, and worktree. Installer fixtures use
fake executables, and composed installation checks isolate HOME/XDG state.

Live provider/browser checks and real-phone rendering are not part of this
verification. Missing turn IDs remain session-scoped; snapshot-object garbage
collection and general restart recovery remain separate limitations.
Pruning removes historical deduplication identities. Capture recovery requires
readable/writable local state; atomic replacement is not a power-loss durability
or exactly-once lifecycle guarantee. No commits or production installation were
performed for this pass.
