# Manual review from a worktree

Run these commands in a shell whose current directory is the intended Git worktree. Use another Rex terminal beside a busy agent rather than typing shell commands into its prompt.

```sh
pln --help          # Short commands and examples; starts no server or agent
pln                # Native default/saved comparison
pln uncommitted    # Staged, unstaged and untracked changes
pln staged
pln unstaged
pln last
pln base REF       # Task commits plus current changes since an existing REF
pln inbox          # Optional native Inbox window
```

REF is a placeholder for the task's actual existing base branch, tag or commit; do not type REF literally. No main/master/develop branch name is assumed. Bare pln delegates comparison selection to native default/saved settings. Unlike Neovim's browser-review action, an independent shell command has no selected editor comparison to inherit. The repository default branch need not be the task's base; Tessera does not guess or persist that task binding. --base applies only to base-relative comparisons; it must not be combined with uncommitted/staged/unstaged/last-commit. The base shortcut supplies both --base and --diff-type since-base correctly.

Native review options and directory targets remain available:

```sh
pln staged ../another-worktree
pln base "$TASK_BASE" --no-git-remote-check  # Set TASK_BASE to an existing task base first
pln review --help
pln review ./staged          # Directory named like a shortcut
plannotator review --git     # Unwrapped upstream CLI
```

The command waits while the native browser review is open. Run pln agent once in this worktree to choose a connected session; ordinary Send Feedback then forwards global/file/line feedback to it through native Inbox. Approve notifies that recipient; Dismiss and empty feedback send nothing. Without an assignment the result remains local. No active-chat inference occurs. See [final feedback delivery](manual-feedback.md) for explicit assignment, receipts and retry.

In Rex, the installed browser handler opens on the client displaying the terminal. Keep native browser overrides if present. Other native settings, including data/history and comparison defaults, remain unchanged. --no-git-remote-check is an explicit option when a local review should not query the remote; it does not prevent an intentional Fetch in the UI.

## Installation and existing terminals

```sh
sh scripts/install.sh              # Native binary if missing, PATH, pln
sh scripts/install.sh --with-rex   # Also select the existing Rex browser setup
```

The installer delegates a missing dependency to the official pinned Plannotator installer in binary-only mode. It builds the Rust runtime and links tessera-review and bin/pln into ~/.local/bin and adds a small idempotent PATH block to the zsh startup file. No custom package/update manager, daemon or agent integration is installed.

Open a new zsh terminal after installation. In an already open shell, load the startup file once:

```sh
source "${ZDOTDIR:-$HOME}/.zshenv"
pln --help
```

Keep this checkout in place because pln is a symlink to its small script. Existing conflicting commands are refused rather than overwritten. A symlink-managed startup file is accepted only with the complete documented PATH block already in its source; setup never edits that source. Partial/edited blocks must be repaired before rerunning; see the [exact PATH block](installation.md#manual-cli-setup). Relative runtime overrides become absolute link targets, and an owned runtime link remains usable after rebuilding a cleaned target. The installer preserves existing native Plannotator instead of silently upgrading/downgrading it. Check the tested version with the optional doctor before relying on an untested release.

To remove the commands, inspect the targets of `~/.local/bin/pln` and `~/.local/bin/tessera-review` with `readlink`. Remove only the links installed for this checkout or the explicitly selected runtime, including an owned dangling link after `cargo clean`; do not delete the external runtime or unrelated commands. Remove the five-line Tessera Review user-commands PATH block only if no longer needed by other user commands. For managed dotfiles, edit their source yourself. Preserve other startup settings and backups; do not restore an old whole-file backup over newer edits. Remove optional Rex setup separately using its uninstall command before deleting the checkout. Native Plannotator is a separate dependency; removing these entry points does not uninstall it. `pln agent --clear` explicitly removes only the current worktree assignment. Preserve bindings, feedback receipts, editor drafts and Last Turn history under `${XDG_STATE_HOME:-$HOME/.local/state}/tessera/review` unless separately selected for removal; native history and credentials remain separate.

## Verification

The pinned native CLI was checked in a disposable linked Git worktree with a committed task change, staging, unstaged changes and an untracked file. since-base included all four; uncommitted included the three pending states; staged, unstaged and last-commit matched their documented scopes. Index bytes, HEAD and worktree contents stayed unchanged. These checks are local diff capture, not an agent-delivery or Git-protection certification.
