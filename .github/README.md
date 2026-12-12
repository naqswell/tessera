# Tessera Neovim Presentation

API 1 display-cell fitting, compact and three-row controls, semantic
highlights and native cell-to-byte conversion for independent Neovim plugins.

```sh
git clone https://github.com/naqswell/tessera-nvim-presentation.git
cd tessera-nvim-presentation
shasum -a 256 -c SOURCE-MANIFEST.sha256
nvim --headless -u NONE -i NONE -n -l tests/check.lua
```

```lua
vim.opt.runtimepath:prepend('/absolute/path/to/tessera-nvim-presentation')
local kit = require('tessera_nvim_presentation')
assert(kit.api_version == 1)
kit.setup()
print(kit.fit('Changes in this project', 12))
```

[API](../docs/api.md) · [Activation example](../examples/activation.lua) ·
[Mobile setup](https://github.com/naqswell/tessera-agent#mobile-demo)

The root README and provenance files refer to the pre-publication candidate.
They are preserved byte-for-byte for checksum verification. Pin a Git commit
for reproducible installs. No package release is implied.
