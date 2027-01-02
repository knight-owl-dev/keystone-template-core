-- running/substitute.lua — Tokenize and substitute placeholders
-- in running header/footer inline content.
--
-- Hands the tree walk to KAST's walk helper (over Pandoc's native
-- traversal — the same mechanism shortcut expansion uses) and supplies only
-- a `Str` handler.
-- Pandoc recurses into Emph / Strong / Span / Strikeout / every
-- other inline container, reconstructs each via its own constructors,
-- and splices when the Str handler returns a list. So this filter
-- owns the substitution-specific logic — tokenizer, dispatch,
-- per-Str transform — and nothing about traversal.
--
-- The Str handler scans each text element for `{name}` / `{{` /
-- `}}` tokens via a single-pass sentinel-masked tokenizer, then
-- dispatches each token per the placeholder registry:
--
--   static  → `meta[entry.meta_key]` as one line (kast.meta.line), its
--             inline formatting kept
--   dynamic → a Pandoc RawInline carrying the package-agnostic
--             `\keystone*mark` shim macro
--   unknown → warn (via the errors lib) + literal `{name}` pass-through
--             (so a typo surfaces in the build log without breaking the
--             output); deps.quiet passes it through silently, for a caller
--             asking only whether text remains
--
-- Substitution is inline-level only — no string concatenation around
-- LaTeX primitives, no manual escape handling. Replacement inlines
-- flow through `kast.latex.inlines()` later for the LaTeX flatten,
-- which is the existing safe-LaTeX path.
--
-- AST construction, serialization-adjacent inspection, and traversal go
-- through KAST, and diagnostics through the errors lib — both acquired via the
-- global ks_require, the same way handlers and filters reach them (shared
-- foundational seams). The placeholder `registry`, by contrast, is a closed
-- enum its caller supplies, the declared marks folded in, so it is passed in
-- via the `deps` table at call time, matching the wire-from-the-top
-- convention.

local M = {}

local kast = ks_require("ast")
local errors = ks_require("errors")
local capitals = ks_require("running.capitals")
local boxes = ks_require("ruled-text.boxes")
local ruled_lines = ks_require("ruled-text.lines")

-- Sentinel chars used to mask `{{` / `}}` escapes during tokenization
-- so the find-loop's `{name}` pattern can't mis-bind to an escape's
-- leading `{`. Pandoc surfaces inline text as plain Str elements that
-- never contain control bytes, so \1 / \2 are safe to claim here. The
-- restore pass runs only on text fragments — token names are
-- alphanumeric by pattern, so they never carry sentinels.
local SENTINEL_OPEN = "\1"
local SENTINEL_CLOSE = "\2"

