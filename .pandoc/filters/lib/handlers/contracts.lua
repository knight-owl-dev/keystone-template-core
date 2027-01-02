-- handlers/contracts.lua — A handler's declared contract, read and held
--
-- A handler's returned table may declare a `required_attributes` list — the
-- attributes it cannot run without (vspace needs `size`, set needs `mark`) —
-- a `domain`, what each attribute takes, and `takes_content`, false for one
-- rendering from attributes alone. The shortcuts compiler enforces them before a
-- handler sees a value; a handler holds a value to its domain when it renders,
-- where one outside it is a bug. Its `stage` says which pass runs it, and its
-- `traits` what the engine does around it (M.traits).
--
-- The dispatcher loads handlers to wire their hooks, and the shortcuts compiler
-- loads them to read their contracts. Extracting load() here keeps the "must
-- return a table" invariant in one place.
--
-- Guards raise bare error() — a mis-declared contract is an internal-invariant
-- bug, not author input (see lib/errors.lua).

local collections = ks_require("collections")
local format_registry = ks_require("format-registry")
local forms = ks_require("shortcuts.forms")

local M = {}

-- The contract as an editor completes it and lint checks it. LuaLS lets a
-- misspelled name through, so the checks below stay, and it takes any table for
-- a list: a hook's own `@return` holds what it returns closer than its slot does.

--- What a hook returns in place of a block: nil leaves the element.
---@alias HookBlocks kast.Block|kast.Block[]|kast.Blocks|kast.Removed|nil

--- What a hook returns in place of an inline: nil leaves the element.
---@alias HookInlines kast.Inline|kast.Inline[]|kast.Inlines|kast.Removed|nil

---@alias DivHook fun(el: kast.Div, report: Report, locale: Locale, state: BuildState): HookBlocks
---@alias SpanHook fun(el: kast.Span, report: Report, locale: Locale, state: BuildState): HookInlines
---@alias HeadingHook fun(el: kast.Header, report: Report, locale: Locale, state: BuildState): HookBlocks
---@alias DocumentHook fun(doc: kast.Pandoc, report: Report, locale: Locale, state: BuildState): kast.Pandoc|nil
---@alias FigureHook fun(el: kast.Figure, report: Report, locale: Locale, state: BuildState): HookBlocks

---@class DivHooks  a div's hooks, by format
---@field latex? DivHook
---@field epub? DivHook
---@field html? DivHook
---@field docx? DivHook
---@field odt? DivHook
---@field default? DivHook  any format without its own

---@class SpanHooks  a span's hooks, by format
---@field latex? SpanHook
---@field epub? SpanHook
---@field html? SpanHook
---@field docx? SpanHook
---@field odt? SpanHook
---@field default? SpanHook  any format without its own

---@class HeadingHooks  a heading's hooks, by format
---@field latex? HeadingHook
---@field epub? HeadingHook
---@field html? HeadingHook
---@field docx? HeadingHook
---@field odt? HeadingHook
---@field default? HeadingHook  any format without its own

---@class FigureHooks  a figure's hooks, by format
---@field latex? FigureHook
---@field epub? FigureHook
---@field html? FigureHook
---@field docx? FigureHook
---@field odt? FigureHook
---@field default? FigureHook  any format without its own

---@class DocumentHooks  the whole document's hooks, by format
---@field latex? DocumentHook
---@field epub? DocumentHook
---@field html? DocumentHook
---@field docx? DocumentHook
---@field odt? DocumentHook
---@field default? DocumentHook  any format without its own

--- Where two handlers hook the same type, the first by name gets it. The whole
--- document is the exception: every handler's hook on it runs, in name order.
---@class GlobalHooks  hooks for an element type with no class to route on
---@field Figure? FigureHooks
---@field Pandoc? DocumentHooks  the whole document, for a check on the finished book
---@field [string] table<string, function>

---@class EnclosesTrait  its LaTeX sets a div's content in a group or environment
---@field forms ("div")[]                 the forms it wraps
---@field when? fun(el: kast.Div): boolean  whether it wraps this one; every one when absent

---@class InlineTrait  what it makes can sit in a line of the title page
---@field forms ("div"|"heading")[]  the forms a line can hold
---@field spans? ("div")[]           those set as the span form; any other as its own hook renders it

