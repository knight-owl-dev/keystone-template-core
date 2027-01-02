-- shortcuts/judge.lua — What each definition gets wrong
--
-- A stage of the shortcuts compiler. Per shortcut it finds what its
-- definition breaks, as verdicts check reports: routes and slots naming what a
-- template lacks, attributes nothing guarantees, what a template hands the
-- shortcuts it names, forms nothing renders, and what the entries' validators
-- refuse of the values a definition writes. It reads the resolved definitions,
-- the compiled records, and what accepts derived, all complete before it runs,
-- so no verdict depends on the order shortcuts are judged in. It reports
-- nothing: check owns the diagnostics, and asks the source who wrote what.

local accepts = ks_require("shortcuts.accepts")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")
local forms = ks_require("shortcuts.forms")
local resolve = ks_require("shortcuts.resolve")
local templates = ks_require("shortcuts.templates")
local validation = ks_require("validation")

local M = {}

---@class Verdicts  what a shortcut's definition breaks, for check to report
---@field lost { entry: string, key: string }[]   entries it routes to a key none of its own templates has
---@field unmet string[]                   handler-required attributes no entry guarantees
---@field nested Nested[]                  per template element naming one shortcut, its layers' included
---@field multi { form: TemplatedForm, origin: Origin, at: integer, shortcuts: string[] }[]   elements naming two or more
---@field collisions { target: string, attr: string, entries: string[] }[]   entries routed to one attribute
---@field unrendered Form[]                declared forms the handler has no hook for
---@field dropped TemplatedForm[]          its own templates, on a handler that takes no content
---@field no_room TemplatedForm[]         its own templates, inside a parent's with no slot
---@field slot_named string|nil            its `content`, when one of its templates lacks it or it has none
---@field forms_origin Origin|nil          who declared the forms
---@field content_origin Origin|nil        who wrote its `content`
---@field template_origin table<TemplatedForm, Origin>   who wrote each of its own templates
---@field validation ValidationVerdicts

---@class Nested  a template element naming one shortcut, read from that shortcut's records
---@field form TemplatedForm              the template's form
---@field origin Origin                    who wrote the template
---@field at integer                       index into the template's elements
---@field routed string[]                  outer entries routed to it, sorted
---@field shortcut string
---@field renders Form                     the element's form
---@field unmet string[]                   its required entries nothing guarantees
---@field refused { attr: string, origin: Origin }[]   values it can't take, baked or routed
---@field fixed { attr: string, origin: Origin }[]     values for entries it fixes, baked or routed
---@field content_refused boolean          it holds content its template for this form refuses
---@field form_refused boolean             it can't render this form

---@class ValidationVerdicts  what the entries' validators refuse of what a definition writes
---@field refusals table<string, ParseRefusal>   per entry, the parse's refusal of its own declaration
---@field named_source { entry: string, source: Rejection|nil }[]   a project declaration naming a source
---@field outside { declared: Origin, outers: OutsideFact[] }[]   a declaration it writes, outside those below
---@field rejected { entry: string, field: "default"|"const", value: string, origin: Origin, by: Origin,
---  rejection: Rejection }[]              a definition's value its entry refuses
---@field baked { form: Form, origin: Origin, shortcut: string, attr: string, value: string, by: Origin, rejection: Rejection }[]
---@field undeclared { entry: string, accepts: string }[]   a fronting entry declaring nothing on a domain

---@class OutsideFact  a validator below that a declaration takes values outside of
---@field origin Origin|nil                who wrote it, if anyone
---@field inherited Rejection              what it takes
---@field values string[]|nil              the declaration's values it rejects; nil when that's a rule, which has none

---@class JudgeContext  what every shortcut's judgment reads
---@field resolved table<string, Resolved>
---@field compiled table<string, Compiled>
---@field facts table<TemplatedForm, table<string, TemplateFacts>>
---@field names Names
---@field handlers table<string, HandlerContract>
---@field derived Derivations

