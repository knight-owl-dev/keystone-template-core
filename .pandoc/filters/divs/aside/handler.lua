-- Transforms ::: aside blocks into styled callout boxes (tip, warning,
-- note, example). PDF uses tcolorbox; EPUB/HTML uses styled divs.
-- Authors can override accent color, title, and border. The aside shortcut's
-- template hands it a div for the title, then one for the content.
-- See README.md for usage. LaTeX macros loaded from macros.tex.

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")

---@class AsideType  an aside type's entry
---@field color string       its LaTeX color, defined in macros.tex

---@class AsideParts  what every format reads of an aside
---@field type_info AsideType
---@field title kast.Inlines|nil  the type's own when unset; nil for none
---@field content kast.Blocks
---@field color string|nil        the author's `#rrggbb` accent
---@field ruled boolean           whether it draws its rule

-- Each type, by name; style.css colors the EPUB.
local TYPES = {
  tip = { color = "aside-tip" },
  warning = { color = "aside-warning" },
  note = { color = "aside-note" },
  example = { color = "aside-example" },
}

-- Each border an author may name, and whether the box draws its rule; with no
-- border attribute, it does.
local BORDERS = { none = false }

--- Whether an aside with `border` draws its rule.
---@param border string|nil  the `border=` value
---@return boolean
local function draws(border)
  return border == nil or contracts.rendering(BORDERS, border, "aside", "border")
end

-- The types whose English title was warned of, each once a build.
local told = {}

--- The title of an aside with none of its own: its type's, in the book's
--- language; in English, with a warning, for a language with no words here.
---@param aside_type AsideTypeName
---@param report Report
---@param locale Locale
---@return string
local function default_title(aside_type, report, locale)
  local title = locale.words.aside[aside_type]
  if locale.stands_in_for and not told[aside_type] then
    told[aside_type] = true
    report.warn({
      problem = "aside: Keystone has no title for one in lang '" .. locale.stands_in_for .. "'",
      effect = "Every untitled " .. aside_type .. " is titled " .. title .. ".",
      remedy = "Set title on it, or in a shortcut of your own.",
      see = "https://keystone.knight-owl.dev/writing/asides/#title",
    })
  end
  return title
end

--- Mix a hex color 93% toward white for light EPUB backgrounds.
---@param hex string  "#rrggbb" hex color
---@return string  "#rrggbb" lightened color
local function lighten_hex(hex)
  local r = tonumber(hex:sub(2, 3), 16)
  local g = tonumber(hex:sub(4, 5), 16)
  local b = tonumber(hex:sub(6, 7), 16)

  r = math.floor(r + (255 - r) * 0.93 + 0.5)
  g = math.floor(g + (255 - g) * 0.93 + 0.5)
  b = math.floor(b + (255 - b) * 0.93 + 0.5)

  return string.format("#%02x%02x%02x", r, g, b)
end

--- The title the template's div for it holds.
---@param div kast.Div
---@return kast.Inlines|nil  empty for an unset `title=`; nil for one a condition left out
local function title_of(div)
  local title = kast.blocks_to_inlines(div.content)
  -- A condition takes a title's inlines and leaves their paragraph.
  local left_out = #title == 0 and #div.content > 0
  return not left_out and title or nil
end

--- The title and the content the template lays out: a div for each, the title's
--- first, or the content's alone for no title.
---
--- What stands second tells them apart, not the count: an earlier pass may add a
--- raw block after the content's div, when that ends in a held heading.
---@param el kast.Div  an aside Div
---@return kast.Inlines|nil title  empty for an unset `title=`; nil for none
---@return kast.Blocks content
local function laid_out(el)
  local rest = kast.Blocks({}):extend(el.content)
  local title
  if rest[2] and rest[2].t == "Div" then
    title = title_of(table.remove(rest, 1))
  end
  local held = table.remove(rest, 1)
  return title, kast.Blocks({}):extend(held.content):extend(rest)
end

