-- errors.lua — The single path for author- and config-facing diagnostics
--
-- Every filter and handler reports through here instead of hand-rolling
-- io.stderr:write / error(), so severity policy, message presentation, the
-- element a message cites, and process exit each have one owner.
--
-- A CALLOUT TABLE names the pieces of a diagnostic; this lib assembles them.
-- Callers never write a label, a gutter, a connector, or a line break:
--
--   errors.fatal {
--     problem = "papersize '" .. size .. "' is not a page size Keystone names",
--     choices = pagesizes.names(),
--     remedy  = "For any other trim, give the dimensions to geometry instead,"
--            .. " e.g. geometry: paperwidth=5in,paperheight=5in",
--     code    = "KC025",
--   }
--
-- The pieces, and what each holds, are the Callout class below.
--
-- No callout can break the frame, whichever one carries the text — see
-- printable() below.
--
-- The casing each takes, and the rule that settles which of `because` and
-- `effect` a sentence belongs to, are the manual's:
-- https://keystone.knight-owl.dev/engine/diagnostics/
--
-- Every prose callout also takes a list, joined with spaces before wrapping —
-- a caller splits a long string across `..` purely for source readability and
-- the break carries no meaning. Deliberate line control belongs to `offenders`
-- and `verbatim`, which print their lines as given.
--
-- The STRING FORM — fatal("…") — is the forker-facing API: a handler receives a
-- report handle and the manual shows it called with a string. It is read as
-- `{ problem = <string> }`. That is the correct split rather than a shim to
-- retire: a callout table is first-party, where Keystone owns the prose and its
-- rules; a bare string carries prose Keystone neither owns nor polices.
--
-- `describe` is an OPTIONAL thunk that cites the element (lib/citation/). It
-- returns the lines to quote, printed as verbatim text, and the element's
-- position, used when the caller gives no `at`. It is a thunk, not a value, so
-- the element is read only when a diagnostic fires. Top-level filters with no
-- single owning element omit it.
--
-- Vocabulary, for every author-facing string — the diagnostics here and the
-- manual alike: what an empty or unrecognized value resolves to is a FALLBACK,
-- never "the default". "Default" names the value the shipped pandoc.yaml or
-- project.conf carries, and the two legitimately differ, so one word for both
-- leaves the author unable to check either. Internal identifiers keep the
-- engine's own naming (registry.default, fontsize.default); this governs what
-- is printed and published.
--
-- fatal() vs raw error(): route AUTHOR- and CONFIG-facing failures through
-- fatal() — a bad attribute, an undeclared mark, an invalid metadata value —
-- so the author gets a clean message, not a Lua traceback into filter source.
-- Reserve bare error() for INTERNAL-invariant bugs, where a traceback is the
-- right tool and catchability aids tests: a handler that didn't return a table,
-- a loader cycle, a mis-invoked filter (a required env var unset). A callout
-- naming a key this lib does not render, or carrying a value of the wrong
-- shape, is such a bug and raises: the piece would otherwise vanish from the
-- author's message with nothing to show for it. A callout that crossed into the
-- engine from outside is not such a bug — check() answers for one without
-- raising, so whoever sent it can be told instead. Handlers report() what the
-- author wrote, never through error()/io.stderr directly; a value outside a
-- handler's domain is an engine bug, raised through handlers.contracts.
--
-- Code past a fatal(): LuaLS counts only error() and os.exit as exits, so it
-- reads what follows a fatal() as reachable — a declared return goes missing, a
-- nil the branch ruled out stays nil. End such a branch in error("unreachable"),
-- never a placeholder return or a ---@diagnostic suppression. It is the one
-- error() a handler may write, and it raises should a fatal ever return.
--
-- Clean fatal: error() cannot suppress Pandoc's "Error running filter …
-- stack traceback" — Pandoc's own message handler appends it regardless of
-- error()'s level. os.exit() terminates before Pandoc's pcall returns, so the
-- author sees only our message. os.exit lives here alone, so it has one
-- testable seam.
--
-- Warnings-as-errors is cross-process: the filters run as separate Lua states,
-- so a warning counter cannot aggregate here. The caller that owns the policy
-- exports KEYSTONE_WARNING_SINK (a file path) — publish.sh in strict mode, the
-- image build's shortcut compile always — and this lib self-wires a sink that
-- appends every warning to it (see the bootstrap at the foot of the file); the
-- caller checks the file afterwards and owns the reaction. This lib owns only
-- the append mechanism.

