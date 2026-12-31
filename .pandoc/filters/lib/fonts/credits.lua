-- fonts/credits.lua — The credits a book's fonts ask for
--
-- A font's license can ask a book that uses it to print a credit; the registry
-- holds the wording, in the font's `main.credit`. keystone.lua records what the
-- book owes in the build's state (build-state/), and whether its text has a
-- font-credits block. The font-credits handler prints the credits, or warns when
-- there is no block.
--
-- A font counts wherever the book names it, metadata included: an EPUB carries
-- the file of every font named, shown or not. A block counts only in the text,
-- which every format prints, while each prints different metadata. So one block
-- serves the whole book, and an author needs no format conditional.
--
-- A credit is read as Markdown before it goes into the state. The filters that
-- run before the handler then treat it as they do a title: babel is told its
-- language, and its quotes take the book's marks. An `@name` in it is text, as
-- a credit cites no source.
--
-- In a format that takes no fonts from the registry, the state holds no credits
-- and the book owes none.

local collections = ks_require("collections")
local kast = ks_require("ast")
local ns = ks_require("handlers.namespace")

local M = {}

--- The build's state key holding the credits.
M.KEY = "fonts.credits"

-- The class expansion writes on a font-credits block.
local BLOCK = ns.reserved("font-credits")

---@class FontCredit  a credit the book owes
---@field content kast.Inlines  the wording
---@field fonts string[]        the registry keys of the used fonts asking for it

---@class FontCredits  what the state holds under KEY
---@field owed FontCredit[]  one for each wording, in the order of the fonts' keys
---@field placed boolean     whether the book's text has a font-credits block

--- Whether `blocks` hold a font-credits block, at any depth.
---@param blocks kast.Block[]
---@return boolean
function M.has_block(blocks)
  local found = false
  kast.walk(blocks, {
    Div = function(div)
      found = found or div.classes:includes(BLOCK)
    end,
  })
  return found
end

--- The credits the used fonts ask for, one for each wording: fonts can share one.
---@param used table<string, boolean>  the used fonts' registry keys
---@param fonts table<string, table>   the registry's entries, by key
---@return FontCredit[]
local function asked(used, fonts)
  local by_text, owed = {}, {}
  for _, key in ipairs(collections.sorted_keys(used)) do
    local text = fonts[key].main.credit
    if text and not by_text[text] then
      by_text[text] = { content = kast.read_inlines(text, { citations = false }), fonts = {} }
      owed[#owed + 1] = by_text[text]
    end
    if text then
      table.insert(by_text[text].fonts, key)
    end
  end
  return owed
end

--- What the state holds for a book using the fonts `used`.
---@param used table<string, boolean>  the used fonts' registry keys
---@param fonts table<string, table>   the registry's entries, by key
---@param placed boolean               whether the book's text has a font-credits block
---@return FontCredits
function M.record(used, fonts, placed)
  return { owed = asked(used, fonts), placed = placed }
end

--- The credits recorded in the state; none in a format that takes no fonts.
---@param state BuildState
---@return FontCredit[]
local function held(state)
  local record = state[M.KEY]
  return record and record.owed or {}
end

--- The wording of each credit the book owes.
---@param state BuildState
---@return kast.Inlines[]
function M.owed(state)
  local out = {}
  for i, credit in ipairs(held(state)) do
    out[i] = credit.content
  end
  return out
end

--- The fonts whose credit the book leaves out: every one that asks for a credit
--- when the book has no block, else none.
---@param state BuildState
---@return string[]  registry keys
function M.missing(state)
  local fonts = {}
  if state[M.KEY] and state[M.KEY].placed then
    return fonts
  end
  for _, credit in ipairs(held(state)) do
    table.move(credit.fonts, 1, #credit.fonts, #fonts + 1, fonts)
  end
  return fonts
end

return M
