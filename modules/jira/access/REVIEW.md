# Transport-separation implementation-owner review

Separate code inspection after implementation and initial passing checks.
This is the owner's review; parent independent review is a separate gate.

## Reviewed boundaries

- Standard production configuration cannot construct or execute mskmac.
  The helper sentinel and absent-PATH regressions check this through the CLI.
- Unsupported profile and invalid HTTPS URL/PAT fail before any network.
  Fixtures bypass production construction only on explicit nonempty selection.
  An empty fixture variable fails, preserving fail-closed selection.
- reqwest uses verified rustls HTTPS, no proxy, redirect or retry policy.
  Core-generated encoded GET paths are appended beneath the context prefix;
  metadata URLs are never accepted. Status/type/body limits are distinct.
- Token headers are marked sensitive. All HTTP errors are reduced to static
  categories or numeric status; no URL, token, JQL or remote error body is
  included. Capability output is configured evidence only.
- Blocking HTTP cannot occupy the signal-observing foreground. A bounded worker
  performs HTTP; cancellation causes the executable to exit through shared
  bounded output. Subprocess testing observes socket EOF after cancellation
  while headers are stalled. Body stall tests observe the total deadline.
  This transport is private to the executable, not a reusable service API.
- No Git operations, repository writes, installations, state migration, agent
  discovery or persistent queue were introduced. All tests use temporary data.

## Material findings and fixes

- URL libraries normalize dot segments and extra authority slashes. Validate
  the raw simple context path and reject missing/raw slash-prefixed authority
  before using the parsed URL. Regressions include dot/encoded paths, userinfo,
  whitespace, query/fragment and `https:///localhost`.
- Direct blocking reqwest on the foreground would delay cancellation until a
  network timeout. The private bounded worker and process-exit lifecycle fix
  that while keeping one shared CLI/domain runtime.
- A body-read timeout can arrive as an I/O error. Classify TimedOut/deadline
  exhaustion as timeout, without exposing underlying diagnostics.
- Copying the executable source directory alone no longer builds because of
  the shared path dependency. READMEs explicitly require sibling core source;
  built binaries remain independently usable.

## Verification limits

Tests inject plain local HTTP only under `cfg(test)`; production rejects HTTP.
No environment flag relaxes production TLS validation. No live Jira, corporate
network, actual helper or installed executable was exercised or changed.
Real TLS/deployment compatibility, Cloud and Linux execution are not certified.
Local socket closure cannot certify remote cancellation. SIGKILL cannot perform
graceful response delivery. HTTP error response bodies are deliberately omitted.

Checks on Rust 1.100.1: fmt, all-target Clippy with denied warnings, locked tests,
and locked build. Standard crate: 6 unit entries (including one subprocess
harness entry) and 6 CLI integration tests. Shared regressions run in `core/`;
all prior helper-specific tests are retained in `mskmac/`.
