-- yaml.lua — An author's YAML file as the hop hands it to Lua
--
-- yaml.sh carries the file into Lua through yaml-hop.yq, beside what Lua would
-- lose of it: which tables were lists, which keys repeated. This reads that
-- back, and shows a key path as the author reads it: a list of keys and list
-- items from the top of the file, a list item counted from 1. Each message
-- that names where a problem sits shows the path through here, so every one
-- spells it one way.

local text = ks_require("text")

local M = { path = {} }

-- The zero-width space, the word joiner and the byte-order mark.
local INVISIBLE = { "\u{200B}", "\u{2060}", utf8.char(65279) }

--- Whether a key must be quoted for its edges and separators to read: it is
--- empty, or holds path syntax, a quote, a backslash, whitespace or a control
--- character. An invisible character no name needs counts too, so the key
--- doesn't read as another; a zero-width joiner or non-joiner belongs in emoji
--- and scripts.
---@param part string
---@return boolean
local function needs_quotes(part)
  if part == "" or part:find('[%.%[%]"\\%c]') or text.has_space(part) then
    return true
  end
  for _, char in ipairs(INVISIBLE) do
    if part:find(char, 1, true) then
      return true
    end
  end
  return false
end

--- A key or value as a message shows it, quoted where it must be. A line break
--- is written \n, as a quoted YAML key spells it, since a message prints one
--- offender per line; the renderer shows any other control character.
---@param part string
---@return string
local function quoted(part)
  if not needs_quotes(part) then
    return part
  end
  return '"' .. part:gsub('[\\"]', "\\%0"):gsub("\n", "\\n") .. '"'
end

--- The path as the author reads it: keys joined by dots, a list item in
--- brackets; the empty path is the top level.
---@param path (string|integer)[]
---@return string
function M.path.show(path)
  if #path == 0 then
    return "the top level"
  end
  local shown = {}
  for i, part in ipairs(path) do
    if type(part) == "string" then
      shown[i] = (i > 1 and "." or "") .. quoted(part)
    else
      shown[i] = "[" .. part .. "]"
    end
  end
  return table.concat(shown)
end

--- Paths ordered part by part: a list item by number and before any key, a key
--- by its text.
---@param a (string|integer)[]
---@param b (string|integer)[]
---@return boolean  whether `a` sorts first
local function before(a, b)
  for i = 1, math.min(#a, #b) do
    local x, y = a[i], b[i]
    if x ~= y then
      if type(x) ~= type(y) then
        return type(x) == "number"
      end
      return x < y
    end
  end
  return #a < #b
end

--- `path` with `key` after its last part, as a new path.
---@param path (string|integer)[]
---@param key string|integer
---@return (string|integer)[]
function M.path.extend(path, key)
  local longer = { table.unpack(path) }
  longer[#longer + 1] = key
  return longer
end

--- Each path shown once, in a fixed order, so a message lists them alike every
--- run. `values[i]`, when given, is what at `paths[i]` breaks a rule, quoted
--- after it as a key is, so a value holding several names says which.
---@param paths (string|integer)[][]
---@param values (string|nil)[]|nil  parallel to `paths`
---@return string[]
function M.path.show_sorted(paths, values)
  local sorted = {}
  for i, path in ipairs(paths) do
    sorted[i] = { path = path, value = values and values[i] }
  end
  table.sort(sorted, function(a, b)
    if before(a.path, b.path) then
      return true
    end
    if before(b.path, a.path) then
      return false
    end
    return (a.value or "") < (b.value or "")
  end)
  local shown = {}
  for _, at in ipairs(sorted) do
    local line = M.path.show(at.path) .. (at.value and ": " .. quoted(at.value) or "")
    if line ~= shown[#shown] then
      shown[#shown + 1] = line
    end
  end
  return shown
end

---@class Hop  one YAML file as yaml-hop.yq writes it
---@field defined any                      the first document that isn't a null, else the first
---@field documents integer                how many documents hold content
---@field lists (string|integer)[][]       the path of every list
---@field nulls (string|integer)[][]
---@field duplicates (string|integer)[][]
---@field complex_keys (string|integer)[][]

---@class ListSet  list paths as a tree, a node per path part
---@field parts table<string|integer, ListSet>
---@field list boolean|nil                 a list ends here

--- A hop's list paths, as data: a node per path part, so a list item and a key
--- that reads the same stay apart and no key's text runs into the next part's.
---@param hop Hop
---@return ListSet
function M.lists_of(hop)
  local root = { parts = {} }
  for _, path in ipairs(hop.lists) do
    local node = root
    for _, part in ipairs(path) do
      node.parts[part] = node.parts[part] or { parts = {} }
      node = node.parts[part]
    end
    node.list = true
  end
  return root
end

--- Whether a list set holds a list at a path.
---@param lists ListSet
---@param path (string|integer)[]
---@return boolean
function M.listed(lists, path)
  local node = lists
  for _, part in ipairs(path) do
    node = node.parts[part]
    if not node then
      return false
    end
  end
  return node.list == true
end

--- Whether a value read from a hop is a map: a table its list set doesn't hold.
---@param value any
---@param path (string|integer)[]  where the hop holds it
---@param lists ListSet
---@return boolean
function M.is_map(value, path, lists)
  return type(value) == "table" and not M.listed(lists, path)
end

return M
