-- ast/surface.lua — The slice of Pandoc's Lua API KAST declares, as data
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- One source, two readers: types.lua beside it, generated from this file,
-- gives LuaLS the `kast.*` types, and Keystone's contract checks every
-- declaration here against the Pandoc the image pins. LuaLS trusts a
-- declaration blindly; the contract is what makes one true.
--
-- A kind is one of: string, integer, boolean, table, `table<string, string>`,
-- `kast.<Type>`, `kast.List<kind>`, a union of those joined by `|`, and any of
-- them suffixed `?` when nil is allowed.

return {
  -- In declaration order. A type with `parent` inherits its fields; `build`
  -- makes a non-empty instance from public constructors for the contract.
  types = {
    {
      name = "Inline",
      doc = "An inline element; `t` names its type.",
      build = function(pandoc)
        return pandoc.Str("x")
      end,
      fields = {
        { "t", "string" },
      },
      methods = {
        { name = "clone", params = {}, returns = { "kast.Inline" } },
      },
    },
    {
      name = "Block",
      doc = "A block element; `t` names its type.",
      build = function(pandoc)
        return pandoc.Para({ pandoc.Str("x") })
      end,
      fields = {
        { "t", "string" },
      },
      methods = {
        { name = "clone", params = {}, returns = { "kast.Block" } },
      },
    },
    {
      name = "Attr",
      doc = "An element's attribute set: identifier, classes and key-value attributes.",
      build = function(pandoc)
        return pandoc.Attr("id", { "c" }, { k = "v" })
      end,
      fields = {
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
      },
    },
    {
      name = "Caption",
      doc = "A figure's caption: its long form, and the short one a list of figures takes.",
      build = function(pandoc)
        return pandoc.Caption({ pandoc.Plain({ pandoc.Str("x") }) }, { pandoc.Str("s") })
      end,
      fields = {
        { "long", "kast.Blocks" },
        { "short", "kast.Inlines?" },
      },
    },
    {
      name = "Str",
      parent = "Inline",
      doc = "A run of text; whitespace between words is a Space of its own.",
      build = function(pandoc)
        return pandoc.Str("x")
      end,
      fields = {
        { "text", "string" },
      },
    },
    {
      name = "Space",
      parent = "Inline",
      doc = "The space between two words.",
      build = function(pandoc)
        return pandoc.Space()
      end,
      fields = {},
    },
    {
      name = "RawInline",
      parent = "Inline",
      doc = "Inline markup the named writer passes through verbatim.",
      build = function(pandoc)
        return pandoc.RawInline("latex", "\\relax")
      end,
      fields = {
        { "format", "string" },
        { "text", "string" },
      },
    },
    {
      name = "Emph",
      parent = "Inline",
      doc = "Emphasized inlines.",
      build = function(pandoc)
        return pandoc.Emph({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Strong",
      parent = "Inline",
      doc = "Strongly emphasized inlines.",
      build = function(pandoc)
        return pandoc.Strong({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "SmallCaps",
      parent = "Inline",
      doc = "Inlines in small caps.",
      build = function(pandoc)
        return pandoc.SmallCaps({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Underline",
      parent = "Inline",
      doc = "Underlined inlines.",
      build = function(pandoc)
        return pandoc.Underline({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Strikeout",
      parent = "Inline",
      doc = "Inlines struck through.",
      build = function(pandoc)
        return pandoc.Strikeout({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Superscript",
      parent = "Inline",
      doc = "Inlines set raised and smaller.",
      build = function(pandoc)
        return pandoc.Superscript({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Subscript",
      parent = "Inline",
      doc = "Inlines set lowered and smaller.",
      build = function(pandoc)
        return pandoc.Subscript({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Code",
      parent = "Inline",
      doc = "Code set in a line.",
      build = function(pandoc)
        return pandoc.Code("x")
      end,
      fields = {
        { "text", "string" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
      },
    },
    {
      name = "Math",
      parent = "Inline",
      doc = "Math: `InlineMath` in its line, or `DisplayMath` on lines of its own.",
      build = function(pandoc)
        return pandoc.Math("InlineMath", "x")
      end,
      fields = {
        { "mathtype", "string" },
        { "text", "string" },
      },
    },
    {
      name = "Note",
      parent = "Inline",
      doc = "A footnote: its blocks, set where the reference falls.",
      build = function(pandoc)
        return pandoc.Note({ pandoc.Para({ pandoc.Str("x") }) })
      end,
      fields = {
        { "content", "kast.Blocks" },
      },
    },
    {
      name = "Quoted",
      parent = "Inline",
      doc = "A quote typed with straight marks: `DoubleQuote` or `SingleQuote`, the marks not in its content.",
      build = function(pandoc)
        return pandoc.Quoted("DoubleQuote", { pandoc.Str("x") })
      end,
      fields = {
        { "quotetype", "string" },
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Citation",
      doc = "One source a Cite names: its key, how it reads, and the words around it.",
      build = function(pandoc)
        return pandoc.Citation("k", "NormalCitation")
      end,
      fields = {
        { "id", "string" },
        { "mode", "string" },
        { "prefix", "kast.Inlines" },
        { "suffix", "kast.Inlines" },
      },
    },
    {
      name = "Cite",
      parent = "Inline",
      doc = "A citation: the sources it names, and its text as written, which citeproc replaces.",
      build = function(pandoc)
        return pandoc.Cite({ pandoc.Str("x") }, { pandoc.Citation("k", "NormalCitation") })
      end,
      fields = {
        { "citations", "kast.List<kast.Citation>" },
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Span",
      parent = "Inline",
      doc = "A generic inline container: `[text]{…}`.",
      build = function(pandoc)
        return pandoc.Span({ pandoc.Str("x") }, pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Link",
      parent = "Inline",
      doc = "A link: its text, where it leads, and its title.",
      build = function(pandoc)
        return pandoc.Link({ pandoc.Str("x") }, "a.html", "t", pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "content", "kast.Inlines" },
        { "target", "string" },
        { "title", "string" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
      },
    },
    {
      name = "Image",
      parent = "Inline",
      doc = "An image: its source, its title, and the caption its alt text reads as.",
      build = function(pandoc)
        return pandoc.Image({ pandoc.Str("x") }, "a.png", "t", pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "src", "string" },
        { "title", "string" },
        { "caption", "kast.Inlines" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
      },
    },
    {
      name = "Para",
      parent = "Block",
      doc = "A paragraph.",
      build = function(pandoc)
        return pandoc.Para({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Plain",
      parent = "Block",
      doc = "Inlines with no paragraph spacing around them.",
      build = function(pandoc)
        return pandoc.Plain({ pandoc.Str("x") })
      end,
      fields = {
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "CodeBlock",
      parent = "Block",
      doc = "A fenced code block: its text verbatim, and the Attr its fence carries.",
      build = function(pandoc)
        return pandoc.CodeBlock("x", pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "text", "string" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
      },
    },
    {
      name = "RawBlock",
      parent = "Block",
      doc = "Block markup the named writer passes through verbatim.",
      build = function(pandoc)
        return pandoc.RawBlock("latex", "\\relax")
      end,
      fields = {
        { "format", "string" },
        { "text", "string" },
      },
    },
    {
      name = "Div",
      parent = "Block",
      doc = "A generic block container: a fenced `:::` div.",
      build = function(pandoc)
        return pandoc.Div({ pandoc.Para({ pandoc.Str("x") }) }, pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
        { "content", "kast.Blocks" },
      },
    },
    {
      name = "BlockQuote",
      parent = "Block",
      doc = "A block quotation.",
      build = function(pandoc)
        return pandoc.BlockQuote({ pandoc.Para({ pandoc.Str("x") }) })
      end,
      fields = {
        { "content", "kast.Blocks" },
      },
    },
    {
      name = "Figure",
      parent = "Block",
      doc = "A figure: its blocks, with a caption of its own.",
      build = function(pandoc)
        return pandoc.Figure(
          { pandoc.Plain({ pandoc.Str("x") }) },
          pandoc.Caption({ pandoc.Plain({ pandoc.Str("c") }) }),
          pandoc.Attr("id", { "c" }, { k = "v" })
        )
      end,
      fields = {
        { "caption", "kast.Caption" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
        { "content", "kast.Blocks" },
      },
    },
    {
      name = "BulletList",
      parent = "Block",
      doc = "An unordered list; each item is a list of blocks.",
      build = function(pandoc)
        return pandoc.BulletList({ { pandoc.Plain({ pandoc.Str("x") }) } })
      end,
      fields = {
        { "content", "kast.List<kast.Blocks>" },
      },
    },
    {
      name = "OrderedList",
      parent = "Block",
      doc = "A numbered list; each item is a list of blocks.",
      build = function(pandoc)
        return pandoc.OrderedList({ { pandoc.Plain({ pandoc.Str("x") }) } })
      end,
      fields = {
        { "content", "kast.List<kast.Blocks>" },
        { "start", "integer" },
        { "style", "string" },
        { "delimiter", "string" },
      },
    },
    {
      name = "LineBlock",
      parent = "Block",
      doc = "Lines kept as written, as verse; each line is a list of inlines.",
      build = function(pandoc)
        return pandoc.LineBlock({ { pandoc.Str("x") } })
      end,
      fields = {
        { "content", "kast.List<kast.Inlines>" },
      },
    },
    {
      name = "DefinitionList",
      parent = "Block",
      doc = "Terms and their definitions; each item pairs a term's inlines with a list of block lists.",
      build = function(pandoc)
        return pandoc.DefinitionList({ { { pandoc.Str("t") }, { { pandoc.Plain({ pandoc.Str("d") }) } } } })
      end,
      fields = {
        { "content", "kast.List<table>" },
      },
    },
    {
      name = "Cell",
      doc = "A table cell: the blocks it holds.",
      build = function(pandoc)
        return pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) })
      end,
      fields = {
        { "contents", "kast.Blocks" },
      },
    },
    {
      name = "Row",
      doc = "A table row: its cells.",
      build = function(pandoc)
        return pandoc.Row({ pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) }) })
      end,
      fields = {
        { "cells", "kast.List<kast.Cell>" },
      },
    },
    {
      name = "TableBody",
      doc = "A body of table rows: `head` rows lead it, then `body` rows.",
      build = function(pandoc)
        local row = pandoc.Row({ pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) }) })
        local body = { attr = pandoc.Attr(), body = { row }, head = { row }, row_head_columns = 0 }
        local foot = pandoc.TableFoot({})
        return pandoc.Table({ long = {} }, { { "AlignDefault", 0 } }, pandoc.TableHead({}), { body }, foot).bodies[1]
      end,
      fields = {
        { "head", "kast.List<kast.Row>" },
        { "body", "kast.List<kast.Row>" },
      },
    },
    {
      name = "TableHead",
      doc = "A table's head rows, repeated on each page a long PDF table spans.",
      build = function(pandoc)
        return pandoc.TableHead({ pandoc.Row({ pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) }) }) })
      end,
      fields = {
        { "rows", "kast.List<kast.Row>" },
      },
    },
    {
      name = "TableFoot",
      doc = "A table's closing rows.",
      build = function(pandoc)
        return pandoc.TableFoot({ pandoc.Row({ pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) }) }) })
      end,
      fields = {
        { "rows", "kast.List<kast.Row>" },
      },
    },
    {
      name = "Table",
      parent = "Block",
      doc = "A table: its caption, head, bodies and foot.",
      build = function(pandoc)
        local row = pandoc.Row({ pandoc.Cell({ pandoc.Plain({ pandoc.Str("x") }) }) })
        local body = { attr = pandoc.Attr(), body = { row }, head = {}, row_head_columns = 0 }
        local head = pandoc.TableHead({ row })
        return pandoc.Table({ long = {} }, { { "AlignDefault", 0 } }, head, { body }, pandoc.TableFoot({ row }))
      end,
      fields = {
        { "caption", "kast.Caption" },
        { "head", "kast.TableHead" },
        { "bodies", "kast.List<kast.TableBody>" },
        { "foot", "kast.TableFoot" },
      },
    },
    {
      name = "Header",
      parent = "Block",
      doc = "A heading; `level` is its depth, from 1.",
      build = function(pandoc)
        return pandoc.Header(2, { pandoc.Str("x") }, pandoc.Attr("id", { "c" }, { k = "v" }))
      end,
      fields = {
        { "level", "integer" },
        { "attr", "kast.Attr" },
        { "identifier", "string" },
        { "classes", "kast.List<string>" },
        { "attributes", "table<string, string>" },
        { "content", "kast.Inlines" },
      },
    },
    {
      name = "Pandoc",
      doc = "A whole document: its blocks and its metadata.",
      build = function(pandoc)
        return pandoc.Pandoc({ pandoc.Para({ pandoc.Str("x") }) }, { title = "t" })
      end,
      fields = {
        { "blocks", "kast.Blocks" },
        { "meta", "kast.Meta" },
      },
      methods = {
        { name = "walk", params = { { "filter", "kast.Filter" } }, returns = { "kast.Pandoc" } },
      },
    },
  },

  -- Names for a union of types above. Each member is held by its own cases.
  aliases = {
    {
      name = "Attributed",
      doc = "An element a handler hooks: each carries an Attr.",
      kind = "kast.Div|kast.Span|kast.Header|kast.Figure",
    },
  },

  -- Lists. Each is an array of its item kind, with the methods named here.
  lists = {
    {
      name = "List",
      doc = "A Pandoc List: an array with helper methods.",
      build = function(pandoc)
        return pandoc.List({ "x" })
      end,
      methods = {
        { name = "includes", params = { { "value", "T" } }, returns = { "boolean" } },
        { name = "insert", params = { { "value", "T" } } },
        { name = "extend", params = { { "list", "T[]" } }, returns = { "kast.List<T>" } },
      },
    },
    {
      name = "Inlines",
      item = "kast.Inline",
      doc = "A list of inline elements.",
      build = function(pandoc)
        return pandoc.Inlines({ pandoc.Str("x") })
      end,
      methods = {
        { name = "walk", params = { { "filter", "kast.Filter" } }, returns = { "kast.Inlines" } },
      },
    },
    {
      name = "Blocks",
      item = "kast.Block",
      doc = "A list of block elements.",
      build = function(pandoc)
        return pandoc.Blocks({ pandoc.Para({ pandoc.Str("x") }) })
      end,
      methods = {
        { name = "walk", params = { { "filter", "kast.Filter" } }, returns = { "kast.Blocks" } },
      },
    },
  },

  -- Values a document's metadata holds, keyed by name.
  meta = {
    doc = "A document's metadata: each value a string, a boolean, inlines, blocks, a list or a map.",
    value = "string|boolean|kast.Inlines|kast.Blocks|kast.List<any>|table",
    -- One value of each kind a filter sets, read back off a document.
    build = function(pandoc)
      return pandoc.Pandoc({}, {
        text = pandoc.MetaString("t"),
        flag = true,
        inline = pandoc.MetaInlines({ pandoc.Str("x") }),
        list = pandoc.MetaList({ "a" }),
        map = { k = "v" },
      }).meta
    end,
    samples = {
      { "text", "string" },
      { "flag", "boolean" },
      { "inline", "kast.Inlines" },
      { "list", "kast.List<any>" },
      { "map", "table" },
    },
  },

  -- The `pandoc` functions KAST calls. A `probe` returns a value of the first
  -- declared return's kind; one without a probe is checked for being there.
  functions = {
    {
      name = "Str",
      params = { { "text", "string" } },
      returns = { "kast.Str" },
      probe = function(pandoc)
        return pandoc.Str("x")
      end,
    },
    {
      name = "Space",
      params = {},
      returns = { "kast.Space" },
      probe = function(pandoc)
        return pandoc.Space()
      end,
    },
    {
      name = "RawInline",
      params = { { "format", "string" }, { "text", "string" } },
      returns = { "kast.RawInline" },
      probe = function(pandoc)
        return pandoc.RawInline("latex", "x")
      end,
    },
    {
      name = "Strong",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Strong" },
      probe = function(pandoc)
        return pandoc.Strong({ pandoc.Str("x") })
      end,
    },
    {
      name = "Link",
      params = {
        { "content", "kast.Inline[]|string" },
        { "target", "string" },
        { "title", "string?" },
        { "attr", "kast.Attr?" },
      },
      returns = { "kast.Link" },
      probe = function(pandoc)
        return pandoc.Link({ pandoc.Str("x") }, "a.html", nil, nil)
      end,
    },
    {
      name = "SmallCaps",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.SmallCaps" },
      probe = function(pandoc)
        return pandoc.SmallCaps({ pandoc.Str("x") })
      end,
    },
    {
      name = "Underline",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Underline" },
      probe = function(pandoc)
        return pandoc.Underline({ pandoc.Str("x") })
      end,
    },
    {
      name = "Strikeout",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Strikeout" },
      probe = function(pandoc)
        return pandoc.Strikeout({ pandoc.Str("x") })
      end,
    },
    {
      name = "Superscript",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Superscript" },
      probe = function(pandoc)
        return pandoc.Superscript({ pandoc.Str("x") })
      end,
    },
    {
      name = "Subscript",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Subscript" },
      probe = function(pandoc)
        return pandoc.Subscript({ pandoc.Str("x") })
      end,
    },
    {
      name = "Span",
      params = { { "content", "kast.Inline[]|string" }, { "attr", "kast.Attr?" } },
      returns = { "kast.Span" },
      probe = function(pandoc)
        return pandoc.Span({ pandoc.Str("x") })
      end,
    },
    {
      name = "Para",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Para" },
      probe = function(pandoc)
        return pandoc.Para({ pandoc.Str("x") })
      end,
    },
    {
      name = "Plain",
      params = { { "content", "kast.Inline[]|string" } },
      returns = { "kast.Plain" },
      probe = function(pandoc)
        return pandoc.Plain({ pandoc.Str("x") })
      end,
    },
    {
      name = "RawBlock",
      params = { { "format", "string" }, { "text", "string" } },
      returns = { "kast.RawBlock" },
      probe = function(pandoc)
        return pandoc.RawBlock("latex", "x")
      end,
    },
    {
      name = "Header",
      params = { { "level", "integer" }, { "content", "kast.Inline[]|string" }, { "attr", "kast.Attr?" } },
      returns = { "kast.Header" },
      probe = function(pandoc)
        return pandoc.Header(1, { pandoc.Str("x") })
      end,
    },
    {
      name = "Div",
      params = { { "content", "kast.Block[]" }, { "attr", "kast.Attr?" } },
      returns = { "kast.Div" },
      probe = function(pandoc)
        return pandoc.Div({ pandoc.Para({ pandoc.Str("x") }) })
      end,
    },
    {
      name = "Attr",
      params = {
        { "identifier", "string?" },
        { "classes", "string[]?" },
        { "attributes", "table<string, string>?" },
      },
      returns = { "kast.Attr" },
      probe = function(pandoc)
        return pandoc.Attr()
      end,
    },
    {
      name = "List",
      params = { { "items", "any[]?" } },
      returns = { "kast.List<any>" },
      probe = function(pandoc)
        return pandoc.List({ "x" })
      end,
    },
    {
      name = "Inlines",
      params = { { "items", "kast.Inline[]|string" } },
      returns = { "kast.Inlines" },
      probe = function(pandoc)
        return pandoc.Inlines({ pandoc.Str("x") })
      end,
    },
    {
      name = "Blocks",
      params = { { "items", "kast.Block[]" } },
      returns = { "kast.Blocks" },
      probe = function(pandoc)
        return pandoc.Blocks({ pandoc.Para({ pandoc.Str("x") }) })
      end,
    },
    {
      name = "Pandoc",
      params = { { "blocks", "kast.Block[]" }, { "meta", "table?" } },
      returns = { "kast.Pandoc" },
      probe = function(pandoc)
        return pandoc.Pandoc({ pandoc.Para({ pandoc.Str("x") }) })
      end,
    },
    {
      name = "MetaList",
      params = { { "items", "any[]?" } },
      returns = { "kast.List<any>" },
      probe = function(pandoc)
        return pandoc.MetaList({ "x" })
      end,
    },
    {
      name = "MetaString",
      params = { { "text", "string" } },
      returns = { "string" },
      probe = function(pandoc)
        return pandoc.MetaString("x")
      end,
    },
    {
      name = "MetaInlines",
      params = { { "inlines", "kast.Inline[]|string" } },
      returns = { "kast.Inlines" },
      probe = function(pandoc)
        return pandoc.MetaInlines({ pandoc.Str("x") })
      end,
    },
    {
      name = "read",
      params = { { "markup", "string" }, { "format", "string|table|nil" } },
      returns = { "kast.Pandoc" },
      probe = function(pandoc)
        return pandoc.read("x", "markdown")
      end,
    },
    {
      name = "write",
      params = { { "doc", "kast.Pandoc" }, { "format", "string" }, { "options", "table?" } },
      returns = { "string" },
      probe = function(pandoc)
        return pandoc.write(pandoc.Pandoc({ pandoc.Para({ pandoc.Str("x") }) }), "latex")
      end,
    },
    {
      name = "utils.stringify",
      params = { { "value", "any" } },
      returns = { "string" },
      probe = function(pandoc)
        return pandoc.utils.stringify(pandoc.Str("x"))
      end,
    },
    {
      name = "utils.type",
      params = { { "value", "any" } },
      returns = { "string?" },
      probe = function(pandoc)
        return pandoc.utils.type("x")
      end,
    },
    {
      name = "utils.sha1",
      params = { { "contents", "string" } },
      returns = { "string" },
      probe = function(pandoc)
        return pandoc.utils.sha1("x")
      end,
    },
    {
      name = "utils.blocks_to_inlines",
      params = { { "blocks", "kast.Block[]" }, { "sep", "kast.Inlines?" } },
      returns = { "kast.Inlines" },
      probe = function(pandoc)
        return pandoc.utils.blocks_to_inlines({ pandoc.Para({ pandoc.Str("x") }) }, { pandoc.Space() })
      end,
    },
    {
      name = "mediabag.insert",
      params = { { "name", "string" }, { "media_type", "string" }, { "contents", "string" } },
    },
    {
      name = "mediabag.fetch",
      params = { { "source", "string" } },
      returns = { "string?", "string?" },
    },
    {
      name = "mediabag.list",
      params = {},
      returns = { "table" },
    },
    {
      name = "mediabag.write",
      params = { { "dir", "string" }, { "name", "string?" } },
    },
    {
      name = "mediabag.lookup",
      params = { { "name", "string" } },
      returns = { "string?", "string?" },
    },
    {
      name = "utils.citeproc",
      params = { { "doc", "kast.Pandoc" } },
      returns = { "kast.Pandoc" },
      probe = function(pandoc)
        return pandoc.utils.citeproc(pandoc.Pandoc({}))
      end,
    },
    {
      name = "log.silence",
      params = { { "fn", "fun(): any" } },
      returns = { "table", "any" },
    },
  },
}
