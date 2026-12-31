-- ast/runs.lua — Filters that style text one run at a time
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- A run is a stretch of neighboring inlines that one style can wrap. A caller
-- brings a function that wraps a run, and a filter here finds the runs. There are
-- three kinds: words alone (setting_text), everything a line prints
-- (setting_line), or everything but what the caller leaves out (setting_around).

local construct = ks_require("ast.construct")
local inspect = ks_require("ast.inspect")
local text = ks_require("text")

local M = {}

local NO_BREAK_SPACE = "\u{A0}"

-- The boxes that `- [ ]` and `- [x]` become in a task list.
local CHECKBOX = { ["☐"] = true, ["☒"] = true }

--- Whether an inline is a word. Empty text isn't, nor is a task's box.
---@param el kast.Inline
---@return boolean
local function is_word(el)
  if el.t ~= "Str" then
    return false
  end
  ---@cast el kast.Str
  return el.text ~= "" and not CHECKBOX[el.text]
end

-- Containers a style can wrap whole, as long as everything inside can be wrapped.
local STYLED_WHOLE = {
  Emph = true,
  Strong = true,
  SmallCaps = true,
  Superscript = true,
  Subscript = true,
  Quoted = true,
}

--- Whether an inline is code or inline math.
---@param el kast.Inline
---@return boolean
local function is_typeset(el)
  ---@cast el kast.Math
  return el.t == "Code" or (el.t == "Math" and el.mathtype == "InlineMath")
end

--- Whether an inline is display math.
---@param el kast.Inline|nil
---@return boolean
local function is_display(el)
  ---@cast el kast.Math
  return el ~= nil and el.t == "Math" and el.mathtype == "DisplayMath"
end

--- What belongs in a run. `holds` says whether an inline is part of the run,
--- given the run so far and the inlines before and after it. An inline that isn't part ends
--- the run; `enters` says whether to look for more runs inside it. With
--- `styles_marks`, a quote that can't be part has its marks styled as text.
---@class RunKind
---@field holds fun(el: kast.Inline, run: kast.Inline[], before: kast.Inline|nil, after: kast.Inline|nil): boolean
---@field enters fun(el: kast.Inline): boolean
---@field styles_marks? boolean

--- Whether an inline is a task's box.
---@param el kast.Inline|nil
---@return boolean
local function is_checkbox(el)
  ---@cast el kast.Str
  return el ~= nil and el.t == "Str" and CHECKBOX[el.text] == true
end

