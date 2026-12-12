# Jira reader MVI slice

The parent approved the shared-core dependency and this reader slice on
2026-12-11. Implementation is ready for independent review, before live cutover.
The approved API is Tessera UI Core API 1, source manifest SHA-256
`1c996f66ee6be3ede7aeb1e843c9fac6ac36fe2d6da26b5bffc58ef151293970`.
This identifies reviewed source, not a published package release.

## Implemented boundary

- `core_dependency.lua` checks the selected package at plugin startup/setup/open.
  Registration reads only cached capability. Missing/incompatible core disables
  dependent actions; direct Open diagnoses it before creating a reader or process.
  Standalone works with core on runtimepath; no host import or alternate Store.
- `reader_model.lua` supplies a pure reducer and feature-specific snapshot hook.
  State contains panel ID, committed query, page/detail/history IDs, offset/next,
  pending operation, generation, loading/error, selected key and reader mode.
  History is bounded to 4,096 IDs; query to 1 MiB; key to 64 KiB; status/error to
  4 KiB. IDs/counters are nonnegative exact integers. Payloads reject unknown
  fields, metatables, cycles and opaque values. Response bodies are never copied
  through the hook.
- `reader.lua` owns the Executor and external resource tables. User actions and
  asynchronous results enter through `accept`; only the Executor dispatches
  private Messages. Reduction is synchronous, with core's separate serializers
  and no extra queue/framework. The sole Label is outward `restore_list`
  navigation; internal transitions are not Labels.
- Search candidates commit query/page/history only after successful, matching
  source-envelope processing. Failed candidates leave Next/Refresh routed to the
  last successful query. Back uses cached page IDs and never refetches.
- Admission `true` is not success. After dispatch, the adapter checks lifecycle
  before starting effects. Faults disable dependent UI; cancellation invalidates
  generations, terminates pending work and rejects late callbacks. Disposal clears
  adapter caches. Large responses, raw bytes, profile/command/environment/root,
  native contexts, windows, cursor/view and callbacks remain outside State.
- `init.lua` projects State into the existing renderer. It retains native identity
  checks, exact snapshot/preview bytes, E565-safe ordered mouse forwarding and
  transactional late host handoff. Cancellation preceding a modal prompt does
  not repaint during the gap before input ownership is established.

The wire protocol and domain validation remain in Rust. Lua retains envelope,
source identity and presentation-shape checks at the existing process boundary.
Context/draft/delivery operations reuse the request lifecycle through adapter-owned
callbacks and bounded overlay messages; their persistence and delivery semantics
are not redesigned.

## Review and subsequent scope

See [review evidence](mvi-review.md). The seven existing suites, two new feature
suites, actual-host composition and real-binary offline composition are the
current regression gates. Tests require explicit `TESSERA_UI_CORE`; nothing
auto-installs or modifies user configuration.

Independent review remains required before live cutover. Further renderer
extraction or delivery migration needs a separately approved slice. No generic
rendering kit is introduced.
