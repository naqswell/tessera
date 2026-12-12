# Frozen delegation to existing work

A Jira issue may have several independently reviewed local tasks, with at most
one primary issue per task initially. The first release delegates explicitly
to an existing worktree and selected agent session rather than creating worktrees
or launching agents.

Each delegation preserves its issue-context snapshot. The user also requires
explicit rereading of the issue, so refreshed context is a distinct observation
and does not silently rewrite the original handoff. The interface for requesting
refresh and sending an amendment is still to be decided.

The initial release reads Jira and prepares results; remote publication is a
later, separately agreed interface. This keeps assignment, instruction delivery,
local completion and Jira workflow changes distinct.
