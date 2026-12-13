# User guide

For prerequisites, installation, dependencies, updates, and restoring backups, see the [project README](../../../README.md).
Launch a project with `nvim /path/to/project`.

## Desktop layout

The left activity bar contains Files, Search, Changes, Inbox, Terminal, Usage, and More. Review lives in the file/Changes bar and in More, not as a duplicate rail entry.
When an optional plugin provides `:Jira`, a text **Jira** action also appears in
the desktop activity bar and More → General on mobile (and desktop More).
It opens Jira from the editor's file/window context, not the sidebar or menu.
The Jira plugin owns project binding and reports missing bindings. Without
`:Jira`, these entries are absent; the host does not install or configure Jira.
The entry uses the existing activity-bar styling. Its selected state follows
the current marked `tessera_jira` panel rather than the last button clicked;
More labels the current view `Jira ✓`. Desktop keeps the slim activity rail
beside the original panel window, with Jira visibly highlighted. Mobile keeps
the panel full-width; the status-line **More** opens the existing General
actions menu with `Jira ✓`, Layout, and Close panel.
`tests/check_jira_entry.lua` uses a local command stub to check optional entry
visibility, mouse targets at 40/35 columns, selected-view labels, and original
file/window scope from the sidebar and mobile Files menu, without Jira access.
Explorer sits beside it, file tabs sit above the editor, and the terminal docks below the editor.
Drag panel borders to resize them.

