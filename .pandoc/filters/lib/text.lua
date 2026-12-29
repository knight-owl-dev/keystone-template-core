-- text.lua — Small string helpers shared across filters.
--
-- Pure standard Lua (no pandoc, no other libs), so it loads anywhere the loader
-- is installed — including standalone entry points that bootstrap the loader
-- themselves (fonts/paths.lua).

local M = {}

--- Strip leading and trailing whitespace, returning the inner content.
---
--- The lazy capture `(.-)` matches as little as it can, so the trailing `%s*$`
--- consumes all end whitespace and the capture stops just before it; `^%s*`
--- eats the leading run. An all-whitespace (or empty) string trims to "".
---@param s string  the string to trim
---@return string   `s` with both ends stripped
function M.trim(s)
  return s:match("^%s*(.-)%s*$")
end

--- Whether `s` holds nothing but whitespace, the empty string included.
---@param s string
---@return boolean
function M.blank(s)
  return s:match("%S") == nil
end

--- The first UTF-8 character of `s` and the rest of it; nil and `s` when `s` is
--- empty.
---@param s string
---@return string|nil char
---@return string rest
function M.first_char(s)
  if s == "" then
    return nil, s
  end
  local pos = utf8.offset(s, 2)
  if not pos then
    return s, ""
  end
  return s:sub(1, pos - 1), s:sub(pos)
end

