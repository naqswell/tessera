# Implementation verification and review handoff

Date: 2026-12-11. Status: implementation candidate ready for independent code
review; no host migration, installation, commit or published release.

## Executed checks

From the core checkout root, on macOS:

| Command | Environment | Result |
| --- | --- | --- |
| `luajit tests/run.lua` | LuaJIT 2.1.1795877850, Lua 5.1 language interface | PASS: import/whitelist execution, 28 conformance cases, consumer example |
| `nvim --headless -u NONE -i NONE -n -l tests/nvim.lua` | Neovim 0.12.7, LuaJIT 2.1.1795877850 | PASS: same import check, 28 cases and example |

The suite includes all eight approved golden transcripts, synchronous Message
reads, equal-State emissions, separate subject ordering, nested Intents and
Labels, replay/no-replay, snapshot boundary failures, initial replay faults,
exact return arities, first-terminal-cause behavior, finalization reentry,
cross-Store queued-work isolation and weak-reference retention checks.

The import test loads the actual module in a whitelist environment lacking
`vim`, `require`, filesystem/process/network APIs and writable globals, then
constructs, executes and disposes a Store. Ordinary import also leaves `_G`
unchanged. This is a dependency/side-effect check, not a security sandbox claim.

The complete Apache license text's Git blob hash is
`261eeb9e9f8b2b4b0d119366dda99c6fd7d35c64`, matching the pinned upstream LICENSE.
Hash computation used local bytes only; no repository/index operation or network
fetch was required during implementation.

## Separate owner self-review

After the initial passing tests, reviewed source against the approved API and
goldens independently of test output. Material findings and fixes:

1. **Test assertions after terminal transition can be swallowed by design.**
   An assertion inside a disposed Store's observer could fail without faulting
   again. Added an external success marker to the precedence regression and
   explicit invocation counters for failed-construction ownership callbacks.
2. **A test assignment leaked an unused `_` global.** Replaced it with a declared
   local. Production module globals remain local; import tests enforce that
   boundary without replacing Neovim globals.
3. **Cross-Store isolation and retention needed stronger evidence.** Added a
   queued B Intent that survives A's nested fault, plus weak-reference checks for
   discarded Intent/Label snapshots. Existing retention tests keep a Store and
   unsubscribe handle alive while verifying released callback captures.

Review checks:

- The runtime has no Git, filesystem, process, UI, host, registry or source-context
  access. It cannot change an index, refs, persisted domain state or recipient.
- Intent, State and Label serializers are separate. A terminal latch immediately
  drops queued values; control events drain without replay before finalization.
  Finalization waits for the current core/callback stack to unwind and preserves
  the approved diagnostic → State → Label → cleanup → late completion order.
- Fault/dispose are first-cause-wins; errors in terminal callbacks cannot restart
  execution or trigger duplicate diagnostics/cleanup. API admission-only returns
  remain true after synchronous downstream failure.
- Snapshot validation/copying is feature-owned and bounded by its schema. Core
  only checks plain root tables. There is no generic deep copy, native resource
  cloning, rollback, authorization, execution protection or delivery guarantee.
- No host feature behavior, source identity or navigation code was extracted.
  Pure-Lua tests do not replace consumer adapter/lifecycle tests.

The final two recorded test commands passed after these test corrections.
This self-review is **not independent code approval**. The parent must arrange
that review before assigning host migration.

## Source identity and limits

[SOURCE-MANIFEST.sha256](../SOURCE-MANIFEST.sha256) fingerprints every supplied
source, test, example, license and documentation file except the manifest itself.
It identifies this uncommitted candidate, not a Git commit or release.
Verify from the checkout root with:

```sh
shasum -a 256 -c SOURCE-MANIFEST.sha256
```

No separate PUC-Lua executable was available in the inspected runtime locations.
The tests are written in portable Lua and expose `lua tests/run.lua`, but this
handoff claims only the standalone LuaJIT and Neovim/LuaJIT results above.

Consumer missing/incompatible-dependency behavior is documented and demonstrated
by the example's pre-construction compatibility check; actual host/Jira/Review
migration, dependency-load failure UI behavior and combined composition remain
parent-owned and untested here. No live/native pointer, phone, provider or delivery
checks were run by the core owner. The parent supplied the prior host-pilot gate
evidence; this module does not independently recertify it.
