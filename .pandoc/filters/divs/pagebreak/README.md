# pagebreak

Inserts a page break. Produces `\clearpage` in PDF and a CSS page-break element in EPUB/HTML. The div must be empty: the
handler takes no content, so content stops the build.

## Usage

```markdown
::: pagebreak
:::
```

## Files

| File          | Purpose                                        |
| ------------- | ---------------------------------------------- |
| `handler.lua` | Emits `\clearpage` (PDF) or an HTML div (EPUB) |
| `style.css`   | `page-break-before: always` rule for EPUB/HTML |