---@class TemplateUse  a template element naming one shortcut, in one of the outer shortcut's layers
---@field form TemplatedForm              the template's form
---@field origin Origin                    who wrote the template
---@field slot integer|nil                 the template's slot
---@field at integer                       index into the template's elements
---@field el TemplateElement
---@field routed string[]                  outer entries routed to it, sorted
---@field n Resolved                       the nested shortcut

--- The entries of `names`, in its order.
---@param entries table<string, Entry>
---@param names string[]
---@return Entry[]
local function entries_of(entries, names)
  local out = {}
  for i, name in ipairs(names) do
    out[i] = entries[name]
  end
  return out
end

--- Whether entry `name` of `c` has nowhere to put its value in `form` alone:
--- another form takes it, so a use in this one warns, not the definition.
---@param c Compiled
---@param name string
---@param form Form
---@return boolean
local function strands_here(c, name, form)
  if not c.nowhere[form][name] then
    return false
  end
  for _, nowhere in pairs(c.nowhere) do
    if not nowhere[name] then
      return true
    end
  end
  return false
end

--- Every value outer shortcut `c`'s template hands the element of `use`, by
--- attribute: baked into the template, or routed over what's baked; and the
--- baked ones, as a set; and whether a route fills its content, which is no
--- attribute. A route its own form strands hands nothing.
---@param c Compiled
---@param use TemplateUse
---@return table<string, { attr: string, origin: Origin }> handed
---@return table<string, true> baked
---@return boolean filled
local function handed_values(c, use)
  local el, origin = use.el, use.origin
  local handed, baked, filled = {}, {}, false
  --- `attr` handed by `from`. An attribute the element keeps is neither handed nor baked.
  ---@param attr string
  ---@param from Origin
  local function hand(attr, from)
    if forms.keeps(el.form, attr) then
      return
    end
    handed[attr] = { attr = attr, origin = from }
  end
  for attr in pairs(el.attributes) do
    if templates.baked(el, attr) ~= nil then
      hand(attr, origin)
      baked[attr] = true
    end
  end
  if templates.baked(el, "identifier") ~= nil then
    hand("identifier", origin)
    baked.identifier = true
  end
  for _, name in ipairs(use.routed) do
    local entry = c.entries[name]
    if entry.attr == forms.CONTENT then
      filled = true
    elseif not strands_here(c, name, use.form) then
      hand(entry.attr, entry.origin.bind)
    end
  end
  return handed, baked, filled
end

