-- language/tag.lua — The form of a language tag, the value of a `lang`
--
-- A tag's parts are joined by hyphens: `en-GB`. Pandoc also takes `en_GB`, and
-- writes it into an EPUB as it is, where it is no tag.

local M = {}

--- `tag` with its parts joined by hyphens.
---@param tag string
---@return string
function M.hyphenated(tag)
  return (tag:gsub("_", "-"))
end

return M
