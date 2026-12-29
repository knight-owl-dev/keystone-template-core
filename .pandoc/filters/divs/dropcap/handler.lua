-- Applies drop-cap styling to the first letter of a paragraph.
-- Supports both span syntax ([T]{.dropcap}) for explicit control and
-- div syntax (::: dropcap) for automatic first-character extraction.
-- See README.md for usage. LaTeX uses the lettrine package (macros.tex).

local contracts = ks_require("handlers.contracts")
local integer = ks_require("integer")
local font_registry = ks_require("fonts.registry")
local kast = ks_require("ast")
local locale = ks_require("locale")
local text = ks_require("text")

local family_map = font_registry.latex_family_map()

-- The lines a drop cap spans. Past a handful it is a mistake rather than a
-- design, and far past it — thousands — TeX stops on a dimension too large.
local MIN_LINES, MAX_LINES = 1, 10

--- The lines a drop cap spans, 3 when none is set.
---@param el kast.Div|kast.Span  a dropcap Div or Span
---@return integer
local function lines_of(el)
  local raw = el.attributes["lines"]
  if not raw then
    return 3
  end
  local lines = integer.parse(raw)
  if lines then
    return lines
  end
  contracts.outside("dropcap", "lines", raw)
  error("unreachable")
end

--- The optional font-family's LaTeX command and registry key, or nil.
---@param el kast.Div|kast.Span  a dropcap Div or Span
---@return string|nil command
---@return string|nil key
local function resolve_family(el)
  local family = el.attributes["font-family"]
  if not family then
    return nil
  end
  local key = font_registry.canonical(family)
  return contracts.rendering(family_map, key, "dropcap", "font-family"), key
end

--- Whether a paragraph opens with a letter to enlarge. One opening with a
--- quotation mark doesn't: the author chooses whether to enlarge the mark, the
--- letter or both, with the span form.
---@param para kast.Para
---@return boolean
local function opens_with_text(para)
  local lead = para.content[1]
  if lead == nil or lead.t ~= "Str" then
    return false
  end
  ---@cast lead kast.Str
  return not locale.opens_with_quotation_mark(lead.text)
end

--- The div's first paragraph and its index, when it opens with plain text to
--- take the letter from; nil, warned, otherwise.
---@param el kast.Div  a dropcap Div
---@param report Report
---@return kast.Para|nil para
---@return integer|nil index
local function find_first_para(el, report)
  for i, block in ipairs(el.content) do
    if block.t == "Para" then
      ---@cast block kast.Para
      if not opens_with_text(block) then
        report.warn({
          problem = "dropcap: the paragraph doesn't open with plain text",
          remedy = "Use the span form to choose the letter.",
          see = "https://keystone.knight-owl.dev/writing/typography/#drop-caps",
        })
        return nil
      end
      return block, i
    end
  end
  report.warn({
    problem = "dropcap: no paragraph found in div content",
    see = "https://keystone.knight-owl.dev/writing/typography/#drop-caps",
  })
  return nil
end

--- Whether the span has a letter to drop; warns when it is empty. Both span
--- paths reject empty content identically.
---@param el kast.Span  a dropcap Span
---@param report Report
---@return boolean
local function has_span_content(el, report)
  if #el.content == 0 then
    report.warn({
      problem = "dropcap: empty span content",
      see = "https://keystone.knight-owl.dev/writing/typography/#drop-caps",
    })
    return false
  end
  return true
end

--- The paragraph's first character and the rest of its leading Str; nil,
--- warned, when there is none. Both div paths pull it the same way.
---@param para kast.Para  a Para opening with a Str
---@param report Report
---@return string char
---@return string rest
---@overload fun(para: kast.Para, report: Report): nil
local function first_char_of(para, report)
  local lead = para.content[1]
  ---@cast lead kast.Str
  local char, rest = text.first_char(lead.text)
  if not char then
    report.warn({ problem = "dropcap: could not extract first character" })
    return nil
  end
  return char, rest
end

