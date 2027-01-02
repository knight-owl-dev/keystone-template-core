-- settle-bibliography.lua — Settle what citeproc wrote
--
-- The language: citeproc writes the bibliography in the book's language, but
-- puts it under the last heading, whose section may be in another. Its div gets
-- the book's `lang`, unless the author gave it one.
--
-- The ordinals: citeproc writes a French edition as `2ᵉ` and an issue as
-- `nᵒ 3`, in Unicode's raised letters, which few fonts carry: the default one
-- drops them from a PDF. Each becomes its plain letter, superscript, one the
-- author typed included.
--
-- Right after citeproc, and only where it runs.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire KAST.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")

local book_lang

---@param meta kast.Meta
local function read_language(meta)
  book_lang = kast.meta.stringify(meta["lang"])
end

--- The bibliography in the book's language; every other div as it was.
---@param div kast.Div
---@return kast.Div|nil
local function set_language(div)
  if div.identifier ~= kast.cite.REFS or div.attributes["lang"] then
    return nil
  end
  div.attributes["lang"] = book_lang
  return div
end

-- Every raised letter in citeproc's locales, all in French's: 1ʳᵉ, 2ᵉ, nᵒ 3,
-- nᵒˢ 3-4. The ª and º of Italian, Spanish and Portuguese are in every font.
local RAISED = {
  ["ʳ"] = "r",
  ["ᵉ"] = "e",
  ["ᵒ"] = "o",
  ["ˢ"] = "s",
}

--- `text` as runs of raised letters, given plain, and of the rest.
---@param text string
---@return { text: string, raised: boolean }[]
local function runs_of(text)
  local runs = {}
  for _, code in utf8.codes(text) do
    local char = utf8.char(code)
    local plain = RAISED[char]
    local last = runs[#runs]
    if last and last.raised == (plain ~= nil) then
      last.text = last.text .. (plain or char)
    else
      runs[#runs + 1] = { text = plain or char, raised = plain ~= nil }
    end
  end
  return runs
end

--- A word with its raised letters superscript; nil for one with none.
---@param word kast.Str
---@return kast.Inline[]|nil
local function set_ordinal(word)
  local inlines, found = {}, false
  for i, run in ipairs(runs_of(word.text)) do
    found = found or run.raised
    local str = kast.Str(run.text)
    inlines[i] = run.raised and kast.Superscript({ str }) or str
  end
  return found and inlines or nil
end

return {
  { Meta = read_language },
  { Div = set_language, Str = set_ordinal },
}
