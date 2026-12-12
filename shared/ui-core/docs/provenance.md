# Historical provenance review

Inspection date: 2026-12-11, documentation-only stage. This historical plan
preceded source/test extraction. The subsequent authorized extraction and actual
license treatment are recorded in [UPSTREAM.md](../UPSTREAM.md) and
[LICENSE](../LICENSE); the historical fingerprints below are not current host
or core revision claims.

Independent review scoped-approved the attribution treatment, verified all nine
upstream blob identities below and confirmed no NOTICE in the full pinned tree.
Translated tests require the same attribution treatment as production code.
A fresh extraction manifest is required at actual extraction, not by polling or
rehashing the changing host during this documentation stage.

## Host reference

Inspected the host's `nvim/.config/nvim/lua/panel_interaction.lua`,
`docs/ui-mvi.md` and `LICENSE`. The two pilot files were untracked at inspection;
their content is identified by SHA-256, not a fabricated tested commit:

| File | SHA-256 |
| --- | --- |
| `nvim/.config/nvim/lua/panel_interaction.lua` | `4ec98af05599aad171bd9839ad31a14057d8bec87ee21a95511837e5a4296c99` |
| `docs/ui-mvi.md` | `33ef35e688613588b183d20fb6194be9a3b21abaf075e153327a04e8284a834d` |
| `LICENSE` | `3dfa16e69c8eb97155b7e03c682da131da538e0895e719748047e56ae5fef8be` |

These are read-time reference fingerprints, not integrated-host approval or core
test evidence. The host remains actively owned elsewhere.

The host file identifies the pinned MVIKotlin reference in its header. It mixes
feature reducer/executor logic with subject mechanics, `vim.deep_equal` and
`require("source_context").readonly`. Its reducer-input copier specifically knows
`pressed` and `activation`. Those dependencies and feature schemas are not a
generic core contract. The shared core must not import them.

The host license is MIT, copyright (c) 2026 naqswell. If substantial host code is
extracted, preserve that copyright and MIT permission/warranty text. That MIT
notice does not replace obligations on upstream-derived portions.

## Upstream reference

MVIKotlin by Arkadii Ivanov:
https://github.com/arkivanov/MVIKotlin/tree/3a2f0943e6fde9dc6afb8c474f22d90f720522d5

The pinned [LICENSE](https://github.com/arkivanov/MVIKotlin/blob/3a2f0943e6fde9dc6afb8c474f22d90f720522d5/LICENSE)
is Apache License 2.0. Inspected the source and tests listed in
[conformance](conformance.md) directly, rather than relying only on framework
terminology or the host's summaries. The inspected Kotlin files begin with
package declarations; do not invent per-file copyright years.

The recursive tree inspected at this pin exposed `LICENSE` and no `NOTICE`
file. Confirm applicable notices again for the exact files/distribution selected
at extraction. Absence of NOTICE is not absence of Apache-2.0 obligations.

Useful upstream Git blob identities (not core commits):

| File | Blob |
| --- | --- |
| LICENSE | `261eeb9e9f8b2b4b0d119366dda99c6fd7d35c64` |
| DefaultStore.kt | `71ce7e8fbd0b462c519f2af05769185217834c5c` |
| Serializer.kt | `8e1b0f94f250fb15d003ea54d4e0a39f3f6a1897` |
| BaseSubject.kt | `2a980cf1afbabe65b08817904473f81914bfaf37` |
| BehaviorSubject.kt | `d916f6209603b9329efc02e582709943b2c64a69` |
| Executor.kt | `ceac6e3e6239b4578d75508e5eeb23e0dd873309` |
| StoreGenericTests.kt | `72146dd50c38f323da95d3be5db64defc2c95371` |
| BaseSubjectTest.kt | `c47a5acc9696455f9ecb1242519b42bdba2dbae5` |
| BehaviorSubjectTest.kt | `74fd1cd60d6f04bd498d15da91b64970d5b0eae9` |

## Required treatment before source/test translation

For copied or translated Apache-2.0 material:

1. Distribute the full Apache-2.0 license text with the package.
2. Preserve applicable original attribution, copyright, patent and trademark
   notices. Do not infer new copyright ownership or substitute an MIT-only claim.
3. Mark adapted files prominently as changed/translated; identify original
   repository, pinned commit, source paths and the Lua/adaptation changes.
4. Carry applicable upstream NOTICE attribution if the selected distribution
   contains it. A local third-party attribution record can identify MVIKotlin
   even when upstream has no NOTICE.
5. Map each derived test to its upstream test/file. Translation of tests requires
   the same provenance review as production code.
6. Preserve MIT notices for substantial host-derived material as well. Select
   final package/file licensing explicitly after reviewing actual derivation.

Proposed notice wording, to complete only when the named files exist:

> Portions of this file are adapted from MVIKotlin by Arkadii Ivanov,
> commit 3a2f0943e6fde9dc6afb8c474f22d90f720522d5, under Apache License 2.0.
> Original source: [exact relative paths].
> Modified for Tessera UI Core: translated to Lua; [actual semantic changes].
> See the distributed Apache-2.0 license and third-party attribution record.

The placeholder above records the pre-extraction notice proposal. Actual source
and translated-test headers now identify their origins and modifications;
UPSTREAM.md carries exact source paths and the fresh pre-extraction manifest.
