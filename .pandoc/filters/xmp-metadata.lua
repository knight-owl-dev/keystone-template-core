-- xmp-metadata.lua — Conditionally load hyperxmp for PDF builds
--
-- hyperxmp writes a full XMP packet alongside the legacy PDF Info dict
-- (UTF-16 conversion, color profiles, etc.) and adds ~0.5–2s to every
-- xelatex pass.
--
-- This filter gates that cost behind a metadata key:
--
--   xmp-metadata: auto      (default) — embed XMP + Info dict
--   xmp-metadata: disabled            — Info dict only (faster)
--
-- Wired into publish.sh's PDF branch only — non-PDF formats never see
-- this filter. Blank values are treated as auto.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire KAST. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local errors = ks_require("errors")

--- Load the XMP metadata's LaTeX unless `xmp-metadata` disables it.
---@param meta kast.Meta
---@return kast.Meta
function Meta(meta)
  local val = kast.meta.stringify(meta["xmp-metadata"])
  if val == "" then
    val = "auto"
  end

  if val == "auto" then
    kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/xmp-metadata.tex"))
  elseif val ~= "disabled" then
    errors.fatal({
      problem = "xmp-metadata must be 'auto' or 'disabled', got: " .. val,
      code = "KC019",
    })
  end

  return meta
end
