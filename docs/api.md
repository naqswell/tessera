# Store API 1

**Exact contract approved; implementation candidate awaits independent code review.**
The parent explicitly opened both extraction gates on 2026-12-11.

## Surface

Module `tessera_ui_core` exports `API_VERSION = 1`,
`PACKAGE_VERSION = "0.1.0"` and `new(options)`. Package metadata does not claim
a published release. No global Store registry or setup function.

| Construction option | Contract |
| --- | --- |
| `initialState` | Required small plain model table |
| `reducer(state, msg)` | Required pure function returning a model table only |
| `executor.execute(intent, ctx)` | Required per-Store callback; no implicit receiver |
| `executor.dispose()` | Optional owned cleanup, at most once |
| `snapshot(kind, value)` | Required pure feature-specific copy/validation hook |
| `onFault(code)` | Optional protected diagnostic callback; fixed code only |

`new` validates options and snapshots initial State. Invalid construction raises
only the fixed code specified below, without a location prefix or raw exception.
It does not call `onFault` or Executor cleanup on failed construction, because
ownership has not transferred to a Store. It does not call the Executor or
emit Labels. Consumers subscribe before explicitly sending an initial Intent;
API 1 has no bootstrapper or automatic initialization Intent.

| Store method | Contract |
| --- | --- |
| `store:accept(intent)` | Admit to this Store's Intent serializer |
| `store:getState()` | Return a detached snapshot of current committed State |
| `store:states(onNext, onComplete?)` | Subscribe to current State; return idempotent unsubscribe function |
| `store:labels(onNext, onComplete?)` | Subscribe to future Labels; return idempotent unsubscribe function |
| `store:status()` | Fresh plain record: `lifecycle = "active" / "faulted" / "disposed"` |
| `store:dispose()` | Immediately close admission, complete subjects, clean up once |

Executor context has `getState()`, `dispatch(msg)` and `publishLabel(label)`.
Only the Executor owns these private mutation/publication callbacks; they are
not public Store methods. Adapters return asynchronous results through `accept`.
Callbacks retained from an Executor cannot bypass disposed/faulted admission.
API 1 is single-threaded and callbacks must not yield.

## Exact results and errors

All successful boolean results below are exactly one value, `true`; failures
are exactly the two stated values. Void operations return zero values.
Ordinary runtime callback failures do not escape as Lua exceptions.

| Operation | Result / failure |
| --- | --- |
| `new(options)` | Store; throws `invalid_options` for a non-table/options shape or wrong required/optional callback type; `invalid_initial_state` for a non-plain root State table; `snapshot_rejected` or `snapshot_failed` for initial snapshot failure |
| `accept(intent)` | `true` once a valid snapshot is enqueued, **even if synchronous execution faults before this call returns**; `false, code` only if not admitted |
| `dispatch(msg)` | `true` once State is committed, **even if State notification then faults**; `false, code` on rejection or failure before commit |
| `publishLabel(label)` | `true` once a valid snapshot enters its subject, **even if synchronous notification faults or terminal transition discards it**; `false, code` only if not admitted |
| `getState()` (Store or context) | Detached State; `nil, snapshot_rejected` or `nil, snapshot_failed` on failed read |
| `states` / `labels` | Unsubscribe function, including if initial replay faults before return; `nil, invalid_callback` if `onNext` is not a function or supplied `onComplete` is not a function |
| `status()` | Fresh lifecycle record; no callbacks or snapshot hook |
| `dispose()` / unsubscribe function | Zero return values, including repeats and protected cleanup failure |

Admission-only `true` is never a success receipt. Nested work may be discarded
before execution; inspect State/status and feature result Intents as appropriate.

Entry checks for `accept`, `dispatch` and `publishLabel` run in this order:
terminal status (`disposed` or `faulted`), same-Store State-observer restriction
(`state_observer_reentry`), plain root table validation (`invalid_intent`,
`invalid_message` or `invalid_label`), then snapshot. These rejections return
`false, code` and are nonfatal except snapshot failure. A root plain table has
no metatable; nested schema validation belongs to the hook.

