---@meta
-- ast/types.lua — LuaLS definitions for the kast.* types
--
-- Generated from surface.lua beside it. Edit that file and regenerate;
-- Keystone's contract holds each declaration here to the Pandoc the image
-- pins.

local M = {}

--- A document's metadata: each value a string, a boolean, inlines, blocks, a list or a map.
---@alias kast.MetaValue string|boolean|kast.Inlines|kast.Blocks|kast.List<any>|table

---@class kast.Meta: { [string]: kast.MetaValue }

--- An element a handler hooks: each carries an Attr.
---@alias kast.Attributed kast.Div|kast.Span|kast.Header|kast.Figure

--- A Pandoc List: an array with helper methods.
---@class kast.List<T>: { [integer]: T }
---@field includes fun(self: kast.List<T>, value: T): boolean
---@field insert fun(self: kast.List<T>, value: T)
---@field extend fun(self: kast.List<T>, list: T[]): kast.List<T>

--- A list of inline elements.
---@class kast.Inlines: { [integer]: kast.Inline }
---@field includes fun(self: kast.Inlines, value: kast.Inline): boolean
---@field insert fun(self: kast.Inlines, value: kast.Inline)
---@field extend fun(self: kast.Inlines, list: kast.Inline[]): kast.Inlines
---@field walk fun(self: kast.Inlines, filter: kast.Filter): kast.Inlines

--- A list of block elements.
---@class kast.Blocks: { [integer]: kast.Block }
---@field includes fun(self: kast.Blocks, value: kast.Block): boolean
---@field insert fun(self: kast.Blocks, value: kast.Block)
---@field extend fun(self: kast.Blocks, list: kast.Block[]): kast.Blocks
---@field walk fun(self: kast.Blocks, filter: kast.Filter): kast.Blocks

--- An inline element; `t` names its type.
---@class kast.Inline
---@field t string
M.Inline = {}

---@return kast.Inline
function M.Inline:clone() end

--- A block element; `t` names its type.
---@class kast.Block
---@field t string
M.Block = {}

---@return kast.Block
function M.Block:clone() end

--- An element's attribute set: identifier, classes and key-value attributes.
---@class kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>

--- A figure's caption: its long form, and the short one a list of figures takes.
---@class kast.Caption
---@field long kast.Blocks
---@field short? kast.Inlines

--- A run of text; whitespace between words is a Space of its own.
---@class kast.Str: kast.Inline
---@field text string

--- The space between two words.
---@class kast.Space: kast.Inline

--- Inline markup the named writer passes through verbatim.
---@class kast.RawInline: kast.Inline
---@field format string
---@field text string

--- Emphasized inlines.
---@class kast.Emph: kast.Inline
---@field content kast.Inlines

--- Strongly emphasized inlines.
---@class kast.Strong: kast.Inline
---@field content kast.Inlines

--- Inlines in small caps.
---@class kast.SmallCaps: kast.Inline
---@field content kast.Inlines

--- Underlined inlines.
---@class kast.Underline: kast.Inline
---@field content kast.Inlines

--- Inlines struck through.
---@class kast.Strikeout: kast.Inline
---@field content kast.Inlines

--- Inlines set raised and smaller.
---@class kast.Superscript: kast.Inline
---@field content kast.Inlines

--- Inlines set lowered and smaller.
---@class kast.Subscript: kast.Inline
---@field content kast.Inlines

--- Code set in a line.
---@class kast.Code: kast.Inline
---@field text string
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>

--- Math: `InlineMath` in its line, or `DisplayMath` on lines of its own.
---@class kast.Math: kast.Inline
---@field mathtype string
---@field text string

--- A footnote: its blocks, set where the reference falls.
---@class kast.Note: kast.Inline
---@field content kast.Blocks

--- A quote typed with straight marks: `DoubleQuote` or `SingleQuote`, the marks not in its content.
---@class kast.Quoted: kast.Inline
---@field quotetype string
---@field content kast.Inlines

--- One source a Cite names: its key, how it reads, and the words around it.
---@class kast.Citation
---@field id string
---@field mode string
---@field prefix kast.Inlines
---@field suffix kast.Inlines

--- A citation: the sources it names, and its text as written, which citeproc replaces.
---@class kast.Cite: kast.Inline
---@field citations kast.List<kast.Citation>
---@field content kast.Inlines

--- A generic inline container: `[text]{…}`.
---@class kast.Span: kast.Inline
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>
---@field content kast.Inlines

--- A link: its text, where it leads, and its title.
---@class kast.Link: kast.Inline
---@field content kast.Inlines
---@field target string
---@field title string
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>

--- An image: its source, its title, and the caption its alt text reads as.
---@class kast.Image: kast.Inline
---@field src string
---@field title string
---@field caption kast.Inlines
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>

--- A paragraph.
---@class kast.Para: kast.Block
---@field content kast.Inlines

--- Inlines with no paragraph spacing around them.
---@class kast.Plain: kast.Block
---@field content kast.Inlines

--- A fenced code block: its text verbatim, and the Attr its fence carries.
---@class kast.CodeBlock: kast.Block
---@field text string
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>

--- Block markup the named writer passes through verbatim.
---@class kast.RawBlock: kast.Block
---@field format string
---@field text string

