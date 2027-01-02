# multicol

Wraps content in a multi-column layout. PDF output uses the `multicol` LaTeX package; EPUB/HTML output uses CSS
`column-count`.

On a PDF page that already has two columns (`classoption: [twocolumn]`), the text flows in them.

## Usage

### Default two-column layout

```markdown
::: multicol
First column content flows here. When the text reaches the midpoint
of the page width, it wraps to the second column automatically.
:::
```

### Custom column count

The `cols` attribute sets the number of columns:

```markdown
::: {.multicol cols=3}
Content flows across three columns. Useful for compact reference
lists, glossaries, or index-style layouts.
:::
```

## Attributes

`cols`, with the values and default [`multicol` takes](https://keystone.knight-owl.dev/shortcuts/reference/#multicol).

## Shortcuts

Define a named shortcut in `shortcuts.yaml` to avoid repeating attributes:

```yaml
three-col:
  class: multicol
  interface:
    cols:
      bind: class.cols
      default: 3
```

Then use it directly:

```markdown
::: three-col
Content in three columns.
:::
```

## Files

| File          | Purpose                                      |
| ------------- | -------------------------------------------- |
| `handler.lua` | Emits the columns as LaTeX or HTML           |
| `macros.tex`  | Sets the columns with the `multicol` package |
| `style.css`   | Default two-column CSS for EPUB/HTML         |
