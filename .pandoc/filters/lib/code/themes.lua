-- code/themes.lua — Discover and resolve code syntax highlighting themes
--
-- Each theme lives in its own subdirectory under filters/code-themes/.
-- A directory is recognized as a theme when it contains style.css (the
-- discovery probe, parallel to handler.lua in divs/).
--
-- Environment (set by publish.sh):
--   KEYSTONE_CSS_CODE_THEME — path for the generated code theme CSS stylesheet
--   KEYSTONE_CODE_THEME     — resolved code theme name
--
-- Public API:
--   registry.resolve()  — discover, validate, read style files
--   registry.inject()   — resolve + inject LaTeX/CSS into Pandoc metadata

-- KAST is acquired here as a global platform facility (like pandoc itself);
-- the genuinely caller-owned collaborators — list_directory, path_join, env_io
-- — stay injected via the `deps` table so they remain swappable per call site
-- (and per test). Same split, and same reasoning, as running/substitute.lua.
local kast = ks_require("ast")
local errors = ks_require("errors")

local registry = {}

--- The names of the themes that exist, sorted: each has a style.css.
---@param themes_dir string
---@param deps table  { list_directory = fn, path_join = fn }
---@return string[]
local function discover(themes_dir, deps)
  local entries = deps.list_directory(themes_dir)
  table.sort(entries)

  local themes = {}
  for _, entry in ipairs(entries) do
    local probe_path = deps.path_join({ themes_dir, entry, "style.css" })
    local probe = io.open(probe_path, "r")
    if probe then
      probe:close()
      table.insert(themes, entry)
    end
  end

  return themes
end

--- Resolve a theme by name. Probes the specific theme directory,
--- reads its style files, and hands the LaTeX content to the macro that sets
--- it. Only discovers other themes for the error message
--- when the requested theme is missing.
---
---@param themes_dir string    Path to the code-themes/ directory
---@param theme_name string    Theme name (e.g. "tango", "espresso")
---@param deps table           { list_directory = fn, path_join = fn, env_io = env-io }
---@return table               { tex = string, css = string }
function registry.resolve(themes_dir, theme_name, deps)
  local theme_dir = deps.path_join({ themes_dir, theme_name })
  local probe = io.open(deps.path_join({ theme_dir, "style.css" }), "r")

  -- resolve_metadata refuses an unknown name before any stage runs; this
  -- guards a caller that never went through it.
  if probe then
    probe:close()
  else
    local available = discover(themes_dir, deps)
    errors.fatal({
      problem = "unknown code-theme '" .. theme_name .. "'",
      choices = available,
      code = "KC019",
    })
  end

  local css = deps.env_io.read_file(deps.path_join({ theme_dir, "style.css" }))
  local tex = deps.env_io.read_file(deps.path_join({ theme_dir, "style.tex" }))

  -- The macro sets the colors once Pandoc's own are in: base-style.tex.
  local themed = kast.latex.command("keystonecodetheme", { args = { tex } })
  return { tex = themed, css = css }
end

--- Resolve the code theme and inject its styles into Pandoc metadata.
--- LaTeX goes into header-includes (all formats); CSS is written to the
--- KEYSTONE_CSS_CODE_THEME path and appended to meta.css (CSS formats only).
---
---@param meta kast.Meta           Pandoc Meta object
---@param inject_css boolean   Whether the format uses CSS (from format-registry)
---@param themes_dir string    Path to the code-themes/ directory
---@param deps table           { list_directory, path_join, env_io }
function registry.inject(meta, inject_css, themes_dir, deps)
  local theme_name = deps.env_io.require_env("KEYSTONE_CODE_THEME")
  local result = registry.resolve(themes_dir, theme_name, deps)

  kast.meta.add_header_include(meta, result.tex)

  if inject_css then
    local css_path = deps.env_io.write_file("KEYSTONE_CSS_CODE_THEME", result.css)
    kast.meta.add_css(meta, css_path)
  end
end

return registry
