-- part-scan.lua — Tell the build whether the book has parts
--
-- The EPUB's splitting and contents depth are writer flags, and a book in parts
-- needs them a level deeper (settle-parts.lua). publish.sh runs this in the EPUB
-- expand pass, ahead of the pass that takes the flags.
--
-- Environment (set by publish.sh):
--   KEYSTONE_PART_SCAN_OUTPUT — the file written when the book has parts

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local env_io = ks_require("env-io")
local parts = ks_require("parts")

---@param doc kast.Pandoc
local function Pandoc(doc)
  if parts.divides(doc.blocks) then
    env_io.write_file("KEYSTONE_PART_SCAN_OUTPUT", "1\n")
  end
end

return { Pandoc = Pandoc }
