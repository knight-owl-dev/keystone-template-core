# rule

Conditional horizontal rule for decorating composed shortcuts. Renders a thin line when `style=ruled` and nothing
otherwise, so a composed shortcut's rules stay optional. The div must be empty: the handler takes no content, so content
stops the build.

Composed into system shortcuts like `pullquote` through their templates, where the shortcut's `style` interface
attribute routes to `rule.style`. A template's `rule` elements stay empty: `content` names the element that takes author
content (`pullquote`'s `font`), so the rules never receive it.

## Attributes

`style`, with the values [`rule` takes](https://keystone.knight-owl.dev/shortcuts/reference/#rule).

## Files

| File          | Purpose                                     |
| ------------- | ------------------------------------------- |
| `handler.lua` | Conditional rule based on `style` attribute |
| `macros.tex`  | `\keystonerule` macro with vertical spacing |
| `style.css`   | Thin border-top for EPUB/HTML               |
