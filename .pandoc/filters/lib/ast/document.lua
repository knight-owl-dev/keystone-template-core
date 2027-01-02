-- ast/document.lua — A whole document: its text and its metadata. Part of KAST;
-- see https://keystone.knight-owl.dev/engine/kast/

local inspect = ks_require("ast.inspect")
local metadata = ks_require("ast.meta")

local M = {}

--- Walk `doc` with `filter`, its metadata as well as its text.
---@param doc kast.Pandoc
---@param filter kast.Filter
function M.walk(doc, filter)
  doc.blocks = inspect.walk(doc.blocks, filter)
  metadata.walk_fields(doc.meta, filter)
end

return M
