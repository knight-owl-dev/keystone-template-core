-- Includes ::: ifndef divs and [content]{.ifndef} spans when NONE of the
-- requested build symbols are defined; strips them otherwise. The inverse of
-- ifdef. Symbols come from the selected build configuration (publish.sh
-- resolves it into KEYSTONE_DEFINED_SYMBOLS). See README.md for usage.

local kast = ks_require("ast")
local symbols = ks_require("symbols")
local env_io = ks_require("env-io")

-- The active symbol set is stable for the whole build — resolve it once.
local defined = symbols.parse(env_io.optional_env("KEYSTONE_DEFINED_SYMBOLS") or "")

--- Keep (unwrap — content preserved, wrapper stripped) when no requested
--- symbol is defined; otherwise drop the content entirely.
---@param el kast.Div|kast.Span  an ifndef Div or Span
---@return kast.Blocks|kast.Inlines|kast.Removed  its content, or kast.Remove()
local function gate(el)
  if symbols.evaluate(el.attributes["symbol"], defined) then
    return kast.Remove()
  end
  return el.content
end

---@type Handler
return {
  stage = "resolve",
  div = { default = gate },
  span = { default = gate },
  required_attributes = { "symbol" },
  domain = { symbol = "symbols" },
}
