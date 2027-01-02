-- settings.lua — The metadata keys that configure a build
--
-- A key here tells the engine or Pandoc how to build, head and foot text and the
-- endnotes' heading included. Any other is the document's: what its title page
-- and headings print, `toc-title` say, its properties, or a key of the author's
-- own. The difference shows in DOCX and ODT, whose writers list a key they don't
-- know as a custom property.
--
-- A setting added to pandoc.yaml or a target joins the list.

local collections = ks_require("collections")

local M = {}

-- The engine's own keys: a target's declarations, and the state its filters
-- share.
local RESERVED = "keystone-"

local KEYS = collections.set_of({
  -- Set by each target.
  "documentclass",
  "css",
  "header-includes",
  -- Set by the author.
  "target",
  "toc",
  "toc-depth",
  "numbersections",
  "secnumdepth",
  "justify-control",
  "indent-control",
  "note-placement",
  "notes-title",
  "marks",
  "header-text",
  "header-text-recto",
  "header-text-verso",
  "header-rule",
  "footer-text",
  "footer-text-recto",
  "footer-text-verso",
  "footer-text-opening",
  "footer-text-opening-column",
  "page-number-position",
  "xmp-metadata",
  "papersize",
  "geometry",
  "fontsize",
  "linestretch",
  "colorlinks",
  "linkcolor",
  "urlcolor",
  "citecolor",
  "toccolor",
  "fontfamily",
  "monofont",
  "draft",
  "draft-scale",
  "classoption",
  "code-theme",
  "cover-image",
  -- The date an EPUB's file carries; no other format's writer reads it.
  "date-meta",
  -- Read by citeproc.
  "bibliography",
  "csl",
  "citation-style",
  "citation-abbreviations",
  "notes-after-punctuation",
  "link-citations",
  "link-bibliography",
  "nocite",
  "references",
  "suppress-bibliography",
})

--- Whether metadata key `key` configures the build.
---@param key string
---@return boolean
function M.is_setting(key)
  return KEYS[key] == true or key:sub(1, #RESERVED) == RESERVED
end

return M
