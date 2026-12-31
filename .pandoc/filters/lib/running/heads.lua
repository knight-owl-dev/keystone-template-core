-- running/heads.lua — The text the PDF's running header and footer print, and
-- which of it reaches a page.
--
-- Each row prints text set for every page, or for recto and verso alone, the
-- latter taking over the former; a chapter's opening page prints a footer of
-- its own. A key's text is one line, its placeholders filled from the registry
-- its caller builds, and a key showing nothing falls back. Placing
-- the text and settling its citations both read this module's rule, so the
-- two agree on what a page shows. The page number's grammar is
-- running/position.lua's; filling a placeholder, running/substitute.lua's;
-- what one line holds, running/line.lua's.

local kast = ks_require("ast")
local page_position = ks_require("running.position")
local placeholder_substitute = ks_require("running.substitute")
local running_line = ks_require("running.line")

local M = {}

--- The metadata each row prints: on every page, and on recto and verso alone.
M.ROW_TEXT = {
  header = {
    unsuffixed = "header-text",
    recto = "header-text-recto",
    verso = "header-text-verso",
  },
  footer = {
    unsuffixed = "footer-text",
    recto = "footer-text-recto",
    verso = "footer-text-verso",
  },
}

--- A row's text keys, in the order they're read: a fixed one, so what reading
--- them reports comes out alike in every build.
M.PARITIES = { "unsuffixed", "recto", "verso" }

--- The metadata the footer of a chapter's opening page prints, and the
--- column it takes.
M.OPENING_TEXT = "footer-text-opening"
M.OPENING_COLUMN = "footer-text-opening-column"

--- The value every text key accepts to print nothing there, rather than
--- falling back as an unset one does.
M.DISABLED = "disabled"

--- Whether a text value is DISABLED. Recognizing it takes a stringify because
--- it survives substitution as ordinary content.
---@param text_meta any
---@return boolean
function M.is_disabled(text_meta)
  return kast.meta.stringify(text_meta) == M.DISABLED
end

