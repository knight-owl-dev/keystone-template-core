-- shortcuts/names.lua — What each class a shortcuts table names means
--
-- A stage of the shortcuts compiler. A class names a shortcut, a
-- handler as ks-<name>, or a Pandoc-native class; a fragment fronting a native
-- class makes it a shortcut. Only a system `class:` reaches a handler, so
-- authors talk to system shortcuts alone, and the fragment doing so declares
-- the forms it promises. `classes` adds classes to every use, and takes only
-- mix-ins and native classes. A template class that means nothing warns.
--
-- It reads the merged set, since a project class may name a system shortcut,
-- and judges only what the owner wrote: the system's passed when the image was
-- built. Schema has refused what isn't text.

local collections = ks_require("collections")
local errors = ks_require("errors")
local forms = ks_require("shortcuts.forms")
local mixins = ks_require("shortcuts.mixins")
local ns = ks_require("handlers.namespace")
local paths = ks_require("yaml").path
local refusal = ks_require("shortcuts.refusal")
local vocabulary = ks_require("shortcuts.vocabulary")
local binds = ks_require("shortcuts.bind")

local M = {}

---@alias NameKind "shortcut"|"handler"|"native"  what a class names

---@class Names  what each class a table or a template names means
---@field kind table<string, NameKind>   absent: it names nothing
---@field parents table<string, string>   chain edges: name → the shortcut its class names
---@field mixins table<string, true>       the shortcuts that join another on one element. Handed in, since templates
---                                        needs them first, and kept here because later stages ask Names what a
---                                        name means
---@field uses table<TemplatedForm, table<string, string[][]>>   form → markdown → per element, the shortcuts it
---                                        expands as: its mix-ins only when alone

---@class NamesCheck  one definition the owner wrote, as each check reads it
---@field src Source
---@field facts table<TemplatedForm, table<string, TemplateFacts>>
---@field name string
---@field def Definition
---@field class string|nil                 as the owner wrote it; nil for a shadow, which keeps the system's
---@field kind table<string, NameKind>   as Names.kind
---@field native table<string, true>       Pandoc-native classes, as a set
---@field mixins table<string, true>       as Names.mixins
---@field joining string[]                 what `classes` takes, as vocabulary.pool lists it
---@field policy { class: table<string, boolean>, native_names: boolean }   what its table may name, as POLICY
---@field owns fun(...: string|integer): boolean
---@field flag fun(id: string, path: (string|integer)[], value?: string, specific?: table)
---@field suggest fun(class: string): string|nil   the remedy naming the shortcut nearest a class
---@field unknown fun(class: string, path: (string|integer)[])   records a template class that means nothing

---@type RefusalRule[]
local RULES = {
  {
    id = "reserved_name",
    code = "KS021",
    problem = "has shortcut names starting with ks-",
    because = "The ks- prefix names a handler.",
  },
  {
    id = "native_name",
    code = "KS022",
    problem = "defines shortcuts named after Pandoc-native classes",
    because = "A native class keeps Pandoc's meaning unless a system shortcut fronts it.",
    remedy = "Rename them.",
  },
  {
    id = "reserved_class",
    code = "KS023",
    problem = "has classes starting with ks-",
    because = "A handler is reached through the system shortcut that fronts it.",
    remedy = "Name the shortcut, as in font for ks-font.",
    by_owner = {
      system = {
        problem = "has ks- classes outside class",
        because = "A shortcut reaches a handler through its class; anywhere else, a class names a shortcut.",
        remedy = "Name the shortcut that fronts it, as in font for ks-font.",
      },
    },
  },
  {
    id = "classes",
    code = "KS020",
    problem = "has classes that can't join a shortcut",
    because = "A shortcut adds a mix-in, or a class Pandoc honors itself.",
  },
  {
    id = "no_forms",
    code = "KE005",
    problem = "fronts handlers without declaring their forms",
    because = "A shortcut fronting a handler declares in forms the forms it renders.",
    remedy = "Add forms, as in forms: [div].",
  },
  {
    id = "class",
    code = "KS018",
    problem = "has a class that names no shortcut",
    because = "A shortcut builds on the shortcut its class names.",
    by_owner = {
      system = {
        problem = "has a class that names no shortcut or handler",
        because = "A system shortcut builds on a shortcut, or on a handler the image has as ks-<name>.",
      },
    },
  },
}

-- What each owner's table may name: the kinds a `class` may name, and whether
-- a name may be a Pandoc-native class's. The author's rules:
-- https://keystone.knight-owl.dev/shortcuts/writing-shortcuts/#a-name
local POLICY = {
  system = { class = { shortcut = true, handler = true }, native_names = true },
  project = { class = { shortcut = true }, native_names = false },
}

