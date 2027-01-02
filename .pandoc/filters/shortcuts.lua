-- shortcuts.lua — Expand each shortcut use into its handler's element
--
-- The orchestrator over the compiled table publish.sh's compile step wrote:
-- each div, span and heading is checked against the class vocabulary, then
-- expanded. Each stage's module in lib/shortcuts/ owns its rules. Meta carries
-- the build's state the compile handed it onto the metadata, for the filters
-- after (build-state/).
--
-- A comment isn't content, so every one goes first: nothing from here on has to
-- look past one, an empty element is one with nothing in it, and an EPUB, which
-- can hold comments, doesn't show readers the author's notes. A template's went
-- when it was read (shortcuts/templates.lua).
--
-- Environment (set by publish.sh):
--   KEYSTONE_SHORTCUTS_COMPILED — path to the compiled table

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)

local artifact = ks_require("shortcuts.artifact")
local build_state = ks_require("build-state")
local env_io = ks_require("env-io")
local kast = ks_require("ast")

local compiled, state = artifact.load(env_io.require_env("KEYSTONE_SHORTCUTS_COMPILED"))
local vocabulary = ks_require("shortcuts.vocabulary").new(compiled, ks_require("native-classes"))
local expander = ks_require("shortcuts.expand").new(compiled, vocabulary.check)

--- A div checked against the class vocabulary, then expanded if it names a shortcut.
---@param el kast.Div  a Div
---@return kast.Div|nil  a Div; nil when it names none
local function Div(el)
  return expander.element(el, "div")
end

--- A span checked against the class vocabulary, then expanded if it names a shortcut.
---@param el kast.Span  a Span
---@return kast.Span|nil  a Span; nil when it names none
local function Span(el)
  return expander.element(el, "span")
end

--- A heading checked against the class vocabulary, then expanded if it names a shortcut.
---@param el kast.Header  a Header
---@return kast.Header|nil  a Header; nil when it names none
local function Header(el)
  return expander.element(el, "heading")
end

--- The metadata carrying the build's state the compile handed this filter.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta  the document's Meta
local function Meta(meta)
  return build_state.write(meta, state)
end

return {
  kast.dropping_comments(),
  { Meta = Meta, Div = Div, Span = Span, Header = Header },
}
