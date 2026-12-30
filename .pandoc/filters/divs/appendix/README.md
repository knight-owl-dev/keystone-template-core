# appendix

Switches the chapters from it on — sections on article targets — to appendix numbering (PDF only); elsewhere the marker
vanishes, and a heading carrying it stays. The div is always empty. The label is localized from the document `lang`.
`numbering=` picks the enumerator. See the `handler.lua` header for the mechanism.

## Usage

```markdown
::: appendix
:::
```

```markdown
::: {.appendix numbering="upper-roman"}
:::
```

On the first appendix heading, it switches just before that heading:

```markdown
# Sources {.appendix}
```

`numbering`: `upper-alpha` (default) | `lower-alpha` | `upper-roman` | `lower-roman` | `arabic`. The `alpha` pair uses
the locale's `letters`, where it has them (Ukrainian, Russian).

## Files

| File          | Purpose                                     |
| ------------- | ------------------------------------------- |
| `handler.lua` | Emits `\appendix` (+ renumbering); PDF only |
| `macros.tex`  | Self-detecting counter-override macros      |
