-- ast/inspect.lua — Parsing, traversal and element inspection over the AST.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- Neutral to the output format: what turns on a format's own syntax goes in that
-- format's module, as LaTeX's does in latex.lua.

local json = ks_require("json")
local ns = ks_require("handlers.namespace")
local text = ks_require("text")

local M = {}

---@class ElementFrame  what an author writes around an element's content
---@field t string                Pandoc's element type (Div, Span, Header, …)
---@field level integer|nil       a heading's level
---@field identifier string       "" when the element has none
---@field classes string[]
---@field attributes string[][]   { key, value } pairs

--- Parse a markup string into a Pandoc document. Callers typically take the
--- `.blocks` of the result to splice into a larger tree.
---@param markup string       source markup
---@param format string|nil   reader name (defaults to "markdown")
---@return kast.Pandoc
function M.read(markup, format)
  return pandoc.read(markup, format or "markdown")
end

--- Parse markup spliced into a chapter rather than read as one. A heading takes
--- no identifier it didn't write, since every splice would derive the same one.
--- `[Legend]` stays text, as naming a heading with none would link nowhere;
--- a link to a heading names its target. A `%` line or a `---` block is
--- content, unless `metadata` reads them as a title and metadata for a caller
--- to refuse. `raw = false` reads HTML tags and LaTeX commands as text, and
--- `citations = false` reads an `@name` as text.
---@param markup string
---@param opts {metadata: boolean?, figures: boolean?, raw: boolean?, citations: boolean?}|nil  `figures = false` keeps a lone image inline
---@return kast.Pandoc
function M.read_fragment(markup, opts)
  opts = opts or {}
  local metadata, raw = opts.metadata == true, opts.raw ~= false
  return pandoc.read(markup, {
    format = "markdown",
    extensions = {
      auto_identifiers = false,
      implicit_header_references = false,
      pandoc_title_block = metadata,
      yaml_metadata_block = metadata,
      implicit_figures = opts.figures ~= false,
      native_divs = raw,
      native_spans = raw,
      raw_html = raw,
      raw_tex = raw,
      citations = opts.citations ~= false,
    },
  })
end

-- Written ahead of a value, it keeps a marker there from opening a list, a
-- heading or a quote, which one does only at the start of a line.
local LINE_LEAD = "[]{}"

--- An attribute's value read as a line of Markdown. A line break in it is a
--- space, as Pandoc reads one in an attribute, and what opens a block at the
--- start of a line is text: `1. Getting started`. So are HTML tags and LaTeX
--- commands: `<section>`, `C:\Users`. `citations = false` reads an `@name` as
--- text too.
---@param value string
---@param opts {citations: boolean?}|nil
---@return kast.Inlines  empty for a blank value
function M.read_inlines(value, opts)
  local line = text.trim((value:gsub("%s*\n%s*", " ")))
  local citations = opts == nil or opts.citations
  local read = M.read_fragment(LINE_LEAD .. line, { figures = false, raw = false, citations = citations })
  local inlines = M.blocks_to_inlines(read.blocks)
  -- The lead's own span.
  table.remove(inlines, 1)
  return inlines
end

--- Content as Pandoc's JSON, for a hand-off between processes: what one parsed,
--- another decodes rather than parses again.
---@param content kast.Inlines|kast.Blocks
---@return string
function M.to_json(content)
  return json.encode(content)
end

--- Content from Pandoc's JSON, as to_json wrote it. The kind is named: an empty
--- list decodes to no Pandoc type to read it from.
---@param encoded string
---@param kind "blocks"|"inlines"
---@return kast.Inlines|kast.Blocks
function M.from_json(encoded, kind)
  if kind ~= "blocks" and kind ~= "inlines" then
    error("kast.from_json: kind is blocks or inlines, not " .. tostring(kind), 2)
  end
  local decoded = json.decode(encoded)
  if type(decoded) ~= "table" then
    error("kast.from_json: the text holds a " .. type(decoded) .. ", not a list of " .. kind, 2)
  end
  if kind == "inlines" then
    return pandoc.Inlines(decoded)
  end
  return pandoc.Blocks(decoded)
end

