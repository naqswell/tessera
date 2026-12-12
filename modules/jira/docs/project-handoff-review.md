# Project handoff: mobile and code review

## Interaction

On the 35×24 host, **To agent** and **Prepare** share the issue action
row. The former uses the configured project root; the latter remains a
read-only way to save context. The short path needs only the instruction
keyboard. Cancel leaves the collected context open. Back from a project
draft exposes Resume; Back from the collected context restores the original
issue view. Edit creates another immutable draft and is unavailable once
there is a prepared submission for that draft.

The preview puts the issue, comment count, target (once prepared),
instruction and project before long storage paths. The readable section
is a projection. The exact payload follows, including unknown fields and
the raw response. The renderer does not reconstruct the submission from
the displayed text. Project actions take precedence over secondary Details
when space is limited.

## Implementation review

- A profile must explicitly enable the project shortcut. The canonical
  project is checked again after input. Assignment and session inspection
  remain in the separate provider. The editor does not need an Agent or
  Review Lua import. A different destination still requires explicit Draft.
- The reader checks source and request identity, applies complete-comment
  coverage checks and publishes a unique snapshot before scheduling input.
  Navigation, tab departure or reader disposal invalidates pending input.
  A change of cwd does not select a new Jira source. Existing cancellation,
  subprocess timeouts and Rust input and storage bounds apply.
- The provider binds the submission to an observed recipient and directory,
  then checks these again before posting. It writes uncertain evidence
  before transport. Acceptance requires a matching native response. A
  returned draft with saved evidence must direct the user to Status rather
  than imply that the request was never sent.
- Offline evidence: `nvim/tests/delivery.lua` checks stale input, UTF-8,
  edit cancellation, Resume and Back. `tests/check_composed.lua` exercises
  the real three executables with a synthetic assignment and loopback peer,
  both standalone and with the host. It checks the third paginated comment,
  the original large numeric field, no POST during preparation, exact
  preview bytes, lost acknowledgement and identical explicit retry.

No live Jira, OpenCode endpoint or physical mobile keyboard was exercised.
## Compact project navigation

From a compatible project start, **Project** returns to the workspace while
keeping the current Jira issue available to the Agent adapter. The local
back arrow still navigates inside Jira. Close remains in Actions. The host
checks the original project window before navigation. The short list keeps
source and page identity and omits redundant end-of-list text. The saved
context header shows the issue key and comment count; the body retains the
explicit local-only notice. An offline pointer exercise opened DEMO-1 at
35×12 and verified the same issue in Agent after Project. No new request
type, retry, snapshot write or recipient selection is attached to Project.
