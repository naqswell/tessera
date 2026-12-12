# Remove the Difit component: separate manual review — 2026-12-08

This supersedes the optional-Difit installation choice recorded in the earlier module review. The user selected Plannotator for browser review and retained Changes / Diffview inside Neovim.

## Source review

Removed the Difit server launcher, its server-specific test, npm installation and CI dependency, default fallback, UI names and callbacks. The small read-only comparison-availability cache now lives with the Plannotator adapter; it still invalidates stale asynchronous checks and disables external diff/textconv. A failed spawn clears pending state. Browser review can be disabled or use Plannotator; missing/invalid settings enable nothing. An old saved difit setting requires an explicit replacement and receives a backup when changed, rather than silently choosing an agent or tool.

Runtime handlers and control keys now use browser_review names. The comparison selection and built-in Diffview code are preserved. Compact Review and Agent review labels retain the already reviewed large targets. The native Inbox action still opens its own work/recipient picker; no arbitrary editor patch is silently routed to an agent.

An upgrade left deleted-module Stow links dangling. Reused GNU Stow's standard restow mode rather than writing a link registry/cleanup manager. An isolated fixture verified obsolete owned links disappear and unrelated user files survive. Whole-directory symlinks retain the installer's existing handling. Startup failures do not overwrite the saved provider selection.

Historical evidence may retain Difit references. Current help/instructions no longer offer it; explicit migration tests and the upgrade note are intentional. No third-party source, network policy or other service was changed.

## Verification

The full local portable archive check passed, including explicit obsolete-provider rejection, legacy setting preservation before selection, replacement, repeat setup, spaces, XDG paths, failure restoration, obsolete links and user-file retention. Native Plannotator HTTP captures still matched working, staged, branch and history selections with unchanged HEAD/index/worktree. Review UI, mobile, mouse, branch, layout-state, media, file-return and theme checks passed after the installed Difit package was removed. The updated installed editor's startup check passed with Plannotator selected.

On the current host, only the identified old Difit viewer was stopped; the global npm Difit package and its private dependencies were removed with uninstall scripts disabled. The binary is absent from PATH and its old listener is gone. No global removal is performed by the portable editor installer, since dependencies may be shared by a different user's applications.

Separate review found no additional material issue after these changes. Physical-phone sizing and new arbitrary-range editor-to-agent delivery are not certified by this removal.