--- A Pandoc filter: for each element type, the function a walk hands each
--- element of it. One returning nil leaves the element; one returning an
--- element, or a list, puts that in its place. `traverse` picks the order; in a
--- topdown walk, `false` returned second skips the element's children, `nil,
--- false` keeping the element.
--- KAST's own shape, so it names only the types the engine filters on.
---@class kast.Filter
---@field traverse? "typewise"|"topdown"
---@field Div? fun(el: kast.Div): any
---@field Span? fun(el: kast.Span): any
---@field Para? fun(el: kast.Para): any
---@field Plain? fun(el: kast.Plain): any
---@field Header? fun(el: kast.Header): any
---@field LineBlock? fun(el: kast.LineBlock): any
---@field DefinitionList? fun(el: kast.DefinitionList): any
---@field Table? fun(el: kast.Table): any
---@field Figure? fun(el: kast.Figure): any
---@field Image? fun(el: kast.Image): any
---@field Note? fun(el: kast.Note): any
---@field Str? fun(el: kast.Str): any
---@field Space? fun(el: kast.Inline): any
---@field SoftBreak? fun(el: kast.Inline): any
---@field LineBreak? fun(el: kast.Inline): any
---@field Code? fun(el: kast.Code): any
---@field Math? fun(el: kast.Math): any
---@field Underline? fun(el: kast.Underline): any
---@field Strikeout? fun(el: kast.Strikeout): any
---@field Superscript? fun(el: kast.Inline): any
---@field Subscript? fun(el: kast.Subscript): any
---@field Cite? fun(el: kast.Cite): any
---@field Inlines? fun(inlines: kast.Inlines): any

--- Walk a list of blocks with a Pandoc filter table and return the transformed
--- blocks. A typewise filter, the default, runs handlers by type, inline before
--- block, and children before their container; a handler's result is not
--- walked, and the source stays as it was. Wraps the
--- `pandoc.Pandoc(blocks):walk(filter).blocks` idiom; a whole-document walk, or
--- one returning the doc, is not exposed.
---@param blocks kast.Block[]
---@param filter kast.Filter
---@return kast.Blocks
function M.walk(blocks, filter)
  return pandoc.Pandoc(blocks):walk(filter).blocks
end

--- Walk a list of inlines with a Pandoc filter table and return the
--- transformed inlines, under the same rules as `walk`.
---@param inlines kast.Inline[]
---@param filter kast.Filter
---@return kast.Inlines
function M.walk_inlines(inlines, filter)
  return pandoc.Inlines(inlines):walk(filter)
end

--- Inline or block content walked with `filter`, as its type says; nil for
--- anything else, which holds no content to walk.
---@param content any
---@param filter kast.Filter
---@return kast.Inlines|kast.Blocks|nil
function M.walk_content(content, filter)
  local kind = pandoc.utils.type(content)
  if kind == "Inlines" then
    ---@cast content kast.Inlines
    return M.walk_inlines(content, filter)
  end
  if kind == "Blocks" then
    ---@cast content kast.Blocks
    return M.walk(content, filter)
  end
  return nil
end

--- Whether a heading stands among `blocks`, or in a div among them. One in a
--- quote, a list or a note doesn't count.
---@param blocks kast.Block[]
---@param deepest integer|nil  the deepest level that counts; nil for any
---@return boolean
function M.holds_heading(blocks, deepest)
  for _, block in ipairs(blocks) do
    if block.t == "Header" then
      ---@cast block kast.Header
      if not deepest or block.level <= deepest then
        return true
      end
    elseif block.t == "Div" then
      ---@cast block kast.Div
      if M.holds_heading(block.content, deepest) then
        return true
      end
    end
  end
  return false
end

--- Visit a block list's divs, spans and headings in pre-order — document
--- order, a container before its children — and return the walked copy.
--- `fn(el)` returning an element replaces it, and the walk then visits that
--- element's children; returning nil keeps it. The one pre-order traversal, so
--- an index counted over one visit names the same element in another, as long
--- as no earlier `fn` changed which of those elements the tree holds.
---@param blocks kast.Block[]
---@param fn fun(el: kast.Attributed): any, boolean?  for each Div, Span and Header; a second result of false keeps the walk out of the first
---@return kast.Blocks
function M.preorder(blocks, fn)
  return pandoc.Pandoc(blocks):walk({ traverse = "topdown", Div = fn, Span = fn, Header = fn }).blocks
end

-- The elements an author gives an identifier, classes and attributes.
local ATTRIBUTED = {
  "Code",
  "CodeBlock",
  "Div",
  "Figure",
  "Header",
  "Image",
  "Link",
  "Span",
  "Table",
}

--- Call `fn` on each element in `blocks` that takes attributes, at any depth.
---@param blocks kast.Block[]
---@param fn fun(el: table)
function M.each_attributed(blocks, fn)
  local filter = {}
  for _, kind in ipairs(ATTRIBUTED) do
    --- The element alone: what `fn` returns would replace it.
    ---@param el table
    filter[kind] = function(el)
      fn(el)
    end
  end
  M.walk(blocks, filter)
end

--- A filter that calls `change` on each element that takes attributes, outermost
--- first, and keeps the change. It walks blocks and inlines alike.
---@param change fun(el: table): boolean?  false to skip what the element holds
---@return kast.Filter
function M.changing_attributed(change)
  ---@type table<string, string|function>
  local filter = { traverse = "topdown" }
  for _, kind in ipairs(ATTRIBUTED) do
    ---@param el kast.Block|kast.Inline
    ---@return kast.Block|kast.Inline el
    ---@return boolean descend
    filter[kind] = function(el)
      local descend = change(el) ~= false
      return el, descend
    end
  end
  return filter
end

--- Whether an element in `blocks`, at any depth, has identifier `id`.
---@param blocks kast.Block[]
---@param id string
---@return boolean
function M.has_identifier(blocks, id)
  local found = false
  M.each_attributed(blocks, function(el)
    found = found or el.identifier == id
  end)
  return found
end

--- Flatten a list of blocks into a single inline list, dropping block-level
--- structure. Useful when a handler needs the inline content of arbitrary
--- block content (e.g. a scene-break ornament built from div body text).
--- `sep` goes between top-level blocks; Pandoc's default is a line break.
---@param blocks kast.Block[]
---@param sep? kast.Inlines
---@return kast.Inlines
function M.blocks_to_inlines(blocks, sep)
  return pandoc.utils.blocks_to_inlines(blocks, sep)
end

--- An element's frame: its type, a heading's level, and its Attr — what an
--- author writes around the content. Attributes are pairs, in the order Pandoc
--- read them.
---@param el kast.Attributed|kast.CodeBlock
---@return ElementFrame
function M.frame(el)
  local classes = {}
  for _, class in ipairs(el.classes or {}) do
    classes[#classes + 1] = class
  end
  local attributes = {}
  for key, value in pairs(el.attributes or {}) do
    attributes[#attributes + 1] = { key, value }
  end
  return {
    t = el.t,
    level = el.level,
    identifier = el.identifier or "",
    classes = classes,
    attributes = attributes,
  }
end

-- Blocks that hold blocks: a lead reads past them to the first that holds text.
local CONTAINERS = { Div = true, BlockQuote = true, Figure = true }

-- Blocks that hold items, each a list of blocks: a lead reads the first item
-- holding one.
local LISTS = { BulletList = true, OrderedList = true }

--- The block a lead reads in place of `node`, or nil when `node` holds text.
---@param node kast.Block|kast.Inline
---@return kast.Block|nil
local function opening(node)
  if CONTAINERS[node.t] then
    ---@cast node kast.Div|kast.BlockQuote|kast.Figure
    return node.content[1]
  end
  if LISTS[node.t] then
    ---@cast node kast.BulletList|kast.OrderedList
    for _, item in ipairs(node.content) do
      if item[1] then
        return item[1]
      end
    end
  end
  return nil
end

--- The text an element opens with, on one line. A container is read from its
--- first block alone, so a div wrapping a chapter costs what its first paragraph
--- does, and a list from its first item holding a block, rather than its items
--- run together.
---@param el kast.Block|kast.Inline
---@return string
function M.lead(el)
  local node, inner = el, opening(el)
  while inner do
    node, inner = inner, opening(inner)
  end
  return text.one_line(pandoc.utils.stringify(node))
end

--- A figure as the blocks it holds: its image, then its caption.
---@param figure kast.Figure
---@return kast.Blocks
function M.figure_blocks(figure)
  local out = pandoc.Blocks(figure.content)
  out:extend(figure.caption.long)
  return out
end

--- The inlines with their notes left out, for text a note can't follow.
---@param inlines kast.Inline[]|nil  nil gives none
---@return kast.Inlines
function M.without_notes(inlines)
  return pandoc.Inlines(inlines or {}):walk({
    Note = function()
      return {}
    end,
  })
end

--- A filter dropping the notes in an image's alt text, where the writer drops
--- them: a figure's caption is held there too, so its notes would be met twice.
---@type kast.Filter
M.UNNOTED_ALT = {
  Image = function(image)
    image.caption = M.without_notes(image.caption)
    return image
  end,
}

--- A filter reading each link into the document as its text, for content set
--- where the writer resolves none: it finds a target's chapter in the body alone,
--- a bibliography entry's included.
---@type kast.Filter
M.UNLINKED = {
  Link = function(el)
    return el.target:sub(1, 1) == "#" and el.content or nil
  end,
}

-- The classes Pandoc gives an address written bare, as <https://…>.
local ADDRESS = { "uri", "email" }

--- The class of an address made an ordinary link (construct.ordinary_link).
M.ORDINARY_ADDRESS = ns.tag("address")

--- The first of `classes` on a link, or on the span one became (without_links);
--- nil on any other inline.
---@param el kast.Inline
---@param classes string[]
---@return string|nil
local function link_class(el, classes)
  if el.t ~= "Link" and el.t ~= "Span" then
    return nil
  end
  ---@cast el kast.Span
  for _, class in ipairs(classes) do
    if el.classes:includes(class) then
      return class
    end
  end
end

--- The class an address linked to itself would have if written bare, as in
--- [https://…](https://…); nil for any other inline. Pandoc's LaTeX writer takes
--- it for an address too, though the reader gives it no class.
---@param el kast.Inline
---@return string|nil
local function self_linked_class(el)
  if el.t ~= "Link" then
    return nil
  end
  ---@cast el kast.Link
  local word = el.content[1]
  if #el.content ~= 1 or word.t ~= "Str" then
    return nil
  end
  ---@cast word kast.Str
  if el.target == word.text then
    return "uri"
  end
  return el.target == "mailto:" .. word.text and "email" or nil
end

--- The class of an address, on it or not; nil for any other inline, one made an
--- ordinary link included.
---@param el kast.Inline
---@return string|nil
function M.address_class(el)
  if link_class(el, { M.ORDINARY_ADDRESS }) then
    return nil
  end
  return link_class(el, ADDRESS) or self_linked_class(el)
end

--- The same, for an address made an ordinary link too.
---@param el kast.Inline
---@return string|nil
function M.written_address(el)
  return link_class(el, { M.ORDINARY_ADDRESS }) or M.address_class(el)
end

--- The inlines with each link read as its text, for a copy of text whose links
--- are live where it prints. An address keeps its class, on a span.
---@param inlines kast.Inline[]|nil  nil gives none
---@return kast.Inlines
function M.without_links(inlines)
  return pandoc.Inlines(inlines or {}):walk({
    Link = function(el)
      local class = M.written_address(el)
      return class and pandoc.Span(el.content, pandoc.Attr("", { class })) or el.content
    end,
  })
end

--- The inlines with each citation left out (dropping_citations), for a copy
--- of text that cites where the text prints.
---@param inlines kast.Inline[]|nil  nil gives none
---@return kast.Inlines
function M.without_citations(inlines)
  return pandoc.Inlines(inlines or {}):walk(M.dropping_citations())
end

--- What a copy of text prints away from it. A note would print on every page the
--- copy reaches, and a citation prints where its text does, so both are left out;
--- after citeproc a narrative citation's names can't be told from the rest of
--- it, so it goes whole.
---@param inlines kast.Inline[]|nil  nil gives none
---@return kast.Inlines
function M.copied(inlines)
  return M.without_notes(M.without_citations(inlines))
end

--- The inlines with each citation that is only its note, as a notes style
--- makes one, read as the note: a copy of text without its notes would keep the
--- citation, empty. Nil when none is.
---@param inlines kast.Inline[]
---@return kast.Inlines|nil
function M.bare_citation_notes(inlines)
  local found = false
  local out = M.walk_inlines(inlines, {
    Cite = function(cite)
      if #cite.content == 1 and cite.content[1].t == "Note" then
        found = true
        return cite.content
      end
    end,
  })
  return found and out or nil
end

-- Inlines whose writers print nothing before or after their content, so what
-- stands at their edge is their content's. Quoted prints its quote marks
-- there; raw markup prints what no reader of the AST can tell.
local TRANSPARENT = {
  Emph = true,
  Strong = true,
  Underline = true,
  Strikeout = true,
  SmallCaps = true,
  Superscript = true,
  Subscript = true,
  Span = true,
  Link = true,
  Cite = true,
}

-- The marks Pandoc writes around a quote, whatever the language.
local QUOTE_MARKS = {
  DoubleQuote = { "“", "”" },
  SingleQuote = { "‘", "’" },
}

--- The marks Pandoc writes around `quote`.
---@param quote kast.Quoted
---@return string open
---@return string close
function M.quote_marks(quote)
  local marks = QUOTE_MARKS[quote.quotetype]
  return marks[1], marks[2]
end

-- Each such container read as its content, and an image left out.
---@type kast.Filter
local UNSTYLED = {
  Image = function()
    return {}
  end,
}
for name in pairs(TRANSPARENT) do
  --- The content alone.
  ---@param el kast.Span
  ---@return kast.Inlines
  UNSTYLED[name] = function(el)
    return el.content
  end
end

--- The words and quotes of text, for a copy no handler should style: styling, links
--- and spans read as what they hold, and images left out.
---@param inlines kast.Inline[]|nil  nil gives none
---@return kast.Inlines
function M.without_styling(inlines)
  return pandoc.Inlines(inlines or {}):walk(UNSTYLED)
end

--- The inlines an inline holds, for a container of inlines; nil for a leaf,
--- an image (its caption is alt text) and a note (its content is blocks).
---@param el kast.Inline
---@return kast.Inlines|nil
function M.inline_content(el)
  if TRANSPARENT[el.t] or el.t == "Quoted" then
    ---@cast el kast.Span
    return el.content
  end
  return nil
end

--- Whether `matches` is true of an inline, or of one inside it. An image's
--- caption and a note's blocks aren't looked in (see `inline_content`).
---@param el kast.Inline
---@param matches fun(el: kast.Inline): boolean
---@return boolean
function M.holds(el, matches)
  if matches(el) then
    return true
  end
  for _, child in ipairs(M.inline_content(el) or {}) do
    if M.holds(child, matches) then
      return true
    end
  end
  return false
end

--- Whether an inline prints nothing at all: a transparent container holding
--- only such inlines, as an anchor span `[]{#id}` does.
---@param el kast.Inline
---@return boolean
function M.silent(el)
  if not TRANSPARENT[el.t] then
    return false
  end
  ---@cast el kast.Span
  for _, child in ipairs(el.content) do
    if not M.silent(child) then
      return false
    end
  end
  return true
end

--- The inline an inline prints at one edge: itself, unless a transparent
--- container, whose edge is that of the first child from that side printing
--- anything. Nil when it prints nothing.
---@param el kast.Inline
---@param last boolean  the closing edge; the opening one otherwise
---@return kast.Inline|nil
function M.edge(el, last)
  if not TRANSPARENT[el.t] then
    return el
  end
  ---@cast el kast.Span
  local content = el.content
  local from, to, step = 1, #content, 1
  if last then
    from, to, step = #content, 1, -1
  end
  for i = from, to, step do
    if not M.silent(content[i]) then
      return M.edge(content[i], last)
    end
  end
  return nil
end

--- Whether an inline separates words.
---@param el kast.Inline|nil
---@return boolean
function M.is_gap(el)
  return el ~= nil and (el.t == "Space" or el.t == "SoftBreak")
end

--- Whether raw markup is one HTML comment. Pandoc reads each as raw markup of
--- its own; an author's `{=html}` block can hold more, and the spaces around it.
---@param el kast.RawBlock|kast.RawInline
---@return boolean
local function is_raw_comment(el)
  local inside = el.format == "html" and el.text:match("^%s*<!%-%-(.*)%-%->%s*$")
  return inside and not inside:find("-->", 1, true) or false
end

--- Whether an element is a comment: raw markup that is one, or a paragraph of
--- them, as Pandoc reads an indented one.
---@param el kast.Block|kast.Inline
---@return boolean
local function is_comment(el)
  if el.t == "RawBlock" or el.t == "RawInline" then
    ---@cast el kast.RawBlock
    return is_raw_comment(el)
  end
  if el.t ~= "Para" then
    return false
  end
  ---@cast el kast.Para
  for _, inline in ipairs(el.content) do
    if not M.is_gap(inline) and not is_comment(inline) then
      return false
    end
  end
  return #el.content > 0
end

--- `inlines` rebuilt through `replace`, containers included, and whether
--- anything was replaced. An inline it removes takes the gap before it, or the
--- one after when it opens the list, so no word pair is left with two gaps or
--- none; a container its removals empty goes the same way, while one already
--- empty stays.
---@param inlines kast.Inline[]
---@param replace fun(el: kast.Inline): kast.Inline[]|nil
---@return kast.Inline[]
---@return boolean changed
local function rebuilt(inlines, replace)
  local out, opened_gap, changed = {}, false, false
  for _, el in ipairs(inlines) do
    local replacement = replace(el)
    local content = replacement == nil and M.inline_content(el)
    if content and #content > 0 then
      local inner, inner_changed = rebuilt(content, replace)
      ---@cast el kast.Span
      el.content = inner
      changed = changed or inner_changed
      replacement = #inner == 0 and {} or nil
    elseif replacement == nil and el.t == "Image" then
      ---@cast el kast.Image
      local caption, caption_changed = rebuilt(el.caption, replace)
      el.caption = caption
      changed = changed or caption_changed
    end
    if replacement == nil then
      if not (opened_gap and M.is_gap(el)) then
        out[#out + 1] = el
      end
      opened_gap = false
    else
      changed = true
      if #replacement == 0 then
        if M.is_gap(out[#out]) then
          out[#out] = nil
        else
          opened_gap = #out == 0
        end
      else
        for _, part in ipairs(replacement) do
          out[#out + 1] = part
        end
        opened_gap = false
      end
    end
  end
  return out, changed
end

--- A filter replacing each inline `replace` answers for with the list it
--- gives, nil keeping it, an image's alt text included, a note's content not.
--- Each outermost list is rebuilt whole, so a container is known to be emptied
--- by what was taken from it; see `rebuilt` for the gaps. A list nothing was
--- replaced in is left alone. Walk with it as with any filter: `kast.walk`,
--- `kast.walk_inlines`, `kast.meta.walk`.
---@param replace fun(el: kast.Inline): kast.Inline[]|nil
---@return kast.Filter
function M.replacing_inlines(replace)
  return {
    traverse = "topdown",
    Inlines = function(inlines)
      local out, changed = rebuilt(inlines, replace)
      return changed and pandoc.Inlines(out) or nil, false
    end,
  }
end

--- A filter leaving out raw markup `prints` refuses the format of, which the
--- writer would drop, leaving an empty place. A LaTeX environment stays: a writer
--- converts one holding an equation.
---@param prints fun(format: string): boolean
---@return kast.Filter
function M.dropping_raw(prints)
  --- Nothing for raw markup the writer would drop.
  ---@param el kast.RawInline|kast.RawBlock
  ---@return table|nil
  local function drop(el)
    local kept = prints(el.format) or el.text:match("^%s*\\begin{") ~= nil
    return not kept and {} or nil
  end
  return { RawInline = drop, RawBlock = drop }
end

--- `inlines` without its comments. The gap after one goes too where a gap or
--- nothing comes before it, and so does a gap left with nothing else. An element
--- left empty stays: being empty can mean something.
---@param inlines kast.Inlines
---@return kast.Inlines|nil  nil when it holds none
local function without_comments(inlines)
  local out, after_comment = pandoc.Inlines({}), false
  for _, el in ipairs(inlines) do
    local extra_gap = after_comment and M.is_gap(el) and (#out == 0 or M.is_gap(out[#out]))
    if is_comment(el) then
      after_comment = true
    elseif not extra_gap then
      out:insert(el)
      after_comment = false
    end
  end
  if #out == #inlines then
    return nil
  end
  local only_gap = #out == 1 and M.is_gap(out[1])
  return only_gap and pandoc.Inlines({}) or out
end

--- A filter leaving each HTML comment out, in a note too.
---@return kast.Filter
function M.dropping_comments()
  --- Nothing for a comment, which isn't entered.
  ---@param block kast.Block
  ---@return table|nil
  ---@return boolean|nil
  local function drop(block)
    if is_comment(block) then
      return {}, false
    end
  end
  return { traverse = "topdown", RawBlock = drop, Para = drop, Inlines = without_comments }
end

--- A filter leaving each citation out, whole and with its gap
--- (replacing_inlines), whatever content it walks.
---@return kast.Filter
function M.dropping_citations()
  return M.replacing_inlines(function(el)
    return el.t == "Cite" and {} or nil
  end)
end

return M
