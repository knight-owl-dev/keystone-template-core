-- ruled-text/styles.lua — The three styles a PDF draws a line for
--
-- Highlight, underline and strikeout: how to tell which one an inline is, give text
-- one, and take it off.

local kast = ks_require("ast")

local M = {}

--- One of the three styles. `name` ends the names of the commands that draw it,
--- `matches` tells whether an inline is one, and `set` styles a run of text.
---@class TextRule
---@field name string
---@field matches fun(el: kast.Inline): boolean
---@field set fun(run: kast.Inline[]): kast.Inline

---@type TextRule[]
M.ALL = {
  {
    name = "hl",
    matches = function(el)
      ---@cast el kast.Span
      return el.t == "Span" and el.classes:includes(kast.MARK)
    end,
    set = kast.Mark,
  },
  {
    name = "ul",
    matches = function(el)
      return el.t == "Underline"
    end,
    set = kast.Underline,
  },
  {
    name = "st",
    matches = function(el)
      return el.t == "Strikeout"
    end,
    set = kast.Strikeout,
  },
}

--- Which of the three an inline is, or nil.
---@param el kast.Inline
---@return TextRule|nil
function M.of(el)
  for _, rule in ipairs(M.ALL) do
    if rule.matches(el) then
      return rule
    end
  end
end

--- `content` without the style `el` gave it. A highlight's span stays around it
--- when it also has an identifier, say, or a language.
---@param el kast.Inline  one of the three
---@param content kast.Inlines
---@return kast.Inlines|kast.Span
function M.off(el, content)
  if el.t ~= "Span" then
    return content
  end
  ---@cast el kast.Span
  return kast.unframed(el, kast.MARK, content)
end

--- A filter that calls `on_style` for each of the three, with the inline and
--- which one it is, and replaces the inline as Pandoc does with what it returns.
---@param on_style fun(el: kast.Span|kast.Underline|kast.Strikeout, rule: TextRule): any, boolean|nil
---@param traverse "typewise"|"topdown"|nil  Pandoc's default when nil
---@return kast.Filter
function M.each(on_style, traverse)
  --- What `on_style` returns for an inline in one of the three styles.
  ---@param el kast.Span|kast.Underline|kast.Strikeout
  ---@return any
  ---@return boolean|nil
  local function visit(el)
    local rule = M.of(el)
    if rule then
      return on_style(el, rule)
    end
  end
  return { traverse = traverse, Span = visit, Underline = visit, Strikeout = visit }
end

return M
