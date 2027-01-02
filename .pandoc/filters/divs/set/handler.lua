-- Emit an author-declared running-header mark at a point in the document.
--
-- `[John Keats]{.set mark="poem-author"}` (or the div form) emits
-- `\keystonesetmark{poem-author}{John Keats}`; the running header reads it back
-- via the `{poem-author}` placeholder. A heading sets the mark to its own text and
-- stays: `## Ode on a Grecian Urn {.set mark="poem-title"}`. This carries running
-- content no heading tracks — a poetry anthology's current author, say — into
-- the header.
-- The value persists until the next `.set` for that mark; empty content clears
-- it. See running-marks.tex for where a mark lands, marks/declarations.lua for
-- the declaration channel, page-furniture.lua for the placeholder and
-- `\NewMarkClass` wiring.
--
-- PDF-only: a mark is meaningless elsewhere and a div or span `.set` carries no
-- prose, so every non-latex format drops it; a heading stays, its mark dropped.
--
-- The mark is declared: its domain is the `mark` source, so the shortcut judged
-- it against `marks:` before it got here, and page-furniture created its class.

local kast = ks_require("ast")
local mark_setting = ks_require("marks.setting")
local running_line = ks_require("running.line")

--- The value a span or div sets: its content as one line, what that leaves out
--- reported.
---@param el kast.Span|kast.Div
---@param report Report
---@return kast.Inlines
local function value_of(el, report)
  local line, left = kast.line(el.content)
  local warning = running_line.warning("set", left)
  if warning then
    report.warn(warning)
  end
  return line
end

--- PDF, span: the mark, set to the span's content as one line.
---@param el kast.Span  a set Span
---@param report Report
---@return kast.RawInline[]  a list holding a RawInline
local function set_span(el, report)
  return { mark_setting.set_inline(el.attributes["mark"], value_of(el, report)) }
end

--- PDF, div: the mark, set to the div's content as one line.
---@param el kast.Div  a set Div
---@param report Report
---@return kast.RawBlock[]  a list holding a RawBlock
local function set_div(el, report)
  return { mark_setting.set_block(el.attributes["mark"], value_of(el, report)) }
end

--- A heading's mark, taken off it with the class: a marker leaves nothing on the
--- heading, as its div form leaves nothing.
---@param el kast.Header  a set Header
---@return string
local function take_mark(el)
  local name = el.attributes["mark"]
  el.attributes["mark"] = nil
  kast.without_class(el, "set")
  return name
end

--- PDF, heading: the heading, its text set ahead of it as the mark, which the
--- heading's line then carries.
---@param el kast.Header  a set Header
---@return kast.Block[]  a list of blocks
local function set_heading(el)
  local name = take_mark(el)
  return { mark_setting.set_block(name, mark_setting.heading_text(el)), el }
end

--- Outside PDF a heading stays without its mark.
---@param el kast.Header  a set Header
---@return kast.Header  the Header
local function keep_heading(el)
  take_mark(el)
  return el
end

--- Outside PDF the mark has no effect, so drop the element.
---@return kast.Removed
local function drop()
  return kast.Remove()
end

---@type Handler
return {
  stage = "render",
  div = { latex = set_div, default = drop },
  span = { latex = set_span, default = drop },
  header = { latex = set_heading, default = keep_heading },
  required_attributes = { "mark" },
  domain = { mark = "mark" },
  -- A span or div is the mark a PDF's head reads; a heading prints where it
  -- stands, and the mark it sets, a copy, leaves its citations out.
  traits = {
    inline = {
      forms = { "div", "heading" },
    },
    running = {
      forms = { "div", "span" },
      prints = { "latex" },
      read_by = "mark",
    },
  },
}
