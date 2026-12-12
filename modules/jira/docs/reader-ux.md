# Reader readability and mobile integration

Status: implemented and independently reviewed; desktop-terminal verification complete.

## Observed problems

The first live reader displayed protocol-oriented information above a dense
single-line issue list. Full project paths, profile names and keyboard help
competed with issue titles. Unnamed scratch tabs obscured navigation.

The host editor's mobile layout also replaced the reader's scratch-only tab
with an empty floating editor. A passing headless test did not exercise that
attached-UI behavior. Forcing desktop was a diagnostic workaround, not mobile
support.

## Presentation contract

- Give the reader a meaningful Jira title and named buffer.
- Keep a short project/source identity visible; make full connection/query
  details and keyboard help explicitly expandable.
- Separate controls, status, issue list and detail sections with whitespace.
- Show issue keys and status distinctly from wrapped titles. Preserve complete
  Jira text rather than truncating titles to fit a table.
- Use theme-linked highlights and window-local presentation settings.
- Fit controls to the actual reader window width, including narrow screens.
  Hit testing must follow rendered rows and Unicode byte columns.
- Keep explicit Send/Retry behavior and exact submission previews intact.
- Resizing or switching layout must not trigger a refresh, send, source change
  or rewrite of saved context.

Independent UX review adds these acceptance requirements:

- Compact identity must distinguish sources even when project display names
  collide. Expanded Details exposes the full origin, profile, source and JQL;
  submission previews retain their explicit destination and recipient.
- Every action and Details/Help toggle is keyboard-accessible, with visible
  expanded/collapsed state. Errors and disabled actions remain understandable
  without color.
- The target minimum width is 35 terminal columns. Long unbroken text and
  controls must wrap without losing reachable actions. Preserve selected issue
  and reading position across resizing and expanding details.
- Message-preview formatting must not alter or ambiguously replace original
  whitespace and line breaks. Send/Retry stays associated with that preview.

## Host integration boundary

The plugin marks its buffer with `tessera_panel = true`. The optional host
layout respects this opt-in application panel rather than treating it as a file
or replacing it with another buffer/window.

The panel retains its original window identity, cursor, keymaps and mouse
handlers. File-specific Review/Notes controls do not belong above the panel.
Returning to a normal file tab restores the host's ordinary layout behavior.
The standalone plugin remains usable without the host configuration.
The host must also expose a visible Jira entry when the optional command is
installed: a desktop sidebar action and a mobile menu action. Activation uses
the original editor context, so opening from sidebar/menu focus cannot silently
choose another project's profile. The command remains available independently
as `:Jira`; host startup does not install the plugin or contact Jira.
When the Jira module is absent, both menus omit the entry entirely, including
disabled placeholders. Detect the installed command dynamically so package
loading order does not permanently hide an available integration.
In desktop mode the slim existing activity rail remains visible beside the
original native reader window, with Jira highlighted as the selected component.
Mobile mode uses the full-width panel and its status-line More action; General
actions shows Jira with a selected checkmark. File explorer and file-specific
review controls remain separate from the reader.

This changes presentation and host integration, not the domain model:
Issue context snapshot, Handoff draft, Prepared submission and Delivery
acceptance retain their existing meanings and evidence requirements.

## Verification gates

1. Isolated reader/draft/delivery regressions, including narrow controls,
   Unicode titles, wrapping and resize behavior.
2. Host layout regression with an attached UI, original panel window/buffer
   preservation, desktop/mobile transitions and file-tab return.
3. Actual-binary composition using synthetic Jira and fake delivery endpoints.
4. Independent code review of both module boundaries.
5. Visible Rex desktop and mobile demonstrations after the corrections.

An attached grid or forced mobile mode is not a physical-phone verification.
Mobile acceptance includes a visible 35-column viewport with desktop override
disabled, usable scrolling and controls, and return to a normal file tab.
Production Jira remains read-only and separate from default test fixtures.

## Review findings

The first host implementation passed its attached-grid tests but independent
review found a delayed-attachment race: mobile floats created before a marked
panel buffer was attached survived the panel bypass and obscured it. Correct
initial flag ordering alone does not cover that lifecycle.

The host now reconciles existing mobile state in the panel's own tab, clearing
that state before closing its owned floats while preserving other tabs. The
regression lets layout callbacks create the floats before attaching the panel.
Independent follow-up review approved the correction after passing the updated
test, the original delayed-attachment reproduction and panel-close variant.

The host owner also passed mobile, mouse, layout-state, file-return, review-UI,
theme and media checks. Actual Jira composition and visible Rex verification
were subsequently exercised with the completed renderer:

- Actual-binary fixture composition passed both standalone and with the copied
  responsive host configuration. This includes 35-column native-window
  preservation and the explicit delivery/retry scenario.
- Fresh default-config Neovim instances were opened in Rex for Desktop and
  Mobile. Captures showed the live read-only issue list with named Jira tabs,
  spaced cards, source identity and compact controls.
- A 40-column mobile editor grid displayed multirow controls and wrapped issue
  titles. This is a narrow desktop-terminal demonstration, not a physical phone.
- Old task-created editor instances were asked to quit normally; unrelated
  sessions and unsaved work were not forcibly closed.

Independent renderer review approved the standalone scope without material
findings. All four Lua suites passed. An attached grid passed 30
open/resize/Details/real `nvim_input("q")` cycles, returning to the original tabs
without leaked panel buffers. Actual mouse input at 35 columns activated both
Details and a wrapped Unicode title continuation.

