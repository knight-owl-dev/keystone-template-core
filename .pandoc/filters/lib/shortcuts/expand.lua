-- shortcuts/expand.lua — One shortcut use expanded
--
-- The filter's stage: an element naming a shortcut becomes the element its
-- terminal handler reads. Its values come from its attributes and identifier,
-- by entry name, then the defaults; those routed to the outer element are its
-- attributes, and the rest reach its templates' elements. A chain's templates
-- fill from the inside out: the innermost takes the use's content into its
-- slot, if it has any, and each next one takes the last's result. One walk over
-- a template does its slot, its routes and its own uses; the native classes the
-- shortcut adds follow its handler class. Its mix-ins become elements around
-- the result (mixins.lua). The use, and each use of its templates, is stamped
-- with the use's citation, and everything else from a template or a value gets
-- the use's position (lib/citation/).
--
-- A value bound to content fills its element as a line of Markdown. Pandoc walks
-- no callback's result, so the uses in a value are expanded here, each checked
-- first, as the manuscript's are.
--
-- uses.lua judges the use. One the load already judged, a template's nested
-- use, skips the checks of the values it hands: they were settled there.

local binds = ks_require("shortcuts.bind")
local citation = ks_require("citation")
local collections = ks_require("collections")
local errors = ks_require("errors")
local forms = ks_require("shortcuts.forms")
local kast = ks_require("ast")
local mixins = ks_require("shortcuts.mixins")
local ns = ks_require("handlers.namespace")
local uses = ks_require("shortcuts.uses")

local M = {}

---@class Handed  what a use hands its shortcut
---@field values table<string, string>  by entry name
---@field written table<string, true>   the entries it writes, which no default fills
---@field unknown string[]              the attributes no entry takes, sorted
---@field nowhere string[]              the attributes naming an entry with nowhere to go in the form, sorted
---@field passed table<string, string>  the attributes no entry takes and the engine reads, by name
---@field fixed string[]                the attributes naming an entry the shortcut fixes, sorted

---@class Expansion  what every use expands with
---@field compiled table<string, CrossedShortcut>  the loaded compiled table
---@field check fun(el: kast.Attributed)  judges the classes of an element not in a template
---@field joins table<string, true>  the mix-ins
---@field placing table<string, true>  the values being placed, each one's uses still expanding

local SLOT = ns.tag("slot")

--- Sets attribute `attr` of `el` to `value`; `identifier` is Pandoc's field.
---@param el kast.Attributed  a Div, Span or Header
---@param attr string
---@param value string
local function set(el, attr, value)
  if attr == "identifier" then
    el.identifier = value
  else
    el.attributes[attr] = value
  end
end

