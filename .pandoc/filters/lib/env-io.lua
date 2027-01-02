-- env-io.lua — Environment access and file I/O for Pandoc filters
--
-- The seam for env access and for reading and writing a whole file that must
-- not fail in silence, so every failure reads one way. Env reads route through
-- _getenv, file opens through _open: the override points for specs.
--
-- Env reads:
--   require_env(var)   the value, or error if unset
--   optional_env(var)  the value, or nil if unset
-- Files (error on failure — never silently skip):
--   read_file(path)              the content
--   read_optional(path)          the content, or nil when there is no file
--   write_path(path, content)    write it
--   write_file(var, content)     write it to the path env var `var` names

local lib = {}

--- Seams for testing — override to control env/IO in busted specs. _getenv wraps
--- os.getenv (rather than aliasing it) so a spec that swaps the global os.getenv
--- is honored no matter when this lib loaded — errors.lua pulls env-io in early,
--- before some specs install their mock.
---@param name string
---@return string|nil
lib._getenv = function(name)
  return os.getenv(name)
end
lib._open = io.open

--- Read the output path from an environment variable.
--- Errors if the variable is not set.
---@param var_name string environment variable name
---@return string value
function lib.require_env(var_name)
  local val = lib._getenv(var_name)
  if not val then
    error(var_name .. " not set — this filter must be called by publish.sh")
  end
  return val
end

--- Read an optional environment variable.
--- Returns the value, or nil if unset — the maybe-absent counterpart to require_env.
---@param var_name string environment variable name
---@return string|nil value
function lib.optional_env(var_name)
  return lib._getenv(var_name)
end

-- ENOENT: io.open's third return when no file is at the path.
local NO_FILE = 2

-- The content of `path`, opened or, when `optional`, nil for no file there.
---@param path string
---@param optional boolean
---@return string|nil
---@overload fun(path: string, optional: false): string
local function read(path, optional)
  local f, open_err, code = lib._open(path, "r")
  if not f then
    if optional and code == NO_FILE then
      return nil
    end
    error("failed to open " .. path .. ": " .. (open_err or "unknown error"), 0)
  end
  local content, read_err = f:read("a")
  f:close()
  if not content then
    error("failed to read " .. path .. ": " .. (read_err or "unknown error"), 0)
  end
  return content
end

--- A file's whole content. Errors when it can't be opened or read.
---@param path string
---@return string
function lib.read_file(path)
  return read(path, false)
end

--- A file's whole content, or nil when there is no file at `path`: an optional
--- file. Any other failure errors, as read_file's does.
---@param path string
---@return string|nil
function lib.read_optional(path)
  return read(path, true)
end

--- Write content to `path`. Errors if any I/O step fails.
---@param path string
---@param content string
function lib.write_path(path, content)
  local f, open_err = lib._open(path, "w")
  if not f then
    error("failed to open " .. path .. ": " .. (open_err or "unknown error"))
  end
  local _, write_err = f:write(content)
  if write_err then
    f:close()
    error("failed to write to " .. path .. ": " .. write_err)
  end
  local _, close_err = f:close()
  if close_err then
    error("failed to close " .. path .. ": " .. close_err)
  end
end

--- Write content to the path in an environment variable.
--- Returns the resolved path so callers can append it to meta.css.
--- Errors if the env var is missing or any I/O step fails.
---@param env_var string environment variable holding the output path
---@param content string data to write
---@return string path resolved file path
function lib.write_file(env_var, content)
  local path = lib.require_env(env_var)
  lib.write_path(path, content)
  return path
end

return lib
