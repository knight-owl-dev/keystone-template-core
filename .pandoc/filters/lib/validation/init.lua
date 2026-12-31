-- validation — What an interface entry accepts
--
-- A declaration states what an entry's value may be, in one of three forms: a
-- name — a source, or a rule with no options set; a list, the values outright,
-- which is a choice; or a map of one rule to its options. A rule is a grammar.
--
-- A source is a named declaration read from its owner. A handler's domain is
-- one, named `ks-<handler>@<attr>`, which the caller passes in. Per-book data —
-- the registry's fonts and sizes, the declared marks — is a context source: a
-- book fills it in, and only a handler's domain names one.
--
-- Pure: no Pandoc, no environment, no file. Per-book data arrives as a context
-- table, read only when a source resolves, so the compiled validators carry it
-- and a value is judged with them alone.

local collections = ks_require("collections")
local ns = ks_require("handlers.namespace")

local M = {}

---@alias Declaration string|string[]|table<string, table>  a name, a list, or a map of one rule to its options

---@class Validator
---@field type string                      a rule, "choice", or a context source not yet resolved
---@field options table<string, any>|nil   its type's ChoiceOptions, IntegerOptions or CssLengthOptions, in values
---                                       JSON carries unchanged: text, booleans, lists, a nested validator
---@field from string|nil                  the context source a resolved choice came from
---@field origin Origin|nil                who declared it; the compile reads it, and the artifact strips it

---@class Rejection  what a validator takes, as a message says it
---@field takes string                     a phrase a message ends on
---@field choices string[]|nil             a choice's values
---@field remedy string|nil
---@field code string|nil                  the type's own code, for a type that has one

---@class ShapeRefusal  what a declaration's form, or a rule's options, break
---@field id string                        "form", "empty", "member", "option" or "option_value"
---@field at (string|integer)[]            the path below what was checked

---@class ParseRefusal  why a declaration of a valid shape declares no validator
---@field id "name"|"keywords"|"form"
---@field name string|nil                  the name refused

---@class ChoiceOptions  a choice's values, as a list or a context source gives them
---@field values string[]
---@field fold string|nil                  the text fold its values compare under; nil compares as written

---@alias ValuesNamed fun(name: string): Validator|nil, "name"|"values"|nil  a name's validator where it gives values

---@class Judge  a module judging a resolved validator's values
---@field accepts fun(value: string, options: table|nil): boolean
---@field describe fun(options: table|nil): Rejection

---@class Rule: Judge  a rule module as loaded, its option functions defaulted
---@field check fun(options: table<string, any>): ShapeRefusal[]
---@field parse fun(options: table<string, any>, values_named: ValuesNamed|nil): table|nil, string|nil, string|nil
---@field within fun(inner: table, outer: table): boolean
---@field names fun(options: table<string, any>): string[]
---@field options_take (fun(sources: boolean): string)|nil
---@field resolve (fun(options: table, resolve: fun(v: Validator): Validator): table)|nil

