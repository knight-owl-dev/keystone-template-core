-- notes/title-page.lua — A note on EPUB's title page: its mark, and its text apart
--
-- Pandoc's EPUB writer sets a note's text in the chapter it falls in, and the
-- title page is none: it writes the mark and drops the text. So both are
-- written here, the text for the slot includes/epub-page.xhtml has for it.
--
-- Raw markup, as metadata is also written as text, to the package's `dc:` fields
-- and the page's `<title>`, which drops it.

local kast = ks_require("ast")

local M = {}

--- The metadata key the template reads the texts from.
M.SLOT = "keystone-title-notes"

-- LaTeX's \fnsymbol, which marks a PDF's title page; doubled past the last.
local SYMBOLS = { "*", "†", "‡", "§", "¶", "‖" }

--- The `n`th note's symbol.
---@param n integer
---@return string
local function symbol(n)
  local index = (n - 1) % #SYMBOLS + 1
  local times = (n - 1) // #SYMBOLS + 1
  return SYMBOLS[index]:rep(times)
end

--- The id of the `n`th note's mark.
---@param n integer
---@return string
local function mark_id(n)
  return "title-note-ref-" .. n
end

--- The id of its text.
---@param n integer
---@return string
local function text_id(n)
  return "title-note-" .. n
end

--- The link from the `n`th note's text back to its mark.
---@param n integer
---@return kast.RawInline
local function back_link(n)
  local attributes = { { "href", "#" .. mark_id(n) }, { "role", "doc-backlink" } }
  return kast.html.element_inline("a", attributes, symbol(n))
end

--- The `n`th note's mark, linking to its text.
---@param n integer
---@return kast.RawInline
function M.mark(n)
  local attributes = {
    { "href", "#" .. text_id(n) },
    { "class", "footnote-ref" },
    { "id", mark_id(n) },
    { "epub:type", "noteref" },
    { "role", "doc-noteref" },
  }
  return kast.html.element_inline("a", attributes, symbol(n))
end

--- The `n`th note's text, opened by a link back to its mark.
---@param n integer
---@param note kast.Note
---@return kast.Blocks
function M.text(n, note)
  local back = back_link(n)
  local out = kast.Blocks({})
  local first = note.content[1]
  if first ~= nil and (first.t == "Para" or first.t == "Plain") then
    ---@cast first kast.Para|kast.Plain
    table.insert(first.content, 1, kast.Space())
    table.insert(first.content, 1, back)
  else
    out:insert(kast.Plain({ back }))
  end
  out:extend(note.content)

  local attributes = {
    { "epub:type", "footnote" },
    { "role", "doc-footnote" },
    { "id", text_id(n) },
  }
  return kast.html.wrap_blocks("aside", attributes, out)
end

--- A title page's notes as they are set apart, field by field.
---@class TitleNotes
---@field texts kast.Blocks  each note's text, in the order set
---@field count integer
local Notes = {}
Notes.__index = Notes

--- No note set apart yet.
---@return TitleNotes
function M.collection()
  return setmetatable({ texts = kast.Blocks({}), count = 0 }, Notes)
end

--- A field with each note's mark in its place, its text added to `texts`. A
--- link into the book reads as its text, in the note too: the writer resolves
--- none on this page.
---@param value kast.MetaValue|nil
---@return kast.MetaValue|nil
function Notes:set_apart(value)
  local unlinked = kast.meta.walk(value, kast.inspect.UNLINKED)
  local cleared = kast.meta.walk(unlinked, kast.inspect.UNNOTED_ALT)
  return kast.meta.walk(cleared, {
    Note = function(note)
      self.count = self.count + 1
      self.texts:extend(M.text(self.count, note))
      return M.mark(self.count)
    end,
  })
end

return M
