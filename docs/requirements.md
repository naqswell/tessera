# Requirements

1. Export the approved bounded API 1 under `tessera_nvim_presentation`.
2. Keep require side-effect free; setup is explicit, no-argument and idempotent.
3. Register default standard-linked `TesseraUI*` roles with one package-owned
   ColorScheme handler. Existing user overrides win; no global adapter role map.
4. Accept only bounded UTF-8 labels/icons, nonnegative integer display widths and
   the six optional boolean visual fields. Invalid renderer inputs fail clearly.
5. Fit every valid output within its cell budget, including zero, narrow Unicode
   and ambiguous-width modes. Never split the supported composing/emoji groups.
6. Keep labels identifiable at reasonable budgets. Omit optional marker/icon
   decoration before clipping a label; compact framing is expendable.
7. Keep icons off borders. Preserve exactly three button rows and one compact row.
8. Return ordered semantic role names; do not embed host-specific group names.
9. Keep native reads in `kit.native`; invalid/empty ranges return empty byte
   spans instead of selecting an unrelated character or current window.
10. Leave UI resources, input, density, overflow, fixed-status publication and
    lifecycle with adapters. Do not import UI Core, Snacks or host source.
11. Selected missing/incompatible dependencies fail feature activation; no style
    fallback, implicit clone or installation. Independent features stay independent.
12. Preserve MIT attribution and exact changing host-source fingerprints.
    Package checksums identify uncommitted source, not a made-up commit.
13. Verify narrow labels, Unicode fitting/spans, load-order/setup/theme behavior,
    import side effects, preflight mocks and approved-host rendering comparisons.
14. Independent package review precedes host migration; host pilot approval is
    not package acceptance or standalone visual parity.
