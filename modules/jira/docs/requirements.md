# Initial module requirements

- Independently usable Rust access executable and native Neovim plugin.
- Optional per-project profiles; an unconfigured or explicitly disabled project
  never starts Jira access. Different projects can use different Jira systems.
- Freeze project/source identity for each open panel and saved context; never
  confuse the same issue key from two sources or silently fall back.
- Easy mouse selection, visible actions, native scrolling and text selection.
- Read-only search and issue/context retrieval through the existing transport.
- Explicit refresh; complete paginated comments for prepared context.
- Preserve unknown fields, source identity, collection timing and coverage.
- Save immutable local context without sending or launching agents.
- Asynchronous editor requests; stale responses cannot replace newer selection.
- No automatic installation, global settings changes or private network tests.
- Own Rust runtime regressions in Rust; isolated Lua checks for editor behavior.
- Run formatting, Clippy, locked Rust tests and isolated composed checks.
- Separate code review before declaring the slice complete.

Future delivery uses existing explicitly selected worktree/session identity.
This implementation does not add a task database, execution launcher or retry
queue.

## Local handoff draft slice

- Optional per-profile preparation of a self-contained Handoff draft.
- Preserve exact instruction, authoritative context, origin and proposed destination.
- Save privately outside repositories, with immutable independent preview.
- No recipient registry, native service calls, submission key, receipt or Send.
- Native continuation routing cannot satisfy strict exact-session requirements;
  delivery remains unsupported until a compatible interface is established.
- Keep glossary, domain scenarios and reviewed contracts aligned with the code.

## Optional exact-session delivery slice

- Explicitly enable the provider per profile; reading and drafting stay independent.
- Reuse existing assignment ownership; never infer, rebind or substitute a recipient.
- Observe the exact session's directory before submission and name the requested
  worktree. Later movement is not prevented (ADR 0005).
- Separate Prepare, Send and same-request Retry; no automatic delivery or retry.
- Preserve native request identity before dispatch and report uncertain outcomes.
- Native acceptance does not mean execution or completion.
- Require independent review and isolated fixture composition before completion;
  actual service compatibility remains a separate opt-in check.

## Standard Jira and local transport separation

- Ordinary Jira access must be usable without mskmac.
- The mskmac integration is a separately installable, explicitly selected local
  adapter, not a default dependency or fallback.
- Keep source identity, pagination/completeness rules and attachment-preview
  semantics shared; avoid a parallel copy of the runtime for each transport.
- Explicitly document and test supported Jira editions and authentication
  contracts. A successful local connection does not establish Cloud support.
- Preserve the installed local profile while separating adapters.
- Complete architecture review of this boundary before adding image transport.
