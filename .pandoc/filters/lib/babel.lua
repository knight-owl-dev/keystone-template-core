-- babel.lua — Keep babel from stopping a PDF on a language the image lacks
--
-- Pandoc lists every language of a document in babel's options, and babel stops
-- on one whose language file isn't installed. It also carries basic data for
-- nearly every language, captions included. The metadata this returns has it use
-- that instead:
--
--   the book's language   the option `provide=*` loads the basic data
--   a passage's language  left off the list, babel loads the basic data when
--                         it reaches the passage
--
-- Pandoc names a few languages as babel doesn't (BABEL_NAMES), and others not at
-- all; the metadata names those itself.
--
-- An installed language stays on the list: its file does more, such as French
-- spacing. lib/locale/ has a file for each installed language, so having a
-- locale is the test.
--
-- It also finds a document's languages a font must be told of, by
-- Locale.fontspec_language.
--
-- cspell:ignore friulan northernsami samin serbianc

local kast = ks_require("ast")
local collections = ks_require("collections")
local locale = ks_require("locale")

local M = {}

---@class FontLanguage  a language a font must be told of
---@field babel string     babel's name for it
---@field fontspec string  fontspec's name for it

-- What a book gets in place of a language babel can't set, and the tag Pandoc
-- gives that name for.
local FALLBACK = "english"
local FALLBACK_TAG = "en"

-- What babel takes for a language it stops on by the name Pandoc gives it.
local BABEL_NAMES = {
  friulan = "friulian",
  samin = "northernsami",
  serbianc = "serbian-cyrillic",
  -- Babel's basic data for Khmer stops it.
  khmer = FALLBACK,
}

--- The `lang` of each passage, without repeats: in the text or in metadata the
--- book prints, a title say.
---@param doc kast.Pandoc
---@return string[]
local function passage_tags(doc)
  local tags, seen = {}, {}
  --- Record the element's `lang`.
  ---@param el kast.Attributed
  local function collect(el)
    local tag = el.attributes["lang"]
    if tag and not seen[tag] then
      seen[tag] = true
      tags[#tags + 1] = tag
    end
  end
  local passages = { Div = collect, Span = collect, Header = collect }
  kast.walk(doc.blocks, passages)
  for _, value in collections.sorted_pairs(doc.meta) do
    kast.meta.walk(value, passages)
  end
  return tags
end

--- The options babel takes for a book in `lang`: the author's, and `provide=*`
--- when the image has no file for the language.
---@param lang string  the book's; empty means English
---@param written kast.MetaValue|nil  the author's `babeloptions`
---@return kast.MetaValue|nil
function M.options(lang, written)
  if locale.has(lang) then
    return written
  end
  local options = {}
  if kast.meta.is_list(written) then
    ---@cast written kast.MetaValue[]
    options = { table.unpack(written) }
  elseif not kast.meta.is_empty(written) then
    options = { written }
  end
  options[#options + 1] = kast.MetaString("provide=*")
  return kast.MetaList(options)
end

--- Babel's name for the book's language where Pandoc's stops the build, and
--- English where Pandoc has no name: with none, babel would take a passage's
--- language for the book's. Nil where Pandoc's name will do.
---@param lang string  the book's; empty means English
---@return kast.MetaValue|nil
function M.main(lang)
  if locale.has(lang) then
    return nil
  end
  local given = kast.latex.babel_name(lang)
  local name = given == "" and FALLBACK or BABEL_NAMES[given]
  return name and kast.MetaString(name)
end

--- Set each passage in the book's language as `main` sets the book. Where Pandoc
--- has no name for the language, its writer leaves the passage in the language
--- around it: a bibliography after a chapter in French took French spacing. An
--- author's own `babel-lang` stands.
---@param doc kast.Pandoc
---@param lang string  the book's; empty means English
function M.match_book(doc, lang)
  if doc.meta["babel-lang"] or kast.latex.babel_name(lang) ~= "" then
    return
  end
  --- Give a passage in the book's language the tag the book falls back on.
  ---@param el kast.Attributed
  ---@return kast.Attributed|nil
  local function set_as_book(el)
    if el.attributes["lang"] == lang then
      el.attributes["lang"] = FALLBACK_TAG
      return el
    end
  end
  doc.blocks = kast.walk(doc.blocks, { Div = set_as_book, Span = set_as_book, Header = set_as_book })
end

--- Babel's names for the passages' languages the image has files for. Pandoc's
--- own list misses some: a heading's, a title's, a line of verse's.
---@param doc kast.Pandoc
---@param lang string  the book's own language
---@return kast.MetaValue
function M.passages(doc, lang)
  local installed = {}
  for _, tag in ipairs(passage_tags(doc)) do
    if locale.has(tag) then
      installed[#installed + 1] = tag
    end
  end
  local names = {}
  for i, name in ipairs(kast.latex.babel_names(installed, lang)) do
    names[i] = kast.MetaString(name)
  end
  return kast.MetaList(names)
end

--- The document's languages a font must be told of, the book's and its
--- passages', each once.
---@param doc kast.Pandoc
---@param lang string  the book's; empty means English
---@return FontLanguage[]
function M.font_languages(doc, lang)
  local tags = passage_tags(doc)
  table.insert(tags, 1, lang)
  local languages, seen = {}, {}
  for _, tag in ipairs(tags) do
    local name = locale.of(tag).fontspec_language
    if name and not seen[name] then
      seen[name] = true
      languages[#languages + 1] = { babel = kast.latex.babel_name(tag), fontspec = name }
    end
  end
  return languages
end

return M
