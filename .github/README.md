# Tessera UI Core

Shared API 1 state management for Neovim plugins. The host owns navigation
and resources; consumers own feature logic. No plugin manager or setup
side effects are required.

```sh
git clone https://github.com/naqswell/tessera-ui-core.git
cd tessera-ui-core
shasum -a 256 -c SOURCE-MANIFEST.sha256
nvim --headless -u NONE -i NONE -n -l tests/nvim.lua
```

Add the checkout to `runtimepath` before configuring consumers:

```lua
vim.opt.runtimepath:prepend('/absolute/path/to/tessera-ui-core')
assert(require('tessera_ui_core').API_VERSION == 1)
```

[API](../docs/api.md) · [Counter example](../examples/counter.lua) ·
[Mobile setup](https://github.com/naqswell/tessera-agent#mobile-demo)

The root README and provenance files describe the original pre-publication
snapshot. They are preserved byte-for-byte for checksum verification. Pin a
Git commit for reproducible installs; the package metadata is not a release tag.
