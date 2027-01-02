-- divs-render.lua — Renders each fenced div, span and heading a shortcut expanded through its handler
--
-- Each subdirectory in divs/ represents one handler type. The directory
-- names the handler; its class is ks-<name>, which shortcut expansion writes.
-- Well-known filenames inside each:
--
--   handler.lua   (required) — returns a format-hook table (see below)
--   macros.tex    (optional) — LaTeX preamble injected via header-includes
--   style.css     (optional) — CSS linked via meta.css
--   (loaded only when the target format consumes them — see format-registry.lua)
--
-- Format-hook contract:
--   { div = { latex = fn, epub = fn } }  — format-keyed hook tables
--   { span = { latex = fn, html = fn, default = fn } }
--   { header = { latex = fn } }          — class-routed headings
--   { div = hooks, global = { Figure = { latex = fn, default = fn } } }
--
-- The rest of a handler's table — `required_attributes`, `takes_content`,
-- `domain`, `stage`, `traits` — is its contract, which handlers/contracts.lua
-- reads. This filter runs the render stage; a handler declaring
-- `stage = "resolve"` has already run in divs-resolve.lua. lib/handlers/dispatch.lua
-- discovers and routes for both, and for a trait's filter. For PDF, this filter
-- first readies elements for LaTeX: small capitals, links and subscripts part around
-- a note they can't hold (lib/notes/long.lua), inline code with repeated spaces is
-- set plain (lib/code/spaced.lua), and `encloses` sets held headings
-- (lib/held-headings.lua).
--
-- Adding a new handler: create divs/<name>/ with handler.lua and optional
-- macros.tex / style.css, and front it with a fragment in system-shortcuts/.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader first so this filter and the handlers it
-- loads (into the same Lua state) acquire libs via the global ks_require(...)
-- instead of re-dofile'ing them. The call's side effect is the point — it sets
-- _G.ks_require. See https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)

local build_state = ks_require("build-state")
local dispatch = ks_require("handlers.dispatch")
local format_registry = ks_require("format-registry")
local held_headings = ks_require("held-headings")
local kast = ks_require("ast")
local locale = ks_require("locale")
local long_notes = ks_require("notes.long")
local spaced_code = ks_require("code.spaced")

local DIVS = path.join({ script_dir, "divs" })

-- The format is resolved here, at the top, and handed to the dispatcher.
local FORMAT_KEY = format_registry.resolve_key(FORMAT)
local USES_TEX = format_registry.uses_tex(FORMAT_KEY)

local encloses = dispatch.trait(DIVS, "encloses")

-- What the book's language writes, read from the metadata before any element
-- meets its handler.
---@type Locale
local book_locale

-- What earlier filters worked out, for the handlers to read.
---@type BuildState
local state

--- Read the book's locale from its `lang`, and the build's state.
---@param meta kast.Meta
local function read_book(meta)
  book_locale = locale.of(kast.meta.stringify(meta["lang"]))
  state = build_state.read(meta)
end

-- Positions come off first, so every later pass sees an element as its author
-- wrote it. The passes that ready elements for LaTeX run before the handlers,
-- which replace the elements.
return {
  { Meta = read_book },
  dispatch.clearing_positions(DIVS),
  USES_TEX and long_notes.PARTING or {},
  USES_TEX and spaced_code.SETTING_PLAIN or {},
  USES_TEX and encloses(held_headings.set_enclosed, held_headings.CONTAINERS) or {},
  table.unpack(dispatch.filter(DIVS, "render", FORMAT_KEY, function()
    return book_locale, state
  end)),
}
