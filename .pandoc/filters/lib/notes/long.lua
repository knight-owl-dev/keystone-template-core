-- notes/long.lua — Small capitals, links and subscripts parted around a note
--
-- \textsc and \href stop at a second paragraph, so each ends ahead of a note that
-- is longer than one, and goes on after it. A subscript is a box, which loses any
-- note, so it ends ahead of each. Pandoc's writer parts emphasis, bold,
-- underline and strikeout around a longer note (raiseBigNotes in its
-- Writers/LaTeX.hs).
--
-- For a PDF, ahead of the handlers: what one has rendered can be raw LaTeX.

local kast = ks_require("ast")

local M = {}

--- Whether an inline is a note.
---@param el kast.Inline
---@return boolean
local function is_note(el)
  return el.t == "Note"
end

--- Whether an inline is a note longer than a paragraph: more than one, or a
--- block that is none.
---@param el kast.Inline
---@return boolean
function M.is_long(el)
  if not is_note(el) then
    return false
  end
  ---@cast el kast.Note
  local first = el.content[1]
  local paragraph = first == nil or first.t == "Para" or first.t == "Plain"
  return #el.content > 1 or not paragraph
end

--- An element's content with each run around the notes it can't hold replaced by
--- `set(run)`; nil when it holds none, so the element stays as it is.
---@param el kast.SmallCaps|kast.Link|kast.Subscript
---@param cant_hold fun(el: kast.Inline): boolean
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return kast.Inlines|nil
local function set_around(el, cant_hold, set)
  if not kast.inspect.holds(el, cant_hold) then
    return nil
  end
  return kast.walk_inlines(el.content, kast.setting_around(cant_hold, set))
end

--- A subscript, parted around its notes.
---@param subscript kast.Subscript
---@return kast.Inlines|nil
local function part_subscript(subscript)
  return set_around(subscript, is_note, function(run)
    return { kast.Subscript(run) }
  end)
end

--- Small capitals, parted around their long notes.
---@param caps kast.SmallCaps
---@return kast.Inlines|nil
local function part_small_caps(caps)
  return set_around(caps, M.is_long, function(run)
    return { kast.SmallCaps(run) }
  end)
end

--- A link, parted around its long notes. The first part keeps its identifier; a
--- link holding nothing else leaves it ahead of the note.
---@param link kast.Link
---@return kast.Inlines|nil
local function part_link(link)
  local identifier = link.identifier
  local parts = set_around(link, M.is_long, function(run)
    local attr = kast.Attr(identifier, link.classes, link.attributes)
    identifier = ""
    return { kast.Link(run, link.target, link.title, attr) }
  end)
  if parts ~= nil and identifier ~= "" then
    table.insert(parts, 1, kast.Span({}, kast.Attr(identifier)))
  end
  return parts
end

--- The filter that parts them.
M.PARTING = {
  Subscript = part_subscript,
  SmallCaps = part_small_caps,
  Link = part_link,
}

return M
