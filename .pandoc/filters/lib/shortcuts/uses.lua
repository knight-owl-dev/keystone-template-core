-- shortcuts/uses.lua — What a use gets wrong
--
-- Expansion's judge: more than one shortcut on an element, a form the shortcut
-- doesn't render, content it has no place for, the values the use hands it, and
-- one that leads back to itself.
-- A value is judged as written, an empty one included; one its entry doesn't
-- accept is reported, and the entry's default stands in for it where there is
-- one. It reads the compiled record alone and leaves the element to expand.

local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local validation = ks_require("validation")

local M = {}

--- The one shortcut an element names; refuses an element naming more.
---@param named string[]  the shortcuts, in class order; mix-ins apart
---@param report table  errors.bind's handle for the element
---@return string
function M.one(named, report)
  if #named == 1 then
    return named[1]
  end
  -- Each shortcut once, in the order written: a repeat is no second shortcut.
  local names, seen = {}, {}
  for _, name in ipairs(named) do
    if not seen[name] then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  if #names == 1 then
    local times = #named == 2 and "twice" or #named .. " times"
    report.fatal({
      problem = "an element names shortcut '" .. names[1] .. "' " .. times,
      remedy = "Delete one.",
      see = "https://keystone.knight-owl.dev/errors/two-shortcuts/#the-same-shortcut-twice",
    })
  end
  local count = #names == 2 and "two" or tostring(#names)
  report.fatal({
    problem = "an element names " .. count .. " shortcuts (" .. table.concat(names, ", ") .. ")",
    because = "An element expands as one shortcut.",
    remedy = "Nest one inside the other.",
    see = "https://keystone.knight-owl.dev/errors/two-shortcuts/#two-different-shortcuts",
  })
  error("unreachable")
end

