-- handlers/dispatch.lua — Discovers the handlers under filters/divs/ and routes each
-- element expansion classed ks-<name> to its handler, one stage at a time.
--
-- Two stages, each its own filter: divs-resolve.lua runs the handlers that decide
-- what content the book holds, during expansion; divs-render.lua renders the rest.
-- A handler declares its stage in its contract (handlers/contracts.lua); one
-- stage never routes another's classes, so each element meets one handler.
--
-- A resolve-stage handler runs while the build expands the manuscript, which
-- EPUB does in a pass ending in JSON. So it reads no FORMAT and takes only a
-- `default` hook; its pass has no styling step, so this stage reads no
-- macros.tex or style.css.
--
-- Div, Span and Header route by class: a heading naming a shortcut expands to
-- ks-<handler> as a div does. A `global` hook instead intercepts an element
-- type with no class to route on (a plain-image Figure), in a pass after class
-- routing, seeing elements as the class handlers left them. Class-bearing
-- semantic → route; classless type-wide → global. If two handlers hook
-- the same element type, the first by name gets it. A hook on Pandoc, the whole
-- document, checks the finished book, so every handler's runs.
--
-- A handler's traits route here too (M.trait): an element whose handler
-- declares one goes to that trait's behavior, in the filter that runs it
-- (divs-citations.lua for `running`, divs-render.lua for `encloses`).
--
-- Each hook is called as fn(el, report, locale, state): `report` is the element's
-- Report (lib/errors.lua), citing it as Markdown. The render stage alone gets the
-- book: `locale` is what its language writes (lib/locale/), and `state` what
-- earlier filters worked out (lib/build-state/).
--
-- What the render stage makes of an element keeps its identifier
-- (handlers/anchor.lua). The resolve stage's doesn't: content left out takes its
-- identifier with it.
--
-- Environment (set by publish.sh):
--   KEYSTONE_CSS_DIVS — path for the combined handler CSS stylesheet

local kast = ks_require("ast")
local forms = ks_require("shortcuts.forms")
local env_io = ks_require("env-io")
local errors = ks_require("errors")
local citation = ks_require("citation")
local handler_classes = ks_require("handlers.classes")
local handler_contracts = ks_require("handlers.contracts")
local handler_anchor = ks_require("handlers.anchor")
local format_registry = ks_require("format-registry")
local ns = ks_require("handlers.namespace")
local collections = ks_require("collections")

local M = {}

-- The element type a `global` hook on the whole document names.
local DOCUMENT = "Pandoc"

--- Build a per-element diagnostic report handle for a handler, citing `el` by
--- what was taken off it before the handler ran, else by its own markup, read
--- only if the handler reports something.
---@param el kast.Block|kast.Inline|kast.Pandoc  what the handler is given
---@param cited Citation|nil  what was taken off it (citation.take)
---@return Report
local function make_report(el, cited)
  return errors.bind(function()
    return citation.describe(el, cited)
  end)
end

--- The first of `el`'s classes routing to an entry of `by_name`, as
--- ks-<name>: its index, the name, and the entry. A bare class is the author's
--- own and never routes.
---@param el kast.Attributed
---@param by_name table<string, any>
---@return integer|nil index
---@return string|nil name
---@return any entry
local function matched(el, by_name)
  for i, class in ipairs(el.classes) do
    local canonical = ns.canonical(class)
    local entry = canonical ~= class and by_name[canonical]
    if entry then
      return i, canonical, entry
    end
  end
  return nil, nil, nil
end

--- Route an element to its handler. Expansion writes at most one handler
--- class, as ks-<name>; a bare class is the author's own and never routes. The
--- prefix is stripped so ks-font routes to the font handler, and the citation
--- expansion stamped is taken off with it. The element is returned even if the
--- handler declines (returns nil) — otherwise the ks- class leaks into output.
--- Nil, leaving the element, when no class routes.
---@param el kast.Attributed                 a Div, Span or Header
---@param handlers table<string, table>      format-hook tables, by handler name
---@param pick fun(hooks: table): function|nil  the hook this stage calls
---@param call fun(hook: function, el: kast.Attributed, report: Report): any
---@return kast.Block|kast.Inline|table|nil  what the handler returns, else the element
local function route(el, handlers, pick, call)
  local i, canonical, hooks = matched(el, handlers)
  if not hooks then
    return nil
  end
  ---@cast i integer
  el.classes[i] = canonical
  local cited = citation.take(el)
  local handler = pick(hooks)
  return handler and call(handler, el, make_report(el, cited)) or el
