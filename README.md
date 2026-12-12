# Tessera Neovim Presentation

Package identity: **tessera-nvim-presentation**.
Import: `require("tessera_nvim_presentation")`; `kit.api_version == 1`.

An independent, bounded Neovim presentation dependency extracted from the
approved host pilot. Implementation candidate: **independent package review
required before host migration**. This checkout is uncommitted and unpublished.

The kit fits small labels in display cells, renders three-row and compact
controls, returns ordered semantic roles, and supplies a separate read-only
native cell-to-byte helper. It contains no Store, Snacks dependency, layout
tree, action dispatch, resource lifecycle or domain logic.

Require is side-effect free. Explicit `kit.setup()` defines default-linked
`TesseraUI*` highlights and one package-owned ColorScheme handler. It accepts no
options; consumer-specific role mappings stay local to each adapter.

## Select the existing checkout explicitly

After independent review, add the chosen existing checkout with the user's
existing plugin manager, native package directory or explicit runtimepath entry.
No clone, sibling discovery, package installation or configuration rewrite is
performed by this package.

```lua
vim.opt.runtimepath:prepend(chosen_existing_checkout)
local kit = require("tessera_nvim_presentation")
assert(kit.api_version == 1, "Presentation requires API 1")
kit.setup()
local rows = kit.button("Files", 12, nil, false, "center", { active = true })
local roles = kit.highlights({ active = true }) -- { "Action", "Active" }
```

The adapter owns rendering those rows and mapping roles to highlight groups,
for example `local_map[role] or ("TesseraUI" .. role)`. That is local token
mapping, not a replacement renderer or global setup configuration.

For complete preflight before actionable UI is registered, see
[examples/activation.lua](examples/activation.lua). Selected-but-missing or
incompatible dependencies fail that feature activation clearly; never load a
bundled styling fallback. Browser, plain-file and source hooks remain independent
adapter responsibilities and must not be disabled by this presentation failure.

## Test

From this checkout's root:

```sh
luajit tests/import.lua
nvim --headless -u NONE -i NONE -n -l tests/check.lua
```

An explicit approved-host source comparison is also available:

```sh
nvim --headless -u NONE -i NONE -n -l tests/compare_host.lua "$HOST_PRESENTATION_LUA"
```

It validates the exact approved hash and reads that file only; it does not load
host setup, register host highlights or discover a checkout.

Neovim 0.10+ and the native functions listed in [API](docs/api.md) are required.
Actual tested versions and limits are in [verification](docs/verification.md).
Standalone Lua/LuaJIT can import and preflight the package, but cannot render.

## Documents

- [API 1](docs/api.md)
- [Architecture and ownership](docs/architecture.md)
- [Glossary](GLOSSARY.md)
- [Requirements](docs/requirements.md)
- [Provenance and semantic differences](UPSTREAM.md)
- [Verification and review](docs/verification.md)
- [MIT license](LICENSE)

The final local candidate is identified by `SOURCE-MANIFEST.sha256`, not a
fabricated commit or a published release. User-selected installation and
consumer migration are later explicit steps.
