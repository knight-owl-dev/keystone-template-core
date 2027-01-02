-- language/passages.lua — The languages of a book's passages
--
-- A passage is any element with a `lang` of its own, in the text or in metadata
-- the book prints, such as a title.

local collections = ks_require("collections")
local kast = ks_require("ast")
local language_tag = ks_require("language.tag")

local M = {}

--- Hyphenate an element's `lang`, if it has one.
---@param el table  an element that takes attributes
local function hyphenate(el)
  local lang = el.attributes["lang"]
  if lang then
    el.attributes["lang"] = language_tag.hyphenated(lang)
  end
end

--- Hyphenate every passage's `lang`, so whatever reads one finds a single form.
---@param doc kast.Pandoc
function M.hyphenate_langs(doc)
  local hyphenating = kast.changing_attributed(hyphenate)
  doc.blocks = kast.walk(doc.blocks, hyphenating)
  for key, value in collections.sorted_pairs(doc.meta) do
    doc.meta[key] = kast.meta.walk(value, hyphenating)
  end
end

return M
