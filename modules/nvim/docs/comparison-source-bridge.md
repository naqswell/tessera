# Comparison source bridge: proposed hook contract

## Approved transport/history/root addendum (supersedes earlier limitations)

The parent reports independent architecture approval of these exact extensions.
Registry v1 and ordinary comparison schema v1 are unchanged. Implementation is
host-only; consumer/native persistence boundary verification is separately owned.

- Adapter exports `patch_version = 1` and `patch(snapshot)`.
- `comparison.transport = { version = 1, kind = 'patch',
  format = 'git-unified', encoding = 'utf-8', scope = 'comparison',
  bytes = N, sha256 = '<64 lowercase hex digits>' }`.
- Retain complete original raw patch bytes before splitting, clipping or
  decoration, including CRLF, trailing newline and no-newline markers. Never
  reconstruct bytes from rendered lines. Bytes/maps remain private outside
  Store; only the descriptor participates in binding.
- The shared bound is **16 MiB (16 * 1024 * 1024 bytes)**. Require valid UTF-8,
  no NUL and a matching length/digest. Oversize content is unavailable, never
  truncated for transport. Binary patch sections remain unsupported pending
  native-parser fixture approval.
- A certified transport snapshot has no top-level `revisions`. Success has no
  `browser_error`; unavailable transport has an explicit error. Old consumers
  must fail closed, never infer a working comparison.
- `patch(snapshot)` validates the original certificate and original lease and
  returns `bytes, nil` (including the valid empty string), or `nil, error`.
  `nil, nil` is permitted only for an unclaimed source. Advertised transport
  with a missing hook/version, nil/nil result, malformed/mismatching descriptor
  or expired lease is terminal rejection; no recapture/fallback.
- Scope is the complete displayed comparison/file filter, not one selected hunk.
  Mobile Changes file paging and marker filters are local navigation within
  that comparison. Each page revokes the previous lease. The index has no
  anchorable rows; its marker locations project exact matches from the raw
  patch. Detail rows must match the original slice byte for byte at its
  recorded offset before they can inherit source coordinates. Paging never
  substitutes a partial patch for the original comparison transport.
  History is one selected entry's exact endpoint pair, not concatenated log
  output. Normal merge support requires an explicit parent and ordinary
  two-endpoint diff; combined diffs are unsupported.
- History anchors use `revision.kind='history'`, exact commit OIDs, source-file
  line numbers, old deletions/new additions and context, and original excerpts
  without renderer prefixes. Reject headers, mixed paths/sides, noncontiguous
  ranges and cross-entry selections.

### Root-only schema v2

Only verified parentless history may use `comparison.version=2`:
`owner='host'`, `kind='history'`, `root_commit=true`, **left absent**,
`right={source='commit',commit='<full OID>'}`, plus the existing canonical root,
generation, native identity, selection and original validator lease.
Path/side are present only for an anchorable selection, and side MUST be `new`.
Optional transport is the same v1 descriptor above. Reject every other v2 shape.

At production time, verify the actual raw object is a commit with **zero parent
headers**, with replacement-object interpretation disabled. A failed `OID^`,
shallow boundary, unavailable parent, log text or an empty-tree comparison does
not prove root status. Produce the patch from the same exact object under the
same no-replacement semantics. Verification failure is claimed unsupported.

Root anchors support only single-path contiguous new lines; old/deletion/header
anchors reject. The Rust projection is `revision={kind='history',label=...,
right={source='commit',commit=...}}`: no `version`, `root_commit` or unknown Rust
fields. Browser review uses immutable transport only, with `revisions` absent;
never run `OID^` or recapture. Without transport, browser is explicitly
unavailable while independently valid notes remain possible.

Required fixtures include real isolated root commits, ordinary/merge commits
with omitted-left rejection, shallow commits whose raw objects have parents,
wrong-type objects, malformed/stale/old-side certificates, rename/entry
boundaries, exact root stdin bytes, UTF-8/NUL/16-MiB/digest boundaries, clipping
and Git changes after capture. Actual native persistence/stdin proof belongs
to the consumer integration owner; producer checks alone do not establish it.

### Producer milestone evidence and review handoff

Stable run `history-transport-pxud_50q` passed 12 checks: `history_context`,
`comparison_transport`, `comparison_source`, `comparison_integration`,
`comparison_reentry`, `layout_state`, `mobile`, `file_return`, `presentation`,
`panel_chrome`, `panel_mvi`, and `empty_menu`. Before/after SHA-256 manifests of
host, actual Review consumer and Core Lua sources matched. `git diff --check`
also passed. The earlier affected branches/commits run passed separately.

