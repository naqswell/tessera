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
The first launch downloads the editor plugins. Bundled Markdown parsers
are reused when available.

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
./install.sh --modules rex,browser         # editor, Review and Rex browser routing
./install.sh --modules nvim,rex            # export Rex shortcuts for opt-in loading
```

| Component | Usage |
| --- | --- |
| [Neovim](modules/nvim) | `NVIM_UI=mobile tessera` in a Git worktree. Open **Changes** and select a file. |
| [Review](modules/review/nvim) | Select an edited line → **[+] → Code** to see the original excerpt. **Save draft** keeps the comment local. Tap a draft in **Review → Drafts** to edit or change its inclusion before confirming delivery. |
| [Agent](modules/agent) | Includes the editor and Review runtime. The Review UI is optional. Open **Agent** to inspect the explicit assignment. |
| [Jira](modules/jira) | Run `tessera-jira-access --help`. With the editor, configure [profiles and projects](modules/jira/nvim); unconfigured projects are disabled. |
| [Browser](modules/review/docs/manual-review.md) | Includes Review. Use **Review → Review in browser** and **Browser result**, or run `pln uncommitted` from your project. |
| [Rex](modules/nvim/README.md#rex-task-tabs) | Includes the editor. **Task → Prepare tabs** adds Agent and Logs beside the existing editor. The printed `dofile` is optional for shortcuts. Remove it before deselecting Rex. |

With both `rex` and `browser`, the installed `pln` selects `rex-open` inside
Rex only when `BROWSER` and `PLANNOTATOR_BROWSER` are empty. Existing browser
preferences win. No shell changes are needed. See the [integration audit](modules/review/docs/plannotator-audit.md).

The editor includes [UI Core](shared/ui-core/.github/README.md) and
[Presentation](shared/nvim-presentation/.github/README.md). To use a plugin
in your own configuration see the [plugin guide](docs/install-together.md#optional-neovim-plugins).
Optional `$XDG_CONFIG_HOME/tessera/local.lua` (default `~/.config/tessera/local.lua`)
returns a table, e.g. `return { messages = false, jira = { profiles = {}, projects = {} } }`.
No provider, credentials, hooks or session are set up automatically.

### Project task rules

On mobile, open **Jira → issue → Comments** to read the discussion.
**Back** restores the description at the same position. **Actions → Details**
shows dates and configuration. **Prepare** separately saves a local snapshot.

With `nvim` and `jira` installed, add this field to the table in `local.lua`
alongside `jira`. Bind the same checkout in `jira.projects` and restart.

```lua
task_rules = {
  [vim.fn.expand('~/Projects/platsdk')] = {
    base = 'develop', branch = '{type}/{key}-{topic}', folder = 'platsdk-{key}',
    types = { Defect = 'bugfix' },
    topics = { ['Нулевое количество'] = 'Fix zero quantity' },
  },
},
```

**Jira → issue → Start task** previews a new branch and a separate worktree.
For bug `PAY-1661` with the mapped summary, **Create** checks out
`bugfix/PAY-1661-fix-zero-quantity` in the sibling
`platsdk-PAY-1661` at the displayed local `develop` commit. No fetch or
agent assignment. Use English topics only. **Start task** enforces ASCII
branch names. Russian or mixed-language titles need an English mapping or
manual English input; there is no transliteration. Remove the rule to hide the action; existing worktrees
remain. See [project rules](modules/nvim/README.md#project-task-rules).

## From plan to publication

Open **Current task** on Project (**Task** or **Task workspace** in compact layouts), or `:TaskWorkspace` from a
project file. The screen combines local Git state with the active Jira issue,
agent and plan status, and Review counts when those modules are enabled.
The highlighted action shows its reason under **Next**. Tap it to inspect
the next step. Tap **↻** beside the project name or **Refresh** to reread local
state. See the [workspace guide](modules/nvim/README.md#task-workspace).

On mobile, start with **Task** for the next step or **Switch task** to
change projects. On tall screens, names line up on the left and details
on the right. Tap anywhere in the row. **More tools** holds occasional commands. Open a file to
see the bottom bar with **Files**, **Task**, **Changes** (or **Diff**) and
**Review** when available. **Shell** opens the Rex terminal; **Agent** opens
the agent panel. **Switch task** or
`:Tasks` resumes a file in another open worktree. **Browse worktrees**
lists other local checkouts of the same repository. Mobile **Files**
remembers the last folder, selection and scroll position per worktree
within each editor tab.
With the mobile task bar visible, tap **Switch** to change tasks or the
unread count in the status line to open the current worktree's notifications.
Choose **Unread** to focus on new events and **Show all** to restore history.
In Review, **Later** leaves a note open in memory while you switch tasks.
Return with **Review → Resume note**. Use **Save draft** before quitting.

In the mobile file editor, **← Back** appears at the far left when available.
**Save** and **More** share the file-tab row, with **×** at the far right to close the active file.
Drag to select text and the bottom bar switches to selection actions.
When the bottom bar is hidden, these actions temporarily replace the file
tabs at 29 columns or wider.
For long ranges, use **More → Select lines** and tap the two endpoints.

Open **Notifications** from Task or use `:TaskNotifications`. The modular
editor collects local events for the current session. Selecting `rex`
also enables [Rex activity status](modules/nvim/README.md#notifications-and-rex)
inside Rex. Set `rex_status = false` in `local.lua` to disable the indicator.

From a mobile editor running in Rex, select **Task → More tools → Prepare tabs**. Open
**Agent terminal** or **Logs** to resume that worktree's tab. Use the Rex
tab picker or `tessera editor` from a linked shell to return. These are
workspace terminals; assigning an Inbox recipient remains a separate step.
In **Task → Agent**, tap **Last reply** to read the full response or
**Switch task** to open another worktree's Agent panel. **Change agent**
changes the current task's assignment through the session picker.
Short replies appear inline. Use **Reply** below a message to compose and
preview a response before sending.
Outside a linked shell, `tessera editor` reports the missing link. To open
a file named `editor`, use `tessera -- editor`.

For the combined workflow use `./install.sh --modules nvim,agent,review,jira,browser,rex`.
Ask the assigned agent to save a proposal in `PLAN.md` at the worktree root.
In **Agent → Plan** on mobile, tap **Approve** or **Request edits**.
**Actions → Review plan** opens the browser when installed. Decisions are local
until you choose **Preview message → Send** (requires `messages = true`).
This file workflow is separate from a harness's native `submit_plan`.
See [Agent](modules/agent/nvim) for status and assignment requirements.

Open **Review → Turn history** to compare completed iterations, then
**Check fixes → Remaining → Code** to inspect outstanding feedback.
On a phone, **Changes** opens the file list or goes straight to the only
changed file. Tap the **▾ filename** to jump between edits. Use the bottom
row to switch files, comment or mark a file **Seen**. **Back** returns
to the list. **More → Compare changes** switches Git views and
**More → Publish** opens the commit and publication steps.
In **Review**, tap the rows directly, from **Changes** through **Commit check**.
On mobile, **Project → More tools → Publish → Branch status** shows the locally tracked
branch and ahead/behind counts without fetching. Use **Prepare commit** for
a local commit. The modular **Publish** menu groups **Prepare commit**, **Push**,
**Create PR** and **CI status** in order. **Git → Publish** offers separate
push and pull request previews and GitHub Actions status for HEAD.
Tap a CI run to see its jobs and failed steps, then **Refresh** to
check the same attempt again.
See [GitHub publication](modules/nvim/README.md#github-publication).

## Update and removal

```sh
git pull --ff-only
./install.sh --update
tessera doctor
tessera modules
# Replace build-XXXXXXXX with a listed build name:
tessera rollback build-XXXXXXXX
```

Reuse `--prefix /absolute/path` for custom installations. `--update` rebuilds
the saved selection. Each successful build switches `current` to a new
`build-*` directory. For CLI-only or older builds use `./install.sh --doctor`,
`--list-builds` or `--rollback build-XXXXXXXX` instead. Rollback switches
the entire selection for new processes. After closing old processes, remove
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
