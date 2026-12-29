-- notes/collection.lua — What stands over a PDF's collected endnotes
--
-- Their heading, and the mark a running head shows over them: the heading's
-- text, then the pages the notes on each page belong to. LaTeX alone knows those
-- pages, so includes/endnote-pages.tex fills them in. Where the collection goes, and
-- what is in it, are finalize-endnotes.lua's.

local kast = ks_require("ast")
local locale = ks_require("locale")
local marks = ks_require("marks.setting")
local capitals = ks_require("running.capitals")

local M = {}

--- What the heading says: the author's title, else the word in the book's
--- language, English standing in for one with no words here.
---@param written kast.Inlines|nil  `notes-title`, which settle-fields.lua made one line
---@param book Locale
---@return kast.Inlines
function M.title(written, book)
  return written or kast.MetaInlines({ kast.Str(book.words.notes) })
end

--- The warning for a heading in English over a book in a language with no words
--- here; nil when the author titled it or the language has them.
---@param written kast.Inlines|nil  `notes-title`
---@param book Locale
---@return Callout|nil
function M.warning(written, book)
  if written ~= nil or not book.stands_in_for then
    return nil
  end
  return {
    problem = "Keystone has no heading for endnotes in lang '" .. book.stands_in_for .. "'",
    effect = "They are headed " .. book.words.notes .. ".",
    remedy = "Set notes-title in pandoc.yaml.",
    see = "https://keystone.knight-owl.dev/writing/notes-and-citations/#where-notes-land",
  }
end

--- The pages as the book's language writes one, or a range of them.
---@param book Locale
---@param pattern "page"|"pages"
---@return string latex
local function pages_named(book, pattern)
  local before, after = locale.around_pages(book, pattern)
  return kast.latex.inlines(capitals.marked({
    kast.Str(", " .. before),
    kast.latex.command_inline("keystonepagerange", { args = { "" } }),
    kast.Str(after),
  }))
end

--- What a running head shows over the notes.
---@param heading kast.Header
---@param book Locale
---@return kast.Inlines
local function head_text(heading, book)
  local text = marks.heading_text(heading)
  local pages = kast.latex.command_inline("keystonenotepages", {
    args = { pages_named(book, "page"), pages_named(book, "pages") },
  })
  text:insert(pages)
  return text
end

--- The heading, then its mark. A top-level division, unnumbered and out of the
--- contents, so the writer picks `\chapter*` or `\section*` as for the book's
--- own headings.
---@param title kast.Inlines
---@param book Locale
---@return kast.Block[]
function M.heading(title, book)
  local heading = kast.Header(1, title, kast.Attr("", { "unnumbered", "unlisted" }))
  local mark = marks.chapter(head_text(heading, book))
  return { marks.with_own(heading), mark }
end

return M
