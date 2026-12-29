-- shortcuts/check.lua — What the definitions break, reported
--
-- The last stage of the shortcuts compiler. It reports the verdicts judge
-- found, refusing what breaks a rule all at once, after warning of what reads
-- wrong. A verdict may have several writers — a route's bind and the
-- template it lands in, a nested shortcut's requirement and the template naming
-- it — and each the owner wrote is named, under the definition that wrote it: a
-- chain parent, or a shadow breaking a system shortcut. What only the system
-- wrote passed when the image was built.

local collections = ks_require("collections")
local forms = ks_require("shortcuts.forms")
local paths = ks_require("yaml").path
local refusal = ks_require("shortcuts.refusal")

local M = {}

---@class CheckFinding  a rule broken at one thing the owner may have written
---@field id string                       the rule broken
---@field value string|nil                the value breaking it
---@field specific RefusalSpecific|nil    its own words for the rule's

---@type RefusalRule[]
local RULES = {
  {
    id = "cycle",
    group = "template",
    problem = "has templates that name each other in a loop",
    because = "A template expands the shortcuts it names, so a loop never ends.",
  },
  {
    id = "lost_bind",
    group = "bind",
    problem = "has binds to keys their templates lack",
    because = "A bind other than class.X names an element of a template the same shortcut writes.",
    remedy = "Fix the name, add the element, or bind class.X for the parent's entry X.",
  },
  {
    id = "content",
    group = "template",
    problem = "has a content naming a key a template lacks",
    because = "It names an element in each template the shortcut itself writes, outside those a bind fills.",
    remedy = "Fix the name, or delete content to use the first empty element.",
  },
  {
    id = "unmet",
    group = "handler",
    problem = "leaves attributes a handler requires without a value",
    because = "An entry routed to the attribute guarantees it with a default, a const or required: true.",
  },
  {
    id = "nested_unmet",
    group = "element",
    problem = "has template elements whose shortcut requires a value nothing supplies",
    because = "A required entry takes a value baked on the element, or an entry routed to it "
      .. "with a default, a const or required: true.",
  },
  {
    id = "content_refused",
    group = "element",
    problem = "has template elements holding content their shortcut has no slot for",
    because = "A shortcut's template takes content only into its slot.",
  },
  {
    id = "form_refused",
    group = "element",
    problem = "has template elements naming shortcuts that can't render their form",
    because = "A shortcut renders the forms it lists in forms, or those of the shortcut it builds on.",
  },
  {
    id = "multi",
    group = "element",
    problem = "has template elements naming two shortcuts",
    because = "An element expands as one shortcut.",
  },
  {
    id = "collision",
    group = "bind",
    problem = "has entries routed to one attribute",
    because = "Which value lands would be left to chance.",
  },
  {
    id = "no_room",
    group = "template",
    problem = "has templates their parent has no room for",
    because = "A shortcut's template goes into its parent's slot, and the parent's template has none.",
    remedy = "Delete the template, or build the shortcut on another.",
  },
  {
    id = "unrendered",
    group = "handler",
    problem = "declares forms its handler doesn't render",
    because = "A declared form is rendered by the handler's hook for it.",
  },
  {
    id = "dropped",
    group = "template",
    problem = "has templates for a handler that takes no content",
    because = "The handler renders from attributes alone, so a template would be dropped.",
  },
  {
    id = "handed_fixed",
    group = "fixed",
    problem = "hands template elements' shortcuts values they fix",
    because = "A const holds for every use, a template's included.",
  },
  {
    id = "undeclared",
    group = "handler",
    problem = "leaves entries on a handler's domain without accepts",
    because = "A fragment fronting a handler states what each attribute with a domain takes.",
    remedy = "Declare the accepts shown, or a list or rule within it.",
  },
  {
    id = "accepts_name",
    group = "accepted",
    problem = "has accepts naming no domain or rule",
    because = "An accepts names a handler's domain or a rule the engine has.",
    by_owner = {
      project = { problem = "has accepts naming no rule", because = "An accepts names a rule the engine has." },
    },
  },
  {
    id = "accepts_keywords",
    group = "accepted",
    problem = "has accepts whose keywords name no values",
    because = "A keywords lists the values, or names a source holding a list of them.",
    by_owner = { project = { because = "A keywords lists the values." } },
  },
  {
    id = "accepts_form",
    group = "accepted",
    problem = "has accepts keying a source as a rule",
    because = "A source takes no options.",
  },
  {
    id = "accepts_source",
    group = "accepted",
    problem = "has accepts naming a system domain",
    because = "A ks- name is the system's to write.",
    remedy = "Write the values as a list, or delete accepts to take what the entry inherits.",
  },
  {
    id = "outside",
    group = "accepted",
    problem = "has accepts taking values their entries don't",
    because = "An entry narrows what it inherits: the wider set judges the narrower.",
  },
  {
    id = "rejected",
    group = "accepted",
    problem = "has defaults and consts their entries don't accept",
  },
  {
    id = "baked",
    group = "accepted",
    problem = "has template values their elements' shortcuts don't accept",
  },
  {
    id = "narrowed",
    group = "accepted",
    problem = "has accepts rejecting values their entries inherit",
    remedy = "Accept the value, or delete accepts to take what the entry inherits.",
  },
  {
    id = "handed",
    problem = "hands template elements' shortcuts attributes they don't take",
    because = "A shortcut takes what its interface names and its form has somewhere to put.",
    warn = true,
  },
}

