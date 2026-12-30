# smallcaps

Sets text in small caps, as a div or a span. `kast.setting_line` finds the runs: words, code and inline math, but not
notes, images or raw markup. The handler makes each run a `SmallCaps`, which Pandoc writes in every format, so there is
no style file and no macros.

## Files

| File          | Purpose                   |
| ------------- | ------------------------- |
| `handler.lua` | Styles each run of a line |
