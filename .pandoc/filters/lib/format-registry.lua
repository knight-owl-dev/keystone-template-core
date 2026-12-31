-- format-registry.lua — Single source of truth for output-format capabilities
--
-- Centralizes FORMAT resolution and capability queries so individual
-- filters never hardcode format:match() checks. Handlers declare
-- format-keyed hook tables; the registry owns all FORMAT resolution.

local collections = ks_require("collections")
local errors = ks_require("errors")
local settings = ks_require("settings")

local lib = {}

-- Canonical format keys and per-format capability flags, the one source
-- resolve_key() and every query below read. Update when adding formats.
--
-- `body` and `apart` name the metadata a format's writer prints beyond what
-- every writer prints in the body (BODY), as Pandoc's templates and
-- writers place it: in the body, or apart from it — a property it sets,
-- EPUB's navigation. `apart_single` sets apart every other key holding one
-- value, as DOCX and ODT write each as a custom property. `subject` says what
-- the writer's subject field holds: "categories", each in a field of its own;
-- "line", one line of text; "description", the document's description
-- (lib/document-properties.lua). `lines` names the title-page fields the format
-- can't set as paragraphs: a LaTeX command's argument, EPUB's `<h1>` and `<p>`,
-- a DOCX's or ODT's styled paragraph, and a document's own title and author.
-- `stacked` names those whose list its template sets side by side, as LaTeX's
-- does authors, so each item needs a line of its own.
-- `headings` names the metadata Keystone itself sets as a heading of the body,
-- after citeproc, which would count a citation there ahead of the body's.
-- `noted` names those title-page fields whose notes its writer drops, in the
-- order they print.
-- `contents_in_english` says its writer titles an untitled table of contents in
-- English, whatever the `lang`.
-- `nests` says its contents nest a part's chapters by heading level, where
-- LaTeX's \part groups them and DOCX and ODT keep the levels the author wrote.
-- `dated` says its file carries a publication date, which its writer reads from
-- `date`.
-- `credited` says its file records each author's role, which its writer reads from
-- `creator`.
-- `raw` names the raw markup its writer passes through, dropping any other.
local FORMATS = {
  latex = {
    raw = { "latex", "tex" },
    tex = true,
    font = true,
    heads = true,
    watermark = true,
    body = { "thanks", "toc-title", "include-before", "include-after" },
    apart = { "subject", "keywords", "title-meta", "author-meta" },
    lines = { "title", "subtitle", "author", "date" },
    stacked = { "author" },
    headings = { "notes-title" },
    subject = "description",
  },
  epub = {
    raw = { "html", "html4", "html5" },
    css = true,
    embed_fonts = true,
    dated = true,
    credited = true,
    nests = true,
    font = true,
    body = { "abstract-title", "rights", "publisher" },
    apart = {
      "description",
      "subject",
      "creator",
      "contributor",
      "identifier",
      "type",
      "format",
      "source",
      "relation",
      "coverage",
      "belongs-to-collection",
      "group-position",
      "accessModes",
      "accessModeSufficient",
      "accessibilityFeatures",
      "accessibilityHazards",
      "accessibilitySummary",
      "toc-title",
    },
    lines = { "title", "subtitle", "author", "creator", "publisher", "date" },
    noted = { "title", "subtitle", "author", "creator", "publisher", "date", "rights", "abstract-title", "abstract" },
    subject = "categories",
  },
  html = {
    raw = { "html", "html4", "html5" },
    css = true,
    font = true,
    body = { "abstract-title", "toc-title", "include-before", "include-after" },
    apart = {
      "description",
      "description-meta",
      "keywords",
      "author-meta",
      "date-meta",
      "pagetitle",
      "title-prefix",
    },
  },
  -- DOCX and ODT styles live in the reference doc; see
  -- https://keystone.knight-owl.dev/engine/formats/#docx-and-odt
  docx = {
    raw = { "openxml" },
    body = { "abstract-title", "toc-title", "include-before", "include-after" },
    apart = { "description", "subject", "keywords" },
    apart_single = true,
    lines = { "title", "subtitle", "author", "date" },
    contents_in_english = true,
    subject = "line",
  },
  odt = {
    raw = { "opendocument" },
    body = { "toc-title", "include-before", "include-after" },
    apart = { "description", "subject", "keywords" },
    apart_single = true,
    lines = { "title", "subtitle", "author", "date" },
    subject = "line",
  },
}

