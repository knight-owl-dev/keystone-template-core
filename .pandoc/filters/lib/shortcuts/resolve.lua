-- shortcuts/resolve.lua — Each shortcut with its chain resolved
--
-- A stage of the shortcuts compiler. A shortcut whose class names
-- another starts from that parent's resolved record and adds to it: its own
-- templates become a layer inside the parent's, and it keeps the parent's
-- entries but those it takes over, and its forms and classes unless it sets
-- them. In a chain, `class.X` names the parent's entry X. An entry inherits
-- `default`, `required` and its `accepts` declaration with its route; a
-- shadow's entry, from the system shortcut it overrides. Each record is a
-- function of its parent's, so the result can't depend on the order shortcuts
-- resolve in.
--
-- It refuses, where the owner wrote it, a chain that loops, an entry it can't
-- route, a form the parent doesn't render, a template for a form the shortcut
-- doesn't, and any field of an entry a layer below fixed. A shadow writes values
-- alone, schema having refused the rest, so every route here is as its system
-- shortcut wrote it. A shadow's `accepts` is held within the system's own, read
-- from the system set resolved alone, and only when a shadow writes one.

local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local ns = ks_require("handlers.namespace")
local refusal = ks_require("shortcuts.refusal")
local schema = ks_require("shortcuts.schema")
local binds = ks_require("shortcuts.bind")

local M = {}

---@alias EntryField "bind"|"default"|"required"|"const"|"accepts"

---@class Entry  an interface entry, its chain resolved
---@field target string                    "class" or a template element key
---@field attr string
---@field layer string|nil                 the definition whose templates `target` is a key of; nil for "class"
---@field default string|nil               as text; a boolean as resolve writes it, "true" or "false"
---@field required boolean
---@field const boolean|nil                `default` is fixed: no use, template or layer above sets it
---@field origin table<EntryField, Origin>   who wrote each field
---@field declaration Declaration|nil      the `accepts` its route carries, its own or inherited
---@field declarations_below { declaration: Declaration, origin: Origin }[]|nil   those below its own

---@class Resolved  a shortcut with its chain resolved
---@field name string
---@field handler string                   its terminal handler
---@field entries table<string, Entry>
---@field layers table<TemplatedForm, Layer[]>   per form it renders with a template, its own first, its furthest ancestor's last
---@field content string|nil               the element key its own definition names its slot
---@field content_origin Origin|nil
---@field forms table<Form, boolean>       the forms it renders: those it writes, else its parent's
---@field forms_origin Origin|nil          who wrote them
---@field classes string[]                 the native classes and mix-ins it adds, through chains

---@class Layer  one definition's template for a form; it fills the slot of the next
---@field def string                       the definition that wrote it
---@field markdown string                  the TemplateFacts key
---@field origin Origin
---@field content string|nil               the element key that definition names its slot

---@class ResolveContext  one definition as resolve reads it, its parent resolved
---@field src Source
---@field name string
---@field def Definition
---@field parent Resolved|nil
---@field owns fun(...: string|integer): boolean   whether the owner wrote a path below the definition
---@field flag fun(id: string, path: (string|integer)[], value?: string)   refuses a path the owner wrote
---@field as_system (fun(name: string): Resolved|nil)|false|nil   a shortcut as the system set alone resolves it; only under a shadow

---@class ResolveWritten  an interface entry as its definition writes it
---@field name string
---@field fields table<string, any>        what it writes
---@field origin fun(field: string): Origin
---@field at fun(...: string|integer): (string|integer)[]
---@field owns fun(...: string|integer): boolean

---@class ResolveBind  an entry's bind, split, with who wrote it
---@field target string                    "class" or a template element key
---@field attr string
---@field origin Origin

