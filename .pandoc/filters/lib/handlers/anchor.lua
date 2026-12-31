-- handlers/anchor.lua — Keep an element's identifier when its handler replaces it
--
-- A handler that replaces its element, with LaTeX around the content for one,
-- drops the identifier links lead to. The dispatcher puts it back here, so no
-- handler needs to. A handler that writes the identifier into its output, as
-- `figure` does with `\label`, takes it off the element.
--
-- An empty element holds it, ahead of the content: around an inline drop cap,
-- braces would end what it sets for its paragraph. Among blocks it goes past the
-- raw markup they open with, so a page break's lands on the page it opens, and
-- past a heading they open with: a PDF may turn the page at one, and an EPUB
-- starts a chapter's file there.

local kast = ks_require("ast")

local M = {}

--- Whether a block is raw markup, a group's marked opening included.
---@param block kast.Block
---@return boolean
local function is_raw(block)
  return block.t == "RawBlock" or kast.latex.opening_of(block) ~= nil
end

--- The heading `blocks` open with, past raw markup and inside divs, as the list
--- holding it and its position there; nil when they open with anything else.
---@param blocks kast.Block[]
---@return kast.Block[]|nil list
---@return integer|nil position
local function opening_heading(blocks)
  for i, block in ipairs(blocks) do
    if block.t == "Header" then
      return blocks, i
    end
    if not is_raw(block) then
      if block.t ~= "Div" then
        return nil
      end
      ---@cast block kast.Div
      return opening_heading(block.content)
    end
  end
end

--- Where `blocks` have content, past the raw markup they open with: past all of
--- it when they are nothing else, as a page break is.
---@param blocks kast.Block[]
---@return integer
local function opening_content(blocks)
  for i, block in ipairs(blocks) do
    if not is_raw(block) then
      return i
    end
  end
  return #blocks + 1
end

--- Set an anchor of `attr` in `blocks`.
---@param blocks kast.Block[]
---@param attr kast.Attr
---@return kast.Block[]
local function anchor_blocks(blocks, attr)
  local anchor = kast.Div({}, attr)
  local list, heading = opening_heading(blocks)
  if list then
    table.insert(list, heading + 1, anchor)
  else
    table.insert(blocks, opening_content(blocks), anchor)
  end
  return blocks
end

--- What a hook made of `el`, with `el`'s identifier when it left that out.
---@param el kast.Attributed  as the hook left it
---@param made HookBlocks|HookInlines  what the hook returned; nil leaves `el` as it is
---@return HookBlocks|HookInlines
function M.keep(el, made)
  local id = el.identifier
  if made == nil or made == el or id == "" then
    return made
  end
  local list = made.t and { made } or made
  local inline = el.t == "Span"
  if kast.has_identifier(inline and { kast.Plain(list) } or list, id) then
    return made
  end
  local attr = kast.Attr(id)
  if inline then
    return { kast.Span({}, attr), table.unpack(list) }
  end
  return anchor_blocks(list, attr)
end

return M
