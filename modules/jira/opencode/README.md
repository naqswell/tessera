# Tessera Jira OpenCode provider

Optional standalone Rust executable `tessera-jira-opencode`. It consumes a saved
handoff draft and submits only to its explicitly assigned existing OpenCode V2
session. Native OpenCode owns queuing and execution.

## Configuration and use

Build with `cargo build --locked`. Run `tessera-jira-opencode request`, writing
one JSON request to stdin and closing stdin. Help/version require no configuration.

Environment:

- `TESSERA_JIRA_SOURCE_ID`: required, 1–128 ASCII letters, digits, `.`, `_`, `-`,
  beginning with a letter or digit; must match the draft and submission.
- `TESSERA_JIRA_OPENCODE_URL`: required for Prepare and dispatch; explicit
  loopback HTTP(S) origin **with port**, no credentials/query/fragment/non-root
  path. IP loopback addresses and `localhost` are supported; `localhost` is pinned
  to IPv4 loopback. TLS retains normal certificate verification.
- `TESSERA_JIRA_OPENCODE_PASSWORD`: existing endpoint password, sent using HTTP
  Basic username `opencode`. Never serialized or included in diagnostics.
- `TESSERA_JIRA_ASSIGNMENT_COMMAND`: executable name or absolute executable path,
  default `pln`. Prepare resolves its absolute canonical path. Dispatch requires
  the current setting to resolve to the same path.
- `XDG_STATE_HOME`, otherwise `$HOME/.local/state`: absolute private state root.

No endpoint discovery/start, proxy, redirects, transport retries, session creation,
assignment changes or background workers occur.

**Dependency:** the public `pln agent --json` interface currently requires native
Inbox backend availability even for assignment reads. No Inbox browser action is
needed. The command is invoked with exactly `agent --json` in the destination
worktree, with stdin closed and the OpenCode password environment variable removed.
Its public result must contain:

```json
{
  "worktree": "/canonical/destination",
  "current": {
    "worktree": "/canonical/destination",
    "to": {"host": "opencode", "session": "ses_selected"}
  }
}
```

Other assignment fields are ignored. Both worktree fields must equal the canonical
destination root. The target object must contain exactly `host` and `session`.
No candidate/last-active recipient fallback exists.

## Version 1 protocol

```json
{"schema_version":1,"operation":"capabilities"}
```

```json
{"schema_version":1,"operation":"prepare","draft_path":"/private/draft.json","origin_project":"/canonical/origin","issue_key":"DEMO-1"}
```

```json
{"schema_version":1,"operation":"send","submission_path":"/private/state/tessera/jira/opencode-submissions/msg_ID.json","origin_project":"/canonical/origin","issue_key":"DEMO-1"}
```

`retry` and `show` use the same fields as `send`. Unknown fields/versions/operations
are errors. Success exits 0:

```json
{"schema_version":1,"source_id":"configured-source","ok":true,"data":{"submission_path":"...","status":"prepared","message":"exact saved message","destination":"...","target":{"host":"opencode","session":"ses_selected"},"native_message_id":"msg_..."}}
```

Capabilities data contains `provider:"opencode-v2"`, `delivery:true`, and
`operations:["capabilities","prepare","send","retry","show"]`.
Errors exit nonzero and use `error:{kind,message}` instead of `data`.
Kinds: `invalid_input`, `blocked`, `busy`, `rejected`, `unconfirmed`.
No raw subprocess output, HTTP bodies, credentials or URLs appear in errors.

- **Prepare** validates the private immutable draft, full snapshot hash, original
  snapshot bytes, authoritative raw response, source/origin/issue, complete
  coverage and collection timestamps. It verifies the exact handoff message
  rendering, preserving instruction and raw JSON bytes, including large numbers
  via `serde_json/arbitrary_precision`. It observes assignment and session
  `data.id`/`data.location.directory`, then saves locally. **It never POSTs.**
- **Send** rechecks endpoint, executable, assignment and observed directory;
  persists unconfirmed evidence, then POSTs the saved request.
- **Retry** is explicit and only allowed for unconfirmed evidence. It repeats
  validation and reuses the identical ID/path/body. Repeated Send cannot retry.
- **Show** reads local evidence. Show and already-accepted Send/Retry require
  matching source/origin/issue, but do not need credentials, network, assignment,
  or currently existing origin/destination directories.

