# Tessera Neovim

[Modular installer](../../README.md) · [Mobile demo](../agent/README.md#mobile-demo)

The standalone installation below uses the legacy installer.

A mouse-friendly Neovim setup for macOS with a VS Code / IntelliJ IDEA-inspired layout.
The same configuration adapts to desktop windows and phone terminals.

## Project task rules

The modular `nvim,jira` installation supports optional
[`task_rules` in local.lua](../../README.md#project-task-rules). Each key
is an absolute path to an existing Git root matching the canonical Jira
project. Each rule requires `base` (a local branch). `branch` defaults to
`{key}`, `folder` to `<project>-{key}`. Both templates must contain `{key}`;
use ASCII letters, digits, `_`, `-`, `.` and, for branches only, `/`.
`parent` can point to an existing absolute directory outside the checkout;
the default is the checkout's parent. For a second project use another entry,
e.g. `[vim.fn.expand('~/Projects/app')] = { base = 'main', branch = 'fix/{key}' }`.

Branch templates also accept `{type}` and `{topic}`. `Bug`, `Баг` and
`Ошибка` map to `bugfix`; `Story`, `Task`, `История` and `Задача` to `feature`.
`types` overrides exact Jira type names. Unknown types block creation
when `{type}` is used. `topics` maps exact summaries to English phrases.
For recurring patterns add a local function inside the project rule:

```lua
topic = function(issue)
  if issue.summary:find('нулевое количество', 1, true) then
    return 'Handle zero quantity'
  end
end,
```

The function receives `key`, `type` and `summary` after an exact lookup
miss. Return a short English phrase or nil to use the summary. Keep the
function fast and local. Tessera joins up to eight ASCII words with hyphens
(60 characters max) and lowercases them. Non-ASCII or unusable suggestions
ask for English input. A mixed title such as `Пустая корзина в SDK` is
never shortened to just `sdk` or transliterated. An invalid manual topic
stays editable. The entire branch must be ASCII, including custom prefixes.
There is no automatic translation service. Set
`edit_topic = true` to edit every suggestion before preview.

**Start task** shows the exact local commit, branch and path. **Back**
cancels. **Create** rechecks the preview, reserves a new directory and
creates a new branch there. Missing or moved bases and occupied names stop
creation. After a Git failure inspect the path and branch before retrying;
there is no destructive cleanup. On success Files opens the checkout if
the source window is still available. Open a file there for **Task → Agent**.
Jira stays bound to its origin; a new checkout needs its own explicit Jira
binding. Removing a rule and restarting disables creation for that project.

## Task workspace

Open **Task** on the mobile project screen, **Task workspace** from the editor's
General menu, or use `:TaskWorkspace` in a project file. The editor alone
provides Git summaries and actions. The [modular installer](../../README.md)
adds Jira, Agent and Review through their project status providers. Removing
one from the selection removes its contribution on the next editor launch.
There is no separate workspace database or setup step.

The first action is suggested from available local information:
conflicts, requests for attention (such as a waiting agent or open remarks),
unstaged edits, staging or branch status. The **Next** detail names the
module or Git state behind the suggestion. It does not send or publish.
Notifications keep the visible event and cursor anchored as newer events
arrive, while that event remains in the session history.
Tap **↻** beside the project name or **Refresh** to reread the worktree and module summaries. The active Jira
issue is a navigation aid, not an automatic binding to a branch or agent.

### One-handed navigation

The modular Git start screen puts **Current task** (**Task** in compact layouts)
and **Switch task** first. Tall screens show one action per row with hints.
Names and hints share fixed columns. Each row is one touch target. On
shorter screens paired actions share equal widths when the labels fit.
Menu icons, checkmarks and focus indicators have a dedicated gutter.
Wrapped panel text keeps its indentation; Files preserves tree indentation
when a status badge appears.
In Jira, use **Comments** to read the discussion and **Actions** for
secondary commands. In Agent, **Reply** sits beneath the message.
**Agent → Plan** supports local approval and edit requests without a browser.
In the modular phone layout (30+ columns, 15+ usable rows), **Changes**
shows a file list with **Back** and **More**. Tap a file to read its patch.
The counter and bottom file arrows follow the filter. With Review enabled,
use **Comment** and **Seen** below the code. On the last file, **List**
returns to the overview without changing review marks. Use **More → Compare
changes** to switch Git views or **More → Publish → Prepare commit** to stage.
Use **More tools** for file search, Git and other utilities. In Task,
**More tools** expands commit, publication and Rex controls. Tap the rows
directly in Task and Agent. The bottom bar appears in files at 34 or
more columns with at least 15 usable rows. Files stays left. **Shell**
opens the linked Rex terminal; without Rex, **Agent** opens the panel.
**Task → Agent** always targets the panel. **Diff** becomes **Changes**
at 37 columns. Buttons highlight on press; dragging cancels the tap.
Compact layouts give space back to the editor. Disable
the bar with `task_navigation = false` in the modular `local.lua`.

When available, **← Back** is the first control at the left edge of the header.
The far-right **×** closes the active file. On narrow screens use **More → Close file**.
In Changes, wider arrow targets take priority over extra review shortcuts.
Use **More** for actions that do not fit the current width.
On full-height mobile panels from 43 columns, the modular layout widens
the corner controls. In Review, tap **Code** to inspect a note's original
excerpt and **← Back** to resume writing.
Choose **Later** to return to the source without saving. Task can suggest
**Resume note** for this worktree, even after switching to another task.
In **Task → Agent**, **Switch task** returns to the Agent panel for the
selected open worktree without reassigning its recipient.
In ordinary files this layout folds the action toolbar into the file header,
freeing three rows. **More → General → Show toolbar** restores it. Drag over
text to reveal **Copy**, **Add note** (when available on a saved
file) and **Done**. For a range longer than the viewport, choose **More →
Select lines**, tap the first line, scroll, then tap the last line. Only
this mode offers **Start** or **End** to choose the endpoint to adjust.
When the bottom bar is hidden and the file tabs fit at 29+ columns,
selection actions use the tab row. **Done** restores the tabs. With the
keyboard open, the compact header keeps **Save** available from 31
columns on editable text files with the action toolbar collapsed.

**Task → Switch task**, **General → Switch task** or `:Tasks` groups listed
files by canonical Git worktree. Each entry shows the most recently
visited file, available branch and notification status; `●` indicates
unsaved changes. Selection restores that file's saved view in this editor.
**Browse worktrees** opens Files for another local checkout without changing
branches or the working directory. Choose a file there to make it active.
On mobile, each editor tab keeps a separate Files view per worktree.
For example, browse a folder in checkout A, open a file in B, then switch
back to A and tap **Files** to resume that folder. Opening a preview in
another checkout pins the previous checkout's preview. **←** uses the
specific view from which the file was opened.
This list uses the current Neovim session, not other editor processes.

For one-tap access, use **Switch** in the task bar or, when Agent and
Review fill that bar, in the status line. A number beside the agent state
counts unread events in the current worktree. Tap the count to open
Notifications. With no unread events, tap the agent state to open Task.
On narrow screens **Busy**, **Ask** and **Err** indicate work in progress,
a reply request and an error respectively.
When space is tight **●** replaces **● Unsaved** beside the status controls.

## Rex task tabs

Select `rex` in the modular installer and start `tessera` in a Rex terminal
at the project root. Open **Task → More tools → Prepare tabs** on mobile
or **Task → Prepare tabs** on desktop. The existing terminal
stays in focus. Two full-width tabs are created in its Rex session:

- **Agent terminal** opens a shell at the worktree. Run or resume the
  intended agent yourself. A tab is not an agent assignment.
- **Logs** opens another shell for a log command, or follows a configured
  file with `/usr/bin/tail -n 100 -F`. To opt in, add this field to the
  table in `~/.config/tessera/local.lua` before creating the tab:

```lua
return {
  rex_logs = {
    ["/absolute/worktree"] = "/absolute/path/to/app.log",
  },
}
```

Use the canonical worktree path and an existing regular file. Configuration
applies on creation; close the old Logs tab yourself before changing its
command. Selecting either row creates only that tab if needed. Use Rex's
tab picker to switch back without interrupting a process. At a shell prompt
in either tab, `tessera editor` focuses the original editor block. An
unlinked shell reports a missing link instead of launching another editor.
To edit a file literally named `editor`, use `tessera -- editor`.

Links are scoped to the editor's `REX_BLOCK` and worktree. Under
`stdpath('state')/rex-workspaces`, Tessera stores returned block IDs and
pending creation keys, not terminal contents. Renaming tabs preserves
links. Closed tabs can be recreated. A tab moved to another session must
be returned first. On an uncertain creation, inspect Rex before choosing
**Reset link**; this forgets the pending creation without closing any tabs.
No client selection or Rex keyboard configuration is required. To remove
the integration, close unwanted tabs in Rex, deselect `rex`, and optionally
remove the saved links after closing the editor.

## Notifications and Rex

Open **Project → More tools → Notifications** (30 columns or wider), **Task → Notifications**,
**General → Notifications** or `:TaskNotifications`. Each view filters the
editor's last 60 events to one canonical worktree. Tap an event to mark it
read and open the corresponding section in its current state. **Mark all
read** covers only this worktree's listed events. Reading is local and does
not acknowledge messages to an agent. **Unread** hides read events;
**Show all** restores history. A current reply request can open the
Agent reply editor if messaging is available. Editor exit discards history.

The modular launcher connects Agent and Review events: observed turn endings,
reply requests from a matching activity adapter, plan results and completed
browser reviews. Publication adds successful pushes and PRs. **CI status**
records failures, timeouts and action requests on demand, once per retained
run attempt. There is no background GitHub polling.

With `./install.sh --modules nvim,agent,review,rex,browser` and `REX_BLOCK`
present, the launcher enables [OSC 7501](https://www.superlogical.com/rex/docs/build/program-status).
One record per editor aggregates its worktrees. Unread questions take
precedence over errors, then results. Otherwise it shows observed active
work or clears the record. Only generic status and an unread count leave
the editor, without paths, issue text, comments or session IDs. The
terminal controls presentation; this is not a locked-phone push service.
No Rex client routing or Remote Control is required for status.

Disable it by returning `rex_status = false` alongside existing options
in `~/.config/tessera/local.lua`, then restart the editor. Deselecting
`rex` also disables reporting. Normal exit clears only Tessera's own
record. Local notifications remain available without Rex.

## GitHub publication

On the modular mobile project screen open **More tools → Publish** or
**Git → Publish**. **Branch status** also works offline without GitHub or `gh`.
It compares HEAD with the local upstream reference, which can differ from
the publication target. Refresh rereads local Git state without fetching.

**Publish → Prepare commit** starts with file selection. Stage files to see
the message row and Preview. **Message** suggests an editable subject from the staged
file or count. Commit remains local. In the Git or Changes menu choose
**Publish** with a named branch and a single GitHub.com `origin` push URL
(HTTPS or SSH). **Push** previews the branch, commit and recent history
before a normal single-branch push. No force push or automatic upstream setup.
**Create PR** requires the current commit already on that remote branch.
Edit the title, then confirm the default base branch and head. GitHub
resolves the branch at creation time. **CI status** reads up to 20 GitHub
Actions runs for the local HEAD. Tap a run to read its first 100 jobs,
with failed jobs first and failed or running steps beneath them. **Refresh**
inside a run checks that exact attempt. **Back → Refresh** reloads the list
so you can select a newer attempt. No job logs are downloaded.
PR and CI require an authenticated `gh`
on PATH. The installer does not configure authentication or change remotes.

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
**More → Compare changes → Staged** shows what is in the index. Reading either view needs no agent.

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
git clone https://github.com/naqswell/tessera.git "$HOME/tessera"
cd "$HOME/tessera/modules/nvim"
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

> Install https://github.com/naqswell/tessera/tree/main/modules/nvim on this Mac. Read the repository's AGENTS.md, preserve my existing configuration, run the installer, and verify that the first-startup check passes.

For Rex shortcuts, add: "Include Rex integration." For browser review, select Plannotator; otherwise no provider is installed on a fresh setup.

[AGENTS.md](AGENTS.md) contains the installation and verification workflow.

## Optional integrations

### Optional Plannotator browser review

Recommended composition: Changes / Diffview inside Neovim, Plannotator in the browser for annotations and native agent feedback.

The editor works on its own. For a combined installation, use one checkout and call the editor's installer with the selected local Review checkout:

```sh
# Use the same checkout.
# Reuse the tessera-nvim checkout installed above:
sh "$HOME/tessera/modules/nvim/scripts/install.sh" --with-review "$HOME/tessera/modules/review"
```

Add --with-rex to this same command to configure both the review browser handler and editor shortcuts. A parent-shell PATH reload is not needed for setup itself. Open a new zsh afterward before using the installed commands. See [installing together or separately](docs/install-together.md) for the full recipes and ownership boundaries. If Review is already installed on PATH, --browser-review plannotator enables it without rerunning its installer.

To disable browser review while retaining the editor:

```sh
sh scripts/install.sh --browser-review none
```

Plannotator requires the independently installed [Tessera Review](https://github.com/naqswell/tessera/tree/main/modules/review) command; the editor installer only runs that module installer when --with-review PATH is explicitly selected; it never clones a repository or installs agent hooks. The editor remains usable without browser review. GNU Stow restow removes obsolete owned links during upgrades and keeps unrelated user files.

Use **Changes → Compare** or **More → Compare changes** to switch scope. Select a commit to inspect its files and diff. Merge commits compare against their first parent; selection does not check out or edit the worktree.

**Review** opens the editor overview. With browser review enabled choose **Review in browser** there, or **Plannotator** directly from the comparison menu. On a phone, find **Inbox** in General.

Choose a comparison in Neovim, then press **Review**. On an ordinary file Review opens the explicit Review scope list; inside an explicit Changes range it opens Plannotator for that exact range. Current unstaged changes (including untracked files), staged changes, the last HEAD commit and base-to-HEAD comparisons open in native Git-backed Plannotator modes. No main/master/develop name is assumed. Save buffers first. Capture does not stage, commit or modify task files.

On first **Review**, choose an explicitly connected agent for this worktree, or **Inspect only**. Later reviews retain that assignment. Use `:ReviewAgent` to change it; terminal users can run `pln agent`. The native Inbox and official harness integration must already be connected. Neovim can run in a normal terminal; `!nvim` does not create an assignment.

Use the ordinary Plannotator diff and **Send Feedback**. Global, file and line comments reach the assigned session through Tessera Review's foreground adapter and native Inbox. No Threads navigation, copied prompts or browser UI changes are required. The browser title includes the recipient prefix. Native Approve notifies that recipient; Dismiss and empty feedback send nothing. Native Inbox acceptance and successful agent processing are separate states; `:BrowserReviewResult` retains output/receipt details.

With editor notes enabled, tap a saved line, **[+] → Save draft**, then open **Drafts**. Check the original excerpt and recipient before explicitly sending selected comments. A changed excerpt is marked **Code changed**. Retrying an unconfirmed delivery reuses the original receipt. See [editor notes](https://github.com/naqswell/tessera/blob/main/modules/review/docs/editor-notes.md).

Arbitrary historical ranges remain exact static snapshots and use the same final-feedback adapter; no different range is substituted. Without an assignment review is local. A disconnected assigned recipient is an explicit failure, with no fallback to another session. See [manual feedback](https://github.com/naqswell/tessera/blob/main/modules/review/docs/manual-feedback.md) for setup, statuses and same-key retry.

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

Use a terminal supporting Kitty Graphics Protocol. PDF pages are rendered as images, so text selection and document search are unavailable. Markdown rendering also works without image support. Interactive startup reuses available Neovim Markdown parsers and only requests missing ones.

### AI usage reports

Reports require your own Codex or Claude data. Installing this configuration does not install those applications, create accounts, or provide authentication. Usage totals do not represent an exact remaining subscription allowance.

## Updates and versions

```sh
cd "$HOME/tessera/modules/nvim"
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

For help, [open an issue](https://github.com/naqswell/tessera/issues). Include macOS and Neovim versions, the terminal/client, terminal dimensions, reproduction steps, and relevant error output. Remove account data and credentials from reports.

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
