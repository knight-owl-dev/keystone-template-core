-- shortcuts/refusal.lua — A compile-time refusal of what a shortcuts file holds
--
-- Every compile-time stage refuses alike: the file at fault, the rule it
-- breaks, the paths that break it in a fixed order, and the rule's code. A stage
-- states its rules; this module words each for the table at fault and turns it
-- into a callout for errors.lua, so the shape lives in one place. It collects a
-- stage's findings, so every refusal reaches the author at once.

local collections = ks_require("collections")
local errors = ks_require("errors")
local paths = ks_require("yaml").path

local M = {}

---@class (exact) RefusalRule  a rule a stage states, worded for the author
---@field id string|nil                    what a finding names it by; a rule passed to callout alone needs none
---@field problem string                   reads on from the file's name
---@field code string                      its code in diagnostics/codes.txt
---@field because string|nil
---@field remedy string|nil
---@field choices string[]|nil
---@field warn boolean|nil                 it warns rather than refuses
---@field by_owner table<ShortcutTable, table<string, string|string[]>>|nil   words in place of its own

---@class RefusalSpecific  a finding's own words, each in place of its rule's
---@field because string|nil
---@field choices string[]|nil
---@field remedy string|nil

---@class RefusalGroup  one rule's findings in one file that share a specific
---@field paths (string|integer)[][]
---@field values (string|nil)[]            what at each path breaks the rule, parallel to `paths`
---@field specific RefusalSpecific|nil

--- The callout refusing `rule` in `file`. A finding's `specific` replaces the
--- rule's because, choices or remedy with its own.
---@param file string                       the file at fault, as the author names it
---@param rule RefusalRule
---@param broken (string|integer)[][]|nil    the paths that break it
---@param values (string|nil)[]|nil          what at each path breaks it, parallel to `broken`
---@param specific RefusalSpecific|nil
---@return Callout
function M.callout(file, rule, broken, values, specific)
  specific = specific or {}
  return {
    problem = file .. " " .. rule.problem,
    offenders = broken and paths.show_sorted(broken, values),
    because = specific.because or rule.because,
    remedy = specific.remedy or rule.remedy,
    choices = specific.choices or rule.choices,
    code = rule.code,
  }
end

--- `rules` as `owner`'s table reads them: a rule's `by_owner[owner]` words in
--- place of its own, where what a table may write differs.
---@param rules RefusalRule[]
---@param owner ShortcutTable
---@return RefusalRule[]
function M.for_owner(rules, owner)
  local out = {}
  for i, rule in ipairs(rules) do
    out[i] = rule
    local words = rule.by_owner and rule.by_owner[owner]
    if words then
      out[i] = collections.deep_copy(rule)
      for key, value in pairs(words) do
        out[i][key] = value
      end
    end
  end
  return out
end

--- Whether two findings' specifics say the same, so they share a callout.
---@param a RefusalSpecific|nil
---@param b RefusalSpecific|nil
---@return boolean
local function same(a, b)
  a, b = a or {}, b or {}
  if a.because ~= b.because or a.remedy ~= b.remedy then
    return false
  end
  local x, y = a.choices or {}, b.choices or {}
  if #x ~= #y then
    return false
  end
  for i = 1, #x do
    if x[i] ~= y[i] then
      return false
    end
  end
  return true
end

--- The group in `groups` whose findings share `specific`, added when none does.
---@param groups RefusalGroup[]
---@param specific RefusalSpecific|nil
---@return RefusalGroup
local function group_for(groups, specific)
  for _, g in ipairs(groups) do
    if same(g.specific, specific) then
      return g
    end
  end
  groups[#groups + 1] = { paths = {}, values = {}, specific = specific }
  return groups[#groups]
end

--- A stage's findings, gathered to reach the author at once.
---@param rules RefusalRule[]  each with an id, in report order
---@return RefusalCollector
function M.collector(rules)
  local known = {}
  for _, rule in ipairs(rules) do
    known[rule.id] = true
  end
  -- file → rule id → the findings sharing a specific, in the order first flagged.
  local found = {}
  ---@class RefusalCollector
  local collector = {}

  --- Records `path` breaking rule `id` in `file`.
  ---@param file string
  ---@param id string
  ---@param path (string|integer)[]
  ---@param value string|nil              what at `path` breaks it
  ---@param specific RefusalSpecific|nil
  function collector.flag(file, id, path, value, specific)
    if not known[id] then
      error("shortcuts.refusal: no rule " .. tostring(id), 2)
    end
    local group = group_for(collections.table_at(collections.table_at(found, file), id), specific)
    group.paths[#group.paths + 1] = path
    group.values[#group.paths] = value
  end

  --- Reports every finding at once, one callout per file, rule and specific:
  --- files in order, each file's rules as `rules` lists them, and a `warn`
  --- rule's warnings first, so a refused build still lists them.
  function collector.raise()
    local warnings, refusals = {}, {}
    for _, file in ipairs(collections.sorted_keys(found)) do
      for _, rule in ipairs(rules) do
        local into = rule.warn and warnings or refusals
        for _, g in ipairs(found[file][rule.id] or {}) do
          into[#into + 1] = M.callout(file, rule, g.paths, g.values, g.specific)
        end
      end
    end
    errors.warn_all(warnings)
    if #refusals > 0 then
      errors.fatal_each(refusals)
    end
  end

  return collector
end

return M
