-- Inserts a scene break ornament for ::: scene-break blocks.
-- Content priority: div content > default "* * *". Custom ornaments are
-- supplied by a shortcut's template (not handler attributes).
-- LaTeX output uses \scenebreak{} for page-break protection.
-- See README.md for usage. EPUB/HTML styling loaded from style.css.

local kast = ks_require("ast")

local DEFAULT_ORNAMENT = "* * *"

--- PDF: the content flattened to inlines, else the default ornament, as
--- `\scenebreak`'s argument; the macro (macros.tex) keeps it from starting a
--- page.
---@param el kast.Div  a scene-break Div
---@return kast.Plain  a Plain
local function latex(el)
  local inlines = { kast.Str(DEFAULT_ORNAMENT) }
  if #el.content > 0 then
    inlines = kast.blocks_to_inlines(el.content)
  end
  return kast.Plain(kast.latex.wrap("scenebreak", inlines))
end

--- Give an empty div the default ornament, in the block its format needs.
---@param el kast.Div  a scene-break Div
---@param block fun(content: kast.Inline[]): kast.Block
local function fill(el, block)
  if #el.content == 0 then
    el.content = kast.Blocks({ block({ kast.Str(DEFAULT_ORNAMENT) }) })
  end
end

--- EPUB/HTML: the div classed `scene-break` for style.css, holding the default
--- ornament when empty.
---@param el kast.Div  a scene-break Div
---@return kast.Div  the Div
local function html(el)
  fill(el, kast.Plain)
  el.classes = { "scene-break" }
  return el
end

--- DOCX: the div under the `SceneBreak` paragraph style, holding the default
--- ornament when empty.
---@param el kast.Div  a scene-break Div
---@return kast.Div  the Div
local function docx(el)
  fill(el, kast.Plain)
  el.attributes["custom-style"] = "SceneBreak"
  return el
end

--- ODT: the div under the `SceneBreak` paragraph style. The ODT writer only
--- propagates custom-style to Para blocks, not Plain, so the default ornament
--- goes in a Para.
---@param el kast.Div  a scene-break Div
---@return kast.Div  the Div
local function odt(el)
  fill(el, kast.Para)
  el.attributes["custom-style"] = "SceneBreak"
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
    odt = odt,
  },
}
