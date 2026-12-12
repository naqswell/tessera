# Optional adapter implementation-owner review

Separate inspection after moving helper execution out of standard access.
Parent independent review remains separate.

Helper invocation and failure interpretation were retained, with the existing
five helper unit tests and all thirteen CLI integration tests moved intact.
Common domain tests and the output descriptor test moved to `core/`.

Reviewed process ownership: a private group is created per invocation; the direct
child is observed through `waitid(WNOWAIT)` without releasing its PID before
group cleanup. Every return kills the group and reaps the direct child.
Nonblocking bounded pipe draining retains the deadline when descendants keep
pipes after leader exit. SIGTERM shares the core cancellation flag. There are
no reader threads or discovered/unrelated process IDs.

HTTP evidence still requires a single well-formed helper status line. Exit 22
with status 400–599 differs from other process failures. Remote diagnostics
are not echoed. Command paths are core-built; invocation remains an argument
array, never shell interpolation. Fixture errors cannot fall back to a helper.

No Git effects, persistence, user configuration changes or installed binary
replacement were introduced. The new executable name is explicitly selected;
standard access does not depend on this package. Existing local profiles must
be migrated separately while preserving their source label.

Rust 1.100.1 fmt, all-target Clippy with denied warnings, locked tests and locked
build pass: 5 unit and 13 integration tests. Tests use synthetic subprocesses
only. Actual helper/deployment compatibility, remote cancellation and Linux
execution remain unverified. Descendants intentionally escaping the group and
external SIGKILL retain the original cleanup limitations.
