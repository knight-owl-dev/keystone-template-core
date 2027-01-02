-- css-length.lua — A CSS length every writer Keystone targets renders
--
-- The grammar: a non-negative decimal number and a unit CSS and LaTeX both
-- read — em, pt, cm, mm, in — or a unitless 0, which CSS reads and LaTeX
-- doesn't. CSS's rem and px aren't lengths here: XeLaTeX stops on either with
-- "Illegal unit of measure". A length past TeX's largest dimension, 16383.99pt,
-- isn't one either: it stops XeLaTeX ("Dimension too large"). An em counts at
-- the largest size a Keystone font reaches. A percentage, to 100, isn't a length
-- but a share of one, which only a width takes.
--
-- The one owner of the grammar: the css-length validator judges a value by it,
-- and a handler writing a length writes it through it, so a value the
-- validator accepts is one the handler can write.

local kast = ks_require("ast")

local M = {}

-- Each absolute unit's size in TeX points.
local PT = {
  pt = 1,
  cm = 72.27 / 2.54,
  mm = 72.27 / 25.4,
  ["in"] = 72.27,
}

-- An em where it measures most: \Huge, 2.488 times the body, on the largest
-- body a target allows (20pt). A spec holds it to lib/document-class/fontsize.lua.
M.LARGEST_EM_PT = 20 * 2.488

-- TeX's largest dimension, in points.
local MAX_PT = 16383.99

-- The points an em is converted at: a 12pt body.
local EM_PT = 12

--- The units a length takes, sorted.
M.UNITS = { "cm", "em", "in", "mm", "pt" }

--- A length's number and unit; a unitless 0 has an empty unit. Nil for anything
--- else: a negative number, an unknown unit, text around it, a length past
--- TeX's largest.
---@param raw string
---@return number|nil number
---@return string|nil unit
function M.parse(raw)
  if raw == "0" then
    return 0, ""
  end
  local num, unit = raw:match("^(%d*%.?%d+)(%a+)$")
  if not num or not (unit == "em" or PT[unit]) then
    return nil
  end
  num = tonumber(num)
  if num * (unit == "em" and M.LARGEST_EM_PT or PT[unit]) > MAX_PT then
    return nil
  end
  return num, unit
end

--- A length in em, at a 12pt body; nil for what isn't a length.
---@param raw string
---@return number|nil
function M.em(raw)
  local num, unit = M.parse(raw)
  if not num then
    return nil
  end
  if unit == "" then
    return 0
  end
  if unit == "em" then
    return num
  end
  return num * PT[unit] / EM_PT
end

--- A length as LaTeX reads it: as written, a unitless 0 as 0pt; nil for what
--- isn't a length.
---@param raw string
---@return string|nil
function M.latex(raw)
  local num, unit = M.parse(raw)
  if not num then
    return nil
  end
  if unit == "" then
    return "0pt"
  end
  return raw
end

--- A width as LaTeX reads it: a length, or a percentage as a share of the text's
--- width, "50%" as `0.50\textwidth`; nil for what is neither.
---@param raw string
---@return string|nil
function M.latex_width(raw)
  local share = M.percent(raw)
  if share then
    return kast.latex.share_of(share / 100, "textwidth")
  end
  return M.latex(raw)
end

--- What the grammar takes, as a phrase a message ends on: the units, and with
--- `percent` a whole percentage. The largest length is left out: the unit is
--- what an author gets wrong.
---@param percent boolean|nil
---@return string
function M.takes(percent)
  local takes = "a length in " .. table.concat(M.UNITS, ", ", 1, #M.UNITS - 1) .. " or " .. M.UNITS[#M.UNITS]
  if percent then
    takes = takes .. ", or a whole percentage to 100"
  end
  return takes
end

--- A whole percentage's number, 0 to 100: 50 for "50%"; nil for anything else.
--- A share past the whole of its container overflows the page, and in LaTeX
--- TeX's largest dimension.
---@param raw string
---@return number|nil
function M.percent(raw)
  local num = tonumber(raw:match("^(%d+)%%$"))
  if not num or num > 100 then
    return nil
  end
  return num
end

return M
