# Tessera Jira

Read Jira issues and their comments in Neovim, save a local snapshot and
optionally prepare an instruction for an explicitly selected agent.
The Rust access command also works without Neovim. Jira stays off for
unconfigured projects.

[Installation and removal](docs/installation.md) · [Neovim profiles](nvim/README.md) ·
[Tests](docs/testing.md) · [Full mobile demo](../agent/README.md#mobile-demo)

## Build and offline demo

In the modular editor, [project task rules](../../README.md#project-task-rules)
optionally add **Start task** to an issue. The host can name the branch
using the displayed issue's type, key and summary. Git creation belongs to the host.
The standalone reader and access executable need no Git configuration.
In the mobile bundle, open **Comments** to read the discussion without
saving it. **Back** returns to the issue; **Prepare** saves a separate snapshot.

Use Rust with Cargo, Git and Neovim 0.11+ on macOS. From an empty directory:

```sh
git clone https://github.com/naqswell/tessera.git "$HOME/tessera"
cd "$HOME/tessera/modules/jira"
export TESSERA_UI_CORE="$HOME/tessera/shared/ui-core"
cargo build --locked --manifest-path access/Cargo.toml
sh scripts/demo.sh
```

Open **DEMO-1**, read the comments and return to the list. This uses synthetic
data and isolated editor state. Exit Neovim before trying the optional local
draft workflow in the same shell:

```sh
cargo build --locked --manifest-path handoff/Cargo.toml
sh scripts/demo.sh --with-handoff
```

Choose **DEMO-1 → To agent**, enter an instruction and tap **Save draft**.
No delivery provider is configured in the demo. Temporary snapshots and
drafts are removed on exit.

## Command-line example

From the repository root after building `access/`:

```sh
TESSERA_JIRA_SOURCE_ID=demo \
TESSERA_JIRA_FIXTURE_DIR="$PWD/fixtures/demo" \
access/target/debug/tessera-jira-access request <<'JSON'
{"schema_version":1,"operation":"context","key":"DEMO-1"}
JSON
```

Expect `ok: true`, source `demo` and the issue context in `data`.

## Select modules independently

| Module | Role |
| --- | --- |
| [Access](access/README.md) | Read-only HTTPS, Jira Server/Data Center REST v2. Cloud is unsupported. |
| [Core](core/README.md) | Shared process protocol, pagination and validation. |
| [Neovim](nvim/README.md) | Per-project profiles, issue reader and frozen snapshots. |
| [Handoff](handoff/README.md) | Local drafts with instructions and complete context. |
| [OpenCode](opencode/README.md) | Optional provider. Check the assigned session and observed directory before explicit Send. |
| [Local adapter](mskmac/README.md) | Optional command transport for environments with an existing compatible helper. |

Standard production connectivity is deployment-specific. See the
[transport boundary](docs/transport-separation.md) and
[delivery contract](docs/opencode-provider-contract.md). Saving a draft
does not send it. Acknowledgement is not proof that a task was completed.
