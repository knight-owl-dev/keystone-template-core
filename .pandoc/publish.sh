#!/usr/bin/env bash
set -euo pipefail

# publish.sh — Convert Markdown chapters into publishable document formats
#
# This is the core publishing engine of Keystone. It reads the chapter list
# from publish.txt, applies Lua filters for custom formatting (dialogs,
# page breaks, poems, etc.), and invokes Pandoc to produce the final output.
#
# All document metadata — title, author, layout, cover image, etc. — is read
# exclusively from pandoc.yaml (bind-mounted as user-metadata.yaml inside
# the container). Environment-variable metadata injection has been removed
# because the Pandoc CLI corrupts unicode when metadata is passed via -M
# flags; a YAML metadata file avoids this problem entirely.
#
# Supports PDF (via XeLaTeX), EPUB, DOCX, and ODT. keystone.lua settles the
# layout metadata before a writer sees it: papersize, geometry and fontsize are
# rewritten, and fontfamily and monofont consumed as registry keys. The page size
# joins the geometry list and papersize is cleared, so it no longer reaches
# \documentclass.
#
# Called by the Makefile's `publish` and `all` targets via
# docker compose run inside the Keystone container.
#
# Environment (input):
#   KEYSTONE_PROJECT          — project name for output filename (optional, default: keystone)
#   KEYSTONE_DEFINE_<name>    — build configurations: named symbol sets for
#                               conditional inclusion (declared in project.conf)
#   KEYSTONE_USING            — selected configuration name (optional; empty =
#                               plain build). Also suffixes the output filename
#   KEYSTONE_WARNINGS_AS_ERRORS — strict builds: true fails the build on any
#                               warning (default false; project.conf,
#                               overridable by the environment for CI)
#   KEYSTONE_LINT             — lint the manuscript before the build: true/false
#                               (default true; project.conf)
#   KEYSTONE_PROGRESS         — build progress detail: off/plain/auto/verbose
#                               (default auto; resolved and documented in
#                               .pandoc/lib/progress.sh)
#   KEYSTONE_HOOKS_TIMEOUT / KEYSTONE_HOOKS_CACHE / KEYSTONE_HOOKS_CACHE_MAX
#                             — hook settings, resolved and documented in
#                               .pandoc/lib/resolve-hooks.sh
#
# Environment (set by this script for Lua filters):
#   KEYSTONE_WARNING_SINK     — strict mode only: cross-process file the errors
#                               lib appends warnings to; checked post-build
#   KEYSTONE_DEFINED_SYMBOLS  — resolved active symbol set for ifdef/ifndef
#                               (selected configuration + the build's format symbol)
#   KEYSTONE_CSS_FONTS        — temp path for generated font CSS stylesheet
#   KEYSTONE_CSS_DIVS         — temp path for generated div handler CSS stylesheet
#   KEYSTONE_CSS_CODE_THEME   — temp path for generated code theme CSS stylesheet
#   KEYSTONE_CSS_JUSTIFY      — temp path for generated justify CSS stylesheet
#   KEYSTONE_CSS_INDENT       — temp path for generated indent CSS stylesheet
#   KEYSTONE_CODE_THEME       — resolved code theme name (default: tango)
#   KEYSTONE_TOC_DEPTH        — TOC depth in heading levels (default: 3)
#   KEYSTONE_SECNUMDEPTH      — deepest numbered heading level
#   KEYSTONE_SYSTEM_SET       — the system shortcuts the image build compiled
#   KEYSTONE_SHORTCUTS_COMPILED — temp path for the compiled shortcuts table
#   KEYSTONE_USER_FONTS       — path to the user font registry's hop (when present)
#   KEYSTONE_USER_FONTS_DIR   — container path to user font files
#   KEYSTONE_TARGET           — resolved target, which diagnostics name
#   KEYSTONE_JUSTIFY          — resolved justify boolean (1 = justified, 0 = ragged-right)
#   KEYSTONE_INDENT           — resolved indent boolean (1 = indented, 0 = no indent)
#   KEYSTONE_HEADER_RULE      — resolved header-rule boolean (1 = rule, 0 = none; PDF only)
#   KEYSTONE_TOC              — resolved toc boolean (1 = generate contents, 0 = none)
#   KEYSTONE_NUMBERSECTIONS   — resolved numbersections boolean (1 = number sections, 0 = none)
#   KEYSTONE_FONT_SCAN_OUTPUT — temp path for content font keys file (EPUB only)
#   KEYSTONE_PART_SCAN_OUTPUT — temp path for the file saying the book has parts
#                               (EPUB only)
#   KEYSTONE_MEDIA_DIR        — temp dir hook assets are written to (EPUB, with a
#                               hook wired)
#   KEYSTONE_FONT_ROWS        — temp path for the font staging rows (PDF, EPUB;
#                               set by stage-fonts.sh, as the next two are)
#   KEYSTONE_STAGED_FONTS     — folder the fonts are staged in, read as
#                               fontspec's Path
#   KEYSTONE_STAGED_LIST      — the staged links, one per line, an EPUB embeds
#   KEYSTONE_MATH_METHOD      — math method math-check probes with
#   KEYSTONE_FORMAT           — the requested output format, for hooks that
#                               pick an asset per format
#   KEYSTONE_HOOKS_DIR        — directory holding hook sockets (hooks only)
#                               The three settings above are re-exported here
#                               once resolved
#
# Usage: .pandoc/publish.sh [<format>]
#   <format>  — output format: pdf (default), epub, docx, or odt
#
# Output: ./artifacts/<project>-<target>[-<using>]-<date>.<format>
#   <target> is read from pandoc.yaml (default: book); <using> is the selected
#   build configuration, omitted for a plain build

