-- Switch the following chapters to appendix numbering for ::: appendix.
--
-- `\appendix` is a positional switch: every sectioning unit after it renumbers
-- — chapters in book/report/KOMA, sections in the article family — and the
-- running label becomes `\appendixname`. Pandoc's babel/polyglossia setup
-- localizes that from the document `lang`, so `\appendix` alone carries the
-- right label. The div is a marker: authors drop it in a control file or atop
-- their first appendix chapter. It takes no content: chapters inside would
-- suggest that the appendices end with the div. A heading is the marker on the
-- first appendix itself: `# Sources {.appendix}` switches just before it.
--
-- Lettered chapters and A.1/A.2 subsection numbering are a documentclass
-- artifact with no analog in other writers, so the switch is LaTeX-only. In
-- every other format the marker vanishes, and a heading stays a plain heading.
--
-- `numbering=` selects the enumerator via CSS list-style tokens. The default
-- upper-alpha needs nothing in a Latin alphabet: `\appendix` already sets
-- `\Alph`. Others go through macros.tex, as do the letters of a book whose
-- alphabet isn't Latin. Those come from the locale rather than babel's own
-- counters, which follow the language at the heading: an appendix opening
-- inside a German passage would find no Cyrillic there.

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")

---@class AppendixNumbering  how an enumerator prints
---@field counter string            its LaTeX counter format, a command named without its backslash
---@field letters? "upper"|"lower"  which of the locale's letters it counts in, where the locale has its own

local DEFAULT = "upper-alpha"

-- Each enumerator, by its CSS list-style token.
---@type table<string, AppendixNumbering>
local NUMBERING = {
  ["upper-alpha"] = { counter = "Alph", letters = "upper" },
  ["lower-alpha"] = { counter = "alph", letters = "lower" },
  ["upper-roman"] = { counter = "Roman" },
  ["lower-roman"] = { counter = "roman" },
  ["arabic"] = { counter = "arabic" },
}

--- The command numbering appendices in `letters`, which `\ifcase` picks from.
---@param letters string  separated by spaces
---@return kast.RawBlock
local function in_letters(letters)
  local each = {}
  for letter in letters:gmatch("%S+") do
    each[#each + 1] = letter
  end
  return kast.latex.command_block("keystoneappendixletters", { args = { kast.latex.cases(each) } })
end

--- The command setting the enumerator `numbering=` picks, or nil when
--- `\appendix` alone sets it.
---@param el kast.Div|kast.Header  an appendix Div or Header
---@param locale Locale
---@return kast.RawBlock|nil
local function numbering(el, locale)
  local token = el.attributes["numbering"] or DEFAULT
  local style = contracts.rendering(NUMBERING, token, "appendix", "numbering")
  local letters = style.letters and locale.letters and locale.letters[style.letters]
  if letters then
    return in_letters(letters)
  end
  if token == DEFAULT then
    return nil
  end
  return kast.latex.command_block("keystoneappendixnumbering", { args = { style.counter } })
end

--- The switch to appendix numbering: `\appendix`, then the enumerator, unless
--- `\appendix` alone sets it.
---@param el kast.Div|kast.Header  an appendix Div or Header
---@param locale Locale
---@return kast.RawBlock[]  a list of RawBlocks
local function switch(el, locale)
  local blocks = { kast.latex.command_block("appendix") }
  local enumerator = numbering(el, locale)
  if enumerator then
    table.insert(blocks, enumerator)
  end
  return blocks
end

--- PDF: the switch.
---@param el kast.Div  an appendix Div
---@param _ Report
---@param locale Locale
---@return kast.RawBlock[]  a list of RawBlocks
local function latex(el, _, locale)
  return switch(el, locale)
end

--- A heading, checked in every format: only a top-level one starts the
--- appendices, since below it `\appendix` resets the counter the heading
--- numbers from. It loses its class and `numbering=`: a marker leaves nothing on
--- the heading, as its div form leaves nothing.
---@param el kast.Header  an appendix Header
---@param report Report
---@return kast.Header  the Header
local function bare(el, report)
  if el.level > 1 then
    report.fatal({
      problem = "appendix: only a # heading can start the appendices",
      because = "Appendix numbering restarts the top-level headings.",
      remedy = "Move it to the # heading where the appendices begin.",
      see = "https://keystone.knight-owl.dev/writing/manuscript/#appendices",
    })
  end
  el.attributes["numbering"] = nil
  return kast.without_class(el, "appendix")
end

--- PDF: the switch, then the bare heading.
---@param el kast.Header  an appendix Header
---@param report Report
---@param locale Locale
---@return kast.Block[]  a list of blocks
local function heading_latex(el, report, locale)
  local blocks = switch(el, locale)
  table.insert(blocks, bare(el, report))
  return blocks
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    default = kast.Remove,
  },
  header = {
    latex = heading_latex,
    default = bare,
  },
  takes_content = false,
  domain = { numbering = collections.sorted_keys(NUMBERING) },
}