[Bufferline](https://github.com/akinsho/bufferline.nvim) provides file tabs. The editor uses the terminal's background, text, and 16 ANSI colors.
Selection and buttons use inverse colors and text styles. Changing the terminal palette also changes the running editor.

## Files, search, and editing

| Action | Behavior |
| --- | --- |
| Click a folder | Expand or collapse it |
| Click a file in Explorer | Open a temporary preview marked `◦` in its tab |
| Double-click a file or its tab | Pin the preview so another selection does not replace it |
| Edit or save a preview | Pin it |
| Click editor text | Place the cursor and enter Insert mode |
| Drag over text | Select it |
| Click a file tab | Switch to that file |
| Click a tab's `×` | Close the file, with a prompt for unsaved changes |
| Right-click a file or folder | Open its context menu |
| Right-click editor text or a tab | Open the relevant actions |

The selected Explorer row stays highlighted when focus moves to the editor.
Explorer ignores horizontal mouse/trackpad scrolling. Vertical scrolling remains enabled.

The Explorer header has Find, New file, and Refresh controls. Its context menu includes New file, New folder, Rename, Copy, Cut, Paste, Delete, and Refresh, using Neo-tree's file operations.

Find searches file names; Search searches file contents. Both include hidden files, exclude `.git`, and respect `.gitignore`.
Desktop Find supports previewing a selection, opening it with Enter, and pinning it with a double click.
On a phone, tapping a result opens it directly.

Find and Search share an upper-right framed Close / × control for the whole picker, including its input, results, and preview.
Other popups also have framed close buttons. Clicking outside dismisses them.
On mobile, the first outside tap only dismisses the popup; desktop clicks can continue to the panel underneath.
Dismissing a file dialog cancels the operation.

Empty action menus show **No actions available** (the Open files menu retains
**No open files**). This is a non-actionable placeholder, not a disabled action
or selected item: Enter and mouse clicks do nothing; Escape and Close dismiss
normally. The placeholder follows the menu's one-, two- or three-row card height.
`tests/check_empty_menu.lua` verifies the real picker, native input, focus/view
restoration and resource cleanup. The empty-menu fix also passed `check_mouse`,
`check_mobile`, `check_layout_state`, `check_module_registry_ui` and
`check_panel_chrome`; independent review of this scoped fix remains pending.

Unmodified buffers reload after changes on disk. Modified buffers retain conflict checks when an external tool edits the same file.

## Phone and small-window layout

Auto selects Mobile when the terminal is narrower than 100 columns or shorter than 22 rows.
It returns to Desktop at 112 columns or more and 26 rows or more.
The different thresholds prevent repeated switching near the boundary. An open search or dialog delays the return to Desktop until it closes.

The layout uses terminal dimensions, so it adapts to different phones, rotation, zoom, and keyboard-driven resizing. While a menu is open, Left/Right move focus between the menu, toolbar, tabs, bottom navigation and status without closing it; Up/Down move through the focused menu, and Enter activates the focused control. In the toolbar, tabs and bottom navigation, Left/Right move between their controls and Up/Down switch interface elements.
It does not identify a phone model. A short desktop terminal can also trigger Mobile.

Opt-in native application panels (for example Jira) keep their original window
and input handlers at every size, without the file toolbar or Explorer. Desktop
retains the activity rail; Mobile gives the native panel the full width. Plugins
must set `vim.b[buf].tessera_panel = true` before displaying their buffer or firing
its FileType event, give it a meaningful name, and open it in a dedicated native
tab/window. This is not a general exemption for scratch buffers. Switching back
to a file tab restores its layout and applies the selected Auto/Mobile/Desktop
mode; panel tabs do not replace that tab's saved file state.
If attachment happens after mobile chrome was created in the new tab, that
tab's host-owned floating windows are retired without replacing the native
panel window or changing another tab's saved layout.

An optional panel renderer can query `_G.AgentLayout.native_panel_mobile()` for
the current panel tab's effective layout, including explicit Mobile at wide
widths. Feature-detect the global and method so the plugin also works standalone.
The host emits `User TesseraPanelLayoutChanged` after initial panel layout and
effective mode changes, with `event.data = { buf, win, mode }`; `mode` is
`mobile` or `desktop`. Native window resize events still cover size changes
within the same mode.

Modules may opt into `AgentLayout.attach_panel` version 1 for a fixed normal
chrome split above their original content window. The menu, origin or Back,
module title and return/close controls stay fixed above primary actions
and Actions overflow. F6 enters chrome; arrows/Tab navigate, Enter activates,
and Escape returns to content. Files uses the captured origin exactly; returning
to the module reuses its view without fetching. See
[the panel chrome contract](../../../docs/panel-chrome.md) for the API, capacity,
input guards, and cleanup rules. Legacy marked panels without attachment keep
their existing native layout.

Fixed-panel interaction requires the separately selected **Tessera UI Core
API 1** checkout on runtimepath before host startup. It is not installed or
downloaded automatically. Without a compatible core, attachment returns nil
with a diagnostic; ordinary file editing stays available and persisted state
is untouched. There is no bundled Store fallback. See
[the integration and explicit launch contract](../../../docs/ui-core-integration.md).

`tests/check_native_panel.lua` attaches a UI at 35/40-column mobile and
100/160-column desktop sizes and checks
native window/buffer identity, cursor and scroll preservation, mouse release,
wheel scrolling, layout changes, and return to the original file tab.
Both immediate attachment and attachment after scheduled mobile initialization
are covered.
The native-panel and Jira-entry checks load `tests/panel_test_init.lua` before
startup to disable Markdown parser installation and load an explicitly supplied
`TESSERA_TEST_UI_CORE` checkout. They run the real host
and UI in core-only XDG sandboxes without downloads or a narrow-screen bootstrap
hit-enter prompt. Parser installation and media rendering are separate checks;
these panel regressions do not certify either.

In Mobile, one main panel takes the full width:

- A single empty unnamed editor with room for large controls shows Files and
  the project name. In a Git project tap `↻` on the title to refresh. Changes
  counts unstaged tracked files. When space permits, the title includes the branch.
  In the modular mobile layout **More tools** contains Git and publication actions.
  Open **Publish → Branch status** for the full branch, HEAD, upstream
  and file counts, or **Git → Publish** below 30 columns. Refresh does not
  fetch. No upstream is different from an in-sync branch.
  Review shows drafts (`◆`) and open remarks (`!`), Jira the selected issue,
  and Agent the assigned session's turn status when available. Enable
  `vim.g.tessera_project_status = true` for fresh local plugin reads on
  entry and focus; otherwise modules can show cached data until you refresh.
  Scroll or tap Next/Previous
  when needed. Typing starts in the same buffer.
- **Task** or **Task workspace** (`:TaskWorkspace`) groups the current worktree's
  branch, issue, agent, plan, review and Git actions. Tap a row or its
  detail. The highlighted row suggests an action and **Next** explains why.
  **Refresh** updates local
  information. **Back** returns to the source. Reopen from the same file
  to resume a retained workspace. If the worktree changes, open it again
  from a file in the intended project.
- In mobile Project, tap either the name or its aligned detail to open an
  action. Menu descriptions start under their labels.
- In files with modular bottom navigation, **Files** stays left. **Task**, **Agent**,
  **Diff** or **Changes**, and **Review** appear as available. In Rex the
  **Shell** replaces Agent and opens the workspace shell; **Task → Agent** opens the
  dashboard. **Task → Switch task** (`:Tasks`) resumes the last listed file
  in a worktree. **Browse worktrees** opens another local checkout in Files.
- **Notifications** (`:TaskNotifications`) lists recent local events,
  newest first. Tap **Unread** to filter or **Show all** to restore history.
  Tap a row to open the relevant section, or **Mark all read**
  for the visible worktree. See [Rex status and setup](../../../README.md#notifications-and-rex).
- On the full mobile task layout, **Switch** opens the task picker from
  the bottom bar or status line. Tap an unread count to open Notifications.
  An agent state without a count opens Task. **●** means unsaved edits
  when the full label does not fit.
- In a modular Rex installation, **Task → More tools → Prepare tabs** on mobile keeps the editor
  active and creates missing Agent and Logs tabs. Tap **Agent terminal**
  or **Logs** to switch. Use the Rex tab picker to return while a command
  is running. At a linked shell prompt, `tessera editor` returns to the
  original editor. Use `tessera -- editor` to edit a file by that name.
  See [Rex task tabs](../../../README.md#rex-task-tabs).
- A module opened from this start screen offers `←` to return without closing
  its reader. Use `× Close` in the menu to dispose of the panel.
- Files shows the current folder and `←` instead of hidden editor tabs.
  `←` returns to the project start or previous editor; `↑ Up` goes to the parent folder.
  Tapping a file opens it in the editor.
- Search opens without a side-by-side preview.
- Terminal uses the same main area and keeps its shell process when you switch away.
- Git reviews use a single diff buffer with file names.

For a file opened from Files, `←` at the far left restores the saved directory, selection and
scroll position without closing the buffer. Explicit Close file also returns there.
Cancelling a close with unsaved changes keeps the editor open. Closing a background tab does not change the active panel.

File tabs are three rows tall. In the mobile task layout, Back stays at
the far left and `×` closes the active file at the far right, after More.
When space is tight use **More → Close file**.
Below 11 terminal rows, tabs use two rows. Paging arrows move through tabs, duplicate names include a parent folder, and shortened labels keep the extension.
`●` marks unsaved changes. Closing an unsaved file requires confirmation.

### Actions and navigation

With modular bottom navigation, ordinary files put **Save** (when editable)
and **More** beside the file tab instead of a separate toolbar. Tap the
filename with `▾` to switch files. Drag over text as usual. The bottom bar
now offers **Copy** (keep the selection), **Add note** when Review is available for the saved
file, and **Done** to return to navigation. The status line shows the
selected line numbers. **More → Select lines** lets you tap the first and
last lines separately; scroll between taps. Tap **Start** to adjust the
first line or **End** to adjust the last, then tap the desired line.
With modular navigation and no bottom bar, the same actions temporarily
replace the file tabs at 29+ columns. **Done** restores the header. On
short screens with the toolbar collapsed, **Save** fits from 31 columns
and Git **Diff** from 35 (labelled **Changes** when there is room).

Without bottom navigation, at 26+ columns in the full-height layout, Files, the editor, Terminal
and Git share the `≡` and `Files` targets after Back when present. The start screen
extends Files to the left edge without moving its label. `≡` opens General;
More in the second row opens actions for the current view. In a Git repository,
tap Changes directly from the start list, Files, editor or Terminal. The diff
shows working-tree changes against the index. Tap Staged to see staged changes,
then Working to switch back. The arrow returns to the originating view.
For several files, Changes first shows a list with added and removed line
counts. Tap either line of a file to inspect it. `↑` and `↓` jump between
changed blocks, `‹ File` and `File ›` switch files, and `←` returns to the
list. One file opens directly. For multiple edits, tap the `▾` filename
or **More → Jump to edit**. Large maps group edits into ranges. `L` is
the new line; `Old L` is a deletion. Back restores the selected group.
With modular navigation (30+ columns and 15+ usable rows), the file list has
one header: **Back**, the comparison title and **More**. Open a file to
see its position in the filtered list. The bottom row switches files and
offers **Comment** and **Seen** with Review. The last file has **List**;
**Back** also restores the list. Tap the **▾ filename** for individual edits.
For a single file with multiple edits the bottom arrows step through edits.
Use **More → Compare changes** for Working, Staged, Branch and Commits,
**More → Publish** for Git publication and **More → Drafts** for notes.
Maps require a complete unified patch within the 500,000-byte preview limit.
With Review enabled, tap `All ▾` to filter by locally loaded comments;
open Drafts to refresh them. **Seen** records progress for the displayed
file revision; **More → Next unviewed file** resumes across the full comparison. Last
Turn shows changes observed during the assigned session's iteration.
Files, Terminal and Git replace editor tabs with the current title and a
far-left `←`. Back preserves the originating file, tree position or shell.
In Files, Up below the tree navigates to the parent directory. On short screens
Back moves to the bottom bar; when even that does not fit, use More → General → Back.
Tab actions require a stationary release on the same target.
Closing a modified file offers Keep editing or Discard changes and close.
An edit after the prompt opens invalidates that discard request.
The editor can also collapse its action toolbar to leave room for content.
More stays reachable from the file-tab area or status line. More → General →
Show toolbar restores the editor's toolbar. Use Hide toolbar to collapse it;
in the short layout typing also hides it.

Files starts in the current file's directory, or the session's working directory for an empty editor.
If the working directory is `/`, it uses the user's home directory.
Each mobile editor tab remembers its browsed directory, selected item and
scroll position separately for each Git worktree. **Browse worktrees**
resumes that view; **Files → More → Project root** opens the visible
checkout's root. If the
selected item disappeared, Files reopens the folder without selecting it.
Opening a preview in a different worktree pins the previous preview so the
first worktree stays available in **Switch task**.
Project root in the File section explicitly returns to the repository root.

File scrolling moves whole three-row cards and keeps the selected card fully visible.
The remaining space can show the current directory path. Use j/k or arrow keys to move between cards.
Desktop Explorer keeps ordinary single-row entries.

### More

More opens the current context (File, Files, Terminal or Git) and offers General.
The project start needs no More menu. Git offers Compare and Commits;
Terminal separates Paste from Enter and Stop.

In the editor, File starts with Save, Copy full path, and Copy relative path, followed by reopening a closed file, Save as, New file, and Close file.
Image/PDF files show viewing actions instead of an editable-file Save action.

Files puts creation on the toolbar. More includes rename, refresh and path
copying; Delete comes last among file operations and requires confirmation.
The current root cannot be renamed or deleted. Save or close modified files
before renaming or deleting them or a containing directory.
File Copy/Cut/Paste operations have their own Clipboard submenu.

General contains Files, Find, Search, Terminal, Changes, Git actions, Layout, Usage and available modules.
Nested-menu Back appears at the left of the popup header; Next shows the page number.
Menu items and header controls are clickable across their full frames.

### Switching layout

Click the status-line Layout control to choose Auto, Mobile, or Desktop directly.
Narrow windows abbreviate the label to something like `[ Auto:M ]`.

You can also use:

```sh
NVIM_UI=mobile nvim .
NVIM_UI=desktop nvim .
```

Inside Neovim, use `:UIMode auto`, `:UIMode mobile`, or `:UIMode desktop`.
Cmd-Shift-M or `<leader>ul` opens the layout chooser.
The command affects the current process; the environment variable sets the startup preference.

Switching Desktop / Mobile preserves the selected panel, file, and view position.
Changes retains the comparison, selected history commit, file-list width, cursor, scrolling, and fold settings.
Inline restores its selected file and view as well.

Automated checks exercise terminal grids and Neovim mouse events.
Physical touch, selection, and Rex keyboard behavior still require verification on the device.

## Copying file paths

Use Path in the Files toolbar, the first path-copy actions in More → File, or the desktop Explorer context menu.
`<leader>yp` copies the full path; `<leader>yr` copies the path relative to the project.

Paths outside the project can include `../`.
The value is written to the system clipboard and the regular register.
Inside Rex or SSH, the configuration also sends OSC 52 for the viewing terminal's clipboard.
Clipboard permissions and OSC 52 support depend on the client.

## Changes and branch comparison

**Changes → More → Compare changes** (or **Compare** on the classic toolbar)
switches what the diff shows. Working compares tracked files
on disk with the staging area; Staged shows what would go into the next commit.
Branch compares two branch tips without local edits. Commits shows the changes
made by a selected commit. The optional Review plugin owns its separate review
choices and code comments. Tap a saved line, then `[+]` or **Comment** to write.
`◆ 1` marks one draft on this line. **Save draft** does not send it.
In the modular Review composer, **Code** opens the captured excerpt and
**Back** returns to the note. Tap a draft heading in **Review → Drafts**
for edit, inclusion and removal controls.
**Later** keeps the text in the open Review tab. Switch tasks freely and
use **Review → Resume note** within the original worktree to continue.
Git versions are read-only; editing the working file is a separate action.

### Prepare a local commit

Open **Git → Prepare commit**, or **Review → Commit check → Prepare**
when the optional Review plugin is present. Tap one or more file rows and
choose **Stage N** to include whole files from disk. **Unstage N** removes
them from the next commit while keeping the files on disk. A partially
staged file has two rows; staging it replaces the partial selection.

In the modular mobile layout, **Publish → Prepare commit** also opens this
panel. After staging, **Message** saves a one-line draft in memory for this worktree and branch.
**Preview** shows the branch, message, all staged paths and Git's staged
diff. Use **Edit** or Back to revise it. **Commit… → Commit** creates a
local commit; Cancel keeps the preview. Git hooks and signing still apply.
After an error, inspect Git status before retrying. No push is requested.

The message field suggests a subject based on staged paths. Publication
is separate: open **Git → Publish** or **Publish** from Changes. Review
the GitHub.com origin, branch and commit before **Push**. Once the remote
branch matches HEAD, **Create PR** previews a title and the repository's
default base. **CI status** lists GitHub Actions runs for this commit.
Tap a run to see failed jobs and step names first. **Refresh** keeps the
selected attempt; **Back → Refresh** checks for newer attempts.
PR and CI use your existing `gh` login. See [publication](../../../README.md#github-publication).

From Neovim:

- `:Changes` or `Space g d` opens the working diff.
- `:ReviewScope` or the Compare control opens the comparison list.
- `:LastTurn` opens the latest captured agent turn.
- `:ReviewUnpushed` / `:ReviewUncommitted` open the corresponding browser review directly.
- `:Review` opens browser review for the current Changes scope.
- `:BrowserReviewResult` shows the last Plannotator output if a review exits unexpectedly.

| Control | Action |
| --- | --- |
| Click a file in the Changes tree | Open its diff |
| Click a folder | Expand or collapse it |
| Branch | Choose a different branch with the mouse |
| Columns | Put the two versions side by side |
| Stack | Put one version above the other |
| Inline | Show removed and added lines in one view |
| Edit file | Open the selected working-tree file in the editor |
| Back on desktop | Leave the review and return to the editor |
| Editor in mobile navigation | Return to the editor |

A double click does not toggle a folder twice.
Thin lines separate files in the native tree; Inline underlines its list rows.

Tree indentation adapts to visible depth and panel width.
It uses two spaces per level when there is room, and one when the tree becomes too deeply indented.
The step is uniform across the tree and recalculates after resizing or folding.
Folder arrows use ordinary `▸` / `▾` characters.

Drag the right edge of the Changes list to see longer paths.
The width survives Columns / Stack / Inline and Desktop / Mobile changes.
The activity bar stays at the far left after Diffview rebuilds its windows.

To compare branches, use **Changes → More → Compare changes → Branch** or desktop More → Compare branches.
Choose a local or remote branch. The comparison uses that branch's tip and the current HEAD; uncommitted and unsaved edits are excluded.
It does not check out a branch or change working files.

Desktop has a file list and two diff sides; Mobile shows one diff with file names.
The default desktop arrangement follows the available width.
An explicit Columns / Stack choice survives resizing until Neovim exits.
Empty or still-loading diffs do not offer unsafe layout switches.

Inline selects a file with one click. Switching back to Columns / Stack retains that selection.
Its close button exits the Inline view.

In **Changes → More → Compare changes → Commits**, select a commit to see its changed files and diff. The list follows the current HEAD history, with Older/Newer commits for additional pages; selecting a commit never checks it out. Initial commits compare against the empty tree; merge commits compare against their first parent.

Desktop More → File history remains available for history limited to the current file.
Tab / Shift-Tab and More → Prev file / Next file move between review entries.
Other Git actions include Preview hunk, Stage hunk, and Blame line.

Keyboard shortcuts include `Space g d` for Changes, `Space g s` for Staged, `Space g h` for history, `Space g p` for a hunk, and `[c` / `]c` for previous / next change.

The project root comes from the working file and its directory.
Viewing an unrelated temporary file does not replace the saved project root.
Use `:cd /path/to/repository` to select a project when starting from a file outside Git.

## Browser review: Plannotator

**Which integration are you using?** The following browser, notes and Last
Turn sections describe the bundled integration in older checkouts. In the
modular development version, follow the [plugin setup notes](../../../docs/install-together.md#optional-neovim-plugins)
and the Review checkout's `nvim/README.md`. Commands, shortcuts and toolbar
positions below are specific to the bundled version. With browser review
off, the optional plugin's **Review** opens the editor hub.

Select the optional provider during setup: `--browser-review none|plannotator`. Plannotator requires the independent Tessera Review command (`pln`). The primary desktop action is **Review** in the file/Changes bar; **Inbox** stays in the activity bar and opens the worktree discussion. On the phone, Inbox moves to More so the first row stays readable: 24 columns show **Review**, **Drafts N**, **More**; 32/40 columns add **Files**.

Save files, choose the intended comparison, then press **Review**. On an ordinary file, Review opens the explicit **Review scope** list instead of guessing a range or opening Plannotator immediately. `Last Turn · editor` is first, then `Unpushed · web` (local commits plus staged, unstaged and untracked work not on upstream from `merge-base HEAD @{upstream}` or `@{push}`), `Uncommitted · web`, and the native `Working · editor`, `Staged · editor`, `Branch · editor` and `Commits · editor` ranges. Inside an explicit Changes range, Review opens Plannotator for that exact range. An explicit comparison selected in Changes is never overridden. If Unpushed has no upstream, Last Turn has no captured turn, or another range is empty, Review opens a sheet explaining why and offering one relevant next action plus Close. If the remembered agent is disconnected, Review opens **Assigned agent not connected** with **Inspect only** and **Cancel** instead of launching a failing `pln`. Working remains the narrower native unstaged comparison including untracked files. Staged, base-to-HEAD and the last HEAD commit also use native Git-backed modes. No branch name is assumed, and capture does not change Git state. Repeated clicks on an active comparison are refused. Close it before opening another capture; survival after editor closure is not certified.

On first Review, choose an explicitly connected agent in the large-target picker or Inspect only. `:ReviewAgent` changes the worktree assignment; `pln agent` is the terminal equivalent. Each intended agent must already be connected through its native integration. A normal terminal works; `!nvim` does not create a binding.

Use the usual native **Send Feedback** button. Global/file/line notes go to the selected session through the final-result adapter and native Inbox. Threads is not required. Arbitrary history keeps its exact static patch and can use the same delivery. Native Approve notifies the recipient; Dismiss/empty feedback send nothing. Without an assignment final output stays local. Acceptance is shown in Neovim; `:BrowserReviewResult` retains the output and any retry receipt. Native Inbox handles subsequent delivery; acceptance is not proof of a fix.

Native browser settings apply. Use Tessera Review's optional Rex handler to open on the viewing client. See the root installation guide for independent/combined setup, configuration and removal.

## Editor notes

Editor notes work in ordinary files and both sides of a Changes diff, including deleted lines, branch comparisons and selected commits. Save the file first. Select a line or range and press **Add note** (`:ReviewNote`, `Space n c`) or use the Add note control in the Changes/desktop bar. The form shows the file, line range and original code excerpt. **Send note** saves and opens the confirmation for exactly that comment; **Save draft** stores it locally and sends nothing.

**Drafts N** (`:ReviewNotes`, `Space n n`, More → Drafts) opens the send sheet with the saved selection for this worktree and shows `Drafts 0` when empty, so it is not confused with **Add note**. A newly saved draft starts included; toggling `[x]`/`[ ]` persists the choice. The sheet always shows the exact recipient (`host · session prefix`) and `N of M included`; `[x]`/`[ ]` includes or excludes a draft, and **Edit drafts** handles text, removal and selection with **Save changes** (no Send). **Send N notes** is the only delivery action; `Space n S` / `:ReviewSend` opens the same sheet with the previously selected drafts. The recipient is always the explicit worktree assignment. Without an assignment the sheet offers **Assign agent…** and no Send. If the assigned session cannot be verified, the sheet warns and requires **Send anyway**; **Reassign…** opens the picker. After a save, a persistent `Draft saved · Drafts N` bar remains visible; **Drafts N** opens the same sheet.

The phone form uses the full width and keeps **Cancel**, **Save draft** and **Send note** in a top strip so the software keyboard cannot hide them. Drafts and Send use the existing three-row action cards; no keyboard is required. If delivery is unconfirmed, a pending card offers **Retry**, which reuses the same native receipt and idempotency key, or **Discard…**, which returns the drafts unselected. Saving never sends, drafts survive Neovim closure, and the original anchor is never moved silently. Plannotator drafts remain separate.

Editor notes require Tessera Review (`pln`) but not browser review or a running browser. Last Turn iteration capture is separate and is not implied by these controls.

## Last Turn

Connect one supported harness adapter explicitly; the hooks are not installed by
the editor installer. Codex uses `adapters/codex/hooks.json` from Tessera
Review. OpenCode uses `adapters/opencode/tessera-last-turn.js` in its local
plugin directory. The adapter captures only when the hook/session id exactly
matches this worktree's Tessera assignment.

**Changes → Last Turn** opens the current or latest iteration. While it runs,
the patch refreshes and keeps the cursor/view position; completion freezes the
result. **Files** jumps to a changed file's patch section; **Note** drafts an
editor note against the saved patch lines (the iteration is retained); **History**
lists retained iterations. A following iteration appears as **New changes** and does
not replace the open review. On the phone the patch uses the full-width Changes
area and large More/toolbar controls. If no turn exists, Last Turn explains
whether this worktree has no assignment or whether the latest hook came from a
different session. `pln agent --bind HOST SESSION` assigns an exact OpenCode
session without the native connected-session list; feedback delivery still
depends on that host being a supported Inbox recipient.

Snapshots use a throwaway Git index and are stored as self-contained patches
outside the repository. The real index, HEAD, branch, refs and worktree files
are not changed, and no commit is created. States are Running, Completed,
Stopping, Interrupted, Failed and Incomplete. `boundary: unverified` means the
selected harness sequence has not been certified for every path; it does not
imply exactly-once processing or immutable Git protection. See [Last Turn](https://github.com/naqswell/tessera/blob/main/modules/review/docs/last-turn.md).

## Images, PDF, and Markdown

Open files through Explorer or Find.
[Snacks.image](https://github.com/folke/snacks.nvim/blob/main/docs/image.md) displays images and PDF pages in ordinary file tabs.
PDF header arrows move between pages. The image stays within the content area, leaving tabs and controls visible.
Close it with the file tab's close button. Mobile Files restores its tree when the image was opened from there;
other opening paths retain the regular file-tab behavior.

Opening More, search, or a dialog hides graphics until the popup closes.
Switching to Files or Terminal removes the graphics until the image tab is shown again.

[render-markdown](https://github.com/MeanderingProgrammer/render-markdown.nvim) formats Markdown in the editor.
The MD preview header button switches between rendered formatting and source.
Text remains editable, and markup is visible on the cursor line.
An image link can show an inline preview.

Image display requires Kitty Graphics Protocol support. The configuration uses regular image placements to retain the terminal's ANSI palette.
Without compatible graphics support, Markdown text still works and image viewing reports the limitation.

PDF viewing renders pages as images, without text selection or document search.
Check image dependencies and `:checkhealth snacks` if rendering fails.
The standalone installer builds `markdown` and `markdown_inline` parsers.
Normal startup reuses working parsers, including Neovim's bundled copies.
After plugin changes, run `:TSUpdate markdown markdown_inline`.

## Terminal

Terminal opens or hides the integrated shell while keeping its process alive.
On desktop it docks below the editor; on mobile it occupies the main area.
Terminal buffers do not appear as file tabs.

Click the terminal to type. Double Escape leaves terminal input mode.
Cmd-V pastes the clipboard where key forwarding is configured; Ctrl-C interrupts the foreground command.
On mobile, More provides Paste and Ctrl-C. Pasting does not execute text until you press Enter.

## Mouse and trackpad scrolling

Vertical mouse-wheel movement uses a one-line step and horizontal scrolling uses two columns.
Mobile Files scrolls one complete card at a time and ignores horizontal gestures.

Neovim's `smoothscroll` is enabled for wrapped lines.
This reduces the scroll step; it does not animate trackpad input.

## Usage reports

The Usage activity opens [ccusage.nvim](https://github.com/S1M0N38/ccusage.nvim) reports.
Codex usage shows the last seven days through the CLI. Claude usage uses the plugin's current-block data.
Node.js and the ccusage CLI are installed by the full setup.

Reports load asynchronously and show errors in their own window.
Close them using the close button, q, Escape, or Cmd-W.
`:CCUsage` and `:checkhealth ccusage` are available directly.

The report uses your own data and does not give an exact remaining subscription balance.

## macOS shortcuts in Rex

The optional Rex configuration forwards these keys while the foreground program is `nvim`.
Other programs retain Rex's normal actions. System quit/hide/minimize and window-management keys remain with macOS / Rex.

| Shortcut | Action |
| --- | --- |
| Cmd-C, Ctrl-C with a selection | Copy to the system clipboard |
| Cmd-X / Cmd-V / Cmd-A | Cut / paste / select the whole file |
| Cmd-S / Cmd-Shift-S | Save / Save as |
| Cmd-Z / Cmd-Shift-Z | Undo / redo |
| Cmd-P / Cmd-O | Find and open a project file |
| Cmd-F | Search in the current file; press Enter to search |
| Cmd-G / Cmd-Shift-G | Next / previous match |
| Cmd-Shift-F | Search project contents |
| Cmd-B | Toggle Explorer |
| Cmd-N / Cmd-T | New file |
| Cmd-W | Close the file with an unsaved-change check |
| Cmd-Shift-T | Reopen a closed file |
| Cmd-[ / Cmd-] | Previous / next open file |
| Cmd-Left / Cmd-Right | Start / end of line |
| Cmd-Up / Cmd-Down | Start / end of file |
| Option-Left / Option-Right | Move by word |
| Shift with the movement keys above | Select text |
| Option-Backspace / Cmd-Backspace | Delete a word / delete to start of line in Insert mode |

Standard Vim commands remain available. `i` enters Insert mode; Escape returns to Normal mode.
Ctrl-C without a selection retains its cancel behavior and interrupts commands in the terminal.
Other terminal apps need their own key-forwarding configuration for macOS shortcuts.

## Development and verification

See [AGENTS.md](../../../AGENTS.md) for running checks against the correct installed or isolated configuration.
Tests create temporary projects and exercise real Neovim UI mouse events.
The installer check uses temporary XDG directories and substituted package-manager commands.

The original research notes are available in Russian: [community setups](community-setups.md), [mobile layout](mobile-layout.md), and [mobile-ready solutions](mobile-ready-solutions.md).
