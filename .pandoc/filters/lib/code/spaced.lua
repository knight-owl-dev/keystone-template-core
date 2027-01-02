-- code/spaced.lua — Inline code with repeated spaces, set plain for LaTeX
--
-- Pandoc's LaTeX writer colors code in a language with \VERB, which reads its text
-- a character at a time. In a command's argument, such as a note's or a link's,
-- LaTeX has already merged repeated spaces by then (jgm/pandoc#12309). Code without
-- a language gets a command for each space, and prints them anywhere.
--
-- The document can't say which places end up in an argument: a handler or a class
-- may put any there. So code with repeated spaces goes without colors everywhere,
-- and looks the same wherever it stands.

local M = {}

local REPEATED_SPACES = "  "

--- Whether LaTeX could merge some of the code's spaces.
---@param code kast.Code
---@return boolean
local function has_repeated_spaces(code)
  return code.text:find(REPEATED_SPACES, 1, true) ~= nil
end

--- The code without its language, which is what the writer colors it by.
---@param code kast.Code
---@return kast.Code
local function set_plain(code)
  code.classes = {}
  return code
end

--- The filter that sets such code plain.
M.SETTING_PLAIN = {
  Code = function(code)
    if has_repeated_spaces(code) then
      return set_plain(code)
    end
  end,
}

return M
