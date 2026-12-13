# Tessera Agent

Optional Tessera Neovim module. Add this `nvim` folder to the runtime path
and explicitly select a wrapper and native Tessera Review executable.
The host supplies its module registry, UI Core panel, presentation styles,
pointer handling and touch dialogs. The Jira and Review editor plugins are
optional. The module can be configured before or after the host becomes ready.

```lua
require('tessera_agent').setup({
  pln = vim.fn.exepath('pln'),
  runtime = vim.fn.exepath('tessera-review'),
  messages = false, -- explicitly enable to allow confirmed Inbox messages
  -- plan_browser = { command = vim.fn.exepath('plannotator') },
  -- Optional adapters when the corresponding modules have been configured:
  -- issue = require('tessera_jira').current_issue,
  -- choose_agent = require('tessera_review').choose_agent,
  -- changes = AgentUI.diff,
})
```

Open **Agent** from the project or **Task → Agent** from a file. In the
modular mobile dashboard, tap the rows directly. **Shell** opens a Rex
terminal when available. Tap the status or **Refresh**
to read local assignment and turn metadata. The last observed turn is
not a heartbeat. An optional `activity(root, to)` adapter may supply a
cached `{worktree, host, session, status = 'waiting', message}`. Only
matching identities are displayed. The optional Jira row represents the
open issue in this project, not evidence that the agent is working on it.
Use Rex directly for shell work. Hosts that need an embedded shell can opt
in with `terminal = AgentUI.terminal`; opening it does not select a recipient.

Tap **Last reply** to read the complete captured text. **Earlier reply**
identifies a message from before the latest matching turn. Back restores
the dashboard position. The message action becomes **Reply** only for a
matching waiting session. **Changes** summarizes the current unstaged Git
diff; **Review** shows the assigned agent's recorded turn statistics and
opens the independent worktree Review hub. These counts may differ.

On a modular host, **Switch task** opens the worktree picker. Choosing
an open task returns to Agent for that worktree. **Change agent** instead
opens the explicit assignment picker for the current worktree. It is
unavailable while a message is pending. **Discard** on an unsent message
preview asks before removing the local text.

On mobile the dashboard shows short current messages inline. Tap **Read full**
for a longer or earlier reply. **Reply** or **Message** below the text starts
a preview or resumes the existing draft for that session. **Change agent**
is at the end of the list when available.

**Message → Preview → Send** submits a single line to the explicit
assignment. Back from preview retains the draft in memory per worktree,
host and session until teardown. A message never implicitly includes the
Jira snapshot. An unconfirmed request can be retried with its original
key. Inbox acceptance is not confirmation of reading or execution.
When preview exceeds the panel height, Send opens the host confirmation
reader. Page through the recipient, worktree and body before confirming.
Cancel leaves the draft intact. A resize resets paged confirmation.
`require('tessera_agent').teardown()` removes this module's UI.

For opt-in capture and receipt semantics see the Review runtime protocol.
No hooks or services are installed by this module.

After observing a running or stopping turn, the editor rechecks local turn
metadata every ten seconds until the turn ends, the assignment changes,
the read fails or the plugin is unloaded. A notification describes the
observed terminal state. Refresh the panel to read the latest reply.
The modular launcher accepts the `activity` callback in `local.lua`.
It also supplies an optional `on_event(root, label, state, key)` callback
for notifications. Observed work starts and stops use `working` and `idle`;
`blocked` and `clear` track matching reply requests. Turn and plan results
use `done` or `error`. No message body is included.

### Plan review

**Task workspace** shows the observed agent state and saved plan status
on the Agent row. **Review plan** opens the saved proposal. A matching
waiting status can suggest **Reply to agent**. A fresh read must still
show the waiting assignment with messages enabled before opening the
composer. A retained reader or preview keeps its place. Confirm before sending.
The Agent dashboard highlights **Choose agent** when unassigned, the message
row when a reply is needed, or **Review** after completion, when available.
The status and session stay visible above the actions.

Save a non-empty regular `PLAN.md` (up to 256 KiB) at the worktree root.
**Plan** reads the saved file, not an unsaved editor buffer. On modular
mobile **Approve** asks for confirmation. **Request edits** saves a one-line
comment. Both recheck the saved content before recording a local decision.
Use **Actions** to change it. With the `browser` selection, **Review plan**
(under **Actions** on mobile) opens a temporary snapshot using
`plannotator annotate --gate --json`. Browser routing respects existing
preferences. Use **Refresh** after returning if the panel was inactive.
Decisions stay in memory for that content and assignment. They do not
control native `submit_plan` or start a provider.

With an assigned recipient and messages enabled, **Preview message** prepares
an implementation request on approval or a plan-only revision request for
annotations. The one-line preview includes the file digest and any feedback.
**Send** rechecks the saved plan. Finish an existing message first, or
use **Discard preview** for an unsent plan decision. Disabling `browser`
keeps mobile decisions available. Removing Agent leaves the project's plan file intact.

## Offline verification

Set `TESSERA_TEST_HOST_NVIM` to the host configuration directory,
`TESSERA_TEST_NATIVE_PACK` to the existing `pack/core/opt` directory and
`TESSERA_TEST_UI_CORE` and `TESSERA_TEST_PRESENTATION` to the selected
dependency roots. Run `nvim --headless -u NONE -i NONE -l tests/check_agent.lua`.
The test creates a temporary worktree and stubs runtime responses.
