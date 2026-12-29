-- keystone.lua — Metadata validation, settling, and style injection
--
-- Validates required fields and the author's layout metadata; leaves out of a
-- PDF the fields its class does not print; settles author, date and cover-image
-- metadata; injects font and code-theme styles into header-includes and
-- meta.css. Div/Span walkers collect font-family references so Meta() can build
-- the selective EPUB font-embedding set (see _used_font_families);
-- lib/fonts/attributes.lua says which attributes carry one. Its document pass
-- settles heading classes and checks headings ahead of divs-render.lua.
--
-- It is also where a metadata value settles: this is the first point Pandoc's
-- merge of target and author files exists, so filling a blank, reconciling a
-- target declaration against an author override, and deriving one key from
-- another all happen here, and consumers read the answer rather than the
-- inputs. The `settle_*` functions carry it. Text printed apart from the body
-- is rendered after citeproc, from what settling its citations left
-- (page-furniture.lua, document-properties.lua).
--
-- Runs in the Pandoc filter pipeline; publish.sh (STANDARD_FILTERS) owns the
-- filter order. This filter reads resolved KEYSTONE_* metadata values (owned
-- by resolve-metadata.sh) and writes generated CSS to the KEYSTONE_CSS_* paths
-- (set by publish.sh).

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
local authors = ks_require("authors")
local font_registry = ks_require("fonts.registry")
local code_themes = ks_require("code.themes")
local safe_path = ks_require("safe-path")
local env_io = ks_require("env-io")
local locale = ks_require("locale")
local fontsize = ks_require("fontsize")
local pagesizes = ks_require("pagesizes")
local page_position = ks_require("running.position")
local running_heads = ks_require("running.heads")
local running_line = ks_require("running.line")
local build_state = ks_require("build-state")
local font_attributes = ks_require("fonts.attributes")
local font_credits = ks_require("fonts.credits")
local citation = ks_require("citation")
local collections = ks_require("collections")

-- Resolve FORMAT once at load time — all downstream calls use the canonical key
local FORMAT_KEY = format_registry.resolve_key(FORMAT)

-- Selective EPUB embedding: only fonts actually referenced in the document
-- get @font-face CSS and --epub-embed-font flags. The Div/Span walkers
-- populate this set so inject_fonts() can build the used_fonts set.
--
-- Traversal order guarantee: Pandoc's default typewise traversal calls
-- Inline element functions, then Block element functions, then Meta.
-- Span and Div walkers always fire before Meta() within a single filter.
-- Reference: https://pandoc.org/lua-filters.html#traversal-order
local _used_font_families = {}

-- Every font the book uses, by registry key: those its elements name and those it
-- is set in. nil in a format that takes none from the registry.
---@type table<string, true>|nil
local _used_fonts

-- ── Local helpers ───────────────────────────────────────────────────

-- ── Target fields ───────────────────────────────────────────────────
-- Field rules split between this filter and each target yaml:
--
-- Common fields apply to every target unconditionally and live here.
-- Per-target fields live alongside the documentclass and preamble in
-- the target's metadata yaml: under `keystone-required-fields:` those it
-- needs, under `keystone-unprinted-fields:` those its class can't print —
-- that way the target yaml is the single source of truth for the target
-- contract, and adding a new target is one file.

local common_required_fields = {
  "title",
  "author",
}

-- The manual's account of what a target declares.
local TARGET_PAGE = "https://keystone.knight-owl.dev/engine/writing-a-target/#what-a-target-declares"

--- The fields the active target lists under `key` in its yaml:
--- `keystone-required-fields`, those it needs beyond the common pair, or
--- `keystone-unprinted-fields`, those its class does not print. Pandoc wraps
--- each item as MetaInlines, so each is stringified on the way out.
---@param meta kast.Meta  the document's Meta
---@param key string      the target key naming the list
---@return string[]
local function target_fields(meta, key)
  local list = meta[key]
  if not list then
    return {}
  end
  -- A target declares it, always as a list.
  ---@cast list kast.MetaValue[]
  local result = {}
  for _, entry in ipairs(list) do
    table.insert(result, kast.meta.stringify(entry))
  end
  return result
end

--- The active target's name, as resolve-metadata.sh resolved it, the default
--- included.
---@return string
local function target_name()
  return env_io.require_env("KEYSTONE_TARGET")
end

-- ── Meta step functions ─────────────────────────────────────────────

--- Refuse a target listing a field as both required and unprinted: every PDF
--- would warn of a field its author can't leave out.
---@param meta kast.Meta  the document's Meta
local function validate_target_fields(meta)
  local required = collections.set_of(common_required_fields)
  for _, key in ipairs(target_fields(meta, "keystone-required-fields")) do
    required[key] = true
  end
  local both = {}
  for _, key in ipairs(target_fields(meta, "keystone-unprinted-fields")) do
    if required[key] then
      table.insert(both, key)
    end
  end
  if #both > 0 then
    errors.fatal({
      problem = "the " .. target_name() .. " target requires a field it says its PDF can't print",
      offenders = both,
      remedy = "Take it out of keystone-unprinted-fields in " .. target_name() .. ".yaml, or stop requiring it.",
      see = TARGET_PAGE,
    })
  end
end

--- Settle `author`, and record the names in the build's state for the file's own
--- metadata.
---@param meta kast.Meta  the document's Meta
local function settle_author(meta)
  local printed, record, warnings = authors.settle(meta["author"])
  meta["author"] = printed
  build_state.add(meta, authors.KEY, record)
  errors.warn_all(warnings)
