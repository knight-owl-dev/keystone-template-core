-- ast/html.lua — HTML KAST writes itself
--
-- For an element Pandoc has no constructor for, or one that must be raw. What a
-- Div or Span can say stays one, and Pandoc writes its HTML.
-- Exposed through the KAST facade (ks_require("ast")) as kast.html.*.

---@alias HtmlPair { [1]: string, [2]: string|number }  a name and its value

local M = {}

local ESCAPES = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }

--- `text` with the characters HTML reads as markup escaped.
---@param text string
---@return string
local function escaped(text)
  return (text:gsub('[&<>"]', ESCAPES))
end

--- An element's opening tag, its attributes in the order given.
---@param name string
---@param attributes HtmlPair[]
---@return string
local function opening(name, attributes)
  local parts = { name }
  for _, pair in ipairs(attributes) do
    local value = escaped(tostring(pair[2]))
    parts[#parts + 1] = pair[1] .. '="' .. value .. '"'
  end
  return "<" .. table.concat(parts, " ") .. ">"
end

--- An element's closing tag.
---@param name string
---@return string
local function closing(name)
  return "</" .. name .. ">"
end

--- An element holding text, which is escaped.
---@param name string
---@param attributes HtmlPair[]
---@param text string
---@return string html
local function element(name, attributes, text)
  return opening(name, attributes) .. escaped(text) .. closing(name)
end

--- An element holding text, as a block of its own.
---@param name string
---@param attributes HtmlPair[]
---@param text string
---@return kast.RawBlock
function M.element_block(name, attributes, text)
  return pandoc.RawBlock("html", element(name, attributes, text))
end

--- An element holding text, in a run of inlines.
---@param name string
---@param attributes HtmlPair[]
---@param text string
---@return kast.RawInline
function M.element_inline(name, attributes, text)
  return pandoc.RawInline("html", element(name, attributes, text))
end

--- `blocks` in an element; they stay AST, for the writer to set.
---@param name string
---@param attributes HtmlPair[]
---@param blocks kast.Block[]
---@return kast.Blocks
function M.wrap_blocks(name, attributes, blocks)
  local out = pandoc.Blocks({ pandoc.RawBlock("html", opening(name, attributes)) })
  out:extend(blocks)
  out:insert(pandoc.RawBlock("html", closing(name)))
  return out
end

return M