--- The strings of `strings` that aren't empty, in order.
---@param strings string[]
---@return string[]
function M.nonempty(strings)
  local kept = {}
  for _, s in ipairs(strings) do
    if s ~= "" then
      kept[#kept + 1] = s
    end
  end
  return kept
end

--- The lines of `s`. A trailing newline ends the last line rather than opening
--- an empty one: text that ends where its last line does.
---@param s string
---@return string[]
function M.lines(s)
  local lines = {}
  for line in s:gsub("\n$", ""):gmatch("[^\n]*") do
    lines[#lines + 1] = line
  end
  return lines
end

--- The `part`s that open `s`, however many, and the rest of it.
---@param s string
---@param part string  plain text, not a pattern
---@return string opening  "" when `s` opens with none
---@return string rest
function M.leading(s, part)
  local from = 1
  while s:sub(from, from + #part - 1) == part do
    from = from + #part
  end
  return s:sub(1, from - 1), s:sub(from)
end

--- The parts of `s` between separators, an empty one included: one more than there
--- are separators, so joining them with `separator` gives `s` back.
---@param s string
---@param separator string  plain text, not a pattern
---@return string[]
function M.split(s, separator)
  local parts, from = {}, 1
  local first, last = s:find(separator, from, true)
  while first do
    parts[#parts + 1] = s:sub(from, first - 1)
    from = last + 1
    first, last = s:find(separator, from, true)
  end
  parts[#parts + 1] = s:sub(from)
  return parts
end

--- One line naming a longer text, for an error that has to say which input it
--- is about.
---
--- Whitespace collapses to single spaces, so a block spanning lines reads as
--- one phrase and a message stays one line however the input was laid out.
--- `limit` counts characters rather than bytes, and the cut lands on a
--- character boundary; text the host cannot measure as UTF-8 is returned whole
--- rather than sliced into something worse than the original.
---@param s string       the text to name
---@param limit integer  characters to keep before the ellipsis
---@return string        one line, at most `limit` characters plus the ellipsis;
---                     text this cannot measure comes back whole
function M.excerpt(s, limit)
  local flat = M.trim((s:gsub("%s+", " ")))

  local length = utf8.len(flat)
  if not length or length <= limit then
    return flat
  end

  return flat:sub(1, utf8.offset(flat, limit + 1) - 1) .. "…"
end

--- Width in columns, for laying text out rather than slicing it.
---
--- Characters, not bytes: an em dash or a check mark is one column and three
--- bytes, so byte counting pads and wraps them wrong.
---
--- Text the host cannot measure as UTF-8 falls back to counting the bytes that
--- are not continuations, which is what the shell renderer counts throughout —
--- so a string neither can read still breaks in the same place in both.
---@param s string   the text to measure
---@return integer   columns it occupies
function M.columns(s)
  local length = utf8.len(s)
  if length then
    return length
  end
  local _, continuations = s:gsub("[\128-\191]", "")
  return #s - continuations
end

--- Wrap text to a column budget, breaking only between words.
---
--- `first` prefixes the opening line and `rest` every continuation, so one call
--- produces a hanging indent (`rest` deeper than `first`) or a flat block (both
--- the same). Both prefixes count against `width`.
---
--- A word wider than the budget takes a line of its own rather than being split
--- — a URL or a path broken mid-token is worse than an overlong line.
---@param s string        the text to wrap; interior whitespace is normalized
---@param width integer   columns a line may occupy, prefix included
---@param first string    prefix for the first line
---@param rest string     prefix for every line after it
---@return string[]       complete lines, each carrying its own prefix
function M.wrap(s, width, first, rest)
  local lines, prefix = {}, first
  local line, filled

  for word in s:gmatch("%S+") do
    if not line then
      line, filled = prefix .. word, M.columns(prefix) + M.columns(word)
    elseif filled + 1 + M.columns(word) <= width then
      line, filled = line .. " " .. word, filled + 1 + M.columns(word)
    else
      lines[#lines + 1], prefix = line, rest
      line, filled = prefix .. word, M.columns(prefix) + M.columns(word)
    end
  end
  if line then
    lines[#lines + 1] = line
  end

  return lines
end

-- Unicode's whitespace beyond ASCII's: its White_Space property.
local UNICODE_SPACES = {
  "\u{85}",
  "\u{A0}",
  "\u{1680}",
  "\u{2000}",
  "\u{2001}",
  "\u{2002}",
  "\u{2003}",
  "\u{2004}",
  "\u{2005}",
  "\u{2006}",
  "\u{2007}",
  "\u{2008}",
  "\u{2009}",
  "\u{200A}",
  "\u{2028}",
  "\u{2029}",
  "\u{202F}",
  "\u{205F}",
  "\u{3000}",
}

--- Whether `s` holds whitespace, Unicode's included; Lua's `%s` misses all but
--- ASCII's.
---@param s string
---@return boolean
function M.has_space(s)
  if s:find("%s") then
    return true
  end
  for _, space in ipairs(UNICODE_SPACES) do
    if s:find(space, 1, true) then
      return true
    end
  end
  return false
end

--- `s` with its case folded, so names that differ only in case compare equal.
--- ASCII alone: Lua's `lower` leaves every other byte as it is.
---@param s string
---@return string
function M.casefold(s)
  return s:lower()
end

-- The folds, by name.
local FOLDS = { casefold = M.casefold }

--- The function folding text under the fold named `name`, so every caller
--- folding by one name compares alike.
---@param name string
---@return fun(s: string): string
function M.fold(name)
  return FOLDS[name] or error("text.fold: no fold '" .. tostring(name) .. "'", 2)
end

--- Levenshtein edit distance (insert / delete / substitute, unit cost), computed
--- with the standard two-row dynamic program. Compares by byte: callers here
--- match short ASCII identifiers (class names), where bytes and characters
--- coincide.
---@param a string  first string
---@param b string  second string
---@return integer  minimum single-character edits to turn `a` into `b`
local function levenshtein(a, b)
  local la, lb = #a, #b
  if la == 0 then
    return lb
  end
  if lb == 0 then
    return la
  end

  local prev = {}
  for j = 0, lb do
    prev[j] = j
  end

  for i = 1, la do
    local curr = { [0] = i }
    local ai = a:byte(i)
    for j = 1, lb do
      local sub = prev[j - 1] + (ai == b:byte(j) and 0 or 1)
      local del = prev[j] + 1
      local ins = curr[j - 1] + 1
      local best = sub
      if del < best then
        best = del
      end
      if ins < best then
        best = ins
      end
      curr[j] = best
    end
    prev = curr
  end

  return prev[lb]
end

-- A suggestion is only useful if it's plausibly the word the author meant; a
-- typo is a slip or two, not a different word. Two edits catches a transposition
-- (spelled as two substitutions) without suggesting unrelated names.
local NEAREST_MAX_DISTANCE = 2

--- The closest candidate to `word` by edit distance, for the closest-match
--- hints. Returns nil when nothing is within NEAREST_MAX_DISTANCE. Ties break
--- lexicographically so the hint is deterministic — callers build the pool from
--- unordered table iteration, so first-scanned would vary run to run.
---@param word string           the unrecognized token
---@param candidates string[]    known names to match against
---@return string|nil            the nearest candidate, or nil if none is close
function M.nearest(word, candidates)
  local best, best_distance = nil, NEAREST_MAX_DISTANCE + 1
  for _, candidate in ipairs(candidates) do
    local d = levenshtein(word, candidate)
    if d < best_distance or (best and d == best_distance and candidate < best) then
      best, best_distance = candidate, d
    end
  end
  return best
end

return M