local codes = ks_require("diagnostics.codes")
local env_io = ks_require("env-io")
local text = ks_require("text")

local M = {}

---@class (exact) Callout  the pieces of one diagnostic, which this lib assembles; only `problem` is required
---@field problem string|string[]         what went wrong — a fragment that reads on from "ERROR: ", so it
---                                       opens lowercase and ends in no terminator
---@field at string|nil                   where in the manuscript it is, as `file:line:column`; describe() fills it
---@field offenders string|string[]|nil   the items that caused it, one per line — the caller's own
---                                       enumeration, so it keeps the gutter every other line has
---@field verbatim string|string[]|nil    text quoted rather than composed — Pandoc's diagnostic, a loader's
---                                       message, the markup a diagnostic cites — printed as given, never
---                                       reflowed or re-cased, behind a quote bar
---@field because string|string[]|nil     the rule the problem breaks — a sentence
---@field effect string|string[]|nil      the consequence the problem had: a fallback applied, an input
---                                       skipped, an artifact not written — a sentence
---@field choices string|string[]|nil     the values that would have been accepted
---@field remedy string|string[]|nil      what to do about it — a sentence
---@field code string|nil                 which of Keystone's rules it breaks (diagnostics/codes.txt), printed with
---                                       the manual page the rule links
---@field see string|nil                  one URL worth following, on a line of its own, for a diagnostic
---                                       without a code: a hook's, or a fork's own
---@field describe (fun(): string[], string?)|nil  the thunk citing the element (see the header); set by bind()

---@class Report  a handle bound to one element: each diagnostic it reports cites that element
---@field warn fun(callout: Callout|string)           report a non-fatal problem, as errors.warn
---@field fatal fun(callout: Callout|string)          report a terminal problem and exit, as errors.fatal
---@field fatal_each fun(callouts: Callout[])         report several terminal problems, then exit once

---@class CalloutShape  the shape a callout takes, traveling with the test that admits it
---@field wants fun(value: any): boolean
---@field shape string  the shape as the refusal names it

-- Seam for os.exit — tests override it so a fatal raises (and is caught)
-- instead of killing the test runner.
M._exit = os.exit

-- Set by on_warning; nil until a caller opts in (no policy here by default).
local warning_sink = nil

-- Hard-coded rather than read from COLUMNS: rendering has to be a pure function
-- of the callouts, or the shared fixtures cannot assert the text a diagnostic
-- prints. 80 is the width every terminal is at least as wide as.
local WIDTH = 80

-- What marks a line as belonging to the diagnostic above rather than opening a
-- new one. Continuation of a wrapped prose callout sits here too, which is why
-- a callout that carries a label hangs under it instead (below) — otherwise a
-- wrapped value list and the next callout would be indistinguishable.
local GUTTER = "  "

-- Verbatim text carries a quote bar, setting it apart from Keystone's prose.
-- The bar also gives it a left edge of its own, so a caret it carries still
-- lands under the token it marks.
local QUOTE_BAR = "│ "

-- The one word that introduces a set of ACCEPTED values, in every diagnostic
-- Keystone writes. A set the message names for another reason — the attributes
-- it ignored, the fields it wants — is not this, and rides `problem` or
-- `offenders`. It names the set rather than instructing, so it stays honest in a
-- warning that has already applied its fallback and has nothing to tell the
-- author to do.
local CHOICES_LABEL = "Valid: "

