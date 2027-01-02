-- ruled-text/lines.lua — The three styles drawn on text that breaks over lines
--
-- includes/ruled-text.tex draws the lines, word by word, with a splitter of its own
-- in place of the soul package Pandoc would use. Two filters write what it reads:
--   • `lowered` moves each style inward, onto the text it covers, so a line is as
--     high as the text's own font asks. A note then parts the text around it, and
--     its own text stays plain.
--   • `drawn` writes each style as a command, and each word and space inside it.
--
-- `fitted` runs both on a running head's text, once its placeholders are filled.

-- cspell:ignore keystoneword keystonegap keystonetiedgap

local kast = ks_require("ast")
local boxes = ks_require("ruled-text.boxes")
local breaks = ks_require("ruled-text.breaks")
local styles = ks_require("ruled-text.styles")
local text = ks_require("text")

local M = {}

local STYLE = "keystoneruled"
local WORD = "keystoneword"
local GAP = "keystonegap"
local TIED_GAP = "keystonetiedgap"
local NO_BREAK_SPACE = "\u{A0}"

--- The filter that moves each style inward, onto each run of text it covers.
---@return kast.Filter
function M.lowered()
  return styles.each(function(el, rule)
    local content = breaks.readied(el.content)
    content = kast.walk_inlines(
      content,
      kast.setting_line(function(run)
        return { rule.set(run) }
      end)
    )
    return styles.off(el, kast.walk_inlines(content, boxes.on_whole(rule)))
  end)
end

--- A word, with its breaks. A no-break space is drawn as the space it is, so it
--- stretches with the rest of the line.
---@param el kast.Str
---@return kast.Inlines
---@return false  its text is set
local function word(el)
  local out = kast.List({})
  for i, part in ipairs(text.split(el.text, NO_BREAK_SPACE)) do
    if i > 1 then
      out:extend(kast.latex.wrap(TIED_GAP, { kast.Str(NO_BREAK_SPACE) }))
    end
    if part ~= "" then
      out:extend(kast.latex.wrap(WORD, breaks.written(kast.Str(part))))
    end
  end
  return out, false
end

--- Code, math and the like, drawn whole, as a word that can't break.
---@param el kast.Inline
---@return kast.Inlines
---@return false  its content stays as it is
local function whole(el)
  return kast.latex.wrap(WORD, kast.latex.wrap("mbox", { el })), false
end

--- A space. It stays in the command, for the plain text Pandoc reads off a title or
--- a heading.
---@return kast.Inlines
---@return false  the space inside is written
local function gap()
  return kast.latex.wrap(GAP, { kast.Space() }), false
end

--- The filter that writes each of the three as its command.
---@return kast.Filter
function M.drawn()
  ---@type kast.Filter
  local inside

  --- An inline as its style's command.
  ---@param el kast.Span|kast.Underline|kast.Strikeout
  ---@param rule TextRule
  ---@return kast.Inlines
  ---@return boolean
  local function draw(el, rule)
    return kast.latex.wrap(STYLE .. rule.name, kast.walk_inlines(el.content, inside)), false
  end

  -- What stands inside a style, another of the three included.
  inside = styles.each(draw, "topdown")
  inside.Str = word
  inside.Space = gap
  inside.SoftBreak = gap
  inside.Code = whole
  inside.Math = whole
  inside.Subscript = whole
  inside.Superscript = whole

  return styles.each(draw, "topdown")
end

--- `inlines` with their styles written as commands.
---@param inlines kast.Inline[]
---@return kast.Inlines
function M.fitted(inlines)
  for _, filter in ipairs({ M.lowered(), M.drawn() }) do
    inlines = kast.walk_inlines(inlines, filter)
  end
  return inlines
end

--- Whether `inlines` hold text `drawn` wrote, which no style can move into.
---@param inlines kast.Inline[]
---@return boolean
function M.holds_drawn(inlines)
  local opening = kast.latex.command(STYLE)
  local found = false
  kast.walk_inlines(inlines, {
    RawInline = function(el)
      found = found or el.text:find(opening, 1, true) == 1
    end,
  })
  return found
end

return M
