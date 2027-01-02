-- ast/cite.lua — Citations set by citeproc apart from the document.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/
--
-- The citations run in a document of their own paragraphs, so what they set
-- can't shape what the book's own run sets, and the keys citeproc can't find
-- are read from what it logs.

local inspect = ks_require("ast.inspect")
local log = ks_require("ast.log")

local M = {}

-- The metadata citeproc reads to set a citation. The rest of the document's, a
-- note or a citation in its title among it, would change what it makes.
local CITATION_META = {
  "bibliography",
  "references",
  "lang",
  "link-citations",
  "link-bibliography",
  "citation-abbreviations",
  "notes-after-punctuation",
}

-- The message citeproc logs for a key the bibliography lacks, a braced key's
-- spaces included; nothing else in what it returns says so.
local NOT_FOUND = "citation (.+) not found$"

--- `meta`'s citation settings alone, its style `csl`.
---@param meta kast.Meta
---@param csl string
---@return table
local function citation_meta(meta, csl)
  local out = {}
  for _, key in ipairs(CITATION_META) do
    out[key] = meta[key]
  end
  out["csl"] = csl
  return out
end

--- The keys citeproc logged it couldn't find, as a set. A not-found is the
--- one warning it logs of these citations; the rest is information, the
--- bibliography and style it loaded.
---@param messages table  what the run logged
---@return table<string, true>
local function not_found(messages)
  local missing = {}
  for _, m in ipairs(messages) do
    local key = tostring(m.message or ""):match(NOT_FOUND)
    if key then
      missing[key] = true
    end
  end
  return missing
end

--- `cites` as citeproc sets them under the style `csl`, against `meta`'s
--- bibliography, in one run apart from the document: what each made, in
--- order, and the keys it couldn't find; nil and citeproc's error when it
--- fails.
--- citeproc sets a source's first citation in full and any after it short, so
--- the order is the caller's to choose.
---@param cites kast.Cite[]
---@param meta kast.Meta  the document's, its bibliography resolved
---@param csl string      a style's path
---@return kast.Inlines[]|nil made
---@return table<string, true>|string missing  or the error
function M.apart(cites, meta, csl)
  local ok, doc, messages = log.quietly(function()
    local paras = {}
    for i, cite in ipairs(cites) do
      paras[i] = pandoc.Para({ cite })
    end
    local doc = pandoc.Pandoc(paras, citation_meta(meta, csl))
    return pandoc.utils.citeproc(doc)
  end)
  if not ok then
    return nil, tostring(doc)
  end
  -- The bibliography citeproc appends after them is no citation's.
  local made = {}
  for i = 1, #cites do
    made[i] = doc.blocks[i].content
  end
  return made, not_found(messages)
end

--- The identifier of the div citeproc sets the bibliography in.
M.REFS = "refs"

--- Whether citeproc lists any source under `blocks`' `#refs` div: none with a
--- style that has no bibliography, or with no key it finds; and the keys it
--- couldn't find. True and none when it fails, which the build's own run reports.
---@param blocks kast.Blocks
---@param meta kast.Meta  the document's, its bibliography resolved
---@return boolean listed
---@return table<string, true> missing
function M.lists(blocks, meta)
  local ok, doc, messages = log.quietly(function()
    return pandoc.utils.citeproc(pandoc.Pandoc(blocks, meta))
  end)
  if not ok then
    return true, {}
  end
  local listed = false
  inspect.walk(doc.blocks, {
    Div = function(div)
      listed = listed or (div.identifier == M.REFS and #div.content > 0)
    end,
  })
  return listed, not_found(messages)
end

return M
