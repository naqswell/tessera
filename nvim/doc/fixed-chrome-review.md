# Fixed chrome implementation review

Implementation-side inspection, separate from the automated suites. Independent
host/module review and combined host checks remain pending.

## Findings addressed

- Moving focus to chrome must not change Prepare's selection. Actions read the
  original content window; the attached test selects the second list card before
  preparing through chrome.
- Revision checks alone do not reject an overflow menu after a tab round trip.
  Standalone chrome invalidates its input epoch on tab departure as well as
  geometry changes. Deferred choices and pressed targets validate both values.
- Neovim resolves a mouse-press mapping in the previously focused buffer.
  The initial synchronous forwarding was unsafe: host mappings can change focus
  while Jira's expression mapping still holds textlock, producing E565. The
  content-focused attached test reproduced the exact failure.
  Forwarding now returns native LeftMouse followed by an ordered `<Cmd>` that
  runs outside expression textlock, before the queued release. It rechecks the
  captured pointer, original/target buffer identities, geometry, tab/input epoch,
  mapping identity and Jira revision before invoking the target callback.
  An arbitrary `vim.schedule()` press would risk running after release and is
  deliberately not used. Wheel input over chrome also routes to content.
- Closing the original content window can leave its buffer displayed elsewhere.
  Window closure now disposes the attachment and cancels requests independently
  of buffer wipeout; late responses cannot recreate the panel.
- A missing chrome window must not reopen during a background response while
  Files is active. Recreation is deferred until the panel is explicitly revisited.
- Host attachment failure closes the new panel without starting a request or
  creating a competing standalone owner. A nil capability result uses fallback.

## Boundaries inspected

The host receives presentation and callbacks, not source/profile/environment
configuration. Origin is captured before panel tab creation. Actions have stable
IDs and current enabled/revision guards; keyboard dispatch uses IDs. Content
rendering contains no action rows, and exact preview construction is unchanged.
No access, snapshot, draft, delivery protocol, Git, installation or user-settings
operations were added.

## Evidence and remaining gates

`sh tests/run.sh` exercises the five existing suites plus `pointer_ui`. Attached tests cover fixed
coordinates, 35×24 capacity, short screens, wide Mobile, borders/padding, native
keys, stale menus/clicks, unavailable origin, Files/background responses, selected
issue Prepare, exact previews, explicit Send/Retry, cancellation and cleanup.
Host API tests use a mock handle; they do not certify the actual host composition
or a terminal/browser session. Those checks and independent follow-up belong to
the parent integration review.

## E565 follow-up review boundary

The urgent fix is limited to deferred forwarding in `panel_chrome.lua`, its two
call sites (including the content mapping in `init.lua`), and the real pointer
regression. Ongoing registration changes in `config.lua` are separate unfinished
work. `pointer_ui.lua` starts real input with content focused, and uses a minimal
normal host mapping that calls `nvim_set_current_win`, matching the reported
failure. It asserts no errors, ordered press/release, Files return, original
cursor/source retention and no refetch at 80/35 columns. Native WinEnter hooks
resize, switch tabs, or close chrome between expression evaluation and deferred
dispatch; all suppress the stale forwarded action. No mapping callback is invoked
directly by the test driver.

All six suites pass with this fix. Independent review and actual-host/physical
phone verification are pending; this does not claim the phone session is fixed.
