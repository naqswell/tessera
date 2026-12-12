# Rex workflows for coding from a portrait iPhone

Researched on 2026-12-07. Context: an iPhone with its software keyboard, Rex on a MacBook and a Mac mini, coding agents, and frequent Git review. These are documented capabilities and proposed interactions, not results of a phone usability test. No sessions or settings were changed.

The first experiment should use Rex's existing controls. The main opportunity is reducing the number of times the user has to type, hunt for a waiting agent, or resize a terminal. The only new code proposed below is an optional choice menu at the end.

## 1. Keep the keyboard closed while reading

**Available now.** Settings > Keyboard has Open Keyboard Manually, Keep Keyboard Open, Key Bar Layout, Shortcut Groups, and separate joystick repeat intervals. The manual option leaves the keyboard closed after a terminal tap; the keyboard button opens it. Key Bar Layout can hide and reorder built-in keys, and Shortcut Groups can add custom shortcuts. [iOS settings](https://www.superlogical.com/rex/docs/reference/ios-settings#keyboard)

**Suggested interaction.** Enable Open Keyboard Manually and disable Keep Keyboard Open for a trial. Keep Escape, Return, Tab, Paste, Control, and the joystick visible. Put rarely used punctuation behind the normal keyboard. Slow the joystick's vertical repeat if permission menus or history lists overshoot. Read an agent result with the whole screen, then open the keyboard deliberately to answer.

**Value and effort.** Highest immediate return for a portrait phone; roughly five minutes of settings. No code.

**Limit.** A smaller keyboard bar is a preference to test, not an established optimum. Keep an interrupt shortcut within reach.

## 2. Capture a task in Composer, with the screenshot attached

**Available now.** Swipe up on the key bar or tap Compose. Rex's Composer accepts text, photos, camera shots, and files, uploads attachments to the host, then submits their paths with the message. [iOS changelog, November 25](https://www.superlogical.com/rex/changelog?platform=ios)

**Suggested interaction.** Open the intended agent tab, open Composer, attach the faulty screen, and write a compact task:

> Make the login error readable on a narrow phone screen. Match the attached example. Keep the current navigation. Run the relevant checks. Finish with changed behavior, check results, a preview link, and the commit if publishing is part of the authorized task.

This task format is a proposal, not a built-in Rex template. Reuse it by editing a previous prompt or a saved text snippet before adding any automation.

**Value and effort.** Less terminal cursor editing and less explaining a visual bug. Immediate, no code.

**Limit.** Sending goes to the program in the selected terminal. Confirm that the target is the agent's prompt before submitting. Attachment upload does not establish which formats the receiving agent can understand.

## 3. Treat Activity as the list of agents needing attention

**Available now.** The sessions list's Activity menu groups programs by priority: Blocked, Failed, Working, and Done, across hosts. View Activity is also a command palette action. [iOS changelog, November 6](https://www.superlogical.com/rex/changelog?platform=ios), [iOS actions](https://www.superlogical.com/rex/docs/reference/ios-actions#pane)

Program Status Protocol distinguishes work in progress, a blocked permission/question/auth request, and an unseen completed result. Programs must report their state; the protocol is not a generic inference that every terminal command supports. [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status#states) Rex's Mac changelog says it stopped guessing status from screen output. [Mac changelog, October 16](https://www.superlogical.com/rex/changelog?platform=mac)

**Suggested interaction.** After delegating, leave the agent running. On the next visit, open Activity before opening a project. Handle Blocked first, inspect Failed, then review Done. Keep task names specific enough to tell two agents in the same repository apart. Verify one real task and one real permission request for each agent/version before relying on its indicators.

**Value and effort.** Avoid checking every tab on both Macs. About ten minutes to learn the view and verify status reporting. No code.

**Notification limit matters.** Rex's status documentation still describes mobile push notifications as future work. Do not assume that a locked iPhone will alert when an agent finishes or asks a question. This is a documentation finding, not a device test. The newer iOS changelog confirms Activity grouping, so the same older status page's future mention of an inbox should not be read as proof that Activity is missing. [Program Status Protocol, In Rex](https://www.superlogical.com/rex/docs/build/program-status#in-rex), [iOS changelog](https://www.superlogical.com/rex/changelog?platform=ios)

On a Mac, Settings > Notifications > Program Activity independently controls system notifications, sounds, and Dock badges, including Blocked, Error, and Done. A system notification appears while Rex is in the background and opens the relevant tab when clicked. Use these when working near a Mac; they are not evidence of iOS push support. [Mac settings](https://www.superlogical.com/rex/docs/reference/mac-settings#program-activity)

## 4. Review the diff and the running app in the phone browser

**Available now.** Tapping a localhost link forwards the host port and opens an in-app browser. Forward Port is also in the command palette. [iOS changelog, November 25](https://www.superlogical.com/rex/changelog?platform=ios) `rex open http://localhost:3000` opens through the viewing Rex client and forwards localhost; explicit client selection resolves ambiguity when needed. [CLI reference, rex open](https://www.superlogical.com/rex/docs/reference/cli#rex-open-urlfile)

At the time of this research, the Difit action preserved the comparison,
excluded untracked files and routed links through `rex open`. It required
Remote Control on the viewing client. For the current provider, see
[browser review with Plannotator](../../nvim/.config/nvim/README.md#browser-review-plannotator).

**Suggested interaction.** Ask the agent to end each visual change with a localhost preview URL and a short Git summary. Open the existing Difit action to inspect changed lines; open the app URL to test the actual narrow layout. Return to Composer with a screenshot and a specific correction. Keep those two kinds of review separate in the interaction: a diff shows implementation changes, while the preview answers whether the screen works.

**Value and effort.** Removes wide terminal diffs and manual tunnels from the common phone path. Ten to twenty minutes to try the existing browser route. No new service.

**Limit.** The development server and phone connection must be available. Remote Control is needed for agent-initiated opening, and iOS remote URL actions require Rex on screen. [iOS changelog, December 2](https://www.superlogical.com/rex/changelog?platform=ios) Check untracked files explicitly using the agent or repository review; the existing Difit action will not cover them.

## 5. Ask the agent to prepare a reviewable stopping point

**Available now.** Rex's agent skill supports separate test/server tabs, reading terminal output, and checking results. Install Rex for Agents is a command palette action; `rex skill status` inspects installation without changing it. [Agent integration](https://www.superlogical.com/rex/docs/automate/agent-skill)

**Suggested interaction.** Use one agent tab per task, with a named Tests or Preview tab only when needed. Ask for a final message containing the changed behavior, files, checks and failures, preview URL, and commit when publication was authorized. The agent should complete already authorized work. On the phone, read the result, inspect the diff, and give a narrow follow-up such as "fix the empty state." Ask for a decision only when additional information or authorization is actually missing.

**Value and effort.** Makes a brief phone visit sufficient to make a decision. This is an instruction convention to try on the next task, with no code.

**Limits.** A completion message is not proof that checks passed; inspect the reported results. `rex wait` waits for process exit, so it is useful for a test process but not for detecting when an interactive agent finishes a turn. [CLI reference, rex wait](https://www.superlogical.com/rex/docs/reference/cli#rex-wait-target)

Codex has a dedicated review that reports findings against uncommitted changes, a commit, or a base branch without modifying the working tree. This is a useful second opinion, not user approval. [Codex CLI](https://learn.chatgpt.com/docs/codex/cli#review-changes-before-they-ship) Claude Code's `/diff` is another built-in review option, but its persistent side panel requires at least 110 terminal columns. Do not make that panel the required portrait-phone path. [Claude Code interactive mode](https://code.claude.com/docs/en/interactive-mode#review-changes-with-diff)

## 6. Put one explicit project launcher in iOS Shortcuts

**Available now.** Rex exposes Shortcuts, Siri, and Spotlight actions to open/list sessions, run a command in a new tab, or create a session with a chosen host, folder, and command. [iOS changelog, November 5](https://www.superlogical.com/rex/changelog?platform=ios)

**Suggested interaction.** Create a shortcut named "Coding on mini" that opens the intended existing project session. Add a separate "New coding task" shortcut only if repeated task creation is common. Set the host explicitly when creating work; do not depend on whichever host was viewed last. Prefer opening an existing agent over starting another on every tap.

**Value and effort.** Fewer host switches and directory commands from the software keyboard. Around ten to twenty minutes in Shortcuts, no custom daemon.

**Limit.** The documented actions are launch/navigation building blocks, not a full background job queue. Test the shortcut with Rex open and again after returning from another app before depending on it.

## 7. Resume the same host session across devices

**Available now.** Rex supports Mac/iPhone Handoff to the same session, tab, and pane. [iOS changelog, November 6](https://www.superlogical.com/rex/changelog?platform=ios) Sessions and running terminals live on the Rex server and survive client disconnection; different clients can reconnect to that server. [Rex architecture](https://www.superlogical.com/rex/docs/what-is-rex#the-server-and-the-apps)

**Suggested interaction.** Keep long-running work on the mini when practical. Use the phone to assign and inspect, then open the same mini session from the MacBook for a larger review. Try Handoff first; use Go to Anything with a specific task name as the explicit fallback.

**Value and effort.** Avoid reconstructing context when moving between phone and desk. Five to ten minutes to verify the existing setup. No code.

**Limit.** Reconnecting to a running server and recovering after a server restart are different cases. Rex's current restore table says Claude Code resumes through its hook, while Codex does not yet report the information required for automatic resume. [Session restore](https://www.superlogical.com/rex/docs/features/session-restore) Codex separately offers `codex resume` for saved chats. [Codex CLI](https://learn.chatgpt.com/docs/codex/cli#build-a-terminal-workflow-around-codex) Handoff changes the viewing device; it should not be treated as migration of a running process between the MacBook and mini.

## 8. Only if repeated typing remains, add a small next-action picker

**Possible with Rex, requires new code.** `rex.ui.pick` presents a native command palette choice and returns the selected item. Prompts go to eligible connected apps; the first answer wins, and cancellation on one cancels everywhere. They have timeouts. [Custom UI](https://www.superlogical.com/rex/docs/customize/custom-ui)

**Proposed interaction.** A custom action could offer "Open diff", "Open preview", "Ask for changes", and "Return to agent" after a task stops. Each row should perform the named operation on the recorded task and preserve the user's existing authorization. Additional permission requests belong in the agent conversation with the exact pending action visible.

**Value and effort.** Could reduce repeated typing if the same review sequence occurs often. Medium effort, likely hours including correct task targeting and cancellation handling. Defer until the first seven ideas have been tried.

**Limit.** This is a proposal, not a shipped Rex task review screen. Native pickers do not supply durable task state, agent permission integration, or background phone delivery. A picker timeout should leave the task waiting, never authorize the next action.

## First trial

Use one small visual task. Open its agent session, compose the request with a screenshot, and leave it running. Return through Activity, answer any concrete request, then read the result with the keyboard closed. Inspect the browser diff and localhost preview. Give the next instruction in the agent, and continue the same server session on the MacBook when the review needs a larger screen. Record where a tap or a notification was actually missing before adding code.
