# Fixed-panel MVI pilot — source-audited proposal

**Status: pilot independently approved; migrated to separately approved UI Core
API 1, independently migration-reviewed and parent pointer-verified at
35/80/120 columns (`mvi-acceptance-run.EQD4XJ`, stable manifests, exit 0).**
The historical pilot semantics
below are superseded at the shared-core boundary by
[the integration contract](ui-core-integration.md), particularly terminal
notification, admission return values and equal-State publication.
This revision supersedes the withdrawn universal
FIFO/queued-Msg/queued-publication proposal. Neither `attach_panel` v1 nor the
registry/context/readiness contract changes.

## Pinned upstream evidence

Semantic reference: Arkadii Ivanov's MVIKotlin commit
`3a2f0943e6fde9dc6afb8c474f22d90f720522d5`. Its [version catalog][versions] declares
**4.4.0**; this identifies the audited tree, not a claim about the latest release.
The source and tests were read, not inferred from framework terminology.

| Source | Relevant behavior |
| --- | --- |
| [Executor.Callbacks][executor] | `onMessage` guarantees new State immediately available on return |
| [DefaultStore][store] | `onMessage` calls reducer/changeState synchronously; `onLabel` calls its own label subject directly |
| [PublishSubject][publish] / [Subject][subject] | Labels are subject notifications, not reducer input or historical State |
| [BaseSubject][base] / [Serializer][serializer] | Each subject serializes its own subscribe/next/unsubscribe/complete events; recursive emissions append and drain after the current notification |
| [BehaviorSubject][behavior] | Holds current value, updates it before notification, emits current value to a new subscriber |
| [StoreGenericTests][store-tests] | Immediate Executor reads after dispatch; Label-observer Intent executes after the current Intent returns |
| [BaseSubjectTest][subject-tests] / [BehaviorSubjectTest][behavior-tests] | Nonrecursive ordered notification, unsubscribe/completion behavior, current-State replay |

**There is no single upstream Intent/Msg/effect/Label queue.** Subject-level
serialization must not be confused with delayed reducer dispatch.

## Scope and ownership

Implement the approach in native Lua, without Kotlin or a Rust UI helper:

**Intent → Executor → Msg → pure Reducer → State**

The initial pilot is host-owned fixed-panel interaction only. The Store remains
host-private; no shared package, whole-app rewrite, standalone fallback framework
or mandatory host dependency for Jira/Review. Generalizing it to a second package
requires an extraction/ownership review. Existing Rust runtimes retain domain
validation, persistence, processes, protocols and delivery.

State is small plain interaction data: selected control ID, press token,
attachment lifetime, presentation revision/epoch, geometry/tab epoch, lifecycle,
pending navigation request ID and observed selected view. Reducers return
**State only**, not an Elm-style effect list. Prior State and Msg inputs are not
mutated; unchanged observations are no-ops.

Windows, buffers, text cursor/view, owner handles, callbacks and recognized source
contexts remain authoritative native adapter resources. State may hold private
resource IDs, never the resource objects. Native resources are not deep-copied,
serialized or replayed. Lifetime, presentation, geometry and request tokens are
distinct. Display text is not an action identity.

## Corrected Store semantics

### Intent admission

`accept(Intent)` uses its own synchronous, nonrecursive serializer. When idle,
it invokes the Executor before returning. A nested `accept` appends another
Intent; that Intent executes after the current Executor invocation returns.
Native/UI admission must happen outside textlock.

This serializer does **not** queue the current Executor's Msgs or ordinary Label
publication. There is no global effect/publication queue and no second queue
framework introduced to make all operations look alike.

### Private Msg dispatch

`dispatch(Msg)` synchronously invokes the pure Reducer and commits State.
The Executor can read the updated State immediately in the **same invocation**
after dispatch returns. A Msg does not implicitly publish an outward Label.

The pilot's State observers are presentation-only and cannot recursively produce
Msgs, Intents or Labels. This is an explicit Tessera restriction, not a general
claim that upstream permits no re-entrant State work. Upstream's BehaviorSubject
has its own notification serializer; a recursively dispatched Msg from an active
State observer is a separate edge case, not justification for queueing every Msg.
The prototype rejects that observer behavior instead of emulating it.

### Public Label publication

The Executor explicitly calls `publish(Label)` for outward navigation requests,
one-time notifications and inter-module events. A Label is neither a display
label nor a Msg, and is not automatically fed into the Reducer.

Ordinary publication directly invokes the Label subject: current observers run
**before `publish` returns**. Recursive Label publication appends to that
subject's FIFO and does not recursively invoke its observers. Labels have no
historical replay; State subscriptions receive current State.

Subscription, next, unsubscribe and completion follow **subject event order**:

- During L1, subscribe B then publish L2: B receives L2.
- During L1, publish L2 then subscribe B: B does not receive L2.
- Unsubscribe or complete during a traversal does not promise to interrupt the
  remaining observers in that traversal.