end

--- Validate that all required metadata fields are present.
--- Halts with an error listing missing fields. The active target's
--- name is appended to per-target field errors so the diagnostic
--- points at the yaml the rule came from.
---
--- Uses kast.meta.is_blank to also reject bare YAML keys, YAML null,
--- and whitespace-only values — Pandoc surfaces those as non-nil Meta
--- values that stringify empty, which raw `not meta[key]` would let
--- through. Behavior matches the rest of the filter: cover-image uses
--- is_blank too.
---@param meta kast.Meta  the document's Meta
local function validate_required_fields(meta)
  local missing = {}

  for _, key in ipairs(common_required_fields) do
    if kast.meta.is_blank(meta[key]) then
      table.insert(missing, key)
    end
  end

  for _, key in ipairs(target_fields(meta, "keystone-required-fields")) do
    if kast.meta.is_blank(meta[key]) then
      table.insert(missing, key .. " (required for " .. target_name() .. ")")
    end
  end

  if #missing > 0 then
    errors.fatal({
      problem = "the target requires metadata this project does not set",
      offenders = missing,
      see = "https://keystone.knight-owl.dev/errors/missing-metadata/#a-required-field-isnt-set",
    })
  end
end

--- Leave out of a TeX build each field the target's class does not print,
--- warning when one holds anything: Pandoc's template writes a set field
--- whatever the class, and the class stops on one it has no place for. Other
--- formats keep the field, since their writers carry it.
---@param meta kast.Meta  the document's Meta
local function strip_unprinted_fields(meta)
  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end
  for _, key in ipairs(target_fields(meta, "keystone-unprinted-fields")) do
    if not kast.meta.is_empty(meta[key]) then
      errors.warn({
        problem = "the " .. target_name() .. " target's PDF prints no " .. key,
        effect = "The PDF leaves it out; other formats keep it.",
        remedy = "Remove " .. key .. ", or choose a target that prints it.",
        see = "https://keystone.knight-owl.dev/errors/unprinted-field/",
      })
    end
    meta[key] = nil
  end
end

--- Today's date, written as the book's `lang` writes one; in English, with a
--- warning, for a language Keystone has no dates in.
---@param meta kast.Meta  the document's Meta
---@return string
local function today(meta)
  local lang = kast.meta.stringify(meta["lang"])
  local book = locale.of(lang)
  if book.stands_in_for then
    errors.warn({
      problem = "Keystone writes no dates in lang '" .. lang .. "'",
      effect = "The date is in English.",
      remedy = "Write the date out in pandoc.yaml, or set it to disabled.",
      see = "https://keystone.knight-owl.dev/configuration/metadata/#language",
    })
  end
  local now = os.date("*t") --[[@as LocaleDay]]
  return locale.date(book, now)
end

-- The language of a book that names none.
local DEFAULT_LANG = "en-US"

--- Settle the book's language: English, with a warning, when none is set.
--- Pandoc's writers each take their own way without one: a PDF loads no babel,
--- and an EPUB names the machine's language.
---@param meta kast.Meta  the document's Meta
local function settle_lang(meta)
  if not kast.meta.is_blank(meta["lang"]) then
    return
  end
  errors.warn({
    problem = "pandoc.yaml sets no lang",
    effect = "The book is taken as English (" .. DEFAULT_LANG .. ").",
    remedy = "Set lang to the book's language.",
    see = "https://keystone.knight-owl.dev/configuration/metadata/#language",
  })
  meta["lang"] = kast.MetaString(DEFAULT_LANG)
end

--- Settle `date`: today's for `auto`, none for `disabled`. Today's is written in
--- the book's language, so `date-meta`, unless the author set it, has it in
--- numbers.
---@param meta kast.Meta  the document's Meta
local function settle_date(meta)
  local value = kast.meta.stringify(meta["date"])
  if value == "auto" then
    meta["date"] = kast.MetaInlines({ kast.Str(today(meta)) })
    if kast.meta.is_blank(meta["date-meta"]) then
      meta["date-meta"] = kast.MetaString(os.date("%Y-%m-%d") --[[@as string]])
    end
  elseif value == "disabled" then
    meta["date"] = nil
  end
end

--- Sanitize and confine cover-image.
--- Blank cases (empty string, YAML null/`~`, whitespace-only) crash Pandoc's
--- EPUB build, so drop the field entirely — the build proceeds with no cover.
--- A present value is confined to the project tree: an absolute path or `..`
--- escape would let untrusted content read outside it into the EPUB cover,
--- so safe_path hard-fails those.
---@param meta kast.Meta  the document's Meta
local function sanitize_cover_image(meta)
  if kast.meta.is_blank(meta["cover-image"]) then
    meta["cover-image"] = nil
  else
    safe_path.require_relative(kast.meta.stringify(meta["cover-image"]), "cover-image")
  end
end

--- Override `secnumdepth`: keystone caps numbering by attribution (see
--- limit_section_numbering), so the native key must not also reach LaTeX's
--- \setcounter{secnumdepth}. Cleared unconditionally — the resolved value travels
--- via KEYSTONE_SECNUMDEPTH, and non-TeX writers ignore the key.
---@param meta kast.Meta  the document's Meta
local function strip_secnumdepth(meta)
  meta["secnumdepth"] = nil
end

