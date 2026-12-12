# Presentation API 1

Import `tessera_nvim_presentation`; verify `kit.api_version == 1` and all required
functions before registering dependent UI. [The preflight example](../examples/activation.lua)
demonstrates a minimal version/function check with an injectable loader for tests.
No automatic installation, host lookup or fallback implementation is provided.

## Surface

| Function | Contract |
| --- | --- |
| `kit.setup()` | No arguments, no return values. Register defaults and one ColorScheme callback |
| `kit.fit(text, width_cells)` | Sanitized/clipped string of at most the requested display width |
| `kit.button(text, width_cells, icon?, icon_on_top?, align?, visual?)` | Exactly three strings, each exactly the requested width |
| `kit.compact(text, width_cells, visual?)` | One padded string, exactly the requested width |
| `kit.highlights(visual?)` | Fresh ordered list of semantic role names |
| `kit.native.byte_span(win, row1, first_cell1, last_cell1)` | Zero-based start byte, exclusive end byte; `(0, 0)` for invalid/empty/unsupported input |

There is no top-level `byte_span`, public `tokens`, role-map setter, Store or
`setup(options)`. `icon_on_top` is a legacy boolean hint accepted without moving
an icon onto a border: both values allow the same optional inline accent, as
in the corrected host renderer.

## Renderer input and widths

- Text is valid UTF-8, at most 4096 bytes; an empty label is permitted.
- Icon is nil or valid UTF-8, at most 128 bytes. Empty icons add no separator.
- Width is a finite integer in `0..4096` display cells. Invalid/oversized values
  raise `invalid_width_cells`; no allocation is attempted for unbounded widths.
- `align` is nil/`center` or `left`. Unsupported alignment and nonboolean
  `icon_on_top` raise `invalid_alignment` / `invalid_icon_on_top`.
- `visual` is nil or a plain table containing only optional boolean fields
  `active`, `focused`, `pressed`, `enabled`, `busy`, `checked`.
  Unknown fields, metatables, handles and callbacks raise `invalid_visual`.
- Malformed/unbounded labels and icons raise `invalid_text` / `invalid_icon`.
  C0 controls, DEL, tabs and newlines in labels/icons become single spaces.
  Leading composing marks/modifiers receive a dotted-circle text anchor when
  native measurement shows they would otherwise consume a padding/border cell.

Fit uses Neovim's display widths and the host's native composing-character groups,
extended for joined emoji, modifiers and regional-indicator pairs. It does not
claim a complete Unicode UAX #29 grapheme implementation. When truncating, use
an ellipsis, or `.` when the current ambiguous-width configuration makes the
ellipsis too wide. Width zero always returns empty strings.

Labels take priority over optional markers/icons. Markers contain only actual
state indicators (`>`, `*`, `~`, `!`, `v`, `[x]`/`[ ]`); there are no reserved
blank marker slots. The complete marker sequence is included only if it and the
complete label fit. An icon is included only if the resulting complete label and
icon fit. There is no automatic `Loading` prefix; feature-owned text is preserved.

Compact controls use brackets when the full label fits inside them; otherwise
drop brackets before fitting the label to the entire width. Thus `Files` at five
cells remains `Files`, not `[Fi…]`. At seven cells it is `[Files]`, including
active/focused states whose markers cannot also fit.

Three-row buttons use plain square borders, never border icons. At widths below
three, top/bottom rows are spaces and the middle uses the full width for text.
If native measurement makes any box-drawing border wider than one cell, the
same renderer uses ASCII `+-|` borders to preserve its exact width contract.
This is a glyph-mode adjustment, not a missing-dependency styling fallback.

## Roles and setup

Role order, applied left to right:

1. `Disabled` when `enabled == false` or `busy`; otherwise `Action`.
2. `Active` when active.
3. `Checked` when checked.
4. `Busy` when busy.
5. `Focus` when focused.
6. `Pressed` only when pressed, enabled and not busy.

State roles remain present when narrow text fitting omits markers. The adapter
owns full-target painting and interaction gating; these roles grant no authority.
Tiny widths cannot show every state and label simultaneously. Adapters own
minimum usable widths and overflow rather than asking a renderer to invent room.

| Default `TesseraUI*` role | Standard linked group |
| --- | --- |
| Surface / Text / Action | Normal |
| SurfaceFloat | NormalFloat |
| Muted / Disabled | Comment |
| Heading | Title |
| Border | FloatBorder |
| Active | Visual |
| Focus | Underlined |
| Pressed | IncSearch |
| Checked | Special |
| Busy / Info | DiagnosticInfo |
| Warning / Error / Success | DiagnosticWarn / DiagnosticError / DiagnosticOk |
| DiffAdd / DiffDelete / DiffChange | Corresponding native Diff group |

All registrations use `default = true`. Setup/module reload and ColorScheme
events do not replace an existing user override. A theme that explicitly clears
a user override is responsible for that clearing; this package does not keep a
shadow palette or restore deleted overrides. One `TesseraNvimPresentation`
augroup contains one ColorScheme handler after repeated setup/reload.
Existing host-defined groups are also honored as existing definitions; coordinated
host migration must manage its own legacy definitions without deleting user
overrides. The package never force-replaces them.

Setup changes no mappings, global options, buffers, windows, extmarks or domain
state. Consumer overrides are local role-to-group mappings, not setup arguments.

## Native coordinate contract

Pass an explicit positive real window ID, a one-based buffer row and one-based
inclusive **logical buffer-line virtual cells**. These are not screen x
coordinates, wrapped screen rows, gutter columns or mouse coordinates. Adapters
must perform their own screen-to-line transformation and lifetime validation.

Read the current actual line and use that target window's `virtcol` measurements,
including its tab settings. A range touching part of a wide/composing/emoji group
returns the entire related group. Beyond-EOL portions are clipped to overlap;
wholly beyond-EOL ranges return `(0, 0)`, never the last character.

Zero/current-window aliases, missing/closed windows, invalid rows/cells, reversed
ranges, empty lines, invalid UTF-8, lines over 65536 bytes, concealed windows and
native failures return `(0, 0)`. Coordinates must be positive integers no greater
than 2147483647. Empty spans must be skipped by the adapter, not expanded.

The helper does not model inline virtual text, conceal transformations or
screen overlays; it is intended for the kit's ordinary rendered buffer lines.
It changes no current window, cursor, options, text, highlights or extmarks.

## Runtime capabilities

Rendering/setup requires Neovim 0.10+ with `strchars`, `strcharpart`, `char2nr`,
`strdisplaywidth`, `nvim_set_hl`, `nvim_create_augroup` and `nvim_create_autocmd`.
Native spans additionally use `virtcol` with explicit window ID,
`nvim_win_is_valid`, `nvim_win_get_buf`, `nvim_get_option_value`,
`nvim_buf_line_count` and `nvim_buf_get_lines`.

Standalone Lua import is supported for preflight, not rendering. Setup diagnoses
unsupported native text/setup APIs clearly. Native span read failures return an
empty span. Actual older-version certification is limited to the versions in
the verification report.
