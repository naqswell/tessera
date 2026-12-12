# Tessera Jira handoff drafts

An independently buildable Rust executable that creates local self-contained
drafts from frozen Jira snapshots. No network, native service, recipient
registry, assignment, queue, receipt or send operation is provided.

## Usage

Build using `cargo build --locked`. Run `tessera-jira-handoff request` with one
JSON request on stdin, terminated by EOF. Help and version need no configuration.
Set `TESSERA_JIRA_SOURCE_ID` explicitly: 1–128 ASCII letters, digits, periods,
underscores or hyphens, starting with a letter or digit.

```json
{
  "schema_version": 1,
  "operation": "draft",
  "snapshot_path": "/absolute/private/snapshot.json",
  "origin_project": "/canonical/existing/project",
  "issue_key": "DEMO-1",
  "destination": "/absolute/existing/destination",
  "instruction": "The person's original instruction."
}
```

`capabilities` needs only `schema_version` and `operation`, and reports
`operations: ["capabilities", "draft"]` and `delivery: false`.
Unknown fields, versions and operations fail.

Responses contain `schema_version: 1`, `source_id`, `ok`, and either `data`
or `error: {kind, message}`. Failure exits nonzero. Draft success data contains
`draft_path`, `draft_id`, `message`, canonical `destination`, and
`status: "saved_local"`. Display the exact message and:

> Saved locally — not sent; compatible delivery adapter required.

The destination is an existing directory proposed by the person. Canonicalizing
it does not establish Git identity, agent working directory or authorization.

## Snapshot authority

The snapshot follows Neovim `snapshot.lua`: `schema_version`, `source_id`,
`project_root`, optional presentation `profile_name`, `context`, `raw_response`.
Source, schema, origin and issue key must match. Both contexts require complete
issue/comments coverage, object comments, and nonnegative ordered Unix collection
timestamps in `context.coverage.started_at` and `context.coverage.finished_at`,
no later than the local clock. Raw response must be a successful
matching version/source envelope. Coverage and timestamps must agree between
presentation and raw data. Other fields come exclusively from raw data:
Lua numbers can round, so numeric deep equality would reject valid snapshots.

Drafts preserve complete original snapshot UTF-8 bytes as a JSON string, its
SHA-256 digest, exact raw response, untranslated instruction and exact preview.
They survive removal of the original snapshot. The message separates verbatim
instruction from complete raw JSON reference content, labelled data rather than
directives. Its heading is “Jira task instruction”; local-save lifecycle status
belongs in the document/envelope and UI, not in the authoritative message.
No additional execution policy is inserted.

## Filesystem policy

Storage is `$XDG_STATE_HOME/tessera/jira/handoff-drafts`, falling back to
`$HOME/.local/state`. Explicit empty or relative state paths fail.
State root and module directories must be owned by the current user with mode
0700. Missing directories are created with 0700. Existing permissions never change.

All ancestors must be real directories owned by this user or root, not
group/other writable; root-owned sticky temporary directories are allowed.
Symlink state roots and ancestors are refused. For system `/var` or `/tmp`
aliases, supply canonical paths. Snapshot ancestors follow this trust rule;
the immediate snapshot parent must be private (0700). Snapshots must be owned
regular files without group/other permissions. Symlink snapshots and FIFOs are
refused without waiting. Origin must already be canonical; destination aliases
may resolve to their canonical directory.

The current user and root are trusted not to concurrently replace directory
components. This is not a sandbox against the same user. Publication uses an
exclusive random name and no-clobber atomic publication of a fully written,
synced 0400 file, followed by directory sync. Existing drafts are never replaced.
Immutability means this application never rewrites drafts, not tamper resistance
against their owner.

## Bounds and failures

- Request: 128 KiB; snapshot: 64 MiB; instruction: 16 KiB.
- Complete assembled message: 8 MiB; oversized content fails, never truncates.
- Stdin/stdout each have a five-second deadline with SIGINT/SIGTERM checks.
- Invalid inputs fail before state creation.

Cancellation or pipe/directory-sync failure near publication can leave a complete
local draft without a success response. It is never sent. No automatic retry or
idempotency promise exists. Regular-file operations use the OS filesystem;
there is no hard deadline guarantee for a stalled filesystem.

## Offline checks

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test --locked
cargo build --locked
```

Rust tests use synthetic snapshots and temporary directories. They cover unsafe
paths, FIFO refusal, raw identity mismatch, large-number fidelity, collisions,
concurrency, complete publication, protocol refusal, cancellation and stalled pipes.
