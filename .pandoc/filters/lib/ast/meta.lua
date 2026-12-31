-- ast/meta.lua — Pandoc Meta inspection, conversion, validation and mutation.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- Pandoc surfaces bare YAML keys (e.g. `subject:` with no value) as non-nil
-- MetaValues that stringify to an empty string. Plain Lua truthiness reads
-- those as set, which silently breaks fills and defaults. The inspection
-- helpers centralize the "is this really set?" check so every filter agrees
-- on the semantics, as a reader sees it (`is_blank`) or Pandoc's template
-- (`is_empty`). The mutators own the `or MetaList{}` first-use guard so it is
-- spelled exactly once.

local collections = ks_require("collections")
local text = ks_require("text")
local errors = ks_require("errors")
local construct = ks_require("ast.construct")
local inspect = ks_require("ast.inspect")
local lines = ks_require("ast.line")

local M = {}

--- True when a metadata value is a YAML list rather than a single value. Both
--- arrive as tables, so only Pandoc's own type separates them.
---@param value kast.MetaValue|nil
---@return boolean
local function is_list(value)
  return pandoc.utils.type(value) == "List"
end

--- True when a metadata value is a YAML map, which Pandoc types as a plain
--- table.
---@param value kast.MetaValue|nil
---@return boolean
local function is_map(value)
  return pandoc.utils.type(value) == "table"
end

--- Stringify a metadata value and trim leading/trailing whitespace.
---
--- Wraps `pandoc.utils.stringify` (which does not trim) and adds the
--- whitespace strip so callers can compare the result directly to "auto",
--- "disabled", etc. without re-implementing the trim. Returns "" for nil
--- and for bare YAML keys (e.g. `subject:` with no value), tilde-null
--- (`subject: ~`), and whitespace-only strings (`subject: "  "`) — all of
--- which Pandoc surfaces as non-nil but content-free Meta values.
---
---@param value kast.MetaValue|nil
---@return string    Trimmed string ("" if blank or nil)
function M.stringify(value)
  if value == nil then
    return ""
  end
  return text.trim(pandoc.utils.stringify(value))
end

--- True if a metadata value is absent or carries no usable content.
---
--- Convenience predicate over `stringify` — true when the trimmed string
--- is empty.
---
---@param value kast.MetaValue|nil
---@return boolean
function M.is_blank(value)
  return M.stringify(value) == ""
end

--- True if a metadata value holds nothing: absent, false, an empty string, or
--- a list of nothing else. Pandoc's template reads these as unset whatever the
--- format, and prints an empty map. Narrower than `is_blank`, which also counts
--- a value with no text, an image alone or raw markup, as blank.
---@param value kast.MetaValue|nil
---@return boolean
function M.is_empty(value)
  if value == nil or value == false or value == "" then
    return true
  end
  if is_list(value) then
    ---@cast value any[]
    for _, item in ipairs(value) do
      if not M.is_empty(item) then
        return false
      end
    end
    return true
  end
  return type(value) == "table" and next(value) == nil and not is_map(value)
end

--- Whether a metadata value is a YAML list.
---@param value kast.MetaValue|nil
---@return boolean
function M.is_list(value)
  return is_list(value)
end

--- Whether a metadata value is a YAML map.
---@param value kast.MetaValue|nil
---@return boolean
function M.is_map(value)
  return is_map(value)
end

--- Whether a metadata value is text, on one line or several: not a list, a map or a
--- boolean.
---@param value kast.MetaValue|nil
---@return boolean
function M.is_text(value)
  return value ~= nil and type(value) ~= "boolean" and not is_list(value) and not is_map(value)
end

