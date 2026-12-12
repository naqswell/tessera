# Decision tree

## Settled by the request

- Two independently installable modules: Jira TUI and local Jira access via
  `mskmac`.
- Research and architectural analysis precede implementation.
- Easy mouse interaction and preference for popular maintained solutions are
  explicit requirements added during research.
- The user selected a custom modular implementation after the comparison.
- Jira is optional and configured per project; projects can use different Jira
  systems or explicitly have no integration.
- The design is developed through `grill-with-docs`, with documented terms and
  consequential decisions.

## First round: resolved

User answers: Q1 prefers Neovim; Q2–Q4 accepted; Q5 accepted with an explicit
ability to reread the issue.

1. Neovim is the primary interaction surface. Native panel versus embedded
   terminal TUI is not yet decided.
2. One issue may have several independently reviewed local tasks; initially a
   task has at most one primary issue.
3. First delegation targets an explicitly selected existing session/worktree.
   Worktree creation and agent launch are later scope.
4. First phase reads issues, delegates work and prepares results. Jira mutation
   interfaces require a later separate decision.
5. Delegation preserves its issue-context snapshot. Explicit issue rereading is
   required; requester and amendment behavior remain to be resolved.

## Current decision frontier

The open-source evaluation is complete and the user selected a custom native
Neovim interface with independent direct access. Initial implementation and
offline checks are underway; later workflow details remain open.

- Native Neovim UI and direct command access are selected (ADR 0003).
- Optional per-project source profiles are selected (ADR 0004).
- First browsing surfaces: work queue, saved queries and issue detail priorities.
- Explicit refresh: person action, agent request, and how newer context is
  communicated without changing the original snapshot.
- Repository/worktree selection: explicit per-issue attachment and visibility
  before delegation.
- Completion evidence within the read/delegate/result-preparation scope.

## Later branches

- Detailed local-task attachment and worktree reuse rules.
- Future new-session launch, outside the accepted initial scope.
- Scope and revision of the issue context sent to an agent.
- Project/repository mapping and context files.
- Jira mutations, conflict detection, uncertain write results, and retries.
- Transport contract, packaging, local endpoint lifecycle, and auth ownership.
- Upstream TUI reuse versus native Neovim UI with Rust runtime.
- Saved searches, cache/offline behavior, refresh strategy, and terminal input.
- Multi-agent coordination and completion/review semantics.
- Acceptance experiments, rollout phases, and rollback.

Facts from the research tracks constrain these branches; the user decides the
product trade-offs.
