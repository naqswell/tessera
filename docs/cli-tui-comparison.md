# Ready Jira CLI and TUI comparison

Research date: 2026-12-11. Public source inspection only; compatibility with
the deployed service has not been tested.

## Shortlist

| Tool | Inspected release / license | Value | Material cost or limitation |
| --- | --- | --- | --- |
| [lazyjira](https://github.com/textfuel/lazyjira) | v2.19.2 / MIT | Strong embedded terminal UI; custom commands expose selected issue key | Startup requests identity, fields and projects; comments are single-page; some detail errors are suppressed |
| [jira-cli](https://github.com/ankitpokhrel/jira-cli) | v1.7.0 / MIT | Established Cloud/on-premises CLI with interactive browsing and JSON | Narrow configured read path, but broad initializer; list JSON loses raw fields and paging envelope |
| [JiraTUI](https://github.com/whyisdifficult/jiratui) | v1.21.0 / MIT | Rich Textual interface, separate API/browser URLs | Broader metadata requirements; weaker external handoff; DC support needs operation-specific validation |
| [go-jira/jira](https://github.com/go-jira/jira) | v1.0.27 / Apache-2.0 | Strong custom command and template system | Release from 2020; current branch differs materially; comment paging concern |
| [jjuanrivvera/atlassian-cli](https://github.com/jjuanrivvera/atlassian-cli) | v0.4.6 / MIT | JSON/YAML/CSV, jq, all-page search/comments | Inspected issue routes hardcode v3 despite broader DC claims; init drops URL context paths |
| [omar16100/atlassian-cli](https://github.com/omar16100/atlassian-cli) | v0.14.1 / MIT | Ready Rust CLI with structured output | Cloud-focused; v3/field-discovery compatibility work; less thoroughly audited |
| [jirust-cli](https://github.com/ilpanich/jirust-cli) | 0.17.5 / Apache-2.0 | Ready Rust CLI, JSON default | Heavy-development designation, v3 assumptions; paging/handoff not established |

Official TWG and ACLI were also considered, but their Cloud-oriented access
does not establish compatibility with this transport. A public documentation
repository's license is not proof that the distributed CLI implementation is
open source. Appfire ACLI is commercial and is not an OSS shortlist candidate.

## Lowest-cost configured read path: jira-cli

Pinned v1.7.0 Local-mode list/detail uses REST v2 search and issue endpoints.
An explicit separate configuration avoids running the initializer, whose
server-information, fields and creation-metadata requests exceed the currently
established read surface. This is normal configuration reuse, not proof that
the configuration has already been tested.

The configured server accepts HTTP/HTTPS and preserves a context path. A
local-facade credential can be distinct from remote Jira credentials.

Important output limits:

- `--paginate` selects offset/page size rather than exhausting all pages.
- List `--raw` serializes typed issue objects, not the original search envelope.
- Empty results follow a human-facing path before JSON rendering.
- Detail `--raw` preserves the issue body, but embedded comments may be partial.
- Debug output uses stdout and must not be mixed with machine JSON.
- A `JIRA_BROWSER` callback can hand off an issue URL; no general custom-action
  framework comparable to lazyjira's was established.

Sources: [configuration](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/internal/config/generator.go),
[search](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/jira/search.go),
[list output](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/internal/cmd/issue/list/list.go),
[detail](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/jira/issue.go).

## Strongest embedded TUI candidate: lazyjira

Inspected commit: `52e9f3d50651f2c18bd8a50dc78cda82fc85321b`.

Its custom commands expose `.Key` and can avoid suspending or refreshing the UI.
The key can follow the active preview rather than the highlighted list row;
the editor must present the received identity before delegation.

Startup requests `/myself`, `/field`, project discovery and Agile boards.
Board failure is explicitly optional; other degraded states need rendering
tests. The current allowlist does not establish field-catalogue support.
No server-information dependency was found in this startup path.

Other limitations are independent of transport:

- Automatic list refresh runs every 30 seconds in inspected code.
- Comments use one request; detail loading can hide comment/history failure.
- Cloud enhanced-search paging needs validation.
- Dry-run simulates mutations; it does not represent a read-only backend.
- Browser links derive from the configured API origin. Key-based custom
  commands are a better handoff than relying on those generated URLs.

Sources: [startup](https://github.com/textfuel/lazyjira/blob/52e9f3d50651f2c18bd8a50dc78cda82fc85321b/pkg/tui/app.go),
[requests](https://github.com/textfuel/lazyjira/blob/52e9f3d50651f2c18bd8a50dc78cda82fc85321b/pkg/jira/client.go),
[custom commands](https://github.com/textfuel/lazyjira/blob/52e9f3d50651f2c18bd8a50dc78cda82fc85321b/pkg/tui/custom_commands.go).

## JiraTUI and other alternatives

JiraTUI can disable server-title discovery, but project selection still needs
project/status metadata. Searches use POST, including the REST v2 form in DC
mode. Read-only must therefore mean approved read operations, not GET only.
Its separate API and human-facing base URLs are useful. Attachments add
binary/redirect/path requirements beyond ordinary issue browsing.

Source: [v1.21.0 API](https://github.com/whyisdifficult/jiratui/blob/v1.21.0/src/jiratui/api/api.py).

go-jira v1.0.27 has automatic list pagination and flexible custom commands, but
its current branch has different search semantics. Its comment helper advances
by requested page size rather than returned count, potentially skipping
server-shortened pages; the normal view command does not establish full-comment
capture merely because that helper exists.

Sources: [released search](https://github.com/go-jira/jira/blob/v1.0.27/search.go),
[comments](https://github.com/go-jira/jira/blob/v1.0.27/issue.go).

The newer Go atlassian-cli has promising complete-page collection but hardcoded
v3 issue routes. PAT authentication support alone does not establish DC API
compatibility.

Source: [v0.4.6 Jira API](https://github.com/jjuanrivvera/atlassian-cli/blob/v0.4.6/internal/api/jira.go).

## Recommendation

**Updated priorities:** the user now requires easy mouse operation and popular
solutions. See [the revised ranking](popularity-and-mouse.md). JiraTUI and
lazyjira take priority for the interactive comparison; the following original
transport-oriented shortlist is not a final UI selection.

Do not choose a custom frontend yet. Compare:

1. **Native Neovim:** Atlas for interface quality; letieu for the smallest
   endpoint compatibility experiment.
2. **Embedded TUI:** lazyjira for its existing issue-key action hook.
3. **CLI:** jira-cli Local mode for the narrowest established list/detail path.

A separate bounded REST facade may enable unchanged clients. It does not make
their displayed context complete. Frozen delegation snapshots need explicit
paging and freshness evidence, potentially from the independent access module.

The next evidence step is a public-fixture request trace and actual UI check,
with isolated configuration, for these candidates. Test unsupported metadata,
partial comments, empty search, errors, narrow terminal layouts and key handoff.
No implementation, installation or architecture choice has been approved by
this research.
