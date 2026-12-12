# Conformance oracles and coverage

`tests/conformance.lua` implements the source-aligned cases and all eight approved
golden transcripts below, including variants and additional retention tests.
The target is a bounded pure-Lua subset plus explicitly named Tessera adaptations.
Actual commands and results are recorded in [verification](verification.md).

## Direct upstream evidence

Reference repository: https://github.com/arkivanov/MVIKotlin

All paths below are relative to the exact commit
`3a2f0943e6fde9dc6afb8c474f22d90f720522d5`, inspected directly for this scaffold.
For a pinned link, append the path to:
https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/

| Source/test | Relative path |
| --- | --- |
| DefaultStore | `mvikotlin-main/src/commonMain/kotlin/com/arkivanov/mvikotlin/main/store/DefaultStore.kt` |
| Executor.Callbacks | `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/store/Executor.kt` |
| Serializer | `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/Serializer.kt` |
| BaseSubject | `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubject.kt` |
| BehaviorSubject | `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubject.kt` |
| StoreGenericTests | `mvikotlin-test-internal/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/test/internal/StoreGenericTests.kt` |
| BaseSubjectTest | `mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubjectTest.kt` |
| BehaviorSubjectTest | `mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubjectTest.kt` |

## Source-aligned checks

| Check | Direct evidence |
| --- | --- |
| Initial State and immediate State read after dispatch, including inside one Executor call | `Executor.Callbacks.onMessage`; `DefaultStore.onMessage`; StoreGenericTests `executor_can_read_new_state_WHEN_new_state_returned_from_reducer` |
| Msg alone emits no Label; ordinary Label observer runs before publication returns | DefaultStore separate `onMessage`/`onLabel` paths and BaseSubject/Serializer |
| Label-observer Intent waits until executing Intent returns | StoreGenericTests `executor_not_called_WHEN_recursive_intent_on_label` and `executor_called_WHEN_recursive_intent_on_label_and_first_intent_processed` |
| Recursive Labels are FIFO and nonrecursive | BaseSubjectTest `does_not_emit_values_recursively`, `emits_all_values_in_order_WHEN_onNext_called_recursively` |
| Both subscribe-B/publish-L2 orderings; unsubscribe during traversal | BaseSubject serialized event paths; tests for unsubscribed observers |
| Terminal subscriptions complete only; audit upstream nonrecursive completion as the baseline from which Tessera terminal traversal intentionally differs | BaseSubjectTest completion tests; BehaviorSubjectTest `does_not_produce_initial_value_to_new_observer_WHEN_already_completed_and_new_observer_subscribed_with_value` |
| Current-State replay and no Label backlog | BehaviorSubject `onAfterSubscribe`; BehaviorSubjectTest initial value test; BaseSubjectTest multicast test |
| Equal-valued reduction still emits State under API 1 | DefaultStore `changeState` unconditionally calls State subject |

Do not derive expected ordering only from the host prototype or its tests.
Record event transcripts and upstream symbol/test names for each translated
scenario. Keep required licensing notices with translated tests.

## Adaptation checks

- Mutate the original nested Intent after recursive admission; queued input
  remains the snapshot. Repeat for recursive Labels and Messages retained by
  reducers. Mutating initial State, `getState` output or one observer's copy
  cannot affect another observer or the committed model.
- A reducer mutates its detached input then throws: prior committed State is
  intact. Snapshot failure before commit does not partially commit.
- Reject State-observer admission during replay and ordinary delivery.
- Fault injection in reducer, Executor, observers, snapshot, diagnostics and
  cleanup: admission stops, queue draining terminates, cleanup/completion occur
  once, no retry, no raw payload diagnostic, and another Store remains usable.
- Dispose inside an Executor or Label callback: new admission fails immediately,
  remaining notifications and queued values are discarded under the terminal
  adaptation; completion/cleanup follow the exact finalization order below.
- Require/import with `vim` absent and host/domain/process modules unavailable;
  assert zero native setup, filesystem/network access or feature callbacks.
- Independently construct multiple Stores; no cross-Store queues or authority.

Use native Lua tests for pure-Lua mechanics. Preserve Rust ownership/tests for
domain state machines; no Python duplicate runtime implementation.

## Approved golden transcripts

These are approved test oracles; see verification for executed results. `S` and `L` denote
State/Label observers; `C` is `executor.dispose`; `F(code)` is `onFault`.
Initial replay/setup is omitted unless named. A recorded `throw` is an injected
callback exception caught by core. Every transcript is for a fresh Store.
The terminal transcripts specify Tessera adaptations, not upstream equivalence.

### 1. Initial replay fault

`states(S, S.complete)` on an idle active Store; S throws on initial State:

```text
S.next(initial), throw
F(state_observer_failed)
S.complete
C
states returns unsubscribe-function
status = faulted
unsubscribe returns zero values; dispose returns zero values
```

No Executor call occurs. A later `states(T, T.complete)` records only
`T.complete` before returning its unsubscribe function. If initial replay's
snapshot throws instead, omit `S.next`, use `F(snapshot_failed)`, and retain
the completion/cleanup sequence.

### 2. Admitted Intent/Labels discarded on observer fault

Executor I1 queues I2, then publishes L1. L observer A queues L2 using the
Executor's retained context callback and throws. B is a second Label observer.
One State observer S is registered:

```text
I1.begin
accept(I2) -> true
A.next(L1)
publishLabel(L2) -> true
A.throw
publishLabel(L1) -> true
I1.end
F(label_observer_failed)
S.complete, A.complete, B.complete, C
accept(I1) -> true
```

Never execute I2, notify B of L1, or notify anybody of L2. The outer `accept`
returns true despite the synchronous fault. A subsequent `accept` returns
`false, faulted`. Status and queues of another Store are unchanged.

### 3. Disposal inside Executor; terminal-window subscription

Executor I1 disposes, subscribes T to State, attempts publication, then throws.
S/A are existing State/Label subscriptions:

```text
I1.begin
dispose -> zero values; status = disposed
states(T, T.complete) -> unsubscribe-function
publishLabel(L1) -> false, disposed
I1.throw
S.complete, A.complete, C, T.complete
accept(I1) -> true; status = disposed
```

No T replay, no F callback, and no disposed→faulted transition. If T unsubscribes
before I1 unwinds, omit T.complete. If disposal occurs inside A.next instead,
skip all remaining Label observers and discard already queued Labels.

### 4. Commit versus admission returns

```text
I.begin
dispatch(M) commits S1
S.next(S1), throw
dispatch(M) -> true
getState -> detached S1
I.end
F(state_observer_failed), S.complete, C
accept(I) -> true
```

Separate case: reducer throws before commit → `dispatch(M)` returns
`false, reducer_failed`, prior State remains, outer accepted Intent still
returns true; terminal callbacks use `F(reducer_failed)`. Invalid reducer
output substitutes `invalid_reducer_result`.

### 5. Rejections, failed snapshots and reads

```text
accept(non-table) -> false, invalid_intent; status = active
states(non-function) -> nil, invalid_callback; status = active
accept(valid-root with snapshot returning nil)
F(snapshot_rejected), existing completions, C
accept returns false, snapshot_rejected; status = faulted
getState with throwing snapshot -> nil, snapshot_failed
```

The last terminal read causes no new F/completion/C. In a fresh active Store,
the same throwing read first finalizes with `F(snapshot_failed)`, completions,
C, then returns `nil, snapshot_failed`. In failed construction, snapshot
rejection/throw raises only `snapshot_rejected`/`snapshot_failed`; no F or C.
Invalid construction options and initial root State raise `invalid_options`
and `invalid_initial_state` respectively. Snapshot same-Store reentry throws
`snapshot_reentry` internally; if uncaught by the hook, the boundary reports
`snapshot_failed`.

### 6. Nonfatal State-observer reentry and cross-Store isolation

Inside Store A's State observer, including initial replay:

```text
A.accept(I) -> false, state_observer_reentry
A.ctx.dispatch(M) -> false, state_observer_reentry
A.ctx.publishLabel(L) -> false, state_observer_reentry
B.accept(I) -> true; B.Executor runs synchronously
A.status = active; B.status = active
```

No F callback. A later fault in A must not complete B's subscriptions, invoke
B's cleanup, discard B's queued work or block B's later admissions. If A was
already disposed inside that observer, its subsequent admission returns
`false, disposed` instead (terminal check takes precedence).

### 7. Throwing finalization callbacks and same-Store reentry

Start with State observers S1/S2 and Label observer A; trigger an Executor fault.
F creates late State subscription T. S1.complete creates late Label subscription
U. C creates late State subscription V:

```text
F(executor_failed):
  accept -> false, faulted; dispose -> zero values
  states(T) returns unsubscribe-function; throw
S1.complete: labels(U) returns unsubscribe-function; throw
S2.complete
A.complete
C: states(V) returns unsubscribe-function; throw
T.complete (throws), U.complete, V.complete
outer accept -> true; status = faulted
```

Every named callback runs once; none of the throws repeats F or C. Repeated
dispose/unsubscribe calls return zero values. Later terminal subscriptions
complete synchronously, without replay, using the nonrecursive late FIFO.

### 8. Subject control events at the terminal boundary

During A.next(L1), queue a normal subscription B, then unsubscribe B, queue L2,
and dispose. Existing observer D has not yet received L1:

```text
A.next(L1)
labels(B) -> unsubscribe-function
unsubscribe(B) -> zero values
publishLabel(L2) -> true
dispose -> zero values
A returns
existing State completions, A.complete, D.complete, C
```

B receives neither a value nor completion: the pre-latch subscribe/unsubscribe
events apply FIFO before completion. D receives no L1; nobody receives L2.
Without B's unsubscribe, B.complete follows D.complete in Label registration
order, before C. A new post-latch subscription instead completes after C.

## Composition and evidence after implementation

Run standalone Lua and the selected Neovim/LuaJIT environments; record exact
interpreter versions and commands. Then consumers test host-free operation,
missing/API-mismatched dependency, no actionable UI or work on load failure,
unchanged persisted state and isolated Store faults.

Parent-owned real editor tests retain pointer input, textlock, source identity,
Files/return navigation, reader position and narrow layout checks. Pure tests
cannot certify those, live delivery or physical-phone behavior.

Record exact source identities, results and separate independent review findings.
For an uncommitted candidate, use a complete file/checksum manifest and say
uncommitted. Only record a tested commit after that commit actually exists.
