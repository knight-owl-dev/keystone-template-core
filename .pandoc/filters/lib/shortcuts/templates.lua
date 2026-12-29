-- shortcuts/templates.lua — The facts each template holds
--
-- A stage of the shortcuts compiler. It parses each distinct `body`
-- and `span` once, the only parse a template gets, and records the template's
-- divs, spans and headings in pre-order: the elements a bind routes to and a
-- slot is chosen from. The parse is kept as Pandoc's JSON, from which compile
-- tags the template the filter decodes. A string's facts are kept per form,
-- since a body and a span read the same string apart. An element's name, its
-- `as` attribute, is kept apart from the others. The stage reads the merged set,
-- since a book's shortcuts build on the system's templates, and refuses only
-- what the owner wrote: the system's passed when the image was built.

local binds = ks_require("shortcuts.bind")
local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local kast = ks_require("ast")
local mixins = ks_require("shortcuts.mixins")
local refusal = ks_require("shortcuts.refusal")

local M = {}

---@class TemplateElement  a div, span or heading of a template
---@field form Form
---@field key string|nil                   the target a bind reaches it by: its name, or else its leading class
---@field name string|nil                  as the template names it
---@field leading string|nil               its first class, mix-ins aside
---@field classes string[]
---@field attributes table<string, string>  as the template bakes them, its name aside
---@field identifier string|nil            as the template bakes it
---@field empty boolean                    whether it holds no content
---@field last integer                     the index of the last element inside it; its own when there is none

---@class TemplateFacts  one template string's parse; keyed by form, then by markdown
---@field markdown string                  the string a definition wrote
---@field form TemplatedForm
---@field elements TemplateElement[]       in source order (pre-order)
---@field unreached string[]                the names of elements no bind reaches
---@field parsed string                    the parse, as Pandoc's JSON

---@type RefusalRule[]
local RULES = {
  {
    id = "span",
    group = "template",
    problem = "has a span that isn't one paragraph",
    because = "A span template is the inlines a span holds.",
    remedy = "Write one paragraph, escaping what reads as a block (2024\\. An edition); blocks belong in body.",
  },
  {
    id = "name",
    group = "element",
    problem = "has element names a bind can't use",
    because = "A name is written as a class is, and class already means the shortcut's own element.",
    remedy = "Rename them.",
  },
  {
    id = "unreached_name",
    group = "element",
    problem = "has names on elements a bind can't reach",
    because = "A bind reaches a template's divs, spans and headings.",
    remedy = "Take the name off.",
  },
  {
    id = "shared_name",
    group = "element",
    problem = "has element names that match another element",
    because = "A name finds one element of its template, so no other may have it as its name or its first class, mix-ins aside.",
    remedy = "Rename them.",
  },
}

--- Visit a template's divs, spans and headings in pre-order, as `fn(el, index)`
--- with the index counted from 1, and return the walked blocks; `fn` returning
--- an element replaces it. The one traversal, so the index the facts record for
--- an element is the one compile tags as the slot, as long as no `fn` adds or
--- removes one.
---@param blocks kast.Blocks  a template's Blocks
---@param fn fun(el: kast.Attributed, index: integer): kast.Attributed|nil
---@return kast.Blocks  the walked Blocks
function M.walk(blocks, fn)
  local index = 0
  return kast.preorder(blocks, function(el)
    index = index + 1
    return fn(el, index)
  end)
end

