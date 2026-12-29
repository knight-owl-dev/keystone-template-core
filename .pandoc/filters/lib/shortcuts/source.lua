-- shortcuts/source.lua — The shortcut tables, merged, with who wrote each key
--
-- The first stage of the shortcuts compiler, and the only reader of the system
-- set and the raw project table. It takes each file's hop (yaml-hop.yq owns
-- its shape), refuses what no later stage can read, and layers the project
-- table onto the system set key by key, down to the fields of one interface
-- entry.
--
-- A layer only overrides, so a null anywhere is refused. Only the owner's
-- lists are tracked: the system set's passed schema at image build. Each
-- refusal links to what it means to an author.
--
-- The result is a Source: `defs` and `owner` read directly, the rest through
-- its methods. Its state is plain data and its methods sit on its metatable,
-- so a copy that keeps the metatable works as the original does. It shares
-- tables with its inputs.

local collections = ks_require("collections")
local errors = ks_require("errors")
local yaml = ks_require("yaml")
local paths = yaml.path
local refusal = ks_require("shortcuts.refusal")

local M = {}

---@alias Definition table<string, any>  one shortcut's keys as its table writes them

---@alias ShortcutTable "system"|"project"

---@class Origin  who wrote a key
---@field table ShortcutTable
---@field def string         the definition that wrote it: the shortcut itself, a chain parent, or a shadow's system one
---@field entry string|nil   the interface entry it was written under, where resolve records one

local PROJECT_FILE = "shortcuts.yaml"

--- The file the system fragment defining `name` is, as an author names it.
---@param name string
---@return string
local function fragment_file(name)
  return "system-shortcuts/" .. name .. ".yaml"
end

-- What a file must be, rule by rule.
---@type table<string, RefusalRule>
local FILE_RULES = {
  documents = {
    group = "file",
    problem = "holds more than one YAML document",
    because = "A shortcuts file is one map of shortcut names to definitions.",
    remedy = "Merge the documents into one map, and delete any that is only a null.",
  },
  not_a_table = {
    group = "file",
    problem = "isn't a map of shortcut names to definitions",
    remedy = "Write one, or leave the file empty to define no shortcuts.",
  },
  not_maps = {
    group = "file",
    problem = "defines shortcuts that aren't maps",
    because = "A shortcut is defined by a map of its keys.",
  },
  nulls = {
    group = "file",
    problem = "leaves keys without a value",
    because = "A key without a value would remove what it overrides, and a layer only overrides.",
    remedy = "Give each one a value, or delete the key.",
  },
  complex_keys = {
    group = "file",
    problem = "uses a list or a map as a key",
    because = "A key names a shortcut, an entry or a field, so it is text.",
  },
  duplicates = {
    group = "file",
    problem = "repeats a key within one map",
    because = "Only the last of a repeated key would be kept.",
    remedy = "Keep one of each.",
  },
  fragment = {
    group = "file",
    problem = "doesn't define one shortcut named after its file",
    because = "Each fragment holds the one shortcut its file is named after.",
  },
}