---@class RunningTrait  its content is a running head's, printed apart from the body
---@field forms Form[]     the forms whose content is a running head's
---@field prints string[]  the formats it prints in
---@field read_by? string  the attribute naming the placeholder a running head
---                        must reference for the content to print

---@class MixinTrait  it only styles text, so its shortcut can join another on one element
---@field forms ("div"|"span")[]  the forms it goes around: both

---@class HandlerTraits  what the engine does around a handler
---@field encloses? EnclosesTrait
---@field inline? InlineTrait
---@field mixin? MixinTrait
---@field running? RunningTrait

---@class Handler  the table a handler returns
---@field stage "render"|"resolve"             the pass that runs it
---@field div? DivHooks
---@field span? SpanHooks
---@field header? HeadingHooks
---@field global? GlobalHooks
---@field required_attributes? string[]        the attributes it can't run without
---@field takes_content? boolean               false for one rendering from attributes alone
---@field domain? table<string, Declaration>   what each attribute takes
---@field traits? HandlerTraits

--- The prefix of a message about class `class_name`'s handler.
---@param class_name string
---@return string
local function file_of(class_name)
  return "divs/" .. class_name .. "/handler.lua: "
end

--- A list of strings at `where`, or an error saying what it must list.
---@param list any
---@param where string  the field, for the message
---@param what string   one item, as the message names it
local function require_strings(list, where, what)
  if type(list) ~= "table" then
    error(where .. " must be a list, got " .. type(list))
  end
  for _, item in ipairs(list) do
    if type(item) ~= "string" then
      error(where .. " must list each " .. what .. " by name, got a " .. type(item))
    end
  end
end

--- dofile a handler module and guard its return type.
---@param handler_path string  path to divs/<class>/handler.lua
---@param class_name string    class name, for the error message
---@return table  the handler's format-hook + contract table
function M.load(handler_path, class_name)
  local raw = dofile(handler_path)
  if type(raw) ~= "table" then
    error("divs/" .. class_name .. "/handler.lua must return a table, got " .. type(raw))
  end
  return raw
end

--- Read and validate a handler's `required_attributes` (absent → {}). One flat
--- list covers every form — a shortcut routes to its handler for each, and no
--- handler needs a field in one form but not another.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return string[]  list of required attribute names (possibly empty)
function M.required_of(raw, class_name)
  local required = raw.required_attributes
  if required == nil then
    return {}
  end
  require_strings(required, file_of(class_name) .. "`required_attributes`", "attribute")
  return required
end

--- Whether a handler renders its element's content. A handler that renders only
--- from attributes — a page break, a rule — declares `takes_content = false`,
--- so content written into its element is refused rather than dropped.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return boolean
function M.takes_content(raw, class_name)
  local takes = raw.takes_content
  if takes == nil then
    return true
  end
  if type(takes) ~= "boolean" then
    error(file_of(class_name) .. "`takes_content` must be a boolean, got " .. type(takes))
  end
  return takes
end

-- The element hooks a handler may declare, by element type.
local ELEMENT_HOOKS = { "div", "span", "header" }

-- The types a `global` hook may not take: class routing claims Div, Span and
-- Header, and the dispatcher's style injection Meta.
local CLAIMED = { Div = true, Span = true, Header = true, Meta = true }

--- A handler's `global` hooks (absent → {}), by element type: each for a type
--- with no class to route on, such as Figure.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return table<string, table>
function M.globals(raw, class_name)
  local globals = raw.global or {}
  for element_type in pairs(globals) do
    if CLAIMED[element_type] then
      error(file_of(class_name) .. "a `global` hook takes no " .. element_type .. ", which the dispatcher claims")
    end
  end
  return globals
end

--- Which pass runs a handler: "resolve", for one deciding what content the
--- book holds, or "render". Every handler declares it. A resolve-stage handler
--- runs during expansion, which EPUB writes as JSON, so it takes only a
--- `default` hook and no `global` one, reading the format from the build's
--- symbols instead.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return "render"|"resolve"
function M.stage(raw, class_name)
  local stage = raw.stage
  local where = file_of(class_name)
  if stage == "render" then
    return stage
  end
  if stage ~= "resolve" then
    error(where .. '`stage` must be "render" or "resolve", got ' .. tostring(stage))
  end
  if raw.global ~= nil then
    error(where .. "a resolve-stage handler takes no `global` hook")
  end
  for _, element_type in ipairs(ELEMENT_HOOKS) do
    for format in pairs(raw[element_type] or {}) do
      if format ~= "default" then
        error(where .. "a resolve-stage handler takes only a `default` hook, got `" .. format .. "`")
      end
    end
  end
  return stage
