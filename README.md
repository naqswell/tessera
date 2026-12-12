# Tessera Agent

A project panel for inspecting an assigned session, reading captured
replies and opening changes in Neovim. See the [plugin setup and
configuration examples](nvim/README.md).

## Mobile demo

The mobile integration uses `mobile-ide` in the editor and Review
repositories. Use macOS, Git, Neovim 0.12.7, Rust/rustup and a mouse-capable
terminal. Run these commands in a new directory. The first launch downloads
the editor plugins into an isolated data directory.

```sh
git clone -b mobile-ide https://github.com/naqswell/tessera-nvim.git
git clone -b mobile-ide https://github.com/naqswell/tessera-review.git
git clone https://github.com/naqswell/tessera-ui-core.git
git clone https://github.com/naqswell/tessera-nvim-presentation.git
git clone https://github.com/naqswell/tessera-jira.git
git clone https://github.com/naqswell/tessera-agent.git
cargo build --locked --manifest-path tessera-jira/access/Cargo.toml
cargo build --locked --manifest-path tessera-jira/handoff/Cargo.toml
(cd tessera-review && cargo build --locked)
sh tessera-agent/examples/mobile.sh "$PWD"
```

Open **Jira → DEMO-1**, return to **Project**, then open **Agent** to
see the issue. **No assigned agent** is expected. In **Changes**, tap
the filename with **▾**, choose an edit and tap **[+]** to draft a note.
Open **Review → Drafts** to inspect it. This example uses a temporary Git
repository and synthetic Jira data; it does not configure a delivery
provider. The temporary project, editor data and drafts are removed on exit.

For a persistent setup, see the [host](https://github.com/naqswell/tessera-nvim/tree/mobile-ide),
[Review](https://github.com/naqswell/tessera-review/tree/mobile-ide/nvim)
and [Jira](https://github.com/naqswell/tessera-jira/tree/main/nvim) guides.

## First use

1. Configure the host and the Review runtime paths as described in the
   plugin guide. Leave `messages = false` for a read-only first run.
2. Open a Git worktree and tap **Agent**. Without an assignment, expect
   **No assigned agent**. Connect the optional chooser to select a session.
3. Tap **Refresh**. If a reply was captured, tap it to read the full text.
   **Changes** opens the current unstaged diff when the host adapter is
   configured. **Review** opens the separate plugin when available.

An issue shown by the optional Jira adapter is context, not an assignment.
The panel does not start a provider. To disable the module, remove its
setup and runtime-path entry from your configuration and restart Neovim.
