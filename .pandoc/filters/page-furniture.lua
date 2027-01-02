-- page-furniture.lua — Compose running header/footer slot content and the draft watermark
--
-- Runs after shortcuts → keystone → divs in the pipeline.
-- Takes each running-head text key filled from lib/running/heads.lua, which
-- resolves `{title}`, `{chapter}`, `{page}` and the other registry tokens,
-- then emits the per-slot content macros into header-includes. Whatever
-- carries a default — `page-number-position`, the opening-page pair —
-- arrives settled from keystone.lua, so this filter holds none of its own;
-- for the running text keys blank simply means no content:
--
--   \keystoneheader<slot>         body-page running header
--   \keystonefooter<slot>         body-page running footer
--   \keystoneopeningfooter<slot>  opening-page footer
--
-- where <slot> is a column letter (L, C, R) followed by a parity letter
-- (O = odd = recto, E = even = verso). The corresponding LaTeX include
-- (page-layout-fancyhdr.tex, page-layout-scrlayer.tex) wires those
-- macros into the layout package's native parity slots — fancyhdr's
-- [LO]/[LE] etc., or scrlayer-scrpage's \lohead/\lehead etc.
--
-- The opening-page family covers chapter starts, the table of contents,
-- the index, and part titles — the pages that render with no running
-- header and no rule. Its source key is `footer-text-opening`, which
-- `disabled` empties; the column it occupies arrives in
-- `footer-text-opening-column`, already resolved, so placing it needs no
-- knowledge of whether the author named that column or the folio did.
-- The include owns which transitions select the opening page style,
-- under one invariant: the title page is not one of them and stays bare.
--
-- Composition lives here, not in the includes — they only map the
-- resulting macros to their package's native slots. Which text each parity
-- prints, and where the page number takes it, are lib/running/heads.lua's;
-- the registry it fills placeholders from is the caller's, marks folded in
-- (lib/marks/declarations.lua).
--
-- ATTENTION! This filter MUST remain package-agnostic.
--
-- Every macro this filter emits must be package-neutral — no
-- \fancyhead, \fancyfoot, \fancypagestyle, \pagestyle, \scrlayer*,
-- \automark, \pagemark, or any other package-specific macro. Those
-- are the include's job. The contract is that any LaTeX layout
-- package (fancyhdr, scrlayer-scrpage, titleps, …) can supply its
-- own include that consumes these \keystone* macros and produces
-- correct output without changing this filter. Today the output is
-- the slot-content \newcommand definitions, running-line.tex and
-- running-marks.tex, the package-agnostic \keystoneheaderrule invocation
-- (each include defines what that name expands to for its package), and the
-- kernel's \markboth/\markright. That mix is fine: the invariant is
-- package-neutrality itself. Adding a fancyhdr-specific (or
-- scr-specific) command here breaks the contract and forces the filter
-- to know about every supported package.
--
-- Single-sided documents: under report / article (and any document
-- with classoption: oneside), LaTeX's page-style dispatch only ever
-- selects the recto (odd-page) macros. The verso macros are defined
-- but unused, and composing them anyway costs nothing — so slot
-- composition stays parity-symmetric, and authors who flip
-- classoption: twoside on an article get correct verso output without
-- any infrastructure change.
--
-- The one place sidedness is consulted is the center-slot conflict
-- warning, which reports text losing its slot to the page number. On a
-- verso that will never render there is no loss to report, and saying
-- otherwise fails a strict build over nothing. `keystone-twoside`
-- carries the answer, settled by keystone.lua from the target's
-- declaration and any classoption override.
--
-- Running after the handler and shortcut filters is intentional: shortcuts
-- (shortcuts.lua) have expanded metadata Spans and handlers (ks-font, ks-align
-- via divs-render.lua) have dispatched them before this filter renders the
-- inlines to LaTeX. By the time Meta() runs here, the inline tree is pure
-- Pandoc primitives plus format-specific RawInlines. A slot leaves out any
-- note, which would print on every page the slot reaches.
--
-- It also writes the running-head marks an unnumbered heading's starred
-- sectioning command skips. Running after divs-render.lua, it sees each
-- heading as the handlers left it.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire KAST. See
-- https://keystone.knight-owl.dev/engine/kast/
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local errors = ks_require("errors")

