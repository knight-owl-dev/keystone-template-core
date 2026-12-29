-- font-credits handler — Print the credits the book's fonts ask for
--
-- Some font licenses ask a book for a credit. This prints each one the book's
-- fonts ask for, as a paragraph of its own, in the wording the font registry
-- holds. The build warns when a book owes a credit and its text has no such
-- block. lib/fonts/credits.lua keeps the record of both.
--
-- A book that owes none prints nothing, so the div can stay on its copyright
-- page whatever fonts it uses. A DOCX or ODT never owes one: it takes no fonts
-- from the registry.

local font_credits = ks_require("fonts.credits")
local kast = ks_require("ast")

--- Every format: a paragraph for each credit the book owes.
---@param _el kast.Div      a font-credits Div, always empty
---@param _report Report
---@param _locale Locale
---@param state BuildState
---@return kast.Para[]|kast.Removed
local function paragraphs(_el, _report, _locale, state)
  local out = {}
  for i, credit in ipairs(font_credits.owed(state)) do
    out[i] = kast.Para(credit)
  end
  return #out > 0 and out or kast.Remove()
end

--- Every format: warn about the fonts whose credit the book leaves out.
---@param _doc kast.Pandoc
---@param report Report
---@param _locale Locale
---@param state BuildState
local function check(_doc, report, _locale, state)
  local fonts = font_credits.missing(state)
  if #fonts == 0 then
    return
  end
  report.warn({
    problem = "the book uses a font without the credit its license asks for",
    offenders = fonts,
    remedy = "Add a font-credits block to the book's text, on the copyright page for example. It prints the credit for you.",
    see = "https://keystone.knight-owl.dev/errors/missing-font-credit/",
  })
end

---@type Handler
return {
  stage = "render",
  div = { default = paragraphs },
  global = {
    Pandoc = { default = check },
  },
  takes_content = false,
}
