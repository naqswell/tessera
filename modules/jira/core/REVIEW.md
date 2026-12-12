# Shared-core implementation-owner review

Separate code inspection after extraction; parent independent review remains a
separate gate.

The original parser, encoding, Page rules, key/source validation, fixture
sorting/regular-file checks, arbitrary-precision JSON handling, context
completeness and limits are shared once. The compile-time three-method transport
trait contains no transport registry, daemon, credentials or helper discovery.
Both executables use the same CLI entry point and same signal flag.

Retained important earlier fixes:

- Server-capped short pages advance by returned count and never imply completion.
- Duplicate comment IDs, changed totals and newly introduced totals smaller
  than collected comments fail without partial complete data.
- FIFO fixtures cannot block opening: nonblocking open plus regular-file check.
- Source validation precedes stdin and dispatch; valid sources bind all errors.
- Raw custom numbers are parsed with arbitrary precision.
- Final output uses nonblocking bounded writes, restores flags and never retries
  a second response after output failure. Cancellation is best-effort.

Extraction review added defense-in-depth body-size validation after the trait
returns. Request validation runs before production construction, preserving
strict protocol errors even with missing production settings. Fixtures remain
explicit and cannot dispatch production on failure. They expose their own
configured capability profile rather than implying a helper or HTTPS profile.

No runtime state persistence, Git effects, source fallback or concurrent mutable
binding was introduced. Context remains a non-atomic read, with immutable output
owned by the caller. Library callers own signal initialization/source envelopes;
`cli::run` owns them for the shipped executables.

Rust 1.100.1 fmt, all-target Clippy with denied warnings, locked tests and locked
build pass. Twelve unit tests include all ten moved common/I/O regressions and
two new transport-independent context scenarios. The original subprocess
protocol tests remain in `mskmac/`; standard-specific checks live in `access/`.
