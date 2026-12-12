# Tessera UI Core

**API 1 implementation candidate — independent code review required before host migration.**

The parent confirmed both extraction gates: integrated-host independent review
with stable external pointer checks at 35/80/120 columns, and exact API 1 approval
including all eight golden transcripts. Extraction is now implemented locally.

This module owns generic UI Store mechanics for independently installed
Tessera consumers. Host navigation, editor resources, feature reducers and Rust
domain rules remain with their existing owners.

- Package metadata: **0.1.0**, not a published release.
- Store contract: **API 1**, approved; code awaits independent review.
- Import: `require("tessera_ui_core")`; no native or host imports or setup effects.
- Core identity: **uncommitted source**, identified by
  [SOURCE-MANIFEST.sha256](SOURCE-MANIFEST.sha256), not an invented commit.
- Semantic reference: MVIKotlin commit
  `3a2f0943e6fde9dc6afb8c474f22d90f720522d5`, not a core package revision.

## Use and verify

Select this existing checkout explicitly; see [installation](docs/installation.md).
No fallback Store is bundled into consumers.

Exports: `API_VERSION`, `PACKAGE_VERSION`, `new(options)`.
Store: `accept`, `getState`, `states`, `labels`, `status`, `dispose`.
Executor context: `getState`, `dispatch`, `publishLabel`.
See [API 1](docs/api.md) for exact return values, snapshots and terminal ordering.

The executable [counter example](examples/counter.lua) supplies its own bounded
schema snapshot, reducer and Executor. Subscribe before the first Intent.
Adapters retain native resources; the core model contains only small plain data.

From this checkout's root:

```sh
luajit tests/run.lua
nvim --headless -u NONE -i NONE -n -l tests/nvim.lua
```

`lua tests/run.lua` is also the plain-Lua entry point when that interpreter is
available. See [verification and review](docs/verification.md) for actual tested
interpreters, findings and remaining limits.

## Documents

- [Glossary](GLOSSARY.md)
- [Architecture and gates](docs/architecture.md)
- [Requirements](docs/requirements.md)
- [API 1](docs/api.md), including the payload-copy decision
- [Conformance oracles](docs/conformance.md)
- [Source attribution and extraction manifest](UPSTREAM.md)
- [Historical provenance review](docs/provenance.md)
- [Explicit installation and compatibility](docs/installation.md)

There is no installer, automatic clone, host migration or bundled fallback.
Applicable Apache-2.0 and MIT terms are retained in [LICENSE](LICENSE), including
translated tests; this is not an MIT-only distribution.
