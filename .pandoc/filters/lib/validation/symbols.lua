-- validation/symbols.lua — One or more build symbols
--
-- Tokenized by lib/symbols.lua, so a value this accepts is one the handler
-- evaluates.

local symbols = ks_require("symbols")

local M = {}

--- Whether `value` names a symbol.
---@param value string
---@return boolean
function M.accepts(value)
  return symbols.each(value)() ~= nil
end

--- What a rejection says.
---@return Rejection
function M.describe()
  return { takes = "one or more symbols, separated by spaces" }
end

return M
