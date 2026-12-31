-- fonts/paths.lua — Record the font files a build stages, and their staged names
--
-- A format reads each font file by the name fonts.registry staged_name gives
-- it, whose doc says why. This writes one row per file to stage:
--
--   every — every registered font's files, small caps included, as fontspec
--           declares them all.
--   used  — the variants of the fonts the book uses: the body and code fonts,
--           and any its content names.
--   terms — added to either, the terms each variant travels under.
--
-- publish.sh picks them per format; nothing here names one.
--
-- A row is `<source-path>\0<staged-name>\0`, written to the file at
-- KEYSTONE_FONT_ROWS. NUL, because a path can hold any other byte. publish.sh
-- stages each source under the name given, each name once. A file rather than
-- stdout, because publish.sh runs this as a named build stage and the stage
-- line is itself written to stdout.
--
-- Nothing here judges a declaration. Whether a font declared its terms, whether
-- the declaration is well formed, and whether a file a name points at is there
-- are properties of the entry rather than of a build, so the registry settles
-- them once for every format; for a built-in the image build owns them,
-- against the tree it staged. This pass reads what survived and says where it
-- goes.
--
-- Inputs come from the environment, for `used`: under EPUB this step runs
-- between the expand pass and the main pass, so it has no parsed document
-- metadata. The body font arrives via KEYSTONE_FONTFAMILY, the code font via
-- KEYSTONE_MONOFONT; content font keys via the file at
-- KEYSTONE_FONT_SCAN_OUTPUT (written by font-scan.lua, which ignores family= in
-- code and prose). publish.sh owns these env vars. This keeps the registry the
-- single source of truth for font paths.
--
-- IMPORTANT: This script uses only standard Lua — no pandoc module. publish.sh
-- invokes it via `pandoc lua` (as a convenient Lua interpreter), but busted
-- tests run it with plain `lua` (the interpreter available in ci-tools). Do not
-- add pandoc API calls here; they will break the busted tests.
--
-- Environment (set by publish.sh):
--   KEYSTONE_FONT_ROWS        — path to write the rows to
--   KEYSTONE_FONTFAMILY       — document body font value (empty when unset; used)
--   KEYSTONE_MONOFONT         — document code font value (empty when unset; used)
--   KEYSTONE_FONT_SCAN_OUTPUT — path to the content font keys file (used)
--
-- Usage (production): pandoc lua .pandoc/filters/lib/fonts/paths.lua <every|used> [terms]
-- Usage (test):       lua .pandoc/filters/lib/fonts/paths.lua <every|used> [terms]

-- Bootstrap the loader (pandoc-free) so libs acquire their deps via ks_require
-- exactly as they do inside a filter — fonts.registry ks_requires the errors
-- lib, so it can't be loaded by a bare dofile. filters_dir is the parent of
-- lib/, without a trailing slash (the loader's join expects that).
local filters_dir = arg[0]:match("(.*)/lib/fonts/[^/]*$")
dofile(filters_dir .. "/lib/loader.lua")(filters_dir)
local registry = ks_require("fonts.registry")
local env_io = ks_require("env-io")
local text = ks_require("text")
local collections = ks_require("collections")

local selection, extra = arg[1], arg[2]
if (selection ~= "every" and selection ~= "used") or (extra ~= nil and extra ~= "terms") then
  error("fonts.paths: usage is fonts/paths.lua <every|used> [terms], got " .. table.concat(arg, " "), 0)
end

--- The fonts a book uses, by the registry rule the @font-face rules follow, so
--- every file the EPUB embeds is one its CSS names.
---@return table<string, true>
local function used_fonts()
  local content_keys_path = env_io.require_env("KEYSTONE_FONT_SCAN_OUTPUT")
  local content_refs = {}
  for line in (env_io.read_optional(content_keys_path) or ""):gmatch("[^\n]+") do
    content_refs[text.trim(line)] = true
  end

  -- Unset is a valid state: it resolves to the owned default, as in keystone.lua.
  local fontfamily = registry.resolve_family(env_io.optional_env("KEYSTONE_FONTFAMILY"))
  local monofont = registry.resolve_family(env_io.optional_env("KEYSTONE_MONOFONT"), registry.mono_default)
  return registry.build_used_fonts(fontfamily, monofont, content_refs)
end

--- Every registered font.
---@return table<string, true>
local function every_font()
  local all = {}
  for key in pairs(registry.fonts) do
    all[key] = true
  end
  return all
end

local fonts = selection == "used" and used_fonts() or every_font()
local files_of = selection == "used" and registry.variant_files or registry.font_files
-- Why the terms travel at all, and with which formats, is at
-- https://keystone.knight-owl.dev/errors/missing-font-license/
local with_licenses = extra == "terms"

-- A row per staged file, in sorted key order so the staging, and the EPUB's
-- embed list, is deterministic across runs. A license takes a name derived
-- from its font's, and every variant carries its own copy, so nothing has to
-- work out which text covers which file.
local rows, staged = {}, {}

--- Add a row staging `source` as `name`, unless the name is taken. Two font
--- files never share one — the registry refuses that — so a taken name is a
--- text of a file two entries share, and the first to name it ships.
---@param source string
---@param name string
local function stage(source, name)
  if not staged[name:lower()] then
    staged[name:lower()] = true
    rows[#rows + 1] = source .. "\0" .. name .. "\0"
  end
end

for key in collections.sorted_pairs(fonts) do
  local main = registry.fonts[key].main

  for _, declared in ipairs(files_of(main)) do
    local name = registry.staged_name(main, declared.file)
    stage(main.path .. declared.file, name)
    if with_licenses then
      for _, license in ipairs(registry.license_files(main)) do
        stage(main.path .. license, registry.license_archive_name(name, license))
      end
    end
  end
end

env_io.write_file("KEYSTONE_FONT_ROWS", table.concat(rows))
