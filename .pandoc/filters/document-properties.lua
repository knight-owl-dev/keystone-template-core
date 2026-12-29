-- document-properties.lua — Leave the metadata as the writer should set it
--
-- Runs after citeproc, so it composes what settling left: divs-citations.lua
-- judges each citation under the key the author wrote it in, before anything
-- moves between keys, and after every filter that reads a setting, which DOCX
-- and ODT would list as a custom property. lib/document-properties.lua works out
-- the values.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local authors = ks_require("authors")
local build_state = ks_require("build-state")
local document_properties = ks_require("document-properties")
local errors = ks_require("errors")
local format_registry = ks_require("format-registry")
local kast = ks_require("ast")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)

-- What includes/epub-page.xhtml prints. EPUB's writer reads `date`, `author` and
-- `creator` for the file's own metadata.
local PRINTED_DATE = "keystone-date"
local PRINTED_AUTHOR = "keystone-author"
local PRINTED_CREATOR = "keystone-creator"

--- Set the description, subject and keywords as this format's writer reads them.
---@param meta kast.Meta
local function set_properties(meta)
  local composed, warnings = document_properties.compose(meta, format_registry.subject_holds(FORMAT_KEY))
  meta["description"] = composed.description
  meta["subject"] = composed.subject
  meta["keywords"] = composed.keywords
  errors.warn_all(warnings)
end

--- Set the date the file carries, and keep the printed one for the title page.
---@param meta kast.Meta
local function date_file(meta)
  if not format_registry.dates_file(FORMAT_KEY) then
    return
  end
  local date, warnings = document_properties.file_date(meta["date"], meta["date-meta"])
  meta[PRINTED_DATE] = meta["date"]
  meta["date"] = date
  errors.warn_all(warnings)
end

--- Name the authors in a PDF's file, unless the book sets `author-meta` itself.
---@param meta kast.Meta
local function name_authors(meta)
  if not format_registry.uses_tex(FORMAT_KEY) or not kast.meta.is_blank(meta["author-meta"]) then
    return
  end
  local line = document_properties.author_line(authors.recorded(build_state.read(meta)))
  if line then
    meta["author-meta"] = kast.MetaInlines(line)
    kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/authors.tex"))
  end
end

--- Record the authors and their roles, unless the book sets `creator` itself, and
--- keep the printed ones for the title page.
---@param meta kast.Meta
local function credit_authors(meta)
  if not format_registry.credits_authors(FORMAT_KEY) then
    return
  end
  meta[PRINTED_AUTHOR] = meta["author"]
  meta[PRINTED_CREATOR] = meta["creator"]
  local recorded = authors.recorded(build_state.read(meta))
  if not kast.meta.is_empty(meta["creator"]) then
    errors.warn_all(document_properties.unread_roles(recorded))
    return
  end
  local creators = document_properties.creators(recorded)
  if creators then
    meta["creator"] = creators
    meta["author"] = nil
  end
end

--- Drop the keys that aren't properties of the document, where the writer would
--- list them as custom ones.
---@param meta kast.Meta
local function drop_settings(meta)
  if not format_registry.lists_unknown_keys(FORMAT_KEY) then
    return
  end
  for _, key in ipairs(document_properties.not_properties(meta)) do
    meta[key] = nil
  end
end

--- The document properties as this format's writer reads them.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta
function Meta(meta)
  set_properties(meta)
  date_file(meta)
  name_authors(meta)
  credit_authors(meta)
  drop_settings(meta)
  return meta
end
