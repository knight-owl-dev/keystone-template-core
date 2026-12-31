-- write-media.lua — Write the document's resource store to disk
--
-- The EPUB expand pass hands the main pass Pandoc JSON, which carries no
-- resource store, so the assets a hook stored there would be lost. This filter
-- writes each one under KEYSTONE_MEDIA_DIR and points its images at the file.
-- The store holds nothing else: a local image stays where it is, and the main
-- pass reads it from the project as every format does.
--
-- Environment (set by publish.sh):
--   KEYSTONE_MEDIA_DIR — the directory the stored assets are written under

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)

-- Install the memoized module loader, then acquire KAST. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local collections = ks_require("collections")
local env_io = ks_require("env-io")

--- Write the stored media out, and point each image at its file.
---@param doc kast.Pandoc
---@return kast.Pandoc|nil  nil when nothing was stored
function Pandoc(doc)
  local dir = env_io.require_env("KEYSTONE_MEDIA_DIR")
  local written = collections.set_of(kast.mediabag.write_all(dir))
  if next(written) == nil then
    return nil
  end
  doc.blocks = kast.walk(doc.blocks, {
    Image = function(image)
      if not written[image.src] then
        return nil
      end
      image.src = path.join({ dir, image.src })
      return image
    end,
  })
  return doc
end
