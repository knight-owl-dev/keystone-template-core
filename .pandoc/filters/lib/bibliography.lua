-- bibliography.lua — The bibliography citeproc appends to the body
--
-- citeproc fills a `#refs` div the author placed, or appends one at the body's
-- end under the metadata's title, unless told to print none. This says which,
-- and makes what it appends, for a caller that needs it in the body sooner.

local kast = ks_require("ast")

local M = {}

--- The metadata key heading an appended bibliography.
M.TITLE = "reference-section-title"

-- What citeproc takes as true, in any case.
local SUPPRESSED = { ["true"] = true, yes = true, t = true }

--- Whether citeproc appends the bibliography: the author neither placed nor
--- suppressed it.
---@param meta kast.Meta
---@param blocks kast.Blocks  the body
---@return boolean
function M.is_appended(meta, blocks)
  local placed = false
  kast.walk(blocks, {
    Div = function(div)
      placed = placed or div.identifier == kast.cite.REFS
    end,
  })
  local suppress = kast.meta.stringify(meta["suppress-bibliography"])
  return not placed and not SUPPRESSED[suppress:lower()]
end

--- What citeproc appends under `title`: its heading, and the div it fills.
---@param title kast.Inlines
---@return kast.Blocks
function M.under(title)
  return kast.Blocks({
    kast.Header(1, title, kast.Attr("bibliography", { "unnumbered" })),
    kast.Div({}, kast.Attr(kast.cite.REFS)),
  })
end

return M
