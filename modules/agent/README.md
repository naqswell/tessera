# Tessera Agent

A project panel for inspecting an assigned session, reading captured
replies and opening changes in Neovim. See the [plugin setup and
configuration examples](nvim/README.md).

With a saved `PLAN.md` at the worktree root, open **Agent → Plan**.
On modular mobile use **Approve** or **Request edits** for an in-memory
decision without a browser. Neither action sends anything.
The modular `agent,browser` selection adds Plannotator approval and
annotation. Use **Preview message** to inspect a decision before sending.

## Mobile demo

From the monorepo root, use macOS, Git, Neovim 0.12.7, Rust/rustup and a mouse-capable
terminal. The first launch downloads
the editor plugins into an isolated data directory.

```sh
cargo build --locked --manifest-path modules/jira/access/Cargo.toml
cargo build --locked --manifest-path modules/jira/handoff/Cargo.toml
(cd modules/review && cargo build --locked)
sh modules/agent/examples/mobile.sh
```

Open **Jira → DEMO-1**, return to **Project**, then open **Task** (Task workspace)
to inspect the selected issue, working changes and Review counts. Tap **Agent** to
see the issue and a synthetic waiting session. Open **Last reply** and
try **Reply → Preview** below the message. Short replies also appear inline.
The demo runtime has no Send operation. In **Changes**, tap
the filename with **▾**, choose an edit and tap **[+]** to draft a note.
Open **Review → Drafts** to inspect it. This example uses a temporary Git
repository and synthetic Jira data; it does not configure a delivery
provider. The temporary project, editor data and drafts are removed on exit.

For a persistent setup, see the [modular installer](../../README.md).
