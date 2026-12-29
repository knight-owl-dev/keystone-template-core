-- marks/declarations.lua — The running-header marks an author declares.
--
-- resolve-metadata.sh reads `marks:` from pandoc.yaml once and exports the
-- names as the newline-separated KEYSTONE_MARKS. Lua reads that single
-- channel through this module: validation/context.lua the list (names), and
-- the placeholder registry the marks extend (declared).
--
-- Names are single tokens (the placeholder grammar forbids whitespace), so
-- splitting on whitespace recovers the list whatever separator the export
-- used; duplicates collapse — declaring a name twice is one mark class.
--
-- Environment:
--   KEYSTONE_MARKS — the declared marks, newline-separated (resolve-metadata.sh)

local kast = ks_require("ast")
local env_io = ks_require("env-io")
local errors = ks_require("errors")

local lib = {}

-- Mark-name grammar — the SAME explicit ASCII grammar running/substitute.lua
-- tokenizes (`[A-Za-z][A-Za-z0-9_-]*`), deliberately not Lua's locale-dependent
-- %a/%w: a name that validated here but fell outside the tokenizer's ASCII class
-- would be a declared mark that `{name}` can never reference.
local MARK_NAME = "^[A-Za-z][A-Za-z0-9_-]*$"

--- Parse the KEYSTONE_MARKS env string into an ordered list, which
--- validation/context.lua reads for the `mark` source.
---
--- The list preserves declaration order (page-furniture emits \NewMarkClass
--- in it — set iteration order is unspecified and would churn the preamble).
---@param str string|nil  newline/whitespace-separated names (nil/empty → empty)
---@return string[] list  declared names in order, duplicates removed
function lib.parse(str)
  local list, seen = {}, {}
  for name in (str or ""):gmatch("%S+") do
    if not seen[name] then
      seen[name] = true
      list[#list + 1] = name
    end
  end
  return list
end

--- Resolve declared marks into placeholder entries plus their preamble: the
--- fold of the declarations into the placeholder system.
---
--- Each declared name becomes a dynamic placeholder reading its mark through
--- `\keystonereadmark` (includes/running-marks.tex): the first value set on
--- the page, so the page where a poem starts names it, unless a `show` around
--- the placeholder chooses another. It needs no `\keystone*mark` shim: both
--- layout packages read a kernel mark alike, and nothing uppercases one of
--- ours, as the classes do a chapter's.
---
--- Validation lives here, not in resolve-metadata.sh, because both halves are
--- Lua-domain: the token grammar and the built-in placeholder names. The
--- `mark` source owns the complementary check (is a *used* mark declared?).
---@param str string|nil   KEYSTONE_MARKS value
---@param builtins table<string, table>  the closed placeholder registry (collision set + copy base)
---@return table<string, table> registry  copy of builtins plus a dynamic entry per declared mark
---@return string[] classes  { "\NewMarkClass{name}", ... } in declaration order
function lib.resolve(str, builtins)
  local declared = lib.parse(str)

  -- Copy so the declared entries never mutate the shared registry module.
  local registry = {}
  for name, entry in pairs(builtins) do
    registry[name] = entry
  end

  local classes = {}
  for _, name in ipairs(declared) do
    if not name:match(MARK_NAME) then
      errors.fatal({
        problem = string.format("marks: '%s' is not a valid mark name", name),
        because = "A mark name is letters, digits, hyphen and underscore, starting with a letter.",
        see = "https://keystone.knight-owl.dev/errors/missing-metadata/#a-value-it-cant-accept",
      })
    end
    if builtins[name] then
      errors.fatal({
        problem = string.format("marks: '%s' collides with the built-in {%s} placeholder", name, name),
        remedy = "Rename it.",
        see = "https://keystone.knight-owl.dev/errors/missing-metadata/#a-value-it-cant-accept",
      })
    end
    registry[name] = { kind = "dynamic", macro = "keystonereadmark", args = { "first", name } }
    classes[#classes + 1] = kast.latex.command("NewMarkClass", { args = { name } })
  end

  return registry, classes
end

--- The author's declared marks, as KEYSTONE_MARKS carries them.
---@return string
local function channel()
  return env_io.optional_env("KEYSTONE_MARKS") or ""
end

--- The author's declared mark names, in declaration order.
---@return string[]
function lib.names()
  return lib.parse(channel())
end

--- The placeholder registry the author's declared marks extend, and their
--- preamble.
---@param builtins table<string, table>  the closed placeholder registry
---@return table<string, table> registry
---@return string[] classes
function lib.declared(builtins)
  return lib.resolve(channel(), builtins)
end

--- What reads a running head's text ahead of printing it: that registry, and
--- silence, since page-furniture.lua reports an unknown placeholder when it
--- prints the text.
---@param builtins table<string, table>  the closed placeholder registry
---@return table deps  { registry, quiet }
function lib.reading(builtins)
  return { registry = (lib.declared(builtins)), quiet = true }
end

return lib
