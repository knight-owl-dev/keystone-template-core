-- divs-resolve.lua — Runs the handlers that decide what content the book holds
--
-- A handler declaring `stage = "resolve"` — ifdef, ifndef — keeps or drops its
-- element's content here, during expansion: after hooks and shortcuts, before
-- anything reads the content as the book's. Citations, fonts and rendering then
-- see the book this format and edition hold. Every other handler renders later,
-- in divs-render.lua; lib/handlers/dispatch.lua discovers and routes for both, and
-- for a trait's filter.
--
-- See https://keystone.knight-owl.dev/engine/handlers/ for the stage contract.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- The loader's side effect is the point: it sets _G.ks_require for the handlers
-- loaded into this Lua state. See https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)

return ks_require("handlers.dispatch").filter(path.join({ script_dir, "divs" }), "resolve")
