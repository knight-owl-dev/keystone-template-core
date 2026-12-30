-- held-headings.lua — Sets a heading held at the end of what holds it
--
-- A LaTeX class runs a deep heading into its paragraph, holding it until that
-- paragraph starts. One that ends a quote, a list item, a definition, a table
-- cell or an endnote has none to come there, and LaTeX drops it with the group;
-- so it does at the end of an element whose handler declares the `encloses`
-- trait. Whatever holds a heading ends here with the command that sets a held one
-- (includes/base-style.tex), which does nothing when none is: which levels run in
-- is the class's to say.
--
-- PDF only, and ahead of the handlers: once one has rendered, its element's end
-- is raw LaTeX.
--
-- See https://keystone.knight-owl.dev/engine/handlers/#traits for the trait.

local kast = ks_require("ast")

local M = {}

local SET_HELD = "keystonesetheldheading"

--- `blocks`, a heading still held at their end set; whether they hold one.
--- What follows a heading may print nothing, so any heading is reason enough: the
--- command does nothing once its text has run.
---@param blocks kast.Blocks
---@return boolean
local function append_set(blocks)
  if not kast.holds_heading(blocks) then
    return false
  end
  blocks:insert(kast.latex.command_block(SET_HELD))
  return true
end

--- An element holding blocks, a heading held at their end set; nil when they
--- hold none.
---@generic T: kast.BlockQuote|kast.Div|kast.Note
---@param el T
---@return T|nil
local function set_last(el)
  return append_set(el.content) and el or nil
end

--- An element whose handler declares `encloses`, as `set_last` leaves one; nil
--- too when the handler wraps nothing around it.
---@param el kast.Div
---@param use TraitUse
---@return kast.Div|nil
function M.set_enclosed(el, _, use)
  local when = use.settings.when
  if when and not when(el) then
    return nil
  end
  return set_last(el)
end

--- A list, a heading held at an item's end set; nil when none holds one.
---@generic T: kast.BulletList|kast.OrderedList
---@param list T
---@return T|nil
local function items(list)
  local found = false
  for _, item in ipairs(list.content) do
    found = append_set(item) or found
  end
  return found and list or nil
end

--- A definition list, a heading held at a definition's end set; nil when none holds one.
---@param list kast.DefinitionList
---@return kast.DefinitionList|nil
local function definitions(list)
  local found = false
  for _, item in ipairs(list.content) do
    for _, definition in ipairs(item[2]) do
      found = append_set(definition) or found
    end
  end
  return found and list or nil
end

--- Whether a cell of `rows` holds a heading, each held at its end set.
---@param rows kast.List<kast.Row>
---@return boolean
local function set_rows(rows)
  local found = false
  for _, row in ipairs(rows) do
    for _, cell in ipairs(row.cells) do
      found = append_set(cell.contents) or found
    end
  end
  return found
end

--- A table, a heading held at a cell's end set; nil when none holds one.
---@param tbl kast.Table
---@return kast.Table|nil
local function cells(tbl)
  local found = set_rows(tbl.head.rows)
  for _, body in ipairs(tbl.bodies) do
    found = set_rows(body.head) or found
    found = set_rows(body.body) or found
  end
  found = set_rows(tbl.foot.rows) or found
  return found and tbl or nil
end

--- What Pandoc encloses itself: each element type's function, for the pass
--- routing the trait's elements to `set_enclosed`.
M.CONTAINERS = {
  BlockQuote = set_last,
  BulletList = items,
  OrderedList = items,
  DefinitionList = definitions,
  Table = cells,
  Note = set_last,
}

return M
