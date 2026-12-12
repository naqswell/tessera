# Standard Tessera Jira access

Read-only Unix executable `tessera-jira-access`. Ordinary Jira access does not
require or execute mskmac. The optional local adapter is in `../mskmac`.

## Build and explicit configuration

From this directory:

```sh
cargo +1.100.1 build --locked --release
./target/release/tessera-jira-access --help
./target/release/tessera-jira-access --version
```

This is an independent Cargo package with its own lockfile. Building from
source requires the sibling `../core` source directory (a Cargo path dependency);
copying only `access/` is insufficient. The resulting executable is standalone.
Building does not install it or change an existing installed executable.

Production requires all four environment variables:

| Variable | Contract |
| --- | --- |
| `TESSERA_JIRA_SOURCE_ID` | Stable explicit local label, echoed in responses; not remote verification |
| `TESSERA_JIRA_PROFILE` | Exactly `server-dc-v2` |
| `TESSERA_JIRA_URL` | Explicit HTTPS origin, optionally a simple Jira context path such as `/jira` |
| `TESSERA_JIRA_TOKEN` | Server/Data Center PAT, sent as `Authorization: Bearer …` |

Credentials are accepted only from the environment. Do not put tokens in
commands, URLs, tracked files or diagnostics. No endpoint or credentials are
discovered. The URL rejects userinfo, queries, fragments, control characters,
backslashes, escaped or dot path segments and duplicate path separators.
Context segments allow ASCII letters, digits, hyphens and underscores.
TLS certificate and hostname verification remain enabled.

Only the initial **Server/Data Center REST-v2 PAT** compatibility profile is
supported. Cloud, basic/API-token authentication, OAuth and arbitrary endpoint
profiles are unsupported. Capability output describes configured transport and
profile, always with `live_compatibility_verified: false`; it does not certify
any deployment. Unsupported profiles fail before network access.

`TESSERA_JIRA_MSKMAC` has no effect on this executable. There is no helper
fallback. `TESSERA_JIRA_FIXTURE_DIR`, when explicitly set to a nonempty directory,
selects the shared deterministic fixture transport and bypasses production
configuration. Missing/malformed fixtures fail without network fallback.
An empty fixture variable is an error, not production selection.

## Protocol and transport

Run `tessera-jira-access request`, write one schema-version-1 JSON request to
stdin, and close stdin. Operations: `capabilities`, `search`, `issue`, `context`.
The shared [core contract](../core/README.md) documents requests, source labels,
fixtures, preservation, completeness and fixed input/output/collection bounds.
Help and version require no configuration.

The adapter uses maintained reqwest blocking HTTP with rustls. Only GET paths
built by the core are used, below the configured Jira context path. Redirects,
proxies (including inherited proxy variables), and reqwest retries are disabled.
No cookies, credential discovery, attachment URL requests or background service
are implemented. HTTP non-2xx statuses are `http` errors; network/TLS failures
are `transport`; successful bodies must be `application/json`. Response bodies
are bounded even without Content-Length. Error bodies, URLs, JQL and reqwest
diagnostics are not echoed.

One worker executes each bounded blocking request so the CLI can observe
SIGINT/SIGTERM during DNS, TLS, headers or body reads. The foreground waits with
20-ms cancellation polling and the core's deadline (at most 70 seconds per
request and 120 seconds per collection); connection establishment is also
bounded to 10 seconds. On cancellation/error the CLI exits after best-effort
bounded response delivery, terminating any remaining worker/socket. No subprocess
is launched. This executable-only transport is not a reusable background worker
API and does not certify remote cancellation. The reusable crate is `core/`.

## Checks and migration

Run `cargo +1.100.1 fmt --check`,
`cargo +1.100.1 clippy --all-targets -- -D warnings`,
`cargo +1.100.1 test --locked`, and `cargo +1.100.1 build --locked`.
Default tests use deterministic fixtures and local synthetic HTTP servers
injected under `cfg(test)`. There is no production HTTP/TLS-validation bypass.
Tests cover missing helper/PATH independence, explicit profiles and HTTPS,
secret-safe errors, redirects, body limits, deadlines and process cancellation.
Live Jira and deployment TLS compatibility are separately selected checks.

The existing installed `tessera-jira-access` may still be the old local-helper
binary. Do not overwrite it merely to test this crate. For a selected standard
profile, point its explicit command at this built executable and supply the
four production variables. For a selected local-helper profile, follow
[`../mskmac/README.md`](../mskmac/README.md); preserve the source label.
