-- shortcuts/compile.lua — What expansion reads of each shortcut
--
-- A stage of the shortcuts compiler. Per resolved shortcut it builds
-- what expansion reads at a use: per form, its templates from the inside out,
-- each tagged as the filter decodes it, with its routes and slot; the entries
-- with nowhere to go there; the entries a use must supply; and what each entry
-- accepts, as accepts derived it. It judges nothing: what a definition gets
-- wrong is judge's to find and check's to report.

local binds = ks_require("shortcuts.bind")
local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local kast = ks_require("ast")
local mixins = ks_require("shortcuts.mixins")
local ns = ks_require("handlers.namespace")
local templates = ks_require("shortcuts.templates")

local M = {}

---@class Entry  compile's additions to resolve's Entry
---@field accepts table<Form, Validator[]>  per form, every validator its value reaches; empty: any text
---@field vital table<Form, boolean>        per form, its derivation's `vital`
---@field stands table<Form, Stands>  per form, its derivation's `stands`

---@alias ContentRefusal "slot"|"handler"  what has no place for content: the innermost template, or the handler

---@class Compiled  a shortcut as expansion reads it
---@field name string
---@field handler string                   expansion writes ks-<handler>
---@field renders table<Form, boolean>
---@field classes string[]                 native classes beside ks-<handler>
---@field mixin boolean                    whether it joins another shortcut on one element
---@field mixins string[]                  the mix-ins it adds around the element
---@field running table<Form, true>        the forms whose content prints apart from the element
---@field passes table<Form, table<string, true>>   per form, the attributes it takes without an entry
---@field takes_content boolean             whether its handler does
---@field refuses table<TemplatedForm, ContentRefusal>   per form refusing content, what has no place for it
---@field entries table<string, Entry>
---@field outer string[]                   entry names routed to the outer element
---@field layers table<TemplatedForm, CompiledLayer[]>   per form with a template, in resolve's order
---@field nowhere table<Form, table<string, true>>   per form, the entries routed to an element it hasn't
---@field requires table<Form, string[]>   per form, the entries a use must supply

---@class CompiledLayer: Layer  resolve's layer, as expansion fills it
---@field tagged string                    the template, its slot tagged, as Pandoc's JSON
---@field routes table<string, string[]>   element key → entry names
---@field slot integer|nil                 the slot's index; absent: it refuses content

---@class CompileContext  what every shortcut's compile reads, and the tagged templates they share
---@field resolved table<string, Resolved>
---@field facts table<TemplatedForm, table<string, TemplateFacts>>
---@field names Names
---@field handlers table<string, HandlerContract>
---@field derived Derivations
---@field tagged table<TemplatedForm, table<string, table<integer, string>>>   per template and slot (0: none),
---                                        its tagged JSON

--- A template's slot, never an element a bind fills or one inside it: with
--- `content`, the first element of its form keyed `content`; without, the first
--- empty one `holds(i)` admits.
---@param template TemplateFacts
---@param content string|nil  the element key a definition names its slot
---@param holds fun(i: integer): boolean
---@param fills fun(key: string|nil): boolean  whether a bind fills the elements keyed so
---@return integer|nil
local function slot_of(template, content, holds, fills)
  -- The last element inside those a bind fills, so far.
  local covered = 0
  for i, el in ipairs(template.elements) do
    if fills(el.key) then
      covered = math.max(covered, el.last)
    end
    if el.form == template.form and i > covered then
      if content == nil then
        if el.empty and holds(i) then
          return i
        end
      elseif el.key == content then
        return i
      end
    end
  end
  return nil
end

--- Whether a bind fills the element `routes` reach.
---@param routes string[]|nil  the entries routed to it
---@param entries table<string, Entry>
---@return boolean
local function filled(routes, entries)
  for _, name in ipairs(routes or {}) do
    if entries[name].attr == forms.CONTENT then
      return true
    end
  end
  return false
end

