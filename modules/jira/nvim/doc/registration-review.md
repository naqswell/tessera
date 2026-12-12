# Jira registration adapter review

Implementation-side code inspection and offline fixture/composition evidence.
Independent review remains a parent-owned gate.

## Boundary

`registration.lua` adapts Jira to the single host v1 registry. It implements no
registry, store, dispatcher, installation manager or domain transport. The host
receives an opaque stable owner, immutable registration metadata and one global
navigation action. View-specific controls retain the existing panel lifecycle.

## Findings addressed

- Restoring focus before calling the old no-argument open path would hide source
  recapture bugs. Context-taking open/resolve paths now validate issuance through
  the host and consume module-owned frozen bindings. The fixture invokes a valid
  callback with focus on a different project's tab and verifies original routing.
- Menu refresh must not canonicalize paths or read environment settings.
  Native source events/setup populate the local cache; tests replace filesystem
  and environment readers with failing stubs during refresh.
- A return callback must not become a fresh fetch after its retained reader is
  closed. It binds the retained identity and registration/configuration lifetime.
- Late transfer must not remove focused chrome or an active prompt/menu.
  Those states defer handoff; completion schedules a guarded foreground retry.
- Handoff cannot create host chrome alongside standalone chrome. Detach precedes
  attach under a reentrancy guard; cached actions get a new revision. Failure
  detaches the candidate and reconstructs exactly one standalone chrome. Broken
  cleanup is explicitly reported instead of creating a second owner.
- Rejected global registration presentation must not authorize chrome transfer.
  Handoff and global callbacks now require a successful initial publication;
  failure injection verifies standalone ownership remains intact until retry.
- Reconstructing standalone splits emits resize events. A failed-host latch blocks
  automatic re-transfer from those repaint events; only a new explicit readiness
  attempt clears it. The regression asserts one failed attempt, not a retry loop.
- Actual-host composition found that a push after late transfer could reuse an
  invalidated presentation context and erase navigation until another interaction.
  Push now captures a new recognized native presentation context only when its
  prior context is invalid. This does not recapture the retained reader's source
  or invoke any operation. Both load-order composition tests cover the correction.
- Teardown revokes registration before cancelling/closing the owned reader.
  Scheduled reconciliation checks its lifetime, and late process responses retain
  the existing generation/identity guards.
- Command creation must preserve user collisions. The namespaced command and
  compatibility alias are installed only when absent.

## Evidence

`sh tests/run.sh` includes the five original suites, the approved E565 pointer
regression, and the synthetic host registration suite. The latter covers both
load orders, unsupported readiness events, rejected fabricated/stale contexts,
changed source before activation, cached capability policy, retained no-refetch,
owner generations, command collisions, hidden/menu/input-deferred handoff,
attach decline/exception, update rejection, rollback, exact preview/view/source
preservation, and cancellation after teardown.

The synthetic fixture is not certification of the host's full context service
or registry dispatcher. The additional opt-in `host_registration` suite loads the
real host registry/context service/panel/UI and installed dependencies in isolated
XDG state. Both load orders pass, including userdata context validation, cached
source conversion, late handoff, de-duplicated navigation, real content-focused
Files/Jira return at desktop and 35-column Mobile, project-disabled omission on
all surfaces, source rename/replacement rejection and no refetch.

All subprocesses are mocked; package installation and parser downloads are
suppressed. Independent review remains required before declaring the integration
milestone complete. No physical-phone or live Jira/provider claim is made.
