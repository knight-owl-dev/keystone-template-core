-- citation/source.lua — The manuscript's own text, found by position
--
-- A position is an element's range in its file, in the form of Pandoc's
-- `sourcepos`. Pandoc counts its columns with each tab expanded to the next tab
-- stop. The lint's messages and editors count a tab as one character, so a
-- column an author reads is converted against the line itself.

local env_io = ks_require("env-io")
local text = ks_require("text")

local M = {}

-- Pandoc's default, which no build changes.
local TAB_STOP = 4

local TAB = utf8.codepoint("\t")
local BYTE_ORDER_MARK = utf8.char(65279)

-- Each file's lines, by path; none for a file that can't be read. Kept because a
-- book can raise thousands of diagnostics, and splitting a long chapter for
-- each would take longer than the rest of the build.
local by_path = {}

--- The lines of the file at `path`, as Pandoc reads them: without a byte order
--- mark or a carriage return.
---@param path string
---@return string[]
local function lines_of(path)
  if not by_path[path] then
    -- An error here would cost the diagnostic its position and its quote, so a
    -- file that won't open has no lines.
    local opened, content = pcall(env_io.read_optional, path)
    local held = opened and content
    by_path[path] = held and text.lines((held:gsub("^" .. BYTE_ORDER_MARK, ""):gsub("\r\n", "\n"))) or {}
  end
  return by_path[path]
end

--- `line` before and from the column Pandoc counts as `column`. A column that
--- falls inside a tab is the one after it.
---@param line string  UTF-8
---@param column integer  tabs expanded
---@return string before
---@return string from
local function split_at(line, column)
  -- The column each character starts at, until one starts at `column` or past it.
  local reached = 1
  for at, code in utf8.codes(line) do
    if reached >= column then
      return line:sub(1, at - 1), line:sub(at)
    end
    local to_stop = TAB_STOP - (reached - 1) % TAB_STOP
    reached = reached + (code == TAB and to_stop or 1)
  end
  return line, ""
end

--- A range of a file, as Pandoc counts it: columns with tabs expanded, and the
--- end just past the last character.
---@class SourceRange
---@field file string
---@field line integer
---@field column integer
---@field last_line integer
---@field last_column integer

--- The ranges a position names, `ch1.md@9:1-12:1`; an element that continues into
--- another file has one for each file, `;` between them.
---@param position string
---@return SourceRange[]  none when it isn't a position
local function ranges_of(position)
  local ranges = {}
  for file, line, column, last_line, last_column in position:gmatch("(.-)@(%d+):(%d+)%-(%d+):(%d+);?") do
    ranges[#ranges + 1] = {
      file = file,
      line = math.tointeger(line),
      column = math.tointeger(column),
      last_line = math.tointeger(last_line),
      last_column = math.tointeger(last_column),
    }
  end
  return ranges
end

--- Where `position` starts, as an editor opens it: `ch1.md:9:1`. The column is
--- Pandoc's own when the line can't be read.
---@param position string
---@return string|nil  nil when it isn't a position
function M.start(position)
  local range = ranges_of(position)[1]
  if not range then
    return nil
  end
  local column, line = range.column, lines_of(range.file)[range.line]
  if line and utf8.len(line) then
    local before = split_at(line, column)
    column = utf8.len(before) + 1
  end
  return table.concat({ range.file, range.line, column }, ":")
end

--- The part of line `number` inside `range`. A later line loses what a list or a
--- block quote puts before the element, unless its own text starts further left.
---@param line string  UTF-8
---@param number integer
---@param range SourceRange
---@return string
local function within(line, number, range)
  if number == range.last_line then
    line = split_at(line, range.last_column)
  end
  local before, from = split_at(line, range.column)
  if number == range.line or before:find("^[%s>]*$") then
    return from
  end
  return line
end

--- The first lines at `position` that aren't blank.
---@param position string
---@param most integer  how many
---@return string[]  none when it isn't a position, or its text can't be read
local function lines_at(position, most)
  local out = {}
  for _, range in ipairs(ranges_of(position)) do
    local lines = lines_of(range.file)
    if not lines[range.line] then
      return {}
    end
    -- A block at the end of its file ends on the line after the last.
    for number = range.line, math.min(range.last_line, #lines) do
      local line = lines[number]
      if #out == most then
        return out
      elseif not utf8.len(line) then
        return {}
      end
      local held = within(line, number, range)
      if not text.blank(held) then
        out[#out + 1] = held
      end
    end
  end
  return out
end

--- The text at `position` as a quote: its first lines, each cut on the right,
--- then an ellipsis when more follow. The cut can take the element's attributes
--- with it: the quote is there to recognize the element by, and the file and line
--- printed above it lead to the rest.
---@param position string
---@param most integer   how many lines
---@param width integer  characters to a line
---@return string[]|nil  nil when there is no text to read
function M.quote(position, most, width)
  -- One more than it shows, to tell whether more follow.
  local lines = lines_at(position, most + 1)
  if #lines == 0 then
    return nil
  end
  local out = {}
  for i = 1, math.min(#lines, most) do
    out[i] = text.cut(lines[i], width)
  end
  if #lines > most then
    out[#out + 1] = "…"
  end
  return out
end

return M
