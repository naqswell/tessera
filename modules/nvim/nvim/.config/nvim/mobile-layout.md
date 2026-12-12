# Neovim in Rex on phones

Historical design and implementation evidence from 2026-12-06, consolidated in English for Tessera. Official Rex documentation, the installed server's API schemas and Neovim APIs were inspected. The implementation is in [layout_ui.lua](lua/layout_ui.lua). The original research did not establish physical-phone usability. Consult the current README for later behavior.

## Design boundary

Use one configuration with auto, mobile and desktop modes. Adapt to available columns and rows, never a model name or a fixed physical-screen size. Portrait iPhone use with the software keyboard was the initial scenario; visible text labels remain required. NVIM_UI and :UIMode select the mode manually. Automatic detection of the owning Rex client's iOS platform was not implemented. Merely finding a connected iOS client does not identify the viewer of this pane.

The layout was checked in a child Neovim with an attached UI and mouse events. Actual touch targets, keyboard behavior, text selection and font scaling require physical-device checks.

## Rex ownership and resizing

client.list exposes client-supplied info.kind/name/platform/version/label. platform may be absent and does not identify a phone model or distinguish iPhone/iPad. Resolve the current Neovim's block owner before considering platform-based behavior. Sources: [client.list](https://www.superlogical.com/rex/docs/reference/api#clientlist), [CLI selection](https://www.superlogical.com/rex/docs/automate/cli). The installed schemas were inspected read-only.

com.superlogical.terminal.size exposes columns/rows, cell dimensions, owner and requested client sizes. The owner controls the effective terminal size; this is not a rule to use the smallest attached screen. A non-owner's resize waits for ownership. See [block methods](https://www.superlogical.com/rex/docs/automate/server-api#block-methods). A future owner-aware adapter must recompute after ownership changes; a launch-time environment variable is not a live device indicator. Rex documents block_owner_changed, terminal.size_changed and client lifecycle events in its [event reference](https://www.superlogical.com/rex/docs/reference/events).

Neovim can react to columns, lines and [VimResized](https://neovim.io/doc/user/autocmd/#VimResized). Two Rex clients viewing one PTY are not automatically two separately attached [Neovim UIs](https://neovim.io/doc/user/api/#nvim_ui_attach()). Font size, zoom, orientation and keyboard visibility all affect the terminal grid.

Rex documented resizing fullscreen editors above the iOS software keyboard. Its settings include Open Keyboard Manually, Keep Keyboard Open, key-bar choices and Smooth Terminal Resizing. These were documented capabilities, not measured results on the user's phone. Sources: [changelog](https://www.superlogical.com/rex/changelog), [iOS settings](https://www.superlogical.com/rex/docs/reference/ios-settings). The inspected sources did not establish that every touch gesture maps to the expected Neovim mouse event.

## Why a separate compact layout

The initial desktop layout measured in Neovim 0.12.7 was unsuitable for narrow grids:

| Terminal grid | Activity | Explorer | Editor width |
| --- | ---: | ---: | ---: |
| 120 × 40 | 14 | 32 | 72 |
| 80 × 24 | 14 | 32 | 32 |
| 60 × 24 | 14 | 32 | 12 |
| 40 × 24 | 14 | 23 after contraction | 1 |

These are simulated terminal grids, not phone measurements. At 60 × 12, opening the desktop terminal's 12-row split left only two editor rows. Mobile therefore uses one workspace at full available width.

Files uses Neo-tree's current position or a temporary full-width view and returns to the editor after selection. Search uses a results list and input without a permanent adjacent preview. Terminal occupies the same workspace and retains its shell across navigation. Tabs shorten names and expose a file list and one close action. Save and menus must work without required Cmd shortcuts, hover, right click or double click. Sources: [Neo-tree](https://github.com/nvim-neo-tree/neo-tree.nvim/blob/v3.x/doc/neo-tree.txt), [Telescope](https://github.com/nvim-telescope/telescope.nvim/blob/master/doc/telescope.txt).

Mobile Git uses read-only working/staged patches, branch comparisons and file history; hunk staging is an explicit editor action at the cursor. Desktop retains Diffview. Browser providers are documented in the current user guide.

## Switching and acceptance

Auto enters mobile below 100 columns or 22 rows; desktop restoration requires 112 columns and 26 rows to avoid oscillation. Manual overrides last until returning to auto. Resizing must preserve buffers, unsaved changes, cursor, shell process and intentionally hidden desktop panels. An optional future owner-platform adapter must not disable size adaptation outside Rex or when platform is missing.

check_mobile.lua covers small grids, transitions, Insert preservation, single-click navigation, file dialogs, PDF/Markdown, saving, Git patches and the terminal process. Separate historical code/UI reviews found and corrected inaccessible actions and state-transition errors. Two design reviews led to replacing the original 40 × 12 More view (three of 22 commands visible) with grouped lists and Next/Back; Open files shares that list. Search cancellation preserves the original pane and terminal input. File operation targets are visible. Later checks corrected Git/Navigate mixing and media Back behavior. These are automated/design findings, not physical-touch certification.

Test grid ranges such as 40 × 12, 60 × 16, 80 × 24, 100 × 20 and 120 × 40, large-small-large transitions, keyboard height changes and Mac-phone-Mac ownership changes. Assert no overlap, no space errors and retained files/shell, rather than only checking the selected mode.

## Subsequent UX changes recorded in this research

- Keep controls and three-row file cards large. Hide whole strips when height shrinks instead of shrinking touch targets. In the smallest view preserve content and bottom More without overlap.
- Compact editor tabs show the current file, file-count dropdown, close and More. Below 24 columns More moves to the bottom. Desktop retains a scrolling tab strip; equal basenames include directory context and shortened labels retain extensions.
- More separates File and General, defaults to File, and prioritizes Save and path copying. General holds navigation, Git, Layout and Usage. Desktop uses corresponding submenus. Headers and Next/Back remain clickable across their full text/borders.
- Files starts at the current file's directory or cwd, substitutes home for a root-only starting point, and preserves directory, branches, selection and scroll within a project. Project root is explicit; Up shows/selects the parent. Card scrolling aligns to three rows; remaining space can show the path.
- The first outside tap dismisses a popup. Reopen closed file/Cmd-Shift-T restores a file; unsaved changes require confirmation.
- Path actions copy the selected file/folder's absolute or relative path, also available through leader-yp/yr. Rex/SSH uses OSC 52. Copy notifications use the bottom status area rather than changing command height and hiding controls.
- Terminal has visible Ctrl-C and Paste actions using native terminal paste. Auto shows its effective mode. Show toolbar expands editor actions when height permits, then collapses on typing.

Physical terminal cells do not measure finger-sized targets. Font/zoom choices, taps, keyboard activation and selection still need testing across real devices. Universal phone support was not certified.
