# quote

Wraps content in a narrowed (indented) block with left and right margins. A pure structural wrapper with no attributes —
the block-level equivalent of indentation.

This handler is not typically used directly in Markdown. It is composed into system shortcuts like `epigraph` through
their templates.

LaTeX uses a `keystonequote` environment (defined in `macros.tex`) that wraps the built-in `quote` with vertical
spacing, its content kept as AST by `kast.latex.env()` (same pattern as `aside`).

## Attributes

None. The handler always applies when matched.

## Known limitations

**DOCX/ODT composition**: When `quote` is nested inside a composed shortcut, Pandoc's DOCX and ODT writers do not
propagate the `custom-style="Quote"` through nested handler divs. The `Quote` paragraph style is present in the
reference document but does not appear in the final output. The style works correctly when `quote` is used as a
standalone div (`::: quote`).

## Files

| File          | Purpose                                      |
| ------------- | -------------------------------------------- |
| `handler.lua` | Wraps content in indented block per format   |
| `macros.tex`  | `keystonequote` environment (quote + vspace) |
| `style.css`   | Left/right margins for EPUB/HTML             |