end

--- A trait's field as a message names it: the file, then the field quoted,
--- `suffix` naming a setting below the trait.
---@alias TraitField fun(suffix?: string): string

--- The keys of `settings`, refusing any but `allowed`'s. A list item's key is
--- a number, which a sort beside strings would fail on, so each is judged
--- unsorted.
---@param settings table
---@param allowed table<string, any>  by key
---@param field string  the settings, as a message names them
local function require_only(settings, allowed, field)
  for key in pairs(settings) do
    if allowed[key] == nil then
      local takes = "`" .. table.concat(collections.sorted_keys(allowed), "`, `") .. "`"
      error(field .. " takes " .. takes .. ", got `" .. tostring(key) .. "`")
    end
  end
end

--- A non-empty list of strings at `field_where`, naming each `what`.
---@param list any
---@param field_where string
---@param what string
local function require_listed(list, field_where, what)
  require_strings(list, field_where, what)
  if #list == 0 then
    error(field_where .. " must list a " .. what)
  end
end

--- Check the `forms` every trait names: the forms it applies to, in the
--- shortcuts' vocabulary, each one the handler renders.
---@param settings table
---@param raw table
---@param at TraitField
local function check_forms(settings, raw, at)
  local field = at(".forms")
  require_listed(settings.forms, field, "form")
  local known = collections.set_of(forms.ALL)
  local rendered = forms.rendered_by(raw)
  for _, form in ipairs(settings.forms) do
    if not known[form] then
      error(field .. " names " .. form .. ", which is no form: " .. table.concat(forms.ALL, ", "))
    end
    if not rendered[form] then
      error(field .. " names " .. form .. ", which the handler has no hook for")
    end
  end
end

--- Check the `running` trait's `prints`: formats Keystone writes, each with a
--- hook of its own for every form. A hook can't say whether it prints, so the
--- handler declares where it does, and only a hook of the format's own can
--- answer for it.
---@param settings RunningTrait
---@param raw table
---@param at TraitField
local function check_prints(settings, raw, at)
  local field = at(".prints")
  require_listed(settings.prints, field, "format")
  for _, format in ipairs(settings.prints) do
    if not format_registry.is_format(format) then
      local formats = table.concat(format_registry.keys(), ", ")
      error(field .. " names " .. format .. "; a format is one of " .. formats)
    end
    for _, form in ipairs(settings.forms) do
      if raw[forms.hook(form)][format] == nil then
        error(field .. " names " .. format .. ", which the " .. form .. " hooks have no hook of its own for")
      end
    end
  end
end

--- Check the `running` trait's `read_by`: an attribute the handler requires,
--- read by a head, so in a format a head prints in.
---@param settings RunningTrait
---@param raw table
---@param at TraitField
local function check_read_by(settings, raw, at)
  local read_by = settings.read_by
  local required = collections.set_of(raw.required_attributes or {})
  if type(read_by) ~= "string" or not required[read_by] then
    error(at(".read_by") .. " must name an attribute the handler requires, got " .. tostring(read_by))
  end
  local read = false
  for _, format in ipairs(settings.prints) do
    read = read or format_registry.prints_heads(format)
  end
  if not read then
    error(at(".prints") .. " names no format a running head prints in, which `read_by` needs")
  end
end

--- Check the `inline` trait's `spans`: forms it lists, a div alone, which needs
--- the `span` hook standing in for its own.
---@param settings InlineTrait
---@param raw table
---@param at TraitField
local function check_spans(settings, raw, at)
  local field = at(".spans")
  require_listed(settings.spans, field, "form")
  local listed = collections.set_of(settings.forms)
  for _, form in ipairs(settings.spans) do
    if form ~= "div" then
      error(field .. " names " .. tostring(form) .. ", and only a div is set as a span")
    end
    if not listed[form] then
      error(field .. " names " .. form .. ", which `forms` doesn't list")
    end
    if raw.span == nil then
      error(field .. " names " .. form .. ", which takes a `span` hook the handler lacks")
    end
  end
