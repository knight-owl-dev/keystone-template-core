-- ruled-text/breaks.lua — Where a line may break inside styled text
--
-- TeX finds a word's breaks itself (includes/ruled-text.tex). An address and code
-- break at more places, and only the document says what is one. Two steps:
--   • `readied` runs before the styles move. It marks the breaks in an address and
--     parts code at its spaces, as both look like any other text afterwards. It also
--     writes a quote's marks as text, and parts text at the spaces in it.
--   • `written` runs after, and turns each mark into a command. A command is LaTeX,
--     so an earlier one would split the text a style moves onto.

-- cspell:ignore keystonewordbreak

local kast = ks_require("ast")
local text = ks_require("text")

local M = {}

-- What marks a break inside a word until `written`: a zero-width space, Unicode's own
-- character for one.
local BREAK = "\u{200B}"
local COMMAND = "keystonewordbreak" -- includes/ruled-text.tex's

--- Text a line may break between any two letters of, as it may in an address.
---@param el kast.Str
---@return kast.Str
local function breaking_anywhere(el)
  local letters = {}
  for letter in el.text:gmatch(utf8.charpattern) do
    letters[#letters + 1] = letter
  end
  return kast.Str(table.concat(letters, BREAK))
end

--- An address as an ordinary link, for a style to go inside, its breaks marked.
---@param el kast.Inline
---@return kast.Span|nil
---@return false|nil  its text is marked
local function as_link(el)
  local link = kast.ordinary_link(el)
  if link then
    link.content = kast.walk_inlines(link.content, { Str = breaking_anywhere })
    return link, false
  end
end

--- Code as its words, each drawn whole, for a line to break between them. Code with
--- a class or an identifier stays in one: Pandoc colors a language by reading the
--- whole of it, and an identifier can be on one element only.
---@param el kast.Code
---@return kast.Inline[]|nil
---@return false|nil  each word is ready
local function in_words(el)
  local named = #el.classes > 0 or el.identifier ~= ""
  local spaced = el.text:find("^ ") or el.text:find(" $") or el.text:find("  ")
  if named or spaced then
    return nil
  end
  local out = {}
  for word in el.text:gmatch("[^ ]+") do
    if #out > 0 then
      out[#out + 1] = kast.Space()
    end
    out[#out + 1] = kast.Code(word)
  end
  return out, false
end

--- A word's text with the break command at each BREAK.
---@param el kast.Str
---@return kast.Inlines
function M.written(el)
  local parts = {}
  for i, part in ipairs(text.split(el.text, BREAK)) do
    parts[i] = { kast.Str(part) }
  end
  return kast.join(parts, { kast.latex.command_inline(COMMAND, { args = { "" } }) })
end

-- What `readied` does to each inline.
---@type kast.Filter
local readying

--- A quote as text, for a style to draw on its marks.
---@param el kast.Quoted
---@return kast.Inlines
---@return false  what it holds is ready
local function with_marks(el)
  el.content = kast.walk_inlines(el.content, readying)
  return kast.quote_as_text(el, kast.quote_marks(el)), false
end

--- Text with its spaces as elements, for a style to draw. Pandoc's reader writes it
--- so, but a filter may not: today's date is one piece of text, "May 1, 2026".
---@param el kast.Str
---@return kast.Inlines
---@return false  each word is ready
local function parted(el)
  return kast.spaced(el.text), false
end

--- A note. Its text isn't styled, so it stays as it is.
---@param el kast.Note
---@return kast.Note
---@return false  its text is left alone
local function untouched(el)
  return el, false
end

readying = {
  traverse = "topdown",
  Str = parted,
  Link = as_link,
  Code = in_words,
  Quoted = with_marks,
  Note = untouched,
}

--- `inlines`, for a style to move inward onto: spaces, addresses, code and quotes as
--- it can draw on them.
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.readied(inlines)
  return kast.walk_inlines(inlines, readying)
end

return M
