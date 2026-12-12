# Incremental MVIKotlin-style UI migration

Status: shared core, host migration and Jira reader-state migration independently
approved; Review reader-lifecycle migration in progress.

## Decision

Adopt explicit UI state transitions and effects inspired by MVIKotlin.
This does not introduce Kotlin, a JVM dependency or a rewrite of the native
runtime. Keep existing plugin registration and panel attachment contracts.

Migrate in stages:

1. Complete coherent fixes and plugin integration milestones already underway.
2. Review and implement a bounded host fixed-navigation pilot.
3. Independently review the pilot and verify real attached-editor input.
4. Apply the proven approach to Jira request/navigation presentation.
5. Apply it to Review reader/form presentation and lifecycle.

Each implementation stage needs separate review and combined tests before
switching the working integration.

## Boundaries

- Lua owns UI intents, observed messages, reducers, presentation and native
  editor effect adapters.
- Rust retains domain validation, identity, persistence, delivery and
  concurrency rules.
- Neovim remains authoritative for actual windows, buffers, cursor and focus.
- Issued source-context objects remain opaque validated references. They must
  not be serialized or reconstructed as ordinary model data.
- Standalone plugins must remain usable without the Tessera host. Shared Store
  machinery will use the explicitly approved `tessera-ui-core` dependency,
  independently installable from the host and the Rust runtimes.

## Approved shared-core packaging

The user approved extracting one independently installable `tessera-ui-core`
module after the integrated host pilot passes review. The source checkout will
be a sibling of the existing modules, not a private host import.

The core owns generic Store construction, synchronous private Message dispatch,
Intent and Label serialization, subscriptions and lifecycle. Feature reducers,
native editor operations, plugin registration, source capabilities and Rust
domain rules remain outside it. Loading the package creates no commands,
autocommands, mappings, services or configuration.

Use Store API version 1 and a separately versioned core package. Compose against
one exact tested core revision; the upstream reference commit is semantic
provenance, not the package version. Inspect provenance and retain applicable
licenses and notices for extracted or adapted code and tests.

The dependency must be selected explicitly through the existing plugin manager
or an existing source checkout. Do not implicitly clone/install it, fall back
to a private host implementation, or ship an alternative Store when it is
missing. Missing or incompatible API support disables the dependent feature
with a clear diagnostic before it registers actionable UI or starts work.
Persisted Review/Jira state remains untouched.

Sequence: approve the integrated pilot, extract and review the pure Lua core,
move the host onto it, migrate Jira reader request state, then Review reader
lifecycle. Independently review and compose each step, including operation
without the host and failure of one Store without affecting other Stores.

## Pilot constraints

Use a small state model for fixed-control selection, pressed interaction,
attachment generation, presentation revision and geometry invalidation.
Separate requested navigation from observed successful navigation.

Reducers do not call editor APIs, launch processes or mutate previously
published model tables. Native effects validate identity at execution time.
Preserve ordered mouse press/release outside expression textlock; scheduling
every action is not a valid substitute.

Preserve synchronous chrome ownership transfer and rollback. Closing a UI may
invalidate callbacks without cancelling an already-submitted delivery.
Coalesce replaceable painting, never user actions.

## Source-based semantic correction

The reference is Arkadii Ivanov's MVIKotlin at commit
`3a2f0943e6fde9dc6afb8c474f22d90f720522d5`, including `DefaultStore`,
`Executor.Callbacks`, `BaseSubject`, `BehaviorSubject`, `Serializer` and their
tests.

An earlier proposed universal FIFO for intents, messages, effects and Labels
was not faithful to that implementation. Its architecture approval was
withdrawn; do not integrate that design.

- Private Message dispatch synchronously reduces State in the normal Executor
  path. The Executor can immediately read the updated State.
- Intents and Labels use separate synchronous subject serialization.
- Ordinary Label delivery can finish before publication returns; recursive
  publication to the same subject is serialized.
- Subscription and unsubscription follow subject event ordering, not an
  invented emission-time subscriber snapshot.
- State subscriptions receive the current value. Labels have no historical
  replay.
- Keep pilot State subscribers presentation-only; do not recursively dispatch
  Messages from State observers.

The navigation Executor dispatches pending state before publishing its outward
Label. The coordinator observes that state and returns the result through an
Intent. Neither publication nor button selection establishes navigation success.

Neovim textlock admission, native-operation revalidation, immediate authority
revocation, failure containment and paint coalescing are Tessera adapter
policies, not claims about upstream Store semantics.

## Pilot review evidence

Independent review compared the corrected host `panel_interaction.lua` and its
test against the pinned upstream implementation. The isolated prototype test
passed synchronous Message commit, separate serializers, nested Intent
ordering, Label delivery, subscription ordering, replay rules and adapted
failure cleanup.

