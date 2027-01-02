# vspace

Inserts explicit vertical whitespace. The div must be empty: the handler takes no content, so content stops the build.

## Usage

```markdown
::: {.vspace size=medium}
:::

::: {.vspace size=1.5em}
:::
```

## Sizes

`size` takes a named size or a [CSS length](https://keystone.knight-owl.dev/shortcuts/reference/#values); see
[`vspace`](https://keystone.knight-owl.dev/shortcuts/reference/#vspace). `handler.lua`'s `SIZES` holds each named size's
length and DOCX/ODT paragraph style. PDF and EPUB take an explicit length as written. DOCX and ODT snap it to the
nearest named size, as those formats are approximations for editing and feedback.

The special size `none` (and any zero length, e.g. `0`) emits no output in any format. It lets a composing shortcut
carry a vspace that defaults to nothing, switched on by an author override — see `aligned-figure`. `size` stays
required: `none` asks for no space explicitly.

## Format behavior

| Format    | Output                                            |
| --------- | ------------------------------------------------- |
| PDF       | `\vspace*{<size>}` (starred — forces at page top) |
| EPUB/HTML | `<div>` with `margin-top` inline style            |
| DOCX      | Spacer paragraph with custom style                |
| ODT       | Spacer paragraph with custom style                |

## Shortcuts

Define semantic spacing names via shortcuts:

```yaml
title-gap:
  class: vspace
  interface:
    size:
      bind: class.size
      default: 4em

subtitle-gap:
  class: vspace
  interface:
    size:
      bind: class.size
      default: 2em
```

```markdown
::: title-gap
:::

::: subtitle-gap
:::
```

## Files

| File          | Purpose                                    |
| ------------- | ------------------------------------------ |
| `handler.lua` | Size resolution and format-specific output |
| `style.css`   | Restores `p + p` indent after vspace div   |
