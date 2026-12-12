# Opt-in live delivery smoke check

The user authorized a no-file-change delivery check and moving the selected
existing test session into a new isolated repository. The original session
directory had already been removed. Production repositories were excluded.

## Observed result

- A new temporary Git repository was created without commits.
- The explicitly selected existing session was moved through the supported
  OpenCode session API. No replacement session was created.
- The public Review assignment command bound that exact session to the test
  repository. Native candidate validation did not list the session, so the
  explicit public `--bind` operation was used; the provider separately verified
  its identity and observed directory through OpenCode.
- The real access executable produced synthetic fixture context. The real
  handoff executable saved the draft, and the real provider prepared and sent
  it through the existing authenticated loopback service.
- The service accepted the frozen native message ID. The selected agent replied
  with the requested acknowledgment marker and the expected test directory.
- The delivered message appeared once in the inspected native message page.
  Local Show returned accepted without another send.
- The agent response reported no changed files; the isolated repository's Git
  status was clean.

Installed CLI observed: `opencode v2.4.6`. The existing service was used without
restart, configuration changes or credential disclosure. Authentication was
obtained through the supported service configuration command into process
memory, not persisted in test evidence.

## State and scope

The default state location failed the draft storage trust check. Existing
permissions were preserved; the test used a private isolated XDG state directory.
Test snapshots, draft, immutable submission, acceptance evidence and a minimal
acknowledgment record were retained outside tracked repositories. The test
session remains in its new temporary repository. Explicit test-repository
assignment records were retained in default and isolated state.

This verifies one real provider-to-existing-session delivery and acknowledgment
with synthetic Jira context. It does not verify production Jira access, live
Neovim mouse interaction, other deployed OpenCode versions, an execution-directory
lease or permanent deduplication after native deletion. The recipient reported
its directory; it did not need to execute a shell command.

No production repositories were accessed or changed during this check.
No global installation, commit or publication was performed.
