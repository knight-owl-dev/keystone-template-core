-- validation/nonblank.lua — Text that isn't blank
--
-- What an attribute renders as text can't be empty when the attribute is
-- required: an empty one renders nothing where something was promised.

local text = ks_require("text")

local M = {}

--- Whether `value` holds a character other than whitespace.
---@param value string
---@return boolean
function M.accepts(value)
  return not text.blank(value)
end

--- What a rejection says.
---@return Rejection
function M.describe()
  return { takes = "text that isn't blank" }
end

return M