# ── Modules ───────────────────────────────────────────────────────────
# Shell-side diagnostics: warn / fail / warnings_as_errors, and the
# setting_enabled reader. Sourced first so every message below routes through
# the WARN/ERROR helpers.
# shellcheck source=lib/diagnostics.sh
source .pandoc/lib/diagnostics.sh
# Stage reporting, and the owner of Pandoc's message stream — every Pandoc run
# below goes through it, so Pandoc's diagnostics reach the author in Keystone's
# vocabulary rather than its own.
# shellcheck source=lib/progress.sh
source .pandoc/lib/progress.sh
# shellcheck source=lib/resolve-hooks.sh
source .pandoc/lib/resolve-hooks.sh
# shellcheck source=lib/stage-fonts.sh
source .pandoc/lib/stage-fonts.sh
# shellcheck source=lib/require-valid-yaml.sh
source .pandoc/lib/require-valid-yaml.sh
# shellcheck source=lib/resolve-metadata.sh
source .pandoc/lib/resolve-metadata.sh
# shellcheck source=lib/resolve-symbols.sh
source .pandoc/lib/resolve-symbols.sh

# ── Invocation ────────────────────────────────────────────────────────
# generate timestamp
DATE=$(date +%Y%m%d)

# Wall-clock start, reported on the success line so the author sees what the
# build cost. Set before any resolution work so the total covers all of it.
BUILD_START=$(progress_now)

# validate arguments
FORMAT="${1:-pdf}"

# Pandoc supports many output formats, but each one we officially support must
# work correctly with the div handler system and Lua filters — limit to tested formats.
case "${FORMAT}" in
  pdf | epub | docx | odt) ;; # supported formats
  *)
    fail --problem "unsupported format '${FORMAT}'" \
      --choices pdf --choices epub --choices docx --choices odt \
      --code KC010
    ;;
esac

# fallback if KEYSTONE_PROJECT is not set
PROJECT="${KEYSTONE_PROJECT:-keystone}"

# set paths
FILE_LIST="publish.txt"
mkdir -p artifacts

# ── Temp workspace ────────────────────────────────────────────────────
# Temp workspace for intermediate files shared between publish.sh and Lua filters.
# Individual paths are exported so each consumer reads its location from the
# environment — no hardcoded /tmp paths in Lua.
KEYSTONE_TMPDIR="$(mktemp -d /tmp/keystone.XXXXXX)"
trap 'rm -rf "${KEYSTONE_TMPDIR}"' EXIT

KEYSTONE_CSS_FONTS="${KEYSTONE_TMPDIR}/fonts.css"
KEYSTONE_CSS_DIVS="${KEYSTONE_TMPDIR}/divs.css"
KEYSTONE_CSS_CODE_THEME="${KEYSTONE_TMPDIR}/code-theme.css"
KEYSTONE_CSS_JUSTIFY="${KEYSTONE_TMPDIR}/justify.css"
KEYSTONE_CSS_INDENT="${KEYSTONE_TMPDIR}/indent.css"
export KEYSTONE_CSS_FONTS KEYSTONE_CSS_DIVS \
  KEYSTONE_CSS_CODE_THEME KEYSTONE_CSS_JUSTIFY KEYSTONE_CSS_INDENT

