# font-credits

Prints the credit each of the book's fonts asks for, a paragraph each, and warns about a font whose credit the book
leaves out. A font asks for one through `main.credit` in its registry entry, shipped or the author's own.

`keystone.lua` records which credits the book owes and whether its text has this div, through `lib/fonts/credits.lua`,
which owns that record. A font counts wherever the book names it, metadata included; the div counts only in the text.
DOCX and ODT take no fonts from the registry, so nothing is owed there.

## Attributes

None, and content in the div stops the build. See
[`font-credits`](https://keystone.knight-owl.dev/shortcuts/reference/#font-credits).

## Files

| File          | Purpose                                           |
| ------------- | ------------------------------------------------- |
| `handler.lua` | Emits each credit, and warns about those left out |
