-- Suppresses first-line paragraph indentation within its scope.
-- LaTeX: wraps content in a group with \parindent set to 0.
-- EPUB/HTML: sets the no-indent class on the div.
-- DOCX/ODT: unwraps content (review format, not worth per-section override).

local kast = ks_require("ast")

local ZERO_INDENT = kast.latex.command("setlength", { args = { kast.latex.command("parindent"), "0pt" } })

--- PDF: the content in a group that zeroes `\parindent`, so the indent returns
--- after it.
---@param el kast.Div  a no-indent Div
---@return kast.Blocks
local function latex(el)
  return kast.latex.group_blocks({ ZERO_INDENT }, el.content)
end

--- EPUB/HTML: the div classed `no-indent` for style.css.
---@param el kast.Div  a no-indent Div
---@return kast.Div  the Div
local function html(el)
  el.classes = { "no-indent" }
  return el
end

--- DOCX/ODT: the content unwrapped (see the header).
---@param el kast.Div  a no-indent Div
---@return kast.Block[]  its content blocks
local function docx(el)
  return el.content
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    docx = docx,
    odt = docx,
  },
  traits = {
    encloses = {
      forms = { "div" },
    },
  },
}
