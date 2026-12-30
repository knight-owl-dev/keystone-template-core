-- citation.lua — The markup a diagnostic cites an element by
--
-- An element is cited as the Markdown that opens it: its frame
-- (kast.inspect.frame) written back around the text it opens with
-- (kast.inspect.lead). Written by hand rather than by Pandoc's Markdown
-- writer, which would escape that text.
--
-- Expansion rewrites a use into its handler's element, so a diagnostic raised
-- after it would cite markup the author never wrote. Expansion stamps the use,
-- and every use of its template, with the use's citation; a diagnostic prints
-- the stamp in place of the element's own. handlers/dispatch.lua takes the stamp
-- off as it routes, before the handler sees the element, so the stamp reaches no
-- writer.
--
-- The stamp's key holds a slash, which Pandoc's Markdown reader never reads
-- into a key, so neither a manuscript nor a template can forge or collide with
-- it. It holds the lines joined by newlines, split again as they print.

local kast = ks_require("ast")
local text = ks_require("text")

local KEY = "keystone/cite"

local M = {}

-- The Attr in braces, `{#id .class key="value"}`; empty when there is none.
local function attr(frame)
  local parts = {}
  if frame.identifier ~= "" then
    parts[#parts + 1] = "#" .. frame.identifier
  end
  for _, class in ipairs(frame.classes) do
    parts[#parts + 1] = "." .. class
  end
  for _, pair in ipairs(frame.attributes) do
    parts[#parts + 1] = pair[1] .. '="' .. pair[2]:gsub('[\\"]', "\\%0") .. '"'
  end
  if #parts == 0 then
    return ""
  end
  return "{" .. table.concat(parts, " ") .. "}"
end

-- The class an Attr holds alone — no identifier, no attributes — or nil.
local function lone_class(frame)
  if frame.identifier == "" and #frame.attributes == 0 and #frame.classes == 1 then
    return frame.classes[1]
  end
end

-- The parts that aren't empty, space-separated.
local function spaced(...)
  return table.concat(text.nonempty({ ... }), " ")
end

-- The lines that open `el`: `::: {#intro .vspace size="x"}` over its lead,
-- `[lead]{.font}`, `## Title {.unlisted}`; any other element, its Attr over its
-- lead.
local function lines_of(el)
  local frame, lead = kast.inspect.frame(el), kast.inspect.lead(el)
  if frame.t == "Div" then
    -- A lone class takes the fence's shorthand, as Pandoc writes it.
    return text.nonempty({ spaced(":::", lone_class(frame) or attr(frame)), lead })
  elseif frame.t == "Span" then
    return { "[" .. lead .. "]" .. attr(frame) }
  elseif frame.t == "Header" then
    return { spaced(string.rep("#", frame.level), lead, attr(frame)) }
  end
  return text.nonempty({ attr(frame), lead })
end

-- The stamp on `el`; nil when nothing stamped it, or it carries no Attr.
local function stamp_of(el)
  return el.attributes and el.attributes[KEY]
end

--- The citation of `el` as it stands, encoded for a stamp.
---@param el kast.Attributed
---@return string
function M.capture(el)
  return table.concat(lines_of(el), "\n")
end

--- Stamp `el` with an encoded citation.
---@param el kast.Attributed
---@param citation string  from capture
function M.stamp(el, citation)
  el.attributes[KEY] = citation
end

--- Take the stamp off `el`; nil when nothing stamped it.
---@param el kast.Attributed
---@return string|nil
function M.take(el)
  local citation = stamp_of(el)
  if citation then
    el.attributes[KEY] = nil
  end
  return citation
end

--- The lines a diagnostic cites `el` by: the citation given, else the one `el`
--- is stamped with, else its own. None for the whole document, whose text would
--- cite the book's first words.
---@param el kast.Attributed|kast.Pandoc
---@param citation string|nil  an encoded citation, taken off `el` earlier
---@return string[]
function M.describe(el, citation)
  citation = citation or stamp_of(el)
  if not citation then
    return el.t and lines_of(el) or {}
  end
  return text.lines(citation)
end

return M
