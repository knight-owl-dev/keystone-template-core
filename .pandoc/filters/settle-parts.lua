-- settle-parts.lua — Give a book in parts the shape its format needs
--
-- PDF: LaTeX's \part does the rest, so the only thing to say is where a part
-- ends with no other starting. Elsewhere a writer knows no parts and would
-- number one as a chapter, so the numbers are set here; and an EPUB's chapters
-- move a level below their part, so its contents nest. publish.sh splits such a
-- book, and counts the depth of its contents, a level deeper to match.
--
-- After keystone.lua, whose section-numbering depth counts the levels the author
-- wrote, and before citeproc: lib/parts.lua says why, and owns what a part is.
--
-- Environment (set by publish.sh):
--   KEYSTONE_NUMBERSECTIONS — "1" when headings are numbered

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local citation = ks_require("citation")
local env_io = ks_require("env-io")
local errors = ks_require("errors")
local format_registry = ks_require("format-registry")
local kast = ks_require("ast")
local locale = ks_require("locale")
local parts = ks_require("parts")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)

--- Stop the build on a `part` attribute that says nothing.
---@param blocks kast.Blocks
local function check(blocks)
  ---@param el kast.Attributed
  local function stop(el)
    local problem = parts.problem(el)
    if problem then
      errors
        .bind(function()
          return citation.describe(el)
        end)
        .fatal(problem)
    end
  end
  kast.walk(blocks, { Header = stop, Div = stop, Span = stop })
end

--- The body of a book in parts, as the format needs it.
---@param blocks kast.Blocks
---@param meta kast.Meta
---@return kast.Blocks
local function settle(blocks, meta)
  if format_registry.uses_tex(FORMAT_KEY) then
    return parts.close(blocks, kast.latex.command_block("keystoneendpart"))
  end
  if env_io.require_env("KEYSTONE_NUMBERSECTIONS") == "1" then
    blocks = parts.number(blocks, locale.of(kast.meta.stringify(meta["lang"])))
  end
  if format_registry.nests_parts(FORMAT_KEY) then
    blocks = parts.nest(blocks)
    kast.meta.add_css(meta, ".pandoc/includes/nested-chapters.css")
  end
  return blocks
end

---@param doc kast.Pandoc
---@return kast.Pandoc
local function Pandoc(doc)
  check(doc.blocks)
  if parts.divides(doc.blocks) then
    doc.blocks = settle(doc.blocks, doc.meta)
  end
  doc.blocks = parts.unmark(doc.blocks)
  return doc
end

return { Pandoc = Pandoc }
