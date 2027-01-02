-- underline handler — Underline text
--
-- `[text]{.underline}` and `::: underline` in the manuscript, or beside another shortcut.
-- kast.setting_line says what of a line is set.
--
-- Pandoc writes the style in every format but PDF, where lib/ruled-text/ draws it.
-- Pandoc reads `[text]{.underline}` as the style itself, so the handler gets a span
-- only when a shortcut brings the class.

local kast = ks_require("ast")
local text_style = ks_require("handlers.text-style")

--- A run underlined.
---@param run kast.Inline[]
---@return kast.Inline[]
local function set(run)
  return { kast.Underline(run) }
end

return text_style.handler({ default = text_style.hook("underline", kast.setting_line(set)) })