--- Validate a font metadata value, warn on an unrecognized key (a consuming
--- format notes the owned fallback), and clear it from meta so no raw value
--- reaches a writer.
---@param meta kast.Meta  the document's Meta
---@param key string  the metadata key, `fontfamily` or `monofont`
---@param default_name string  the family an unrecognized value falls back to, named in the warning
---@param consumed boolean  whether the format uses the font, so the fallback applies
---@return string  the raw value, for later resolution; empty when unset
local function take_font(meta, key, default_name, consumed)
  local raw = kast.meta.stringify(meta[key])
  if raw ~= "" and not font_registry.is_font(raw) then
    local problem = key .. " '" .. raw .. "' is not a registry key"
    if consumed then
      problem = problem .. "; falling back to " .. default_name
    end
    errors.warn({
      problem = problem,
      see = "https://keystone.knight-owl.dev/errors/unrecognized-fontfamily/",
    })
  end
  meta[key] = nil
  return raw
end

--- Inject the document body font (fontfamily) and code font (monofont). Both are
--- validated on every target — an invalid value is an author error like a missing
--- required field. LaTeX emits a header-includes preamble; EPUB/HTML use the css
--- metadata list, since an HTML header-include reaches only the EPUB title page,
--- never a chapter.
---@param meta kast.Meta  the document's Meta
local function inject_fonts(meta)
  local consumed = format_registry.uses_font(FORMAT_KEY)
  local raw_family = take_font(meta, "fontfamily", font_registry.default, consumed)
  local raw_mono = take_font(meta, "monofont", font_registry.mono_default, consumed)

  if not consumed then
    return
  end
  local fontfamily = font_registry.resolve_family(raw_family)
  local monofont = font_registry.resolve_family(raw_mono, font_registry.mono_default)
  _used_fonts = font_registry.build_used_fonts(fontfamily, monofont, _used_font_families)

  if format_registry.uses_tex(FORMAT_KEY) then
    -- publish.sh staged every registered font there, under the names fontspec
    -- is given (font_registry.staged_name).
    local staging = env_io.require_env("KEYSTONE_STAGED_FONTS")
    -- For settle-languages.lua, once every language is known.
    meta["keystone-fontfamily"] = fontfamily
    meta["keystone-monofont"] = monofont
    local preamble = font_registry.latex_preamble(fontfamily, monofont, staging)
    if preamble ~= "" then
      kast.meta.add_header_include(meta, preamble)
    end
  end

  if format_registry.uses_css(FORMAT_KEY) then
    local css_text =
      font_registry.css_stylesheet(fontfamily, monofont, format_registry.embeds_fonts(FORMAT_KEY), _used_fonts)
    if css_text then
      local css_path = env_io.write_file("KEYSTONE_CSS_FONTS", css_text)
      kast.meta.add_css(meta, css_path)
    end
  end
end

--- Control text justification across all output formats.
---
--- EPUB readers disagree on the default — Apple Books uses ragged-right.
--- Explicit CSS normalizes behavior so the output matches the author's
--- intent regardless of reader.
---
--- Resolution logic lives in resolve-metadata.sh; this filter reads
--- the resolved boolean from KEYSTONE_JUSTIFY (0 = ragged-right, 1 = justified).
--- LaTeX: inject ragged2e's \RaggedRight when disabled (justified is the LaTeX
--- default). \RaggedRight preserves hyphenation, unlike the built-in
--- \raggedright which disables it and produces awkward breaks in narrow layouts.
--- The ragged2e package is loaded globally in base-packages.tex (shared with
--- the align handler), so here we only issue the command.
--- CSS:   always inject body text-align so every reader agrees.
---@param meta kast.Meta  the document's Meta
local function inject_justify(meta)
  local val = env_io.require_env("KEYSTONE_JUSTIFY")
  local disabled = val == "0"

  if disabled and format_registry.uses_tex(FORMAT_KEY) then
    kast.meta.add_header_include(meta, kast.latex.command("RaggedRight"))
  end

  if format_registry.uses_css(FORMAT_KEY) then
    local align = disabled and "left" or "justify"
    local rule = kast.css.rule("body", { { "text-align", align } })
    local css_path = env_io.write_file("KEYSTONE_CSS_JUSTIFY", kast.css.stylesheet({ rule }))
    kast.meta.add_css(meta, css_path)
  end
end

--- Control first-line paragraph indentation across all output formats.
---
--- Resolution logic lives in resolve-metadata.sh; this filter reads
--- the resolved boolean from KEYSTONE_INDENT (0 = no indent, 1 = indented).
--- PDF: set meta.indent so Pandoc's default template preserves/zeroes \parindent.
--- CSS: inject p + p { text-indent: var(--ks-indent); } with heading resets when enabled.
--- DOCX/ODT: no action needed (reference doc variants handle it).
---@param meta kast.Meta  the document's Meta
local function inject_indent(meta)
  local val = env_io.require_env("KEYSTONE_INDENT")
  local enabled = val == "1"

  if format_registry.uses_tex(FORMAT_KEY) then
    meta["indent"] = enabled
  end

  if format_registry.uses_css(FORMAT_KEY) then
    local rules
    if enabled then
      rules = {
        kast.css.rule("p + p", { { "text-indent", "var(--ks-indent)" } }),
        kast.css.rule("h1 + p, h2 + p, h3 + p, h4 + p, h5 + p, h6 + p", { { "text-indent", 0 } }),
      }
    else
      -- Zero out the custom property so handlers (vspace, etc.) that
      -- reference var(--ks-indent) don't reintroduce indentation.
      rules = { kast.css.rule(":root", { { "--ks-indent", 0 } }) }
    end
    local css_path = env_io.write_file("KEYSTONE_CSS_INDENT", kast.css.stylesheet(rules))
    kast.meta.add_css(meta, css_path)
  end
