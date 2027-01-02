-- hooks/assets.lua — What a hook may name the files it sends.
--
-- A reply's body points at an asset by its name, and the name becomes part of a
-- path. So it has to come through Pandoc's Markdown reader, the filesystem and
-- LaTeX as the hook wrote it.

local M = {}

--- Whether an asset's name can be a file's.
---
--- It becomes a filename under the cache entry: a separator or a traversal
--- would put the file outside the entry, in a directory the author mounted.
---@param name string
---@return boolean
local function is_filename(name)
  return name ~= "" and name ~= "." and name ~= ".." and not name:find("/", 1, true)
end

--- Whether a filename ends in an extension, by which Pandoc and LaTeX tell a
--- file's type.
---@param name string
---@return boolean
local function has_extension(name)
  return name:find(".%.%w+$") ~= nil
end

--- Whether a name holds only characters that stay as written everywhere.
--- Pandoc's reader, for one, turns "my box.svg" into "my%20box.svg", and the
--- image no longer names its file.
---@param name string
---@return boolean
local function is_plain(name)
  return name:find("[^%w._-]") == nil
end

--- Why a reply's assets can't be used, by their names, or nil when they can.
---@param assets table[]|nil  the reply's
---@param where string       the hook and block, for the message
---@return Callout|nil
function M.refuse(assets, where)
  local seen = {}
  for index, asset in ipairs(assets or {}) do
    local named = where .. " returned asset " .. index .. " named '" .. asset.name .. "'"
    if not is_filename(asset.name) then
      return { problem = named .. ", which is not a filename", code = "KH015" }
    end

    if not has_extension(asset.name) then
      return {
        problem = named .. ", which has no extension",
        remedy = "Name it as a file of its type, such as 'diagram.svg'.",
        code = "KH018",
      }
    end

    if not is_plain(asset.name) then
      return {
        problem = named .. ", which holds a character that isn't allowed",
        because = "Pandoc or LaTeX could change the name, and the image would lose its file.",
        remedy = {
          "Use only a-z, A-Z, 0-9, '-', '_' and '.', as in 'my-box.svg',",
          "'my_box.svg' or 'myBox.svg'.",
        },
        code = "KH019",
      }
    end

    -- A repeat leaves one of the two out of the body's reach. Across replies
    -- names are free.
    if seen[asset.name] then
      return { problem = where .. " returned two assets named '" .. asset.name .. "'", code = "KH016" }
    end
    seen[asset.name] = true
  end
  return nil
end

return M
