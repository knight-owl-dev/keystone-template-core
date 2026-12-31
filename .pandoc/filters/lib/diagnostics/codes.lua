-- diagnostics/codes.lua — The manual page each diagnostic's code links
--
-- Reads codes.txt beside it when a diagnostic first names a code, so a clean
-- build never opens it.

local env_io = ks_require("env-io")
local text = ks_require("text")

local _, own_path = ...
local CATALOG = own_path:gsub("%.lua$", ".txt")

-- What stands for the page of a rule no longer reported.
local RETIRED = "-"

local M = {}

---@type table<string, string>|nil
local pages = nil

--- Each code in use, with its page.
---@return table<string, string>
local function read()
  local found = {}
  for _, line in ipairs(text.lines(env_io.read_file(CATALOG))) do
    local code, page = line:match("^(%u+%d+)%s+(%S+)")
    if code and page ~= RETIRED then
      found[code] = page
    end
  end
  return found
end

--- The manual page `code` links, or nil when no rule in use has it.
---@param code string
---@return string|nil url
function M.page(code)
  pages = pages or read()
  return pages[code]
end

return M