# ── Warnings-as-errors (strict builds) ────────────────────────────────
# project.conf declares KEYSTONE_WARNINGS_AS_ERRORS (default false); CI overrides
# it with `make publish strict=true` (see the template Makefile). Strict mode is
# enforced per diagnostic source: the shell resolvers fail fast via
# diagnostics.sh; the lint via pandoc-lint's --strict; Pandoc's own warnings via
# the --fail-if-warnings added below; and the Lua filters via the warning-sink
# file checked after the build.
# warnings_as_errors interprets the flag once; the sink and the Pandoc flag are
# wired here only when strict.
STRICT_PANDOC_OPTS=()
if warnings_as_errors; then
  KEYSTONE_WARNING_SINK="${KEYSTONE_TMPDIR}/warnings.sink"
  export KEYSTONE_WARNING_SINK
  STRICT_PANDOC_OPTS=(--fail-if-warnings)
fi

# ── Shortcuts ─────────────────────────────────────────────────────────
# The image build compiled and checked the system shortcuts; the project's join
# them in § Shortcut compile. A missing, empty or comments-only shortcuts.yaml
# is an empty project table.
KEYSTONE_SYSTEM_SET=".pandoc/system-set.json"
if [[ ! -s "${KEYSTONE_SYSTEM_SET}" ]]; then
  fail --problem "system-set.json is missing or empty in the image"
fi
KEYSTONE_SHORTCUTS_COMPILED="${KEYSTONE_TMPDIR}/shortcuts.json"
export KEYSTONE_SYSTEM_SET KEYSTONE_SHORTCUTS_COMPILED

SHORTCUTS_HOP="${KEYSTONE_TMPDIR}/shortcuts-hop.lua"
read_shortcuts_yaml shortcuts.yaml "${SHORTCUTS_HOP}"

# The author's file, when there is one. The lint takes it, so its findings
# point at the author's lines.
USER_SHORTCUTS=""
if [[ -f "shortcuts.yaml" ]]; then
  USER_SHORTCUTS="shortcuts.yaml"
fi

# ── User font registry ────────────────────────────────────────────────
# Optional user-defined fonts in fonts/fonts-registry.yaml, with font
# files in fonts/. Converted to Lua for the font registry lib.
USER_FONTS_LUA="${KEYSTONE_TMPDIR}/fonts-registry.lua"
read_font_registry_yaml "fonts/fonts-registry.yaml" "${USER_FONTS_LUA}"
if [[ -f "${USER_FONTS_LUA}" ]]; then
  export KEYSTONE_USER_FONTS="${USER_FONTS_LUA}"
fi

KEYSTONE_USER_FONTS_DIR="/keystone/fonts/"
export KEYSTONE_USER_FONTS_DIR

# ── Metadata ──────────────────────────────────────────────────────────
# user-metadata.yaml is pandoc.yaml on the host, bind-mounted by compose.
# Validated early because metadata is read from it below.
require_user_metadata_yaml

# Read + normalize all document metadata in one pass: one yq read of the user
# file + one of the resolved target file. Exports the KEYSTONE_* values this
# script and the Lua filters consume; validates the target file exists.
resolve_metadata .pandoc/metadata/user-metadata.yaml .pandoc/metadata

# Resolve the selected build configuration into KEYSTONE_DEFINED_SYMBOLS (the
# set the ifdef/ifndef handlers read). Symbols are build config, not document
# metadata — sourced from the environment (project.conf), not user-metadata.yaml.
resolve_symbols "${FORMAT}"

METADATA="${KEYSTONE_TARGET}.yaml"

# ── Output ────────────────────────────────────────────────────────────
# Suffix the output filename with the configuration name so editions (e.g. a
# private vs public build) don't clobber each other in artifacts/.
USING_SUFFIX=""
if [[ -n "${KEYSTONE_USING:-}" ]]; then
  USING_SUFFIX="-${KEYSTONE_USING}"
fi
OUTPUT="artifacts/${PROJECT}-${KEYSTONE_TARGET}${USING_SUFFIX}-${DATE}.${FORMAT}"

# Announce the build here, where the target and format are first both known, so
# it heads the stage lines rather than landing among them.
echo "Publishing target: '${KEYSTONE_TARGET}' | format: ${FORMAT}"

# Promote-on-success: build into staging (the tmpdir, auto-wiped by the EXIT
# trap), then move into artifacts/ only on a clean build — and, in strict mode,
# only when the warning sink stayed empty. A failed or warning-tripped build
# thus writes no new artifact (a prior same-day build keeps its date-stamped
# file). mv across tmpfs → the artifacts bind mount is a copy, negligible for a
# book-sized file.
STAGED_OUTPUT="${KEYSTONE_TMPDIR}/$(basename "${OUTPUT}")"

