-- citation/init.lua — Where an element is in the manuscript, and its Markdown
--
-- A diagnostic cites an element by both. The position is an attribute on every
-- element that takes attributes. The Markdown is the first lines found there, as
-- the author typed them (source.lua). A build without positions, or a file that
-- can't be read, leaves only what Pandoc read, and the quote is rebuilt from
-- that (markup.lua).
--
-- Expansion rewrites a use into its handler's element, so a diagnostic raised
-- after it would cite markup the author never wrote. Expansion stamps the use,
-- and every use of its template, with the use's citation; a diagnostic prints
-- the stamp in place of the element's own. Everything else that comes from its
-- template or a value gets the use's position, and so its quote.
--
-- Both come off an element before its handler sees it (`take`), and the position
-- comes off every other element before any handler renders (`clearing`). So
-- neither reaches a handler or a writer.
--
-- Each key holds a slash, which Pandoc's Markdown reader never reads into one, so
-- neither a manuscript nor a template can forge or collide with it. The markup's
-- lines are joined by newlines, split again as they print.

local kast = ks_require("ast")
local markup = ks_require("citation.markup")
local source = ks_require("citation.source")
local text = ks_require("text")

local MARKUP = "keystone/cite"
-- The lint writes it, under the name publish.sh passes.
local POSITION = "keystone/at"

-- How much a quote shows: enough to recognize the element by.
local LINES, WIDTH = 4, 72

local M = {}

--- What a diagnostic cites an element by.
---@class Citation
---@field markup string|nil    its rebuilt quote, the lines joined by newlines; nil to rebuild it from the element
---@field position string|nil  its range in the source, as Pandoc writes one; nil when the build has none

--- Whether attribute `key` is the engine's own, and not the author's.
---@param key string
---@return boolean
function M.owns(key)
  return key == MARKUP or key == POSITION
end

--- The value `el` holds under `key`; nil when it has none, or carries no Attr.
---@param el kast.Block|kast.Inline|kast.Pandoc
---@param key string
---@return string|nil
local function held(el, key)
  ---@cast el { attributes: table<string, string>|nil }
  return el.attributes and el.attributes[key]
end

--- The quote of `el` rebuilt from what Pandoc read.
---@param el kast.Attributed|kast.CodeBlock
---@return string[]
local function rebuilt(el)
  return markup.quote(el, M.owns, WIDTH)
end

--- The citation of `el` as it stands.
---@param el kast.Attributed|kast.CodeBlock
---@return Citation
function M.capture(el)
  return { markup = table.concat(rebuilt(el), "\n"), position = held(el, POSITION) }
end

--- Stamp `el` with a citation.
---@param el kast.Attributed
---@param citation Citation  from capture
function M.stamp(el, citation)
  el.attributes[MARKUP] = citation.markup
  el.attributes[POSITION] = citation.position
end

--- Remove the stamp and the position from `el` and return them; nil when it has
--- neither.
---@param el kast.Block|kast.Inline
---@return Citation|nil
function M.take(el)
  local taken = { markup = held(el, MARKUP), position = held(el, POSITION) }
  if not next(taken) then
    return nil
  end
  ---@cast el kast.Attributed
  el.attributes[MARKUP], el.attributes[POSITION] = nil, nil
  return taken
end

--- What a diagnostic cites `el` by: `citation` when given, else what `el`
--- carries. The quote is the author's own text where there is a position to read
--- it by, else the citation's markup, else the element rebuilt as it stands. The
--- whole document gets no lines, since a quote of it would be the book's first
--- words.
---@param el kast.Block|kast.Inline|kast.Pandoc
---@param citation Citation|nil  taken off `el` earlier
---@return string[] lines
---@return string|nil at  where it is, as `file:line:column`
function M.describe(el, citation)
  citation = citation or { markup = held(el, MARKUP), position = held(el, POSITION) }
  local position = citation.position or ""
  local at = source.start(position)
  local written = source.quote(position, LINES, WIDTH)
  if written then
    return written, at
  elseif citation.markup then
    return text.lines(citation.markup), at
  elseif not el.t then
    return {}, at
  end
  ---@cast el kast.Attributed|kast.CodeBlock
  return rebuilt(el), at
end

--- `content` walked with `filter`. A plain list raises: walk_content gives nil for
--- one, and the content would be lost.
---@generic C: kast.Blocks|kast.Inlines
---@param content C
---@param filter kast.Filter
---@return C
local function walked(content, filter)
  return kast.inspect.walk_content(content, filter) or error("citation: takes Blocks or Inlines, not a plain list")
end

--- `content` with the position of `citation` on each element that has none, for
--- what a shortcut's use or a hook's block brings in.
---@generic C: kast.Blocks|kast.Inlines
---@param content C
---@param citation Citation  the use's or the block's; without a position, `content` is unchanged
---@return C
function M.positioned(content, citation)
  local position = citation.position
  if not position then
    return content
  end
  ---@param el kast.Attributed
  local function hand_on(el)
    el.attributes[POSITION] = el.attributes[POSITION] or position
  end
  return walked(content, kast.changing_attributed(hand_on))
end

--- `blocks` with no position on any element.
---@param blocks kast.Blocks
---@return kast.Blocks
function M.without_positions(blocks)
  ---@param el kast.Attributed
  local function clear(el)
    el.attributes[POSITION] = nil
  end
  return kast.walk(blocks, kast.changing_attributed(clear))
end

--- Remove the position from `el`, unless `el` is stamped: its handler's report
--- needs that one.
---@param el kast.Attributed
local function clear_unstamped(el)
  if not held(el, MARKUP) then
    el.attributes[POSITION] = nil
  end
end

--- The filter that removes positions before the handlers run. A stamped element
--- keeps its own, and so does one of a type in `kept`, unless a stamped element
--- holds it: the holder's handler reads it first.
---@param kept table<string, boolean>  element types whose hooks still have to cite them
---@return kast.Filter
function M.clearing(kept)
  local clear_all = kast.changing_attributed(clear_unstamped)
  return kast.changing_attributed(function(el)
    if held(el, MARKUP) then
      -- All it holds is cleared in this one walk, however deep the stamps nest.
      el.content = walked(el.content, clear_all)
      return false
    elseif not kept[el.t] then
      clear_unstamped(el)
    end
  end)
end

return M