Separate author inspection covered Git writes, raw-object root proof,
pre/post-process admission, private byte retention, certificate comparison,
generation revocation and optional consumer boundaries. A native integration
failure exposed an overbroad history-menu lease: unrelated Neo-tree refresh
changed a peer buffer. The menu now uses explicit-window capture, retaining
source identity/epoch/changedtick/directory and request-generation guards.
Full comparison captures still validate every original peer. A dedicated
regression proves peer refresh tolerance and source-edit/A-B-A rejection.
The layout-switch test now checks the certified selected endpoint rather than
expecting the removed concatenated log representation.

This is an independent-review handoff, not integration acceptance. The actual
Review Lua adapter accepted exact ordinary-history and root patch bytes and
anchors from the mobile renderer, including native entry-picker selection.
The host checks do not prove Rust persistence, native patch stdin, browser
rendering, or every desktop inline-history/merge/rename composition. Those
boundaries require the separately owned native fixtures and independent review.
External composition/gallery evidence must identify its copied source snapshot;
earlier snapshots do not contain this additive transport implementation.

Status: exact contract independently approved; host producer implementation
assigned. The normative contract below remains the acceptance boundary.
Implementation and integration require separate code review.
This is not a new registry API or plugin discovery mechanism. Explicit
composition supplies Review's existing `source.snapshot`,
`source.cached_snapshot(context)` and `source.anchor(snapshot, range)` hooks.
Default cutover acceptance remains blocked on exact source parity.

## Explicit composition export

Host public module: `require('comparison_source').adapter()`. It returns
`snapshot(range?)`, `cached_snapshot(context)` and `anchor(snapshot, range)`.
Pass that table as the explicitly selected Review plugin's `source` option:

```lua
require('tessera_review').setup({
  source = require('comparison_source').adapter(),
  notes = true, -- only when explicitly selected
  last_turn = false,
})
```

This example is not installed automatically. The host never imports the Review
plugin. `AgentLayout` registry v1 is unchanged. Host renderers own production
and lifecycle invalidation; plugin consumers use only these hook exports.

Current producer exports also include `patch_version=1` and `patch(snapshot)`.
Working, staged, exact-pair and selected-entry history retain immutable raw
patch transport. Root history uses the verified root-only v2 addendum above.
Mobile history offers an explicit entry picker and explicit parent selection
for merges. Binary/combined diffs remain unsupported. Browser/native persistence
acceptance requires the separately owned consumer boundary tests.

## Hook results and ownership

Both snapshot hooks MUST use these result conventions:

- `nil, nil`: not my surface; the **only** result permitting adapter fallback.
- `nil, message`, where `message` is a nonempty string: claimed but unsupported
  or stale; terminal failure, with
  no ordinary-file/working-tree fallback.
- `metadata, nil`: recognized and certified after schema and lease validation.
  This metadata is authoritative. Review MUST NOT overwrite it with Diffview
  metadata, ordinary-file inference or a default working comparison.

Thrown hooks, malformed results (including empty errors or metadata plus an
error), unknown/missing schema versions, missing/nonfunction validators and
conflicting root/endpoints MUST fail closed. They MUST NOT become `nil, nil`.
The consumer MUST accept ordinary `comparison.version == 1` or the root-only
v2 shape specified in the addendum, validate its required
fields and endpoint tags, and check agreement among `comparison`, top-level
`root`/`revisions` and any `diff_context`. An unsupported browser encoding must
be explicit via `browser_error`, never synthesized from conflicting endpoints.
Certified metadata policy takes precedence over transport availability: an
available immutable patch can remain anchorable while `browser_error` still
disables browser submission (for example staged review). The snapshot exposes the
metadata error rather than replacing it with the transport's own absence.

The host adapter hook `snapshot(range?)` accepts an optional normalized inclusive
array `{ first, last }`. This extends the host hook, **not** the plugin's existing
`source.snapshot(frozen)` overload. Review forwards the range through a separate
internal argument while preserving the frozen-snapshot overload.
It may capture the explicitly invoked current source once. The host
must resolve chrome to its associated content through existing context rules.
`cached_snapshot(context)` uses only the supplied original host-issued context
and already materialized host comparison data. It does not query Git, resolve
filesystem roots, lazy-load modules, recapture focus or mutate presentation.
Missing cached data is unsupported, not permission to guess.