-- What every writer prints in the body: the title page, and the heading
-- citeproc gives the bibliography.
local BODY = {
  "title",
  "subtitle",
  "author",
  "date",
  "abstract",
  "reference-section-title",
}

-- The metadata every format prints as a heading: the contents' and the
-- bibliography's.
local HEADINGS = { "toc-title", "reference-section-title" }

-- Body keys a writer prints only beside another, the key that must be there:
-- the contents' title heads a table of contents, the abstract's title an
-- abstract. Without it, each falls to where the writer prints it otherwise.
local BESIDE = {
  ["toc-title"] = "toc",
  ["abstract-title"] = "abstract",
}

-- The lists above as sets, for prints_key and prints_raw.
for _, s in pairs(FORMATS) do
  local body = collections.set_of(BODY)
  for _, key in ipairs(s.body) do
    body[key] = true
  end
  s.body = body
  s.apart = collections.set_of(s.apart)
  s.raw = collections.set_of(s.raw)
end

--- Normalize Pandoc's FORMAT into a canonical key. Called once at filter load
--- time.
---@param format_obj string  Pandoc FORMAT global
---@return string  Canonical key ("latex", "epub", "html", "docx", "odt", or raw string)
function lib.resolve_key(format_obj)
  for fmt in pairs(FORMATS) do
    if format_obj:match(fmt) then
      return fmt
    end
  end
  local raw = tostring(format_obj)
  errors.warn({
    problem = "format '" .. raw .. "' is not officially supported",
    effect = "Handler output may be missing or incorrect.",
  })
  return raw
end