--- What every format reads.
---@param el kast.Div  an aside Div
---@param report Report
---@param locale Locale
---@return AsideParts
local function read(el, report, locale)
  local aside_type = el.attributes["type"]
  local type_info = contracts.rendering(TYPES, aside_type, "aside", "type")

  local title, content = laid_out(el)
  if title and #title == 0 then
    title:insert(kast.Str(default_title(aside_type, report, locale)))
  end

  return {
    type_info = type_info,
    title = title,
    content = content,
    color = el.attributes["color"],
    ruled = draws(el.attributes["border"]),
  }
end

--- PDF: the title, as `\keystoneasidetitle`, and the content in an `asidebox`
--- tcolorbox (both macros.tex), drawn in the type's color or the author's, and
--- ruled on its left unless `border=` clears it.
---@param el kast.Div  an aside Div
---@param report Report
---@param locale Locale
---@return kast.Blocks
local function latex(el, report, locale)
  local aside = read(el, report, locale)

  local blocks = kast.Blocks({})

  if aside.color then
    local hex = aside.color:sub(2)
    blocks:insert(kast.latex.command_block("definecolor", { args = { "aside-user", "HTML", hex } }))
  end

  local color_name = aside.color and "aside-user" or aside.type_info.color

  local box_opts = {}
  if aside.ruled then
    local width, offset = "2pt", "0pt"
    local line = kast.latex.arguments({ width, offset, color_name })
    box_opts[#box_opts + 1] = kast.latex.keyval("borderline west", line)
  end

  if aside.title then
    local line = kast.latex.wrap("keystoneasidetitle", aside.title, { args = { color_name } })
    table.insert(aside.content, 1, kast.Plain(line))
  end
  blocks:extend(kast.latex.env("asidebox", aside.content, { opts = box_opts, args = { color_name } }))
  return blocks
end

--- EPUB/HTML: a wrapper classed `aside aside-<type>` for style.css, holding the
--- title and the content. An author's color goes inline, as the border and the
--- title's color, with a background lightened from it.
---@param el kast.Div  an aside Div
---@param report Report
---@param locale Locale
---@return kast.Div  a Div
local function html(el, report, locale)
  local aside = read(el, report, locale)
  local custom_color = aside.color

  local aside_type = el.attributes["type"]
  local content = {}

  -- Optional title div — uses Plain (not Para) to avoid <p> margin
  -- collapse issues that break EPUB reader pagination
  local title_div = nil
  if aside.title then
    title_div = kast.Div({ kast.Plain(aside.title) }, kast.Attr("", { "aside-title" }))
    content[#content + 1] = title_div
  end

  for _, block in ipairs(aside.content) do
    content[#content + 1] = block
  end

  local classes = { "aside", "aside-" .. aside_type }
  if not aside.ruled then
    classes[#classes + 1] = "aside-no-border"
  end

  local wrapper = kast.Div(content, kast.Attr("", classes))

  if custom_color then
    local bg = lighten_hex(custom_color)
    wrapper.attributes["style"] = kast.css.style({ { "border-left-color", custom_color }, { "background-color", bg } })
    if title_div then
      title_div.attributes["style"] = kast.css.style({ { "color", custom_color } })
    end
  end

  -- Clear consumed attributes
  el.attributes["type"] = nil
  el.attributes["color"] = nil
  el.attributes["border"] = nil

  return wrapper
end

--- DOCX/ODT: the content under the `Aside` paragraph style, the title its bold
--- first paragraph; color and border have no counterpart.
---@param el kast.Div  an aside Div
---@param report Report
---@param locale Locale
---@return kast.Div  a Div
local function docx(el, report, locale)
  local aside = read(el, report, locale)

  -- Title as bold first paragraph, content follows — all in Aside style
  local content = {}
  if aside.title then
    content[#content + 1] = kast.Para({ kast.Strong(aside.title) })
  end

  for _, block in ipairs(aside.content) do
    content[#content + 1] = block
  end

  local wrapper = kast.Div(content, kast.Attr("", {}))
  wrapper.attributes["custom-style"] = "Aside"
  return wrapper
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    docx = docx,
    odt = docx,
  },
  required_attributes = { "type" },
  domain = {
    border = collections.sorted_keys(BORDERS),
    color = "hex-color",
    type = collections.sorted_keys(TYPES),
  },
  traits = {
    encloses = {
      forms = { "div" },
    },
  },
}
