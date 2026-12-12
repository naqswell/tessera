# Initial implementation review

Status: initial read/context slice reviewed. Both independent follow-up reviews
reported no remaining material findings in the reviewed changes.

## Independent Neovim review

The reviewer ran isolated plugin tests and additional reproductions.

1. **P1: unfrozen process cwd.** Panel configuration was copied but the command
   inherited changing editor cwd. Relative command/configuration could route
   differently. Fixed: every request uses the frozen canonical project cwd;
   relative executable paths are resolved against it. Regression passed.
2. **P2: failed search mixes query and paging.** The UI replaced the query before
   a successful response, leaving old page offsets active after failure.
   Fixed: query/page/history commit together only on success. Failure navigation
   regressions passed.
3. **Conditional P2: snapshot ancestor trust.** Private leaf directories alone
   do not establish protection against replacement through an unsafe ancestor.
   Fixed: state-root and canonical-ancestor checks plus explicit symlink policy.
   Pathname-race and ACL limits are documented, not claimed eliminated.

The parent review also requested preservation of description/comment line
breaks. That rendering fix and regression passed the module's isolated tests.

The parent also found that decoding/re-encoding JSON in Lua could round large
raw numeric fields. Snapshots now preserve exact stdout in `raw_response` in
addition to decoded presentation data. A regression preserves a number beyond
2^53. The UI deadline now accommodates the access collection deadline.

## Independent access review

1. **P2: contradictory late totals.** A later empty comment page could introduce
   a total smaller than the number already collected. Fixed with a Rust
   regression; incomplete/contradictory context is rejected.
2. **P2: output backpressure.** Blocking final stdout could ignore cancellation
   while the caller retained an unread pipe. Fixed with nonblocking,
   deadline/cancellation-aware output and Rust regressions.

After fixes, formatting, Clippy with warnings denied and all 28 Rust tests
passed. The independent reviewer reran the 28 tests offline and verified both
fixes, including output descriptor flag restoration.

## Verification limits

The parent composed check passed with the actual access binary and plugin,
two source profiles, immutable complete contexts, explicit refresh after cwd
change, and actual mouse events against an attached Neovim UI grid at normal
and 35-column widths. This is stronger than mocked mapping callbacks but does
not establish physical terminal or human pointer behavior.

Process-cancellation requests do not establish remote rollback.
Production Jira compatibility and agent delivery have not been exercised.

No production configuration, Git index, HEAD or existing Tessera worktree was
modified by this slice.
