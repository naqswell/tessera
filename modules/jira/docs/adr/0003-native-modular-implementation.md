# Native Neovim interface and independent Rust access

After comparing existing CLI/TUI tools, mouse behavior and popularity, the user
explicitly selected an owned implementation and reiterated modularity.

Implement a native Neovim plugin with thin Lua presentation and an independently
usable Rust access executable over the supported command transport. Do not
require jira-cli or an HTTP facade in the primary path.

This trades ready Jira-interface reuse for direct control of mouse navigation,
context preparation and editor integration. Maintained libraries remain
preferred for underlying mechanisms.

Keep generic agent handoff separate from Jira access; it requires an explicit
recipient and supported delivery contract. The first read/context slice must
not claim that saving a snapshot has delegated work.

No automatic installation, global editor change or production Jira request is
implied by this decision.
