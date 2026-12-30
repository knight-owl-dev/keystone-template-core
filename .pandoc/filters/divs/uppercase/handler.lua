-- uppercase handler — Set text in capitals
--
-- `[{chapter}]{.uppercase}` in header or footer text, `[text]{.uppercase}` and
-- `::: uppercase` in the manuscript. Only text is capitalized: code, math, notes
-- and bare addresses stay as typed (kast.setting_text).
--
-- PDF capitalizes the characters, in LaTeX, which knows the book's language and
-- what a mark holds; the capitals go inside any `show`, which chooses the mark
-- first. Elsewhere the text stays as typed and only its look changes, so a
-- reader's search finds it.

local kast = ks_require("ast")
local capitals = ks_require("running.capitals")
local text_style = ks_require("handlers.text-style")

--- DOCX/ODT: a run of text under the character style.
---@param run kast.Inline[]
---@return kast.Inline[]
local function in_style(run)
  return { kast.Span(run, kast.Attr("", {}, { ["custom-style"] = "Uppercase" })) }
end

--- EPUB/HTML: a run of text under style.css's class.
---@param run kast.Inline[]
---@return kast.Inline[]
local function in_class(run)
  return { kast.Span(run, kast.Attr("", { "uppercase" })) }
end

--- The hook that sets each run of an element's text with `set`.
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return fun(el: kast.Div|kast.Span): any
local function setting(set)
  return text_style.hook("uppercase", kast.setting_text(set))
end

local hooks = {
  latex = setting(capitals.set),
  html = setting(in_class),
  epub = setting(in_class),
  docx = setting(in_style),
  odt = setting(in_style),
}

return text_style.handler(hooks)
