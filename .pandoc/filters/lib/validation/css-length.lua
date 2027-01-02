-- validation/css-length.lua — A length every writer renders
--
-- The grammar is lib/css-length.lua's. `keywords` adds names a handler maps
-- itself — vspace's sizes — as a list or a source's name, compared as that
-- source compares them; `percent` adds a whole percentage.

local choice = ks_require("validation.choice")
local collections = ks_require("collections")
local length = ks_require("css-length")

local M = {}

---@class CssLengthOptions  a css-length's options, parsed
---@field keywords Validator|nil           a choice, or a context source a book resolves to one
---@field percent true|nil

--- What its options take, as a sentence's clause.
---@param sources boolean  whether a keywords may name a source
---@return string
function M.options_take(sources)
  local keywords = sources and "keywords is a list or a source's name" or "keywords is a list"
  return keywords .. "; percent is true or false"
end

--- What its options break: a key other than `keywords` and `percent`,
--- `keywords` neither a list of text nor a name, `percent` not a boolean.
---@param options table<string, any>  as declared
---@return ShapeRefusal[]
function M.check(options)
  local out = {}
  for key, value in collections.sorted_pairs(options) do
    if key == "keywords" then
      local refused = choice.refusals(value)
      if not ((refused and #refused == 0) or (type(value) == "string" and value ~= "")) then
        out[#out + 1] = { id = "option_value", at = { key } }
      end
    elseif key == "percent" then
      if type(value) ~= "boolean" then
        out[#out + 1] = { id = "option_value", at = { key } }
      end
    else
      out[#out + 1] = { id = "option", at = { key } }
    end
  end
  return out
end

--- The names its options give, which a declaration names through them.
---@param options table<string, any>  checked
---@return string[]
function M.names(options)
  return type(options.keywords) == "string" and { options.keywords } or {}
end

--- Its options, `keywords` as a choice: a list's own, or a name resolved
--- through `values_named` — a choice as it is, a context source left for a book
--- to resolve. Nil, the name and why when the name gives no values.
---@param options table<string, any>  checked
---@param values_named ValuesNamed
---@return CssLengthOptions|nil options
---@return string|nil name  the keywords name refused
---@return "name"|"values"|nil why
function M.parse(options, values_named)
  local keywords = options.keywords
  if type(keywords) == "string" then
    local v, why = values_named(keywords)
    if not v then
      return nil, keywords, why
    end
    keywords = v
  elseif keywords then
    keywords = { type = "choice", options = { values = { table.unpack(keywords) } } }
  end
  return { keywords = keywords, percent = options.percent == true or nil }
end

--- Its options with a context source in `keywords` resolved to its choice.
---@param options CssLengthOptions
---@param resolve fun(v: Validator): Validator
---@return CssLengthOptions
function M.resolve(options, resolve)
  if options.keywords then
    options.keywords = resolve(options.keywords)
  end
  return options
end

--- Whether `value` is a length, a keyword, or with `percent` a whole
--- percentage.
---@param value string
---@param options CssLengthOptions
---@return boolean
function M.accepts(value, options)
  if options.keywords and choice.accepts(value, options.keywords.options) then
    return true
  end
  if length.parse(value) then
    return true
  end
  return options.percent == true and length.percent(value) ~= nil
end

--- Whether `inner` takes nothing `outer` doesn't: each of its keywords one
--- outer accepts, compared no looser than outer compares them, and a
--- percentage only where outer takes one.
---@param inner CssLengthOptions
---@param outer CssLengthOptions
---@return boolean
function M.within(inner, outer)
  if inner.percent and not outer.percent then
    return false
  end
  if not inner.keywords then
    return true
  end
  local fold = inner.keywords.options.fold
  if fold ~= nil and not (outer.keywords and outer.keywords.options.fold == fold) then
    return false
  end
  for _, keyword in ipairs(inner.keywords.options.values) do
    if not M.accepts(keyword, outer) then
      return false
    end
  end
  return true
end

--- What a rejection says: the grammar's take, the keywords.
---@param options CssLengthOptions
---@return Rejection
function M.describe(options)
  local takes = length.takes(options.percent)
  if options.keywords then
    takes = takes .. ", or one of the values listed"
  end
  return { takes = takes, choices = options.keywords and options.keywords.options.values }
end

return M
