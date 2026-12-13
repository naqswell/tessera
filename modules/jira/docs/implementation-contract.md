# Initial implementation contract

The user selected an owned native Neovim interface and independent access
module after the OSS comparison. This first implementation establishes reading,
explicit refresh and local frozen context preparation. Agent delivery remains
a separate integration: no recipient inference or unsupported send command.

## Independent modules

- `access/`: standalone Rust crate and `tessera-jira-access` executable. No
  Neovim, Git, worktree, agent, HTTP listener or background service dependency.
- `core/`: shared read/protocol semantics used by both transport executables.
- `mskmac/`: separately installed `tessera-jira-mskmac` local adapter.
- `nvim/`: standalone runtime-path plugin, thin Lua UI. No Rust build or
  installation on startup. The executable command is explicit configuration.
- Both can be installed or removed independently. Neither changes existing
  Tessera checkouts or user configuration automatically.

## Version 1 process protocol

Run `tessera-jira-access request`, provide one UTF-8 JSON request on stdin, and
read one JSON response on stdout. Diagnostic messages belong on stderr.

Requests have `schema_version: 1`, `operation`, and the operation's fields:

- `capabilities`: no further fields.
- `search`: `jql` string, optional `start_at` (default 0), optional `max_results`
  (default 50, maximum 100).
- `issue`: `key` string.
- `context`: `key` string; fetch issue and all paginated comments within limits.

Success: `{"schema_version":1,"source_id":"demo","ok":true,"data":{...}}`, exit 0.
Failure: `{"schema_version":1,"source_id":"demo","ok":false,"error":{"kind":"...","message":"..."}}`,
nonzero exit. Unknown protocol versions and operations are explicit errors.
`TESSERA_JIRA_SOURCE_ID` is required for requests; failures before a valid
source is available may return null. The source ID is an explicit local label,
not evidence that the configured remote endpoint has been verified.

Search data: `issues` (raw issue objects), `start_at`, `max_results`, `total`
(integer or null), `next_start_at` (integer or null). The adapter verifies page
progress; it does not infer completeness from a short server-capped page.

Issue data: `issue` (raw object).

Context data: `issue`, `comments` (raw objects), `coverage` with `issue: true`,
`comments: "complete"`, `started_at` and `finished_at` (Unix seconds).
Failure to finish paging returns an explicit error, never complete partial data.
Coverage excludes linked-issue bodies, history and attachment contents. Paged
collection is not an atomic upstream snapshot.

## Transport and fixture mode

Standard production uses `tessera-jira-access` with explicit
`TESSERA_JIRA_PROFILE=server-dc-v2`, `TESSERA_JIRA_URL` (HTTPS origin and optional
context path), and `TESSERA_JIRA_TOKEN` (PAT). It has no mskmac dependency.
Redirects, proxy use and automatic retries are disabled. Cloud is unsupported.

The separately installed `tessera-jira-mskmac` adapter invokes the executable
selected by `TESSERA_JIRA_MSKMAC` (default `mskmac`) as `jira-api METHOD PATH`.
Credentials stay with the existing remote helper. There is no shell
interpolation or arbitrary-origin fallback. Both adapters share validation,
pagination and the version-1 protocol through `core/`.

`TESSERA_JIRA_FIXTURE_DIR` selects explicit offline fixtures; it never falls
back to production. Fixtures are raw Jira JSON:

- `search.json`: search response with all sample issues; fixture paging honors
  request offsets/limits and evaluates only the explicitly documented demo JQL.
- `issues/DEMO-1.json`: raw issue.
- `comments/DEMO-1.json`: comment envelope containing all sample comments.

The adapter bounds request/output sizes, subprocess time and page collection.
It keeps HTTP failures distinct from command/process failures and preserves
raw Jira fields. No mutations are exposed.

## Neovim behavior

Configuration is project-scoped and disabled when no project is bound:

```lua
require("tessera_jira").setup({
  profiles = {
    work = {
      source_id = "work-jira",
      command = { "tessera-jira-access" },
      env = {
        TESSERA_JIRA_PROFILE = "server-dc-v2",
        TESSERA_JIRA_URL = "https://jira.example.org",
        TESSERA_JIRA_TOKEN = vim.env.JIRA_PERSONAL_TOKEN,
      },
      jql = "assignee = currentUser() ORDER BY updated DESC",
    },
    other = {
      source_id = "other-jira",
      command = { "other-compatible-jira-access" },
      jql = "project = OTHER ORDER BY updated DESC",
    },
  },
  projects = {
    [vim.fn.expand("~/projects/work")] = "work",
    [vim.fn.expand("~/projects/other")] = "other",
    [vim.fn.expand("~/projects/work/no-jira")] = false,
  },
})
```

Paths and endpoint configuration above are user-owned settings, not embedded
machine values. The most specific canonical containing project root wins,
including an explicit disabled entry. Directory-name prefixes are not containment.
No repository-local code is executed to discover a profile.

An open panel freezes project root, profile and source identity. Every response
must match the expected source. Inherited Tessera routing environment is cleared
before selected profile settings are applied. New configuration or a different
current buffer cannot silently reroute an existing panel.

Set the PAT in the user-owned environment, not a tracked file. For the optional
local helper instead select `command = {"tessera-jira-mskmac"}` and
`env = {TESSERA_JIRA_MSKMAC = "mskmac"}`.

Different source IDs do not switch the fixed Jira origin of the same local
helper. Standard profiles select explicit URLs; local profiles select supported
transports. There is no fallback between them.

`:Jira` opens a dedicated tab with native scratch buffers. Visible text controls
provide Search, Refresh, Next, Back, Prepare and Close where applicable.
Mouse clicks activate controls/results; keyboard alternatives remain available.
Native scrolling and selection remain usable. Do not modify global mouse,
clipboard, terminal or shell settings.

Optional `setup.task_for(canonical_root, source_id)` resolves once per panel
and returns nil or a host callback `start_task(key, current, origin, issue)`.
`issue` is a fresh table with the loaded `type` (issuetype name) and
`summary` strings, empty when unavailable.
Only a loaded matching issue exposes **Start task**. The host checks
`current()` before mutation and navigation; `origin` contains the original
tab, window and buffer IDs. Git policy, preview and creation belong to the
host. A new checkout inherits neither the panel binding nor an assignment.

The mobile **Comments** view uses the same validated `context` request as
Prepare, but only retains its comments while open. Refresh replaces them
on success. Back cancels the outstanding generation and restores the
original issue view. No saved snapshot or handoff is replaced.

Requests are asynchronous. Superseded responses cannot overwrite current
selection. Closing cancels pending work and late callbacks cannot reopen UI.
Errors remain visible without deleting previously readable context.

Prepare explicitly retrieves `context`, then saves a unique immutable JSON
snapshot including source identity and project root under
`stdpath("state")/tessera/jira/contexts` and opens a readable
scratch representation. Existing snapshots are never overwritten. Saving never
sends. No action is labelled delivered or delegated.

Snapshots also retain the exact response bytes as a `raw_response` JSON string.
This is the authoritative raw payload: the decoded Lua context is useful for
presentation but may round numbers beyond its exact numeric range. The process
execution directory is frozen to the canonical project root with the profile.

The plugin owns local navigation/snapshot presentation only; the access module
can be exercised independently with the same JSON protocol.
