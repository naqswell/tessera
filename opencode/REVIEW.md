# Provider implementation review

## Scope

Only the standalone `opencode/` crate is owned by this implementation. The public
provider contract and handoff schema were inspected first. The assignment JSON
shape was verified against the existing public command output; no private Review
state files are read and no Review delivery implementation is copied.

## Separate code inspection

Performed after initial compilation and offline integration tests, before the
final verification pass:

- Git side effects: no Git subprocesses, assignment mutation, session creation,
  session movement or project writes. Assignment execution is restricted to the
  explicitly selected executable with `agent --json` and destination cwd.
- State races: one nonblocking kernel lock per immutable submission spans
  evidence reads, revalidation, POST and evidence publication. Evidence is written
  before POST, binds the submission digest, and must exist. Accepted evidence
  cannot fall through to dispatch, including after endpoint or binding changes.
- Process failures: bounded nonblocking output, deadline and isolated process
  group cleanup cover a child retaining stdout after its parent exits.
- Identity binding: original draft/snapshot/raw source/origin/issue and exact
  message validated before prepare; frozen recipient, endpoint, executable and
  cwd observed again at dispatch. Old/mismatched native replay responses never
  become accepted.
- Transport: explicit loopback origin, Basic authentication, no proxies or
  redirects; localhost resolution pinned to loopback. Review found the HTTP
  library has a default protocol-retry policy. Fixed by explicitly configuring
  `reqwest::retry::never()` so only explicit Retry can repeat dispatch.
- Uncertainty: 409 conflicts do not prove absence of an existing operation and
  remain unconfirmed. Lost, malformed and mismatched responses likewise remain
  unconfirmed. Native deletion cannot justify a replacement ID.
- Files: private ownership/mode and ancestor checks; nonblocking no-follow opens
  refuse FIFOs and links. Documents are immutable no-clobber publications;
  evidence is a separate atomic replacement. Missing evidence fails closed.
- Claims: acceptance is not execution/completion; observed cwd is not a lease;
  same-ID replay is not permanent exactly-once delivery; no live compatibility
  is asserted.

Same-user/root directory replacement and filesystem stalls remain documented
trust/OS limits. The assignment executable is an explicitly trusted public
integration, not a sandbox. An independent parent review remains required before
the composed implementation milestone is declared complete.

## Verification record

Final verification after implementation/review fixes:

- `cargo +1.100.1 fmt --check`: passed.
- `cargo +1.100.1 clippy --all-targets -- -D warnings`: passed.
- `cargo +1.100.1 test --locked`: initial implementation passed 19 Rust integration tests.
- `cargo +1.100.1 build --locked`: passed.

The integration suite additionally covers redirect refusal, oversized assignment
output, unsafe state/lock/evidence paths, altered submission digests, missing
evidence, and real binary stdin/stdout deadline enforcement. Default tests use only
synthetic assignment commands and local fake HTTP endpoints; real services were
not contacted.

## Independent runtime review follow-up

Material P2 finding: after an uncertain POST, an explicit Retry receiving JSON
401/403 overwrote the previous `unconfirmed` evidence with terminal `rejected`.
That response only rejects the latest attempt and cannot prove the earlier one
was not accepted. Fixed by retaining the previous uncertainty across retry
authentication/authorization rejection. The attempt count still advances and the
same immutable request remains available for a later explicit Retry. First-attempt
401/403 remains `rejected`.

Regression
`uncertain_attempt_survives_retry_auth_rejection_and_recovers_same_request`
exercises loss → Retry 401 and 403 → Show unconfirmed → Send blocked → restored
Retry accepted, comparing all three POST bodies and the unchanged submission.
The first-attempt rejection test now checks both statuses.

The reviewer also observed fake-server read-timeout panics followed by a second
panic in its destructor. Inspection found the fixture handled accepted sockets
serially and unconditionally unwrapped reads: an idle accepted connection could
starve a real HTTP connection and turn its read timeout into a worker panic.
The old failure had no byte-count instrumentation, so the exact socket state in
those historical failures cannot be established. A deterministic idle-connection
regression now reproduces that scheduling hazard.

The fixture now services connections independently with a bounded whole-request
deadline. Zero-byte idle connections are distinguished from partial HTTP; partial
timeouts, malformed/authentication-invalid requests, unexpected routes and
response-write errors remain failures. Worker results are joined and surfaced
during normal teardown; teardown during an existing panic reports additional
failures without a second panic. Tests explicitly verify idle timeout without
starvation, partial-request timeout as an error, and both teardown paths.

Additional regressions:

- `crash_after_post_recovers_durable_uncertainty_and_releases_lock`: a real binary
  is SIGKILLed after the fake native endpoint records its POST but before any
  response. Evidence is already unconfirmed; subsequent Show succeeds, Send is
  blocked, and Retry accepts the exact original ID/body with no document rewrite.
- `assignment_process_deadline_cleans_up_pipe_holding_descendant`: verifies a
  published descendant PID is alive before timeout and no longer exists after
  process-group cleanup, rather than relying solely on elapsed time.

Follow-up code inspection checked that authentication rejection cannot erase
older uncertainty, no new identity is created on recovery, and fixture exception
handling does not suppress a normal test failure. Parent independent rereview is
still required.

Follow-up verification:

- `cargo +1.100.1 fmt --check`: passed.
- `cargo +1.100.1 clippy --all-targets -- -D warnings`: passed.
- `cargo +1.100.1 test --locked`: passed, all 24 integration tests (parallel
  default runner), plus library/binary/doc targets.
- `cargo +1.100.1 test --locked -- --test-threads=1`: passed, all 24 integration
  tests in serial, including both scenarios previously reported as aborting.
- `cargo +1.100.1 build --locked`: passed.

Only `opencode/` was edited; no live service calls, installation or commits were
performed.
