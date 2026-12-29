-- shortcuts/accepts.lua — What each entry accepts, per form
--
-- A stage of the shortcuts compiler: every entry's validators in each
-- form its shortcut renders, whether its value lands there, and whether a
-- rejected one leaves a required attribute with nothing standing in. Compile
-- hands them to expansion; judge holds what a definition writes to them. A
-- handler publishes its domain as sources; an entry's declaration, its own or carried with its route,
-- parses against them and resolves for the book; a template route follows into
-- the nested shortcuts its elements name. A declaration an entry writes is held
-- within what lies below it — the route's, the handler's domain at a fragment
-- fronting one, the nested entries' — and narrowed to it. It reads resolved
-- records alone; a template cycle, which check refuses, resolves to none on a
-- revisit. It judges nothing: a declaration's refusal, and what it lies
-- outside, are data judge reads.

local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local ns = ks_require("handlers.namespace")
local resolve = ks_require("shortcuts.resolve")
local templates = ks_require("shortcuts.templates")
local validation = ks_require("validation")

local M = {}

---@alias Stands "all"|"some"  how much of a template has a value of its own where one is rejected

---@class EntryDerivation  what an entry accepts in one form
---@field accepts Validator[]           the validators a value it takes passes; empty: any text
---@field lands boolean                 whether anything takes its value; false along a route reaching no element, or
---                                     only nested entries whose own value doesn't land
---@field vital boolean                 whether a rejected value leaves a required attribute with nothing standing in
---@field stands Stands|nil       along a template route with no default: whether the template's own value stands
---                                     in for a rejected one at every element it reaches, at some, or at none
---@field refusal ParseRefusal|nil      a declaration it writes naming nothing usable, as validation.parse refuses it
---@field declared Validator|nil        the declaration it writes, resolved
---@field outside Validator[]|nil       the validators below it that the declaration isn't within
---@field tainted true|nil              it reached a template cycle

---@class Derivations  what every entry accepts, and the sources it was derived from
---@field sources table<string, Validator>                  by name, resolved
---@field domains table<string, table<string, Validator>>   handler → attribute → resolved validator
---@field named table<string, table<string, string>>        handler → attribute → the source a fragment names it by
---@field entries table<string, table<string, table<Form, EntryDerivation>>>   shortcut → entry → per form it renders

---@class DeriveContext  what a derivation reads
---@field resolved table<string, Resolved>
---@field facts table<TemplatedForm, table<string, TemplateFacts>>
---@field names Names
---@field handlers table<string, HandlerContract>
---@field context ValidationContext
---@field sources table<string, Validator>
---@field domains table<string, table<string, Validator>>

--- The sources handlers publish, and each handler's domain resolved. A domain
--- names rules and context sources alone, so no handler's depends on another's;
--- naming anything else is a mis-declared contract. Each is published as
--- `ks-<handler>@<attr>`, in the namespace reserved for the system, so no
--- rule's name collides with it.
---@param handlers table<string, HandlerContract>
---@param context ValidationContext  the per-book data a context source resolves from
---@return table<string, Validator> sources  by name, resolved
---@return table<string, table<string, Validator>> domains  handler → attribute → resolved validator
---@return table<string, table<string, string>> names  handler → attribute → the source a fragment names it by
function M.sources(handlers, context)
  local sources, domains, names = {}, {}, {}
  for _, handler in ipairs(collections.sorted_keys(handlers)) do
    domains[handler], names[handler] = {}, {}
    for _, attr in ipairs(collections.sorted_keys(handlers[handler].domain)) do
      local declaration = handlers[handler].domain[attr]
      local where = "divs/" .. handler .. "/handler.lua: `domain`." .. attr
      local v, refusal = validation.parse(declaration, nil, "domain")
      if not v then
        refusal = refusal or error("validation.parse gave neither a validator nor a refusal")
        local why = refusal.id == "keywords"
            and "'s keywords name " .. tostring(refusal.name) .. ", which holds no values"
          or " names " .. tostring(refusal.name) .. ", which is no rule or context source"
        error(where .. why, 0)
      end
      local name = ns.reserved(handler) .. "@" .. attr
      if sources[name] then
        error(where .. " publishes " .. name .. ", which another domain holds", 0)
      end
      local resolved = validation.resolve(v, context)
      domains[handler][attr], sources[name], names[handler][attr] = resolved, resolved, name
    end
  end
  return sources, domains, names
end

--- The domain entry `e` of resolved shortcut `r` reaches through a class route,
--- if any.
---@param domains table<string, table<string, Validator>>  as sources returns them
---@param r Resolved
---@param e Entry
---@return Validator|nil
function M.domain(domains, r, e)
  return e.target == "class" and domains[r.handler][e.attr] or nil
