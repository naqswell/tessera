# Requirements

Status: module ownership and exact API 1 approved; implementation awaits
independent code review before host migration.

1. Provide one explicitly selected independent pure-Lua dependency. No optional
   shared-core/else-bundled Store, private-host import or automatic installation.
2. Construct from explicit initial State, reducer and per-Store Executor. Import
   has no side effects; construction performs no feature execution.
3. Preserve synchronous Message commit and immediate Executor State reads.
   Messages alone publish no Labels.
4. Serialize Intents and Labels separately. Preserve subject ordering for
   subscription, notification, unsubscription and completion; do not freeze an
   emission-time subscriber snapshot.
5. Replay current State on active subscription; never replay past Labels.
6. Keep reducer inputs, committed State and published payloads protected according
   to a reviewed small-model ownership contract. No generic deep-copy facility.
7. Make subscription disposal and Store disposal idempotent. Close admission
   immediately on disposal/fault; do not claim interruption of an already-running
   observer or rollback of external operations.
8. Contain faults per Store and retain the last committed State. Verify the
   approved exact callback, completion and cleanup semantics with regression tests.
9. Keep native capabilities and large source/patch content in adapters. Core
   never imports or reimplements native resource validation or Rust domain logic.
10. Load and test without Neovim or host modules. Keep consumer-owned editor,
    pointer, textlock, navigation and source-identity tests separate.
11. Verify API compatibility before a dependent feature registers actionable UI
    or starts work. Missing/incompatible core produces a clear diagnostic and
    leaves persisted state untouched; unrelated features remain usable.
12. Version package 0.1.0/API 1 separately. Record an exact tested core revision
    only after source and tests exist. For uncommitted source, record checksums
    and explicitly mark it uncommitted rather than inventing a commit.
13. Trace every copied/adapted source and test to its origin and license. Preserve
    applicable Apache-2.0 and MIT obligations; do not assert an MIT-only package.
14. Use explicit plugin-manager, native-package or existing-checkout setup.
    Updates, removal and rollback are manual and preserve consumer state.
15. The parent opened both extraction gates on 2026-12-11. Separate independent
    code review is required before host migration, then composition review.