# ── Manuscript files ──────────────────────────────────────────────────
# Read the file list, ignoring comments and blank lines
file_content=$(grep -Ev '^\s*#|^\s*$' "${FILE_LIST}" || true)
if [[ -z "${file_content}" ]]; then
  fail --problem "'${FILE_LIST}' is empty" \
    --remedy "Add your chapter files." \
    --code KM001
fi
readarray -t FILES <<< "${file_content}"

# Checked here, before any tool reads them, so a typo reads the same whichever
# would have tripped first, and every missing chapter is named in one pass.
missing=()
for file in "${FILES[@]}"; do
  if [[ ! -f "${file}" ]] || [[ ! -r "${file}" ]]; then
    missing+=(--offenders "${file}")
  fi
done
if [[ ${#missing[@]} -gt 0 ]]; then
  fail --problem "${FILE_LIST} names chapters that are missing or unreadable:" \
    "${missing[@]}" \
    --remedy "Correct each path, relative to the project root, or remove its line." \
    --code KM002
fi

# ── Project name ──────────────────────────────────────────────────────
# After the manuscript checks: under strict mode this warning ends the build,
# and a missing chapter is the more basic thing to report first.
if [[ "${PROJECT}" == "keystone" ]]; then
  warn --problem "the project name is still the default \"keystone\"" \
    --remedy "Set KEYSTONE_PROJECT, in project.conf or your environment, to name" \
    --remedy "your own output." \
    --code KC016
fi

# ── Shortcut compile ──────────────────────────────────────────────────
# Ahead of the lint, so a broken table reports from the compiler that owns the
# schema rather than as lint findings.
if ! progress_phase "Compiling your shortcuts" \
  pandoc lua .pandoc/filters/shortcuts-compile.lua project \
  "${SHORTCUTS_HOP}" "${KEYSTONE_SHORTCUTS_COMPILED}"; then
  progress_fail --problem "publishing failed while compiling your shortcuts" \
    --code KP001
fi

# ── Lint ──────────────────────────────────────────────────────────────
# pandoc-lint reads the source before Pandoc does, so each problem gets a file,
# line and column, which nothing after Pandoc's reader has. FILES go in Pandoc's
# order: a definition in one chapter serves the rest. Its errors are misreads
# Pandoc lets through without a word, so they stop a lenient build too; its
# warnings stop a strict one. Metadata belongs in pandoc.yaml, hence
# --no-metadata.
#
# It also writes its tree, with each element's position in an attribute.
# positions.lua gives those positions to the book, so that later diagnostics can
# name a line and quote it. lib/citation/ owns the attribute.
KEYSTONE_LINTED_TREE="${KEYSTONE_TMPDIR}/linted.json"
export KEYSTONE_LINTED_TREE
if setting_enabled KEYSTONE_LINT true; then
  LINT_OPTS=(--no-metadata "--tree=${KEYSTONE_LINTED_TREE}" --tree-pos=keystone/at)
  if [[ -n "${USER_SHORTCUTS}" ]]; then
    LINT_OPTS+=("--shortcuts=${USER_SHORTCUTS}")
  fi
  if warnings_as_errors; then
    LINT_OPTS+=(--strict)
  fi
  lint_status=0
  progress_relay "Linting your manuscript" \
    pandoc-lint "${LINT_OPTS[@]}" "${FILES[@]}" || lint_status=$?
  # 1 is a finding, or a crash exiting as one; anything else is the tool
  # failing.
  if ((lint_status == 1)); then
    strict_note=()
    if warnings_as_errors; then
      strict_note=(--remedy "Fix the findings above; under strict mode a WARN among them stops the build too.")
    fi
    progress_fail --problem "publishing failed during the lint" \
      "${strict_note[@]}" \
      --code KP002
  elif ((lint_status != 0)); then
    progress_fail --problem "the lint could not run (exit ${lint_status})" \
      --remedy "Set KEYSTONE_LINT=false to build without the lint until it runs again." \
      --code KP003
  fi
fi

# ── Hooks ─────────────────────────────────────────────────────────────
# Whether a hook is present, and on what terms, is resolved in its own module;
# see .pandoc/lib/resolve-hooks.sh. Naming the filter stays here with the other
# filter lists.
resolve_hooks "${FORMAT}"

# Without the lint, there is no tree to take positions from.
POSITION_FILTERS=()
if [[ -s "${KEYSTONE_LINTED_TREE}" ]]; then
  POSITION_FILTERS=(--lua-filter=positions.lua)
fi

HOOK_FILTERS=()
if [[ -n "${KEYSTONE_HOOKS_DIR:-}" ]]; then
  HOOK_FILTERS=(--lua-filter=hooks.lua)
fi

# ── Bibliography / citations (Pandoc citeproc) ────────────────────────
# resolve_metadata validated the referenced files and exported the resolved
# paths. When a bibliography is present, enable citeproc and hand Pandoc a
# metadata override whose bibliography/csl point at the resolved locations —
# authors reference a bare filename, but the file lives in manuscript/ by
# convention, so Pandoc must see the resolved path, not the author value.
# Passed as the LAST --metadata-file so it wins: right-most --metadata-file
# overrides the bare bibliography the author set in pandoc.yaml. yq builds the
# file from the exported env vars (KEYSTONE_BIBLIOGRAPHY is newline-separated),
# so paths are quoted correctly without hand-rolled escaping. Built here, ahead
# of the EPUB expand pass, which takes the same metadata files. divs-citations
# settles what citeproc would count and settle-bibliography what it wrote, so
# both run only where citeproc does.
CITATIONS_META=()
CITEPROC=()
if [[ -n "${KEYSTONE_BIBLIOGRAPHY}" ]]; then
  citations_meta="${KEYSTONE_TMPDIR}/citations.yaml"
  yq -n '
    .bibliography = (strenv(KEYSTONE_BIBLIOGRAPHY) | split("\n")) |
    .csl = strenv(KEYSTONE_CSL)
  ' > "${citations_meta}"
  CITATIONS_META=(--metadata-file="${citations_meta}")
  CITEPROC=(--lua-filter=divs-citations.lua --citeproc --lua-filter=settle-bibliography.lua)
fi

# Endnotes, and the notes a LaTeX place set in a box or an argument can't hold,
# are set apart from their marks through Pandoc's deferred-note pair; no other
# format sets a note apart, so the filters run for PDF alone. So does the one
# telling babel and the fonts the languages, LaTeX's own business.
DEFERRED_FILTERS=()
LANGUAGE_FILTERS=()
if [[ "${FORMAT}" == "pdf" ]]; then
  LANGUAGE_FILTERS=(--lua-filter=settle-languages.lua)
  DEFERRED_FILTERS=(
    --lua-filter=finalize-endnotes.lua
    --lua-filter=finalize-ruled-text.lua
    --lua-filter=finalize-confined.lua
  )
fi

# ── Standard filter pipeline ──────────────────────────────────────────
# Order matters:
#   positions      — give each element its position in the manuscript, for the
#                    diagnostics of the filters after it. divs-render removes
#                    the positions. First, while the tree is as Pandoc read it.
#                    Absent when the lint wrote no tree (see the block above)
#   hooks          — substitute code blocks an external renderer claims,
#                    before anything reads them. Its output is author-level
#                    markup, so author-level expansion has to follow it; and
#                    keystone.lua collects fonts from content, which would
#                    miss anything arriving later. Absent unless a hook is
#                    wired (see the block above)
#   shortcuts      — drop comments, then expand shortcuts, so downstream
#                    filters see handler classes and no comment
#   divs-resolve   — run the handlers that decide what content the book holds
#                    (ifdef, ifndef), so everything after them, EPUB's font
#                    scan included, sees the book this build makes
#   keystone       — metadata enrichment, font/code-theme injection
#   settle-fields  — read the titles and headings in metadata as lines, before
#                    citeproc copies the bibliography's heading into the body
#   settle-parts   — say where a book's parts end, and number and nest its
#                    headings where the writer knows no parts, before citeproc
#                    appends a bibliography, which belongs to none
#   divs-citations — settle the citations printed apart from the body
#                    (header and footer text, metadata the body doesn't
#                    print, a set mark), just before citeproc counts them;
#                    runs with citeproc (see the block above)
#   citeproc       — resolve citations, ahead of every filter that renders
#                    content, so none renders a citation unresolved or misses
#                    the notes a note style makes. Main pass only, and only
#                    with a bibliography (see the block above)
#   settle-bibliography — say the bibliography is in the book's language, not
#                    the last chapter's, and set the raised letters citeproc
#                    writes a French ordinal in as superscripts, which every
#                    font can. Runs with citeproc
#   settle-languages — tell babel and the fonts the book's languages, once the
#                    bibliography has brought its own, before a handler writes
#                    a passage out as LaTeX. PDF only (see the block above)
#   quote-marks    — set quotes in the marks of the book's language, as the
#                    bibliography's are, while each is still a quote
#   divs-render    — render through the remaining handlers (ks-font,
#                    ks-align, ...)
#   note-marks     — separate note marks that would read as one number, as
#                    the handlers left the content: what they dropped or
#                    replaced no longer counts
#   finalize-endnotes — under endnotes, set each note's text where the notes
#                    collect, once citeproc has made its notes and note-marks
#                    has read them as notes. PDF only (see the block above)
#   finalize-ruled-text — move highlight, underline and strikeout inward, onto
#                    plain text, since LaTeX can't draw them around the
#                    handlers' own LaTeX. page-furniture does the same for the
#                    running heads, once it has filled their placeholders.
#                    PDF only
#   finalize-confined — save the code of each note in the preamble, and set
#                    the notes a confined place can't hold, such as a
#                    caption's or a heading's, after finalize-endnotes, so an
#                    endnote's mark there is deferred as the note would be.
#                    PDF only
#   page-furniture — render running header/footer slot macros AFTER
#                    handlers and shortcuts have rewritten metadata Spans,
#                    the marks an unnumbered heading skips, as the handlers
#                    left each heading, and the draft watermark
#   title-page     — set the title page's fields as the format's template
#                    takes them and an EPUB's notes at its end, after the
#                    handlers rendered what they hold and page-furniture read
#                    them for the heads
#   document-properties — compose the description, subject, keywords and
#                    authors for the writer, from what settling left
#   math-check     — final validation gate: probes the target writer and
#                    fails the build on any equation that won't convert,
#                    rather than leaking raw TeX. PDF passes (latex emits raw
#                    TeX, never fails). Last so it sees the fully-resolved AST.
EXPAND_FILTERS=(
  "${POSITION_FILTERS[@]}"
  "${HOOK_FILTERS[@]}"
  --lua-filter=shortcuts.lua
  --lua-filter=divs-resolve.lua
)
STANDARD_FILTERS=(
  --lua-filter=keystone.lua
  --lua-filter=settle-fields.lua
  --lua-filter=settle-parts.lua
  "${CITEPROC[@]}"
  "${LANGUAGE_FILTERS[@]}"
  --lua-filter=quote-marks.lua
  --lua-filter=divs-render.lua
  --lua-filter=note-marks.lua
  "${DEFERRED_FILTERS[@]}"
  --lua-filter=page-furniture.lua
  --lua-filter=title-page.lua
  --lua-filter=document-properties.lua
  --lua-filter=math-check.lua
)

# Where every pass finds filters, metadata files and images.
PATH_OPTS=(--data-dir=.pandoc --resource-path=.)
# The metadata files resolve through the data directory, and their values merge
# before any filter runs, so the pass that reads the Markdown takes them.
METADATA_OPTS=(
  --metadata-file="${METADATA}"
  --metadata-file=user-metadata.yaml
  "${CITATIONS_META[@]}"
)

# ── EPUB expand pass ──────────────────────────────────────────────────
# EPUB embeds the fonts its content names, which are known only once hooks,
# shortcuts and conditions have run, and before the main pass, whose font flags
# they decide.
# The flags for its splitting and contents wait on it too: a book in parts takes
# them a level deeper.
# So EPUB expands in a pass of its own, which also finds those fonts, and hands
# the main pass Pandoc JSON: every hook and diagnostic runs once. JSON carries
# no mediabag, where a hook's assets live, so write-media.lua writes them to
# disk and points the document at them; a local image stays where it is, as
# --extract-media would copy every one. No filter here reads FORMAT (hooks.lua
# reads KEYSTONE_FORMAT, conditions the build's symbols), so writing JSON
# changes nothing they do.
MAIN_INPUT=("${FILES[@]}")
MAIN_EDGE=()
if [[ "${FORMAT}" == "epub" ]]; then
  KEYSTONE_FONT_SCAN_OUTPUT="${KEYSTONE_TMPDIR}/font-scan.txt"
  KEYSTONE_MEDIA_DIR="${KEYSTONE_TMPDIR}/media"
  KEYSTONE_PART_SCAN_OUTPUT="${KEYSTONE_TMPDIR}/part-scan.txt"
  export KEYSTONE_FONT_SCAN_OUTPUT KEYSTONE_MEDIA_DIR KEYSTONE_PART_SCAN_OUTPUT
  # Only a hook stores assets, so a book wiring none has none to save.
  MEDIA_FILTERS=()
  if ((${#HOOK_FILTERS[@]})); then MEDIA_FILTERS=(--lua-filter=write-media.lua); fi
  expanded="${KEYSTONE_TMPDIR}/expanded.json"
  if ! progress_pandoc --no-write-stage \
    "${FILES[@]}" "${PATH_OPTS[@]}" "${METADATA_OPTS[@]}" \
    "${EXPAND_FILTERS[@]}" "${MEDIA_FILTERS[@]}" \
    --lua-filter=part-scan.lua --lua-filter=font-scan.lua \
    "${STRICT_PANDOC_OPTS[@]}" \
    --to=json -o "${expanded}"; then
    progress_fail --problem "publishing failed during the expand pass (format: ${FORMAT})" \
      --code KP001
  fi
  # The JSON carries the merged metadata, so the main pass reads no file again.
  MAIN_INPUT=("${expanded}" --from=json)
  METADATA_OPTS=()
  MAIN_EDGE=(--no-read-stage)
else
  STANDARD_FILTERS=("${EXPAND_FILTERS[@]}" "${STANDARD_FILTERS[@]}")
fi

# ── Pandoc options ────────────────────────────────────────────────────
# Reference: https://pandoc.org/MANUAL.html
PANDOC_OPTS=(
  "${MAIN_INPUT[@]}"
  -o "${STAGED_OUTPUT}"
  "${PATH_OPTS[@]}"
  "${METADATA_OPTS[@]}"
  "${STANDARD_FILTERS[@]}"
  "${STRICT_PANDOC_OPTS[@]}"
)

# ── TOC / section-numbering presence ──────────────────────────────────
# --table-of-contents and --number-sections are writer flags: passing them
# unconditionally forces the contents/numbers on in EPUB/DOCX/ODT regardless of
# the toc/numbersections metadata (metadata can't override a writer flag). So
# append each only when its resolved toggle is on. When off, the non-PDF writer
# default (off) governs; PDF reads the same intent from the metadata template
# gate ($if(toc)$ / $if(numbersections)$), which the target yamls leave to
# user-metadata.yaml.
if [[ "${KEYSTONE_TOC}" == 1 ]]; then
  PANDOC_OPTS+=(--table-of-contents)
fi
if [[ "${KEYSTONE_NUMBERSECTIONS}" == 1 ]]; then
  PANDOC_OPTS+=(--number-sections)
fi

# The heading depth of the contents, the author's until an EPUB in parts moves
# its chapters down a level.
TOC_DEPTH="${KEYSTONE_TOC_DEPTH}"
# The heading level of a chapter in a part, one below the part's.
NESTED_CHAPTER_LEVEL=2

# ── Format-specific options ───────────────────────────────────────────
case "${FORMAT}" in
  pdf)
    # fontspec reads every registered font from the staging folder, under the
    # name the registry stages it by, so no author's filename reaches the TeX.
    stage_fonts "${KEYSTONE_TMPDIR}" pandoc lua .pandoc/filters/lib/fonts/paths.lua every

    # xmp-metadata.lua conditionally injects \usepackage{hyperxmp} into
    # header-includes. Gated to PDF only because hyperxmp is irrelevant
    # for non-LaTeX formats and its preamble would be silently dropped.
    # Bare filter name (no path) — resolved via --data-dir=.pandoc above,
    # matching the STANDARD_FILTERS convention.
    # -no-shell-escape locks XeLaTeX's shell-escape fully off. The default is
    # *restricted* — a command whitelist (kpsewhich, bibtex, …), not zero — so
    # untrusted content could still reach those via \write18 or a piped \openin.
    # No shipped feature needs shell-escape, so refuse it outright, closing both
    # as code-execution vectors.
    PANDOC_OPTS+=(
      --pdf-engine=xelatex
      --pdf-engine-opt=-no-shell-escape
      --lua-filter=xmp-metadata.lua
    )

    # A writer flag alone sets what a # heading is. Undeclared, Pandoc picks by
    # the class.
    if [[ -n "${KEYSTONE_TOP_LEVEL_DIVISION}" ]]; then
      PANDOC_OPTS+=("--top-level-division=${KEYSTONE_TOP_LEVEL_DIVISION}")
    fi
    ;;
  epub)
    # Render math as self-contained MathML (no JavaScript, no network) so the
    # build stays hermetic. math-check.lua probes with the same method, read
    # from this one value.
    KEYSTONE_MATH_METHOD="mathml"
    export KEYSTONE_MATH_METHOD
    PANDOC_OPTS+=("--math-method=${KEYSTONE_MATH_METHOD}")

    # settle-parts.lua moves a part's chapters a level below it, so each still
    # starts a file and the contents still reach as deep.
    if [[ -s "${KEYSTONE_PART_SCAN_OUTPUT}" ]]; then
      PANDOC_OPTS+=("--split-level=${NESTED_CHAPTER_LEVEL}")
      TOC_DEPTH=$((TOC_DEPTH + 1))
    fi

    # Pandoc's page template, with the slot title-page.lua fills.
    PANDOC_OPTS+=(--template=.pandoc/includes/epub-page.xhtml)

    # Dependencies: KEYSTONE_FONTFAMILY, KEYSTONE_MONOFONT, KEYSTONE_FONT_SCAN_OUTPUT
    #
    # The @font-face CSS is generated by keystone.lua; this puts the files it
    # names into the archive, under the same staged names, and the terms each
    # of them travels under.
    stage_fonts "${KEYSTONE_TMPDIR}" pandoc lua .pandoc/filters/lib/fonts/paths.lua used terms

    readarray -t staged_fonts < "${KEYSTONE_STAGED_LIST}"
    for staged_font in "${staged_fonts[@]}"; do
      PANDOC_OPTS+=("--epub-embed-font=${staged_font}")
    done
    ;;
  docx | odt)
    # reference_mask (resolve-metadata.sh) owns the bit layout; we just map
    # the resulting opaque mask to its pre-built reference-doc variant.
    ref_mask=$(reference_mask)
    ref_bits=$(mask_to_bits "${ref_mask}")
    ref_path=".pandoc/includes/reference-${ref_bits}.${FORMAT}"
    if [[ ! -f "${ref_path}" ]]; then
      warn --problem "reference variant ${ref_bits} not found;" \
        --problem "falling back to the base reference document"
      ref_bits=$(mask_to_bits 0)
      ref_path=".pandoc/includes/reference-${ref_bits}.${FORMAT}"
    fi
    PANDOC_OPTS+=(--reference-doc="${ref_path}")
    ;;
esac

# ── TOC depth ─────────────────────────────────────────────────────────
# EPUB/DOCX/ODT honor --toc-depth. PDF gets no flag: the author's toc-depth is
# in metadata, which overrides this flag for PDF, so keystone.lua delivers it
# there instead. All formats draw the same resolved KEYSTONE_TOC_DEPTH. Passed
# regardless of toc: an EPUB's navigation document is always generated and takes
# its depth from this flag. Gating on toc would let that nav fall back to Pandoc's
# default depth once toc: false drops the flag; for DOCX/ODT the flag is a
# harmless no-op then, as toc: false leaves no TOC field to bound. A depth past
# Pandoc's limit lists every level, as the limit does.
PANDOC_MAX_TOC_DEPTH=6
if ((TOC_DEPTH > PANDOC_MAX_TOC_DEPTH)); then
  TOC_DEPTH=${PANDOC_MAX_TOC_DEPTH}
fi
if [[ "${FORMAT}" != "pdf" ]]; then
  PANDOC_OPTS+=(--toc-depth="${TOC_DEPTH}")
fi

# ── Code theme ────────────────────────────────────────────────────────
# resolve_metadata checked the name against the image's themes.
PANDOC_OPTS+=("--syntax-highlighting=${KEYSTONE_CODE_THEME}")

# ── Main build ────────────────────────────────────────────────────────
if ! progress_pandoc "${MAIN_EDGE[@]}" "${PANDOC_OPTS[@]}"; then
  progress_fail --problem "publishing failed during the main build (format: ${FORMAT})" \
    --code KP001
fi

# ── Strict gate ───────────────────────────────────────────────────────
# Report-all-then-fail: the build finished, but if any warning tripped the sink,
# refuse to promote the staged artifact and list what tripped.
if warnings_as_errors && [[ -s "${KEYSTONE_WARNING_SINK}" ]]; then
  # Two elements raising the same problem write the same line, and the recap
  # lists each distinct warning once; the log above keeps every one. Each goes
  # in as its own offender, so they list verbatim under the ERROR.
  progress_flush
  recap=$(awk '!seen[$0]++' "${KEYSTONE_WARNING_SINK}")
  readarray -t tripped <<< "${recap}"
  offenders=()
  for tripped_warning in "${tripped[@]}"; do
    offenders+=(--offenders "${tripped_warning}")
  done
  fail --problem "warnings-as-errors is enabled and the build produced warnings:" \
    "${offenders[@]}" \
    --effect "No new artifact was written." \
    --remedy "Fix the warnings above, or unset KEYSTONE_WARNINGS_AS_ERRORS for a" \
    --remedy "lenient build." \
    --code KP004
fi

# ── Promote ───────────────────────────────────────────────────────────
# Promote the staged artifact into place — the build is clean. A stage like the
# others, so a read-only artifacts/ reads as a publish failure with mv's reason
# quoted beneath it, and a warning from a move that succeeds still reaches the
# author.
if ! progress_phase "Promoting the artifact" mv "${STAGED_OUTPUT}" "${OUTPUT}"; then
  progress_fail --problem "publishing failed while promoting the artifact to ${OUTPUT}" \
    --code KP005
fi
progress_flush
TOTAL=$(progress_duration "${BUILD_START}")
progress_ok "${OUTPUT}" "${TOTAL}"
echo ""
