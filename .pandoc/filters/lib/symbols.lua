-- symbols.lua — Build-symbol set parsing and ifdef/ifndef evaluation
--
-- publish.sh resolves the selected build configuration into a flat,
-- whitespace-separated symbol set and exports it as KEYSTONE_DEFINED_SYMBOLS.
-- The ifdef/ifndef handlers consume that set through this module.
--
-- "Defined" follows C #ifdef semantics: a symbol absent from the set is simply
-- false — there is no separate "declared" vocabulary at the symbol level, so a
-- typo just gates to nothing.

local text = ks_require("text")

local lib = {}

--- The symbols in `str`, in order. The single place that knows symbols are
--- whitespace-separated: the defined set, an element's `symbol=` attribute and
--- the validator judging one are the same shape, so they tokenize through here
--- to stay in lockstep. nil-safe: iterates nothing for a nil/empty string.
---@param str string|nil
---@return fun(): string|nil  an iterator over the symbols
function lib.each(str)
  return (str or ""):gmatch("%S+")
end

--- Parse a whitespace-separated symbol string into a membership set.
---@param str string|nil  e.g. "latex personal drafts" (nil/empty → empty set)
---@return table<string, true>  each symbol, as a key
function lib.parse(str)
  local set = {}
  for sym in lib.each(str) do
    set[sym] = true
  end
  return set
end

--- Evaluate an element's `symbol=` attribute against the defined set.
--- Multiple symbols are OR-combined: true when ANY of them is defined. The
--- `symbols` rule refuses a blank one, so one reaching here is an
--- internal-invariant bug: keeping the content would leak what was meant to be
--- excluded, and dropping it would lose what was meant to be kept.
---@param symbol_attr string  the element's `symbol` attribute value
---@param defined table<string, true>  membership set from parse()
---@return boolean
function lib.evaluate(symbol_attr, defined)
  if text.blank(symbol_attr) then
    error("symbols.evaluate: a blank symbol attribute", 2)
  end
  for sym in lib.each(symbol_attr) do
    if defined[sym] then
      return true
    end
  end
  return false
end

return lib
