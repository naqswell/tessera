# Tessera Neovim

**Mobile IDE development branch.** [Try the six-module demo](https://github.com/naqswell/tessera-agent#mobile-demo)
in a temporary project with synthetic Jira data. Use the matching
[Review branch](https://github.com/naqswell/tessera-review/tree/mobile-ide)
for editor comments. For the regular installation see [main](https://github.com/naqswell/tessera-nvim/tree/main).

A mouse-friendly Neovim setup for macOS with a VS Code / IntelliJ IDEA-inspired layout.
The same configuration adapts to desktop windows and phone terminals.

Start with [installation](#installation), [choosing modules](docs/install-together.md)
or the [phone controls](nvim/.config/nvim/README.md). Use the documentation
from the same revision as your checkout.

### Try a local comparison

From a Git worktree with a saved change to a tracked file:

```sh
NVIM_UI=mobile nvim
```

Tap **Changes**. Choose a file if there are several. Tap **▾** in the
filename or **More → Jump to edit** for a file with multiple edits. Pick
a range and then a line. **←** returns to the list or the previous screen.
**Staged** shows what is in the index. Reading either view needs no agent.

### Optional modules in this development checkout

The editor owns Files, Git comparisons and **Prepare commit**. The independent
Review plugin adds comments, reading progress, Last Turn and **Commit check**.
Jira and Agent are separate integrations. Their buttons appear only when
configured. `--with-review` installs the Review CLI and selects the browser
provider; it does not load these Neovim plugins. See the
[module setup notes](docs/install-together.md#optional-neovim-plugins).

## Features

- A labeled activity bar, file tabs, project search, context menus, and a persistent terminal.
- An Explorer with file previews, path copying, file operations, and a visible selection. Closing a file opened from mobile Files returns to its place in the tree.
- Git reviews with single-click files and folders, branch comparison, file history, and Columns / Stack / Inline views.
- Adaptive tree indentation and a mouse-resizable Changes panel. Review state survives layout changes.
- An optional browser review button: enable Plannotator. It follows the current working, staged, branch, or history comparison and hides when empty.
- With Review: draft comments on saved files or either diff side, including deleted lines. **Save draft** never sends.
- With Review and capture configured: **Last Turn** shows observed changes during an iteration without changing the Git index, HEAD or branch.
- Large phone controls, file cards and a Back action that preserves the previous view.
- Image and PDF tabs, rendered Markdown, and the terminal's ANSI color palette.
- Codex and Claude usage reports using your own account data.

See the [user guide](nvim/.config/nvim/README.md) for controls and feature limitations.

## Requirements

The installer supports **macOS**. It handles Homebrew prefixes on Apple Silicon and Intel; automated checks have been run on Apple Silicon with Neovim 0.12.7. Linux and Windows installation are not currently covered.

Before installing, you need:

- [Homebrew](https://brew.sh).
- Xcode Command Line Tools, including Git and a C compiler. Run `xcode-select --install` if needed and finish the system installation.
- Internet access to download packages, plugins, and Markdown parsers.
- A terminal with mouse support. Image and PDF display additionally require Kitty Graphics Protocol support.

Rex and AI accounts are optional integrations. Nerd Fonts are not required.

## Installation

```sh
git clone -b mobile-ide https://github.com/naqswell/tessera-nvim.git "$HOME/tessera-nvim"
cd "$HOME/tessera-nvim"
sh scripts/install.sh
```

When the installer reports success, restart Neovim and open a project:

```sh
nvim /path/to/project
```

Keep the checkout in place. The installed configuration links to its files through GNU Stow.

### What the installer changes

Tessera Neovim is an independent editor module. Browser review and Rex are selected separately; neither requires installing an agent harness. The bundled editor currently includes media and usage-report dependencies; these are not separate installation profiles yet.

- Installs missing Homebrew packages from [Brewfile.nvim](Brewfile.nvim). Homebrew may also upgrade packages when the bundle needs updating.
- Installs the global npm CLI `ccusage` if it is missing, using the Homebrew prefix. Optional Plannotator setup belongs to the independent Tessera Review module (`pln`).
- Links the configuration into `$XDG_CONFIG_HOME/nvim`, or `~/.config/nvim` by default.
- Moves a conflicting configuration aside as `nvim.backup-<timestamp>-<pid>` and prints its path.
- Downloads plugins at the locked revisions, builds Markdown parsers, and checks the first startup.
- Uses the standard Neovim data, state, and cache locations. These directories are not backed up; backups cover conflicting configuration directories. Account credentials and AI histories are not copied.

The default command configures Neovim only. Rex settings are linked and reloaded only with `--with-rex`.

### Dependencies by purpose

| Purpose | Tools | Installation |
| --- | --- | --- |
| Editor, search, Git reviews | Neovim 0.12+, ripgrep, Git | Neovim and ripgrep through Homebrew; Git through Command Line Tools |
| Configuration links | GNU Stow | Homebrew |
| Markdown parsers | Tree-sitter CLI and a C compiler | CLI through Homebrew; compiler through Command Line Tools |
| Image and PDF display | ImageMagick, Ghostscript, Poppler | Homebrew |
| Browser diffs (optional) | Tessera Review / Plannotator | Select the provider explicitly; see below |
| Usage reports | Node.js and ccusage | Node through Homebrew; ccusage through npm |
| Rex shortcuts and browser routing | Rex app and CLI | Install separately; optional |
| Archive export and installer checks | Python 3 | Needed when using the export/check commands |

A feature-specific dependency is not a requirement of Neovim itself. The installer still includes the bundled media and usage-report dependencies. Browser review defaults to none on a new installation; a repeat installation preserves the saved provider unless changed explicitly.

### Install with an AI agent

Give your agent this instruction:

> Install https://github.com/naqswell/tessera-nvim on this Mac. Read the repository's AGENTS.md, preserve my existing configuration, run the installer, and verify that the first-startup check passes.

For Rex shortcuts, add: "Include Rex integration." For browser review, select Plannotator; otherwise no provider is installed on a fresh setup.

[AGENTS.md](AGENTS.md) contains the installation and verification workflow.

## Optional integrations

### Optional Plannotator browser review

Recommended composition: Changes / Diffview inside Neovim, Plannotator in the browser for annotations and native agent feedback.

The editor works on its own. For a combined installation, clone both modules and call the editor's installer with the selected local Review checkout:

```sh
git clone -b mobile-ide https://github.com/naqswell/tessera-review.git "$HOME/tessera-review"
# Reuse the tessera-nvim checkout installed above:
sh "$HOME/tessera-nvim/scripts/install.sh" --with-review "$HOME/tessera-review"
```

Add --with-rex to this same command to configure both the review browser handler and editor shortcuts. A parent-shell PATH reload is not needed for setup itself. Open a new zsh afterward before using the installed commands. See [installing together or separately](docs/install-together.md) for the full recipes and ownership boundaries. If Review is already installed on PATH, --browser-review plannotator enables it without rerunning its installer.

To disable browser review while retaining the editor:

```sh
sh scripts/install.sh --browser-review none
```

Plannotator requires the independently installed [Tessera Review](https://github.com/naqswell/tessera-review) command; the editor installer only runs that module installer when --with-review PATH is explicitly selected; it never clones a repository or installs agent hooks. The editor remains usable without browser review. GNU Stow restow removes obsolete owned links during upgrades and keeps unrelated user files.

Use **Changes → Compare** or **More → Compare changes** to switch scope. Select a commit to inspect its files and diff. Merge commits compare against their first parent; selection does not check out or edit the worktree.

With the Review plugin and browser provider enabled, **Review** opens the browser workflow and **Review hub** opens the editor overview. On a phone, find **Inbox** in General.

Choose a comparison in Neovim, then press **Review**. On an ordinary file Review opens the explicit Review scope list; inside an explicit Changes range it opens Plannotator for that exact range. Current unstaged changes (including untracked files), staged changes, the last HEAD commit and base-to-HEAD comparisons open in native Git-backed Plannotator modes. No main/master/develop name is assumed. Save buffers first. Capture does not stage, commit or modify task files.

On first **Review**, choose an explicitly connected agent for this worktree, or **Inspect only**. Later reviews retain that assignment. Use `:ReviewAgent` to change it; terminal users can run `pln agent`. The native Inbox and official harness integration must already be connected. Neovim can run in a normal terminal; `!nvim` does not create an assignment.

Use the ordinary Plannotator diff and **Send Feedback**. Global, file and line comments reach the assigned session through Tessera Review's foreground adapter and native Inbox. No Threads navigation, copied prompts or browser UI changes are required. The browser title includes the recipient prefix. Native Approve notifies that recipient; Dismiss and empty feedback send nothing. Native Inbox acceptance and successful agent processing are separate states; `:BrowserReviewResult` retains output/receipt details.

With editor notes enabled, tap a saved line, **[+] → Save draft**, then open **Drafts**. Check the original excerpt and recipient before explicitly sending selected comments. A changed excerpt is marked **Code changed**. Retrying an unconfirmed delivery reuses the original receipt. See [editor notes](https://github.com/naqswell/tessera-review/blob/main/docs/editor-notes.md).

Arbitrary historical ranges remain exact static snapshots and use the same final-feedback adapter; no different range is substituted. Without an assignment review is local. A disconnected assigned recipient is an explicit failure, with no fallback to another session. See [manual feedback](https://github.com/naqswell/tessera-review/blob/main/docs/manual-feedback.md) for setup, statuses and same-key retry.

Provider selection is stored outside the checkout in `$XDG_CONFIG_HOME/tessera/nvim-review` (default `~/.config/tessera/nvim-review`). Its content is none or plannotator. `TESSERA_NVIM_REVIEW` overrides it. A missing or invalid setting disables browser review. An older difit setting requires an explicit replacement; setup backs up the setting and preserves it on failed startup checks.

`:ReviewInbox` opens the current worktree discussion, falling back to native history before the first send; `:ReviewInbox THREAD_ID` opens a known discussion. Never choose an agent by terminal recency. Working review includes native untracked files; other supported modes preserve their selected endpoints. Native Git modes have their own diff refresh/settings behavior rather than an immutable editor patch.

Rex browser opening for Plannotator uses Tessera Review's opt-in Rex browser setup. Without --with-review, the editor's --with-rex flag installs editor shortcuts only; the explicit combined command configures both modules. A review is a foreground child of this Neovim process; editor-exit recovery is not guaranteed. Repeated clicks while the same comparison is open are refused; close it before capturing updated content. Native Inbox has its own lifecycle.

### Rex

Install Rex and its CLI separately, then run:

```sh
sh scripts/install.sh --with-rex
```

This adds macOS key forwarding for Neovim, backs up a conflicting Rex configuration, and runs `rex config reload`.

With Review's Rex browser handler selected, Plannotator uses `rex open` to reach the device that owns the terminal pane. Enable Remote Control on that device. The routing does not depend on the selected Desktop / Mobile layout.

Plannotator respects its native browser settings. In a plain SSH session, use its documented forwarding/publication mechanism.

### Images and PDF

Use a terminal supporting Kitty Graphics Protocol. PDF pages are rendered as images, so text selection and document search are unavailable. Markdown rendering also works without image support.

### AI usage reports

Reports require your own Codex or Claude data. Installing this configuration does not install those applications, create accounts, or provide authentication. Usage totals do not represent an exact remaining subscription allowance.

## Updates and versions

```sh
cd "$HOME/tessera-nvim"
git pull --ff-only
sh scripts/install.sh
```

If --ff-only refuses an older checkout after a history replacement, preserve that checkout and any local changes, clone into a new persistent directory, and rerun setup there. Do not delete the old checkout until the new installation passes.

The legacy bash scripts/setup-nvim entry point remains supported.

The saved browser provider is preserved; use `--browser-review` to change it. Use `--with-rex` again if you installed the Rex configuration. Preserve local edits before updating.

| Component | Version policy |
| --- | --- |
| Neovim plugins | Revisions recorded in [nvim-pack-lock.json](nvim/.config/nvim/nvim-pack-lock.json) |
| Plannotator (optional) | Tessera Review owns dependency setup and tested versions |
| Homebrew packages | Use Homebrew's available versions; no exact package-version lock |
| ccusage CLI | Installed when missing; an existing installation is kept |
| Markdown parsers | Built during setup; update with `:TSUpdate markdown markdown_inline` after plugin changes |

The whole toolchain is not fully version-locked. Plugin updates are explicit through `:lua vim.pack.update()`; review their changes and validate the setup afterward.

## Restore a previous configuration

Close Neovim. Move the currently installed configuration aside, then restore the backup path printed by the installer to `$XDG_CONFIG_HOME/nvim`, or `~/.config/nvim`.

If you installed Rex settings, restore its configuration backup in the same way and run `rex config reload`.

Restore or remove the separate tessera/nvim-review settings file if needed. Restoring a config does not remove Homebrew or npm packages. There is no automatic package uninstaller.

## Install from an archive

To share the setup without a Git checkout:

```sh
python3 scripts/export-nvim "$HOME/tessera-nvim.tar.gz"
```

Extract the archive, enter `tessera-nvim`, and run `sh scripts/install.sh`. The same prerequisites apply. Keep the extracted directory in place because Stow links to it.

The archive contains the shared installation guide, configuration, dependency manifest, installer, documentation, checks, and optional Rex settings. It does not include installed dependency binaries or downloaded plugins.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Installer cannot find Homebrew or a compiler | Complete the prerequisites, then rerun setup |
| Startup or plugin error | Keep the installer output and run `:checkhealth` |
| Images are missing | Check terminal graphics support and `:checkhealth snacks` |
| Plannotator does not open on the viewing device | Check `rex open` support and Remote Control on the client |
| A desktop window opens in Mobile layout | Auto also reacts to short windows; select Layout → Desktop |
| An edit is missing from a Git diff | Save the file first; Git reads the files on disk |

For help, [open an issue](https://github.com/naqswell/tessera-nvim/issues). Include macOS and Neovim versions, the terminal/client, terminal dimensions, reproduction steps, and relevant error output. Remove account data and credentials from reports.

Maintained by [@naqswell](https://github.com/naqswell).

## Development checks

```sh
python3 nvim/.config/nvim/tests/check_portable.py
cd nvim/.config/nvim
nvim --headless -u NONE -i NONE -l tests/check_mobile.lua
nvim --headless -u NONE -i NONE -l tests/check_review_ui.lua
nvim --headless -u NONE -i NONE -l tests/check_review_notes.lua
nvim --headless -u NONE -i NONE -l tests/check_last_turn.lua
nvim --headless -u NONE -i NONE -l tests/check_commits.lua
```

The installer check uses temporary directories and substitutes Homebrew, npm, and Rex commands. The opt-in `nvim --headless -u NONE -i NONE -l tests/check_plannotator.lua` check needs Tessera Review and runs native patch reviews without a browser or agent.

UI checks load the installed configuration. See [AGENTS.md](AGENTS.md) for selecting an isolated profile when testing another checkout.

## License and contributions

[MIT](LICENSE) for Tessera code. Dependencies retain their own licenses. See [contributing](CONTRIBUTING.md) and [security reports](SECURITY.md). Historical research is included as dated evidence; Unicode test fixtures intentionally cover non-English filenames.
