-- build-state/init.lua — What the build hands from filter to filter, carried in the metadata
--
-- The compile works out once per build what more than one filter needs —
-- build-state.compose gathers it from its contributors — and shortcuts.lua
-- writes it under one metadata key as it expands the shortcuts.
-- Filters share no Lua state, so the metadata is how it reaches the filters
-- after: in RAM within a pass, and through the expand pass's JSON into EPUB's
-- main pass.
--
-- A filter adds what it works out for the ones after it, under a key of its own
-- (add): keystone.lua adds the credits the book's fonts ask for.
--
-- The state holds plain data (text, booleans, lists and maps) and content. Later
-- filters walk the content as they do any metadata, and never parse the text as
-- Markdown. A number crosses as text, and an empty table reads back as a map.
-- The key comes off before DOCX and ODT are written, as every setting does: they
-- would list it among the document's properties.

local M = {}

---@alias BuildState table<string, any>  per contributor's KEY, what it derived (build-state.compose)

-- The one key the state lives under; the keystone- prefix keeps it out of an
-- author's pandoc.yaml.
local KEY = "keystone-state"

--- Writes the compile's state onto the metadata, for the filters after.
---@param meta kast.Meta  the document's Meta
---@param state BuildState  as the compiled table carries it
---@return kast.Meta meta  the document's Meta
function M.write(meta, state)
  meta[KEY] = state
  return meta
end

--- The build's state; raises on metadata carrying none.
---@param meta kast.Meta  the document's Meta
---@return BuildState
function M.read(meta)
  local state = meta[KEY]
  if state == nil then
    error("build-state: the metadata carries no " .. KEY .. ", which shortcuts.lua writes", 0)
  end
  ---@cast state table<string, any>
  return state
end

--- Adds what a filter worked out, under a key of its own; raises on one taken.
---@param meta kast.Meta  the document's Meta
---@param key string
---@param value any  plain data or content
function M.add(meta, key, value)
  local state = M.read(meta)
  if state[key] ~= nil then
    error("build-state: the state already holds " .. key, 0)
  end
  state[key] = value
  -- Read from the metadata, the state is a copy.
  M.write(meta, state)
end

--- A pass handing `receive` the build's state. Pandoc visits a pass's elements
--- before its metadata, so a filter reading the state while it walks the
--- elements runs this pass ahead of its own.
---@param receive fun(state: BuildState)
---@return table  a filter
function M.reader(receive)
  return {
    --- Hands `receive` the state; raises on metadata carrying none.
    ---@param meta kast.Meta  the document's Meta
    Meta = function(meta)
      receive(M.read(meta))
    end,
  }
end

return M
