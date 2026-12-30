-- finalize-confined.lua — Set the notes a confined LaTeX place can't hold
--
-- No command's argument can hold a code block, so the code in every note is saved
-- in the preamble and called by number: lib/notes/code.lua.
--
-- LaTeX sets some places in a box or an argument, where a note can't go:
-- `\captionof` copies its caption to the list of figures, where a `\footnote`
-- breaks the build, and a minipage sets a note as its own, under the box. A
-- handler rendering such a place marks it kast.latex.confined and leaves its
-- notes as notes, so every pass between still reads them. Here each leaves
-- Pandoc's deferred-note mark in place, its text set after the region, as
-- Pandoc does itself where it knows the place; a `\captionof` it doesn't.
--
-- A heading is confined unmarked. Its argument breaks on a note longer than a
-- paragraph, and its contents entry comes out wrong when formatting holds one. A
-- heading with either has all its notes set after it.
--
-- A heading holding an image, a note or an identifier has a second copy, for the
-- contents and the running head, which the writer sets in square brackets:
-- `\chapter[copy]{…}`. A link within the book and a root in math write brackets
-- of their own, which would end it, so a heading's links and math go in braces
-- (jgm/pandoc#12292). The copy also leaves out an anchor's words, and formatting
-- that holds an anchor (jgm/pandoc#12293). No link reaches an anchor in a heading
-- (jgm/pandoc#12294), so its identifier is dropped; one in its note stays.
--
-- A PDF's thanks are confined unmarked too: \thanks sets them as a note, and a
-- note in it loses its text. That text is set after the thanks, from the
-- preamble (\keystonethanksnotetext).
--
-- A rule for anything else a confined place can't hold joins notes here.
--
-- A caption kast.latex.caption set comes tagged: one inside a region loses its
-- tag here, and one outside every region stops the build, since its notes
-- would be lost. That is a bug in the handler, so it raises.
--
-- After finalize-endnotes: under endnotes a region's note is the endnote's mark
-- by then, deferred here as the note would be. PDF only: publish.sh runs it for
-- that format alone, as no other confines anything.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire KAST.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local long_notes = ks_require("notes.long")
local note_code = ks_require("notes.code")

-- ── Code in notes ──────────────────────────────────────────────────────

local save_code, saved_code = note_code.saver()

--- The saved code in the preamble; nil when no note holds any.
---@param doc kast.Pandoc
---@return kast.Pandoc|nil
local function define_code(doc)
  if #saved_code == 0 then
    return nil
  end
  kast.meta.add_header_include(doc.meta, kast.latex.input(".pandoc/includes/note-code.tex"))
  kast.meta.add_header_blocks(doc.meta, saved_code)
  return doc
end

-- ── Notes ──────────────────────────────────────────────────────────────

--- A region's notes set: each leaves its mark, its text following the region.
---@param blocks kast.Blocks
---@param defer DeferNotes  the document's
---@return kast.Blocks
local function set_notes(blocks, defer)
  local marked, texts = defer(blocks)
  marked:extend(texts)
  return marked
end

--- Whether an inline is a note.
---@param el kast.Inline
---@return boolean
local function is_note(el)
  return el.t == "Note"
end

--- Whether a heading's notes are set after it: one is long, or sits inside
--- formatting, which the writer drops from the contents entry with its text, or
--- copies there whole when nothing else is left (jgm/pandoc#12293).
---@param header kast.Header
---@return boolean
local function sets_notes_after(header)
  for _, inline in ipairs(header.content) do
    local nested = not is_note(inline) and kast.inspect.holds(inline, is_note)
    if nested or long_notes.is_long(inline) then
      return true
    end
  end
  return false
end

-- base-style.tex's pair for a heading: a class may run the heading into its
-- paragraph, and copies its text to the contents and the running head.
local HEADING_PAIR = { mark = "keystoneheadingnotemark", text = "keystoneheadingnotetext" }
local HEADING_NOTES_END = "keystoneheadingnotesend"

--- A heading with its notes' texts set after it, then what keeps it with its
--- paragraph across them.
---@param header kast.Header
---@param defer DeferNotes  the document's
---@return kast.Blocks
local function set_heading_notes(header, defer)
  local marked, texts = defer({ header }, HEADING_PAIR)
  marked:extend(texts)
  marked:insert(kast.latex.command_block(HEADING_NOTES_END))
  return marked
end

--- `el` in braces: the writer sets a bare span so.
---@param el kast.Inline
---@return kast.Span
local function braced(el)
  return kast.Span({ el })
end

--- A span without its identifier; nothing when that was all it held.
---@param span kast.Span
---@return kast.Span|kast.Inline[]
---@return boolean|nil
local function drop_anchor(span)
  if #span.content == 0 and span.identifier ~= "" then
    return {}, false
  end
  span.identifier = ""
  return span
end

--- An element left as it is, the walk going no further into it.
---@generic T: kast.Table|kast.Note
---@param el T
---@return T
---@return boolean
local function pass_over(el)
  return el, false
end

--- A heading whose copy keeps its text and ends where the heading does: its
--- links and math in braces, its anchors dropped. The copy leaves notes out, so
--- theirs stay.
---@param header kast.Header
---@return kast.Header
local function settle_copy(header)
  local content = kast.walk_inlines(header.content, { Link = braced, Math = braced })
  header.content = kast.walk_inlines(content, {
    traverse = "topdown",
    Note = pass_over,
    Span = drop_anchor,
  })
  return header
end

-- base-style.tex's text, set once \thanks has set the mark.
local THANKS_PAIR = { mark = "pandocfootnotemark", text = "keystonethanksnotetext" }

--- Set the notes of the document's thanks after them; false when they hold none.
---@param meta kast.Meta
---@param defer DeferNotes  the document's
---@return boolean
local function set_thanks_notes(meta, defer)
  local thanks = kast.meta.blocks(meta["thanks"])
  if thanks == nil then
    return false
  end
  local marked, texts = defer(thanks, THANKS_PAIR)
  if #texts == 0 then
    return false
  end
  meta["thanks"] = marked
  kast.meta.add_header_blocks(meta, texts)
  return true
end

-- ── Captions ───────────────────────────────────────────────────────────

--- A caption's tag dropped, its content set in place.
---@param span kast.Span
---@return kast.Inlines|nil
local function untag_caption(span)
  if kast.latex.is_caption(span) then
    return span.content
  end
end

--- A caption left outside every confined region: its notes would be lost.
---@param span kast.Span
local function refuse_stray_caption(span)
  if kast.latex.is_caption(span) then
    error("finalize-confined: kast.latex.caption outside kast.latex.confined; wrap what holds the caption", 0)
  end
end

-- ── The walk ───────────────────────────────────────────────────────────

--- A confined region finalized: its captions untagged, each rule applied.
---@param blocks kast.Blocks
---@param defer DeferNotes  the document's
---@return kast.Blocks
local function finalize(blocks, defer)
  local untagged = kast.walk(blocks, { Span = untag_caption })
  return set_notes(untagged, defer)
end

--- The document with each confined region finalized, then each heading left
--- outside one and outside a table, then its thanks; nil when nothing needed it.
---@param doc kast.Pandoc
---@return kast.Pandoc|nil
local function Pandoc(doc)
  local found = false
  local defer = kast.notes.deferrer()
  local blocks = kast.walk(doc.blocks, {
    Div = function(div)
      if kast.latex.is_confined(div) then
        found = true
        return finalize(div.content, defer)
      end
    end,
  })

  --- A heading whose notes are set after it, with their texts, the walk going
  --- no further into them.
  ---@param header kast.Header
  ---@return kast.Blocks|nil
  ---@return boolean|nil
  local function finalize_heading(header)
    if sets_notes_after(header) then
      found = true
      return set_heading_notes(header, defer), false
    end
  end

  blocks = kast.walk(blocks, {
    traverse = "topdown",
    -- The writer sets a table's notes after it, a heading's in a cell included.
    Table = pass_over,
    Header = finalize_heading,
  })
  kast.walk(blocks, { Span = refuse_stray_caption })
  found = set_thanks_notes(doc.meta, defer) or found
  if found then
    doc.blocks = blocks
    return doc
  end
end

return {
  { Note = save_code, Pandoc = define_code },
  { Header = settle_copy },
  { Pandoc = Pandoc },
}