`snapshot(kind, value)` must return a plain table. Returning nil or any other
invalid result means `snapshot_rejected`; throwing means `snapshot_failed`.
Either faults an active Store, even for failed admission or a failed `getState`
read. On a terminal Store, a failed read returns the same code without changing
status, calling `onFault` or repeating finalization. Hook-supplied error text is
ignored. Reentry into **any method of that same Store or its context** while its
snapshot hook runs throws `snapshot_reentry`; this is the sole runtime misuse
exception. If it escapes the hook it becomes `snapshot_failed`. The hook
contract forbids swallowing that exception or reentering another Store.

Remaining fault codes are `reducer_failed` (reducer throws),
`invalid_reducer_result` (reducer returns a non-plain root table),
`executor_failed`, `state_observer_failed` and `label_observer_failed`.
Snapshot failure at reducer-input/result or observer-delivery boundaries uses
the same two snapshot codes. Initial State replay uses the ordinary State
observer/snapshot fault policy. No payload or raw exception is a diagnostic.

The first terminal cause wins. Exceptions in `onFault`, completion or cleanup
are swallowed without another code, callback or status transition. Invalid
subscription arguments are nonfatal even after termination. All these rules
assume correctly invoked methods; no argument coercion or unknown option keys
are supported (`new` rejects unknown keys as `invalid_options`).

## Ordering

- An idle `accept` invokes its Executor synchronously. Reentrant Intents execute
  after the current invocation returns, FIFO within that Intent serializer.
- `dispatch` snapshots inputs, invokes the reducer and commits before returning.
  `ctx.getState()` immediately sees that commit. There is no Message queue.
- Each successful reduction publishes State, including equal-valued results.
  This contract follows the inspected `DefaultStore`, which does not suppress
  equality. The prototype's `vim.deep_equal` suppression is not carried over.
  Feature presentation may coalesce painting, never action admission.
- `publishLabel` explicitly notifies its own subject. Idle delivery finishes
  synchronously; recursive publication waits behind the active notification.
- State and Label subjects each serialize subscribe/next/unsubscribe/complete.
  During L1, subscribe B then publish L2 means B receives L2. Publish L2 then
  subscribe B means B does not receive L2. Unsubscribe during traversal does not
  interrupt that traversal.
- A State subscription receives the current State when its subscribe event runs.
  A subscription to an already completed subject receives completion only.
  Labels have no historical replay.
- State `onNext` observers are presentation-only: `accept`, private `dispatch`
  and `publishLabel` from them are rejected as `state_observer_reentry`.
  Reading, unsubscribing and disposal remain allowed. This restriction is a
  Tessera adaptation, including during initial-State replay.

## Payload ownership

**Scoped approval received:** require a feature-supplied
`snapshot(kind, value)` hook, rather than introduce generic deep copying or
host-owned read-only proxies. `kind` is `state`, `intent`, `message` or `label`.

The hook validates a feature's known bounded schema and returns detached plain
tables. Permitted leaves are strings, booleans and finite numbers; absent optional
fields use nil. Reject cycles, metatables, functions, userdata, threads and opaque
capability objects. Features set their schema/size bounds; core does not traverse
arbitrary resource graphs. No patch bodies, full patch responses or source-context objects enter this
hook. Scalar lookup IDs are resolved and revalidated only by adapters.

Required snapshot boundaries:

1. Initial State and Intent admission, before any Intent is queued.
2. Message dispatch before invoking a reducer.
3. Current State before giving it to the reducer; reducer results before commit.
4. `getState` and each individual State observer delivery.
5. Label publication before enqueueing and each individual Label observer delivery.