--- The handed values nested shortcut `n` refuses, having no entry for them or
--- nowhere to put one in `form`, and those for entries it fixes, each in
--- attribute order. Every element takes an identifier, and what `n` passes on.
---@param handed table<string, { attr: string, origin: Origin }>  as handed_values gives them
---@param n Compiled
---@param form Form
---@return { attr: string, origin: Origin }[] refused
---@return { attr: string, origin: Origin }[] fixed
local function refused_and_fixed(handed, n, form)
  local refused, fixed, nowhere = {}, {}, n.nowhere[form] or {}
  for _, attr in ipairs(collections.sorted_keys(handed)) do
    local entry = n.entries[attr]
    local lands = entry ~= nil and not nowhere[attr]
    local kept = attr == "identifier" or n.passes[form][attr]
    if entry and entry.const then
      fixed[#fixed + 1] = handed[attr]
    elseif not lands and not kept then
      refused[#refused + 1] = handed[attr]
    end
  end
  return refused, fixed
end

--- A nested shortcut's verdicts at a use in outer shortcut `r`'s template, and
--- the attributes the template bakes on its element, as a set.
---@param ctx JudgeContext
---@param r Resolved
---@param use TemplateUse
---@return Nested
---@return table<string, true> baked
local function nested_of(ctx, r, use)
  local el, n = use.el, ctx.compiled[use.n.name]
  local renders = el.form
  local handed, baked, filled = handed_values(ctx.compiled[r.name], use)
  local refused, fixed = refused_and_fixed(handed, n, renders)
  -- A heading's text is its own: nothing a template could refuse.
  local has_content = not el.empty or use.slot == use.at or filled
  local holds_content = forms.templated(renders) and has_content
  return {
    form = use.form,
    origin = use.origin,
    at = use.at,
    shortcut = n.name,
    renders = renders,
    routed = use.routed,
    unmet = contracts.missing(n.requires[renders] or {}, entries_of(r.entries, use.routed), baked),
    refused = refused,
    fixed = fixed,
    content_refused = holds_content and n.refuses[renders] ~= nil,
    form_refused = not n.renders[renders],
  },
    baked
end

--- The values a template bakes on `use.el` its shortcut's entries reject, each
--- with every narrowing that rejects it; none from a derivation reaching a
--- template cycle, or in a form the shortcut doesn't render.
---@param ctx JudgeContext
---@param use TemplateUse
---@param baked table<string, true>  the attributes the template bakes on `use.el`
---@return { form: Form, origin: Origin, shortcut: string, attr: string, value: string, by: Origin, rejection: Rejection }[]
local function rejected_baked(ctx, use, baked)
  local out = {}
  for _, attr in ipairs(collections.sorted_keys(baked)) do
    local entry = use.n.entries[attr]
    local per_form = entry and not entry.const and ctx.derived.entries[use.n.name][attr]
    local derived = per_form and per_form[use.el.form]
    local value = derived and not derived.tainted and templates.baked(use.el, attr)
    if derived and value then
      for _, found in ipairs(validation.rejecting(derived.accepts, value)) do
        out[#out + 1] = {
          form = use.form,
          origin = use.origin,
          shortcut = use.n.name,
          attr = attr,
          value = value,
          by = found.validator.origin,
          rejection = found.rejection,
        }
      end
    end
  end
  return out
end

--- The elements naming shortcuts in `layer`, one of `r`'s for `form`, recorded
--- in `v`: one naming two or more as `multi`, one naming one as `nested`, with what
--- its entries refuse of the values the template bakes.
---@param ctx JudgeContext
---@param r Resolved
---@param v Verdicts
---@param form TemplatedForm
---@param layer CompiledLayer
local function record_uses(ctx, r, v, form, layer)
  local template, uses = ctx.facts[form][layer.markdown], ctx.names.uses[form][layer.markdown]
  for at, el in ipairs(template.elements) do
    local shortcuts = uses[at]
    if #shortcuts > 1 then
      table.insert(v.multi, { form = form, origin = layer.origin, at = at, shortcuts = { table.unpack(shortcuts) } })
    elseif #shortcuts == 1 then
      local use = {
        form = form,
        origin = layer.origin,
        slot = layer.slot,
        at = at,
        el = el,
        routed = layer.routes[el.key] or {},
        n = ctx.resolved[shortcuts[1]],
      }
      local nested, baked = nested_of(ctx, r, use)
      table.insert(v.nested, nested)
      for _, rejected in ipairs(rejected_baked(ctx, use, baked)) do
        table.insert(v.validation.baked, rejected)
      end
    end
  end
end

--- The entries `r`'s definition routes to a key none of its own templates has,
--- in name order.
---@param ctx JudgeContext
---@param r Resolved
---@return { entry: string, key: string }[]
local function lost_of(ctx, r)
  local keys, out = {}, {}
  for _, form in ipairs(forms.TEMPLATED) do
    local own = resolve.layer_of(r, form, r.name)
    for key in pairs(own and templates.keys(ctx.facts[form][own.markdown]) or {}) do
      keys[key] = true
    end
  end
  for _, name in ipairs(collections.sorted_keys(r.entries)) do
    local entry = r.entries[name]
    if entry.layer == r.name and not keys[entry.target] then
      out[#out + 1] = { entry = name, key = entry.target }
    end
  end
  return out
end

--- What the template `c`'s own definition writes for `form` breaks, recorded in
--- `v`.
---@param c Compiled
---@param v Verdicts
---@param form TemplatedForm
---@param own CompiledLayer
---@param outer CompiledLayer|nil  the one it goes into
local function judge_own(c, v, form, own, outer)
  v.template_origin[form] = own.origin
  if own.content ~= nil and own.slot == nil then
    v.slot_named = own.content
  end
  if not c.takes_content then
    table.insert(v.dropped, form)
  elseif outer and outer.slot == nil then
    table.insert(v.no_room, form)
  end
end

--- What each of `r`'s layers breaks, recorded in `v`; a `content` with no
--- template of its own to name into is a verdict too.
---@param ctx JudgeContext
---@param r Resolved
---@param v Verdicts
local function judge_templates(ctx, r, v)
  local c = ctx.compiled[r.name]
  for _, form in ipairs(forms.TEMPLATED) do
    local layers = c.layers[form] or {}
    for i, layer in ipairs(layers) do
      if layer.def == r.name then
        judge_own(c, v, form, layer, layers[i + 1])
      end
      record_uses(ctx, r, v, form, layer)
    end
  end
  if r.content ~= nil and next(v.template_origin) == nil then
    v.slot_named = r.content
  end
end

--- Entries routed to one attribute of one target in one definition's
--- templates, in a fixed order.
---@param entries table<string, Entry>
---@return { target: string, attr: string, entries: string[] }[]
local function collisions(entries)
  local by = {}
  for _, name in ipairs(collections.sorted_keys(entries)) do
    local entry = entries[name]
    local at = table.concat({ entry.layer or "", entry.target, entry.attr }, "\0")
    by[at] = by[at] or { target = entry.target, attr = entry.attr, entries = {} }
    table.insert(by[at].entries, name)
  end
  local out = {}
  for _, at in ipairs(collections.sorted_keys(by)) do
    if #by[at].entries > 1 then
      out[#out + 1] = by[at]
    end
  end
  return out
end

--- The forms `r` renders that its handler has no hook for.
---@param r Resolved
---@param handler HandlerContract
---@return Form[]
local function unrendered(r, handler)
  local out = {}
  for _, form in ipairs(forms.ALL) do
    if r.forms[form] and not handler.forms[form] then
      out[#out + 1] = form
    end
  end
  return out
end

--- What a declaration `v` lies outside: per outer, who wrote it, if anyone,
--- what it takes, and the values of `v` it rejects.
---@param v Validator           the declaration, resolved
---@param outers Validator[]    those below it that it isn't within
---@return OutsideFact[]
local function outside_of(v, outers)
  local out = {}
  for i, g in ipairs(outers) do
    out[i] = {
      origin = g.origin,
      inherited = validation.describe(g),
      values = validation.beyond(v, g),
    }
  end
  return out
end

--- Entry `name`'s derivations a verdict is read from, each once with the form it
--- came from: a class route derives alike in every form. What one reaching a
--- template cycle finds depends on where the walk entered it, so it gives
--- none: check refuses the cycle.
---@param ctx JudgeContext
---@param r Resolved
---@param name string
---@return { form: Form, derived: EntryDerivation }[]
local function judged(ctx, r, name)
  local per_form, out, seen = ctx.derived.entries[r.name][name], {}, {}
  for _, form in ipairs(forms.ALL) do
    local derived = per_form[form]
    if derived and not derived.tainted and not seen[derived] then
      seen[derived] = true
      out[#out + 1] = { form = form, derived = derived }
    end
  end
  return out
end

--- Entry `name` at the fragment fronting a handler, declaring nothing on an
--- attribute with a domain, recorded in `v`.
---@param ctx JudgeContext
---@param r Resolved
---@param v ValidationVerdicts
---@param name string
local function judge_undeclared(ctx, r, v, name)
  local e = r.entries[name]
  if e.declaration == nil and accepts.domain(ctx.derived.domains, r, e) ~= nil then
    v.undeclared[#v.undeclared + 1] = { entry = name, accepts = ctx.derived.named[r.handler][e.attr] }
  end
end

--- The declaration this definition writes on entry `name`, recorded in `v`: one
--- naming a source, with what the source takes when there is one, or naming nothing
--- usable; and per derivation, the validators below it that it takes a value
--- outside of. One it carries is judged where it was written.
---@param ctx JudgeContext
---@param r Resolved
---@param v ValidationVerdicts
---@param name string
local function judge_declaration(ctx, r, v, name)
  local e = r.entries[name]
  local origin = e.origin.accepts
  if e.declaration == nil or not origin or origin.def ~= r.name then
    return
  end
  local source = origin.table == "project" and validation.source_named(e.declaration)
  local derivations = judged(ctx, r, name)
  if source then
    local named = ctx.derived.sources[source]
    v.named_source[#v.named_source + 1] = { entry = name, source = named and validation.describe(named) }
  else
    v.refusals[name] = derivations[1] and derivations[1].derived.refusal
  end
  for _, at in ipairs(derivations) do
    local outside = at.derived.outside
    if outside and #outside > 0 then
      table.insert(v.outside, { declared = origin, outers = outside_of(at.derived.declared, outside) })
    end
  end
end

--- Entry `name`'s default or const, per form, with each validator rejecting it,
--- recorded in `v`.
---@param ctx JudgeContext
---@param r Resolved
---@param v ValidationVerdicts
---@param name string
local function judge_value(ctx, r, v, name)
  local e = r.entries[name]
  if e.default == nil then
    return
  end
  local field = e.const and "const" or "default"
  for _, at in ipairs(judged(ctx, r, name)) do
    for _, found in ipairs(validation.rejecting(at.derived.accepts, e.default)) do
      table.insert(v.rejected, {
        entry = name,
        field = field,
        value = e.default,
        origin = e.origin[field],
        by = found.validator.origin,
        rejection = found.rejection,
      })
    end
  end
end

--- What each entry's validators refuse of what `r` writes, recorded in `v`.
---@param ctx JudgeContext
---@param r Resolved
---@param v ValidationVerdicts
local function judge_entries(ctx, r, v)
  local fronting = ctx.names.parents[r.name] == nil
  for _, name in ipairs(collections.sorted_keys(r.entries)) do
    if fronting then
      judge_undeclared(ctx, r, v, name)
    end
    judge_declaration(ctx, r, v, name)
    judge_value(ctx, r, v, name)
  end
end

--- Resolved shortcut `r`'s verdicts.
---@param ctx JudgeContext
---@param r Resolved
---@return Verdicts
local function judge(ctx, r)
  local handler = ctx.handlers[r.handler]
  local c = ctx.compiled[r.name]
  local v = {
    lost = lost_of(ctx, r),
    unmet = contracts.missing(
      collections.sorted_keys(collections.set_of(handler.required)),
      entries_of(r.entries, c.outer)
    ),
    nested = {},
    multi = {},
    collisions = collisions(r.entries),
    unrendered = unrendered(r, handler),
    dropped = {},
    no_room = {},
    forms_origin = r.forms_origin,
    content_origin = r.content_origin,
    template_origin = {},
    validation = { refusals = {}, outside = {}, rejected = {}, baked = {}, named_source = {}, undeclared = {} },
  }
  judge_templates(ctx, r, v)
  judge_entries(ctx, r, v.validation)
  return v
end

--- Every resolved shortcut's verdicts.
---@param resolved table<string, Resolved>
---@param compiled table<string, Compiled>
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param names Names
---@param handlers table<string, HandlerContract>
---@param derived Derivations  as accepts derived them
---@return table<string, Verdicts>
function M.all(resolved, compiled, facts, names, handlers, derived)
  local ctx = {
    resolved = resolved,
    compiled = compiled,
    facts = facts,
    names = names,
    handlers = handlers,
    derived = derived,
  }
  local out = {}
  for name, r in pairs(resolved) do
    out[name] = judge(ctx, r)
  end
  return out
end

return M
