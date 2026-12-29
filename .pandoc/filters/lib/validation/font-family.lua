-- validation/font-family.lua — A font the registry holds
--
-- A context source: the book's fonts, the bundled ones and those
-- fonts/fonts-registry.yaml declares, compared as the registry compares names.

local M = {}

--- The choice of the book's fonts.
---@param context ValidationContext
---@return ChoiceOptions
function M.resolve(context)
  return { values = { table.unpack(context.fonts.names) }, fold = context.fonts.fold }
end

--- What a rejection says: the book's fonts, and where fonts come from.
---@param options ChoiceOptions
---@return Rejection
function M.describe(options)
  return {
    takes = "a font the registry holds",
    choices = options.values,
    remedy = "Name a bundled font, or one fonts/fonts-registry.yaml declares.",
    see = "https://keystone.knight-owl.dev/writing/typography/#built-in-fonts",
  }
end

return M
