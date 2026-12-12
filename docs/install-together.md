# Install Tessera

From the repository root, run `./install.sh` or use the
[profile and component guide](https://github.com/naqswell/tessera#installation).
The new installer makes self-contained builds. It never runs the legacy
installers below. It needs Python 3.9+, and Git and Neovim 0.12+ for the
editor. Put Cargo and rustup on PATH for native components. Run `rustup show`
in `modules/review` before building Review or Agent. Use macOS with the
Command Line Tools. For search and previews see `modules/nvim/Brewfile.nvim`.

## Optional Neovim plugins

With `nvim` selected, Review, Jira and Agent load only when selected.
Agent requires the host and Review runtime but not the Review UI. For a
custom editor, add `shared/ui-core`, optionally `shared/nvim-presentation`,
and `modules/jira/nvim` or `modules/review/nvim` to `runtimepath` and follow
the plugin README. Add the installed `current/bin` to PATH. No credential,
hook, service or session is configured by the installer.

## Legacy standalone installers

These commands target the default editor and shell, unlike the isolated
`tessera` launcher. Keep the checkout in place. The editor installer uses
Homebrew and Stow, backs up conflicting configuration, and installs the
host without optional plugins. The Review installer links commands under
`~/.local/bin`, adds a zsh PATH block and installs native Plannotator
if missing. Select only one recipe:

```sh
sh modules/nvim/scripts/install.sh --browser-review none
sh modules/review/scripts/install.sh
sh modules/nvim/scripts/install.sh --with-review "$PWD/modules/review"
```

Inside a standalone editor archive use `sh scripts/install.sh` instead.
`--with-rex` on the legacy installers configures editor shortcuts or
browser routing respectively. See the module READMEs for reversal steps.
Keep existing installations until the new launcher and commands are verified.
