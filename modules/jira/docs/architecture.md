# Module architecture

ADR 0006 separates ordinary Jira access from the optional local mskmac adapter.
Both executables now share the same Rust core and public process protocol.

```text
Native Neovim buffers and mouse controls
  -> versioned JSON subprocess protocol
     -> selected independently usable Rust executable
        -> tessera-jira-access: explicit standard HTTPS connection
        -> tessera-jira-mskmac: optional supported local helper connection
     Both adapters use core/ for validation, pagination, coverage and limits.
```

The shared core owns read semantics, pagination and raw data. Each adapter owns
its transport, credentials and transport-specific bounds. Neither knows about
editor windows or agents. Standard compatibility currently means the explicitly
selected Server/Data Center REST-v2 profile; Cloud is not supported.
The plugin owns navigation, asynchronous response identity and local snapshot
presentation. It does not construct Jira REST calls.

An optional independently installed `handoff/` Rust executable consumes a frozen
snapshot, instruction and proposed destination, then publishes a private
self-contained local draft. It has no dependency on the access executable,
editor, assignment store or delivery service. The plugin enables its controls
only for explicitly configured profiles.

This is local preparation, not another queue or receipt runtime. The existing
native continuation-capable delivery path is unsupported for strict exact-session
handoff. See [the domain model](domain-model.md) and
[the reviewed draft contract](handoff-contract.md).

The optional `opencode/` provider is a separately reviewed integration.
It consumes saved drafts, reads the existing public Review assignment, and
addresses the exact selected existing OpenCode session through its documented
V2 API. Its private submission documents preserve request identity for explicit
foreground recovery; OpenCode owns queuing and execution. See
[the provider contract](opencode-provider-contract.md).

Offline fixtures exercise the same domain operations with explicitly selected
synthetic data. Fixture failures never trigger production fallback.

See [the process contract](implementation-contract.md) for wire fields and
[the accepted decision](adr/0003-native-modular-implementation.md) for rationale.
