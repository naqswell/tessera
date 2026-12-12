# Tessera Jira integration

The module and task terms retain the existing Tessera meaning. Jira relationships
and delegation terms were resolved in the first interview round.

## Language

**Module**:
An independently installable part of the Tessera environment that can be
composed with other modules.
_Avoid_: Mandatory bundle

**Task**:
A unit of development work with its own worktree, branch, and review history.
It has at most one assigned agent permitted to modify its code at a time.
_Avoid_: Session, conversation

**Assigned agent**:
The current agent session responsible for carrying out a **Task**. Replacing
it is an explicit reassignment and preserves the task's review history.
_Avoid_: Last active agent, default chat

**Jira issue**:
The remotely tracked work item to which zero or more local **Tasks** may relate.
Each local **Task** initially has at most one primary Jira issue.
_Avoid_: Worktree, agent session

**Delegation**:
An explicit instruction handoff for a **Task** to its selected **Assigned agent**,
with the context and requested outcome preserved.
_Avoid_: Assignment, agent launch, completed work

**Issue context snapshot**:
The fixed observation of a **Jira issue** and its collected context, available
for a **Handoff draft** or **Delegation**. Later Jira changes do not replace it.
_Avoid_: Live description, latest task

**Context refresh**:
An explicit retrieval of the current **Jira issue** context. It is distinct from
the earlier **Issue context snapshot**.
_Avoid_: Automatic steering, rewriting the original delegation

**Jira source**:
An explicitly identified Jira system containing **Jira issues**.
An issue key is meaningful only together with its **Jira source**.
_Avoid_: Current Jira, last connection

**Project Jira binding**:
The explicit choice of whether a local project uses a **Jira source** and which
source it uses. An unbound project has no Jira integration.
_Avoid_: Global default Jira, automatic recipient

**Origin project**:
The local project from which a **Jira issue** was read and its **Issue context
snapshot** prepared.
_Avoid_: Destination worktree

**Proposed destination**:
The explicitly chosen local directory intended for the future work described
by a **Handoff draft**. It is not proof of an agent's working directory or authorization.
_Avoid_: Verified worktree, assigned agent

**Handoff draft**:
A locally saved instruction and self-contained **Issue context snapshot**, with
an **Origin project** and **Proposed destination**. It has not been submitted
as a **Delegation**.
_Avoid_: Delivery receipt, queued task, assignment

**Assignment**:
The explicit routing choice identifying the **Assigned agent** for a **Task**.
It is not proof that the agent is running in the task's worktree.
_Avoid_: Execution lease, verified working directory

**Delivery acceptance**:
Evidence that a supported delivery service accepted a **Delegation** for its
authorized recipient. It is not evidence that the agent read or completed it.
_Avoid_: Agent acknowledgment, task completion

**Observed working directory**:
The directory reported for an **Assigned agent** when checked before a
**Delegation**. It is evidence of that observation, not a promise that the
directory cannot later change.
_Avoid_: Frozen execution directory, execution lease

**Prepared submission**:
The fixed message from a **Handoff draft**, addressed to one exact
**Assigned agent** for explicit submission. Preparation is not **Delivery acceptance**.
_Avoid_: Queued task, sent draft

**Unconfirmed delivery**:
A delivery attempt whose acceptance cannot be established or excluded.
It retains the same **Prepared submission** rather than creating a new instruction.
_Avoid_: Definitely failed, safe to resend as new

**Same-request retry**:
An explicit repeat of one **Prepared submission** with unchanged recipient and
message identity. It is not a new **Delegation** or a promise of perpetual deduplication.
_Avoid_: New send, automatic recovery
