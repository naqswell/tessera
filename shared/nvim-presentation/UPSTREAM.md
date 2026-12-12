# Extraction provenance and semantic adaptations

Date: 2026-12-11. This is an uncommitted, unpublished source candidate for
independent package review. No host source was edited.

## Origin and license

Source: Tessera Neovim, host-relative
`nvim/.config/nvim/lua/presentation.lua`.
Copyright (c) 2026 naqswell; the complete MIT permission and warranty text is
retained in [LICENSE](LICENSE).

The renderer/cluster/default-token seam was extracted once into the independent
`tessera_nvim_presentation` package, then reconciled with the host owner's
corrected and subsequently approved renderer. There is no bundled second host
renderer or runtime fallback. `tests/compare_host.lua` reads an explicitly
supplied host file, verifies its hash and compares outputs without setup.

No MVIKotlin, Apache-licensed Store code, UI Core implementation, host domain
logic, native input handler, menu or lifecycle code was copied. The package
does not depend on UI Core, Snacks or the host.

## Working-source fingerprints

These SHA-256 values identify exact read-time bytes, not invented Git commits.
The initial renderer changed during parallel host work; it is **not** the
approved extraction baseline.

| Reference / stage | SHA-256 |
| --- | --- |
| Renderer, initial inspection before the P2 fixes | `647581587a07e7c3e433b2b051b02d0b13b4059f321c014d8ef38d00fe2b3d83` |
| Renderer, corrected and parent-confirmed approved baseline | `f89ce6ab0f94021332cb2d99285c83dba8d55ce4542283f47dfd12c68f3471cc` |
| `docs/presentation-pilot.md`, initial read-time fingerprint | `17434fc76c232b05a58ccb1e0b636ccd499218c7c2240c31b1772b105f7f9b69` |
| `docs/presentation-pilot.md`, corrected renderer handoff | `f29dd59ced43d17f95c73fc6bfef72bdc24826a99d68cf44d0ec727b587ed6ef` |
| `docs/design-system.md`, initial read-time fingerprint | `536d9c330f53af18450b67395eaa353868c1d2f0d65d686e7ddcfda55e6008b0` |
| Host `LICENSE`, also retained byte-for-byte here | `3dfa16e69c8eb97155b7e03c682da131da538e0895e719748047e56ae5fef8be` |

The corrected renderer and pilot document were read and hashed from the same
byte reads. The final comparison test also reads the renderer atomically and
requires the approved `f89ce6ab…` hash. It does not silently accept another
working-tree revision or follow an evolving branch name.

The parent subsequently confirmed independent host approval, all three P2 fixes
and the bound status contract. Parent-supplied evidence includes
`presentation-followup-ygd7dvlr`, `gallery-status-pilot-handoff` and
`design-bound-contract-44k114du` (637 assertions, zero failures/UNBOUND).
Those results were not rerun by this package owner and do not approve this
extraction or establish standalone visual parity.

## Retained corrected semantics

- Compact rendering drops redundant framing before sacrificing label text.
- Optional icons appear inline only when the full label/icon fit. Both values
  of the legacy `icon_on_top` argument follow that corrected rule.
- Native display-cell measurement and composing/emoji grouping stay grounded
  in Neovim rather than byte length or codepoint-count width assumptions.
- Three-row button geometry and one-row compact padding remain explicit.

## Intentional package adaptations

| Area | Difference from the approved host-private helper |
| --- | --- |
| API | `api_version = 1`; exact independent import; native helper nested under `kit.native`; no public `tokens` |
| Setup | No arguments/global role map; standard-linked defaults replace host-specific defaults; one package-owned ColorScheme group |
| Roles | Ordered bare semantic names, not `TesseraUI*` group names; Checked/Busy are explicit roles; busy suppresses Pressed |
| State text | Remove blank marker slots; fit full label before optional markers/icons; no synthesized Loading prefix |
| Inputs | Validate bounded UTF-8, width and boolean visual schema; reject callback/handle-bearing data |
| Very narrow widths | Width zero is empty; one-cell ellipsis fallback when ambiguous width requires it; measured ASCII border fallback |
| Leading marks | Dotted-circle anchor prevents a composing mark/modifier consuming a frame or padding cell |
| Native span | Explicit valid window only; actual target-window virtual cells; complete related groups; invalid/no-overlap returns empty instead of a tail character |

The package's native helper is read-only and intentionally does not replace
adapter hit testing, authority validation, conceal/overlay transforms or resource
management. Host-only wheel repaint, disabled-reason UI, fixed status binding,
width allocation and overflow fixes remain outside this extraction.

## Candidate identity

`SOURCE-MANIFEST.sha256` records all candidate files except itself. It is local
uncommitted source evidence, not a release or package commit. Host migration and
user-selected installation require subsequent independent package approval.
