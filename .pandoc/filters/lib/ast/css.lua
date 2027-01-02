-- ast/css.lua — CSS: a stylesheet's rules, an inline style, a font stack read
--
-- For CSS a build decides, from a setting or a font registry. What never
-- varies is a style.css beside what it styles.
-- Exposed through the KAST facade (ks_require("ast")) as kast.css.*.

---@alias CssDeclaration { [1]: string, [2]: string|number }  a property and its value

local M = {}

--- A `style` attribute's value: `<property>: <value>; …`, in the order given.
---@param declarations CssDeclaration[]
---@return string css
function M.style(declarations)
  local parts = {}
  for i, pair in ipairs(declarations) do
    parts[i] = pair[1] .. ": " .. pair[2]
  end
  return table.concat(parts, "; ")
end

--- A stylesheet's rule, `@font-face` included: `<selector> { <declarations>; }`.
---@param selector string
---@param declarations CssDeclaration[]
---@return string css
function M.rule(selector, declarations)
  return selector .. " { " .. M.style(declarations) .. "; }"
end

--- A stylesheet of `parts`, in order: rules, or whole stylesheets.
---@param parts string[]
---@return string css
function M.stylesheet(parts)
  return table.concat(parts, "\n") .. "\n"
end

--- A length relative to the text's size: `1.2em`.
---@param n number
---@return string css
function M.em(n)
  return n .. "em"
end

--- The fonts a `font-family` stack names in double quotes, in order. A generic
--- family, which takes none, is left out.
---@param stack string  as `"Linux Libertine", "Georgia", serif`
---@return string[]
function M.families(stack)
  local names = {}
  for name in stack:gmatch('"([^"]+)"') do
    names[#names + 1] = name
  end
  return names
end

return M
