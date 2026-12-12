# Standard Jira and optional local adapter

Status: implemented and independently reviewed; deployed standard Jira compatibility unverified.

## Approved boundaries

| Module | Responsibility |
| --- | --- |
| Shared Rust core | Protocol, domain validation, pagination, coverage, limits and source binding |
| Standard Jira executable | Explicit HTTPS endpoint/authentication and a documented compatibility profile |
| Optional mskmac executable | Supported helper invocation, process cleanup and local transport constraints |
| Fixture transport | Deterministic offline data without production fallback |
| Neovim plugin | Generic source-bound protocol client and presentation |

Use a small compile-time transport interface. Shared runtime rules must exist
once; adapters do not introduce a registry, daemon or another configuration
system. The shared core neither invokes mskmac nor discovers credentials.

## Initial standard compatibility

The standard executable requires explicit `TESSERA_JIRA_PROFILE=server-dc-v2`,
`TESSERA_JIRA_URL` (HTTPS, optionally with a context path),
`TESSERA_JIRA_TOKEN` (PAT) and `TESSERA_JIRA_SOURCE_ID`. The separate
`tessera-jira-mskmac` executable retains the local helper configuration.
Both share explicit fixture support with no production fallback.

Start with an explicitly documented REST-v2 Server/Data Center compatibility
profile. REST v2 is not a claim of universal Jira support. Cloud requires its
own reviewed endpoints, authentication, identity/schema behavior and tests.
Unsupported operations fail explicitly.

Configured capabilities are distinct from observed deployment support.
Source labels identify configured routing; they do not independently verify
remote endpoints.

The implementation owner reports passing format, Clippy, locked tests and build
in each crate: core (12 tests), access (12, including its subprocess harness)
and mskmac (18). All 28 original regressions were retained. Parent reran the
actual-binary editor/draft/delivery composition with fixtures; it passed.
Independent review found no material runtime defects and passed all 42 tests.
It identified stale root documentation, corrected in the public architecture,
protocol and installation contracts. The tests use injected plaintext loopback
clients, not TLS fixtures; certificate/hostname rejection and TLS-handshake
cancellation remain unexercised. Proxy and DNS/TLS blocking behavior were
inspected. Exact historical preservation of the original 28 tests could not be
independently certified without a pre-extraction Git baseline.
Follow-up review also caught and verified correction of the installed-help
setup example: standard HTTPS/profile/PAT configuration and the optional local
executable are now documented separately. No material findings remain from
this review.

## Sequence and preservation

1. Finish the current reader/mobile presentation milestone.
2. Extract shared runtime rules while retaining existing regression coverage.
3. Move helper-specific execution into a separately installed local adapter.
4. Implement and verify the standard adapter without mskmac installed.
5. Independently review both adapters and their common core.
6. Migrate the installed local profile only through an explicitly selected
   executable change, preserving source identity and configuration.
7. Resume attachment-preview implementation through the shared contract.

No corporate repository, authentication or network changes are part of this
extraction. Existing local configuration continues using its current executable
until a migration is separately selected.

## Image preview boundary

The common operation verifies attachment membership, bounds and decoded image
content, then publishes a private local cache entry. Adapter-specific supported
routes supply the bytes; arbitrary metadata URLs are not download instructions.
Route availability is a compatibility-profile concern.

The editor receives a validated local image and invokes an optional existing
host viewer. Snapshot coverage still excludes attachment contents; previewing
an image does not silently add it to a delegation.

## Independent architecture review

Approved with these gates: shared runtime logic exists once, standard use has
no local-helper dependency, adapter choice is explicit, fixtures cannot fall
back to production, transport failures remain distinguishable, and current
local routing is preserved. Live deployment compatibility and actual rendered
images require separate evidence.
