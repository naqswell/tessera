# Provisional architecture and delivery plan

Status: proposal for the interview, not an approved implementation plan.

Open-source evaluation now precedes the hosting and implementation choice.
References to custom Rust code below are conditional: prefer supported reuse
when it satisfies the accepted access and workflow boundaries.

First-round decisions constrain this proposal: the primary interface belongs
in Neovim; initial delegation uses existing worktrees/sessions; Jira writes are
deferred; snapshots are frozen and explicit issue rereading is required.
References to the TUI below denote the interface module, whose native-versus-
embedded hosting form is still open.

## Proposed ownership

```text
Jira TUI
  -> typed Jira access contract
     -> separately installed local access adapter
        -> supported mskmac commands
           -> existing remote Jira helper -> Jira

Jira TUI
  -> separately defined delegation integration
     -> explicit task/worktree and native agent session
        -> existing harness/Inbox capabilities
```

The access adapter owns Jira I/O and transport evidence. The TUI owns navigation
and user intent. The native harness owns agent execution; Review owns its
existing review/feedback lifecycle. Neither a Jira issue nor an accepted
message proves local work is complete.

A single-consumer adapter can be an executable with a versioned machine
contract. A persistent local endpoint is a separate decision justified by
compatibility with existing Jira clients, multiple consumers or measured
latency, not implied by the word proxy. A bounded Jira-compatible REST facade
is an explicit candidate for reuse without a fork; it must preserve permitted
operations and cannot be treated as generic forwarding.

## Proposed user journey

1. Open a saved issue list and inspect its freshness.
2. Read description, relevant comments, relationships and selected attachments.
3. Attach an explicit local task/worktree and choose the intended agent.
4. Preview and send a frozen instruction package using a supported handoff.
5. Follow the native conversation and open the existing review tools.
6. Inspect the result and prepare a Jira update.
7. Publish only through a separately agreed supported write path.

Step 3 selects existing work in the initial release. Step 7 is deferred.
Explicit rereading can retrieve fresh issue context while preserving the
snapshot originally delegated; amendment controls remain to be decided.

## Phase 0: decide and validate

- Resolve the design-tree frontier and record consequential decisions.
- Establish the deployed Jira profile and remote helper capabilities through
  narrowly selected validation.
- Inventory mandatory list/detail/context/delegation actions.
- Evaluate existing TUI candidates against transport and terminal requirements.
- Evaluate native Neovim plugins and existing read-only MCP access as well as
  standalone terminal applications. Identify the smallest supported extension
  before considering an owned client or fork.

Exit: an evidence-backed reuse/custom-build choice and a supported adapter
contract. Direct HTTP client compatibility must not be inferred from proxy
terminology.

## Phase 1: independently usable read path

- Versioned capability/read contract, normalized failures, bounded subprocess
  output and timeouts.
- Search with full pagination; issue detail and comments with explicit freshness
  and completeness.
- Reusable issue/context model outside UI widgets.
- A local fixture backend and Rust unit/integration tests for owned code.

Exit: a user can inspect a complete selected issue context and distinguish
unavailable access, denial, incomplete paging and stale content.

## Phase 2: explicit delegation

- Settle issue/local-task cardinality and execution-location identity.
- Define the missing arbitrary-task handoff contract; do not misuse
  `pln send RECEIPT` as a generic task sender.
- Freeze issue context, worktree, session, requested outcome and operation scope.
- Distinguish prepared, delivery-unconfirmed, accepted and acknowledged evidence.
- Preserve the native agent conversation and existing review entry points.

Exit: the intended session receives exactly the selected context under the
supported transport's actual guarantees. Reassignment, busy/disconnected
sessions and uncertain delivery have explicit outcomes.

## Phase 3: result publication, if selected

- Support individually approved write actions, with Jira-specific workflow and
  field discovery.
- Resolve the current direct-shell-only create/comment interface before
  promising embedded TUI publication.
- Refresh state before mutation; preserve uncertain outcomes and reconcile
  rather than automatically replaying.
- Keep code-review approval, local task acceptance and Jira completion distinct.

Exit: confirmed versus uncertain remote changes are represented honestly;
unsupported actions retain their upstream refusal.

## Phase 4: workflow refinements

- Saved views and keyboard/mouse navigation based on observed usage.
- Phone-size and resize acceptance where selected.
- Context amendments, multiple local tasks per issue, and supported result
  projections.
- Explicit session/worktree creation only if selected and supported.

## Acceptance scenarios

- Issue or key changes after selection; comments span several pages.
- Two worktrees implement different parts of one issue.
- Agent is busy, disappears, or is reassigned after preparation.
- A timeout occurs after a native/Jira request may have been accepted.
- An attachment or rich-text node is unsupported.
- A transition requires a field not present in the initial issue list.
- Access fails while a user is reading cached context.
- Resize/return navigation preserves selected issue and reading position.

No new implementation, corporate request, transport change or installation has
been performed.
