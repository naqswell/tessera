# Handoff architecture and implementation review

## Architecture review before implementation

An independent reviewer approved only local draft/preview until a supported
strict delivery interface is established. Material findings:

- `pln agent --json` exposes existing assignment but does not certify exact
  execution cwd. Changing assignment also affects Review/Last Turn.
- `pln send` retries existing receipts; no public arbitrary-create operation was
  established. Do not fabricate internal receipt files or anchored editor notes.
- Native person-message routing may substitute continuation sessions. Discovery
  and post-send identity checks cannot prevent later substitution.
- A local snapshot pathname is not self-contained context for a remote recipient.
- Native idempotency alone does not supply durable client recovery, but no
  receipt is needed when no delivery attempt exists.

The narrowed contract therefore includes no recipient selection, assignment
change, native invocation, Send, Retry, submission key or receipt. A draft has
local document identity only.

## Source evidence and version limits

Read-only research inspected installed native help/version 0.29.26 and official
source v0.29.25 at commit `c16318b62137991d324a4e0e6f04c71ff068ed25`.
The two versions are not claimed equivalent.

Relevant upstream source paths:

- `packages/server/inbox-compose.ts`: session listing and person-message creation.
- `packages/server/inbox-compose-worktree.test.ts`: grouped repository and
  basename worktree hints.
- `packages/server/inbox-sessions.ts`: `composeTarget`, `standInOf` and pending
  message inheritance.
- `packages/shared/inbox/store.ts`: idempotency replay semantics.

The existing Tessera Review adapter was inspected, not modified. This finding
blocks the new Jira handoff profile and qualifies any earlier inference that
wrapper-side target equality proves end-to-end strict-session delivery.
The inspected upstream can substitute continuations; the installed version
needs separate verification. Do not repeat the stronger guarantee on the basis
of the existing wrapper alone.

## Implementation review

Independent editor review found no material defects in optional controls,
frozen identity, cancellation, stale callbacks or exact preview preservation.
Both isolated Lua suites passed.

The actual-binary composed check found a material runtime mismatch: handoff
expected collection timestamps at the context root, while access emits them
inside `coverage`. The runtime and synthetic test layout were corrected; a
frozen Neovim-shaped snapshot now guards this interface. Independent follow-up
review confirmed the fix and found no new material issues.

All 11 handoff Rust tests passed, including stalled pipe checks. Format, Clippy
and build checks passed. The composed access → editor → draft check passed with
attached-grid mouse input, separate origin/destination and exact large-number
preservation. Test/demo sandbox paths are canonicalized to respect the storage
policy without changing production permissions.

This closes the local-draft slice only. The separately selected OpenCode
provider requires its own implementation review and composed checks.
