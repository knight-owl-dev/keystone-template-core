-- shortcuts/vocabulary.lua — The closed class vocabulary of the manuscript
--
-- The filter's check of each element an author or a hook wrote, run before it
-- expands: a class names a shortcut or is Pandoc-native. A ks- class reaches a
-- handler past the shortcut fronting it, and is refused; any other class warns,
-- with the nearest name. A template's classes are judged at load, by names,
-- through the same warning; expanded output is never walked again.

local citation = ks_require("citation")
local collections = ks_require("collections")
local errors = ks_require("errors")
local ns = ks_require("handlers.namespace")
local text = ks_require("text")

local M = {}

--- The names a suggestion for a class is drawn from: the shortcuts, then the
--- Pandoc-native classes, each sorted.
---@param shortcuts table<string, any>  by name
---@param native table<string, any>     by class
---@return string[]
function M.pool(shortcuts, native)
  local out = collections.sorted_keys(shortcuts)
  for _, class in ipairs(collections.sorted_keys(native)) do
    out[#out + 1] = class
  end
  return out
end

--- A remedy suggesting the name in `pool` nearest `name`, or nil when none is
--- near.
---@param name string
---@param pool string[]
---@return string|nil
function M.suggest(name, pool)
  local hint = text.nearest(name, pool)
  return hint and ("Did you mean '" .. hint .. "'?") or nil
end

--- The callout warning of `class`, which names nothing: why, the suggestion
--- from `pool`, and the page.
---@param problem string
---@param class string
---@param pool string[]
---@param offenders string[]|nil  where it is written
---@return Callout
function M.unrecognized(problem, class, pool, offenders)
  return {
    problem = problem,
    offenders = offenders,
    because = "It names no shortcut and isn't a Pandoc-native class.",
    remedy = M.suggest(class, pool),
    see = "https://keystone.knight-owl.dev/errors/unrecognized-class/",
  }
end

--- The vocabulary of a compiled table: `check(el)` judges one element's
--- classes.
---@param compiled table<string, CrossedShortcut>  the loaded compiled table
---@param native table<string, boolean>     the Pandoc-native classes
---@return { check: fun(el: table) }
function M.new(compiled, native)
  local pool
  --- The names a suggestion is drawn from, built on the first miss.
  ---@return string[]
  local function pool_of()
    pool = pool or M.pool(compiled, native)
    return pool
  end

  --- The remedy for a ks- class: its bare name, when that is the shortcut
  --- fronting its handler or a native class, else the nearest name.
  ---@param class string
  ---@return string|nil
  local function unreserved(class)
    local bare = ns.canonical(class)
    local fronts = compiled[bare] and compiled[bare].handler == bare
    if fronts or native[bare] then
      return "Write '" .. bare .. "'."
    end
    return M.suggest(bare, pool_of())
  end

  --- Why a ks- class is refused: one class whose bare name is native needs no
  --- handler at all, and any other reaches one only through its shortcut.
  ---@param class string|false  the one ks- class; false for several
  ---@return string
  local function why_reserved(class)
    if class and native[ns.canonical(class)] then
      return "Pandoc honors the class on its own; the ks- prefix names a handler."
    end
    return "A handler is reached through the system shortcut that fronts it."
  end

  local vocabulary = {}

  --- Warns of each class of `el` the vocabulary lacks, then refuses its ks-
  --- ones, all at once.
  ---@param el kast.Attributed  a Div, Span or Header
  function vocabulary.check(el)
    -- The happy path allocates nothing and binds no report: a context is
    -- built only to be shown.
    local unknown
    for _, class in ipairs(el.classes) do
      if not compiled[class] and not native[class] then
        unknown = unknown or {}
        unknown[#unknown + 1] = class
      end
    end
    if not unknown then
      return
    end

    local report = errors.bind(function()
      return citation.describe(el)
    end)
    local reserved = {}
    for _, class in ipairs(unknown) do
      if ns.is_reserved(class) then
        reserved[#reserved + 1] = class
      else
        local problem = "unrecognized class '" .. class .. "'"
        report.warn(M.unrecognized(problem, class, pool_of()))
      end
    end
    if #reserved > 0 then
      local one = #reserved == 1 and reserved[1]
      report.fatal({
        problem = one and ("class '" .. one .. "' starts with ks-")
          or ("classes " .. table.concat(reserved, ", ") .. " start with ks-"),
        because = why_reserved(one),
        remedy = one and unreserved(one) or nil,
        see = "https://keystone.knight-owl.dev/errors/reserved-class/",
      })
    end
  end

  return vocabulary
end

return M