-- What a rule taking no options states of them: it takes none, so any two of
-- it accept alike.
local NO_OPTIONS = {
  --- Each option set, refused: the rule takes none.
  ---@param options table<string, any>
  ---@return ShapeRefusal[]
  check = function(options)
    local out = {}
    for key in collections.sorted_pairs(options) do
      out[#out + 1] = { id = "option", at = { key } }
    end
    return out
  end,
  --- The parsed options: none.
  ---@return table
  parse = function()
    return {}
  end,
  --- True: two of a rule taking no options accept alike.
  ---@return boolean
  within = function()
    return true
  end,
}

--- The names a rule taking no options gives: none.
---@param _options table<string, any>
---@return string[]
local function no_names(_options)
  return {}
end

--- A rule module, its option functions defaulting to NO_OPTIONS's.
---@param name string  the rule, its module `validation.<name>`
---@return Rule
local function load_rule(name)
  local module = ks_require("validation." .. name)
  for _, required in ipairs({ "accepts", "describe" }) do
    if type(module[required]) ~= "function" then
      error("validation." .. name .. ": a rule exports " .. required, 2)
    end
  end
  local stated = 0
  for key in pairs(NO_OPTIONS) do
    if module[key] ~= nil then
      stated = stated + 1
    end
  end
  if stated ~= 0 and stated ~= 3 then
    error("validation." .. name .. ": a rule taking options exports check, parse and within", 2)
  end
  local out = {}
  for key, fn in pairs(NO_OPTIONS) do
    out[key] = module[key] or fn
  end
  out.accepts, out.describe, out.resolve = module.accepts, module.describe, module.resolve
  out.names = module.names or no_names
  out.options_take = module.options_take
  return out
end

local RULES = {
  integer = load_rule("integer"),
  ["css-length"] = load_rule("css-length"),
  ["hex-color"] = load_rule("hex-color"),
  nonblank = load_rule("nonblank"),
  symbols = load_rule("symbols"),
}

local SOURCES = {
  ["font-family"] = ks_require("validation.font-family"),
  ["font-size"] = ks_require("validation.font-size"),
  mark = ks_require("validation.mark"),
}

local choice = ks_require("validation.choice")

--- A refusal of the declaration's form, at `at` below it.
---@param id string
---@param at (string|integer)[]|nil
---@return ShapeRefusal
local function refusal(id, at)
  return { id = id, at = at or {} }
end

--- What a declaration's form breaks, each `{ id, at }`: `at` is the path below
--- the declaration. `form` — not a name, a list or a map of one rule to its
--- options; `empty` — an empty list; `member` — a list member that isn't text;
--- `option`, `option_value` — what a rule's options break. A map keyed by a
--- context source is `form`: a source takes no options. A map naming nothing
--- known passes: an unknown name is parse's to report. `listed(path, value)`
--- says whether the table at `path` was written as a list, which Lua can't tell
--- of an empty one; without it, the value says.
---@param declaration any
---@param listed (fun(path: (string|integer)[], value: table): boolean)|nil
---@return ShapeRefusal[]
function M.shape(declaration, listed)
  --- The fallback, judged from the value alone: an empty table is a list where
  --- a declaration stands, and empty options where options do.
  ---@param path (string|integer)[]
  ---@param value table
  ---@return boolean
  listed = listed or function(path, value)
    return collections.is_list(value) and (#path == 0 or #value > 0)
  end
  if type(declaration) == "string" then
    return declaration ~= "" and {} or { refusal("form") }
  end
  if type(declaration) ~= "table" then
    return { refusal("form") }
  end
  if listed({}, declaration) then
    return choice.refusals(declaration) or error("validation: a listed declaration isn't a list")
  end
  local name, options = next(declaration)
  if type(name) ~= "string" or next(declaration, name) ~= nil then
    return { refusal("form") }
  end
  if SOURCES[name] then
    return { refusal("form") }
  end
  local rule = RULES[name]
  if not rule then
    return {}
  end
  if type(options) ~= "table" or listed({ name }, options) then
    return { refusal("option", { name }) }
  end
  local out = {}
  for _, found in ipairs(rule.check(options)) do
    out[#out + 1] = refusal(found.id, { name, table.unpack(found.at) })
  end
  return out
end

--- The validator a name declares: a rule with no options set, one of `sources`,
--- or in a domain a context source for a book to resolve; nil when none answers
--- to it.
---@param name string
---@param sources table<string, Validator>|nil  named validators, by name: the handlers' domains
---@param domain boolean  whether a context source may answer
---@return Validator|nil
local function named(name, sources, domain)
  if RULES[name] then
    return { type = name, options = RULES[name].parse({}) }
  end
  if domain and SOURCES[name] then
    return { type = name }
  end
  local source = sources and sources[name]
  if source then
    return collections.deep_copy(source)
  end
  return nil
end

--- The validator `name` declares where it gives values — a list, or a context
--- source — else nil and why: "name" when nothing answers to it, "values" when
--- a rule does.
---@param name string
---@param sources table<string, Validator>|nil  named validators, by name: the handlers' domains
---@param domain boolean  whether a context source may answer
---@return Validator|nil
---@return "name"|"values"|nil why
local function values_named(name, sources, domain)
  local v = named(name, sources, domain)
  if not v then
    return nil, "name"
  end
  if v.type ~= "choice" and not SOURCES[v.type] then
    return nil, "values"
  end
  return v
end

--- The validator a declaration of a valid shape declares; nil and its refusal
--- otherwise: `{ id = "name", name }` for a name that answers to nothing,
--- `{ id = "keywords", name }` for a `keywords` naming something holding no
--- values, and `{ id = "form" }` for a source keyed as a rule, taking options it
--- doesn't take.
---@param declaration Declaration
---@param sources table<string, Validator>|nil  named validators, by name: the handlers' domains
---@param scope "domain"|nil  a handler's domain, the one declaration naming a context source
---@return Validator validator
---@return nil
---@overload fun(declaration: Declaration, sources?: table<string, Validator>, scope?: "domain"): nil, ParseRefusal
function M.parse(declaration, sources, scope)
  local domain = scope == "domain"
  if type(declaration) == "string" then
    local v = named(declaration, sources, domain)
    if not v then
      return nil, { id = "name", name = declaration }
    end
    return v
  end
  if collections.is_list(declaration) then
    return { type = "choice", options = { values = { table.unpack(declaration) } } }
  end
  local name, options = next(declaration)
  if not RULES[name] then
    if sources and sources[name] then
      return nil, { id = "form" }
    end
    return nil, { id = "name", name = name }
  end
  if type(options) ~= "table" then
    error("validation.parse: a rule without options, which shape refuses", 2)
  end
  local parsed, unknown, why = RULES[name].parse(options, function(n)
    return values_named(n, sources, domain)
  end)
  if not parsed then
    return nil, { id = why == "values" and "keywords" or "name", name = unknown }
  end
  return { type = name, options = parsed }
end

--- What the rules' options take, each rule's clause in name order: what a
--- refusal of an option's value explains. `sources` says whether an option may
--- name a source, as a fragment's may and a project's may not.
---@param sources boolean
---@param rule string|nil   the one rule to say it of; nil for every rule
---@return string
function M.options_take(sources, rule)
  local clauses = {}
  for _, name in ipairs(rule and { rule } or collections.sorted_keys(RULES)) do
    local take = RULES[name] and RULES[name].options_take
    if take then
      clauses[#clauses + 1] = take(sources)
    end
  end
  local sentence = table.concat(clauses, "; ")
  return sentence:sub(1, 1):upper() .. sentence:sub(2) .. "."
end

--- The handler's domain `declaration` names — a name in the reserved `ks-`
--- namespace — as itself, as a map's key, or through an option its rule reads a
--- name from; nil when it names none.
---@param declaration any
---@return string|nil
function M.source_named(declaration)
  if type(declaration) == "string" then
    return ns.is_reserved(declaration) and declaration or nil
  end
  if type(declaration) ~= "table" or collections.is_list(declaration) then
    return nil
  end
  local name, options = next(declaration)
  if type(name) == "string" and ns.is_reserved(name) then
    return name
  end
  local rule = RULES[name]
  if not rule or type(options) ~= "table" then
    return nil
  end
  for _, given in ipairs(rule.names(options)) do
    local source = M.source_named(given)
    if source then
      return source
    end
  end
  return nil
end

--- The validator with each context source in it filled in from `context`: a
--- context source becomes the choice of its values for the book.
---@param validator Validator
---@param context ValidationContext|nil  nil for a validator naming no context source
---@return Validator
function M.resolve(validator, context)
  local source = SOURCES[validator.type]
  if source then
    if not context then
      error("validation: '" .. validator.type .. "' reads the book's context; resolve it with one", 2)
    end
    return { type = "choice", options = source.resolve(context), from = validator.type }
  end
  local resolved = collections.deep_copy(validator)
  local rule = RULES[validator.type]
  if rule and rule.resolve then
    resolved.options = rule.resolve(resolved.options, function(v)
      return M.resolve(v, context)
    end)
  end
  return resolved
end

--- The module judging validator `v`'s type; a context source left unresolved is
--- a caller's bug.
---@param v Validator
---@return Judge
local function judging(v)
  if v.type == "choice" then
    return choice
  end
  return RULES[v.type] or error("validation: no judge for '" .. tostring(v.type) .. "'; resolve it first", 3)
end

--- What resolved validator `v` takes, as its rejection says it:
--- `{ takes, choices, remedy, code }` — what it takes, as a phrase a message
--- ends on; a choice's values; and, where its type has them, a remedy and a
--- code. A choice resolved from a context source reads as that source's.
---@param v Validator
---@return Rejection
function M.describe(v)
  local describe = v.from and SOURCES[v.from].describe or judging(v).describe
  return describe(v.options)
end

--- The first rejection `value` meets among `accepts`, as describe says it, or
--- nil when every validator accepts it.
---@param accepts Validator[]  resolved validators
---@param value string
---@return Rejection|nil
function M.judge(accepts, value)
  for _, v in ipairs(accepts) do
    if not judging(v).accepts(value, v.options) then
      return M.describe(v)
    end
  end
  return nil
end

--- Each validator among `accepts` that rejects `value`, judged alone, with
--- its rejection.
---@param accepts Validator[]  resolved validators
---@param value string
---@return { validator: Validator, rejection: Rejection }[]
function M.rejecting(accepts, value)
  local out = {}
  for _, v in ipairs(accepts) do
    local rejection = M.judge({ v }, value)
    if rejection then
      out[#out + 1] = { validator = v, rejection = rejection }
    end
  end
  return out
end

--- The values of `inner` that `outer` rejects, both resolved; nil when inner
--- is a rule, which has no values to name.
---@param inner Validator
---@param outer Validator
---@return string[]|nil
function M.beyond(inner, outer)
  if inner.type ~= "choice" then
    return nil
  end
  local out = {}
  for _, value in ipairs(inner.options.values) do
    if M.judge({ outer }, value) then
      out[#out + 1] = value
    end
  end
  return out
end

--- Whether everything `inner` accepts, `outer` does: a list value by value, a
--- rule by its own test against the same rule.
---@param inner Validator  resolved
---@param outer Validator  resolved
---@return boolean
local function within(inner, outer)
  if inner.type == "choice" then
    return #M.beyond(inner, outer) == 0
  end
  if inner.type ~= outer.type then
    return false
  end
  return RULES[inner.type].within(inner.options, outer.options)
end

--- `inner` narrowing each of `outers`, all resolved: a copy of inner, and the
--- outers it accepts something of that they don't. A list takes the fold of the
--- lists it lies within when all share one, so a list narrowing the registry's
--- fonts matches names as the registry does; else it compares as written, which
--- is no looser than any of theirs.
---@param inner Validator
---@param outers Validator[]
---@return Validator narrowed
---@return Validator[] outside
function M.narrow(inner, outers)
  local narrowed, outside, folds = collections.deep_copy(inner), {}, {}
  for _, outer in ipairs(outers) do
    if within(inner, outer) then
      if outer.type == "choice" then
        folds[#folds + 1] = outer.options.fold or false
      end
    else
      outside[#outside + 1] = outer
    end
  end
  if narrowed.type == "choice" and #folds > 0 then
    local fold = folds[1]
    for _, f in ipairs(folds) do
      if f ~= fold then
        fold = false
      end
    end
    narrowed.options.fold = fold or nil
  end
  return narrowed, outside
end

return M
