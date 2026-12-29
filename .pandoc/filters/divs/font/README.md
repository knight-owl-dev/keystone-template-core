# font

Applies font-family, font-style, and/or font-size overrides to blocks or inline text. All three attributes can be used
independently or combined on a single element.

## Usage

Block-level (fenced div):

```markdown
::: {.font family="libertine"}
This paragraph will render in Linux Libertine.
:::

::: {.font style="italic"}
This paragraph will render in italic.
:::

::: {.font size="small"}
This paragraph will render in a smaller font.
:::

::: {.font family="dejavu-sans" style="bold" size="large"}
This paragraph is set in bold DejaVu Sans at a larger size.
:::
```

Inline (bracketed span):

```markdown
A word in [Libertine]{.font family="libertine"} inline.

This has [italic text]{.font style="italic"} in the middle.

This has [small text]{.font size="small"} in the middle.

Here is [bold large DejaVu Sans]{.font family="dejavu-sans" style="bold" size="large"} inline.
```

## Families, styles and sizes

The families and sizes [`font` takes](https://keystone.knight-owl.dev/shortcuts/reference/#font) come from the font
registry (`lib/fonts/registry.lua`): each family's PDF font and EPUB fallback stack, and each size's LaTeX command and
CSS `em`. Styles are `handler.lua`'s `STYLE_MAP`. User fonts registered in `fonts/fonts-registry.yaml` are families too;
see [Custom fonts](https://keystone.knight-owl.dev/writing/typography/#custom-fonts).

The math face, `latin-modern-math`, and the ornamental faces (`noto-symbols`, `fourier-ornaments`, `imfell-flowers-1`,
`imfell-flowers-2`) have one variant each. PDF and EPUB embed their OTF; DOCX and ODT have no system fallback, so the
glyph passes through in the document font. See
[Math symbols](https://keystone.knight-owl.dev/writing/typography/#math-symbols) and
[Ornamental fonts](https://keystone.knight-owl.dev/writing/ornaments/).

`normal` style is upright and regular weight, undoing an italic or bold the text sits inside — the state a shortcut that
defaults a style otherwise can't reach. In DOCX a span can't undo its paragraph's: Word toggles bold and italic across
style layers.

Style declarations live inside the same `\begingroup` scope as the family switch, so they survive fontspec's NFSS reset.

## Shortcuts

Instead of repeating `.font family="eb-garamond"` throughout a manuscript, define a named shortcut in `shortcuts.yaml`:

```yaml
garamond:
  class: font
  interface:
    family:
      bind: class.family
      default: eb-garamond
    size:
      bind: class.size
    style:
      bind: class.style

garamond-italic:
  class: garamond
  interface:
    style:
      bind: class.style
      default: italic
```

`garamond` exposes `size` and `style` without defaults — the author can override them inline. `garamond-italic` chains
to `garamond` and pins `style` to italic while inheriting `family` and `size`.

Then use it directly:

```markdown
::: garamond
This paragraph renders in EB Garamond.
:::

A word in [EB Garamond]{.garamond} inline.
```

## DOCX/ODT rendering

TeX Live fonts are not available in word processors, so DOCX and ODT output maps each registry font to its **system
fallback** — the second quoted value in the CSS fallback stack (e.g. `"Georgia"` for libertine). The handler sets
`custom-style` attributes that reference pre-generated styles in the reference document.

The style IDs, `font:style:size` segments with sizes in em, and their point sizes are `lib/fonts/registry.lua`'s
(`font_style_id`, `size_style_id`); the styles are generated from the registry over every font × style × size
permutation and baked into the reference documents under `.pandoc/includes/`.

## Files

| File          | Purpose                                                                                                            |
| ------------- | ------------------------------------------------------------------------------------------------------------------ |
| `handler.lua` | Sets the content in a group after `\<font>\<style>\<size>` (PDF), CSS classes (EPUB), or `custom-style` (DOCX/ODT) |
| `style.css`   | CSS rules for `.style-italic`, `.style-bold`, `.style-bold-italic`, `.style-normal` (EPUB/HTML)                    |

`keystone.lua` reads the same registry and injects its `\newfontfamily` declarations into `header-includes` (PDF) and
its CSS `font-family` and `font-size` rules into the `css` metadata list (EPUB/HTML).
