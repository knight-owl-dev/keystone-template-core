-- ast/latex.lua — AST → LaTeX serialization and LaTeX string helpers. Part of
-- KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- Converts Pandoc AST elements to LaTeX strings via pandoc.write(). Unlike
-- meta.stringify(), this preserves inline formatting (bold, italic, links)
-- and escapes LaTeX special characters (&, %, #). All serialization trims
-- trailing whitespace from pandoc.write output. Content a construct wraps stays
-- AST between raw markup instead, so the writer still sets up what it holds.
-- The escaping, trimming, label-safety and option-bracket invariants live here
-- so no caller re-implements them; the marks finalize-confined.lua and
-- finalize-endnotes.lua read too. Setting a note apart from its mark is
-- ast/notes.lua's.

local inspect = ks_require("ast.inspect")
local ns = ks_require("handlers.namespace")

local M = {}

--- Whether `s` holds a `]` outside every brace group, which would close an
--- optional argument early. Pandoc writes one in text as `{]}`, but leaves one
--- in math bare. A backslash escapes the character after it.
---@param s string  LaTeX
---@return boolean
local function bare_bracket(s)
  local depth, i = 0, 1
  while i <= #s do
    local c = s:sub(i, i)
    if c == "\\" then
      i = i + 1
    elseif c == "{" then
      depth = depth + 1
    elseif c == "}" then
      depth = depth - 1
    elseif c == "]" and depth == 0 then
      return true
    end
    i = i + 1
  end
  return false
end

--- The optional `[...]` group for `opts`, "" with none; an option holding a
--- bare `]` is braced.
---@param opts string[]|nil
---@return string
local function option_group(opts)
  if not opts or #opts == 0 then
    return ""
  end
  local guarded = {}
  for i, opt in ipairs(opts) do
    guarded[i] = bare_bracket(opt) and "{" .. opt .. "}" or opt
  end
  return "[" .. table.concat(guarded, ", ") .. "]"
end

-- The class `group_blocks` marks a group's opening with; note-marks.lua removes
-- it.
local GROUP_OPENING = ns.tag("group-opening")

--- The raw LaTeX opening a group, out of the div marking it; nil for any other
--- block. It prints nothing, so it needs no paragraph of its own.
---@param block kast.Block|nil
---@return kast.RawBlock|nil
function M.opening_of(block)
  if block == nil or block.t ~= "Div" then
    return nil
  end
  ---@cast block kast.Div
  if not block.classes:includes(GROUP_OPENING) then
    return nil
  end
  local opening = block.content[1]
  ---@cast opening kast.RawBlock
  return opening
end

--- Whether a Div writes as its content alone: the LaTeX writer marks an
--- identifier and switches language for `lang`/`dir`. The divs it frames in
--- its own macros, citeproc's, each carry an identifier or sit inside one.
---@param div kast.Div
---@return boolean
local function bare(div)
  local attributes = 0
  for _ in pairs(div.attributes) do
    attributes = attributes + 1
  end
  return div.identifier == "" and attributes == 0
end

--- Whether the first thing `inlines` print is a line break, past an anchor.
---@param inlines kast.Inlines
---@return boolean
local function opens_with_break(inlines)
  for _, inline in ipairs(inlines) do
    local printed = inspect.edge(inline, false)
    if printed then
      return printed.t == "LineBreak"
    end
  end
  return false
end

--- `block` with raw LaTeX `tex` joined to its start, or with `at_end` to its
--- end, as if the two were written on adjacent lines: into a paragraph's text,
--- onto a raw block's, or through a Div the writer sets as its content alone.
--- Nil when the block has no text to join, as a table or code block has none.
---@param block kast.Block
---@param tex string
---@param at_end boolean|nil
---@return kast.Block|nil
local function joined(block, tex, at_end)
  -- With markup joined to it, a group's opening is one no more.
  block = M.opening_of(block) or block
  if block.t == "Para" or block.t == "Plain" then
    ---@cast block kast.Para|kast.Plain
    local inlines = pandoc.Inlines({})
    if not at_end then
      inlines:insert(pandoc.RawInline("latex", tex))
      -- The writer begins a line for a break that opens a paragraph, which this
      -- one no longer does.
      if opens_with_break(block.content) then
        inlines:insert(M.line_opener())
      end
    end
    inlines:extend(block.content)
    if at_end then
      -- A line apart, so a `%` ending the paragraph's raw markup can't comment
      -- the closing out.
      inlines:insert(pandoc.RawInline("latex", "\n" .. tex))
    end
    return block.t == "Para" and pandoc.Para(inlines) or pandoc.Plain(inlines)
  elseif block.t == "RawBlock" then
    ---@cast block kast.RawBlock
    if block.format == "latex" then
      return pandoc.RawBlock("latex", at_end and block.text .. "\n" .. tex or tex .. "\n" .. block.text)
    end
  elseif block.t == "Div" then
    ---@cast block kast.Div
    if bare(block) and #block.content > 0 then
      local content = pandoc.Blocks({})
      content:extend(block.content)
      local i = at_end and #content or 1
      local inner = joined(content[i], tex, at_end)
      if inner then
        content[i] = inner
        return pandoc.Div(content, block.attr)
      end
    end
  end
  return nil
end

--- `content` between raw LaTeX opening and closing it. The content stays AST,
--- so the writer sees it: it loads the packages a table or image needs and
--- writes each note itself, where serialized into the markup the content would
--- be invisible to it. The opening and closing join the content
--- where they can, as the markup's own lines would: the writer sets a blank
--- line between blocks, a `\par` that starts a note's text on a line apart from
--- its mark and indents a quote's first line.
---@param open string     LaTeX before the content
---@param content kast.Block[]
---@param close string    LaTeX after it
---@return kast.Blocks
local function around_blocks(open, content, close)
  local blocks = pandoc.Blocks({})
  blocks:extend(content)
  local head = blocks[1] and joined(blocks[1], open)
  if head then
    blocks[1] = head
  end
  local tail = blocks[#blocks] and joined(blocks[#blocks], close, true)
  if tail then
    blocks[#blocks] = tail
  end

  local out = pandoc.Blocks({})
  if not head then
    out:insert(pandoc.RawBlock("latex", open))
  end
  out:extend(blocks)
  if not tail then
    out:insert(pandoc.RawBlock("latex", close))
  end
  return out
end

--- `latex` with a space after it when it ends in a command, whose name would
--- run into the text that follows: `\small` then `Hello` is `\smallHello`.
---@param latex string
---@return string
local function parted(latex)
  return latex:find("\\[%a@]+$") and latex .. " " or latex
end

--- What opens a line that may set nothing: LaTeX breaks no line it hasn't begun.
---@return kast.RawInline
function M.line_opener()
  return M.command_inline("leavevmode")
end

--- A raw block as raw markup in a run of inlines. A `%` comment ending LaTeX is
--- closed, or it would take the rest of the run with it; the empty group keeps
--- the space after, which TeX skips at the start of a line. A command ending it
--- takes a space, or its name would run on into the text after.
---@param block kast.RawBlock
---@return kast.RawInline
function M.raw_inline(block)
  local markup = block.text
  if block.format == "latex" or block.format == "tex" then
    if markup:find("%%[^\n]*%s*$") then
      markup = markup:gsub("%s+$", "") .. "\n{}"
    else
      markup = parted(markup)
    end
  end
  return pandoc.RawInline(block.format, markup)
end

-- Pandoc's LaTeX with every quotation mark written as itself, as its XeLaTeX
-- pass writes the body. Written as backticks and apostrophes, two marks that
-- touch would run together: TeX reads ‘“ as “‘.
local PLAIN_MARKS = "latex-smart"

-- Code without colors, as Pandoc sets it in a heading. The commands that color it
-- can fail inside an argument, and Pandoc defines them only for code it writes
-- itself.
local PLAIN_CODE = { highlight_method = "none" }

--- Render inline elements (Str, Space, Emph, Strong, Link, …) as a LaTeX
--- string. Inlines are leaf-level text runs that live *inside* a paragraph —
--- they never produce paragraph breaks. Use this when you need a LaTeX
--- fragment for interpolation into a macro argument, e.g. a title or
--- ornament: `\lettrine{` .. inlines(content) .. `}`. A caption goes through
--- `caption`, its notes kept as notes for `confined`.
--- Wraps the inlines in a Plain block (not Para) so pandoc.write emits raw
--- text without \par or blank-line separators. Code comes out without colors.
---@param inlines kast.Inline[]|nil  nil renders empty
---@return string latex
function M.inlines(inlines)
  if not inlines or #inlines == 0 then
    return ""
  end
  return (pandoc.write(pandoc.Pandoc({ pandoc.Plain(inlines) }), PLAIN_MARKS, PLAIN_CODE):gsub("%s+$", ""))
end

-- A template printing only the babel names of a document's languages, one a
-- line. Pandoc keeps the main language's apart, so it isn't among them.
local BABEL_NAMES = "$for(babel-otherlangs)$$babel-otherlangs$\n$endfor$"

--- Translate language tags into babel's names: `fr` into `french`, `pt-BR` into
--- `brazilian`. Pandoc's writer holds that mapping but exposes no lookup, so
--- this writes a small document in those languages and reads the names back.
---@param tags string[]  BCP 47 tags
---@param main string    the document's own language, never among the names
---@return string[]
function M.babel_names(tags, main)
  local passages = {}
  for i, tag in ipairs(tags) do
    passages[i] = pandoc.Span({ pandoc.Str("x") }, pandoc.Attr("", {}, { lang = tag }))
  end
  local doc = pandoc.Pandoc({ pandoc.Plain(passages) }, { lang = pandoc.MetaString(main) })
  local names = {}
  for name in pandoc.write(doc, "latex", { template = BABEL_NAMES }):gmatch("%S+") do
    names[#names + 1] = name
  end
  return names
end

--- What Pandoc's writer sets a `#` heading as in a class. Only the writer
--- knows, from its own list of classes, so this has it write one.
---@param class string     the documentclass
---@param declared string  what the target says it is; empty leaves it to Pandoc
---@return "chapter"|"section"
function M.top_level_division(class, declared)
  local heading = pandoc.write(pandoc.Pandoc({ pandoc.Header(1, { pandoc.Str("x") }) }), "latex", {
    variables = { documentclass = class },
    top_level_division = "top-level-" .. (declared == "" and "default" or declared),
  })
  return heading:find("\\chapter", 1, true) and "chapter" or "section"
end

--- Babel's name for the language of a document in `tag`, as Pandoc's writer
--- gives it; empty when it has none.
---@param tag string  a BCP 47 tag
---@return string
function M.babel_name(tag)
  local doc = pandoc.Pandoc({}, { lang = pandoc.MetaString(tag) })
  return (pandoc.write(doc, "latex", { template = "$babel-lang$" }):gsub("%s+$", ""))
end

--- Render inline elements as LaTeX for a copy of text the book prints
--- elsewhere (inspect.copied): a running head, a mark a heading or `set` feeds
--- `\markboth` or `\InsertMark`, a short caption.
---@param inlines kast.Inline[]|nil  nil renders empty
---@return string latex
function M.running_text(inlines)
  return M.inlines(inspect.copied(inlines))
end

-- The classes `confined` marks a region with, `caption` a caption with and
-- `endnotes` where the notes collect; engine-internal, as the finalize filters
-- remove every one before the writer runs.
local CONFINED = ns.tag("confined")
local CAPTION = ns.tag("caption")
local ENDNOTES = ns.tag("endnotes")

--- `inlines` as a command's optional argument, braced for a `]` they may hold.
---@param inlines kast.Inline[]
---@return kast.Inlines
local function in_brackets(inlines)
  local out = pandoc.Inlines({ pandoc.RawInline("latex", "[{") })
  out:extend(inlines)
  out:insert(pandoc.RawInline("latex", "}]"))
  return out
end

--- A caption set in place, outside a float, as
--- `\captionof{<kind>}[<short>]{<caption>}`; empty with no caption. Its notes
--- stay notes: `\captionof` copies its caption to the short one, where a
--- `\footnote` breaks the build, so the short caption is the text without
--- them. Both stay AST, for a later pass to reach a style inside. The caller
--- marks what holds the caption `confined`, which sets the notes where they can
--- go; the caption comes tagged (`is_caption`), and finalize-confined.lua stops
--- the build on one outside a confined region, whose notes would be lost.
---@param kind string    the float type, e.g. "figure"
---@param inlines kast.Inline[]
---@return kast.Inlines caption  empty with no caption
function M.caption(kind, inlines)
  inlines = pandoc.Inlines(inlines or {})
  -- Empty by what the writer sets, so a caption of only space or another
  -- format's raw markup sets no bare "Figure N:".
  local full = M.inlines(inlines)
  if full == "" then
    return pandoc.Inlines({})
  end
  local command = M.command("captionof", { lead = { kind } })
  local set = pandoc.Inlines({ pandoc.RawInline("latex", command) })
  if M.running_text(inlines) ~= full then
    set:extend(in_brackets(inspect.copied(inlines)))
  end
  set:extend(M.group({}, inlines))
  return pandoc.Inlines({ pandoc.Span(set, pandoc.Attr("", { CAPTION })) })
end

--- Whether an inline is a caption `caption` set, still tagged.
---@param el kast.Inline
---@return boolean
function M.is_caption(el)
  if el.t ~= "Span" then
    return false
  end
  ---@cast el kast.Span
  return el.classes:includes(CAPTION)
end

--- `blocks`, marked as a region LaTeX sets confined, in a box or an argument:
--- a `\captionof`, or a minipage, which would set a `\footnote` as its own.
--- What such a region can't hold stays as it is, so a pass between still reads
--- it: its notes stay notes. finalize-confined.lua sets it where LaTeX can.
---@param blocks kast.Block[]
---@return kast.Div
function M.confined(blocks)
  return pandoc.Div(blocks, pandoc.Attr("", { CONFINED }))
end

--- Whether a block is a region `confined` marked.
---@param block kast.Block
---@return boolean
function M.is_confined(block)
  if block.t ~= "Div" then
    return false
  end
  ---@cast block kast.Div
  return block.classes:includes(CONFINED)
end

--- Where a document's endnotes collect: an empty mark at the end of the body,
--- placed before citeproc runs, so the bibliography citeproc appends follows
--- the notes. finalize-endnotes.lua sets the notes in its place.
---@return kast.Div
function M.endnotes()
  return pandoc.Div({}, pandoc.Attr("", { ENDNOTES }))
end

--- Whether a block is the mark `endnotes` places.
---@param block kast.Block
---@return boolean
function M.is_endnotes(block)
  if block.t ~= "Div" then
    return false
  end
  ---@cast block kast.Div
  return block.classes:includes(ENDNOTES)
end

--- `blocks` in a LaTeX environment: `\begin{<name>}[<opts>]{<arg>}…`, the
--- blocks, then `\end{<name>}`. The optional `[...]` group precedes the
--- required `{...}` groups, matching LaTeX's argument convention — so handlers
--- don't hand-assemble `\begin`/`\end` strings. The blocks stay AST (see
--- `around_blocks`).
---
--- `name`, `opts`, and `args` are emitted VERBATIM, with no LaTeX escaping, save
--- an option holding a bare `]`, which is braced. Any of them derived from user
--- content must be escaped by the caller first (via `inlines` for text,
--- `check_label` for ids) — otherwise a stray `}` breaks compilation; `keyval`
--- then braces a key's value.
---@param name string     environment name (no braces)
---@param blocks kast.Block[]
---@param spec table|nil  { opts = string[]|nil, args = string[]|nil }
---  opts → joined with ", " inside one optional [...] group (omitted if empty),
---          one holding `]` braced
---  args → each emitted as its own required {...} group, in order
---@return kast.Blocks
function M.env(name, blocks, spec)
  spec = spec or {}
  local open = M.command("begin", { lead = { name }, opts = spec.opts, args = spec.args })
  return around_blocks(open, blocks, M.command("end", { args = { name } }))
end

--- `inlines` as a command's last argument: `\<name>{<lead>}[<opts>]{<args>}`,
--- then `{<inlines>}`. The inline counterpart of `env`: the inlines stay AST,
--- so the writer sets what they hold — a note, an image, highlighted code —
--- where serialized into the argument it would never see it. `spec` reads as
--- `command`'s, emitted verbatim; `rest` holds the arguments after the inlines.
---@param name string     control-sequence name, no leading backslash
---@param inlines kast.Inline[]
---@param spec table|nil  { lead, opts, args, rest = string[]|nil }, as `command` takes
---@return kast.Inlines
function M.wrap(name, inlines, spec)
  local out = pandoc.Inlines({ pandoc.RawInline("latex", M.command(name, spec) .. "{") })
  out:extend(inlines)
  out:insert(pandoc.RawInline("latex", "}" .. M.arguments(spec and spec.rest)))
  return out
end

--- `blocks` as a command's last argument, as `wrap` sets inlines, for a command
--- whose argument holds paragraphs.
---@param name string     control-sequence name, no leading backslash
---@param blocks kast.Block[]
---@param spec table|nil  { lead, opts, args = string[]|nil }, as `command` takes
---@return kast.Blocks
function M.wrap_blocks(name, blocks, spec)
  return around_blocks(M.command(name, spec) .. "{", blocks, "}")
end

--- What opens a group: `open`, then the declarations it scopes.
---@param open string
---@param declarations string[]  LaTeX, in order
---@return string
local function group_opening(open, declarations)
  return parted(open .. table.concat(declarations))
end

--- `inlines` in a brace group that scopes `declarations`: `{<declarations>…}`.
--- The inlines stay AST; the declarations are emitted verbatim.
---@param declarations string[]  LaTeX, as `command` writes it
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.group(declarations, inlines)
  local out = pandoc.Inlines({ pandoc.RawInline("latex", group_opening("{", declarations)) })
  out:extend(inlines)
  out:insert(pandoc.RawInline("latex", "}"))
  return out
end

--- `blocks` in a group, `\begingroup<declarations>` and `\endgroup`, each a
--- block of its own. A pass or handler reading the content then finds each
--- paragraph as it was, and the last ends inside the group, where TeX reads the
--- line spacing a size sets.
---@param declarations string[]  LaTeX, as `command` writes it
---@param blocks kast.Block[]
---@return kast.Blocks
function M.group_blocks(declarations, blocks)
  local open = M.command("begingroup") .. table.concat(declarations)
  local opening = pandoc.Div({ pandoc.RawBlock("latex", open) }, pandoc.Attr("", { GROUP_OPENING }))
  local out = pandoc.Blocks({ opening })
  out:extend(blocks)
  out:insert(M.command_block("endgroup"))
  return out
end

--- A group opening's LaTeX; nil for any other block.
---@param block kast.Block|nil
---@return string|nil
local function opening_text(block)
  local opening = M.opening_of(block)
  return opening and opening.text
end

--- A block as an inline anchor when it is a Div holding only an identifier.
---@param block kast.Block|nil
---@return kast.Span|nil
local function inline_anchor(block)
  if block == nil or block.t ~= "Div" then
    return nil
  end
  ---@cast block kast.Div
  if #block.content == 0 and block.identifier ~= "" then
    return pandoc.Span({}, block.attr)
  end
end

--- A paragraph opening with `anchors`; nil for a block that is none, unless
--- there are no anchors to set.
---@param anchors kast.Span[]
---@param block kast.Block
---@return kast.Block|nil
local function anchored(anchors, block)
  if #anchors == 0 then
    return block
  end
  if block.t ~= "Para" and block.t ~= "Plain" then
    return nil
  end
  ---@cast block kast.Para|kast.Plain
  local inlines = pandoc.Inlines(anchors)
  inlines:extend(block.content)
  return block.t == "Para" and pandoc.Para(inlines) or pandoc.Plain(inlines)
end

--- What `read` makes of each block from `first` on, up to the one it makes
--- nothing of, and that one's position.
---@generic T
---@param blocks kast.Block[]
---@param first integer
---@param read fun(block: kast.Block|nil): T|nil
---@return T[] made
---@return integer next
local function read_while(blocks, first, read)
  local made, i = {}, first
  local item = read(blocks[i])
  while item do
    made[#made + 1] = item
    i = i + 1
    item = read(blocks[i])
  end
  return made, i
end

--- A table a topdown walk goes no further into.
---@param tbl kast.Table
---@return kast.Table
---@return boolean
local function as_it_is(tbl)
  return tbl, false
end

--- `blocks` with their line breaks as LaTeX, for a note's text. In a table's note
--- the writer finds a paragraph's breaks and sets each line in a box of its own,
--- which would part a group or environment the first line opens from its end. A
--- table in `blocks` keeps its breaks, since `\\` ends a row there.
---@param blocks kast.Block[]
---@return kast.Blocks
function M.raw_breaks(blocks)
  -- LaTeX breaks no line it hasn't begun, as one opening a paragraph.
  local line_break = M.command("leavevmode") .. "\\\\\n"
  return inspect.walk(blocks, {
    traverse = "topdown",
    LineBreak = function()
      return pandoc.RawInline("latex", line_break)
    end,
    Table = as_it_is,
  })
end

--- `blocks` with the group openings they start with, and the anchors after
--- them, joined to the text that follows, which the writer would set past a
--- blank line, a `\par`; nil when they start with none, or no text follows.
---@param blocks kast.Blocks
---@return kast.Blocks|nil
function M.join_opening(blocks)
  local openings, after_openings = read_while(blocks, 1, opening_text)
  local anchors, following = read_while(blocks, after_openings, inline_anchor)
  if #openings == 0 or not blocks[following] then
    return nil
  end

  local text = anchored(anchors, blocks[following])
  local first = text and joined(text, parted(table.concat(openings)))
  if not first then
    return nil
  end
  local out = pandoc.Blocks({ first })
  for i = following + 1, #blocks do
    out:insert(blocks[i])
  end
  return out
end

--- A key=value option with its value braced, `<key>={<value>}`. Braced, a `]`
--- or `,` in the value is the value's own: bare, it would close the optional
--- group or start the next option. Bracing the whole option instead, as
--- `option_group` does for one holding a bare `]`, hides the key from a
--- key=value parser. Pure string builder: `value` is emitted VERBATIM.
---@param key string
---@param value string|number  LaTeX, escaped by the caller
---@return string latex
function M.keyval(key, value)
  return key .. "={" .. value .. "}"
end

--- Required arguments, each in braces: `{<arg>}…`. `command` writes a command's
--- own; this is for an option that takes some. Each is emitted verbatim.
---@param args string[]|nil
---@return string latex
function M.arguments(args)
  local out = {}
  for i, arg in ipairs(args or {}) do
    out[i] = "{" .. arg .. "}"
  end
  return table.concat(out)
end

--- Emit a LaTeX command invocation:
--- `\<name>{<lead>}…[<opts>]{<arg>}…[<trail>]`. This is the invocation
--- counterpart to `M.env` (which wraps content in `\begin`/`\end`) — the two
--- cover the whole "call a LaTeX macro" surface so handlers never hand-assemble `"\\" .. name .. "{" .. arg .. "}"`. With no
--- spec it emits a bare `\name`, which is the right shape for argument-less
--- control sequences.
---
--- This is a pure string builder: `name`, `lead`, `opts`, `args` and `trail` are
--- emitted VERBATIM with no LaTeX escaping, save the same option bracing.
--- Anything derived from user content must be escaped by the caller first (via
--- `inlines` for text, `check_label` for ids); `keyval` braces an option's
--- value but escapes nothing. A starred variant goes in `name` directly (e.g.
--- `"vspace*"`).
---@param name string     control-sequence name, no leading backslash
---@param spec table|nil  { lead, opts, args, trail = string[]|nil }
---  lead → required {...} groups ahead of the option, as `\captionof{figure}[…]`
---  opts → joined with ", " inside one optional [...] group (omitted if empty),
---          one holding `]` braced
---  args → each emitted as its own required {...} group, in order
---  trail → as opts, after the arguments, as `\setmainfont{file}[…]`
---@return string latex
function M.command(name, spec)
  spec = spec or {}
  return "\\"
    .. name
    .. M.arguments(spec.lead)
    .. option_group(spec.opts)
    .. M.arguments(spec.args)
    .. option_group(spec.trail)
end

--- `command`, as a block of its own.
---@param name string     control-sequence name, no leading backslash
---@param spec table|nil  { lead, opts, args, trail = string[]|nil }, as `command` takes
---@return kast.RawBlock
function M.command_block(name, spec)
  return pandoc.RawBlock("latex", M.command(name, spec))
end

--- `command`, in a run of inlines.
---@param name string     control-sequence name, no leading backslash
---@param spec table|nil  { lead, opts, args, trail = string[]|nil }, as `command` takes
---@return kast.RawInline
function M.command_inline(name, spec)
  return pandoc.RawInline("latex", M.command(name, spec))
end

--- Preamble lines, each statement on one of its own.
---@param statements string[]  LaTeX
---@return string latex
function M.lines(statements)
  return table.concat(statements, "\n")
end

--- The cases `\ifcase` picks from, for a macro that takes them: `А\or Б\or В`.
---@param cases string[]  LaTeX
---@return string latex
function M.cases(cases)
  return table.concat(cases, M.command("or") .. " ")
end

--- A share of a length LaTeX holds: `0.50\textwidth`.
---@param share number   1 for all of it
---@param length string  its name, no leading backslash
---@return string latex
function M.share_of(share, length)
  return string.format("%.2f", share) .. M.command(length)
end

--- Define a LaTeX command: `\newcommand{\<name>}{<body>}`. The leading
--- backslash on the defined name is supplied here so call sites read as
--- "define `keystonewatermarktext` as <body>" rather than escaping braces.
---
--- Pure string builder, same contract as `M.command`: `body` is
--- emitted VERBATIM. Bodies derived from user content must be escaped by the
--- caller first (via `inlines`); numeric or literal bodies pass straight
--- through.
---@param name string  control-sequence name being defined, no leading backslash
---@param body string  replacement text, verbatim
---@return string latex
function M.newcommand(name, body)
  return M.command("newcommand", { args = { M.command(name), body } })
end

--- Emit `\input{<path>}` to pull in a `.tex` include. Unlike `command`/`env`,
--- the argument is always a file path, so this escapes it via `escape_path`
--- (handling # and %) rather than deferring to the caller — there is no other
--- valid escaping for an input path. This is the established
--- "Lua composes values → a neutral .tex consumes them" seam.
---@param path string  path to the .tex file, relative to the build root
---@return string latex
function M.input(path)
  return M.command("input", { args = { M.escape_path(path) } })
end

--- Escape a file path for LaTeX commands like \includegraphics{}.
--- # and % break LaTeX tokenization; other specials are handled by grffile.
---@param p string file path
---@return string escaped
function M.escape_path(p)
  return (p:gsub("%%", "\\%%"):gsub("#", "\\#"))
end

--- Validate a string for use inside \label{} and \ref{}.
--- LaTeX labels break on special characters (&, %, #, $, {, }, ~, ^, \)
--- because the tokenizer interprets them before \label sees the text.
--- Safe characters: ASCII letters, digits, hyphen, colon, dot, underscore —
--- covering Pandoc's auto-generated IDs and common manual patterns
--- like fig:example or sec.intro.
--- Returns true on success, or nil + the offending characters, each once.
--- Iterates by UTF-8 character so a non-ASCII letter is reported whole
--- rather than as its bytes.
---@param s string  candidate label text
---@return true ok
---@return nil
---@overload fun(s: string): nil, string[]
function M.check_label(s)
  if s:match("^[%w_%.%:%-]+$") then
    return true
  end
  local bad = {}
  local seen = {}
  for _, cp in utf8.codes(s) do
    local ch = utf8.char(cp)
    if not ch:match("^[%w_%.%:%-]$") and not seen[ch] then
      seen[ch] = true
      bad[#bad + 1] = ch
    end
  end
  return nil, bad
end

-- Digits are spelled out rather than dropped, so a digit-bearing key stays
-- readable in the derived command.
local DIGIT_WORDS = {
  ["0"] = "zero",
  ["1"] = "one",
  ["2"] = "two",
  ["3"] = "three",
  ["4"] = "four",
  ["5"] = "five",
  ["6"] = "six",
  ["7"] = "seven",
  ["8"] = "eight",
  ["9"] = "nine",
}

--- Reduce an arbitrary string to a valid LaTeX control-word body (letters only).
--- A control word is [A-Za-z], so digits are spelled out ("1" → "one") and every
--- other non-letter dropped. The caller prepends the backslash and any prefix.
---@param name string  arbitrary text
---@return string  letters-only control-word body
function M.control_word(name)
  return (name:gsub("%d", DIGIT_WORDS):gsub("%A", ""))
end

return M
