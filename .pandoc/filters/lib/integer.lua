-- integer.lua — An integer written in decimal digits
--
-- The grammar: digits, a minus sign allowed, nothing around them, and no more
-- than a Lua integer holds. Lua's tonumber reads more — `2.0`, `0x2`, ` 2` —
-- and past that bound turns digits into a float a handler can't count with.
--
-- The one owner of the grammar: the integer validator judges a value by it,
-- and a handler reading an integer reads it through it, so a value the
-- validator accepts is one the handler can read.

local M = {}

--- `raw` as an integer, or nil for what the grammar refuses.
---@param raw string
---@return integer|nil
function M.parse(raw)
  if not raw:match("^%-?%d+$") then
    return nil
  end
  return math.tointeger(tonumber(raw))
end

return M
