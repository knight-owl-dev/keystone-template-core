-- running/citations.lua — Settling citations in text printed apart from the body
--
-- A running head, a mark set for one, a document property: each prints apart
-- from the body, where a book carries no citation. citeproc counts every
-- citation it sees, so one left in such text lists its source and takes its
-- place among the notes or the numbers, and the first citation that does
-- print comes out short or misnumbered. So each is settled before citeproc
-- runs, as books do, under any style: a source is named in words. A narrative
-- citation keeps its authors' names, in full as a notes style the engine ships
-- sets a first mention; any other is removed; none is counted. Text that
-- prints nowhere, and a note, which a running head leaves out, cite nothing.

local collections = ks_require("collections")
local errors = ks_require("errors")
local kast = ks_require("ast")

local M = {}

--- A filter taking every citation out of a note, which a running head leaves
--- out.
local NOTES_CITE_NOTHING = {
  Note = function(note)
    note.content = kast.walk(note.content, kast.dropping_citations())
    return note
  end,
}

--- `content` with its notes citing nothing. collect and settle read content
--- through this alone, so a citation settle meets is one collect counted.
---@param content any  a metadata value, or an element's inline or block content
---@return any
local function outside_notes(content)
  return kast.meta.walk(content, NOTES_CITE_NOTHING)
end

--- How a build treats a piece of text's citations: "apart" where it prints,
--- "omitted" where it prints nowhere.
---@alias RunningHow "apart"|"omitted"

--- How this build treats a `running` element's content: printed apart in a
--- format its trait's `prints` names, where a running head references the
--- placeholder its `read_by` attribute names, when it names one; omitted
--- elsewhere.
---@param settings RunningTrait  the handler's `running` trait
---@param attributes table<string, string>  the element's
---@param format_key string  the build's, as format-registry resolves it
---@param referenced table<string, true>  the placeholders the printed running heads reference
---@return RunningHow
function M.element_how(settings, attributes, format_key, referenced)
  local prints = collections.set_of(settings.prints)[format_key] == true
  local read_by = settings.read_by
  local read = read_by == nil or referenced[attributes[read_by] or ""] == true
  return (prints and read) and "apart" or "omitted"
end

--- A citation as the naming style sets it apart.
---@class RunningSet
---@field text kast.Inlines  what it prints in place, its note left out
---@field missing string[]   the keys it names that the bibliography lacks

