-- ast/log.lua — A call with Pandoc's log silenced, its messages kept.
-- Part of KAST; see https://keystone.knight-owl.dev/engine/kast/

local M = {}

--- Call `fn` with Pandoc's log silenced: whether it returned, what it
--- returned or the error it threw, and the messages it logged. silence drops
--- what a throwing callback logged, so the pcall sits inside it.
---@param fn fun(): any
---@return boolean ok
---@return any result  what `fn` returned, or the error it threw
---@return table messages
function M.quietly(fn)
  local ok, result
  local messages = pandoc.log.silence(function()
    ok, result = pcall(fn)
  end)
  return ok, result, messages or {}
end

return M