--- The forms in `takes`, as a remedy names them: "a div or a span"; nil when
--- there are none.
---@param takes table<Form, boolean>
---@return string|nil
local function forms_of(takes)
  local each = {}
  for _, form in ipairs(forms.ALL) do
    if takes[form] then
      each[#each + 1] = "a " .. form
    end
  end
  if #each < 2 then
    return each[1]
  end
  return table.concat(each, ", ", 1, #each - 1) .. " or " .. each[#each]
end

--- Refuses a use of shortcut `c` in a form it can't render, or wrapping
--- content its template has no slot for. A heading's text is its own.
---@param c CrossedShortcut
---@param name string
---@param form Form
---@param has_content boolean
---@param report table  errors.bind's handle for the element
function M.refuse_form(c, name, form, has_content, report)
  if not c.renders[form] then
    report.fatal({
      problem = "shortcut '" .. name .. "' has no " .. form .. " form",
      because = "A shortcut renders the forms it lists in forms, or those of the shortcut it builds on.",
      remedy = "Use it as " .. forms_of(c.renders) .. ".",
      see = "https://keystone.knight-owl.dev/errors/shortcut-form/",
    })
  end
  local lacking = has_content and c.refuses[form]
  if lacking == "slot" then
    report.fatal({
      problem = "shortcut '" .. name .. "' takes no content",
      because = "Its template has no slot for content.",
      remedy = "Leave the element empty.",
      see = "https://keystone.knight-owl.dev/errors/shortcut-content/#its-template-has-no-slot",
    })
  elseif lacking == "handler" then
    report.fatal({
      problem = "shortcut '" .. name .. "' takes no content",
      because = "Its handler renders from attributes alone.",
      remedy = "Leave the element empty.",
      see = "https://keystone.knight-owl.dev/errors/shortcut-content/#its-handler-takes-none",
    })
  end
end

--- Refuses a value that fills an element and holds a use leading back to it.
---@param name string   the shortcut the value fills an element of
---@param value string
---@param report table  errors.bind's handle for the element
function M.refuse_loop(name, value, report)
  report.fatal({
    problem = "shortcut '" .. name .. "' fills an element with a value that leads back to itself",
    offenders = { value },
    because = "A shortcut used in a value expands with it, so a loop never ends.",
    remedy = "Take the shortcut out of the value.",
    see = "https://keystone.knight-owl.dev/shortcuts/writing-shortcuts/#filling-an-element",
  })
end

-- What a rejected value leaves where no default stands in, by how much of the
-- template has a value of its own there.
local LEAVES = {
  all = "The template's own value stands in.",
  some = "The value is dropped; the template's own value stands in where it has one.",
}

--- The effect a rejected value's callout states: nothing stands in on an
--- attribute required, else the entry's default, else the template's own value,
--- else nothing.
---@param entry CrossedEntry
---@param form Form
---@param vital boolean
---@return string
local function leaves(entry, form, vital)
  if vital then
    return "The attribute is required, and nothing stands in for the value."
  end
  if entry.default ~= nil then
    return "The default '" .. entry.default .. "' stands in."
  end
  return LEAVES[(entry.stands or {})[form]] or "The attribute is left unset."
end

--- Each value in `values` its entry doesn't accept, sorted by entry name: the
--- entry, whether it is vital, and the callout.
---@param c CrossedShortcut
---@param name string
---@param form Form
---@param values table<string, string>  by entry name
---@return { entry: string, vital: boolean, callout: Callout }[]
local function rejected(c, name, form, values)
  local out = {}
  for _, entry_name in ipairs(collections.sorted_keys(values)) do
    local value, entry = values[entry_name], c.entries[entry_name]
    local rejection = validation.judge(entry.accepts[form], value)
    if rejection then
      local vital = entry.vital[form] == true
      local callout = {
        problem = "shortcut '" .. name .. "' rejects " .. entry_name .. " '" .. value .. "'",
        because = "It takes " .. rejection.takes .. ".",
        effect = leaves(entry, form, vital),
        choices = rejection.choices,
        see = "https://keystone.knight-owl.dev/errors/invalid-value/",
      }
      -- A type's remedy and page make a written value valid; an empty one has
      -- nothing to correct, only to fill.
      if value ~= "" then
        callout.remedy = rejection.remedy
        if rejection.see then
          callout.see = rejection.see
        end
      end
      out[#out + 1] = { entry = entry_name, vital = vital, callout = callout }
    end
  end
  return out
end

--- The warning of the attributes no entry of shortcut `name` takes.
---@param name string
---@param unknown string[]
---@return Callout
local function unrecognized(name, unknown)
  local listed = table.concat(unknown, ", ")
  return {
    problem = "shortcut '" .. name .. "' ignores unrecognized attributes (" .. listed .. ")",
    remedy = "Check for typos, or add them to the interface if the shortcut is yours.",
    see = "https://keystone.knight-owl.dev/errors/unrecognized-attribute/",
  }
end

--- The warning of the attributes shortcut `name` takes in another form and has
--- nowhere to put in `form`, naming the forms that take them all.
---@param c CrossedShortcut
---@param name string
---@param form Form
---@param attrs string[]
---@return Callout
local function misplaced(c, name, form, attrs)
  local takes = {}
  for _, other in ipairs(forms.ALL) do
    takes[other] = c.renders[other]
    for _, attr in ipairs(attrs) do
      takes[other] = takes[other] and not c.nowhere[other][attr]
    end
  end
  local remedy = "Delete " .. (#attrs > 1 and "them" or "it")
  local where = forms_of(takes)
  if where then
    remedy = remedy .. ", or use the shortcut as " .. where
  end
  return {
    problem = "shortcut '" .. name .. "' has nowhere to put " .. table.concat(attrs, ", ") .. " in a " .. form,
    because = "No element it builds in that form takes the value.",
    remedy = remedy .. ".",
    see = "https://keystone.knight-owl.dev/errors/unrecognized-attribute/#an-attribute-with-nowhere-to-go",
  }
end

--- The refusal of the attributes naming entries shortcut `name` fixes.
---@param name string
---@param fixed string[]
---@return Callout
local function fixing(name, fixed)
  return {
    problem = "shortcut '" .. name .. "' fixes " .. table.concat(fixed, ", "),
    because = "The shortcut sets the value itself.",
    remedy = "Delete " .. (#fixed > 1 and "them" or "it") .. ".",
    see = "https://keystone.knight-owl.dev/errors/fixed-attribute/",
  }
end

--- The entries of `requires` a use leaves unwritten.
---@param requires string[]
---@param written table<string, true>
---@return string[]
local function missing_of(requires, written)
  local out = {}
  for _, entry_name in ipairs(requires) do
    if not written[entry_name] then
      out[#out + 1] = entry_name
    end
  end
  return out
end

--- The refusal of the required entries a use of shortcut `name` leaves
--- unwritten; an identifier is set as #id.
---@param name string
---@param missing string[]
---@return Callout
local function requiring(name, missing)
  local many = #missing > 1
  local remedy = many and "Set them as attributes." or "Set it as an attribute."
  for _, entry_name in ipairs(missing) do
    if entry_name == "identifier" then
      remedy = many and "Set them as attributes, the identifier as #id." or "Set it as #id."
    end
  end
  return {
    problem = "shortcut '" .. name .. "' requires " .. table.concat(missing, ", "),
    remedy = remedy,
    see = "https://keystone.knight-owl.dev/errors/missing-required-field/",
  }
end

--- Warns of the attributes no entry takes, of those with nowhere to go, and of
--- each rejected value something stands in for; each rejected value is replaced
--- in `handed` by its entry's default, if any. Then refuses, at once, the
--- attributes the shortcut fixes, the rejected values nothing stands in for, and
--- the required entries the use leaves unwritten.
---@param c CrossedShortcut
---@param name string
---@param form Form
---@param handed Handed
---@param report table  errors.bind's handle for the element
function M.judge_values(c, name, form, handed, report)
  if #handed.unknown > 0 then
    report.warn(unrecognized(name, handed.unknown))
  end
  if #handed.nowhere > 0 then
    report.warn(misplaced(c, name, form, handed.nowhere))
  end
  local fatal = {}
  if #handed.fixed > 0 then
    fatal[#fatal + 1] = fixing(name, handed.fixed)
  end
  for _, r in ipairs(rejected(c, name, form, handed.values)) do
    handed.values[r.entry] = c.entries[r.entry].default
    if r.vital then
      fatal[#fatal + 1] = r.callout
    else
      report.warn(r.callout)
    end
  end
  local missing = missing_of(c.requires[form], handed.written)
  if #missing > 0 then
    fatal[#fatal + 1] = requiring(name, missing)
  end
  if #fatal > 0 then
    report.fatal_each(fatal)
  end
end

return M