--- What makes two citations set alike: their sources and mode. The words
--- around a citation go into its note, which isn't kept.
---@param cite kast.Cite
---@return string
local function identity(cite)
  local parts = {}
  for _, c in ipairs(cite.citations) do
    parts[#parts + 1] = tostring(c.id) .. "\0" .. tostring(c.mode)
  end
  return table.concat(parts, "\1")
end

--- Whether a citation names its sources in the text, as `@smith` does.
---@param cite kast.Cite
---@return boolean
local function narrative(cite)
  for _, c in ipairs(cite.citations) do
    if c.mode ~= "AuthorInText" then
      return false
    end
  end
  return true
end

--- `cites` without repeats, narratives first, and each one's index among them.
--- citeproc sets a source's first citation in full and any after it short, so
--- a narrative, the one whose text stays, names its source as a first mention.
---@param cites kast.Cite[]
---@return kast.Cite[] distinct
---@return table<string, integer> index_of  by identity
local function distinct(cites)
  local out, index_of = {}, {}
  for _, first in ipairs({ true, false }) do
    for _, cite in ipairs(cites) do
      local id = identity(cite)
      if narrative(cite) == first and not index_of[id] then
        out[#out + 1] = cite
        index_of[id] = #out
      end
    end
  end
  return out, index_of
end

--- What a citation the naming style set prints in place: its note left out
--- and the citation unwrapped, so nothing in it is counted again.
---@param made kast.Inlines
---@return kast.Inlines
local function in_place(made)
  local unnoted = kast.without_notes(made)
  return kast.walk_inlines(unnoted, {
    Cite = function(el)
      return el.content
    end,
  })
end

--- The keys of `cite` in `missing`.
---@param cite kast.Cite
---@param missing table<string, true>
---@return string[]
local function missing_of(cite, missing)
  local out = {}
  for _, c in ipairs(cite.citations) do
    if missing[c.id] then
      out[#out + 1] = c.id
    end
  end
  return out
end

--- The warning of a citation in `where` whose key the bibliography lacks.
---@param key string
---@param where string  what held it: an element, or a metadata key
---@return Callout
function M.missing(key, where)
  return {
    problem = "a citation in " .. where .. " names " .. key .. ", which the bibliography lacks",
    remedy = "Correct the key or add the entry, or name the source as text.",
    code = "KM030",
  }
end

--- The warning of a citation in `where` settled apart from the body.
---@param where string  what held it: an element, or a metadata key
---@return Callout
local function outside_body(where)
  return {
    problem = "a citation in " .. where .. " sits outside the body",
    effect = "A narrative citation keeps the names it sets, any other is removed; none takes a note, a number or a bibliography entry.",
    remedy = "Name the source as text, or cite it in the body.",
    code = "KM031",
  }
end

--- Settles the citations of text printed apart from the body, against one
--- document: collect every piece first, then settle each, so citeproc sets
--- them in one run.
---@class RunningSettler
---@field meta kast.Meta        the document's metadata
---@field names_csl string      the naming style's path
---@field cites kast.Cite[]
---@field settling boolean      collection is over
---@field set_apart (fun(cite: kast.Cite): RunningSet|nil)|nil
local Settler = {}
Settler.__index = Settler

--- A settler for the document whose metadata is `meta`, naming a source
--- through `names_csl`, a notes style's path: under it a narrative citation
--- sets the author's name in place, and any other only a note.
---@param meta kast.Meta
---@param names_csl string
---@return RunningSettler
function M.settler(meta, names_csl)
  local settler = {
    meta = meta,
    names_csl = names_csl,
    cites = {},
    settling = false,
  }
  return setmetatable(settler, Settler)
end

--- Note the citations `content` prints, for the one citeproc run.
---@param content any  a metadata value, or an element's inline or block content
---@param how RunningHow
function Settler:collect(content, how)
  if self.settling then
    error("running.citations: a citation collected after settling began would miss its citeproc run", 2)
  end
  if how == "omitted" then
    return
  end
  kast.meta.walk(outside_notes(content), {
    Cite = function(el)
      self.cites[#self.cites + 1] = el
    end,
  })
end

--- The collected citations as the naming style sets them, in one run apart
--- from the document, given as a lookup by citation, since a walk hands its
--- filters copies. A run that fails stops the build, quoting citeproc: the
--- citations would reach the book's run instead.
---@return fun(cite: kast.Cite): RunningSet|nil
function Settler:set()
  if self.set_apart ~= nil then
    return self.set_apart
  end
  local unique, index_of = distinct(self.cites)
  local made, missing = kast.cite.apart(unique, self.meta, self.names_csl)
  if not made then
    errors.fatal({
      problem = "citeproc stopped",
      verbatim = missing,
      code = "KP001",
    })
  end
  ---@cast made kast.Inlines[]
  ---@cast missing table<string, true>
  local sets = {}
  for i, cite in ipairs(unique) do
    sets[i] = {
      text = in_place(made[i]),
      missing = missing_of(cite, missing),
    }
  end
  --- A citation as set apart from the body; nil for one never collected.
  ---@param cite kast.Cite
  ---@return RunningSet|nil
  self.set_apart = function(cite)
    local i = index_of[identity(cite)]
    return i and sets[i] or nil
  end
  return self.set_apart
end

--- `content` with its citations settled as `how` says.
---@param content any  a metadata value, or an element's inline or block content
---@param how RunningHow
---@param where string  what holds it: an element, or a metadata key
---@return any content
---@return Callout[] warnings  that a citation was settled, then each key the bibliography lacks
function Settler:settle(content, how, where)
  self.settling = true
  local warnings, warned = {}, {}
  --- A citation as the running text prints it.
  ---@param cite kast.Cite
  ---@return kast.Inline[]
  local function settle_one(cite)
    if how == "omitted" then
      return {}
    end
    local set = self:set()(cite)
    if not set then
      -- Left in, it would reach the book's citeproc run and be counted.
      error("running.citations: settling met a citation collecting never counted", 0)
    end
    if #warnings == 0 then
      warnings[1] = outside_body(where)
    end
    for _, key in ipairs(set.missing) do
      if not warned[key] then
        warned[key] = true
        warnings[#warnings + 1] = M.missing(key, where)
      end
    end
    return set.text
  end
  local settle_cites = kast.replacing_inlines(function(el)
    return el.t == "Cite" and settle_one(el --[[@as kast.Cite]]) or nil
  end)
  return kast.meta.walk(outside_notes(content), settle_cites), warnings
end

--- One metadata key read apart from the body: how this build treats it, what
--- it takes where it prints and settling empties it, nil dropping it, and what
--- says it holds anything, its structure unless given.
---@class RunningKey
---@field key string
---@field how RunningHow
---@field emptied string|nil
---@field holds (fun(value: any): boolean)|nil

--- Whether `value` holds anything, as `entry` judges it.
---@param entry RunningKey
---@param value any
---@return boolean
local function holds(entry, value)
  if entry.holds ~= nil then
    return entry.holds(value)
  end
  return kast.meta.compact(value) ~= nil
end

--- What `entry`'s key takes once settling made `value` of it: the value
--- without its empty list items, or, where nothing is left, what a printed
--- key takes emptied; a key that prints nowhere goes.
---@param entry RunningKey
---@param value any
---@return any
function M.settled_value(entry, value)
  local compact = kast.meta.compact(value)
  if compact ~= nil and holds(entry, compact) then
    return compact
  end
  return entry.how == "apart" and entry.emptied or nil
end

return M