local format_registry = ks_require("format-registry")
local page_position = ks_require("running.position")
local running_heads = ks_require("running.heads")
local running_line = ks_require("running.line")
local placeholder_registry = ks_require("running.placeholders")
local marks = ks_require("marks.declarations")
local mark_setting = ks_require("marks.setting")
local env_io = ks_require("env-io")
local capitals = ks_require("running.capitals")
local ruled_lines = ks_require("ruled-text.lines")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)

local COL_LETTER = { left = "L", center = "C", right = "R" }
local PAGE_NUMBER = kast.latex.command("thepage")
local SLOT_SUFFIXES = { "LO", "LE", "CO", "CE", "RO", "RE" }

--- A row with nothing in its slots. Rows all compose into the same grid, so it
--- is derived from SLOT_SUFFIXES rather than respelled per row.
---@return table<string, string>
local function empty_slots()
  local slots = {}
  for _, suffix in ipairs(SLOT_SUFFIXES) do
    slots[suffix] = ""
  end
  return slots
end

-- Whether a head or foot sets text in capitals, which compose_heads() finds.
local heads_in_capitals = false

--- Text as a slot sets it, on one line: `\keystoneline`, whose reasons are
--- running-line.tex's.
---@param inlines kast.Inlines|nil
---@return string latex  "" for no text
local function slot_text(inlines)
  local rendered = kast.latex.running_text(inlines)
  return rendered == "" and "" or kast.latex.command("keystoneline", { args = { rendered } })
end

-- Place inline text into the center slot for one parity, as its placement
-- says. When the page number takes the center the text yields, with a WARN
-- (via the errors lib) where the parity reaches paper: a one-sided document
-- selects only the recto macros, so a verso conflict there costs nothing, and
-- warning of it would fail a strict build over a loss that can't happen.
--
-- text_meta is either nil (substitution normalized every blank case to nil)
-- or a non-empty inline list.
---@param slots table<string, string>
---@param slot_key string
---@param row_name string
---@param parity_name string
---@param text_meta kast.Inlines|nil
---@param placement ParityPlacement
local function place_text(slots, slot_key, row_name, parity_name, text_meta, placement)
  if text_meta == nil or running_heads.is_disabled(text_meta) then
    return
  end
  if placement.yields then
    if placement.renders then
      errors.warn({
        problem = string.format(
          "page-number-position occupies %s:center on %s; %s-text suppressed on %s",
          row_name,
          parity_name,
          row_name,
          parity_name
        ),
        code = "KC044",
      })
    end
    return
  end
  slots[slot_key] = slot_text(text_meta)
end

--- Compose the six per-parity slot strings (LO, LE, CO, CE, RO, RE) for
--- one row: the page number in its columns, and each parity's text where
--- running_heads.placement puts it. `texts` holds each key's substituted text.
---@param row_name "header"|"footer"
---@param texts table<string, kast.Inlines>
---@param placement { recto: ParityPlacement, verso: ParityPlacement }
---@param pn { recto: string|nil, verso: string|nil }  the column its page number is in
---@return table<string, string>
local function compose_row(row_name, texts, placement, pn)
  local slots = empty_slots()

  if pn.recto then
    slots[COL_LETTER[pn.recto] .. "O"] = PAGE_NUMBER
  end
  if pn.verso then
    slots[COL_LETTER[pn.verso] .. "E"] = PAGE_NUMBER
  end

  place_text(slots, "CO", row_name, "recto", texts[placement.recto.key], placement.recto)
  place_text(slots, "CE", row_name, "verso", texts[placement.verso.key], placement.verso)

  return slots
end

