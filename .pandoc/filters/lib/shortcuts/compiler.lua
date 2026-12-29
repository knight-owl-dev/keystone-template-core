-- shortcuts/compiler.lua — The shortcuts compiler's stages, in order
--
-- Runs source's result through schema, mixins, templates, names, resolve, accepts,
-- compile, judge and check, handing each stage its own copy of its inputs: what
-- one stage writes into what it read reaches no later one. Every compile runs
-- through here, so the pipeline has one owner.

local accepts = ks_require("shortcuts.accepts")
local check = ks_require("shortcuts.check")
local collections = ks_require("collections")
local compile = ks_require("shortcuts.compile")
local contracts = ks_require("handlers.contracts")
local forms = ks_require("shortcuts.forms")
local handler_classes = ks_require("handlers.classes")
local judge = ks_require("shortcuts.judge")
local mixins = ks_require("shortcuts.mixins")
local names = ks_require("shortcuts.names")
local resolve = ks_require("shortcuts.resolve")
local schema = ks_require("shortcuts.schema")
local templates = ks_require("shortcuts.templates")

local M = {}

---@class HandlerContract  a handler's contract, as the compiler reads it
---@field forms table<Form, boolean>          the forms it has a hook for
---@field required string[]                   the attributes it requires
---@field takes_content boolean               whether it renders its element's content
---@field mixin boolean                      whether its shortcut joins another on one element
---@field running table<Form, true>           the forms whose content is a running head's
---@field domain table<string, Declaration>   per attribute it can't render as free text, what it takes

--- Each handler's contract, by bare name, read from its handler.lua.
---@param divs_dir string           the divs/ directory
---@param list_directory fun(dir: string): string[]   pandoc.system.list_directory (injected for testability)
---@param path_join fun(parts: string[]): string       pandoc.path.join (injected for testability)
---@return table<string, HandlerContract>
function M.handlers(divs_dir, list_directory, path_join)
  local out = {}
  for name in pairs(handler_classes.discover(divs_dir, list_directory, path_join)) do
    local raw = contracts.load(path_join({ divs_dir, name, "handler.lua" }), name)
    -- Judged with the rest, so a bad stage or trait stops the compile, before a
    -- pass runs.
    contracts.stage(raw, name)
    local traits = contracts.traits(raw, name)
    out[name] = {
      forms = forms.rendered_by(raw),
      required = contracts.required_of(raw, name),
      takes_content = contracts.takes_content(raw, name),
      mixin = traits.mixin ~= nil,
      running = collections.set_of(traits.running and traits.running.forms or {}),
      domain = contracts.domain_of(raw, name),
    }
  end
  return out
end

--- `fn` over its own copy of its inputs.
---@param fn function  a stage
---@param ... any      its inputs
---@return any         what the stage returns
local function stage(fn, ...)
  return fn(collections.deep_copy(...))
end

--- The resolved shortcuts derived, compiled and judged: what expansion reads,
--- and what check reports.
---@param resolved table<string, Resolved>
---@param facts table<TemplatedForm, table<string, TemplateFacts>>
---@param n Names
---@param handlers table<string, HandlerContract>
---@param context ValidationContext  the per-book data a source reads
---@return table<string, Compiled> compiled
---@return table<string, Verdicts> verdicts
function M.compile(resolved, facts, n, handlers, context)
  local derived = stage(accepts.all, resolved, facts, n, handlers, context)
  local compiled = stage(compile.all, resolved, facts, n, handlers, derived)
  local verdicts = stage(judge.all, resolved, compiled, facts, n, handlers, derived)
  return compiled, verdicts
end

--- Every stage over `src`; the compiled table. A refusal exits through
--- lib/errors.lua.
---@param src Source
---@param handlers table<string, HandlerContract>
---@param native table<string, true>     Pandoc-native classes, as a set
---@param context ValidationContext      the per-book data a source reads
---@return table<string, Compiled>
function M.run(src, handlers, native, context)
  stage(schema.validate, src)
  local joins = stage(mixins.of, src, handlers)
  local facts = stage(templates.of, src, joins)
  local n = stage(names.of, src, facts, joins, handlers, native)
  local resolved = stage(resolve.all, src, n)
  local compiled, verdicts = M.compile(resolved, facts, n, handlers, context)
  stage(check.all, compiled, verdicts, src)
  return compiled
end

return M
