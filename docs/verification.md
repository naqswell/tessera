# Verification and independent-review handoff

Date: 2026-12-11. Package implementation is ready for independent review.
Host migration and installation remain unperformed and separately assigned.

## Executed checks

All commands ran from this checkout's root, without host configuration:

| Command | Actual environment | Result |
| --- | --- | --- |
| `luajit tests/import.lua` | LuaJIT 2.1.1795877850 / Lua 5.1 interface | PASS: import without `vim`, unchanged globals, missing/incompatible dependency mocks, minimal version/function preflight |
| `nvim --headless -u NONE -i NONE -n -l tests/check.lua` | Neovim 0.12.7 | PASS: 11 grouped package checks |
| `nvim --headless -u NONE -i NONE -n -l tests/compare_host.lua "$HOST_PRESENTATION_LUA"` | Neovim 0.12.7 | PASS: 1,311 actual approved-host output comparisons plus explicit adaptation assertions |

The comparison's actual input hash was
`f89ce6ab0f94021332cb2d99285c83dba8d55ce4542283f47dfd12c68f3471cc`.
The selected source path is local invocation data, not a tracked machine path.
No source download, installation, host setup or source discovery occurs.

### Package coverage

- Import creates no highlights, autocmds, buffers/windows or option changes.
- Setup works in both consumer orders, repeated calls and module reload, with
  one ColorScheme callback and existing user highlight overrides preserved.
- Role outputs are ordered fresh semantic lists; adapter mappings are local.
- Widths 0–32 across CJK, combining marks, emoji ZWJ/modifiers/flags/keycaps and
  both `ambiwidth` modes; maximum supported width and malformed inputs.
- Compact `Files` remains intact at five cells. Synthetic 20-cell allocations
  preserve Files/Jira/More and Files/Review/More; this does not certify host
  layout allocation or native input behavior.
- No border icons for either legacy hint value; labels take priority and busy
  labels do not receive another Loading prefix.
- Leading composing marks/modifiers preserve exact row width.
- Native spans cover complete related Unicode groups, tabs using the target
  window's settings, partial wide-character overlap, empty/out-of-range inputs,
  closed windows, malformed/oversized lines and concealed-window rejection.
- Native conversion preserves current/target window identity, cursor, buffer
  text/changedtick and extmarks; returned nonempty spans work in actual extmark
  calls owned and cleaned up by the test adapter.

The baseline comparisons cover labels/widths 0–24, both alignments and both
icon hint values, ordinary semantic role translation and narrow Files/Review
state cases. Expected semantic deviations are asserted and documented in
[UPSTREAM.md](../UPSTREAM.md), not concealed as equivalence.

## Separate owner self-review

Reviewed the three runtime modules after initial passing checks, separately
from relying on those results. Material findings and resolutions:

1. **Initial host snapshot was moving and contained known P2 defects.**
   Recorded it as historical only. Reconciled the corrected renderer, pinned the
   parent-confirmed approved source and added exact-hash output comparisons.
2. **Blank marker reservations and framing erased narrow labels.**
   Removed blank state slots; markers/icons use only remaining label space.
   Ported the corrected host's framing-before-label rule and added identifiable
   narrow Files/Review/Jira/More fixtures.
3. **Leading marks consumed a frame/padding cell.** A direct native probe showed
   a seven-cell button rendering at six cells (or five for a bare modifier).
   Added a dotted-circle text anchor based on native width measurement and a
   regression matrix in both ambiguous-width modes.
4. **Original native conversion could select a tail character outside the line.**
   Replaced unchecked `virtcol2col` fallback with validated actual-window cluster
   overlap. Invalid/empty cases now return exactly `(0, 0)`.

Boundary review confirmed:

- No Git/index/ref operations, process launch, network access, domain data writes,
  Store, status state machine, source contexts, leases or callback render inputs.
- No native resources or event handlers during require/render; only explicit
  setup owns default highlights and its named ColorScheme group.
- Native conversion reads an explicit window without entering it or changing
  focus; adapters still own lifetime validation and action dispatch.
- MIT attribution and full license retained; no Apache Store material imported.
- All changes are confined to the selected new presentation package.

This owner self-review is **not independent package approval**. The parent must
obtain that approval before host migration.

## Limits and evidence identity

This is not a complete design-system component catalog or a layout framework.
No live phone, physical contrast/touch, native pointer, menu, browser, provider,
Jira/Review standalone composition or domain-delivery test was run here.
Parent-supplied approved host/gallery results remain separately scoped evidence.

The minimum runtime contract is Neovim 0.10 with the documented functions;
only Neovim 0.12.7 was executed here. Standalone import/preflight passed under
LuaJIT; rendering is intentionally Neovim-specific. The inherited cluster
grouping is bounded and tested for the listed families, not full Unicode UAX #29.

Native columns are logical buffer-line virtual cells, not screen coordinates or
inline virtual-text/conceal overlays. Empty spans must be skipped by adapters.
Existing legacy/user highlight definitions are preserved; migration owns any
cleanup of its obsolete definitions while preserving user choices.

`SOURCE-MANIFEST.sha256` fingerprints every candidate file except the manifest
itself. Verify it from the checkout root:

```sh
shasum -a 256 -c SOURCE-MANIFEST.sha256
```

There is no fabricated commit, published release or installation claim.