end

--- Deliver the resolved TOC depth to PDF as metadata — PDF takes its depth from
--- metadata, not the --toc-depth flag, and base-style.tex applies the per-class
--- offset. Written for every TeX build so the default holds when the author omits
--- toc-depth. Write-only, TeX-only.
---@param meta kast.Meta  the document's Meta
local function inject_toc_depth(meta)
  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end
  meta["toc-depth"] = kast.MetaString(env_io.require_env("KEYSTONE_TOC_DEPTH"))
end

--- Tell the preamble what a `#` heading is, `\keystonetopleveldivision`: having
--- a \chapter doesn't mean a class's `#` headings are chapters.
---@param meta kast.Meta  the document's Meta
local function inject_top_level_division(meta)
  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end
  local class = kast.meta.stringify(meta["documentclass"])
  local division = kast.latex.top_level_division(class, env_io.require_env("KEYSTONE_TOP_LEVEL_DIVISION"))
  kast.meta.add_header_include(meta, kast.latex.newcommand("keystonetopleveldivision", division))
end

-- The metadata key → resolved-env-var map for the hyperlink colors.
local LINK_COLOR_ENV = {
  linkcolor = "KEYSTONE_LINKCOLOR",
  urlcolor = "KEYSTONE_URLCOLOR",
  citecolor = "KEYSTONE_CITECOLOR",
  toccolor = "KEYSTONE_TOCCOLOR",
}

-- Capture the six hex digits of a #RRGGBB color (resolve-metadata.sh validated
-- the shape before exporting it).
local HEX_COLOR = "^#(%x%x%x%x%x%x)$"

--- Deliver the resolved hyperlink colors. For PDF, each #RRGGBB becomes a
--- \definecolor in the preamble plus the bare color name in its metadata key;
--- the name form is deliberate — an [HTML]{…} metadata value is escaped by the
--- LaTeX writer, so only a plain name survives interpolation into \hypersetup.
--- Other formats have the key cleared.
---@param meta kast.Meta  the document's Meta
local function inject_link_colors(meta)
  local tex = format_registry.uses_tex(FORMAT_KEY)
  -- Sorted keys so the emitted \definecolor lines land in a stable order.
  for key in collections.sorted_pairs(LINK_COLOR_ENV) do
    local hex = tex and env_io.require_env(LINK_COLOR_ENV[key]):match(HEX_COLOR)
    if hex then
      local name = "keystone" .. key
      local color = kast.latex.command("definecolor", { args = { name, "HTML", hex:upper() } })
      kast.meta.add_header_include(meta, color)
      meta[key] = kast.MetaString(name)
    else
      meta[key] = nil
    end
  end
end

--- Inject code-theme LaTeX and CSS into metadata. The registry owns the
--- resolution and injection logic; we just wire in the dependencies.
---@param meta kast.Meta  the document's Meta
local function inject_code_theme(meta)
  code_themes.inject(meta, format_registry.uses_css(FORMAT_KEY), path.join({ script_dir, "code-themes" }), {
    list_directory = pandoc.system.list_directory,
    path_join = path.join,
    env_io = env_io,
  })
end

local PAGE_TWOSIDE_POSITION = "footer:outer"
local PAGE_ONESIDE_POSITION = "footer:center"
local PAGE_TWOSIDE_VALUES = { "true", "false" }

--- Which sidedness the class options ask for, or nil when they say nothing
--- about it. Last one wins, as LaTeX resolves a repeated option. KOMA spells
--- the switch with a value: only `twoside=false` means one-sided, since
--- `twoside=semi` still lays out in spreads.
---@param meta kast.Meta  the document's Meta
---@return boolean|nil
local function classoption_twoside(meta)
  local options = meta["classoption"]
  if options == nil then
    return nil
  end

  local chosen = nil
  for _, word in ipairs(kast.meta.words(options)) do
    local key, value = word:match("^([^=]+)=?(.*)$")
    if key == "oneside" then
      chosen = false
    end
    if key == "twoside" then
      chosen = value ~= "false"
    end
  end
  return chosen
end

--- Settle where the page number sits, so page-furniture.lua reads one key.
---
--- The folio's default position follows one fact: whether the document lays
--- out in spreads. A two-sided document puts it on the outside edge; a
--- one-sided one centers it, as the standard and KOMA classes do for their
--- own `plain` style.
---
--- Sidedness comes from the target's `keystone-twoside`, since the
--- documentclass default is invisible from here. An author's `classoption`
--- overrides it when it names oneside or twoside: LaTeX acts on that flip,
--- so the folio follows it.
---
--- The declaration is read before anything can short-circuit — the author's
--- own position, or a classoption that settles sidedness without it — so a
--- target that omits or misspells it fails whatever the document sets. That
--- error is the guard for whoever adds a target, with nothing else to tell
--- them the contract is incomplete.
---@param meta kast.Meta  the document's Meta
local function settle_page_number_position(meta)
  local declared = kast.meta.stringify(meta["keystone-twoside"])
  if declared == "" then
    errors.fatal({
      problem = "keystone-twoside is missing from the target metadata; every target "
        .. "must declare whether its class lays out in spreads (true for a "
        .. "two-sided class, false for a one-sided one)",
      see = TARGET_PAGE,
    })
  end
  kast.meta.require_one_of(declared, "keystone-twoside in the target metadata", PAGE_TWOSIDE_VALUES)

  local twoside = classoption_twoside(meta)
  if twoside == nil then
    twoside = declared == "true"
  end

  -- Settle the target's declaration into the document's effective sidedness,
  -- so page-furniture.lua reads the answer rather than re-deriving it from a
  -- declaration a classoption may have overridden.
  meta["keystone-twoside"] = twoside

  if kast.meta.is_blank(meta["page-number-position"]) then
    meta["page-number-position"] = kast.MetaString(twoside and PAGE_TWOSIDE_POSITION or PAGE_ONESIDE_POSITION)
  end

  -- Validate whatever settled, the author's own value included. Without this the
  -- fault would land wherever the value happens to be read first, so a typo
  -- would fail a PDF build and pass an EPUB one.
  page_position.parse(kast.meta.stringify(meta["page-number-position"]))
