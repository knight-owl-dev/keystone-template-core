-- font-scan.lua — Pandoc filter that walks the AST for content font references
--
-- Scans chapter content for Div/Span elements whose handler attribute carries
-- a font family, collecting registry-valid font keys. Writes one key per line
-- to the path in KEYSTONE_FONT_SCAN_OUTPUT. lib/fonts/attributes.lua reads which
-- attributes those are from the build's state, in a pass ahead of the walk. An
-- AST walk correctly ignores font references inside fenced code blocks, inline
-- code, and prose.
--
-- This filter is format-agnostic. publish.sh runs it in the EPUB expand pass,
-- after hooks and shortcuts, because the main pass's --epub-embed-font flags
-- depend on what it finds; formats like PDF don't run it.
--
-- Environment (set by publish.sh):
--   KEYSTONE_FONT_SCAN_OUTPUT — output path for the content font keys file

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)

-- Install the memoized module loader, then acquire libs via ks_require. (No
-- KAST here — this filter constructs no AST; it only reads Div/Span
-- attributes.) See https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)

local registry = ks_require("fonts.registry")
local env_io = ks_require("env-io")
local font_attributes = ks_require("fonts.attributes")
local collections = ks_require("collections")

local used = {}

--- A font family an element names, kept when the registry holds it.
---@param family string  as the element spells it
local function collect_font(family)
  local key = registry.canonical(family)
  if registry.fonts[key] then
    used[key] = true
  end
end

--- Write the collected font keys, sorted, one per line. Runs as the Meta hook,
--- after every Div and Span; with none found, no file is written.
local function write_keys()
  local keys = collections.sorted_keys(used)

  if #keys > 0 then
    env_io.write_file("KEYSTONE_FONT_SCAN_OUTPUT", table.concat(keys, "\n") .. "\n")
  end
end

return font_attributes.passes(collect_font, { Meta = write_keys })
