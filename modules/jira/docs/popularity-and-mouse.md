# Popularity and mouse-first selection

Evidence accessed 2026-12-11. The user requires both easy mouse interaction and
popular maintained solutions. This revises the earlier transport-first ranking.

## Repository evidence

| Project | Stars | Forks | Latest listed release | Recent head history observed |
| --- | ---: | ---: | --- | --- |
| [jira-cli](https://github.com/ankitpokhrel/jira-cli) | 6,107 | 440 | v1.7.0, 2025-08-31 | 2026-10-17 UTC |
| [go-jira](https://github.com/go-jira/jira) | 2,748 | 342 | v1.0.27, 2020-10-07 | 2025-11-11 |
| [JiraTUI](https://github.com/whyisdifficult/jiratui) | 1,736 | 92 | v1.21.0, 2026-11-21 | 2026-11-21 |
| [Atlas](https://github.com/emrearmagan/atlas.nvim) | 431 | 31 | 0.8.20, 2026-12-05 | 2026-12-05 |
| [lazyjira](https://github.com/textfuel/lazyjira) | 383 | 30 | v2.19.2, 2026-07-08 | 2026-07-29 |
| [letieu/jira.nvim](https://github.com/letieu/jira.nvim) | 274 | 13 | v0.8.10, 2026-08-31 | 2026-09-26 |

Metrics were read from public repository HTML, including its embedded repository
metadata. Release dates were checked at each repository's `/releases` page and
recent history at `/commits/HEAD`. The GitHub API returned 403, so complete
contributor counts and active-maintainer distribution were not established.

Stars indicate interest, not active installations or guaranteed maintenance.
Forks are not a count of active maintainers. Atlas also serves several providers;
its entire star count cannot be attributed to Jira usage.

JiraTUI shows several recent releases (November 8, 14 and 21). Atlas also has
frequent recent releases but describes itself as early development with breaking
changes. JiraCLI has substantially more community interest and distribution
options, but its latest listed release is older than its branch activity.
go-jira's historical popularity does not compensate for its stale release.

## Revised selection

- **CLI:** jira-cli remains the strongest popularity/reuse candidate.
- **Mouse-oriented interface:** prioritize JiraTUI and lazyjira for direct
  comparison. JiraTUI has materially more community interest and fresher release
  activity; lazyjira has a useful existing custom-command handoff.
- **Native Neovim:** Atlas remains a conditional option, not the default on
  popularity grounds. letieu remains useful for a small compatibility proof.

No candidate is yet certified for an easy end-to-end mouse workflow inside
Neovim. Verify click-to-open, pointer-targeted scrolling, tabs, visible actions,
back navigation, copying and explicit refresh/delegation. Keyboard shortcuts
alone do not meet the user's requirement.

In jira-cli v1.7.0, the inspected shared screen constructor calls
`tview.NewApplication()` without enabling mouse input; inspected table/preview
handlers center on keyboard capture. This is evidence against selecting it as
the mouse-first UI, not a claim that every source path was audited.
Source: [screen.go](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/tui/screen.go),
[table.go](https://github.com/ankitpokhrel/jira-cli/blob/v1.7.0/pkg/tui/table.go).

The remaining access limitations in `cli-tui-comparison.md` still apply:
JiraTUI needs more metadata; lazyjira has incomplete/error-suppressing detail
paths; jira-cli output is not a full snapshot collector.

## Completed mouse source inspection

These findings are from pinned source, not an actual Neovim interaction test.

| Action | lazyjira v2.19.2 | JiraTUI v1.21.0 | Atlas 6fdbb018 |
| --- | --- | --- | --- |
| Open issue | Row selection and double-click detail | DataTable selection fetches detail; repeated click at selected cell activates | No explicit mouse activation found |
| Wheel | Hovered-panel routing changes focus; issue wheel changes selection | Textual scrollable widgets; nested behavior needs testing | Native buffer scrolling |
| Tabs | Explicit click hit-testing | Real clickable Textual tabs | Keyboard tab navigation; no tab-click handlers found |
| Actions | Clickable modal choices, but keyboard entrypoints | Buttons and clickable footer bindings | Action picker opened with `A` |
| Custom delegation action | Key-bound custom command | No supported arbitrary custom-action hook established | Custom action hook exists, keyboard entrypoint |
| Back/copy | No mouse Back or arbitrary drag-copy path found | Some Cancel/Close and whole-field copy actions; universal Back/drag-copy unverified | Native selection/yank, keyboard back |

Evidence:

- [lazyjira mouse routing](https://github.com/textfuel/lazyjira/blob/v2.19.2/pkg/tui/mouse.go)
- [lazyjira custom commands](https://github.com/textfuel/lazyjira/blob/v2.19.2/pkg/tui/custom_commands.go)
- [JiraTUI result selection](https://github.com/whyisdifficult/jiratui/blob/v1.21.0/src/jiratui/widgets/search.py)
- [JiraTUI screen controls](https://github.com/whyisdifficult/jiratui/blob/v1.21.0/src/jiratui/widgets/screen.py)
- [Atlas action integration](https://github.com/emrearmagan/atlas.nvim/blob/6fdbb01864562823ac86b783ab7688215fce201d/lua/atlas/issues/actions/init.lua)
- [Atlas keymaps](https://github.com/emrearmagan/atlas.nvim/blob/6fdbb01864562823ac86b783ab7688215fce201d/lua/atlas/config.lua)

JiraTUI remains the strongest ready mouse-oriented candidate. None establishes
the complete desired mouse-driven delegation, back-navigation and text-copy
workflow. Atlas should not be selected merely because native Neovim buffers
support the mouse.

## Additional architecture candidate raised by the user

The user explicitly asked to consider a small native Neovim UI backed by the
popular jira-cli, without treating the question as a predetermined selection.
Compare it fairly against ready TUI reuse and a native UI backed directly by
the command adapter.

- Native UI plus jira-cli: own mouse controls and editor integration; reuse CLI
  queries/configuration, but retain HTTP-facade and data-completeness costs.
- Native UI plus direct command adapter: same owned UI, fewer protocol layers;
  own query/pagination/error handling rather than assuming the CLI supplies it.
- Ready TUI plus facade: less UI ownership, but mouse/delegation extension gaps.

Choose by the actual amount of reused behavior, not by transferring a CLI's
popularity to an untested custom integration. No architecture is accepted yet.
