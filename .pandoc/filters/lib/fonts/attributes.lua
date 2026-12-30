-- fonts/attributes.lua — The handler attributes carrying a font family
--
-- A handler attribute carries a font family when its domain names the
-- font-family source: "family" on .font, "font-family" on .dropcap. A
-- contributor to the build's state (build-state.compose): the compile derives
-- them from the handlers, and the filters collecting used fonts read them back
-- — font-scan.lua in the EPUB expand pass, keystone.lua for @font-face.
--
-- A forker's handler whose domain names the source is found with no edit here.

local build_state = ks_require("build-state")
local collections = ks_require("collections")
local ns = ks_require("handlers.namespace")

local M = {}

--- The build's state key holding these attributes.
M.KEY = "fonts.attributes"

--- Per handler, the attributes whose domain names the font-family source.
---@param inputs StateInputs
---@return table<string, string[]>
function M.derive(inputs)
  local out = {}
  for name, contract in collections.sorted_pairs(inputs.handlers) do
    for attr, declaration in collections.sorted_pairs(contract.domain) do
      if declaration == "font-family" then
        table.insert(collections.table_at(out, name), attr)
      end
    end
  end
  return out
end

--- A pass handing `receive` the attributes from the build's state, ahead of a
--- filter walking the elements.
---@param receive fun(attributes: table<string, string[]>)
---@return table  a filter
function M.reader(receive)
  return build_state.reader(function(state)
    local attributes = state[M.KEY]
    if attributes == nil then
      error("fonts.attributes: the build's state carries no " .. M.KEY, 0)
    end
    receive(attributes)
  end)
end

--- The font family a Div or Span names through its handler's attribute. A class
--- is read as its handler, ks- prefix or not: both consumers see expanded
--- elements.
---@param el kast.Div|kast.Span  a Div or Span
---@param attributes table<string, string[]>  per handler, the attributes carrying a font family
---@return string|nil  the family, or nil when it names none
function M.family_value(el, attributes)
  for _, cls in ipairs(el.classes) do
    local carrying = attributes[ns.canonical(cls)]
    if carrying then
      for _, attr in ipairs(carrying) do
        if el.attributes[attr] then
          return el.attributes[attr]
        end
      end
    end
  end
  return nil
end

--- A filter's passes: the reader, then `filter` with its Div and Span handing
--- `on_family` each font family an element names.
---@param on_family fun(family: string)
---@param filter table  the filter's own functions; a Div or Span among them raises, as it would replace the font scan
---@return table[]
function M.passes(on_family, filter)
  local attributes
  --- Hands `on_family` the font family `el` names, if any.
  ---@param el kast.Div|kast.Span  a Div or Span
  local function visit(el)
    local family = M.family_value(el, attributes)
    if family then
      on_family(family)
    end
  end
  local main = { Div = visit, Span = visit }
  for name, fn in pairs(filter) do
    if main[name] then
      error("fonts.attributes: the filter's " .. name .. " would replace the font scan", 2)
    end
    main[name] = fn
  end
  return { M.reader(function(given)
    attributes = given
  end), main }
end

return M
