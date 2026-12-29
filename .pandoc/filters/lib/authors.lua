-- authors.lua — Who a book is by
--
-- `author` names one author, or several: a YAML list, or one line with semicolons
-- between the names. A comma belongs to a name, as in "Smith, Jones & Co.", and so
-- does a semicolon in a list's item. A map gives an author's `name`, which prints,
-- and `role`, which is only recorded.
--
-- The title page and running heads print `author`. The file's own metadata takes
-- its names from a record in the build's state (build-state/), since title-page.lua
-- sets `author` for print first. The record holds each name's words and quotes, not
-- yet as text: quote-marks.lua has still to set the quotes in the book's marks.

local collections = ks_require("collections")
local kast = ks_require("ast")

local M = {}

--- The build's state key holding the record.
M.KEY = "authors"

--- The roles an author can take. Pandoc needs a code for each, which the
--- pandoc-contract runtime test checks.
M.ROLES = {
  "author",
  "editor",
  "translator",
  "illustrator",
  "photographer",
  "narrator",
  "compiler",
  "contributor",
  "designer",
  "annotator",
}

local SEPARATOR = ";"
local FIELDS = collections.set_of({ "name", "role" })
local IS_ROLE = collections.set_of(M.ROLES)

---@class Author  as a file's metadata records one
---@field name string
---@field role string|nil  one of ROLES

---@class RecordedAuthor  as the state holds one
---@field name kast.Inlines
---@field role string|nil  one of ROLES

---@alias AuthorFault "not_text"|"unnamed"|"unknown_role"|"unused_field"

local SEE = "https://keystone.knight-owl.dev/configuration/metadata/"

--- What each fault warns, in the order they print.
---@type { fault: AuthorFault, callout: Callout }[]
local FAULTS = {
  {
    fault = "not_text",
    callout = {
      problem = "an author isn't text",
      effect = "The author is left out.",
      remedy = "Write each author as a line of text.",
      see = SEE .. "#several-authors",
    },
  },
  {
    fault = "unnamed",
    callout = {
      problem = "an author has no name Keystone can print",
      effect = "The author is left out.",
      remedy = "Write the name as text in the author's name field.",
      see = SEE .. "#author-roles",
    },
  },
  {
    fault = "unknown_role",
    callout = {
      problem = "an author has a role Keystone doesn't know",
      choices = M.ROLES,
      effect = "The name is kept without the role.",
      see = SEE .. "#author-roles",
    },
  },
  {
    fault = "unused_field",
    callout = {
      problem = "an author has a field other than name and role",
      effect = "The field is left out.",
      see = SEE .. "#author-roles",
    },
  },
}

--- A name's words and quotes, from the lines the title page prints. Its notes and
--- citations print there alone.
---@param name kast.MetaValue
---@return kast.Inlines
local function words(name)
  local lines = kast.meta.lines(name)
  if type(lines) == "string" then
    return kast.spaced(lines)
  end
  ---@cast lines kast.Inlines
  return kast.without_styling(kast.copied(lines))
end

--- The name and role in an author's map. A blank name is left out like a list's
--- blank item, since a condition can leave one so.
---@param map table
---@param fault fun(kind: AuthorFault, offender: string)
---@return kast.MetaValue|nil name  nil for a map without one
---@return string|nil role
local function read_map(map, fault)
  local name = map["name"]
  if name == nil or not kast.meta.is_text(name) then
    fault("unnamed", kast.meta.fields(map))
    return nil
  end
  if kast.meta.compact(name) == nil then
    return nil
  end
  local whose = kast.meta.stringify(words(name)) .. ": "
  for _, field in ipairs(collections.sorted_keys(map)) do
    if not FIELDS[field] then
      fault("unused_field", whose .. field)
    end
  end
  if kast.meta.is_empty(map["role"]) then
    return name
  end
  local written = map["role"]
  local role = kast.meta.is_text(written) and kast.meta.stringify(written) or kast.meta.shown(written)
  if not IS_ROLE[role:lower()] then
    fault("unknown_role", whose .. role)
    return name
  end
  return name, role:lower()
end

--- The authors `value` names.
---@param value kast.MetaValue|nil  as the author wrote it
---@return kast.MetaValue|nil printed  for `author`: a list where there are several
---@return RecordedAuthor[] record  for the state, under KEY
---@return Callout[] warnings  one for each fault, naming every author with it
function M.settle(value)
  local offenders = {}
  local function fault(kind, offender)
    table.insert(collections.table_at(offenders, kind), offender)
  end

  local written = kast.meta.compact(kast.meta.split(value, SEPARATOR))
  local names, record = kast.MetaList({}), {}
  for _, author in ipairs(kast.meta.as_list(written)) do
    local name, role = author, nil
    if kast.meta.is_map(author) then
      name, role = read_map(author, fault)
    elseif not kast.meta.is_text(author) then
      fault("not_text", kast.meta.shown(author))
      name = nil
    end
    if name ~= nil then
      names[#names + 1] = name
      record[#record + 1] = { name = words(name), role = role }
    end
  end

  local warnings = {}
  for _, entry in ipairs(FAULTS) do
    if offenders[entry.fault] then
      local callout = { offenders = offenders[entry.fault] }
      for piece, text in pairs(entry.callout) do
        callout[piece] = text
      end
      warnings[#warnings + 1] = callout
    end
  end
  return kast.meta.compact(kast.meta.is_list(written) and names or names[1]), record, warnings
end

--- The authors recorded in the state, each name as text.
---@param state BuildState
---@return Author[]
function M.recorded(state)
  local out = {}
  for _, author in ipairs(state[M.KEY] or {}) do
    local name = kast.meta.stringify(author.name)
    if name ~= "" then
      out[#out + 1] = { name = name, role = author.role }
    end
  end
  return out
end

return M
