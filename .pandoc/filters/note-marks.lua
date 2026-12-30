-- note-marks.lua — Set note marks apart from each other and beside their text
--
-- A typesetting pass: it decides how marks sit on the line, across whatever
-- produced them. Two notes at one point print their marks side by side:
-- `two notes[^a][^b]` sets `notes⁸⁹`, read as eighty-nine. A superscript comma
-- between them sets `notes⁸,⁹`, as footmisc's `multiple` does.
--
-- In TeX a note's text opens beside its number. A group's opening ahead of it
-- would end the number's line, so it joins the text; metadata's notes, such as
-- the thanks, included. The rest is the comma's.
--
-- Runs after divs-render, so it judges what prints: a handler that drops a note
-- or replaces content has done so, and raw markup a handler wrote parts no
-- marks, since what it prints can't be read (kast.inspect.edge). Citeproc,
-- earlier still, has made a notes style's citations into notes. Handlers leave
-- notes as notes, a TeX caption's too (kast.latex.confined), so none of them
-- knows of this pass.
--
-- The body alone: metadata reaches document properties as text, which would
-- keep the comma and lose the notes.
--
-- A writer copying text without its notes keeps the rest: a heading's contents
-- entry, running head and EPUB nav entry, a table's list-of-tables entry, the
-- text EPUB compares a caption against its image's alt. So each format writes
-- what its copies drop: TeX base-style.tex's \keystonenoteseparator, set only
-- where text is typeset; EPUB raw markup, which the comparison skips. DOCX and
-- ODT have no such escape, and nothing compares their captions; a heading
-- outside TeX, whose copies feed the contents and the nav, takes no comma.
-- An EPUB's nav copy keeps a citation whose note it drops, as an empty span no
-- valid EPUB holds, so there a heading's citation that is only its note is set
-- as the note.
-- One TeX copy is typeset: a long table repeats its head on each page with the
-- notes swapped out, so a TeX table's head is left as it is too.

local path = pandoc.path

local script_dir = path.directory(PANDOC_SCRIPT_FILE)
if script_dir == "" then
  script_dir = path.join({ ".pandoc", "filters" })
end

-- Install the memoized module loader, then acquire KAST and the format registry.
dofile(path.join({ script_dir, "lib", "loader.lua" }))(script_dir)
local kast = ks_require("ast")
local format_registry = ks_require("format-registry")

local FORMAT_KEY = format_registry.resolve_key(FORMAT)
local USES_TEX = format_registry.uses_tex(FORMAT_KEY)

-- ── Which marks meet ───────────────────────────────────────────────────

--- Whether a note's mark is what an inline prints at one edge.
---@param el kast.Inline
---@param last boolean  the closing edge; the opening one otherwise
---@return boolean
local function note_at_edge(el, last)
  local edge = kast.inspect.edge(el, last)
  return edge ~= nil and edge.t == "Note"
end

-- ── What each format writes ────────────────────────────────────────────

--- The macro base-style.tex defines. A copy without the notes can have a space right
--- after it, which TeX would drop; the empty argument keeps it.
---@return kast.RawInline
local function tex_separator()
  return kast.latex.command_inline("keystonenoteseparator", { args = { "" } })
end

--- A raw superscript comma.
---@return kast.RawInline
local function html_separator()
  return kast.html.element_inline("sup", {}, ",")
end

--- A superscript comma.
---@return kast.Superscript
local function superscript_comma()
  return kast.Superscript({ kast.Str(",") })
end

-- The separator each format writes; the header says why each differs.
local SEPARATORS = {
  latex = tex_separator,
  epub = html_separator,
  default = superscript_comma,
}

local separator = format_registry.resolve_hook(SEPARATORS, FORMAT_KEY) --[[@as fun(): kast.Inline]]

-- ── Parting ────────────────────────────────────────────────────────────

-- Set by any list a separator goes into, so an unchanged document is left as
-- Pandoc has it.
local changed

--- Part the marks in one list, a separator after a note's mark wherever the
--- next inline that prints anything opens with another; whether one went in.
---@param inlines kast.Inlines
---@return boolean
local function part_list(inlines)
  local parted = false
  for i = #inlines - 1, 1, -1 do
    if note_at_edge(inlines[i], true) then
      local next_printed = i + 1
      while next_printed <= #inlines and kast.inspect.silent(inlines[next_printed]) do
        next_printed = next_printed + 1
      end
      if next_printed <= #inlines and note_at_edge(inlines[next_printed], false) then
        table.insert(inlines, i + 1, separator())
        parted = true
      end
    end
  end
  return parted
end