-- Words and the spaces between them. A run starts at a word, never at a space:
-- Pandoc's writers know a task by the box and the space that open its item, so
-- both have to stay where they are.
---@type RunKind
local TEXT = {
  holds = function(el, run)
    return is_word(el) or (inspect.is_gap(el) and #run > 0)
  end,
  enters = function(el)
    return not inspect.written_address(el)
  end,
}

-- Everything a line prints, except notes, images, raw markup and display math. A
-- run may start at a space, so an underline has no hole beside a link. The space
-- after a task's box is left out, for the reason TEXT gives, and so is one beside
-- display math, where TeX prints none. A bare address is part of a run whole, since
-- a writer breaks a long one only while it is a link.
---@type RunKind
local LINE

--- Whether all of `inlines` fit in one LINE run.
---@param inlines kast.Inline[]
---@return boolean
local function is_line(inlines)
  for i, el in ipairs(inlines) do
    if not LINE.holds(el, inlines, inlines[i - 1], inlines[i + 1]) then
      return false
    end
  end
  return true
end

LINE = {
  holds = function(el, _, before, after)
    if STYLED_WHOLE[el.t] then
      ---@cast el kast.Emph
      return is_line(el.content)
    end
    if inspect.address_class(el) then
      return true
    end
    if inspect.is_gap(el) then
      return not (is_checkbox(before) or is_display(before) or is_display(after))
    end
    return is_word(el) or is_typeset(el)
  end,
  enters = function()
    return true
  end,
  styles_marks = true,
}

--- `inlines` with each quote that can't be part of a run as its text between
--- its marks.
---@param inlines kast.Inline[]
---@param kind RunKind
---@return kast.Inlines
local function with_marks_as_text(inlines, kind)
  local out = pandoc.Inlines({})
  for _, el in ipairs(inlines) do
    if el.t == "Quoted" and not kind.holds(el, {}) then
      ---@cast el kast.Quoted
      local quote = construct.quote_as_text(el, inspect.quote_marks(el))
      out:extend(with_marks_as_text(quote, kind))
    else
      out:insert(el)
    end
  end
  return out
end

--- `inlines` with the no-break spaces that indent a line apart from its first
--- word, and where they stand. TeX drops a space opening a line unless Pandoc's
--- writer guards it, and the writer guards one that stands bare after the break.
---@param inlines kast.Inline[]
---@param opens_line boolean  whether a line starts with them, as one of verse does
---@return kast.Inline[]
---@return table<integer, true> indents  by position
local function with_indents_apart(inlines, opens_line)
  local out, indents = {}, {}
  local at_start = opens_line
  for _, el in ipairs(inlines) do
    local indent, rest = "", ""
    if at_start and el.t == "Str" then
      ---@cast el kast.Str
      indent, rest = text.leading(el.text, NO_BREAK_SPACE)
    end
    if indent == "" then
      out[#out + 1] = el
    else
      out[#out + 1] = pandoc.Str(indent)
      indents[#out] = true
      out[#out + 1] = rest ~= "" and pandoc.Str(rest) or nil
    end
    at_start = el.t == "LineBreak"
  end
  return out, indents
end

--- `inlines` with each run of `kind` replaced by `set(run)`, inside containers too.
---@param inlines kast.Inline[]
---@param kind RunKind
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@param opens_line boolean|nil  whether `inlines` are a line of verse
---@return kast.Inlines
local function with_runs_set(inlines, kind, set, opens_line)
  if kind.styles_marks then
    inlines = with_marks_as_text(inlines, kind)
  end
  local indents
  inlines, indents = with_indents_apart(inlines, opens_line or false)
  local out, run = pandoc.Inlines({}), {}

  --- Set the run and start another.
  local function end_run()
    out:extend(#run > 0 and set(run) or run)
    run = {}
  end

  for i, el in ipairs(inlines) do
    if not indents[i] and kind.holds(el, run, inlines[i - 1], inlines[i + 1]) then
      run[#run + 1] = el
    else
      end_run()
      local content = inspect.inline_content(el)
      if content and kind.enters(el) then
        ---@cast el kast.Span
        el.content = with_runs_set(content, kind, set)
      end
      out:insert(el)
    end
  end
  end_run()
  return out
end

--- A filter that replaces each run of `kind` with `set(run)`.
---@param kind RunKind
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return kast.Filter
local function setting(kind, set)
  return {
    traverse = "topdown",
    LineBlock = function(verse)
      for i, line in ipairs(verse.content) do
        verse.content[i] = with_runs_set(line, kind, set, true)
      end
      return verse, false
    end,
    Inlines = function(inlines)
      return with_runs_set(inlines, kind, set), false
    end,
  }
end

--- A filter that replaces each run of words with `set(run)`. Code, math, raw
--- markup, notes, images, bare addresses and a task's box are left as they are.
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return kast.Filter
function M.setting_text(set)
  return setting(TEXT, set)
end

--- A filter that replaces each run of what a line prints with `set(run)`: words,
--- code, inline math, emphasis, quotes and bare addresses. Raw markup, notes,
--- images, display math and a task's box are left as they are. A link or a span
--- stays outside, and the text inside it is a run of its own.
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return kast.Filter
function M.setting_line(set)
  return setting(LINE, set)
end

--- A filter that replaces each run around the inlines `leaves_out` is true of with
--- `set(run)`. What holds one stays outside, and the rest of its content is runs of
--- its own.
---@param leaves_out fun(el: kast.Inline): boolean
---@param set fun(run: kast.Inline[]): kast.Inline[]
---@return kast.Filter
function M.setting_around(leaves_out, set)
  ---@type RunKind
  local kind = {
    holds = function(el)
      return not inspect.holds(el, leaves_out)
    end,
    enters = function()
      return true
    end,
  }
  return setting(kind, set)
end

return M
