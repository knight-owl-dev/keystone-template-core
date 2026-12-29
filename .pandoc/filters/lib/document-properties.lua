-- document-properties.lua — The document's properties as each writer reads them
--
-- A writer carries these in fields of its own, each read as a line. A subject's
-- categories (BISAC and the like) are keywords wherever the subject field
-- holds no list of them: XMP keeps keywords in dc:subject, and Word's and ODF's
-- Subject is one line of text. A PDF's /Subject is its description (XMP
-- dc:description), so a PDF's subject joins its keywords once a description
-- takes the field. EPUB lists each category in dc:subject, a map's refined by
-- its authority and term. What each writer's subject field holds is
-- format-registry.lua's.
--
-- A category map's text is the heading a reader sees; its authority and term
-- are a pair, a scheme and the code it gives the heading, and only EPUB writes
-- them. A map without text or with half the pair can't be written as it stands:
-- EPUB's package refuses one without text or an authority without its term,
-- and Pandoc drops a lone term. Every format warns alike, and the map is left
-- out or keeps its text alone.
--
-- An EPUB's file carries a publication date, which its writer reads from `date`
-- and, unable to, takes the build's time for. So `date` keeps one it reads, the
-- author's `date-meta` first, and document-properties.lua moves what the title
-- page prints to a slot of its own.
--
-- An EPUB lists each author with a role, which its writer reads from `creator`. The
-- writer adds `author` to that list, which would name each twice. So
-- document-properties.lua moves `author` to a slot for the title page, which prints
-- both keys, and `creator` to another.
--
-- A PDF names its authors on one line. Pandoc's own records several as one in the
-- XMP metadata (jgm/pandoc#12307), so the line is composed here, with the commands
-- of includes/authors.tex.
--
-- Composed after citeproc, from values whose citations are settled: a citation
-- warns under the key the author wrote it in, and settling one can empty a
-- map's text or half its pair, which only a check after it sees.
--
-- Each function returns its result and any warnings. The filter sets the metadata
-- and reports.
--
-- cspell:ignore keystoneauthorseparator xmpcomma

local collections = ks_require("collections")
local kast = ks_require("ast")
local settings = ks_require("settings")
local text = ks_require("text")

local M = {}

---@alias CategoryFault "untitled"|"unpaired"

--- What each fault warns, beside the map it names.
---@type table<CategoryFault, { problem: string, effect: string, remedy: string }>
local FAULTS = {
  untitled = {
    problem = "a subject category has no text",
    effect = "It is left out.",
    remedy = "Set its text: the heading a reader sees.",
  },
  unpaired = {
    problem = "a subject category sets an authority or a term without the other",
    effect = "It keeps its text alone.",
    remedy = "Set both authority and term, or neither.",
  },
}

local SEE = "https://keystone.knight-owl.dev/configuration/metadata/#subject-categories"

--- Whether every field of `map` is blank, as a bare value is.
---@param map table
---@return boolean
local function holds_nothing(map)
  for _, value in pairs(map) do
    if not kast.meta.is_blank(value) then
      return false
    end
  end
  return true
end

--- A category as it can be written, and its fault. A map with text and both
--- halves of the pair is kept as it is; one with half the pair (unpaired) or
--- neither keeps its text alone, still a map; one without text (untitled)
--- gives nil. A map holding nothing gives nil and no fault, as a bare value is
--- dropped.
---@param part kast.MetaValue
---@return kast.MetaValue|nil category
---@return CategoryFault|nil fault
local function writable_category(part)
  if not kast.meta.is_map(part) then
    return part
  end
  ---@cast part table
  if holds_nothing(part) then
    return nil
  end
  if kast.meta.is_blank(part["text"]) then
    return nil, "untitled"
  end
  local authority = not kast.meta.is_blank(part["authority"])
  local term = not kast.meta.is_blank(part["term"])
  if authority and term then
    return part
  end
  return kast.meta.pick(part, { "text" }), (authority or term) and "unpaired" or nil
end

--- The warning for a category map's fault, naming the map's fields.
---@param map table
---@param fault CategoryFault
---@return Callout
local function faulty(map, fault)
  local warning = FAULTS[fault]
  return {
    problem = warning.problem,
    offenders = { kast.meta.fields(map) },
    effect = warning.effect,
    remedy = warning.remedy,
    see = SEE,
  }
end

--- `subject` with each category map as it can be written; a list keeps its
--- shape, and a single map left out gives nil.
---@param subject kast.MetaValue|nil
---@return kast.MetaValue|nil
---@return Callout[] warnings  for each map's fault, in order
local function writable_subject(subject)
  local warnings = {}

  ---@param part kast.MetaValue
  ---@return kast.MetaValue|nil
  local function settle(part)
    local category, fault = writable_category(part)
    if fault then
      ---@cast part table
      warnings[#warnings + 1] = faulty(part, fault)
    end
    return category
  end

  if kast.meta.is_map(subject) then
    ---@cast subject table
    return settle(subject), warnings
  end
  if not kast.meta.is_list(subject) then
    return subject, warnings
  end
  ---@cast subject kast.List<any>
  local out = kast.MetaList({})
  for _, part in ipairs(subject) do
    out[#out + 1] = settle(part)
  end
  return out, warnings
end

--- A subject's categories: a list's items or a single map, each map giving its
--- text, each read as a line.
---@param subject kast.MetaValue|nil
---@return kast.MetaValue[]
local function categories(subject)
  local out = {}
  for _, part in ipairs(kast.meta.as_list(subject)) do
    local category = part
    if kast.meta.is_map(part) then
      category = part["text"]
    end
    if not kast.meta.is_blank(category) then
      out[#out + 1] = kast.meta.inline(category)
    end
  end
  return out
end

---@class DocumentProperties  a field is nil where the writer should set none
---@field description kast.MetaValue|nil
---@field subject kast.MetaValue|nil
---@field keywords kast.MetaValue|nil

--- The description, subject and keywords composed for a writer whose subject
--- field holds `holds` (format_registry.subject_holds).
---@param meta kast.Meta  as the author wrote it; left as it was
---@param holds "categories"|"line"|"description"|nil
---@return DocumentProperties
---@return Callout[] warnings  for each category that can't be written as it stands
function M.compose(meta, holds)
  local description = kast.meta.inline(meta["description"])
  local subject, warnings = writable_subject(meta["subject"])
  local keywords = kast.meta.as_list(kast.meta.inline(meta["keywords"]))
  local moved = {}
  if holds == "line" or holds == "description" then
    if kast.meta.is_list(subject) or kast.meta.is_map(subject) then
      moved = categories(subject)
      subject = nil
    end
    if holds == "description" and not kast.meta.is_blank(description) then
      if not kast.meta.is_blank(subject) then
        moved = { kast.meta.inline(subject) }
      end
      subject = description
    end
  end
  for _, category in ipairs(moved) do
    keywords[#keywords + 1] = category
  end
  -- A writer sets a bare value as an empty field, which EPUB's package refuses.
  return {
    description = kast.meta.compact(description),
    subject = kast.meta.compact(kast.meta.inline(subject)),
    keywords = kast.meta.compact(keywords),
  },
    warnings
end

--- `written` as a date an EPUB's file takes: a year, a year and month, or whatever
--- Pandoc reads a full date in. Nil for any other.
---@param written string
---@return string|nil
local function readable_date(written)
  if written:match("^%d%d%d%d$") then
    return written
  end
  if written:match("^%d%d%d%d%-%d%d$") and kast.meta.normal_date(written .. "-01") then
    return written
  end
  return kast.meta.normal_date(written)
end

--- The date an EPUB's file carries: `date-meta`, else the printed one. Nil where
--- there is none or it can't be read, and the writer dates the file itself.
---@param date kast.MetaValue|nil       the printed one
---@param date_meta kast.MetaValue|nil
---@return string|nil
---@return Callout[] warnings  for a date that can't be read
function M.file_date(date, date_meta)
  local key, value = "date-meta", date_meta
  if kast.meta.is_blank(date_meta) then
    key, value = "date", date
  end
  local written = kast.meta.stringify(value)
  local read = readable_date(written)
  local warnings = {}
  if written ~= "" and not read then
    warnings[1] = {
      problem = key .. " '" .. written .. "' can't be read as a publication date",
      effect = "The file carries the build's date.",
      remedy = "Set date-meta to the date in numbers: 2025, 2025-03 or 2025-03-30.",
      see = "https://keystone.knight-owl.dev/configuration/metadata/#publication-date",
    }
  end
  return read and kast.MetaString(read) or nil, warnings
end

--- The line naming a PDF's authors, each comma in a name written as a command.
---@param authors Author[]
---@return kast.Inlines|nil  nil for none
function M.author_line(authors)
  local comma = kast.latex.command_inline("xmpcomma", { args = { "" } })
  local separator = kast.latex.command_inline("keystoneauthorseparator", { args = { "" } })
  local names = {}
  for i, author in ipairs(authors) do
    local pieces = {}
    for j, piece in ipairs(text.split(author.name, ",")) do
      pieces[j] = { kast.Str(piece) }
    end
    names[i] = kast.join(pieces, { comma })
  end
  return #names > 0 and kast.join(names, { separator }) or nil
end

--- An EPUB's authors as its writer reads them, the role `author` for one without.
---@param authors Author[]
---@return kast.MetaValue|nil  nil for none
function M.creators(authors)
  local out = kast.MetaList({})
  for i, author in ipairs(authors) do
    out[i] = { text = kast.MetaString(author.name), role = kast.MetaString(author.role or "author") }
  end
  return #out > 0 and out or nil
end

--- What a book that sets `creator` itself loses: the roles in `author`.
---@param authors Author[]
---@return Callout[] warnings  none where no author has a role
function M.unread_roles(authors)
  local roles = {}
  for _, author in ipairs(authors) do
    if author.role then
      roles[#roles + 1] = author.name .. ": " .. author.role
    end
  end
  if #roles == 0 then
    return {}
  end
  return {
    {
      problem = "creator takes the place of the authors' roles",
      offenders = roles,
      effect = "The EPUB records them all as authors.",
      remedy = "Remove creator, and write everyone in author with a role.",
      see = "https://keystone.knight-owl.dev/configuration/metadata/#author-roles",
    },
  }
end

--- The keys that aren't properties of the document: settings, and keys left bare.
--- A `false` is a value.
---@param meta kast.Meta
---@return string[]  sorted
function M.not_properties(meta)
  local out = {}
  for key, value in collections.sorted_pairs(meta) do
    local bare = value ~= false and kast.meta.is_empty(value)
    if bare or settings.is_setting(key) then
      out[#out + 1] = key
    end
  end
  return out
end

return M
