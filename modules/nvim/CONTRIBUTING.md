# Contributing

Read AGENTS.md before changes. Keep one task per worktree, preserve existing user configuration, and keep machine-specific settings outside the checkout. Use English for code, help, and documentation. Do not modify vendored/upstream tools or install global agent hooks as a side effect.

Run the portable installer check and relevant Neovim checks documented in README.md and AGENTS.md. Use an isolated XDG_CONFIG_HOME linking to this checkout so newly added Lua modules are included. Browser review must preserve Git HEAD, index and worktree. Provider tests use disposable repositories; real agent/browser checks are opt-in.

Before submitting, perform a separate code review and run git diff --check. State the visible behavior, validation, and remaining limitations. Never equate a recorded comment, delivered message, or completed agent fix.
