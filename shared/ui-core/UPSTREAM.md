# Source attribution and extraction record

Extraction authorized on 2026-12-11 after both parent-reported gates passed:
integrated-host independent review and stable external pointer checks at
35/80/120 columns; exact API 1 and its eight golden transcripts approved.
This record does not claim that those host tests were rerun by the core owner.

## MVIKotlin

Original project: MVIKotlin, Arkadii Ivanov.
Repository: https://github.com/arkivanov/MVIKotlin
Exact reference: `3a2f0943e6fde9dc6afb8c474f22d90f720522d5`.
License: Apache-2.0, reproduced in [LICENSES/Apache-2.0.txt](LICENSES/Apache-2.0.txt).
The full pinned tree was inspected and independently verified to contain no
NOTICE file. This file supplies local attribution, not an invented upstream NOTICE.

All paths below are relative to that pinned repository:

| Source path | Git blob |
| --- | --- |
| `LICENSE` | `261eeb9e9f8b2b4b0d119366dda99c6fd7d35c64` |
| `mvikotlin-main/src/commonMain/kotlin/com/arkivanov/mvikotlin/main/store/DefaultStore.kt` | `71ce7e8fbd0b462c519f2af05769185217834c5c` |
| `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/store/Executor.kt` | `ceac6e3e6239b4578d75508e5eeb23e0dd873309` |
| `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/Serializer.kt` | `8e1b0f94f250fb15d003ea54d4e0a39f3f6a1897` |
| `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubject.kt` | `2a980cf1afbabe65b08817904473f81914bfaf37` |
| `mvikotlin/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubject.kt` | `d916f6209603b9329efc02e582709943b2c64a69` |
| `mvikotlin-test-internal/src/commonMain/kotlin/com/arkivanov/mvikotlin/core/test/internal/StoreGenericTests.kt` | `72146dd50c38f323da95d3be5db64defc2c95371` |
| `mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BaseSubjectTest.kt` | `c47a5acc9696455f9ecb1242519b42bdba2dbae5` |
| `mvikotlin/src/commonTest/kotlin/com/arkivanov/mvikotlin/core/rx/internal/BehaviorSubjectTest.kt` | `74fd1cd60d6f04bd498d15da91b64970d5b0eae9` |

`lua/tessera_ui_core/init.lua` adapts Store/Executor synchronous Message flow and
per-subject serialization/State replay from those sources. Changes: native Lua,
bounded schema-aware snapshot hook, protected callbacks, no Actions/bootstrapper,
no threads, API return values and deterministic terminal cancellation/completion.
These adaptations do not claim full upstream exception/disposal compatibility.

`tests/conformance.lua` translates the source-aligned test scenarios identified
in [conformance](docs/conformance.md), with plain-Lua fixtures/assertions instead
of Kotlin helpers. Equal-State and subscription-order tests also follow the
pinned implementation directly. The golden terminal scenarios, snapshots and
retention tests check Tessera adaptations. Translated tests carry the same
applicable attribution/license requirements as production source.

## Host prototype — fresh pre-extraction manifest

Original host file: `nvim/.config/nvim/lua/panel_interaction.lua`.
Copyright (c) 2026 naqswell; MIT permission/warranty text retained in
[LICENSES/MIT.txt](LICENSES/MIT.txt).

Read and fingerprinted before writing core source on 2026-12-11:

| Host-relative file | SHA-256 |
| --- | --- |
| `nvim/.config/nvim/lua/panel_interaction.lua` | `4ec98af05599aad171bd9839ad31a14057d8bec87ee21a95511837e5a4296c99` |
| `docs/ui-mvi.md` | `61865d034817a714e5dffdb013fa04353ea31982c477f873244e89bab559c330` |
| `LICENSE` | `3dfa16e69c8eb97155b7e03c682da131da538e0895e719748047e56ae5fef8be` |

This identifies working-file bytes, not a host commit or new host test run.
No host test source was copied during extraction. The earlier scaffold
fingerprints remain historical evidence in `docs/provenance.md`.

Generic subject/Intent/Store structure was extracted and revised; feature
reducers, native effects, trace, `vim.deep_equal` and `source_context.readonly`
were excluded. The public API is the approved API 1 rather than the host-private
interface. There is no host or editor import.

## Core identity

Package metadata is `0.1.0`, API 1; this source is uncommitted and unpublished.
An exact local source checksum manifest records the reviewed/tested candidate;
the upstream semantic commit is never substituted for a core revision.