Do not capture a subscriber set at `publish` invocation or claim immediate
interruption of in-flight observers. Each emission is an in-process notification,
not an exactly-once external-delivery guarantee.

## Navigation coordinator

Bind exactly **one executing navigation coordinator** before initialization can
emit Labels. Diagnostic observation receives sanitized trace metadata, not a
second independently executing navigation consumer.

The Executor first synchronously dispatches a pending-navigation Msg, then
publishes `NavigationRequested(origin_ref_id, request_id)`. The coordinator sees
committed pending State. IDs resolve to adapter resources; no native context or
destination is copied into State or the trace.

The coordinator handles the request through the existing validated native-effect
adapter. There is **no duplicate direct navigation alongside the Label**.
The completion enters through `accept(ResultIntent)`, so a result sent from the
Label observer waits until the current Intent returns. The Executor then
dispatches a private result Msg. Only observed success updates selected-view
State, after matching the still-authorized request, lifetime and presentation.
Publishing the request alone never marks a view selected.

Consumer lifetime/request authority is separate from subject subscription
ordering. A replacement consumer may receive a Label according to upstream
event order, but cannot execute a request whose native/coordinator authority was
revoked. Dispose unsubscribes/completes the lifecycle, revokes authority
immediately and prevents new execution, while an already-running observer must
still check authority after every callback-capable native step.

Critical errors, confirmations and delivery receipts belong in State or the
existing Rust runtime as appropriate, never solely in ephemeral Labels. There
is no startup backlog, historical Label replay or retry of external delivery.

## Explicit Neovim adaptations

These are native integration policies, **not upstream Store guarantees**:

1. **Capture versus admission.** An expression mapping only captures an immutable
   input envelope and returns an ordered `<Cmd>`. It must not call normal
   `Store:accept`, dispatch, publish, a reducer, Executor or native effect under
   textlock, even if idle. Any capture helper is explicitly non-draining. The
   command admits outside textlock, preserving press/release order and captured
   coordinates rather than rereading a later event. Never replace this with
   blanket `vim.schedule` or native callbacks inside `nvim_win_call` under textlock.
2. **Immediate public-boundary revocation.** `handle:update` keeps synchronous
   validation/acceptance and invalidates old input immediately. If a resulting
   `PresentationChanged` Intent is re-entrant, that **Intent** may wait; its Msg
   will commit synchronously when dispatched. Native effects check both current
   State and the immediate boundary authority. Dispose likewise revokes before
   cleanup; stale handles never affect a replacement.
3. **Per-native-step guards.** After every native operation capable of invoking
   external callbacks/autocmds, revalidate lifetime, immediate presentation
   authority and native identity before the next authority-dependent step.
   Check after source/focus restoration and immediately before a module callback.
   Re-entrant update/dispose aborts a running effect even if its corresponding
   Intent has not executed yet. Release scoped guards on every abort.
4. **Synchronous ownership transaction.** Exclusive chrome handoff stays
   synchronous: no yield, unrelated focus change or intermediate redraw.
   Preserve original source/content/view, invalidate input and settle with
   exactly one chrome owner. The native adapter owns explicit rollback on
   attach/update failure; there is no generic Store transactional rollback.
5. **Deferred native work.** Schedule only inherently asynchronous work or work
   requiring a later allowed native boundary. Completion carries scoped lifetime,
   context and request authority, re-entering via Intent. Cancellation is per
   effect: revoking UI interest never kills or retries a submitted send.
6. **Paint and failure policy.** Coalesce paint only, never user actions. State
   subscribers may mark presentation dirty, not refresh modules or execute
   operations. Reducer failure preserves prior committed State and fault-stops
   execution. Effect failure releases guards and produces a scoped failure Msg
   or adapter reconciliation without auto-retry. Owned cleanup is idempotent
   and runs once at an allowed native boundary.

The prototype protects prior committed State on reducer failure by copying only
the small plain interaction State, never native resources. Its protected callback
handling/guard cleanup, fault-stop policy and presentation-observer restrictions
are adaptations; it does not claim byte-for-byte upstream exception semantics.

## Diagnostics and packaging

Tracing is opt-in, bounded, in-memory and cleared on dispose. Store only fixed
event categories/error codes and private numeric sequence IDs. No raw exceptions,
State, Msg/Label payloads, paths, labels, excerpts, credentials, callbacks or
native contexts. No persistence or effect replay.

`lua/panel_chrome.lua` imports the host-private `panel_interaction` feature and
constructs its Store through the explicitly selected `tessera_ui_core` API 1.
`agent_ui.lua` expression mappings capture immutable envelopes and return ordered
commands calling `panel_chrome.admit`. The Store owns selected control, press,
menu and invalidation State; adapter resources retain native snapshots and callbacks.
One Label coordinator performs Files/retained-module navigation and submits a
result Intent, followed by a synchronous result Msg. Public attachment and
registry APIs remain unchanged.

