-- settle-fields.lua — Read the titles and headings in metadata as lines
--
-- A title-page field prints as lines and a heading as one line, and neither can
-- hold a block. So each block shortcut there becomes its inline form, or gives
-- up its text with a warning, and a heading's paragraphs join into its line.
-- title-page.lua joins a title-page field's lines later, once they are rendered.
-- A running head whose placeholders are all blank is unset, so its row falls
-- back. Later, a handler's LaTeX around them would read as text.
-- An untitled table of contents gets its title here, where the writer would give
-- it an English one whatever the book's language.
--
-- Before citeproc, which copies the bibliography's heading into the body and
-- would drop a block shortcut on the way; and so before the handlers, whose
-- output can't be split into lines. After keystone.lua, which settles the date.
-- lib/line-fields.lua owns how a block becomes a line.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- The loader's side effect is the point: it sets _G.ks_require for the handlers
-- loaded into this Lua state. See https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local dispatch = ks_require("handlers.dispatch")
local env_io = ks_require("env-io")
local errors = ks_require("errors")
local format_registry = ks_require("format-registry")
local kast = ks_require("ast")
local line_fields = ks_require("line-fields")
local locale = ks_require("locale")
local marks = ks_require("marks.declarations")
local placeholder_registry = ks_require("running.placeholders")
local running_heads = ks_require("running.heads")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)

-- The title the writer gives, so an English book needs none set.
local ENGLISH_CONTENTS = locale.of("en").words.contents

-- Which block shortcuts have an inline form is their handlers' to declare.
local inline = dispatch.trait(path.join({ script_dir, "divs" }), "inline")(line_fields.as_inline)

--- Turn the block shortcuts of each title-page field into inline ones.
---@param meta kast.Meta
local function settle_title_page(meta)
  for _, key in ipairs(format_registry.title_lines(FORMAT_KEY)) do
    local value, warnings = line_fields.title(key, meta[key], inline)
    meta[key] = value
    errors.warn_all(warnings)
  end
end

--- Make each heading one line; one with nothing to print reads as unset.
---@param meta kast.Meta
local function settle_headings(meta)
  for _, key in ipairs(format_registry.headings(FORMAT_KEY)) do
    local line, warnings = line_fields.heading(key, meta[key], inline, FORMAT_KEY)
    meta[key] = line
    errors.warn_all(warnings)
  end
end

--- Unset each running head whose placeholders fill it with nothing.
---@param meta kast.Meta
local function settle_heads(meta)
  if not format_registry.prints_heads(FORMAT_KEY) then
    return
  end
  local deps = marks.reading(placeholder_registry)
  for _, key in ipairs(running_heads.text_keys()) do
    if running_heads.fills_with_nothing(meta[key], meta, deps) then
      meta[key] = nil
    end
  end
end

--- Whether the writer would give this book's contents its own English title.
---@param meta kast.Meta  its headings settled
---@return boolean
local function contents_in_english(meta)
  return meta["toc-title"] == nil
    and format_registry.titles_contents_in_english(FORMAT_KEY)
    and env_io.require_env("KEYSTONE_TOC") == "1"
end

--- Give an untitled table of contents a title in the book's language, where the
--- writer would give it an English one. A language with no words here keeps the
--- writer's, with a warning.
---@param meta kast.Meta  its headings settled
local function title_contents(meta)
  if not contents_in_english(meta) then
    return
  end
  local book = locale.of(kast.meta.stringify(meta["lang"]))
  local title = book.words.contents
  if book.stands_in_for then
    errors.warn({
      problem = "Keystone has no title for the contents in lang '" .. book.stands_in_for .. "'",
      effect = "They are titled " .. title .. ".",
      remedy = "Set toc-title in pandoc.yaml.",
      see = "https://keystone.knight-owl.dev/configuration/metadata/#language",
    })
  end
  if title ~= ENGLISH_CONTENTS then
    meta["toc-title"] = kast.MetaInlines({ kast.Str(title) })
  end
end

--- The metadata with its titles and headings read as lines, and no blank head.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta
function Meta(meta)
  settle_title_page(meta)
  settle_headings(meta)
  settle_heads(meta)
  title_contents(meta)
  return meta
end
