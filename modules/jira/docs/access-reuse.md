# Reusable Jira access components

Evidence accessed 2026-12-11. These are source/document findings, not a live
connection to the deployed corporate service.

## Three distinct options

| Boundary | Ready reuse | Owned integration work | Best fit |
| --- | --- | --- | --- |
| Remote MCP over stdio | Existing `mskmac jira-read`, MCP Atlassian, official Rust `rmcp` client | Discover/validate tools and schemas; normalize errors and completeness | A frontend that accepts typed domain operations |
| Raw allowed REST command | Existing `mskmac jira-api` | Paging, typed results, bounded subprocess handling | Complete raw context with a command-aware frontend |
| Bounded local Jira REST facade | HTTP infrastructure such as Axum/Hyper; unchanged HTTP clients where compatible | Restricted REST-to-command translation, local auth, status/body reconstruction, endpoint compatibility | Existing CLI/TUI clients configured with a local base URL |

The third option is not a generic HTTP forward proxy. It serves only selected
Jira operations against the existing fixed remote origin. Normalizing commands
and hosting HTTP are separate responsibilities even when packaged together.

## Verified upstream reuse

- [MCP Atlassian](https://github.com/sooperset/mcp-atlassian), MIT. The inspected
  release is [v0.24.10](https://github.com/sooperset/mcp-atlassian/releases/tag/v0.24.10).
  The actual remote installed version remains unknown.
- [Official Rust MCP SDK](https://github.com/modelcontextprotocol/rust-sdk),
  Apache-2.0. The inspected release is
  [rmcp v3.13.0](https://github.com/modelcontextprotocol/rust-sdk/releases/tag/rmcp-v3.13.0).
  `TokioChildProcess` supplies a noninteractive stdio client; it does not require
  an LLM, local Python, or an HTTP listener.
- [gouqi](https://github.com/wunderfrucht/gouqi), MIT, is a Rust Jira HTTP client,
  not a ready subprocess/MCP adapter. A concrete configurable HTTP client is
  not equivalent to a pluggable command backend.
- [jira-data-proxy](https://github.com/lsst-sqre/jira-data-proxy) is a real
  read-only Jira proxy, but uses Gafaelfawr and its own Jira bot account. It does
  not implement the existing `mskmac` command boundary.
- [Axum](https://github.com/tokio-rs/axum) supplies maintained Rust HTTP
  infrastructure, not Jira-to-command translation.

No verified maintained project was found that already implements the exact
restricted REST-to-`mskmac jira-api` adapter. This is a search result, not a claim
that no such project can exist.

## MCP compatibility details

The exact local command is `mskmac jira-read`. It launches a remote stdio server
with read-only configuration. Protocol version, remote package version and
Jira deployment profile are three independent facts to verify.

Use the SDK for framing and lifecycle rather than implementing MCP ad hoc.
Explicitly validate the negotiated lifecycle and tool schemas; the newest
protocol constant is not automatically compatible with the deployed server.

The inspected MCP Atlassian tools commonly return JSON serialized as text.
Preserve result blocks and distinguish transport, JSON-RPC, tool `isError`,
and application-level failure.

Material fidelity limits:

- Issue comments are bounded (current schema default 10, maximum 100) without a
  comment-offset parameter on the inspected issue tool.
- Tool catalogue paging is unrelated to issue/comment paging.
- Search can expose opaque continuation tokens and unknown totals.
- Some board/sprint results are simplified arrays without the original paging
  envelope.
- Fields are normalized; requesting all fields is not proof of lossless REST
  representation.
- `jira_get_issue` currently defaults `update_history=true`. An explicitly
  non-mutating read profile must request false and verify schema support.

Sources:
[Jira tools](https://github.com/sooperset/mcp-atlassian/blob/v0.24.10/src/mcp_atlassian/servers/jira.py),
[search models](https://github.com/sooperset/mcp-atlassian/blob/v0.24.10/src/mcp_atlassian/models/jira/search.py),
[stdio SDK](https://github.com/modelcontextprotocol/rust-sdk/blob/rmcp-v3.13.0/crates/rmcp/src/transport/child_process.rs).

## REST-facade compatibility details

An unchanged client may work through a local base URL only if its actual
startup/read requests fit the supported contract.

- Discovery endpoints such as `serverInfo` and `field` are absent from the
  current allowed command paths. Do not invent their results.
- Read-only search may legitimately use POST; other mutations can remain
  refused before invoking the command.
- Preserve response bytes, HTTP status and content type. Separate an HTTP
  failure from an SSH/process failure.
- `Retry-After`, `ETag`, `Location` and download disposition are not available
  from the existing command and cannot be reconstructed honestly.
- Local facade authentication, if needed by the chosen client, is distinct from
  remote Jira credentials.
- API, browser, avatar and attachment URLs may use different origins. A client
  following raw absolute URLs may bypass its configured base URL accidentally;
  compatibility must be checked operation by operation.
- Pagination parameters and envelopes should retain their upstream meaning.

## Proposed evidence gate

Use synthetic/public fixtures for the candidate's actual
startup → search → issue → comments request sequence. Check explicit refusal
of unsupported endpoints and writes, complete paging evidence, error
reconstruction, URL handling, bounded output and cancellation.

Choose MCP if bounded normalized context meets the selected frontend's needs.
Choose command normalization for raw completeness with an extensible frontend.
Choose the REST facade only when it demonstrably unlocks useful unchanged
clients for less work than another frontend/backend integration.
