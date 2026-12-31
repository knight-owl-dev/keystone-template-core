-- shortcuts-compile.lua — The shortcuts compiler's entry point
--
-- Runs every stage over one table and writes what the next process reads:
--
--   system   the fragments' hops → the system set (the image build)
--   project  the system set and shortcuts.yaml's hop → the compiled table
--            (publish.sh, once per book)
--
-- A refusal exits through lib/errors.lua; a warning prints, and lands in
-- KEYSTONE_WARNING_SINK when that is set. lib/shortcuts/compiler.lua runs the
-- stages; each stage's module owns its rules.
--
-- Environment:
--   KEYSTONE_SYSTEM_SET — project mode: the system set the image build wrote
--   KEYSTONE_USER_FONTS, KEYSTONE_USER_FONTS_DIR — the book's fonts, which the
--   font registry reads (fonts/registry.lua)
--   KEYSTONE_MARKS — the book's marks, which the validation context reads
--   (validation/context.lua)
--
-- Usage: pandoc lua shortcuts-compile.lua system <hops-dir> <out>
--          <hops-dir> holds one <fragment>.lua hop per fragment
--        pandoc lua shortcuts-compile.lua project <hop> <out>

local path = pandoc.path

-- Under `pandoc lua` PANDOC_SCRIPT_FILE is nil, so the loader bootstraps from
-- the script's own path.
local filters_dir = path.directory(arg[0])
dofile(path.join({ filters_dir, "lib", "loader.lua" }))(filters_dir)

local artifact = ks_require("shortcuts.artifact")
local compiler = ks_require("shortcuts.compiler")
local compose = ks_require("build-state.compose")
local env_io = ks_require("env-io")
local font_registry = ks_require("fonts.registry")
local native = ks_require("native-classes")
local source = ks_require("shortcuts.source")
local validation_context = ks_require("validation.context")

local mode, input, output = arg[1], arg[2], arg[3]
if (mode ~= "system" and mode ~= "project") or not input or not output then
  error("usage: shortcuts-compile.lua system <hops-dir> <out> | project <hop> <out>", 0)
end

--- A hop, as shortcuts-hop.sh wrote it.
---@param file string
---@return Hop
local function hop_at(file)
  local chunk, err = loadfile(file, "t", {})
  if not chunk then
    error(err, 0)
  end
  return chunk()
end

--- Every stage over `src`, against the image's handlers and the book's
--- context; the compiled table, and what it was compiled against. The
--- registry's declaration problems print first, so a font a shortcut names
--- that the registry left out has its reason above the refusal.
---@param src Source
---@return table<string, Compiled>
---@return StateInputs
local function run(src)
  local handlers = compiler.handlers(path.join({ filters_dir, "divs" }), pandoc.system.list_directory, path.join)
  local context = validation_context.build()
  font_registry.report_declaration_problems()
  return compiler.run(src, handlers, native, context), { handlers = handlers, context = context }
end

if mode == "system" then
  local hops = {}
  for _, file in ipairs(pandoc.system.list_directory(input)) do
    local fragment = file:match("^(.+)%.lua$")
    if fragment then
      hops[fragment] = hop_at(path.join({ input, file }))
    end
  end
  local src = source.from_fragments(hops)
  run(src)
  env_io.write_path(output, artifact.encode_system(src))
else
  local system = artifact.decode_system(env_io.read_file(env_io.require_env("KEYSTONE_SYSTEM_SET")))
  local compiled, inputs = run(source.from_tables(system, hop_at(input)))
  env_io.write_path(output, artifact.encode(compiled, compose.state(inputs)))
end
