-- Renders an attribution line from its content, which the shortcuts fronting
-- it fill from their text= attribute. The handler prepends an em-dash and
-- renders the line right-aligned in upright (non-italic) style. With no
-- content it renders nothing: optional-source fronts it that way, keeping the
-- attribution optional in the templates embedding it, while source requires
-- its text.
-- See README.md for usage.

local kast = ks_require("ast")

--- Em-dash + thin space prefix for non-LaTeX formats.
--- LaTeX uses \textemdash\, in the macro instead.
local EM_DASH = "\u{2014}\u{2009}"

--- The attribution, or nil for none to render.
---@param el kast.Div  a source Div
---@return kast.Inlines|nil
local function attribution_of(el)
  local attribution = kast.blocks_to_inlines(el.content)
  return #attribution > 0 and attribution or nil
end

--- The attribution after its em dash.
---@param attribution kast.Inlines
---@return kast.Inline[]
local function dashed(attribution)
  return { kast.Str(EM_DASH), table.unpack(attribution) }
end

--- PDF: the attribution as `\keystonesource` (macros.tex), which sets it
--- right-aligned after an em dash; dropped when there is none.
---@param el kast.Div  a source Div
---@return kast.Plain|kast.Removed  a Plain, or kast.Remove()
local function latex(el)
  local attribution = attribution_of(el)
  if not attribution then
    return kast.Remove()
  end

  return kast.Plain(kast.latex.wrap("keystonesource", attribution))
end

--- EPUB/HTML: a `source` div holding the em-dashed attribution, which style.css
--- right-aligns; dropped when there is none.
---@param el kast.Div  a source Div
---@return kast.Div|kast.Removed  a Div, or kast.Remove()
local function html(el)
  local attribution = attribution_of(el)
  if not attribution then
    return kast.Remove()
  end

  local line = kast.Plain(dashed(attribution))
  return kast.Div({ line }, kast.Attr("", { "source" }))
end

--- Shared DOCX/ODT handler: the em-dashed attribution under the `Source`
--- paragraph style; dropped when there is none. Both use custom-style but differ
--- in block type: DOCX propagates custom-style to Plain; ODT requires Para.
---@param el kast.Div                              a source Div
---@param block_fn fun(content: kast.Inline[]): kast.Block  kast.Plain (DOCX) or kast.Para (ODT)
---@return kast.Div|kast.Removed  a Div, or kast.Remove()
local function doc(el, block_fn)
  local attribution = attribution_of(el)
  if not attribution then
    return kast.Remove()
  end

  local line = block_fn(dashed(attribution))
  local style = kast.Attr("", {}, { ["custom-style"] = "Source" })
  return kast.Div({ line }, style)
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    --- DOCX: the attribution in a Plain (see doc).
    ---@param el kast.Div  a source Div
    ---@return kast.Div|kast.Removed  a Div, or kast.Remove()
    docx = function(el)
      return doc(el, kast.Plain)
    end,
    --- ODT: the attribution in a Para (see doc).
    ---@param el kast.Div  a source Div
    ---@return kast.Div|kast.Removed  a Div, or kast.Remove()
    odt = function(el)
      return doc(el, kast.Para)
    end,
  },
  takes_content = false,
}
