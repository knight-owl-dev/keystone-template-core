-- Wraps content in a narrowed (indented) block — left and right margins.
-- No attributes — pure structural wrapper. Composed into shortcuts like
-- epigraph through a template, where it provides indentation.
-- See README.md for usage. LaTeX wraps content in a keystonequote environment
-- (macros.tex), same pattern as aside.

local kast = ks_require("ast")

--- PDF: the content in a `keystonequote` environment (macros.tex).
---@param el kast.Div  a quote Div
---@return kast.Blocks
local function latex(el)
  return kast.latex.env("keystonequote", el.content)
end

--- EPUB/HTML: the div classed `quote` for style.css.
---@param el kast.Div  a quote Div
---@return kast.Div  the Div
local function html(el)
  el.classes = { "quote" }
  return el
end

--- DOCX/ODT: the div under the `Quote` paragraph style.
---@param el kast.Div  a quote Div
---@return kast.Div  the Div
local function docx(el)
  el.attributes["custom-style"] = "Quote"
  return el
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
