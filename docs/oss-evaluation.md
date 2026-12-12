# Open-source-first evaluation

Date: 2026-12-11. Status: source research in progress; no installation or private
Jira calls.

The user requested evaluation of existing solutions before choosing a custom
Neovim integration. The earlier standalone TUI shortlist is insufficient by
itself: native plugins and the supported access seam must also be examined.

## Comparison criteria

**Also required by the user:** prefer popular solutions with observable
community and maintenance evidence. The measured comparison is recorded in
`popularity-and-mouse.md`; do not infer popularity from a familiar UI framework.

**Required by the user:** easy mouse-driven operation inside Neovim. This is
a selection criterion, not an optional enhancement. Generic Neovim mouse
support or a terminal application's mouse-support claim is insufficient to
establish an accessible end-to-end workflow.

Evaluate issue selection/opening, scrolling the pane under the pointer,
clickable tabs and actions, returning to the list with position preserved,
text selection/copy, and explicit refresh/delegation without memorized keys.
Typing search text is compatible with this requirement.

The pinned lazyjira README explicitly advertises mouse support, making it a
priority for practical evaluation. Atlas remains a candidate, but its
mouse-action coverage has not been established. A CLI alone cannot satisfy
the primary interaction requirement; it can remain a backend.

Source: [lazyjira v2.19.2 README](https://github.com/textfuel/lazyjira/blob/v2.19.2/README.md).
Validate actual behavior inside Neovim, including terminal-mode focus and
selection conflicts, before declaring either candidate suitable.

1. **Transport fit:** can use the supported `mskmac` command or remote MCP
   interface without turning a narrow Jira boundary into arbitrary HTTP
   forwarding or moving credentials?
2. **Neovim fit:** independently installable native plugin or embedded terminal
   application, with an honest account of lifecycle and input behavior.
3. **Delegation seam:** exposes the selected issue identity/context through a
   supported function, command, callback or machine output. Reading rendered
   terminal text is not an adequate data contract.
4. **Read completeness:** JQL paging, detailed issue fields, paginated comments,
   explicit refresh, and visible unsupported content.
5. **Deployment profile:** Cloud/DC support must match the actual deployment;
   local edition is still unverified.
6. **Maintenance and license:** inspect source and releases, not star count
   alone; distinguish released features from default-branch code.
7. **Change ownership:** classify configuration-only reuse, small supported
   extension, upstream contribution, long-lived fork, or unsuitable.
8. **Workflow continuity:** preserve issue selection, reading position, context
   snapshot and explicit worktree/session binding across navigation.

The transport comparison also includes a **bounded Jira-compatible HTTP
facade**: a local service that translates selected Jira REST reads into supported
`mskmac jira-api` calls. This is distinct from generic HTTP/CONNECT forwarding.
It may let an existing client work through its normal base-URL setting without a
fork, but endpoint coverage, local authentication, response metadata and links
must be verified. The presence of a base-URL setting alone is insufficient.

## Local editor integration facts

The current Tessera Neovim configuration already uses native `vim.pack` and
includes Plenary, NUI and Telescope. A candidate using these dependencies would
not automatically require another UI framework or plugin manager.

Source: `nvim-fixes/nvim/.config/nvim/init.lua:31–44`.

Its current terminal action has one remembered `terminal_buf`. Desktop and
mobile actions reuse that buffer; adding another terminal application without
explicit ownership could interfere with the user's shell.

Sources: `lua/agent_ui.lua:1356–1376`, `lua/layout_ui.lua:426–440`.

Neovim itself supports asynchronous terminal applications and separate process
stdio callbacks. However:

- Terminal embedding supplies a display/input channel, not Jira issue objects.
- Application mouse events are forwarded only when the application enables
  them; otherwise mouse behavior belongs to Neovim.
- Restoring a terminal through a saved Neovim session restarts its command; this
  is not a persistent application/backend recovery guarantee.
- Process callbacks may receive partial lines, so a machine interface needs
  correct framing rather than assuming one callback equals one JSON message.

Official source documentation:

- [Neovim terminal](https://github.com/neovim/neovim/blob/master/runtime/doc/terminal.txt)
- [Neovim job control](https://github.com/neovim/neovim/blob/master/runtime/doc/job_control.txt)

## Research tracks

- Native Neovim Jira plugins: current source, backend injection, selected-issue
  actions, read completeness and maintenance.
- Existing standalone TUIs embedded in Neovim: real hooks, selection export,
  transport assumptions and minimum upstream changes.
- Ready CLI tools: machine output, complete read operations, extension commands,
  deployment support and exact endpoint demands.
- Access components: supported remote MCP versus raw allowed REST command,
  bounded REST facade, maintained SDK reuse and independent local-adapter
  requirements.

Architecture interview questions remain paused while the CLI/TUI comparison
is consolidated.

## Native Neovim findings

Source inspection identifies two promising existing interfaces. Compatibility
through a bounded REST facade is plausible, not yet demonstrated.

| Candidate | Reuse case | Material limitations |
| --- | --- | --- |
| [Atlas](https://github.com/emrearmagan/atlas.nvim) | Richer native issue interface; configurable HTTP/HTTPS base URL, explicit server/Cloud API mode, custom-field formatting | Detail opening eagerly requests remote/development links; comments currently load only one page of up to 100; browser URLs derive from API base |
| [letieu/jira.nvim](https://github.com/letieu/jira.nvim) | Smallest core REST surface: search, issue, comments; configurable base and API mode | Wide board, incomplete comment paging, cancellation and HTTP-error handling limitations |
| [ZakHargz/jira-tui.nvim](https://github.com/ZakHargz/jira-tui.nvim) | Configurable base URL and small read surface | Hardcoded Cloud v3, embedded comments, no observed continuation loop; minimum detail width 80 |

Pinned inspected revisions:

- Atlas: `6fdbb01864562823ac86b783ab7688215fce201d`.
- letieu: `fefe20d2f78bf95b42a472bcebe7a05a4068964d`.
- ZakHargz: `b140e4a5ba9797b48a635b7ac5c4c0db84401713`.

### Atlas endpoint fit

In server mode, configured JQL uses `POST /rest/api/2/search`; description and
custom fields use issue reads. No `serverInfo` or field-catalogue bootstrap was
found in the inspected setup/list/detail paths. Current-user lookup is attempted
but its failure does not abort search.

Plain/compact layout avoids project-status requests. Disabling dashboard
relationships avoids parent enrichment but does **not** disable detail-link
requests: opening details also requests remote links and development status.
Their degraded rendering needs a fixture test, rather than assuming these
requests are either mandatory or harmless.

Cloud mode has additional requirements, including enhanced search and
`issue/bulkfetch` for exact-key retrieval. It must not be treated as the same
endpoint contract as server mode.

Sources: [Jira client](https://github.com/emrearmagan/atlas.nvim/blob/6fdbb01864562823ac86b783ab7688215fce201d/lua/atlas/providers/jira/client.lua),
[issues](https://github.com/emrearmagan/atlas.nvim/blob/6fdbb01864562823ac86b783ab7688215fce201d/lua/atlas/issues/providers/jira/api/issues.lua),
[detail loading](https://github.com/emrearmagan/atlas.nvim/blob/6fdbb01864562823ac86b783ab7688215fce201d/lua/atlas/issues/ui/detail/init.lua).

### letieu endpoint fit

Core reads require search, issue detail and a comment request. The board uses
JQL rather than Agile board discovery. No current-user, server-information or
field-catalogue request was found as a prerequisite for these reads.

Search pages use 100 results with a configured aggregate limit (default 200).
Saved authentication configuration can override setup values, so a future
compatibility experiment needs isolated editor state. The transport does not
reliably interpret status alone; error rendering needs verification with actual
upstream error bodies and explicit adapter failures.

Sources: [API](https://github.com/letieu/jira.nvim/blob/fefe20d2f78bf95b42a472bcebe7a05a4068964d/lua/jira/jira-api/api.lua),
[board](https://github.com/letieu/jira.nvim/blob/fefe20d2f78bf95b42a472bcebe7a05a4068964d/lua/jira/board/init.lua),
[issue](https://github.com/letieu/jira.nvim/blob/fefe20d2f78bf95b42a472bcebe7a05a4068964d/lua/jira/issue/init.lua).

### Provisional native-plugin recommendation

Compare letieu for the smallest compatibility proof and Atlas for the stronger
eventual interface. Neither is yet selected. Confirm license/release evidence,
selected-issue extension hooks, narrow-screen behavior and complete-context
retrieval before choosing between them and the ready CLI/TUI candidates.

Existing plugins can provide browsing even when their displayed comment
excerpt is insufficient for delegation. Any separately retrieved full context
must expose that distinction rather than claim the UI already loaded it.
