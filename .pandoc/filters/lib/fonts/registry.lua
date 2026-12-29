-- fonts/registry.lua — Single source of truth for all font and size definitions
--
-- This module is the merged registry that all downstream code consumes.
-- Built-in Keystone fonts are defined in the table below; user-supplied fonts
-- (from fonts/fonts-registry.yaml) are validated and merged at load time.
-- The result is a single registry — no consumer distinguishes between the two.
--
-- Both keystone.lua (document-wide fontfamily, CSS generation) and the font
-- handler (per-block/inline overrides) load this file via ks_require. LaTeX
-- declarations, CSS rules, and handler lookups are all derived from it.
--
-- Each size is named for the LaTeX size command that sets it:
-- https://www.overleaf.com/learn/latex/Font_sizes,_families,_and_styles#Font_sizes
--
-- Keep in sync: when adding or removing a font or size, also update:
--   • the public manual's Built-in fonts table (Typography & fonts)
--   • a font from a new TeX Live package: .docker/fonts/README.md is the
--     procedure — the package declaration, the license that has to ship with
--     it, and where the family is recorded
--
-- Font entry properties:
--
--   main.file        (required) Font filename (OTF/TTF), any name the filesystem
--                    holds, under main.path: a format reads it by its staged name.
--
--   main.path        (required) Absolute path to the font directory; built-ins declare
--                    it, user fonts default to KEYSTONE_USER_FONTS_DIR. Every font is
--                    embedded, so this locates the files a build stages, and with the
--                    filename settles each one's staged name.
--
--   main.bold        (optional) Bold variant filename.
--   main.italic      (optional) Italic variant filename.
--   main.bold_italic (optional) Bold-italic variant filename.
--                    Present variants map explicitly via fontspec; each is embedded as
--                    a separate @font-face rule. A font may ship regular-only.
--
--   main.small_caps  (optional) Small-caps files, for a font that keeps them apart
--                    from its other letters: a table of `regular`, `bold`, `italic`
--                    and `bold_italic`, each optional. PDF only: an EPUB's reader
--                    makes small caps from the font's variants.
--
--   main.license     (expected) The terms the font travels under, named as files
--                    resolved against main.path, as main.file is. A list, because a font's terms can
--                    span files. A format that carries a whole, unmodified font
--                    file ships the terms beside it; one that embeds a subset
--                    carries none. A font that declares none warns on every
--                    build, and the image build refuses to stage a family whose
--                    terms it cannot find. Which formats do which is at
--                    https://keystone.knight-owl.dev/errors/missing-font-license/
--
--   main.credit      (optional) The credit the license asks a book to print, a line of
--                    Markdown. The font-credits shortcut prints it, and the build
--                    warns when a book names the font and has no such block in
--                    its text: lib/fonts/credits.lua.
--
--   css              (required) EPUB/HTML font-family fallback stack. The first quoted
--                    value is the canonical font name used in @font-face declarations.
--                    Example: '"Linux Libertine", "Georgia", serif'
--
--   command          (derived) LaTeX \newfontfamily command for per-block/inline
--                    overrides. Derived from the key, never authored; unique
--                    across the registry (see the derivation).
--
--   sans             (optional) Registry key of a sans-serif companion from the same
--                    type design family. When the font is set as the document main font
--                    (via fontfamily metadata), keystone.lua also emits \setsansfont with
--                    the companion. Omit for: sans-serif fonts, monospace fonts, and serif
--                    fonts without a designated typographic partner.
--
-- Environment (set by publish.sh):
--   KEYSTONE_USER_FONTS     — path to the user font registry's hop (yaml_hop)
--   KEYSTONE_USER_FONTS_DIR — container path to user font files (default main.path)
-- cspell:ignore dejavuserif LICENCE adoc babelfont

local errors = ks_require("errors")
local collections = ks_require("collections")
local env_io = ks_require("env-io")
local identifiers = ks_require("identifiers")
local text = ks_require("text")
local kast = ks_require("ast")
local yaml = ks_require("yaml")

-- Built-in font files live under this owned root in the runtime image; the
-- Docker font-extractor stages them here (see .docker/fonts/extract-fonts.sh).
-- Distinct from KEYSTONE_USER_FONTS_DIR (/keystone/fonts/), where user-mounted
-- fonts land.
local FONTS_ROOT = "/opt/keystone/fonts/"

---@class FontVariantFile  one file a font declares, with what its variant stands for
---@field field string           the `main` field naming it: file, bold, italic or bold_italic
---@field file string            its filename, resolved against main.path
---@field style string           CSS font-style
---@field weight string          CSS font-weight
---@field fontspec string|nil    fontspec option declaring it; nil for the regular, which is the {file} argument

---@class FontSmallCapsFile  a file holding one style's small caps
---@field field string     the `main` field naming it, as `small_caps.bold`
---@field file string      its filename, resolved against main.path
---@field fontspec string  fontspec option setting features of that style alone

