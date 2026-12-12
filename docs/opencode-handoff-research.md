# OpenCode V2 handoff evidence

Public contract inspection only; no live API calls or configuration changes.

## Supported documented operations

- `session.get`: `GET /api/session/{sessionID}` returns the exact ID,
  project ID and `location.directory`; absent sessions return 404.
- `session.prompt`: `POST /api/session/{sessionID}/prompt` accepts text and an
  optional client-supplied `msg_` ID. Repeating an ID returns the original item;
  reuse in another session or item kind returns 409.
- `delivery: "queue"` waits for current work; `"steer"` is the default and can
  reach the next model call mid-work.
- `resume:false` still submits a message; it is not local draft preparation.
- Session inbox/message APIs expose pending/delivered items. Acceptance is not
  task completion.

The documented interface addresses the specified session and does not document
a fallback to another session ID. This differs from native Inbox continuation
substitution.

## Worktree evidence is not an execution lease

The prompt API has no documented expected-directory/revision guard.
`session.move` can move a session at a delivery boundary. A read-before-send
directory comparison therefore cannot guarantee a frozen execution directory,
especially while a message is queued.

Two product contracts must not be conflated:

1. Exact-session routing with an observed directory and an explicitly requested
   destination. Later movement is not prevented or falsely claimed impossible.
2. Enforced execution in an immutable destination directory. The inspected
   contract does not establish this guarantee.

The user explicitly accepted the first contract (ADR 0005). The directory race
is therefore a documented limit, not a reason by itself to reject exact-session
routing. Native continuation substitution remains incompatible. Provider
implementation still requires the transport, assignment and retry review below.

## Transport limits

Official client documentation supports explicit base URLs/authentication and
distinguishes non-starting discovery from service creation. The API is labelled
experimental. Non-starting Rust/CLI integration and deployed-version behavior
remain unverified; no live service was contacted.

Sources:

- https://opencode.ai/docs/openapi.json
- https://opencode.ai/docs/build/api
- https://opencode.ai/docs/build/client
- https://opencode.ai/docs/cli
