-- document-class/options.lua — What an author's `classoption` asks of the class
--
-- The list goes to \documentclass as written, and it's open: KOMA takes any
-- number of key=value options. So this knows only the options Keystone acts on
-- itself, and the ones it refuses: those a key of their own checks, and the
-- spellings Keystone would read another way than the class.

local kast = ks_require("ast")

local M = {}

-- Values KOMA's `paper=` takes that turn the page rather than size it.
local PAPER_ORIENTATIONS = { landscape = true, portrait = true, seascape = true }

--- The options in the order written, `twoside = no` as `twoside=no`, which LaTeX takes
--- for the same. A scalar and a YAML list read the same. LaTeX wants commas between
--- options, but an author who left only a space gets each one checked.
---@param meta kast.Meta  the document's Meta
---@return string[]
local function options_of(meta)
  local options = {}
  for _, written in ipairs(kast.meta.items(meta["classoption"])) do
    for option in written:gsub("%s*=%s*", "="):gmatch("%S+") do
      options[#options + 1] = option
    end
  end
  return options
end

--- True when the author's list names `option`.
---@param meta kast.Meta  the document's Meta
---@param option string
---@return boolean
function M.has(meta, option)
  for _, word in ipairs(options_of(meta)) do
    if word == option then
      return true
    end
  end
  return false
end

-- KOMA's other words for `twoside=false`, which M.twoside would take for two-sided.
local UNREAD_ONE_SIDED = { ["twoside=no"] = true, ["twoside=off"] = true }

--- Which sidedness the options ask for, or nil when they say nothing about it.
--- The last one wins, as LaTeX resolves a repeated option. KOMA spells the switch
--- with a value: `twoside=false` means one-sided, while `twoside=semi` still lays
--- out in spreads.
---@param meta kast.Meta  the document's Meta
---@return boolean|nil
function M.twoside(meta)
  local chosen = nil
  for _, word in ipairs(options_of(meta)) do
    local key, value = word:match("^([^=]+)=?(.*)$")
    if key == "oneside" then
      chosen = false
    end
    if key == "twoside" then
      chosen = value ~= "false"
    end
  end
  return chosen
end

--- The page size an option sets, whether or not Keystone names it; nil for an
--- option that sets none. KOMA also spells it `paper=<size>`.
---@param option string
---@return string|nil
local function page_size(option)
  local value = option:match("^paper=(%w+)$")
  if value and not PAPER_ORIENTATIONS[value] then
    return value
  end
  return option:match("^(%w+)paper$")
end

---@class RefusedClassOption
---@field option string  as the author wrote it, without spaces around its `=`
---@field sets "papersize"|"fontsize"|"twoside"  what it sets
---@field size string|nil  the page size it names

--- The first option an author must write another way, or nil. LaTeX would honor a
--- size without the checks its own key runs, and a sidedness Keystone can't read.
---@param meta kast.Meta  the document's Meta
---@return RefusedClassOption|nil
function M.refused(meta)
  for _, option in ipairs(options_of(meta)) do
    local size = page_size(option)
    if size then
      return { option = option, sets = "papersize", size = size }
    end
    if option:match("^%d+%.?%d*pt$") then
      return { option = option, sets = "fontsize" }
    end
    if UNREAD_ONE_SIDED[option] then
      return { option = option, sets = "twoside" }
    end
  end
  return nil
end

return M
