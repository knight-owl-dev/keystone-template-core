-- parts.lua — Where a book's parts begin and end, and what its headings take from them
--
-- A `.part` heading starts a part. The part ends at the next one, at the
-- appendices, at a heading the author marks `part="none"`, and where the body
-- does: what the engine sets after it, the notes and the bibliography, stands
-- outside. So this reads the body between shortcut expansion, which names the
-- part and appendix headings, and citeproc, which appends the bibliography.
--
-- Each function takes the body and returns it changed; settle-parts.lua picks
-- those a format needs.

local kast = ks_require("ast")
local locale = ks_require("locale")
local ns = ks_require("handlers.namespace")

local M = {}

local PART = ns.reserved("part")
local APPENDIX = ns.reserved("appendix")

-- The attribute taking a heading out of the part before it, and its one value.
local ATTRIBUTE = "part"
local NONE = "none"

-- The deepest heading HTML has; Pandoc writes a deeper one as a paragraph.
local DEEPEST = 6

--- Whether `el` starts a part. The handler refuses a deeper heading.
---@param el kast.Attributed
---@return boolean
local function starts(el)
  return el.t == "Header" and el.level == 1 and el.classes:includes(PART)
end

--- Whether `el` ends the part it comes after.
---@param el kast.Attributed
---@return boolean
local function ends(el)
  if el.t == "Header" then
    return el.attributes[ATTRIBUTE] == NONE or el.classes:includes(APPENDIX)
  end
  if el.t ~= "Div" then
    return false
  end
  ---@cast el kast.Div
  return el.classes:includes(APPENDIX) or kast.latex.is_endnotes(el)
end

--- A reader for one visit of the body in order: called with each element, it
--- says whether the element is in a part, and whether a part ended there. A
--- part's own heading is in it.
---@return fun(el: kast.Attributed): boolean, boolean
local function follow()
  local inside = false
  return function(el)
    if starts(el) then
      inside = true
    elseif inside and ends(el) then
      inside = false
      return false, true
    end
    return inside, false
  end
end

--- Whether the book has parts.
---@param blocks kast.Blocks  the body
---@return boolean
function M.divides(blocks)
  local found = false
  kast.walk(blocks, {
    Header = function(heading)
      found = found or starts(heading)
    end,
  })
  return found
end

--- What is wrong with an element's `part` attribute; nil when it has none or
--- leaves a part as it should. Only `none` means anything on a div or a span,
--- where a heading's shortcut may put it: another value is the author's own.
---@param el kast.Attributed
---@return Callout|nil
function M.problem(el)
  local value = el.attributes[ATTRIBUTE]
  local on_heading = el.t == "Header"
  if value == nil or (value ~= NONE and not on_heading) then
    return nil
  end
  if value == NONE and on_heading and el.level == 1 then
    return nil
  end
  local callout = { see = "https://keystone.knight-owl.dev/writing/manuscript/#parts" }
  if value == NONE then
    callout.problem = 'part="none" on something other than a # heading'
    callout.because = "A part groups the top-level headings, so only one of those can leave it."
    callout.remedy = "Move it to the # heading where the part ends."
  else
    callout.problem = "a heading's part can't be '" .. value .. "'"
    callout.because = "The attribute only takes a heading out of the part before it."
    callout.remedy = 'Write part="none", or .part to start a part.'
  end
  return callout
end

--- The body without the headings' `part` attributes, which no writer should
--- print.
---@param blocks kast.Blocks
---@return kast.Blocks
function M.unmark(blocks)
  return kast.walk(blocks, {
    Header = function(heading)
      heading.attributes[ATTRIBUTE] = nil
      return heading
    end,
  })
end

--- The body with `ending` where each part ends without another starting: before
--- the heading or the mark that ends it, or after the body.
---@param blocks kast.Blocks
---@param ending kast.Block
---@return kast.Blocks
function M.close(blocks, ending)
  local place = follow()
  local inside = false
  local out = kast.preorder(blocks, function(el)
    local ended
    inside, ended = place(el)
    if not ended then
      return nil
    end
    return { ending, el }, false
  end)
  if inside then
    out:insert(ending)
  end
  return out
end

--- The body with each numbered heading's number set, a part's as its label in
--- the book's language. A part takes no chapter number and restarts none, as in
--- a PDF, where a writer counting levels would number it as a chapter.
---@param blocks kast.Blocks
---@param book Locale
---@return kast.Blocks
function M.number(blocks, book)
  local parts = 0
  local counts = {}
  --- The next number at `level`: "2.1".
  ---@param level integer
  ---@return string
  local function next_at(level)
    for i = 1, level do
      counts[i] = counts[i] or 0
    end
    counts[level] = counts[level] + 1
    for i = #counts, level + 1, -1 do
      counts[i] = nil
    end
    return table.concat(counts, ".")
  end
  return kast.preorder(blocks, function(el)
    if el.t ~= "Header" or el.classes:includes("unnumbered") then
      return nil
    end
    if starts(el) then
      parts = parts + 1
      el.attributes["number"] = locale.part(book, parts)
    else
      el.attributes["number"] = next_at(el.level)
    end
    return el
  end)
end

--- The body with each part's chapters a level below it, so the contents nest.
--- Every heading below a chapter moves with them, in a part or not: a section
--- looks the same and splits the same throughout the book. The chapters of an
--- unlisted part stay beside it: below it, they would leave the contents too.
---@param blocks kast.Blocks
---@return kast.Blocks
function M.nest(blocks)
  local place = follow()
  local listed = false
  return kast.preorder(blocks, function(el)
    local inside = place(el)
    if el.t ~= "Header" then
      return nil
    end
    if starts(el) then
      listed = not el.classes:includes("unlisted")
      return nil
    end
    if el.level == 1 and not (inside and listed) then
      return nil
    end
    el.level = math.min(el.level + 1, DEEPEST)
    return el
  end)
end

return M
