# Commit check review

The Review hub owns the checklist and consumes only the public host Git
projection. The host makes no decisions about drafts, findings or delivery.
The screen uses existing action rows, labels, pointer handling and Back;
it has no subprocess hooks on draw, scroll or resize.

## Findings and resolutions

- Working progress cannot prove staged progress. Use the same host file
  digest as the staged reader, scoped to the real root, comparison and
  HEAD. A later working edit leaves that mark intact but needs attention.
  Restaging different bytes changes the mark. The 35-column toolbar initially
  hid Seen for a single staged file. Reserve compact action space there too.
- Git status can refresh the index. Use `--no-optional-locks`, check the
  root, compare branch/HEAD and porcelain v2 records around staged diff
  capture, and stop scheduling reads after navigation. Timeouts, oversized
  results, missing HEAD for staged changes and inconsistent evidence do not
  produce a positive verdict. The separate reads are not an atomic snapshot.
- Check fixes compares saved files. Count modified named project buffers
  separately, and treat stale decisions as requiring another check. A
  confirmed Inbox receipt is not evidence of a fix. Disabled capture cannot
  establish agent inactivity.
- Back restores the hub; returning from a child while checking rereads
  evidence. The caller's existing comparison is never replaced by another
  scope. If the host cannot switch views, open Changes from the project.

## Evidence

`check_commits.lua` compares real index bytes and HEAD across isolated
reads, including partial staging and an untracked file. `check_commit_check.lua`
exercises missing sources, decisions, drafts, pending delivery, activity
and scoped Seen marks. A 35×24 mouse exercise traversed Review → Commit
check → Staged → Seen → Back, then verified a new unstaged edit invalidated
readiness. This is terminal UI evidence, not a physical phone test.