end

--- Refuse a trait acting on elements a resolve-stage handler has taken out.
---@param raw table
---@param name string  the trait
---@param file string
local function refuse_resolve(raw, name, file)
  if raw.stage == "resolve" then
    error(file .. "a resolve-stage handler takes no `" .. name .. "` trait")
  end
end

-- Each trait a handler may declare, by name: the settings it takes beside
-- `forms`, and their check. What a trait means for an element is its own
-- concern's; see https://keystone.knight-owl.dev/engine/handlers/#traits
local TRAITS = {
  --- `encloses`: only a div holds blocks, and it is read as the handlers render.
  encloses = {
    settings = { when = true },
    ---@param settings EnclosesTrait
    ---@param raw table
    ---@param at TraitField
    ---@param file string
    check = function(settings, raw, at, file)
      refuse_resolve(raw, "encloses", file)
      for _, form in ipairs(settings.forms) do
        if form ~= "div" then
          error(at(".forms") .. " names " .. form .. ", which holds no blocks")
        end
      end
      if settings.when ~= nil and type(settings.when) ~= "function" then
        error(at(".when") .. " must be a function, got " .. type(settings.when))
      end
    end,
  },
  --- `inline`: read ahead of the handlers, which then render what it makes.
  inline = {
    settings = { spans = true },
    ---@param settings InlineTrait
    ---@param raw table
    ---@param at TraitField
    ---@param file string
    check = function(settings, raw, at, file)
      refuse_resolve(raw, "inline", file)
      if collections.set_of(settings.forms).span then
        error(at(".forms") .. " names span, which is inline already")
      end
      if settings.spans ~= nil then
        check_spans(settings, raw, at)
      end
    end,
  },
  --- `mixin`: expansion puts its element around another shortcut's, a div or a
  --- span, and gives it no attributes (shortcuts/mixins.lua).
  mixin = {
    settings = {},
    ---@param settings MixinTrait
    ---@param raw table
    ---@param at TraitField
    ---@param file string
    check = function(settings, raw, at, file)
      refuse_resolve(raw, "mixin", file)
      local wraps = collections.set_of(settings.forms)
      if not (wraps.div and wraps.span) then
        error(at(".forms") .. " must name div and span: it goes around either")
      end
      for _, field in ipairs({ "required_attributes", "domain" }) do
        if raw[field] ~= nil then
          error(at() .. " takes no attributes, so the handler has no `" .. field .. "`")
        end
      end
      if raw.takes_content == false then
        error(at() .. " goes around content, which `takes_content` refuses")
      end
    end,
  },
  --- `running`: settled before citeproc, so a resolve-stage element, gone by
  --- then, can't take it. What `prints` and `read_by` each mean:
  --- https://keystone.knight-owl.dev/engine/handlers/#traits
  running = {
    settings = { prints = true, read_by = true },
    ---@param settings RunningTrait
    ---@param raw table
    ---@param at TraitField
    ---@param file string
    check = function(settings, raw, at, file)
      refuse_resolve(raw, "running", file)
      check_prints(settings, raw, at)
      if settings.read_by ~= nil then
        check_read_by(settings, raw, at)
      end
    end,
  },
}

--- Whether `name` is a trait a handler may declare.
---@param name string
---@return boolean
function M.is_trait(name)
  return TRAITS[name] ~= nil
end

