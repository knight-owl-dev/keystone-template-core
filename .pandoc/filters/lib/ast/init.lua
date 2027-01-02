-- ast/init.lua — KAST facade: the single seam over Pandoc AST construction,
-- serialization, and inspection. See https://keystone.knight-owl.dev/engine/kast/
--
-- Submodules are acquired through the global ks_require (installed by
-- lib/loader.lua) so they are parsed once per filter process. This file owns
-- the public surface: flat constructors for lowest ceremony, namespaced
-- helpers (kast.latex.*, kast.meta.*) for discoverability.

local cite = ks_require("ast.cite")
local construct = ks_require("ast.construct")
local css = ks_require("ast.css")
local document = ks_require("ast.document")
local hash = ks_require("ast.hash")
local html = ks_require("ast.html")
local latex = ks_require("ast.latex")
local line = ks_require("ast.line")
local math = ks_require("ast.math")
local mediabag = ks_require("ast.mediabag")
local meta = ks_require("ast.meta")
local notes = ks_require("ast.notes")
local inspect = ks_require("ast.inspect")
local runs = ks_require("ast.runs")

local kast = {}

-- Constructors are flat — kast.RawBlock(...) reads almost like pandoc.RawBlock.
-- Named one by one, not copied in a loop: LuaLS follows a named assignment, so
-- each keeps the type its wrapper declares.
kast.RawBlock = construct.RawBlock
kast.RawInline = construct.RawInline
kast.Str = construct.Str
kast.Para = construct.Para
kast.Plain = construct.Plain
kast.Div = construct.Div
kast.Header = construct.Header
kast.Span = construct.Span
kast.Strong = construct.Strong
kast.Underline = construct.Underline
kast.Strikeout = construct.Strikeout
kast.Link = construct.Link
kast.SmallCaps = construct.SmallCaps
kast.Mark = construct.Mark
kast.MARK = construct.MARK
kast.Superscript = construct.Superscript
kast.Subscript = construct.Subscript
kast.Code = construct.Code
kast.quote_as_text = construct.quote_as_text
kast.spaced = construct.spaced
kast.join = construct.join
kast.Space = construct.Space
kast.List = construct.List
kast.Blocks = construct.Blocks
kast.Attr = construct.Attr
kast.MetaList = construct.MetaList
kast.MetaString = construct.MetaString
kast.MetaInlines = construct.MetaInlines
kast.Remove = construct.Remove
kast.without_class = construct.without_class
kast.ordinary_link = construct.ordinary_link
kast.unframed = construct.unframed

-- Cohesive helpers are namespaced.
kast.cite = cite -- what the citation style makes of a citation
kast.css = css -- stylesheet rules and inline styles
kast.document = document -- a whole document, its metadata included
kast.hash = hash -- content-addressing digest
kast.html = html -- raw HTML elements
kast.latex = latex -- AST→LaTeX serialization, escaping, and command/env builders
kast.math = math -- per-target math convertibility probe
kast.mediabag = mediabag -- the document's resource store
kast.meta = meta -- reading, validating and extending document metadata
kast.notes = notes -- notes set apart from their marks in LaTeX

-- Traversal and parsing live at the top level (single, deliberate entry each).
kast.read = inspect.read
kast.read_fragment = inspect.read_fragment
kast.read_inlines = inspect.read_inlines
kast.to_json = inspect.to_json
kast.from_json = inspect.from_json
kast.walk = inspect.walk
kast.walk_inlines = inspect.walk_inlines
kast.holds_heading = inspect.holds_heading
kast.preorder = inspect.preorder
kast.each_attributed = inspect.each_attributed
kast.changing_attributed = inspect.changing_attributed
kast.has_identifier = inspect.has_identifier
kast.blocks_to_inlines = inspect.blocks_to_inlines
kast.line = line.read
kast.items = line.items
kast.roman = line.roman
kast.spanner = line.spanner
kast.without_notes = inspect.without_notes
kast.without_links = inspect.without_links
kast.without_styling = inspect.without_styling
kast.copied = inspect.copied
kast.dropping_citations = inspect.dropping_citations
kast.dropping_comments = inspect.dropping_comments
kast.replacing_inlines = inspect.replacing_inlines
kast.quote_marks = inspect.quote_marks
kast.setting_text = runs.setting_text
kast.setting_line = runs.setting_line
kast.setting_around = runs.setting_around

-- The inspection namespace is also exposed whole for element inspection
-- (kast.inspect.frame, kast.inspect.lead).
kast.inspect = inspect

return kast