Review owns plain files, native Diffview interpretation and saved Review readers.
The host adapter recognizes host-owned mobile/inline/history comparison
surfaces, including their unavailable/transitioning states. It does not claim an
ordinary file just because a comparison exists elsewhere in its tab. Native
Diffview both-side parity is tested alongside the bridge, not reimplemented.

## Approved metadata

Existing fields retain their meaning: `root`, `revisions`, `title`,
`diff_context`, `browser_error`, `anchor_error`. Add one plain-data field:

```lua
comparison = {
  version = 1,
  owner = 'host',
  generation = 17,
  tab = 1, win = 1002, buf = 4,
  changedtick = 12,
  selection = { first = 8, last = 10 },
  kind = 'compare',
  root = '/canonical/worktree',
  path = 'relative/file',
  side = 'old',
  left = { source = 'commit', commit = '<full-object-id>' },
  right = { source = 'commit', commit = '<full-object-id>' },
}
```

This example is illustrative, not an installed configuration. Endpoints are
tagged `commit` with exact object ID, `index` with stage zero, or `working`.
Do not substitute HEAD for a frozen commit, reverse endpoint ordering or
translate arbitrary history to `working`. Existing browser `revisions` ordering
remains the Review API's ordering; unsupported browser comparisons return
`browser_error` independently of anchor support.

`comparison.selection = { first = N, last = N }` is required on every certified
snapshot, including browser-only multifile/header snapshots. Both values MUST
be positive integer display-row numbers with `first <= last`. They record the
normalized inclusive range admitted at capture, not mapped source-line numbers.
Without a supplied selection, both equal the captured cursor line.

`path` and `side` are optional for a multifile comparison or comparison header:
an exact comparison may support browser review without identifying an anchor.
Such snapshots MUST carry `anchor_error` when no supported single-path/side
selection exists. When present, path must be worktree-relative and side must be
`old` or `new`; any `diff_context` must agree. Header, mixed-side, mixed-path and
noncontiguous selections are unsupported for anchors.

Generation is a host-lifetime monotonic integer allocated on comparison
replacement, invalidation, teardown and restoration. Restoring A after B must
allocate a fresh generation even when all scalar metadata and buffers equal A.
It is never restored from a saved layout. Window reuse, remapping, endpoint
changes and rendered line-map changes revoke the old generation. Revocation
MUST occur **before** replacement, remapping, teardown or transition begins,
including native operations that can fire autocmds. During transition, recognized
surfaces return terminal unsupported. Publish new authority only when the
complete metadata, rendered map and original text are available together.

Host private records hold the immutable rendered-line map and original text
for that generation. They map each selectable display row to exact path,
old/new side and source line. Headers, mixed-side/path and noncontiguous ranges
are unsupported under this contract.
Do not put unbounded maps, handles, validators or native context objects in
Store State. Metadata contains no mutable host-state reference.

## Authority and delayed actions

Additional snapshot field: `validate`, a zero-argument lease validator.
It is a native adapter resource outside Store and outside serialized metadata.
It closes over the original issued context (never a copied/reissued context)
and generation, plus the admitted range and its saved mapping/original text.
It returns exactly `true` only if:

1. Existing `context_valid(original_context)` accepts its source identity.
2. The original tab/window/buffer still owns this comparison generation.
3. Endpoint, path/side, line-map generation and changedtick still match.
4. The admitted selection is the one bound at capture; no replacement selection
   or current cursor has been substituted.

The consumer MUST accept only the literal boolean `true` from validation.
False, nil, any other truthy value, thrown errors and missing leases reject.
Validation does not capture current focus, query processes or re-anchor.
Ordinary focus movement to a picker is not itself permission to substitute a
source. Existing host input-authority rules still apply independently.

Review MUST preserve `comparison` and the original validator closure identity through its
cached-field whitelist and frozen-source path. Include the entire plain-data
`comparison` in `source.binding`; never serialize or compare function addresses.
The original closure stays outside State and serialization; the original opaque
host context MUST NOT be cloned or reissued.
Run the validator before source conversion/anchor creation, after native
operations that can trigger autocmds, after asynchronous picker/callback
boundaries, and immediately before browser submission or composer admission.
These checks compose with existing interaction/input-authority guards; they
do not replace them. The existing
function-identity support in `source.matches` can carry this validation only
if the owner confirms all relevant paths use it; binding equality alone is
insufficient. Retained-reader navigation must not replace a frozen recipient.