--- Whether each element of the `form` template `markdown` can hold content: one
--- naming a shortcut whose handler takes none can't.
---@param ctx CompileContext
---@param form TemplatedForm
---@param markdown string
---@return fun(i: integer): boolean
local function holder(ctx, form, markdown)
  local uses = ctx.names.uses[form][markdown]
  return function(i)
    local named = uses[i]
    if #named ~= 1 then
      return true
    end
    local n = ctx.resolved[named[1]]
    return not n or ctx.handlers[n.handler].takes_content
  end
end

--- The routes into a layer's keys: per key its template carries, the entries
--- routed there in name order.
---@param layer Layer
---@param template TemplateFacts
---@param entries table<string, Entry>
---@return table<string, string[]>  element key → entry names
local function routes_of(layer, template, entries)
  local keys, routes = templates.keys(template), {}
  for _, name in ipairs(collections.sorted_keys(entries)) do
    local entry = entries[name]
    if entry.layer == layer.def and keys[entry.target] then
      table.insert(collections.table_at(routes, entry.target), name)
    end
  end
  return routes
end

--- The slot of `layer`'s template, by the binds of the definition that wrote it:
--- a child may take one of them over, and its parent's slot is already chosen.
---@param ctx CompileContext
---@param form TemplatedForm
---@param layer Layer
---@param template TemplateFacts
---@return integer|nil
local function slot_in(ctx, form, layer, template)
  local entries = ctx.resolved[layer.def].entries
  local routes = routes_of(layer, template, entries)
  local holds = holder(ctx, form, layer.markdown)
  return slot_of(template, layer.content, holds, function(key)
    return key ~= nil and filled(routes[key], entries)
  end)
end

local SLOT = ns.tag("slot")

