-- Pure structural grouping — no visual output for any format.
-- Returning nil defers to Pandoc's default behavior: EPUB/HTML emits the
-- div/span/heading with its classes intact; LaTeX passes content through
-- unchanged, and a heading stays a heading.
-- See README.md for usage.

--- Every format: the element left to Pandoc (see the header).
---@param _el kast.Attributed  a container Div, Span or Header
---@return nil
local function default(_el)
  return nil
end

---@type Handler
return {
  stage = "render",
  div = {
    default = default,
  },
  span = {
    default = default,
  },
  header = {
    default = default,
  },
  traits = {
    inline = {
      forms = { "div", "heading" },
      spans = { "div" },
    },
  },
}
