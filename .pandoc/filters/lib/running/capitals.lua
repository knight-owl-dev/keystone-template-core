-- running/capitals.lua — Which text a running head can set in capitals
--
-- LaTeX brings a title into a head whole, its commands with it, where text can
-- no longer be told from a color's name or a link's target. So the text is
-- marked here, while it is still AST: a mark prints as typed, and in capitals
-- where the head asks for them. The commands are divs/uppercase/macros.tex's.

local kast = ks_require("ast")

local M = {}

local CAPITALS = "keystoneuppercase"
local MARKED = "keystonecased"
local FILLED = "keystonefilled"

--- A run of text in capitals.
---@param run kast.Inline[]
---@return kast.Inlines
function M.set(run)
  return kast.latex.wrap(CAPITALS, run)
end

--- `inlines` with each run of text marked, for a head to set in capitals. A
--- copy's citations and notes leave before this (kast.copied): a mark holds the
--- gap ahead of one.
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.marked(inlines)
  return kast.walk_inlines(
    inlines,
    kast.setting_text(function(run)
      return kast.latex.wrap(MARKED, run)
    end)
  )
end

--- What a placeholder stands for, whose own marks the capitals around it reach.
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.filled(inlines)
  return kast.latex.wrap(FILLED, inlines)
end

--- Whether `inlines` hold text set in capitals.
---@param inlines kast.Inline[]
---@return boolean
function M.used_in(inlines)
  local opening = M.set({})[1]
  ---@cast opening kast.RawInline
  local found = false
  kast.walk_inlines(inlines, {
    RawInline = function(el)
      found = found or el.text == opening.text
    end,
  })
  return found
end

return M
