# Tessera

A modular Neovim IDE for phone and desktop terminals. Inspect a Jira issue,
check the assigned agent's reply, review edits and prepare a Git commit.
The editor and local drafts work without a connected agent.

[Mobile demo](modules/agent/README.md#mobile-demo) · [Installation details](docs/install-together.md) · [Migration](#migration)

## Installation

On macOS, use Python 3.9+, Git and Neovim 0.12+. Install Rust via rustup
for Review, Jira or Agent. Check `cargo --version` and put `~/.cargo/bin`
on PATH. For search and previews install `ripgrep` and `tree-sitter-cli`;
see the [editor dependencies](modules/nvim/Brewfile.nvim) for media tools.
The first launch downloads the editor plugins.

```sh
git clone https://github.com/naqswell/tessera.git
cd tessera
./install.sh
export PATH="$HOME/.local/opt/tessera/current/bin:$PATH"
tessera
```

Toggle components by number and press Enter to preview. Confirm with `y`.
Keep the PATH line in your shell configuration if desired. The launcher
uses its own configuration and leaves your normal `nvim` command alone.

For automation choose **one** command. Each selection replaces the active
set at that prefix. Add `--dry-run` to inspect dependencies.

```sh
./install.sh --profile minimal             # editor and shared UI
./install.sh --profile default             # editor, Review and Agent
./install.sh --profile full                # also Jira
./install.sh --modules nvim,review,agent
./install.sh --modules jira                # access and handoff CLI only
./install.sh --modules review              # pln and native runtime
./install.sh --modules nvim,review,browser # existing Plannotator on PATH
./install.sh --modules nvim,rex            # export Rex shortcuts for opt-in loading
```

| Component | Usage |
| --- | --- |
| [Neovim](modules/nvim) | `NVIM_UI=mobile tessera` in a Git worktree. Open **Changes** and select a file. |
| [Review](modules/review/nvim) | Select an edited line → **[+] → Save draft**. Inspect **Review → Drafts** before sending. |
| [Agent](modules/agent) | Includes the editor and Review runtime. The Review UI is optional. Open **Agent** to inspect the explicit assignment. |
| [Jira](modules/jira) | Run `tessera-jira-access --help`. With the editor, configure [profiles and projects](modules/jira/nvim); unconfigured projects are disabled. |
| [Browser](modules/review/docs/manual-review.md) | Includes Review. With native Plannotator installed, run `pln uncommitted` from your project. |
| [Rex](modules/nvim/rex) | Includes the editor. Add the printed `dofile` to Rex's init.lua to enable shortcuts. Remove it before deselecting Rex. |

The editor includes [UI Core](shared/ui-core/.github/README.md) and
[Presentation](shared/nvim-presentation/.github/README.md). To use a plugin
in your own configuration see the [plugin guide](docs/install-together.md#optional-neovim-plugins).
Optional `$XDG_CONFIG_HOME/tessera/local.lua` (default `~/.config/tessera/local.lua`)
returns a table, e.g. `return { messages = false, jira = { profiles = {}, projects = {} } }`.
No provider, credentials, hooks or session are set up automatically.

## Update and removal

```sh
git pull --ff-only
./install.sh --update
```

Reuse `--prefix /absolute/path` for custom installations. `--update` rebuilds
the saved selection. Each successful build switches `current` to a new
`build-*` directory. Older builds remain available for rollback: put the
previous build's `bin` first on PATH. After closing old processes, remove
unused builds. To uninstall, remove the PATH and Rex entries and delete
only the dedicated installation prefix. User data, local.lua and external
tools are separate.

## Migration

This repository includes the original Git histories of all six projects,
including both `main` and `mobile-ide` for the editor and Review. The module
directories use the mobile code. Clone once in a new directory, try the
launcher, and verify `command -v tessera` and `command -v pln` if selected.
Keep old checkouts while Stow or command links reference them. The
[standalone scripts](docs/install-together.md#legacy-standalone-installers)
remain available for existing installations.
