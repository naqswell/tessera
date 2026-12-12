# Runtime/plugin protocol 1

`tessera-review capabilities --json [--wrapper-protocol 1]` is non-launching:
it requires neither a Git worktree nor HOME/XDG configuration and invokes no
Git, native tool, provider, state initialization or locks. Unsupported wrapper
versions fail. Its JSON has `schema_version: 1`, `product: "tessera-review"`,
`runtime_version`, absolute `runtime_executable`, `wrapper_protocol` (1 when
requested, otherwise null), and a `protocols` object. Version 1 is advertised
for `browser_feedback`, `assignment`, `notes`, `last_turn`, `receipt_retry`, `inbox_open`,
`turn_compare`, `note_checks`, `note_attention`, `note_followup`, `note_send_expected_recipient`,
`agent_message` and `note_discard_expected_batch`.

### Optional agent_message v1

`pln agent --message` accepts a confirmed `{worktree,to:{host,session},
key,body}` on stdin. The request key is 64 hexadecimal characters; the
body is nonblank and at most 16 KiB. The worktree must match the actual
root. The runtime checks the assignment under lock before saving a
receipt and again before delivery. A retry must reuse the exact key,
destination and body. The native key, discussion and receipt are reused.
No background retry runs. JSON responses echo version 1, worktree, key
and to, with `accepted` or `unconfirmed`. A preflight conflict exits 1
with `status:conflict` and reason `recipient_changed` or `pending_receipt`.
Unknown results do not authorize a new request.

`turn current --json` may include `pending_message` for a matching
outstanding person-message receipt and `last_message` for the assigned
session. Both may be null. Setting `TESSERA_CAPTURE_AGENT_MESSAGE=1` in
the capture hook environment opts into storing a supplied nonempty
`last_assistant_message` of up to 16 KiB with the retained iteration.
Only completed turns are used for display. This is not a transcript or
a live session query. Reassignment filters display, not stored history.

### Optional turn_compare v1

`turn current --json` and `turn list --json` include an opaque `snapshot`
token on eligible completed iterations, null otherwise. Pass the older
and newer tokens to `pln turn compare OLD NEW`. No revision expressions,
paths or Git options are accepted as endpoints. The response echoes
`{version:1,worktree,older,newer}` and returns `files` with `path`,
`old_path`, `additions`, `deletions` and a per-file `patch`. Null counts
mean unavailable line statistics; null patch means non-text content.
Empty files means equal trees. Above 4 MiB of combined numstat and patch
output, `too_large:true` replaces the entire file list. Missing, reversed,
duplicate or expired endpoints fail without inspecting live file contents.
Comparison patches are not saved Last Turn anchors.

### Optional note_attention and note_followup v1

`pln note attention` returns `{version:1,worktree,files}`. Each relative
file path maps to `[draft_count,open_count]`. Pending deliveries, unchecked
comments, changed decisions requiring another check and fixed comments are
excluded. The command reads local state; no agent lookup or network access.

`pln note preview-open` returns `{version:1,worktree,recipient,body,count,token}`
for the exact set of confirmed comments currently marked **Still open**.
The preview contains original excerpts and coordinates. It never sends.
After explicit confirmation, `pln note resend-open --expect-recipient HOST SESSION`
accepts `{token}` on stdin. With note and assignment locks held, the runtime
recomputes membership, source and decision tokens, exact body and recipient.
Changes require another preview. Pending receipts block a new batch.

Each reminder has its own receipt and idempotency key. Linked rows
(`followup_of`) track delivery without modifying the original sent record.
An accepted reminder makes the original decision require another check;
the reminder does not create a second decision. An unconfirmed receipt
can be retried as-is. Abandoning it removes the temporary delivery rows,
without turning sent comments into unsent drafts or cancelling a native request.

### Optional note_checks v1

`pln note checks` returns `{version:1,worktree,items}` for confirmed sent
notes only. Each item includes the original comment, path, before text,
optional original and current line and current text, location
(`same`, `moved`, `changed`, `ambiguous`, `missing`, `unavailable`),
decision (`unchecked`, `fixed`, `open`, `recheck`), id and opaque token.
Last Turn rows are translated using the retained patch and original excerpt.
Current content is saved UTF-8 text in regular worktree files up to 4 MiB.
No symlink, rename or fuzzy location inference is attempted.

`pln note code` accepts `{id,token}` on stdin and returns the saved text and
optional line. `pln note decide` requires `{id,token,decision:"fixed"|"open"}`.
Both verify the sent note, source fingerprint and prior decision under the
worktree note lock. A stale request fails; refresh explicitly. Decisions are
stored separately in `<worktree-hash>.checks.json`. These commands do not
reconcile or mutate delivery receipts, edit notes or execute native delivery.
Changed text is never an automatic resolution. A change anywhere in the
checked file invalidates a previously displayed decision on the next read.

`pln --help` identifies `Tessera wrapper protocol: 1`.
`pln --capabilities --json` negotiates with the executable selected by
`TESSERA_REVIEW_RUNTIME`, passing `--wrapper-protocol 1`; it never dispatches
this option to native review.

## Explicit Inbox opening

The additive `protocols.inbox_open: 1` capability advertises the supported
wrapper/runtime operation `pln inbox --open [THREAD]`, with exact runtime argv
`tessera-review native-feedback NATIVE inbox --open [THREAD]`. It does not
advertise native executable presence or an active provider connection.
Negotiation remains non-launching and retains schema version 1 and the
existing protocol versions.

