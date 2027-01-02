-- Inserts explicit vertical whitespace for ::: vspace blocks.
-- Attribute: size (required) — named size, explicit CSS length, or "none".
-- "none" (and any zero length) emits nothing — see is_none.
-- See README.md for usage.

local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")
local kast = ks_require("ast")
local length = ks_require("css-length")

-- Each named size: its length in PDF and EPUB, its paragraph style in DOCX
-- and ODT.
local SIZES = {
  tiny = { length = "0.5em", style = "VspaceTiny" },
  small = { length = "1em", style = "VspaceSmall" },
  medium = { length = "2em", style = "VspaceMedium" },
  large = { length = "4em", style = "VspaceLarge" },
  huge = { length = "8em", style = "VspaceHuge" },
}

-- Ordered thresholds for snapping explicit lengths to named sizes.
-- Midpoints between consecutive em values define bucket boundaries.
local SNAP_THRESHOLDS = {
  { limit = 0.75, name = "tiny" }, -- 0..0.75 → tiny (0.5em)
  { limit = 1.5, name = "small" }, -- 0.75..1.5 → small (1em)
  { limit = 3.0, name = "medium" }, -- 1.5..3.0 → medium (2em)
  { limit = 6.0, name = "large" }, -- 3.0..6.0 → large (4em)
}

-- Sentinel for "emit no block": resolvers return it, format handlers turn it
-- into kast.Remove().
local EMIT_NOTHING = {}

-- The size that names no space.
local NO_SPACE = "none"

-- The names a size takes besides a length: the named sizes and NO_SPACE.
local KEYWORDS = collections.sorted_keys(SIZES)
KEYWORDS[#KEYWORDS + 1] = NO_SPACE
table.sort(KEYWORDS)

--- True when the size denotes zero space: the literal "none", or any length
--- that measures 0 ("0", "0em", …). Catching zero here also keeps it out of
--- the DOCX/ODT snap, which would otherwise round 0 up to the smallest style.
---@param raw string  the `size=` value
---@return boolean
local function is_none(raw)
  return raw == NO_SPACE or length.em(raw) == 0
end

--- Snap an em value to the nearest named size.
---@param em_value number
---@return string  a SIZES key
local function snap_to_named(em_value)
  for _, threshold in ipairs(SNAP_THRESHOLDS) do
    if em_value <= threshold.limit then
      return threshold.name
    end
  end
  return "huge"
end

--- A size's length in em; one the grammar refuses is outside the domain.
---@param raw string  the `size=` value
---@return number
local function em_of(raw)
  local em = length.em(raw)
  if em then
    return em
  end
  contracts.outside("vspace", "size", raw)
  error("unreachable")
end

--- Resolve size for PDF and EPUB: a named size's length, else the length in
--- the form `write` gives it — LaTeX's, or CSS's, which is as written.
---@param el kast.Div                             a vspace Div
---@param write fun(raw: string): string|nil   length.latex or as_css
---@return string|table                        the length, or EMIT_NOTHING
local function resolve_size(el, write)
  local raw = el.attributes["size"]
  if is_none(raw) then
    return EMIT_NOTHING
  end
  if SIZES[raw] then
    return SIZES[raw].length
  end
  local written = write(raw)
  if written then
    return written
  end
  contracts.outside("vspace", "size", raw)
  error("unreachable")
end

--- A length as CSS reads it: as written, one the grammar takes; nil for what
--- isn't a length.
---@param raw string
---@return string|nil
local function as_css(raw)
  return length.parse(raw) and raw
end

--- Resolve size for DOCX/ODT: a named size's style, else the nearest one's.
---@param el kast.Div  a vspace Div
---@return string|table  the paragraph style, or EMIT_NOTHING
local function resolve_style(el)
  local raw = el.attributes["size"]
  if is_none(raw) then
    return EMIT_NOTHING
  end
  if SIZES[raw] then
    return SIZES[raw].style
  end
  return SIZES[snap_to_named(em_of(raw))].style
end

--- PDF: `\vspace*` of the resolved size; the starred form keeps the space at
--- the top of a page, as a title page needs.
---@param el kast.Div  a vspace Div
---@return kast.RawBlock|kast.Removed  a RawBlock, or kast.Remove() for no space
local function latex(el)
  local size = resolve_size(el, length.latex)
  if size == EMIT_NOTHING then
    return kast.Remove()
  end
  return kast.latex.command_block("vspace*", { args = { size } })
end

--- EPUB/HTML: an empty `vspace` div, the size its inline `margin-top`. A
--- native Pandoc Div, so Pandoc handles the HTML serialization.
---@param el kast.Div  a vspace Div
---@return kast.Div|kast.Removed  a Div, or kast.Remove() for no space
local function html(el)
  local size = resolve_size(el, as_css)
  if size == EMIT_NOTHING then
    return kast.Remove()
  end
  ---@cast size string
  local style = kast.css.style({ { "margin-top", size } })
  return kast.Div({}, kast.Attr("", { "vspace" }, { style = style }))
end

--- DOCX/ODT: the div as an empty spacer paragraph under the size's style.
--- DOCX propagates custom-style to Plain and Para, ODT to Para alone, hence
--- `block_fn`.
---@param el kast.Div                             a vspace Div
---@param block_fn fun(content: kast.Inline[]): kast.Block   kast.Plain (DOCX) or kast.Para (ODT)
---@return kast.Div|kast.Removed  the Div, or kast.Remove() for no space
local function styled_spacer(el, block_fn)
  local style = resolve_style(el)
  if style == EMIT_NOTHING then
    return kast.Remove()
  end
  ---@cast style string
  el.content = kast.Blocks({ block_fn({ kast.Str("") }) })
  el.attributes["custom-style"] = style
  el.attributes["size"] = nil
  return el
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    --- DOCX: the spacer in a Plain (see styled_spacer).
    ---@param el kast.Div  a vspace Div
    ---@return kast.Div|kast.Removed  the Div, or kast.Remove()
    docx = function(el)
      return styled_spacer(el, kast.Plain)
    end,
    --- ODT: the spacer in a Para (see styled_spacer).
    ---@param el kast.Div  a vspace Div
    ---@return kast.Div|kast.Removed  the Div, or kast.Remove()
    odt = function(el)
      return styled_spacer(el, kast.Para)
    end,
  },
  required_attributes = { "size" },
  takes_content = false,
  domain = { size = { ["css-length"] = { keywords = KEYWORDS } } },
}