--- The shortcuts an element's classes name, in class order; nil when it names
--- none.
---@param el kast.Attributed  a Div, Span or Header
---@param compiled table<string, CrossedShortcut>
---@return string[]|nil
local function named(el, compiled)
  local found
  for _, class in ipairs(el.classes) do
    if compiled[class] then
      found = found or {}
      found[#found + 1] = class
    end
  end
  return found
end

--- What a use of `el` in `form` hands its shortcut `c`. An identifier, written
--- as #id or as an attribute, is a value when an entry takes it and the form
--- doesn't keep it. An #id with nowhere to go stays on the element, so a link to
--- it works.
---@param el kast.Attributed  a Div, Span or Header
---@param c CrossedShortcut
---@param form Form
---@return Handed
local function handed_by(el, c, form)
  local handed = { values = {}, written = {}, unknown = {}, nowhere = {}, passed = {} }
  local nowhere = c.nowhere[form]
  -- As a set: an identifier may come twice, as #id and as an attribute.
  local fixed = {}
  --- Files attribute `k` as passed on, unknown, fixed, with nowhere to go, or a
  --- written value.
  ---@param k string
  ---@param v string
  local function take(k, v)
    local entry = c.entries[k]
    if entry and entry.const then
      fixed[k] = true
    elseif entry and not nowhere[k] then
      handed.values[k], handed.written[k] = v, true
    elseif c.passes[form][k] then
      handed.passed[k] = v
    elseif entry then
      handed.nowhere[#handed.nowhere + 1] = k
    else
      handed.unknown[#handed.unknown + 1] = k
    end
  end
  local id_lands = c.entries.identifier and not nowhere.identifier
  if id_lands and el.identifier ~= "" and not forms.keeps(form, "identifier") then
    take("identifier", el.identifier)
  end
  for k, v in pairs(el.attributes) do
    if forms.keeps(form, k) then
      handed.unknown[#handed.unknown + 1] = k
    elseif not citation.owns(k) then
      take(k, v)
    end
  end
  table.sort(handed.unknown)
  table.sort(handed.nowhere)
  handed.fixed = collections.sorted_keys(fixed)
  return handed
end

--- Whether template element `el` is the slot, taking the tag off it.
---@param el kast.Attributed  a Div, Span or Header
---@return boolean
local function untag_slot(el)
  for i, class in ipairs(el.classes) do
    if class == SLOT then
      table.remove(el.classes, i)
      return true
    end
  end
  return false
end

--- The target that finds template element `el`, as compile wrote it there, taken
--- off, since no handler reads one. This walk visits spans first, so an element's
--- place in it doesn't say which one it is.
---@param el kast.Attributed  a Div, Span or Header
---@return string|nil
local function take_target(el)
  local target = el.attributes[binds.NAME]
  el.attributes[binds.NAME] = nil
  return target
end

--- One template filled: `content` in its slot, if there is any, its routed
--- values set by `route`, and each element expanded by `nest`. One a value fills
--- with nothing is left out.
---@param layer CrossedLayer
---@param form TemplatedForm
---@param content kast.Blocks|kast.Inlines
---@param cited Citation  the use's, whose position the template's elements take
---@param route fun(target: kast.Attributed, target_form: Form, entry_names: string[]): boolean
---@param nest fun(child: table, child_form: Form): table|nil
---@return kast.Blocks|kast.Inlines
local function fill(layer, form, content, cited, route, nest)
  local has_content = #content > 0
  --- A template element, the content in it if it is the slot, its routed values
  --- set, then expanded if it names a shortcut.
  ---@param child kast.Attributed  a Div, Span or Header
  ---@return kast.Attributed|table  a Div, Span or Header; an empty list to leave it out
  local function visit(child)
    if untag_slot(child) and has_content then
      forms.put(child, content)
    end
    local child_form = forms.of(child.t) or error("expand: a template's " .. child.t .. " has no form")
    local target = take_target(child)
    if route(child, child_form, layer.routes[target] or {}) then
      return {}
    end
    return nest(child, child_form) or child
  end
  -- Positions go on the template, before it is filled. The filled result also holds
  -- the author's content, which has its own and would be walked again at each level
  -- of nesting, and a value in it may be a plain list, which no walk takes.
  local template = citation.positioned(layer.tagged, cited)
  local filter = { Span = visit, Div = visit, Header = visit }
  return forms.walk(form, template, filter)
end

--- Sets the use's values on the element and routes them into its templates, a
--- default filling each entry the use doesn't write; `nest` expands each
--- template element, and `line` reads a value that fills one.
---@param el kast.Attributed  a Div, Span or Header
---@param c CrossedShortcut
---@param form Form
---@param handed Handed
---@param cited Citation  the use's
---@param nest fun(child: table, child_form: Form): table|nil
---@param line fun(value: string): kast.Inlines
local function apply(el, c, form, handed, cited, nest, line)
  local values, written = handed.values, handed.written
  -- An identifier an entry takes leaves the element for wherever it routes.
  if written.identifier then
    el.identifier = ""
  end
  for entry_name, entry in pairs(c.entries) do
    if not written[entry_name] then
      values[entry_name] = entry.default
    end
  end
  --- Sets on `target`, in `target_form`, each value `entry_names` routes there,
  --- but an attribute the form keeps.
  ---@param target kast.Attributed  a Div, Span or Header
  ---@param target_form Form
  ---@param entry_names string[]
  ---@return boolean  whether a value filled it with nothing
  local function route(target, target_form, entry_names)
    local emptied = false
    for _, entry_name in ipairs(entry_names) do
      local value, attr = values[entry_name], c.entries[entry_name].attr
      if value ~= nil and attr == forms.CONTENT then
        local inlines = line(value)
        forms.put(target, forms.holding(target_form, inlines))
        emptied = #inlines == 0
      elseif value ~= nil and not forms.keeps(target_form, attr) then
        set(target, attr, value)
      end
    end
    return emptied
  end

  el.attributes = handed.passed
  route(el, form, c.outer)
  -- A heading has no template: its text is its content.
  local layers = c.layers[form]
  if not layers then
    return
  end
  ---@cast form TemplatedForm
  -- Pandoc walks no callback's result, so what a layer expanded isn't expanded
  -- again in the next.
  local content = el.content
  for _, layer in ipairs(layers) do
    content = fill(layer, form, content, cited, route, nest)
  end
  el.content = content
end

local checked

--- What expanding one use needs to know about it.
---@class UseContext
---@field cited Citation  what a diagnostic cites: the author's use, even for one in a template
---@field nested boolean  a template's own, its values judged at load
---@field report table    errors.bind's handle for the element

--- `value` read as a line, each use in it expanded; refused when one leads back
--- to the value.
---@param x Expansion
---@param value string
---@param name string  the shortcut it fills an element of
---@param use UseContext
---@return kast.Inlines
local function placed(x, value, name, use)
  if x.placing[value] then
    uses.refuse_loop(name, value, use.report)
  end
  x.placing[value] = true
  local written = citation.positioned(kast.read_inlines(value), use.cited)
  local inlines = kast.walk_inlines(written, {
    Span = function(el)
      return checked(x, el, "span")
    end,
  })
  x.placing[value] = nil
  return inlines
end

local expanded

--- Expands `el` through shortcut `name`, in place: checks the values it writes,
--- fills the shortcut's templates, and swaps its class for the handler's.
---@param x Expansion
---@param el kast.Attributed  a Div, Span or Header
---@param form Form
---@param name string  the shortcut
---@param use UseContext
local function expand_as(x, el, form, name, use)
  local c, has_content = x.compiled[name], #el.content > 0
  uses.refuse_form(c, name, form, has_content, use.report)
  local handed = handed_by(el, c, form)
  if not use.nested then
    uses.judge_values(c, name, form, handed, use.report)
  end
  --- A template's own use expanded, its values judged at load.
  ---@param child kast.Attributed  a Div, Span or Header
  ---@param child_form Form
  ---@return kast.Attributed|nil  a Div, Span or Header, or nil
  local function nest(child, child_form)
    return expanded(x, child, child_form, use.cited)
  end
  --- A value that fills an element, as `placed` reads it.
  ---@param value string
  ---@return kast.Inlines
  local function line(value)
    return placed(x, value, name, use)
  end
  apply(el, c, form, handed, use.cited, nest, line)
  for i, class in ipairs(el.classes) do
    if class == name then
      el.classes[i] = ns.reserved(c.handler)
      break
    end
  end
  -- A mix-in written twice counts once.
  kast.without_class(el, name)
  for _, class in ipairs(c.classes) do
    if not el.classes:includes(class) then
      el.classes:insert(class)
    end
  end
  citation.stamp(el, use.cited)
end

--- `content` in an element of mix-in `name`, expanded as if the author had written
--- it.
---@param x Expansion
---@param content kast.Block[]|kast.Inlines
---@param form TemplatedForm
---@param name string
---@param use UseContext
---@return kast.Attributed  a Div or Span
local function holding(x, content, form, name, use)
  local el = forms.build(form, content, kast.Attr("", { name }))
  expand_as(x, el, form, name, use)
  return el
end

--- `content` in an element of each of `mixed`, the first innermost.
---@param x Expansion
---@param content kast.Block[]|kast.Inlines
---@param form TemplatedForm
---@param mixed string[]  mix-ins
---@param use UseContext
---@return kast.Block[]|kast.Inlines
local function wrapped(x, content, form, mixed, use)
  for _, name in ipairs(mixed) do
    content = { holding(x, content, form, name, use) }
  end
  return content
end

--- `el`, already expanded, with its mix-ins added around it or around its content.
---@param x Expansion
---@param el kast.Attributed  a Div, Span or Header
---@param form Form
---@param c CrossedShortcut|nil  the shortcut it expanded as; nil for none
---@param mixed string[]  mix-ins
---@param use UseContext
---@return kast.Attributed
local function mixed_in(x, el, form, c, mixed, use)
  if #mixed == 0 then
    return el
  end
  if mixins.within(form, c) then
    el.content = wrapped(x, el.content, forms.around_content(form), mixed, use)
    return el
  end
  ---@cast form TemplatedForm
  local outermost = wrapped(x, { el }, form, mixed, use)[1]
  ---@cast outermost kast.Attributed
  return outermost
end

--- The context of the use `el`.
---@param el kast.Attributed  a Div, Span or Header
---@param outer Citation|nil  as `expanded` takes it
---@return UseContext
local function use_of(el, outer)
  local cited = outer or citation.capture(el)
  return {
    cited = cited,
    nested = outer ~= nil,
    report = errors.bind(function()
      return citation.describe(el, cited)
    end),
  }
end

--- The element `el`, used in `form`, expanded through the shortcuts it names;
--- nil when it names none.
---@generic T: kast.Attributed
---@param x Expansion
---@param el T  a Div, Span or Header
---@param form Form
---@param outer Citation|nil  the citation of the use a template's own expands for,
---                           its values judged at load
---@return T|nil  what it expands to; nil when it names none
function expanded(x, el, form, outer)
  -- Most elements name none; they allocate nothing.
  if not named(el, x.compiled) then
    return nil
  end
  forms.restore_classes(el)
  local names = named(el, x.compiled)
  ---@cast names -nil
  local use = use_of(el, outer)
  local shortcuts, around = mixins.part(names, form, x.joins)
  for _, name in ipairs(around) do
    kast.without_class(el, name)
  end
  -- A heading that names only mix-ins has no shortcut of its own.
  local shortcut = #shortcuts > 0 and uses.one(shortcuts, use.report) or nil
  if shortcut then
    expand_as(x, el, form, shortcut, use)
  end
  local c = shortcut and x.compiled[shortcut]
  return mixed_in(x, el, form, c, mixins.wrapping(around, c, x.compiled), use)
end

--- An element of the manuscript, or of a value: its classes checked, then
--- expanded if it names a shortcut.
---@generic T: kast.Attributed
---@param x Expansion
---@param el T  a Div, Span or Header
---@param form Form
---@return T|nil  `el`, expanded; nil when it names none
function checked(x, el, form)
  x.check(el)
  return expanded(x, el, form)
end

--- The mix-ins among the shortcuts of `compiled`.
---@param compiled table<string, CrossedShortcut>
---@return table<string, true>
local function joining(compiled)
  local joins = {}
  for name, c in pairs(compiled) do
    joins[name] = c.mixin or nil
  end
  return joins
end

--- The expander of the uses naming a shortcut of `compiled`.
---@param compiled table<string, CrossedShortcut>  the loaded compiled table
---@param check fun(el: kast.Attributed)  judges the classes of an element
---@return Expander
function M.new(compiled, check)
  local x = { compiled = compiled, check = check, joins = joining(compiled), placing = {} }
  ---@class Expander
  local expander = {}

  --- The element `el`, used in `form`: its classes checked, then expanded
  --- through the shortcut it names.
  ---@generic T: kast.Attributed
  ---@param el T  a Div, Span or Header
  ---@param form Form
  ---@return T|nil  `el`, expanded; nil when it names none
  function expander.element(el, form)
    return checked(x, el, form)
  end

  return expander
end

return M
