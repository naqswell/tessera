# Reader MVI implementation review

Implementation-side review and offline evidence, 2026-12-11. This is not
independent approval or live-cutover evidence.

## Separate code inspection

Inspected Store admission/commit boundaries, resource ownership, request
supersession, source binding, cancellation, disposal, pagination/history,
snapshot fidelity, command gating and host handoff. Material findings and fixes:

1. Cancellation originally repainted between Search cancellation and prompt
   ownership. That could transfer chrome while the prompt was opening. Suppress
   this cancellation-only paint; the existing registration deferral test passes.
2. Invalid numeric response fields could reach the Store hook and cause a terminal
   schema fault. Validate the bounded result projection before dispatch and report
   an ordinary request error, retaining committed query/page/history; covered by
   the negative-offset regression.
3. Direct draft/issue shortcuts could bypass the visible terminal-action gate.
   Draft now uses the guarded action, and issue activation checks dependency,
   Store lifecycle and current panel identity before accepting an Intent.
4. API 1 dispatch/admission can return true after an observer faults. Execution
   explicitly checks lifecycle before launching a process; the feature regression
   injects an observer fault and verifies true admission, committed loading State,
   zero process starts and subsequent `false, "faulted"`.

No Git mutation is part of this reader lifecycle. Existing immutable snapshot
publication is reused; response stdout is passed unchanged to that boundary.
Frozen commands/environment/root and native contexts remain adapter-owned.
Disposal revokes callbacks and kills pending processes without changing source
identity or invoking navigation. No delivery acceptance is inferred from Store
admission or rendering.

## Verification

Run with an explicitly selected API 1 source checkout in `TESSERA_UI_CORE`:

- `sh tests/run.sh`: all seven existing suites plus `reader_store` and
  `core_dependency` passed.
- `sh tests/run.sh host_registration`: passed using explicitly selected existing
  host config/dependencies, isolated XDG state and mocked subprocesses. Both load
  orders, userdata contexts, late handoff, navigation de-duplication, desktop and
  35-column Files/Jira return, disabled projects and stale contexts are covered.
- `sh tests/run.sh binary`: passed using the parent-owned harness and existing
  real access binary with explicit offline fixtures. Attached-grid mouse,
  profiles, complete context, immutable snapshots, original content identity,
  fixed chrome and 35×24 capacity passed. The wrapper requires an explicit Jira
  checkout and does not edit the parent harness.

The core manifest hash matched the approved value. No core/host/Review/Rust
implementation was edited for this slice; no installation, live Jira/provider
operation, Rex change or commit was performed. Independent review remains the
next gate. Existing parent installation/composition scripts require owner-managed
dependency selection before any later cutover.
