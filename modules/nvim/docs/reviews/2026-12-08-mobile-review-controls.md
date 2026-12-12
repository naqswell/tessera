# Mobile review controls: separate manual review — 2026-12-08

## Review outcome

Full Plannotator and Review with agent (Inbox) labels consumed unnecessary phone space. Mobile controls now use Review for the selected-comparison viewer and Agent review for native Inbox feedback. Desktop retains the full provider name and existing menu wording. No upstream UI was changed.

Reviewed geometry, reserved navigation space, callback identity, empty-comparison hiding and capture state separately from test execution. The changes shorten labels without shrinking existing three-row toolbar targets. Review has at least eight columns of hit width; its bottom-right border is clickable. At 32/40 columns Branch remains beside it; at 24 columns comparison selection stays available in the General menu. Both viewer and Inbox actions remain distinct; shortening text does not infer an agent recipient.

## Verification

The UI test uses 24/32/40-column Neovim grids, asserts no overlapping/clipped control bounds, checks target dimensions and clicks the Review button's bottom-right border. The resulting callback retains the exact selected branch comparison. The compact Agent review entry and disabled-provider behavior are checked. Existing real Difit, mobile and mouse checks passed again. The portable installer check is required because the archive includes the updated test/configuration.

The native manual-feedback test additionally runs with a 390 × 844 mobile-emulated Chromium page. It checks the upstream Send to an agent button is at least 44 × 44 CSS pixels and uses actual line-comment and send controls. Codex passed the same-session correction in that profile. OpenCode also passed the same-session correction in the mobile-emulated profile. Browser emulation does not prove finger accuracy, physical target size, keyboard behavior or phone-network reconnection.

No Git operations, feedback-routing defaults, installer choices or remote-control settings were changed by the label adjustment. Separate source review found no additional material issues.
