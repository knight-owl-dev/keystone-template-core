-- ast/construct.lua — KAST's explicit factories for Pandoc AST elements.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- Most forward a `pandoc.*` constructor, resolved at CALL time so a cached
-- module honors a `pandoc` swapped on _G between test cases (the laziness
-- rule). They are written out explicitly rather than loop-generated: an
-- explicit wrapper absorbs a Pandoc signature change in one place and gives
-- editors and luacheck real signatures plus symbol-named errors.
--
-- Inline content may be given as a string, which Pandoc reads as words and the
-- spaces between them.

local inspect = ks_require("ast.inspect")

local M = {}

--- Pandoc has no element for highlighted text, as it has Underline. It writes a
--- span of this class highlighted, in every format.
M.MARK = "mark"

--- A raw block — markup passed through the named writer verbatim.
---@param format string  writer name, e.g. "latex", "html", "openxml", "opendocument"
---@param text string    raw markup for that writer
---@return kast.RawBlock
function M.RawBlock(format, text)
  return pandoc.RawBlock(format, text)
end

--- A raw inline — like RawBlock but inside a paragraph's inline run.
---@param format string  writer name, e.g. "latex", "html"
---@param text string    raw markup for that writer
---@return kast.RawInline
function M.RawInline(format, text)
  return pandoc.RawInline(format, text)
end

--- A text run. The atomic unit of inline content; whitespace between words
--- is a separate Space, not part of the Str.
---@param text string
---@return kast.Str
function M.Str(text)
  return pandoc.Str(text)
end

--- A paragraph — a block of inline content rendered with paragraph spacing.
---@param content kast.Inline[]|string
---@return kast.Para
function M.Para(content)
  return pandoc.Para(content)
end

--- A plain block — inline content with no paragraph break or spacing. Use
--- when wrapping inlines for serialization without `\par` separators.
---@param content kast.Inline[]|string
---@return kast.Plain
function M.Plain(content)
  return pandoc.Plain(content)
end

--- A heading: its level (1 is the top division), its inlines, and an Attr
--- whose classes a writer reads, as `unnumbered` and `unlisted`.
---@param level integer
---@param content kast.Inline[]|string
---@param attr kast.Attr|nil  nil for an empty attribute set
---@return kast.Header
function M.Header(level, content, attr)
  return pandoc.Header(level, content, attr)
end

--- A generic block container, the AST node behind a fenced `:::` div. Carries
--- an Attr (identifier, classes, attributes) that handlers dispatch on.
---@param content kast.Block[]
---@param attr kast.Attr|nil  nil for an empty attribute set
---@return kast.Div
function M.Div(content, attr)
  return pandoc.Div(content, attr)
end

--- A generic inline container — the inline analogue of Div, behind a `[…]{…}`
--- bracketed span.
---@param content kast.Inline[]|string
---@param attr kast.Attr|nil
---@return kast.Span
function M.Span(content, attr)
  return pandoc.Span(content, attr)
end

--- Strong (bold) inline emphasis.
---@param content kast.Inline[]|string
---@return kast.Strong
function M.Strong(content)
  return pandoc.Strong(content)
end

--- A link.
---@param content kast.Inline[]|string
---@param target string
---@param title string|nil  nil for none
---@param attr kast.Attr|nil  nil for an empty attribute set
---@return kast.Link
function M.Link(content, target, title, attr)
  return pandoc.Link(content, target, title, attr)
end

--- Inlines in small caps.
---@param content kast.Inline[]|string
---@return kast.SmallCaps
function M.SmallCaps(content)
  return pandoc.SmallCaps(content)
end

--- Underlined inlines.
---@param content kast.Inline[]|string
---@return kast.Underline
function M.Underline(content)
  return pandoc.Underline(content)
end

--- Inlines struck through.
---@param content kast.Inline[]|string
---@return kast.Strikeout
function M.Strikeout(content)
  return pandoc.Strikeout(content)
end

--- Highlighted inlines.
---@param content kast.Inline[]|string
---@return kast.Span
function M.Mark(content)
  return pandoc.Span(content, pandoc.Attr("", { M.MARK }))
end

--- A quote as text: its content between the marks `open` and `close`.
---@param quote kast.Quoted
---@param open string
---@param close string
---@return kast.Inlines
function M.quote_as_text(quote, open, close)
  local text = pandoc.Inlines({ pandoc.Str(open) })
  text:extend(quote.content)
  text:insert(pandoc.Str(close))
  return text
end

--- Superscript inlines, raised and set smaller.
---@param content kast.Inline[]|string
---@return kast.Superscript
function M.Superscript(content)
  return pandoc.Superscript(content)
end

--- Subscript inlines, lowered and set smaller.
---@param content kast.Inline[]|string
---@return kast.Subscript
function M.Subscript(content)
  return pandoc.Subscript(content)
end

--- Inline code.
---@param text string
---@param attr kast.Attr|nil
---@return kast.Code
function M.Code(text, attr)
  return pandoc.Code(text, attr)
