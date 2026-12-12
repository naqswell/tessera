# Jira context and handoff domain model

## Boundaries and ownership

| Context | Owns | Does not imply |
| --- | --- | --- |
| Jira access | Source-scoped issue observations, page coverage, collection time | Atomic Jira transaction, local task completion |
| Editor reading | Project binding, navigation, explicit refresh, context snapshot | Recipient selection or message submission |
| Local handoff preparation | Instruction, proposed destination, immutable draft and preview | Assignment, queue, receipt or delivery |
| Existing assignment integration | Worktree-to-agent routing choice | Exact current execution directory |
| Optional OpenCode delivery integration | Prepared submission and observed acceptance evidence | Execution or completed work |

The local read/draft contexts are implemented. The optional OpenCode provider is
implemented with independent review and offline verification. Assignment
remains owned by the existing integration; this project does not create a
parallel recipient registry. Native continuation-based delivery stays unsupported.

## Relationships

- A local project may have no Jira binding, one selected profile, or an explicit
  disabled binding. Different projects may use different Jira sources.
- An issue's identity is its Jira source plus issue key, not the key alone.
- A Jira issue may relate to multiple Tasks; a Task initially has at most one
  primary Jira issue.
- An issue observation can produce multiple immutable context snapshots.
- A snapshot can support multiple handoff drafts with different instructions.
  Reusing a snapshot does not mean two drafts represent the same delivery.
- A draft's origin project and proposed destination are separate identities.
- A draft currently has no recipient, submission key or delivery receipt.
- A draft may produce a Prepared submission through a separately enabled
  provider. That submission freezes the chosen recipient and native request
  identity; repeated attempts never choose a different recipient.

## State and evidence

Reading: request → observed issue or explicit error.
Preparation: request → complete bounded context → immutable snapshot, or error.
Drafting: input → validated self-contained draft → saved local preview, or error.

The local-draft module has no transition to accepted delivery.
Editing an instruction or rereading Jira creates a new draft/snapshot; it never
rewrites the source of a previous draft.

The user clarified the future delivery contract: exact existing-session
addressing, directory observation before submission, and an explicit requested
worktree. Preventing later session movement is not required. Recipient
substitution remains unsupported. See ADR 0005.

The optional provider's intended evidence transitions are:

| Action or observation | Evidence state | Meaning |
| --- | --- | --- |
| Prepare submission | Prepared | Frozen message and recipient; no submission attempt |
| Record attempt before dispatch | Unconfirmed | Acceptance may become possible; failure is not proof of rejection |
| Validate native acknowledgment | Accepted | Native service accepted the exact message; execution is unproven |
| Recognized pre-write refusal without earlier uncertainty | Rejected | This attempt was refused; preserve request identity |
| Retry refused after an earlier uncertain attempt | Unconfirmed | The latest refusal cannot resolve earlier acceptance |
| Response loss or conflicting acknowledgment | Unconfirmed | Do not create a replacement submission as recovery |
| Explicit same-request retry | Accepted, rejected or unconfirmed | Original recipient, message and native identity remain fixed |

Local acknowledgment of acceptance prevents another POST for that submission.
Native deletion can invalidate deduplication assumptions; same-request retry
does not promise permanent exactly-once delivery. These are provider contract
rules, not an implemented task lifecycle.

## Concrete scenarios

1. **Same key, different Jira:** two DEMO-1 issues remain distinct through source
   identity in panels, snapshots and drafts.
2. **Different worktree:** a draft prepared in the main checkout proposes a
   sibling worktree. Its Jira source stays the origin's source; no profile is
   inferred from destination cwd.
3. **Changed Jira:** a new comment arrives after preparation. The old draft
   still carries the old snapshot; explicit reread produces a new observation.
4. **Changed assignment:** preparing a draft does not bind/rebind an agent.
   A future delivery adapter must revalidate its own frozen assignment evidence.
5. **Continuation session:** native Inbox may substitute another session ID.
   That is incompatible with strict exact-session delivery and cannot be
   represented as verified delivery here.
6. **Editor closes:** a privately saved draft remains readable, but there is
   no background worker to send it.
7. **Large numeric custom field:** the authoritative raw response survives
   drafting unchanged, independent of Lua's numeric representation.
8. **Lost acceptance response:** preserve the same prepared submission and
   display uncertainty. Explicit retry does not select another session or
   generate another message identity.
9. **Directory moves after observation:** the submission retains the observed
   directory and requested destination. It does not claim to prevent movement.
10. **Accepted item later deleted:** local acceptance remains historical evidence;
    pressing Send again must not recreate the item.

## Terminology cross-check

The inherited glossary describes an Assigned agent as responsible for a Task.
The existing Review code implements a routing assignment, not an execution
lease. This distinction is now explicit rather than treating candidate
discovery as worktree certification.
