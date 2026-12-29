-- Transforms ::: dialog blocks into stylized dialog lines.
--
-- Style attribute (optional):
--   ::: dialog                       (default — tight, flush-left wrap)
--   ::: {.dialog style=hanging}      (hanging — wrap indented under speech)
--
-- See README.md for full usage. LaTeX macros loaded from macros.tex.

local kast = ks_require("ast")
local collections = ks_require("collections")
local contracts = ks_require("handlers.contracts")

-- Bare command names (no leading backslash) — emitted via kast.latex.command.
local DIALOGLINE_MACRO = {
  default = "dialogline",
  hanging = "dialoglinehang",
}

-- The style an unset one takes.
local DEFAULT = "default"

--- The dialog's style, DEFAULT when none is set.
---@param el kast.Div  a dialog Div
---@return string
local function resolve_style(el)
  local raw = el.attributes["style"]
  if raw == nil then
    return DEFAULT
  end
  contracts.rendering(DIALOGLINE_MACRO, raw, "dialog", "style")
  return raw
end

--- Bullet `bullet`'s line: the inlines of the paragraph it opens with,
--- whatever they hold. A bullet with nothing after it has none: no blocks, or
--- one paragraph with no inlines, as a span conditional markup removed leaves
--- it. One opening with another kind of block is reported, and so are blocks
--- after its paragraph.
---@param blocks kast.Blocks  the bullet's blocks
---@param bullet integer  its number among the dialog's bullets
---@param report Report
---@return kast.Inline[]|nil  the line's inlines; nil when the bullet sets none
local function line_of(blocks, bullet, report)
  local first = blocks[1]
  if first == nil then
    return nil
  end
  if first.t ~= "Plain" and first.t ~= "Para" then
    report.warn({
      problem = "dialog: a bullet does not open with a paragraph",
      offenders = { "bullet " .. bullet },
      effect = "The bullet is left out.",
      remedy = "Write the turn as a plain paragraph after the bullet.",
      see = "https://keystone.knight-owl.dev/errors/dialog-content/#a-bullet-that-does-not-open-with-a-paragraph",
    })
    return nil
  end
  ---@cast first kast.Plain|kast.Para
  if #first.content == 0 and blocks[2] == nil then
    return nil
  end
  if blocks[2] ~= nil then
    report.warn({
      problem = "dialog: a bullet holds more than its paragraph",
      offenders = { "bullet " .. bullet },
      effect = "What follows its paragraph is left out.",
      remedy = "Give each paragraph its own bullet.",
      see = "https://keystone.knight-owl.dev/errors/dialog-content/#a-bullet-that-holds-more-than-its-paragraph",
    })
  end
  return first.content
end

--- The dialog's lines, one per bullet that has one. The first block outside
--- the bullet lists is reported, by the bullet it follows; none of them sets a
--- line.
---@param el kast.Div  a dialog Div
---@param report Report
---@return kast.Inline[][]  a list of inline lists
local function collect_lines(el, report)
  local lines, bullet, outside = {}, 0, false
  for _, block in ipairs(el.content) do
    if block.t == "BulletList" then
      ---@cast block kast.BulletList
      for _, blocks in ipairs(block.content) do
        bullet = bullet + 1
        local line = line_of(blocks, bullet, report)
        if line then
          lines[#lines + 1] = line
        end
      end
    elseif not outside then
      outside = true
      local where = bullet == 0 and "before the first bullet" or "after bullet " .. bullet
      report.warn({
        problem = "dialog: content sits outside its bullets",
        offenders = { where },
        effect = "It is left out.",
        remedy = "Write each turn as a bullet, and put other text outside the dialog.",
        see = "https://keystone.knight-owl.dev/errors/dialog-content/#content-outside-the-bullets",
      })
    end
  end
  return lines
end

--- PDF: each line as the style's `\dialogline` macro (macros.tex), the block
--- fenced by the spacing macros described below; nothing when no line is left.
---@param el kast.Div  a dialog Div
---@param report Report
---@return kast.Block[]|kast.Removed  a list of blocks, or kast.Remove()
local function latex(el, report)
  local macro = DIALOGLINE_MACRO[resolve_style(el)]
  local lines = collect_lines(el, report)
  if #lines == 0 then
    return kast.Remove()
  end
  local blocks = {}

  -- Vertical space before the dialog block so it visibly separates from
  -- preceding prose. Required because Pandoc's \parskip can be 0 (book
  -- mode); the macro adds whatever's needed to reach \medskipamount.
  blocks[#blocks + 1] = kast.latex.command_block("beforedialogblock")

  for _, inlines in ipairs(lines) do
    blocks[#blocks + 1] = kast.Plain(kast.latex.wrap(macro, inlines))
  end

  -- Vertical space after the block — same mode-independent target
  -- (\medskipamount of separation), via a different formula because
  -- \dialogline eats the trailing \parskip. See macros.tex.
  blocks[#blocks + 1] = kast.latex.command_block("afterdialogblock")
  return blocks
end

--- EPUB/HTML/DOCX/ODT: each line a paragraph opening with an em dash, in a
--- `dialog` Div, classed too with a style other than the default. style.css
--- targets `.dialog p` to override the global
--- `p + p { text-indent: var(--ks-indent) }`, which would indent the second
--- line in indent-on mode, and `.dialog.hanging p` for the hanging indent. DOCX
--- and ODT ignore the Div. Nothing when no line is left.
---@param el kast.Div  a dialog Div
---@param report Report
---@return kast.Div|kast.Removed  a Div, or kast.Remove()
local function html(el, report)
  local style = resolve_style(el)
  local lines = collect_lines(el, report)
  if #lines == 0 then
    return kast.Remove()
  end
  local blocks = {}

  for _, inlines in ipairs(lines) do
    local line = kast.List({ kast.Str("\u{2014}"), kast.Space() })
    line:extend(inlines)
    blocks[#blocks + 1] = kast.Para(line)
  end

  local classes = { "dialog" }
  if style ~= DEFAULT then
    table.insert(classes, style)
  end

  return kast.Div(blocks, kast.Attr("", classes))
end

---@type Handler
return {
  stage = "render",
  div = {
    latex = latex,
    html = html,
    epub = html,
    docx = html,
    odt = html,
  },
  domain = { style = collections.sorted_keys(DIALOGLINE_MACRO) },
}
