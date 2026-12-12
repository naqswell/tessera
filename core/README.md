# Tessera Jira core

Reusable Rust crate, with no executable, transport registry, credential discovery,
helper invocation, HTTP client, persistence or editor dependency.

The compile-time `Transport` trait has `get(path, deadline, byte_cap)`,
`adapter()` and `profile()`. Adapters supply bytes and transport errors; core
owns request validation, paths/encoding, raw JSON parsing, pagination, identity,
coverage and collection limits. `Backend<T>` selects `Production(T)` or explicit
`Fixture(PathBuf)`. `Backend::from_env` calls the production constructor only
when `TESSERA_JIRA_FIXTURE_DIR` is absent; empty selection fails.

`execute` applies the shared domain rules. `response` constructs schema-1
envelopes. The optional shared `cli::run` entry point owns source validation,
signal setup, stdin/stdout bounds and process exit for both executables. Library
callers own their source envelope and signal lifecycle. The transport's
`live_compatibility_verified` capability is always false.

## Protocol

Each CLI accepts one JSON object on stdin, terminated by EOF:

- `{"schema_version":1,"operation":"capabilities"}`
- `{"schema_version":1,"operation":"search","jql":"…","start_at":0,"max_results":50}`
- `{"schema_version":1,"operation":"issue","key":"DEMO-1"}`
- `{"schema_version":1,"operation":"context","key":"DEMO-1"}`

Search offsets default to 0 and page size to 50 (range 1–100).
Unknown fields, operations and versions fail. Keys match
`[A-Z][A-Z0-9]+-[0-9]+`, at most 128 bytes. Search encodes JQL as one GET query
parameter and requests all fields.

Every CLI request requires `TESSERA_JIRA_SOURCE_ID`: 1–128 ASCII letters,
digits, dots, underscores or hyphens, beginning with a letter or digit.
Valid labels are echoed as `source_id` in success and error envelopes. Invalid
labels fail before stdin/transport with null source. A label is configured
routing identity, not evidence of a verified Jira origin.

Success: `{"schema_version":1,"source_id":"demo","ok":true,"data":{...}}`.
Failure: `{"schema_version":1,"source_id":"demo","ok":false,"error":{"kind":"...","message":"..."}}`.
Success exits 0; errors exit nonzero. Raw fields and arbitrary-precision JSON
numbers are preserved. Issue retrieval verifies the requested key.

Search data has `issues`, `start_at`, `max_results`, `total` (nullable),
`next_start_at` (nullable). Issue data has `issue`. Context has `issue`,
`comments`, `coverage` (`issue: true`, `comments: "complete"`,
`started_at`/`finished_at` Unix seconds). Collection is not atomic and excludes
history, linked-issue bodies and attachment contents.

## Completeness and bounds

Advance by returned count, never requested count. Short server-capped pages
do not prove completion: matching total or `isLast` evidence is required.
Reject malformed/nonprogressing pages, duplicate IDs, changed known totals,
new totals contradicting already collected comments and exhausted limits.
Never return partial context as complete. Same-sized concurrent edits remain
undetectable.

Fixed bounds: stdin 64 KiB/10 seconds; body 8 MiB; each transport GET 70 seconds;
collection 120 seconds, 100 comment pages, 10,000 comments, 16 MiB cumulative
context JSON; serialized response 32 MiB with separate 10-second output deadline.
Nonblocking output restores descriptor flags and observes cancellation.
Undeliverable output exits without writing a second response. Cancellation
errors are best-effort; SIGKILL cannot run cleanup.

## Explicit fixtures

Set `TESSERA_JIRA_FIXTURE_DIR` to a directory of regular JSON files:

- `search.json`: all raw `issues`, `startAt: 0`, matching `total`.
- `issues/DEMO-1.json`: raw issue with matching `key` and object `fields`.
- `comments/DEMO-1.json`: all raw `comments`, `startAt: 0`, matching `total`;
  each comment has a nonempty string `id`.

Only exact fixture JQL `project = DEMO ORDER BY key ASC` is supported.
It selects DEMO keys, sorts numeric suffixes ascending, then pages. A fixture
failure never falls back to production. Fixture capability profile is
`fixture-rest-v2`, transport `fixture`.

## Build

This crate has its own lockfile and can be checked alone:

```sh
cargo +1.100.1 fmt --check
cargo +1.100.1 clippy --all-targets -- -D warnings
cargo +1.100.1 test --locked
cargo +1.100.1 build --locked
```

The two executable packages depend on this sibling source directory at build
time. Their built binaries do not require core source at runtime. Common domain,
parser and output regressions live here; adapter subprocess/protocol regressions
exercise the same shared implementation through each executable.