--- Read and shape-check a handler's `traits` (absent → {}): the behavior it
--- asks the engine to apply around it, as against the rest of its contract,
--- which says how to call and check it. A trait the engine doesn't know stops
--- the build, or a misspelled one would do nothing.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return table<string, table>  trait → its settings
function M.traits(raw, class_name)
  local traits = raw.traits
  if traits == nil then
    return {}
  end
  local file = file_of(class_name)
  if type(traits) ~= "table" then
    error(file .. "`traits` must be a map of trait to its settings, got " .. type(traits))
  end
  for name in pairs(traits) do
    if TRAITS[name] == nil then
      local known = table.concat(collections.sorted_keys(TRAITS), ", ")
      error(file .. "`traits` names no trait '" .. tostring(name) .. "'; a trait is one of " .. known)
    end
  end
  for name, settings in collections.sorted_pairs(traits) do
    local trait = TRAITS[name]
    ---@type TraitField
    local function at(suffix)
      return file .. "`traits." .. name .. (suffix or "") .. "`"
    end
    if type(settings) ~= "table" then
      error(at() .. " must be a map of its settings, got " .. type(settings))
    end
    local allowed = { forms = true }
    for key in pairs(trait.settings) do
      allowed[key] = true
    end
    require_only(settings, allowed, at())
    check_forms(settings, raw, at)
    trait.check(settings, raw, at, file)
  end
  return traits
end

--- Read and shape-check a handler's `domain` (absent → {}): per attribute it
--- can't render as free text, the validation declaration of what it takes. A
--- name in it resolves at compile.
---@param raw table          a loaded handler table
---@param class_name string  class name, for error messages
---@return table<string, Declaration>  attribute → declaration
function M.domain_of(raw, class_name)
  local domain = raw.domain
  if domain == nil then
    return {}
  end
  local where = file_of(class_name) .. "`domain`"
  if type(domain) ~= "table" then
    error(where .. " must be a map of attribute to declaration, got " .. type(domain))
  end
  for attr in pairs(domain) do
    if type(attr) ~= "string" then
      error(where .. " must be a map of attribute to declaration, got a " .. type(attr) .. " key")
    end
  end
  -- Loaded on first read: only the compile reads a domain, and every filter
  -- loads handlers.
  local validation = ks_require("validation")
  for attr, declaration in collections.sorted_pairs(domain) do
    local refusal = validation.shape(declaration)[1]
    if refusal then
      local at = { attr }
      for _, part in ipairs(refusal.at) do
        at[#at + 1] = tostring(part)
      end
      error(where .. "." .. table.concat(at, ".") .. " breaks the declaration's shape: " .. refusal.id)
    end
  end
  return domain
end

--- The entry `renderings` renders `value` of attribute `attr` with, for a handler
--- whose domain is that table's keys. A shortcut's accepts holds every value
--- reaching a handler within its domain, so one the table lacks is an
--- internal-invariant bug.
---@param renderings table<string, any>  the handler's rendering table, keyed by value
---@param value string
---@param handler string   the handler's class, for the message
---@param attr string
---@return any  the entry, false included
function M.rendering(renderings, value, handler, attr)
  local entry = renderings[value]
  if entry == nil then
    M.outside(handler, attr, value)
  end
  return entry
end

--- Raises for `value` of attribute `attr` outside handler `handler`'s domain:
--- a shortcut's accepts should have refused it. LuaLS reads past it as past a
--- fatal(), so a branch ending here ends in error("unreachable") (lib/errors.lua).
---@param handler string
---@param attr string
---@param value any
function M.outside(handler, attr, value)
  error("divs/" .. handler .. ": " .. attr .. " '" .. tostring(value) .. "' is outside the handler's domain", 0)
end

--- Whether an interface entry guarantees a value reaches the attribute it
--- routes to: a default supplies one, and `required: true` makes every use
--- supply one.
---@param entry { default: any, required: boolean|nil }
---@return boolean
function M.guarantees(entry)
  return entry.default ~= nil or entry.required == true
end

--- Which of an element's required attributes nothing guarantees: a value
--- `baked` on it, or an entry routed to it that guarantees its attribute.
---@param required string[]  the required attribute names
---@param routed { attr: string, default: any, required: boolean|nil }[]  entries routed to the element
---@param baked table<string, any>|nil  attributes the element already carries, as keys
---@return string[]  required attrs with no guaranteeing source, in `required`'s order
function M.missing(required, routed, baked)
  local guaranteed = {}
  for attr in pairs(baked or {}) do
    guaranteed[attr] = true
  end
  for _, entry in ipairs(routed) do
    if M.guarantees(entry) then
      guaranteed[entry.attr] = true
    end
  end
  local out = {}
  for _, attr in ipairs(required) do
    if not guaranteed[attr] then
      out[#out + 1] = attr
    end
  end
  return out
end

return M
