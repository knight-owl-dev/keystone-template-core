-- smallcaps handler — Set text in small caps
--
-- `[text]{.smallcaps}` and `::: smallcaps` in the manuscript, or beside another shortcut.
-- kast.setting_line says what of a line is set.
--
-- Pandoc writes the style in every format. It reads `[text]{.smallcaps}` as the
-- style itself, so the handler gets a span only when a shortcut brings the class.

local kast = ks_require("ast")
local text_style = ks_require("handlers.text-style")

--- A run in small caps.
---@param run kast.Inline[]
---@return kast.Inline[]
local function set(run)
  return { kast.SmallCaps(run) }
end

return text_style.handler({ default = text_style.hook("smallcaps", kast.setting_line(set)) })