This prevents a caller's later mutation, a reducer's mutation-before-throw or one
observer's mutation from changing committed/queued data or another observer's
view, **provided the hook obeys its contract**. The hook must not retain returned
tables, mutate its input, yield or reenter a Store. A lying/mutating hook is a
feature bug, not something core can sandbox. Tests must exercise each feature
hook as well as core ordering. There is no security isolation claim.

Reducers must still be pure and treat inputs as immutable. State may share
immutable scalar leaves; external opaque handles stay in adapters. The contract
does not make large immutable patch contexts eligible for copying.

## Deterministic terminal policy (Tessera adaptation)

Normal, nonterminal subject event ordering above follows the pinned source.
The following fault/disposal rules deliberately override it at terminal
transition; they are **not upstream completion or exception guarantees**.

| Boundary | Exact policy |
| --- | --- |
| First fault / explicit dispose | Latch `faulted` / `disposed` immediately; neither can change to the other. Close admission and discard queued Intents and all not-yet-delivered State/Label values |
| Active observer traversal | The current callback cannot be interrupted. After it returns or throws, skip all remaining `onNext` observers, even for the current value. No queued Label drains |
| Active Executor | May finish its Lua stack; further mutations/publications are rejected. A throw after explicit dispose is swallowed and cannot change `disposed` to `faulted` |
| Pending subject control events | Preserve subscribe/unsubscribe events in their per-subject FIFO. Apply them without replay before terminal completion; an unsubscribe processed before completion suppresses that subscription's completion |
| Subscription made after latch | Return a valid unsubscribe function immediately; never replay State/Label. Queue completion only, even while an Executor or observer is still unwinding |
| Finalization boundary | Wait until all callbacks already executing for this Store (including Executor, observer and snapshot) unwind. If none are active, finalize immediately |
| Finalization order | Protected `onFault(firstCode)` once for faults only → State completions in registration order → Label completions in registration order → `executor.dispose()` once → late-subscription completions FIFO |
| Reentrant finalization | No recursive finalization. Terminal subscriptions created by `onFault`, completion or cleanup join the late FIFO; an unsubscribe before its completion suppresses it. Drain additions nonrecursively |
| After finalization | A new terminal subscription receives protected completion synchronously before subscribe returns, through the same nonrecursive late FIFO; never `onNext` |

For finalization, first apply pre-latch queued control events in each subject,
then snapshot its registered completion recipients. Post-latch subscriptions
belong only to the late FIFO. Unsubscription marks a terminal subscription
cancelled immediately, including during finalization; skip its not-yet-started
completion. Every noncancelled subscription completes at most once. A throwing
completion does not prevent the next completion or cleanup. Callbacks that
continually create subscriptions can prevent termination; API 1 does not invent
a scheduler, fairness guarantee or arbitrary cutoff for user callback loops.

`onFault` sees terminal status; reentrant mutation returns `false, faulted`.
Diagnostic, completion and cleanup exceptions never invoke `onFault` again.
Same-Store `dispose` during any finalization callback is an idempotent no-op.
Cross-Store calls use the other Store's independent lifecycle/serializers.

A failed reduction before commit preserves prior State. Notification failure
after commit preserves that new State. No external effect is undone. Last
committed State remains readable under the snapshot/failed-read contract.
Consumers still revalidate native authority; the current callback cannot be
preempted by Store termination.

Expected operation failures belong in feature result Intents and State.
Unexpected thrown callbacks are not a generic error-to-domain-Message adapter.
Core does not schedule cleanup onto a native boundary: the feature cleanup
callback must arrange any required native scheduling and authority revocation.
No retry, persistence deletion, external cancellation or rollback is implicit.

## Review status

Architecture/provenance, bounded schema-aware snapshots, the exact terminal table,
errors/returns and all eight golden transcripts are approved. The parent reports
integrated-host independent review and stable external pointer checks at
35/80/120 columns passed; the extraction gate is open. Independent review of
this implementation is still required before parent-owned host migration.