Callers use their frozen worktree as the process working directory. Without
THREAD, Rust resolves that worktree's saved discussion (including existing
receipt-based recovery), then invokes `NATIVE inbox --open [SAVED_THREAD]`.
With no saved discussion, or outside a Git worktree, it invokes
`NATIVE inbox --open`. Bare `pln inbox` retains the same legacy behavior.

An explicit THREAD must be a nonempty string of ASCII letters, digits and
underscores. Rust rejects invalid IDs and extra arguments after `--open`
before calling native tools or resolving state. A valid explicit THREAD is
forwarded unchanged, without consulting the worktree assignment. It names a
native discussion, not an agent session; native tooling owns its existence
and access checks. Other legacy Inbox options are outside this capability.

Only the explicit open action invokes native tooling; capabilities do not.
Native output and nonzero exit status are preserved, and a missing executable
remains an error. Capability version 1 is not evidence of deployment,
authentication, rendered UI, browser opening success or provider delivery.

## Confirmed send

`pln note send --expect-recipient HOST SESSION` accepts the existing stdin
request `{"ids":["draft-id", "..."]}`. Under draft then assignment locks it
checks the authoritative binding before reconciliation or draft/receipt writes.
A mismatch exits nonzero and prints JSON with `version: 1`, `status: "conflict"`,
`code: "recipient_changed"`, `expected_recipient` and `actual_recipient` (null
when unassigned). No receipt or batch is created.

Matching identity freezes the target and saves sending drafts before the
receipt. Delivery reacquires the assignment lock and reloads that receipt;
reassignment refuses delivery and retains the original receipt. Identity is
host/session equality: A→B→A matches A, without a generation counter. Explicit
IDs freeze membership, not draft text; edits made before Rust takes its lock
are included. Legacy `note send` remains available.

## Confirmed local abandonment

`pln note discard --expect-batch BATCH --expect-receipt RECEIPT` requires both
flags together. Under draft then assignment locks it verifies the batch's
sending members, receipt identity, worktree, batch and unconfirmed status.
A mismatch exits nonzero with `version: 1`, `status: "conflict"`,
`code: "pending_batch_changed"`, `expected_batch`, and `expected_receipt`.
It does not discard a replacement batch or reconcile unrelated drafts.

Success clears only a matching binding pointer first (propagating errors),
then returns only that batch's notes to unselected local drafts. The receipt
is retained. This is local abandonment, not native cancellation; an unconfirmed
request may already have been accepted and sending again can duplicate it.
Legacy flagless discard remains available.

## Persistence and concurrency

Draft and assignment lock acquisition is nonblocking. Note operations use
draft→assignment ordering. Assignment changes use
capture→diagnostic→assignment ordering; the separate diagnostic lock uses
blocking acquisition in `src/turn.rs`. Delivery holds assignment only and
releases it before draft reconciliation. Retry uses the saved recipient, body,
native key and reply target; an accepted receipt is not resent.

Writes are recoverably ordered, not a multi-file transaction: sending drafts
without a receipt recover to drafts; a saved receipt remains retryable; a
cleared pending pointer followed by a failed draft write leaves the old local
batch available for another explicit discard. No queue, worker, migration,
agent launch, protection profile or exactly-once execution is introduced.

## Review findings and verification

A separate implementation review checked Git side effects, lock ordering,
identity checks, process failures and recovery ordering. It found that
post-delivery reconciliation previously reported completion even when its lock
or save failed. Completion now depends on successful reconciliation and save;
failed reconciliation does not publish a partially reconciled store.

Rust regression fixtures cover capability isolation, stale and missing
recipients, nonblocking lock contention, identity A→B→A, accepted-receipt
reload across a deterministic process barrier, exact retry request identity,
conditional discard and unrelated drafts, receipt-write failure, pointer-clear
failure and draft-write failure after pointer clear. Git/worktree bytes are
compared around conditional operations. Native transport tests use isolated
loopback fixtures, not live providers. Lock contention is exercised by real
competing processes. The accepted-receipt reload test uses a process barrier
and writes simulated acceptance into the fixture; it does not run two native
deliveries. Failure interleavings are deterministic examples, not exhaustive
concurrency coverage. Lua runtime pinning is separately reviewed.

Independent runtime review approved the implementation with no blocking
defects and independently passed all 41 Rust tests, formatting, Clippy and
diff checks. Its low-priority documentation finding about lock acquisition
and ordering is corrected above; reviewer follow-up remains pending.

Verification on this implementation: Rust 1.100.1 `cargo fmt --check`,
`cargo clippy --all-targets -- -D warnings`, and `cargo test --locked` passed
(41 tests; one opt-in native preset test ignored). All 54 existing Python
checks passed. The existing Neovim `check_review_notes.lua` and
`check_last_turn.lua` passed in disposable profiles with external commands
blocked. These checks do not certify live delivery, browser rendering or
phone access.

The additive Inbox capability was subsequently checked with the same Rust
commands (43 passing tests; the native preset test still ignored) and all 54
Python checks. New isolated process fixtures assert exact wrapper/native argv,
saved and explicit thread routing, native nonzero status/output preservation,
rejection of invalid explicit threads before Git/native/state access, and
capability negotiation without Git/native calls or state initialization.
A separate implementation review found no additional blocking issue in the
bounded addition; independent review of this addition remains pending. No
live Inbox, provider, browser or deployment was exercised.
