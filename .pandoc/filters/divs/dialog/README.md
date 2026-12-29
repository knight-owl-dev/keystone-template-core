# dialog

Transforms a bullet list into stylized dialog lines — em-dash macros in PDF, em-dash-prefixed paragraphs in EPUB/HTML.
Both are wrapped in a `dialog` container so each format applies its own visual contract: medskip breathing room above
and below the block, no first-line indent on inner lines.

## Usage

### Default (tight)

Each `-` bullet's opening paragraph becomes a turn;
[Content a dialog leaves out](https://keystone.knight-owl.dev/errors/dialog-content/) covers the rest. Continuation rows
of a wrapped turn flow flush with the body margin. Matches the Continental em-dash convention used in French / Spanish /
Russian literature.

```markdown
::: dialog
- Hello?
- It's me.
- I was wondering if after all these years…
:::
```

### Hanging variant

Continuation rows of a wrapped turn hang under the speech instead of flowing back to the body margin. Common in McCarthy
and many French em-dash conventions; it marks turn boundaries when turns wrap.

```markdown
::: {.dialog style=hanging}
- Hello? She paused, listening for any sound at all from the hallway,
  some footstep or shifting weight, anything to confirm that she had
  heard correctly the first time.
- It's me.
:::
```

In the rendered output, the second-and-later visual rows of the long first turn sit ~1.5em right of the body margin,
while the leading em-dash of each turn stays flush at the body margin.

## Attributes

`style`, with the values [`dialog` takes](https://keystone.knight-owl.dev/shortcuts/reference/#dialog).

## Files

- `handler.lua` — routes each turn to a `\dialogline` macro (PDF) or an em-dash paragraph (EPUB), reports what it leaves
  out, and wraps the block in a `dialog` Div
- `macros.tex` — defines the four LaTeX macros: `\dialogline`, `\dialoglinehang`, `\beforedialogblock`,
  `\afterdialogblock`
- `style.css` — scopes `.dialog p`, `.dialog + p`, and `.dialog.hanging p` for EPUB / HTML
