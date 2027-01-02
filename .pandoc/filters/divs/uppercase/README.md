# uppercase

Sets text in capitals, as a div or a span. Code, math, notes and bare addresses stay as typed: `kast.setting_text` picks
out the text, and the handler sets each run of it.

PDF changes the characters with LaTeX's `\MakeUppercase`, which follows the text's language. A running head can hold a
title LaTeX brings in, its commands with it, so `lib/running/capitals.lua` marks the text of titles while they are still
AST, and the head's capitals reach those marks alone. What an inner handler has already written as LaTeX stays as typed.
The other formats keep the text as typed and change its look.

A DOCX or ODT run takes one character style, so inside `font` the capitals replace the font.

## Files

| File             | Purpose                                                     |
| ---------------- | ----------------------------------------------------------- |
| `handler.lua`    | Sets each run of text in capitals, in each format's own way |
| `macros.tex`     | `\keystoneuppercase`, and `\keystonecased` for marked text  |
| `style.css`      | The capitals in EPUB/HTML                                   |
| `style-docx.xml` | The `Uppercase` character style                             |
| `style-odt.xml`  | The `Uppercase` character style                             |
