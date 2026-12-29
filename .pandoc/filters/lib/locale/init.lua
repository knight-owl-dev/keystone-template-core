-- locale/init.lua — What a book's language writes for itself
--
-- Each language is a file beside this one, returning a Locale: data alone. This
-- lib picks the one a `lang` names and answers from it. A new language is its
-- file, a line in LANGUAGES, and the image's babel and hyphenation packages.
--
-- It reads no metadata and warns of nothing: a caller passes the book's `lang`,
-- and the locale says when it is English standing in for it.
--
-- cspell:ignore Bokmål Dezember

local kast = ks_require("ast")
local text = ks_require("text")

local M = {}

---@class LocaleRegion  the fields a region writes its own way, each replacing the language's whole
---@field months? string[]
---@field date? string
---@field days? table<integer, string>
---@field quotes? LocaleQuotes
---@field words? LocaleWords
---@field part_numbers? string[]
---@field letters? LocaleLetters

---@class LocaleQuotes  the marks around a quote, each pair opening then closing
---@field outer string[]  for one typed with double quotes
---@field inner string[]  for one typed with single quotes

---@alias AsideTypeName "tip"|"warning"|"note"|"example"

---@class LocaleWords  what Keystone writes, by what prints it
---@field contents string                       the title of the table of contents, where Keystone sets it
---@field notes string                          the heading of the collected endnotes
---@field page string                           one page a running head names, over {pages}
---@field pages string                          a range of them, likewise
---@field part string                           a part's label, over {number}
---@field aside table<AsideTypeName, string>  the title of an aside with none of its own

---@class LocaleLetters  the letters a sequence is lettered in, in order and separated by spaces
---@field upper string
---@field lower string

---@class Locale  what one language writes
---@field months string[]                       the twelve months, inflected as a date takes them
---@field date string                           a date's pattern, over {day}, {month} and {year}
---@field days? table<integer, string>          the days written other than as a bare number
---@field quotes LocaleQuotes                   as citeproc prints them in a bibliography, but for uk's inner pair
---@field words LocaleWords
---@field part_numbers? string[]                the first parts' numbers, where they aren't roman
---@field letters? LocaleLetters                for an alphabet that isn't Latin
---@field fontspec_language? string             fontspec's name for it, where a font must be told the language to draw its letters right
---@field regions? table<string, LocaleRegion>  by ISO 3166 code, in capitals
---@field stands_in_for? string                 the `lang` with no file, when this is English in its place; M.of sets it

---@class LocaleDay  a day, as os.date("*t") gives it
---@field year integer
---@field month integer
---@field day integer

local FALLBACK = "en"

-- The file each language is in, by its BCP 47 code. `no` names no written
-- standard; Pandoc and babel read it as Bokmål too.
local LANGUAGES = {
  cs = "cs",
  da = "da",
  de = "de",
  en = "en",
  es = "es",
  eu = "eu",
  fi = "fi",
  fr = "fr",
  hu = "hu",
  it = "it",
  nb = "nb",
  nl = "nl",
  nn = "nn",
  no = "nb",
  pl = "pl",
  pt = "pt",
  ru = "ru",
  sv = "sv",
  tr = "tr",
  uk = "uk",
}

--- The language and region a tag names. A script or variant between or after
--- them changes nothing written here.
---@param tag string  a BCP 47 tag, `pt-BR` say
---@return string language  in lower case; empty for an empty tag
---@return string|nil region  in capitals
local function parts(tag)
  local language, rest = tag:match("^(%a*)(.*)$")
  local region = (rest .. "-"):match("%-(%a%a)%-")
  return language:lower(), region and region:upper()
end

--- `language` with the fields `region` writes its own way.
---@param language Locale
---@param region LocaleRegion|nil
---@return Locale
local function regional(language, region)
  local out = {}
  for _, fields in ipairs({ language, region or {} }) do
    for field, value in pairs(fields) do
      out[field] = value
    end
  end
  return out
end

--- Whether the language `tag` names has a file; an empty tag means English.
---@param tag string
---@return boolean
function M.has(tag)
  return tag == "" or LANGUAGES[(parts(tag))] ~= nil
end

--- The locale a `lang` names: its region's, else its language's, else English.
---@param tag string  the book's `lang`; empty means English
---@return Locale
function M.of(tag)
  local code, region = parts(tag)
  local file = LANGUAGES[code]
  ---@type Locale
  local language = ks_require("locale." .. (file or FALLBACK))
  local regions = file and language.regions or {}
  local book = regional(language, regions[region])
  if not M.has(tag) then
    book.stands_in_for = tag
  end
  return book
end

-- The quotation marks of every language, and the straight ones. Built from the
-- language files on first use.
local quotation_marks

--- Add the opening and closing marks of `quotes` to `marks`.
---@param marks table<string, true>
---@param quotes LocaleQuotes|nil
local function add_marks(marks, quotes)
  for _, pair in pairs(quotes or {}) do
    for _, mark in ipairs(pair) do
      marks[text.first_char(mark) or mark] = true
    end
  end
end

--- Whether `s` opens with a quotation mark. Any language's counts, since an
--- author may type marks other than the book's.
---@param s string
---@return boolean
function M.opens_with_quotation_mark(s)
  if quotation_marks == nil then
    quotation_marks = { ['"'] = true, ["'"] = true }
    for _, file in pairs(LANGUAGES) do
      ---@type Locale
      local language = ks_require("locale." .. file)
      add_marks(quotation_marks, language.quotes)
      for _, region in pairs(language.regions or {}) do
        add_marks(quotation_marks, region.quotes)
      end
    end
  end
  return quotation_marks[text.first_char(s) or s] == true
end

--- `day` written out: "23. Dezember 2026".
---@param locale Locale
---@param day LocaleDay
---@return string
function M.date(locale, day)
  local fields = {
    day = (locale.days or {})[day.day] or tostring(day.day),
    month = locale.months[day.month],
    year = tostring(day.year),
  }
  return (locale.date:gsub("{(%a+)}", fields))
end

--- The label of the book's `number`th part, as babel writes it in a PDF:
--- "Part II". English standing in for a language prints the number alone.
---@param locale Locale
---@param number integer
---@return string
function M.part(locale, number)
  local numeral = (locale.part_numbers or {})[number] or kast.roman(number)
  if locale.stands_in_for then
    return numeral
  end
  return (locale.words.part:gsub("{number}", numeral))
end

--- What a running head writes around the pages it names: "pages " and "". English
--- standing in for a language writes nothing.
---@param locale Locale
---@param pattern "page"|"pages"  for one page, or for a range
---@return string before
---@return string after
function M.around_pages(locale, pattern)
  if locale.stands_in_for then
    return "", ""
  end
  local before, after = locale.words[pattern]:match("^(.*){pages}(.*)$")
  return before, after
end

return M
