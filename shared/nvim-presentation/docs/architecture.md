# Architecture and ownership

The user selected this independent package and destination explicitly. The parent
reports the host presentation pilot independently approved after all three P2
findings and the bound-status contract were resolved. This does not constitute
independent approval of the extracted package.

| Owner | Responsibility |
| --- | --- |
| Presentation kit | Bounded label fitting, stateless row rendering, semantic roles, default highlights |
| `kit.native` | Read-only virtual-cell to buffer-byte conversion for an explicit window |
| Consumer adapter | Width allocation, density, overflow, target identity, windows/buffers/extmarks, input and lifecycle |
| Host | Shared navigation/layout, fixed status publication and source capability services |
| Feature | Label/status meaning, domain actions and busy lifecycle |
| UI Core | Generic interaction Store mechanics; stays presentation-free |
| Existing runtime | Domain identity, validation, persistence, delivery and concurrency |

No Store, status Store, queue, layout tree, callback-bearing render model,
registry, source context, lease, menu engine or provider belongs in this package.
Snacks remains an adapter choice; this package does not import it.

The renderer imports only its own text/native modules. Require performs no
Neovim calls. Rendering uses native text measurements but does not create
resources, mutate buffers/options, emit events or invoke supplied callbacks.
Native conversion reads the explicitly supplied target window; it never selects
the last active/current window as a fallback.

Only explicit `setup()` writes package highlights and its single ColorScheme
augroup/autocmd. Default links point to standard Neovim groups, not `Agent*`.
It accepts no global role-map configuration. Adapter-local mappings preserve
load-order independence between host and standalone consumers.

## Host follow-up incorporation

The approved renderer baseline drops compact framing before label text and
keeps icons inline only. This package carries those corrections, removes blank
marker reservations and avoids synthesizing another Loading prefix.

Wheel-cancel repaint, long disabled-reason presentation, fixed-status binding,
layout width distribution and menu lifecycle remain host-owned. The package
does not reproduce those fixes or claim them from a row-rendering test.

## Remaining gates

1. Independently review this package's code, semantic adaptations and evidence.
2. Parent assigns host migration: replace the private renderer with delegation.
   Do not copy a second renderer or infer package selection from sibling paths.
3. Independently review real host/standalone compositions, including missing or
   incompatible selected dependencies and existing browser/plain-file hooks.
4. Install the selected existing checkout only when the user requests that step.

No Git initialization, commit, installation, global configuration, host mutation
or release is part of extraction.
