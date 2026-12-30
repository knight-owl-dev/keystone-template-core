# part

Starts a part of the book at a `#` heading, grouping the chapters after it. The handler sets the part's own page;
`settle-parts.lua` numbers it outside a PDF and says where it ends. See the `handler.lua` header for the mechanism.

## Usage

```markdown
# The Sea {.part}

An epigraph or a short introduction.

# The Harbor
```

No attributes.

## Files

| File          | Purpose                                                       |
| ------------- | ------------------------------------------------------------- |
| `handler.lua` | Marks the heading as a part (PDF, EPUB); refuses a deeper one |
| `macros.tex`  | PDF: the part's page, and where a part ends                   |
| `style.css`   | EPUB: the part's page                                         |