--- `template` as expansion takes it, in Pandoc's JSON: each element named by the
--- key a bind finds it by; its slot element, if any, tagged ks-slot; a body's
--- blocks, a span's one paragraph's inlines. Each (template, slot) pair once:
--- shortcuts sharing one share its text.
---@param ctx CompileContext
---@param form TemplatedForm
---@param template TemplateFacts
---@param slot integer|nil
---@return string
local function tagged(ctx, form, template, slot)
  -- No slot keys as 0: an element's index counts from 1.
  local by_slot = collections.table_at(ctx.tagged[form], template.markdown)
  local key = slot or 0
  if by_slot[key] == nil then
    local blocks = templates.walk(kast.from_json(template.parsed, "blocks"), function(el, i)
      el.attributes[binds.NAME] = template.elements[i].key
      if i == slot then
        el.classes[#el.classes + 1] = SLOT
      end
      return el
    end)
    by_slot[key] = kast.to_json(forms.content(form, blocks))
  end
  return by_slot[key]
end

--- Each of `r`'s layers, its routes, slot and tagged template, recorded in `c`.
---@param ctx CompileContext
---@param r Resolved
---@param c Compiled  `r`, compiling
local function layered(ctx, r, c)
  for form, layers in pairs(r.layers) do
    c.layers[form] = {}
    for i, layer in ipairs(layers) do
      local template = ctx.facts[form][layer.markdown]
      local routes = routes_of(layer, template, r.entries)
      local slot = slot_in(ctx, form, layer, template)
      c.layers[form][i] = {
        def = layer.def,
        markdown = layer.markdown,
        origin = layer.origin,
        content = layer.content,
        routes = routes,
        slot = slot,
        tagged = tagged(ctx, form, template, slot),
      }
    end
  end
end

--- Per form that refuses content, what has no place for it, recorded in `c`:
--- its innermost template, with no slot, or, with no template, its handler.
---@param c Compiled  compiling, its layers built
local function refusing(c)
  for _, form in ipairs(forms.TEMPLATED) do
    local innermost = c.layers[form] and c.layers[form][1]
    if innermost then
      c.refuses[form] = innermost.slot == nil and "slot" or nil
    elseif not c.takes_content then
      c.refuses[form] = "handler"
    end
  end
end

--- The entries of `r` whose value lands nowhere in `form`, as a set.
---@param ctx CompileContext
---@param r Resolved
---@param form Form
---@return table<string, true>
local function stranded(ctx, r, form)
  local out = {}
  for name in pairs(r.entries) do
    if not ctx.derived.entries[r.name][name][form].lands then
      out[name] = true
    end
  end
  return out
end

--- The entries a use in `form` must supply: required, with no default, and
--- none the form keeps or has nowhere to put.
---@param entries table<string, Entry>
---@param form Form
---@param nowhere table<string, true>
---@return string[]  sorted
local function requires(entries, form, nowhere)
  local out = {}
  for name, entry in pairs(entries) do
    if entry.required and entry.default == nil and not forms.keeps(form, name) and not nowhere[name] then
      out[#out + 1] = name
    end
  end
  table.sort(out)
  return out
end

--- Per form `c` renders, the entries with nowhere to go and those a use must
--- supply, recorded in `c`.
---@param ctx CompileContext
---@param r Resolved
---@param c Compiled  `r`, compiling
local function handing(ctx, r, c)
  for _, form in ipairs(forms.ALL) do
    if c.renders[form] then
      c.nowhere[form] = stranded(ctx, r, form)
      c.requires[form] = requires(r.entries, form, c.nowhere[form])
    end
  end
end

--- Each entry's validators and vitality per form `c` renders, as accepts
--- derived them, recorded on the entry for expansion.
---@param ctx CompileContext
---@param r Resolved
---@param c Compiled  `r`, compiling
local function accepting(ctx, r, c)
  for name, e in pairs(r.entries) do
    local derived = ctx.derived.entries[r.name][name]
    e.accepts, e.vital, e.stands = {}, {}, {}
    for _, form in ipairs(forms.ALL) do
      local d = c.renders[form] and derived[form]
      if d then
        e.accepts[form], e.vital[form], e.stands[form] = d.accepts, d.vital, d.stands
      end
    end
  end
end

--- Splits the classes a shortcut adds into Pandoc's own, which go on the element,
--- and mix-ins, which go around it.
---@param classes string[]
---@param joins table<string, true>  as Names.mixins
---@return string[] native
---@return string[] around
local function parted(classes, joins)
  local native, around = {}, {}
  for _, class in ipairs(classes) do
    table.insert(joins[class] and around or native, class)
  end
  return native, around
end

--- The attributes a use may write that no entry declares, per form. They stay on
--- the element, for the engine or Pandoc to read.
---@param is_mixin boolean
---@return table<Form, table<string, true>>
local function passing(is_mixin)
  local out = {}
  for _, form in ipairs(forms.ALL) do
    out[form] = collections.deep_copy(forms.passes(form))
    for attr in pairs(is_mixin and mixins.PASSES or {}) do
      out[form][attr] = true
    end
  end
  return out
end

--- Resolved shortcut `r` compiled: what expansion reads at a use.
---@param ctx CompileContext
---@param r Resolved
---@return Compiled
local function compile(ctx, r)
  local outer = {}
  for _, name in ipairs(collections.sorted_keys(r.entries)) do
    if r.entries[name].target == "class" then
      outer[#outer + 1] = name
    end
  end
  local native, around = parted(r.classes, ctx.names.mixins)
  local is_mixin = ctx.names.mixins[r.name] == true
  local c = {
    name = r.name,
    handler = r.handler,
    renders = r.forms,
    classes = native,
    mixin = is_mixin,
    mixins = around,
    running = ctx.handlers[r.handler].running,
    passes = passing(is_mixin),
    takes_content = ctx.handlers[r.handler].takes_content,
    entries = r.entries,
    outer = outer,
    layers = {},
    refuses = {},
    nowhere = {},
    requires = {},
  }
  layered(ctx, r, c)
  refusing(c)
  handing(ctx, r, c)
  accepting(ctx, r, c)
  return c
end

--- Every resolved shortcut compiled: what expansion reads at a use.
---@param resolved table<string, Resolved>
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param names Names
---@param handlers table<string, HandlerContract>
---@param derived Derivations  as accepts derived them
---@return table<string, Compiled>
function M.all(resolved, facts, names, handlers, derived)
  local ctx = {
    resolved = resolved,
    facts = facts,
    names = names,
    handlers = handlers,
    derived = derived,
    tagged = forms.each(),
  }
  local out = {}
  for name, r in pairs(resolved) do
    out[name] = compile(ctx, r)
  end
  return out
end

return M
