-- marks/setting.lua — The LaTeX that sets a running-header mark
--
-- A mark prints nothing; a head shows the marks its page holds. Which marks a
-- book has is marks/declarations.lua's, and where one lands is
-- includes/running-marks.tex's.

local kast = ks_require("ast")
local ns = ks_require("handlers.namespace")
local capitals = ks_require("running.capitals")
local boxes = ks_require("ruled-text.boxes")

local M = {}

-- The command an author's mark is set with, running-marks.tex's.
local SET = "keystonesetmark"

-- The class of a heading whose maker sets its marks; page-furniture.lua, which
-- marks the others, takes it off.
local OWN_MARK = ns.tag("own-mark")

--- A mark's text as a running head takes it: notes left out, highlight and lines
--- drawn as boxes, and its text marked for capitals.
---@param inlines kast.Inline[]  the value, one line
---@return string latex
local function text(inlines)
  return kast.latex.inlines(capitals.marked(boxes.drawn(kast.copied(inlines))))
end

--- What sets mark `name` to `inlines`, in the language its text is in, as babel
--- has `\markboth` do. The name is a validated identifier, emitted as it is.
---@param name string
---@param inlines kast.Inline[]  the value, one line
---@return table spec  as `kast.latex.command` takes
local function setting(name, inlines)
  local value = text(inlines)
  if value ~= "" then
    value = kast.latex.command("keystoneinlanguage", { args = { value } })
  end
  return { args = { name, value } }
end

--- A mark an author sets, on the page of the text after it.
---@param name string
---@param inlines kast.Inline[]  the value, one line
---@return kast.RawBlock
function M.set_block(name, inlines)
  return kast.latex.command_block(SET, setting(name, inlines))
end

--- The same, in a run of inlines.
---@param name string
---@param inlines kast.Inline[]  the value, one line
---@return kast.RawInline
function M.set_inline(name, inlines)
  return kast.latex.command_inline(SET, setting(name, inlines))
end

--- A mark set at this very point.
---@param name string
---@param inlines kast.Inline[]  the value, one line
---@return kast.RawBlock
function M.insert(name, inlines)
  return kast.latex.command_block("InsertMark", setting(name, inlines))
end

--- The marks a chapter sets, as `\chaptermark` does: its text, and an empty
--- section, or a chapter with none would show the previous chapter's.
---@param inlines kast.Inline[]  the text, one line
---@return kast.RawBlock
function M.chapter(inlines)
  return kast.latex.command_block("markboth", { args = { text(inlines), "" } })
end

--- The mark a section sets, as `\sectionmark` does.
---@param inlines kast.Inline[]  the text, one line
---@return kast.RawBlock
function M.section(inlines)
  return kast.latex.command_block("markright", { args = { text(inlines) } })
end

--- `heading`, to be left with the marks its maker sets.
---@param heading kast.Header
---@return kast.Header
function M.with_own(heading)
  heading.classes:insert(OWN_MARK)
  return heading
end

--- A heading `with_own` tagged, its tag off; nil for any other.
---@param heading kast.Header
---@return kast.Header|nil
function M.untagged(heading)
  if heading.classes:includes(OWN_MARK) then
    return kast.without_class(heading, OWN_MARK)
  end
end

--- A heading's own text, for a mark that follows the heading. The text is a
--- copy: its links are live in the heading.
---@param heading kast.Header
---@return kast.Inlines
function M.heading_text(heading)
  return kast.without_links((kast.line(heading.content)))
end

return M