--- Every key the running header and footer print text from.
---@return string[]
function M.text_keys()
  local keys = {}
  for _, row in ipairs({ "header", "footer" }) do
    for _, parity in ipairs(M.PARITIES) do
      keys[#keys + 1] = M.ROW_TEXT[row][parity]
    end
  end
  keys[#keys + 1] = M.OPENING_TEXT
  return keys
end

--- Whether a head key's value asks for nothing: it shows nothing, and holds
--- nothing its line leaves out. A code block or a rule reads as no text, but the
--- author wrote it.
---@param value any
---@return boolean
function M.is_unset(value)
  local _, left = running_line.head_text(value)
  return #left == 0 and kast.meta.shows_nothing(value)
end

--- A head key's text with its placeholders filled, nil when it shows nothing:
--- blank, or filled by placeholders that are themselves blank. A row falls
--- back past nil.
---@param value any  a metadata value
---@param meta kast.Meta
---@param deps table  the placeholder registry, { registry, quiet? }
---@return kast.Inlines|nil
function M.text_of(value, meta, deps)
  if kast.meta.shows_nothing(value) then
    return nil
  end
  local line = running_line.head_text(value)
  local filled = placeholder_substitute.substitute(line, meta, deps)
  if type(filled) == "table" and #filled == 0 then
    return nil
  end
  return filled
end

--- Whether a head key's placeholders are blank and it shows nothing else, only
--- markup around them, and holds nothing its line leaves out, which is reported
--- where the head prints. True only before the handlers render: the LaTeX they
--- write reads as text.
---@param value any  a metadata value
---@param meta kast.Meta
---@param deps table  { registry, quiet? }
---@return boolean
function M.fills_with_nothing(value, meta, deps)
  local text = M.text_of(value, meta, deps)
  local _, left = running_line.head_text(value)
  return text ~= nil and #left == 0 and kast.meta.shows_nothing(text)
end

--- Each text key's text, filled, by key; a key showing nothing is absent.
---@param meta kast.Meta
---@param deps table  { registry, quiet? }
---@return table<string, kast.Inlines>
function M.texts(meta, deps)
  local out = {}
  for _, key in ipairs(M.text_keys()) do
    out[key] = M.text_of(meta[key], meta, deps)
  end
  return out
end

--- The key whose text each parity of `row` prints: its own when set, else
--- the row's unsuffixed one. DISABLED counts as set, so it shadows the
--- unsuffixed text with nothing.
---@param row "header"|"footer"
---@param texts table<string, kast.Inlines>  as M.texts gives them
---@return { recto: string|nil, verso: string|nil }
local function parity_sources(row, texts)
  local keys = M.ROW_TEXT[row]
  --- The key of the text a parity prints.
  ---@param parity "recto"|"verso"
  ---@return string|nil
  local function source(parity)
    if texts[keys[parity]] ~= nil then
      return keys[parity]
    end
    if texts[keys.unsuffixed] ~= nil then
      return keys.unsuffixed
    end
    return nil
  end
  return { recto = source("recto"), verso = source("verso") }
end

--- How a document lays out its running heads and feet: where the page number
--- sits, and whether it is two-sided, as keystone.lua settles both.
---@class PageLayout
---@field pn table       the page number's columns, as running.position parses them
---@field twoside boolean

--- `meta`'s settled page layout.
---@param meta kast.Meta
---@return PageLayout
function M.layout(meta)
  local position = kast.meta.stringify(meta["page-number-position"])
  return {
    pn = page_position.parse(position),
    twoside = kast.meta.stringify(meta["keystone-twoside"]) == "true",
  }
end

--- One parity of a row: the key its text comes from (nil for none), whether
--- the page number takes its center slot, where the text would go, and
--- whether the parity reaches the page at all: verso only in a two-sided
--- document.
---@class ParityPlacement
---@field key string|nil
---@field yields boolean
---@field renders boolean

--- Where each parity of `row` takes its text from, and whether that text
--- prints.
---@param row "header"|"footer"
---@param texts table<string, kast.Inlines>  as M.texts gives them
---@param layout PageLayout
---@return { recto: ParityPlacement, verso: ParityPlacement }
function M.placement(row, texts, layout)
  local sources = parity_sources(row, texts)
  local pn = layout.pn[row]
  return {
    recto = {
      key = sources.recto,
      yields = pn.recto == "center",
      renders = true,
    },
    verso = {
      key = sources.verso,
      yields = pn.verso == "center",
      renders = layout.twoside,
    },
  }
end

--- The text keys whose text reaches a page, as a set: each parity's source
--- where it renders and the page number leaves it room, and the opening
--- footer when set.
---@param texts table<string, kast.Inlines>  as M.texts gives them
---@param layout PageLayout
---@return table<string, true>
function M.printed_text_keys(texts, layout)
  local out = {}
  for _, row in ipairs({ "header", "footer" }) do
    for _, parity in pairs(M.placement(row, texts, layout)) do
      if parity.key and parity.renders and not parity.yields then
        out[parity.key] = true
      end
    end
  end
  -- Which pages open with this footer is the layout include's; set, it counts
  -- as printed, as a class with no chapter opening may still show it.
  if texts[M.OPENING_TEXT] ~= nil then
    out[M.OPENING_TEXT] = true
  end
  return out
end

--- The text keys `meta` asks a page to print, in M.text_keys order: those
--- printed, and one printed but for holding no line, whose row falls back past
--- it.
---@param meta kast.Meta
---@param texts table<string, kast.Inlines>  as M.texts gives them
---@param layout PageLayout
---@return string[]
function M.asked_text_keys(meta, texts, layout)
  ---@type table<string, any>
  local set = {}
  for _, key in ipairs(M.text_keys()) do
    if texts[key] ~= nil or not M.is_unset(meta[key]) then
      set[key] = true
    end
  end
  local printed, asked = M.printed_text_keys(texts, layout), M.printed_text_keys(set, layout)
  local out = {}
  for _, key in ipairs(M.text_keys()) do
    if printed[key] or (asked[key] and texts[key] == nil) then
      out[#out + 1] = key
    end
  end
  return out
end

--- The placeholders the `keys` of `meta` reference, as a set: what the heads
--- printing those keys read.
---@param meta kast.Meta
---@param keys table<string, true>
---@return table<string, true>
function M.referenced(meta, keys)
  local out = {}
  for key in pairs(keys) do
    for name in pairs(placeholder_substitute.names(meta[key])) do
      out[name] = true
    end
  end
  return out
end

return M