--- Emit one RawBlock holding every \newcommand definition. One block keeps the
--- header-includes payload tidy and atomic. Each slot map holds already-rendered
--- LaTeX, "" for a slot that carries nothing.
---@param meta kast.Meta
---@param header_slots table<string, string>
---@param footer_slots table<string, string>
---@param opening_slots table<string, string>
local function emit_macros(meta, header_slots, footer_slots, opening_slots)
  local lines = {}
  for _, suffix in ipairs(SLOT_SUFFIXES) do
    table.insert(lines, kast.latex.newcommand("keystoneheader" .. suffix, header_slots[suffix]))
    table.insert(lines, kast.latex.newcommand("keystonefooter" .. suffix, footer_slots[suffix]))
    table.insert(lines, kast.latex.newcommand("keystoneopeningfooter" .. suffix, opening_slots[suffix]))
  end
  table.sort(lines) -- deterministic order for tests and diffs
  kast.meta.add_header_include(meta, kast.latex.lines(lines))
end

--- Opt the running-header rule on when the author enabled it. The rule is
--- off by default in both page-layout includes; each include defines
--- \keystoneheaderrule to re-enable it through its own package API
--- (fancyhdr's \headrulewidth, scrlayer's headsepline). We only invoke the
--- neutral macro — resolution lives in publish.sh (KEYSTONE_HEADER_RULE),
--- and the include owns the package-specific body, keeping this filter
--- package-agnostic. PDF-only by construction: Meta() returns early for
--- non-TeX formats before this runs.
---@param meta kast.Meta
local function emit_header_rule(meta)
  if env_io.optional_env("KEYSTONE_HEADER_RULE") ~= "1" then
    return
  end
  kast.meta.add_header_include(meta, kast.latex.command("keystoneheaderrule"))
end

--- An unnumbered heading with the mark its command skips.
---
--- Pandoc renders `# Title {.unnumbered}` as `\chapter*{Title}` and
--- `## Title {.unnumbered}` as `\section*{Title}`. The starred sectioning
--- commands never call `\chaptermark`/`\sectionmark`, so `\leftmark` and
--- `\rightmark` never update — the running header freezes on whatever last set
--- them, `\tableofcontents`'s `\@mkboth{Contents}{Contents}`, and a book built
--- from `{.unnumbered}` headings shows "Contents" on every body page.
---
--- The marks the starred forms skip are restored, a chapter's at level 1 and a
--- section's at level 2, as lib/marks/setting.lua writes them. The standard and
--- KOMA classes carry no marks below the section level, and a numbered heading
--- marks itself.
---
--- The mark follows the heading so it lands after `\chapter*`'s
--- `\cleardoublepage`: set on the bare opening page, it carries to the body
--- pages via TeX's `\topmark`, as a numbered chapter's mark does.
--- `\markboth`/`\markright` are kernel primitives that fancyhdr and
--- scrlayer-scrpage both read through `\leftmark`/`\rightmark`, and the title
--- is raw-case, display casing being the layout include's concern.
---@param el kast.Header
---@return kast.Block[]|nil  nil for a deeper heading, which sets no mark
local function unnumbered_marks(el)
  local title = kast.line(el.content)
  if el.level == 1 then
    return { el, mark_setting.chapter(title) }
  elseif el.level == 2 then
    return { el, mark_setting.section(title) }
  end
end

--- Warn of what the text of each of `keys` holds that its line leaves out.
---@param meta kast.Meta
---@param keys string[]
local function report_left_out(meta, keys)
  for _, key in ipairs(keys) do
    local _, left = running_line.head_text(meta[key])
    local warning = running_line.warning(key, left)
    if warning then
      errors.warn(warning)
    end
  end
end