---@type RefusalRule[]
local RULES = {
  {
    id = "loop",
    group = "class",
    problem = "has class chains that loop",
    because = "A chain ends at a handler.",
  },
  {
    id = "unbound",
    group = "bind",
    problem = "has entries without a bind",
    because = "An entry without bind keeps the one it overrides, and these override none.",
  },
  {
    id = "unexposed",
    group = "bind",
    problem = "has class binds naming entries the parent doesn't expose",
    because = "In a chain, class.X names the parent's entry X.",
  },
  {
    id = "template",
    group = "bind",
    problem = "has chained shortcuts binding into templates not their own",
    because = "A chain reaches its parent's templates only through the entries the parent exposes.",
    remedy = "Bind class.X for the parent's entry X, or write a template of the shortcut's own.",
  },
  {
    id = "no_template",
    group = "bind",
    problem = "has binds into templates the shortcut doesn't have",
    because = "A bind other than class.X routes into the shortcut's own templates.",
  },
  {
    id = "required_reused",
    group = "bind",
    problem = "has entries named after one the parent requires",
    because = "The parent's entry leaves the interface, and nothing gives it a value.",
    remedy = "Rename them, or bind another entry to class.X, for the parent's entry X.",
  },
  {
    id = "beyond_parent",
    group = "value",
    problem = "has forms the parent doesn't render",
    because = "A shortcut takes some or all of the forms of the shortcut it builds on.",
    remedy = "Delete them, or build the shortcut on one that renders the form.",
  },
  {
    id = "form_gap",
    group = "template",
    problem = "has templates for a form the shortcut doesn't render",
    because = "A shortcut renders the forms it lists in forms, or those of the shortcut it builds on.",
    remedy = "Delete the template, add its form to forms, or build the shortcut on one that renders it.",
  },
  {
    id = "fixed",
    group = "fixed",
    problem = "has fields on entries another layer fixes",
    because = "A const holds for every chain and shadow built on it.",
    remedy = "Delete these fields.",
  },
}

