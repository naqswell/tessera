# Phone workflow audit — 2026-12-12

## Large changes

On the iPhone 17e simulator (SwiftTerm, 35×19 with keyboard), the fixture
had seven changed files, six with twenty edits each. Tap the filename with
▾ or use More → Jump to edit. Pick a range, inspect the first added line
(removed line for a deletion), then jump to the start of that edit. L is
the new line number; Old L identifies a deletion. The map covers complete
unified patches within the existing 500,000-byte mobile preview limit.

The first pass hid the filename and reset Back to page one. The compact
title now prioritizes the filename; Back restored the selected group on
page 3/3. Verified jumps to lines 300 and 400. Seen reduced the remaining
count from seven to six and the shortcut opened the next unseen file.
The simulator exercised local navigation only, not Rex transport.

Code review: selections check the window, buffer, token, projection and
changedtick; single-file progress also rejects a changed buffer. Paging
uses the original patch, with no Git writes or delivery calls. The
branches check covers a stale picker and deletion at old line 400; the
native Review check covers actual taps and the original old-side anchor.

## Interaction review

The exercise used an embedded terminal with pointer press/release events.
At 35×24, open Jira, shrink to 35×12, open DEMO-1, restore height, prepare
the context and return via Project. Agent showed the same key and summary.
Open Review → Changes, tap the changed line and its inline plus, type a
comment, shrink the viewport and open the draft selection. At 20×12, read
the paged destination, confirm once and return to Changes. After a simulated
fix, inspect Before/Now, mark Fixed, open Commit check, stage the file,
return to Staged and mark it Seen. Preview a message typed with reduced
height, confirm a local commit and return to the checklist.

The isolated Inbox recorded one request to the selected session and no
drafts remained. The test read back the subject and corrected file from
HEAD. The checklist showed a clean tree and one fixed finding. The issue,
turns and recipient were fixtures; the commit was in a disposable repository.

## Findings and technical review

- Compact mode previously replaced the project with an empty editor.
  Preserve the start only when the original empty-buffer rules still hold
  and three touch bands plus an editor line fit. Verify paging in both
  directions and the first typed character in `check_mobile_start.lua`.
- Closing a Jira issue lost its context for Agent. Project now uses the
  existing navigation request and exact tab/window/buffer checks. The plugin
  owns issue identity, source, paging and selection. Short lists omit blank
  lines and redundant end-of-list text; server-provided Next is unchanged.
- A long destination was clipped above Send. Shared confirmations now
  expose all pages, revoke a pending press on reflow and keep paging
  separate from confirmation. `check_commit_panel.lua` reconstructs the
  displayed destination and verifies early and repeated taps cannot submit.
- Resizing an open Review dialog invalidates its original authority.
  A rejected Send now reports the need to confirm again within the same
  visit. No automatic retry. `check_note_dialog_guards.lua` checks that a
  stale confirmation submits nothing and opens no replacement dialog.
- Fixed findings previously prevented the clean state. Reuse the evidence
  checks instead of requiring an empty history. Pending delivery, missing
  evidence and a stale decision still prevent a clean verdict.

## Physical follow-up

On a phone, check reachability of Project and Back with either hand, swipe
versus tap on adjacent rows, and cursor visibility with the software keyboard
and predictive text bar open. Rotate during a confirmation, cancel, and
verify the draft remains. Terminal resizing does not measure these effects.

## iOS simulator follow-up

Using iPhone 17e, iOS 27.2 Simulator, XCUITest and a temporary SwiftTerm
1.21.0 client connected to an isolated Neovim PTY, the measured grid was
35×32, 35×19 with the software keyboard, and 68×6 with the keyboard in
landscape. The first tap focused this client and displayed the keyboard.
The terminal client, including its keyboard toggle, is not Rex.

Tapped the Jira card, entered text via iOS keys, rotated, saved locally,
and verified the selected issue in Agent. Opened Review → Changes and
found a split inline comment button after a 33-cell code line. The visible
plus on the next screen row did not activate. Review now pads its virtual
labels; the host computes pointer offsets across simple wrapped lines.
The original file and comparison anchor do not include this padding.
Tapping the wrapped plus opened the new-side note for line 2. Tapping
the adjacent count opened the saved draft. A drag did not compose.

Also checked Stage, message input, preview, Cancel and Unstage in the
temporary project. A stale test bridge interfered with terminal rendering
during message entry; it was stopped and mouse reporting re-enabled before
checking cancellation. HEAD remained at the fixture commit. No live Jira,
Inbox, Rex iOS transport or real-device ergonomics were tested.
