# Implementation review

## Owner review

Only `handoff/` is implemented. Verification is offline. There is no Git command,
native service, network call, agent discovery or delivery interface.

Material findings and fixes:

- Buffered stdout could flush after deadline: use a duplicated descriptor,
  nonblocking writes and polling without a buffered destructor flush.
- FIFO opening could wait indefinitely: use `O_NONBLOCK` and `O_NOFOLLOW`,
  then check owned private regular-file metadata before reading.
- Replacing rename could overwrite another draft: use tempfile no-clobber
  publication, with a forced-collision regression.
- Lua numeric comparison could reject valid snapshots: raw response is
  authoritative; compare identity/coverage/timing and retain exact original bytes.
- Insecure state paths must not be repaired: preflight existing components,
  require private storage and never chmod existing directories.
- Saving cannot prove delivery or agent cwd: return only `saved_local` and
  label the destination proposed and unverified.
- Composed verification caught invented top-level collection timestamp fields.
  Access actually emits timestamps within `data.coverage`. Validation now reads
  nested coverage timestamps and compares the complete coverage object. Tests
  now load a frozen access-shaped raw envelope inside the Neovim snapshot wrapper,
  with rounded presentation numbers and exact authoritative large integers.
  A real process-boundary regression verifies instruction and number preservation;
  misplaced, missing, mismatched and future collection timestamps are refused.

Residual boundaries: current-user/root directory replacement is outside the
trust policy. A failure after publication can leave a complete draft without
a success response. Read-only files are not tamper-resistant against their
owner. A source label is local identity, not remote authentication evidence.

## Independent review

The coordinating session reported that the independent reviewer found only the
P1 timestamp contract mismatch described above, now corrected. No other material
defects were reported. This does not certify live delivery.

The reviewer also reported one intermittent elapsed-time test failure with an
isolated rerun passing at 5.18 seconds. The former eight-second assertion allowed
only three seconds of process-startup/scheduling margin, and its blocking wait
could hang if the runtime deadline broke. Tests now use a bounded polling
watchdog (15 seconds for five-second pipe deadlines), kill/reap on timeout,
and check the actual stdin deadline error. The runtime deadlines are unchanged.
The original isolated failure's precise scheduling cause was not established.

At the coordinator's request, the authoritative message heading is now
“Jira task instruction”, avoiding a stale “not sent” lifecycle assertion inside
the message. Saved-local status remains in the document, envelope and UI contract.

## Verification

Using Rust 1.100.1, `cargo fmt --check`,
`cargo clippy --all-targets -- -D warnings`, `cargo test --locked`, and
`cargo build --locked` passed. Tests comprise one unit collision regression and
ten integration tests, including real subprocess stalled-input/output and
cancellation cases. No live service was contacted.
