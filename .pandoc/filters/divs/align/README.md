# align

Applies text alignment to block-level content via a single `style=` attribute.

## Usage

```markdown
::: {.align style="center"}
This paragraph is centered.
:::

::: {.align style="right"}
Right-aligned text.
:::
```

## Style values

Each value [`align` takes](https://keystone.knight-owl.dev/shortcuts/reference/#align) maps to a LaTeX environment and a
DOCX/ODT paragraph style in `handler.lua`'s `STYLES`, and to a CSS `text-align` in `style.css`.

`normal` leaves the surrounding alignment, as no style does — the state a shortcut that defaults a style otherwise can't
reach.

## Shortcuts

Common patterns can be named in `shortcuts.yaml`. For combined alignment and font styling, give a shortcut a template
with a font slot:

```yaml
poem-date:
  class: align
  interface:
    style:
      bind: class.style
      default: right
  body: |
    ::: {.font style="italic"}
    :::
```

Then use it directly:

```markdown
::: poem-date
2025-05-23
:::
```

## Files

| File          | Purpose                                                             |
| ------------- | ------------------------------------------------------------------- |
| `handler.lua` | Emits LaTeX alignment environments (PDF) or CSS classes (EPUB/HTML) |
| `macros.tex`  | LaTeX preamble — defines `keystonejustify` environment              |
| `style.css`   | Alignment CSS rules for EPUB/HTML                                   |
