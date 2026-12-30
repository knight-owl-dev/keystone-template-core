-- title-page.lua — Set the title page's fields as the format's template takes them
--
-- Pandoc reads a YAML block scalar as paragraphs, which some fields can't hold:
-- LaTeX stops on one in `\author`, and EPUB sets one inside `<h1>` or `<p>`,
-- where it is invalid. Each paragraph there is a line. format-registry.lua
-- names the fields; how blocks read as lines is kast.line's.
--
-- EPUB's writer drops the text of a note there, so each is set at the page's
-- end, under a symbol as in a PDF: lib/notes/title-page.lua.
--
-- After the handlers, which met a field's block shortcuts as spans
-- (settle-fields.lua), and after page-furniture.lua, whose running heads read
-- the fields as written.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local errors = ks_require("errors")
local format_registry = ks_require("format-registry")
local kast = ks_require("ast")
local line_fields = ks_require("line-fields")
local title_notes = ks_require("notes.title-page")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)

--- Set the fields this format takes as lines, warning of what a line can't hold.
---@param meta kast.Meta
local function set_lines(meta)
  for _, key in ipairs(format_registry.title_lines(FORMAT_KEY)) do
    local value, warnings = line_fields.title_lines(key, meta[key], FORMAT_KEY)
    meta[key] = value
    errors.warn_all(warnings)
  end
end

--- Set each item of a list on a line, where the format's template wouldn't.
---@param meta kast.Meta
local function stack_lists(meta)
  for _, key in ipairs(format_registry.title_stacked(FORMAT_KEY)) do
    meta[key] = kast.meta.stack(meta[key])
  end
end

--- Set apart the notes this format's writer drops, their texts in the slot the
--- template prints.
---@param meta kast.Meta
local function set_notes(meta)
  local notes = title_notes.collection()
  for _, key in ipairs(format_registry.title_noted(FORMAT_KEY)) do
    meta[key] = notes:set_apart(meta[key])
  end
  if notes.count > 0 then
    meta[title_notes.SLOT] = notes.texts
  end
end

--- Drop the fields a shortcut left with nothing in them, such as a `rights`
--- holding only a font-credits block in a book that owes none. EPUB's writer
--- would write an empty element, which is invalid.
---@param meta kast.Meta
local function drop_empty(meta)
  for _, key in ipairs(format_registry.title_noted(FORMAT_KEY)) do
    if kast.meta.is_empty(meta[key]) then
      meta[key] = nil
    end
  end
end

--- The title page's fields as this format sets them.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta
function Meta(meta)
  set_lines(meta)
  stack_lists(meta)
  drop_empty(meta)
  set_notes(meta)
  return meta
end
