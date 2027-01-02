-- positions.lua — Give each element its position in the manuscript
--
-- Pandoc's Markdown reader keeps no positions. The lint does: it reads the
-- manuscript as Pandoc does, and writes its tree as Pandoc's JSON with each
-- element's position in an attribute (lib/citation/). When only the positions
-- differ between the two trees, this filter replaces the book's blocks with the
-- lint's.
--
-- When anything else differs, or the lint's tree can't be read, the book stays as
-- Pandoc read it, and its diagnostics name no line.
--
-- It runs first, while the tree is still as Pandoc read it, and only when the lint
-- wrote a tree.
--
-- Environment (set by publish.sh):
--   KEYSTONE_LINTED_TREE — the tree the lint wrote

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local citation = ks_require("citation")
local env_io = ks_require("env-io")
local kast = ks_require("ast")

--- The blocks of the tree the lint wrote; nil when they can't be read.
---@return kast.Blocks|nil
local function linted()
  local encoded = env_io.read_optional(env_io.require_env("KEYSTONE_LINTED_TREE"))
  local read, tree = pcall(kast.read, encoded or "", "json")
  return read and tree.blocks or nil
end

---@param doc kast.Pandoc
---@return kast.Pandoc|nil  nil to keep the book as Pandoc read it
local function Pandoc(doc)
  local blocks = linted()
  if blocks and citation.without_positions(blocks) == doc.blocks then
    doc.blocks = blocks
    return doc
  end
end

return { { Pandoc = Pandoc } }
