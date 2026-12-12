# Working with Tessera Neovim

## Documentation is part of the change

For each user-visible change, check the root README, editor guide, installation,
update and removal instructions, examples and relevant module contracts. Keep
button names and defaults aligned with the code. Distinguish a clean clone
from a development setup with local plugins. Verify links against the files
being shipped and check example commands in an isolated environment. Before
reporting publication, verify the remote revision; local edits are not a release.

## Installing for a user

Use this workflow when asked to install, move or update the setup.

1. Read the installation section in `README.md`. Inspect the target OS, Homebrew, `xcrun --find clang`, and existing Neovim configuration. This installer supports macOS. If Homebrew or Command Line Tools are missing, give the user the documented prerequisite step and resume after it completes.
2. Browser review is optional: pass --browser-review none|plannotator. Fresh installations default to none; repeats retain the saved choice. For Plannotator, use an existing pln on PATH, or explicitly select --with-review PATH to install that local Tessera Review checkout first and connect it. Read its AGENTS.md before composing the modules. See docs/install-together.md. Do not install a second browser viewer or infer an agent session.

3. Clone this repository to a persistent directory chosen by the user, or use the existing checkout. Run `sh scripts/install.sh` from its root, adding the selected --browser-review option. The script installs dependencies, backs up conflicting configuration, links the config with Stow, restores the plugin lock after bootstrap, and checks the first startup. Keep this directory in place because the installed configuration links to it.
4. If the user requested Rex integration and the Rex CLI is installed, add --with-rex to that editor installation command; preserve the selected --browser-review option. With --with-review, the same --with-rex flag also configures Review browser routing; without it, only editor shortcuts are selected. This also backs up and links the Rex configuration and reloads it. Otherwise the default installation leaves terminal configuration alone.
5. Read the command's exit status and output. Installation is complete only after its built-in `PASS` check and final success message. Report the checkout path, any backup paths, and the need to restart Neovim. If the installer fails, resolve the reported dependency/startup failure before reporting success.
6. For phone browser integration, consult **Browser review: Plannotator** in `nvim/.config/nvim/README.md`. Rex routes links to the client owning the terminal. Remote Control is a setting on that client. An unavailable phone is a manual verification limit, not a successful phone test.

AI usage reports read the user's own local Codex/Claude data. Accounts, credentials, histories, caches and third-party application installers are outside this repository. Image/PDF display needs a terminal supporting Kitty Graphics Protocol.

## Changing the configuration

The live configuration is in `nvim/.config/nvim`. Keep desktop and phone controls usable by mouse, keep text on buttons, preserve file/diff state when switching layouts, and derive mobile layout from terminal dimensions. Browser routing must follow the viewing device, independently of the selected UI layout.

Use the existing Lua modules and pinned plugin APIs. Keep integrations self-contained and use optional capabilities when available; machine names, absolute home paths and private helper commands belong outside this setup.

After changing installation or packaging, run `python3 nvim/.config/nvim/tests/check_portable.py`. It installs a standalone archive into temporary XDG directories, with Homebrew, npm, Rex and browser launchers replaced in checks. `NVIM_PORTABLE_COLD=1` also downloads plugins and builds parsers in an empty data profile.

For UI changes, run affected checks from `nvim/.config/nvim`: `nvim --headless -u NONE -i NONE -l tests/check_mobile.lua`, `check_mouse.lua`, `check_branches.lua`, `check_commits.lua`, `check_layout_state.lua`, `check_media.lua`, `check_file_return.lua`, `check_review_ui.lua`, or `check_theme.lua`. These checks load the installed config, so use an isolated `XDG_CONFIG_HOME` containing a symlink to the checkout when testing a different checkout. `check_file_return.lua` covers mobile Files return after closing tabs. check_review_ui.lua covers compact browser controls; the opt-in check_plannotator.lua uses native loopback review servers without a browser or agent.

For `check_ui.lua`, use `NVIM_UI=desktop nvim --headless -i NONE '+lua local ok, err = pcall(dofile, vim.fn.stdpath("config") .. "/tests/check_ui.lua"); if not ok then print(err); vim.cmd("cquit 1") end' '+qa!'`.

Run `git diff --check` before completing changes. Document the observable behavior and the checks actually performed.

## Module boundaries

Provider settings live in XDG_CONFIG_HOME/tessera/nvim-review, outside the shared checkout. Keep the editor usable without browser review or Rex. The bundled media and usage dependencies are not separate profiles yet. Use native Git-backed review for working (including untracked), staged, base-to-HEAD and last HEAD commit comparisons. Keep arbitrary history as an exact static patch. The final-result adapter can forward its ordinary feedback to an explicit worktree assignment. Never substitute a different range. Without an assignment, static patch feedback returns to Neovim. With the tested final-result adapter, native Send Feedback reaches that exact assigned native Inbox session. Do not make a Threads tab a required step. Do not modify or inject UI into Plannotator. Native agent-published Inbox reviews preserve their supported delivery. Native Inbox also supports person-authored local comments followed by an explicit agent picker (secondary Inbox in the mobile General menu). Final-result transfer for an exact selected patch requires the explicit tested worktree assignment; do not infer one from the terminal. Run check_plannotator.lua only with the pinned native dependency, and distinguish HTTP diff capture from rendered browser/agent evidence.

The primary browser UI is stock Plannotator with its ordinary Send Feedback action, including global comments. First-use recipient selection belongs to Tessera Neovim; native Inbox owns delivery. No UI injection, agent guessing or automatic replay is allowed. Run check_review_agent.lua for assignment/cancellation changes as well as the affected review checks.

Editor notes are Neovim-owned UI and state: local drafts in ordinary files or either diff side, with explicit Notes/Send delivery through `pln note`. Saving must never send and must never modify stock Plannotator. Keep anchors immutable and show **Code changed** rather than re-anchoring. Run check_review_notes.lua with the Rust tests. Last Turn capture is the `last_turn` module and `pln turn`; it must keep the real Git state untouched and must not replace an open review when a new iteration appears. Run check_last_turn.lua. A separate UI/UX polish pass is requested after functional acceptance; do not treat it as permission to change Plannotator.
