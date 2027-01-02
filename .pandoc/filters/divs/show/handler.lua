-- show handler — Choose which value of a mark a running head shows
--
-- `[{entry}]{.show value=first}` in header or footer text: where a mark changes
-- on a page, the head shows the first value set there, the last, or the one in
-- effect at the top. The choice covers every mark read inside the span, the
-- built-in {part}, {chapter} and {section} included. page-furniture.lua fills
-- the placeholders after this handler has run, so the choice is a LaTeX command
-- around them: includes/running-marks.tex.
--
-- PDF only: no other format has a running head, so elsewhere the text stands
-- alone.

local kast = ks_require("ast")

--- PDF: the content, its marks read as `value` says.
---@param el kast.Span  a show Span
---@return kast.Inlines
local function latex(el)
  return kast.latex.wrap("keystoneshow", el.content, { args = { el.attributes["value"] } })
end

--- Outside PDF the choice has no effect, so the content stands alone.
---@param el kast.Span  a show Span
---@return kast.Inlines
local function bare(el)
  return el.content
end

---@type Handler
return {
  stage = "render",
  span = { latex = latex, default = bare },
  required_attributes = { "value" },
  domain = { value = { "first", "last", "top" } },
}
