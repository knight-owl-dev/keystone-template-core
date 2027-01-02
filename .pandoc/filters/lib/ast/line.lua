-- ast/line.lua — Content read as one line, or as lines, for a place that holds
-- no more.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/

local identifiers = ks_require("identifiers")
local inspect = ks_require("ast.inspect")
local latex = ks_require("ast.latex")

local M = {}

-- Blocks no line can hold, by what a diagnostic calls them.
local NOT_A_LINE = {
  BulletList = "a list",
  OrderedList = "a list",
  DefinitionList = "a list",
  CodeBlock = "a code block",
  BlockQuote = "a quotation",
  Table = "a table",
  Figure = "an image",
  HorizontalRule = "a rule",
}

--- The kinds a read leaves out, each once, in order, and the function that adds
--- one.
---@return string[] left
---@return fun(kind: string) leave
function M.left_out()
  local left, seen = {}, {}
  return left,
    function(kind)
      if not seen[kind] then
        seen[kind] = true
        left[#left + 1] = kind
      end
    end
end

--- `content` read as one line: paragraphs, headings and a line block's lines
--- joined by a space, a div read through, raw markup kept, a handler's output
--- included. What NOT_A_LINE names is left out, and an image. A break or link
--- inside a paragraph is left for the typesetter to flatten.
---@param content kast.Inlines|kast.Blocks
---@param opts {images: boolean?}|nil  `images = true` keeps an image in a paragraph
---@return kast.Inlines line
---@return string[] left  what was left out, each kind once, in order
function M.read(content, opts)
  local keep_images = opts ~= nil and opts.images == true
  local out = pandoc.Inlines({})
  local left, leave = M.left_out()

  local without_images = inspect.replacing_inlines(function(el)
    if el.t ~= "Image" then
      return nil
    end
    leave("an image")
    return {}
  end)

  --- Add a run of the line, a space before it when something precedes it.
  ---@param inlines kast.Inline[]
  local function add(inlines)
    local run = keep_images and inlines or inspect.walk_inlines(inlines, without_images)
    if #run == 0 then
      return
    end
    if #out > 0 then
      out:insert(pandoc.Space())
    end
    out:extend(run)
  end

  ---@param blocks kast.Block[]
  local function read_blocks(blocks)
    for _, block in ipairs(blocks) do
      local kind = NOT_A_LINE[block.t]
      if kind then
        leave(kind)
      elseif block.t == "Div" then
        ---@cast block kast.Div
        read_blocks(block.content)
      elseif block.t == "LineBlock" then
        ---@cast block kast.LineBlock
        for _, inlines in ipairs(block.content) do
          add(inlines)
        end
      elseif block.t == "RawBlock" then
        ---@cast block kast.RawBlock
        add({ latex.raw_inline(block) })
      else
        ---@cast block kast.Para
        add(block.content)
      end
    end
  end

  if pandoc.utils.type(content) == "Blocks" then
    ---@cast content kast.Blocks
    read_blocks(content)
  else
    ---@cast content kast.Inlines
    add(content)
  end
  return out, left
end

-- Blocks lines can't hold, of those NOT_A_LINE names: the rest hold text, which
-- is set a line each.
local NOT_LINES = { CodeBlock = true, Table = true, HorizontalRule = true }

local LISTS = { BulletList = true, OrderedList = true, DefinitionList = true }

--- A number in capital roman numerals: 4 is "IV".
---@param n integer
---@return string
function M.roman(n)
  return pandoc.utils.to_roman_numeral(n)
end

-- An ordered list's number by its style; decimal for any other.
local NUMBERS = {
  LowerAlpha = identifiers.letter_suffix,
  UpperAlpha = function(n)
    return identifiers.letter_suffix(n):upper()
  end,
  LowerRoman = function(n)
    return M.roman(n):lower()
  end,
  UpperRoman = M.roman,
}

local DELIMITED = { OneParen = "%s)", TwoParens = "(%s)" }

--- The marker of an ordered list's `index`th item: a line opening "4. Mai" or
--- "(c) 2026" reads as a list of one, and the list keeps its first number alone.
---@param list kast.OrderedList
---@param index integer
---@return string
local function marker(list, index)
  local number = NUMBERS[list.style] or tostring
  return (DELIMITED[list.delimiter] or "%s."):format(number(list.start + index - 1))
end

--- An ordered item's blocks, its marker opening the text it starts with, or
--- standing alone ahead of anything else.
---@param mark string
---@param item kast.Block[]
---@return kast.Blocks
local function marked(mark, item)
  local out = pandoc.Blocks(item)
  local first = out[1]
  if first == nil or (first.t ~= "Para" and first.t ~= "Plain") then
    table.insert(out, 1, pandoc.Plain({ pandoc.Str(mark) }))
    return out
  end
  ---@cast first kast.Para
  local content = pandoc.Inlines({ pandoc.Str(mark), pandoc.Space() })
  content:extend(first.content)
  out[1] = pandoc.Plain(content)
  return out
end

--- A list as the blocks it holds, in order: each item's, an ordered one opened
--- by its marker; a definition list's terms, each ahead of its definitions.
---@param list kast.BulletList|kast.OrderedList|kast.DefinitionList
---@return kast.Blocks
function M.items(list)
  local out = pandoc.Blocks({})
  for index, item in ipairs(list.content) do
    if list.t == "OrderedList" then
      ---@cast list kast.OrderedList
      out:extend(marked(marker(list, index), item))
    elseif list.t == "DefinitionList" then
      out:insert(pandoc.Plain(item[1]))
      for _, definition in ipairs(item[2]) do
        out:extend(definition)
      end
    else
      out:extend(item)
    end
  end
  return out
end

--- Whether attributes hold no identifier, class or key.
---@param attr kast.Attr
---@return boolean
local function is_bare(attr)
  -- Pandoc's attributes are no table, so `next` can't read them; pairs can.
  local step, attributes, start = pairs(attr.attributes)
  return attr.identifier == "" and #attr.classes == 0 and step(attributes, start) == nil
end

--- A function putting `attr` on a span around each line of a run, its
--- identifier on the first alone, and no span where that leaves nothing. The
--- breaks stay outside: LaTeX takes none inside a group in `\author`.
---@param attr kast.Attr
---@return fun(run: kast.Inline[]): kast.Inlines
function M.spanner(attr)
  local identifier = attr.identifier
  return function(run)
    local out, line = pandoc.Inlines({}), pandoc.Inlines({})
    --- End the line, its content in the span. The first span alone takes the
    --- identifier, since no two elements can share one.
    local function close()
      local own = pandoc.Attr(identifier, attr.classes, attr.attributes)
      if #line == 0 or is_bare(own) then
        out:extend(line)
      else
        out:insert(pandoc.Span(line, own))
        identifier = ""
      end
      line = pandoc.Inlines({})
    end
    for _, el in ipairs(run) do
      if el.t == "LineBreak" then
        close()
        out:insert(el)
      else
        line:insert(el)
      end
    end
    close()
    return out
  end
end

--- Whether inline content sets anything: a space, or an anchor holding nothing,
--- doesn't.
---@param inlines kast.Inline[]
---@return boolean
local function sets_text(inlines)
  for _, el in ipairs(inlines) do
    if el.t ~= "Space" and el.t ~= "SoftBreak" and not inspect.silent(el) then
      return true
    end
  end
  return false
end

--- A paragraph's line. One of raw markup alone may set nothing, which LaTeX
--- can't break a line after, so it opens as a line.
---@param content kast.Inlines
---@return kast.Inlines
local function paragraph(content)
  if not sets_text(content) then
    return content
  end
  for _, el in ipairs(content) do
    if el.t ~= "RawInline" and el.t ~= "Space" and el.t ~= "SoftBreak" then
      return content
    end
  end
  local out = pandoc.Inlines({ latex.line_opener() })
  out:extend(content)
  return out
end

--- Adds a run of inlines, a line of its own when it `sets` one.
---@alias AddRun fun(run: kast.Inlines, sets: boolean)

--- Reads blocks as lines, and says whether they set any.
---@alias ReadLines fun(blocks: kast.Block[]): kast.Inlines, boolean

--- Add the lines `block` sets.
---@param block kast.Block  none NOT_LINES names
---@param read ReadLines
---@param add AddRun
local function add_block(block, read, add)
  local kind = block.t
  if kind == "RawBlock" then
    ---@cast block kast.RawBlock
    add(pandoc.Inlines({ latex.raw_inline(block) }), false)
  elseif kind == "Div" then
    ---@cast block kast.Div
    add(read(block.content))
  elseif kind == "BlockQuote" then
    ---@cast block kast.BlockQuote
    add(read(block.content))
  elseif kind == "Figure" then
    ---@cast block kast.Figure
    add(read(inspect.figure_blocks(block)))
  elseif kind == "LineBlock" then
    ---@cast block kast.LineBlock
    for _, line in ipairs(block.content) do
      add(line, sets_text(line))
    end
  elseif LISTS[kind] then
    ---@cast block kast.BulletList
    add(read(M.items(block)))
  else
    ---@cast block kast.Para
    add(paragraph(block.content), sets_text(block.content))
  end
end

--- `blocks` read as lines, a line break between two: a paragraph, a heading, a
--- line block's line and a list's item each take one, an ordered item keeping
--- its marker, on a line ahead of anything but a paragraph. A raw block stays
--- where it stood and takes no line, as a comment or a handler's markup sets
--- nothing. What NOT_LINES names is left out.
---@param blocks kast.Block[]
---@return kast.Inlines lines
---@return string[] left  what was left out, each kind once, in order
function M.lines(blocks)
  local left, leave = M.left_out()

  ---@type ReadLines
  local function read(from)
    local out = pandoc.Inlines({})
    local begun = false

    ---@type AddRun
    local function add(run, sets)
      if sets and begun then
        out:insert(pandoc.LineBreak())
      end
      out:extend(run)
      begun = begun or sets
    end

    for _, block in ipairs(from) do
      if NOT_LINES[block.t] then
        leave(NOT_A_LINE[block.t])
      else
        add_block(block, read, add)
      end
    end
    return out, begun
  end

  local lines = read(blocks)
  return lines, left
end

return M
