-- notes/code.lua — The code blocks of a note, saved apart and called by number
--
-- LaTeX can't read a code block inside a command's argument, and a note is in one
-- wherever a command sets the text around it, as in a dialog turn or a title, or
-- takes the note itself, as in an aside or a column. A number is safe there, in
-- capitals too, so each block is saved under one, in the preamble, and called from
-- its place (includes/note-code.tex).

local kast = ks_require("ast")

local M = {}

local NO_BREAK_SPACE = "\u{A0}"

--- A definition list whose code starts below its term. LaTeX sets what opens a
--- definition beside the term, and Pandoc's writer starts a line for a code block
--- (defListItemToLaTeX in its Writers/LaTeX.hs), but not for one saved.
---@param list kast.DefinitionList
---@return kast.DefinitionList
local function start_code_below_term(list)
  for _, item in ipairs(list.content) do
    local first = item[2][1]
    if first and first[1] and first[1].t == "CodeBlock" then
      table.insert(first, 1, kast.Plain({ kast.Str(NO_BREAK_SPACE) }))
    end
  end
  return list
end

--- What saves the code in a document's notes.
---@return fun(note: kast.Note): kast.Note save  leaves each block's number in its place
---@return kast.Blocks saved  the blocks for the preamble; grows with each note
function M.saver()
  local saved = kast.Blocks({})
  local count = 0

  --- A block's identifier stays in the note, for a link to land there.
  ---@param block kast.CodeBlock
  ---@return kast.Block
  local function save_block(block)
    count = count + 1
    local args = { tostring(count) }
    local identifier = block.identifier
    block.identifier = ""
    saved:extend(kast.latex.env("keystonesavedcode", { block }, { args = args }))
    local place = kast.latex.command_block("keystonesetcode", { args = args })
    return identifier == "" and place or kast.Div({ place }, kast.Attr(identifier))
  end

  --- `note` with each code block saved, its number in its place.
  ---@param note kast.Note
  ---@return kast.Note
  local function save(note)
    local content = kast.walk(note.content, { DefinitionList = start_code_below_term })
    note.content = kast.walk(content, { CodeBlock = save_block })
    return note
  end

  return save, saved
end

return M
