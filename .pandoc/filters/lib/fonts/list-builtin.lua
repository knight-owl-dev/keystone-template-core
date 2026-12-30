-- fonts/list-builtin.lua — Print the built-in font files the runtime image ships
--
-- Emits one path per line, relative to the registry's FONTS_ROOT, for every
-- built-in font variant. The Docker font-extractor consumes this list (see
-- .docker/fonts/extract-fonts.sh), keeping fonts/registry.lua the single source
-- of truth for which fonts ship.
--
-- IMPORTANT: This script uses only standard Lua — no pandoc module. The
-- extractor invokes it via `pandoc lua` (as a convenient Lua interpreter), but
-- busted tests run it with plain `lua`. Do not add pandoc API calls here; they
-- would break the tests. (Same contract as fonts/paths.lua.)
--
-- Usage (build): pandoc lua .pandoc/filters/lib/fonts/list-builtin.lua
-- Usage (test):  lua .pandoc/filters/lib/fonts/list-builtin.lua

-- Bootstrap the loader (pandoc-free) so fonts.registry acquires its deps via
-- ks_require exactly as inside a filter. filters_dir is the parent of lib/,
-- without a trailing slash (the loader's join expects that).
local filters_dir = arg[0]:match("(.*)/lib/fonts/[^/]*$")
dofile(filters_dir .. "/lib/loader.lua")(filters_dir)
local registry = ks_require("fonts.registry")

for _, rel in ipairs(registry.builtin_font_files()) do
  print(rel)
end
