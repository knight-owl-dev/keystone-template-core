-- ruled-text/boxes.lua — The three styles drawn on a box, for a running head
--
-- A box takes any text, but breaks only when it is wider than the head. It suits
-- what LaTeX fills in itself, a chapter's title say, which no filter can reach
-- into, and a mark's text. The commands are includes/boxed-text.tex's.
-- cspell:ignore keystoneboxed

local kast = ks_require("ast")
local ns = ks_require("handlers.namespace")
local styles = ks_require("ruled-text.styles")

local M = {}

local COMMAND = "keystoneboxed"
local WHOLE = ns.tag("whole")

--- `inlines` in a box `rule` is drawn on.
---@param rule TextRule
---@param inlines kast.Inline[]
---@return kast.Inlines
local function box(rule, inlines)
  return kast.latex.wrap(COMMAND .. rule.name, inlines)
end

--- `inlines` with each of the three drawn as a box.
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.drawn(inlines)
  return kast.walk_inlines(
    inlines,
    styles.each(function(el, rule)
      return styles.off(el, box(rule, el.content))
    end)
  )
end

--- Marks `inlines` for the style around them to draw on as one box.
---@param inlines kast.Inline[]
---@return kast.Span
function M.whole(inlines)
  return kast.Span(inlines, kast.Attr("", { WHOLE }))
end

--- The filter that draws `rule` on what `whole` marked.
---@param rule TextRule
---@return kast.Filter
function M.on_whole(rule)
  return {
    Span = function(el)
      if el.classes:includes(WHOLE) then
        return box(rule, { el })
      end
    end,
  }
end

return M
