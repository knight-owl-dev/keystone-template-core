-- validation/choice.lua — One of a list of values
--
-- A list declares a choice. Its values compare as written, unless a `fold`
-- names how a source compares them: a list narrowing the registry's fonts
-- folds case as the registry does, so the two agree on what a name is.

local collections = ks_require("collections")
local text = ks_require("text")

local M = {}

--- A value as written.
---@param s string
---@return string
local function as_written(s)
  return s
end

--- The function folding a value under `fold`, or the identity.
---@param fold string|nil  a text fold's name
---@return fun(s: string): string
local function folder(fold)
  if fold == nil then
    return as_written
  end
  return text.fold(fold)
end

--- What a list of values breaks, each `{ id, at }`: `empty` — none; `member` —
--- one that isn't text, at its index. Nil for what isn't a list.
---@param values any
---@return ShapeRefusal[]|nil
function M.refusals(values)
  if type(values) ~= "table" or not collections.is_list(values) then
    return nil
  end
  if #values == 0 then
    return { { id = "empty", at = {} } }
  end
  local out = {}
  for i, value in ipairs(values) do
    if type(value) ~= "string" then
      out[#out + 1] = { id = "member", at = { i } }
    end
  end
  return out
end

-- Built on first use, per options table: expansion judges a use's values
-- against the same validators all book long.
local sets = setmetatable({}, { __mode = "k" })

--- The options' values folded into a set, and the fold a value takes to be
--- looked up in it.
---@param options ChoiceOptions
---@return { set: table<string, true>, fold: fun(s: string): string }
local function set_of(options)
  local found = sets[options]
  if not found then
    found = { set = {}, fold = folder(options.fold) }
    for _, listed in ipairs(options.values) do
      found.set[found.fold(listed)] = true
    end
    sets[options] = found
  end
  return found
end

--- Whether `value` is one of the values.
---@param value string
---@param options ChoiceOptions
---@return boolean
function M.accepts(value, options)
  local found = set_of(options)
  return found.set[found.fold(value)] == true
end

--- What a rejection says: the values.
---@param options ChoiceOptions
---@return Rejection
function M.describe(options)
  return { takes = "one of the values listed", choices = options.values }
end

return M