--- Whether `v` is a string.
---@param v any
---@return boolean
local function is_text(v)
  return type(v) == "string"
end

--- Whether `v` is a string or a list of strings, and nothing besides.
---@param v any
---@return boolean
local function is_text_or_list(v)
  if is_text(v) then
    return true
  end
  if type(v) ~= "table" then
    return false
  end
  -- Counted, not just walked: a map-shaped table has no array part, so ipairs
  -- would call it a list of nothing and the renderer would drop it in silence.
  local seen = 0
  for _, item in ipairs(v) do
    if not is_text(item) then
      return false
    end
    seen = seen + 1
  end
  for _ in pairs(v) do
    seen = seen - 1
  end
  return seen == 0
end

-- The shape travels with its own test, so neither can be changed alone.
---@type CalloutShape
local TEXT = { wants = is_text, shape = "a string" }
---@type CalloutShape
local TEXTS = { wants = is_text_or_list, shape = "a string or a list of strings" }
--- `wants` admits a function, the shape a `describe` thunk takes.
---@type CalloutShape
local THUNK = {
  wants = function(v)
    return type(v) == "function"
  end,
  shape = "a function",
}

-- The callouts a caller may name, each bound to the shape it takes. One map,
-- not a name list beside a predicate list: three tables keyed alike is exactly
-- the drift this API exists to remove.
--
-- Listed rather than inferred so a typo, or a value of the wrong type, raises
-- here instead of reaching the renderer — where it would fault inside the error
-- path and bury the diagnostic it was meant to carry.
local CALLOUTS = {
  problem = TEXTS,
  at = TEXT,
  offenders = TEXTS,
  verbatim = TEXTS,
  because = TEXTS,
  effect = TEXTS,
  choices = TEXTS,
  remedy = TEXTS,
  code = TEXT,
  see = TEXT,
  describe = THUNK,
}

-- Reading order: what went wrong, which items did it, why that is a refusal,
-- what followed from it, what would have been accepted, what to do, which rule
-- it is, where to read more. `at` and `problem` make up the first line and the
-- citation comes under it, so they aren't listed here.
local ORDER = { "offenders", "verbatim", "because", "effect", "choices", "remedy", "code", "see" }

-- Control characters, shown rather than acted on.
--
-- Everything a diagnostic relays — Pandoc's, a loader's, an operating system's,
-- a hook's — is text someone else wrote, and a control character in it is not
-- text. A carriage return puts what follows at column zero, over the gutter that
-- marks a line as part of this diagnostic; an escape sequence is whatever the
-- terminal makes of it. Either forges a line Keystone never wrote.
--
-- Caret notation rather than deletion: `^M` is what was there, and an author
-- chasing a tool's output needs to see it.
--
-- The frame's own business, so it sits here rather than at any boundary text
-- arrives through: what a callout HOLDS is a question about the bytes, and a
-- carriage return means the same whoever sent it. That covers the manuscript
-- too — a citation is author text, lifted out of the document.
--
-- Tab alone survives: it moves along the line and cannot leave it. A newline
-- here is not the separator — that is added after this runs, and every callout
-- carrying deliberate breaks has already been split on them. One still inside a
-- line is text pretending to be a break.
-- Caret notation offsets the C0 block into printable ASCII (NUL reads "^@",
-- ESC "^["); DEL sits above it and is spelled by convention.
local CARET_OFFSET = 64
local CARET_DEL = "?"

--- `line` with every control character but tab spelled in caret notation.
---@param line string
---@return string
local function printable(line)
  return (
    line:gsub("[\0-\8\10-\31\127]", function(char)
      local byte = char:byte()
      if byte == 127 then
        return "^" .. CARET_DEL
      end
      return "^" .. string.char(byte + CARET_OFFSET)
    end)
  )
end

