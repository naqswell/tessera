# Existing Neovim interfaces for an IDE-style layout

Historical research from 2026-12-06, consolidated in English for Tessera. These findings came from project documentation and source inspection, not installation or physical-device testing. They are not a claim about the latest upstream versions.

## Components for this configuration

Bufferline provides tabs with sidebar offsets, configurable mouse actions and close buttons without replacing the editor distribution. Keep Neo-tree on the left and the terminal in an ordinary horizontal split; Neovim supports dragging ordinary split boundaries. Override forceful default close actions with the configuration's safe buffer-close handler. See [Bufferline's sidebar and mouse options](https://github.com/akinsho/bufferline.nvim/blob/main/doc/bufferline.txt) and [Neovim mouse window resizing](https://neovim.io/doc/user/usr_08/#08.3).

| Distribution | Existing components | Additional work |
| --- | --- | --- |
| LazyVim | Bufferline with offsets and close buttons; enabled mouse | Choose/start Explorer and configure file context menus. [UI](https://www.lazyvim.org/plugins/ui), [options](https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua) |
| NvChad | Nvim-tree, clickable Tabufline, status line and horizontal/vertical/floating terminals | Configure a persistent startup layout and familiar context menus. [Features](https://nvchad.com/docs/features/), [options](https://github.com/NvChad/NvChad/blob/v2.5/lua/nvchad/options.lua) |
| AstroNvim | Neo-tree source selectors, Heirline tabs/offsets/breadcrumbs, Toggleterm | Exact single-click behavior and IDE-like file context menus were not established. [Neo-tree](https://github.com/AstroNvim/AstroNvim/blob/main/lua/astronvim/plugins/neo-tree.lua), [Heirline](https://github.com/AstroNvim/AstroNvim/blob/main/lua/astronvim/plugins/heirline.lua), [mappings](https://docs.astronvim.com/mappings/) |

If replacing the complete distribution, LazyVim was the first candidate: its existing tabs solve the required alignment and its [Edgy extra](https://www.lazyvim.org/extras/ui/edgy) arranges service panels. This was a configuration recommendation, not a claim of complete IDEA parity.

## Edgy and mouse menus

[Edgy](https://github.com/folke/edgy.nvim) manages side/bottom/top regions, pinned and collapsed panels. Its [header handler](https://github.com/folke/edgy.nvim/blob/main/lua/edgy/window.lua) toggles panels. Its documented resizing limitations differ from ordinary mouse-resizable windows, so it was not selected as this configuration's default.

[nvzone/menu](https://github.com/nvzone/menu) provides clickable nested menus and right-click examples, with an additional nvzone/volt dependency. It is not a built-in feature of the distributions above.

Terminal Neovim can compose these layouts and menus, but enabled mouse support alone does not provide a full toolbar or IDE file menu. See [Neovim's default mouse behavior](https://neovim.io/doc/user/vim_diff/#default-mouse).
