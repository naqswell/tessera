# Optional agent handoff: architecture review draft

Status: reviewed and narrowed to local draft/preview only. The proposed delivery
steps below remain future requirements, not currently supported operations.
See `handoff-contract.md` and `domain-model.md`.

## Boundaries

The Jira access executable remains read-only and unaware of agents. The Neovim
reader remains independently usable when handoff is absent. Add handoff only as
an explicitly configured project/profile capability.

The first proposed adapter targets an existing native session, never launches
one, and uses the supported native person-message path if its contract is
established. Do not disguise a task instruction as a review receipt or an editor
note. Do not add a mandatory Inbox browser flow.

## Required workflow

1. Prepare a complete local context using the existing snapshot operation.
2. Explicitly select an existing worktree and recipient through a supported
   discovery/assignment interface.
3. Enter a concrete instruction/requested outcome.
4. Preview exact source, issue, snapshot, worktree, recipient and instruction.
5. Explicitly send the frozen message. Saving or selecting never sends.
6. Show accepted, rejected or unconfirmed evidence. Acceptance is not execution.

A foreground per-send receipt may preserve the native idempotency key and exact
request for an explicit retry. There is no delivery queue, automatic retry,
background worker, recipient fallback or agent lifecycle manager.

## Identity and uncertainty

- Snapshot source and project must match the frozen reader panel.
- Use authoritative `raw_response`, not potentially rounded Lua JSON values.
- Revalidate selected worktree/session identity before a first network attempt.
- A changed assignment must not silently retarget a prepared or saved message.
- Unknown outcome keeps the same request/recipient/key; do not mint another key
  on a repeated click.
- A native restart nonce is connection evidence, not recipient identity.
- Do not infer a worktree from a harness host label, terminal focus or last
  request. Different Jira sources may have the same issue key.
- Refuse unsupported profiles and oversized context explicitly; do not silently
  truncate required context.

## Open implementation questions

- Is there a current supported native CLI for person-to-agent messages, or only
  the existing loopback API? Inspect source/help without sending.
- Can the existing Review assignment interface be reused without source edits,
  a second recipient registry, or an implicit binding change?
- Which native discovery fields establish the exact current worktree, including
  sibling worktrees? Check common-repository and worktree identity separately.
- How can idempotent native acceptance be represented without parsing native
  archives or claiming agent acknowledgment?
- Should the optional adapter be a standalone Rust crate or an extension of an
  existing supported integration surface? Keep Jira access independent either way.

## Review and verification gates

1. Supported-interface research and independent architecture review before
   coding delivery.
2. Rust unit/integration tests for identity, durable receipts, concurrent clicks,
   response loss, idempotent retry and process/network bounds.
3. Lua editor tests and attached-grid composed checks with local fake endpoints.
4. Independent code review and fixes before declaring the slice complete.

Default checks do not start native Inbox, contact Jira, select a live agent or
send a real task. Live delivery requires a separately selected end-to-end test.
