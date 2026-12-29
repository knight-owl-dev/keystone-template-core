-- collections.lua — Table/collection helpers shared across filters.
--
-- Pure standard Lua (no pandoc, no other libs), so it loads anywhere the loader
-- is installed, including standalone entry points that bootstrap it themselves.

local M = {}

--- Whether `t` is a list: its keys exactly the integers 1..n. An empty table
--- reads as a list: Lua can't tell an empty list from an empty map.
---@param t table
---@return boolean
function M.is_list(t)
  local n = 0
  for _ in pairs(t) do
    n = n + 1
  end
  for key in pairs(t) do
    if math.type(key) ~= "integer" or key < 1 or key > n then
      return false
    end
  end
  return true
end

--- A map's keys as an ascending-sorted array, for deterministic emission.
--- Keys must be mutually comparable; mixed types raise table.sort's ordering error.
---@param t table       map whose keys to sort
---@return any[]        keys in ascending order
function M.sorted_keys(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  return keys
end

--- The table at `map[key]`, made empty on first use: where a group-by or a
--- nested map adds to a key it may not have yet.
---@param map table
---@param key any
---@return table
function M.table_at(map, key)
  local t = map[key]
  if t == nil then
    t = {}
    map[key] = t
  end
  return t
end

--- A list's items as a set: each item a key mapped to true, for membership.
---@param list any[]
---@return table<any, true>
function M.set_of(list)
  local set = {}
  for _, item in ipairs(list) do
    set[item] = true
  end
  return set
end

--- Iterate a map's entries in sorted-key order, for a call site that reads as
--- the algorithm rather than the collect / sort / ipairs scaffold. Sites that
--- need the keys as an array (a length check, a concat) want sorted_keys instead.
---@param t table       map to iterate
---@return fun(): any, any  iterator yielding each key and value in ascending key order
function M.sorted_pairs(t)
  local keys = M.sorted_keys(t)
  local i = 0
  return function()
    i = i + 1
    local k = keys[i]
    if k ~= nil then
      return k, t[k]
    end
  end
end

--- Deep copies of one or more values, sharing one record of what was copied: a
--- table reached twice, within one value or across several, is copied once, so
--- shared tables stay shared and a cycle stays a cycle. Each copy keeps its
--- original's metatable, so an instance works as the original does; the
--- metatable itself is the type, and stays shared. Keys are kept as they are,
--- so a lookup by a key's identity still finds it. A scalar or a function is
--- returned as it is. Userdata and a thread raise: Lua can't copy one, so a
--- write through it would reach the original.
---@param ... any
---@return any ...
function M.deep_copy(...)
  local seen = {}
  --- `item` copied deep, or the copy `seen` already holds of it.
  ---@param item any
  ---@return any
  local function copy_of(item)
    local kind = type(item)
    if kind == "userdata" or kind == "thread" then
      error({ cannot_copy = kind })
    end
    if kind ~= "table" then
      return item
    end
    if seen[item] then
      return seen[item]
    end
    local copy = {}
    seen[item] = copy
    for key, child in next, item do
      copy[key] = copy_of(child)
    end
    return setmetatable(copy, getmetatable(item))
  end
  local values = table.pack(...)
  -- Raised from inside the recursion, then again here, so the message names
  -- the caller.
  local ok, failure = pcall(function()
    for i = 1, values.n do
      values[i] = copy_of(values[i])
    end
  end)
  if not ok then
    if type(failure) == "table" and failure.cannot_copy then
      local what = failure.cannot_copy
      error("collections: a deep copy met a " .. what .. ", which can't be copied", 2)
    end
    error(failure, 0)
  end
  return table.unpack(values, 1, values.n)
end

return M
