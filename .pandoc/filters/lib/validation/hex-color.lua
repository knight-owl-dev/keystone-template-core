-- validation/hex-color.lua — A color as #rrggbb
--
-- Six hex digits, as LaTeX's `HTML` color model and CSS both read them.

local M = {}

--- Whether `value` is #rrggbb.
---@param value string
---@return boolean
function M.accepts(value)
  return value:match("^#%x%x%x%x%x%x$") ~= nil
end

--- What a rejection says.
---@return Rejection
function M.describe()
  return { takes = "a color written #rrggbb" }
end

return M
