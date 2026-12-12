# Glossary

**Kit**: The independently selected `tessera-nvim-presentation` package.

**Display cell**: A logical terminal character cell measured by Neovim, not a
byte, Unicode codepoint or physical pixel.

**Row**: One single-line string. `button` returns exactly three rows; `compact`
returns one string, including any framing and padding.

**Semantic role**: A name such as `Action`, `Active` or `Focus`, returned in
application order. It is not a global adapter map or a resource identity.

**Visual data**: Optional boolean presentation flags: active, focused, pressed,
enabled, busy and checked. It cannot contain callbacks or native handles.

**Native helper**: A separate namespace for read-only coordinate conversion
against an explicitly identified real window and buffer line.

**Adapter**: Consumer-owned code that selects density/width/overflow, maps roles,
owns buffers/windows/extmarks, handles input, validates authority and dispatches.

**Text first**: Labels keep their space before optional markers, icons and
compact framing. Color/role information survives when markers cannot fit.

**Byte span**: A zero-based start and exclusive end in one actual buffer line.
An empty span `(0, 0)` must not be expanded into a default character highlight.