end

--- Inter-word space — a distinct inline element, not a character inside a Str.
---@return kast.Space
function M.Space()
  return pandoc.Space()
end

--- Plain text as Pandoc would read it: its words, and the spaces between them as
--- elements of their own.
---@param text string
---@return kast.Inlines
function M.spaced(text)
  return pandoc.Inlines(text)
end

--- `runs` as one run, `separator` between them.
---@param runs kast.Inline[][]
---@param separator kast.Inline[]
---@return kast.Inlines
function M.join(runs, separator)
  local out = pandoc.Inlines({})
  for i, run in ipairs(runs) do
    if i > 1 then
      out:extend(separator)
    end
    out:extend(run)
  end
  return out
end

--- A Pandoc List: an array-like table with helper methods (`:insert`, etc.).
--- Returned so callers building element sequences get the native list API,
--- not a bare Lua table.
---@param t any[]|nil  initial items (defaults to empty)
---@return kast.List<any>
function M.List(t)
  return pandoc.List(t)
end

--- A list of block elements: what a block container's content reads back as.
--- Build one to write a container's content, so it carries the list's methods
--- from the start.
---@param items kast.Block[]
---@return kast.Blocks
function M.Blocks(items)
  return pandoc.Blocks(items)
end

--- An element attribute set: identifier, classes, and key-value attributes.
--- The triple every Div/Span carries; handlers read classes/attributes from
--- it and write the identifier for `\label`/`id`.
---@param identifier string|nil  element id ("" for none)
---@param classes string[]|nil
---@param attributes table<string, string>|nil
---@return kast.Attr
function M.Attr(identifier, classes, attributes)
  return pandoc.Attr(identifier, classes, attributes)
end

--- A metadata list value — the MetaValue used for repeatable keys such as
--- `header-includes` and `css`. Distinct from a plain Lua table: Pandoc only
--- recognizes MetaList/MetaString/MetaInlines as metadata.
---@param t any[]|nil  initial items (defaults to empty)
---@return kast.List<any>
function M.MetaList(t)
  return pandoc.MetaList(t)
end

--- A metadata string value — a scalar `key: value` with no inline formatting.
---@param s string
---@return string  Pandoc's MetaString is the string itself
function M.MetaString(s)
  return pandoc.MetaString(s)
end

--- A metadata inlines value — a metadata scalar that carries inline content
--- (so emphasis, links, etc. survive). Used where a Str must read back as a
--- formatted metadata value, e.g. a computed date.
---@param inlines kast.Inline[]|string
---@return kast.Inlines
function M.MetaInlines(inlines)
  return pandoc.MetaInlines(inlines)
end

--- What Remove gives, apart from any other table: a hook's `@return` naming it
--- still refuses an element of the wrong kind.
---@class kast.Removed

--- Element removal — a handler returns this to drop its own element (Pandoc
--- drops an element whose handler returns an empty list). A factory: each call
--- yields a fresh table, so a mutated return can't corrupt another site. See
--- https://keystone.knight-owl.dev/engine/kast/ for the data-by-convention rule
--- it anchors (a bare `{}` then means an empty data list).
---@return kast.Removed  a fresh empty list
function M.Remove()
  return {}
end

--- `el` without class `class`, every occurrence — how a marker handler that
--- keeps its element leaves no trace of itself. Mutates and returns `el`.
---@generic T: kast.Attributed
---@param el T
---@param class string
---@return T
function M.without_class(el, class)
  for i = #el.classes, 1, -1 do
    if el.classes[i] == class then
      table.remove(el.classes, i)
    end
  end
  return el
end

--- An address as an ordinary link, which a writer sets as it does any other. A
--- class still says it's an address, for capitals to leave it as typed.
--- Mutates and returns `el`; nil for any other inline.
---@param el kast.Inline
---@return kast.Span|nil  the link, or the span one became
function M.ordinary_link(el)
  local class = inspect.address_class(el)
  if not class then
    return nil
  end
  ---@cast el kast.Span
  M.without_class(el, class).classes:insert(inspect.ORDINARY_ADDRESS)
  return el
end

--- Whether an element has a key-value attribute.
---@param el kast.Attributed
---@return boolean
local function has_attributes(el)
  -- Pandoc's attributes aren't a table, so next() can't read them; pairs() can.
  local following, attributes, first = pairs(el.attributes)
  return following(attributes, first) ~= nil
end

--- Takes `class` off `el` and puts `content` in it. Returns `el` when it still
--- has an identifier, another class or an attribute, else `content` alone, since
--- the element has nothing left to say. Mutates `el`.
---@generic C: kast.Blocks|kast.Inlines
---@param el kast.Div|kast.Span
---@param class string
---@param content C
---@return C|kast.Div|kast.Span
function M.unframed(el, class, content)
  M.without_class(el, class)
  if el.identifier == "" and #el.classes == 0 and not has_attributes(el) then
    return content
  end
  el.content = content
  return el
end

return M