The separately approved generic core has replaced the host's duplicated Store.
It must be explicitly selected; no installation is performed by the host.
The feature Lua implementation follows
the cited upstream semantics; no Kotlin files were vendored. Extraction must
review semantic translations for Apache-2.0 attribution rather than assume
MIT-only provenance.

### Runtime verification handoff

Twelve checks passed in isolated XDG: `panel_interaction`, `panel_mvi`,
`panel_chrome`, `module_registry`, `module_registry_ui`, `module_late_host`,
`native_panel`, `jira_entry`, `mouse`, `file_return`, `review_ui`, `layout_state`
(each named `tests/check_<name>.lua`).

Offline actual-plugin fixtures also passed: Jira `host_registration.lua` in both
load orders and Review `check_real_host.lua` in 16 capability/load-order
combinations. These are fixture composition results, not live provider evidence.

The implementation self-review identified and addressed immediate presentation
revocation during focus callbacks, cleanup after an executing Intent, stale
navigation across attachment lifetimes, resize/tab invalidation, and paint-failure
admission. `check_panel_mvi.lua` covers idle capture without Store admission,
ordered captured press/release, focus-autocmd update/dispose, callback failure,
owned cleanup and old coordinator/Label rejection. The existing chrome suite
covers geometry, hidden updates and stale/disabled actions.

Independent runtime code review and the parent's external stable-snapshot,
actual-pointer Files → visible General/Jira return harness remain acceptance
gates. No live Rex/browser or physical-phone success is claimed.

### Independent runtime review corrections

The first integrated code review required two native re-entrancy corrections:

- Paint cached desired lines/targets before applying buffer text. An `OptionSet`
  update with identical replacement text could abort the first write and make
  the next paint incorrectly skip it. Applied caches now commit only after
  successful native painting; interrupted writes invalidate the line cache.
  Temporary `modifiable` changes are restored on abort for the owned buffer.
- Implicit detach could begin deferred retirement after attach's initial check,
  allowing a replacement before old cleanup restored window metadata.
  Attach now rechecks retirement and ownership after detach. Cleanup checks a
  private window-owner identity before restoring role or winbar metadata.

`check_panel_mvi.lua` now exercises both actual native callback boundaries:
Run → Changed with a one-shot `OptionSet` accepting the same Changed replacement,
and release-focus `WinEnter` replacing the content buffer and attempting attach
while the old Executor unwinds. The latter must refuse attachment, then allow
retry after cleanup with the replacement role and chrome association intact.
After these corrections, six focused/affected checks passed in isolated XDG:
`panel_interaction`, `panel_mvi`, `panel_chrome`, `module_late_host`,
`module_registry_ui`, and `native_panel`.
These corrections require independent re-review; shared-core extraction remains
gated on that approval and the parent's external pointer acceptance.

## Review and acceptance gates

The corrected architecture and prototype passed independent review before
runtime integration. Review the completed implementation separately from
automated test results before extraction or live verification.

- Reducer nonmutation, State-only returns, unchanged-observation no-ops, stale
  press after revision/geometry/tab/detach/re-attach, disabled menu actions.
- Msg dispatch immediately readable inside the same Executor; Msg alone emits
  no Label; pending navigation State visible before its Label.
- Ordinary observer runs before publish returns; recursive Labels are FIFO and
  nonrecursive; Label-observer Intent executes after the current Intent returns.
- Both subscription order examples above, serialized unsubscribe/completion,
  current-State replay, no historical Label replay, and observer lifecycle.
- Native consumer request/lifetime checks, no duplicate navigation and only
  authorized observed completion updating selected-view State.
- Idle expression capture executes **zero Store/reducer/Executor/Label/native
  effects**; ordered commands admit press before release outside textlock.
- Source/focus-restoration autocmds update/dispose: the old module callback never
  runs, even before the re-entrant Intent executes; scoped guards are released.
- Fault-stop preserves prior State; effect errors release guards; disposal owns
  cleanup once; injected chrome handoff failure rolls back without fetch/focus.
- Real pointer tests begin in content at 35×24 and 80-column/wide Mobile:
  Files → retained module preserves exact source, content/window/buffer,
  cursor/view and operation count. Check E565/ErrorMsg, actual reading rows,
  visible borders, background updates, keyboard routing and native re-entrancy.
- Bounded sanitized trace cleared on dispose; no raw payload or effect replay.
  Existing registry and legacy Review checks continue to pass.

Parent-owned real Jira/Review composition and physical-phone verification remain
separate gates; synthetic tests do not establish delivery or rendered live UI.

[versions]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/deps.versions.toml
[executor]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/store/Executor.kt
[store]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin-main/src/commonMain/kotlin/com/arkivanov/mvikotlin/main/store/DefaultStore.kt
[publish]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/PublishSubject.kt
[subject]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/Subject.kt
[base]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubject.kt
[serializer]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/Serializer.kt
[behavior]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubject.kt
[store-tests]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin-test-internal/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/test/internal/StoreGenericTests.kt
[subject-tests]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubjectTest.kt
[behavior-tests]: https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubjectTest.kt
