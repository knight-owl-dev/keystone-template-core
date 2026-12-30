-- shortcuts/forms.lua — The forms a shortcut is used in
--
-- A use is a div, a span or a heading. Each form has the element type Pandoc
-- reads it as and the hook a handler renders it with; a div and a span also have
-- a template: the definition key holding it, how it is read, and whether its
-- content is inlines. A heading has none: its text is its content.
-- Every stage reads forms through here, so a form is added in one place.
--
-- Two attributes an entry can bind are fields of the element itself:
-- `identifier`, Pandoc's own, and `content`, what the element holds, which the
-- value fills as a line of Markdown.

local kast = ks_require("ast")

local M = {}

---@alias Form "div"|"span"|"heading"
---@alias TemplatedForm "div"|"span"  a form with a template

-- A template reads on its own, as a fragment:
-- https://keystone.knight-owl.dev/shortcuts/writing-shortcuts/#how-a-template-is-read
local SPEC = {
  div = { element = "Div", build = kast.Div, hook = "div", key = "body", blocks = true, reading = {} },
  span = {
    element = "Span",
    build = kast.Span,
    hook = "span",
    key = "span",
    inline = true,
    -- A span's lone image stays inline.
    reading = { figures = false },
  },
  -- The reader gives each heading an identifier, which can't be told from an
  -- author's #id, and its anchor is the heading's: no entry takes or sets it.
  -- `part` says where a part of the book ends (settle-parts.lua), whatever the
  -- heading's style.
  heading = { element = "Header", hook = "header", keeps = { identifier = true }, passes = { part = true } },
}

--- The attribute a bind fills an element's content by.
M.CONTENT = "content"

-- The attributes that are fields of an element, which every element has.
local FIELDS = { identifier = true, [M.CONTENT] = true }

-- The styles Pandoc reads from a span's class, and that class. `[tea]{.smallcaps
-- as=x}` is a span holding the small caps, and they hold the text.
local STYLES = { SmallCaps = "smallcaps", Underline = "underline" }

--- Every form, in a fixed order.
M.ALL = { "div", "span", "heading" }

--- The forms with a template, in a fixed order.
---@type TemplatedForm[]
M.TEMPLATED = { "div", "span" }

local BY_ELEMENT = {}
for form, spec in pairs(SPEC) do
  BY_ELEMENT[spec.element] = form
end

--- The form an element of type `t` is used in, or nil.
---@param t string  a Pandoc element type, as el.t
---@return Form|nil
function M.of(t)
  return BY_ELEMENT[t]
end

--- The definition key holding a form's template; nil for a heading.
---@param form Form
---@return string|nil
---@overload fun(form: TemplatedForm): string
function M.key(form)
  return SPEC[form].key
end

--- How a form's template is read, as kast.read_fragment's options.
---@param form TemplatedForm
---@return table
function M.reading(form)
  return SPEC[form].reading
end

--- The Pandoc element type `form` is used in, as el.t names it.
---@param form Form
---@return string
function M.element(form)
  return SPEC[form].element
end

--- A new element of `form` with `content` in it.
---@param form TemplatedForm
---@param content kast.Block[]|kast.Inlines
---@param attr kast.Attr
---@return kast.Div|kast.Span
function M.build(form, content, attr)
  return SPEC[form].build(content, attr)
end

--- The form of an element that wraps the content of a use in `form`: a div for a
--- div's blocks, a span for the text of a span or a heading.
---@param form Form
---@return TemplatedForm
function M.around_content(form)
  return SPEC[form].blocks and "div" or "span"
end

--- The key of a handler's hook table that renders `form`.
---@param form Form
---@return string
function M.hook(form)
  return SPEC[form].hook
end

--- Whether a form's content is inlines: its template is one paragraph.
---@param form Form
---@return boolean
function M.inline(form)
  return SPEC[form].inline == true
end

--- A form's template content from its parsed blocks: a body's blocks, or an
--- inline form's one paragraph's inlines.
---@param form TemplatedForm
---@param blocks kast.Blocks
---@return kast.Blocks|kast.Inlines
function M.content(form, blocks)
  if not M.inline(form) then
    return blocks
  end
  -- An inline form's template is one paragraph: templates.lua refuses any other.
  local para = blocks[1]
  ---@cast para kast.Para
  return para.content
end

--- An element's content in `form` from one line: a paragraph where the form
--- holds blocks, the inlines themselves elsewhere. An empty line is no content.
---@param form Form
---@param line kast.Inlines
---@return kast.Block[]|kast.Inlines
function M.holding(form, line)
  if not SPEC[form].blocks then
    return line
  end
  return #line > 0 and { kast.Para(line) } or {}
end

--- The style around all that `el` holds, or nil.
---@param el table  an element with content
---@return table|nil
local function style_in(el)
  local only = #el.content == 1 and el.content[1]
  return only and STYLES[only.t] and only or nil
end

--- Whether `el` holds nothing, or only an empty style.
---@param el table  an element with content
---@return boolean
function M.is_empty(el)
  local style = style_in(el)
  if style then
    return M.is_empty(style)
  end
  return #el.content == 0
end

--- Gives an element with no text back the classes Pandoc read as styles inside it,
--- so they style what it expands to. Beside text they can't be told from a style
--- the author put on that text alone.
---@param el kast.Attributed
function M.restore_classes(el)
  if not M.is_empty(el) then
    return
  end
  local style = style_in(el)
  while style do
    el.classes:insert(STYLES[style.t])
    el.content = style.content
    style = style_in(el)
  end
end

--- Replaces what `el` holds with `content`, keeping a style around it.
---@param el table  an element with content
---@param content kast.Block[]|kast.Inlines
function M.put(el, content)
  local style = style_in(el)
  if style then
    M.put(style, content)
    content = { style }
  end
  el.content = content
end

--- A form's content walked with `filter`, as KAST walks blocks or inlines.
---@param form TemplatedForm
---@param content kast.Blocks|kast.Inlines  as M.content gives it
---@param filter kast.Filter
---@return kast.Blocks|kast.Inlines
function M.walk(form, content, filter)
  return (M.inline(form) and kast.walk_inlines or kast.walk)(content, filter)
end

--- Whether a form has a template; a heading's text is its content instead.
---@param form Form
---@return boolean
function M.templated(form)
  return SPEC[form].key ~= nil
end

--- Whether a use in `form` keeps attribute `attr` from every entry: no entry
--- takes it, sets it, or asks for it. A heading keeps its identifier.
---@param form Form
---@param attr string
---@return boolean
function M.keeps(form, attr)
  local kept = SPEC[form].keeps
  return kept ~= nil and kept[attr] == true
end

--- The attributes a use in `form` may write that no entry declares. They stay on
--- the element, for the engine to read.
---@param form Form
---@return table<string, true>
function M.passes(form)
  return SPEC[form].passes or {}
end

--- Whether an element in `form` takes attribute `attr` with no entry for it: a
--- field of the element, or one its form passes on.
---@param form Form
---@param attr string
---@return boolean
function M.takes_unasked(form, attr)
  return FIELDS[attr] == true or M.passes(form)[attr] == true
end

--- A table holding an empty table per form with a template.
---@return table<TemplatedForm, table>
function M.each()
  local out = {}
  for _, form in ipairs(M.TEMPLATED) do
    out[form] = {}
  end
  return out
end

--- The forms a handler renders: one per hook its table carries.
---@param raw table  a loaded handler table
---@return table<Form, boolean>
function M.rendered_by(raw)
  local out = {}
  for _, form in ipairs(M.ALL) do
    out[form] = raw[SPEC[form].hook] ~= nil
  end
  return out
end

return M
