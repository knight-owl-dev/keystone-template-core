-- build-state/compose.lua — The build's state, from its contributors
--
-- A contributor owns one key of the state: its name (KEY), how the compile
-- derives it (derive), and how a filter reads it back (reader, through the
-- carrier). The compile composes them from what it holds once per build — the
-- handlers and the book's context — so a new contributor is its module and a
-- line in CONTRIBUTORS, and neither the compiler nor its entry point changes.

local M = {}

---@class StateInputs  what the compile holds once per build, which each contributor derives from
---@field handlers table<string, HandlerContract>  per handler, by bare name
---@field context ValidationContext

-- The modules contributing to the state, each exporting KEY and derive(inputs).
local CONTRIBUTORS = { "fonts.attributes" }

--- The build's state: each contributor's derivation, under its key.
---@param inputs StateInputs
---@return BuildState
function M.state(inputs)
  local state = {}
  for _, name in ipairs(CONTRIBUTORS) do
    local contributor = ks_require(name)
    if state[contributor.KEY] ~= nil then
      error("build-state.compose: " .. name .. " claims " .. contributor.KEY .. ", which another contributor holds", 0)
    end
    state[contributor.KEY] = contributor.derive(inputs)
  end
  return state
end

return M
