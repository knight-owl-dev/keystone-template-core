-- divs-citations.lua — Settles the citations printed apart from the body
--
-- Runs just before citeproc, and only where it runs, so nothing citeproc
-- counts prints nowhere or shapes the book's notes and numbers. citeproc
-- counts a citation in any metadata key, ahead of the body's, so this settles
-- every key the body doesn't print — header and footer text, a document
-- property, the watermark — and the elements of a handler declaring the
-- `running` trait, such as a `set` mark, removing the citations of text this
-- build prints nowhere; lib/running/citations.lua owns what happens to each.
-- Two passes collect every citation, the metadata's and the elements', so
-- citeproc sets them in one run; the third settles them.
-- A pass before them sets the bibliography's heading where it prints when it
-- cites, since citeproc would count it with the metadata, ahead of the body.
-- lib/handlers/dispatch.lua routes the elements, as for the handler stages; Pandoc
-- walks the metadata's elements too.
--
-- See https://keystone.knight-owl.dev/errors/citation-outside-the-body/ for
-- what an author sees, and https://keystone.knight-owl.dev/engine/handlers/#traits
-- for the trait.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- The loader's side effect is the point: it sets _G.ks_require for the handlers
-- loaded into this Lua state. See https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local bibliography = ks_require("bibliography")
local collections = ks_require("collections")
local dispatch = ks_require("handlers.dispatch")
local env_io = ks_require("env-io")
local errors = ks_require("errors")
local kast = ks_require("ast")
local format_registry = ks_require("format-registry")
local marks = ks_require("marks.declarations")
local running_heads = ks_require("running.heads")
local placeholder_registry = ks_require("running.placeholders")
local running_citations = ks_require("running.citations")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)
local DIVS = path.join({ script_dir, "divs" })

-- The notes style the engine ships, under which a narrative citation sets the
-- authors' names in place and any other only a note: how a source is named in
-- words.
local NAMES_STYLE = "chicago-notes-bibliography"
local NAMES_CSL = path.join({ path.directory(script_dir), "csl", NAMES_STYLE .. ".csl" })

--- The running head and foot text keys this build prints, as a set, where
--- page-furniture places them, and what says a head's text shows anything;
--- none, and nil, in a format that prints no head, whose marks and
--- placeholders go unread.
---@param meta kast.Meta
---@return table<string, true> heads
---@return (fun(value: any): boolean)|nil holds
local function printed_heads(meta)
  if not format_registry.prints_heads(FORMAT_KEY) then
    return {}, nil
  end
  local deps = marks.reading(placeholder_registry)
  local texts = running_heads.texts(meta, deps)
  local layout = running_heads.layout(meta)
  --- Whether a head's text shows anything.
  ---@param value any  a metadata value
  ---@return boolean
  local function holds(value)
    return running_heads.text_of(value, meta, deps) ~= nil
  end
  return running_heads.printed_text_keys(texts, layout), holds
end

-- Citations citeproc reads as its own: sources listed though cited nowhere,
-- and the bibliography's entries.
local CITEPROC_OWN = { nocite = true, references = true }

--- Whether a metadata value holds one value, not a list or a map.
---@param value kast.MetaValue|nil
---@return boolean
local function single(value)
  return not (kast.meta.is_list(value) or kast.meta.is_map(value))
end

--- What this build holds of what a body key prints beside
--- (format_registry.prints_key): a table of contents, an abstract.
---@param meta kast.Meta
---@return table<string, boolean>
local function companions(meta)
  return {
    toc = env_io.require_env("KEYSTONE_TOC") == "1",
    abstract = not kast.meta.is_empty(meta["abstract"]),
  }
end

