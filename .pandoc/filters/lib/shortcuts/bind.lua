-- shortcuts/bind.lua — A bind: the target and attribute an entry routes to
--
-- A bind joins a target and an attribute with a dot — `class.size`,
-- `figure.identifier` — and splits at its last one, so a target may hold one.
-- The target is a class and the attribute a key, so each is a name Pandoc's
-- attribute syntax writes: Pandoc reads the bind written into that syntax, and
-- the bind holds when it comes back as written. Pandoc's reader decides what
-- its syntax reads: one call per bind, at compile.

local kast = ks_require("ast")

local M = {}

--- The attribute naming a template's element.
M.NAME = "as"

-- The attributes Pandoc reads as the identifier and the classes.
local RESERVED = { id = true, class = true }

--- The bind routing to attribute `attr` of `target`.
---@param target string
---@param attr string
---@return string
function M.join(target, attr)
  return target .. "." .. attr
end

--- A bind's target and attribute, split at its last dot. Nil when it holds no
--- dot with text on both sides.
---@param bind string
---@return string target
---@return string attr
---@overload fun(bind: string): nil
function M.split(bind)
  return bind:match("^(.+)%.([^.]+)$")
end

--- Whether Pandoc reads attribute `attr` as something other than an attribute.
---@param attr string
---@return boolean
function M.reserves(attr)
  return RESERVED[attr] == true
end

--- Whether a div holds exactly one class, `class`, and one attribute, `key`.
---@param div kast.Div
---@param class string
---@param key string
---@return boolean
local function names_one(div, class, key)
  if div.identifier ~= "" or #div.classes ~= 1 or div.classes[1] ~= class then
    return false
  end
  local count = 0
  for k in pairs(div.attributes) do
    if k ~= key then
      return false
    end
    count = count + 1
  end
  return count == 1
end

--- Whether `bind` is text holding a target and an attribute that come back
--- from Pandoc's attribute syntax as written.
---@param bind any
---@return boolean
function M.holds(bind)
  if type(bind) ~= "string" then
    return false
  end
  local target, attr = M.split(bind)
  if not target then
    return false
  end
  -- Read on a div: on a span, Pandoc turns `.underline` and `.smallcaps` into styles.
  local blocks = kast.read("::: {." .. target .. " " .. attr .. "=x}\n:::\n").blocks
  local div = #blocks == 1 and blocks[1]
  if not div or div.t ~= "Div" then
    return false
  end
  ---@cast div kast.Div
  return names_one(div, target, attr)
end

--- Whether `name` can name a template's element: any target a bind can write but
--- `class`, the shortcut's own element.
---@param name string
---@return boolean
function M.takes_name(name)
  return name ~= "class" and M.holds(M.join(name, "x"))
end

return M
