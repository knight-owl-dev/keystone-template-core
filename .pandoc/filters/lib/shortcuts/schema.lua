-- shortcuts/schema.lua — The shape of each definition the owner wrote
--
-- The second stage of the shortcuts compiler. It reads each definition the
-- owner wrote, as written, and refuses what the file shape forbids: a key a
-- definition or an entry doesn't take, a value of the wrong kind, a class
-- missing, or anything but values in a definition named after a system one. It
-- warns of an entry whose default makes its required moot. In project mode the
-- system's definitions passed when the image was built, so it reads only the
-- project's. Whether an entry without `bind` inherits one, and whether a parent
-- renders the `forms` a definition lists, are resolve's to judge: only resolve
-- sees chains.
--
-- Each definition is a map by now, source having refused the rest.

local collections = ks_require("collections")
local binds = ks_require("shortcuts.bind")
local forms = ks_require("shortcuts.forms")
local paths = ks_require("yaml").path
local refusal = ks_require("shortcuts.refusal")
local validation = ks_require("validation")

local M = {}

--- `keys` with each form's template key, sorted.
---@param keys string[]
---@return string[]
local function with_templates(keys)
  local out = { table.unpack(keys) }
  for _, form in ipairs(forms.TEMPLATED) do
    out[#out + 1] = forms.key(form)
  end
  table.sort(out)
  return out
end

--- The keys a definition takes, sorted.
M.KEYS = with_templates({ "class", "classes", "content", "forms", "interface" })

--- The keys an interface entry takes, sorted.
M.ENTRY_KEYS = { "accepts", "bind", "const", "default", "required" }
local TEXT_KEYS = with_templates({ "content" })
-- What a system shortcut is built from, which a shadow keeps.
local LAYOUT_KEYS = with_templates({ "content", "forms" })

-- The refusals, in the order a file reports them; each lists the paths that
-- break it.
---@type RefusalRule[]
local RULES = {
  {
    id = "keys",
    group = "key",
    problem = "has keys a shortcut doesn't take",
    choices = M.KEYS,
  },
  {
    id = "no_class",
    group = "class",
    problem = "defines shortcuts without a class",
    because = "A new shortcut builds on what its class names.",
  },
  { id = "class_text", group = "value", problem = "has a class that isn't text" },
  {
    id = "shadow_class",
    group = "class",
    problem = "writes a class for system shortcuts",
    because = "Keystone has a shortcut of that name, and yours can change only its values.",
    remedy = "Give the shortcut a name of its own, or delete the class.",
  },
  {
    id = "shadow_layout",
    group = "shadow",
    problem = "writes templates, forms or binds for system shortcuts",
    because = "Keystone has a shortcut of that name, and yours can change only its values.",
    remedy = "Give the shortcut a name of its own, or delete them.",
  },
  { id = "not_map", group = "value", problem = "has an interface or an entry that isn't a map" },
  {
    id = "entry_keys",
    group = "key",
    problem = "has entry keys an entry doesn't take",
    choices = M.ENTRY_KEYS,
  },
  {
    id = "bind",
    group = "bind",
    problem = "has a bind that isn't a target and an attribute",
    because = "A bind joins a target and an attribute with a dot, as in class.size.",
  },
  {
    id = "bind_reserved",
    group = "bind",
    problem = "has a bind to id or class",
    because = "Pandoc reads id as the identifier and class as classes, never as attributes.",
    remedy = "Bind the identifier as in figure.identifier.",
  },
  {
    id = "entry_content",
    group = "bind",
    problem = "has attributes named content",
    because = "In a bind, content is what an element holds, so no attribute takes the name.",
    remedy = "Rename them.",
  },
  {
    id = "entry_as",
    group = "bind",
    problem = "has attributes named 'as'",
    because = "In a template, as=<name> names an element for a bind, so no attribute takes the name.",
    remedy = "Rename them.",
  },
  {
    id = "required",
    group = "value",
    problem = "has a required that isn't true or false",
    remedy = "Write true or false, without quotes.",
  },
  {
    id = "value",
    group = "value",
    problem = "has a default or a const that is a list or a map",
    because = "Each is an attribute's value.",
  },
  {
    id = "const_alone",
    group = "value",
    problem = "has entries that fix a value and also default or require one",
    because = "A const is the value, so no use supplies one.",
    remedy = "Keep the const, and delete the default or required beside it.",
  },
  {
    id = "accepts",
    group = "accepted",
    problem = "has accepts that aren't a name, a list of text, or a rule with its options",
    because = "An accepts names a source or a rule, lists the values, or maps one rule to its options.",
    by_owner = {
      project = { because = "An accepts names a rule, lists the values, or maps one rule to its options." },
    },
  },
  {
    id = "accepts_empty",
    group = "accepted",
    problem = "has accepts listing no values",
    remedy = "List a value, or delete accepts to take any text.",
  },
  {
    id = "accepts_member",
    group = "accepted",
    problem = "has accepts lists holding something other than text",
    because = "A value in an accepts list is text.",
  },
  { id = "accepts_option", group = "accepted", problem = "has accepts options their rule doesn't take" },
  { id = "accepts_value", group = "accepted", problem = "has accepts options set to values their rule can't take" },
  { id = "text", group = "value", problem = "has a body, span or content that isn't text" },
  {
    id = "classes_list",
    group = "value",
    problem = "has classes that aren't a list of class names",
    remedy = "Write a list, as in [unnumbered].",
  },
  {
    id = "forms_list",
    group = "value",
    problem = "has forms that aren't a list of one form or more",
    remedy = "Write a list, as in [div, span].",
  },
  {
    id = "form",
    group = "value",
    problem = "has forms a shortcut can't take",
    choices = forms.ALL,
  },
  {
    id = "both",
    problem = "has entries setting both required and default",
    because = "A default always supplies a value, so required changes nothing.",
    remedy = "Delete one.",
    warn = true,
  },
}

-- The rule a refusal of an accepts' shape breaks, by the vocabulary's id.
local ACCEPTS_RULE = {
  empty = "accepts_empty",
  member = "accepts_member",
  option = "accepts_option",
  option_value = "accepts_value",
}

-- The refusals of a rule's options, each told what that rule's options take.
local OF_OPTIONS = { option = true, option_value = true }

local TAKES = collections.set_of(M.KEYS)
local FORMS = collections.set_of(forms.ALL)
local ENTRY_TAKES = collections.set_of(M.ENTRY_KEYS)

--- Whether a value as written is text.
---@param value any
---@return boolean
local function is_text(value)
  return type(value) == "string"
end

--- Flags an entry's bind: one Pandoc reads as something else, or one that
--- isn't a target and an attribute.
---@param bind any  as written
---@param at (string|integer)[]  the entry's path
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_bind(bind, at, flag)
  if bind == nil then
    return
  end
  local attr = is_text(bind) and select(2, binds.split(bind))
  if attr and binds.reserves(attr) then
    flag("bind_reserved", paths.extend(at, "bind"))
  elseif not binds.holds(bind) then
    flag("bind", paths.extend(at, "bind"))
  end
end

--- Flags an entry's values: required a boolean, a default or const neither list
--- nor map, a const alone, and a default beside required moot.
---@param entry table<string, any>  as written
---@param at (string|integer)[]  the entry's path
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_values(entry, at, flag)
  if entry.required ~= nil and type(entry.required) ~= "boolean" then
    flag("required", paths.extend(at, "required"))
  end
  for _, key in ipairs({ "const", "default" }) do
    if type(entry[key]) == "table" then
      flag("value", paths.extend(at, key))
    end
  end
  if entry.const ~= nil then
    for _, key in ipairs({ "default", "required" }) do
      if entry[key] ~= nil then
        flag("const_alone", paths.extend(at, key))
      end
    end
  elseif entry.required == true and entry.default ~= nil then
    flag("both", at)
  end
end

--- Flags an entry's accepts, by the vocabulary's shape. The hop knows what the
--- owner wrote as a list, which Lua holds alike with a map when empty.
---@param entry table<string, any>  as written
---@param name string  the shortcut
---@param entry_name string
---@param flag fun(rule: string, path: (string|integer)[], specific: RefusalSpecific|nil)  records a path breaking a rule
---@param src Source
local function check_accepts(entry, name, entry_name, flag, src)
  if entry.accepts == nil then
    return
  end
  local accepts = { name, "interface", entry_name, "accepts" }
  --- The path `below` the accepts.
  ---@param below (string|integer)[]
  ---@return (string|integer)[]
  local function under(below)
    local path = accepts
    for _, part in ipairs(below) do
      path = paths.extend(path, part)
    end
    return path
  end
  --- Whether the owner wrote the table `below` the accepts as a list.
  ---@param below (string|integer)[]
  ---@return boolean
  local function listed(below)
    return src:is_list(name, "interface", entry_name, "accepts", table.unpack(below))
  end
  for _, refused in ipairs(validation.shape(entry.accepts, listed)) do
    local specific = OF_OPTIONS[refused.id]
      and {
        because = validation.options_take(src.owner == "system", refused.at[1] --[[@as string]]),
      }
    flag(ACCEPTS_RULE[refused.id] or "accepts", under(refused.at), specific)
  end
end

--- Flags one entry's refusals.
---@param entry table<string, any>  as written
---@param name string  the shortcut
---@param entry_name string
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
---@param src Source
local function check_entry(entry, name, entry_name, flag, src)
  local at = { name, "interface", entry_name }
  for key in pairs(entry) do
    if not ENTRY_TAKES[key] then
      flag("entry_keys", paths.extend(at, key))
    end
  end
  check_bind(entry.bind, at, flag)
  check_values(entry, at, flag)
  check_accepts(entry, name, entry_name, flag, src)
end

--- Flags a definition's class. A shadow keeps the system's; a new shortcut
--- needs one.
---@param name string
---@param def Definition
---@param shadow boolean
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_class(name, def, shadow, flag)
  if def.class == nil then
    if not shadow then
      flag("no_class", { name })
    end
  elseif shadow then
    flag("shadow_class", { name, "class" })
  elseif not is_text(def.class) then
    flag("class_text", { name, "class" })
  end
end

--- Flags what a shadow writes beside values: a layout key, or an entry's bind.
---@param name string
---@param def Definition
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_layout(name, def, flag)
  for _, key in ipairs(LAYOUT_KEYS) do
    if def[key] ~= nil then
      flag("shadow_layout", { name, key })
    end
  end
  local interface = type(def.interface) == "table" and def.interface or {}
  for entry_name, entry in pairs(interface) do
    if type(entry) == "table" and entry.bind ~= nil then
      flag("shadow_layout", { name, "interface", entry_name, "bind" })
    end
  end
end

--- Flags a definition's interface: a map of entries, each a map.
---@param src Source
---@param name string
---@param interface any  as written
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_interface(src, name, interface, flag)
  if interface == nil then
    return
  end
  if type(interface) ~= "table" or src:is_list(name, "interface") then
    flag("not_map", { name, "interface" })
    return
  end
  for entry_name, entry in pairs(interface) do
    if entry_name == forms.CONTENT then
      flag("entry_content", { name, "interface", entry_name })
    elseif entry_name == binds.NAME then
      flag("entry_as", { name, "interface", entry_name })
    end
    if type(entry) ~= "table" or src:is_list(name, "interface", entry_name) then
      flag("not_map", { name, "interface", entry_name })
    else
      check_entry(entry, name, entry_name, flag, src)
    end
  end
end

--- Flags a definition's list `key`: a list of text, and for forms, of one form
--- or more.
---@param src Source
---@param name string
---@param key "classes"|"forms"
---@param list any  as written
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_list(src, name, key, list, flag)
  if list == nil then
    return
  end
  if type(list) ~= "table" or not src:is_list(name, key) or (key == "forms" and #list == 0) then
    flag(key .. "_list", { name, key })
    return
  end
  for i, item in ipairs(list) do
    if not is_text(item) then
      flag(key .. "_list", { name, key, i })
    elseif key == "forms" and not FORMS[item] then
      flag("form", { name, key, i })
    end
  end
end

--- Flags one definition's refusals.
---@param src Source
---@param name string
---@param def Definition
---@param flag fun(rule: string, path: (string|integer)[])  records a path breaking a rule
local function check_definition(src, name, def, flag)
  for key in pairs(def) do
    if not TAKES[key] then
      flag("keys", { name, key })
    end
  end
  -- A shadow is a definition the system introduced.
  local shadow = not src:owns(name)
  check_class(name, def, shadow, flag)
  if shadow then
    check_layout(name, def, flag)
  end
  check_interface(src, name, def.interface, flag)
  for _, key in ipairs(TEXT_KEYS) do
    if def[key] ~= nil and not is_text(def[key]) then
      flag("text", { name, key })
    end
  end
  for _, key in ipairs({ "classes", "forms" }) do
    check_list(src, name, key, def[key], flag)
  end
end

--- Refuses, all at once, what the owner's definitions break.
---@param src Source
function M.validate(src)
  local found = refusal.collector(refusal.for_owner(RULES, src.owner))
  for name, def in src:owned() do
    local file = src:file(name)
    --- Records `path` in this definition's file as breaking `rule`, with the
    --- finding's own words where it has them.
    ---@param rule string  a RULES id
    ---@param path (string|integer)[]
    ---@param specific RefusalSpecific|nil
    local function flag(rule, path, specific)
      found.flag(file, rule, path, nil, specific)
    end
    check_definition(src, name, def, flag)
  end
  found.raise()
end

return M
