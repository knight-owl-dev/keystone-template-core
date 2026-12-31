-- ast/notes.lua — Notes set apart from their marks in LaTeX, for a place that
-- can't hold a note's text. Part of KAST; see
-- https://keystone.knight-owl.dev/engine/kast/
--
-- Each note leaves its mark in place, its number, and its text comes back to be
-- set under that number: Pandoc's deferred-note pair, joined by an id. The ids,
-- and the order that keeps the numbers right, are this module's; which notes
-- move, and where the texts go, are the finalize filters'.

local inspect = ks_require("ast.inspect")
local latex = ks_require("ast.latex")
local ns = ks_require("handlers.namespace")

local M = {}

-- What a deferred note's id opens with, the kinds apart, as an endnote's mark
-- can be a deferred note itself.
local DEFERRED = ns.reserved("deferred")
local ENDNOTE = ns.reserved("endnote")

--- Ids `<prefix>-<n>`, numbered from one.
---@param prefix string
---@return fun(): string next_id
local function numberer(prefix)
  local count = 0
  return function()
    count = count + 1
    return prefix .. "-" .. count
  end
end

--- The macros setting a note's mark, `\<mark>{<id>}`, and its text,
--- `\<text>{<id>}{…}`: Pandoc's own unless a caller names another pair taking
--- the same arguments.
---@class NotePair
---@field mark string
---@field text string

--- Blocks with each note's mark in its place, and the texts, empty with no
--- note; through Pandoc's pair unless given another.
---@alias DeferNotes fun(blocks: kast.Block[], pair: NotePair|nil): kast.Blocks, kast.Blocks

---@type NotePair
local PANDOC_PAIR = { mark = "pandocfootnotemark", text = "pandocfootnotetext" }

--- A deferred note's mark: its number set in place, its text set apart by
--- `note_text`.
---@param pair NotePair
---@param id string  pairs the mark with its text
---@return kast.RawInline
local function note_mark(pair, id)
  return pandoc.RawInline("latex", latex.command(pair.mark, { args = { id } }))
end

--- A deferred note's text, its blocks set under the number its mark took. The
--- blocks stay AST (see `latex.wrap_blocks`).
---@param pair NotePair
---@param id string  the id the mark took
---@param blocks kast.Block[]  the note's content
---@return kast.Blocks
local function note_text(pair, id, blocks)
  return latex.wrap_blocks(pair.text, blocks, { args = { id } })
end

--- `tbl` walked with `filter`.
---@param tbl kast.Table
---@param filter kast.Filter
---@return kast.Table
local function walk_table(tbl, filter)
  local walked = inspect.walk({ tbl }, filter)[1]
  ---@cast walked kast.Table
  return walked
end

--- `tbl` walked with `filter` in the order LaTeX typesets it: its caption,
--- head and foot, then its bodies, since a long table sets its foot ahead of
--- the rows it closes. A note's mark takes its number in that order.
---@param tbl kast.Table
---@param filter kast.Filter  without a Table function, which would recurse here
---@return kast.Table
local function in_typeset_order(tbl, filter)
  local bodies = tbl.bodies
  tbl.bodies = pandoc.List({})
  local framed = walk_table(tbl, filter)
  local caption, head, foot = framed.caption, framed.head, framed.foot
  framed.caption = pandoc.Caption({})
  framed.head = pandoc.TableHead({})
  framed.foot = pandoc.TableFoot({})
  framed.bodies = bodies
  local done = walk_table(framed, filter)
  done.caption, done.head, done.foot = caption, head, foot
  return done
end

--- A citation's note text, its paragraphs kept inside the citation: the writer
--- sets a link to a bibliography entry as `\citeproc` only within one, and as
--- a `\hyperref` to a label no entry has outside it.
---@param blocks kast.Blocks  the note's content
---@param citations kast.List  the citation's
---@return kast.Blocks
local function in_citation(blocks, citations)
  --- `block` with its content in the citation.
  ---@param block kast.Para|kast.Plain
  ---@return kast.Para|kast.Plain
  local function cited(block)
    block.content = { pandoc.Cite(block.content, citations) }
    return block
  end
  return inspect.walk(blocks, {
    Para = cited,
    Plain = cited,
  })
end

--- `blocks` with each note deferred through `pair`: `place` gives what stands
--- where the note stood, from the note and its mark, and the texts come back,
--- in document order with a table's in the order LaTeX typesets it. A note in
--- an image's alt text is dropped first: the writer drops it there, and
--- deferring it too would set its text twice.
---@param blocks kast.Block[]
---@param next_id fun(): string
---@param pair NotePair
---@param place fun(note: kast.Note, mark: kast.RawInline): kast.Inline
---@return kast.Blocks marked
---@return kast.Blocks texts  empty with no note
local function defer_notes(blocks, next_id, pair, place)
  local texts = pandoc.Blocks({})
  local cleared = inspect.walk(blocks, inspect.UNNOTED_ALT)

  --- A note deferred, its text kept inside the citation that made it, when
  --- one did; the walk goes no further into it.
  ---@param note kast.Note
  ---@param citations kast.List|nil
  ---@return kast.Inline
  ---@return boolean
  local function defer(note, citations)
    local id = next_id()
    local content = citations and in_citation(note.content, citations) or note.content
    texts:extend(note_text(pair, id, content))
    return place(note, note_mark(pair, id)), false
  end

  --- A citation's notes deferred with it, in place; the walk goes no further.
  ---@param cite kast.Cite
  ---@return kast.Cite
  ---@return boolean
  local function cite_notes(cite)
    cite.content = inspect.walk_inlines(cite.content, {
      traverse = "topdown",
      Note = function(note)
        local mark = defer(note, cite.citations)
        return mark
      end,
    })
    return cite, false
  end
  local notes = {
    traverse = "topdown",
    Note = defer,
    Cite = cite_notes,
  }

  --- A table's notes deferred in typeset order, its children then left.
  ---@param tbl kast.Table
  ---@return kast.Table
  ---@return boolean
  local function table_notes(tbl)
    return in_typeset_order(tbl, notes), false
  end

  local marked = inspect.walk(cleared, {
    traverse = "topdown",
    Note = defer,
    Cite = cite_notes,
    Table = table_notes,
  })
  return marked, texts
end

--- What splits notes for places that can't hold them: from blocks, the blocks
--- with each note's mark in its place, and the texts. One serves a document:
--- its ids run on from call to call, as a class can set a heading's marks after
--- those of the blocks behind it.
---@return DeferNotes
function M.deferrer()
  local next_id = numberer(DEFERRED)
  return function(blocks, pair)
    return defer_notes(blocks, next_id, pair or PANDOC_PAIR, function(_, mark)
      return mark
    end)
  end
end

--- `blocks` with each note left a note holding only its mark, and the texts:
--- the writer still treats the mark as the note.
---@param blocks kast.Block[]
---@return kast.Blocks marked
---@return kast.Blocks texts  empty with no note
function M.hold(blocks)
  return defer_notes(blocks, numberer(ENDNOTE), PANDOC_PAIR, function(note, mark)
    note.content = pandoc.Blocks({ pandoc.Plain({ mark }) })
    return note
  end)
end

return M
