-- settle-languages.lua — Settle the languages of a book's passages
--
-- Hyphenates each passage's `lang`, as keystone.lua does the book's, and for a
-- PDF tells babel and the fonts the languages. lib/babel.lua says which
-- languages babel is told, and which the fonts; includes/font-languages.tex,
-- what a font does with one.
--
-- After keystone.lua, which reads the font credits, and citeproc, which writes
-- the bibliography: either can hold a language nothing else does. Before the
-- handlers, which may write a passage out as LaTeX, its `lang` with it.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local babel = ks_require("babel")
local env_io = ks_require("env-io")
local font_registry = ks_require("fonts.registry")
local format_registry = ks_require("format-registry")
local passages = ks_require("language.passages")

local USES_TEX = format_registry.uses_tex(format_registry.resolve_key(FORMAT))

--- Keep babel from stopping the build on a language the image lacks.
---@param doc kast.Pandoc
---@param lang string  the book's
local function tell_babel(doc, lang)
  local meta = doc.meta
  meta["babeloptions"] = babel.options(lang, meta["babeloptions"])
  meta["babel-lang"] = meta["babel-lang"] or babel.main(lang)
  meta["babel-otherlangs"] = meta["babel-otherlangs"] or babel.passages(doc, lang)
end

--- Tell the fonts of the languages that need it, Turkish say.
---@param doc kast.Pandoc
---@param lang string  the book's
local function tell_fonts(doc, lang)
  local languages = babel.font_languages(doc, lang)
  if #languages == 0 then
    return
  end
  -- The fonts keystone.lua settled.
  local family = kast.meta.stringify(doc.meta["keystone-fontfamily"])
  local mono = kast.meta.stringify(doc.meta["keystone-monofont"])
  local staging = env_io.require_env("KEYSTONE_STAGED_FONTS")
  kast.meta.add_header_include(doc.meta, kast.latex.input(".pandoc/includes/font-languages.tex"))
  for _, language in ipairs(languages) do
    kast.meta.add_header_include(doc.meta, font_registry.language_preamble(family, mono, staging, language))
  end
end

---@param doc kast.Pandoc  the Pandoc document
---@return kast.Pandoc
local function settle_languages(doc)
  passages.hyphenate_langs(doc)
  if USES_TEX then
    local lang = kast.meta.stringify(doc.meta["lang"])
    babel.match_book(doc, lang)
    tell_babel(doc, lang)
    tell_fonts(doc, lang)
  end
  return doc
end

return { { Pandoc = settle_languages } }
