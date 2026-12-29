# underline

Underlines text, as a div or a span. `kast.setting_line` finds the runs: words, code and inline math, but not notes,
images or raw markup. The handler makes each run an `Underline`, which Pandoc writes in every format, so there is no
style file and no macros.

In a PDF, `lib/ruled-text/` then draws its lines, word by word.

## Files

| File          | Purpose                   |
| ------------- | ------------------------- |
| `handler.lua` | Styles each run of a line |