The reviewer also checked control bounds, theme-linked highlights, compact
identity, reading-position anchors, exact preview bytes, stale callbacks,
explicit Send/Retry and panel flag ordering. A historical Git diff was not
available for the reader workspace. The intermittent synchronous headless
`feedkeys(..., "xt")` crash is not certified as fixed; the real input path passed.

Together with the host review, parent composition and visible Rex captures,
this completes the reader/mobile presentation milestone. Physical-phone
rendering remains unverified. Transport separation and attachment viewing are
separate milestones.

## Follow-up: entry-point discoverability

User testing after the presentation milestone showed that an ordinary file
view had no visible way to open Jira. `:Jira` alone does not satisfy the
mouse/mobile workflow. The optional desktop/mobile host entry points are being
implemented and require click/context tests plus visible Rex verification.

The navigation implementation now passes parent actual-binary composition with
the responsive host. Fresh Rex editors were opened after the refinement.
Desktop capture showed the activity rail beside the live list; inspection of
the rendered activity buffer confirmed `AgentActivityActive` on the Jira row.
At 40 columns, a real mouse click on the panel status-line More opened General
actions with `Jira ✓`, Layout and Close panel.

Independent follow-up navigation review found no material implementation defect.
Its updated entry test passed optional absence/late registration, visible
desktop selection, original editor context, native panel identity, mobile
mouse access, panel closing and selection clearing.

One verification blocker remains: the separate native-panel test timed out
during the first RPC after attached-UI startup, before creating the panel.
The reviewer therefore could not independently certify that run's cursor/view
and saved-file-state roundtrip. The owner is investigating deterministic test
startup; the passing entry and parent composition tests do not erase this gap.

## Follow-up: mobile control style

User visual feedback showed that wrapping desktop bracket controls is not
sufficient mobile integration. Mobile mode must use the host's recognizable
large, bordered button style, padded labels and full button hit areas.
Desktop may retain compact controls.

The selected host layout takes precedence over width inference: explicit Mobile
at a wide viewport must still display mobile controls. Standalone operation
retains its own narrow-width behavior without requiring the host configuration.
Mode switches must redraw controls and update hit areas without changing
source, selection, reading position or submission semantics.

Acceptance includes wide explicit Mobile, 35-column mobile, return to Desktop,
mouse clicks on padding/borders, keyboard operation and visible Rex capture
after restarting the test editors. This correction is in implementation.

The mobile-tile correction is now implemented and independently approved:
three-row bordered tiles, centered labels and full-tile hit areas replace
mobile brackets. Desktop retains compact controls. Five isolated suites passed;
additional review checks verified byte-span boundaries, gaps and viewport bounds
at 35/60/80/120 columns, including double-width ambiguity settings.

Parent actual-binary composition with the responsive host passed after adapting
test targeting to published control metadata. Fresh Desktop and Mobile Rex
editors loaded the changes. A live Mobile capture showed bordered tiles at a
wide viewport and after client resizing; clicking Details opened its section,
and the keyboard toggle closed it. Physical-phone graphics/touch support is
not inferred from this desktop-client verification.

## Native-panel test startup correction

The host owner localized the stalled test to a parser-install notification:
core-only sandbox assets lacked parsers, and the narrow attached UI entered
hit-enter before downloading. The owned child stack showed
`nvim_echo → msg_end → wait_return → input_get`.

A test-only init disables parser installation while preserving the actual host,
layout and panel lifecycle. Three fresh core-only sandboxes passed both focused
tests with no downloader calls; identity, view and file-return assertions remain.
Independent recheck passed in a fresh sandbox using the original core-only
asset recipe: entry test (0.75 seconds), native-panel test (7.94 seconds) and
diff check. Parser shared-library assets remained absent. Review confirmed
that only parser installation is suppressed and the real layout, window,
cursor, scrolling, mouse and file-return assertions remain intact. No new
material findings were reported.

The host also exposes the optional `AgentLayout.native_panel_mobile()` getter
and `User TesseraPanelLayoutChanged` event with `{buf, win, mode}`. This lets the
renderer honor explicit Mobile even at wide dimensions. It is a narrow bridge,
not the general plugin architecture.

## Separately requested next stage

After these UI corrections, the user requested a distinct plugin-architecture
stage for optional modules such as Jira and the Plannotator integration.
That stage requires domain modeling, an ADR, architecture review before coding,
independent implementation review and re-review of fixes.

The intended contract covers optional installation/configuration, discovery of
capabilities, navigation/actions/panels, selected state, common desktop/mobile
presentation and clean absence/unloading. Jira and the existing Plannotator
adapter are initial consumers, not special cases embedded throughout the host.
The upstream Plannotator UI remains untouched.

## Follow-up: integrated mobile shell and fixed navigation

Further user testing rejected two remaining structural problems:

- The native Jira panel feels disconnected from the rest of the editor.
- Its action tiles belong to the scrolling content, so navigation disappears
  while reading a long list or issue.

The next correction must retain visible shared editor navigation and selected
Jira state, with a clear return to the existing file workspace. Module actions
belong in a fixed top region; only the task list, issue body and preview scroll.
Showing another separately launched reader is not evidence of this integration.

Keep the original content window/buffer, source binding, selection and exact
preview contract. Reserve usable content height at 35 columns and short terminal
heights; secondary actions can use the existing menu style rather than consume
the entire viewport. Navigation and Send/Retry semantics must stay explicit.

Architecture review is underway to settle host versus module ownership before
coding. The bridge should remain optional and narrow, without prematurely
introducing the separately requested general plugin registry.
