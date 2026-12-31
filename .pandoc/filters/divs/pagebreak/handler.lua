-- Inserts a page break for ::: pagebreak blocks.
-- See README.md for usage. EPUB/HTML styling loaded from style.css.

local kast = ks_require("ast")

--- PDF: `\clearpage`, which also flushes pending floats.
---@param _el kast.Div  a pagebreak Div
---@return kast.RawBlock  a RawBlock
local function latex(_el)
  return kast.latex.command_block("clearpage")
end

--- EPUB/HTML: an empty `pagebreak` div, which style.css breaks the page before.
--- Raw, so an anchor goes past it to the page it opens (handlers/anchor.lua).
---@param _el kast.Div  a pagebreak Div
---@return kast.RawBlock  a RawBlock
local function html(_el)
  return kast.html.element_block("div", { { "class", "pagebreak" } }, "")
end

--- DOCX: a paragraph holding an OOXML page break.
---@param _el kast.Div  a pagebreak Div
---@return kast.RawBlock  a RawBlock
local function docx(_el)
  return kast.RawBlock("openxml", '<w:p><w:r><w:br w:type="page"/></w:r></w:p>')
end

--- ODT: an empty paragraph in the `Pagebreak` style (style-odt.xml), which
--- breaks the page.
---@param _el kast.Div  a pagebreak Div
---@return kast.RawBlock  a RawBlock
local function odt(_el)
  return kast.RawBlock("opendocument", '<text:p text:style-name="Pagebreak"/>')
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    docx = docx,
    odt = odt,
  },
  takes_content = false,
}
