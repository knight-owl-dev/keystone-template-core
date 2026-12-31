-- citation/markup.lua — The Markdown that opens an element, rebuilt from what Pandoc read
--
-- An element's frame (kast.inspect.frame) written back around the text it opens
-- with (kast.inspect.lead). Written by hand rather than by Pandoc's Markdown
-- writer, which would escape that text.

local kast = ks_require("ast")
local text = ks_require("text")

local M = {}

--- The attributes, as pairs, that `left_out` isn't true of.
---@param attributes string[][]
---@param left_out fun(key: string): boolean
---@return string[][]
local function without(attributes, left_out)
  local kept = {}
  for _, pair in ipairs(attributes) do
    if not left_out(pair[1]) then
      kept[#kept + 1] = pair
    end
  end
  return kept
end

--- The Attr in braces, `{#id .class key="value"}`; empty when there is none.
---@param frame ElementFrame
---@return string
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

--- The class an Attr holds alone — no identifier, no attributes — or nil.
---@param frame ElementFrame
---@return string|nil
local function lone_class(frame)
  if frame.identifier == "" and #frame.attributes == 0 and #frame.classes == 1 then
    return frame.classes[1]
  end
end

--- The parts that aren't empty, space-separated.
---@param ... string
---@return string
local function spaced(...)
  return table.concat(text.nonempty({ ... }), " ")
end

-- The least of a lead to show. A heading's Attr can take the whole width, since
-- Pandoc makes its identifier from its text.
local LEAST = 20

--- What is left of `width` beside `around`, or LEAST.
---@param width integer
---@param around string
---@return integer
local function room(width, around)
  return math.max(width - text.columns(around), LEAST)
end

--- The quote of `el`, the lines that open it: `::: {#intro .vspace size="x"}` over its lead,
--- `[lead]{.font}`, `## Title {.unlisted}`; any other element, its Attr over its
--- lead. The lead is cut to fit `width`, or to LEAST. The Attr stays whole: this
--- quote has no line number, so an author finds the element by what the Attr
--- holds.
---@param el kast.Attributed|kast.CodeBlock
---@param left_out fun(key: string): boolean  true for an attribute the author didn't write
---@param width integer
---@return string[]
function M.quote(el, left_out, width)
  local frame, lead = kast.inspect.frame(el), kast.inspect.lead(el)
  frame.attributes = without(frame.attributes, left_out)

  local braces = attr(frame)
  if frame.t == "Span" then
    local shown = text.cut(lead, room(width, "[]" .. braces))
    return { "[" .. shown .. "]" .. braces }
  elseif frame.t == "Header" then
    local marker = string.rep("#", frame.level)
    local beside = spaced(marker, braces) .. " "
    local shown = text.cut(lead, room(width, beside))
    return { spaced(marker, shown, braces) }
  elseif frame.t == "Div" then
    -- A lone class takes the fence's shorthand, as Pandoc writes it.
    braces = spaced(":::", lone_class(frame) or braces)
  end
  return text.nonempty({ braces, text.cut(lead, width) })
end

return M
