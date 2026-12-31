-- shortcuts/artifact.lua — The shortcuts compiler's hand-offs
--
-- Two artifacts cross a process: the system set, which the image build writes
-- and each book's compile reads, and the compiled table, which a book's compile
-- writes and the filter loads, with the build's state beside it. Both are plain
-- data through json.lua, read only by the image that built them, so their
-- format carries no version. Of the compiled table only what expansion reads
-- crosses, each entry's validators resolved for the book among it; check's
-- facts and who wrote what stay in the compile. A template crosses as the
-- compile tagged it, in Pandoc's JSON, so the filter decodes it instead of
-- parsing it again.
--
-- Through json.lua's codec, a default crosses as text, a slot index indexes a
-- list unchanged, and an empty list reads as empty.

local env_io = ks_require("env-io")
local forms = ks_require("shortcuts.forms")
local json = ks_require("json")
local kast = ks_require("ast")

local M = {}

---@alias SystemSet table<string, Definition>  the system definitions as written, after schema

---@class CrossedEntry  what expansion reads of an entry
---@field attr string
---@field default string|nil
---@field const boolean|nil
---@field accepts table<Form, Validator[]>   per form, its validators without who wrote them
---@field vital table<Form, boolean>
---@field stands table<Form, Stands>

---@class CrossedShortcut  what expansion reads of a shortcut, as M.decode gives it
---@field handler string
---@field renders table<Form, boolean>
---@field classes string[]
---@field mixin boolean
---@field mixins string[]
---@field running table<Form, true>
---@field passes table<Form, table<string, true>>
---@field refuses table<TemplatedForm, ContentRefusal>
---@field entries table<string, CrossedEntry>
---@field outer string[]
---@field layers table<TemplatedForm, CrossedLayer[]>
---@field nowhere table<Form, table<string, true>>
---@field requires table<Form, string[]>

---@class CrossedLayer  one template, as M.decode gives it
---@field tagged kast.Blocks|kast.Inlines  the template as the compile tagged it
---@field routes table<string, string[]>
---@field slot integer|nil

--- The system set as text: each definition as schema passed it.
---@param src Source  in system mode
---@return string
function M.encode_system(src)
  return json.encode(src.defs)
end

--- The system set's definitions, from its text.
---@param text string
---@return SystemSet
function M.decode_system(text)
  local defs = json.decode(text)
  if type(defs) ~= "table" then
    error("shortcuts.artifact: the system set isn't a map", 0)
  end
  return defs
end

--- Each form's validators, without who wrote them.
---@param accepts table<Form, Validator[]>|nil
---@return table<Form, Validator[]>
local function crossing(accepts)
  local out = {}
  for form, validators in pairs(accepts or {}) do
    out[form] = {}
    for i, v in ipairs(validators) do
      out[form][i] = { type = v.type, options = v.options, from = v.from }
    end
  end
  return out
end

--- What expansion reads of an entry.
---@param entry Entry
---@return CrossedEntry
local function crossing_entry(entry)
  return {
    attr = entry.attr,
    default = entry.default,
    const = entry.const,
    accepts = crossing(entry.accepts),
    vital = entry.vital,
    stands = entry.stands,
  }
end

--- What expansion reads of each form's layers.
---@param layers table<TemplatedForm, CompiledLayer[]>
---@return table<TemplatedForm, { tagged: string, routes: table<string, string[]>, slot: integer|nil }[]>
local function crossing_layers(layers)
  local out = {}
  for form, each in pairs(layers) do
    out[form] = {}
    for i, layer in ipairs(each) do
      out[form][i] = { tagged = layer.tagged, routes = layer.routes, slot = layer.slot }
    end
  end
  return out
end

--- The compiled table as text: what expansion reads of each shortcut, and the
--- build's state, which the filter carries on (build-state/).
---@param compiled table<string, Compiled>
---@param state BuildState  as build-state.compose builds it
---@return string
function M.encode(compiled, state)
  local out = {}
  for name, c in pairs(compiled) do
    local entries = {}
    for entry_name, entry in pairs(c.entries) do
      entries[entry_name] = crossing_entry(entry)
    end
    out[name] = {
      handler = c.handler,
      renders = c.renders,
      classes = c.classes,
      mixin = c.mixin,
      mixins = c.mixins,
      running = c.running,
      passes = c.passes,
      refuses = c.refuses,
      entries = entries,
      outer = c.outer,
      layers = crossing_layers(c.layers),
      nowhere = c.nowhere,
      requires = c.requires,
    }
  end
  return json.encode({ shortcuts = out, state = state })
end

--- The compiled table from its text, each layer's `tagged` decoded. Each
--- distinct text decodes once, and layers sharing one share it.
---@param text string
---@return table<string, CrossedShortcut>
---@return BuildState  the build's state
function M.decode(text)
  local artifact = json.decode(text)
  if type(artifact) ~= "table" or type(artifact.shortcuts) ~= "table" or type(artifact.state) ~= "table" then
    error("shortcuts.artifact: the compiled table isn't a map of shortcuts and state", 0)
  end
  local compiled, decoded = artifact.shortcuts, forms.each()
  for _, c in pairs(compiled) do
    for form, layers in pairs(c.layers) do
      for _, layer in ipairs(layers) do
        local template = layer.tagged
        decoded[form][template] = decoded[form][template]
          or kast.from_json(template, forms.inline(form) and "inlines" or "blocks")
        layer.tagged = decoded[form][template]
      end
    end
  end
  return compiled, artifact.state
end

--- The compiled table at `path`, loaded for expansion, and the build's state.
---@param path string
---@return table<string, CrossedShortcut>
---@return BuildState  the build's state
function M.load(path)
  -- A read failure names the path itself.
  local ok, loaded, state = pcall(M.decode, env_io.read_file(path))
  if not ok then
    error("shortcuts.artifact: " .. path .. ": " .. tostring(loaded), 0)
  end
  return loaded, state
end

return M
