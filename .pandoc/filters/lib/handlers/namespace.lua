-- handlers/namespace.lua — Resolve handler names across the ks- namespace
--
-- Shortcut expansion writes each handler class as ks-<handler>, and
-- handlers/dispatch.lua routes it to the handler; an author reaches a handler
-- through the shortcut fronting it (e.g. "font" routes to ks-font).
--
-- This library centralizes name resolution so consumers never inline the
-- prefix pattern.

local PREFIX = "ks%-"
local PREFIX_LITERAL = "ks-"

-- The engine's own tags in the namespace, on elements no handler owns. Dispatch
-- routes a ks- class to the handler of that name, so no handler may take one.
local ENGINE_TAGS = {
  address = true, -- an address written bare, made an ordinary link
  caption = true, -- a caption set outside a float
  confined = true, -- a region LaTeX sets in a box or an argument
  ["group-opening"] = true, -- the raw LaTeX opening a group
  endnotes = true, -- where the endnotes collect
  ["own-mark"] = true, -- a heading whose maker sets its running-head mark
  whole = true, -- text the three line styles draw on as one box
  slot = true, -- where a shortcut's template takes its content
}

local lib = {}

--- Strip the ks- prefix from a class name, returning the canonical handler name.
--- Returns the name unchanged if no prefix is present.
---@param name string  A class name, possibly ks-prefixed
---@return string      The canonical (bare) handler name
function lib.canonical(name)
  return name:match("^" .. PREFIX .. "(.+)$") or name
end

--- Check whether a name uses the reserved ks- prefix.
---@param name string
---@return boolean
function lib.is_reserved(name)
  return name:sub(1, #PREFIX_LITERAL) == PREFIX_LITERAL
end

--- A name in the reserved ks- namespace: a handler's class, or a tag only
--- the engine writes.
---@param name string  a bare name
---@return string      ks-<name>
function lib.reserved(name)
  return PREFIX_LITERAL .. name
end

--- A tag only the engine writes, ks-<name>. Its name is one of the engine's
--- tags, so no handler can take it; any other raises, as a bug in the caller.
---@param name string  a bare engine tag name
---@return string      ks-<name>
function lib.tag(name)
  if not ENGINE_TAGS[name] then
    error("handlers.namespace: " .. name .. " is not an engine tag", 2)
  end
  return PREFIX_LITERAL .. name
end

--- Whether a class is one expansion writes for a handler: reserved, and no
--- engine tag.
---@param class string
---@return boolean
function lib.is_handler_class(class)
  return lib.is_reserved(class) and not lib.is_engine_tag(lib.canonical(class))
end

--- Whether a bare name is one of the engine's tags, which no handler may take.
---@param name string
---@return boolean
function lib.is_engine_tag(name)
  return ENGINE_TAGS[name] == true
end

return lib
