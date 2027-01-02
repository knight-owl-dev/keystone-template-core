-- line-fields.lua — The metadata fields that print as lines of text
--
-- A title-page field (format-registry.lua's `lines`) prints as lines, and a
-- heading set in metadata (its `headings`) prints as one line. A line holds
-- only text, and a handler can turn a div into something else: a paragraph, a
-- `<div>`, or raw LaTeX that opens a group in one line and closes it in the
-- next. So this replaces the divs before the handlers run:
--
--   a handler with the    a span around each line of text; or the div as it is,
--   `inline` trait        when its hook makes something a line can hold
--   any other handler     the div's text, with a warning
--   an author's own div   a span around each line, to keep its class or language
--
-- A note is left alone: it prints apart from the line.
--
-- `heading` returns the finished line, before any handler runs, so a div can't
-- wait there for its hook and gives its text with a warning. A title-page field
-- takes two steps: `title` before the handlers and `title_lines` after them,
-- because page-furniture.lua reads its paragraphs in between.
--
-- See https://keystone.knight-owl.dev/engine/handlers/#traits for the trait.

local citation = ks_require("citation")
local format_registry = ks_require("format-registry")
local kast = ks_require("ast")
local ns = ks_require("handlers.namespace")

local M = {}

---@class FieldPlace  where a field is set, as a warning names it
---@field holds string   what it can hold
---@field left string    what happens to anything else
---@field remedy string
---@field hooks boolean  whether the handlers run after the field is read

---@type FieldPlace
local TITLE_PAGE = {
  holds = "the title page sets it as lines",
  left = "It is left out of the title page.",
  remedy = "Write it as lines of text.",
  hooks = true,
}

---@type FieldPlace
local HEADING = {
  holds = "a heading holds one line",
  left = "It is left out of the heading.",
  remedy = "Write it as one line of text.",
  hooks = false,
}

--- A filter that removes raw markup the format doesn't print, which would
--- otherwise leave an empty line.
---@param format_key string  Canonical key from format_registry.resolve_key()
---@return kast.Filter
local function dropping_unprinted(format_key)
  return kast.inspect.dropping_raw(function(raw_format)
    return format_registry.prints_raw(format_key, raw_format)
  end)
end

--- Whether a handler renders `el`.
---@param el kast.Div|kast.Header
---@return boolean
local function is_handled(el)
  for _, class in ipairs(el.classes) do
    if ns.is_handler_class(class) then
      return true
    end
  end
  return false
end

--- Replace a div with its blocks, each line of text wrapped in a span with the
--- div's attributes. A list's markers and terms go inside the span. Notes, and
--- divs that wait for their own handler, are not entered.
---@param div kast.Div
---@return kast.Blocks
local function as_spans(div)
  local span = kast.spanner(div.attr)
  local filter = { traverse = "topdown" }

  ---@param el kast.Para|kast.Plain|kast.Header
  ---@return kast.Block
  ---@return boolean
  local function text(el)
    el.content = span(el.content)
    return el, false
  end
  filter.Para, filter.Plain, filter.Header = text, text, text

  --- Each line in a span of its own.
  ---@param el kast.LineBlock
  ---@return kast.LineBlock
  ---@return boolean
  function filter.LineBlock(el)
    for i, line in ipairs(el.content) do
      el.content[i] = span(line)
    end
    return el, false
  end

  ---@param el kast.OrderedList|kast.DefinitionList
  ---@return kast.Blocks
  ---@return boolean
  local function list(el)
    return kast.walk(kast.items(el), filter), false
  end
  filter.OrderedList, filter.DefinitionList = list, list

  --- A div that waits for its handler isn't entered.
  ---@param el kast.Div
  ---@return nil
  ---@return boolean
  function filter.Div(el)
    return nil, not is_handled(el)
  end

  return kast.walk(div.content, filter)
end

--- Fit an element into a line, for a handler with the `inline` trait: a div the
--- trait lists in `spans` becomes spans, and anything else stays as it is.
---@param el kast.Div|kast.Header
---@param _ Report
---@param use TraitUse
---@return kast.Blocks|kast.Div|kast.Header
---@return boolean whole  whether it stays as it is, for its hook to render
function M.as_inline(el, _, use)
  if el.t == "Div" and use.settings.spans ~= nil then
    ---@cast el kast.Div
    return as_spans(el), false
  end
  return el, true
end

--- The content of an element, without the element.
---@param el kast.Div|kast.Header
---@return kast.Blocks
local function text_of(el)
  if el.t == "Div" then
    ---@cast el kast.Div
    return el.content
  end
  ---@cast el kast.Header
  return kast.Blocks({ kast.Para(el.content) })
end

--- The warning for a shortcut in `key` that a line can't hold.
---@param key string
---@param place FieldPlace
---@param cited string[]  the lines citing it
---@return Callout
local function shapeless(key, place, cited)
  return {
    problem = key .. ": " .. place.holds .. ", which a block shortcut can't shape",
    effect = "Only its text is set.",
    remedy = "Use a shortcut with an inline form, such as font, or none.",
    describe = function()
      return cited
    end,
    code = "KC041",
  }
end

--- An empty list of warnings, and a function that adds one for an element. A
--- shortcut built from several handlers warns once, not once for each.
---@param key string
---@param place FieldPlace
---@return Callout[] warnings
---@return fun(el: kast.Div|kast.Header) refuse
local function refusals(key, place)
  local warnings, seen = {}, {}
  return warnings,
    function(el)
      local cited = citation.describe(el, citation.take(el))
      local source = table.concat(cited, "\n")
      if not seen[source] then
        seen[source] = true
        warnings[#warnings + 1] = shapeless(key, place, cited)
      end
    end
end

--- Replace the divs, heading shortcuts and figures in the field `key` with what
--- a line can hold. A figure becomes its image and caption, since its handler
--- would float it. Inner divs go first, so their spans end up inside the outer
--- ones.
---@param key string
---@param value kast.MetaValue|nil
---@param inline table  by element type, `as_inline` for an element whose handler declares the trait; nil for any other
---@param place FieldPlace
---@return kast.MetaValue|nil
---@return Callout[] warnings  for each shortcut whose text alone is left
local function settled(key, value, inline, place)
  local warnings, refuse = refusals(key, place)

  --- A handler's `el` as a line takes it.
  ---@param el kast.Div|kast.Header
  ---@return kast.Blocks|kast.Div|kast.Header
  local function settle(el)
    local fit, whole = inline[el.t](el)
    if fit ~= nil and (place.hooks or not whole) then
      return fit
    end
    refuse(el)
    return text_of(el)
  end

  local filter = { traverse = "topdown" }
  --- A div as a line takes it, the divs inside it first.
  ---@param div kast.Div
  ---@return kast.Blocks|kast.Div|kast.Header
  ---@return boolean
  function filter.Div(div)
    div.content = kast.walk(div.content, filter)
    return is_handled(div) and settle(div) or as_spans(div), false
  end
  --- A heading shortcut as a line takes it; any other heading stays.
  ---@param heading kast.Header
  ---@return kast.Blocks|kast.Div|kast.Header
  ---@return boolean
  function filter.Header(heading)
    return is_handled(heading) and settle(heading) or heading, false
  end
  --- A figure's image and caption.
  ---@param figure kast.Figure
  ---@return kast.Blocks
  ---@return boolean
  function filter.Figure(figure)
    return kast.inspect.figure_blocks(figure), false
  end
  --- A note stays as it is: its text is set apart from the line.
  ---@param note kast.Note
  ---@return kast.Note
  ---@return boolean
  function filter.Note(note)
    return note, false
  end
  return kast.meta.walk(value, filter), warnings
end

--- The warning for blocks left out of `key`, such as a table or a rule.
---@param key string
---@param left string[]
---@param place FieldPlace
---@return Callout
local function left_out(key, left, place)
  return {
    problem = key .. ": " .. place.holds,
    offenders = left,
    effect = place.left,
    remedy = place.remedy,
    code = "KC041",
  }
end

--- Prepare the title-page field `key` for the handlers: replace the divs a line
--- can't hold, and keep the paragraphs.
---@param key string
---@param value kast.MetaValue|nil
---@param inline table  as `settled` takes it
---@return kast.MetaValue|nil
---@return Callout[] warnings  for what a line can't shape
function M.title(key, value, inline)
  return settled(key, value, inline, TITLE_PAGE)
end

--- Join the paragraphs of the title-page field `key` into lines, once the
--- handlers have run.
---@param key string
---@param value kast.MetaValue|nil
---@param format_key string  Canonical key from format_registry.resolve_key()
---@return kast.MetaValue|nil
---@return Callout[] warnings  for what a line can't hold
function M.title_lines(key, value, format_key)
  local printed = kast.meta.walk(value, dropping_unprinted(format_key))
  local set, left = kast.meta.lines(printed)
  return set, #left > 0 and { left_out(key, left, TITLE_PAGE) } or {}
end

--- Read the heading `key` as one line of text; nil when it is unset or has
--- nothing to print.
---@param key string
---@param value kast.MetaValue|nil
---@param inline table  as `settled` takes it
---@param format_key string  Canonical key from format_registry.resolve_key()
---@return kast.Inlines|nil line
---@return Callout[] warnings  for what the line can't shape or hold
function M.heading(key, value, inline, format_key)
  local text, warnings = settled(key, value, inline, HEADING)
  local printed = kast.meta.walk(text, dropping_unprinted(format_key))
  local line, left = kast.meta.line(printed, { images = true })
  if #left > 0 then
    warnings[#warnings + 1] = left_out(key, left, HEADING)
  end
  return line, warnings
end

return M
