# Native UI and backend comparison

Status: comparison retained as decision evidence. The user subsequently selected
native Neovim UI and independent direct access; see ADR 0003.
Date: 2026-12-11. Based on inspected source; no live integration or timing claims.

## The three options

```text
A. Native Neovim UI -> jira-cli -> local REST facade -> mskmac -> Jira
   Complete context -> access module --------------------^

B. Native Neovim UI -> independent access module -> mskmac -> Jira

C. Neovim terminal -> JiraTUI -> local REST facade -> mskmac -> Jira
   Editor delegation -> complete-context access module -------^
```

All three still need an explicit supported agent handoff. Existing review
receipts do not supply arbitrary task delegation.

## What jira-cli actually saves in option A

Useful reusable functionality:

- Existing query flags and JQL construction.
- Existing command configuration and familiar standalone CLI use.
- Cloud/Local request selection for supported commands.
- Existing human-readable rendering when used outside the native UI.
- Established distribution and a larger community than the UI candidates.

Work that remains owned for this use case:

- Every native mouse control, list/detail view, selection and navigation state.
- The REST facade required by the current command-based access transport.
- Complete comment retrieval and context snapshot metadata.
- Search continuation and handling of server-enforced page sizes.
- Unknown/custom-field fidelity and rich-content rendering in native buffers.
- Stable errors and empty results for the editor-facing machine contract.
- Explicit refresh, frozen context, selected worktree/session and handoff.

The inspected `issue list --raw` drops the search envelope and serializes typed
issues; empty search follows a human-oriented path before JSON rendering.
`issue view --raw` preserves the issue body but does not exhaust comments.
These are specific contract limitations, not objections to CLI reuse generally.

Sources: [list](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/internal/cmd/issue/list/list.go),
[search](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/jira/search.go),
[issue](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/jira/issue.go).

## Ownership matrix

| Responsibility | A: native + CLI | B: native + direct adapter | C: ready TUI |
| --- | --- | --- | --- |
| List/detail UI | Own | Own | Reuse |
| Mouse action controls | Own | Own | Partial reuse; handoff gap |
| Native text selection and editor navigation | Own integration | Own integration | Terminal-mode integration |
| Query convenience flags | Reuse CLI | Saved JQL plus small owned query surface | Reuse TUI |
| Transport subprocess handling | Own facade | Own adapter | Own facade |
| Local HTTP/auth/config lifecycle | Own | Not required | Own |
| Complete raw context | Own supplement | Own adapter | Own supplement |
| Rich content | Own native rendering | Own native rendering | Reuse, with unsupported-content limits |
| Generic task handoff | Own integration | Own integration | Own integration plus TUI hook gap |
| Main upstream product | Popular CLI | Neovim and existing access tooling | Popular niche TUI |

Option B is not a popular ready-made Jira frontend. Reusing Neovim and maintained
libraries does not satisfy that preference in the same way as adopting JiraTUI.
This trade-off must be explicit.

## Recommendation

For an **owned native Neovim UI**, prefer **B** under the currently accepted
read/context/delegation scope. Option A does not remove enough required work:
it introduces a facade and a second data path while leaving the complete-context
and UI responsibilities in place. Do not make jira-cli a mandatory intermediate
layer solely because it is popular.

For **maximum reuse of a popular ready interface**, prefer **C**, provided its
actual mouse workflow and extension gap are acceptable. It saves substantially
more UI work than A.

Keep **A** as a valid alternative if a concrete requirement makes its reuse
valuable: users depend on its query flags/configuration, standalone CLI parity
is required, or a compatible REST facade is already needed for other consumers.
An upstream stable full-context JSON interface could also change the balance.

Do not install both frontends or build both backend paths by default. Compare
the evidence first and select one primary flow.

## Smallest native scope if selected

Lua owns Neovim buffers/windows, click targets, text selection and rendering.
Rust owns request validation, subprocesses, paging, raw context preservation,
freshness and persistence. The independently usable access module has no
knowledge of editor windows, worktrees or agent sessions.

Initial interactions:

1. Open a saved query or issue key.
2. Click a result to read description/comments; scroll and select text normally.
3. Use visible Back, Refresh and Prepare handoff controls.
4. Select the existing worktree/session and inspect the exact frozen context.
5. Send through a separately supported native handoff and show actual evidence.

These are behavioral acceptance criteria, not an approved visual design.

## Decision experiments

Before implementation selection, use isolated synthetic/public fixtures:

- **A:** trace stock configured jira-cli search/detail, including empty and
  shortened pages. Record what raw information is lost and what bypass path is
  still necessary.
- **B:** exercise the same issue/search/comment inputs against the command
  contract. Verify unknown fields, continuation, incomplete reads and failures.
- **C:** exercise click-to-open, wheel, tabs, Back, copying and handoff entry
  inside Neovim. Do not infer success from Textual's widget capabilities.

Compare actual owned responsibilities and missing workflow steps; no time or
line-count estimates have been measured. The deployed Jira profile and remote
capabilities remain unresolved for all options.

## Separate architecture review

An independent research agent reviewed the alternatives and found the same
conditional preference: direct access for an owned native UI; JiraTUI for actual
ready-interface reuse; jira-cli when a concrete behavior inventory justifies
it. This is architecture review, not an implementation milestone.

Material qualifications incorporated from review:

- Define context coverage before calling it complete. All comment pages do not
  imply linked issues, history or attachment contents were collected.
- Exhausting pages does not create an atomic Jira snapshot: record collection
  timing and any observed changes.
- Preserve raw custom-field IDs/values separately from schema discovery and
  display formatting; the current transport does not establish field-catalogue
  access.
- Never infer the selected issue or delegation intent from the last HTTP
  request observed by a facade. A supported explicit issue-key handoff is
  required.
- Standalone CLI usage can justify option A even if it is not the shortest
  native-editor path. Measure reused behavior before eliminating it.
