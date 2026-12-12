# Explicit existing-checkout installation

The Lua module exists as an uncommitted implementation candidate. Independent
code review is pending before parent-owned host migration. No installation was
performed by the core owner. The manual packaging contract follows.

## Select one dependency

Consumers explicitly select `tessera-ui-core` independently of the Tessera host
and Rust runtimes. Host-free Review/Jira must use the same selected core contract.
There is no `try shared core, otherwise use bundled/host Store` fallback.

After selecting the exact tested/reviewed source identity, choose one mechanism:

- **Existing plugin manager:** add an explicit core dependency using an existing
  local checkout and the exact tested source identity. Use the manager's normal
  dependency ordering and lock mechanism; core does not create a manager or
  automatically clone/update repositories.
- **Native Neovim packages:** manually place or link the chosen existing checkout
  in the user's selected native package location. For an optional package, load
  it explicitly before consumers. Use user-chosen paths, not tracked machine paths.
- **Existing source checkout:** explicitly add that checkout to the consumer's
  runtime search path, or the Lua package search path for standalone tests.
  No installation script clones another checkout or rewrites global configuration.

For example, in the user's existing Neovim setup, explicitly prepend the selected
local checkout with `vim.opt.runtimepath:prepend(chosen_checkout)` before loading
the dependent feature. This is consumer configuration, not module import behavior.
For standalone Lua, add the checkout's `lua/?.lua` and `lua/?/init.lua` paths to
the caller's `package.path`. The executable counter example assumes execution
from this checkout's root; it does not edit persistent configuration.

Do not configure multiple competing core copies on the same search path.
Updates and rollback explicitly select another tested revision; no automatic
update policy is enabled. Removing core disables dependent features without
deleting Review/Jira drafts, history, receipts or configuration.

## Compatibility admission

Before registering actionable UI or starting work, a consumer loads the module
and verifies `API_VERSION == 1` plus the documented required surface. Package
version and exact composition-tested source identity are recorded separately.
An upstream MVIKotlin commit is never substituted for the core revision.

On missing or incompatible dependency, show a clear diagnostic such as:

> Review UI requires Tessera UI Core API 1. Install/select a compatible core
> checkout explicitly, then reload the feature.

Keep unrelated features operational and persisted state untouched. Do not
silently choose a different implementation, perform actions, create an alternate
Store or delete UI/state owned by another consumer.

## Verification evidence

Record the resolved module path locally, API/package version,
exact tested source identity and composition results. Do not track personal
machine paths. For an uncommitted candidate, record a complete SHA-256 source
manifest and explicitly say it is uncommitted. A future release/tag is not
claimed by the `0.1.0` package metadata.