--- The callouts refusing one file's hop, in a fixed order.
---@param hop Hop
---@param file string     as the author names it
---@param lists ListSet   the hop's
---@return table[]  callouts
local function refusals(hop, file, lists)
  local callouts = {}
  --- Adds the callout refusing `rule` at the paths `broken`.
  ---@param rule table                       one of FILE_RULES
  ---@param broken (string|integer)[][]|nil
  local function refuse(rule, broken)
    callouts[#callouts + 1] = refusal.callout(file, rule, broken)
  end
  if hop.documents > 1 then
    refuse(FILE_RULES.documents)
  end
  if not yaml.is_map(hop.defined, {}, lists) then
    refuse(FILE_RULES.not_a_table)
    return callouts
  end
  -- A null definition is absent here; the nulls refusal names it.
  local not_maps = {}
  for name, def in pairs(hop.defined) do
    if not yaml.is_map(def, { name }, lists) then
      not_maps[#not_maps + 1] = { name }
    end
  end
  if #not_maps > 0 then
    refuse(FILE_RULES.not_maps, not_maps)
  end
  for _, kind in ipairs({ "nulls", "complex_keys", "duplicates" }) do
    if #hop[kind] > 0 then
      refuse(FILE_RULES[kind], hop[kind])
    end
  end
  return callouts
end

-- The shape of the maps that merge, `["*"]` for any key.
local MERGES = { ["*"] = { interface = { ["*"] = {} } } }

--- A layered value: the project's where it set one, the system's otherwise, and
--- for the maps that merge — the table, a definition, its interface, one entry —
--- both, key by key. A project list replaces whatever it lands on. `origins`
--- mirrors the result, set beside each value, so every path that holds a value
--- has its writer: a string over a leaf, a table over a map both layers hold.
---@param system table<string, any>       the system's map at `path`
---@param project table<string, any>      the project's map at `path`
---@param project_lists ListSet
---@param path (string|integer)[]
---@param merges table                    the shape of the maps that merge at `path`, as MERGES
---@return table<string, any>  merged
---@return table<string, ShortcutTable|table>  origins
local function layer(system, project, project_lists, path, merges)
  local merged, origins = {}, {}
  for key, value in pairs(system) do
    merged[key], origins[key] = value, "system"
  end
  for key, value in pairs(project) do
    local below = merges[key] or merges["*"]
    local at = below and type(merged[key]) == "table" and paths.extend(path, key)
    if at and yaml.is_map(value, at, project_lists) then
      merged[key], origins[key] = layer(merged[key], value, project_lists, at, below)
    else
      merged[key], origins[key] = value, "project"
    end
  end
  return merged, origins
end

--- A key path from a method's arguments. Every part is a string or an integer;
--- any other raises, a nil above all, which ipairs would read as the path's end.
---@param ... string|integer
---@return (string|integer)[]
local function key_path(...)
  local parts = table.pack(...)
  for i = 1, parts.n do
    local part = parts[i]
    if type(part) ~= "string" and math.type(part) ~= "integer" then
      local kind = math.type(part) or type(part)
      error("shortcuts.source: key path part " .. i .. " is a " .. kind, 3)
    end
  end
  parts.n = nil
  return parts
end

---@class Source  the merged tables, read through the methods on its metatable
---@field defs table<string, Definition>  merged definitions
---@field owner ShortcutTable        the table this compile speaks for
---@field _origins table<string, ShortcutTable|table>  who wrote each key path, as layer records them
---@field _owned table<string, Definition>  the owner's definitions as written
---@field _lists ListSet                    the owner's list paths
---@field _system table<string, Definition>  the system set, before the project table layered on it
local Source = {}
Source.__index = Source

--- Whether the owner wrote a list at the key path of shortcut `name`. The
--- value can't say: Lua holds a list and a map alike.
---@param name string
---@param ... string|integer  the key path below it
---@return boolean
function Source:is_list(name, ...)
  return yaml.listed(self._lists, key_path(name, ...))
end

--- Which table wrote the key path of shortcut `name`: the writer of a leaf,
--- and for a map both layers hold, the system, which introduced it. Nil when
--- the path names nothing.
---@param name string
---@param ... string|integer  the key path below it
---@return Origin|nil  with `def` the shortcut itself, and no `entry`
function Source:origin(name, ...)
  local path = key_path(name, ...)
  local value = self.defs
  for _, key in ipairs(path) do
    if type(value) ~= "table" then
      return nil
    end
    value = value[key]
  end
  if value == nil then
    return nil
  end
  -- A string marks the writer of everything below it.
  local node = self._origins
  for _, key in ipairs(path) do
    if type(node) ~= "table" then
      break
    end
    node = node[key]
  end
  return { table = type(node) == "table" and "system" or node, def = name }
end

--- Whether the owner wrote the key path of shortcut `name`, as src:origin
--- answers it: a stage refuses only what the owner wrote.
---@param name string
---@param ... string|integer  the key path below it
---@return boolean
function Source:owns(name, ...)
  local origin = self:origin(name, ...)
  return origin ~= nil and origin.table == self.owner
end

--- The owner's definition of `name` as written, or nil when it wrote none.
---@param name string
---@return Definition|nil
function Source:own(name)
  return self._owned[key_path(name)[1]]
end

--- The owner's definitions as written, by name in sorted order.
---@return fun(): string, Definition
function Source:owned()
  return collections.sorted_pairs(self._owned)
end

--- The file the owner wrote `name` in; raises when it wrote none.
---@param name string
---@return string
function Source:file(name)
  if not self:own(name) then
    error("shortcuts.source: the owner wrote no " .. tostring(name), 2)
  end
  return self.owner == "system" and fragment_file(name) or PROJECT_FILE
end

--- A Source over the system set with the project table layered on it.
---@param owner ShortcutTable
---@param system table<string, Definition>
---@param project table<string, Definition>
---@param lists ListSet  the owner's, which in project mode is the table layered on
---@return Source
local function build(owner, system, project, lists)
  local defs, origins = layer(system, project, lists, {}, MERGES)
  return setmetatable({
    defs = defs,
    owner = owner,
    _origins = origins,
    _owned = owner == "system" and system or project,
    _lists = lists,
    _system = system,
  }, Source)
end

--- The system set alone, as a Source the system owns: what a shadow
--- overrides, as the system wrote it.
---@return Source
function Source:system()
  if self.owner == "system" then
    return self
  end
  return build("system", self._system, {}, { parts = {} })
end

--- The system table from its fragments, one hop per file, keyed by the file's
--- name without `.yaml`. Each fragment defines the one shortcut it is named
--- after. The system owns this compile.
---@param hops table<string, Hop>  fragment name → hop
---@return Source
function M.from_fragments(hops)
  -- No fragment means the caller found none, which no author can cause.
  if next(hops) == nil then
    error("shortcuts.source: no system fragments")
  end
  local callouts, system, lists = {}, {}, { parts = {} }
  for fragment, hop in collections.sorted_pairs(hops) do
    local file = fragment_file(fragment)
    local own_lists = yaml.lists_of(hop)
    local found = refusals(hop, file, own_lists)
    if #found == 0 then
      local keys = collections.sorted_keys(hop.defined)
      if #keys ~= 1 or keys[1] ~= fragment then
        found[1] = refusal.callout(file, FILE_RULES.fragment)
      else
        -- Its one shortcut is named after it, so all its list paths start
        -- there and join the system's set under that name.
        system[fragment] = hop.defined[fragment]
        lists.parts[fragment] = own_lists.parts[fragment]
      end
    end
    for _, callout in ipairs(found) do
      callouts[#callouts + 1] = callout
    end
  end
  if #callouts > 0 then
    errors.fatal_each(callouts)
  end
  return build("system", system, {}, lists)
end

--- The system set layered with the project table's hop. The project owns this
--- compile; the system set passed these checks when the image was built.
---@param system SystemSet
---@param hop Hop  the project table's
---@return Source
function M.from_tables(system, hop)
  local lists = yaml.lists_of(hop)
  local callouts = refusals(hop, PROJECT_FILE, lists)
  if #callouts > 0 then
    errors.fatal_each(callouts)
  end
  return build("project", system, hop.defined, lists)
end

return M
