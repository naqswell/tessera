# Optional OpenCode V2 delivery provider

Status: architecture reviewed after the user's ADR 0005 clarification.

## Ownership

`opencode/` provides independently installed `tessera-jira-opencode`.
It consumes immutable local drafts, reuses the existing Review assignment via
the public `pln agent --json` interface, and submits to one explicitly configured
existing OpenCode HTTP endpoint. It does not start services, create sessions,
change assignments or access private native state.

Review still owns assignment. OpenCode owns message identity, queuing and
execution. The provider owns only foreground validation and durable submission
identity/evidence. There is no worker, task registry or delivery scheduler.

Important dependency: current `pln agent --json` requires native Inbox
availability before returning assignment. No Inbox browser interaction is
required, but its backend dependency must not be hidden.

## Configuration

Environment:

- `TESSERA_JIRA_SOURCE_ID`: required source identity.
- `TESSERA_JIRA_OPENCODE_URL`: explicit loopback HTTP(S) origin with port,
  without credentials, query, fragment or non-root path.
- `TESSERA_JIRA_OPENCODE_PASSWORD`: explicitly supplied existing server password;
  HTTP Basic username is `opencode`. Never persist this password.
- `TESSERA_JIRA_ASSIGNMENT_COMMAND`: optional assignment executable, default
  `pln`; resolve/freeze its absolute executable path when preparing.

No discovery/start fallback, proxy or redirect following. Current explicit
configuration must match a saved submission's endpoint before send/retry.
Credentials may rotate independently without changing submission identity.

## Version 1 process protocol

One JSON request on stdin to `tessera-jira-opencode request`; one source-bound
JSON envelope on stdout, using the same success/error shape as other modules.

- `capabilities`: advertises provider `opencode-v2`.
- `prepare`: `draft_path`, `origin_project`, `issue_key`.
- `send`, `retry`, `show`: `submission_path`, `origin_project`, `issue_key`.

Prepare reads and validates the self-contained draft and source identity,
canonical destination, authoritative raw response and snapshot digest. It
observes the existing assignment and exact OpenCode session/directory, then
publishes a unique immutable submission document before any POST. It does not
submit a message.

Success data includes `submission_path`, `status`, `message`, `destination`,
`target:{host,session}`, and `native_message_id`. Status is `prepared` or
`accepted`; show may also return `unconfirmed` or `rejected`.
Errors distinguish invalid input, blocked validation, known rejection,
unconfirmed dispatch and busy local submission lock.

## Frozen submission and acknowledgment

Freeze draft digest, exact message, origin/source/issue, canonical destination,
assigned target, normalized endpoint, provider contract revision, absolute
assignment executable, native `msg_…` ID, exact request path/body.
Persist privately under XDG state `tessera/jira/opencode-submissions`.

This document is receipt-like integration state, not another queue. Preserve a
small local acknowledgment/attempt record separately; never mutate the frozen
request. Serialize concurrent attempts for that submission.

Before each first send or explicit retry:

1. Read the current assignment with frozen executable and destination cwd;
   validate returned worktree, binding worktree and exact `current.to`.
2. GET `/api/session/{sessionID}` from the frozen endpoint; require returned
   session ID and canonical observed `location.directory` to match.
3. Persist unconfirmed attempt evidence before POST.
4. POST `/api/session/{sessionID}/prompt` with the saved body:
   `{id, text, delivery:"queue", resume:true}`.
5. Validate response `data.id`, `sessionID`, `type:"user"`, exact payload text,
   delivery mode and creation time before recording acceptance.

Directory observation is not an execution lease. Changed assignment, endpoint,
session or observed directory blocks; it never retargets the submission.
`resume:true` may start processing within the existing session, never create one.

After response loss, retain unconfirmed evidence and the same request/ID.
Repeated Send must not silently retry uncertainty; use explicit Retry.
Locally confirmed accepted submissions are never POSTed again.
Known pre-write errors may be rejected; malformed/conflicting responses and
ambiguous failures remain unconfirmed.
If an earlier attempt was unconfirmed, a later authentication or other
pre-write refusal does not resolve that uncertainty. Preserve the unconfirmed
submission and its same-request recovery path.

Native ID deduplication has no documented retention guarantee after deletion
or cancellation. Retry means same saved request, not permanent exactly-once
delivery. Never mint a replacement ID to recover an uncertain attempt.

## Optional editor controls

Enable only with profile `delivery = {command={...}, env={...}}`, independently
of Jira access. Draft preparation stays network-free.

From a saved local draft, **Prepare send** performs explicit read-only validation
and previews the frozen target, destination and exact message.
**Send** explicitly submits to that existing session; **Retry** appears only
for an unconfirmed saved submission. **Status** reads saved local evidence.
No automatic send after Prepare or automatic retry after refresh.

Closing the editor does not revoke a potentially accepted message. Stale UI
callbacks cannot retarget a saved submission. Source/profile/cwd and each
runner environment remain frozen; clear inherited Tessera routing variables.

## Tests and review

Default tests use Rust fake assignment commands and local fake HTTP endpoints
only. Cover changed bindings/cwd/endpoint, no session creation, exact request
reuse, response loss, conflicting returned original, concurrent clicks,
accepted-no-resend and native deletion/retention limits. Editor tests use
mocked callbacks and attached-grid composition.

Separate code review follows implementation. No live delivery is claimed by
fixture tests; actual endpoint/version/auth compatibility is opt-in.