local registry = {
  sizes = {
    { name = "tiny", em = 0.6 },
    { name = "scriptsize", em = 0.7 },
    { name = "footnotesize", em = 0.8 },
    { name = "small", em = 0.9 },
    { name = "normalsize", em = 1.0 },
    { name = "large", em = 1.2 },
    { name = "Large", em = 1.44 },
    { name = "LARGE", em = 1.728 },
    { name = "huge", em = 2.074 },
    { name = "Huge", em = 2.488 },
  },
  fonts = {
    ["libertine"] = {
      main = {
        file = "LinLibertine_R.otf",
        path = FONTS_ROOT .. "opentype/public/libertine/",
        bold = "LinLibertine_RB.otf",
        italic = "LinLibertine_RI.otf",
        bold_italic = "LinLibertine_RBI.otf",
        license = { "GPL.txt", "LICENCE.txt" },
      },
      sans = "biolinum",
      css = '"Linux Libertine", "Georgia", serif',
    },
    ["biolinum"] = {
      main = {
        file = "LinBiolinum_R.otf",
        path = FONTS_ROOT .. "opentype/public/libertine/",
        bold = "LinBiolinum_RB.otf",
        italic = "LinBiolinum_RI.otf",
        bold_italic = "LinBiolinum_RBO.otf",
        license = { "GPL.txt", "LICENCE.txt" },
      },
      css = '"Linux Biolinum", "Helvetica Neue", sans-serif',
    },
    -- The TeX Live `dejavu` package (TrueType): wide Unicode coverage for code.
    ["dejavu-serif"] = {
      main = {
        file = "DejaVuSerif.ttf",
        path = FONTS_ROOT .. "truetype/public/dejavu/",
        bold = "DejaVuSerif-Bold.ttf",
        italic = "DejaVuSerif-Italic.ttf",
        bold_italic = "DejaVuSerif-BoldItalic.ttf",
        license = { "LICENSE" },
      },
      css = '"DejaVu Serif", "Georgia", serif',
    },
    ["dejavu-sans"] = {
      main = {
        file = "DejaVuSans.ttf",
        path = FONTS_ROOT .. "truetype/public/dejavu/",
        bold = "DejaVuSans-Bold.ttf",
        italic = "DejaVuSans-Oblique.ttf",
        bold_italic = "DejaVuSans-BoldOblique.ttf",
        license = { "LICENSE" },
      },
      css = '"DejaVu Sans", "Helvetica Neue", sans-serif',
    },
    ["dejavu-mono"] = {
      main = {
        file = "DejaVuSansMono.ttf",
        path = FONTS_ROOT .. "truetype/public/dejavu/",
        bold = "DejaVuSansMono-Bold.ttf",
        italic = "DejaVuSansMono-Oblique.ttf",
        bold_italic = "DejaVuSansMono-BoldOblique.ttf",
        license = { "LICENSE" },
      },
      css = '"DejaVu Sans Mono", "Courier New", monospace',
    },
    ["eb-garamond"] = {
      main = {
        file = "EBGaramond-Regular.otf",
        path = FONTS_ROOT .. "opentype/public/ebgaramond/",
        bold = "EBGaramond-Bold.otf",
        italic = "EBGaramond-Italic.otf",
        bold_italic = "EBGaramond-BoldItalic.otf",
        license = { "OFL.txt" },
      },
      css = '"EB Garamond", "Garamond", "Georgia", serif',
    },
    ["latin-modern"] = {
      main = {
        file = "lmroman10-regular.otf",
        path = FONTS_ROOT .. "opentype/public/lm/",
        bold = "lmroman10-bold.otf",
        italic = "lmroman10-italic.otf",
        bold_italic = "lmroman10-bolditalic.otf",
        small_caps = {
          regular = "lmromancaps10-regular.otf",
          italic = "lmromancaps10-oblique.otf",
        },
        license = { "GUST-FONT-LICENSE.TXT" },
      },
      css = '"Latin Modern Roman", "Computer Modern", serif',
    },
    -- lmmonolt (Light cut): the only Latin Modern Mono family with a real bold —
    -- lmmono10 ships regular + italic only.
    ["latin-modern-mono"] = {
      main = {
        file = "lmmonolt10-regular.otf",
        path = FONTS_ROOT .. "opentype/public/lm/",
        bold = "lmmonolt10-bold.otf",
        italic = "lmmonolt10-oblique.otf",
        bold_italic = "lmmonolt10-boldoblique.otf",
        license = { "GUST-FONT-LICENSE.TXT" },
      },
      css = '"Latin Modern Mono", "Courier New", monospace',
    },
    -- No system fallback (a generic only), like the ornaments.
    ["latin-modern-math"] = {
      main = {
        file = "latinmodern-math.otf",
        path = FONTS_ROOT .. "opentype/public/lm-math/",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      css = '"Latin Modern Math", serif',
    },
    ["tex-gyre-adventor"] = {
      main = {
        file = "texgyreadventor-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyreadventor-bold.otf",
        italic = "texgyreadventor-italic.otf",
        bold_italic = "texgyreadventor-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      css = '"TeX Gyre Adventor", "Avant Garde", sans-serif',
    },
    ["tex-gyre-bonum"] = {
      main = {
        file = "texgyrebonum-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyrebonum-bold.otf",
        italic = "texgyrebonum-italic.otf",
        bold_italic = "texgyrebonum-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      sans = "tex-gyre-adventor",
      css = '"TeX Gyre Bonum", "Bookman Old Style", serif',
    },
    ["tex-gyre-cursor"] = {
      main = {
        file = "texgyrecursor-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyrecursor-bold.otf",
        italic = "texgyrecursor-italic.otf",
        bold_italic = "texgyrecursor-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      css = '"TeX Gyre Cursor", "Courier New", monospace',
    },
    ["tex-gyre-heros"] = {
      main = {
        file = "texgyreheros-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyreheros-bold.otf",
        italic = "texgyreheros-italic.otf",
        bold_italic = "texgyreheros-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      css = '"TeX Gyre Heros", "Helvetica", "Arial", sans-serif',
    },
    ["tex-gyre-pagella"] = {
      main = {
        file = "texgyrepagella-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyrepagella-bold.otf",
        italic = "texgyrepagella-italic.otf",
        bold_italic = "texgyrepagella-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      sans = "tex-gyre-heros",
      css = '"TeX Gyre Pagella", "Palatino Linotype", "Book Antiqua", serif',
    },
    ["tex-gyre-schola"] = {
      main = {
        file = "texgyreschola-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyreschola-bold.otf",
        italic = "texgyreschola-italic.otf",
        bold_italic = "texgyreschola-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      css = '"TeX Gyre Schola", "Century Schoolbook", serif',
    },
    ["tex-gyre-termes"] = {
      main = {
        file = "texgyretermes-regular.otf",
        path = FONTS_ROOT .. "opentype/public/tex-gyre/",
        bold = "texgyretermes-bold.otf",
        italic = "texgyretermes-italic.otf",
        bold_italic = "texgyretermes-bolditalic.otf",
        license = { "GUST-FONT-LICENSE.txt" },
      },
      sans = "tex-gyre-heros",
      css = '"TeX Gyre Termes", "Times New Roman", serif',
    },
    -- ── Modern monospace code faces ────────────────────────────────────
    -- The TeX Live `noto` package (TrueType). Regular + bold only — Google
    -- ships no italic cut, so an italic request has no true italic: PDF falls
    -- back to the upright regular, EPUB synthesizes a slant.
    ["noto-mono"] = {
      main = {
        file = "NotoSansMono-Regular.ttf",
        path = FONTS_ROOT .. "truetype/google/noto/",
        bold = "NotoSansMono-Bold.ttf",
        license = { "LICENSE_OFL.txt" },
      },
      css = '"Noto Sans Mono", "Courier New", monospace',
    },
    -- The TeX Live `sourcecodepro` package (OpenType). Adobe names the italic
    -- cut "RegularIt", so the italic field looks unlike the others.
    ["source-code-pro"] = {
      main = {
        file = "SourceCodePro-Regular.otf",
        path = FONTS_ROOT .. "opentype/adobe/sourcecodepro/",
        bold = "SourceCodePro-Bold.otf",
        italic = "SourceCodePro-RegularIt.otf",
        bold_italic = "SourceCodePro-BoldIt.otf",
        license = { "LICENSE.txt" },
      },
      css = '"Source Code Pro", "Courier New", monospace',
    },
    -- ── Ornamental / decorative fonts ──────────────────────────────────
    -- Single-variant symbol fonts: fleurons, manicules, floral printer's
    -- ornaments. No bold/italic variants — only main.file. css carries a
    -- bare generic fallback (serif) and no system fallback: there is no
    -- web-safe ornament font, so system_fallback() returns nil. PDF embeds via
    -- fontspec Path=; EPUB embeds the OTF.
    -- Glyph access differs per font: noto-symbols has each ornament at its
    -- Unicode codepoint. In the others most sit on Latin letters/digits, though
    -- fourier-ornaments also carries ❦ ❧ ☙ at theirs.
    -- Per-font glyph tables live in the public manual:
    --   https://keystone.knight-owl.dev/writing/ornaments/
    ["noto-symbols"] = {
      main = {
        file = "NotoSansSymbols2-Regular.otf",
        path = FONTS_ROOT .. "opentype/google/notosanssymbols2/",
        license = { "OFL.txt" },
      },
      css = '"Noto Sans Symbols 2", serif',
    },
    ["fourier-ornaments"] = {
      main = {
        file = "FourierOrns-Regular.otf",
        path = FONTS_ROOT .. "opentype/public/fourier/",
        license = { "OFL.txt" },
      },
      css = '"Fourier Ornaments", serif',
    },
    ["imfell-flowers-1"] = {
      main = {
        file = "FeFlow1.otf",
        path = FONTS_ROOT .. "opentype/iginomarini/imfellenglish/",
        license = { "LICENSE.txt" },
        credit = "[The Fell Types are digitally reproduced by Igino Marini. www.iginomarini.com]{lang=en}",
      },
      css = '"IM Fell Flowers 1", serif',
    },
    ["imfell-flowers-2"] = {
      main = {
        file = "FeFlow2.otf",
        path = FONTS_ROOT .. "opentype/iginomarini/imfellenglish/",
        license = { "LICENSE.txt" },
        credit = "[The Fell Types are digitally reproduced by Igino Marini. www.iginomarini.com]{lang=en}",
      },
      css = '"IM Fell Flowers 2", serif',
    },
  },
}

-- ── A font's files ───────────────────────────────────────────────────
-- The `main` fields that name a font file, regular first, each carrying the CSS
-- style, weight and fontspec option its variant stands for. Every pass over a
-- font's files walks this table, so a variant left out of it silently stops
-- being checked, extracted, embedded, declared to fontspec and given a
-- @font-face rule.
local VARIANT_FIELDS = {
  { field = "file", style = "normal", weight = "normal" },
  { field = "bold", style = "normal", weight = "bold", fontspec = "BoldFont" },
  { field = "italic", style = "italic", weight = "normal", fontspec = "ItalicFont" },
  { field = "bold_italic", style = "italic", weight = "bold", fontspec = "BoldItalicFont" },
}

-- The `main.small_caps` fields, each with the fontspec option for its style.
local SMALL_CAPS_FIELDS = {
  { field = "regular", fontspec = "UprightFeatures" },
  { field = "bold", fontspec = "BoldFeatures" },
  { field = "italic", fontspec = "ItalicFeatures" },
  { field = "bold_italic", fontspec = "BoldItalicFeatures" },
}

--- The variants a font declares, in order, skipping those it omits. An EPUB
--- embeds these and no more.
---@param main table  a font entry's `main`
---@return FontVariantFile[] files
function registry.variant_files(main)
  local files = {}
  for _, variant in ipairs(VARIANT_FIELDS) do
    local file = main[variant.field]
    if file then
      files[#files + 1] = {
        field = variant.field,
        file = file,
        style = variant.style,
        weight = variant.weight,
        fontspec = variant.fontspec,
      }
    end
  end
  return files
end

--- The small-caps files a font declares, in variant order. A value that isn't a
--- table lists none; the user-font checks report it.
---@param main table  a font entry's `main`
---@return FontSmallCapsFile[] files
local function small_caps_files(main)
  local declared = type(main.small_caps) == "table" and main.small_caps or {}
  local files = {}
  for _, style in ipairs(SMALL_CAPS_FIELDS) do
    local file = declared[style.field]
    if file then
      files[#files + 1] = { field = "small_caps." .. style.field, file = file, fontspec = style.fontspec }
    end
  end
  return files
end

--- Whether a font has a small-caps file for one of its styles. fontspec reads it
--- only beside a file for the style itself.
---@param main table    a font entry's `main`
---@param field string  the style's field, `bold` say
---@return boolean
local function has_small_caps(main, field)
  for _, declared in ipairs(small_caps_files(main)) do
    if declared.field == "small_caps." .. field then
      return true
    end
  end
  return false
end

--- Every font file a font declares: its variants, then its small caps.
---@param main table  a font entry's `main`
---@return (FontVariantFile|FontSmallCapsFile)[] files
function registry.font_files(main)
  local files = registry.variant_files(main)
  table.move(small_caps_files(main), 1, #SMALL_CAPS_FIELDS, #files + 1, files)
  return files
end

-- The longest stem a staged name keeps: the digest already tells files apart,
-- and a name has to fit the 255 bytes a filesystem gives one, license suffix
-- included.
local STEM_BYTES = 64

--- Every character a staged name may hold: safe in a fontspec option, a CSS
--- url(), a glob and an EPUB container's file name.
local UNSAFE = "[^%w_.-]"

--- The name a font file is staged under, which PDF and EPUB read in place of
--- the author's: its basename's stem held to letters, digits, `_` and `-` and
--- to 64 bytes, a digest of its resolved path, then its extension.
---
--- An author may name a file anything their filesystem holds, and none of the
--- places a name lands carries every name: fontspec splits its options on `,`
--- and `=` and TeX reads `#`, `%`, `\` and `~`; a CSS url() loses the face on
--- `"` or `\`; Pandoc reads a `--epub-embed-font` argument as a glob; and an
--- EPUB's fonts folder is flat, so a file in a subfolder has no name there. The
--- stem keeps a listing readable. The digest tells apart files the stem cannot:
--- two sharing a basename, or one in a subfolder. One file declared twice takes
--- one name. The extension is kept, lowercased, where it is letters and digits:
--- EPUB types an embedded file by it.
---@param main table   a font entry's `main`, whose path resolves the file
---@param file string  the file as the entry names it
---@return string
function registry.staged_name(main, file)
  local basename = file:match("[^/]*$")
  local extension = basename:match("%.(%w+)$")
  local stem = extension and basename:sub(1, -#extension - 2) or basename
  local safe = stem:gsub("[^%w_-]", "_"):sub(1, STEM_BYTES)
  local name = safe .. "-" .. kast.hash.short(main.path .. file):sub(1, 8)
  if extension then
    name = name .. "." .. extension:lower()
  end
  return name
end

--- What is wrong with a declared `license` value, or nil when nothing is.
---
--- Every shape below would otherwise pass quietly and cost the author their
--- terms: yq turns `license: OFL.txt` into a string and a YAML mapping into a
--- keyed table, and ipairs walks neither, so the font would ship with nothing
--- beside it and no diagnostic. A name with no file at its end — empty, `.`,
--- `..` or a trailing `/` — resolves to a directory, which opens like a file.
---
--- An empty list is well-formed: it is how an author says there are none.
---@param value any  a font entry's `main.license`, as declared
---@return string|nil  what is wrong with it, phrased to follow the font's key
function registry.license_list_problem(value)
  if type(value) ~= "table" then
    return "is a " .. type(value) .. ", not a list"
  end

  local keys, numbered = 0, 0
  for k in pairs(value) do
    keys = keys + 1
    if type(k) == "number" then
      numbered = numbered + 1
    end
  end
  if keys ~= #value then
    -- A blank `- ` item leaves a gap rather than a key, and the two mistakes
    -- take different corrections, so they are not reported as one.
    return keys == numbered and "has an entry with no filename" or "is a mapping, not a list"
  end

  for _, name in ipairs(value) do
    if type(name) ~= "string" then
      return "names a " .. type(name) .. " where a filename belongs"
    elseif name == "" then
      return "names an empty filename"
    else
      local basename = name:match("[^/]*$")
      if basename == "" or basename == "." or basename == ".." then
        return "names '" .. name .. "', which is a directory rather than a file"
      end
    end
  end
  return nil
end

--- The license files a font declares, in declaration order and without repeats.
--- The one enumeration of a font's terms, as variant_files is of its binaries:
--- a name listed twice is one file, and every pass that walks this agrees on
--- how many entries it stands for. A value of the wrong shape enumerates as
--- none, so no caller can walk what license_list_problem rejects.
---@param main table  a font entry's `main`
---@return string[] files  license filenames, resolved against main.path by the caller
function registry.license_files(main)
  if registry.license_list_problem(main.license) then
    return {}
  end
  local seen, files = {}, {}
  for _, name in ipairs(main.license) do
    if not seen[name] then
      seen[name] = true
      files[#files + 1] = name
    end
  end
  return files
end

--- The name a license file takes when it is packaged beside the font it
--- covers: the font's staged name, then the license's basename held to the
--- characters a staged name may hold.
---
--- Packaging flattens — a font and its texts land in one namespace addressed
--- by bare basename — so the prefix is the only thing binding a text to its
--- binary. It also sorts them together, since `.` precedes every letter and
--- digit.
---
--- Across font files the result is unique for free, since each stages under a
--- name of its own. Texts sharing a staged name — two of one font, or of two
--- entries naming one file — are told apart only by their own names, and the
--- reduction below can land two of them on one result. The declared-terms
--- check reports that within an entry; across entries the first text under a
--- name ships.
---
--- The license keeps its own name, reduced only where it must be, because one
--- of them is not ours to choose: libertine's LICENCE.txt names its GPL.txt,
--- and a reader following that reference has to find it under that name.
---
--- `.txt` closes every name that does not already end in it. A packager that
--- types a file by its extension has no entry for .rst, .adoc or .pod and
--- records no type at all, which validators reject — so the name is held to
--- the one extension such a table is certain to carry.
---@param font_file string     the font's staged name (staged_name)
---@param license_file string  the license as main.license names it, a path under main.path
---@return string  the basename the license takes beside the font
function registry.license_archive_name(font_file, license_file)
  local own = license_file:match("[^/]*$"):gsub(UNSAFE, "_")
  local name = font_file .. "." .. own
  if not own:lower():find("%.txt$") then
    name = name .. ".txt"
  end
  return name
end

-- ── Derived command names ────────────────────────────────────────────
-- Each font's LaTeX \newfontfamily command is derived from its key, never
-- authored: \keystonefont + the key reduced to a control-word body
-- (kast.latex.control_word), made unique against the others (identifiers.make_unique).
-- The `font` infix namespaces them: handler macros are \keystone<name> (e.g.
-- \keystonesource) without the infix, so \keystonefont<name> stays clear of them.
-- (The make_unique guard sees only other fonts, not those preamble macros.)
-- The key's shape is unconstrained, so distinct keys can reduce to the same base
-- (dejavu-serif, dejavuserif both → \keystonefontdejavuserif); suffix disambiguates.

--- The \newfontfamily command for the font at `key`, claimed in `seen`.
---@param key string                 the font's registry key
---@param seen table<string, any>    commands already claimed (mutated)
---@return string
local function derive_command(key, seen)
  return identifiers.make_unique(seen, kast.latex.command("keystonefont" .. kast.latex.control_word(key)))
end

-- Built-in keys are curated collision-free, so deriving them first claims the
-- canonical base names; user fonts (below) then suffix around the built-ins
-- rather than displacing one. Sorted for reproducible suffix assignment.
-- builtin_keys is captured here, before any user fonts merge in, so
-- builtin_font_files() enumerates only the fonts baked into the image.
local builtin_keys = {}
local seen_commands = {}
for key, entry in collections.sorted_pairs(registry.fonts) do
  entry.command = derive_command(key, seen_commands)
  table.insert(builtin_keys, key)
end

--- Whether a path names a file this process can read. A directory opens like a
--- file, so it is ruled out by the one thing a file cannot do: hold a child
--- entry. Reading a byte would not serve — an empty file is already at EOF, and
--- a font or a license of no bytes is still something the author put there.
---@param path string
---@return boolean
local function readable_file(path)
  local fh = io.open(path, "r")
  if not fh then
    return false
  end
  fh:close()

  local as_directory = io.open(path .. "/.", "r")
  if not as_directory then
    return true
  end
  as_directory:close()
  return false
end

-- ── Declaration problems ─────────────────────────────────────────────
-- What the checks below find wrong they collect here rather than reporting.
--
-- Pandoc gives each Lua filter its own interpreter, so this module loads fresh
-- per filter and the merge runs again in every one, reaching the same verdict
-- each time — a merge that spoke would repeat itself once per pass. Skipping
-- the bad entry still happens in all of them, or the registry would differ
-- between passes. Only the telling waits for an owner: the shortcuts compile
-- drains it, once per build and before it judges a font name, so a font a
-- shortcut names and the registry left out has its reason printed first.

---@type Callout[]
registry.declaration_problems = {}

--- Report what the checks below found wrong with a font declaration.
--- Called once, by the pass that owns them.
function registry.report_declaration_problems()
  errors.warn_all(registry.declaration_problems)
end

--- Hold a problem with a font declaration for report_declaration_problems.
---@param callout Callout
local function note_problem(callout)
  table.insert(registry.declaration_problems, callout)
end

-- ── User-supplied fonts ──────────────────────────────────────────────
-- Merge user fonts from the hop at KEYSTONE_USER_FONTS.
-- publish.sh hops fonts/fonts-registry.yaml into Lua (read_font_registry_yaml)
-- and exports KEYSTONE_USER_FONTS (path to the hop) and
-- KEYSTONE_USER_FONTS_DIR (container path to font files, used as default
-- main.path). Each entry is validated (required fields, file existence) before
-- insertion. Built-in keys cannot be overridden — collisions are noted and the
-- entry skipped.

--- The fold canonical applies, by its text.fold name. A validator judging a
--- font name folds by the same name, so the two compare alike.
registry.fold = "casefold"

--- Canonicalize a font name to its registry-key form, by `registry.fold` — the
--- one place font-name normalization lives, so every lookup and comparison
--- agrees.
---@param name string  a raw font name (author metadata or content attribute)
---@return string  the canonical registry key
function registry.canonical(name)
  return text.fold(registry.fold)(name)
end

-- The author's file, as messages name it.
local USER_REGISTRY = "fonts/fonts-registry.yaml"

--- The callouts refusing what the registry's hop holds that no font can be
--- read from, all at once. A null passes: in the registry it reads as a field
--- left out.
---@param hop Hop
---@return Callout[]
local function hop_refusals(hop)
  local refusals = {}
  local lists = yaml.lists_of(hop)
  if hop.documents > 1 then
    refusals[#refusals + 1] = {
      problem = USER_REGISTRY .. " holds more than one YAML document",
      remedy = "Merge the documents into one map, and delete any that is only a null.",
      see = "https://keystone.knight-owl.dev/errors/invalid-yaml/#your-file-holds-more-than-one-document",
    }
  end
  if hop.defined ~= nil and not yaml.is_map(hop.defined, {}, lists) then
    refusals[#refusals + 1] = {
      problem = USER_REGISTRY .. " isn't a map of font names to entries",
      see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
    }
  end
  if #hop.duplicates > 0 then
    refusals[#refusals + 1] = {
      problem = USER_REGISTRY .. " repeats a key within one map",
      offenders = yaml.path.show_sorted(hop.duplicates),
      because = "Only the last of a repeated key would be kept.",
      remedy = "Keep one of each.",
      see = "https://keystone.knight-owl.dev/errors/invalid-yaml/#a-key-set-twice",
    }
  end
  if #hop.complex_keys > 0 then
    refusals[#refusals + 1] = {
      problem = USER_REGISTRY .. " uses a list or a map as a key",
      offenders = yaml.path.show_sorted(hop.complex_keys),
      because = "A key names a font or a field, so it is text.",
      see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
    }
  end
  return refusals
end

--- What to do about a font file field left empty.
---@param field string  the `main` field, as font_files names it
---@return string
local function empty_field_remedy(field)
  if field == "file" then
    return "Name the family's regular file: main.file is"
      .. " required, and it is what every other variant falls back to."
  elseif field:find("^small_caps%.") then
    return "Name the small-caps file, or remove the field to leave that style without small caps."
  end
  return "Name the variant's file, or remove the field to let the variant fall back to the regular."
end

--- Drop a `small_caps` that isn't a map of styles to files, and say so. The font
--- stays usable without it.
---@param written string  the font's key, as the author wrote it
---@param main table      the entry's `main`
---@param lists table     the hop's lists, from yaml.lists_of
local function check_small_caps(written, main, lists)
  if main.small_caps == nil or yaml.is_map(main.small_caps, { written, "main", "small_caps" }, lists) then
    return
  end
  main.small_caps = nil
  note_problem({
    problem = "user font '" .. written .. "' has a main.small_caps that isn't a map",
    effect = "The font loads without its small-caps files.",
    remedy = "Name a file for each style that has one, under small_caps: regular, bold, italic or bold_italic.",
    see = "https://keystone.knight-owl.dev/writing/typography/#small-caps-files",
  })
end

--- Drop a `credit` that isn't a line of text, and say so. The font still loads.
---@param written string  the font's key, as the author wrote it
---@param main table      the entry's `main`
local function check_credit(written, main)
  if main.credit == nil or type(main.credit) == "string" and not text.blank(main.credit) then
    return
  end
  main.credit = nil
  note_problem({
    problem = "user font '" .. written .. "' has a main.credit that isn't a line of text",
    effect = "The font loads without it, so the build won't check for the credit.",
    remedy = "Write the credit the font's license asks for, in quotes.",
    see = "https://keystone.knight-owl.dev/writing/typography/#a-credit-for-the-font",
  })
end

local user_fonts_dir = env_io.optional_env("KEYSTONE_USER_FONTS_DIR")
local user_fonts_path = env_io.optional_env("KEYSTONE_USER_FONTS")
if user_fonts_path then
  local loader, load_err = loadfile(user_fonts_path, "t", {})
  if not loader then
    errors.fatal({
      problem = "fonts.registry: failed to load user fonts",
      verbatim = load_err,
    })
    error("unreachable")
  end
  local hop = loader()
  local refusals = hop_refusals(hop)
  if #refusals > 0 then
    errors.fatal_each(refusals)
  end
  local user_data = hop.defined
  local lists = yaml.lists_of(hop)

  if user_data then
    for written, entry in collections.sorted_pairs(user_data) do
      -- Every lookup canonicalizes, so the key is stored canonical; messages
      -- name it as written.
      local key = registry.canonical(written)
      -- Collision guard: built-in fonts take precedence
      if registry.fonts[key] then
        note_problem({
          problem = "user font '" .. written .. "' collides with a built-in",
          effect = "The font is skipped.",
          see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
        })
      elseif not yaml.is_map(entry, { written }, lists) then
        note_problem({
          problem = "user font '" .. written .. "' isn't a map of its fields",
          effect = "The font is skipped.",
          see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
        })
      elseif entry.main ~= nil and not yaml.is_map(entry.main, { written, "main" }, lists) then
        note_problem({
          problem = "user font '" .. written .. "' has a main that isn't a map",
          effect = "The font is skipped.",
          see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
        })
      elseif not entry.main or not entry.main.file then
        note_problem({
          problem = "user font '" .. written .. "' is missing main.file",
          effect = "The font is skipped.",
          see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
        })
      elseif not entry.css then
        note_problem({
          problem = "user font '" .. written .. "' is missing css",
          effect = "The font is skipped.",
          see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
        })
      elseif not (entry.main.path or user_fonts_dir) then
        -- Every font must be path-bearing; without an explicit path and no
        -- mount point to default to, there is nothing to embed.
        note_problem({
          problem = "user font '" .. written .. "' has no path and KEYSTONE_USER_FONTS_DIR is unset",
          effect = "The font is skipped.",
        })
      else
        -- Default path to the user fonts mount point
        if not entry.main.path then
          entry.main.path = user_fonts_dir
        end

        -- Validate font files exist on disk
        local invalid = false
        for _, declared in ipairs(registry.font_files(entry.main)) do
          if type(declared.file) ~= "string" then
            note_problem({
              problem = "user font '" .. written .. "' has a main." .. declared.field .. " that isn't a filename",
              effect = "The font is skipped.",
              see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
            })
            invalid = true
            break
          end
          -- An empty value is not an omitted variant: yq carries `bold:` through
          -- as nil, which reads as absent, but `bold: ""` as a string that
          -- resolves to the fonts directory itself and so passes an existence
          -- check. Naming it here is the only place the author learns which.
          if declared.file == "" then
            note_problem({
              problem = "user font '" .. written .. "' leaves main." .. declared.field .. " empty",
              effect = "The font is skipped.",
              remedy = empty_field_remedy(declared.field),
              see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
            })
            invalid = true
            break
          end
          if not readable_file(entry.main.path .. declared.file) then
            note_problem({
              problem = string.format(
                "user font '%s' has no %s file at %s%s",
                written,
                declared.field,
                entry.main.path,
                declared.file
              ),
              effect = "The font is skipped.",
              see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
            })
            invalid = true
            break
          end
        end

        if not invalid then
          check_small_caps(written, entry.main, lists)
          check_credit(written, entry.main)

          -- `license: OFL.txt` is the natural single-file spelling, so the
          -- shape is worth checking. Neither a bad shape nor a name pointing
          -- at nothing disqualifies the font: the entry stays usable and only
          -- the terms go unshipped. Both wait until the font has survived,
          -- since a font being dropped needs no advice about terms it will
          -- not travel under.
          local shape = registry.license_list_problem(entry.main.license)
          if entry.main.license ~= nil and shape then
            note_problem({
              problem = "font '" .. written .. "' license " .. shape,
              because = "A font can come with more than one license file, so"
                .. " main.license is always a list. Each entry names a file"
                .. " in your fonts directory.",
              effect = "The font ships without its license.",
              remedy = "Write main.license as a list, one filename per entry.",
              see = "https://keystone.knight-owl.dev/errors/missing-font-license/#a-declaration-that-is-not-a-list-of-filenames",
            })
          end

          local shipped_licenses = {}
          for _, license in ipairs(registry.license_files(entry.main)) do
            if readable_file(entry.main.path .. license) then
              table.insert(shipped_licenses, license)
            else
              note_problem({
                -- Named as the author wrote it, where the variant warning above
                -- prints the resolved path: this one is quoted in the manual,
                -- and a container path is neither reproducible there nor
                -- somewhere the author can go and look.
                problem = "font '" .. written .. "' has no license file named " .. license,
                effect = "The font ships without its license.",
                remedy = "Check the name against the file in your fonts directory, or drop it from main.license.",
                see = "https://keystone.knight-owl.dev/errors/missing-font-license/#a-license-that-cannot-be-read",
              })
            end
          end
          -- What survives replaces the declaration, so nothing downstream
          -- reaches for a file that is not there. A declaration of the wrong
          -- shape is left as the author wrote it: the pass that reports it
          -- needs to see it.
          if shape == nil then
            entry.main.license = shipped_licenses
          end

          -- command is derived, not author-settable; warn on a stray value
          -- rather than dropping it silently.
          if entry.command then
            note_problem({
              problem = "user font '" .. written .. "' sets 'command'",
              effect = "'command' is derived, so the value is ignored.",
              see = "https://keystone.knight-owl.dev/writing/typography/#custom-fonts",
            })
          end
          -- Derive against the built-in-seeded set, so a key that reduces to a
          -- built-in's command gets a suffix instead of displacing it.
          entry.command = derive_command(key, seen_commands)
          registry.fonts[key] = entry
        end
      end
    end
  end
end

-- ── Declared terms ───────────────────────────────────────────────────
-- Every font must say what it travels under, or say there is nothing to say.
--
-- Over the merged registry, so it covers the built-ins too: a fork that adds a
-- family to the table above is the case this catches, and the image build's
-- own refusal reads as a stack trace.
--
-- Checked for every format rather than only where the text ships. One
-- manuscript targets them all, so a declaration is either true or it is not,
-- and a project that builds one format today would otherwise hold the mistake
-- until the day it built another.
--
-- Absent and empty are different answers. No main.license is a font nobody has
-- said anything about; an empty list is the author saying there is nothing to
-- ship, which only they can know.
for _, key in ipairs(collections.sorted_keys(registry.fonts)) do
  local main = registry.fonts[key].main

  -- Two names can close as one entry — LICENSE and LICENSE.txt both reach
  -- .LICENSE.txt, as do `OFL 1.txt` and OFL_1.txt — and one text would then
  -- stand in for the other. Compared without case: the filesystems a book is
  -- unpacked onto do not all keep it. Every text of one font file takes its
  -- staged name as a prefix, so closing the bare name compares the whole entry.
  --
  -- What survives replaces the declaration, so nothing downstream reaches for
  -- a name that was never going to arrive.
  local kept, taken = {}, {}
  for _, license in ipairs(registry.license_files(main)) do
    local entry = registry.license_archive_name("", license):lower()
    if taken[entry] then
      note_problem({
        problem = "font '" .. key .. "' names two licenses that cannot be told apart",
        offenders = { taken[entry], license },
        because = "Keystone keeps only letters, digits, '.', '_' and '-' in a"
          .. " license name, and adds .txt where it is missing, so two names"
          .. " can end up the same. Case is ignored too, because not every"
          .. " filesystem keeps it.",
        effect = "One of the two files ships and the other does not.",
        remedy = "Rename one of the files, and the entry that names it, so the two stay apart.",
        see = "https://keystone.knight-owl.dev/errors/missing-font-license/#two-licenses-that-take-one-name",
      })
    else
      taken[entry] = license
      kept[#kept + 1] = license
    end
  end
  -- Only a list is rewritten. A declaration of the wrong shape enumerates as
  -- none, so `kept` is empty against a value that may have no length at all —
  -- and the pass that reports the shape needs to see it as the author wrote it.
  if type(main.license) == "table" and #kept ~= #main.license then
    main.license = kept
  end

  if main.license == nil then
    note_problem({
      problem = "font '" .. key .. "' declares no license",
      because = "A font usually comes with a license file that has to be"
        .. " included wherever the font is. Keystone cannot tell which file"
        .. " that is until the entry names it.",
      effect = "Books that embed this font will not include its license.",
      remedy = "Name the license file in the entry's main.license. Write an"
        .. " empty list where the font is yours and there is nothing to"
        .. " pass on.",
      see = "https://keystone.knight-owl.dev/errors/missing-font-license/#a-font-that-declares-no-license",
    })
  end
end

-- ── Staged names ─────────────────────────────────────────────────────
-- A staged name tells two files apart by a digest of their paths, which two
-- files can share, however rarely. One would then stand in for the other in
-- every format, so it stops the build here, once, rather than in whichever
-- format happens to stage both. Compared without case, as an archive's names
-- are.
local staged_sources = {}
for _, key in ipairs(collections.sorted_keys(registry.fonts)) do
  local main = registry.fonts[key].main
  for _, declared in ipairs(registry.font_files(main)) do
    local name = registry.staged_name(main, declared.file)
    local source = main.path .. declared.file
    local claimed = staged_sources[name:lower()]
    if claimed and claimed ~= source then
      error("fonts.registry: " .. claimed .. " and " .. source .. " both stage as " .. name, 0)
    end
    staged_sources[name:lower()] = source
  end
end

-- ── Owned default ────────────────────────────────────────────────────
-- Keystone's default document font. Unset and unknown fontfamily values
-- resolve here, so output never rides the engine's implicit default (which can
-- shift across engine/Pandoc versions). Must be a built-in key — user fonts
-- may be absent.
registry.default = "latin-modern"

-- Keystone's default code/monospace font. Unset and unknown monofont values
-- resolve here, so PDF/EPUB never ride XeLaTeX's implicit \ttfamily choice.
-- Must be a built-in key.
registry.mono_default = "latin-modern-mono"

--- True when `name` names a key in the composed registry (built-in or user
--- font). Compared via registry.canonical, so matching is case-insensitive.
---@param name string|nil  candidate registry key
---@return boolean
function registry.is_font(name)
  return name ~= nil and registry.fonts[registry.canonical(name)] ~= nil
end

--- Resolve an author font value (fontfamily or monofont) to a registry key;
--- unset (nil/empty) and unknown both fall back to default_key — one rule so
--- every path agrees. Returns the canonical key so all consumers embed and
--- declare the same font. Warning on an unknown value is the caller's job; this
--- is the pure resolution.
---@param value string|nil       raw author font value
---@param default_key string|nil owned fallback (defaults to registry.default)
---@return string  a valid registry key
function registry.resolve_family(value, default_key)
  if value ~= nil and registry.is_font(value) then
    return registry.canonical(value)
  end
  return default_key or registry.default
end

--- List every built-in font file as paths relative to FONTS_ROOT — the single
--- source of truth for which files the runtime image carries. User fonts are
--- excluded; they mount at publish time.
---@return string[] files  relative paths under FONTS_ROOT; sorted and duplicate-free
function registry.builtin_font_files()
  local seen, files = {}, {}
  for _, key in ipairs(builtin_keys) do
    local main = registry.fonts[key].main
    -- Built-in paths are built from FONTS_ROOT, so stripping it yields the
    -- subtree; a registry-integrity test locks that invariant.
    local rel = main.path:sub(#FONTS_ROOT + 1)
    for _, declared in ipairs(registry.font_files(main)) do
      if not seen[rel .. declared.file] then
        seen[rel .. declared.file] = true
        table.insert(files, rel .. declared.file)
      end
    end
  end
  table.sort(files)
  return files
end

--- List every built-in license file as paths relative to FONTS_ROOT — the
--- companion to builtin_font_files(), and what the image stages beside the
--- binaries. Entries sharing a package directory name the same file, so the
--- list is deduplicated; user fonts are excluded, as there.
---@return string[] files  relative paths under FONTS_ROOT; sorted and duplicate-free
function registry.builtin_license_files()
  local seen, files = {}, {}
  for _, key in ipairs(builtin_keys) do
    local main = registry.fonts[key].main
    -- Defensive, like fontspec_options' path guard: the suite asserts every
    -- built-in declares its terms, so reaching this is a malformed entry.
    local problem = registry.license_list_problem(main.license)
    if problem then
      error("builtin_license_files: font '" .. key .. "' license " .. problem)
    end
    local rel = main.path:sub(#FONTS_ROOT + 1)
    for _, name in ipairs(registry.license_files(main)) do
      if not seen[rel .. name] then
        seen[rel .. name] = true
        table.insert(files, rel .. name)
      end
    end
  end
  table.sort(files)
  return files
end

--- Build the fontspec options for a font spec, Path=, BoldFont= and the rest, and
--- the regular's file. Small caps go with the style they belong to; a style that
--- has only small caps takes the regular as its file. Files are named as staged in
--- `staging`, never as the author wrote them (staged_name). Every registry entry
--- has a path, which its staged names come from, so one without is malformed and
--- stops here with a clear message.
---@param spec table      Font spec, as an entry's `main`
---@param staging string  the folder the build staged the files in, ending in /
---@return string[] options  key={value} options, Path first
---@return string file       the regular's staged name
function registry.fontspec_options(spec, staging)
  if not spec.path or spec.path == "" then
    error("fontspec_options: font '" .. tostring(spec.file) .. "' has no path")
  end

  local options = { kast.latex.keyval("Path", staging) }
  for _, variant in ipairs(VARIANT_FIELDS) do
    local file = spec[variant.field] or (has_small_caps(spec, variant.field) and spec.file)
    if variant.fontspec and file then
      table.insert(options, kast.latex.keyval(variant.fontspec, registry.staged_name(spec, file)))
    end
  end
  for _, declared in ipairs(small_caps_files(spec)) do
    local small_caps = kast.latex.keyval("SmallCapsFont", registry.staged_name(spec, declared.file))
    table.insert(options, kast.latex.keyval(declared.fontspec, small_caps))
  end

  return options, registry.staged_name(spec, spec.file)
end

--- A fontspec declaration `\<command>{<lead>}[<options>]{<file>}` for `spec`.
---@param command string   fontspec's command, no backslash
---@param spec table       Font spec, as fontspec_options takes it
---@param staging string   the folder the build staged the files in
---@param lead string[]|nil  required groups ahead of the options
---@return string
local function fontspec_declaration(command, spec, staging, lead)
  local options, file = registry.fontspec_options(spec, staging)
  return kast.latex.command(command, { lead = lead, opts = options, args = { file } })
end

--- Build a \newfontfamily declaration for a registered font.
---@param name string     Registry key (e.g. "libertine")
---@param staging string  the folder the build staged the files in
---@return string|nil  LaTeX declaration, or nil if not found
function registry.newfontfamily(name, staging)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  return fontspec_declaration("newfontfamily", font.main, staging, { font.command })
end

--- Build a \setmainfont declaration for a registered font.
---@param name string     Registry key
---@param staging string  the folder the build staged the files in
---@return string|nil  LaTeX declaration, or nil if not found
function registry.setmainfont(name, staging)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  return fontspec_declaration("setmainfont", font.main, staging)
end

--- Build a \setsansfont declaration for a font's suite companion.
---@param name string     Registry key
---@param staging string  the folder the build staged the files in
---@return string|nil  LaTeX declaration, or nil if no sans companion
function registry.setsansfont(name, staging)
  local font = registry.fonts[name]
  if not font or not font.sans then
    return nil
  end

  local companion = registry.fonts[font.sans]
  if not companion then
    return nil
  end

  return fontspec_declaration("setsansfont", companion.main, staging)
end

--- Build a \setmonofont declaration for a registered font.
---@param name string     Registry key
---@param staging string  the folder the build staged the files in
---@return string|nil  LaTeX declaration, or nil if not found
function registry.setmonofont(name, staging)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  return fontspec_declaration("setmonofont", font.main, staging)
end

--- Build the full LaTeX font preamble for header-includes.
--- Emits \setmainfont (+ optional \setsansfont companion) for the family and
--- \setmonofont for the code font, then sorted \newfontfamily declarations for
--- every registered font. The caller resolves both to valid keys beforehand, so
--- the guards here are defensive: an unrecognized key yields no \set*font.
---@param fontfamily string|nil  Resolved registry key for the main font
---@param monofont string|nil    Resolved registry key for the code font
---@param staging string         the folder the build staged the files in
---@return string  LaTeX preamble text
function registry.latex_preamble(fontfamily, monofont, staging)
  local decls = {}

  if fontfamily and registry.fonts[fontfamily] then
    table.insert(decls, registry.setmainfont(fontfamily, staging))

    local sans = registry.setsansfont(fontfamily, staging)
    if sans then
      table.insert(decls, sans)
    end
  end

  if monofont and registry.fonts[monofont] then
    table.insert(decls, registry.setmonofont(monofont, staging))
  end

  -- \newfontfamily for ALL registered fonts (sorted for reproducible output).
  for key in collections.sorted_pairs(registry.fonts) do
    table.insert(decls, registry.newfontfamily(key, staging))
  end

  return kast.latex.lines(decls)
end

--- Have babel load `spec` as `family` in passages of `language`, and in a book
--- in it, telling the font the language.
---@param family "rm"|"sf"|"tt"
---@param spec table              Font spec, as fontspec_options takes it
---@param staging string          the folder the build staged the files in
---@param language FontLanguage
---@return string
local function babelfont(family, spec, staging, language)
  local options, file = registry.fontspec_options(spec, staging)
  return kast.latex.command("babelfont", { opts = { language.babel }, args = { family, file }, trail = options })
end

--- Have `font`'s command select a copy told of `language` while babel is in it
--- (includes/font-languages.tex).
---@param font table              a registry entry
---@param staging string          the folder the build staged the files in
---@param language FontLanguage
---@return string
local function font_in_language(font, staging, language)
  local lead = { language.babel, language.fontspec, font.command }
  return fontspec_declaration("keystonefontinlanguage", font.main, staging, lead)
end

--- Build the LaTeX telling every font of `language`, whose text the PDF then
--- keeps as typed beside what the fonts draw. It follows latex_preamble
--- and includes/font-languages.tex. A language is told only on asking, as a
--- font's rules for one can be worse than none: EB Garamond's German ones break
--- small caps.
---@param fontfamily string     Resolved registry key for the main font
---@param monofont string       Resolved registry key for the code font
---@param staging string        the folder the build staged the files in
---@param language FontLanguage
---@return string  LaTeX preamble text
function registry.language_preamble(fontfamily, monofont, staging, language)
  local main, mono = registry.fonts[fontfamily], registry.fonts[monofont]
  local sans = registry.fonts[main.sans]

  local decls = {
    kast.latex.command("keystonecopiedastyped", { args = { language.babel } }),
    babelfont("rm", main.main, staging, language),
  }
  if sans then
    table.insert(decls, babelfont("sf", sans.main, staging, language))
  end
  table.insert(decls, babelfont("tt", mono.main, staging, language))
  for _, font in collections.sorted_pairs(registry.fonts) do
    table.insert(decls, font_in_language(font, staging, language))
  end
  return kast.latex.lines(decls)
end

--- Build the set of used registry keys for selective @font-face emission.
--- Includes fontfamily (+ its sans companion), monofont, and any content_refs
--- that are valid registry keys. Unknown keys are silently dropped.
---@param fontfamily string|nil      Document fontfamily metadata value
---@param monofont string|nil        Document monofont metadata value
---@param content_refs table<string, any>|nil  Set of family keys found in content (keys are lowercase strings)
---@return table<string, true>       Set of used registry keys
function registry.build_used_fonts(fontfamily, monofont, content_refs)
  local used = {}

  if fontfamily and registry.fonts[fontfamily] then
    used[fontfamily] = true
    local companion = registry.fonts[fontfamily].sans
    if companion and registry.fonts[companion] then
      used[companion] = true
    end
  end

  if monofont and registry.fonts[monofont] then
    used[monofont] = true
  end

  if content_refs then
    for key in pairs(content_refs) do
      if registry.fonts[key] then
        used[key] = true
      end
    end
  end

  return used
end

--- A CSS rule setting `selector` in a registered font's stack.
---@param selector string
---@param name string  Registry key
---@return string|nil  CSS rule, or nil if not found
local function family_rule(selector, name)
  local font = registry.fonts[name]
  if not font then
    return nil
  end
  return kast.css.rule(selector, { { "font-family", font.css } })
end

--- Build a CSS rule for the font handler's EPUB/HTML class.
--- Returns e.g. '.font-family-libertine { font-family: "Linux Libertine", "Georgia", serif; }'
---@param name string  Registry key
---@return string|nil  CSS rule, or nil if not found
function registry.css_rule(name)
  return family_rule(".font-family-" .. name, name)
end

--- Extract the primary font-family name from a font's css field.
--- Returns the first double-quoted value, used as the font-family in @font-face.
--- Example: '"Linux Libertine", "Georgia", serif' → "Linux Libertine"
---@param name string  Registry key
---@return string|nil  Font-family name, or nil if not found
function registry.css_font_family_name(name)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  return kast.css.families(font.css)[1]
end

--- The system (host-installed) fallback font for a face: the second quoted
--- value of its css stack (the first is the canonical embedded name). DOCX/ODT
--- can't embed and name a single font rather than a stack, so they render in
--- this host substitute. Best-effort: it shows only where the reader's app has
--- it, else the app uses its own default. Faces with no second value (math,
--- ornaments) return nil.
--- Example: '"Linux Libertine", "Georgia", serif' → "Georgia"
---@param name string  Registry key
---@return string|nil  System (host) fallback font name, or nil if <2 css values
function registry.system_fallback(name)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  return kast.css.families(font.css)[2]
end

--- Build a style ID for a system font name (DOCX/ODT custom-style).
--- Lowercases and kebab-cases the font name for use as a colon-delimited ID.
--- Example: "Times New Roman" → "font:times-new-roman"
---@param font_name string  System font display name
---@return string  Style ID prefix
function registry.font_style_id(font_name)
  return "font:" .. font_name:lower():gsub(" ", "-")
end

--- A size's em value as text, the case-safe identifier in DOCX/ODT style IDs.
--- Example: "small" → "0.9", "Large" → "1.44"
---@param size_name string  Registry size name (case-sensitive)
---@return string|nil  Em value string, or nil if unknown
function registry.size_em_value(size_name)
  for _, entry in ipairs(registry.sizes) do
    if entry.name == size_name then
      return tostring(entry.em)
    end
  end
  return nil
end

--- Build a DOCX/ODT-safe style ID for a size name.
--- OOXML style lookups are case-insensitive, so names like large/Large/LARGE
--- collide. Uses the CSS em value as a unique, case-safe identifier.
--- Example: "small" → "size:0.9", "Large" → "size:1.44"
---@param size_name string  Registry size name (case-sensitive)
---@return string|nil  Style ID, or nil if unknown
function registry.size_style_id(size_name)
  local em = registry.size_em_value(size_name)
  if not em then
    return nil
  end
  return "size:" .. em
end

--- The @font-face rule naming one of a family's faces.
---@param family string  the name the rule declares
---@param variant { style: string, weight: string }
---@param staged string  the file's staged name
---@return string rule
local function font_face(family, variant, staged)
  return kast.css.rule("@font-face", {
    { "font-family", '"' .. family .. '"' },
    { "font-style", variant.style },
    { "font-weight", variant.weight },
    { "src", 'url("../fonts/' .. staged .. '")' },
  })
end

--- Build the @font-face rules naming a family's faces, one per variant.
---
--- A rule alone renders nothing: its src points into ../fonts/, which only a
--- format that embeds font files fills, under each file's staged name.
---@param name string  Registry key
---@return string[]|nil  @font-face rules, or nil if the key is unknown
function registry.css_font_faces(name)
  local font = registry.fonts[name]
  if not font then
    return nil
  end

  local family = registry.css_font_family_name(name)
  if not family then
    return nil
  end

  local rules = {}

  for _, v in ipairs(registry.variant_files(font.main)) do
    table.insert(rules, font_face(family, v, registry.staged_name(font.main, v.file)))
  end

  if #rules == 0 then
    return nil
  end
  return rules
end

--- Build a lookup table mapping family names to the LaTeX commands that select
--- them, user fonts included.
---@return table<string, string>  { libertine = "\\libertine", ... }
function registry.latex_family_map()
  local map = {}
  for name, font in pairs(registry.fonts) do
    map[name] = font.command
  end
  return map
end

--- Build a lookup table mapping size names to LaTeX commands.
---@return table<string, string>  { "tiny" = "\\tiny", ... }
function registry.latex_size_map()
  local map = {}
  for _, entry in ipairs(registry.sizes) do
    map[entry.name] = kast.latex.command(entry.name)
  end
  return map
end

--- Build CSS rules for all registered sizes.
---@return string[]  Array of CSS rule strings
function registry.css_size_rules()
  local rules = {}
  for _, entry in ipairs(registry.sizes) do
    table.insert(rules, kast.css.rule(".font-size-" .. entry.name, { { "font-size", kast.css.em(entry.em) } }))
  end
  return rules
end

--- Build the complete CSS stylesheet for EPUB/HTML output.
--- Includes body font (if fontfamily is a registry key), font-family class
--- rules, font-size class rules, and @font-face declarations (embed_fonts only).
--- When used_fonts is a table (set of keys), @font-face rules are generated
--- only for fonts in the set. When nil, generates for all.
--- CSS class rules stay unfiltered — they're one line each, and a class for a
--- non-embedded font still works via CSS fallback stack.
---@param fontfamily string|nil  Document fontfamily metadata value
---@param monofont string|nil    Document monofont metadata value
---@param embed_fonts boolean    Whether the format embeds font files (from format-registry)
---@param used_fonts table<string, any>|nil  Set of registry keys to emit @font-face for
---@return string|nil  Complete CSS text, or nil if no rules generated
function registry.css_stylesheet(fontfamily, monofont, embed_fonts, used_fonts)
  local rules = {}

  -- Body font: the CSS equivalent of \setmainfont for LaTeX.
  if fontfamily and registry.fonts[fontfamily] then
    table.insert(rules, family_rule("body", fontfamily))
  end

  -- Code font: the CSS equivalent of \setmonofont (code = inline, pre = block).
  if monofont and registry.fonts[monofont] then
    table.insert(rules, family_rule("code, pre", monofont))
  end

  -- Font keys sorted once, reused by both the class-rule and @font-face loops
  -- below for reproducible output.
  local font_keys = collections.sorted_keys(registry.fonts)

  -- Font-family class rules for div/span handler overrides.
  for _, key in ipairs(font_keys) do
    local rule = registry.css_rule(key)
    if rule then
      table.insert(rules, rule)
    end
  end

  -- Font-size class rules.
  for _, rule in ipairs(registry.css_size_rules()) do
    table.insert(rules, rule)
  end

  -- @font-face rules for formats that embed font files; publish.sh stages the
  -- files the rules point at. When used_fonts is provided, only fonts in the
  -- set get @font-face rules — the rest rely on their CSS fallback stacks.
  if embed_fonts then
    for _, key in ipairs(font_keys) do
      if not used_fonts or used_fonts[key] then
        local face_rules = registry.css_font_faces(key)
        if face_rules then
          for _, rule in ipairs(face_rules) do
            table.insert(rules, rule)
          end
        end
      end
    end
  end

  if #rules == 0 then
    return nil
  end
  return kast.css.stylesheet(rules)
end

return registry
