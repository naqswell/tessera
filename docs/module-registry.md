# Native optional-module registry

Implementation: `lua/module_registry.lua` and `lua/source_context.lua`, presented
through `AgentLayout`. The normative API is
[module-registration-contract.md](module-registration-contract.md). Independent
implementation review and real Jira/Review composition remain required before
cutover. Existing user commands and legacy Review operations remain available.

## Adapter-facing API

- `AgentLayout.register_module({version=1,id,label,owner,refresh})`
  returns `handle, reason`. Keep the owner table and refresh function stable
  across repeated readiness calls.
- `handle:update({revision,actions,entries})` returns `accepted, reason`.
  Each accepted update revokes earlier input, including equal-revision updates.
- `handle:dispose()` permanently revokes that handle. Registering again creates
  a new handle; stale disposal cannot affect it.
- `AgentLayout.capture_context(explicit_window_id)` returns `context, reason`.
  Pass a positive native window ID, not `0` or a last-active source guess.
- `AgentLayout.context_valid(context)` returns `valid, reason`.
- `AgentLayout.module_snapshot()` returns fresh immutable metadata.
- `User TesseraHostReady`: `{version=1}`.
- `User TesseraModuleReady`: `{id,generation,revision}` after the first accepted
  presentation. Generations are private, monotonic numeric identities.

Install the readiness listener first, then immediately attempt the same
idempotent registration/reconciliation function if the API is already present.
Readiness does not open a view or authorize an operation.

### LuaJIT immutable views

Neovim's LuaJIT does not support immutable ordinary tables or table proxy
`__len`/`__pairs` as needed here. Context and discovery views use read-only
userdata, recursively, backed by private canonical snapshots. Fields and numeric
indexing work normally. Iterate arrays numerically:

```lua
local context = assert(AgentLayout.capture_context(explicit_win))
for index = 1, #context.windows do
  local peer = context.windows[index]
  consume_native_identity(peer.win, peer.buf)
end
```

Do not use `pairs`, `ipairs`, `vim.deepcopy`, table mutation, serialization or a
fabricated replacement as a context transport. The originally issued context is
required for validation and dispatch. Module-owned domain conversions consume
the frozen fields and retain their own validation; the host never derives a
repository, profile, diff range, anchor or recipient.

## Presentation and ownership

All surfaces use the same accepted action map. `refresh(context)` reads cached
module state only. Module capabilities determine omission versus disabled
entries; absent/unselected capabilities contribute nothing. Presentation,
discovery and painting do not call operation callbacks.

Compatibility UI contributions for an explicitly registered `jira` or `review`
ID yield to that owner. User commands are not deleted or redirected. Generic
retained-panel return entries are de-duplicated by the exact registered module
ID. Panel-specific actions keep their `attach_panel` lifecycle.

Late-host handoff is module-adapter work: reconcile already-open readers, defer
unsafe/hidden transfers, invalidate input, transfer chrome synchronously, and
restore standalone ownership on failure. Registration itself does not remove
windows or launch readers. The synthetic fixture demonstrates this boundary;
it is not a production adapter or shared fallback framework.

## Checks and review

From `nvim/.config/nvim`, use isolated XDG directories pointing to the checkout
and installed core test dependencies:

```sh
nvim --headless -u NONE -i NONE -l tests/check_module_registry.lua
nvim --headless -u NONE -i NONE -l tests/check_module_registry_ui.lua
nvim --headless -u NONE -i NONE -l tests/check_module_late_host.lua
```

The attached-UI tests use `tests/panel_test_init.lua` to suppress parser
installation only. They cover a synthetic third module, both load orders,
immutable recognized context, lifecycle/dispatch, desktop/mobile/context
contributions, and late-host rollback. Run the affected existing host suites
as well. No live provider or browser is needed.

Local implementation review identified and corrected:

- Window ID `0` could follow current focus instead of binding an explicit
  identity; capture now rejects it.
- Focus-restoration autocmds could invalidate source authority after the initial
  check; dispatch now revalidates identity, current window/tab and geometry.
- Concatenated module/entry IDs could collide when IDs contain separators;
  internal rendered IDs now escape their components.
- Re-entrant refresh could overwrite a newer explicit update; the newer accepted
  generation now wins.
- Delayed resize notifications and menu-window changes could revoke newly
  captured input despite unchanged content geometry; geometry is observed before
  capture and epochs advance only for changed native content geometry.
- Native panel menus dropped the requested context surface. Routing now preserves
  it for both attached and standalone native content, with distinct context-only
  and general-only contribution regressions.
- Raw role/association restoration could evade final-value comparison. All
  host-owned metadata writes now use an epoch-invalidating setter, including
  attach/detach and the synthetic handoff. Roundtrip and unchanged-write tests
  cover both metadata fields. The contract explicitly identifies the audited
  mutation boundary; arbitrary unseen raw writes are not intercepted.

Independent code review and both real adapters' frozen-input, capability and
late-host composition tests remain separate gates. Synthetic success is not
evidence of real Jira fetching, Review delivery or physical-phone rendering.
