# Optional OpenCode provider review

## Architecture gate

Independent review approved a separate optional provider after ADR 0005:
exact-session routing with a pre-submission directory observation, rather than
an execution-directory lease.

Material decisions recorded in the provider contract:

- Reuse the existing public assignment operation without changing its binding.
  It currently depends on native Inbox availability even when OpenCode is the
  delivery service. Do not hide that dependency or read private binding files.
- Revalidate assignment and observed directory at Send/Retry, not only Prepare.
- Persist the immutable native request identity before dispatch. This is
  receipt-like integration state, not a background queue or task database.
- Keep credentials outside saved submissions and bind them to an explicit
  endpoint. Do not discover/start a service or follow redirects.
- Never automatically retry or repost a locally accepted submission.
- Validate the returned original item, not just its HTTP success status.
- Document native retention limits; deleted items have no published perpetual
  deduplication guarantee.

The public V2 API research is evidence of a candidate integration contract,
not evidence of deployed-version compatibility or operational delivery.

## Implementation gate

Independent editor review found no material issues in the optional delivery
controls, configuration, integration tests or documentation. It verified
explicit prepare-only behavior, frozen identity/environment, stale callbacks,
duplicate-click suppression, same-path recovery, accepted-no-resend across
refresh and exact preview preservation. All three isolated Lua suites passed.

The actual-binary local-draft composition also passed after these UI changes.
Delivery subprocesses in the editor unit tests were mocked; this does not
verify the provider runtime or its native API compatibility.

Actual-binary composed delivery checks passed against a synthetic loopback
peer: Prepare made no POST; Send preserved the preview; acknowledgment loss
enabled explicit same-request Retry; accepted Status did not repost. The test
uses the actual editor mouse path with an attached grid and isolated state.

The implementation owner reports passing formatting, Clippy, build and 19 Rust
integration tests. Independent provider runtime review remains pending.

## Independent runtime findings

The independent reviewer found a material uncertainty-state defect: a JSON
401/403 during Retry changed a previously unconfirmed submission to terminal
rejected. The latest attempt's authentication refusal cannot establish whether
an earlier attempt was accepted. Correction must preserve prior uncertainty
and permit explicit recovery with the same native ID after credentials change.
A regression must cover loss → authentication refusal → Show → successful retry.

The reviewer also could not complete the integration suite: fake-server reads
timed out, then a panic in the fixture destructor aborted the process. Fixture
reliability and a clean independent rerun remain required; the owner's earlier
passing run does not resolve this evidence.

No additional material runtime defect was identified. Crash-after-POST recovery
and actual descendant termination were noted as gaps in direct test evidence.
These findings required the corrections and follow-up review recorded below.

## Correction and independent verification

The implementation owner corrected Retry authentication handling to retain
earlier unconfirmed evidence. The new regression covers loss, authentication
refusal, local status and recovery with the identical native ID/body.
Additional regressions exercise SIGKILL after POST with lock recovery, actual
descendant termination, idle/partial HTTP requests and safe fixture teardown.

The owner reports 24 passing tests in parallel and serial runs, plus formatting,
Clippy and locked build. Parent reran the actual-binary editor composition after
the correction; it passed.

The independent reviewer approved the corrected offline scope with no new
material findings. Both 401 and 403 regression paths retain uncertainty across
Retry, block repeated Send and recover with identical request identity. The
SIGKILL regression verifies persisted uncertainty and released locking; the
descendant regression verifies the child was alive and subsequently disappeared.

Fixture corrections preserve failures: empty idle connections expire harmlessly,
partial requests remain errors, worker failures fail normal teardown, and
unwinding does not trigger a second destructor panic.

Independent `cargo +1.100.1 test --locked` passed all 24 integration tests with
default parallel execution. Together with the owner's format/Clippy/build checks,
independent editor review and parent's composed rerun, this completes the
implementation's offline verification gate.

This does not certify live OpenCode compatibility, power-loss durability,
perpetual native deduplication or an execution-directory lease.
The offline implementation review itself made no live agent or Jira calls.
After explicit user authorization, a separate live provider smoke check passed;
see [its scope and evidence](live-delivery-check.md). Production Jira was not used.