--- The shortcuts the template graph reaches from `start`, as a set.
---@param edges table<string, table<string, TemplateEdge[]>>  the template graph
---@param start string
---@return table<string, boolean>
local function reach(edges, start)
  local seen, stack = {}, { start }
  while #stack > 0 do
    for to in pairs(edges[table.remove(stack)] or {}) do
      if not seen[to] then
        seen[to] = true
        stack[#stack + 1] = to
      end
    end
  end
  return seen
end

---@class TemplateEdge  a template naming a shortcut
---@field form TemplatedForm
---@field origin Origin  who wrote the template

--- The template graph: shortcut → the shortcuts its layers name → the
--- templates naming each.
---@param verdicts table<string, Verdicts>
---@return table<string, table<string, TemplateEdge[]>>
local function edges_of(verdicts)
  local edges = {}
  --- Records that a template of `from`, where `use` stands, names `to`.
  ---@param from string
  ---@param to string
  ---@param use { form: TemplatedForm, origin: Origin }
  local function add(from, to, use)
    local naming = collections.table_at(collections.table_at(edges, from), to)
    naming[#naming + 1] = { form = use.form, origin = use.origin }
  end
  for name, verdict in pairs(verdicts) do
    for _, nested in ipairs(verdict.nested) do
      add(name, nested.shortcut, nested)
    end
    for _, multi in ipairs(verdict.multi) do
      for _, shortcut in ipairs(multi.shortcuts) do
        add(name, shortcut, multi)
      end
    end
  end
  return edges
end

--- The template edges on a loop. An edge is on a loop when its end reaches its
--- start, itself included.
---@param verdicts table<string, Verdicts>
---@return { to: string, naming: TemplateEdge }[]
local function looping_edges(verdicts)
  local edges, reached, out = edges_of(verdicts), {}, {}
  for _, from in ipairs(collections.sorted_keys(edges)) do
    for to, naming in pairs(edges[from]) do
      reached[to] = reached[to] or reach(edges, to)
      if reached[to][from] then
        for _, template in ipairs(naming) do
          out[#out + 1] = { to = to, naming = template }
        end
      end
    end
  end
  return out
end

--- Flags the first group of candidates that names anything: every candidate in
--- a group is tried, a later group only when no earlier one named. A candidate
--- flags something the owner wrote and says whether it did.
---@param groups (fun(): boolean)[][]
local function blame(groups)
  for _, group in ipairs(groups) do
    local named = false
    for _, candidate in ipairs(group) do
      named = candidate() or named
    end
    if named then
      return
    end
  end
end

--- The entries of `names` whose route lands on attribute `attr`.
---@param entries table<string, Entry>
---@param names string[]
---@param attr string
---@return string[]
local function routed_to(entries, names, attr)
  local out = {}
  for _, name in ipairs(names) do
    if entries[name].attr == attr then
      out[#out + 1] = name
    end
  end
  return out
end

--- The candidates blame picks among for shortcut `c`: each returns a function
--- flagging `finding` on one thing the owner may have written, through `at`
--- and `own`.
---@param c Compiled
---@param verdicts table<string, Verdicts>  every shortcut's, for the provenance they carry
---@param at fun(origin: Origin|nil, tail: (string|integer)[], finding: CheckFinding): boolean
---@param own fun(name: string, finding: CheckFinding): boolean
---@return CheckCandidates
local function candidates(c, verdicts, at, own)
  ---@class CheckCandidates  one shortcut's candidates, each built for the thing it flags
  local k = {}

  --- `c`'s own template for `form`.
  ---@param form Form
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.own_template(form, finding)
    return k.template(verdicts[c.name].template_origin[form], form, finding)
  end

  --- The template for `form` that `origin` wrote.
  ---@param origin Origin
  ---@param form Form
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.template(origin, form, finding)
    return function()
      return at(origin, { forms.key(form) }, finding)
    end
  end

  --- `c`'s `content`.
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.content(finding)
    return function()
      return at(verdicts[c.name].content_origin, { "content" }, finding)
    end
  end

  --- A field of an entry, under the name its writer gave it.
  ---@param origin Origin|nil  who wrote the field
  ---@param which EntryField
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.field(origin, which, finding)
    return function()
      if origin and not origin.entry then
        error("shortcuts.check: an entry origin names no entry")
      end
      return at(origin, { "interface", origin and origin.entry, which }, finding)
    end
  end

  --- A field of `c`'s own entry `name`.
  ---@param name string
  ---@param which EntryField
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.entry_field(name, which, finding)
    return k.field(c.entries[name].origin[which], which, finding)
  end

  --- The required and bind of each entry in `names`.
  ---@param names string[]
  ---@param finding CheckFinding
  ---@return (fun(): boolean)[]
  function k.routed_fields(names, finding)
    local out = {}
    for _, name in ipairs(names) do
      out[#out + 1] = k.entry_field(name, "required", finding)
      out[#out + 1] = k.entry_field(name, "bind", finding)
    end
    return out
  end

  --- The shortcut itself.
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.shortcut(finding)
    return function()
      return own(c.name, finding)
    end
  end

  --- The definition that declared its forms.
  ---@param finding CheckFinding
  ---@return fun(): boolean
  function k.forms(finding)
    return function()
      return at(verdicts[c.name].forms_origin, { "forms" }, finding)
    end
  end

  return k
end

-- Each report reads one kind of verdict on shortcut `c` and flags its faults
-- through `k`, the candidates blame picks among.
local reports = {}

--- Each entry bound to a key no template beside it has.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.lost(_c, verdict, k)
  for _, lost in ipairs(verdict.lost) do
    k.entry_field(lost.entry, "bind", { id = "lost_bind", value = lost.key })()
  end
end

--- A `content` naming a key a template beside it lacks.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.slot_named(_c, verdict, k)
  if verdict.slot_named then
    k.content({ id = "content", value = verdict.slot_named })()
  end
end

--- An unmet requirement: the owner's fields on the entries routed to it, else
--- the shortcut, when none routes there.
---@param c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.unmet(c, verdict, k)
  for _, attr in ipairs(verdict.unmet) do
    local routed = routed_to(c.entries, c.outer, attr)
    local finding = { id = "unmet", value = attr }
    blame({ k.routed_fields(routed, finding), { k.shortcut(finding) } })
  end
end

--- A template element's fault: the template and the fields of the entries
--- `routed` to it, else `theirs`, the owner's writes to the shortcut it names (a
--- shadow's requirement a system template doesn't meet), else the shortcut.
---@param k CheckCandidates
---@param nested Nested
---@param finding CheckFinding
---@param routed string[]
---@param theirs (fun(): boolean)[]
local function blame_element(k, nested, finding, routed, theirs)
  local here = k.routed_fields(routed, finding)
  table.insert(here, 1, k.template(nested.origin, nested.form, finding))
  blame({ here, theirs, { k.shortcut(finding) } })
end

--- Each value in `list` a template hands its element's shortcut, breaking rule
--- `id`: flagged at the bind routing it or the template baking it, else, when
--- the owner wrote neither, at `theirs(handed, finding)`.
---@param k CheckCandidates
---@param nested Nested
---@param id "handed"|"handed_fixed"
---@param list { attr: string, origin: Origin }[]
---@param theirs (fun(handed: { attr: string, origin: Origin }, finding: CheckFinding): fun(): boolean)|nil
local function blame_handed(k, nested, id, list, theirs)
  for _, handed in ipairs(list) do
    local finding = { id = id, value = nested.shortcut .. "." .. handed.attr }
    local here = handed.origin.entry and k.field(handed.origin, "bind", finding)
      or k.template(nested.origin, nested.form, finding)
    blame({ { here }, theirs and { theirs(handed, finding) } or {} })
  end
end

--- The faults of a template element naming shortcut `n`.
---@param c Compiled
---@param k CheckCandidates
---@param nested Nested
---@param n Compiled
local function report_nested(c, k, nested, n)
  local where = nested.shortcut
  for _, entry in ipairs(nested.unmet) do
    local routed = routed_to(c.entries, nested.routed, entry)
    local required = k.field(n.entries[entry].origin.required, "required", { id = "nested_unmet" })
    blame_element(k, nested, { id = "nested_unmet", value = where .. "." .. entry }, routed, { required })
  end
  if nested.content_refused then
    blame_element(k, nested, { id = "content_refused", value = where }, {}, {})
  end
  if nested.form_refused then
    blame_element(k, nested, { id = "form_refused", value = where }, {}, {})
  end
  -- A fixed value the system hands is a shadow's const breaking its template.
  blame_handed(k, nested, "handed_fixed", nested.fixed, function(handed, finding)
    return k.field(n.entries[handed.attr].origin.const, "const", finding)
  end)
  blame_handed(k, nested, "handed", nested.refused)
end

--- Each template element naming one shortcut.
---@param c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
---@param compiled table<string, Compiled>
function reports.nested(c, verdict, k, compiled)
  for _, nested in ipairs(verdict.nested) do
    report_nested(c, k, nested, compiled[nested.shortcut])
  end
end

--- Each template element naming two shortcuts, flagged on its template.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.multi(_c, verdict, k)
  for _, multi in ipairs(verdict.multi) do
    k.template(multi.origin, multi.form, { id = "multi", value = table.concat(multi.shortcuts, " ") })()
  end
end

--- Entries routed to one attribute, each flagged at its bind.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.collisions(_c, verdict, k)
  for _, collision in ipairs(verdict.collisions) do
    for _, name in ipairs(collision.entries) do
      local at = collision.target .. "." .. collision.attr
      k.entry_field(name, "bind", { id = "collision", value = at })()
    end
  end
end

--- Templates and declared forms against what the handler renders. A declared
--- form is flagged under the definition that declared it, which every chain
--- inheriting it shares.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.forms(_c, verdict, k)
  for _, form in ipairs(verdict.dropped) do
    k.own_template(form, { id = "dropped" })()
  end
  for _, form in ipairs(verdict.no_room) do
    k.own_template(form, { id = "no_room" })()
  end
  for _, form in ipairs(verdict.unrendered) do
    k.forms({ id = "unrendered", value = form })()
  end
end

-- The rule a declaration's refusal breaks, by validation's id.
local REFUSAL_RULE = { form = "accepts_form", keywords = "accepts_keywords", name = "accepts_name" }

--- What a finding says of the validator its entries take, as validation
--- describes it.
---@param described Rejection
---@return RefusalSpecific
local function taking(described)
  return {
    because = "Their entries take " .. described.takes .. ".",
    choices = described.choices,
    remedy = described.remedy,
  }
end

--- What a finding at a narrowing says of the value it rejects: where the system
--- writes it. A narrowing is blamed only when the owner didn't write the value.
---@param path (string|integer)[]
---@return RefusalSpecific
local function written_at(path)
  return { because = "The system writes it at " .. paths.show(path) .. "." }
end

--- A declaration naming nothing usable, or a source, with what the source
--- takes; a fronting entry declaring none.
---@param c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.declarations(c, verdict, k)
  local v = verdict.validation
  for _, name in ipairs(collections.sorted_keys(v.refusals)) do
    local refused = v.refusals[name]
    k.entry_field(name, "accepts", { id = REFUSAL_RULE[refused.id], value = refused.name })()
  end
  for _, named in ipairs(v.named_source) do
    local source = named.source
    local specific = source
      and {
        because = "A ks- name is the system's to write; this one takes " .. source.takes .. ".",
        choices = source.choices,
      }
    k.entry_field(named.entry, "accepts", { id = "accepts_source", specific = specific })()
  end
  for _, undeclared in ipairs(v.undeclared) do
    local bind = c.entries[undeclared.entry].origin.bind
    k.field(bind, "accepts", { id = "undeclared", value = undeclared.accepts })()
  end
end

--- A declaration outside what lies below, naming its values outside, with what
--- the entry inherits; one the system wrote, at the narrowing below that left it
--- outside.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.outside(_c, verdict, k)
  for _, outside in ipairs(verdict.validation.outside) do
    local declared, below = {}, {}
    for _, outer in ipairs(outside.outers) do
      local values = outer.values and table.concat(outer.values, ", ")
      local inherits = { id = "outside", value = values, specific = taking(outer.inherited) }
      declared[#declared + 1] = k.field(outside.declared, "accepts", inherits)
      below[#below + 1] = k.field(outer.origin, "accepts", { id = "outside", value = values })
    end
    blame({ declared, below })
  end
end

--- A default, const or template value its entry rejects: where the owner wrote
--- it, with what the entry takes, else at the narrowing rejecting what the
--- system wrote.
---@param _c Compiled
---@param verdict Verdicts  `c`'s
---@param k CheckCandidates
function reports.values(_c, verdict, k)
  local v = verdict.validation
  for _, rejected in ipairs(v.rejected) do
    local origin, field, value = rejected.origin, rejected.field, rejected.value
    local written = { origin.def, "interface", origin.entry, field }
    local takes = { id = "rejected", value = value, specific = taking(rejected.rejection) }
    local narrowed = { id = "narrowed", value = value, specific = written_at(written) }
    blame({ { k.field(origin, field, takes) }, { k.field(rejected.by, "accepts", narrowed) } })
  end
  for _, baked in ipairs(v.baked) do
    local use = baked.shortcut .. "." .. baked.attr .. "=" .. baked.value
    local written = { baked.origin.def, forms.key(baked.form) }
    local takes = { id = "baked", value = use, specific = taking(baked.rejection) }
    local narrowed = { id = "narrowed", value = baked.value, specific = written_at(written) }
    blame({ { k.template(baked.origin, baked.form, takes) }, { k.field(baked.by, "accepts", narrowed) } })
  end
end

-- The reports, in the order a shortcut's faults are flagged.
local REPORTS = {
  "lost",
  "slot_named",
  "unmet",
  "nested",
  "multi",
  "collisions",
  "forms",
  "declarations",
  "outside",
  "values",
}

--- Reports the verdicts on the compiled set; warns, then refuses, all at once,
--- what the owner wrote that breaks a rule.
---@param compiled table<string, Compiled>
---@param verdicts table<string, Verdicts>
---@param src Source
function M.all(compiled, verdicts, src)
  local found = refusal.collector(refusal.for_owner(RULES, src.owner))
  --- Flags `finding` at the path `tail` under the definition `origin` names,
  --- when the owner wrote it; says whether it did.
  ---@param origin Origin|nil
  ---@param tail (string|integer)[]
  ---@param finding CheckFinding
  ---@return boolean
  local function at(origin, tail, finding)
    if origin == nil or origin.table ~= src.owner then
      return false
    end
    ---@type (string|integer)[]
    local path = { origin.def }
    for _, part in ipairs(tail) do
      path[#path + 1] = part
    end
    found.flag(src:file(origin.def), finding.id, path, finding.value, finding.specific)
    return true
  end
  --- Flags `finding` on shortcut `name` itself, when the owner wrote it; says
  --- whether it did.
  ---@param name string
  ---@param finding CheckFinding
  ---@return boolean
  local function own(name, finding)
    if not src:own(name) then
      return false
    end
    found.flag(src:file(name), finding.id, { name }, finding.value, finding.specific)
    return true
  end

  for _, edge in ipairs(looping_edges(verdicts)) do
    at(edge.naming.origin, { forms.key(edge.naming.form) }, { id = "cycle", value = edge.to })
  end
  for _, name in ipairs(collections.sorted_keys(compiled)) do
    local c = compiled[name]
    local k = candidates(c, verdicts, at, own)
    for _, report in ipairs(REPORTS) do
      reports[report](c, verdicts[name], k, compiled)
    end
  end

  found.raise()
end

return M