## Selection transport and admission

The plugin currently exposes `source.snapshot(frozen)`, while `ReviewNote`
passes an explicit Ex range separately to `compose(range)`. ReviewNote MUST
capture and normalize its Ex range before **any** asynchronous work. The
consumer transports it through a separate internal argument to the host hook
`snapshot(range?)`; it MUST NOT reinterpret the existing `frozen` parameter as
a range. No-argument hook callers remain supported.

For a direct invocation, capture the source cursor and explicit Ex range
together. An explicit Ex range takes precedence over cursor-only selection;
never silently replace it with the cursor. An admitted selection is normalized
to inclusive `{ first, last }` before calling the host hook. Without a supplied
selection, use the captured cursor line for both endpoints. Reject malformed or
unsupported ranges rather than clamping or broadening them.

For `cached_snapshot(context)`, derive the range **only** from the original
issued context's frozen cursor/selection; never accept a replacement range or
recapture current focus or selection. If that context
cannot carry the requested explicit range, the action MUST fail closed rather
than lose the range. No registry API extension is implied.

The host lease binds the admitted range, saved rendered mapping and original
text before async work. The required `comparison.selection` carries that frozen
range in plain metadata; the original closure and opaque context remain native
resources outside Store. The anchor hook must receive that same admitted range.

## Anchor hook

`anchor(snapshot, range)` uses the same tri-state convention. A host comparison
is always claimed, even if stale. Validate its lease first. The normalized
inclusive `range` array MUST exactly equal
`{ snapshot.comparison.selection.first, snapshot.comparison.selection.last }`;
missing or different ranges reject, without cursor fallback or recapture.
Resolve only through the saved
rendered-line map. Return the existing anchor shape:
`root`, `path`, `side`, `revision`, `line_start`, `line_end`, `excerpt`.

The excerpt is the original source text represented by the captured rows,
excluding renderer-only prefixes. Preserve revision, old/new side and range;
never clamp onto another line or read a replacement buffer to reconstruct it.
If native runtime expects patch-line rather than source-line coordinates for
a particular history representation, that representation stays unsupported
until the owners agree its exact existing anchor encoding. History anchor
encoding is currently unagreed: return explicit unsupported for these anchors
and do not claim history parity. Browser review may proceed only where its
exact endpoint encoding is independently certified.

Browser support, anchor support and notes/turn selection remain independent.
No hook chooses or changes an assignment, recipient or receipt identity.

The editor lease governs conversion and admission, not the lifetime of an
accepted immutable anchor. After composer admission, persistence and send use
the established Rust/domain and reader-intent contracts. A later editor
transition must not erase an admitted draft or require a perpetual live editor
lease to send it. Existing changed-code, recipient and conditional-send checks
still apply; an expired lease is never permission to re-anchor.

## Required agreement and acceptance cases

Review consumer agreement and independent exact-contract approval are recorded.
Implementation review must verify result conventions, field names, optional
range transport, validator transport/dispatch call sites and the explicit
unsupported history boundary. History support requires a later
agreement on encoding before it can be claimed.
Review owns schema/tri-state consumption, whitelist/binding/validation changes
and preservation of the original closure identity and full plain comparison.
Host owns generation lifecycle, cached mapping, original text and hook
implementation. No cross-owner edits.

Use actual plugin and core, isolated repositories and existing registry APIs:

- Mobile working/staged/compare/history, inline views and Diffview old/new sides.
- cwd outside displayed root, deletion/rename, old-side selection, mixed/header
  rows, frozen range/excerpt and unavailable metadata.
- A→B→A in the same buffer, same-content rerender, layout restore, changedtick,
  closed/reused windows and stale menus/pickers. All old leases must reject.
- Cached refresh with Git/process/lazy-load/focus-capture traps.
- Explicit Ex ranges different from the cursor, frozen context selections,
  invalid ranges and async/autocmd revocation before admission.
- Unknown/missing versions, malformed fields, missing/thrown validators,
  thrown hooks and conflicting roots/endpoints: no fallback or metadata overwrite.
- Explicit unsupported history anchors; accepted immutable drafts remain
  persistent after editor lease revocation under existing Rust send contracts.
- Navigation to Files and retained reader return without fetch; preservation
  of frozen source, recipient, Git index/HEAD/worktree and persisted drafts.

