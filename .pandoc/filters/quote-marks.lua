-- quote-marks.lua — Set quotes in the marks of the book's language
--
-- Pandoc writes a quote typed with straight marks, "so" or 'so', in English
-- ones, whatever the book's `lang`; citeproc writes the bibliography's in the
-- language's own. This gives the text the bibliography's: „so“ in German. A
-- passage in another language takes the book's marks too.
--
-- In a PDF it also puts a thin space between the marks of two quotes that touch,
-- as in "'so' it said". Pandoc's LaTeX writer would, but only between two that are
-- still quotes, and a style may turn one into text.
--
-- After citeproc, which moves punctuation around a quote only while it is one,
-- and before the handlers, which may write a quote out as raw markup. A mark
-- the author typed as itself is text, and stays.
--
-- lib/locale/ holds each language's marks.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local locale = ks_require("locale")
local format_registry = ks_require("format-registry")

local PARTS_QUOTES = format_registry.uses_tex(format_registry.resolve_key(FORMAT))
local THIN_SPACE = "\u{202F}"

---@type LocaleQuotes
local book_quotes

--- Read the marks of the book's `lang`, ahead of the quotes.
---@param meta kast.Meta
local function read_marks(meta)
  book_quotes = locale.of(kast.meta.stringify(meta["lang"])).quotes
end

--- A quote as its text between the book's marks. One whose marks are Pandoc's
--- own stays a quote.
---@param quote kast.Quoted
---@return kast.Inlines|nil
local function set_marks(quote)
  local level = quote.quotetype == "DoubleQuote" and "outer" or "inner"
  local open, close = table.unpack(book_quotes[level])
  local written_open, written_close = kast.quote_marks(quote)
  if open == written_open and close == written_close then
    return nil
  end
  return kast.quote_as_text(quote, open, close)
end

--- A quote with a thin space beside each quote that touches its marks.
---@param quote kast.Quoted
---@return kast.Quoted
local function parted(quote)
  local content = quote.content
  local first, last = content[1], content[#content]
  if last and last.t == "Quoted" then
    table.insert(content, kast.Str(THIN_SPACE))
  end
  if first and first.t == "Quoted" then
    table.insert(content, 1, kast.Str(THIN_SPACE))
  end
  return quote
end

--- The book's text with its quotes parted. The metadata keeps its quotes as they
--- are: a thin space in the title stops a PDF (jgm/pandoc#12302).
---@param doc kast.Pandoc
---@return kast.Pandoc
local function part_quotes(doc)
  doc.blocks = kast.walk(doc.blocks, { Quoted = parted })
  return doc
end

return {
  { Meta = read_marks },
  { Quoted = set_marks },
  { Pandoc = PARTS_QUOTES and part_quotes or nil },
}
