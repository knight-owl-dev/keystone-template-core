-- validation/integer.lua — An integer within bounds
--
-- The grammar is lib/integer.lua's. Bounds cross as text; a bound is read as a
-- number when a value is judged.

local collections = ks_require("collections")
local grammar = ks_require("integer")

local M = {}

---@class IntegerOptions  an integer's bounds, as text
---@field min string|nil
---@field max string|nil

--- What its options take, as a sentence's clause.
---@return string
function M.options_take()
  return "min and max are integers, min no greater than max"
end

local BOUNDS = { "min", "max" }

--- A bound as text: an integer written in digits, or a Lua integer; nil for
--- anything else.
---@param bound any  as declared
---@return string|nil
local function as_text(bound)
  if math.type(bound) == "integer" then
    return tostring(bound)
  end
  if type(bound) == "string" and grammar.parse(bound) then
    return bound
  end
  return nil
end

--- What its options break: a key other than `min` and `max`, a bound that
--- isn't an integer, `min` above `max`.
---@param options table<string, any>  as declared
---@return ShapeRefusal[]
function M.check(options)
  local out = {}
  for key in collections.sorted_pairs(options) do
    if key ~= "min" and key ~= "max" then
      out[#out + 1] = { id = "option", at = { key } }
    end
  end
  for _, key in ipairs(BOUNDS) do
    if options[key] ~= nil and not as_text(options[key]) then
      out[#out + 1] = { id = "option_value", at = { key } }
    end
  end
  local min, max = as_text(options.min), as_text(options.max)
  if min and max and tonumber(min) > tonumber(max) then
    out[#out + 1] = { id = "option_value", at = { "min" } }
  end
  return out
end

--- Its options as text.
---@param options table<string, any>  checked
---@return IntegerOptions
function M.parse(options)
  return { min = as_text(options.min), max = as_text(options.max) }
end

--- Whether `value` is an integer within the bounds.
---@param value string
---@param options IntegerOptions
---@return boolean
function M.accepts(value, options)
  local n = grammar.parse(value)
  if n == nil then
    return false
  end
  return (options.min == nil or n >= tonumber(options.min)) and (options.max == nil or n <= tonumber(options.max))
end

--- Whether `inner`'s bounds lie within `outer`'s: a bound outer sets, inner
--- sets no wider.
---@param inner IntegerOptions
---@param outer IntegerOptions
---@return boolean
function M.within(inner, outer)
  if outer.min and (inner.min == nil or tonumber(inner.min) < tonumber(outer.min)) then
    return false
  end
  if outer.max and (inner.max == nil or tonumber(inner.max) > tonumber(outer.max)) then
    return false
  end
  return true
end

--- What a rejection says: the integer and its bounds.
---@param options IntegerOptions
---@return Rejection
function M.describe(options)
  local takes = "an integer"
  if options.min and options.max then
    takes = "an integer from " .. options.min .. " to " .. options.max
  elseif options.min then
    takes = "an integer of at least " .. options.min
  elseif options.max then
    takes = "an integer of at most " .. options.max
  end
  return { takes = takes }
end

return M