--- Tokenize the input text into a list of {kind, value} fragments:
---   { kind = "text",  value = "<literal text>" }
---   { kind = "token", value = "<placeholder name>" }
--- Handles:
---   {{ → literal { (escape)
---   }} → literal } (escape)
---   {name} where name matches [A-Za-z][A-Za-z0-9_-]* → token
---   lone { or { followed by an invalid name → literal text (passes
---     through to the dispatcher, which renders it as-is)
---@param text string
---@return { kind: "text"|"token", value: string }[]
local function tokenize(text)
  -- Stage 1: mask escapes with sentinels so the next pass can find
  -- `{name}` without disambiguating against `{{` mid-loop.
  text = text:gsub("{{", SENTINEL_OPEN):gsub("}}", SENTINEL_CLOSE)

  -- Stage 2: walk the text by token boundary. Each iteration emits
  -- any text that precedes the next `{name}` match (with sentinels
  -- restored to literal braces), then the token itself.
  local out = {}
  local cursor = 1
  while true do
    local i, j, name = text:find("{([A-Za-z][A-Za-z0-9_-]*)}", cursor)

    local stop = i and (i - 1) or #text
    if stop >= cursor then
      local chunk = text:sub(cursor, stop):gsub(SENTINEL_OPEN, "{"):gsub(SENTINEL_CLOSE, "}")
      if chunk ~= "" then
        table.insert(out, { kind = "text", value = chunk })
      end
    end

    if not i then
      break
    end
    table.insert(out, { kind = "token", value = name })
    cursor = j + 1
  end

  return out
end

--- Text whose styles are drawn already, as one box. A style around it can't move
--- inside, so it draws on the box.
---@param inlines kast.Inline[]
---@return kast.Inline[]
local function as_box(inlines)
  local latex = kast.latex.inlines(inlines)
  local copy = kast.latex.command_inline("keystonecopy", { args = { latex } })
  return { boxes.whole({ copy }) }
end

--- What a static placeholder prints: a metadata value's text. It's a copy, so what
--- it leaves out goes unreported and its links are text: the title page prints it.
---@param value any  the metadata value
---@return kast.Inline[]  empty for a blank one, so the row falls back
local function static_text(value)
  local text = kast.copied(kast.without_links(kast.meta.line(value)))
  if #text == 0 then
    return text
  end
  local marked = capitals.marked(text)
  return capitals.filled(ruled_lines.holds_drawn(marked) and as_box(marked) or marked)
end

--- What a dynamic placeholder prints: a command LaTeX fills in, page by page.
---@param entry table  its registry entry
---@return kast.Inline[]
local function dynamic_text(entry)
  local command = kast.latex.command_inline(entry.macro, { args = entry.args })
  return capitals.filled({ boxes.whole({ command }) })
end

--- Dispatch a single token name to its replacement inline list.
--- Unknown names warn (via the errors lib) and pass through as a literal so the
--- author sees the typo both in the build log and the PDF; `deps.quiet` leaves
--- the warning to the filter that prints the text.
---@param name string
---@param meta kast.Meta
---@param deps table  { registry, quiet? }
---@return kast.Inline[]
local function dispatch_token(name, meta, deps)
  local entry = deps.registry[name]
  if entry == nil then
    if not deps.quiet then
      errors.warn({
        problem = string.format("unrecognized placeholder '{%s}' in running text; passing through as literal", name),
        code = "KC043",
      })
    end
    return { kast.Str("{" .. name .. "}") }
  end

  if entry.kind == "static" then
    return static_text(meta[entry.meta_key])
  end
  return dynamic_text(entry)
end

--- Process one Str element's text: tokenize + dispatch + assemble.
--- Returns a list of inlines that replace the original Str.
---@param text string
---@param meta kast.Meta
---@param deps table  { registry, quiet? }
---@return kast.Inline[]
local function process_str(text, meta, deps)
  local fragments = tokenize(text)
  local out = {}
  for _, frag in ipairs(fragments) do
    if frag.kind == "text" then
      if frag.value ~= "" then
        table.insert(out, kast.Str(frag.value))
      end
    else -- "token"
      for _, inl in ipairs(dispatch_token(frag.value, meta, deps)) do
        table.insert(out, inl)
      end
    end
  end
  return out
end

--- Substitute placeholder tokens in an inline list. The walk delegates to
--- KAST's `walk_inlines` (see module header); Pandoc reconstructs each container via
--- its own constructors — preserving the protected metatable the writer relies
--- on — and splices when the Str handler returns a list.
---
--- Nil-tolerant: a nil input passes through as nil so callers that
--- have already checked `is_blank` (and decided not to substitute)
--- can hand off whatever they hold without an extra guard.
---@param inlines kast.Inline[]|nil  a head's line
---@param meta kast.Meta      Pandoc Meta table (for static lookups)
---@param deps table      { registry, quiet? }
---@return kast.Inlines|nil  New inline list (or nil when input was nil)
function M.substitute(inlines, meta, deps)
  if inlines == nil then
    return inlines
  end
  return kast.walk_inlines(inlines, {
    Str = function(el)
      return process_str(el.text or "", meta, deps)
    end,
  })
end

--- The placeholder names a metadata value references, as a set.
---@param value any  a metadata value
---@return table<string, true>
function M.names(value)
  local out = {}
  --- Record the placeholders `text` names.
  ---@param text string
  local function scan(text)
    for _, fragment in ipairs(tokenize(text)) do
      if fragment.kind == "token" then
        out[fragment.value] = true
      end
    end
  end
  -- A MetaString holds its text bare, as substitute reads it.
  if type(value) == "string" then
    scan(value)
    return out
  end
  kast.meta.walk(value, {
    Str = function(el)
      scan(el.text or "")
    end,
  })
  return out
end

return M