Do not enable cutover acceptance on mere happy-path metadata equality.

## Producer implementation and review notes

`lua/comparison_source.lua` owns private generation records, saved unified-hunk
mapping/text and opaque-context leases. The host mobile render pipeline pins
commit endpoints before rendering. Ordinary unified context/addition rows map
to the new side; deletion rows map to the old side. Unsupported quoted paths,
partial hunks and non-line visual selections cannot yield anchors. The inline
file list is claimed unsupported; its preview supplies the comparison.

Every producer ticket is single-publication. Renderer replacement, editor/
layout return and inline close revoke before native operations; buffer removal,
window close and buffer mutations also revoke. Publication requires the same
native tab/window/buffer and ticket after callback boundaries. Cached hooks
neither query Git nor canonicalize roots: canonicalization and endpoint
resolution belong to render production.

Separate producer code-review pass examined delayed result ownership,
single-publication generations, native/autocmd mutation boundaries, range
binding, parser ambiguity, root/endpoint agreement and resource retention.
The pass tightened single-publication enforcement, rejected malformed ranges
and traversal paths, and disabled Git textconv for mapped mobile patches.
The current intentional limits above remain acceptance constraints, not parity
claims. Independent code review and parent integration acceptance remain open.

Host checks (from `nvim/.config/nvim`, with isolated XDG and explicit core):

```sh
nvim --headless -u NONE -i NONE -l tests/check_comparison_source.lua
TESSERA_TEST_REVIEW_PLUGIN="$REVIEW/nvim" \
  nvim --headless -u NONE -i NONE -l tests/check_comparison_integration.lua
```

The first check covers exact range/text mapping, invalid certificates, cached
no-query capture, native callback revocation and same-buffer A→B→A. The second
uses the real selected Review consumer with mobile/inline host rendering in a
disposable Git repository and checks HEAD/index/worktree preservation. It does
not launch a browser or provider and does not claim end-to-end delivery.

Stable verification evidence: `comparison-producer-v5tus1zt` contains per-suite
logs and identical before/after manifests for host Lua/tests, selected Review
consumer Lua and core Lua/manifest. All 12 checks passed:
`comparison_source`, `comparison_integration`, `review_cutover`,
`module_registry_ui`, `panel_chrome`, `review_panel_headers`, `branches`,
`commits`, `layout_state`, `mobile`, `mouse`, `file_return`.
`git diff --check` passed. The integration fixture allows posted native layout
restoration to finish before requesting the inline picker.

### Independent review P2: renderer reentry

The independent review found that the mobile renderer installed its request
token after switching to the patch buffer. A `BufEnter` callback could request
Working during an older Compare request; the older continuation then overwrote
the newer kind/title/token and launched its patch process. Producer leases
failed closed, but the newer user intent was lost.

The fix admits a per-tab request before editor/native transitions. The editor
transition accepts an internal admission guard; the renderer binds its original
state/window/buffer and revalidates after endpoint waits, buffer/option changes,
decoration and native view restoration, before launch and publication.
Superseded continuations never reinstall authority. Layout exit and tab closure
revoke request ownership. Background results remain bound to the original tab
and do not require current focus.

`check_comparison_reentry.lua` exercises the actual host renderer at `FileType`,
`BufEnter`, Compare endpoint wait and Staged endpoint wait. It asserts newer
Working kind/title/visible bytes, a valid producer lease, exactly one newer
patch process, no old publication and unchanged HEAD/index/worktree. The retained
independent `reentry.lua` is observational only and remains unmodified.

The audit covered Working/Staged plus branch/commit comparisons through their
shared `AgentLayout.git` renderer, including asynchronous refresh painting and
native layout restoration. Independent follow-up on the original reproduction
is still required. History now supports exact two-endpoint entries (including certified root v2)
with immutable transport and new-side anchors; combined/shared/ambiguous history
remains unsupported. Staged browser submission remains intentionally disabled
while exact staged anchors work, and metadata `browser_error` survives an
otherwise available patch transport.

Follow-up evidence: `comparison-reentry-fix-xv46u8wf`. Nine checks passed:
`comparison_reentry`, `comparison_source`, `comparison_integration`, `branches`,
`commits`, `layout_state`, `mobile`, `file_return`, `review_cutover`.
The unchanged reviewer probe reports Working / Newer request / `-new,+working`
and a Working producer snapshot. Before/after host, consumer, core and retained
probe source manifests are identical. Cutover remains blocked pending follow-up.