--- The running header and footer: each slot's text, the opening-page footer,
--- the head rule and the mark classes, into header-includes.
---@param meta kast.Meta  the document's Meta
local function compose_heads(meta)
  local layout = running_heads.layout(meta)

  -- Fold the author-declared marks (KEYSTONE_MARKS) into the placeholder
  -- registry and collect their \NewMarkClass preamble (emitted below).
  local registry, mark_classes = marks.declared(placeholder_registry)
  -- Each key filled once, so `compose_row` never sees a placeholder.
  local texts = running_heads.texts(meta, { registry = registry })
  report_left_out(meta, running_heads.asked_text_keys(meta, texts, layout))
  for key, text in pairs(texts) do
    texts[key] = ruled_lines.fitted(text)
    heads_in_capitals = heads_in_capitals or capitals.used_in(text)
  end
  -- The class puts the contents' title in a mark itself.
  local contents = heads_in_capitals and kast.meta.line(meta["toc-title"], { images = true })
  if contents then
    meta["toc-title"] = capitals.marked(contents)
  end

  --- A row's slots, composed from the text it prints.
  ---@param row "header"|"footer"
  ---@return table<string, string>
  local function row_slots(row)
    local placement = running_heads.placement(row, texts, layout)
    return compose_row(row, texts, placement, layout.pn[row])
  end
  local header_slots = row_slots("header")
  local footer_slots = row_slots("footer")

  -- The opening-page footer skips compose_row: it holds one piece of content
  -- with no page number to collide with, so it needs the column's parity split
  -- but none of the row's precedence rules. The same rendering fills both
  -- parities — a page is one or the other, never both — and a value that
  -- substitutes away renders empty rather than falling back to anything.
  local opening_slots = empty_slots()
  local opening_source = meta[running_heads.OPENING_TEXT]
  if not running_heads.is_disabled(opening_source) then
    local rendered = slot_text(texts[running_heads.OPENING_TEXT])
    local column = kast.meta.stringify(meta[running_heads.OPENING_COLUMN])
    local parity = page_position.resolve_parity(column)
    opening_slots[COL_LETTER[parity.recto] .. "O"] = rendered
    opening_slots[COL_LETTER[parity.verso] .. "E"] = rendered
  end

  kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/running-line.tex"))
  kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/running-marks.tex"))
  emit_macros(meta, header_slots, footer_slots, opening_slots)
  emit_header_rule(meta)
  if #mark_classes > 0 then
    kast.meta.add_header_include(meta, kast.latex.lines(mark_classes))
  end
end

-- "DRAFT", five characters, fits the page diagonal at scale 1; longer text
-- shrinks to stay within it.
local WATERMARK_FIT = 5

--- The draft watermark, its text as keystone.lua and citation settling left
--- it, drawn by includes/draft-watermark.tex; none without one.
---@param meta kast.Meta  the document's Meta
local function compose_watermark(meta)
  local text = kast.meta.stringify(meta["draft"])
  if text == "" then
    return
  end
  -- keystone.lua checked draft-scale is a positive number.
  local set = tonumber(kast.meta.stringify(meta["draft-scale"]))
  local scale = set or math.min(1, WATERMARK_FIT / (utf8.len(text) or #text))
  kast.meta.add_header_include(
    meta,
    kast.latex.lines({
      kast.latex.newcommand("keystonewatermarktext", kast.latex.inlines({ kast.Str(text) })),
      -- scale is numeric, so no LaTeX escaping is needed on the body
      kast.latex.newcommand("keystonewatermarkscale", string.format("%.2f", scale)),
      kast.latex.input(".pandoc/includes/draft-watermark.tex"),
    })
  )
end

--- What a page prints around the text, where the format prints it.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta|nil
local function Meta(meta)
  local heads = format_registry.prints_heads(FORMAT_KEY)
  local watermark = format_registry.prints_watermark(FORMAT_KEY)
  if not heads and not watermark then
    return nil
  end
  if heads then
    compose_heads(meta)
  end
  if watermark then
    compose_watermark(meta)
  end
  return meta
end

--- The marks an unnumbered heading sets, or a numbered one's text marked for a
--- head in capitals: the class copies that.
---@param el kast.Header
---@return kast.Header|kast.Block[]|nil
local function Header(el)
  if not format_registry.prints_heads(FORMAT_KEY) then
    return
  end
  local marked = mark_setting.untagged(el)
  if marked then
    return marked
  elseif el.classes:includes("unnumbered") then
    return unnumbered_marks(el)
  elseif heads_in_capitals then
    el.content = capitals.marked(el.content)
    return el
  end
end

-- Headings follow the heads, whose capitals they are marked for.
return { { Meta = Meta }, { Header = Header } }
