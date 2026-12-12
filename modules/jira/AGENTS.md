# Working on Tessera Jira modules

Keep the root and plugin READMEs, installation and removal instructions,
fixture examples and public contracts aligned with each user-visible change.
Check clean demo startup with explicitly selected dependencies and validate
local links. Document what is available in the published revision separately
from unpublished development work.

Read GLOSSARY.md, docs/requirements.md, docs/architecture.md and
docs/implementation-contract.md before behavior changes.

Keep access/ and nvim/ independently usable. Runtime operations belong in Rust;
Lua owns Neovim presentation, local navigation and editor-specific persistence.
Do not introduce a mandatory HTTP service, task database, agent launcher or
automatic retry queue.

Jira is explicitly enabled per project. Preserve canonical project identity,
configured source identity and frozen panel/snapshot identity. Never fall back
to another Jira or infer an agent from terminal/editor focus. Do not read or
execute project-local configuration automatically.

Only the assigned owner edits a module during parallel work. Reviewers inspect
without editing. Keep unrelated Tessera checkouts and user settings untouched.
Do not commit, install globally, change network settings, start private access,
or send messages unless explicitly requested.

All project text is English. Preserve original user/Jira text as data.
Use maintained dependencies and supported interfaces; do not patch upstream.

For Rust changes run cargo fmt --check, cargo clippy --all-targets -- -D warnings,
and cargo test --locked in each changed Rust crate (access/, handoff/ or opencode/).
Write runtime regressions in Rust and
editor regressions in Lua using isolated state. Use synthetic offline fixtures
for default checks. Actual Jira/browser/agent tests are separately selected.

Perform a separate code review before reporting a completed implementation
slice. Inspect subprocess cleanup, bounds, pagination, project/source routing,
stale callbacks, immutable context persistence and claims of delivery.

Keep GLOSSARY.md free of implementation detail. Update domain-model.md when
relationships or evidence states change; record consequential trade-offs
sparingly. A Handoff draft is not a Delivery receipt. Native continuation
substitution is not strict exact-session delivery; it remains unsupported.
