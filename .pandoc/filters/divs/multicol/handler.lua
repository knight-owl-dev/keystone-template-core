-- Wraps content in a multi-column layout using the multicol LaTeX package
-- (PDF) or CSS column-count (EPUB/HTML).
-- See README.md for usage. LaTeX macros loaded from macros.tex.

local kast = ks_require("ast")
local contracts = ks_require("handlers.contracts")
local integer = ks_require("integer")

-- The columns a multicol takes.
local MIN_COLS, MAX_COLS = 2, 4

-- The columns with none set, which style.css lays out for EPUB.
local DEFAULT_COLS = 2

--- The column count, DEFAULT_COLS when none is set.
---@param el kast.Div  a multicol Div
---@return integer
local function cols_of(el)
  local raw = el.attributes["cols"]
  if not raw then
    return DEFAULT_COLS
  end
  local cols = integer.parse(raw)
  if cols then
    return cols
  end
  contracts.outside("multicol", "cols", raw)
  error("unreachable")
end

--- PDF: the content in a `multicols` environment of that many columns.
---@param el kast.Div  a multicol Div
---@return kast.Blocks
local function latex(el)
  return kast.latex.env("multicols", el.content, { args = { tostring(cols_of(el)) } })
end

--- EPUB/HTML: the div classed `multicol` for style.css, a count other than its
--- default 2 set inline as `column-count`.
---@param el kast.Div  a multicol Div
---@return kast.Div  the Div
local function html(el)
  local cols = cols_of(el)

  el.classes = { "multicol" }
  if cols ~= DEFAULT_COLS then
    el.attributes["style"] = kast.css.style({ { "column-count", cols } })
  end
  el.attributes["cols"] = nil
  return el
end

--- DOCX/ODT: no multi-column, so the div unwraps to single-column content.
---@param el kast.Div  a multicol Div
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
  domain = { cols = { integer = { min = MIN_COLS, max = MAX_COLS } } },
  traits = {
    encloses = {
      forms = { "div" },
    },
  },
}
