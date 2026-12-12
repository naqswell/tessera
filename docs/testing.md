# Verification

All default checks are offline. Use a Rust toolchain and Neovim 0.11+ with
`vim.system`; the current local validation environment is Neovim 0.12.7.

## Access module

Run from `access/`:

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test --locked
cargo build --locked
```

The access module's Rust tests cover process and data contracts using fixtures
and fake local executables. They do not contact the real remote helper.

## Editor and composed checks

The plugin's own tests exercise mouse controls, project profile selection,
stale callbacks and local persistence in isolated editor state. Follow
`nvim/README.md` for the module-local command.

From the workspace root, after building the access executable:

```sh
sh scripts/check-composed.sh
```

This starts a clean embedded Neovim with an attached UI grid, driven from an
isolated headless Neovim using temporary XDG directories. It loads
the actual plugin and Rust binary, opens synthetic data through two project
profiles, prepares complete contexts and checks that identical issue keys from
different sources do not overwrite one another. It also checks a disabled
project, changes cwd while a panel is open and refreshes without rerouting.
Mouse events use Neovim's actual `nvim_input_mouse` path, including clicking
wrapped controls after resizing the attached grid to 35 columns.

The composed check is not a physical terminal or human pointer test.
Use `TESSERA_UI_CORE=/path/to/tessera-ui-core sh scripts/demo.sh` for an
interactive, offline mouse check:

1. Click an issue; scroll the description and select text.
2. Use visible Back and Refresh controls.
3. Prepare a context and inspect the saved-local indication.
4. Resize the terminal and repeat navigation.
5. Close the panel without changing the original editor configuration.

The demo's snapshots are temporary and removed on exit.

## Separate review

Before reporting completion, review project/source identity, subprocess cleanup,
pagination, stale asynchronous results, immutable snapshot creation, and
absence of Git/user-configuration side effects.

Production Jira connectivity, remote helper compatibility and agent delivery
are separate opt-in verification. A successful fixture check does not certify
any of them.

## Optional handoff draft checks

Run the same format/Clippy/locked-test checks inside `handoff/`, then build its
debug executable. `sh scripts/check-handoff.sh` composes both Rust executables
with the editor using only synthetic data and temporary local state.

It verifies an explicitly enabled Draft action, separate origin/destination,
exact instruction and authoritative raw context (including a large numeric
field), immutable saving, and absence of delivery controls. The second project
has no handoff capability. These checks do not exercise message delivery.

## Optional OpenCode provider checks

Run format, Clippy, locked tests and build inside `opencode/`. Its Rust
integration tests use temporary state, fake assignment executables and local
HTTP peers; they do not invoke installed agent services.

With all three debug executables built:

```sh
sh scripts/check-delivery.sh
```

This composes the actual executables and editor against a synthetic loopback
peer. It verifies Prepare makes no POST, the preview names the exact recipient,
the transmitted text matches the draft, a lost acknowledgment remains uncertain,
explicit Retry uses the identical request, and Status never reposts accepted
work. Other project profiles remain without delivery controls.

The harness disables double-click interpretation only in its temporary editor
so fast scripted successive actions remain single clicks. It does not change
user mouse settings. The fixture peer has no connection to a live OpenCode
service; passing this check does not verify deployed API/auth compatibility.

## Composition with the responsive host editor

To exercise the real host layout rather than a clean reader, supply its config
directory and an existing Neovim data directory containing installed packages:

```sh
TESSERA_JIRA_TEST_HOST_CONFIG=/path/to/host/nvim/.config/nvim \
TESSERA_JIRA_TEST_HOST_DATA=/path/to/existing/nvim-data \
sh scripts/check-delivery.sh
```

The harness copies the host configuration and its `site` assets into temporary
XDG directories; it does not install the host or modify existing configuration.
The child uses automatic layout, and at 35 columns must retain the reader's
original native window and buffer without host floats or sidebars obscuring it.
Synthetic profiles are explicitly configured before any reader operation.

Visible acceptance additionally restarts the task's test editors in Rex after
code changes, then shows desktop and mobile variants. Existing editor processes
do not automatically reload changed Lua modules. Restart only the explicitly
created test editors, preserving unrelated sessions and unsaved buffers.
