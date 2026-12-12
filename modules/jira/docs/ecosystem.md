# Public API and tool comparison

Sources inspected 2026-12-10. Documented capabilities are not tested integration
with the local corporate access path.

## Candidate shortlist

| Candidate | Reuse value | Key limitations for this environment |
| --- | --- | --- |
| [lazyjira](https://github.com/textfuel/lazyjira) | Go/MIT TUI; documented mouse support, side-by-side/stacked layouts, Cloud/DC modes | No established configurable `mskmac` command backend; noninteractive CLI is not an established backend interface; comment paging needs validation |
| [jira-cli](https://github.com/ankitpokhrel/jira-cli) | Go/MIT; Cloud/on-premises support; released list/view JSON; environment HTTP proxy support | HTTP proxy support is not a narrow RPC/SSH-command backend; complete comments, transition-field metadata and structured errors need validation |
| [JiraTUI](https://github.com/whyisdifficult/jiratui) | Python/Textual, MIT; rich interactive forms and recent maintenance | DC support explicitly limited; no general machine-JSON contract or supported command-backend injection established |
| [Jirust](https://github.com/Code-Militia/jirust) | Rust/Apache-2.0 reference | WIP and older observed activity; not preferred merely because it is Rust |
| [Atlassian TWG](https://developer.atlassian.com/cloud/twg-cli) | Official Cloud-oriented command backend with JSON | Cloud must first be confirmed; not a full-screen TUI; integration with current transport is not established |
| Custom Rust/Ratatui | Exact domain/backend separation, narrow adapter support and Rust testing | Own rendering, accessibility/input behavior, Jira dialect handling and long-term maintenance |

Observed release metadata: jira-cli v1.7.0 (2025-08-31), lazyjira v2.19.2
(2026-07-08), JiraTUI v1.21.0 (2026-11-21). Source activity and released
capabilities must remain separate evidence.

The official [ACLI page](https://developer.atlassian.com/cloud/acli) currently
recommends Teamwork Graph CLI and announces a future ACLI deprecation without
a fixed timeline. Do not choose ACLI as a new long-term default without
considering that direction and the actual Jira deployment.

## API differences that affect the architecture

- Cloud and Data Center REST v2 are not interchangeable deployment profiles.
- Cloud enhanced search uses `search/jql` with continuation tokens; the official
  reference marks legacy search as being removed. Data Center search commonly
  uses `startAt`/`maxResults`. Normalize continuation and make totals optional.
- Cloud v3 descriptions/comments use Atlassian Document Format; current local
  write helpers use Jira wiki strings. A rendered Markdown view is not a
  lossless editor for either.
- Comments have their own paging. Embedded issue comments and subtask summaries
  do not establish complete context.
- Custom-field IDs and raw unknown values must survive normalization. Display
  names are not unique identifiers.
- Workflow status IDs and transition IDs are different. Query allowed
  transitions and required fields rather than assigning a desired status name.
- No universal Jira conditional-write or exactly-once mutation contract was
  established. Preserve uncertain write outcomes and avoid blind replay.
- Cloud and DC rate limiting differ. The current local helper does not expose
  `Retry-After`/ETag headers, so an adapter cannot claim to honor them without
  an upstream interface change.

## Sources

- [Cloud REST introduction](https://developer.atlassian.com/cloud/jira/platform/rest/v3/intro/)
- [Cloud issue search](https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-search/)
- [Cloud search reconciliation](https://developer.atlassian.com/cloud/jira/platform/search-and-reconcile/)
- [Cloud issues/transitions](https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issues/)
- [Cloud comments](https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-comments/)
- [Cloud fields](https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-fields/)
- [Cloud rate limiting](https://developer.atlassian.com/cloud/jira/platform/rate-limiting/)
- [Data Center REST conventions](https://developer.atlassian.com/server/jira/platform/about-the-jira-server-rest-apis/)
- [Data Center REST examples](https://developer.atlassian.com/server/jira/platform/jira-rest-api-examples/)
- [Data Center PATs](https://confluence.atlassian.com/enterprise/using-personal-access-tokens-1026032365.html)
- [Released jira-cli raw issue view](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/internal/cmd/issue/view/view.go)
- [Released jira-cli HTTP client](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/jira/client.go)
- [lazyjira configuration](https://github.com/textfuel/lazyjira/blob/main/docs/Config.md)
- [JiraTUI UI/CLI architecture](https://github.com/whyisdifficult/jiratui/blob/main/docs/developers/explanation/cli-and-ui.md)
- [Ratatui backends and testing](https://ratatui.rs/concepts/backends/)
