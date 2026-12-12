# Glossary

**Core**: The independent pure-Lua Store mechanics module; not the Tessera host.

**Store**: One isolated in-memory owner of State, Intent admission, Executor
callbacks, State/Label subscriptions and terminal lifecycle.

**Intent**: An admitted request or observed adapter result delivered to an Executor.
Acceptance is not evidence that an external operation succeeded.

**Executor**: A feature-supplied, per-Store object that handles Intents, dispatches
private Messages and explicitly publishes Labels. It may call feature adapters.

**Message (Msg)**: Private reducer input dispatched synchronously by the Executor.
It is not an outward notification or an entry in a universal event queue.

**Reducer**: A pure feature function from State and Message to State. It returns
State only, not commands or an effect list.

**State**: Small plain presentation-model data. Current State is replayed to a
new active State subscription. It is not a native-resource or domain database.

**Label**: An outward, transient notification explicitly published by the Executor.
It has no historical replay and is unrelated to button display text.

**Subject serialization**: Ordering subscribe, next, unsubscribe and complete
events within one subject. Different subjects do not share one serializer.

**Adapter**: The consumer-owned boundary for editor resources, capabilities,
processes, scheduling, UI and domain/runtime calls.

**Opaque handle**: An adapter-owned resource or validated capability. Core model
data may contain an adapter-issued scalar lookup ID, never copy or reconstruct
the resource/capability itself. An ID alone does not establish authority.

**Snapshot hook**: A feature-owned, schema-aware copier/validator for small plain
payloads, required by API 1. It is not a generic deep-copy or serialization API.

**Fault-stop**: A Tessera adaptation that closes one Store's execution admission
after a callback failure; it does not roll back external effects.

**API version**: The consumer-facing contract number, currently 1.

**Package version**: Separate package metadata, currently 0.1.0, unpublished.

**Tested revision**: Exact core source identity used in recorded composition tests.
An upstream semantic reference, local branch name or proposed version is not one.