--- Part the marks in inlines, inside emphasis, links and quotes too; an
--- image's alt text and a note's own blocks are left to the walk. Whether a
--- separator went in anywhere.
---@param inlines kast.Inlines
---@return boolean
local function part(inlines)
  local parted = part_list(inlines)
  for _, el in ipairs(inlines) do
    local content = kast.inspect.inline_content(el)
    if content then
      parted = part(content) or parted
    end
  end
  changed = changed or parted
  return parted
end

-- ── The walk ───────────────────────────────────────────────────────────
--
-- Topdown, a block holding inlines stopping the walk once parted: a note can't
-- hold a note, so nothing below a paragraph needs walking, and the walk spends
-- nothing there.

local BODY

--- Walk blocks with the body's filter; whether any marks in them were parted.
---@param blocks kast.Blocks
---@return kast.Blocks
---@return boolean
local function walk(blocks)
  local before = changed
  changed = false
  local out = kast.walk(blocks, BODY)
  local parted = changed
  changed = before or parted
  return out, parted
end

--- A block whose content is one inline list, parted; nil when unchanged.
---@param block kast.Para|kast.Plain
---@return kast.Para|kast.Plain|nil
---@return boolean
local function inline_block(block)
  return part(block.content) and block or nil, false
end

--- An EPUB heading, its citations' notes bare; whether it had any.
---@param header kast.Header
---@return boolean
local function bare_heading(header)
  local bare = kast.inspect.bare_citation_notes(header.content)
  if bare == nil then
    return false
  end
  header.content = bare
  changed = true
  return true
end

--- A TeX heading, parted; whether any marks met.
---@param header kast.Header
---@return boolean
local function parted_heading(header)
  return part(header.content)
end

--- A heading left as it is.
---@return boolean
local function whole_heading()
  return false
end

-- What each format changes in a heading; the header says why each differs.
local HEADINGS = {
  latex = parted_heading,
  epub = bare_heading,
  default = whole_heading,
}

local set_heading = format_registry.resolve_hook(HEADINGS, FORMAT_KEY) --[[@as fun(header: kast.Header): boolean]]

--- A heading as its copies take it; nil when unchanged.
---@param header kast.Header
---@return kast.Header|nil
---@return boolean
local function Header(header)
  return set_heading(header) and header or nil, false
end

--- A line block, each line parted; nil when unchanged.
---@param block kast.LineBlock
---@return kast.LineBlock|nil
---@return boolean
local function LineBlock(block)
  local parted = false
  for _, line in ipairs(block.content) do
    parted = part(line) or parted
  end
  return parted and block or nil, false
end

--- A definition list, each term parted; nil when unchanged. The walk goes on
--- into its definitions.
---@param list kast.DefinitionList
---@return kast.DefinitionList|nil
local function DefinitionList(list)
  local parted = false
  for _, item in ipairs(list.content) do
    parted = part(item[1]) or parted
  end
  return parted and list or nil
end

--- Each row's cells walked with the body's filter; whether any marks were parted.
---@param rows kast.List<kast.Row>
---@return boolean
local function walk_rows(rows)
  local parted = false
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      local walked, inner = walk(cell.contents)
      cell.contents = walked
      parted = inner or parted
    end
  end
  return parted
end

--- A TeX table with its caption, bodies and foot parted and its head left as
--- it is; nil when unchanged. Outside TeX, nil, so the walk goes on into it.
---@param tbl kast.Table
---@return kast.Table|nil
---@return boolean|nil
local function Table(tbl)
  if not USES_TEX then
    return nil
  end
  local caption, parted = walk(tbl.caption.long)
  tbl.caption.long = caption
  for _, body in ipairs(tbl.bodies) do
    parted = walk_rows(body.head) or parted
    parted = walk_rows(body.body) or parted
  end
  parted = walk_rows(tbl.foot.rows) or parted
  return parted and tbl or nil, false
end

BODY = {
  traverse = "topdown",
  Para = inline_block,
  Plain = inline_block,
  Header = Header,
  LineBlock = LineBlock,
  DefinitionList = DefinitionList,
  Table = Table,
}

--- The document with its body's marks parted; nil when none meet.
---@param doc kast.Pandoc
---@return kast.Pandoc|nil
local function Pandoc(doc)
  changed = false
  local blocks = kast.walk(doc.blocks, BODY)
  if changed then
    doc.blocks = blocks
    return doc
  end
end

-- ── Beside the text ────────────────────────────────────────────────────

--- A TeX note whose text opens on its number's line, its line breaks LaTeX's.
---@param note kast.Note
---@return kast.Note
local function Note(note)
  local content = kast.latex.join_opening(note.content) or note.content
  note.content = kast.latex.raw_breaks(content)
  return note
end

--- The filter setting a TeX note beside its number, then taking the mark off
--- every group's opening. Pandoc runs an inline's function ahead of a block's.
local TEXT = { Note = Note, Div = kast.latex.opening_of }

return { { Pandoc = Pandoc }, USES_TEX and TEXT or nil }