--- The shortcuts on a loop of class chains, as a set.
---@param parents table<string, string>  chain edges, as Names.parents
---@return table<string, boolean>
local function looping(parents)
  local on_loop = {}
  for start in pairs(parents) do
    local step, path, at = {}, {}, start
    while at ~= nil and step[at] == nil do
      path[#path + 1] = at
      step[at] = #path
      at = parents[at]
    end
    if at ~= nil then
      for i = step[at], #path do
        on_loop[path[i]] = true
      end
    end
  end
  return on_loop
end

-- A copy, so no two records share a table a later stage could write.
local copy = collections.deep_copy

--- A default as text: it reaches an attribute, and Pandoc attributes are strings.
---@param value string|boolean|nil
---@return string|nil
local function as_text(value)
  if type(value) == "boolean" then
    return tostring(value)
  end
  return value
end

--- Entry `entry_name` of the definition `ctx` resolves, as written.
---@param ctx ResolveContext
---@param entry_name string
---@param fields table<string, any>  what the entry writes
---@return ResolveWritten
local function as_written(ctx, entry_name, fields)
  local w = { name = entry_name, fields = fields }
  --- Who wrote the entry's `field`, under this entry's name.
  ---@param field string
  ---@return Origin
  function w.origin(field)
    local o = ctx.src:origin(ctx.name, "interface", entry_name, field)
    if not o then
      error("shortcuts.resolve: " .. entry_name .. " writes no " .. field, 2)
    end
    o.entry = entry_name
    return o
  end
  --- The path to a key below the entry.
  ---@param ... string|integer
  ---@return (string|integer)[]
  function w.at(...)
    return { ctx.name, "interface", entry_name, ... }
  end
  --- Whether the owner wrote the path below the entry.
  ---@param ... string|integer
  ---@return boolean
  function w.owns(...)
    return ctx.owns("interface", entry_name, ...)
  end
  return w
end

--- An entry on parent entry `route`'s route, bound by `bind`.
---@param route Entry
---@param bind Origin
---@return Entry
local function routed_as(route, bind)
  return { origin = { bind = bind }, target = route.target, attr = route.attr, layer = route.layer }
end

--- The route an entry without bind keeps: the parent's same-name entry's.
--- Refused with none to keep.
---@param ctx ResolveContext
---@param w ResolveWritten
---@return Entry|nil  the entry, its route and bind origin set; nil when there's none to keep
---@return Entry|nil  the parent entry it keeps
---@return string|nil  its name
local function kept_route(ctx, w)
  local route = ctx.parent and ctx.parent.entries[w.name]
  if not route then
    ctx.flag("unbound", w.at())
    return nil
  end
  return routed_as(route, copy(route.origin.bind)), route, w.name
end

--- The parent's entry a chain's class bind takes over. Refused when the parent
--- exposes none by that name.
---@param ctx ResolveContext
---@param w ResolveWritten
---@param bind ResolveBind
---@return Entry|nil  the entry, its route and bind origin set; nil when the parent doesn't expose it
---@return Entry|nil  the parent entry taken over
---@return string|nil  its name
local function taken_route(ctx, w, bind)
  local route = ctx.parent.entries[bind.attr]
  if not route then
    ctx.flag("unexposed", w.at("bind"), bind.attr)
    return nil
  end
  return routed_as(route, bind.origin), route, bind.attr
end

--- Whether a definition writes a template.
---@param def Definition
---@return boolean
local function writes_template(def)
  for _, form in ipairs(forms.TEMPLATED) do
    if def[forms.key(form)] ~= nil then
      return true
    end
  end
  return false
end

--- The route entry `w` takes. Nil when it can't route: a template bind reaches
--- only the templates its own definition writes.
---@param ctx ResolveContext
---@param w ResolveWritten
---@return Entry|nil  the resolved entry with its target and bind origin
---@return Entry|nil  the parent entry whose route, default and required it inherits; nil when it routes anew
---@return string|nil  the parent entry it stands in for
local function route_of(ctx, w)
  if w.fields.bind == nil then
    return kept_route(ctx, w)
  end
  local target, attr = binds.split(w.fields.bind)
  local bind = { target = target, attr = attr, origin = w.origin("bind") }
  if ctx.parent and target == "class" then
    return taken_route(ctx, w, bind)
  end
  if target == "class" then
    return { origin = { bind = bind.origin }, target = target, attr = attr }
  end
  if not writes_template(ctx.def) then
    local inherits = ctx.parent and next(ctx.parent.layers) ~= nil
    ctx.flag(inherits and "template" or "no_template", w.at("bind"))
    return nil
  end
  return { origin = { bind = bind.origin }, target = target, attr = attr, layer = ctx.name }
end

--- The entry a layer below fixed that this one touches: the route it inherits,
--- or the parent's same-name entry, however this one binds. Nil when neither is
--- fixed.
---@param parent Resolved|nil
---@param route Entry|nil  the parent entry it inherits
---@param entry_name string
---@return Entry|nil
local function fixed_below(parent, route, entry_name)
  if route and route.const then
    return route
  end
  local same = parent and parent.entries[entry_name]
  if same and same.const then
    return same
  end
  return nil
end

--- The entry over fixed entry `below`: `below`'s value — default, required,
--- const and declaration — under `resolved`'s route when `below` is that
--- route, else `below` whole.
---@param resolved Entry  the entry, its route set
---@param below Entry     the fixed entry
---@param route Entry|nil  the parent entry it inherits
---@return Entry
local function keep_fixed(resolved, below, route)
  local kept = copy(below)
  if below ~= route then
    return kept
  end
  for _, field in ipairs({ "default", "required", "const" }) do
    resolved[field], resolved.origin[field] = kept[field], kept.origin[field]
  end
  resolved.declaration, resolved.origin.accepts = kept.declaration, kept.origin.accepts
  return resolved
end

--- An entry's declaration of what it accepts, into `resolved`: its own where it
--- writes one, else its route's. Its own keeps every declaration below it, for
--- compile to hold it within: the route's, and under a shadow the system's.
---@param ctx ResolveContext
---@param w ResolveWritten
---@param resolved Entry
---@param route Entry|nil  the parent entry it inherits
local function inherit_declaration(ctx, w, resolved, route)
  if w.fields.accepts == nil then
    if route then
      resolved.declaration, resolved.origin.accepts = route.declaration, copy(route.origin.accepts)
    end
    return
  end
  resolved.declaration, resolved.origin.accepts = w.fields.accepts, w.origin("accepts")
  local below = {}
  --- Keeps `entry`'s declaration among those below, where it has one.
  ---@param entry Entry|nil
  local function keep(entry)
    if entry and entry.declaration ~= nil then
      below[#below + 1] = { declaration = entry.declaration, origin = copy(entry.origin.accepts) }
    end
  end
  keep(route)
  if ctx.as_system and w.owns("accepts") then
    local system = ctx.as_system(ctx.name)
    keep(system and system.entries[w.name])
  end
  if #below > 0 then
    resolved.declarations_below = below
  end
end

--- An entry's const, default and required, into `resolved`: its own where it
--- sets them, else its route's. A const fixes the default and leaves the
--- entry optional.
---@param w ResolveWritten
---@param resolved Entry
---@param route Entry|nil  the parent entry it inherits
local function inherit_fields(w, resolved, route)
  local fields = w.fields
  if fields.const ~= nil then
    resolved.const, resolved.required = true, false
    resolved.default, resolved.origin.const = as_text(fields.const), w.origin("const")
    resolved.origin.default = copy(resolved.origin.const)
    return
  end
  --- Its own `field`, as `value` reads it, else the route's.
  ---@param field "default"|"required"
  ---@param value string|boolean|nil  its own, as resolved
  local function inherit(field, value)
    if fields[field] ~= nil then
      resolved[field], resolved.origin[field] = value, w.origin(field)
    elseif route then
      resolved[field], resolved.origin[field] = route[field], copy(route.origin[field])
    end
  end
  inherit("default", as_text(fields.default))
  inherit("required", fields.required)
  if resolved.required == nil then
    resolved.required = false
  end
end

--- A definition's own entry resolved, and the parent entry it stands in for; nil
--- when it can't route. A value a layer below fixed — the parent, through a
--- chain, or the system, under a shadow — takes no field the owner writes.
---@param ctx ResolveContext
---@param entry_name string
---@param fields table<string, any>  what the entry writes
---@return Entry|nil
---@return string|nil
local function entry_of(ctx, entry_name, fields)
  local w = as_written(ctx, entry_name, fields)
  local resolved, route, took = route_of(ctx, w)
  if not resolved then
    return nil
  end
  local below = fixed_below(ctx.parent, route, entry_name)
  if below or (fields.const ~= nil and not w.owns("const")) then
    for _, field in ipairs(schema.ENTRY_KEYS) do
      if fields[field] ~= nil then
        ctx.flag("fixed", w.at(field))
      end
    end
  end
  if below then
    return keep_fixed(resolved, below, route), took
  end
  inherit_declaration(ctx, w, resolved, route)
  inherit_fields(w, resolved, route)
  return resolved, took
end

--- Its forms into `r`, its own, else its parent's; refuses one the parent
--- doesn't render.
---@param ctx ResolveContext
---@param r Resolved
local function resolve_forms(ctx, r)
  local own, parent = ctx.def.forms or {}, ctx.parent
  if parent and #own == 0 then
    r.forms, r.forms_origin = copy(parent.forms), copy(parent.forms_origin)
    return
  end
  r.forms, r.forms_origin = collections.set_of(own), ctx.src:origin(ctx.name, "forms")
  for i, form in ipairs(own) do
    if parent and not parent.forms[form] then
      ctx.flag("beyond_parent", { ctx.name, "forms", i }, form)
    end
  end
end

--- Its layers into `r`: per form it renders, its own template inside its
--- parent's. Refuses a template for any other form.
---@param ctx ResolveContext
---@param r Resolved
local function stack_templates(ctx, r)
  local def, parent = ctx.def, ctx.parent
  for _, form in ipairs(forms.TEMPLATED) do
    local key = forms.key(form)
    local layers = copy(parent and parent.layers[form] or {})
    if def[key] ~= nil and not r.forms[form] then
      ctx.flag("form_gap", { ctx.name, key })
    elseif def[key] ~= nil then
      local origin = ctx.src:origin(ctx.name, key)
      table.insert(layers, 1, { def = ctx.name, markdown = def[key], origin = origin, content = def.content })
    end
    if #layers > 0 and r.forms[form] then
      r.layers[form] = layers
    end
  end
end

--- The name a parent's entry goes by once its own is reused. No use sets it:
--- Pandoc's attribute syntax writes no slash.
---@param parent string
---@param entry_name string
---@return string
local function withheld(parent, entry_name)
  return parent .. "/" .. entry_name
end

--- Its entries into `r`: the parent's it doesn't stand in for, then its own.
--- A parent's entry whose name the child reuses for another route leaves the
--- interface, and its default keeps reaching what the parent routes it to; one
--- the parent requires, with no default, is refused.
---@param ctx ResolveContext
---@param r Resolved
local function resolve_entries(ctx, r)
  local taken = {}
  local own, resolved = ctx.def.interface or {}, {}
  for _, entry_name in ipairs(collections.sorted_keys(own)) do
    local entry, took = entry_of(ctx, entry_name, own[entry_name])
    resolved[entry_name] = entry
    if took then
      taken[took] = true
    end
  end
  for entry_name, entry in pairs(ctx.parent and ctx.parent.entries or {}) do
    local reused = resolved[entry_name] ~= nil
    if not taken[entry_name] and not reused then
      r.entries[entry_name] = copy(entry)
    elseif not taken[entry_name] and entry.default ~= nil then
      r.entries[withheld(ctx.parent.name, entry_name)] = copy(entry)
    elseif not taken[entry_name] and entry.required then
      ctx.flag("required_reused", { ctx.name, "interface", entry_name, "bind" })
    end
  end
  for entry_name, entry in pairs(resolved) do
    r.entries[entry_name] = entry
  end
end

--- One shortcut's record, its parent's resolved.
---@param ctx ResolveContext
---@return Resolved
local function record(ctx)
  local parent = ctx.parent
  local r = {
    name = ctx.name,
    handler = parent and parent.handler or ns.canonical(ctx.def.class),
    entries = {},
    layers = {},
    content = ctx.def.content,
    content_origin = ctx.def.content and ctx.src:origin(ctx.name, "content"),
    classes = copy(ctx.def.classes or parent and parent.classes or {}),
  }
  resolve_forms(ctx, r)
  stack_templates(ctx, r)
  resolve_entries(ctx, r)
  return r
end

--- Resolves shortcuts of `src` on demand, each once.
---@param src Source
---@param names Names
---@param on_loop table<string, boolean>  the shortcuts on a loop, which resolve to nil
---@param flag fun(file: string, id: string, path: (string|integer)[], value?: string)   takes the owner's refusals
---@param as_system (fun(name: string): Resolved|nil)|nil   resolves the system set a shadow overrides; nil in a system compile
---@return fun(name: string): Resolved|nil  resolve
---@return table<string, Resolved>  each record resolved so far
local function resolver(src, names, on_loop, flag, as_system)
  local out = {}
  --- Shortcut `name`'s record, resolving its parent first; nil on or chained into a loop.
  ---@param name string
  ---@return Resolved|nil
  local function resolve(name)
    if out[name] ~= nil or on_loop[name] then
      return out[name]
    end
    local parent_name = names.parents[name]
    local parent = parent_name and resolve(parent_name)
    -- Chained into a loop, refused above.
    if parent_name and not parent then
      return nil
    end
    out[name] = record({
      src = src,
      name = name,
      def = src.defs[name],
      parent = parent,
      --- Whether the owner wrote the path below `name`.
      ---@param ... string|integer
      ---@return boolean
      owns = function(...)
        return src:owns(name, ...)
      end,
      --- Refuses the path where the owner wrote it, in the file it wrote `name` in.
      ---@param id string
      ---@param path (string|integer)[]
      ---@param value string|nil
      flag = function(id, path, value)
        if src:owns(name, table.unpack(path, 2)) then
          flag(src:file(name), id, path, value)
        end
      end,
      as_system = not src:owns(name) and as_system,
    })
    return out[name]
  end
  return resolve, out
end

--- The template definition `def` wrote for `form`, among `r`'s layers.
---@param r Resolved
---@param form Form
---@param def string|nil
---@return Layer|nil
function M.layer_of(r, form, def)
  for _, layer in ipairs(r.layers[form] or {}) do
    if layer.def == def then
      return layer
    end
  end
  return nil
end

--- Every shortcut resolved through its chain; refuses, all at once, the owner's
--- loops, the entries it can't route, and the forms and templates nothing renders.
---@param src Source
---@param names Names
---@return table<string, Resolved>  per shortcut; none on a loop
function M.all(src, names)
  local found = refusal.collector(RULES)

  local on_loop = looping(names.parents)
  for _, name in ipairs(collections.sorted_keys(on_loop)) do
    if src:owns(name, "class") then
      found.flag(src:file(name), "loop", { name, "class" }, src.defs[name].class)
    end
  end

  -- The system set alone, built on first ask, each shortcut resolved on demand.
  -- A shadow keeps the system's class, so the merged parents hold for it, and
  -- the image build refused its errors.
  local as_system, resolve_alone
  if src.owner == "project" then
    --- Shortcut `name` as the system set alone resolves it.
    ---@param name string
    ---@return Resolved|nil
    as_system = function(name)
      resolve_alone = resolve_alone or resolver(src:system(), names, on_loop, function() end)
      return resolve_alone(name)
    end
  end
  local resolve, out = resolver(src, names, on_loop, found.flag, as_system)
  for _, name in ipairs(collections.sorted_keys(src.defs)) do
    resolve(name)
  end

  found.raise()
  return out
end

return M
