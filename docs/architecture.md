# Architecture

## Ownership

The independent core owns construction, synchronous private Message reduction,
separately serialized Intent and Label handling, current-State subscriptions and
Store lifecycle. Each Store owns its own queues, observers and fault state.

| Owner | Responsibility |
| --- | --- |
| UI Core | Generic Store mechanics and pure-Lua conformance tests |
| Feature | Initial model, reducer, Executor, small-payload snapshot policy |
| Host | Shared panel chrome, navigation, registration and layout |
| Editor/feature adapter | Native calls, source-context authority, request/lifetime validation, input admission and rendering |
| Rust runtime | Domain validation, identity, persistence, delivery and concurrency rules |

Core imports no `vim`, host, `source_context`, domain, process, registry or UI
module. Import creates no Store, command, mapping, autocommand, process, timer,
service, configuration or subscription. Core does not perform filesystem or
network access. It must run under standalone Lua without a Neovim global.

## Data flow

Intent → Executor → synchronous Msg → pure Reducer → State.
Executor → explicit Label → consumer-owned observer/adapter.

`accept` has its own synchronous nonrecursive ordering. Msg dispatch does not
wait behind the executing Intent. Labels have their own subject serializer;
ordinary delivery can finish before publication returns. State has its own
subject event ordering and current-value replay. There is no universal queue.

The API deliberately omits upstream Actions, bootstrappers, coroutine/thread
support, time travel and middleware. This is a bounded source-aligned subset,
not full MVIKotlin compatibility. Callback containment, State-observer admission
restrictions and fault-stop behavior are explicit Tessera adaptations.

## Model and resource boundary

The bounded schema-aware [snapshot policy](api.md#payload-ownership) and exact
terminal/error contracts have independent approval. State and all event payloads are
small plain data. No generic recursive copying of patch contents, source contexts
or native handles is permitted. Adapters retain large immutable content and
opaque resources; the model holds only small lookup IDs and revision tokens.

Neovim remains authoritative for windows, buffers, focus and cursor position.
Adapters revoke authority synchronously, revalidate after callback-capable native
steps and admit input outside textlock. Core's subject ordering does not replace
these checks. UI disposal never implies cancellation or retry of a submitted send.

## Gates

1. **Passed:** architecture/provenance and bounded snapshot policy approved.
2. **Passed, parent-reported:** integrated-host independent review and stable
   external pointer checks at 35/80/120 columns.
3. **Passed:** exact API terminal/failure/return policies and eight goldens approved.
4. **Current:** pure-Lua core and source-pinned tests implemented; independent
   code review of extraction is required before migration.
5. Parent coordinates host adoption and isolated composition against one exact
   core source identity, then Jira reader request state, then Review lifecycle.
6. Independently review each consumer and its combined tests before cutover.

The host reference document describes an earlier host-private stage. The later
approved independent-dependency decision governs packaging; the reference remains
useful semantic evidence, not permission to modify the active host.

No release, installation, Git initialization or commit is part of this stage.

The parent's earlier integrated-host review found premature paint-cache commit
and retirement overwriting old metadata. The parent subsequently confirmed
integrated-host approval and opened extraction; the core owner did not modify
or rerun that host work. Host migration remains separately assigned.
