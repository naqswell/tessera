# Existing components for mobile Neovim

Historical research from 2026-12-06, consolidated in English for Tessera. Official documentation and source were inspected. The already installed Snacks was also tested in a separate Neovim UI at 40 × 12. No additional plugins were installed or configuration changed during that research. Physical-phone usability was not tested; desktop mouse events do not prove touch usability in Rex.

## Findings

None of the inspected components was a verified replacement for the entire [mobile interface](lua/layout_ui.lua), including Files/Search/Terminal, input preservation, desktop restoration and operation at 40 × 12. This is a comparison of inspected candidates, not a claim that no other community solution exists.

| Component | Available capabilities | Fit and integration work |
| --- | --- | --- |
| Snacks Picker / Explorer / Layout / Terminal | Search, lists, tree, geometry, focus and terminal windows | First prototype using an existing dependency; list-only rendering tested, default confirmation requires double click |
| nui.nvim Menu / Popup / Layout | Bounded lists, selection, lifecycle and layout updates | Alternative foundation for menus; single-touch submit and our controls still need integration |
| dropbar.nvim | Clickable paths/symbols and dropdowns | Desktop-first candidate; mobile winbar already contains actions |
| grug-far.nvim | Persistent search/replace buffer and replacement previews | Add for Replace, not as a mobile layout replacement |
| nvzone/menu + volt | Nested clickable menus and outside dismissal | Height and horizontal submenus need adaptation; conflicts with our global mouse handler |
| edgy.nvim | Panel regions, collapse and clickable headers | Desktop candidate; does not replace one-panel mobile navigation |
| termux-nvim | Android/Termux LazyVim profile, vertical Telescope and extra keys | Source of ideas; Rex/iOS touch operation unverified |

## Snacks

Picker supports list focus, hidden input/preview, fullscreen layouts, width-based choices and auto-close. Visible Close/Back/Next controls and compatibility with the global mouse handler still need validation. Explorer shares Picker and defaults to a sidebar rather than a phone screen. Layout provides fullscreen/hide/show; Terminal provides get/toggle and input handling. Neither alone guarantees moving the same shell between this setup's desktop split and mobile workspace. Sources: [Picker](https://github.com/folke/snacks.nvim/blob/main/docs/picker.md), [layout presets](https://github.com/folke/snacks.nvim/blob/main/lua/snacks/picker/config/layouts.lua), [Explorer](https://github.com/folke/snacks.nvim/blob/main/docs/explorer.md), [Layout](https://github.com/folke/snacks.nvim/blob/main/docs/layout.md), [Terminal](https://github.com/folke/snacks.nvim/blob/main/docs/terminal.md).

The isolated 40 × 12 check used four items, list focus, hidden input/preview and reduced min_width. It produced a 36 × 8 list in Normal mode. One click selected Open files; another confirmed it. That tested the component alone, without AgentUI or physical touch. The working configuration and plugin lock stayed unchanged.

## Other candidates

[Dropbar](https://github.com/Bekaboo/dropbar.nvim) provides single-click path/symbol dropdowns and shortened labels, with path/LSP/Tree-sitter/Markdown/terminal sources and no mandatory UI dependency. Its default enable rule excludes floating windows used by our mobile layout. Try it on desktop or behind a separate navigation action first. [Configuration](https://github.com/Bekaboo/dropbar.nvim/blob/master/lua/dropbar/configs.lua).

[Grug-far](https://github.com/MagicDuck/grug-far.nvim) provides persistent project search/replace, file filters and previews. Its vertical split and keyboard actions still need full-width placement and visible commands for a phone. [Options](https://github.com/MagicDuck/grug-far.nvim/blob/main/lua/grug-far/opts.lua). [Oil](https://github.com/stevearc/oil.nvim) uses editable file lists and saving, which does not automatically simplify touch control. [Toggleterm](https://github.com/akinsho/toggleterm.nvim) preserves terminals/input but adds a dependency where Snacks already exists.

[NUI](https://github.com/MunifTanjim/nui.nvim) Menu supports max_height/max_width, separators, selected highlighting, submit/close handlers and update_layout. Single-left-click submit is not provided by its standard keyboard action set; an adapter remains necessary.

[nvzone/menu](https://github.com/nvzone/menu) implements actual clickable item handlers and nested menus, with volt. Its inspected window creation did not cap height to available rows, and submenus opened horizontally. Its mouse-mode auto_close replaced the global normal LeftMouse mapping and removed it after an outside click without restoring the previous AgentUI.mouse handler. Do not integrate it without an adapter and tests. Sources: [item handlers](https://github.com/nvzone/menu/blob/main/lua/menu/ui.lua), [window creation](https://github.com/nvzone/menu/blob/main/lua/menu/init.lua), [mappings](https://github.com/nvzone/menu/blob/main/lua/menu/mappings.lua). Issue reports were considered signals for testing a pinned revision, not proof of a current defect.

[Edgy](https://github.com/folke/edgy.nvim) manages regions and preserves editor splits, but its documented resize limitations conflict with ordinary mouse dragging. Its [clickable headers](https://github.com/folke/edgy.nvim/blob/main/lua/edgy/window.lua) toggle panels. It does not supply our mobile Save/More/input-preservation workflow.

[termux-nvim](https://github.com/israel2403/termux-nvim) documents a LazyVim Android profile, vertical Telescope, Neo-tree, Bufferline, Termux clipboard and extra keys. Its keyboard-oriented interaction, Android integrations and aggressive auto-save are not verified defaults for Rex/iOS.

Prototype against multiple terminal grids, keyboard-driven height changes, mouse focus/dismissal, cancellation, unsaved buffers and preservation of the same shell. A component rendering successfully does not establish a complete phone workflow.
