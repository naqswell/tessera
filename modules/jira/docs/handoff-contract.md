# Local handoff draft contract

Status: narrowed after independent architecture review. Delivery is unsupported.

## Optional independent module

`handoff/` is a standalone Rust crate providing `tessera-jira-handoff`.
It reads local snapshots and writes local drafts. It has no network, native
Inbox, Git, agent-discovery, assignment, launcher or delivery dependency.
`access/` remains unchanged. The Neovim plugin exposes Draft only for profiles
with an explicit `handoff = { command = {"tessera-jira-handoff"}, env = {} }`.

## Protocol

Run `tessera-jira-handoff request`; one JSON request on stdin, one response on
stdout. Protocol version is 1; source identity is required through
`TESSERA_JIRA_SOURCE_ID`. Help/version work without configuration.

`operation: "draft"` requires:

- `snapshot_path`: absolute path to an existing snapshot.
- `origin_project`: frozen canonical source project.
- `issue_key`: expected issue identity.
- `destination`: explicitly selected existing absolute directory, recorded as
  a proposed destination only.
- `instruction`: nonempty original human instruction, preserved exactly.

Success envelope: `schema_version`, `source_id`, `ok: true`, `data` with
`draft_path`, `draft_id`, `message`, `destination`, and
`status: "saved_local"`. Failure uses `ok:false` and
`error:{kind,message}` with nonzero exit.
`capabilities` reports draft support and `delivery:false`.
Unknown operations, including send/retry, are refused before any side effect.

## Validation and storage

Require snapshot schema 1, matching source/project/issue, complete coverage and
a valid authoritative `raw_response`. The decoded presentation context is not
the authority for numeric values. Preserve raw response and instruction bytes
without translating user/Jira text.

Draft content records version, local draft ID, creation time, origin project,
source, issue, canonical proposed destination, instruction, snapshot identity
(including a content digest), authoritative raw response and exact preview
message. It is self-contained if the original snapshot later disappears.

The message distinguishes the person's instruction from Jira reference data,
names the proposed destination without claiming verified execution, and
contains the complete captured reference. Do not silently truncate.

Publish unique private immutable documents under
`XDG_STATE_HOME/tessera/jira/handoff-drafts` (HOME fallback). Reject unsafe
state paths rather than modifying permissions on existing user directories.
Use exclusive atomic publication; a failed save never reports success.
No retry/idempotency key, receipt, task ID or recipient registry is created.
Bounds: 64 MiB input snapshot, 16 KiB instruction, 8 MiB assembled message,
bounded stdin/stdout deadlines. Oversize content returns an explicit error.

## Editor behavior

Draft is available only from a prepared context and only when the current
profile explicitly enables handoff. A disabled profile starts no handoff process.
The selected snapshot path, source and origin remain frozen.

The person supplies destination and instruction. Cancellation writes nothing.
The plugin invokes the draft command asynchronously with the frozen origin cwd,
isolated profile environment and source label. Superseded callbacks cannot
replace a newer view; the draft has no network effects even if already saved.

Display the exact returned preview and path with:
`Saved locally — not sent; compatible delivery adapter required.`
No Send/Retry control. Refreshing the reader does not alter an existing draft.

## Delivery blocker and evidence

The inspected upstream native window API accepts continuation substitution and
does not establish exact worktree execution. Source v0.29.25 and installed
binary v0.29.26 are not assumed interchangeable. A future supported
exact-session interface needs separate research/review.

This narrowed implementation was recommended by independent architecture review;
it preserves the existing strict recipient requirement rather than silently
authorizing continuation routing.

Subsequent clarification (ADR 0005): the user accepts exact-session delivery
with a pre-submission directory observation, without an execution-directory
lease. This permits evaluation of an optional OpenCode adapter, but does not
add delivery operations to the local-draft contract above.