end

--- Settle an image alone in head text as the image, ahead of the handlers, which
--- would make it a figure.
---@param meta kast.Meta  the document's Meta
local function settle_head_images(meta)
  for _, key in ipairs(running_heads.text_keys()) do
    if meta[key] ~= nil then
      meta[key] = running_line.plain_images(meta[key])
    end
  end
end

local PAGE_OPENING_TEXT_DEFAULT = "{page}"
local PAGE_OPENING_COLUMN_DEFAULT = "center"
local PAGE_OPENING_COLUMN_AUTO = "auto"
-- Default first, so the diagnostic leads with what blank resolves to.
local PAGE_OPENING_COLUMNS = { PAGE_OPENING_COLUMN_DEFAULT, PAGE_OPENING_COLUMN_AUTO }

--- Settle the opening-page footer so page-furniture.lua composes from resolved
--- values instead of interpreting metadata itself. Runs after the folio's
--- position settles, since `auto` reads it.
---
--- Blank means the drop folio, centered: an opening page carries no running
--- header, so its page number drops to the foot, and it centers there whatever
--- the body does. That is why blank resolves to `center` and never to `auto` —
--- `auto` is for an author who wants the two to agree across a spread.
---
--- `disabled` stays with page-furniture.lua. A blank value is a gap this layer
--- fills; `disabled` is an instruction to the consumer.
---@param meta kast.Meta  the document's Meta
local function settle_page_opening_footer(meta)
  if running_heads.is_unset(meta[running_heads.OPENING_TEXT]) then
    meta[running_heads.OPENING_TEXT] = kast.MetaInlines({ kast.Str(PAGE_OPENING_TEXT_DEFAULT) })
  end

  local column = PAGE_OPENING_COLUMN_DEFAULT
  if not kast.meta.is_blank(meta[running_heads.OPENING_COLUMN]) then
    column = kast.meta.stringify(meta[running_heads.OPENING_COLUMN])
  end

  kast.meta.require_one_of(column, running_heads.OPENING_COLUMN, PAGE_OPENING_COLUMNS)
  if column == PAGE_OPENING_COLUMN_AUTO then
    column = page_position.column(kast.meta.stringify(meta["page-number-position"]))
  end

  meta[running_heads.OPENING_COLUMN] = kast.MetaString(column)
end

local NOTE_PLACEMENTS = { "footnotes", "endnotes" }

--- Settle note placement: the author's `note-placement` over the target's
--- required `keystone-note-placement`.
---@param meta kast.Meta  the document's Meta
local function settle_note_placement(meta)
  local declared = kast.meta.stringify(meta["keystone-note-placement"])
  if declared == "" then
    errors.fatal({
      problem = "keystone-note-placement is missing from the target metadata; every "
        .. "target must declare where its class collects notes (footnotes at the "
        .. "page foot, or endnotes at the end of the document)",
      see = TARGET_PAGE,
    })
  end
  kast.meta.require_one_of(declared, "keystone-note-placement in the target metadata", NOTE_PLACEMENTS)

  local placement = kast.meta.stringify(meta["note-placement"])
  if placement == "" then
    placement = declared
  else
    kast.meta.require_one_of(placement, "note-placement", NOTE_PLACEMENTS)
  end

  meta["note-placement"] = kast.MetaString(placement)
end

--- What the draft watermark says, where the format draws one: `enabled`
--- "DRAFT", blank or `disabled` nothing, any other value as written; another
--- format keeps its draft as set. The draft-scale it is drawn at is checked on
--- every format, so a bad one fails each build alike. page-furniture.lua draws
--- the watermark after citeproc, from what settling its citations left.
---@param meta kast.Meta  the document's Meta
local function settle_draft(meta)
  local value = kast.meta.stringify(meta["draft"])
  local draws = format_registry.prints_watermark(FORMAT_KEY)
  if value == "" or value == "disabled" then
    if draws then
      meta["draft"] = nil
    end
    return
  end
  local scale = kast.meta.stringify(meta["draft-scale"])
  if scale ~= "" then
    kast.meta.require_positive_number(scale, "draft-scale")
  end
  if draws and value == "enabled" then
    meta["draft"] = kast.MetaInlines({ kast.Str("DRAFT") })
  end
end

--- Whether the settled placement is endnotes in a TeX build, the one place
--- notes collect at the end.
---@param meta kast.Meta  the document's Meta, its note-placement settled
---@return boolean
local function tex_endnotes(meta)
  return kast.meta.stringify(meta["note-placement"]) == "endnotes" and format_registry.uses_tex(FORMAT_KEY)
end

