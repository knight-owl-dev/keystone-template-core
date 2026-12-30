-- handlers/text-style.lua — What the handlers that style text share
--
-- `mark`, `smallcaps`, `underline` and `uppercase` each change how text looks and
-- nothing else, so they have one contract, and join other shortcuts as mix-ins
-- (shortcuts/mixins.lua). Each brings its hooks, most built by `hook`.

local kast = ks_require("ast")

local M = {}

--- The hook that styles the text in an element of handler `name`, by walking it
--- with `filter`. The styled text replaces the element, unless the element also
--- has an identifier, a language or another class to keep.
---@param name string          the handler
---@param filter kast.Filter   from kast.setting_text or kast.setting_line
---@return fun(el: kast.Div|kast.Span): any
function M.hook(name, filter)
  return function(el)
    local content = kast.inspect.walk_content(el.content, filter)
    ---@cast content -nil
    return kast.unframed(el, name, content)
  end
end

--- The handler of a text style: the same `hooks` for a div and a span.
---@param hooks table<string, fun(el: kast.Div|kast.Span): any>  by format, or `default`
---@return Handler
function M.handler(hooks)
  return {
    stage = "render",
    div = hooks,
    span = hooks,
    traits = {
      inline = {
        forms = { "div" },
        spans = { "div" },
      },
      mixin = {
        forms = { "div", "span" },
      },
    },
  }
end

return M