--- The value template element `el` bakes for attribute `attr` — its own
--- attribute, or its identifier — or nil when it bakes none, or its form keeps
--- the attribute from every entry (a heading's identifier).
---@param el TemplateElement
---@param attr string
---@return string|nil
function M.baked(el, attr)
  if forms.keeps(el.form, attr) then
    return nil
  end
  if attr == "identifier" then
    return el.identifier
  end
  return el.attributes[attr]
end

--- Whether template element `el` has a value of its own for attribute `attr`:
--- one it bakes, or for its content, what it holds.
---@param el TemplateElement
---@param attr string
---@return boolean
function M.has_own(el, attr)
  if attr == forms.CONTENT then
    return not el.empty
  end
  return M.baked(el, attr) ~= nil
end

--- The routing keys a template's elements carry, as a set.
---@param template TemplateFacts
---@return table<string, true>
function M.keys(template)
  local keys = {}
  for _, el in ipairs(template.elements) do
    if el.key then
      keys[el.key] = true
    end
  end
  return keys
end

--- How many elements `el` holds, at any depth.
---@param el kast.Attributed  a Div, Span or Header
---@return integer
local function count_inside(el)
  local inside = el.content
  if el.t ~= "Div" then
    ---@cast inside kast.Inlines
    inside = { kast.Plain(inside) }
  end
  ---@cast inside kast.Block[]
  local count = 0
  M.walk(inside, function()
    count = count + 1
  end)
  return count
end

--- The facts template element `el` holds, copied out of the AST.
---@param el kast.Attributed  a Div, Span or Header
---@param index integer  its place in the template, as M.walk counts it
---@param joins table<string, true>  the mix-ins
---@return TemplateElement
local function element(el, index, joins)
  local attributes = {}
  for k, v in pairs(el.attributes) do
    if k ~= binds.NAME then
      attributes[k] = v
    end
  end
  local name, leading = el.attributes[binds.NAME], mixins.leading(el.classes, joins)
  return {
    form = forms.of(el.t),
    key = name or leading,
    name = name,
    leading = leading,
    classes = { table.unpack(el.classes) },
    attributes = attributes,
    identifier = el.identifier ~= "" and el.identifier or nil,
    empty = forms.is_empty(el),
    last = index + count_inside(el),
  }
end

--- The names in `blocks` on elements no bind reaches: an image's, say.
---@param blocks kast.Blocks  a template's parse
---@return string[]
local function unreached_in(blocks)
  local names = {}
  kast.each_attributed(blocks, function(el)
    if not forms.of(el.t) then
      names[#names + 1] = el.attributes[binds.NAME]
    end
  end)
  return names
end

--- A template string's facts, from its parse in `form`.
---@param markdown string        the string a definition wrote
---@param blocks kast.Blocks  its parse
---@param form TemplatedForm
---@param joins table<string, true>  the mix-ins
---@return TemplateFacts
local function facts(markdown, blocks, form, joins)
  local elements = {}
  M.walk(blocks, function(el, i)
    elements[i] = element(el, i, joins)
  end)
  return {
    markdown = markdown,
    form = form,
    elements = elements,
    unreached = unreached_in(blocks),
    parsed = kast.to_json(blocks),
  }
end

--- A template's blocks, its comments left out, or nil for an inline form's that
--- aren't one paragraph.
---@param form TemplatedForm
---@param markdown string
---@return kast.Blocks|nil  nil for a span that is not one paragraph
local function blocks_of(form, markdown)
  local read = kast.read_fragment(markdown, forms.reading(form)).blocks
  local blocks = kast.walk(read, kast.dropping_comments())
  if forms.inline(form) and not (#blocks == 1 and blocks[1].t == "Para") then
    return nil
  end
  return blocks
end

--- Whether an element of `template` other than the one at `at` has `name` as its
--- name or its leading class.
---@param template TemplateFacts
---@param name string
---@param at integer
---@return boolean
local function is_shared(template, name, at)
  for i, el in ipairs(template.elements) do
    if i ~= at and (el.name == name or el.leading == name) then
      return true
    end
  end
  return false
end

--- The names `template` gives its elements that break a rule, each once, by the
--- id of the rule it breaks.
---@param template TemplateFacts
---@return table<string, string>  name → rule id
local function misnamed(template)
  local out = {}
  for at, el in ipairs(template.elements) do
    local name = el.name
    if name and not binds.takes_name(name) then
      out[name] = "name"
    elseif name and is_shared(template, name, at) then
      out[name] = "shared_name"
    end
  end
  for _, name in ipairs(template.unreached) do
    out[name] = "unreached_name"
  end
  return out
end

--- Flags what breaks a rule in the template at `path` of `file`.
---@param found RefusalCollector
---@param file string
---@param path string[]
---@param template TemplateFacts|nil  nil for a span that is not one paragraph
local function flag_broken(found, file, path, template)
  if not template then
    found.flag(file, "span", path)
    return
  end
  local broken = misnamed(template)
  for _, name in ipairs(collections.sorted_keys(broken)) do
    found.flag(file, broken[name], path, name)
  end
end

--- The template facts of every definition, per form and then per string;
--- refuses, all at once, the owner's spans that aren't one paragraph and the
--- names it gives elements that break a rule.
---@param src Source
---@param joins table<string, true>  the mix-ins
---@return table<TemplatedForm, table<string, TemplateFacts>>  form → markdown → its facts
function M.of(src, joins)
  local out, refused = forms.each(), forms.each()
  local found = refusal.collector(RULES)
  for _, name in ipairs(collections.sorted_keys(src.defs)) do
    for _, form in ipairs(forms.TEMPLATED) do
      local key = forms.key(form)
      local markdown = src.defs[name][key]
      if markdown ~= nil and out[form][markdown] == nil and not refused[form][markdown] then
        local blocks = blocks_of(form, markdown)
        if blocks then
          out[form][markdown] = facts(markdown, blocks, form, joins)
        else
          refused[form][markdown] = true
        end
      end
      -- Refused only where the owner wrote it: a shadow keeps the system's.
      if markdown ~= nil and src:owns(name, key) then
        flag_broken(found, src:file(name), { name, key }, out[form][markdown])
      end
    end
  end
  found.raise()
  return out
end

return M
