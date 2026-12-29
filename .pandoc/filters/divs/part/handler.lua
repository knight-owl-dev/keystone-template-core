-- part handler — Start a part of the book at a # heading
--
-- `# The Sea {.part}`: a part groups the chapters after it, and # stays the
-- chapter. PDF sets the heading with the class's own \part, which macros.tex
-- swaps in for the heading's command, so it stays a heading for the filters
-- after this one: its notes, marks and label come out as any heading's.
-- settle-parts.lua numbers it elsewhere, and says where a part ends.

local kast = ks_require("ast")
local mark_setting = ks_require("marks.setting")

--- Stop the build on a heading no part can start at: only a top-level one
--- groups chapters.
---@param el kast.Header  a part Header
---@param report Report
local function check(el, report)
  if el.level > 1 then
    report.fatal({
      problem = "part: only a # heading can start a part",
      because = "A part groups the top-level headings.",
      remedy = "Make it a # heading.",
      see = "https://keystone.knight-owl.dev/writing/manuscript/#parts",
    })
  end
end

--- The heading alone: no other writer sets a part apart.
---@param el kast.Header  a part Header
---@param report Report
---@return kast.Header
local function bare(el, report)
  check(el, report)
  return kast.without_class(el, "part")
end

--- EPUB: the class stays for style.css, and the reader learns what the page is.
---@param el kast.Header  a part Header
---@param report Report
---@return kast.Header
local function epub(el, report)
  check(el, report)
  el.attributes["epub:type"] = el.attributes["epub:type"] or "part"
  return el
end

-- The mark `{part}` reads in a running head, which macros.tex declares.
local MARK = "keystonepart"

--- PDF: the swap, the heading, then the mark. An unnumbered part goes without
--- its class and between two commands instead, since Pandoc lists a starred
--- heading in the contents as a chapter. One left out of the contents keeps its
--- star, and its chapters go to the outline's root: with no entry of its own,
--- they would file under the part before.
---@param el kast.Header  a part Header
---@param report Report
---@return kast.Block[]
local function latex(el, report)
  local heading = bare(el, report)
  local swap = kast.latex.command_block("keystonepart")
  local mark = mark_setting.insert(MARK, mark_setting.heading_text(heading))
  if heading.classes:includes("unlisted") then
    return { kast.latex.command_block("keystoneoutlineroot"), swap, heading, mark }
  end
  if not heading.classes:includes("unnumbered") then
    return { swap, heading, mark }
  end
  return {
    kast.latex.command_block("keystonepartnumbersoff"),
    swap,
    kast.without_class(heading, "unnumbered"),
    kast.latex.command_block("keystonepartnumberson"),
    mark,
  }
end

---@type Handler
return {
  stage = "render",
  header = {
    latex = latex,
    epub = epub,
    default = bare,
  },
}
