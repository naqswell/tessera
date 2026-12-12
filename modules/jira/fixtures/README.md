# Offline synthetic Jira data

These fixtures contain no production Jira data. Select them explicitly with
`TESSERA_JIRA_FIXTURE_DIR` and a distinct `TESSERA_JIRA_SOURCE_ID`.
The supported demo JQL is `project = DEMO ORDER BY key ASC`.

`demo/` contains two issues; DEMO-1 has an embedded single-comment excerpt and
three comments in the full comment fixture. `second/` deliberately contains
the same issue key with different content to exercise source isolation.

The demo runner uses temporary editor configuration/state, never production
access. Snapshots prepared in the demo are deleted when that demo exits.