The saved request is
`POST /api/session/{sessionID}/prompt` with
`{id:"msg_…",text:"exact message",delivery:"queue",resume:true}`.
Only a successful response whose `data` matches `id`, `sessionID`, `type:"user"`,
`payload.text`, `delivery:"queue"` and numeric `time.created` records `accepted`.
Acceptance means native acceptance, not that the agent read or completed work.
HTTP 401/403 with a JSON response on the first attempt records `rejected`.
An authentication/authorization rejection during Retry leaves prior uncertainty
`unconfirmed`: rejection of this attempt cannot disprove acceptance of an earlier
attempt. After restoring authentication, explicit Retry still uses the same saved
ID and exact body. Other unsuccessful, malformed, mismatched or lost responses
remain `unconfirmed`, including HTTP 409.

## Persisted public schema

State directory: `$XDG_STATE_HOME/tessera/jira/opencode-submissions`.

`msg_<32 hex characters>.json` is an immutable 0400 document:

```text
schema_version: 1
provider: "opencode-v2"
contract_revision: 1
source_id, origin_project, issue_key, destination
draft_sha256: SHA-256 of the entire original draft file
message: exact draft message
target: {host:"opencode", session}
endpoint: normalized configured origin
assignment_executable: canonical absolute executable
native_message_id: msg_<random UUID without hyphens>
request_path: /api/session/{session}/prompt
request_body: {id, text, delivery:"queue", resume:true}
```

`msg_ID.evidence.json` is separate private atomic outcome evidence:

```text
schema_version: 1
submission_sha256: SHA-256 of the immutable submission file
status: prepared | unconfirmed | accepted | rejected
attempts: nonnegative integer
```

The initial evidence is published before the submission. Missing, malformed or
conflicting evidence blocks; it never means “unsent”. A persistent private
`msg_ID.lock` file provides a nonblocking OS advisory lock across processes;
the file remains but the kernel releases the lock on exit. No stale-lock cleanup,
polling queue or automatic retry exists. Accepted documents are never reposted.
The library exports `Config`, `Submission`, `Target`, `execute`, `Error` and
`source_id` for isolated consumers and fixtures; no test mode is in the binary.

## Trust and bounds

Input drafts/submissions must be owned regular files with mode 0400 in a private
0700 parent. Evidence must be owned regular files without group/other access.
All ancestors must be real directories owned by the user or root and not writable
by group/others; root-owned sticky temporary directories are allowed. Symlinks,
FIFOs, unsafe ancestors and relative state roots are refused. Existing permissions
are never changed. The current user and root are trusted not to replace directory
components concurrently. Owner tampering or deleting evidence is not prevented;
immutability means this application never rewrites a submission.

Fully written synced submissions are published no-clobber, with directory sync.
Evidence replacements are atomic and synced. Regular filesystem calls have no
hard deadline on stalled filesystems. Interrupted publication may leave private
orphan files; it cannot send. Interrupted dispatch remains unconfirmed.

Bounds: request 128 KiB; draft 128 MiB; embedded original snapshot 64 MiB;
instruction 16 KiB; exact message 8 MiB; saved submission 32 MiB; evidence 4 KiB;
assignment output 1 MiB; HTTP response 16 MiB. Stdin/stdout each have a five-second
deadline; assignment has five seconds and isolated process-group cleanup; HTTP
has a ten-second overall request/response deadline and three-second connect
deadline. Locks fail immediately. SIGINT/SIGTERM are checked at foreground
boundaries; an in-flight HTTP call may take its bounded timeout to return.

## Deliberate limits

Observed directory is not an immutable execution lease. Sessions may move after
the check, especially while queued. `resume:true` may resume the selected existing
session. No Git index/HEAD/ref/worktree mutation is performed.

Native ID deduplication has **no documented retention guarantee after deletion
or cancellation**. Explicit retry replays the saved ID; it is not permanent
exactly-once delivery. Never mint a replacement to recover uncertainty.
Closing the editor does not revoke a potentially accepted message.

## Offline verification

```sh
cargo +1.100.1 fmt --check
cargo +1.100.1 clippy --all-targets -- -D warnings
cargo +1.100.1 test --locked
cargo +1.100.1 build --locked
```

Tests use isolated private directories, synthetic shell assignment commands and
Rust `TcpListener` HTTP endpoints only. Regressions include lost response followed
by rejected authentication and same-ID recovery, SIGKILL after POST with durable
uncertainty and lock release, and an observed descendant PID disappearing after
assignment timeout. Fixture connections are handled independently: idle sockets
have bounded deadlines, partial-request timeouts remain test failures, and
teardown preserves an existing panic rather than double-panicking.

No actual `pln`, OpenCode service, provider, browser or Jira calls occur. Live
endpoint/version/auth compatibility is opt-in and has not been verified by these
tests. See `REVIEW.md` for the implementation review and verification record.