--- What `class` means, or nil when it means nothing.
---@param class string
---@param src Source
---@param handlers table<string, HandlerContract>   each handler's, by bare name
---@param native table<string, true>
---@return NameKind|nil
local function kind_of(class, src, handlers, native)
  if ns.is_reserved(class) then
    return handlers[ns.canonical(class)] and "handler" or nil
  end
  if src.defs[class] ~= nil then
    return "shortcut"
  end
  if native[class] then
    return "native"
  end
  return nil
end

--- Per element of `template`, the shortcuts it expands as, as `kind_of_class`
--- tells each class's kind.
---@param template TemplateFacts
---@param kind_of_class fun(class: string): NameKind|nil
---@param joins table<string, true>  as Names.mixins
---@return string[][]
local function uses_of(template, kind_of_class, joins)
  local out = {}
  for i, el in ipairs(template.elements) do
    local named = {}
    for _, class in ipairs(el.classes) do
      if kind_of_class(class) == "shortcut" then
        named[#named + 1] = class
      end
    end
    out[i] = mixins.part(named, el.form, joins)
  end
  return out
end

--- Every class's kind, and each template element's shortcut classes.
---@param src Source
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param handlers table<string, HandlerContract>   each handler's, by bare name
---@param native table<string, true>
---@param joins table<string, true>  as Names.mixins
---@return table<string, NameKind> kind  as Names.kind
---@return table<TemplatedForm, table<string, string[][]>> uses  as Names.uses
local function kinds_and_uses(src, facts, handlers, native, joins)
  local kind, uses = {}, {}
  --- Records `class`'s kind.
  ---@param class string
  ---@return NameKind|nil
  local function add(class)
    kind[class] = kind_of(class, src, handlers, native)
    return kind[class]
  end
  for _, def in pairs(src.defs) do
    if def.class ~= nil then
      add(def.class)
    end
  end
  for form, by_markdown in pairs(facts) do
    uses[form] = {}
    for markdown, template in pairs(by_markdown) do
      uses[form][markdown] = uses_of(template, add, joins)
    end
  end
  return kind, uses
end

--- The classes an owner's definition names outside `class`, each with the path
--- that holds it and whether it is a template element's: bind targets,
--- `content`, and its templates' elements, whose names stand in for classes.
---@param src Source
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param name string
---@param owns fun(...: string|integer): boolean  whether the owner wrote a path below `name`
---@return { class: string, path: (string|integer)[], template: boolean|nil }[]
local function named_outside_class(src, facts, name, owns)
  local def, named = src.defs[name], {}
  for entry_name, entry in pairs(def.interface or {}) do
    if owns("interface", entry_name, "bind") then
      local target = binds.split(entry.bind)
      named[#named + 1] = { class = target, path = { name, "interface", entry_name, "bind" } }
    end
  end
  if owns("content") then
    named[#named + 1] = { class = def.content, path = { name, "content" } }
  end
  for _, form in ipairs(forms.TEMPLATED) do
    local key = forms.key(form)
    local template = owns(key) and facts[form][def[key]]
    for _, el in ipairs(template and template.elements or {}) do
      for _, class in ipairs(el.classes) do
        named[#named + 1] = { class = class, path = { name, key }, template = true }
      end
      if el.name then
        named[#named + 1] = { class = el.name, path = { name, key } }
      end
    end
  end
  return named
end

--- Warns of template classes naming nothing: one warning per file and class,
--- naming the templates that hold it.
---@param unknown table<string, table<string, (string|integer)[][]>>  file → class → the paths holding it
---@param src Source
---@param native table<string, true>
local function warn_unknown(unknown, src, native)
  if next(unknown) == nil then
    return
  end
  local pool = vocabulary.pool(src.defs, native)
  for _, file in ipairs(collections.sorted_keys(unknown)) do
    for _, class in ipairs(collections.sorted_keys(unknown[file])) do
      local problem = file .. " has an unrecognized class '" .. class .. "'"
      local where = paths.show_sorted(unknown[file][class])
      errors.warn(vocabulary.unrecognized("KS067", problem, class, pool, where))
    end
  end
end

-- The checks of one definition the owner wrote, each reading a NamesCheck.
local checks = {}

--- Refuses a shortcut name starting with ks-, and a project one named after a
--- Pandoc-native class.
---@param d NamesCheck
function checks.name(d)
  if ns.is_reserved(d.name) then
    d.flag("reserved_name", { d.name })
  elseif not d.policy.native_names and d.native[d.name] and d.owns() then
    d.flag("native_name", { d.name })
  end
end

--- Refuses a `class:` naming a kind its table's policy doesn't allow: a class
--- naming no shortcut, a handler the image lacks, or a project ks- class.
---@param d NamesCheck
function checks.class(d)
  local class = d.class
  if not class or d.policy.class[d.kind[class]] then
    return
  end
  local at = { d.name, "class" }
  if not ns.is_reserved(class) then
    d.flag("class", at, class, { remedy = d.suggest(class) })
  elseif d.policy.class.handler then
    -- A table that may name handlers names one the image lacks.
    d.flag("class", at, class)
  else
    d.flag("reserved_class", at, class)
  end
end

--- Refuses a system `class:` naming ks-<handler>, which fronts it, without the
--- forms it renders.
---@param d NamesCheck
function checks.forms(d)
  local fronts = d.class and d.kind[d.class] == "handler" and d.policy.class.handler
  if fronts and d.def.forms == nil then
    d.flag("no_forms", { d.name })
  end
end

--- Refuses a `classes` item that can't stand beside a shortcut.
---@param d NamesCheck
function checks.classes(d)
  for i, class in ipairs(d.owns("classes") and d.def.classes or {}) do
    if not d.mixins[class] and not d.native[class] then
      d.flag("classes", { d.name, "classes", i }, class, { choices = d.joining })
    end
  end
end

--- The classes it names outside `class`: a ks- one is refused, and a template
--- class that means nothing recorded for a warning.
---@param d NamesCheck
function checks.named(d)
  for _, at in ipairs(named_outside_class(d.src, d.facts, d.name, d.owns)) do
    if ns.is_reserved(at.class) then
      d.flag("reserved_class", at.path, at.class)
    elseif at.template and d.kind[at.class] == nil then
      d.unknown(at.class, at.path)
    end
  end
end

-- The checks, in the order they run.
local CHECKS = { "name", "class", "forms", "classes", "named" }

--- The shortcuts a suggestion for `own`'s class is drawn from: every other,
--- since a shortcut built on itself loops.
---@param src Source
---@param own string
---@return string[]  sorted
local function others(src, own)
  local out = {}
  for _, name in ipairs(collections.sorted_keys(src.defs)) do
    if name ~= own then
      out[#out + 1] = name
    end
  end
  return out
end

--- What each class the tables and their templates name means; refuses, all at
--- once, the owner's names that break a rule, after warning of its template
--- classes that mean nothing.
---@param src Source
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param joins table<string, true>  the mix-ins
---@param handlers table<string, HandlerContract>      each handler's, by bare name
---@param native table<string, true>  Pandoc-native classes, as a set
---@return Names
function M.of(src, facts, joins, handlers, native)
  local kind, uses = kinds_and_uses(src, facts, handlers, native, joins)
  local parents = {}
  for name, def in pairs(src.defs) do
    if kind[def.class] == "shortcut" then
      parents[name] = def.class
    end
  end

  local found = refusal.collector(refusal.for_owner(RULES, src.owner))
  local unknown = {}
  local joining = vocabulary.pool(joins, native)
  for name in src:owned() do
    local file = src:file(name)
    --- Whether the owner wrote the path below `name`.
    ---@param ... string|integer
    ---@return boolean
    local owns = function(...)
      return src:owns(name, ...)
    end
    ---@type NamesCheck
    local d = {
      src = src,
      facts = facts,
      name = name,
      def = src.defs[name],
      class = owns("class") and src.defs[name].class or nil,
      kind = kind,
      native = native,
      mixins = joins,
      joining = joining,
      policy = POLICY[src.owner],
      owns = owns,
      --- Refuses the path, in the file the owner wrote `name` in.
      ---@param id string
      ---@param path (string|integer)[]
      ---@param value string|nil
      ---@param specific table|nil  { because?, choices?, remedy? }
      flag = function(id, path, value, specific)
        found.flag(file, id, path, value, specific)
      end,
      --- The remedy naming the shortcut nearest `class`, or nil when none is near.
      ---@param class string
      ---@return string|nil
      suggest = function(class)
        return vocabulary.suggest(class, others(src, name))
      end,
      --- Records a template class that means nothing, at the path holding it.
      ---@param class string
      ---@param path (string|integer)[]
      unknown = function(class, path)
        table.insert(collections.table_at(collections.table_at(unknown, file), class), path)
      end,
    }
    for _, check in ipairs(CHECKS) do
      checks[check](d)
    end
  end

  warn_unknown(unknown, src, native)
  found.raise()
  return { kind = kind, parents = parents, mixins = joins, uses = uses }
end

return M