--- Whether the format uses LaTeX preamble injection (macros.tex).
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.uses_tex(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.tex == true
end

--- Whether the format prints running heads and feet: a PDF alone, whose
--- page-layout includes set them.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.prints_heads(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.heads == true
end

--- Whether the format draws the draft watermark: a PDF alone, through
--- includes/draft-watermark.tex.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.prints_watermark(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.watermark == true
end

--- Whether the format uses CSS stylesheets (style.css).
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.uses_css(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.css == true
end

--- Whether the format embeds font files into the output archive.
--- EPUB bundles .otf files and needs @font-face CSS; other CSS formats
--- (HTML) rely on system/web fonts and skip embedding.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.embeds_fonts(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.embed_fonts == true
end

--- Whether the format consumes Keystone's registry-driven font selection
--- (`fontfamily`, `monofont`). TeX and CSS formats render fonts from it; DOCX/ODT
--- own fonts via their reference doc and ignore it.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.uses_font(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.font == true
end

--- The title-page fields the format sets as lines, none where it takes
--- paragraphs.
---@param format_key string  Canonical key from resolve_key()
---@return string[]
function lib.title_lines(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.lines or {}
end

--- The title-page fields whose list needs stacking, an item to a line: the
--- format's template would set it side by side.
---@param format_key string  Canonical key from resolve_key()
---@return string[]
function lib.title_stacked(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.stacked or {}
end

--- The metadata the format prints as a heading, one line each: Pandoc's, and
--- any Keystone sets itself.
---@param format_key string  Canonical key from resolve_key()
---@return string[]
function lib.headings(format_key)
  local s = FORMATS[format_key] or {}
  local out = { table.unpack(HEADINGS) }
  for _, key in ipairs(s.headings or {}) do
    out[#out + 1] = key
  end
  return out
end

--- Whether the format's writer titles an untitled table of contents in English,
--- whatever the book's language.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.titles_contents_in_english(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.contents_in_english == true
end

--- Whether the format's file carries a publication date apart from the one its
--- title page prints.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.dates_file(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.dated == true
end

--- Whether the format's file records each author with a role.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.credits_authors(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.credited == true
end

--- Whether a part's chapters move a level below it in this format.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.nests_parts(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.nests == true
end

--- Whether the format's writer passes raw markup named `raw_format` through.
---@param format_key string  Canonical key from resolve_key()
---@param raw_format string  as the author wrote it, in any case
---@return boolean
function lib.prints_raw(format_key, raw_format)
  local s = FORMATS[format_key]
  return s ~= nil and s.raw[raw_format:lower()] == true
end

--- The title-page fields whose notes the format's writer drops, in the order
--- they print.
---@param format_key string  Canonical key from resolve_key()
---@return string[]
function lib.title_noted(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.noted or {}
end

--- Look up a handler function from a format-hook table.
--- Tries the exact format key first, then falls back to "default".
---@param hook_table table   { latex = fn, epub = fn, default = fn, ... }
---@param format_key string  Canonical key from resolve_key()
---@return function|nil  Handler function, or nil if no match
function lib.resolve_hook(hook_table, format_key)
  return hook_table[format_key] or hook_table["default"]
end

--- Where the format's writer alone prints metadata key `key`: "body",
--- "apart", or nil where it prints it nowhere. `single` says the value is one
--- value, not a list or a map; `present` names what the build holds of what a
--- body key prints beside (BESIDE): `toc` for a table of contents, else a key.
---@param format_key string  Canonical key from resolve_key()
---@param key string
---@param single boolean
---@param present table<string, boolean>
---@return "body"|"apart"|nil
function lib.writer_prints_key(format_key, key, single, present)
  local s = FORMATS[format_key]
  if s == nil then
    return nil
  end
  local beside = BESIDE[key]
  if s.body[key] and (beside == nil or present[beside]) then
    return "body"
  end
  if s.apart[key] or (single and s.apart_single) then
    return "apart"
  end
  return nil
end

--- Whether the format's writer lists each metadata key it doesn't know as a
--- custom property.
---@param format_key string  Canonical key from resolve_key()
---@return boolean
function lib.lists_unknown_keys(format_key)
  local s = FORMATS[format_key]
  return s ~= nil and s.apart_single == true
end

--- Where the format prints metadata key `key`, as its writer does but for what
--- Keystone changes: it keeps a setting out of the custom properties
--- (document-properties.lua), and renders apart, where the writer reads
--- nothing, the watermark's text (page-furniture.lua), the endnotes' heading
--- (finalize-endnotes.lua) and the description a subject field holds
--- (document-properties.lua).
---@param format_key string  Canonical key from resolve_key()
---@param key string
---@param single boolean
---@param present table<string, boolean>  as writer_prints_key reads it
---@return "body"|"apart"|nil
function lib.prints_key(format_key, key, single, present)
  local where = lib.writer_prints_key(format_key, key, single, present)
  local s = FORMATS[format_key]
  if where == "apart" and settings.is_setting(key) then
    return nil
  end
  if where ~= nil or s == nil then
    return where
  end
  if key == "draft" and s.watermark then
    return "apart"
  end
  if collections.set_of(s.headings or {})[key] then
    return "apart"
  end
  if key == "description" and s.subject == "description" then
    return "apart"
  end
  return nil
end

--- What the format's writer's subject field holds, nil where it has none.
---@param format_key string  Canonical key from resolve_key()
---@return "categories"|"line"|"description"|nil
function lib.subject_holds(format_key)
  local s = FORMATS[format_key]
  return s and s.subject
end

--- The canonical format keys, sorted.
---@return string[]
function lib.keys()
  local out = {}
  for key in pairs(FORMATS) do
    out[#out + 1] = key
  end
  table.sort(out)
  return out
end

--- Whether `key` is a canonical format key.
---@param key string
---@return boolean
function lib.is_format(key)
  return FORMATS[key] ~= nil
end

return lib
