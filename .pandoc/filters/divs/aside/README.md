# aside

Transforms `::: aside` divs into styled callout boxes with a colored left border and light background tint.

## Usage

### Basic types

```markdown
::: {.aside type="tip"}
Use `make lint` before every commit.
:::

::: {.aside type="warning"}
This operation cannot be undone.
:::

::: {.aside type="note"}
The default port is 8080.
:::

::: {.aside type="example"}
See the following code for a working implementation.
:::
```

### Custom title

Override the default title (which is the type in the book's language):

```markdown
::: {.aside type="warning" title="Caution"}
This operation cannot be undone.
:::
```

Suppress the title entirely with an empty string:

```markdown
::: {.aside type="example" title=""}
No title displayed.
:::
```

### Custom accent color

Override the accent color with a `#rrggbb` hex value:

```markdown
::: {.aside type="note" color="#8b6914"}
Custom accent color for both border and title.
:::
```

### Custom font

For a custom typeface inside a callout, nest a `.font` div:

```markdown
::: {.aside type="tip"}
::: {.font family="eb-garamond"}
Aside body rendered in EB Garamond.
:::
:::
```

A shortcut can compose the two handlers in a template so authors don't repeat the nesting:

```yaml
garamond-tip:
  class: aside
  interface:
    type:
      bind: class.type
      default: tip
  body: |
    ::: {.font family="eb-garamond"}
    :::
```

```markdown
::: garamond-tip
Aside body rendered in EB Garamond.
:::
```

### Border suppression

Remove the left border for a lighter look:

```markdown
::: {.aside type="note" border="none"}
Background tint only, no left border.
:::
```

## Attributes

`type`, `title`, `color` and `border`, with the values and defaults
[`aside` takes](https://keystone.knight-owl.dev/shortcuts/reference/#aside).

## Color palette

Each type's accent and background tint has a luminance of its own, so the types stay distinct in grayscale print.
`style.css` and `macros.tex` set the colors.

## Shortcuts

Define a named shortcut in `shortcuts.yaml` to avoid repeating attributes:

```yaml
tip:
  class: aside
  interface:
    type:
      bind: class.type
      default: tip

caution:
  class: aside
  interface:
    type:
      bind: class.type
      default: warning
    title:
      bind: class.title
      default: Caution
```

Then use it directly:

```markdown
::: tip
Use `make lint` before every commit.
:::
```

## Files

| File          | Purpose                                                    |
| ------------- | ---------------------------------------------------------- |
| `handler.lua` | Emits tcolorbox (PDF) or styled div (EPUB)                 |
| `macros.tex`  | Loads tcolorbox, defines colors and `asidebox` environment |
| `style.css`   | Left border and tinted background styling for EPUB/HTML    |
