# Install Tessera

From the repository root, run `./install.sh` or use the
[profile and component guide](https://github.com/naqswell/tessera#installation).
The new installer makes self-contained builds. It never runs the legacy
installers below. It needs Python 3.9+, and Git and Neovim 0.12+ for the
editor. Put Cargo and rustup on PATH for native components. Run `rustup show`
in `modules/review` before building Review or Agent. Use macOS with the
Command Line Tools. For search and previews see `modules/nvim/Brewfile.nvim`.

## Build management

With the modular editor, `tessera doctor` checks executable and file
availability, including both shared UI packages, without contacting a provider.
`tessera editor` returns from a linked Rex shell or reports a missing link.
Use `tessera -- editor` for a file with that name. `tessera modules` lists builds
and their explicit selections (`*` is active). Use `./install.sh --modules nvim,agent,review,browser`
to replace the selection, `./install.sh --update` to rebuild it, or
`tessera rollback build-XXXXXXXX` with a listed name.
Preview a switch with `./install.sh --rollback build-XXXXXXXX --dry-run`.
Use `tessera -- modules` to edit a file named `modules`. For a custom
prefix, pass the same `--prefix` on every installer invocation.
Rollback does not migrate user data. Remove any Rex shortcut reference
before switching away from Rex. Close old editors before removing builds.

## Optional Neovim plugins

With `nvim` selected, Review, Jira and Agent load only when selected.
The editor includes **Task workspace** without additional packages.
For all three optional summaries use `./install.sh --profile full`.
Reselect `--profile minimal` to keep only the editor and shared UI.
Mobile task navigation, the reduced file header and contextual selection
actions are enabled together in the modular editor. Return
`{ task_navigation = false }` from `local.lua` to use the previous layout.
Existing standalone users can opt in with `vim.g.tessera_task_navigation = true`.
The modular launcher wires Agent and Review into the notification center.
Include `rex` to report status in a Rex terminal. No Rex configuration
file is required for this indicator. To opt out, add `rex_status = false`
to the table returned by `local.lua` and restart Tessera.

For task tabs run `./install.sh --modules nvim,rex,agent,review`, then
start `tessera` in Rex and select **Task → Prepare tabs**. This uses the
existing server and editor block. No settings reload is needed. See
[Rex task tabs](../modules/nvim/README.md#rex-task-tabs) for log files,
return navigation, stored links and removal.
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
