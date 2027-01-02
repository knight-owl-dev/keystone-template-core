-- shortcuts/mixins.lua — Shortcuts that join another on one element
--
-- A mix-in only styles text, so an element can name it beside another shortcut.
-- Where its element goes depends on what it joins:
--   • beside a shortcut, around it: `::: {.align .uppercase}` becomes an
--     uppercase div around an align div, as if the author had nested them
--   • on a heading, around its text, since nothing can go around a heading
--   • beside a shortcut like `set`, whose content prints in a running head,
--     around the content, or the head would lose the style
--   • alone on a div or a span, nowhere: it is the element's own shortcut
--
-- This file decides; templates.lua, names.lua, compile.lua and expand.lua ask it.

local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local ns = ks_require("handlers.namespace")

local M = {}

--- The attributes a mix-in takes without declaring them: the text's language and
--- direction, which Pandoc's writers read from the element. They come as a pair,
--- though `dir` stops a PDF, as it does on any element, until Keystone sets
--- right-to-left text there.
---@type table<string, true>
M.PASSES = { lang = true, dir = true }

--- Whether definition `def` can be used as a div and as a span. A mix-in goes
--- around either, so it needs both. A definition that lists no forms has its
--- parent's.
---@param def Definition
---@return boolean
local function goes_around_either(def)
  local listed = def.forms and collections.set_of(def.forms)
  for _, form in ipairs(forms.TEMPLATED) do
    if listed and not listed[form] then
      return false
    end
  end
  return true
end

--- Which shortcuts are mix-ins. A shortcut is one when its class leads, directly
--- or through other shortcuts, to a handler with the `mixin` trait. None of them
--- may have a template or an interface, take only divs or only spans, or add a class
--- that isn't a mix-in.
---@param src Source
---@param handlers table<string, HandlerContract>
---@return table<string, true>
function M.of(src, handlers)
  local known = {}
  --- Whether `name` is a mix-in. It counts as none until its class is followed to
  --- the end, so shortcuts that lead back to each other are none; resolve refuses
  --- those.
  ---@param name string
  ---@return boolean
  local function is_mixin(name)
    if known[name] ~= nil then
      return known[name]
    end
    known[name] = false
    local def = src.defs[name]
    if not def or def.interface or def.body or def.span or not goes_around_either(def) then
      return false
    end
    for _, class in ipairs(def.classes or {}) do
      if not is_mixin(class) then
        return false
      end
    end
    local class = def.class
    if ns.is_reserved(class) then
      local handler = handlers[ns.canonical(class)]
      known[name] = handler ~= nil and handler.mixin
    else
      known[name] = is_mixin(class)
    end
    return known[name]
  end

  local out = {}
  for name in pairs(src.defs) do
    out[name] = is_mixin(name) or nil
  end
  return out
end

--- Splits the shortcuts an element names into its own and the mix-ins that join
--- it. Mix-ins come back each once and in name order, so the order an author
--- writes them in changes nothing. An element naming mix-ins alone takes the first
--- as its own shortcut, except a heading, which mix-ins only join. More than one
--- shortcut of its own is the caller's to refuse.
---@param named string[]  the shortcuts, in class order
---@param form Form
---@param joins table<string, true>  the mix-ins
---@return string[] shortcuts
---@return string[] around
function M.part(named, form, joins)
  local shortcuts, mixins = {}, {}
  for _, name in ipairs(named) do
    if joins[name] then
      mixins[name] = true
    else
      shortcuts[#shortcuts + 1] = name
    end
  end
  local around = collections.sorted_keys(mixins)
  if #shortcuts == 0 and form ~= "heading" then
    shortcuts[1] = table.remove(around, 1)
  end
  return shortcuts, around
end

--- An element's first class, mix-ins aside, so writing one before the shortcut
--- changes nothing. Of mix-ins alone, the first.
---@param classes string[]
---@param joins table<string, true>  the mix-ins
---@return string|nil  nil for no class
function M.leading(classes, joins)
  for _, class in ipairs(classes) do
    if not joins[class] then
      return class
    end
  end
  return classes[1]
end

--- Whether mix-ins go around an element's content instead of the element.
---@param form Form
---@param c CrossedShortcut|nil  the shortcut it expanded as; nil for none
---@return boolean
function M.within(form, c)
  return form == "heading" or (c ~= nil and c.running[form] == true)
end

--- Every mix-in an element gets, in name order: those it names (`around`), those
--- its shortcut `c` adds through `classes`, and any those add in turn. Each style
--- counts once, whatever its name: `ul` and `underline` are the same.
---@param around string[]
---@param c CrossedShortcut|nil  the shortcut it expanded as; nil for none
---@param compiled table<string, CrossedShortcut>
---@return string[]
function M.wrapping(around, c, compiled)
  local all = {}
  --- Collects `names` and the mix-ins they add.
  ---@param names string[]
  local function add(names)
    for _, name in ipairs(names) do
      if not all[name] then
        all[name] = true
        add(compiled[name].mixins)
      end
    end
  end
  add(around)
  add(c and c.mixins or {})
  local styled = c and { [c.handler] = true } or {}
  local out = {}
  for _, name in ipairs(collections.sorted_keys(all)) do
    local handler = compiled[name].handler
    if not styled[handler] then
      styled[handler] = true
      out[#out + 1] = name
    end
  end
  return out
end

return M