--- Open a paragraph with the letter, `rest` being what its leading Str has left.
---@param para kast.Para  a Para opening with a Str
---@param letter kast.Inline[]
---@param rest string
local function open_with(para, letter, rest)
  local content = kast.List(letter)
  if rest ~= "" then
    content:insert(kast.Str(rest))
  end
  for i = 2, #para.content do
    content:insert(para.content[i])
  end
  para.content = content
end

--- The classes style.css and the font rules read.
---@param el kast.Div|kast.Span  a dropcap Div or Span
---@return string[]
local function classes_of(el)
  local _, family_key = resolve_family(el)
  local classes = { "dropcap" }
  if family_key then
    classes[#classes + 1] = "font-family-" .. family_key
  end
  return classes
end

--- The inline style telling style.css how many lines the letter spans.
---@param el kast.Div|kast.Span  a dropcap Div or Span
---@return string css
local function lines_style(el)
  return kast.css.style({ { "--dropcap-lines", lines_of(el) } })
end

--- A `\lettrine` letter, in the element's font family when it sets one. The empty
--- argument is the rest of its word, which stays in the text. The letter stays
--- AST, for a later pass to reach a style inside.
---@param el kast.Div|kast.Span  a dropcap Div or Span
---@param letter kast.Inline[]
---@return kast.Inlines
local function lettrine(el, letter)
  local family_cmd = resolve_family(el)
  local first = family_cmd and kast.latex.group({ family_cmd }, letter) or letter
  local spec = { opts = { kast.latex.keyval("lines", lines_of(el)) }, rest = { "" } }
  return kast.latex.wrap("lettrine", first, spec)
end

--- PDF: the span's content as a `\lettrine` letter, in its font family when one
--- is set; nil, warned, for an empty span.
---@param el kast.Span  a dropcap Span
---@param report Report
---@return kast.Inlines|nil
local function span_latex(el, report)
  if not has_span_content(el, report) then
    return nil
  end
  return lettrine(el, el.content)
end

--- EPUB/HTML: the span classed `dropcap` (and `font-family-<key>`), its line
--- count handed to style.css as `--dropcap-lines`; nil, warned, when empty.
---@param el kast.Span  a dropcap Span
---@param report Report
---@return kast.Span|nil  the Span
local function span_html(el, report)
  if not has_span_content(el, report) then
    return nil
  end

  el.classes = classes_of(el)
  el.attributes["style"] = lines_style(el)
  el.attributes["lines"] = nil
  el.attributes["font-family"] = nil
  return el
end

--- PDF: the div unwrapped, its first paragraph opening with its first character
--- as a `\lettrine` letter; nil, warned, when no letter can be taken.
---@param el kast.Div  a dropcap Div
---@param report Report
---@return kast.Block[]|nil  its content blocks
local function div_latex(el, report)
  local para = find_first_para(el, report)
  if not para then
    return nil
  end

  local char, rest = first_char_of(para, report)
  if not char then
    return nil
  end

  open_with(para, lettrine(el, { kast.Str(char) }), rest)

  return el.content
end

--- EPUB/HTML: the div unwrapped, its first character split off into a dropcap
--- span as span_html renders one; nil, warned, when no letter can be taken.
---@param el kast.Div  a dropcap Div
---@param report Report
---@return kast.Block[]|nil  its content blocks
local function div_html(el, report)
  local para = find_first_para(el, report)
  if not para then
    return nil
  end

  local char, rest = first_char_of(para, report)
  if not char then
    return nil
  end

  local attr = kast.Attr("", classes_of(el), { style = lines_style(el) })
  open_with(para, { kast.Span({ kast.Str(char) }, attr) }, rest)

  return el.content
end

--- DOCX/ODT: the element left as it is, its first letter normal.
---@param _el kast.Div|kast.Span  a dropcap Div or Span
---@return nil
local function default(_el)
  return nil
end

---@type Handler
return {
  stage = "render",
  span = {
    latex = span_latex,
    html = span_html,
    epub = span_html,
    docx = default,
    odt = default,
  },
  div = {
    latex = div_latex,
    html = div_html,
    epub = div_html,
    docx = default,
    odt = default,
  },
  domain = {
    ["font-family"] = "font-family",
    lines = { integer = { min = MIN_LINES, max = MAX_LINES } },
  },
}
