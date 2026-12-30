-- mark handler — Highlight text
--
-- `[text]{.mark}` and `::: mark` in the manuscript, or beside another shortcut.
-- kast.setting_line says what of a line is set.
--
-- Pandoc writes a highlight in every format but PDF, where lib/ruled-text/ draws
-- it.

local kast = ks_require("ast")
local text_style = ks_require("handlers.text-style")

--- A run highlighted.
---@param run kast.Inline[]
---@return kast.Inline[]
local function set(run)
  return { kast.Mark(run) }
end

return text_style.handler({ default = text_style.hook("mark", kast.setting_line(set)) })