--- How this build treats each metadata key it doesn't print in the body:
--- header and footer text where a page prints it, and any other key where the
--- format prints it apart from the body (format_registry.prints_key), as DOCX
--- lists a key of the author's own; the rest omitted. A key the body
--- prints keeps its citations, counted where they print. A head settling leaves
--- no text prints nothing rather than falling back; any other emptied key goes.
---@param meta kast.Meta
---@param heads table<string, true>  the printed head text keys
---@param holds (fun(value: any): boolean)|nil  whether a head's text holds anything
---@return RunningKey[]
local function metadata_keys(meta, heads, holds)
  local present = companions(meta)
  local keys, head_keys = {}, {}
  for _, key in ipairs(running_heads.text_keys()) do
    head_keys[key] = true
    if heads[key] then
      keys[#keys + 1] = {
        key = key,
        how = "apart",
        -- A head that held only a citation in a slot the page number takes goes
        -- silently: it showed nothing page-furniture could say was displaced.
        emptied = running_heads.DISABLED,
        holds = holds,
      }
    else
      keys[#keys + 1] = { key = key, how = "omitted" }
    end
  end
  for _, key in ipairs(collections.sorted_keys(meta)) do
    if not head_keys[key] and not CITEPROC_OWN[key] then
      local where = format_registry.prints_key(FORMAT_KEY, key, single(meta[key]), present)
      if where ~= "body" then
        keys[#keys + 1] = { key = key, how = where == "apart" and "apart" or "omitted" }
      end
    end
  end
  return keys
end

--- Warn of each key a heading that goes unprinted cites and the bibliography
--- lacks: citeproc, which would, never meets it.
---@param title kast.Inlines
---@param missing table<string, true>
local function warn_missing(title, missing)
  for _, key in ipairs(kast.meta.cited_keys(title)) do
    if missing[key] then
      errors.warn(running_citations.missing(key, bibliography.TITLE))
    end
  end
end

--- The document with its bibliography's heading, when it cites, set at the
--- body's end, or dropped where citeproc would print none. settle-fields.lua
--- has made it one line.
---@param doc kast.Pandoc
---@return kast.Pandoc
local function place_heading(doc)
  local title = doc.meta[bibliography.TITLE]
  if not kast.meta.cites(title) then
    return doc
  end
  ---@cast title kast.Inlines
  doc.meta[bibliography.TITLE] = nil
  local headed = kast.Blocks(doc.blocks)
  headed:extend(bibliography.under(title))
  local listed, missing = kast.cite.lists(headed, doc.meta)
  if listed and bibliography.is_appended(doc.meta, doc.blocks) then
    doc.blocks = headed
  else
    warn_missing(title, missing)
  end
  return doc
end

local settler, keys, referenced

--- How this build treats a `running` element's content.
---@param el kast.Attributed
---@param use TraitUse
---@return RunningHow
local function element_how(el, use)
  return running_citations.element_how(use.settings, el.attributes, FORMAT_KEY, referenced)
end

--- Begin: a settler for the document, and the metadata's citations collected.
---@param meta kast.Meta
local function collect_metadata(meta)
  settler = running_citations.settler(meta, NAMES_CSL)
  local heads, holds = printed_heads(meta)
  referenced = running_heads.referenced(meta, heads)
  keys = metadata_keys(meta, heads, holds)
  for _, entry in ipairs(keys) do
    settler:collect(meta[entry.key], entry.how)
  end
end

--- Collect the citations of a `running` element.
---@param el kast.Attributed
---@param use TraitUse
local function collect_element(el, _, use)
  settler:collect(el.content, element_how(el, use))
end

--- A `running` element with its citations settled.
---@param el kast.Attributed
---@param report Report
---@param use TraitUse
---@return kast.Attributed
local function settle_element(el, report, use)
  local where = "the " .. use.name .. " element"
  local content, warnings = settler:settle(el.content, element_how(el, use), where)
  el.content = content
  for _, callout in ipairs(warnings) do
    report.warn(callout)
  end
  return el
end

--- The metadata with its citations settled, after the elements: Pandoc visits
--- a pass's elements before its metadata.
---@param meta kast.Meta
---@return kast.Meta
local function settle_metadata(meta)
  for _, entry in ipairs(keys) do
    local written = meta[entry.key]
    if kast.meta.cites(written) then
      local value, warnings = settler:settle(written, entry.how, entry.key)
      meta[entry.key] = running_citations.settled_value(entry, value)
      errors.warn_all(warnings)
    end
  end
  return meta
end

local route = dispatch.trait(DIVS, "running")

return {
  { Pandoc = place_heading },
  { Meta = collect_metadata },
  route(collect_element),
  route(settle_element, { Meta = settle_metadata }),
}