This approval covers the private prototype and design. It does not establish
runtime panel integration, native input ordering, navigation success, physical
phone behavior or full MVIKotlin compatibility.

Before completing the pilot, independently review the integrated code and run
actual-host fixture input from content focus. Exercise both Files and the
visible return navigation using pointer input, preserving reader identity,
position and source without another fetch. Direct registry dispatch is not a
substitute for the return-button check.

The parent subsequently ran the external actual-host/Jira pointer harness on
a stable source snapshot. It passed explicit Mobile at 35×24, 80×24 and
120×24, including content-focused Files and visible-menu Jira return,
preserved source/view identities, no navigation refetch, and stale-input
guards. Transport was synthetic and isolated. This establishes native UI
composition for that snapshot, not Store semantic certification, live
delivery or physical-phone acceptance. Independent integrated-runtime review
remains required before shared-core extraction.

Independent integrated review subsequently found two native adapter defects:
an aborted re-entrant paint could leave old visible text with new action
metadata, and deferred retirement could restore old window metadata over a
replacement attachment. The Store semantics passed the review, but these
adapter findings block pilot approval and shared-core extraction. Fixes need
dedicated native regressions, independent re-review and renewed stable-snapshot
pointer acceptance.

Both adapter findings were fixed and independently rechecked on a fresh source
copy. The original paint reproduction passed; the retirement reproduction
passed with refusal during retirement followed by successful retry. Store,
integrated MVI and chrome suites also passed independently. Integrated-pilot
code review is approved. The parent is rerunning external pointer acceptance;
the shared core's separate exact-API review remains an extraction gate.

The post-fix external pointer rerun passed on stable sources at 35×24, 80×24
and 120×24 Mobile. This closes the pilot's isolated pointer-composition gate.
A fresh Rex test editor was launched with the reviewed integrated host.
Shared-core implementation still requires its independent exact-API approval.

The exact Store API 1 subsequently passed independent follow-up review.
Terminal ordering, diagnostics, return values and eight golden transcripts
are explicit; source-derived semantics and Tessera adaptations are distinguished.
Both implementation gates are now satisfied. Shared-core implementation is
assigned, but its code, downstream migration and composition remain subject
to testing and independent review. Package version 0.1.0 is not a published
release.

Independent core implementation review passed all 28 cases under LuaJIT and
isolated Neovim, import isolation, the example and all 19 source-manifest
entries. An additional assertion audit found no swallowed comparison failures.
No PUC-Lua executable was available; that runtime remains unverified.

The approved uncommitted candidate's manifest SHA-256 is
`1c996f66ee6be3ede7aeb1e843c9fac6ac36fe2d6da26b5bffc58ef151293970`.
This identifies reviewed source evidence, not a release. Host migration is now
assigned; consumer composition and independent migration review remain required
before completing that stage.

Host migration subsequently passed independent code review and focused
dependency, Store, native MVI, chrome and registry checks. The duplicate
generic Store is removed; the approved core manifest is unchanged.

External pointer composition with explicit core selection passed on stable
host/Jira/core sources at 35×24, 80×24 and 120×24 Mobile. The run retained
fifteen reading rows, preserved source/view identity and made no navigation
refetch. Missing-core preflight rejected startup with exit code 2. These are
isolated fixture results, not an installation or physical-device claim.

The next assigned slice is Jira reader request/search/navigation state.
Review reader-state migration remains a subsequent stage.

Jira reader migration subsequently passed independent review: nine default
suites, actual-host composition in both load orders, real-access-binary offline
composition and core-manifest verification. Additional failure tests confirmed
previous-route preservation after snapshot-save failure and once-only request
cancellation, late-result rejection and usable Close after terminal snapshot
failure. This does not certify live service or physical-device behavior.

The next assigned Review slice covers reader interaction and attachment
lifecycle, not Rust-owned draft persistence or delivery. Exact patch anchors,
frozen source contexts, conditional runtime mutations and ongoing submitted
sends must remain intact.

Review's reader-lifecycle slice passed independent code review and eight plugin
suites, including isolated host and Diffview composition. Additional fault
injection verified terminal cleanup, peer-reader isolation and handoff rollback.

Subsequent external pointer acceptance blocked cutover on stable sources at
35/80/120×24: Refresh ceased responding to pointer and keyboard activation after
Files and visible Last Turn return; Refresh introduced a winbar row; disposal
recorded E216 with attribution still unresolved. Source/view/patch-anchor
retention and no-fetch return passed. Jira's corresponding external rerun passed.
These findings require attribution, regression fixes and renewed independent
acceptance; the earlier code-review approval does not close this integration
gate.