--- A YAML map's fields as a message names them: `term: 'FIC022000', text: ''`.
---@param map table
---@return string
function M.fields(map)
  local out = {}
  for key, value in collections.sorted_pairs(map) do
    out[#out + 1] = key .. ": " .. M.shown(value)
  end
  return table.concat(out, ", ")
end

--- A metadata value as a message shows it, in YAML's shapes: `['a', 'b']`. Text is
--- quoted, so a blank one shows.
---@param value kast.MetaValue
---@return string
function M.shown(value)
  if type(value) == "boolean" then
    return tostring(value)
  end
  if is_map(value) then
    ---@cast value table
    return "{" .. M.fields(value) .. "}"
  end
  if is_list(value) then
    ---@cast value any[]
    local out = {}
    for i, item in ipairs(value) do
      out[i] = M.shown(item)
    end
    return "[" .. table.concat(out, ", ") .. "]"
  end
  return "'" .. M.stringify(value) .. "'"
end

--- A metadata value as a YAML list: a list as it is, a single value as a list
--- of one, nothing as an empty list. A map is a single value.
---@param value kast.MetaValue|nil
---@return kast.List<any>
function M.as_list(value)
  if is_list(value) then
    ---@cast value kast.List<any>
    return value
  end
  return pandoc.MetaList(value == nil and {} or { value })
end

--- A YAML list's items or a map's fields, each through `fn`, into a new list or
--- map of the same shape, leaving the caller's value as it was.
---@param value table  a list or a map
---@param fn fun(part: any): any
---@return table
local function each_part(value, fn)
  local out = is_list(value) and pandoc.MetaList({}) or setmetatable({}, getmetatable(value))
  for key, part in pairs(value) do
    out[key] = fn(part)
  end
  return out
end

--- A YAML map of `map`'s fields named in `keys` alone, a new map, leaving the
--- caller's as it was.
---@param map table
---@param keys string[]
---@return table
function M.pick(map, keys)
  local out = setmetatable({}, getmetatable(map))
  for _, key in ipairs(keys) do
    out[key] = map[key]
  end
  return out
end

--- A metadata value with each part read as blocks made one run of inline
--- content, for a field read as a line: top-level blocks, paragraphs say,
--- joined by a space. A YAML list's items and a map's fields are joined too
--- (`each_part`). Inline content keeps what plain text would lose, a citation
--- among it.
---@param value kast.MetaValue|nil
---@return kast.MetaValue|nil
function M.inline(value)
  if pandoc.utils.type(value) == "Blocks" then
    ---@cast value kast.Blocks
    return pandoc.MetaInlines(inspect.blocks_to_inlines(value, { pandoc.Space() }))
  end
  if is_list(value) or is_map(value) then
    ---@cast value table
    return each_part(value, M.inline)
  end
  return value
end

--- A metadata value as blocks: its paragraphs, or one run of inline content in
--- a block of its own. Nil for a value that is neither, a YAML list say.
---@param value kast.MetaValue|nil
---@return kast.Blocks|nil
function M.blocks(value)
  local kind = pandoc.utils.type(value)
  if kind == "Blocks" then
    ---@cast value kast.Blocks
    return value
  end
  if kind == "Inlines" then
    ---@cast value kast.Inlines
    return pandoc.Blocks({ pandoc.Plain(value) })
  end
  return nil
end

--- A metadata value read as one line (`line.read`): a YAML list's items
--- joined as names are, by a comma, one showing nothing left out. Nil when no
--- line is left. A map or a boolean is no line, and is named as left out.
---@param value kast.MetaValue|nil
---@param opts {images: boolean?}|nil  as `line.read` takes them
---@return kast.Inlines|nil line
---@return string[] left  what was left out, each kind once, in order
function M.line(value, opts)
  if value == nil then
    return nil, {}
  end
  if type(value) == "boolean" then
    return nil, { "a true/false value" }
  end
  if type(value) == "string" then
    return value ~= "" and pandoc.Inlines({ pandoc.Str(value) }) or nil, {}
  end
  if is_map(value) then
    return nil, { "a map" }
  end
  if not is_list(value) then
    ---@cast value kast.Inlines|kast.Blocks
    local line, left = lines.read(value, opts)
    return not M.shows_nothing(line) and line or nil, left
  end
  ---@cast value any[]
  local shown = {}
  local left, leave = lines.left_out()
  for _, item in ipairs(value) do
    local line, dropped = M.line(item, opts)
    for _, kind in ipairs(dropped) do
      leave(kind)
    end
    shown[#shown + 1] = line
  end
  return #shown > 0 and construct.join(shown, { pandoc.Str(","), pandoc.Space() }) or nil, left
end

--- A metadata value with each part read as blocks made lines (`line.lines`),
--- for a field a page sets as lines: a YAML list's items and a map's fields each
--- their own.
---@param value kast.MetaValue|nil
---@return kast.MetaValue|nil
---@return string[] left  what was left out, each kind once, in order
function M.lines(value)
  local left, leave = lines.left_out()
  --- A value's blocks as lines, those of each item it holds too.
  ---@param part any  a metadata value
  ---@return any
  local function read(part)
    if pandoc.utils.type(part) == "Blocks" then
      ---@cast part kast.Blocks
      local inlines, dropped = lines.lines(part)
      for _, kind in ipairs(dropped) do
        leave(kind)
      end
      return inlines
    end
    if is_list(part) or is_map(part) then
      ---@cast part table
      return each_part(part, read)
    end
    return part
  end
  return read(value), left
end

--- A YAML list as one value, each item on a line; any other value as it was. An
--- item is inline content, as `lines` leaves it.
---@param value kast.MetaValue|nil
---@return kast.MetaValue|nil
function M.stack(value)
  if not is_list(value) then
    return value
  end
  ---@cast value any[]
  return construct.join(value, { pandoc.LineBreak() })
end

--- `value` walked with `filter`, whatever shape it arrived in: inline or block
--- content as Pandoc walks it, a YAML list's items and a map's fields each in
--- turn (`each_part`), and a string or a boolean, which holds no element, as it
--- was.
---@param value kast.MetaValue|nil
---@param filter kast.Filter
---@return kast.MetaValue|nil
function M.walk(value, filter)
  local walked = inspect.walk_content(value, filter)
  if walked ~= nil then
    return walked
  end
  if is_list(value) or is_map(value) then
    ---@cast value table
    return each_part(value, function(part)
      return M.walk(part, filter)
    end)
  end
  return value
end

--- The keys a metadata value cites, a note's included, each once, in order.
---@param value any
---@return string[]
function M.cited_keys(value)
  local keys, seen = {}, {}
  M.walk(value, {
    Cite = function(cite)
      for _, citation in ipairs(cite.citations) do
        if not seen[citation.id] then
          seen[citation.id] = true
          keys[#keys + 1] = citation.id
        end
      end
    end,
  })
  return keys
end

--- Whether a metadata value holds a citation, a note's included.
---@param value any
---@return boolean
function M.cites(value)
  return #M.cited_keys(value) > 0
end

--- Whether a metadata value shows nothing: no text, and no image or raw
--- markup, which print though they read as no text. A map shows its fields.
---@param value kast.MetaValue|nil
---@return boolean
function M.shows_nothing(value)
  if is_map(value) or not M.is_blank(value) then
    return false
  end
  local shown = false
  --- Note an element that shows.
  local function show()
    shown = true
  end
  M.walk(value, {
    Image = show,
    RawInline = show,
    RawBlock = show,
  })
  return not shown
end

--- `value` without what shows nothing (`shows_nothing`): a YAML list's such
--- items dropped, nil for a list left with none or a value showing nothing,
--- anything else as it was. A writer prints an empty list item as an empty
--- field between commas, and Pandoc joins paragraphs left empty with a space.
---@param value kast.MetaValue|nil
---@return kast.MetaValue|nil
function M.compact(value)
  if is_list(value) then
    ---@cast value table
    local kept = pandoc.MetaList({})
    for _, item in ipairs(value) do
      if not M.is_empty(item) and not M.shows_nothing(item) then
        kept[#kept + 1] = item
      end
    end
    return #kept > 0 and kept or nil
  end
  if M.is_empty(value) or M.shows_nothing(value) then
    return nil
  end
  return value
end

--- Inline content as a YAML list, split at each `separator` in its text but not at
--- one inside markup; any other value, or one without the separator, as it was.
---@param value kast.MetaValue|nil
---@param separator string  plain text
---@return kast.MetaValue|nil
function M.split(value, separator)
  if pandoc.utils.type(value) ~= "Inlines" then
    return value
  end
  ---@cast value kast.Inlines
  local parts = pandoc.MetaList({ pandoc.Inlines({}) })

  -- The space around a separator goes with it.
  ---@param el kast.Inline
  local function add(el)
    local part = parts[#parts]
    if #part > 0 or not inspect.is_gap(el) then
      part:insert(el)
    end
  end
  --- End a part, without the space before its separator.
  local function close()
    local part = parts[#parts]
    if inspect.is_gap(part[#part]) then
      table.remove(part)
    end
    parts[#parts + 1] = pandoc.Inlines({})
  end

  for _, el in ipairs(value) do
    local pieces = {}
    if el.t == "Str" then
      ---@cast el kast.Str
      pieces = text.split(el.text, separator)
    end
    if #pieces > 1 then
      for i, piece in ipairs(pieces) do
        if i > 1 then
          close()
        end
        if piece ~= "" then
          add(pandoc.Str(piece))
        end
      end
    else
      add(el)
    end
  end
  return #parts > 1 and parts or value
end

--- `written` as the date Pandoc reads in it, `2025-03-30`: nil where it reads none,
--- as it does of a month alone or of a language other than English.
---@param written string
---@return string|nil
function M.normal_date(written)
  return pandoc.utils.normalize_date(written)
end

--- Split a metadata value into the words it names, whatever shape it arrived in.
---
--- A YAML list and a lone scalar are indistinguishable by plain Lua type here:
--- both reach a filter as a table, the list holding one entry per item and the
--- scalar holding the inline run of its single value. Nor does one call to
--- `pandoc.utils.stringify` help: it concatenates a list's items with nothing
--- between them, fusing `[a, b]` into `ab`. So each entry goes through
--- stringify on its own and the results are split again, which lands on the
--- same words for either shape — no need to tell the two apart, which is why
--- this reaches for no type check where `items` must.
---
--- Commas separate as well as whitespace, since the list notations authors
--- write in metadata (class options, keywords) accept both.
---
---@param value kast.MetaValue|nil
---@return table     Array of words; empty when the value is absent or blank
function M.words(value)
  local words = {}
  if value == nil then
    return words
  end

  local entries = type(value) == "table" and value or { value }
  for _, entry in ipairs(entries) do
    for word in M.stringify(entry):gmatch("[^%s,]+") do
      table.insert(words, word)
    end
  end
  return words
end

--- Validate that a stringified metadata value is a plain positive decimal,
--- returning it as a number. Hard-fails via errors.fatal otherwise.
---
--- Why not a bare `tonumber`: these values pass straight into TeX (e.g.
--- `\setstretch`, draftwatermark's scale), whose number scanner takes only a
--- plain decimal. `tonumber` is looser: it reads hex (`0x2`) and scientific
--- notation (`1e3`) — rejected here by the pattern — and it overflows a huge
--- input to `inf` — rejected by the finiteness check. Either would otherwise
--- abort xelatex cryptically or leak `inf` into the preamble.
---
--- The caller owns the unset case: decide default-vs-required on a blank value
--- (via `is_blank`) before calling, since this fatals on one.
---
---@param str string   a stringified metadata value (see `stringify`)
---@param field string metadata key name, for the diagnostic
---@return number      the parsed value (finite and > 0)
function M.require_positive_number(str, field)
  local n = str:match("^%d*%.?%d+$") and tonumber(str)
  if not n or n <= 0 or n == math.huge then
    errors.fatal({
      problem = string.format("%s must be a positive number, got: '%s'", field, str),
      code = "KC019",
    })
    error("unreachable")
  end
  return n
end

--- Validate that a stringified metadata value names one of `allowed`,
--- returning it. Hard-fails via errors.fatal otherwise.
---
--- The diagnostic enumerates what was allowed, because a rejected value is
--- almost always a near miss and the author needs the vocabulary rather than
--- the verdict. Order comes from `allowed`, so a caller can lead with the
--- default rather than sorting alphabetically.
---
--- The caller owns the unset case: decide default-vs-required on a blank value
--- (via `is_blank`) before calling, since this fatals on one.
---
---@param str string     a stringified metadata value (see `stringify`)
---@param field string   metadata key name, for the diagnostic
---@param allowed table  list of accepted values
---@param code string|nil the rule a bad value breaks; KC019, the author's, by default
---@return string        `str`, unchanged
function M.require_one_of(str, field, allowed, code)
  for _, candidate in ipairs(allowed) do
    if str == candidate then
      return str
    end
  end
  errors.fatal({
    problem = string.format("%s does not take '%s'", field, str),
    choices = allowed,
    code = code or "KC019",
  })
  error("unreachable")
end

--- `meta[key]`, a list to append to, created when absent. Only for a key no
--- author can set — `header-includes` and `css` are reserved to the targets,
--- which write a list — so a value already there is one.
---@param meta kast.Meta
---@param key string
---@return any[]
local function list_at(meta, key)
  local list = meta[key] or pandoc.MetaList({})
  meta[key] = list
  ---@cast list any[]
  return list
end

--- Append a LaTeX RawBlock to `header-includes`, creating the MetaList on
--- first use. `header-includes` is the metadata list Pandoc injects into the
--- preamble; it must be a MetaList, so the first append seeds one. Centralizes
--- the `meta[k] = meta[k] or MetaList{}; insert` idiom.
---@param meta kast.Meta
---@param latex string raw LaTeX for the preamble
function M.add_header_include(meta, latex)
  table.insert(list_at(meta, "header-includes"), pandoc.RawBlock("latex", latex))
end

--- Append blocks to `header-includes`, for LaTeX whose arguments hold content.
---@param meta kast.Meta
---@param blocks kast.Blocks
function M.add_header_blocks(meta, blocks)
  table.insert(list_at(meta, "header-includes"), blocks)
end

--- Split a metadata value into comma-separated items, whatever shape it
--- arrived in. Surrounding whitespace is trimmed and empty items dropped, so a
--- trailing comma is harmless.
---
--- The comma-only sibling of `words`. Use this where an item may contain
--- spaces: a TeX dimension may, and `paperwidth=5 in` is a legal five-inch page
--- that splitting on whitespace would read as a five-point one. Use `words`
--- where items are single tokens (class options, keywords) and an author may
--- separate them either way.
---
--- A comma inside braces belongs to the item, not between two: geometry writes
--- a dimension pair as `papersize={5in,5in}`. Splitting it would still rejoin
--- correctly on the way out, since the separator is the same character — but an
--- item is also what a diagnostic quotes back, and half of one is no use to the
--- author reading it.
---
--- Braces are the whole of it. They are the only grouping LaTeX keyval accepts:
--- `papersize=(5in,7in)` and `papersize=[5in,7in]` are errors, not alternative
--- spellings, so there is no second delimiter to track.
---
--- A YAML list is read entry by entry rather than through one `stringify` of
--- the whole value, which would fuse the entries with nothing between them —
--- the same hazard `words` documents.
---
---@param value kast.MetaValue|nil
---@return table     Array of items; empty when the value is absent or blank
function M.items(value)
  local items = {}
  if value == nil then
    return items
  end

  --- Add a piece of text, trimmed, unless it's blank.
  ---@param piece string
  local function add(piece)
    local trimmed = text.trim(piece)
    if trimmed ~= "" then
      items[#items + 1] = trimmed
    end
  end

  local entries = { value }
  if is_list(value) then
    ---@cast value any[]
    entries = value
  end
  for _, entry in ipairs(entries) do
    local raw = M.stringify(entry)
    local depth, start = 0, 1
    for i = 1, #raw do
      local char = raw:sub(i, i)
      if char == "{" then
        depth = depth + 1
      elseif char == "}" then
        -- Clamp, so a stray closing brace cannot drive the depth negative and
        -- swallow every separator after it.
        depth = math.max(0, depth - 1)
      elseif char == "," and depth == 0 then
        add(raw:sub(start, i - 1))
        start = i + 1
      end
    end
    add(raw:sub(start))
  end
  return items
end

--- Append a stylesheet path to `meta.css`, creating the MetaList on first use.
--- `css` is the metadata list of stylesheet paths Pandoc links into CSS-based
--- outputs (EPUB/HTML). Centralizes the same first-use guard as
--- add_header_include.
---@param meta kast.Meta
---@param path string stylesheet path
function M.add_css(meta, path)
  table.insert(list_at(meta, "css"), pandoc.MetaString(path))
end

return M
