-- running/line.lua — What a running head's one line holds
--
-- A head has room for a line. Text written for one, in a head key or a mark,
-- is read as that line, and what it can't hold is warned of in one voice. This
-- answers for one value and sends nothing: which values a page prints is
-- running/heads.lua's, and walking and reporting them the filter's or handler's
-- that holds them. How content reads as a line is kast.line's; the breaks and
-- links only TeX sees, includes/running-line.tex's.

local kast = ks_require("ast")

local M = {}

-- Head text keeps an image: an ornament there is the author's.
local HEAD_TEXT = { images = true }

local FIGURE_AS_IMAGE = {
  Figure = function(el)
    return el.content
  end,
}

--- A head key's value read as one line, nil when none is left.
---@param value any  a metadata value
---@return kast.Inlines|nil line
---@return string[] left  what was left out, each kind once, in order
function M.head_text(value)
  return kast.meta.line(value, HEAD_TEXT)
end

--- A head key's value with an image alone in it read as the image. Pandoc reads
--- one with alt text as a figure, which the handlers would caption and number
--- in every head.
---@param value any  a metadata value
---@return any
function M.plain_images(value)
  return kast.meta.walk(value, FIGURE_AS_IMAGE)
end

--- The warning for text written for a running head that its line leaves out;
--- nil when it leaves nothing out.
---@param where string  what held it: a metadata key, or the handler setting a mark
---@param left string[]  the kinds left out
---@return Callout|nil
function M.warning(where, left)
  if #left == 0 then
    return nil
  end
  return {
    problem = where .. ": a running head holds one line",
    offenders = left,
    effect = "It is left out of the running head.",
    remedy = "Write it as one line of text.",
    see = "https://keystone.knight-owl.dev/writing/running-headers/#what-a-running-head-holds",
  }
end

return M
