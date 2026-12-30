-- finalize-endnotes.lua — Set each note's text where the endnotes collect
--
-- Under endnotes, every note's text is set at the mark keystone.lua placed
-- (kast.latex.endnotes), through Pandoc's deferred-note pair. The note stays a
-- note holding only its mark, so the writer still treats it as one: it leaves
-- the mark out of a heading's or a caption's short form and defers it from a
-- table cell, as it would the note. The body opens with the switch that gives
-- `\footnote` its endnote meaning. includes/endnotes.tex sets both halves.
--
-- After citeproc, whose notes style makes citations notes, and after
-- note-marks, which parts them. Before finalize-confined, while a confined
-- region's notes are still notes: that filter then defers each endnote's mark,
-- as it would the note. PDF only: publish.sh runs it for that format alone,
-- and it sets nothing unless the notes are endnotes.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire the libs.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local errors = ks_require("errors")
local kast = ks_require("ast")
local locale = ks_require("locale")
local notes = ks_require("notes.collection")

--- The collection's heading and its mark, warning when it is in English for
--- want of the book's language.
---@param meta kast.Meta
---@return kast.Block[]
local function heading(meta)
  local book = locale.of(kast.meta.stringify(meta["lang"]))
  local written = meta["notes-title"] --[[@as kast.Inlines|nil]]
  local warning = notes.warning(written, book)
  if warning then
    errors.warn(warning)
  end
  return notes.heading(notes.title(written, book), book)
end

--- `blocks` parted at the mark keystone.lua placed, the mark in neither part.
---@param blocks kast.Blocks
---@return kast.Blocks before
---@return kast.Blocks|nil after  nil with no mark
local function part(blocks)
  local before, after = kast.Blocks({}), nil
  for _, block in ipairs(blocks) do
    if kast.latex.is_endnotes(block) then
      after = after or kast.Blocks({})
    else
      (after or before):insert(block)
    end
  end
  return before, after
end

-- The switches between a note at its page's foot and an endnote.
local FOOTNOTES = "keystonesetfootnotes"
local ENDNOTES = "keystonesetendnotes"

--- `texts` as the collection, under its heading. The heading and what prints
--- after the collection take page footnotes: a note there comes too late to be
--- collected in its order.
---@param texts kast.Blocks
---@param meta kast.Meta
---@return kast.Blocks
local function collection(texts, meta)
  local out = kast.Blocks({ kast.latex.command_block(FOOTNOTES) })
  out:extend(heading(meta))
  out:insert(kast.latex.command_block(ENDNOTES))
  out:extend(kast.latex.env("keystoneendnotes", texts))
  out:insert(kast.latex.command_block(FOOTNOTES))
  return out
end

--- The document's notes as endnotes: each keeps its place holding only its
--- mark, and their texts collect where keystone.lua marked, the body opening
--- with the switch that gives `\footnote` its endnote meaning. What citeproc
--- appended prints after the collection. Notes with no mark to set them at would
--- be lost: that is a bug in keystone.lua, so it raises.
---@param blocks kast.Blocks
---@param meta kast.Meta
---@return kast.Blocks
local function set_endnotes(blocks, meta)
  local before, after = part(blocks)
  local out, texts = kast.notes.hold(before)
  if #texts > 0 then
    if after == nil then
      error("finalize-endnotes: notes but no kast.latex.endnotes mark to set them at", 0)
    end
    table.insert(out, 1, kast.latex.command_block(ENDNOTES))
    out:extend(collection(texts, meta))
  end
  out:extend(after or {})
  return out
end

--- The document with its notes made endnotes; nil under footnotes.
---@param doc kast.Pandoc
---@return kast.Pandoc|nil
local function Pandoc(doc)
  if kast.meta.stringify(doc.meta["note-placement"]) == "endnotes" then
    doc.blocks = set_endnotes(doc.blocks, doc.meta)
    return doc
  end
end

return { Pandoc = Pandoc }
