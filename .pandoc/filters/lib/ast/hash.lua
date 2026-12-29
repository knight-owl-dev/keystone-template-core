-- ast/hash.lua — Content digests. Part of KAST; see
-- https://keystone.knight-owl.dev/engine/kast/
--
-- Named for the concern rather than one algorithm, so every digest has one
-- home. sha1 lives behind the seam because the namespace it draws from is
-- claimed there as a whole; short is plain Lua.

local M = {}

--- SHA-1 digest of `contents`, as lowercase hex.
---
--- This addresses content — a cache key, a stable generated name — rather than
--- authenticating it, which SHA-1 is no longer fit for.
---@param contents string  bytes to digest
---@return string  40-character lowercase hex digest
function M.sha1(contents)
  return pandoc.utils.sha1(contents)
end

-- FNV-1a, 64-bit: Lua's integers wrap at 64 bits, so the multiply needs no mask.
local FNV_OFFSET = -3750763034362895579 -- 0xcbf29ce484222325
local FNV_PRIME = 1099511628211 -- 0x100000001b3

--- A short digest of `contents`, as 16 lowercase hex characters, computed in
--- plain Lua so a pandoc-free script derives the one a filter does. It
--- addresses content as `sha1` does, in a smaller space.
---@param contents string  bytes to digest
---@return string  16-character lowercase hex digest
function M.short(contents)
  local h = FNV_OFFSET
  for i = 1, #contents do
    h = (h ~ contents:byte(i)) * FNV_PRIME
  end
  return string.format("%016x", h)
end

return M
