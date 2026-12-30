-- validation/font-size.lua — A size the registry names
--
-- A context source: the registry's size names, as written — `large` and
-- `Large` are two sizes.

local M = {}

--- The choice of the registry's sizes.
---@param context ValidationContext
---@return ChoiceOptions
function M.resolve(context)
  return { values = { table.unpack(context.fonts.sizes) } }
end

--- What a rejection says: the sizes.
---@param options ChoiceOptions
---@return Rejection
function M.describe(options)
  return { takes = "one of the sizes listed", choices = options.values }
end

return M