end

--- Each entry's derivation in a form, memoized: `of(name, entry_name, form)`.
---@param ctx DeriveContext
---@return fun(name: string, entry_name: string, form: Form): EntryDerivation
function M.deriver(ctx)
  local memo, visiting = {}, {}
  local of

  --- A derivation's identity. A class route reads no template, so every form
  --- derives alike.
  ---@param name string        the shortcut
  ---@param entry_name string
  ---@param form Form
  ---@return string
  local function key_of(name, entry_name, form)
    local e = ctx.resolved[name].entries[entry_name]
    return name .. "\0" .. entry_name .. "\0" .. (e.target == "class" and "" or form)
  end

  local reached_memo = {}
  --- The template elements entry `e` of `r` routes to in `form`, each with the
  --- one shortcut it names; nil when it names none or several.
  ---@param r Resolved
  ---@param form Form
  ---@param e Entry  on a template route
  ---@return { el: TemplateElement, n: Resolved|nil }[]
  local function reached_by(r, form, e)
    local memo_key = table.concat({ r.name, form, e.layer, e.target }, "\0")
    if reached_memo[memo_key] then
      return reached_memo[memo_key]
    end
    local layer = resolve.layer_of(r, form, e.layer)
    local markdown = layer and layer.markdown
    local template = markdown and ctx.facts[form][markdown]
    local out = {}
    for i, el in ipairs(template and template.elements or {}) do
      if el.key == e.target then
        local named = ctx.names.uses[form][markdown][i]
        out[#out + 1] = { el = el, n = #named == 1 and ctx.resolved[named[1]] or nil }
      end
    end
    reached_memo[memo_key] = out
    return out
  end

  local declared = {}
  --- A declaration parsed against the sources and resolved for the book, once
  --- per writer and entry; nil and its refusal when it names nothing usable.
  ---@param key string  the writer and entry
  ---@param written Declaration
  ---@return Validator|nil
  ---@return ParseRefusal|nil refusal
  local function declaration(key, written)
    if declared[key] == nil then
      local v, refusal = validation.parse(written, ctx.sources)
      declared[key] = { v = v and validation.resolve(v, ctx.context), refusal = refusal }
    end
    return declared[key].v, declared[key].refusal
  end

  --- What the route below an entry gives, before its own declaration: the
  --- handler's domain, or the nested entries' along a template route, each
  --- once however many elements name it, and a declaration a layer below wrote.
  ---@param r Resolved
  ---@param entry_name string
  ---@param e Entry      the entry `entry_name` names
  ---@param form Form
  ---@return Validator[]
  local function below(r, entry_name, e, form)
    local out = {}
    if e.target == "class" then
      out[#out + 1] = M.domain(ctx.domains, r, e)
    else
      local reached = {}
      for _, at in ipairs(reached_by(r, form, e)) do
        local nested = at.n and at.n.entries[e.attr] and key_of(at.n.name, e.attr, at.el.form)
        if nested and not reached[nested] then
          reached[nested] = true
          for _, v in ipairs(of(at.n.name, e.attr, at.el.form).accepts) do
            out[#out + 1] = v
          end
        end
      end
    end
    for i, below_one in ipairs(e.declarations_below or {}) do
      local v = declaration(r.name .. "\0below\0" .. entry_name .. "\0" .. i, below_one.declaration)
      if v then
        local below_v = (validation.narrow(v, out))
        below_v.origin = below_one.origin
        out[#out + 1] = below_v
      end
    end
    return out
  end

  local required = {}
  --- Whether a handler requires attribute `attr`.
  ---@param handler string
  ---@param attr string
  ---@return boolean
  local function requires(handler, attr)
    required[handler] = required[handler]
      or collections.set_of(ctx.handlers[handler] and ctx.handlers[handler].required or {})
    return required[handler][attr] == true
  end

  --- Whether the template's own value stands in at element `at` for an
  --- attribute `attr` a rejected value leaves: the element's own, or the nested
  --- shortcut's default. An attribute the element's form keeps takes no value,
  --- so none is missed.
  ---@param at { el: TemplateElement, n: Resolved|nil }
  ---@param attr string
  ---@return boolean
  local function stands_at(at, attr)
    local nested = at.n and at.n.entries[attr]
    return forms.keeps(at.el.form, attr) or templates.has_own(at.el, attr) or (nested ~= nil and nested.default ~= nil)
  end

  --- Whether a rejected value leaves a required attribute with nothing standing
  --- in: the entry's default, or the template's own value.
  ---@param r Resolved
  ---@param e Entry
  ---@param form Form
  ---@return boolean
  local function vital(r, e, form)
    if e.default ~= nil then
      return false
    end
    if e.target == "class" then
      return e.required or requires(r.handler, e.attr)
    end
    for _, at in ipairs(reached_by(r, form, e)) do
      local nested = at.n and at.n.entries[e.attr]
      if not stands_at(at, e.attr) and (e.required or (nested and of(at.n.name, e.attr, at.el.form).vital)) then
        return true
      end
    end
    return false
  end

  --- Along a template route with no default, whether the template's own value
  --- stands in at every element the route reaches, at some, or at none.
  ---@param r Resolved
  ---@param e Entry
  ---@param form Form
  ---@return Stands|nil
  local function standing(r, e, form)
    if e.default ~= nil or e.target == "class" then
      return nil
    end
    local reached, stood = 0, 0
    for _, at in ipairs(reached_by(r, form, e)) do
      reached = reached + 1
      if stands_at(at, e.attr) then
        stood = stood + 1
      end
    end
    if stood == 0 then
      return nil
    end
    return stood == reached and "all" or "some"
  end

  --- Whether an entry's value lands in `form`: on the outer element, or on a
  --- template element that takes it. A nested shortcut takes what its own entry
  --- lands; one with no such entry, or fixing it, is judge's to refuse.
  ---@param r Resolved
  ---@param e Entry
  ---@param form Form
  ---@return boolean
  local function lands(r, e, form)
    if e.target == "class" then
      return true
    end
    for _, at in ipairs(reached_by(r, form, e)) do
      local nested = at.n and at.n.entries[e.attr]
      local unasked = forms.takes_unasked(at.el.form, e.attr)
      if unasked or not nested or nested.const or of(at.n.name, e.attr, at.el.form).lands then
        return true
      end
    end
    return false
  end

  --- An entry's derivation. A declaration taking values that what lies below
  --- rejects is `outside` it, and both bind: the validators it isn't within
  --- stay beside it.
  ---@param r Resolved
  ---@param entry_name string
  ---@param form Form
  ---@return EntryDerivation
  local function derive(r, entry_name, form)
    local e = r.entries[entry_name]
    local out = {
      accepts = below(r, entry_name, e, form),
      lands = lands(r, e, form),
      vital = vital(r, e, form),
      stands = standing(r, e, form),
    }
    if e.declaration == nil then
      return out
    end
    local v, refusal = declaration(r.name .. "\0" .. entry_name, e.declaration)
    if not v then
      out.refusal = refusal
      return out
    end
    local n, outside = validation.narrow(v, out.accepts)
    n.origin = e.origin.accepts
    out.accepts = { n, table.unpack(outside) }
    out.declared, out.outside = v, outside
    return out
  end

  -- Cycle cut-offs met so far. A derivation reaching a template cycle is
  -- `tainted` — by meeting the cut-off or reading one remembered tainted — so
  -- the mark is the same whatever order the walk takes.
  local cuts = 0

  --- Entry `entry_name` of shortcut `name`'s derivation in `form`, once per key;
  --- a key met again mid-walk is a template cycle, cut off with no validators.
  ---@param name string
  ---@param entry_name string
  ---@param form Form
  ---@return EntryDerivation
  function of(name, entry_name, form)
    local key = key_of(name, entry_name, form)
    if memo[key] then
      if memo[key].tainted then
        cuts = cuts + 1
      end
      return memo[key]
    end
    if visiting[key] then
      cuts = cuts + 1
      return { accepts = {}, lands = true, vital = false, tainted = true }
    end
    visiting[key] = true
    local before = cuts
    local derived = derive(ctx.resolved[name], entry_name, form)
    visiting[key] = nil
    derived.tainted = cuts > before or nil
    memo[key] = derived
    return derived
  end

  return of
end

--- Every resolved shortcut's entries derived, in each form the shortcut renders.
---@param resolved table<string, Resolved>
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param names Names
---@param handlers table<string, HandlerContract>
---@param context ValidationContext  the per-book data a source reads
---@return Derivations
function M.all(resolved, facts, names, handlers, context)
  local sources, domains, named = M.sources(handlers, context)
  local of = M.deriver({
    resolved = resolved,
    facts = facts,
    names = names,
    handlers = handlers,
    context = context,
    sources = sources,
    domains = domains,
  })
  local entries = {}
  for name, r in pairs(resolved) do
    entries[name] = {}
    for entry_name in pairs(r.entries) do
      local per_form = {}
      for _, form in ipairs(forms.ALL) do
        if r.forms[form] then
          per_form[form] = of(name, entry_name, form)
        end
      end
      entries[name][entry_name] = per_form
    end
  end
  return { sources = sources, domains = domains, named = named, entries = entries }
end

return M