--- Activate endnote placement when note-placement is "endnotes".
--- Pure orchestration: finalize-endnotes.lua moves the texts and
--- includes/endnotes.tex sets them; this only decides whether to pull the
--- includes in, mirroring how page-furniture.lua drives its layout include.
--- PDF-only — EPUB notes are already section-end.
---@param meta kast.Meta  the document's Meta
local function inject_note_placement(meta)
  if tex_endnotes(meta) then
    kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/endnote-pages.tex"))
    kast.meta.add_header_include(meta, kast.latex.input(".pandoc/includes/endnotes.tex"))
  end
end

--- Define Pandoc's deferred-note pair (`\pandocfootnotemark`,
--- `\pandocfootnotetext`) in every TeX build. Pandoc's template defines it only
--- when the writer split a note itself, but finalize-endnotes.lua and
--- finalize-confined.lua split notes the writer never sees; the key is
--- Keystone's, and resolve-metadata.sh refuses an author's.
---@param meta kast.Meta  the document's Meta
local function inject_deferred_notes(meta)
  if format_registry.uses_tex(FORMAT_KEY) then
    meta["deferred-notes"] = true
  end
end

--- Validate the line-spacing multiplier. linestretch is a raw Pandoc passthrough
--- (default template -> setspace's \setstretch), so a bad value silently renders
--- overlapping lines (zero/negative leading) or aborts xelatex cryptically.
--- require_positive_number rejects both — including the Lua-lax hex/scientific/
--- overflow forms \setstretch can't parse (see its docstring), which matters
--- here because the author's value passes through untouched. TeX-only: EPUB
--- leaves leading to the reading system and DOCX/ODT ignore the variable, so
--- only the PDF path consumes — and so validates — it.
---@param meta kast.Meta  the document's Meta
local function validate_linestretch(meta)
  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end

  local value = kast.meta.stringify(meta["linestretch"])
  if value ~= "" then
    kast.meta.require_positive_number(value, "linestretch")
  end
end

--- Enforce the author's fontsize against the set its target declares via
--- keystone-fontsize-set (see lib/fontsize.lua, which owns why the sets differ).
--- fontsize is an unchecked Pandoc passthrough, so an unsupported size reaches
--- LaTeX and fails silently; here it warns — a hard fail under
--- KEYSTONE_WARNINGS_AS_ERRORS. The fallback is deterministic: a malformed size
--- resets to the default, a well-formed but disallowed one to the nearest
--- allowed size. TeX-only: no documentclass, no fontsize.
---
--- A blank key resolves to the default too: with no size option \documentclass
--- takes the class's own 10pt, so clearing the key would hand the base size to
--- LaTeX.
---@param meta kast.Meta  the document's Meta
local function validate_fontsize(meta)
  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end

  local value = kast.meta.stringify(meta["fontsize"])
  if value == "" then
    meta["fontsize"] = kast.MetaString(fontsize.default)
    return
  end

  -- No declared set (e.g. an author-supplied unknown documentclass) means no
  -- contract to check against, so leave the value untouched.
  local set_id = kast.meta.stringify(meta["keystone-fontsize-set"])
  if set_id == "" then
    return
  end

  local sizes = fontsize.sizes(set_id)
  if not sizes then
    errors.fatal({
      problem = "target declares unknown keystone-fontsize-set '" .. set_id .. "'",
      choices = fontsize.ids(),
      see = TARGET_PAGE,
    })
    error("unreachable")
  end
  if fontsize.is_allowed(sizes, value) then
    return
  end

  local points = fontsize.points(value)
  local fallback, why
  if points then
    fallback = fontsize.nearest(sizes, points)
    why = "is not a size this set allows"
  else
    fallback = fontsize.default
    why = "is not a font size"
  end

  errors.warn({
    problem = "fontsize '" .. value .. "' " .. why .. "; using " .. fallback,
    choices = sizes,
    -- Set-specific guidance (e.g. where larger sizes live) comes from the lib.
    remedy = fontsize.remedy(set_id),
    see = "https://keystone.knight-owl.dev/errors/unsupported-fontsize/",
  })
  meta["fontsize"] = kast.MetaString(fallback)
end

local GEOMETRY_AUTO = "auto"

-- Values KOMA's `paper=` takes that turn the page rather than size it.
local PAPER_ORIENTATIONS = { landscape = true, portrait = true, seascape = true }

--- True when the class options name `option`. Reads the same list
--- classoption_twoside does, through kast.meta.words, so a scalar and a YAML
--- list are indistinguishable here.
---@param meta kast.Meta  the document's Meta
---@param option string
---@return boolean
local function has_classoption(meta, option)
  for _, word in ipairs(kast.meta.words(meta["classoption"])) do
    if word == option then
      return true
    end
  end
  return false
end

--- Settle the page size and margins into one `geometry` list.
---
--- Clearing `papersize` is the operative step: left set, Pandoc's template also
--- emits it as a \documentclass option — the route lib/pagesizes.lua exists to
--- avoid.
---
--- `geometry: auto` and a blank key both mean the engine owns the page. An
--- explicit geometry that sizes the page gives the author that half, so no size
--- joins it; a `papersize` set alongside answers the same question twice, and
--- geometry silently wins, so it fails here instead.
---
--- Orientation follows the same ownership line. `classoption: landscape` is a
--- global option geometry reads: it rotates a named size but is ignored against
--- explicit dimensions, so whether it lands depends on a form the author has no
--- reason to think about. It is accepted only under `auto`, where the engine
--- composes the page, and otherwise rejected with the geometry spelling to use —
--- one channel per mode rather than a rule about which forms happen to honor it.
---
--- Every fault here is reported on every format while emission stays TeX-only.
--- They are author mistakes wherever they are written —
--- settle_page_number_position takes the same line, so none can pass an EPUB
--- build and fail a PDF one.
---@param meta kast.Meta  the document's Meta
local function settle_page_geometry(meta)
  local declared = kast.meta.stringify(meta["papersize"])
  local size = declared == "" and pagesizes.default or declared

  if not pagesizes.is_known(size) then
    errors.fatal({
      problem = "papersize '" .. size .. "' is not a page size Keystone names",
      choices = pagesizes.names(),
      remedy = "For any other trim, give the dimensions to geometry instead,"
        .. " e.g. geometry: paperwidth=5in,paperheight=5in",
      see = "https://keystone.knight-owl.dev/errors/unknown-papersize/",
    })
    return
  end

  local author = kast.meta.items(meta["geometry"])
  local paper = pagesizes.paper_options(author)
  if #paper > 0 and declared ~= "" then
    errors.fatal({
      problem = "papersize '" .. declared .. "' and geometry both set the page",
      offenders = paper,
      remedy = "Keep one: clear papersize to size the page in geometry, or drop"
        .. " the geometry options above to size it by name.",
      see = "https://keystone.knight-owl.dev/errors/page-sized-twice/",
    })
    return
  end

  local is_auto = #author == 0 or (#author == 1 and author[1]:lower() == GEOMETRY_AUTO)
  if not is_auto then
    for _, option in ipairs(author) do
      if option:lower() == GEOMETRY_AUTO then
        errors.fatal({
          problem = "geometry '" .. GEOMETRY_AUTO .. "' cannot be combined with other options",
          because = "It is Keystone's own value, and LaTeX has no such key.",
          remedy = string.format(
            "Either keep geometry: %s on its own, or drop it and lay out the page yourself.",
            GEOMETRY_AUTO
          ),
          see = "https://keystone.knight-owl.dev/errors/geometry-auto-combined/",
        })
        return
      end
    end
  end

  if not is_auto and has_classoption(meta, "landscape") then
    errors.fatal({
      problem = "classoption 'landscape' applies only with geometry: auto",
      because = "This document lays out its own page.",
      remedy = "Put landscape among its geometry options: geometry: " .. table.concat(author, ",") .. ",landscape",
      see = "https://keystone.knight-owl.dev/errors/misrouted-classoption/",
    })
    return
  end

  if not format_registry.uses_tex(FORMAT_KEY) then
    return
  end

  local options
  if is_auto then
    options = { pagesizes.option(size), pagesizes.auto_scale }
  elseif #paper > 0 then
    options = author
  else
    options = { pagesizes.option(size) }
    table.move(author, 1, #author, #options + 1, options)
  end

  local entries = {}
  for i, option in ipairs(options) do
    entries[i] = kast.MetaString(option)
  end
  meta["geometry"] = kast.MetaList(entries)
  meta["papersize"] = nil
end

--- Reject a class option that duplicates a key of its own. The set is otherwise
--- open — KOMA takes arbitrary key=value options — so only two shapes are named:
--- a `<size>paper` sets the page behind settle_page_geometry, and an `<n>pt` the
--- base size behind validate_fontsize. Both take effect, which is the problem:
--- they apply without the validation their own key carries.
---@param meta kast.Meta  the document's Meta
local function validate_classoption(meta)
  for _, word in ipairs(kast.meta.words(meta["classoption"])) do
    -- KOMA's `paper=` takes orientation words as well as sizes; those are the
    -- orientation rule's business, not this one's.
    local size = word:match("^(%w+)paper$")
      or (not PAPER_ORIENTATIONS[word:match("^paper=(%w+)$") or ""] and word:match("^paper=(%w+)$"))
    if size then
      local remedy = pagesizes.is_known(size) and ("Use papersize: " .. size .. " instead.")
        or (
          "Keystone does not name that size, so give its dimensions to"
          .. " geometry, e.g. geometry: paperwidth=5in,paperheight=5in"
        )
      errors.fatal({
        problem = "classoption '" .. word .. "' sets the page size",
        remedy = remedy,
        see = "https://keystone.knight-owl.dev/errors/misrouted-classoption/",
      })
      return
    end
    if word:match("^%d+%.?%d*pt$") then
      errors.fatal({
        problem = "classoption '" .. word .. "' sets the base font size",
        remedy = "Use fontsize: " .. word .. " instead.",
        see = "https://keystone.knight-owl.dev/errors/misrouted-classoption/",
      })
      return
    end
  end
end

--- Cap section-numbering depth uniformly across formats. `secnumdepth: N` (author
--- heading levels, # = 1) means "number levels 1..N; deeper headings unnumbered."
--- Adding .unnumbered caps numbering in every writer — one AST pass, no LaTeX
--- counter, no per-class offset; .unlisted additionally suppresses a PDF contents
--- leak past toc-depth (the LaTeX writer emits an unconditional \addcontentsline
--- for every unnumbered heading, bypassing tocdepth).
---
--- No-op when secnumdepth is unset (number all levels) or numbersections is off
--- (numbering off, so depth is moot). Numbering state comes from the resolved
--- KEYSTONE_NUMBERSECTIONS toggle, not doc.meta — publish.sh gates
--- --number-sections on that toggle, so it is the single source of truth.
---@param doc kast.Pandoc  the Pandoc document
local function limit_section_numbering(doc)
  local secnumdepth = tonumber(env_io.require_env("KEYSTONE_SECNUMDEPTH"))
  if not secnumdepth then
    return
  end
  if env_io.require_env("KEYSTONE_NUMBERSECTIONS") == "0" then
    return
  end

  local toc_depth = tonumber(env_io.require_env("KEYSTONE_TOC_DEPTH"))
  doc.blocks = kast.walk(doc.blocks, {
    Header = function(h)
      if h.level > secnumdepth then
        if not h.classes:includes("unnumbered") then
          h.classes:insert("unnumbered")
        end
        if h.level > toc_depth and not h.classes:includes("unlisted") then
          h.classes:insert("unlisted")
        end
      end
      return h
    end,
  })
end

--- Warn of a heading marked .unlisted without .unnumbered. PDF takes .unlisted
--- only on an unnumbered heading — LaTeX reaches it through the starred form —
--- so warning in every format holds a manuscript to the pair whichever target it
--- builds first, EPUB with numbering off included, where the class works alone.
--- Runs after limit_section_numbering, whose .unnumbered satisfies it.
---@param doc kast.Pandoc  the Pandoc document
local function check_unlisted(doc)
  kast.walk(doc.blocks, {
    Header = function(h)
      if h.classes:includes("unlisted") and not h.classes:includes("unnumbered") then
        errors
          .bind(function()
            return citation.describe(h)
          end)
          .warn({
            problem = "class 'unlisted' needs 'unnumbered'",
            remedy = "Add .unnumbered to the heading.",
            see = "https://keystone.knight-owl.dev/errors/unlisted-without-unnumbered/",
          })
      end
    end,
  })
end

-- The level of a chapter's heading, a part's too.
local CHAPTER_LEVEL = 1

--- Warn that `div` holds a chapter.
---@param div kast.Div
local function warn_of_chapter(div)
  errors
    .bind(function()
      return citation.describe(div)
    end)
    .warn({
      problem = "a chapter is inside a div",
      effect = "An EPUB can leave it out of the contents.",
      remedy = "End the div before each # heading. The heading itself can take lang.",
      see = "https://keystone.knight-owl.dev/errors/chapter-in-a-div/",
    })
end

--- Warn of each div around a chapter: Pandoc's EPUB writer starts a file, and a
--- contents entry, only at a chapter outside every div. A div that a handler
--- resolves, such as `ifdef`, is gone by now, its content in its place. A heading
--- in a quote or a list starts no chapter, div or not.
---@param blocks kast.Block[]
local function check_chapters(blocks)
  for _, block in ipairs(blocks) do
    if block.t == "Div" then
      ---@cast block kast.Div
      if kast.holds_heading(block.content, CHAPTER_LEVEL) then
        warn_of_chapter(block)
        check_chapters(block.content)
      end
    end
  end
end

--- Mark where the endnotes collect, under TeX endnotes: the body's end, marked
--- here because this filter runs ahead of citeproc. The bibliography citeproc
--- appends follows the notes; a `#refs` an author placed keeps its place, and
--- its heading, ahead of them. finalize-endnotes.lua sets them in the mark's
--- place.
---@param doc kast.Pandoc
local function mark_endnotes(doc)
  if tex_endnotes(doc.meta) then
    table.insert(doc.blocks, kast.latex.endnotes())
  end
end

--- Record in the build's state the credits the book's fonts ask for, and whether
--- its text has a font-credits block.
---@param doc kast.Pandoc
local function record_font_credits(doc)
  if not _used_fonts then
    return
  end
  local placed = font_credits.has_block(doc.blocks)
  build_state.add(doc.meta, font_credits.KEY, font_credits.record(_used_fonts, font_registry.fonts, placed))
end

-- ── Pandoc filter entry points ──────────────────────────────────────

--- A font family an element names, collected for the @font-face rules.
---@param family string  as the element spells it
local function collect_font(family)
  _used_font_families[font_registry.canonical(family)] = true
end

--- Validate, settle and enrich the document's metadata, then shape it for the
--- format. Validation and settling run on every format, so a fault fails every
--- build alike; each step after them gates on its own format.
---@param meta kast.Meta  the document's Meta
---@return kast.Meta  the document's Meta
local function Meta(meta)
  -- All formats: metadata enrichment
  validate_target_fields(meta)
  settle_author(meta)
  validate_required_fields(meta)
  validate_linestretch(meta)
  validate_fontsize(meta)
  validate_classoption(meta)
  settle_lang(meta)
  settle_date(meta)
  sanitize_cover_image(meta)
  strip_secnumdepth(meta)
  settle_page_geometry(meta)
  settle_page_number_position(meta)
  settle_head_images(meta)
  settle_page_opening_footer(meta)
  settle_note_placement(meta)
  settle_draft(meta)

  -- Per-format — each resolves its own format gating
  strip_unprinted_fields(meta)
  inject_fonts(meta)
  inject_justify(meta)
  inject_indent(meta)
  inject_toc_depth(meta)
  inject_top_level_division(meta)
  inject_link_colors(meta)
  inject_code_theme(meta)
  inject_note_placement(meta)
  inject_deferred_notes(meta)

  return meta
end

--- Cap section numbering, check headings, record the font credits and mark where
--- endnotes collect: the passes that need the document's blocks, not just its
--- metadata.
---@param doc kast.Pandoc  the Pandoc document
---@return kast.Pandoc  the Pandoc document
local function Pandoc(doc)
  limit_section_numbering(doc)
  check_unlisted(doc)
  check_chapters(doc.blocks)
  record_font_credits(doc)
  mark_endnotes(doc)

  return doc
end

-- The build-state reader runs first: it supplies the attributes the walk
-- collects fonts from.
return font_attributes.passes(collect_font, { Meta = Meta, Pandoc = Pandoc })
