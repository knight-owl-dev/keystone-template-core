-- finalize-ruled-text.lua — Make highlighted, underlined and struck text
-- printable in a PDF
--
-- lib/ruled-text/ does the work. This runs:
--   • after the handlers, since a style moves past the LaTeX they write
--   • after finalize-endnotes, which moves the notes' texts
--   • before finalize-confined, which splits a heading's or a caption's note into
--     a mark and a text, where this needs it whole
--
-- The running heads' text is left as it is: page-furniture.lua fits it after
-- filling its placeholders.
--
-- PDF only: publish.sh runs it for no other format.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local lines = ks_require("ruled-text.lines")
local styles = ks_require("ruled-text.styles")
local running_heads = ks_require("running.heads")

-- The variable Pandoc's LaTeX template loads soul by.
local SOUL = "strikeout"

local head_texts = {}
local styles_text = false

local finding = styles.each(function()
  styles_text = true
end)

--- Takes the running heads' text out of the metadata, ahead of the walks.
---@param meta kast.Meta
---@return kast.Meta
local function set_heads_aside(meta)
  for _, key in ipairs(running_heads.text_keys()) do
    head_texts[key] = meta[key]
    if meta[key] ~= nil then
      kast.meta.walk(meta[key], finding)
    end
    meta[key] = nil
  end
  return meta
end

--- Puts the running heads' text back, and inputs the commands. Pandoc loads soul
--- when it finds such text, and after `drawn` it finds none. An author's own LaTeX
--- may use soul's commands, so this asks for it.
---@param meta kast.Meta
---@return kast.Meta
local function finish(meta)
  for key, text in pairs(head_texts) do
    meta[key] = text
  end
  kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/boxed-text.tex"))
  if styles_text then
    meta[SOUL] = true
    kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/ruled-text.tex"))
  end
  return meta
end

return {
  { Meta = set_heads_aside },
  finding,
  lines.lowered(),
  lines.drawn(),
  { Meta = finish },
}