end

--- Each handler under `divs_dir`, in name order: its name, its directory and
--- its loaded contract.
---@param divs_dir string  the handlers' directory, filters/divs
---@return { name: string, dir: string, entry: table }[]
local function handlers_in(divs_dir)
  local out = {}
  local list, join = pandoc.system.list_directory, pandoc.path.join
  local discovered = handler_classes.discover(divs_dir, list, join)
  for class_name in collections.sorted_pairs(discovered) do
    local handler_dir = join({ divs_dir, class_name })
    local handler_path = join({ handler_dir, "handler.lua" })
    local entry = handler_contracts.load(handler_path, class_name)
    out[#out + 1] = { name = class_name, dir = handler_dir, entry = entry }
  end
  return out
end

--- The Pandoc filter running `stage`'s handlers, as passes in order: Div, Span
--- and Header routed by class with a Meta injecting the stage's style files,
--- then each `global` hook, when a handler declares one.
---@param divs_dir string           the handlers' directory, filters/divs
---@param stage "resolve"|"render"
---@param format_key string|nil     the writer's, as format-registry resolves it; the render stage's alone
---@param book_of (fun(): Locale, BuildState)|nil  the book's locale and state, asked for as each element is met; the render stage's alone
---@return table[] passes
function M.filter(divs_dir, stage, format_key, book_of)
  if stage ~= "render" and stage ~= "resolve" then
    error('handlers.dispatch: the stage is "render" or "resolve", got ' .. tostring(stage))
  end
  if (stage == "render") ~= (format_key ~= nil) or (stage == "render") ~= (book_of ~= nil) then
    error("handlers.dispatch: the render stage takes a format key and the book, the resolve stage neither")
  end
  -- Each form's hooks, by handler.
  local by_form = {}
  for _, form in ipairs(forms.ALL) do
    by_form[form] = {}
  end
  -- The hooks taking each element type, and those on the whole document.
  local globals, documents = {}, {}
  local tex_blocks, css_blocks = {}, {}
  local needs_tex = format_key ~= nil and format_registry.uses_tex(format_key)
  local needs_css = format_key ~= nil and format_registry.uses_css(format_key)

  -- Sorted for deterministic style concatenation order.
  for _, handler in ipairs(handlers_in(divs_dir)) do
    local class_name, handler_dir, entry = handler.name, handler.dir, handler.entry

    if handler_contracts.stage(entry, class_name) == stage then
      for form, handlers in pairs(by_form) do
        handlers[class_name] = entry[forms.hook(form)]
      end
      for element_type, hooks in pairs(handler_contracts.globals(entry, class_name)) do
        if element_type == DOCUMENT then
          documents[#documents + 1] = hooks
        else
          -- First handler registered for a given element type wins (alphabetical order).
          globals[element_type] = globals[element_type] or hooks
        end
      end

      local tex_path = pandoc.path.join({ handler_dir, "macros.tex" })
      local tex = needs_tex and env_io.read_optional(tex_path)
      if tex then
        tex_blocks[#tex_blocks + 1] = tex
      end
      local css_path = pandoc.path.join({ handler_dir, "style.css" })
      local css = needs_css and env_io.read_optional(css_path)
      if css then
        css_blocks[#css_blocks + 1] = css
      end
    end
  end

  --- The hook this stage calls: the format's for rendering, `default` for
  --- resolving, which reads no format.
  ---@param hooks table
  ---@return function|nil
  local function pick(hooks)
    if format_key then
      return format_registry.resolve_hook(hooks, format_key)
    end
    return hooks.default
  end

  --- Calls a hook as this stage does: with the book for rendering, without it
  --- for resolving.
  ---@param hook function
  ---@param el kast.Block|kast.Inline|kast.Pandoc
  ---@param report Report
  ---@return any
  local function call(hook, el, report)
    if book_of then
      return hook(el, report, book_of())
    end
    return hook(el, report)
  end

  local routing = {}
  for form, handlers in pairs(by_form) do
    --- What an element's handlers make of it.
    ---@param el kast.Div|kast.Span|kast.Header
    ---@return any
    routing[forms.element(form)] = function(el)
      local made = route(el, handlers, pick, call)
      if stage == "render" then
        return handler_anchor.keep(el, made)
      end
      return made
    end
  end

  --- Inject the style files: each macros.tex as a header include, every
  --- style.css combined into one stylesheet; nil when no handler has either.
  ---@param meta kast.Meta
  ---@return kast.Meta|nil
  routing.Meta = function(meta)
    if #tex_blocks == 0 and #css_blocks == 0 then
      return nil
    end
    for _, tex in ipairs(tex_blocks) do
      kast.meta.add_header_include(meta, tex)
    end
    if #css_blocks > 0 then
      local css_path = env_io.write_file("KEYSTONE_CSS_DIVS", kast.css.stylesheet(css_blocks))
      kast.meta.add_css(meta, css_path)
    end
    return meta
  end

  -- Global hooks walk the document after class routing, so a handler owning an
  -- element claims what it holds before a hook for one type sees inside it: a
  -- figure div reads its Figure before the Figure hook renders it alone.
  local global_hooks = {}
  for element_type, hooks in pairs(globals) do
    --- What the type's hook makes of an element; the element when it declines.
    ---@param el kast.Block|kast.Inline
    ---@return any
    global_hooks[element_type] = function(el)
      local cited = citation.take(el)
      local handler = pick(hooks)
      -- The hook gets a copy: one that edits its element and then returns nil
      -- has declined it, and `el` goes on as it was.
      return handler and call(handler, el:clone(), make_report(el, cited)) or el
    end
  end

  if #documents > 0 then
    --- Runs each handler's document hook in turn, on what the one before returned.
    ---@param doc kast.Pandoc
    ---@return kast.Pandoc
    global_hooks[DOCUMENT] = function(doc)
      for _, hooks in ipairs(documents) do
        local handler = pick(hooks)
        doc = handler and call(handler, doc, make_report(doc)) or doc
      end
      return doc
    end
  end

  if next(global_hooks) == nil then
    return { routing }
  end
  return { routing, global_hooks }
end

--- The pass that removes positions before rendering (citation.clearing), but for
--- the elements M.filter's passes still have to cite.
---@param divs_dir string  the handlers' directory, filters/divs
---@return kast.Filter
function M.clearing_positions(divs_dir)
  local hooked = {}
  for _, handler in ipairs(handlers_in(divs_dir)) do
    for element_type in pairs(handler_contracts.globals(handler.entry, handler.name)) do
      hooked[element_type] = true
    end
  end
  return citation.clearing(hooked)
end

--- A trait as one element meets it: its handler's name and the trait's
--- settings.
---@class TraitUse
---@field name string
---@field settings table

--- What a trait does to one element routed to it.
---@alias TraitApply fun(el: kast.Attributed, report: Report, use: TraitUse): any

--- A pass routing a trait's elements to `apply`, beside `others`.
---@alias TraitRoute fun(apply: TraitApply, others?: table): table

--- A router for trait `name`: the handlers declaring it, discovered once, and
--- a function making a pass that routes an element of a form the trait names
--- (its `forms`), whose handler declares it, to `apply(el, report, use)`, its
--- result replacing the element. `report` cites it, as a hook's does; `use` is
--- the trait as the element meets it. `others` adds the pass's other
--- functions, its Meta say. The citation stamp stays on the element, for the
--- stage rendering it to take.
---@param divs_dir string  the handlers' directory, filters/divs
---@param name string      the trait, as handlers/contracts.lua knows it
---@return TraitRoute
function M.trait(divs_dir, name)
  -- A misspelled trait would route nothing, in silence.
  if not handler_contracts.is_trait(name) then
    error("handlers.dispatch: no trait '" .. tostring(name) .. "'", 2)
  end
  local declared = {}
  for _, handler in ipairs(handlers_in(divs_dir)) do
    local settings = handler_contracts.traits(handler.entry, handler.name)[name]
    if settings then
      declared[handler.name] = {
        name = handler.name,
        settings = settings,
        forms = collections.set_of(settings.forms),
      }
    end
  end
  --- The hook routing an element its handler's trait names the form of.
  ---@param apply TraitApply
  ---@return fun(el: kast.Attributed): any
  local function routed(apply)
    return function(el)
      local _, _, handler = matched(el, declared)
      if not handler or not handler.forms[forms.of(el.t)] then
        return nil
      end
      ---@type TraitUse
      local use = { name = handler.name, settings = handler.settings }
      return apply(el, make_report(el), use)
    end
  end
  return function(apply, others)
    local pass = {}
    for key, fn in pairs(others or {}) do
      pass[key] = fn
    end
    local hook = routed(apply)
    for _, form in ipairs(forms.ALL) do
      local element = forms.element(form)
      if pass[element] ~= nil then
        error("handlers.dispatch: the pass routes " .. element .. " itself", 2)
      end
      pass[element] = hook
    end
    return pass
  end
end

return M
