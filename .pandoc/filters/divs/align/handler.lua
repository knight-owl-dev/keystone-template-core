-- Applies text alignment to ::: align divs via a single style= attribute.
-- See README.md for usage; macros.tex defines keystonejustify.

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")

-- Each style: its LaTeX environment and its DOCX/ODT paragraph style. `normal`
-- is false: it names the surrounding alignment, the state no style gives, so a
-- shortcut defaulting a style can still reach it.
local STYLES = {
  left = { env = "flushleft", docx = "AlignLeft" },
  center = { env = "center", docx = "Centered" },
  right = { env = "flushright", docx = "AlignRight" },
  justified = { env = "keystonejustify", docx = "Justified" },
  normal = false,
}

--- The alignment `style=` names, or nil to leave the surrounding alignment:
--- no style, or `normal`, which it clears off the div.
---@param el kast.Div  an align Div
---@return string|nil
local function style_of(el)
  local style = el.attributes["style"]
  if not style then
    return nil
  end

  if contracts.rendering(STYLES, style, "align", "style") == false then
    el.attributes["style"] = nil
    return nil
  end

  return style
end

--- Whether a PDF wraps the div: it names a style other than `normal`.
---@param el kast.Div  an align Div
---@return boolean
local function wraps(el)
  return style_of(el) ~= nil
end

--- PDF: the content inside the style's LaTeX alignment environment; nil leaves
--- the div as it stands.
---@param el kast.Div  an align Div
---@return kast.Blocks|nil
local function latex(el)
  local style = style_of(el)
  if not style then
    return nil
  end

  return kast.latex.env(STYLES[style].env, el.content)
end

--- EPUB/HTML: the div classed `style-<name>` for style.css to align, its
--- attribute consumed; nil leaves it.
---@param el kast.Div  an align Div
---@return kast.Div|nil  the Div
local function html(el)
  local style = style_of(el)
  if not style then
    return nil
  end

  el.classes = { "style-" .. style }
  el.attributes["style"] = nil
  return el
end

--- DOCX/ODT: the div under the style's paragraph style, which the writer reads
--- from `custom-style`; nil leaves it.
---@param el kast.Div  an align Div
---@return kast.Div|nil  the Div
local function docx(el)
  local style = style_of(el)
  if not style then
    return nil
  end

  el.attributes["custom-style"] = STYLES[style].docx
  el.attributes["style"] = nil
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
  domain = { style = collections.sorted_keys(STYLES) },
  traits = {
    encloses = {
      forms = { "div" },
      when = wraps,
    },
  },
}