--- A generic block container: a fenced `:::` div.
---@class kast.Div: kast.Block
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>
---@field content kast.Blocks

--- A block quotation.
---@class kast.BlockQuote: kast.Block
---@field content kast.Blocks

--- A figure: its blocks, with a caption of its own.
---@class kast.Figure: kast.Block
---@field caption kast.Caption
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>
---@field content kast.Blocks

--- An unordered list; each item is a list of blocks.
---@class kast.BulletList: kast.Block
---@field content kast.List<kast.Blocks>

--- A numbered list; each item is a list of blocks.
---@class kast.OrderedList: kast.Block
---@field content kast.List<kast.Blocks>
---@field start integer
---@field style string
---@field delimiter string

--- Lines kept as written, as verse; each line is a list of inlines.
---@class kast.LineBlock: kast.Block
---@field content kast.List<kast.Inlines>

--- Terms and their definitions; each item pairs a term's inlines with a list of block lists.
---@class kast.DefinitionList: kast.Block
---@field content kast.List<table>

--- A table cell: the blocks it holds.
---@class kast.Cell
---@field contents kast.Blocks

--- A table row: its cells.
---@class kast.Row
---@field cells kast.List<kast.Cell>

--- A body of table rows: `head` rows lead it, then `body` rows.
---@class kast.TableBody
---@field head kast.List<kast.Row>
---@field body kast.List<kast.Row>

--- A table's head rows, repeated on each page a long PDF table spans.
---@class kast.TableHead
---@field rows kast.List<kast.Row>

--- A table's closing rows.
---@class kast.TableFoot
---@field rows kast.List<kast.Row>

--- A table: its caption, head, bodies and foot.
---@class kast.Table: kast.Block
---@field caption kast.Caption
---@field head kast.TableHead
---@field bodies kast.List<kast.TableBody>
---@field foot kast.TableFoot

--- A heading; `level` is its depth, from 1.
---@class kast.Header: kast.Block
---@field level integer
---@field attr kast.Attr
---@field identifier string
---@field classes kast.List<string>
---@field attributes table<string, string>
---@field content kast.Inlines

--- A whole document: its blocks and its metadata.
---@class kast.Pandoc
---@field blocks kast.Blocks
---@field meta kast.Meta
M.Pandoc = {}

---@param filter kast.Filter
---@return kast.Pandoc
function M.Pandoc:walk(filter) end

---@class kast.PandocUtils
---@field stringify fun(value: any): string
---@field type fun(value: any): string?
---@field sha1 fun(contents: string): string
---@field blocks_to_inlines fun(blocks: kast.Block[], sep?: kast.Inlines): kast.Inlines
---@field citeproc fun(doc: kast.Pandoc): kast.Pandoc

---@class kast.PandocMediabag
---@field insert fun(name: string, media_type: string, contents: string)
---@field fetch fun(source: string): string?, string?
---@field list fun(): table
---@field write fun(dir: string, name?: string)
---@field lookup fun(name: string): string?, string?

---@class kast.PandocLog
---@field silence fun(fn: fun(): any): table, any

--- The functions KAST calls. The rest of Pandoc's module (path, system, yaml,
--- …) is the host surface, which KAST does not declare.
---@class kast.PandocModule
---@field Str fun(text: string): kast.Str
---@field Space fun(): kast.Space
---@field RawInline fun(format: string, text: string): kast.RawInline
---@field Strong fun(content: kast.Inline[]|string): kast.Strong
---@field Link fun(content: kast.Inline[]|string, target: string, title?: string, attr?: kast.Attr): kast.Link
---@field SmallCaps fun(content: kast.Inline[]|string): kast.SmallCaps
---@field Underline fun(content: kast.Inline[]|string): kast.Underline
---@field Strikeout fun(content: kast.Inline[]|string): kast.Strikeout
---@field Superscript fun(content: kast.Inline[]|string): kast.Superscript
---@field Subscript fun(content: kast.Inline[]|string): kast.Subscript
---@field Span fun(content: kast.Inline[]|string, attr?: kast.Attr): kast.Span
---@field Para fun(content: kast.Inline[]|string): kast.Para
---@field Plain fun(content: kast.Inline[]|string): kast.Plain
---@field RawBlock fun(format: string, text: string): kast.RawBlock
---@field Header fun(level: integer, content: kast.Inline[]|string, attr?: kast.Attr): kast.Header
---@field Div fun(content: kast.Block[], attr?: kast.Attr): kast.Div
---@field Attr fun(identifier?: string, classes?: string[], attributes?: table<string, string>): kast.Attr
---@field List fun(items?: any[]): kast.List<any>
---@field Inlines fun(items: kast.Inline[]|string): kast.Inlines
---@field Blocks fun(items: kast.Block[]): kast.Blocks
---@field Pandoc fun(blocks: kast.Block[], meta?: table): kast.Pandoc
---@field MetaList fun(items?: any[]): kast.List<any>
---@field MetaString fun(text: string): string
---@field MetaInlines fun(inlines: kast.Inline[]|string): kast.Inlines
---@field read fun(markup: string, format: string|table|nil): kast.Pandoc
---@field write fun(doc: kast.Pandoc, format: string, options?: table): string
---@field utils kast.PandocUtils
---@field mediabag kast.PandocMediabag
---@field log kast.PandocLog
---@field [string] any
pandoc = {}

return M
