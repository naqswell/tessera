# Plannotator integration audit · 2026-12-12

Local CLI: 0.29.26. Source inspected: [0.29.29](https://github.com/backnotprop/plannotator/releases/tag/v0.29.29).
The browser exercise below uses the installed CLI, not the newer source tag.

## Safari on iPhone 17e Simulator

In iOS 27.2 Safari, a local `pln review --git --diff-type unstaged
--no-git-remote-check` showed three synthetic Python files. The isolated
worktree had no agent assignment. The native Inbox connection was disabled.
XCUITest tapped the deleted line number in `billing.py`, then the blue `+`.

| Portrait entry | Comment on deleted line | Recovery after Safari restart |
| --- | --- | --- |
| ![Typing with the keyboard visible](images/plannotator/typing.png) | ![Comment above the replacement](images/plannotator/added.png) | ![One annotation available to restore](images/plannotator/restored.png) |

**Rotation issue in 0.29.26:** turning the phone sideways with the keyboard
open left only a clipped line header. The text and **Add Comment** disappeared.
Tap the keyboard checkmark to dismiss it; the text survives and the button
returns. Prefer portrait for writing. This is the native page, outside the
Tessera rendering layer.

![Landscape keyboard obscures the editor](images/plannotator/wide.png)
![Dismissing the keyboard restores the comment](images/plannotator/wideDone.png)

The accessibility frames in portrait measured 119×45 points for **Send
feedback** and 44×29 for **Mark as viewed**. The blue plus is visually small;
visual size alone does not establish its hit area. After adding the comment,
XCUITest stalled waiting for Safari to become idle during a multi-tap sequence.
Restarting Safari and reopening the same review offered **Draft Recovered**.
This interruption does not establish a Plannotator crash.

**Restore** recovered the original text and the viewed mark. After switching
to `discount.py`, Comments still showed `billing.py` line 2. One tap on
**Send feedback** ended the review. The CLI exited 0 with `billing.py`,
`Line 2 (old)` and the exact test text. All three edits remained unstaged.

| Restored | Comments after switching files | Native completion |
| --- | --- | --- |
| ![Recovered note and viewed mark](images/plannotator/recover.png) | ![Original anchor in Comments](images/plannotator/feedback.png) | ![Browser claims Feedback Sent despite local mode](images/plannotator/sent.png) |

**Delivery ambiguity:** Safari displayed “Feedback Sent” and named Claude
Code despite the lack of an assignment. The wrapper reported local inspection,
not an Inbox receipt. Tessera now labels that result **Local only · no agent
notified**. The native page is unchanged. The URL was opened directly in
simulated Safari; this does not verify a Rex client handoff, automatic return,
physical device access, or delivery to a connected agent.

## Try the integration

From the monorepo root with Plannotator and Rex on PATH, run
`./install.sh --modules nvim,review,agent,jira,rex,browser --dry-run`.
Remove `--dry-run` to replace the selection. Run `pln --version` and
`pln --help` via the printed PATH. In a saved Git worktree open **Review →
Review in browser**. Choose a comparison on a plain file. From Changes,
**Plannotator** opens the selected comparison directly. Check the recipient:
**Inspect only** clears the assignment. After finishing, return to the
terminal and open **Review → Browser result**. It shows the most recent
completion in this worktree, not necessarily the last review started.
For unconfirmed sends keep the receipt and follow [retry](manual-feedback.md).

`./install.sh --update` rebuilds the saved selection. Deselect browser or
Rex to remove automatic routing from the new build. No native history or
shell file is changed. [Legacy routing](installation.md) is separate.

## Ownership and findings

- Keep native Git comparison and `--patch-file` transport. No automatic
  substitute for an expired comparison. Retained readers may outlive their
  source; verify the original tab, buffer and comparison before launch.
- The previous browser label displaced Review and the result command read
  one global output. The hub now keeps its name, and results are keyed by
  worktree. No background submit or retry. Inbox acceptance is not execution.
- The upstream [draft transport](https://github.com/backnotprop/plannotator/blob/v0.29.29/packages/review-editor/utils/localReviewDraft.ts)
  uses a target, client and generation conflicts. No supported bidirectional
  editor draft API was identified. Do not write private draft files or infer
  annotations from rendered feedback. Keep Tessera anchors and Check fixes.
- [OpenCode plan review](https://github.com/backnotprop/plannotator/blob/v0.29.29/apps/opencode-plugin/README.md)
  already provides `submit_plan` in plan mode. Prefer this optional upstream
  workflow; approving a plan is separate from reviewing a diff.
- Upstream has [compact touch decision tests](https://github.com/backnotprop/plannotator/blob/v0.29.29/packages/review-editor/App.decisionControl.test.tsx).
  Test on a real client before claiming mobile parity: open from Rex, switch
  files, annotate a deleted line, rotate with the keyboard visible, dismiss
  and return. Separately test explicit feedback in an isolated assigned
  session and verify the same recipient and receipt after return.