Optional diagnostics use a bounded in-memory transition trace, disabled by
default. Record event categories and rejection reasons rather than private
payloads. Replay tests pure transitions with fixture effects; it must not resend
messages or repeat external mutations.

## Shared presentation completion

The host design pilot and the independent `tessera-nvim-presentation` API 1
package are independently approved. The host now delegates rendering instead of
keeping a copied implementation. Jira and Review consume the same package
through an explicit `presentation = { enabled = true }` option; unselected
plugins keep their current independent chrome, and selected-but-missing or
incompatible packages fail only that presentation activation. Package setup
creates standard `TesseraUI*` defaults only, preserving user overrides; UI Core
remains presentation-free.

Migration-specific evidence in this repository:

- `nvim/tests/check_presentation_dependency.lua` rejects missing/wrong API
  packages before a reader or process starts and then recovers with the real
  kit.
- `check_standalone.lua` runs both with and without the explicitly selected kit.
- Jira's `tests/presentation_dependency.lua` and kit-enabled `mobile_ui` cover
  the equivalent standalone path; both plugin suites pass with and without the
  package.
- The gallery's strict target matrix was rerun against the migrated host and
  explicit kit: 640 assertions, zero failures/UNBOUND/unexpected errors, six
  copied trees fingerprint-stable, 17 Desktop / 13 Mobile reading rows at 24
  rows. A kit-less run fails the migrated paint/status assertions as expected,
  which demonstrates the matrix is not weakened.
- Final composed pointer acceptance passed all five surfaces on fresh stable
  copies: Mobile 35/80/120 Review/Jira, Desktop 35/80 Review, Desktop 35/80
  Jira, and the presentation fixture. Desktop 35 Drafts retained
  20/15/height 18; Last Turn retained 30/25/col 3; Refresh pointer/keyboard
  counts remained 4→5→6→7 with zero errors. Snapshot and six source trees were
  stable before/after (`c3f2be6d…`); processes were cleaned up.
- The separate actual-host comparison suite passed after updating its stale
  history expectations: exact v1 history entries and certified v2 root entries
  produce transport plus new-side anchors, while missing/malformed/combined
  entries fail closed without an ordinary-file form. Staged review keeps browser
  submission disabled with a visible reason and no request, while exact staged
  anchors and patch transport work. Evidence
  `review-acceptance-run.CG0zbK` with stable fingerprints.
- Independent final code review approved the host presentation migration, both
  plugin consumers, staged browser-error policy/lease consistency and Review's
  synchronous retained-view restore. The updated `check_host_comparison` is
  green; no stale expectation remains. A visible Rex test composition rendered
  the live Jira list and Actions menu through the shared kit.
- Back/Close consistency then passed composed acceptance on Mobile 35/80/120 and
  Desktop 35/80: Jira Back inside an issue and Close at the list root, plus
  Review Close for Drafts/Last Turn, all occupied the primary slot and returned
  with selection/view/source preserved. Narrow 20-cell Desktop chrome omits the
  redundant Actions control so the critical action is never overflow-only;
  More remains reachable. Stable snapshot `9fca1f19…`. Dedupe/fault follow-up
  `pilot-final-druqhxpb` then passed with exactly one primary status target, one
  Close label in More for modules that publish Close, retention of `Close panel`
  for modules without it, and readonly Back during host-attached faults; stable
  snapshot `babe9c88…`.
- Runtime navigation then moved to `≡ [Files|←] <module> ×` with no `More`
  button and no Back/Close in the action band; Back/Close menu entries keep
  text plus icon prefixes. Host tests were migrated to target ids and the
  external matrix `pilot-final-e24o2mmt` plus `review-acceptance-run.837afQ`
  passed on Mobile 35/80/120 and Desktop 35/80 with stable sources.

These are consumer boundary checks, not physical contrast, phone or live
delivery acceptance. Independent consumer review and composed pointer
acceptance remain gates for the final cutover.

## Retained return view

Composed pointer acceptance found a narrow Desktop (35×24) Drafts return where
Neovim's scrolloff correction moved the reader cursor 20→17 on window entry,
while topline and final height stayed intact. This predates the presentation
kit. Exact retained focus now saves the reader view and synchronously restores
it after `nvim_set_current_win`, before any menu or reader action; the
registration regression covers a short retained window with the cursor inside
the scrolloff margin. Final acceptance requires the same 20/15/18 evidence at
Desktop 35 plus unchanged Desktop 80 and Mobile results.

## Acceptance

Test transition non-mutation, stale presses and menu completions after redraw,
resize, tab changes and disposal. Retain actual-editor tests for textlock,
input ordering, source identity, Files/module return, reading position and
35-column layout capacity. Reducer tests alone cannot certify native behavior.

References:

- https://arkivanov.github.io/MVIKotlin/store/
- https://guide.elm-lang.org/architecture/
