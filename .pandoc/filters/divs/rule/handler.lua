-- Conditional horizontal rule for decorating composed shortcuts.
-- Renders a thin horizontal line when style=ruled, and nothing otherwise, so a
-- composed shortcut's rules stay optional.
-- See README.md for usage.

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")

-- Each style, and whether it draws the rule.
local DRAWS = { plain = false, ruled = true }

--- Wrap each format renderer so the drawing guard lives in one place: the hook
--- renders the rule only for a `style=` that draws it, else drops the element.
---@param render DivHook  the format's rule
---@return DivHook  the format's hook
local function when_ruled(render)
  return function(el, report, locale, state)
    local style = el.attributes["style"]
    if style == nil or not contracts.rendering(DRAWS, style, "rule", "style") then
      return kast.Remove()
    end
    return render(el, report, locale, state)
  end
end

--- PDF: `\keystonerule` (macros.tex).
local latex = when_ruled(function()
  return kast.latex.command_block("keystonerule")
end)

--- EPUB/HTML: an empty `rule` div for style.css. A native Pandoc Div, so Pandoc
--- handles the XHTML serialization.
local html = when_ruled(function()
  return kast.Div({}, kast.Attr("", { "rule" }))
end)

--- DOCX/ODT: a blank paragraph under the `Rule` paragraph style.
local docx = when_ruled(function()
  return kast.Div({ kast.Para({ kast.Str(" ") }) }, kast.Attr("", {}, { ["custom-style"] = "Rule" }))
end)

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
  takes_content = false,
  domain = { style = collections.sorted_keys(DRAWS) },
}
