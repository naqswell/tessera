# Optional local mskmac Jira adapter

`tessera-jira-mskmac` is a separately selected Unix executable. It is not required
by standard Jira access. It delegates shared protocol, fixtures, pagination,
identity, coverage and CLI I/O to [`../core`](../core/README.md).

Production uses `TESSERA_JIRA_MSKMAC` (default `mskmac`) as an executable, invoked
without shell interpolation as `EXECUTABLE jira-api GET PATH`.
`TESSERA_JIRA_SOURCE_ID` remains required. `TESSERA_JIRA_FIXTURE_DIR` explicitly
selects shared offline mode, with no production fallback.
Standard HTTPS variables (`TESSERA_JIRA_URL`, `TESSERA_JIRA_TOKEN`,
`TESSERA_JIRA_PROFILE`) do not configure this adapter.

Capabilities identify `mskmac-jira-api` / `rest-v2-command`, always with
`live_compatibility_verified: false`. This is the existing local command
contract, not a claim of Server/DC or Cloud deployment compatibility.
The helper owns its existing authentication and fixed Jira routing. Source
labels do not switch that origin.

## Helper contract and bounds

Raw JSON on stdout and exactly one `HTTP <status> <content-type>` stderr line.
Success requires exit 0, 2xx, and `application/json`. Exit 22 plus HTTP 400–599
is an `http` failure; other nonzero exits are `process` failures. Missing or
contradictory status evidence is `transport_protocol`. Diagnostics and response
error bodies are not echoed. Redirect history and Retry-After are unavailable
and are not reconstructed.

Each invocation has its own process group, nonblocking pipes, 8 MiB stdout,
64 KiB stderr and at most 70 seconds. `waitid(WNOWAIT)` pins the leader identity
until group cleanup; kill the private group before reaping the child.
Cancellation/deadlines clean local descendants even when the leader has exited
and a descendant retains pipes. No reader thread survives an invocation.
SIGKILL and descendants deliberately escaping the group cannot be cleaned up;
local cleanup is not proof of remote cancellation.

## Build and explicitly selected migration

This independent Cargo package requires sibling `../core` source at build time,
but its resulting executable is standalone:

```sh
cargo +1.100.1 build --locked --release
./target/release/tessera-jira-mskmac --help
./target/release/tessera-jira-mskmac --version
```

To migrate a selected local profile later, first build as above, then explicitly
change that profile's command to the built `target/release/tessera-jira-mskmac`
absolute path (or separately install that new name to a user-selected location).
Preserve its `TESSERA_JIRA_SOURCE_ID` and `TESSERA_JIRA_MSKMAC` settings.
The protocol remains schema 1. Do not overwrite the existing installed
`tessera-jira-access` as a side effect. No installation or user profile changes
are performed by builds or tests.

Checks: `cargo +1.100.1 fmt --check`,
`cargo +1.100.1 clippy --all-targets -- -D warnings`,
`cargo +1.100.1 test --locked`, `cargo +1.100.1 build --locked`.
All former helper process/protocol tests were retained here, including
descendant cleanup, SIGTERM, blocked stdout, open stdin, context completeness,
status errors and source binding. Tests use temporary synthetic helpers and
fixtures, never the actual mskmac executable or a live Jira.