--- True when a callout carries nothing to print. The shell renderer drops an
--- empty value in its render guards; this is where Lua does the same, so a
--- blank reaching one does not print a bare gutter in the other.
---@param value string|string[]|nil
---@return boolean
local function empty(value)
  if value == nil then
    return true
  end
  if type(value) ~= "table" then
    return value == ""
  end
  for _, item in ipairs(value) do
    if item ~= "" then
      return false
    end
  end
  return true
end

--- The text of a prose callout. A list is the caller having split one sentence
--- across source lines for readability, so it joins with spaces and wraps like
--- any other; the break carried no meaning to preserve.
---@param value string|string[]
---@return string
local function prose(value)
  if type(value) == "table" then
    return table.concat(value, " ")
  end
  return value
end

--- The lines one callout contributes, gutter and wrapping included.
---@param key string                the callout's name; never `at`, `problem` or `describe`, which emit places
---@param value string|string[]
---@return string[]
local function render(key, value)
  if key == "offenders" or key == "verbatim" then
    local items = type(value) == "table" and value or { value }
    local mark = key == "verbatim" and QUOTE_BAR or ""
    local lines = {}
    for _, item in ipairs(items) do
      -- Every line, not every item: relayed text is multi-line by construction,
      -- and a line without the gutter reads as a new diagnostic rather than as
      -- part of this one. A trailing newline is where the string ended, not a
      -- line to print — a tool's captured output nearly always carries one.
      if item ~= "" then
        for _, line in ipairs(text.lines(tostring(item))) do
          lines[#lines + 1] = GUTTER .. mark .. line
        end
      end
    end
    return lines
  end

  if key == "choices" then
    -- An empty among the values would join to a leading or doubled comma.
    local values
    if type(value) == "table" then
      values = table.concat(text.nonempty(value), ", ")
    else
      values = value
    end
    local hang = GUTTER .. string.rep(" ", #CHOICES_LABEL)
    return text.wrap(values, WIDTH, GUTTER .. CHOICES_LABEL, hang)
  end

  if key == "code" then
    ---@cast value string
    return { GUTTER .. "Code: " .. value, GUTTER .. "See " .. codes.page(value) }
  end

  if key == "see" then
    -- A URL is one token and wrapping cannot help it; a reader copies the line.
    return { GUTTER .. "See " .. value }
  end

  return text.wrap(prose(value), WIDTH, GUTTER, GUTTER)
end

--- A validated copy of what the caller passed, with the string form read as a
--- bare problem. Copied rather than used in place so bind() can add its handle
--- without writing into a table the caller may reuse. Raises on anything that
--- is not a callout: a name it does not render, a wrong shape, no problem, a
--- code no rule has.
---@param callout Callout|string  a callout, or a bare problem string
---@return Callout
local function normalize(callout)
  -- The argument itself, before its keys: `report.warn(el.attributes["msg"])`
  -- with the attribute unset hands this a nil, and a traceback here buries the
  -- problem it was called about.
  if type(callout) ~= "string" and type(callout) ~= "table" then
    error("errors: a diagnostic takes a callout table or a string, got " .. type(callout))
  end

  local out = {}
  -- The string form is a shorthand for a problem, not a way past the checks
  -- below: a forker's `report.warn(msg)` gets the same refusal an empty table
  -- would.
  if type(callout) == "string" then
    out.problem = callout
    callout = out
  end
  for key, value in pairs(callout) do
    if not CALLOUTS[key] then
      error("errors: '" .. tostring(key) .. "' is not a callout")
    end
    -- Type as well as name. A wrong-typed value would otherwise reach the
    -- renderer and raise a Lua traceback from inside the error path, burying
    -- the author's actual problem under this lib's.
    if not CALLOUTS[key].wants(value) then
      error("errors: '" .. key .. "' takes " .. CALLOUTS[key].shape)
    end
    out[key] = value
  end
  -- Empty as well as absent: an empty problem renders a bare "ERROR:" with
  -- nothing after it, which tells the author less than no diagnostic at all.
  if out.problem == nil or text.trim(prose(out.problem)) == "" then
    error("errors: a diagnostic needs a problem")
  end
  if out.code ~= nil and out.code ~= "" then
    if not codes.page(out.code) then
      error("errors: '" .. out.code .. "' is not a code in diagnostics/codes.txt")
    end
    if out.see ~= nil then
      error("errors: a code links its own page, so 'see' has no place beside it")
    end
  end
  return out
end

--- Write one diagnostic to stderr: the position, severity and problem on the
--- first line, the element's markup under it, then each callout in reading
--- order. The position comes first, as in a lint finding, so an editor can open
--- it.
---@param severity "WARN"|"ERROR"  the label the first line opens with
---@param callout Callout          as normalize returned it
local function emit(severity, callout)
  local citation, at = {}, callout.at

  -- The error path must never fault: if the describe thunk throws or hands back
  -- a non-table, emit the message without a citation rather than crash and bury
  -- the diagnostic it was meant to carry.
  if callout.describe then
    local ok, cited, position = pcall(callout.describe)
    if ok and type(cited) == "table" then
      citation = cited
      at = empty(at) and position or at
    end
  end

  local label = severity .. ": "
  if not empty(at) then
    label = at .. ": " .. label
  end
  local lines = text.wrap(prose(callout.problem), WIDTH, label, GUTTER)

  -- The citation, right under what went wrong with it.
  if #citation > 0 then
    for _, line in ipairs(render("verbatim", citation)) do
      lines[#lines + 1] = line
    end
  end

  for _, key in ipairs(ORDER) do
    if callout[key] ~= nil and not empty(callout[key]) then
      for _, line in ipairs(render(key, callout[key])) do
        lines[#lines + 1] = line
      end
    end
  end

  -- Every line the lib writes passes here, whatever callout it came from and
  -- whoever wrote the text in it.
  for index, line in ipairs(lines) do
    lines[index] = printable(line)
  end

  io.stderr:write(table.concat(lines, "\n") .. "\n")
end

--- Seam for the rendered write. Tests replace this to capture the callout a
--- caller declared without printing it — below the string form and the key and
--- type checks, so a spec still exercises the path an author's build takes and a
--- misspelled callout raises under test exactly as it would in production.
M._emit = emit

--- Report a non-fatal problem: the build continues with a fallback. The
--- problem also reaches the warnings-as-errors sink, when one is wired.
---@param callout Callout|string  a callout, or a bare problem string
function M.warn(callout)
  local declared = normalize(callout)
  M._emit("WARN", declared)
  -- The sink answers "which warnings tripped", so it takes the problem alone:
  -- publish.sh bullets each line it finds, and the guidance a remedy carries is
  -- already on screen above the recap.
  --
  -- Through printable() for the same reason the rendered lines are, and one
  -- more: publish.sh reads the file back a line at a time, so a newline in a
  -- problem would become a second warning in the recap that nothing reported.
  if warning_sink then
    warning_sink(printable(prose(declared.problem)))
  end
end

--- Report each of `callouts`, in order: what a lib gives a filter to report.
---@param callouts Callout[]
function M.warn_all(callouts)
  for _, callout in ipairs(callouts) do
    M.warn(callout)
  end
end

--- Report a terminal problem and exit cleanly, without a Lua traceback.
--- Does not return — it exits (or, under test, raises). Callers rely on this:
--- several report the error and then fall through to code that assumes the
--- rejected value was valid.
---@param callout Callout|string  a callout, or a bare problem string
function M.fatal(callout)
  M._emit("ERROR", normalize(callout))
  M.exit(1)
end

--- Report several terminal problems, then exit once.
---
--- A process exits once, so an aggregate refusal cannot be a run of fatal()
--- calls — and reporting only the first would fix a misconfigured project one
--- build at a time. Each callout renders as its own block, since one cannot be
--- folded into another.
---
--- Does not return — it exits (or, under test, raises).
---@param callouts Callout[]  at least one
function M.fatal_each(callouts)
  -- Exiting with nothing printed is the one outcome worse than any message
  -- here, and an empty list is the caller's bug rather than anything a sender
  -- did.
  if #callouts == 0 then
    error("errors: fatal_each needs at least one callout")
  end
  for _, callout in ipairs(callouts) do
    M._emit("ERROR", normalize(callout))
  end
  M.exit(1)
end

--- Whether a callout renders, answered without emitting it.
---
--- For callouts that crossed into the engine from outside — a hook's, over the
--- wire. normalize() raises on a name or a shape it does not know, which is the
--- right answer for first-party code and the wrong one for foreign input: the
--- caller has to be able to report back rather than die of what it was sent.
---
--- Asking is not reporting and then catching. fatal ends the process on a
--- callout that was fine, and warn prints one the caller may have wanted to hold
--- back — which is the whole of what this is for.
---@param callout any  a would-be callout, or a bare problem string
---@return boolean      whether this lib can render it
function M.check(callout)
  return (pcall(normalize, callout))
end

--- The sole wrapper over os.exit. Everything that must end the process routes
--- through here so the exit has one owner and one test seam.
---@param code integer  process exit code
function M.exit(code)
  M._exit(code)
end

--- Register the warnings-as-errors sink. Called with each warning's problem
--- as it is emitted. Wherever KEYSTONE_WARNING_SINK is exported the sink is
--- wired automatically (see the bootstrap below); otherwise none is set.
---@param fn fun(problem: string)|nil  sink callback, or nil to clear
function M.on_warning(fn)
  warning_sink = fn
end

--- A sink that appends each warning message to a file — the cross-process
--- persistence warnings-as-errors needs. Exposed (underscored) so a spec can
--- exercise the append without reaching into the module's env bootstrap.
---@param path string  file to append warning messages to
---@return fun(problem: string)  sink callback for on_warning
function M._file_sink(path)
  return function(msg)
    -- Best-effort: this is already the error path, so a failed open must not
    -- fault it further — the message printed to stderr regardless.
    local f = io.open(path, "a")
    if f then
      f:write(msg .. "\n")
      f:close()
    end
  end
end

--- Bind a describe thunk to a report handle for a single element, so handlers
--- call report.warn{…} / report.fatal{…} without repeating the context.
---@param describe fun(): string[], string?  thunk → the lines citing the element, and where it is
---@return Report
function M.bind(describe)
  --- `callout` validated, citing the bound element unless it names its own.
  ---@param callout Callout|string
  ---@return Callout
  local function bound(callout)
    local declared = normalize(callout)
    -- A caller naming its own describe is overriding the handle deliberately.
    if declared.describe == nil then
      declared.describe = describe
    end
    return declared
  end
  return {
    warn = function(callout)
      M.warn(bound(callout))
    end,
    fatal = function(callout)
      M.fatal(bound(callout))
    end,
    fatal_each = function(callouts)
      local each = {}
      for i, callout in ipairs(callouts) do
        each[i] = bound(callout)
      end
      M.fatal_each(each)
    end,
  }
end

-- Warnings-as-errors bootstrap; the header names who exports
-- KEYSTONE_WARNING_SINK. Every Lua state loads this lib fresh — each filter (the main pass and the
-- EPUB expand pass) plus the standalone `pandoc lua` shortcut compile and
-- font-path invocation — so self-wiring here routes all their warnings into the
-- one file the caller checks.
-- Presence of the path is the whole signal; the lib owns no policy, just this
-- mechanism.
local sink_path = env_io.optional_env("KEYSTONE_WARNING_SINK")
if sink_path and sink_path ~= "" then
  M.on_warning(M._file_sink(sink_path))
end

return M
