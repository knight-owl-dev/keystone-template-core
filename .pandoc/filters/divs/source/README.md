# source

Renders an attribution line from its content: the handler prepends an em-dash and renders it right-aligned in upright
style, and nothing when there is none. The shortcuts fronting it fill that content from their `text` attribute, a line
of Markdown. A use's own div must be empty: the handler takes no content from an author, so content stops the build.

Two system shortcuts front it: `source`, which requires `text`, and `optional-source`, which doesn't. `pullquote` and
`epigraph` embed `optional-source`, where the shortcut's `source` interface attribute routes to `optional-source.text`,
so their attribution stays optional.

## Attributes

`text`, the attribution; see [`source`](https://keystone.knight-owl.dev/shortcuts/reference/#source) and
[`optional-source`](https://keystone.knight-owl.dev/shortcuts/reference/#optional-source).

## Files

| File          | Purpose                                          |
| ------------- | ------------------------------------------------ |
| `handler.lua` | Emits its content as the attribution line        |
| `macros.tex`  | `\keystonesource` macro (right-aligned, em-dash) |
| `style.css`   | Right-aligned, smaller font for EPUB/HTML        |
