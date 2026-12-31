-- validation/context.lua — The per-book data a validator's source reads
--
-- The compile builds it once and resolves each source an entry reaches into
-- the compiled table, so expansion reads neither the registry nor the
-- environment. At image build neither the user fonts nor the marks are set:
-- the context holds the bundled fonts and no marks.

local collections = ks_require("collections")
local font_registry = ks_require("fonts.registry")
local marks = ks_require("marks.declarations")

local M = {}

---@class ValidationContext  the per-book data a context source reads
---@field fonts { names: string[], sizes: string[], fold: string }  the registry's fonts, size names and name fold
---@field marks string[]                   the marks pandoc.yaml declares

--- The context for this book: the registry's fonts, sorted, their size names
--- and fold, and the declared marks.
---@return ValidationContext
function M.build()
  local sizes = {}
  for _, size in ipairs(font_registry.sizes) do
    sizes[#sizes + 1] = size.name
  end
  local declared = marks.names()
  return {
    fonts = { names = collections.sorted_keys(font_registry.fonts), sizes = sizes, fold = font_registry.fold },
    marks = declared,
  }
end

return M
